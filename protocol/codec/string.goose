namespace goose_wa;

fn codec_pack_nibble(value: u8) -> u8, bool {
    if value >= '0' && value <= '9' { return value - '0', true; }
    if value == '-' { return 10, true; }
    if value == '.' { return 11, true; }
    return 0, false;
}

fn codec_pack_hex(value: u8) -> u8, bool {
    if value >= '0' && value <= '9' { return value - '0', true; }
    if value >= 'A' && value <= 'F' { return value - 'A' + 10, true; }
    return 0, false;
}

fn codec_write_length(out: u8[>..]&, length: i64) -> bool {
    if length < 0 || length >= 2147483647 { return false; }
    if length < 256 {
        out.push(CODEC_BINARY_8);
        out.push(length as! u8);
    } else if length < 1048576 {
        out.push(CODEC_BINARY_20);
        out.push(((length >> 16) & 15) as! u8);
        out.push((length >> 8) as! u8);
        out.push(length as! u8);
    } else {
        out.push(CODEC_BINARY_32);
        out.push((length >> 24) as! u8);
        out.push((length >> 16) as! u8);
        out.push((length >> 8) as! u8);
        out.push(length as! u8);
    }
    return true;
}

fn codec_encode_packed(out: u8[>..]&, value: u8[:], hex: bool) -> bool {
    if value.len > 127 { return false; }
    let byte_count = (value.len + 1) / 2;
    let odd = value.len % 2 != 0;
    out.push(if hex { CODEC_HEX_8 } else { CODEC_NIBBLE_8 });
    var header = byte_count;
    if odd { header = header + 128; }
    out.push(header as! u8);
    for pair in byte_count {
        let offset = pair * 2;
        var high: u8 = 0;
        var high_ok = false;
        if hex { high, high_ok = codec_pack_hex(value[offset]); }
        else { high, high_ok = codec_pack_nibble(value[offset]); }
        if !high_ok { return false; }
        var low: u8 = 15;
        if offset + 1 < value.len {
            var parsed_low: u8 = 0;
            var low_ok = false;
            if hex { parsed_low, low_ok = codec_pack_hex(value[offset + 1]); }
            else { parsed_low, low_ok = codec_pack_nibble(value[offset + 1]); }
            if !low_ok { return false; }
            low = parsed_low;
        }
        out.push((high << 4) | low);
    }
    return true;
}

fn codec_encode_string_raw(value: u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    var nibble = value.len <= 127;
    var hex = value.len <= 127;
    for c in value {
        let _, nibble_ok = codec_pack_nibble(c);
        let _, hex_ok = codec_pack_hex(c);
        if !nibble_ok { nibble = false; }
        if !hex_ok { hex = false; }
    }
    if nibble {
        let ok = codec_encode_packed(out, value, false);
        return out, ok;
    }
    if hex {
        let ok = codec_encode_packed(out, value, true);
        return out, ok;
    }

    if !codec_write_length(out, value.len) { return out, false; }
    out.append(value);
    return out, true;
}

fn codec_encode_string(value: u8[:]) -> u8[>..], bool {
    let token, found = codec_single_token_index(value);
    if found {
        var out: u8[>..] = [];
        out.push(token);
        return out, true;
    }
    let dictionary_page, dictionary_index, in_dictionary =
        codec_double_token_index(value);
    if in_dictionary {
        var out: u8[>..] = [];
        out.push(CODEC_DICTIONARY_0 + dictionary_page);
        out.push(dictionary_index);
        return out, true;
    }
    return codec_encode_string_raw(value);
}

fn codec_encode_string_with_dictionary(value: u8[:],
                                       dictionary: CodecTokenDictionary&)
    -> u8[>..], bool {
    let token, found = codec_single_token_index(value);
    if found {
        var out: u8[>..] = [];
        out.push(token);
        return out, true;
    }
    let page, index, in_dictionary = codec_dictionary_index(dictionary, value);
    if in_dictionary {
        var out: u8[>..] = [];
        out.push(CODEC_DICTIONARY_0 + page);
        out.push(index);
        return out, true;
    }
    return codec_encode_string_raw(value);
}

fn codec_encode_string_options(value: u8[:],
                               dictionary: CodecTokenDictionary&,
                               use_dictionary: bool) -> u8[>..], bool {
    if use_dictionary {
        return codec_encode_string_with_dictionary(value, dictionary);
    }
    return codec_encode_string(value);
}
