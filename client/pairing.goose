namespace goose_wa;

var wa_client_qr: PairQrState;

fn wa_client_pair_qr(client: WaClient&) -> u8[>..], bool {
    if client.device.jid_user.len > 0 {
        wa_client_set_error(client, "client is already paired");
        return [], false;
    }
    if !noise_connect(
        wa_client_transport, wa_client_session, client.device) {
        wa_client_set_error(client, wa_client_session.error);
        return [], false;
    }
    pairing_clear_state(wa_client_pairing, wa_client_qr);
    client.state = ConnectionState.Pairing;
    let status = wait_for_pairing(
        wa_client_transport, wa_client_session, client.device,
        wa_client_pairing, wa_client_qr, 60000);
    if status != PairWaitStatus.QrRefreshed {
        wa_client_set_error(client, "no pairing QR from server");
        noise_close(wa_client_transport);
        client.state = ConnectionState.Disconnected;
        return [], false;
    }
    return wa_client_pair_qr_current(client);
}

fn wa_client_pair_qr_current(client: WaClient&) -> u8[>..], bool {
    let payload, payload_ok =
        pair_qr_current(wa_client_qr, client.device);
    if !payload_ok {
        wa_client_set_error(client, "no active pairing QR");
    }
    return payload, payload_ok;
}

fn wa_client_pair_qr_advance(client: WaClient&) -> u8[>..], bool {
    if !pair_qr_advance(wa_client_qr) {
        wa_client_set_error(client, "pairing QR refs exhausted");
        return [], false;
    }
    return wa_client_pair_qr_current(client);
}

fn wa_client_wait_pairing_timeout(client: WaClient&, timeout_ms: i64)
    -> PairWaitStatus {
    if client.state != ConnectionState.Pairing {
        wa_client_set_error(client, "pairing is not active");
        return PairWaitStatus.Failed;
    }
    let status = wait_for_pairing(
        wa_client_transport, wa_client_session, client.device,
        wa_client_pairing, wa_client_qr, timeout_ms);
    if status == PairWaitStatus.Paired {
        signal::save_device_identity(client.identity_path, client.device);
        noise_close(wa_client_transport);
        client.state = ConnectionState.Disconnected;
        if wa_client_connect(client) {
            return PairWaitStatus.Paired;
        }
        return PairWaitStatus.Failed;
    }
    if status == PairWaitStatus.Failed ||
       status == PairWaitStatus.StreamEnded {
        if client.last_error.len == 0 {
            wa_client_set_error(client, wa_client_session.error);
        }
        noise_close(wa_client_transport);
        client.state = ConnectionState.Disconnected;
    }
    return status;
}

fn wa_client_logout(client: WaClient&) -> bool {
    if !wa_client_require_connected(client) { return false; }
    if !send_logout(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device) {
        wa_client_set_error(client, wa_client_session.error);
        return false;
    }
    noise_close(wa_client_transport);
    pairing_clear_state(wa_client_pairing, wa_client_qr);
    if !device_clear_pairing(client.device) {
        wa_client_set_error(client, "failed to clear pairing");
        client.state = ConnectionState.Disconnected;
        return false;
    }
    signal::save_device_identity(client.identity_path, client.device);
    signal::store_clear_all(wa_client_store);
    wa_client_save_store(client);
    client.pairing_code = "";
    client.state = ConnectionState.Disconnected;
    return true;
}
