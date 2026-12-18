namespace goose_wa;

enum PresenceKind {
    Unknown,
    Available,
    Unavailable,
    Composing,
    Paused,
    Recording,
}

struct PresenceInfo {
    from:      JID,
    chat:      JID,
    kind:      PresenceKind = PresenceKind.Unknown,
    last_seen: i64          = 0,
    timestamp: i64          = 0,
}

fn presence_kind_name(kind: PresenceKind) -> u8[:] {
    return match kind {
        Available => "available",
        Unavailable => "unavailable",
        Composing => "composing",
        Paused => "paused",
        Recording => "recording",
        _ => "unknown",
    };
}

fn presence_kind_from_name(name: u8[:]) -> PresenceKind {
    if name == "available" { return PresenceKind.Available; }
    if name == "unavailable" { return PresenceKind.Unavailable; }
    if name == "composing" { return PresenceKind.Composing; }
    if name == "paused" { return PresenceKind.Paused; }
    if name == "recording" { return PresenceKind.Recording; }
    return PresenceKind.Unknown;
}

fn presence_is_typing(kind: PresenceKind) -> bool {
    return kind == PresenceKind.Composing ||
           kind == PresenceKind.Recording;
}

fn presence_info(from: JID, chat: JID, kind: PresenceKind) -> PresenceInfo {
    return PresenceInfo { from: from, chat: chat, kind: kind };
}
