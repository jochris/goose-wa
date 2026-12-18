namespace goose_wa;

enum ReceiptKind {
    Unknown,
    Delivery,
    Read,
    ReadSelf,
    Played,
    Sender,
    Retry,
    Inactive,
}

struct ReceiptInfo {
    id:          u8[..128]   = "",
    kind:        ReceiptKind = ReceiptKind.Unknown,
    from:        JID,
    chat:        JID,
    participant: JID,
    timestamp:   i64 = 0,
    retry_count: i64 = 0,
}

fn receipt_kind_name(kind: ReceiptKind) -> u8[:] {
    return match kind {
        Delivery => "delivery",
        Read => "read",
        ReadSelf => "read-self",
        Played => "played",
        Sender => "sender",
        Retry => "retry",
        Inactive => "inactive",
        _ => "unknown",
    };
}

fn receipt_kind_from_name(name: u8[:]) -> ReceiptKind {
    if name.len == 0 || name == "delivery" {
        return ReceiptKind.Delivery;
    }
    if name == "read" { return ReceiptKind.Read; }
    if name == "read-self" { return ReceiptKind.ReadSelf; }
    if name == "played" { return ReceiptKind.Played; }
    if name == "sender" { return ReceiptKind.Sender; }
    if name == "retry" { return ReceiptKind.Retry; }
    if name == "inactive" { return ReceiptKind.Inactive; }
    return ReceiptKind.Unknown;
}

fn receipt_is_read(kind: ReceiptKind) -> bool {
    return kind == ReceiptKind.Read || kind == ReceiptKind.ReadSelf ||
           kind == ReceiptKind.Played;
}
