import std;

namespace goose_wa;

// Prekey upload and bundle fetching over the encrypt IQ namespace,
// following whatsmeow's prekeys.go.

let WANTED_PREKEY_COUNT: i64 = 50;
let MIN_PREKEY_COUNT: i64    = 5;

fn prekey_id_bytes(id: u32) -> u8[3] {
    return [(id >> 16) as! u8, (id >> 8) as! u8, id as! u8];
}

fn add_prekey_node(tree: BinaryNodeTree&, parent: i64, tag: u8[:],
                   id: u32, pub: u8[:], signature: u8[:]) {
    let node = binary_node_add(tree, parent, tag);
    let id_node = binary_node_add(tree, node, "id");
    binary_node_set_content(tree, id_node, prekey_id_bytes(id));
    let value_node = binary_node_add(tree, node, "value");
    binary_node_set_content(tree, value_node, pub);
    if signature.len > 0 {
        let signature_node = binary_node_add(tree, node, "signature");
        binary_node_set_content(tree, signature_node, signature);
    }
}

fn get_server_prekey_count(transport: Transport&, session: NoiseSession&,
                           pending: PendingNodes&, ids: RequestIds&)
    -> i64, bool {
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "encrypt", "get", request);
    if root < 0 { return 0, false; }
    binary_node_add(request, root, "count");
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return 0, false;
    }
    if iq_is_error(response) { return 0, false; }
    let count_node = node_child(response, 0, "count");
    if count_node < 0 { return 0, false; }
    let value, value_ok = node_attribute(response, count_node, "value");
    if !value_ok { return 0, false; }
    let count, count_ok = parse_int(value);
    return count, count_ok;
}

// Upload a batch of one-time prekeys plus the signed prekey. The batch
// is generated (and must be persisted by the caller) before sending, so
// a crash cannot leave the server holding keys we no longer have.
fn upload_prekeys(transport: Transport&, session: NoiseSession&,
                  pending: PendingNodes&, ids: RequestIds&,
                  device: DeviceIdentity, store: SignalStore&,
                  store_path: u8[:], count: i64) -> bool {
    let ready, generated_ok = signal_generate_prekeys(store, count);
    if !generated_ok || ready == 0 { return false; }
    if store_path.len > 0 && !save_signal_store(store_path, store) {
        return false;
    }
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "encrypt", "set", request);
    if root < 0 { return false; }
    var registration: u8[4] = [0; 4];
    registration[0] = (device.registration_id >> 24) as! u8;
    registration[1] = (device.registration_id >> 16) as! u8;
    registration[2] = (device.registration_id >> 8) as! u8;
    registration[3] = device.registration_id as! u8;
    let registration_node = binary_node_add(request, root, "registration");
    binary_node_set_content(request, registration_node, registration);
    let type_node = binary_node_add(request, root, "type");
    var key_type: u8[1] = [5];
    binary_node_set_content(request, type_node, key_type);
    let identity_node = binary_node_add(request, root, "identity");
    binary_node_set_content(request, identity_node, device.identity.pub);
    let list_node = binary_node_add(request, root, "list");
    var uploaded_ids: u32[>..] = [];
    for prekey in store.prekeys {
        if prekey.uploaded || uploaded_ids.len >= count { continue; }
        add_prekey_node(request, list_node, "key", prekey.id,
                        prekey.key_pair.pub, "");
        uploaded_ids.push(prekey.id);
    }
    add_prekey_node(request, root, "skey", device.signed_prekey_id,
                    device.signed_prekey.pub, device.signed_prekey_sig);
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return false;
    }
    if iq_is_error(response) { return false; }
    for i in store.prekeys.len {
        for uploaded_id in uploaded_ids {
            if store.prekeys[i].id == uploaded_id {
                store.prekeys[i].uploaded = true;
            }
        }
    }
    return true;
}

struct BundleResult {
    jid:    JID,
    bundle: PreKeyBundle,
    ok:     bool,
}

fn empty_prekey_bundle() -> PreKeyBundle {
    return PreKeyBundle {
        registration_id: 0, device_id: 0, has_prekey: false, prekey_id: 0,
        prekey_pub: [0; 32], signed_prekey_id: 0,
        signed_prekey_pub: [0; 32], signed_prekey_sig: [0; 64],
        identity_pub: [0; 32],
    };
}

fn parse_prekey_node(tree: BinaryNodeTree&, node: i64)
    -> u32, u8[32], u8[64], bool {
    var pub: u8[32]       = [0; 32];
    var signature: u8[64] = [0; 64];
    if node < 0 { return 0, pub, signature, false; }
    let id_node = node_child(tree, node, "id");
    let value_node = node_child(tree, node, "value");
    if id_node < 0 || value_node < 0 { return 0, pub, signature, false; }
    let id_bytes, id_ok = node_content(tree, id_node);
    let value, value_ok = node_content(tree, value_node);
    if !id_ok || id_bytes.len != 3 || !value_ok || value.len != 32 {
        return 0, pub, signature, false;
    }
    let id = ((id_bytes[0] as u32) << 16) | ((id_bytes[1] as u32) << 8) |
             (id_bytes[2] as u32);
    for i in 32 { pub[i] = value[i]; }
    if node_tag(tree, node) == "skey" {
        let signature_node = node_child(tree, node, "signature");
        if signature_node < 0 { return 0, pub, signature, false; }
        let sig, sig_ok = node_content(tree, signature_node);
        if !sig_ok || sig.len != 64 { return 0, pub, signature, false; }
        for i in 64 { signature[i] = sig[i]; }
    }
    return id, pub, signature, true;
}

// Parse one <user> element of a prekey bundle response.
fn parse_prekey_bundle(tree: BinaryNodeTree&, user_node: i64,
                       device_id: u16) -> PreKeyBundle, bool {
    var bundle = empty_prekey_bundle();
    bundle.device_id = device_id;
    if node_child(tree, user_node, "error") >= 0 { return bundle, false; }
    let registration_node = node_child(tree, user_node, "registration");
    if registration_node < 0 { return bundle, false; }
    let registration, registration_ok =
        node_content(tree, registration_node);
    if !registration_ok || registration.len != 4 { return bundle, false; }
    bundle.registration_id =
        ((registration[0] as u32) << 24) |
        ((registration[1] as u32) << 16) |
        ((registration[2] as u32) << 8) | (registration[3] as u32);
    var keys_node = node_child(tree, user_node, "keys");
    if keys_node < 0 { keys_node = user_node; }
    let identity_node = node_child(tree, keys_node, "identity");
    if identity_node < 0 { return bundle, false; }
    let identity, identity_ok = node_content(tree, identity_node);
    if !identity_ok || identity.len != 32 { return bundle, false; }
    for i in 32 { bundle.identity_pub[i] = identity[i]; }
    let prekey_node = node_child(tree, keys_node, "key");
    if prekey_node >= 0 {
        let prekey_id, prekey_pub, _, prekey_ok =
            parse_prekey_node(tree, prekey_node);
        if !prekey_ok { return bundle, false; }
        bundle.has_prekey = true;
        bundle.prekey_id = prekey_id;
        bundle.prekey_pub = prekey_pub;
    }
    let signed_node = node_child(tree, keys_node, "skey");
    let signed_id, signed_pub, signed_sig, signed_ok =
        parse_prekey_node(tree, signed_node);
    if !signed_ok { return bundle, false; }
    bundle.signed_prekey_id = signed_id;
    bundle.signed_prekey_pub = signed_pub;
    bundle.signed_prekey_sig = signed_sig;
    return bundle, true;
}

// Fetch prekey bundles for the given device JIDs in one IQ. Fetching
// consumes one one-time prekey per device on the server, so only call
// this for devices without an established session.
fn fetch_prekey_bundles(transport: Transport&, session: NoiseSession&,
                        pending: PendingNodes&, ids: RequestIds&,
                        devices: JID[:]) -> BundleResult[>..], bool {
    var results: BundleResult[>..] = [];
    if devices.len == 0 { return results, true; }
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "encrypt", "get", request);
    if root < 0 { return results, false; }
    let key_node = binary_node_add(request, root, "key");
    for device_jid in devices {
        let user_node = binary_node_add(request, key_node, "user");
        binary_node_add_jid_attribute(
            request, user_node, "jid", device_jid);
        binary_node_add_attribute(request, user_node, "reason", "identity");
    }
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return results, false;
    }
    if iq_is_error(response) { return results, false; }
    let list_node = node_child(response, 0, "list");
    if list_node < 0 { return results, false; }
    for device_jid in devices {
        var result = BundleResult {
            jid: device_jid, bundle: empty_prekey_bundle(), ok: false,
        };
        for child in node_children(response, list_node) {
            if node_tag(response, child) != "user" { continue; }
            let user, server, user_device, jid_ok =
                node_jid_attribute(response, child, "jid");
            if !jid_ok || user != device_jid.user ||
               server != device_jid.server ||
               user_device != device_jid.device {
                continue;
            }
            let bundle, bundle_ok =
                parse_prekey_bundle(response, child, device_jid.device);
            result.bundle = bundle;
            result.ok = bundle_ok;
        }
        results.push(result);
    }
    return results, true;
}
