namespace goose_wa;

enum EventKind {
    Unknown,
    Connected,
    Disconnected,
    QR,
    PairSuccess,
    StreamReplaced,
    LoggedOut,
    Message,
    Receipt,
    Presence,
    Notification,
}

struct ConnectedEvent {}
struct DisconnectedEvent {}
struct PairSuccessEvent {
    own_jid: JID,
}
struct MessageEvent {
    info: MessageInfo,
    kind: MessageKind,
}
