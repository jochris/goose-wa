namespace goose_wa;

struct ClientEvent {
    kind:         EventKind,
    receipt_id:   u8[..128] = "",
    receipt_type: u8[..32]  = "",
    receipt:      ReceiptInfo,
    presence:     PresenceInfo,
    from:         JID,
    tag:          u8[..64] = "",
    message:      IncomingText,
}

fn client_event_summary(event: ClientEvent) -> EventSummary {
    var chat = event.from;
    var timestamp: i64 = 0;
    if event.kind == EventKind.Message {
        chat = event.message.chat;
        timestamp = event.message.timestamp;
    } else if event.kind == EventKind.Receipt {
        chat = event.receipt.chat;
        timestamp = event.receipt.timestamp;
    } else if event.kind == EventKind.Presence {
        chat = event.presence.chat;
        timestamp = event.presence.timestamp;
    }
    return EventSummary {
        kind: event.kind, from: event.from, chat: chat,
        tag:  event.tag, timestamp: timestamp,
    };
}

fn wa_client_empty_event() -> ClientEvent {
    return ClientEvent {
        kind: EventKind.Unknown,
        receipt: ReceiptInfo {
            from:        JID { .. }, chat: JID { .. },
            participant: JID { .. },
        },
        presence: PresenceInfo { from: JID { .. }, chat: JID { .. } },
        from:     JID { .. },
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
    let tag = signal::node_tag(tree, 0);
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
        let id, _ = signal::node_attribute(tree, 0, "id");
        let type_value, type_ok = signal::node_attribute(tree, 0, "type");
        event.receipt_id = id;
        event.receipt_type = if type_ok { type_value } else { "delivery" };
        event.receipt.id = id;
        event.receipt.kind = receipt_kind_from_name(event.receipt_type);
        event.receipt.from = event.from;
        event.receipt.chat = signal::to_non_ad(event.from);
        let participant, participant_ok =
            jid_from_node(tree, 0, "participant");
        if participant_ok { event.receipt.participant = participant; }
        let receipt_time, receipt_time_ok = signal::node_attribute(tree, 0, "t");
        if receipt_time_ok {
            let parsed, parsed_ok = parse_int(receipt_time);
            if parsed_ok { event.receipt.timestamp = parsed; }
        }
        let retry_node = signal::node_child(tree, 0, "retry");
        if retry_node >= 0 {
            let count, count_ok =
                signal::node_attribute(tree, retry_node, "count");
            if count_ok {
                let parsed, parsed_ok = parse_int(count);
                if parsed_ok { event.receipt.retry_count = parsed; }
            }
        }
        send_stanza_ack(wa_client_transport, wa_client_session, tree, 0);
        return event;
    }
    if tag == "notification" {
        event.kind = EventKind.Notification;
        let stored = handle_privacy_token_notification(
            wa_client_store, tree);
        if stored > 0 { wa_client_save_store(client); }
        send_stanza_ack(wa_client_transport, wa_client_session, tree, 0);
        return event;
    }
    if tag == "presence" || tag == "chatstate" {
        event.kind = EventKind.Presence;
        event.presence.from = event.from;
        event.presence.chat = signal::to_non_ad(event.from);
        let presence_type, presence_type_ok =
            signal::node_attribute(tree, 0, "type");
        if presence_type_ok {
            event.presence.kind =
                presence_kind_from_name(presence_type);
        } else {
            event.presence.kind = PresenceKind.Available;
        }
        if signal::node_child(tree, 0, "composing") >= 0 {
            let composing = signal::node_child(tree, 0, "composing");
            let media, media_ok =
                signal::node_attribute(tree, composing, "media");
            event.presence.kind = if media_ok && media == "audio" {
                PresenceKind.Recording
            } else {
                PresenceKind.Composing
            };
        } else if signal::node_child(tree, 0, "paused") >= 0 {
            event.presence.kind = PresenceKind.Paused;
        }
        let last, last_ok = signal::node_attribute(tree, 0, "last");
        if last_ok {
            let parsed, parsed_ok = parse_int(last);
            if parsed_ok { event.presence.last_seen = parsed; }
        }
        let presence_time, presence_time_ok =
            signal::node_attribute(tree, 0, "t");
        if presence_time_ok {
            let parsed, parsed_ok = parse_int(presence_time);
            if parsed_ok { event.presence.timestamp = parsed; }
        }
        return event;
    }
    if tag == "iq" && is_ping(tree) {
        answer_ping(wa_client_transport, wa_client_session, tree);
        return event;
    }
    if tag == "iq" && signal::node_child(tree, 0, "pair-device") >= 0 {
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
