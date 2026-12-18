namespace goose_wa;

// Minimal protobuf wire encoding for the handshake and registration
// payloads (WAWebProtobufsWa6, WACert, WACompanionReg schemas).

fn proto_varint(out: u8[>..]&, value: u64) {
    var remaining = value;
    loop {
        var byte = (remaining & 127) as! u8;
        remaining = remaining >> 7;
        if remaining != 0 { byte = byte | 128; }
        out.push(byte);
        if remaining == 0 { break; }
    }
}

fn proto_field_varint(out: u8[>..]&, field: u64, value: u64) {
    proto_varint(out, (field << 3) | 0);
    proto_varint(out, value);
}

fn proto_field_bytes(out: u8[>..]&, field: u64, data: const u8[:]) {
    proto_varint(out, (field << 3) | 2);
    proto_varint(out, data.len as u64);
    out.append(data);
}

struct ProtoField {
    number: i64,
    wire:   i64,
    value:  u64,
    start:  i64,
    length: i64,
}

fn proto_read_varint(data: const u8[:], at: i64) -> u64, i64, bool {
    var value: u64 = 0;
    var shift: u64 = 0;
    var cursor = at;
    while cursor < data.len && shift < 64 {
        let byte = data[cursor];
        cursor += 1;
        value = value | ((byte & 127) as u64 << shift);
        if (byte & 128) == 0 { return value, cursor, true; }
        shift += 7;
    }
    return 0, at, false;
}

fn proto_next_field(data: const u8[:], at: i64) -> ProtoField, i64, bool {
    var field = ProtoField {
        number: 0, wire: 0, value: 0, start: 0, length: 0,
    };
    if at >= data.len { return field, at, false; }
    let tag, after_tag, tag_ok = proto_read_varint(data, at);
    if !tag_ok { return field, at, false; }
    field.number = (tag >> 3) as i64;
    field.wire = (tag & 7) as i64;
    if field.wire == 0 {
        let value, after_value, value_ok =
            proto_read_varint(data, after_tag);
        if !value_ok { return field, at, false; }
        field.value = value;
        return field, after_value, true;
    }
    if field.wire == 2 {
        let length, after_length, length_ok =
            proto_read_varint(data, after_tag);
        if !length_ok || length > (data.len - after_length) as u64 {
            return field, at, false;
        }
        field.start = after_length;
        field.length = length as i64;
        return field, after_length + field.length, true;
    }
    if field.wire == 5 {
        if after_tag + 4 > data.len { return field, at, false; }
        field.start = after_tag;
        field.length = 4;
        return field, after_tag + 4, true;
    }
    if field.wire == 1 {
        if after_tag + 8 > data.len { return field, at, false; }
        field.start = after_tag;
        field.length = 8;
        return field, after_tag + 8, true;
    }
    return field, at, false;
}

// Find a length-delimited field, returning its byte range.
fn proto_find_bytes(data: const u8[:], wanted: i64) -> i64, i64, bool {
    var cursor: i64 = 0;
    while cursor < data.len {
        let field, next, ok = proto_next_field(data, cursor);
        if !ok { return 0, 0, false; }
        if field.number == wanted && field.wire == 2 {
            return field.start, field.length, true;
        }
        cursor = next;
    }
    return 0, 0, false;
}

fn proto_find_varint(data: const u8[:], wanted: i64) -> u64, bool {
    var cursor: i64 = 0;
    while cursor < data.len {
        let field, next, ok = proto_next_field(data, cursor);
        if !ok { return 0, false; }
        if field.number == wanted && field.wire == 0 {
            return field.value, true;
        }
        cursor = next;
    }
    return 0, false;
}
