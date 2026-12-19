import os;
import std;

namespace goose_wa;

struct UploadedMedia {
    url:             u8[..1024],
    direct_path:     u8[..1024],
    media_key:       u8[..64],
    file_sha256:     u8[..64],
    file_enc_sha256: u8[..64],
    file_length:     i64,
    mimetype:        u8[..128],
    file_name:       u8[..512]  = "",
    title:           u8[..512]  = "",
    caption:         u8[..1024] = "",
    page_count:      i64        = 0,
    gif_playback:    bool       = false,
    width:           i64,
    height:          i64,
    seconds:         i64,
    ptt:             bool,
    is_animated:     bool,
}

struct StickerInfo {
    url:             u8[..1024] = "",
    direct_path:     u8[..1024] = "",
    mimetype:        u8[..96]   = "",
    media_key:       u8[..64]   = "",
    file_sha256:     u8[..64]   = "",
    file_enc_sha256: u8[..64]   = "",
    file_length:     i64        = 0,
    width:           i64        = 0,
    height:          i64        = 0,
    is_animated:     bool       = false,
}

struct AudioInfo {
    url:             u8[..1024] = "",
    direct_path:     u8[..1024] = "",
    mimetype:        u8[..96]   = "",
    media_key:       u8[..64]   = "",
    file_sha256:     u8[..64]   = "",
    file_enc_sha256: u8[..64]   = "",
    file_length:     i64        = 0,
    seconds:         i64        = 0,
    ptt:             bool       = false,
    waveform:        u8[..128]  = "",
}

fn media_expanded_keys_for(media_key: const u8[:], info: u8[:])
    -> u8[>..], u8[>..], u8[>..], bool {
    if media_key.len != 32 { return [], [], [], false; }
    let expanded, expanded_ok = signal::hkdf_sha256([], media_key, info, 112);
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

fn encrypt_media_for(plaintext: const u8[:], media_key: const u8[:],
                     info: u8[:]) -> u8[>..], u8[>..], u8[>..], bool {
    let iv, cipher_key, mac_key, keys_ok =
        media_expanded_keys_for(media_key, info);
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

fn decrypt_media_for(encrypted: const u8[:], media_key: const u8[:],
                     file_sha256: const u8[:],
                     file_enc_sha256: const u8[:], info: u8[:])
    -> u8[>..], bool {
    if encrypted.len <= 10 || file_sha256.len != 32 ||
       file_enc_sha256.len != 32 {
        return [], false;
    }
    let enc_hash, enc_hash_ok = signal::sha256(encrypted);
    if !enc_hash_ok || enc_hash != file_enc_sha256 { return [], false; }
    let iv, cipher_key, mac_key, keys_ok =
        media_expanded_keys_for(media_key, info);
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

fn upload_media_for(connection: MediaConnection,
                    plaintext: const u8[:], mms_type: u8[:],
                    key_info: u8[:]) -> UploadedMedia, u8[>..], bool {
    var uploaded = UploadedMedia {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: plaintext.len, mimetype: "",
        width:           0, height: 0, seconds: 0, ptt: false, is_animated: false,
    };
    if plaintext.len == 0 {
        return uploaded, "media file is empty", false;
    }
    var media_key: u8[32] = [0; 32];
    if !random_bytes(media_key) {
        return uploaded, "media key generation failed", false;
    }
    uploaded.media_key = media_key;
    let encrypted, file_sha256, file_enc_sha256, encrypt_ok =
        encrypt_media_for(plaintext, media_key, key_info);
    if !encrypt_ok {
        return uploaded, "media encryption failed", false;
    }
    uploaded.file_sha256 = file_sha256;
    uploaded.file_enc_sha256 = file_enc_sha256;
    let token = base64_url_encode(file_enc_sha256, false);
    var path: u8[>..] = [];
    path.append("/mms/");
    path.append(mms_type);
    path.push('/');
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

fn download_media_for(connection: MediaConnection,
                      direct_path: u8[:], media_key: u8[:],
                      file_sha256: u8[:], file_enc_sha256: u8[:],
                      file_length: i64, mms_type: u8[:],
                      key_info: u8[:]) -> u8[>..], u8[>..], bool {
    if direct_path.len == 0 || direct_path[0] != '/' {
        return [], "media direct path is invalid", false;
    }
    var path: u8[>..] = [];
    path.append(direct_path);
    path.append(if find_bytes(direct_path, "?") >= 0 { "&" }
                else { "?" });
    path.append("hash=");
    path.append(url_query_escape(
        base64_url_encode(file_enc_sha256, true)));
    path.append("&mms-type=");
    path.append(mms_type);
    path.append("&__wa-mms=");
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
        let plaintext, decrypt_ok = decrypt_media_for(
            response.body, media_key, file_sha256, file_enc_sha256,
            key_info);
        if !decrypt_ok {
            return [], "downloaded media failed integrity checks", false;
        }
        if file_length > 0 && plaintext.len != file_length {
            return [], "downloaded media length does not match", false;
        }
        return plaintext, [], true;
    }
    return [], last_error, false;
}

fn webp_dimensions(data: const u8[:]) -> i64, i64, bool, bool {
    if data.len < 30 || data[0..4] != "RIFF" || data[8..12] != "WEBP" {
        return 0, 0, false, false;
    }
    let animated = find_bytes(data, "ANIM") >= 0 &&
                   find_bytes(data, "ANIM") < 64;
    if data[12..16] == "VP8X" && data.len >= 30 {
        let width = 1 + (data[24] as i64) + ((data[25] as i64) << 8) +
                    ((data[26] as i64) << 16);
        let height = 1 + (data[27] as i64) + ((data[28] as i64) << 8) +
                     ((data[29] as i64) << 16);
        return width, height, animated, width > 0 && height > 0;
    }
    if data[12..16] == "VP8L" && data.len >= 25 && data[20] == 47 {
        let bits = data[21] | ((data[22] as i64) << 8) |
                   ((data[23] as i64) << 16) | ((data[24] as i64) << 24);
        let width = 1 + (bits & 16383);
        let height = 1 + ((bits >> 14) & 16383);
        return width, height, animated, width > 0 && height > 0;
    }
    if data[12..15] == "VP8" && data.len >= 30 {
        var cursor: i64 = 20;
        if cursor + 10 > data.len { return 0, 0, animated, false; }
        if data[cursor + 3] != 157 || data[cursor + 4] != 1 ||
           data[cursor + 5] != 42 {
            return 0, 0, animated, false;
        }
        let width = (data[cursor + 6] |
                     ((data[cursor + 7] as i64) << 8)) & 16383;
        let height = (data[cursor + 8] |
                      ((data[cursor + 9] as i64) << 8)) & 16383;
        return width, height, animated, width > 0 && height > 0;
    }
    return 0, 0, animated, false;
}

fn audio_mimetype(data: const u8[:]) -> u8[>..], bool {
    if data.len >= 4 && data[0..4] == "OggS" {
        if find_bytes(data, "OpusHead") >= 0 &&
           find_bytes(data, "OpusHead") < 128 {
            return "audio/ogg; codecs=opus", true;
        }
        return "audio/ogg", true;
    }
    if data.len >= 3 && data[0..3] == "ID3" {
        return "audio/mpeg", true;
    }
    if data.len >= 2 && data[0] == 255 &&
       (data[1] & 224) == 224 {
        return "audio/mpeg", true;
    }
    if data.len >= 12 && data[0..4] == "RIFF" && data[8..12] == "WAVE" {
        return "audio/wav", true;
    }
    if data.len >= 8 && data[4..8] == "ftyp" {
        return "audio/mp4", true;
    }
    if data.len >= 4 && data[0..4] == "fLaC" {
        return "audio/flac", true;
    }
    return [], false;
}

fn ogg_opus_seconds(data: const u8[:]) -> i64 {
    if data.len < 27 || data[0..4] != "OggS" { return 0; }
    var sample_rate: i64 = 48000;
    let head_at = find_bytes(data, "OpusHead");
    if head_at >= 0 && head_at + 16 <= data.len {
        let rate = (data[head_at + 12]) |
                   ((data[head_at + 13] as i64) << 8) |
                   ((data[head_at + 14] as i64) << 16) |
                   ((data[head_at + 15] as i64) << 24);
        if rate > 0 { sample_rate = rate; }
    }
    var last_granule: i64 = 0;
    var cursor:       i64 = 0;
    while cursor + 27 <= data.len {
        let at = find_bytes(data[cursor..], "OggS");
        if at < 0 { break; }
        let page = cursor + at;
        if page + 27 > data.len { break; }
        var granule: i64 = 0;
        for i in 8 {
            granule = granule |
                      ((data[page + 6 + i] as i64) << (i * 8));
        }
        if granule > 0 && granule < 9000000000000 {
            last_granule = granule;
        }
        let segments = data[page + 26];
        if page + 27 + segments > data.len { break; }
        var body_length: i64 = 0;
        for i in segments {
            body_length += data[page + 27 + i];
        }
        cursor = page + 27 + segments + body_length;
        if cursor <= page { break; }
    }
    if last_granule <= 0 { return 0; }
    let seconds = (last_granule + sample_rate - 1) / sample_rate;
    if seconds < 1 { return 1; }
    return seconds;
}

fn audio_waveform(data: const u8[:]) -> u8[>..] {
    var waveform: u8[>..] = [];
    if data.len == 0 { return waveform; }
    for bucket in 64 {
        let start = bucket * data.len / 64;
        var finish = (bucket + 1) * data.len / 64;
        if finish <= start { finish = start + 1; }
        if finish > data.len { finish = data.len; }
        var peak: i64 = 0;
        var cursor = start;
        while cursor < finish {
            var value = data[cursor] as i64 - 128;
            if value < 0 { value = -value; }
            if value > peak { peak = value; }
            cursor += 16;
        }
        var level = peak * 100 / 128;
        if level > 100 { level = 100; }
        waveform.push(level as! u8);
    }
    return waveform;
}

fn unwrap_wa_message(data: u8[:]) -> u8[>..], bool {
    var current: u8[>..] = [];
    current.append(data);
    for depth in 8 {
        let dsm, dsm_ok = proto_bytes_field(current, 31);
        if dsm_ok {
            let inner, inner_ok = proto_bytes_field(dsm, 2);
            if inner_ok {
                current = copy(inner);
                continue;
            }
        }
        var unwrapped = false;
        let wrappers: i64[5] = [40, 37, 55, 59, 53];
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
        if !unwrapped { return current, true; }
    }
    return current, true;
}
