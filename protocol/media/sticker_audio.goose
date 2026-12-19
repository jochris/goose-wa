import os;
import std;

namespace goose_wa;

fn upload_sticker_media(connection: MediaConnection,
                        plaintext: const u8[:])
    -> UploadedMedia, u8[>..], bool {
    let width, height, animated, webp_ok = webp_dimensions(plaintext);
    if !webp_ok {
        var empty = UploadedMedia {
            url:             "", direct_path: "", media_key: "", file_sha256: "",
            file_enc_sha256: "", file_length: plaintext.len,
            mimetype:        "", width: 0, height: 0, seconds: 0, ptt: false,
            is_animated:     false,
        };
        return empty, "sticker must be a WebP image", false;
    }
    var uploaded, error, upload_ok = upload_media_for(
        connection, plaintext, "image", "WhatsApp Image Keys");
    uploaded.mimetype = "image/webp";
    uploaded.width = width;
    uploaded.height = height;
    uploaded.is_animated = animated;
    return uploaded, error, upload_ok;
}

fn download_sticker_media(connection: MediaConnection,
                          sticker: StickerInfo)
    -> u8[>..], u8[>..], bool {
    return download_media_for(
        connection, sticker.direct_path, sticker.media_key,
        sticker.file_sha256, sticker.file_enc_sha256,
        sticker.file_length, "image", "WhatsApp Image Keys");
}

fn wa_sticker_message_bytes(uploaded: UploadedMedia) -> u8[>..] {
    var sticker: u8[>..] = [];
    signal::proto_field_bytes(sticker, 1, uploaded.url);
    signal::proto_field_bytes(sticker, 2, uploaded.file_sha256);
    signal::proto_field_bytes(sticker, 3, uploaded.file_enc_sha256);
    signal::proto_field_bytes(sticker, 4, uploaded.media_key);
    signal::proto_field_bytes(sticker, 5, uploaded.mimetype);
    signal::proto_field_varint(sticker, 6, uploaded.height as u64);
    signal::proto_field_varint(sticker, 7, uploaded.width as u64);
    signal::proto_field_bytes(sticker, 8, uploaded.direct_path);
    signal::proto_field_varint(sticker, 9, uploaded.file_length as u64);
    signal::proto_field_varint(sticker, 10, (time_ns() / 1000000000) as u64);
    if uploaded.is_animated {
        signal::proto_field_varint(sticker, 13, 1);
    }
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 26, sticker);
    return out;
}

fn parse_sticker_info(data: u8[:], sticker: StickerInfo&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let bytes, bytes_ok = proto_bytes_field(current, 26);
    if !bytes_ok { return false; }
    let url, url_ok = proto_bytes_field(bytes, 1);
    let file_sha256, file_hash_ok = proto_bytes_field(bytes, 2);
    let file_enc_sha256, enc_hash_ok = proto_bytes_field(bytes, 3);
    let media_key, media_key_ok = proto_bytes_field(bytes, 4);
    let mimetype, mimetype_ok = proto_bytes_field(bytes, 5);
    let height, height_ok = signal::proto_find_varint(bytes, 6);
    let width, width_ok = signal::proto_find_varint(bytes, 7);
    let direct_path, direct_ok = proto_bytes_field(bytes, 8);
    let file_length, file_length_ok = signal::proto_find_varint(bytes, 9);
    let animated, animated_ok = signal::proto_find_varint(bytes, 13);
    if !file_hash_ok || !enc_hash_ok || !media_key_ok || !direct_ok {
        return false;
    }
    if (url_ok && url.len > 1024) ||
       (mimetype_ok && mimetype.len > 96) ||
       file_sha256.len > 64 || file_enc_sha256.len > 64 ||
       media_key.len > 64 || direct_path.len > 1024 {
        return false;
    }
    if url_ok { sticker.url = url; }
    if mimetype_ok { sticker.mimetype = mimetype; }
    sticker.file_sha256 = file_sha256;
    sticker.file_enc_sha256 = file_enc_sha256;
    sticker.media_key = media_key;
    sticker.direct_path = direct_path;
    sticker.height = if height_ok { height as i64 } else { 0 };
    sticker.width = if width_ok { width as i64 } else { 0 };
    sticker.file_length =
        if file_length_ok { file_length as i64 } else { 0 };
    sticker.is_animated = animated_ok && animated != 0;
    return true;
}

fn upload_audio_media(connection: MediaConnection,
                      plaintext: const u8[:], seconds: i64, ptt: bool)
    -> UploadedMedia, u8[>..], bool {
    let mimetype, audio_ok = audio_mimetype(plaintext);
    if !audio_ok {
        var empty = UploadedMedia {
            url:             "", direct_path: "", media_key: "", file_sha256: "",
            file_enc_sha256: "", file_length: plaintext.len,
            mimetype:        "", width: 0, height: 0, seconds: seconds,
            ptt:             ptt, is_animated: false,
        };
        return empty, "audio must be Ogg, MP3, WAV, MP4, or FLAC", false;
    }
    var uploaded, error, upload_ok = upload_media_for(
        connection, plaintext, "audio", "WhatsApp Audio Keys");
    uploaded.mimetype = mimetype;
    uploaded.seconds = seconds;
    if uploaded.seconds <= 0 {
        uploaded.seconds = ogg_opus_seconds(plaintext);
    }
    uploaded.ptt = ptt;
    return uploaded, error, upload_ok;
}

fn download_audio_media(connection: MediaConnection, audio: AudioInfo)
    -> u8[>..], u8[>..], bool {
    return download_media_for(
        connection, audio.direct_path, audio.media_key,
        audio.file_sha256, audio.file_enc_sha256, audio.file_length,
        "audio", "WhatsApp Audio Keys");
}

fn wa_audio_message_bytes(uploaded: UploadedMedia,
                          waveform: u8[:]) -> u8[>..] {
    var audio: u8[>..] = [];
    signal::proto_field_bytes(audio, 1, uploaded.url);
    signal::proto_field_bytes(audio, 2, uploaded.mimetype);
    signal::proto_field_bytes(audio, 3, uploaded.file_sha256);
    signal::proto_field_varint(audio, 4, uploaded.file_length as u64);
    if uploaded.seconds > 0 {
        signal::proto_field_varint(audio, 5, uploaded.seconds as u64);
    }
    signal::proto_field_varint(audio, 6, if uploaded.ptt { 1 } else { 0 });
    signal::proto_field_bytes(audio, 7, uploaded.media_key);
    signal::proto_field_bytes(audio, 8, uploaded.file_enc_sha256);
    signal::proto_field_bytes(audio, 9, uploaded.direct_path);
    signal::proto_field_varint(audio, 10, (time_ns() / 1000000000) as u64);
    if waveform.len > 0 {
        signal::proto_field_bytes(audio, 19, waveform);
    }
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 8, audio);
    return out;
}

fn parse_audio_info(data: u8[:], audio: AudioInfo&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let bytes, bytes_ok = proto_bytes_field(current, 8);
    if !bytes_ok { return false; }
    let url, url_ok = proto_bytes_field(bytes, 1);
    let mimetype, mimetype_ok = proto_bytes_field(bytes, 2);
    let file_sha256, file_hash_ok = proto_bytes_field(bytes, 3);
    let file_length, file_length_ok = signal::proto_find_varint(bytes, 4);
    let seconds, seconds_ok = signal::proto_find_varint(bytes, 5);
    let ptt, ptt_ok = signal::proto_find_varint(bytes, 6);
    let media_key, media_key_ok = proto_bytes_field(bytes, 7);
    let file_enc_sha256, enc_hash_ok = proto_bytes_field(bytes, 8);
    let direct_path, direct_ok = proto_bytes_field(bytes, 9);
    let waveform, waveform_ok = proto_bytes_field(bytes, 19);
    if !file_hash_ok || !media_key_ok || !enc_hash_ok || !direct_ok {
        return false;
    }
    if (url_ok && url.len > 1024) ||
       (mimetype_ok && mimetype.len > 96) ||
       file_sha256.len > 64 || media_key.len > 64 ||
       file_enc_sha256.len > 64 || direct_path.len > 1024 ||
       (waveform_ok && waveform.len > 128) {
        return false;
    }
    if url_ok { audio.url = url; }
    if mimetype_ok { audio.mimetype = mimetype; }
    audio.file_sha256 = file_sha256;
    audio.file_length =
        if file_length_ok { file_length as i64 } else { 0 };
    audio.seconds = if seconds_ok { seconds as i64 } else { 0 };
    audio.ptt = ptt_ok && ptt != 0;
    audio.media_key = media_key;
    audio.file_enc_sha256 = file_enc_sha256;
    audio.direct_path = direct_path;
    if waveform_ok { audio.waveform = waveform; }
    return true;
}
