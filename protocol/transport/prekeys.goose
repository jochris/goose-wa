namespace goose_wa;

fn get_server_prekey_count(transport: Transport&, session: NoiseSession&,
                           pending: PendingNodes&, ids: RequestIds&)
    -> i64, bool {
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "encrypt", "get", request);
    if root < 0 { return 0, false; }
    signal::binary_node_add(request, root, "count");
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return 0, false;
    }
    if iq_is_error(response) { return 0, false; }
    let count_node = signal::node_child(response, 0, "count");
    if count_node < 0 { return 0, false; }
    let value, value_ok = signal::node_attribute(response, count_node, "value");
    if !value_ok { return 0, false; }
    let count, count_ok = parse_int(value);
    return count, count_ok;
}

fn upload_prekeys(transport: Transport&, session: NoiseSession&,
                  pending: PendingNodes&, ids: RequestIds&,
                  device: DeviceIdentity, store: SignalStore&,
                  store_path: u8[:], count: i64) -> bool {
    let ready, generated_ok = signal::signal_generate_prekeys(store, count);
    if !generated_ok || ready == 0 { return false; }
    if store_path.len > 0 && !signal::save_signal_store(store_path, store) {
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
    let registration_node = signal::binary_node_add(request, root, "registration");
    signal::binary_node_set_content(request, registration_node, registration);
    let type_node = signal::binary_node_add(request, root, "type");
    var key_type: u8[1] = [5];
    signal::binary_node_set_content(request, type_node, key_type);
    let identity_node = signal::binary_node_add(request, root, "identity");
    signal::binary_node_set_content(request, identity_node, device.identity.pub);
    let list_node = signal::binary_node_add(request, root, "list");
    var uploaded_ids: u32[>..] = [];
    for prekey in store.prekeys {
        if prekey.uploaded || uploaded_ids.len >= count { continue; }
        signal::add_prekey_node(request, list_node, "key", prekey.id,
                        prekey.key_pair.pub, "");
        uploaded_ids.push(prekey.id);
    }
    signal::add_prekey_node(request, root, "skey", device.signed_prekey_id,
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

fn fetch_prekey_bundles(transport: Transport&, session: NoiseSession&,
                        pending: PendingNodes&, ids: RequestIds&,
                        devices: JID[:]) -> BundleResult[>..], bool {
    var results: BundleResult[>..] = [];
    if devices.len == 0 { return results, true; }
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "encrypt", "get", request);
    if root < 0 { return results, false; }
    let key_node = signal::binary_node_add(request, root, "key");
    for device_jid in devices {
        let user_node = signal::binary_node_add(request, key_node, "user");
        binary_node_add_jid_attribute(
            request, user_node, "jid", device_jid);
        signal::binary_node_add_attribute(request, user_node, "reason", "identity");
    }
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return results, false;
    }
    if iq_is_error(response) { return results, false; }
    let list_node = signal::node_child(response, 0, "list");
    if list_node < 0 { return results, false; }
    for device_jid in devices {
        var result = BundleResult {
            jid: device_jid, bundle: signal::empty_prekey_bundle(), ok: false,
        };
        for child in signal::node_children(response, list_node) {
            if signal::node_tag(response, child) != "user" { continue; }
            let user, server, user_device, jid_ok =
                signal::node_jid_attribute(response, child, "jid");
            if !jid_ok || user != device_jid.user ||
               server != device_jid.server ||
               user_device != device_jid.device {
                continue;
            }
            let bundle, bundle_ok =
                signal::parse_prekey_bundle(response, child, device_jid.device);
            result.bundle = bundle;
            result.ok = bundle_ok;
        }
        results.push(result);
    }
    return results, true;
}
