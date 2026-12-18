namespace goose_wa;

struct ClientEvent {
    kind:         EventKind,
    receipt_id:   u8[..128] = "",
    receipt_type: u8[..32]  = "",
    from:         JID,
    tag:          u8[..64] = "",
    message:      IncomingText,
}

fn wa_client_empty_event() -> ClientEvent {
    return ClientEvent {
        kind: EventKind.Unknown,
        from: JID { .. },
        message: IncomingText {
            id:                       "", chat: JID { .. }, sender: JID { .. },
            sender_pn:                JID { .. }, sender_lid: JID { .. },
            timestamp:                0, push_name: "", enc_type: "",
            is_from_me:               false, is_group: false, decrypted: false,
            has_image:                false, image: ImageInfo {},
            has_sticker:              false, sticker: StickerInfo {},
            has_audio:                false, audio: AudioInfo {},
            has_quote:                false, quoted: QuotedMessage {},
            has_reaction:             false, reaction: ReactionInfo {},
            has_interactive_response: false,
            interactive_response:     InteractiveResponse {},
            text:                     [],
        },
    };
}

fn wa_client_handle_node(client: WaClient&,
                         tree: BinaryNodeTree&) -> ClientEvent {
    var event = wa_client_empty_event();
    let tag = node_tag(tree, 0);
    event.tag = tag;
    let from, from_ok = jid_from_node(tree, 0, "from");
    if from_ok { event.from = from; }
    if tag == "message" {
        let incoming, _ = handle_incoming_message(
            wa_client_transport, wa_client_session, client.device,
            wa_client_store, client.store_path, tree);
        event.kind = EventKind.Message;
        event.message = copy(incoming);
        return event;
    }
    if tag == "receipt" {
        event.kind = EventKind.Receipt;
        let id, _ = node_attribute(tree, 0, "id");
        let type_value, type_ok = node_attribute(tree, 0, "type");
        event.receipt_id = id;
        event.receipt_type = if type_ok { type_value } else { "delivery" };
        send_stanza_ack(wa_client_transport, wa_client_session, tree, 0);
        return event;
    }
    if tag == "notification" {
        let stored = handle_privacy_token_notification(
            wa_client_store, tree);
        if stored > 0 { wa_client_save_store(client); }
        send_stanza_ack(wa_client_transport, wa_client_session, tree, 0);
        return event;
    }
    if tag == "presence" || tag == "chatstate" {
        event.kind = EventKind.Presence;
        return event;
    }
    if tag == "iq" && is_ping(tree) {
        answer_ping(wa_client_transport, wa_client_session, tree);
        return event;
    }
    if tag == "iq" && node_child(tree, 0, "pair-device") >= 0 {
        ack_pair_device(wa_client_transport, wa_client_session, tree);
        return event;
    }
    if tag == "stream:error" {
        event.kind = EventKind.Disconnected;
        client.state = ConnectionState.Disconnected;
        return event;
    }
    if tag != "ack" && tag != "ib" {
        send_stanza_ack(wa_client_transport, wa_client_session, tree, 0);
    }
    return event;
}

fn wa_client_next_event(client: WaClient&,
                        timeout_ms: i64) -> ClientEvent, bool {
    var event = wa_client_empty_event();
    if !wa_client_require_connected(client) { return event, false; }
    var tree = BinaryNodeTree {};
    let status = next_node(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, tree, timeout_ms);
    if status == 0 { return event, false; }
    if status < 0 {
        wa_client_set_error(client, wa_client_session.error);
        client.state = ConnectionState.Disconnected;
        event.kind = EventKind.Disconnected;
        return event, true;
    }
    return wa_client_handle_node(client, tree), true;
}

fn wa_client_wait_message(client: WaClient&,
                          timeout_ms: i64) -> IncomingText, bool {
    var deadline = timeout_ms;
    loop {
        let event, event_ok = wa_client_next_event(client, deadline);
        if !event_ok { return copy(wa_client_empty_event().message), false; }
        if event.kind == EventKind.Message {
            return copy(event.message), true;
        }
        if event.kind == EventKind.Disconnected {
            return copy(wa_client_empty_event().message), false;
        }
    }
}
