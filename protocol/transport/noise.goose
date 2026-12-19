import os;

namespace goose_wa;


root struct NoiseSession {
    write_key:     u8[32]  = [0; 32],
    read_key:      u8[32]  = [0; 32],
    write_counter: u32     = 0,
    read_counter:  u32     = 0,
    error:         u8[>..] = [],
}

struct NoiseHandshakeState {
    hash:    u8[32],
    salt:    u8[32],
    key:     u8[32],
    counter: u32,
}

fn noise_nonce(counter: u32) -> u8[12] {
    var nonce: u8[12] = [0; 12];
    nonce[8] = (counter >> 24) as! u8;
    nonce[9] = (counter >> 16) as! u8;
    nonce[10] = (counter >> 8) as! u8;
    nonce[11] = counter as! u8;
    return nonce;
}

fn noise_authenticate(state: NoiseHandshakeState&, data: const u8[:]) -> bool {
    var input: u8[>..] = [];
    input.append(state.hash);
    input.append(data);
    let digest, ok = signal::sha256(input);
    if !ok { return false; }
    state.hash = digest;
    return true;
}

fn noise_mix_into_key(state: NoiseHandshakeState&, data: const u8[:])
    -> bool {
    state.counter = 0;
    let keys, ok = signal::hkdf_sha256(state.salt, data, "", 64);
    if !ok { return false; }
    for i in 32 { state.salt[i] = keys[i]; state.key[i] = keys[32 + i]; }
    return true;
}

fn noise_mix_shared(state: NoiseHandshakeState&, priv: const u8[:],
                    pub: const u8[:]) -> bool {
    let secret, ok = signal::x25519(priv, pub);
    if !ok { return false; }
    return noise_mix_into_key(state, secret);
}

fn noise_encrypt(state: NoiseHandshakeState&, plaintext: const u8[:])
    -> u8[>..], bool {
    let nonce = noise_nonce(state.counter);
    state.counter += 1;
    let ciphertext, ok =
        signal::aes_gcm_encrypt(state.key, nonce, plaintext, state.hash);
    if !ok { return ciphertext, false; }
    if !noise_authenticate(state, ciphertext) { return ciphertext, false; }
    return ciphertext, true;
}

fn noise_decrypt(state: NoiseHandshakeState&, ciphertext: const u8[:])
    -> u8[>..], bool {
    let nonce = noise_nonce(state.counter);
    state.counter += 1;
    let plaintext, ok =
        signal::aes_gcm_decrypt(state.key, nonce, ciphertext, state.hash);
    if !ok { return plaintext, false; }
    if !noise_authenticate(state, ciphertext) { return plaintext, false; }
    return plaintext, true;
}

fn wa_version_string() -> u8[:] { return "2.3000.1050728964"; }

fn device_props_bytes() -> u8[>..] {
    var history: u8[>..] = [];
    signal::proto_field_varint(history, 3, 10240);
    signal::proto_field_varint(history, 4, 1);
    signal::proto_field_varint(history, 6, 1);
    signal::proto_field_varint(history, 7, 1);
    signal::proto_field_varint(history, 8, 1);
    signal::proto_field_varint(history, 9, 1);
    signal::proto_field_varint(history, 10, 1);
    signal::proto_field_varint(history, 11, 1);
    signal::proto_field_varint(history, 12, 1);
    signal::proto_field_varint(history, 13, 1);
    signal::proto_field_varint(history, 14, 1);
    signal::proto_field_varint(history, 15, 1);
    signal::proto_field_varint(history, 17, 60);
    signal::proto_field_varint(history, 19, 1);
    signal::proto_field_varint(history, 20, 1);
    var version: u8[>..] = [];
    signal::proto_field_varint(version, 1, 0);
    signal::proto_field_varint(version, 2, 1);
    signal::proto_field_varint(version, 3, 0);
    var props: u8[>..] = [];
    signal::proto_field_bytes(props, 1, "goose-wa");
    signal::proto_field_bytes(props, 2, version);
    signal::proto_field_varint(props, 3, 0);
    signal::proto_field_varint(props, 4, 0);
    signal::proto_field_bytes(props, 5, history);
    return props;
}

fn registration_payload(device: DeviceIdentity) -> u8[>..], bool {
    var app_version: u8[>..] = [];
    signal::proto_field_varint(app_version, 1, 2);
    signal::proto_field_varint(app_version, 2, 3000);
    signal::proto_field_varint(app_version, 3, 1050728964);
    var user_agent: u8[>..] = [];
    signal::proto_field_varint(user_agent, 1, 14);
    signal::proto_field_bytes(user_agent, 2, app_version);
    signal::proto_field_bytes(user_agent, 3, "000");
    signal::proto_field_bytes(user_agent, 4, "000");
    signal::proto_field_bytes(user_agent, 5, "0.1");
    signal::proto_field_bytes(user_agent, 6, "");
    signal::proto_field_bytes(user_agent, 7, "Desktop");
    signal::proto_field_bytes(user_agent, 8, "0.1");
    signal::proto_field_varint(user_agent, 10, 0);
    signal::proto_field_bytes(user_agent, 11, "en");
    signal::proto_field_bytes(user_agent, 12, "US");
    var web_info: u8[>..] = [];
    signal::proto_field_varint(web_info, 4, 0);
    let build_hash, hash_ok = signal::md5(wa_version_string());
    if !hash_ok { return [], false; }
    var reg_id: u8[4] = [0; 4];
    reg_id[0] = (device.registration_id >> 24) as! u8;
    reg_id[1] = (device.registration_id >> 16) as! u8;
    reg_id[2] = (device.registration_id >> 8) as! u8;
    reg_id[3] = device.registration_id as! u8;
    var prekey_id: u8[3] = [0; 3];
    prekey_id[0] = (device.signed_prekey_id >> 16) as! u8;
    prekey_id[1] = (device.signed_prekey_id >> 8) as! u8;
    prekey_id[2] = device.signed_prekey_id as! u8;
    var pairing: u8[>..] = [];
    signal::proto_field_bytes(pairing, 1, reg_id);
    var key_type: u8[1] = [5];
    signal::proto_field_bytes(pairing, 2, key_type);
    signal::proto_field_bytes(pairing, 3, device.identity.pub);
    signal::proto_field_bytes(pairing, 4, prekey_id);
    signal::proto_field_bytes(pairing, 5, device.signed_prekey.pub);
    signal::proto_field_bytes(pairing, 6, device.signed_prekey_sig);
    signal::proto_field_bytes(pairing, 7, build_hash);
    signal::proto_field_bytes(pairing, 8, device_props_bytes());
    var payload: u8[>..] = [];
    signal::proto_field_varint(payload, 3, 0);
    signal::proto_field_bytes(payload, 5, user_agent);
    signal::proto_field_bytes(payload, 6, web_info);
    signal::proto_field_varint(payload, 12, 1);
    signal::proto_field_varint(payload, 13, 1);
    signal::proto_field_bytes(payload, 19, pairing);
    signal::proto_field_varint(payload, 33, 0);
    return payload, true;
}

fn login_payload(device: DeviceIdentity) -> u8[>..], bool {
    var username: u64 = 0;
    for c in device.jid_user {
        if c < '0' || c > '9' { return [], false; }
        username = username * 10 + (c - '0');
    }
    var app_version: u8[>..] = [];
    signal::proto_field_varint(app_version, 1, 2);
    signal::proto_field_varint(app_version, 2, 3000);
    signal::proto_field_varint(app_version, 3, 1050728964);
    var user_agent: u8[>..] = [];
    signal::proto_field_varint(user_agent, 1, 14);
    signal::proto_field_bytes(user_agent, 2, app_version);
    signal::proto_field_bytes(user_agent, 3, "000");
    signal::proto_field_bytes(user_agent, 4, "000");
    signal::proto_field_bytes(user_agent, 5, "0.1");
    signal::proto_field_bytes(user_agent, 6, "");
    signal::proto_field_bytes(user_agent, 7, "Desktop");
    signal::proto_field_bytes(user_agent, 8, "0.1");
    signal::proto_field_varint(user_agent, 10, 0);
    signal::proto_field_bytes(user_agent, 11, "en");
    signal::proto_field_bytes(user_agent, 12, "US");
    var web_info: u8[>..] = [];
    signal::proto_field_varint(web_info, 4, 0);
    var payload: u8[>..] = [];
    signal::proto_field_varint(payload, 1, username);
    signal::proto_field_varint(payload, 3, 1);
    signal::proto_field_bytes(payload, 5, user_agent);
    signal::proto_field_bytes(payload, 6, web_info);
    signal::proto_field_varint(payload, 12, 1);
    signal::proto_field_varint(payload, 13, 1);
    signal::proto_field_varint(payload, 18, device.device_id);
    signal::proto_field_varint(payload, 24, 1);
    signal::proto_field_varint(payload, 33, 1);
    signal::proto_field_varint(payload, 41, 1);
    return payload, true;
}

fn wa_cert_pub_key() -> u8[32] {
    return [0x14, 0x23, 0x75, 0x57, 0x4d, 0x0a, 0x58, 0x71,
            0x66, 0xaa, 0xe7, 0x1e, 0xbe, 0x51, 0x64, 0x37,
            0xc4, 0xa2, 0x8b, 0x73, 0xe3, 0x69, 0x5c, 0x6c,
            0xe1, 0xf7, 0xf9, 0x54, 0x5d, 0xa8, 0xee, 0x6b];
}

fn verify_server_cert(cert: const u8[:], static_key: const u8[:]) -> bool {
    let leaf_start, leaf_len, leaf_ok = signal::proto_find_bytes(cert, 1);
    let inter_start, inter_len, inter_ok = signal::proto_find_bytes(cert, 2);
    if !leaf_ok || !inter_ok { return false; }
    let leaf = cert[leaf_start..leaf_start + leaf_len];
    let inter = cert[inter_start..inter_start + inter_len];
    let inter_details_start, inter_details_len, inter_details_ok =
        signal::proto_find_bytes(inter, 1);
    let inter_sig_start, inter_sig_len, inter_sig_ok =
        signal::proto_find_bytes(inter, 2);
    let leaf_details_start, leaf_details_len, leaf_details_ok =
        signal::proto_find_bytes(leaf, 1);
    let leaf_sig_start, leaf_sig_len, leaf_sig_ok =
        signal::proto_find_bytes(leaf, 2);
    if !inter_details_ok || !inter_sig_ok || !leaf_details_ok ||
       !leaf_sig_ok {
        return false;
    }
    if inter_sig_len != 64 || leaf_sig_len != 64 { return false; }
    let inter_details =
        inter[inter_details_start..inter_details_start + inter_details_len];
    let leaf_details =
        leaf[leaf_details_start..leaf_details_start + leaf_details_len];
    if !signal::xeddsa_verify(wa_cert_pub_key(), inter_details,
                      inter[inter_sig_start..inter_sig_start + 64]) {
        return false;
    }
    let inter_issuer, inter_issuer_ok = signal::proto_find_varint(inter_details, 2);
    if !inter_issuer_ok || inter_issuer != 0 { return false; }
    let inter_key_start, inter_key_len, inter_key_ok =
        signal::proto_find_bytes(inter_details, 3);
    if !inter_key_ok || inter_key_len != 32 { return false; }
    let inter_key = inter_details[inter_key_start..inter_key_start + 32];
    if !signal::xeddsa_verify(inter_key, leaf_details,
                      leaf[leaf_sig_start..leaf_sig_start + 64]) {
        return false;
    }
    let inter_serial, inter_serial_ok = signal::proto_find_varint(inter_details, 1);
    let leaf_issuer, leaf_issuer_ok = signal::proto_find_varint(leaf_details, 2);
    if !inter_serial_ok || !leaf_issuer_ok ||
       leaf_issuer != inter_serial {
        return false;
    }
    let leaf_key_start, leaf_key_len, leaf_key_ok =
        signal::proto_find_bytes(leaf_details, 3);
    if !leaf_key_ok || leaf_key_len != 32 { return false; }
    if leaf_details[leaf_key_start..leaf_key_start + 32] != static_key {
        return false;
    }
    let now = time_ns() / 1000000000;
    let inter_before, inter_before_ok = signal::proto_find_varint(inter_details, 4);
    let inter_after, inter_after_ok = signal::proto_find_varint(inter_details, 5);
    let leaf_before, leaf_before_ok = signal::proto_find_varint(leaf_details, 4);
    let leaf_after, leaf_after_ok = signal::proto_find_varint(leaf_details, 5);
    if !inter_before_ok || !inter_after_ok || !leaf_before_ok ||
       !leaf_after_ok {
        return false;
    }
    if now < inter_before as i64 || now > inter_after as i64 { return false; }
    if now < leaf_before as i64 || now > leaf_after as i64 { return false; }
    return true;
}

fn noise_set_error(session: NoiseSession&, message: u8[:]) {
    session.error = [];
    session.error.append(message);
}

fn noise_connect(transport: Transport&, session: NoiseSession&, device: DeviceIdentity) -> bool {
    if !transport_connect(transport, "web.whatsapp.com", "/ws/chat") {
        noise_set_error(session, transport.error);
        return false;
    }
    let ephemeral, ephemeral_ok = signal::new_key_pair();
    if !ephemeral_ok {
        noise_set_error(session, "ephemeral key generation failed");
        return false;
    }
    var state = NoiseHandshakeState {
        hash: [0; 32], salt: [0; 32], key: [0; 32], counter: 0,
    };
    var pattern: u8[>..] = [];
    pattern.append("Noise_XX_25519_AESGCM_SHA256");
    for i in 4 { pattern.push(0); }
    for i in 32 { state.hash[i] = pattern[i]; state.salt[i] = pattern[i]; }
    state.key = state.hash;
    var header: u8[>..] = [];
    header.append("WA");
    header.push(6);
    header.push(CODEC_DICT_VERSION);
    if !noise_authenticate(state, header) { return false; }
    if !noise_authenticate(state, ephemeral.pub) { return false; }
    var client_hello: u8[>..] = [];
    signal::proto_field_bytes(client_hello, 1, ephemeral.pub);
    var hello_message: u8[>..] = [];
    signal::proto_field_bytes(hello_message, 2, client_hello);
    if !transport_send_frame(transport, hello_message) {
        noise_set_error(session, "failed to send client hello");
        return false;
    }
    let response, response_ok = transport_read_frame(transport);
    if !response_ok {
        noise_set_error(session, transport.error);
        return false;
    }
    let hello_start, hello_len, hello_ok = signal::proto_find_bytes(response, 3);
    if !hello_ok {
        noise_set_error(session, "missing server hello");
        return false;
    }
    let server_hello = response[hello_start..hello_start + hello_len];
    let server_eph_start, server_eph_len, server_eph_ok =
        signal::proto_find_bytes(server_hello, 1);
    let server_static_start, server_static_len, server_static_ok =
        signal::proto_find_bytes(server_hello, 2);
    let cert_start, cert_len, cert_ok = signal::proto_find_bytes(server_hello, 3);
    if !server_eph_ok || server_eph_len != 32 || !server_static_ok ||
       !cert_ok {
        noise_set_error(session, "incomplete server hello");
        return false;
    }
    let server_ephemeral =
        server_hello[server_eph_start..server_eph_start + 32];
    if !noise_authenticate(state, server_ephemeral) { return false; }
    if !noise_mix_shared(state, ephemeral.priv, server_ephemeral) {
        noise_set_error(session, "failed to mix server ephemeral");
        return false;
    }
    let static_plain, static_ok = noise_decrypt(
        state, server_hello[server_static_start..
                            server_static_start + server_static_len]);
    if !static_ok || static_plain.len != 32 {
        noise_set_error(session, "failed to decrypt server static");
        return false;
    }
    if !noise_mix_shared(state, ephemeral.priv, static_plain) {
        noise_set_error(session, "failed to mix server static");
        return false;
    }
    let cert_plain, cert_plain_ok = noise_decrypt(
        state, server_hello[cert_start..cert_start + cert_len]);
    if !cert_plain_ok {
        noise_set_error(session, "failed to decrypt server certificate");
        return false;
    }
    if !verify_server_cert(cert_plain, static_plain) {
        noise_set_error(session, "server certificate verification failed");
        return false;
    }
    let encrypted_noise_pub, encrypted_noise_ok =
        noise_encrypt(state, device.noise.pub);
    if !encrypted_noise_ok { return false; }
    if !noise_mix_shared(state, device.noise.priv, server_ephemeral) {
        noise_set_error(session, "failed to mix noise key");
        return false;
    }
    var payload: u8[>..] = [];
    var payload_ok = false;
    if device.jid_user.len > 0 {
        payload, payload_ok = login_payload(device);
    } else {
        payload, payload_ok = registration_payload(device);
    }
    if !payload_ok {
        noise_set_error(session, "failed to build client payload");
        return false;
    }
    let encrypted_payload, encrypted_payload_ok =
        noise_encrypt(state, payload);
    if !encrypted_payload_ok { return false; }
    var client_finish: u8[>..] = [];
    signal::proto_field_bytes(client_finish, 1, encrypted_noise_pub);
    signal::proto_field_bytes(client_finish, 2, encrypted_payload);
    var finish_message: u8[>..] = [];
    signal::proto_field_bytes(finish_message, 4, client_finish);
    if !transport_send_frame(transport, finish_message) {
        noise_set_error(session, "failed to send client finish");
        return false;
    }
    let keys, keys_ok = signal::hkdf_sha256(state.salt, "", "", 64);
    if !keys_ok { return false; }
    for i in 32 {
        session.write_key[i] = keys[i];
        session.read_key[i] = keys[32 + i];
    }
    session.write_counter = 0;
    session.read_counter = 0;
    return true;
}

fn noise_send(transport: Transport&, session: NoiseSession&, plaintext: const u8[:]) -> bool {
    let nonce = noise_nonce(session.write_counter);
    session.write_counter += 1;
    let ciphertext, ok =
        signal::aes_gcm_encrypt(session.write_key, nonce, plaintext, "");
    if !ok { return false; }
    return transport_send_frame(transport, ciphertext);
}

fn noise_receive_timeout(transport: Transport&, session: NoiseSession&,
                         timeout_ms: i64) -> u8[>..], i64 {
    let frame, status = transport_read_frame_timeout(transport, timeout_ms);
    if status != 1 {
        if status < 0 { noise_set_error(session, transport.error); }
        return frame, status;
    }
    let nonce = noise_nonce(session.read_counter);
    session.read_counter += 1;
    let plaintext, ok =
        signal::aes_gcm_decrypt(session.read_key, nonce, frame, "");
    if !ok {
        noise_set_error(session, "failed to decrypt incoming frame");
        return plaintext, -1;
    }
    return plaintext, 1;
}

fn noise_receive(transport: Transport&, session: NoiseSession&) -> u8[>..], bool {
    let frame, status = noise_receive_timeout(transport, session, -1);
    return frame, status == 1;
}

fn noise_close(transport: Transport&) {
    transport_close(transport);
}
