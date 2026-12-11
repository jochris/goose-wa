namespace goose_wa;

enum MessageKind {
    Text,
    Image,
    Video,
    Document,
}

struct TextMessage {
    kind: MessageKind,
    text: u8[>..],
}

struct MessageInfo {
    id: u8[..128],
    chat: JID,
    sender: JID,
    timestamp: i64,
    push_name: u8[..128],
}

fn text_message(text: u8[:]) -> TextMessage {
    var result: u8[>..] = [];
    result.append(text);
    return TextMessage { kind: MessageKind.Text, text: result };
}

fn text_message_info(id: u8[:], chat: JID, sender: JID, timestamp: i64,
                     push_name: u8[:] = "") -> MessageInfo {
    return MessageInfo {
        id: id,
        chat: chat,
        sender: sender,
        timestamp: timestamp,
        push_name: push_name,
    };
}
