namespace goose_wa;


fn answer_ping(transport: Transport&, session: NoiseSession&,
               tree: BinaryNodeTree&) -> bool {
    let id, id_ok = signal::node_attribute(tree, 0, "id");
    var pong = BinaryNodeTree {};
    let root = signal::binary_node_add(pong, -1, "iq");
    if id_ok { signal::binary_node_add_attribute(pong, root, "id", id); }
    signal::binary_node_add_attribute(pong, root, "type", "result");
    signal::binary_node_add_jid_attribute_components(
        pong, root, "to", "", "s.whatsapp.net", 0, 0, 0);
    return send_node(transport, session, pong);
}

fn is_ping(tree: BinaryNodeTree&) -> bool {
    if signal::node_tag(tree, 0) != "iq" { return false; }
    let xmlns, xmlns_ok = signal::node_attribute(tree, 0, "xmlns");
    return xmlns_ok && xmlns == "urn:xmpp:ping";
}

fn send_active(transport: Transport&, session: NoiseSession&,
               id: u8[:]) -> bool {
    var tree = BinaryNodeTree {};
    let root = iq_node(id, "passive", "set", tree);
    if root < 0 { return false; }
    signal::binary_node_add(tree, root, "active");
    return send_node(transport, session, tree);
}

fn stream_error_code(tree: BinaryNodeTree&) -> u8[>..], bool {
    if signal::node_tag(tree, 0) != "stream:error" { return [], false; }
    return signal::node_attribute(tree, 0, "code");
}
