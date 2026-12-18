import os;

namespace goose_wa;

// Group sender keys, following libsignal's groups package as whatsmeow
// uses it: one record per (group JID, sender Signal address + device),
// up to five states per record (newest first), a sender chain key that
// ratchets per message, skipped message keys for out-of-order delivery,
// and XEdDSA signatures over each SenderKeyMessage.
//
// Wire formats (WhisperTextProtocol, version byte '3'):
//   SenderKeyDistributionMessage { id=1, iteration=2, chainKey=3,
//                                  signingKey=4 (0x05 || public key) }
//   SenderKeyMessage { id=1, iteration=2, ciphertext=3 } || signature[64]
// Message keys: seed = HMAC-SHA256(chain, [1]),
// HKDF-SHA256(seed, info "WhisperGroup", 48) = IV[16] || cipher key[32],
// AES-256-CBC. Next chain key = HMAC-SHA256(chain, [2]).

struct SenderKeySkipped {
    iteration: u32,
    seed:      u8[32],
    active:    bool,
}

struct SenderKeyState {
    key_id:           u32,
    iteration:        u32,
    chain_key:        u8[32],
    signing_priv:     u8[32],
    signing_pub:      u8[32],
    has_signing_priv: bool,
    skipped:          SenderKeySkipped[64],
    skipped_count:    i64,
}

struct SenderKeyRecord {
    group:          u8[..80],
    sender_address: u8[..80],
    sender_device:  u16,
    states:         SenderKeyState[5],
    state_count:    i64,
}

fn empty_sender_key_skipped() -> SenderKeySkipped {
    return SenderKeySkipped { iteration: 0, seed: [0; 32], active: false };
}

fn empty_sender_key_state() -> SenderKeyState {
    return SenderKeyState {
        key_id:           0,
        iteration:        0,
        chain_key:        [0; 32],
        signing_priv:     [0; 32],
        signing_pub:      [0; 32],
        has_signing_priv: false,
        skipped:          [empty_sender_key_skipped(); 64],
        skipped_count:    0,
    };
}

fn empty_sender_key_record(group: u8[:], sender: JID) -> SenderKeyRecord {
    return SenderKeyRecord {
        group:          group,
        sender_address: signal_address_user(sender),
        sender_device:  sender.device,
        states:         [empty_sender_key_state(); 5],
        state_count:    0,
    };
}

fn sender_key_record_index(store: SignalStore&, group: u8[:], sender: JID)
    -> i64 {
    let address = signal_address_user(sender);
    for i in store.sender_keys.len {
        if store.sender_keys[i].group == group &&
           store.sender_keys[i].sender_address == address &&
           store.sender_keys[i].sender_device == sender.device {
            return i;
        }
    }
    return -1;
}

// Index of the record for (group, sender), creating an empty one.
fn sender_key_record_for(store: SignalStore&, group: u8[:], sender: JID)
    -> i64 {
    let index = sender_key_record_index(store, group, sender);
    if index >= 0 { return index; }
    store.sender_keys.push(empty_sender_key_record(group, sender));
    return store.sender_keys.len - 1;
}

fn sender_key_state_index(record: SenderKeyRecord&, key_id: u32) -> i64 {
    for i in record.state_count {
        if record.states[i].key_id == key_id { return i; }
    }
    return -1;
}

// Prepend a state, keeping at most five, like libsignal's
// AddSenderKeyState. The newest state is always at index 0.
fn sender_key_add_state(record: SenderKeyRecord&, state: SenderKeyState) {
    var slot = record.state_count;
    if slot >= 5 { slot = 4; } else { record.state_count += 1; }
    var i = slot;
    while i > 0 {
        record.states[i] = record.states[i - 1];
        i -= 1;
    }
    record.states[0] = state;
}

// Make sure our own sender key for a group exists, creating it with a
// random key id, chain key, and signing key pair when the record is
// empty (libsignal's GroupSessionBuilder.Create). Returns the record
// index, or -1 on failure. An existing state without the signing
// private key cannot send, so it is replaced.
fn sender_key_ensure_own(store: SignalStore&, group: u8[:], own: JID)
    -> i64 {
    let index = sender_key_record_for(store, group, own);
    if store.sender_keys[index].state_count > 0 &&
       store.sender_keys[index].states[0].has_signing_priv {
        return index;
    }
    var state = empty_sender_key_state();
    var id_bytes: u8[4] = [0; 4];
    if !random_bytes(id_bytes) { return -1; }
    state.key_id = ((id_bytes[0] as u32) << 24) |
                   ((id_bytes[1] as u32) << 16) |
                   ((id_bytes[2] as u32) << 8) | (id_bytes[3] as u32);
    if !random_bytes(state.chain_key) { return -1; }
    let signing, signing_ok = new_key_pair();
    if !signing_ok { return -1; }
    state.signing_priv = signing.priv;
    state.signing_pub = signing.pub;
    state.has_signing_priv = true;
    state.iteration = 0;
    store.sender_keys[index].state_count = 0;
    sender_key_add_state(store.sender_keys[index], state);
    return index;
}

// Serialized SenderKeyDistributionMessage for the current state.
fn sender_key_distribution_bytes(state: SenderKeyState&) -> u8[>..] {
    var signing_key: u8[>..] = [];
    signing_key.push(5);
    signing_key.append(state.signing_pub);
    var body: u8[>..] = [];
    proto_field_varint(body, 1, state.key_id as u64);
    proto_field_varint(body, 2, state.iteration as u64);
    proto_field_bytes(body, 3, state.chain_key);
    proto_field_bytes(body, 4, signing_key);
    var out: u8[>..] = [];
    out.push('3');
    out.append(body);
    return out;
}

// waE2E.Message carrying a SenderKeyDistributionMessage (field 2),
// which itself holds groupID=1 and the axolotl distribution bytes=2.
fn wa_sender_key_distribution_bytes(group: u8[:], axolotl: u8[:])
    -> u8[>..] {
    var inner: u8[>..] = [];
    proto_field_bytes(inner, 1, group);
    proto_field_bytes(inner, 2, axolotl);
    var out: u8[>..] = [];
    proto_field_bytes(out, 2, inner);
    return out;
}

// Extract the axolotl distribution bytes from a decrypted waE2E.Message,
// unwrapping a DeviceSentMessage first when present. Returns the
// distribution bytes, the group id inside, and whether one was found.
fn wa_parse_sender_key_distribution(data: u8[:]) -> u8[>..], u8[>..], bool {
    var empty:   u8[>..] = [];
    var current: u8[>..] = [];
    current.append(data);
    for depth in 4 {
        let start, length, ok = proto_find_bytes(current, 2);
        if ok {
            let inner = current[start..start + length];
            let group_start, group_len, group_ok =
                proto_find_bytes(inner, 1);
            let ax_start, ax_len, ax_ok = proto_find_bytes(inner, 2);
            if ax_ok && ax_len > 0 {
                var axolotl: u8[>..] = [];
                axolotl.append(inner[ax_start..ax_start + ax_len]);
                var group: u8[>..] = [];
                if group_ok {
                    group.append(inner[group_start..group_start + group_len]);
                }
                return axolotl, group, true;
            }
        }
        let dsm_start, dsm_length, dsm_ok = proto_find_bytes(current, 31);
        if !dsm_ok { break; }
        let inner = current[dsm_start..dsm_start + dsm_length];
        let msg_start, msg_length, msg_ok = proto_find_bytes(inner, 2);
        if !msg_ok { break; }
        var next: u8[>..] = [];
        next.append(inner[msg_start..msg_start + msg_length]);
        current = copy(next);
    }
    return empty, empty, false;
}

struct ParsedSenderKeyDistribution {
    key_id:      u32,
    iteration:   u32,
    chain_key:   u8[32],
    signing_pub: u8[32],
}

fn sender_key_parse_distribution(data: u8[:])
    -> ParsedSenderKeyDistribution, bool {
    var parsed = ParsedSenderKeyDistribution {
        key_id: 0, iteration: 0, chain_key: [0; 32], signing_pub: [0; 32],
    };
    if data.len < 2 || (data[0] >> 4) != 3 { return parsed, false; }
    let body = data[1..];
    let id, id_ok = proto_find_varint(body, 1);
    let iteration, iteration_ok = proto_find_varint(body, 2);
    let chain_start, chain_len, chain_ok = proto_find_bytes(body, 3);
    let sign_start, sign_len, sign_ok = proto_find_bytes(body, 4);
    if !id_ok || !iteration_ok || !chain_ok || chain_len != 32 ||
       !sign_ok || sign_len != 33 || body[sign_start] != 5 {
        return parsed, false;
    }
    parsed.key_id = id as u32;
    parsed.iteration = iteration as u32;
    for i in 32 {
        parsed.chain_key[i] = body[chain_start + i];
        parsed.signing_pub[i] = body[sign_start + 1 + i];
    }
    return parsed, true;
}

// Process an incoming distribution message for (group, sender): the
// new state becomes the newest in the record.
fn sender_key_process_distribution(store: SignalStore&, group: u8[:],
                                   sender: JID, data: u8[:]) -> bool {
    let parsed, parsed_ok = sender_key_parse_distribution(data);
    if !parsed_ok { return false; }
    var state = empty_sender_key_state();
    state.key_id = parsed.key_id;
    state.iteration = parsed.iteration;
    state.chain_key = parsed.chain_key;
    state.signing_pub = parsed.signing_pub;
    let index = sender_key_record_for(store, group, sender);
    sender_key_add_state(store.sender_keys[index], state);
    return true;
}

fn sender_key_chain_next(chain_key: u8[:]) -> u8[32], bool {
    var seed: u8[1] = [2];
    return hmac_sha256(chain_key, seed);
}

// 48 bytes: IV, then cipher key, derived from one chain key step.
fn sender_key_message_material(chain_key: u8[:]) -> u8[48], u8[32], bool {
    var material:     u8[48] = [0; 48];
    var seed:         u8[32] = [0; 32];
    var message_seed: u8[1]  = [1];
    let derived_seed, seed_ok = hmac_sha256(chain_key, message_seed);
    if !seed_ok { return material, seed, false; }
    seed = derived_seed;
    let derived, ok = hkdf_sha256("", seed, "WhisperGroup", 48);
    if !ok { return material, seed, false; }
    for i in 48 { material[i] = derived[i]; }
    return material, seed, true;
}

fn sender_key_material_from_seed(seed: u8[:]) -> u8[48], bool {
    var material: u8[48] = [0; 48];
    let derived, ok = hkdf_sha256("", seed, "WhisperGroup", 48);
    if !ok { return material, false; }
    for i in 48 { material[i] = derived[i]; }
    return material, true;
}

// Encrypt one padded plaintext with our sender key for the group and
// advance the chain. Returns the signed SenderKeyMessage bytes.
fn sender_key_encrypt(store: SignalStore&, group: u8[:], own: JID,
                      padded: u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    let index = sender_key_ensure_own(store, group, own);
    if index < 0 { return out, false; }
    var state = store.sender_keys[index].states[0];
    let material, _, material_ok =
        sender_key_message_material(state.chain_key);
    if !material_ok { return out, false; }
    let ciphertext, cipher_ok =
        aes_cbc_encrypt(material[16..48], material[..16], padded);
    if !cipher_ok { return out, false; }
    var body: u8[>..] = [];
    proto_field_varint(body, 1, state.key_id as u64);
    proto_field_varint(body, 2, state.iteration as u64);
    proto_field_bytes(body, 3, ciphertext);
    var serialized: u8[>..] = [];
    serialized.push('3');
    serialized.append(body);
    let signature, sign_ok =
        xeddsa_sign(state.signing_priv, serialized);
    if !sign_ok { return out, false; }
    let next_chain, next_ok = sender_key_chain_next(state.chain_key);
    if !next_ok { return out, false; }
    state.chain_key = next_chain;
    state.iteration += 1;
    store.sender_keys[index].states[0] = state;
    out.append(serialized);
    out.append(signature);
    return out, true;
}

fn sender_key_store_skipped(state: SenderKeyState&, iteration: u32,
                            seed: u8[:]) {
    var slot = state.skipped_count;
    if slot >= 64 {
        for i in 63 { state.skipped[i] = state.skipped[i + 1]; }
        slot = 63;
    } else {
        state.skipped_count += 1;
    }
    state.skipped[slot].iteration = iteration;
    for i in 32 { state.skipped[slot].seed[i] = seed[i]; }
    state.skipped[slot].active = true;
}

fn sender_key_take_skipped(state: SenderKeyState&, iteration: u32)
    -> u8[32], bool {
    var seed: u8[32] = [0; 32];
    for i in state.skipped_count {
        if state.skipped[i].active &&
           state.skipped[i].iteration == iteration {
            seed = state.skipped[i].seed;
            for j in i..state.skipped_count - 1 {
                state.skipped[j] = state.skipped[j + 1];
            }
            state.skipped_count -= 1;
            return seed, true;
        }
    }
    return seed, false;
}

// Resolve the message material for one iteration, advancing the chain
// and storing skipped seeds for the iterations in between. Works on
// the caller's copy of the state; nothing is committed on failure.
fn sender_key_material_for_iteration(state: SenderKeyState&,
                                     iteration: u32) -> u8[48], bool {
    var material: u8[48] = [0; 48];
    if state.iteration > iteration {
        let seed, found = sender_key_take_skipped(state, iteration);
        if !found { return material, false; }
        return sender_key_material_from_seed(seed);
    }
    if iteration - state.iteration > 2000 { return material, false; }
    var chain_key = state.chain_key;
    var current = state.iteration;
    while current < iteration {
        let _, seed, seed_ok = sender_key_message_material(chain_key);
        if !seed_ok { return material, false; }
        sender_key_store_skipped(state, current, seed);
        let next, next_ok = sender_key_chain_next(chain_key);
        if !next_ok { return material, false; }
        chain_key = next;
        current += 1;
    }
    let derived, _, derived_ok = sender_key_message_material(chain_key);
    if !derived_ok { return material, false; }
    let next, next_ok = sender_key_chain_next(chain_key);
    if !next_ok { return material, false; }
    state.chain_key = next;
    state.iteration = iteration + 1;
    return derived, true;
}

root struct ParsedSenderKeyMessage {
    key_id:     u32,
    iteration:  u32,
    ciphertext: u8[>..],
    signature:  u8[64],
    signed:     u8[>..],
}

fn sender_key_parse_message(data: u8[:], parsed: ParsedSenderKeyMessage&)
    -> bool {
    parsed.ciphertext = [];
    parsed.signed = [];
    if data.len < 66 || (data[0] >> 4) != 3 { return false; }
    let body = data[1..data.len - 64];
    let id, id_ok = proto_find_varint(body, 1);
    let iteration, iteration_ok = proto_find_varint(body, 2);
    let cipher_start, cipher_len, cipher_ok = proto_find_bytes(body, 3);
    if !id_ok || !iteration_ok || !cipher_ok { return false; }
    parsed.key_id = id as u32;
    parsed.iteration = iteration as u32;
    parsed.ciphertext.append(body[cipher_start..cipher_start + cipher_len]);
    for i in 64 { parsed.signature[i] = data[data.len - 64 + i]; }
    parsed.signed.append(data[..data.len - 64]);
    return true;
}

// Decrypt one skmsg from (group, sender). The signature is verified
// before the chain moves, and the state is committed only when the
// plaintext decrypts, so a bad message cannot corrupt the record.
fn sender_key_decrypt(store: SignalStore&, group: u8[:], sender: JID,
                      content: u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    let index = sender_key_record_index(store, group, sender);
    if index < 0 { return out, false; }
    var parsed = ParsedSenderKeyMessage {
        key_id: 0, iteration: 0, ciphertext: [], signature: [0; 64],
        signed: [],
    };
    if !sender_key_parse_message(content, parsed) { return out, false; }
    let state_index =
        sender_key_state_index(store.sender_keys[index], parsed.key_id);
    if state_index < 0 { return out, false; }
    var state = store.sender_keys[index].states[state_index];
    if !xeddsa_verify(state.signing_pub, parsed.signed, parsed.signature) {
        return out, false;
    }
    let material, material_ok =
        sender_key_material_for_iteration(state, parsed.iteration);
    if !material_ok { return out, false; }
    let plaintext, plain_ok =
        aes_cbc_decrypt(material[16..48], material[..16], parsed.ciphertext);
    if !plain_ok { return out, false; }
    store.sender_keys[index].states[state_index] = state;
    out.append(plaintext);
    return out, true;
}
