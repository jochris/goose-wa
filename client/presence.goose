namespace goose_wa;

fn wa_client_send_presence(client: WaClient&, name: u8[:]) -> bool {
    if !wa_client_require_connected(client) { return false; }
    return send_presence_available(
        wa_client_transport, wa_client_session, name);
}

fn wa_client_send_typing(client: WaClient&, chat: JID,
                         composing: bool) -> bool {
    if !wa_client_require_connected(client) { return false; }
    var tree = BinaryNodeTree {};
    let root = binary_node_add(tree, -1, "chatstate");
    binary_node_add_jid_attribute(tree, root, "to", chat);
    binary_node_add(
        tree, root, if composing { "composing" } else { "paused" });
    return send_node(wa_client_transport, wa_client_session, tree);
}

fn wa_client_mark_read(client: WaClient&, chat: JID, message_id: u8[:],
                       participant: JID) -> bool {
    if !wa_client_require_connected(client) { return false; }
    var tree = BinaryNodeTree {};
    let root = binary_node_add(tree, -1, "receipt");
    binary_node_add_attribute(tree, root, "id", message_id);
    binary_node_add_attribute(tree, root, "type", "read");
    binary_node_add_jid_attribute(tree, root, "to", chat);
    if participant.user.len > 0 {
        binary_node_add_jid_attribute(
            tree, root, "participant", participant);
    }
    return send_node(wa_client_transport, wa_client_session, tree);
}
