namespace goose_wa;

enum ChatKind {
    Unknown,
    Direct,
    Group,
    Broadcast,
    Newsletter,
    Status,
}

struct ChatInfo {
    jid:             JID,
    kind:            ChatKind  = ChatKind.Unknown,
    name:            u8[..128] = "",
    unread_count:    i64       = 0,
    last_message_id: u8[..128] = "",
    last_timestamp:  i64       = 0,
    pinned:          bool      = false,
    muted:           bool      = false,
    archived:        bool      = false,
}

fn chat_kind(jid: JID) -> ChatKind {
    if jid.server == signal::SERVER_GROUP { return ChatKind.Group; }
    if jid.server == signal::SERVER_NEWSLETTER { return ChatKind.Newsletter; }
    if jid.server == signal::SERVER_BROADCAST {
        if jid.user == "status" { return ChatKind.Status; }
        return ChatKind.Broadcast;
    }
    if jid.server == signal::SERVER_USER || jid.server == signal::SERVER_LEGACY_USER ||
       jid.server == signal::SERVER_HIDDEN || jid.server == signal::SERVER_HOSTED ||
       jid.server == signal::SERVER_HOSTED_LID {
        return ChatKind.Direct;
    }
    return ChatKind.Unknown;
}

fn chat_kind_name(kind: ChatKind) -> u8[:] {
    return match kind {
        Direct => "direct",
        Group => "group",
        Broadcast => "broadcast",
        Newsletter => "newsletter",
        Status => "status",
        _ => "unknown",
    };
}

fn is_direct_chat(jid: JID) -> bool {
    return chat_kind(jid) == ChatKind.Direct;
}

fn is_group_chat(jid: JID) -> bool {
    return chat_kind(jid) == ChatKind.Group;
}

fn chat_info(jid: JID, name: u8[:] = "") -> ChatInfo {
    return ChatInfo { jid: signal::to_non_ad(jid), kind: chat_kind(jid), name: name };
}
