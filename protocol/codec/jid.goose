namespace goose_wa;

fn codec_encode_jid_components(user: u8[:], server: u8[:],
                                agent:      u8, device: u16,
                                integrator: u16,
                                dictionary: CodecTokenDictionary&,
                                use_dictionary: bool) -> u8[>..], bool {
    var out: u8[>..] = [];
    if server == "msgr" {
        out.push(CODEC_FB_JID);
        let user_bytes, user_ok =
            codec_encode_string_options(user, dictionary, use_dictionary);
        if !user_ok { return out, false; }
        out.append(user_bytes);
        codec_write_u16be(out, device);
        let server_bytes, server_ok =
            codec_encode_string_options(server, dictionary, use_dictionary);
        if !server_ok { return [], false; }
        out.append(server_bytes);
        return out, true;
    }
    if server == "interop" {
        out.push(CODEC_INTEROP_JID);
        let user_bytes, user_ok =
            codec_encode_string_options(user, dictionary, use_dictionary);
        if !user_ok { return out, false; }
        out.append(user_bytes);
        codec_write_u16be(out, device);
        codec_write_u16be(out, integrator);
        let server_bytes, server_ok =
            codec_encode_string_options(server, dictionary, use_dictionary);
        if !server_ok { return [], false; }
        out.append(server_bytes);
        return out, true;
    }
    let ad_jid = ((server == "s.whatsapp.net" || server == "lid") &&
                  device > 0) ||
                 server == "hosted" || server == "hosted.lid";
    if ad_jid {
        if device > 255 { return out, false; }
        out.push(CODEC_AD_JID);
        out.push(agent);
        out.push(device as! u8);
        let user_bytes, user_ok =
            codec_encode_string_options(user, dictionary, use_dictionary);
        if !user_ok { return [], false; }
        out.append(user_bytes);
        return out, true;
    }

    if server.len == 0 { return out, false; }
    out.push(CODEC_JID_PAIR);
    if user.len == 0 {
        out.push(signal::CODEC_LIST_EMPTY);
    } else {
        let user_bytes, user_ok =
            codec_encode_string_options(user, dictionary, use_dictionary);
        if !user_ok { return [], false; }
        out.append(user_bytes);
    }
    let server_bytes, server_ok =
        codec_encode_string_options(server, dictionary, use_dictionary);
    if !server_ok { return [], false; }
    out.append(server_bytes);
    return out, true;
}

fn codec_write_u16be(out: u8[>..]&, value: u16) {
    out.push((value >> 8) as! u8);
    out.push(value as! u8);
}

fn codec_read_u16be(data: const u8[:], at: i64) -> u16, i64, bool {
    if at < 0 || at + 2 > data.len { return 0, at, false; }
    return (((data[at] as u16) << 8) | data[at + 1]), at + 2, true;
}

fn codec_decode_jid_components(data: const u8[:], at: i64,
                               dictionary: CodecTokenDictionary&,
                               use_dictionary: bool)
    -> u8[>..], u8[>..], u8, u16, u16, i64, bool {
    if at < 0 || at >= data.len { return [], [], 0, 0, 0, at, false; }
    if data[at] == CODEC_JID_PAIR {
        var cursor = at + 1;
        var user: u8[>..] = [];
        if cursor >= data.len { return [], [], 0, 0, 0, at, false; }
        if data[cursor] == signal::CODEC_LIST_EMPTY {
            cursor += 1;
        } else {
            let decoded_user, user_end, user_ok =
                codec_decode_string_options(data, cursor, dictionary, use_dictionary);
            if !user_ok { return [], [], 0, 0, 0, at, false; }
            user.append(decoded_user);
            cursor = user_end;
        }
        let server, server_end, server_ok =
            codec_decode_string_options(data, cursor, dictionary, use_dictionary);
        if !server_ok || server.len == 0 || user.len > 64 || server.len > 64 {
            return [], [], 0, 0, 0, at, false;
        }
        return user, server, 0, 0, 0, server_end, true;
    }
    if data[at] == CODEC_FB_JID {
        let user, user_end, user_ok =
            codec_decode_string_options(data, at + 1, dictionary, use_dictionary);
        if !user_ok || user.len > 64 { return [], [], 0, 0, 0, at, false; }
        let device, device_end, device_ok = codec_read_u16be(data, user_end);
        if !device_ok { return [], [], 0, 0, 0, at, false; }
        let server, server_end, server_ok =
            codec_decode_string_options(data, device_end, dictionary, use_dictionary);
        if !server_ok || server != "msgr" {
            return [], [], 0, 0, 0, at, false;
        }
        return user, server, 0, device, 0, server_end, true;
    }
    if data[at] == CODEC_INTEROP_JID {
        let user, user_end, user_ok =
            codec_decode_string_options(data, at + 1, dictionary, use_dictionary);
        if !user_ok || user.len > 64 { return [], [], 0, 0, 0, at, false; }
        let device, device_end, device_ok = codec_read_u16be(data, user_end);
        if !device_ok { return [], [], 0, 0, 0, at, false; }
        let integrator, integrator_end, integrator_ok =
            codec_read_u16be(data, device_end);
        if !integrator_ok { return [], [], 0, 0, 0, at, false; }
        let server, server_end, server_ok =
            codec_decode_string_options(data, integrator_end, dictionary, use_dictionary);
        if !server_ok || server != "interop" {
            return [], [], 0, 0, 0, at, false;
        }
        return user, server, 0, device, integrator, server_end, true;
    }
    if data[at] == CODEC_AD_JID {
        if at + 3 > data.len { return [], [], 0, 0, 0, at, false; }
        let agent = data[at + 1];
        let device = data[at + 2];
        let user, user_end, user_ok =
            codec_decode_string_options(data, at + 3, dictionary, use_dictionary);
        if !user_ok || user.len > 64 { return [], [], 0, 0, 0, at, false; }
        let server = if agent == 1 { "lid" }
                     else if agent == 128 { "hosted" }
                     else if agent == 129 { "hosted.lid" }
                     else { "s.whatsapp.net" };
        var server_bytes: u8[>..] = [];
        server_bytes.append(server);
        return user, server_bytes, agent, device, 0, user_end, true;
    }
    return [], [], 0, 0, 0, at, false;
}
