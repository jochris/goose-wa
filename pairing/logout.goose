namespace goose_wa;

fn logout_node(device: DeviceIdentity, id: u8[:],
               tree: BinaryNodeTree&) -> bool {
    if device.jid_user.len == 0 { return false; }
    let root = iq_node(id, "md", "set", tree);
    if root < 0 { return false; }
    let remove = signal::binary_node_add(tree, root, "remove-companion-device");
    if remove < 0 { return false; }
    signal::binary_node_add_jid_attribute_components(
        tree, remove, "jid", device.jid_user, signal::SERVER_USER, 0,
        device.device_id, 0);
    signal::binary_node_add_attribute(tree, remove, "reason", "user_initiated");
    return true;
}

fn send_logout(transport: Transport&, session: NoiseSession&,
               pending: PendingNodes&, ids: RequestIds&,
               device: DeviceIdentity) -> bool {
    if device.jid_user.len == 0 {
        noise_set_error(session, "device is not paired");
        return false;
    }
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    if !logout_node(device, id, request) { return false; }
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(
        transport, session, pending, request, id, response, 30000) {
        return false;
    }
    if iq_is_error(response) {
        noise_set_error(session, "logout rejected by server");
        return false;
    }
    return true;
}

fn device_clear_pairing(device: DeviceIdentity&) -> bool {
    var adv_secret: u8[32] = [0; 32];
    if !random_bytes(adv_secret) { return false; }
    device.adv_secret = adv_secret;
    device.jid_user = "";
    device.device_id = 0;
    device.lid_user = "";
    device.account_identity = "";
    return true;
}

fn pairing_clear_state(pairing: PairingState&, qr: PairQrState&) {
    pairing.linking_code = [];
    pairing.pairing_ref = [];
    pairing.phone = [];
    pairing.active = false;
    pair_qr_reset(qr);
}
