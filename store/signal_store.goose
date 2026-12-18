import os;

namespace goose_wa;

// Persistent Signal store: sessions, one-time prekeys, privacy
// tokens, and group sender keys in a flat binary file next to the
// device identity. Version 1 files (no sender-key section) still
// load; saving always writes version 2. Layout:
//   magic "GWSG" | version u8 | next_prekey_id u32be
//   prekey_count u16be | { id u32be, uploaded u8, priv 32 }*
//   token_count u16be | { user_len u8, user, server_len u8, server,
//                         token_len u16be, token, timestamp i64be }*
//   session_count u16be | { address_len u8, address, device u16be,
//     root 32, sender_ratchet_priv 32, sender_chain 32,
//     sender_counter u32be, previous_counter u32be,
//     receiver_count u8, { ratchet_pub 32, chain 32, counter u32be }*,
//     skipped_count u8, { ratchet_pub 32, counter u32be, material 80 }*,
//     remote_identity 32, remote_registration u32be, flags u8,
//     unack_prekey u32be, unack_signed_prekey u32be, unack_base 32,
//     sender_base 32 }*
//   sender_key_count u16be | { group_len u8, group,
//     address_len u8, address, device u16be, state_count u8,
//     { key_id u32be, iteration u32be, chain 32, signing_priv 32,
//       signing_pub 32, flags u8, skipped_count u8,
//       { iteration u32be, seed 32 }* }* }*        (version 2 only)
// Public keys are derived from private keys on load.

fn store_push_u16(out: u8[>..]&, value: i64) {
    out.push((value >> 8) as! u8);
    out.push(value as! u8);
}

fn store_push_u32(out: u8[>..]&, value: u32) {
    out.push((value >> 24) as! u8);
    out.push((value >> 16) as! u8);
    out.push((value >> 8) as! u8);
    out.push(value as! u8);
}

fn store_push_i64(out: u8[>..]&, value: i64) {
    for shift in 8 {
        out.push((value >> (56 - shift * 8)) as! u8);
    }
}

fn signal_store_bytes(store: SignalStore&) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("GWSG");
    out.push(2);
    store_push_u32(out, store.next_prekey_id);
    store_push_u16(out, store.prekeys.len);
    for prekey in store.prekeys {
        store_push_u32(out, prekey.id);
        out.push(if prekey.uploaded { 1 } else { 0 });
        out.append(prekey.key_pair.priv);
    }
    store_push_u16(out, store.privacy_tokens.len);
    for entry in store.privacy_tokens {
        out.push(entry.user.len as! u8);
        out.append(entry.user);
        out.push(entry.server.len as! u8);
        out.append(entry.server);
        store_push_u16(out, entry.token.len);
        out.append(entry.token);
        store_push_i64(out, entry.timestamp);
    }
    store_push_u16(out, store.sessions.len);
    for session in store.sessions {
        out.push(session.address.len as! u8);
        out.append(session.address);
        store_push_u16(out, session.device);
        out.append(session.root_key);
        out.append(session.sender_ratchet.priv);
        out.append(session.sender_chain_key);
        store_push_u32(out, session.sender_counter);
        store_push_u32(out, session.previous_counter);
        out.push(session.receiver_chain_count as! u8);
        for i in session.receiver_chain_count {
            out.append(session.receiver_chains[i].ratchet_pub);
            out.append(session.receiver_chains[i].chain_key);
            store_push_u32(out, session.receiver_chains[i].counter);
        }
        out.push(session.skipped_count as! u8);
        for i in session.skipped_count {
            out.append(session.skipped[i].ratchet_pub);
            store_push_u32(out, session.skipped[i].counter);
            out.append(session.skipped[i].material);
        }
        out.append(session.remote_identity_pub);
        store_push_u32(out, session.remote_registration_id);
        var flags: u8 = 0;
        if session.established { flags = flags | 1; }
        if session.has_unack { flags = flags | 2; }
        if session.unack_has_prekey { flags = flags | 4; }
        out.push(flags);
        store_push_u32(out, session.unack_prekey_id);
        store_push_u32(out, session.unack_signed_prekey_id);
        out.append(session.unack_base_pub);
        out.append(session.sender_base_pub);
    }
    store_push_u16(out, store.sender_keys.len);
    for record in store.sender_keys {
        out.push(record.group.len as! u8);
        out.append(record.group);
        out.push(record.sender_address.len as! u8);
        out.append(record.sender_address);
        store_push_u16(out, record.sender_device);
        out.push(record.state_count as! u8);
        for i in record.state_count {
            let state = record.states[i];
            store_push_u32(out, state.key_id);
            store_push_u32(out, state.iteration);
            out.append(state.chain_key);
            out.append(state.signing_priv);
            out.append(state.signing_pub);
            out.push(if state.has_signing_priv { 1 } else { 0 });
            out.push(state.skipped_count as! u8);
            for j in state.skipped_count {
                store_push_u32(out, state.skipped[j].iteration);
                out.append(state.skipped[j].seed);
            }
        }
    }
    return out;
}

struct StoreReader {
    cursor: i64,
    ok:     bool,
    data:   u8[>..],
}

fn store_read_bytes(reader: StoreReader&, count: i64) -> u8[>..] {
    var out: u8[>..] = [];
    if !reader.ok || count < 0 ||
       reader.cursor + count > reader.data.len {
        reader.ok = false;
        return out;
    }
    out.append(reader.data[reader.cursor..reader.cursor + count]);
    reader.cursor += count;
    return out;
}

fn store_read_u8(reader: StoreReader&) -> i64 {
    let bytes = store_read_bytes(reader, 1);
    if !reader.ok { return 0; }
    return bytes[0];
}

fn store_read_u16(reader: StoreReader&) -> i64 {
    let bytes = store_read_bytes(reader, 2);
    if !reader.ok { return 0; }
    return ((bytes[0] as i64) << 8) | (bytes[1] as i64);
}

fn store_read_u32(reader: StoreReader&) -> u32 {
    let bytes = store_read_bytes(reader, 4);
    if !reader.ok { return 0; }
    return ((bytes[0] as u32) << 24) | ((bytes[1] as u32) << 16) |
           ((bytes[2] as u32) << 8) | (bytes[3] as u32);
}

fn store_read_i64(reader: StoreReader&) -> i64 {
    let bytes = store_read_bytes(reader, 8);
    if !reader.ok { return 0; }
    var value: i64 = 0;
    for i in 8 { value = (value << 8) | (bytes[i] as i64); }
    return value;
}

fn store_read_key32(reader: StoreReader&) -> u8[32] {
    var key: u8[32] = [0; 32];
    let bytes = store_read_bytes(reader, 32);
    if reader.ok {
        for i in 32 { key[i] = bytes[i]; }
    }
    return key;
}

fn signal_store_from_bytes(data: u8[:], store: SignalStore&) -> bool {
    var reader = StoreReader { data: [], cursor: 0, ok: true };
    reader.data.append(data);
    let magic = store_read_bytes(reader, 4);
    let version = store_read_u8(reader);
    if !reader.ok || magic != "GWSG" ||
       (version != 1 && version != 2) {
        return false;
    }
    store.next_prekey_id = store_read_u32(reader);
    if store.next_prekey_id == 0 { store.next_prekey_id = 1; }
    let prekey_count = store_read_u16(reader);
    for i in prekey_count {
        let id = store_read_u32(reader);
        let uploaded = store_read_u8(reader) != 0;
        let priv = store_read_bytes(reader, 32);
        if !reader.ok { return false; }
        let key_pair, key_ok = key_pair_from_private(priv);
        if !key_ok { return false; }
        store.prekeys.push(OneTimePreKey {
            id: id, key_pair: key_pair, uploaded: uploaded,
        });
    }
    let token_count = store_read_u16(reader);
    for i in token_count {
        let user = store_read_bytes(reader, store_read_u8(reader));
        let server = store_read_bytes(reader, store_read_u8(reader));
        let token = store_read_bytes(reader, store_read_u16(reader));
        let timestamp = store_read_i64(reader);
        if !reader.ok || user.len > 64 || server.len > 64 ||
           token.len > 256 {
            return false;
        }
        store.privacy_tokens.push(PrivacyToken {
            user:      user, server: server, token: token,
            timestamp: timestamp,
        });
    }
    let session_count = store_read_u16(reader);
    for i in session_count {
        let address = store_read_bytes(reader, store_read_u8(reader));
        let device = store_read_u16(reader);
        if !reader.ok || address.len > 80 { return false; }
        var session = empty_signal_session(address, device as u16);
        session.root_key = store_read_key32(reader);
        let ratchet_priv = store_read_bytes(reader, 32);
        session.sender_chain_key = store_read_key32(reader);
        session.sender_counter = store_read_u32(reader);
        session.previous_counter = store_read_u32(reader);
        let receiver_count = store_read_u8(reader);
        if receiver_count > 8 { return false; }
        for chain_index in receiver_count {
            let ratchet_pub = store_read_key32(reader);
            let chain_key = store_read_key32(reader);
            let counter = store_read_u32(reader);
            if !reader.ok { return false; }
            signal_add_receiver_chain(session, ratchet_pub, chain_key);
            let slot = signal_receiver_chain_index(session, ratchet_pub);
            if slot >= 0 {
                session.receiver_chains[slot].counter = counter;
            }
        }
        let skipped_count = store_read_u8(reader);
        if skipped_count > 64 { return false; }
        for skipped_index in skipped_count {
            let ratchet_pub = store_read_key32(reader);
            let counter = store_read_u32(reader);
            let material = store_read_bytes(reader, 80);
            if !reader.ok { return false; }
            signal_store_skipped(session, ratchet_pub, counter, material);
        }
        session.remote_identity_pub = store_read_key32(reader);
        session.remote_registration_id = store_read_u32(reader);
        let flags = store_read_u8(reader);
        session.established = (flags & 1) != 0;
        session.has_unack = (flags & 2) != 0;
        session.unack_has_prekey = (flags & 4) != 0;
        session.unack_prekey_id = store_read_u32(reader);
        session.unack_signed_prekey_id = store_read_u32(reader);
        session.unack_base_pub = store_read_key32(reader);
        session.sender_base_pub = store_read_key32(reader);
        if !reader.ok { return false; }
        let ratchet, ratchet_ok = key_pair_from_private(ratchet_priv);
        if !ratchet_ok { return false; }
        session.sender_ratchet = ratchet;
        store.sessions.push(session);
    }
    if version == 2 {
        let record_count = store_read_u16(reader);
        for i in record_count {
            let group = store_read_bytes(reader, store_read_u8(reader));
            let address = store_read_bytes(reader, store_read_u8(reader));
            let device = store_read_u16(reader);
            let state_count = store_read_u8(reader);
            if !reader.ok || group.len > 80 || address.len > 80 ||
               state_count > 5 {
                return false;
            }
            var record = SenderKeyRecord {
                group:          group,
                sender_address: address,
                sender_device:  device as u16,
                states:         [empty_sender_key_state(); 5],
                state_count:    state_count,
            };
            for state_index in state_count {
                var state = empty_sender_key_state();
                state.key_id = store_read_u32(reader);
                state.iteration = store_read_u32(reader);
                state.chain_key = store_read_key32(reader);
                state.signing_priv = store_read_key32(reader);
                state.signing_pub = store_read_key32(reader);
                state.has_signing_priv = store_read_u8(reader) != 0;
                let skipped_count = store_read_u8(reader);
                if !reader.ok || skipped_count > 64 { return false; }
                for skipped_index in skipped_count {
                    let iteration = store_read_u32(reader);
                    let seed = store_read_bytes(reader, 32);
                    if !reader.ok { return false; }
                    sender_key_store_skipped(state, iteration, seed);
                }
                record.states[state_index] = state;
            }
            store.sender_keys.push(record);
        }
    }
    return reader.ok && reader.cursor == reader.data.len;
}

fn save_signal_store(path: u8[:], store: SignalStore&) -> bool {
    return write_file_atomic(path, signal_store_bytes(store));
}

fn load_signal_store(path: u8[:], store: SignalStore&) -> bool {
    var data: u8[>..] = [];
    if !read_file(path, data) { return false; }
    return signal_store_from_bytes(data, store);
}

// Load the store at path when it exists; a missing file is a fresh
// store, a corrupt one is an error the caller should surface.
fn load_or_create_signal_store(path: u8[:], store: SignalStore&) -> bool {
    var data: u8[>..] = [];
    if !read_file(path, data) { return true; }
    return signal_store_from_bytes(data, store);
}
