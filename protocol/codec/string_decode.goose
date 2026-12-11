namespace goose_wa;

fn codec_decode_packed(data: const u8[:], at: i64, hex: bool) -> u8[>..], i64, bool {
    if at < 0 || at + 2 > data.len { return [], at, false; }
    let header = data[at + 1];
    let byte_count = (header & 127) as i64;
    let odd = (header & 128) != 0;
    if odd && byte_count == 0 { return [], at, false; }
    if byte_count > data.len - at - 2 { return [], at, false; }
    var char_count = byte_count * 2;
    if odd { char_count = char_count - 1; }
    var out: u8[>..] = [];
    for i in byte_count {
        let packed = data[at + 2 + i];
        let high = packed >> 4;
        let low = packed & 15;
        if hex {
            if high < 10 { out.push('0' + high); }
            else { out.push('A' + high - 10); }
            if i * 2 + 1 < char_count {
                if low < 10 { out.push('0' + low); }
                else { out.push('A' + low - 10); }
            } else if low != 15 {
                return [], at, false;
            }
        } else {
            if high < 10 { out.push('0' + high); }
            else if high == 10 { out.push('-'); }
            else if high == 11 { out.push('.'); }
            else { return [], at, false; }
            if i * 2 + 1 < char_count {
                if low < 10 { out.push('0' + low); }
                else if low == 10 { out.push('-'); }
                else if low == 11 { out.push('.'); }
                else { return [], at, false; }
            } else if low != 15 {
                return [], at, false;
            }
        }
    }
    return out, at + 2 + byte_count, true;
}

fn codec_decode_string(data: const u8[:], at: i64) -> u8[>..], i64, bool {
    if at < 0 || at >= data.len { return [], at, false; }
    let tag = data[at];
    if tag > 0 && tag < CODEC_DICTIONARY_0 {
        let value, ok = codec_single_token_value(tag);
        if !ok { return [], at, false; }
        var out: u8[>..] = [];
        out.append(value);
        return out, at + 1, true;
    }
    if tag >= CODEC_DICTIONARY_0 && tag <= CODEC_DICTIONARY_3 {
        if at + 2 > data.len { return [], at, false; }
        let token_value, ok =
            codec_double_token_value(tag - CODEC_DICTIONARY_0, data[at + 1]);
        if !ok { return [], at, false; }
        var out: u8[>..] = [];
        out.append(token_value);
        return out, at + 2, true;
    }
    if tag == CODEC_NIBBLE_8 || tag == CODEC_HEX_8 {
        let packed, packed_end, packed_ok =
            codec_decode_packed(data, at, tag == CODEC_HEX_8);
        return packed, packed_end, packed_ok;
    }
    if tag != CODEC_BINARY_8 && tag != CODEC_BINARY_20 &&
       tag != CODEC_BINARY_32 {
        return [], at, false;
    }

    var length:      i64 = 0;
    var header_size: i64 = 0;
    if tag == CODEC_BINARY_8 {
        if at + 2 > data.len { return [], at, false; }
        length = data[at + 1];
        header_size = 2;
    } else if tag == CODEC_BINARY_20 {
        if at + 4 > data.len || (data[at + 1] & 240) != 0 {
            return [], at, false;
        }
        length = ((data[at + 1] as i64) << 16) |
                 ((data[at + 2] as i64) << 8) | data[at + 3];
        header_size = 4;
    } else {
        if at + 5 > data.len { return [], at, false; }
        length = ((data[at + 1] as i64) << 24) |
                 ((data[at + 2] as i64) << 16) |
                 ((data[at + 3] as i64) << 8) | data[at + 4];
        if length >= 2147483647 { return [], at, false; }
        header_size = 5;
    }
    if length > data.len - at - header_size { return [], at, false; }
    var out: u8[>..] = [];
    out.append(data[at + header_size..at + header_size + length]);
    return out, at + header_size + length, true;
}

fn codec_decode_string_with_dictionary(data: const u8[:], at: i64,
                                       dictionary: CodecTokenDictionary&)
    -> u8[>..], i64, bool {
    if at < 0 || at >= data.len { return [], at, false; }
    let tag = data[at];
    if tag >= CODEC_DICTIONARY_0 && tag <= CODEC_DICTIONARY_3 {
        if at + 2 > data.len { return [], at, false; }
        let value, ok =
            codec_dictionary_lookup(dictionary, tag - CODEC_DICTIONARY_0, data[at + 1]);
        if !ok { return [], at, false; }
        return value, at + 2, true;
    }
    return codec_decode_string(data, at);
}

fn codec_decode_string_options(data: const u8[:], at: i64,
                               dictionary: CodecTokenDictionary&,
                               use_dictionary: bool) -> u8[>..], i64, bool {
    if use_dictionary {
        return codec_decode_string_with_dictionary(data, at, dictionary);
    }
    return codec_decode_string(data, at);
}
