namespace goose_wa;

struct EventSummary {
    kind:      EventKind = EventKind.Unknown,
    from:      JID,
    chat:      JID,
    tag:       u8[..64] = "",
    timestamp: i64      = 0,
}

fn event_kind_name(kind: EventKind) -> u8[:] {
    return match kind {
        Connected => "connected",
        Disconnected => "disconnected",
        QR => "qr",
        PairSuccess => "pair-success",
        StreamReplaced => "stream-replaced",
        LoggedOut => "logged-out",
        Message => "message",
        Receipt => "receipt",
        Presence => "presence",
        Notification => "notification",
        _ => "unknown",
    };
}

fn event_kind_from_tag(tag: u8[:]) -> EventKind {
    if tag == "message" { return EventKind.Message; }
    if tag == "receipt" { return EventKind.Receipt; }
    if tag == "presence" || tag == "chatstate" {
        return EventKind.Presence;
    }
    if tag == "notification" { return EventKind.Notification; }
    if tag == "stream:error" { return EventKind.Disconnected; }
    if tag == "failure" { return EventKind.LoggedOut; }
    return EventKind.Unknown;
}

fn event_is_message(kind: EventKind) -> bool {
    return kind == EventKind.Message;
}
