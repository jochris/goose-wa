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
