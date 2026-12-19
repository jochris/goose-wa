import base64;
import os;
import std;

namespace goose_wa;

struct MediaConnection {
    auth:  u8[..4096] = "",
    hosts: u8[..4096] = "",
}

struct UploadedImage {
    url:             u8[..1024],
    direct_path:     u8[..1024],
    media_key:       u8[..64],
    file_sha256:     u8[..64],
    file_enc_sha256: u8[..64],
    file_length:     i64,
    mimetype:        u8[..64],
    width:           i64,
    height:          i64,
}

struct ImageInfo {
    url:             u8[..1024] = "",
    direct_path:     u8[..1024] = "",
    mimetype:        u8[..64]   = "",
    caption:         u8[..1024] = "",
    media_key:       u8[..64]   = "",
    file_sha256:     u8[..64]   = "",
    file_enc_sha256: u8[..64]   = "",
    file_length:     i64        = 0,
    width:           i64        = 0,
    height:          i64        = 0,
}

fn query_media_connection(transport: Transport&, session: NoiseSession&,
                          pending: PendingNodes&, ids: RequestIds&,
                          connection: MediaConnection&) -> bool {
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = signal::binary_node_add(request, -1, "iq");
    if root < 0 { return false; }
    signal::binary_node_add_attribute(request, root, "id", id);
    signal::binary_node_add_attribute(request, root, "xmlns", "w:m");
    signal::binary_node_add_attribute(request, root, "type", "set");
    binary_node_add_jid_attribute(
        request, root, "to", signal::new_jid("", "s.whatsapp.net"));
    signal::binary_node_add(request, root, "media_conn");
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 75000) {
        noise_set_error(session, "media connection query timed out");
        return false;
    }
    if iq_is_error(response) {
        noise_set_error(session, "media connection query was refused");
        return false;
    }
    let media_node = signal::node_child(response, 0, "media_conn");
    if media_node < 0 {
        noise_set_error(session, "media connection response is invalid");
        return false;
    }
    let auth, auth_ok = signal::node_attribute(response, media_node, "auth");
    if !auth_ok || auth.len == 0 {
        noise_set_error(session, "media connection auth is missing");
        return false;
    }
    if auth.len > 4096 { noise_set_error(session, "media connection auth is too long"); return false; }
    connection.auth = auth;
    connection.hosts = "";
    for child in signal::node_children(response, media_node) {
        if signal::node_tag(response, child) != "host" { continue; }
        let hostname, hostname_ok =
            signal::node_attribute(response, child, "hostname");
        if hostname_ok && hostname.len > 0 {
            if connection.hosts.len > 0 { connection.hosts.push('\n'); }
            connection.hosts.append(hostname);
        }
    }
    if connection.hosts.len == 0 {
        noise_set_error(session, "media connection has no hosts");
        return false;
    }
    return true;
}

fn media_connection_hosts(connection: MediaConnection) -> u8[>..] {
    var hosts: u8[>..] = [];
    var start: i64     = 0;
    for i in connection.hosts.len + 1 {
        if i == connection.hosts.len || connection.hosts[i] == '\n' {
            if i > start {
                var host: u8[>..] = [];
                host.append(connection.hosts[start..i]);
                hosts.push(host.len as! u8);
                hosts.append(host);
            }
            start = i + 1;
        }
    }
    return hosts;
}

fn media_host_at(hosts: u8[:], wanted: i64) -> u8[>..], bool {
    var cursor: i64 = 0;
    var index:  i64 = 0;
    while cursor < hosts.len {
        let length = hosts[cursor] as i64;
        cursor += 1;
        if cursor + length > hosts.len { return [], false; }
        if index == wanted {
            var host: u8[>..] = [];
            host.append(hosts[cursor..cursor + length]);
            return host, true;
        }
        cursor += length;
        index += 1;
    }
    return [], false;
}

fn media_host_count(hosts: u8[:]) -> i64 {
    var cursor: i64 = 0;
    var count:  i64 = 0;
    while cursor < hosts.len {
        let length = hosts[cursor] as i64;
        cursor += 1 + length;
        if cursor > hosts.len { return count; }
        count += 1;
    }
    return count;
}

fn image_dimensions(data: const u8[:]) -> i64, i64, u8[>..], bool {
    if data.len >= 24 && data[0] == 137 && data[1] == 'P' &&
       data[2] == 'N' && data[3] == 'G' {
        let width = ((data[16] as i64) << 24) | ((data[17] as i64) << 16) |
                    ((data[18] as i64) << 8) | (data[19]);
        let height = ((data[20] as i64) << 24) | ((data[21] as i64) << 16) |
                     ((data[22] as i64) << 8) | (data[23]);
        return width, height, "image/png", width > 0 && height > 0;
    }
    if data.len >= 10 && data[0] == 'G' && data[1] == 'I' &&
       data[2] == 'F' {
        let width = (data[6]) | ((data[7] as i64) << 8);
        let height = (data[8]) | ((data[9] as i64) << 8);
        return width, height, "image/gif", width > 0 && height > 0;
    }
    if data.len < 4 || data[0] != 255 || data[1] != 216 {
        return 0, 0, [], false;
    }
    var cursor: i64 = 2;
    while cursor + 9 < data.len {
        if data[cursor] != 255 { return 0, 0, [], false; }
        var marker = data[cursor + 1];
        while marker == 255 && cursor + 2 < data.len {
            cursor += 1;
            marker = data[cursor + 1];
        }
        if marker == 216 || marker == 1 ||
           (marker >= 208 && marker <= 215) {
            cursor += 2;
            continue;
        }
        if cursor + 4 > data.len { break; }
        let segment_length =
            ((data[cursor + 2] as i64) << 8) | (data[cursor + 3]);
        if segment_length < 2 || cursor + 2 + segment_length > data.len {
            break;
        }
        if (marker >= 192 && marker <= 207) && marker != 196 &&
           marker != 200 && marker != 204 && segment_length >= 7 {
            let height =
                ((data[cursor + 5] as i64) << 8) | (data[cursor + 6]);
            let width =
                ((data[cursor + 7] as i64) << 8) | (data[cursor + 8]);
            return width, height, "image/jpeg", width > 0 && height > 0;
        }
        cursor += 2 + segment_length;
    }
    return 0, 0, [], false;
}

fn media_expanded_keys(media_key: const u8[:])
    -> u8[>..], u8[>..], u8[>..], bool {
    if media_key.len != 32 { return [], [], [], false; }
    let expanded, expanded_ok =
        signal::hkdf_sha256([], media_key, "WhatsApp Image Keys", 112);
    if !expanded_ok || expanded.len != 112 {
        return [], [], [], false;
    }
    var iv:         u8[>..] = [];
    var cipher_key: u8[>..] = [];
    var mac_key:    u8[>..] = [];
    iv.append(expanded[..16]);
    cipher_key.append(expanded[16..48]);
    mac_key.append(expanded[48..80]);
    return iv, cipher_key, mac_key, true;
}

fn encrypt_image_media(plaintext: const u8[:], media_key: const u8[:])
    -> u8[>..], u8[>..], u8[>..], bool {
    let iv, cipher_key, mac_key, keys_ok = media_expanded_keys(media_key);
    if !keys_ok { return [], [], [], false; }
    let ciphertext, cipher_ok = signal::aes_cbc_encrypt(cipher_key, iv, plaintext);
    if !cipher_ok { return [], [], [], false; }
    var mac_input: u8[>..] = [];
    mac_input.append(iv);
    mac_input.append(ciphertext);
    let mac, mac_ok = signal::hmac_sha256(mac_key, mac_input);
    if !mac_ok { return [], [], [], false; }
    var encrypted: u8[>..] = [];
    encrypted.append(ciphertext);
    encrypted.append(mac[..10]);
    let file_sha256, file_hash_ok = signal::sha256(plaintext);
    let file_enc_sha256, enc_hash_ok = signal::sha256(encrypted);
    if !file_hash_ok || !enc_hash_ok { return [], [], [], false; }
    var plain_hash: u8[>..] = [];
    var enc_hash:   u8[>..] = [];
    plain_hash.append(file_sha256);
    enc_hash.append(file_enc_sha256);
    return encrypted, plain_hash, enc_hash, true;
}

fn decrypt_image_media(encrypted: const u8[:], media_key: const u8[:],
                       file_sha256: const u8[:],
                       file_enc_sha256: const u8[:])
    -> u8[>..], bool {
    if encrypted.len <= 10 || file_sha256.len != 32 ||
       file_enc_sha256.len != 32 {
        return [], false;
    }
    let enc_hash, enc_hash_ok = signal::sha256(encrypted);
    if !enc_hash_ok || enc_hash != file_enc_sha256 { return [], false; }
    let iv, cipher_key, mac_key, keys_ok = media_expanded_keys(media_key);
    if !keys_ok { return [], false; }
    let ciphertext = encrypted[..encrypted.len - 10];
    var mac_input: u8[>..] = [];
    mac_input.append(iv);
    mac_input.append(ciphertext);
    let mac, mac_ok = signal::hmac_sha256(mac_key, mac_input);
    if !mac_ok || mac[..10] != encrypted[encrypted.len - 10..] {
        return [], false;
    }
    let plaintext, plain_ok = signal::aes_cbc_decrypt(cipher_key, iv, ciphertext);
    if !plain_ok { return [], false; }
    let plain_hash, plain_hash_ok = signal::sha256(plaintext);
    if !plain_hash_ok || plain_hash != file_sha256 { return [], false; }
    return plaintext, true;
}

fn base64_url_encode(data: const u8[:], padded: bool) -> u8[>..] {
    var encoded: u8[>..] = [];
    base64::encode(encoded, data);
    var out: u8[>..] = [];
    for byte in encoded {
        if byte == '+' { out.push('-'); }
        else if byte == '/' { out.push('_'); }
        else if byte != '=' || padded { out.push(byte); }
    }
    return out;
}

fn url_query_escape(data: u8[:]) -> u8[>..] {
    let digits = "0123456789ABCDEF";
    var out: u8[>..] = [];
    for byte in data {
        if (byte >= 'A' && byte <= 'Z') ||
           (byte >= 'a' && byte <= 'z') ||
           (byte >= '0' && byte <= '9') || byte == '-' || byte == '_' ||
           byte == '.' || byte == '~' {
            out.push(byte);
        } else {
            out.push('%');
            out.push(digits[(byte >> 4) as i64]);
            out.push(digits[(byte & 15) as i64]);
        }
    }
    return out;
}

fn json_string_field(data: u8[:], wanted: u8[:]) -> u8[>..], bool {
    var needle: u8[>..] = [];
    needle.push('"');
    needle.append(wanted);
    needle.append("\":\"");
    let at = find_bytes(data, needle);
    if at < 0 { return [], false; }
    var cursor = at + needle.len;
    var out: u8[>..] = [];
    while cursor < data.len {
        let byte = data[cursor];
        cursor += 1;
        if byte == '"' { return out, true; }
        if byte == '\\' {
            if cursor >= data.len { return [], false; }
            let escaped = data[cursor];
            cursor += 1;
            if escaped == '/' { out.push('/'); }
            else if escaped == '\\' { out.push('\\'); }
            else if escaped == '"' { out.push('"'); }
            else if escaped == 'n' { out.push('\n'); }
            else if escaped == 'r' { out.push('\r'); }
            else if escaped == 't' { out.push('\t'); }
            else { return [], false; }
        } else {
            out.push(byte);
        }
    }
    return [], false;
}

fn upload_image_media(connection: MediaConnection, plaintext: const u8[:])
    -> UploadedImage, u8[>..], bool {
    var uploaded = UploadedImage {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: plaintext.len, mimetype: "",
        width:           0, height: 0,
    };
    let width, height, mimetype, image_ok = image_dimensions(plaintext);
    if !image_ok {
        return uploaded, "image must be JPEG, PNG, or GIF", false;
    }
    uploaded.width = width;
    uploaded.height = height;
    uploaded.mimetype = mimetype;
    var media_key: u8[32] = [0; 32];
    if !random_bytes(media_key) {
        return uploaded, "media key generation failed", false;
    }
    uploaded.media_key = media_key;
    let encrypted, file_sha256, file_enc_sha256, encrypt_ok =
        encrypt_image_media(plaintext, media_key);
    if !encrypt_ok {
        return uploaded, "image media encryption failed", false;
    }
    uploaded.file_sha256 = file_sha256;
    uploaded.file_enc_sha256 = file_enc_sha256;
    let token = base64_url_encode(file_enc_sha256, false);
    var path: u8[>..] = [];
    path.append("/mms/image/");
    path.append(token);
    path.append("?auth=");
    path.append(url_query_escape(connection.auth));
    path.append("&token=");
    path.append(token);
    let hosts = media_connection_hosts(connection);
    var last_error: u8[>..] = [];
    last_error.append("media upload failed");
    for i in media_host_count(hosts) {
        let host, host_ok = media_host_at(hosts, i);
        if !host_ok { continue; }
        let response, error, request_ok = https_request(
            host, "POST", path, encrypted, "application/octet-stream");
        if !request_ok {
            last_error = copy(error);
            continue;
        }
        if response.status != 200 {
            last_error = [];
            last_error.append("media upload HTTP ");
            format(last_error, response.status);
            continue;
        }
        let url, url_ok = json_string_field(response.body, "url");
        let direct_path, direct_ok =
            json_string_field(response.body, "direct_path");
        if !url_ok || !direct_ok || direct_path.len == 0 ||
           url.len > 1024 || direct_path.len > 1024 {
            last_error = [];
            last_error.append("media upload response is invalid");
            continue;
        }
        uploaded.url = url;
        uploaded.direct_path = direct_path;
        return uploaded, [], true;
    }
    return uploaded, last_error, false;
}

fn download_image_media(connection: MediaConnection, image: ImageInfo)
    -> u8[>..], u8[>..], bool {
    if image.direct_path.len == 0 || image.direct_path[0] != '/' {
        return [], "image direct path is invalid", false;
    }
    var path: u8[>..] = [];
    path.append(image.direct_path);
    path.append(if find_bytes(image.direct_path, "?") >= 0 { "&" }
                else { "?" });
    path.append("hash=");
    path.append(url_query_escape(
        base64_url_encode(image.file_enc_sha256, true)));
    path.append("&mms-type=image&__wa-mms=");
    let hosts = media_connection_hosts(connection);
    var last_error: u8[>..] = [];
    last_error.append("media download failed");
    for i in media_host_count(hosts) {
        let host, host_ok = media_host_at(hosts, i);
        if !host_ok { continue; }
        let response, error, request_ok =
            https_request(host, "GET", path, [], "");
        if !request_ok {
            last_error = copy(error);
            continue;
        }
        if response.status != 200 {
            last_error = [];
            last_error.append("media download HTTP ");
            format(last_error, response.status);
            continue;
        }
        let plaintext, decrypt_ok = decrypt_image_media(
            response.body, image.media_key, image.file_sha256,
            image.file_enc_sha256);
        if !decrypt_ok {
            return [], "downloaded image failed integrity checks", false;
        }
        if image.file_length > 0 && plaintext.len != image.file_length {
            return [], "downloaded image length does not match", false;
        }
        return plaintext, [], true;
    }
    return [], last_error, false;
}

fn wa_image_message_bytes(uploaded: UploadedImage, caption: u8[:])
    -> u8[>..] {
    var image: u8[>..] = [];
    signal::proto_field_bytes(image, 1, uploaded.url);
    signal::proto_field_bytes(image, 2, uploaded.mimetype);
    if caption.len > 0 { signal::proto_field_bytes(image, 3, caption); }
    signal::proto_field_bytes(image, 4, uploaded.file_sha256);
    signal::proto_field_varint(image, 5, uploaded.file_length as u64);
    signal::proto_field_varint(image, 6, uploaded.height as u64);
    signal::proto_field_varint(image, 7, uploaded.width as u64);
    signal::proto_field_bytes(image, 8, uploaded.media_key);
    signal::proto_field_bytes(image, 9, uploaded.file_enc_sha256);
    signal::proto_field_bytes(image, 11, uploaded.direct_path);
    signal::proto_field_varint(image, 12, (time_ns() / 1000000000) as u64);
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 3, image);
    return out;
}

fn proto_bytes_field(data: u8[:], wanted: i64) -> u8[>..], bool {
    let start, length, ok = signal::proto_find_bytes(data, wanted);
    if !ok { return [], false; }
    var out: u8[>..] = [];
    out.append(data[start..start + length]);
    return out, true;
}

fn parse_image_info(data: u8[:], image: ImageInfo&) -> bool {
    var current: u8[>..] = [];
    current.append(data);
    for depth in 8 {
        let image_bytes, image_ok = proto_bytes_field(current, 3);
        if image_ok {
            let url, url_ok = proto_bytes_field(image_bytes, 1);
            let mimetype, mimetype_ok = proto_bytes_field(image_bytes, 2);
            let caption, caption_ok = proto_bytes_field(image_bytes, 3);
            let file_sha256, file_hash_ok =
                proto_bytes_field(image_bytes, 4);
            let file_length, file_length_ok =
                signal::proto_find_varint(image_bytes, 5);
            let height, height_ok = signal::proto_find_varint(image_bytes, 6);
            let width, width_ok = signal::proto_find_varint(image_bytes, 7);
            let media_key, media_key_ok = proto_bytes_field(image_bytes, 8);
            let file_enc_sha256, enc_hash_ok =
                proto_bytes_field(image_bytes, 9);
            let direct_path, direct_ok =
                proto_bytes_field(image_bytes, 11);
            if !file_hash_ok || !media_key_ok || !enc_hash_ok ||
               !direct_ok {
                return false;
            }
            if (url_ok && url.len > 1024) ||
               (mimetype_ok && mimetype.len > 64) ||
               (caption_ok && caption.len > 1024) ||
               file_sha256.len > 64 || media_key.len > 64 ||
               file_enc_sha256.len > 64 || direct_path.len > 1024 {
                return false;
            }
            if url_ok { image.url = url; }
            if mimetype_ok { image.mimetype = mimetype; }
            if caption_ok { image.caption = caption; }
            image.file_sha256 = file_sha256;
            image.file_length =
                if file_length_ok { file_length as i64 } else { 0 };
            image.height = if height_ok { height as i64 } else { 0 };
            image.width = if width_ok { width as i64 } else { 0 };
            image.media_key = media_key;
            image.file_enc_sha256 = file_enc_sha256;
            image.direct_path = direct_path;
            return true;
        }
        var unwrapped = false;
        let dsm, dsm_ok = proto_bytes_field(current, 31);
        if dsm_ok {
            let inner, inner_ok = proto_bytes_field(dsm, 2);
            if inner_ok {
                current = copy(inner);
                unwrapped = true;
            }
        }
        if !unwrapped {
            let wrappers: i64[4] = [40, 37, 55, 59];
            for field in wrappers {
                let wrapper, wrapper_ok = proto_bytes_field(current, field);
                if !wrapper_ok { continue; }
                let inner, inner_ok = proto_bytes_field(wrapper, 1);
                if inner_ok {
                    current = copy(inner);
                    unwrapped = true;
                    break;
                }
            }
        }
        if !unwrapped { return false; }
    }
    return false;
}
