import std;

namespace goose_wa;


fn retry_receipt_bundle(tree: BinaryNodeTree&, device_id: u16)
    -> PreKeyBundle, bool {
    if signal::node_child(tree, 0, "keys") < 0 {
        return signal::empty_prekey_bundle(), false;
    }
    return signal::parse_prekey_bundle(tree, 0, device_id);
}

fn retry_recreate_session(transport: Transport&, session: NoiseSession&,
                          pending: PendingNodes&, ids: RequestIds&,
                          device: DeviceIdentity, store: SignalStore&,
                          target: JID) -> bool {
    let bundles, bundles_ok =
        fetch_prekey_bundles(transport, session, pending, ids, [target]);
    if !bundles_ok || bundles.len == 0 || !bundles[0].ok {
        return false;
    }
    return signal::signal_process_bundle(
        store, device, target, bundles[0].bundle);
}

fn handle_group_retry_receipt(transport: Transport&,
                              session: NoiseSession&,
                              pending: PendingNodes&, ids: RequestIds&,
                              device: DeviceIdentity, store: SignalStore&,
                              store_path: u8[:], tree: BinaryNodeTree&,
                              group: JID, message_id: u8[:], text: u8[:])
    -> bool {
    if signal::node_tag(tree, 0) != "receipt" { return false; }
    let type_value, type_ok = signal::node_attribute(tree, 0, "type");
    if !type_ok || type_value != "retry" { return false; }
    let from, from_ok = jid_from_node(tree, 0, "from");
    if !from_ok || from.server != signal::SERVER_GROUP ||
       from.user != group.user {
        return false;
    }
    let participant, participant_ok =
        jid_from_node(tree, 0, "participant");
    if !participant_ok || participant.user.len == 0 { return false; }
    let retry_node = signal::node_child(tree, 0, "retry");
    if retry_node < 0 { return false; }
    let retry_id, retry_id_ok = signal::node_attribute(tree, retry_node, "id");
    if !retry_id_ok || retry_id != message_id { return false; }
    var retry_count: i64 = 1;
    let count_value, count_ok = signal::node_attribute(tree, retry_node, "count");
    if count_ok {
        let parsed, parsed_ok = parse_int(count_value);
        if parsed_ok && parsed > 0 { retry_count = parsed; }
    }
    if retry_count >= 10 { return false; }
    let time_value, time_ok = signal::node_attribute(tree, retry_node, "t");

    let bundle, bundle_ok = retry_receipt_bundle(tree, participant.device);
    if bundle_ok {
        if !signal::signal_process_bundle(store, device, participant, bundle) {
            noise_set_error(session, "retry bundle process failed");
            return false;
        }
    } else if retry_count >= 2 ||
              !signal::signal_has_session(store, participant) {
        if !retry_recreate_session(transport, session, pending, ids,
                                   device, store, participant) {
            noise_set_error(session, "retry session recreate failed");
            return false;
        }
    }
    if !signal::signal_has_session(store, participant) {
        noise_set_error(session, "no session for retry participant");
        return false;
    }

    let group_id = signal::jid_string(group);
    let own = own_group_sender(device);
    let record_index = signal::sender_key_ensure_own(store, group_id, own);
    if record_index < 0 { return false; }
    var plaintext: u8[>..] = [];
    signal::proto_field_bytes(plaintext, 1, text);
    let distribution = signal::wa_sender_key_distribution_bytes(
        group_id,
        signal::sender_key_distribution_bytes(
            store.sender_keys[record_index].states[0]));
    plaintext.append(distribution);
    let padded, pad_ok = signal::wa_pad_message(plaintext);
    if !pad_ok { return false; }
    let index = signal::signal_session_for_jid(store, participant);
    let content, is_prekey, encrypt_ok =
        signal::signal_encrypt(store.sessions[index], device, padded);
    if !encrypt_ok { return false; }

    var out_tree = BinaryNodeTree {};
    let root = signal::binary_node_add(out_tree, -1, "message");
    binary_node_add_jid_attribute(out_tree, root, "to", group);
    signal::binary_node_add_attribute(out_tree, root, "type", "text");
    signal::binary_node_add_attribute(out_tree, root, "id", message_id);
    if time_ok {
        signal::binary_node_add_attribute(out_tree, root, "t", time_value);
    }
    binary_node_add_jid_attribute(
        out_tree, root, "participant", participant);
    let enc_node = signal::binary_node_add(out_tree, root, "enc");
    signal::binary_node_add_attribute(out_tree, enc_node, "v", "2");
    signal::binary_node_add_attribute(
        out_tree, enc_node, "type", if is_prekey { "pkmsg" } else { "msg" });
    var count_text: u8[>..] = [];
    format(count_text, retry_count);
    signal::binary_node_add_attribute(out_tree, enc_node, "count", count_text);
    signal::binary_node_set_content(out_tree, enc_node, content);
    if is_prekey && device.account_identity.len == 0 {
        noise_set_error(session,
            "account identity missing for pkmsg resend, re-pair needed");
        return false;
    }
    if is_prekey {
        let identity_node =
            signal::binary_node_add(out_tree, root, "device-identity");
        signal::binary_node_set_content(
            out_tree, identity_node, device.account_identity);
    }
    if store_path.len > 0 && !signal::save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return false;
    }
    if !send_node(transport, session, out_tree) {
        noise_set_error(session, "failed to send retry message node");
        return false;
    }
    return true;
}
