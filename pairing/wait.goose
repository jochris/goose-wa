namespace goose_wa;

enum PairWaitStatus {
    Waiting,
    QrRefreshed,
    Paired,
    Failed,
    StreamEnded,
    TimedOut,
}

fn pairing_handle_node(transport: Transport&, session: NoiseSession&,
                       device: DeviceIdentity&, pairing: PairingState&,
                       qr: PairQrState&, tree: BinaryNodeTree&)
    -> PairWaitStatus {
    let tag = signal::node_tag(tree, 0);
    if tag == "notification" && pairing.active &&
       signal::node_child(tree, 0, "link_code_companion_reg") >= 0 {
        if handle_code_pair_notification(
            transport, session, device, pairing, tree) {
            return PairWaitStatus.Waiting;
        }
        return PairWaitStatus.Failed;
    }
    if tag == "iq" {
        if signal::node_child(tree, 0, "pair-success") >= 0 {
            if handle_pair_success(transport, session, device, tree) {
                pairing.active = false;
                pair_qr_reset(qr);
                return PairWaitStatus.Paired;
            }
            return PairWaitStatus.Failed;
        }
        if signal::node_child(tree, 0, "pair-device") >= 0 {
            let captured = pair_qr_capture(qr, tree);
            ack_pair_device(transport, session, tree);
            if captured { return PairWaitStatus.QrRefreshed; }
            return PairWaitStatus.Waiting;
        }
        if is_ping(tree) {
            answer_ping(transport, session, tree);
        }
        return PairWaitStatus.Waiting;
    }
    if tag == "failure" || tag == "stream:error" ||
       tag == "xmlstreamend" {
        return PairWaitStatus.StreamEnded;
    }
    return PairWaitStatus.Waiting;
}

fn wait_for_pairing(transport: Transport&, session: NoiseSession&,
                    device: DeviceIdentity&, pairing: PairingState&,
                    qr: PairQrState&, timeout_ms: i64) -> PairWaitStatus {
    var deadline_ms: i64 = -1;
    if timeout_ms >= 0 {
        deadline_ms = time_ns() / 1000000 + timeout_ms;
    }
    for attempt in 512 {
        var tree = BinaryNodeTree {};
        var frame: u8[>..] = [];
        let status = receive_node_timeout(
            transport, session, tree, frame,
            remaining_timeout(deadline_ms));
        if status == 0 { return PairWaitStatus.TimedOut; }
        if status != 1 { return PairWaitStatus.Failed; }
        let result = pairing_handle_node(
            transport, session, device, pairing, qr, tree);
        if result != PairWaitStatus.Waiting { return result; }
    }
    return PairWaitStatus.TimedOut;
}
