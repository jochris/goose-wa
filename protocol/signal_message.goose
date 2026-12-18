import os;

namespace goose_wa;

// Signal message encryption/decryption on an established session, the
// SignalMessage / PreKeySignalMessage wire format, WhatsApp message
// padding, and the minimal waE2E text protobuf. Following libsignal's
// SessionCipher and whatsmeow's padMessage/marshalMessage.

fn signal_chain_next(chain_key: u8[:]) -> u8[32], bool {
    var seed: u8[1] = [2];
    return hmac_sha256(chain_key, seed);
}

// 80 bytes: cipher key, MAC key, IV.
fn signal_message_material(chain_key: u8[:]) -> u8[80], bool {
    var material: u8[80] = [0; 80];
    var seed: u8[1] = [1];
    let input, input_ok = hmac_sha256(chain_key, seed);
    if !input_ok { return material, false; }
    let derived, ok = hkdf_sha256("", input, "WhisperMessageKeys", 80);
    if !ok { return material, false; }
    for i in 80 { material[i] = derived[i]; }
    return material, true;
}

fn signal_message_mac(material: u8[:], sender_identity_pub: u8[:],
                      receiver_identity_pub: u8[:],
                      serialized: u8[:]) -> u8[8], bool {
    var mac: u8[8] = [0; 8];
    var input: u8[>..] = [];
    input.push(5);
    input.append(sender_identity_pub);
    input.push(5);
    input.append(receiver_identity_pub);
    input.append(serialized);
    let full, ok = hmac_sha256(material[32..64], input);
    if !ok { return mac, false; }
    for i in 8 { mac[i] = full[i]; }
    return mac, true;
}

fn signal_serialize_message(ratchet_pub: u8[:], counter: u32,
                            previous_counter: u32,
                            ciphertext: u8[:]) -> u8[>..] {
    var ratchet_key: u8[>..] = [];
    ratchet_key.push(5);
    ratchet_key.append(ratchet_pub);
    var body: u8[>..] = [];
    proto_field_bytes(body, 1, ratchet_key);
    proto_field_varint(body, 2, counter as u64);
    proto_field_varint(body, 3, previous_counter as u64);
    proto_field_bytes(body, 4, ciphertext);
    var out: u8[>..] = [];
    out.push('3');
    out.append(body);
    return out;
}

root struct ParsedSignalMessage {
    ratchet_pub:      u8[32],
    counter:          u32,
    previous_counter: u32,
    ciphertext:       u8[>..],
    mac:              u8[8],
    without_mac:      u8[>..],
}

fn signal_parse_message(data: u8[:], parsed: ParsedSignalMessage&)
    -> bool {
    parsed.counter = 0;
    parsed.previous_counter = 0;
    parsed.ciphertext = [];
    parsed.without_mac = [];
    if data.len < 10 || (data[0] >> 4) != 3 { return false; }
    let body = data[1..data.len - 8];
    let ratchet_start, ratchet_len, ratchet_ok = proto_find_bytes(body, 1);
    let cipher_start, cipher_len, cipher_ok = proto_find_bytes(body, 4);
    let counter, counter_ok = proto_find_varint(body, 2);
    if !ratchet_ok || ratchet_len != 33 || body[ratchet_start] != 5 ||
       !cipher_ok || !counter_ok {
        return false;
    }
    for i in 32 { parsed.ratchet_pub[i] = body[ratchet_start + 1 + i]; }
    for i in 8 { parsed.mac[i] = data[data.len - 8 + i]; }
    parsed.counter = counter as u32;
    let previous, previous_ok = proto_find_varint(body, 3);
    if previous_ok { parsed.previous_counter = previous as u32; }
    parsed.ciphertext.append(body[cipher_start..cipher_start + cipher_len]);
    parsed.without_mac.append(data[..data.len - 8]);
    return true;
}

struct ParsedPreKeyMessage {
    registration_id:   u32,
    has_prekey:        bool,
    prekey_id:         u32,
    signed_prekey_id:  u32,
    base_pub:          u8[32],
    identity_pub:      u8[32],
    message:           u8[>..],
}

fn signal_parse_prekey_message(data: u8[:]) -> ParsedPreKeyMessage, bool {
    var parsed = ParsedPreKeyMessage {
        registration_id: 0, has_prekey: false, prekey_id: 0,
        signed_prekey_id: 0, base_pub: [0; 32], identity_pub: [0; 32],
        message: [],
    };
    if data.len < 2 || (data[0] >> 4) != 3 { return parsed, false; }
    let body = data[1..];
    let base_start, base_len, base_ok = proto_find_bytes(body, 2);
    let identity_start, identity_len, identity_ok =
        proto_find_bytes(body, 3);
    let message_start, message_len, message_ok = proto_find_bytes(body, 4);
    if !base_ok || base_len != 33 || body[base_start] != 5 ||
       !identity_ok || identity_len != 33 || body[identity_start] != 5 ||
       !message_ok {
        return parsed, false;
    }
    for i in 32 {
        parsed.base_pub[i] = body[base_start + 1 + i];
        parsed.identity_pub[i] = body[identity_start + 1 + i];
    }
    parsed.message.append(body[message_start..message_start + message_len]);
    let registration, registration_ok = proto_find_varint(body, 5);
    if registration_ok { parsed.registration_id = registration as u32; }
    let signed_id, signed_ok = proto_find_varint(body, 6);
    if signed_ok { parsed.signed_prekey_id = signed_id as u32; }
    let prekey_id, prekey_ok = proto_find_varint(body, 1);
    if prekey_ok && prekey_id != 0 {
        parsed.has_prekey = true;
        parsed.prekey_id = prekey_id as u32;
    }
    return parsed, true;
}

fn signal_wrap_prekey_message(device: DeviceIdentity,
                              session: SignalSession&,
                              signal_message: u8[:]) -> u8[>..] {
    var base_key: u8[>..] = [];
    base_key.push(5);
    base_key.append(session.unack_base_pub);
    var identity_key: u8[>..] = [];
    identity_key.push(5);
    identity_key.append(device.identity.pub);
    var body: u8[>..] = [];
    if session.unack_has_prekey {
        proto_field_varint(body, 1, session.unack_prekey_id as u64);
    }
    proto_field_bytes(body, 2, base_key);
    proto_field_bytes(body, 3, identity_key);
    proto_field_bytes(body, 4, signal_message);
    proto_field_varint(body, 5, device.registration_id as u64);
    proto_field_varint(body, 6, session.unack_signed_prekey_id as u64);
    var out: u8[>..] = [];
    out.push('3');
    out.append(body);
    return out;
}

// Encrypt one padded plaintext. Returns the enc node content and whether
// it is a prekey message (pkmsg) rather than a normal one (msg). The
// session chain advances only on success.
fn signal_encrypt(session: SignalSession&, device: DeviceIdentity,
                  plaintext: u8[:]) -> u8[>..], bool, bool {
    var out: u8[>..] = [];
    if !session.established { return out, false, false; }
    let material, material_ok =
        signal_message_material(session.sender_chain_key);
    if !material_ok { return out, false, false; }
    let ciphertext, cipher_ok = aes_cbc_encrypt(
        material[..32], material[64..80], plaintext);
    if !cipher_ok { return out, false, false; }
    let serialized = signal_serialize_message(
        session.sender_ratchet.pub, session.sender_counter,
        session.previous_counter, ciphertext);
    let mac, mac_ok = signal_message_mac(
        material, device.identity.pub, session.remote_identity_pub,
        serialized);
    if !mac_ok { return out, false, false; }
    var signal_message: u8[>..] = [];
    signal_message.append(serialized);
    signal_message.append(mac);
    let next_chain, next_ok = signal_chain_next(session.sender_chain_key);
    if !next_ok { return out, false, false; }
    let is_prekey = session.has_unack;
    if is_prekey {
        out.append(signal_wrap_prekey_message(
            device, session, signal_message));
    } else {
        out.append(signal_message);
    }
    session.sender_chain_key = next_chain;
    session.sender_counter += 1;
    return out, is_prekey, true;
}

fn signal_store_skipped(session: SignalSession&, ratchet_pub: u8[:],
                        counter: u32, material: u8[:]) {
    var slot = session.skipped_count;
    if slot >= 64 {
        for i in 63 { session.skipped[i] = session.skipped[i + 1]; }
        slot = 63;
    } else {
        session.skipped_count += 1;
    }
    for i in 32 { session.skipped[slot].ratchet_pub[i] = ratchet_pub[i]; }
    for i in 80 { session.skipped[slot].material[i] = material[i]; }
    session.skipped[slot].counter = counter;
    session.skipped[slot].active = true;
}

fn signal_take_skipped(session: SignalSession&, ratchet_pub: u8[:],
                       counter: u32) -> u8[80], bool {
    var material: u8[80] = [0; 80];
    for i in session.skipped_count {
        if session.skipped[i].active &&
           session.skipped[i].ratchet_pub == ratchet_pub &&
           session.skipped[i].counter == counter {
            material = session.skipped[i].material;
            for j in i..session.skipped_count - 1 {
                session.skipped[j] = session.skipped[j + 1];
            }
            session.skipped_count -= 1;
            return material, true;
        }
    }
    return material, false;
}

// Create the receiver chain for a new ratchet key and rotate our sender
// chain, as libsignal's getOrCreateChainKey does.
fn signal_rotate_for_ratchet(session: SignalSession&,
                             their_ratchet_pub: u8[:]) -> bool {
    let shared, shared_ok =
        x25519(session.sender_ratchet.priv, their_ratchet_pub);
    if !shared_ok { return false; }
    let root1, receiver_chain, chain_ok =
        signal_ratchet_chain(session.root_key, shared);
    if !chain_ok { return false; }
    let new_ratchet, ratchet_ok = new_key_pair();
    if !ratchet_ok { return false; }
    let shared2, shared2_ok = x25519(new_ratchet.priv, their_ratchet_pub);
    if !shared2_ok { return false; }
    let root2, sender_chain, chain2_ok =
        signal_ratchet_chain(root1, shared2);
    if !chain2_ok { return false; }
    signal_add_receiver_chain(session, their_ratchet_pub, receiver_chain);
    session.previous_counter =
        if session.sender_counter > 0 { session.sender_counter - 1 }
        else { 0 };
    session.root_key = root2;
    session.sender_ratchet = new_ratchet;
    session.sender_chain_key = sender_chain;
    session.sender_counter = 0;
    return true;
}

// Decrypt a parsed SignalMessage. Works on a copy and commits it only
// when the MAC verifies, so a bad message cannot corrupt the session.
fn signal_decrypt_message(session: SignalSession&, device: DeviceIdentity,
                          parsed: ParsedSignalMessage&) -> u8[>..], bool {
    var out: u8[>..] = [];
    if !session.established { return out, false; }
    var work = session;
    var material: u8[80] = [0; 80];
    var have_material = false;
    let skipped_material, skipped_found =
        signal_take_skipped(work, parsed.ratchet_pub, parsed.counter);
    if skipped_found {
        material = skipped_material;
        have_material = true;
    } else {
        var chain_index =
            signal_receiver_chain_index(work, parsed.ratchet_pub);
        if chain_index < 0 {
            if !signal_rotate_for_ratchet(work, parsed.ratchet_pub) {
                return out, false;
            }
            chain_index =
                signal_receiver_chain_index(work, parsed.ratchet_pub);
            if chain_index < 0 { return out, false; }
        }
        let chain_counter = work.receiver_chains[chain_index].counter;
        if chain_counter > parsed.counter { return out, false; }
        if parsed.counter - chain_counter > 2000 { return out, false; }
        var chain_key = work.receiver_chains[chain_index].chain_key;
        var counter = chain_counter;
        while counter < parsed.counter {
            let skipped, skipped_ok = signal_message_material(chain_key);
            if !skipped_ok { return out, false; }
            signal_store_skipped(work, parsed.ratchet_pub, counter, skipped);
            let next, next_ok = signal_chain_next(chain_key);
            if !next_ok { return out, false; }
            chain_key = next;
            counter += 1;
        }
        let derived, derived_ok = signal_message_material(chain_key);
        if !derived_ok { return out, false; }
        material = derived;
        have_material = true;
        let next, next_ok = signal_chain_next(chain_key);
        if !next_ok { return out, false; }
        // The chain index may have moved if skipped storage evicted a
        // chain; it cannot, chains and skipped keys are separate, but
        // re-resolve to be safe after mutation.
        chain_index = signal_receiver_chain_index(work, parsed.ratchet_pub);
        if chain_index < 0 { return out, false; }
        work.receiver_chains[chain_index].chain_key = next;
        work.receiver_chains[chain_index].counter = parsed.counter + 1;
    }
    if !have_material { return out, false; }
    let mac, mac_ok = signal_message_mac(
        material, work.remote_identity_pub, device.identity.pub,
        parsed.without_mac);
    if !mac_ok || mac != parsed.mac { return out, false; }
    let plaintext, plain_ok = aes_cbc_decrypt(
        material[..32], material[64..80], parsed.ciphertext);
    if !plain_ok { return out, false; }
    work.has_unack = false;
    session = work;
    out.append(plaintext);
    return out, true;
}

// WhatsApp pads plaintext with 1-15 repeated bytes before encryption.
fn wa_pad_message(plaintext: u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    var random: u8[1] = [0];
    if !random_bytes(random) { return out, false; }
    var pad_len = random[0] & 15;
    if pad_len == 0 { pad_len = 15; }
    out.append(plaintext);
    for i in pad_len { out.push(pad_len); }
    return out, true;
}

fn wa_unpad_message(plaintext: u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    if plaintext.len == 0 { return out, false; }
    let pad_len = plaintext[plaintext.len - 1] as i64;
    if pad_len <= 0 || pad_len > plaintext.len { return out, false; }
    for i in pad_len {
        if plaintext[plaintext.len - 1 - i] != pad_len as! u8 {
            return out, false;
        }
    }
    out.append(plaintext[..plaintext.len - pad_len]);
    return out, true;
}

// waE2E.Message with a conversation text.
fn wa_text_message_bytes(text: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    proto_field_bytes(out, 1, text);
    return out;
}

// waE2E.Message wrapping a DeviceSentMessage for our own other devices.
fn wa_device_sent_text_bytes(destination_jid: u8[:], text: u8[:]) -> u8[>..] {
    var inner: u8[>..] = [];
    proto_field_bytes(inner, 1, destination_jid);
    proto_field_bytes(inner, 2, wa_text_message_bytes(text));
    var out: u8[>..] = [];
    proto_field_bytes(out, 31, inner);
    return out;
}

// Extract text from a decrypted waE2E.Message: conversation, extended
// text, device-sent, and the future-proof wrappers (ephemeral, view
// once). Returns the text and whether any text was found.
fn wa_parse_text_message(data: u8[:]) -> u8[>..], bool {
    var current: u8[>..] = [];
    current.append(data);
    for depth in 8 {
        let start, length, ok = proto_find_bytes(current, 1);
        if ok {
            var out: u8[>..] = [];
            out.append(current[start..start + length]);
            return out, true;
        }
        let ext_start, ext_length, ext_ok = proto_find_bytes(current, 6);
        if ext_ok {
            let inner = current[ext_start..ext_start + ext_length];
            let text_start, text_length, text_ok =
                proto_find_bytes(inner, 1);
            if text_ok {
                var out: u8[>..] = [];
                out.append(inner[text_start..text_start + text_length]);
                return out, true;
            }
        }
        var unwrapped = false;
        let dsm_start, dsm_length, dsm_ok = proto_find_bytes(current, 31);
        if dsm_ok {
            let inner = current[dsm_start..dsm_start + dsm_length];
            let msg_start, msg_length, msg_ok = proto_find_bytes(inner, 2);
            if msg_ok {
                var next: u8[>..] = [];
                next.append(inner[msg_start..msg_start + msg_length]);
                current = copy(next);
                unwrapped = true;
            }
        }
        if !unwrapped {
            // FutureProofMessage wrappers: ephemeral 40, viewOnce 37/55/59.
            let wrappers: i64[4] = [40, 37, 55, 59];
            for field in wrappers {
                let wrap_start, wrap_length, wrap_ok =
                    proto_find_bytes(current, field);
                if !wrap_ok { continue; }
                let inner = current[wrap_start..wrap_start + wrap_length];
                let msg_start, msg_length, msg_ok =
                    proto_find_bytes(inner, 1);
                if msg_ok {
                    var next: u8[>..] = [];
                    next.append(inner[msg_start..msg_start + msg_length]);
                    current = copy(next);
                    unwrapped = true;
                    break;
                }
            }
        }
        if !unwrapped { break; }
    }
    var out: u8[>..] = [];
    return out, false;
}
