namespace goose_wa;

fn wa_client_top_up_prekeys(client: WaClient&) {
    let count, count_ok = get_server_prekey_count(
        wa_client_transport, wa_client_session, wa_client_pending_nodes,
        client.ids);
    if count_ok && count < MIN_PREKEY_COUNT {
        if upload_prekeys(
            wa_client_transport, wa_client_session,
            wa_client_pending_nodes, client.ids, client.device,
            wa_client_store, client.store_path, WANTED_PREKEY_COUNT) {
            wa_client_save_store(client);
        }
    }
}

fn wa_client_login_loop(client: WaClient&) -> bool, bool {
    for attempt in 256 {
        var tree = BinaryNodeTree {};
        let status = next_node(
            wa_client_transport, wa_client_session,
            wa_client_pending_nodes, tree, 60000);
        if status != 1 { return false, false; }
        let tag = node_tag(tree, 0);
        if tag == "success" {
            let lid_user, lid_server, lid_device, lid_ok =
                node_jid_attribute(tree, 0, "lid");
            if lid_ok && lid_user.len > 0 && lid_user.len <= 32 {
                client.device.lid_user = lid_user;
                save_device_identity(client.identity_path, client.device);
            }
            client.state = ConnectionState.Connected;
            send_active(wa_client_transport, wa_client_session,
                        next_request_id(client.ids));
            wa_client_top_up_prekeys(client);
            return true, false;
        }
        if tag == "failure" {
            wa_client_set_error(client, "login failure");
            return false, false;
        }
        if tag == "stream:error" {
            let code, code_ok = stream_error_code(tree);
            if code_ok && code == "515" { return false, true; }
            wa_client_set_error(client, "stream error");
            return false, false;
        }
        if tag == "iq" && is_ping(tree) {
            answer_ping(wa_client_transport, wa_client_session, tree);
            continue;
        }
        if tag == "iq" && node_child(tree, 0, "pair-device") >= 0 {
            ack_pair_device(wa_client_transport, wa_client_session, tree);
            continue;
        }
        wa_client_handle_node(client, tree);
    }
    wa_client_set_error(client, "login timed out");
    return false, false;
}

fn wa_client_connect(client: WaClient&) -> bool {
    if client.device.jid_user.len == 0 {
        wa_client_set_error(client, "client is not paired");
        return false;
    }
    for attempt in 4 {
        if !noise_connect(
            wa_client_transport, wa_client_session, client.device) {
            wa_client_set_error(client, wa_client_session.error);
            client.state = ConnectionState.Disconnected;
            return false;
        }
        let logged_in, reconnect = wa_client_login_loop(client);
        if logged_in { return true; }
        noise_close(wa_client_transport);
        client.state = ConnectionState.Disconnected;
        if !reconnect || !client.options.auto_reconnect {
            return false;
        }
    }
    wa_client_set_error(client, "reconnect attempts exhausted");
    return false;
}

fn wa_client_pair(client: WaClient&, phone: u8[:]) -> u8[>..], bool {
    if client.device.jid_user.len > 0 {
        wa_client_set_error(client, "client is already paired");
        return [], false;
    }
    if !noise_connect(
        wa_client_transport, wa_client_session, client.device) {
        wa_client_set_error(client, wa_client_session.error);
        return [], false;
    }
    let code, code_ok = pair_phone(
        wa_client_transport, wa_client_session, client.device,
        wa_client_pairing, phone, true, "Chrome (Linux)");
    if !code_ok {
        wa_client_set_error(client, wa_client_session.error);
        noise_close(wa_client_transport);
        return [], false;
    }
    client.pairing_code = code;
    client.state = ConnectionState.Pairing;
    return copy(code), true;
}

fn wa_client_wait_pairing(client: WaClient&) -> bool {
    if client.state != ConnectionState.Pairing {
        wa_client_set_error(client, "pairing is not active");
        return false;
    }
    for attempt in 512 {
        var tree = BinaryNodeTree {};
        if !receive_node(wa_client_transport, wa_client_session, tree) {
            wa_client_set_error(client, wa_client_session.error);
            break;
        }
        let tag = node_tag(tree, 0);
        if tag == "notification" && wa_client_pairing.active {
            if handle_code_pair_notification(
                wa_client_transport, wa_client_session, client.device,
                wa_client_pairing, tree) {
                save_device_identity(client.identity_path, client.device);
            }
            continue;
        }
        if tag == "iq" {
            if node_child(tree, 0, "pair-success") >= 0 {
                if !handle_pair_success(
                    wa_client_transport, wa_client_session,
                    client.device, tree) {
                    wa_client_set_error(client, wa_client_session.error);
                    break;
                }
                save_device_identity(client.identity_path, client.device);
                noise_close(wa_client_transport);
                client.state = ConnectionState.Disconnected;
                return wa_client_connect(client);
            }
            if is_ping(tree) {
                answer_ping(
                    wa_client_transport, wa_client_session, tree);
            }
            if node_child(tree, 0, "pair-device") >= 0 {
                ack_pair_device(
                    wa_client_transport, wa_client_session, tree);
            }
        }
        if tag == "failure" || tag == "stream:error" ||
           tag == "xmlstreamend" {
            wa_client_set_error(client, "pairing stream ended");
            break;
        }
    }
    noise_close(wa_client_transport);
    client.state = ConnectionState.Disconnected;
    return false;
}

fn wa_client_disconnect(client: WaClient&) {
    noise_close(wa_client_transport);
    client.state = ConnectionState.Closed;
}
