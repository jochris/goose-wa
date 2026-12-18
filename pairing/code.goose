import os;

namespace goose_wa;

// Phone-number pairing (link code), following whatsmeow's pair-code.go:
// companion_hello IQ, then a notification carrying the primary device's
// wrapped ephemeral key, answered with companion_finish.

root struct PairingState {
    ephemeral:    KeyPair = KeyPair { priv: [0; 32], pub: [0; 32] },
    linking_code: u8[>..] = [],
    pairing_ref:  u8[>..] = [],
    phone:        u8[>..] = [],
    active:       bool    = false,
}

fn linking_base32_encode(data: const u8[:]) -> u8[>..] {
    let alphabet = "123456789ABCDEFGHJKLMNPQRSTVWXYZ";
    var out:    u8[>..] = [];
    var buffer: u32     = 0;
    var bits:   i64     = 0;
    for byte in data {
        buffer = (buffer << 8) | (byte as u32);
        bits += 8;
        while bits >= 5 {
            bits -= 5;
            out.push(alphabet[((buffer >> bits) & 31) as i64]);
        }
    }
    if bits > 0 {
        out.push(alphabet[((buffer << (5 - bits)) & 31) as i64]);
    }
    return out;
}

fn iq_node(id: u8[:], xmlns: u8[:], query_type: u8[:],
           tree: BinaryNodeTree&) -> i64 {
    let root = binary_node_add(tree, -1, "iq");
    if root < 0 { return -1; }
    binary_node_add_attribute(tree, root, "id", id);
    binary_node_add_attribute(tree, root, "xmlns", xmlns);
    binary_node_add_attribute(tree, root, "type", query_type);
    binary_node_add_jid_attribute_components(
        tree, root, "to", "", "s.whatsapp.net", 0, 0, 0);
    return root;
}

// Acknowledge a pair-device IQ the way whatsmeow does: an empty iq
// result carrying the request id back to the server.
fn ack_pair_device(transport: Transport&, session: NoiseSession&,
                   tree: BinaryNodeTree&) -> bool {
    let id, id_ok = node_attribute(tree, 0, "id");
    if !id_ok { return false; }
    var pong = BinaryNodeTree {};
    let root = binary_node_add(pong, -1, "iq");
    binary_node_add_jid_attribute_components(
        pong, root, "to", "", "s.whatsapp.net", 0, 0, 0);
    binary_node_add_attribute(pong, root, "id", id);
    binary_node_add_attribute(pong, root, "type", "result");
    return send_node(transport, session, pong);
}

fn send_node(transport: Transport&, session: NoiseSession&, tree: BinaryNodeTree&) -> bool {
    let encoded, ok = codec_encode_nodes(tree);
    if !ok { return false; }
    var framed: u8[>..] = [];
    framed.push(0);
    framed.append(encoded);
    return noise_send(transport, session, framed);
}

// Receive and decode one binary node. The first byte is a flags byte
// (bit 1 = compressed, not expected from the server here).
fn receive_node(transport: Transport&, session: NoiseSession&, tree: BinaryNodeTree&) -> bool {
    let frame, frame_ok = noise_receive(transport, session);
    if !frame_ok { return false; }
    if frame.len < 2 { return false; }
    if (frame[0] & 2) != 0 {
        noise_set_error(session, "compressed frame not supported");
        return false;
    }
    let end, decode_ok = codec_decode_nodes(frame, 1, tree);
    if !decode_ok || end != frame.len {
        noise_set_error(session, "failed to decode binary node");
        return false;
    }
    return true;
}

// Ask the server for a pairing code for phone (international format,
// digits only). Returns the formatted XXXX-XXXX code.
fn pair_phone(transport: Transport&, session: NoiseSession&, device: DeviceIdentity,
              pairing: PairingState&, phone: u8[:],
              show_push_notification: bool, display_name: u8[:])
    -> u8[>..], bool {
    var digits: u8[>..] = [];
    for c in phone {
        if c >= '0' && c <= '9' { digits.push(c); }
    }
    if digits.len <= 6 || digits[0] == '0' {
        noise_set_error(session, "phone number must be international");
        return [], false;
    }
    let ephemeral, ephemeral_ok = new_key_pair();
    if !ephemeral_ok { return [], false; }
    var salt:       u8[32] = [0; 32];
    var iv:         u8[16] = [0; 16];
    var code_bytes: u8[5]  = [0; 5];
    if !random_bytes(salt) || !random_bytes(iv) ||
       !random_bytes(code_bytes) {
        return [], false;
    }
    let linking_code = linking_base32_encode(code_bytes);
    let link_key, link_key_ok = pbkdf2_sha256(linking_code, salt, 131072);
    if !link_key_ok { return [], false; }
    let encrypted_pub, encrypted_ok =
        aes_ctr_xor(link_key, iv, ephemeral.pub);
    if !encrypted_ok { return [], false; }
    var wrapped: u8[>..] = [];
    wrapped.append(salt);
    wrapped.append(iv);
    wrapped.append(encrypted_pub);
    var tree = BinaryNodeTree {};
    let root = iq_node("goose-pair-1", "md", "set", tree);
    if root < 0 { return [], false; }
    let reg = binary_node_add(tree, root, "link_code_companion_reg");
    binary_node_add_jid_attribute_components(
        tree, reg, "jid", digits, "s.whatsapp.net", 0, 0, 0);
    binary_node_add_attribute(tree, reg, "stage", "companion_hello");
    binary_node_add_attribute(
        tree, reg, "should_show_push_notification",
        if show_push_notification { "true" } else { "false" });
    let wrapped_node = binary_node_add(
        tree, reg, "link_code_pairing_wrapped_companion_ephemeral_pub");
    binary_node_set_content(tree, wrapped_node, wrapped);
    let auth_node = binary_node_add(
        tree, reg, "companion_server_auth_key_pub");
    binary_node_set_content(tree, auth_node, device.noise.pub);
    let platform_node = binary_node_add(tree, reg, "companion_platform_id");
    binary_node_set_content(tree, platform_node, "1");
    let display_node = binary_node_add(
        tree, reg, "companion_platform_display");
    binary_node_set_content(tree, display_node, display_name);
    let nonce_node = binary_node_add(tree, reg, "link_code_pairing_nonce");
    var nonce: u8[1] = [0];
    binary_node_set_content(tree, nonce_node, nonce);
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send companion_hello");
        return [], false;
    }
    // Read nodes until the IQ result for our request arrives; pair-device
    // and other notifications may come first.
    for attempt in 32 {
        var response = BinaryNodeTree {};
        if !receive_node(transport, session, response) { return [], false; }
        print("recv: ", node_describe(response, 0));
        if node_child(response, 0, "pair-device") >= 0 {
            ack_pair_device(transport, session, response);
            continue;
        }
        let id, id_ok = node_attribute(response, 0, "id");
        if node_tag(response, 0) != "iq" || !id_ok || id != "goose-pair-1" {
            continue;
        }
        let result_type, type_ok = node_attribute(response, 0, "type");
        if type_ok && result_type == "error" {
            noise_set_error(session, "companion_hello rejected by server");
            return [], false;
        }
        let reg_node = node_child(response, 0, "link_code_companion_reg");
        if reg_node < 0 { continue; }
        let ref_node = node_child(response, reg_node, "link_code_pairing_ref");
        if ref_node < 0 { continue; }
        let ref, ref_ok = node_content(response, ref_node);
        if !ref_ok { continue; }
        pairing.ephemeral = ephemeral;
        pairing.linking_code = copy(linking_code);
        pairing.pairing_ref = copy(ref);
        pairing.phone = copy(digits);
        pairing.active = true;
        var formatted: u8[>..] = [];
        formatted.append(linking_code[..4]);
        formatted.append("-");
        formatted.append(linking_code[4..]);
        return formatted, true;
    }
    noise_set_error(session, "no pairing ref in server response");
    return [], false;
}

// Handle the code-pair notification: unwrap the primary ephemeral key,
// send the wrapped key bundle, and derive the adv secret.
fn handle_code_pair_notification(transport: Transport&, session: NoiseSession&,
                                 device:  DeviceIdentity&,
                                 pairing: PairingState&,
                                 tree: BinaryNodeTree&) -> bool {
    let reg = node_child(tree, 0, "link_code_companion_reg");
    if reg < 0 { return false; }
    let ref_node = node_child(tree, reg, "link_code_pairing_ref");
    let wrapped_node = node_child(
        tree, reg, "link_code_pairing_wrapped_primary_ephemeral_pub");
    let identity_node = node_child(tree, reg, "primary_identity_pub");
    if ref_node < 0 || wrapped_node < 0 || identity_node < 0 {
        return false;
    }
    let ref, ref_ok = node_content(tree, ref_node);
    let wrapped, wrapped_ok = node_content(tree, wrapped_node);
    let primary_identity, identity_ok = node_content(tree, identity_node);
    if !ref_ok || !wrapped_ok || !identity_ok { return false; }
    if ref != pairing.pairing_ref {
        noise_set_error(session, "pairing ref mismatch");
        return false;
    }
    if wrapped.len < 80 || primary_identity.len != 32 { return false; }
    let link_key, link_key_ok = pbkdf2_sha256(
        pairing.linking_code, wrapped[..32], 131072);
    if !link_key_ok { return false; }
    let primary_ephemeral, primary_ok =
        aes_ctr_xor(link_key, wrapped[32..48], wrapped[48..80]);
    if !primary_ok { return false; }
    let shared, shared_ok =
        x25519(pairing.ephemeral.priv, primary_ephemeral);
    if !shared_ok { return false; }
    var adv_random:   u8[32] = [0; 32];
    var bundle_salt:  u8[32] = [0; 32];
    var bundle_nonce: u8[12] = [0; 12];
    if !random_bytes(adv_random) || !random_bytes(bundle_salt) ||
       !random_bytes(bundle_nonce) {
        return false;
    }
    let bundle_key, bundle_key_ok = hkdf_sha256(
        bundle_salt, shared,
        "link_code_pairing_key_bundle_encryption_key", 32);
    if !bundle_key_ok { return false; }
    var bundle_plain: u8[>..] = [];
    bundle_plain.append(device.identity.pub);
    bundle_plain.append(primary_identity);
    bundle_plain.append(adv_random);
    let bundle_cipher, bundle_cipher_ok =
        aes_gcm_encrypt(bundle_key, bundle_nonce, bundle_plain, "");
    if !bundle_cipher_ok { return false; }
    var wrapped_bundle: u8[>..] = [];
    wrapped_bundle.append(bundle_salt);
    wrapped_bundle.append(bundle_nonce);
    wrapped_bundle.append(bundle_cipher);
    let identity_shared, identity_shared_ok =
        x25519(device.identity.priv, primary_identity);
    if !identity_shared_ok { return false; }
    var adv_input: u8[>..] = [];
    adv_input.append(shared);
    adv_input.append(identity_shared);
    adv_input.append(adv_random);
    let adv_secret, adv_ok = hkdf_sha256("", adv_input, "adv_secret", 32);
    if !adv_ok { return false; }
    for i in 32 { device.adv_secret[i] = adv_secret[i]; }
    var out_tree = BinaryNodeTree {};
    let root = iq_node("goose-pair-2", "md", "set", out_tree);
    let out_reg = binary_node_add(out_tree, root, "link_code_companion_reg");
    binary_node_add_jid_attribute_components(
        out_tree, out_reg, "jid", pairing.phone, "s.whatsapp.net", 0, 0, 0);
    binary_node_add_attribute(out_tree, out_reg, "stage", "companion_finish");
    let bundle_node = binary_node_add(
        out_tree, out_reg, "link_code_pairing_wrapped_key_bundle");
    binary_node_set_content(out_tree, bundle_node, wrapped_bundle);
    let identity_out = binary_node_add(
        out_tree, out_reg, "companion_identity_public");
    binary_node_set_content(out_tree, identity_out, device.identity.pub);
    let ref_out = binary_node_add(
        out_tree, out_reg, "link_code_pairing_ref");
    binary_node_set_content(out_tree, ref_out, ref);
    return send_node(transport, session, out_tree);
}

// Send a pair error IQ, following whatsmeow's sendPairError.
fn send_pair_error(transport: Transport&, session: NoiseSession&,
                   id: u8[:], code: u8[:], text: u8[:]) -> bool {
    var tree = BinaryNodeTree {};
    let root = binary_node_add(tree, -1, "iq");
    binary_node_add_jid_attribute_components(
        tree, root, "to", "", "s.whatsapp.net", 0, 0, 0);
    binary_node_add_attribute(tree, root, "id", id);
    binary_node_add_attribute(tree, root, "type", "error");
    let error_node = binary_node_add(tree, root, "error");
    binary_node_add_attribute(tree, error_node, "code", code);
    binary_node_add_attribute(tree, error_node, "text", text);
    return send_node(transport, session, tree);
}

// Handle pair-success, following whatsmeow's handlePair: verify the
// device-identity HMAC against the adv secret and the account
// signature, sign it with our identity key, store the assigned JID
// and device id on the device, and confirm with pair-device-sign.
// Without this confirmation the phone stays on its loading screen
// and the server never finishes linking. The caller persists the
// device and reconnects; the server then expects a login payload.
fn handle_pair_success(transport: Transport&, session: NoiseSession&,
                       device: DeviceIdentity&,
                       tree: BinaryNodeTree&) -> bool {
    let req_id, req_id_ok = node_attribute(tree, 0, "id");
    let pair_success = node_child(tree, 0, "pair-success");
    if !req_id_ok || pair_success < 0 { return false; }
    let identity_node = node_child(tree, pair_success, "device-identity");
    let device_node = node_child(tree, pair_success, "device");
    if identity_node < 0 || device_node < 0 { return false; }
    let container, container_ok = node_content(tree, identity_node);
    let jid_user, jid_server, jid_device, jid_ok =
        node_jid_attribute(tree, device_node, "jid");
    if !container_ok || !jid_ok || jid_user.len == 0 { return false; }
    // ADVSignedDeviceIdentityHMAC: details=1, HMAC=2, accountType=3.
    let details_start, details_len, details_ok =
        proto_find_bytes(container, 1);
    let hmac_start, hmac_len, hmac_ok = proto_find_bytes(container, 2);
    if !details_ok || !hmac_ok || hmac_len != 32 {
        send_pair_error(transport, session, req_id, "500", "internal-error");
        noise_set_error(session, "pair-success identity container invalid");
        return false;
    }
    let signed_identity =
        container[details_start..details_start + details_len];
    let account_type, account_type_ok = proto_find_varint(container, 3);
    var hmac_input: u8[>..] = [];
    if account_type_ok && account_type == 1 {
        // ADVEncryptionType_HOSTED prefix.
        hmac_input.push(6);
        hmac_input.push(5);
    }
    hmac_input.append(signed_identity);
    let expected_hmac, expected_ok =
        hmac_sha256(device.adv_secret, hmac_input);
    if !expected_ok ||
       expected_hmac != container[hmac_start..hmac_start + 32] {
        send_pair_error(transport, session, req_id, "401", "hmac-mismatch");
        noise_set_error(session, "pair-success HMAC mismatch");
        return false;
    }
    // ADVSignedDeviceIdentity: details=1, accountSignatureKey=2,
    // accountSignature=3, deviceSignature=4.
    let inner_start, inner_len, inner_ok =
        proto_find_bytes(signed_identity, 1);
    let account_key_start, account_key_len, account_key_ok =
        proto_find_bytes(signed_identity, 2);
    let account_sig_start, account_sig_len, account_sig_ok =
        proto_find_bytes(signed_identity, 3);
    if !inner_ok || !account_key_ok || account_key_len != 32 ||
       !account_sig_ok || account_sig_len != 64 {
        send_pair_error(transport, session, req_id, "500", "internal-error");
        noise_set_error(session, "pair-success signed identity invalid");
        return false;
    }
    let inner = signed_identity[inner_start..inner_start + inner_len];
    let account_key =
        signed_identity[account_key_start..account_key_start + 32];
    // ADVDeviceIdentity: rawID=1, timestamp=2, keyIndex=3,
    // accountType=4, deviceType=5. Hosted is 1.
    let key_index, key_index_ok = proto_find_varint(inner, 3);
    let device_type, device_type_ok = proto_find_varint(inner, 5);
    let hosted = device_type_ok && device_type == 1;
    var account_message: u8[>..] = [];
    account_message.push(6);
    account_message.push(if hosted { 5 } else { 0 });
    account_message.append(inner);
    account_message.append(device.identity.pub);
    if !xeddsa_verify(account_key, account_message,
                      signed_identity[account_sig_start..
                                      account_sig_start + 64]) {
        send_pair_error(
            transport, session, req_id, "401", "signature-mismatch");
        noise_set_error(session, "pair-success account signature mismatch");
        return false;
    }
    var device_message: u8[>..] = [];
    device_message.push(6);
    device_message.push(if hosted { 6 } else { 1 });
    device_message.append(inner);
    device_message.append(device.identity.pub);
    device_message.append(account_key);
    let device_sig, device_sig_ok =
        xeddsa_sign(device.identity.priv, device_message);
    if !device_sig_ok { return false; }
    // Self-signed identity: same details and account signature, our
    // device signature, account signature key dropped.
    var self_signed: u8[>..] = [];
    proto_field_bytes(self_signed, 1, inner);
    proto_field_bytes(
        self_signed, 3,
        signed_identity[account_sig_start..account_sig_start + 64]);
    proto_field_bytes(self_signed, 4, device_sig);
    // The stored account identity keeps the account signature key, the
    // way whatsmeow stores Store.Account for device-identity nodes on
    // prekey message stanzas.
    var account_identity: u8[>..] = [];
    proto_field_bytes(account_identity, 1, inner);
    proto_field_bytes(account_identity, 2, account_key);
    proto_field_bytes(
        account_identity, 3,
        signed_identity[account_sig_start..account_sig_start + 64]);
    proto_field_bytes(account_identity, 4, device_sig);
    device.jid_user = jid_user;
    device.device_id = jid_device;
    if account_identity.len <= 512 {
        device.account_identity = account_identity;
    }
    let lid_user, lid_server, lid_device, lid_ok =
        node_jid_attribute(tree, device_node, "lid");
    if lid_ok && lid_user.len > 0 && lid_user.len <= 32 {
        device.lid_user = lid_user;
    }
    var out_tree = BinaryNodeTree {};
    let root = binary_node_add(out_tree, -1, "iq");
    binary_node_add_jid_attribute_components(
        out_tree, root, "to", "", "s.whatsapp.net", 0, 0, 0);
    binary_node_add_attribute(out_tree, root, "type", "result");
    binary_node_add_attribute(out_tree, root, "id", req_id);
    let sign_node = binary_node_add(out_tree, root, "pair-device-sign");
    let out_identity = binary_node_add(out_tree, sign_node, "device-identity");
    var key_index_text: u8[>..] = [];
    format(key_index_text, if key_index_ok { key_index as i64 } else { 0 });
    binary_node_add_attribute(
        out_tree, out_identity, "key-index", key_index_text);
    binary_node_set_content(out_tree, out_identity, self_signed);
    if !send_node(transport, session, out_tree) {
        noise_set_error(session, "failed to send pair-device-sign");
        return false;
    }
    return true;
}
