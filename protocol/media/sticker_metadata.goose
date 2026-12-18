import os;
import std;

namespace goose_wa;

struct StickerMetadata {
    pack_id:   u8[..128] = "",
    pack_name: u8[..128] = "",
    publisher: u8[..128] = "",
    emojis:    u8[..128] = "",
}

fn sticker_metadata(pack_name: u8[:], publisher: u8[:],
                    emojis: u8[:] = "") -> StickerMetadata {
    return StickerMetadata {
        pack_id: "", pack_name: pack_name, publisher: publisher,
        emojis:  emojis,
    };
}

fn json_escape_into(out: u8[>..]&, data: u8[:]) {
    let digits = "0123456789abcdef";
    for byte in data {
        if byte == '"' {
            out.append("\\\"");
        } else if byte == '\\' {
            out.append("\\\\");
        } else if byte == '\n' {
            out.append("\\n");
        } else if byte == '\r' {
            out.append("\\r");
        } else if byte == '\t' {
            out.append("\\t");
        } else if byte < 32 {
            out.append("\\u00");
            out.push(digits[(byte >> 4) as i64]);
            out.push(digits[(byte & 15) as i64]);
        } else {
            out.push(byte);
        }
    }
}

fn sticker_metadata_json(metadata: StickerMetadata) -> u8[>..] {
    var pack_id: u8[>..] = [];
    pack_id.append(metadata.pack_id);
    if pack_id.len == 0 {
        pack_id.append(metadata.publisher);
        pack_id.push('/');
        pack_id.append(metadata.pack_name);
    }
    var out: u8[>..] = [];
    out.append("{\"sticker-pack-id\":\"");
    json_escape_into(out, pack_id);
    out.append("\",\"sticker-pack-name\":\"");
    json_escape_into(out, metadata.pack_name);
    out.append("\",\"sticker-pack-publisher\":\"");
    json_escape_into(out, metadata.publisher);
    out.append("\",\"emojis\":[");
    var start: i64 = 0;
    var first = true;
    var cursor: i64 = 0;
    while cursor <= metadata.emojis.len {
        if cursor == metadata.emojis.len || metadata.emojis[cursor] == ',' {
            var emoji_start = start;
            var emoji_end = cursor;
            while emoji_start < emoji_end &&
                  metadata.emojis[emoji_start] == ' ' {
                emoji_start += 1;
            }
            while emoji_end > emoji_start &&
                  metadata.emojis[emoji_end - 1] == ' ' {
                emoji_end -= 1;
            }
            if emoji_end > emoji_start {
                if !first { out.push(','); }
                first = false;
                out.push('"');
                json_escape_into(
                    out, metadata.emojis[emoji_start..emoji_end]);
                out.push('"');
            }
            start = cursor + 1;
        }
        cursor += 1;
    }
    out.append("]}");
    return out;
}

fn sticker_metadata_exif(metadata: StickerMetadata) -> u8[>..] {
    let json = sticker_metadata_json(metadata);
    var out: u8[>..] = [];
    let header: u8[22] = [
        'I', 'I', 42, 0, 8, 0, 0, 0, 1, 0, 65, 87, 7, 0,
        0, 0, 0, 0, 22, 0, 0, 0,
    ];
    out.append(header);
    out[14] = (json.len & 255) as! u8;
    out[15] = ((json.len >> 8) & 255) as! u8;
    out[16] = ((json.len >> 16) & 255) as! u8;
    out[17] = ((json.len >> 24) & 255) as! u8;
    out.append(json);
    return out;
}

fn webp_read_le32(data: const u8[:], at: i64) -> i64 {
    return (data[at] as i64) | ((data[at + 1] as i64) << 8) |
           ((data[at + 2] as i64) << 16) | ((data[at + 3] as i64) << 24);
}

fn webp_write_le32(out: u8[>..]&, value: i64) {
    out.push((value & 255) as! u8);
    out.push(((value >> 8) & 255) as! u8);
    out.push(((value >> 16) & 255) as! u8);
    out.push(((value >> 24) & 255) as! u8);
}

fn webp_write_chunk(out: u8[>..]&, tag: u8[:], payload: const u8[:]) {
    out.append(tag);
    webp_write_le32(out, payload.len);
    out.append(payload);
    if payload.len % 2 == 1 { out.push(0); }
}

fn webp_with_sticker_metadata(webp: const u8[:],
                              metadata: StickerMetadata)
    -> u8[>..], bool {
    var empty: u8[>..] = [];
    let width, height, animated, webp_ok = webp_dimensions(webp);
    if !webp_ok || metadata.pack_name.len == 0 ||
       metadata.publisher.len == 0 {
        return empty, false;
    }
    if webp.len < 20 || webp_read_le32(webp, 4) + 8 > webp.len {
        return empty, false;
    }
    var chunks: u8[>..] = [];
    var has_vp8x = false;
    var cursor: i64 = 12;
    while cursor + 8 <= webp.len {
        let tag = webp[cursor..cursor + 4];
        let size = webp_read_le32(webp, cursor + 4);
        if size < 0 || cursor + 8 + size > webp.len {
            return empty, false;
        }
        let payload = webp[cursor + 8..cursor + 8 + size];
        if tag == "EXIF" {
            cursor += 8 + size + (size % 2);
            continue;
        }
        if tag == "VP8X" {
            if size != 10 { return empty, false; }
            has_vp8x = true;
            var flags: u8[>..] = [];
            flags.append(payload);
            flags[0] = flags[0] | 8;
            if animated { flags[0] = flags[0] | 2; }
            webp_write_chunk(chunks, tag, flags);
        } else {
            webp_write_chunk(chunks, tag, payload);
        }
        cursor += 8 + size + (size % 2);
    }
    if cursor > webp.len { return empty, false; }
    var out: u8[>..] = [];
    out.append("RIFF");
    var riff_size = 4 + chunks.len + 8 + sticker_metadata_exif(metadata).len;
    if sticker_metadata_exif(metadata).len % 2 == 1 { riff_size += 1; }
    if !has_vp8x { riff_size += 18; }
    webp_write_le32(out, riff_size);
    out.append("WEBP");
    if !has_vp8x {
        var vp8x: u8[>..] = [];
        vp8x.push(if animated { 10 } else { 8 });
        vp8x.append([0, 0, 0]);
        let canvas_width = width - 1;
        let canvas_height = height - 1;
        vp8x.push((canvas_width & 255) as! u8);
        vp8x.push(((canvas_width >> 8) & 255) as! u8);
        vp8x.push(((canvas_width >> 16) & 255) as! u8);
        vp8x.push((canvas_height & 255) as! u8);
        vp8x.push(((canvas_height >> 8) & 255) as! u8);
        vp8x.push(((canvas_height >> 16) & 255) as! u8);
        webp_write_chunk(out, "VP8X", vp8x);
    }
    out.append(chunks);
    webp_write_chunk(out, "EXIF", sticker_metadata_exif(metadata));
    return out, true;
}

fn parse_sticker_metadata(webp: const u8[:],
                          metadata: StickerMetadata&) -> bool {
    if webp.len < 20 || webp[0..4] != "RIFF" || webp[8..12] != "WEBP" {
        return false;
    }
    var cursor: i64 = 12;
    while cursor + 8 <= webp.len {
        let tag = webp[cursor..cursor + 4];
        let size = webp_read_le32(webp, cursor + 4);
        if size < 0 || cursor + 8 + size > webp.len { return false; }
        if tag == "EXIF" {
            let payload = webp[cursor + 8..cursor + 8 + size];
            let json_at = find_bytes(payload, "{");
            if json_at < 0 { return false; }
            let json = payload[json_at..];
            let pack_id, pack_id_ok =
                json_string_field(json, "sticker-pack-id");
            let pack_name, pack_name_ok =
                json_string_field(json, "sticker-pack-name");
            let publisher, publisher_ok =
                json_string_field(json, "sticker-pack-publisher");
            if !pack_name_ok && !publisher_ok { return false; }
            if pack_id_ok && pack_id.len <= 128 {
                metadata.pack_id = pack_id;
            }
            if pack_name_ok && pack_name.len <= 128 {
                metadata.pack_name = pack_name;
            }
            if publisher_ok && publisher.len <= 128 {
                metadata.publisher = publisher;
            }
            let emojis_at = find_bytes(json, "\"emojis\"");
            if emojis_at >= 0 {
                let open_at = find_bytes(json[emojis_at..], "[");
                let close_at = find_bytes(json[emojis_at..], "]");
                if open_at >= 0 && close_at > open_at {
                    let list = json[emojis_at + open_at + 1..
                                    emojis_at + close_at];
                    var joined: u8[>..] = [];
                    var at:     i64     = 0;
                    while at < list.len {
                        if list[at] != '"' { at += 1; continue; }
                        at += 1;
                        var emoji: u8[>..] = [];
                        var closed = false;
                        while at < list.len {
                            if list[at] == '"' {
                                closed = true;
                                at += 1;
                                break;
                            }
                            if list[at] == '\\' && at + 1 < list.len {
                                at += 1;
                            }
                            emoji.push(list[at]);
                            at += 1;
                        }
                        if closed && emoji.len > 0 {
                            if joined.len > 0 { joined.push(','); }
                            joined.append(emoji);
                        }
                    }
                    if joined.len <= 128 { metadata.emojis = joined; }
                }
            }
            return true;
        }
        cursor += 8 + size + (size % 2);
    }
    return false;
}

fn send_sticker_message_with_metadata(
    transport:  Transport&, session: NoiseSession&,
    pending:    PendingNodes&, ids: RequestIds&,
    device:     DeviceIdentity, store: SignalStore&,
    store_path: u8[:], recipient_phone: u8[:],
    plaintext: const u8[:], metadata: StickerMetadata)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("sticker");
    let tagged, tagged_ok =
        webp_with_sticker_metadata(plaintext, metadata);
    if !tagged_ok {
        noise_set_error(session,
            "sticker must be WebP with pack name and publisher");
        return result, false;
    }
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_sticker_media(connection, tagged);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone, wa_sticker_message_bytes(uploaded), "media",
        "sticker", result);
    return result, sent;
}

fn send_group_sticker_message_with_metadata(
    transport:  Transport&, session: NoiseSession&,
    pending:    PendingNodes&, ids: RequestIds&,
    device:     DeviceIdentity, store: SignalStore&,
    store_path: u8[:], group: JID,
    plaintext: const u8[:], metadata: StickerMetadata)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("sticker");
    let tagged, tagged_ok =
        webp_with_sticker_metadata(plaintext, metadata);
    if !tagged_ok {
        noise_set_error(session,
            "sticker must be WebP with pack name and publisher");
        return result, false;
    }
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_sticker_media(connection, tagged);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group, wa_sticker_message_bytes(uploaded), "media", "sticker",
        result);
    return result, sent;
}
