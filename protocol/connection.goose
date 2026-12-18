namespace goose_wa;

// Post-connect connection handling, following whatsmeow's
// connectionevents.go: answer server pings, tell the server this
// device is active after login, and recognise the stream errors that
// mean "reconnect now" (515) versus a dead session (401).

fn answer_ping(transport: Transport&, session: NoiseSession&,
               tree: BinaryNodeTree&) -> bool {
    let id, id_ok = node_attribute(tree, 0, "id");
    var pong = BinaryNodeTree {};
    let root = binary_node_add(pong, -1, "iq");
    if id_ok { binary_node_add_attribute(pong, root, "id", id); }
    binary_node_add_attribute(pong, root, "type", "result");
    binary_node_add_jid_attribute_components(
        pong, root, "to", "", "s.whatsapp.net", 0, 0, 0);
    return send_node(transport, session, pong);
}

fn is_ping(tree: BinaryNodeTree&) -> bool {
    if node_tag(tree, 0) != "iq" { return false; }
    let xmlns, xmlns_ok = node_attribute(tree, 0, "xmlns");
    return xmlns_ok && xmlns == "urn:xmpp:ping";
}

// SetPassive(false) in whatsmeow: iq set xmlns=passive with an
// <active/> child. Sent once after login success.
fn send_active(transport: Transport&, session: NoiseSession&,
               id: u8[:]) -> bool {
    var tree = BinaryNodeTree {};
    let root = iq_node(id, "passive", "set", tree);
    if root < 0 { return false; }
    binary_node_add(tree, root, "active");
    return send_node(transport, session, tree);
}

fn stream_error_code(tree: BinaryNodeTree&) -> u8[>..], bool {
    if node_tag(tree, 0) != "stream:error" { return [], false; }
    return node_attribute(tree, 0, "code");
}
