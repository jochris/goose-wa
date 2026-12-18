namespace goose_wa;

fn wa_client_send_text(client: WaClient&, phone: u8[:],
                       text: u8[:]) -> SendTextResult, bool {
    if !wa_client_require_connected(client) {
        return SendTextResult { .. }, false;
    }
    return send_text_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, text);
}

fn wa_client_send_group_text(client: WaClient&, group: JID,
                             text: u8[:]) -> SendGroupResult, bool {
    if !wa_client_require_connected(client) {
        return SendGroupResult { .. }, false;
    }
    return send_group_text_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, text);
}

fn wa_client_send_quoted(client: WaClient&, phone: u8[:], text: u8[:],
                         quoted: QuotedMessage) -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("quote"), false;
    }
    return send_quoted_text_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, text, quoted);
}

fn wa_client_send_group_quoted(client: WaClient&, group: JID,
                               text: u8[:], quoted: QuotedMessage)
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("quote"), false;
    }
    return send_group_quoted_text_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, text, quoted);
}

fn wa_client_send_reaction(client: WaClient&, phone: u8[:],
                           target_id: u8[:], target_from_me: bool,
                           reaction: u8[:]) -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("reaction"), false;
    }
    return send_reaction_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, target_id,
        target_from_me, reaction);
}

fn wa_client_send_group_reaction(client: WaClient&, group: JID,
                                 target_id: u8[:], target_sender: JID,
                                 target_from_me: bool, reaction: u8[:])
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("reaction"), false;
    }
    return send_group_reaction_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, target_id,
        target_sender, target_from_me, reaction);
}

fn wa_client_send_interactive(client: WaClient&, phone: u8[:],
                              body: u8[:], footer: u8[:],
                              buttons: InteractiveButton[:])
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("interactive"), false;
    }
    return send_interactive_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, body, footer,
        buttons);
}

fn wa_client_send_group_interactive(client: WaClient&, group: JID,
                                    body: u8[:], footer: u8[:],
                                    buttons: InteractiveButton[:])
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("interactive"), false;
    }
    return send_group_interactive_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, body, footer,
        buttons);
}
