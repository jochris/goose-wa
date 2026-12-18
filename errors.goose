namespace goose_wa;

enum ErrorKind {
    None,
    InvalidArgument,
    NotConnected,
    NotPaired,
    AlreadyPaired,
    Timeout,
    Transport,
    Protocol,
    Crypto,
    Store,
    Media,
    Server,
    Unknown,
}

struct WaError {
    kind:    ErrorKind = ErrorKind.None,
    code:    i64       = 0,
    message: u8[..256] = "",
}

fn no_error() -> WaError {
    return WaError {};
}

fn wa_error(kind: ErrorKind, message: u8[:]) -> WaError {
    return WaError { kind: kind, message: message };
}

fn wa_error_with_code(kind: ErrorKind, code: i64,
                      message: u8[:]) -> WaError {
    return WaError { kind: kind, code: code, message: message };
}

fn error_is_none(error: WaError) -> bool {
    return error.kind == ErrorKind.None;
}

fn error_is_kind(error: WaError, kind: ErrorKind) -> bool {
    return error.kind == kind;
}

fn error_is_retryable(error: WaError) -> bool {
    return error.kind == ErrorKind.Timeout ||
           error.kind == ErrorKind.Transport ||
           error.kind == ErrorKind.Server;
}

fn error_kind_name(kind: ErrorKind) -> u8[:] {
    return match kind {
        None => "none",
        InvalidArgument => "invalid-argument",
        NotConnected => "not-connected",
        NotPaired => "not-paired",
        AlreadyPaired => "already-paired",
        Timeout => "timeout",
        Transport => "transport",
        Protocol => "protocol",
        Crypto => "crypto",
        Store => "store",
        Media => "media",
        Server => "server",
        _ => "unknown",
    };
}

fn error_kind_from_name(name: u8[:]) -> ErrorKind {
    if name == "none" { return ErrorKind.None; }
    if name == "invalid-argument" { return ErrorKind.InvalidArgument; }
    if name == "not-connected" { return ErrorKind.NotConnected; }
    if name == "not-paired" { return ErrorKind.NotPaired; }
    if name == "already-paired" { return ErrorKind.AlreadyPaired; }
    if name == "timeout" { return ErrorKind.Timeout; }
    if name == "transport" { return ErrorKind.Transport; }
    if name == "protocol" { return ErrorKind.Protocol; }
    if name == "crypto" { return ErrorKind.Crypto; }
    if name == "store" { return ErrorKind.Store; }
    if name == "media" { return ErrorKind.Media; }
    if name == "server" { return ErrorKind.Server; }
    return ErrorKind.Unknown;
}

fn error_message_contains(message: u8[:], needle: u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > message.len { return false; }
    for start in 0..message.len - needle.len + 1 {
        var same = true;
        for offset in 0..needle.len {
            if message[start + offset] != needle[offset] {
                same = false;
                break;
            }
        }
        if same { return true; }
    }
    return false;
}

fn error_kind_from_message(message: u8[:]) -> ErrorKind {
    if message.len == 0 { return ErrorKind.None; }
    if error_message_contains(message, "not connected") ||
       error_message_contains(message, "not logged in") {
        return ErrorKind.NotConnected;
    }
    if error_message_contains(message, "already paired") {
        return ErrorKind.AlreadyPaired;
    }
    if error_message_contains(message, "not paired") ||
       error_message_contains(message, "pairing") {
        return ErrorKind.NotPaired;
    }
    if error_message_contains(message, "timed out") ||
       error_message_contains(message, "timeout") {
        return ErrorKind.Timeout;
    }
    if error_message_contains(message, "store") ||
       error_message_contains(message, "identity") ||
       error_message_contains(message, "backup") {
        return ErrorKind.Store;
    }
    if error_message_contains(message, "media") ||
       error_message_contains(message, "sticker") ||
       error_message_contains(message, "audio") ||
       error_message_contains(message, "document") ||
       error_message_contains(message, "video") {
        return ErrorKind.Media;
    }
    if error_message_contains(message, "encrypt") ||
       error_message_contains(message, "decrypt") ||
       error_message_contains(message, "prekey") ||
       error_message_contains(message, "session") ||
       error_message_contains(message, "sender key") {
        return ErrorKind.Crypto;
    }
    if error_message_contains(message, "websocket") ||
       error_message_contains(message, "socket") ||
       error_message_contains(message, "TLS") ||
       error_message_contains(message, "proxy") ||
       error_message_contains(message, "connect") {
        return ErrorKind.Transport;
    }
    if error_message_contains(message, "empty") ||
       error_message_contains(message, "invalid") {
        return ErrorKind.InvalidArgument;
    }
    if error_message_contains(message, "server") ||
       error_message_contains(message, "ack") ||
       error_message_contains(message, "stream error") ||
       error_message_contains(message, "login failure") {
        return ErrorKind.Server;
    }
    if error_message_contains(message, "decode") ||
       error_message_contains(message, "node") ||
       error_message_contains(message, "protocol") {
        return ErrorKind.Protocol;
    }
    return ErrorKind.Unknown;
}

fn wa_error_from_message(message: u8[:]) -> WaError {
    return wa_error(error_kind_from_message(message), message);
}

fn error_append_code(out: u8[>..]&, code: i64) {
    if code == 0 {
        out.append("0");
        return;
    }
    var value = code;
    if value < 0 {
        out.append("-");
        value = -value;
    }
    var digits: u8[>..] = [];
    while value > 0 {
        digits.push(('0' + value % 10) as! u8);
        value /= 10;
    }
    for index in 0..digits.len {
        out.push(digits[digits.len - 1 - index]);
    }
}

fn error_describe(error: WaError) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("[");
    out.append(error_kind_name(error.kind));
    if error.code != 0 {
        out.append(" ");
        error_append_code(out, error.code);
    }
    out.append("]");
    if error.message.len > 0 {
        out.append(" ");
        out.append(error.message);
    }
    return out;
}
