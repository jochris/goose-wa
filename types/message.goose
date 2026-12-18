namespace goose_wa;

enum MessageKind {
    Text,
    Image,
    Video,
    Document,
    Sticker,
    Audio,
    Voice,
    Reaction,
    Interactive,
}

struct TextMessage {
    kind: MessageKind,
    text: u8[>..],
}

struct MessageInfo {
    id:        u8[..128],
    chat:      JID,
    sender:    JID,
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
        id:        id,
        chat:      chat,
        sender:    sender,
        timestamp: timestamp,
        push_name: push_name,
    };
}

fn message_kind_name(kind: MessageKind) -> u8[:] {
    return match kind {
        Image => "image",
        Video => "video",
        Document => "document",
        Sticker => "sticker",
        Audio => "audio",
        Voice => "voice",
        Reaction => "reaction",
        Interactive => "interactive",
        _ => "text",
    };
}

fn incoming_message_kind(message: IncomingText&) -> MessageKind {
    if message.has_reaction { return MessageKind.Reaction; }
    if message.has_interactive_response {
        return MessageKind.Interactive;
    }
    return match incoming_media_kind(message) {
        Image => MessageKind.Image,
        Sticker => MessageKind.Sticker,
        Audio => MessageKind.Audio,
        Voice => MessageKind.Voice,
        Document => MessageKind.Document,
        Video => MessageKind.Video,
        _ => MessageKind.Text,
    };
}
