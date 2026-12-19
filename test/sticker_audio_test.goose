import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    var webp: u8[>..] = [];
    let webp_header: u8[30] = [
        'R', 'I', 'F', 'F', 22, 0, 0, 0, 'W', 'E', 'B', 'P',
        'V', 'P', '8', 'X', 10, 0, 0, 0, 0, 0, 0, 0,
        255, 1, 0, 255, 1, 0,
    ];
    webp.append(webp_header);
    for i in 64 { webp.push((i * 5) as! u8); }
    let width, height, animated, webp_ok =
        goose_wa::webp_dimensions(webp);
    assert(webp_ok);
    assert(width == 512);
    assert(height == 512);
    assert(!animated);

    var media_key: u8[>..] = [];
    for i in 32 { media_key.push((i + 11) as! u8); }
    let encrypted, file_sha256, file_enc_sha256, encrypt_ok =
        goose_wa::encrypt_media_for(
            webp, media_key, "WhatsApp Image Keys");
    assert(encrypt_ok);
    let decrypted, decrypt_ok = goose_wa::decrypt_media_for(
        encrypted, media_key, file_sha256, file_enc_sha256,
        "WhatsApp Image Keys");
    assert(decrypt_ok);
    assert(decrypted == webp);
    let _, wrong_key_ok = goose_wa::decrypt_media_for(
        encrypted, media_key, file_sha256, file_enc_sha256,
        "WhatsApp Audio Keys");
    assert(!wrong_key_ok);

    var uploaded = goose_wa::UploadedMedia {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: webp.len,
        mimetype:        "image/webp", width: width, height: height,
        seconds:         0, ptt: false, is_animated: false,
    };
    uploaded.url = "https://mmg.whatsapp.net/sticker";
    uploaded.direct_path = "/v/t62.7118-24/sticker?ccb=11-4";
    uploaded.media_key = media_key;
    uploaded.file_sha256 = file_sha256;
    uploaded.file_enc_sha256 = file_enc_sha256;
    let sticker_message = goose_wa::wa_sticker_message_bytes(uploaded);
    var sticker = goose_wa::StickerInfo {};
    assert(goose_wa::parse_sticker_info(sticker_message, sticker));
    assert(sticker.url == uploaded.url);
    assert(sticker.direct_path == uploaded.direct_path);
    assert(sticker.mimetype == "image/webp");
    assert(sticker.media_key == media_key);
    assert(sticker.file_sha256 == file_sha256);
    assert(sticker.file_enc_sha256 == file_enc_sha256);
    assert(sticker.file_length == webp.len);
    assert(sticker.width == 512);
    assert(sticker.height == 512);
    assert(!sticker.is_animated);

    var ogg: u8[>..] = [];
    ogg.append("OggS");
    for i in 23 { ogg.push(0); }
    ogg.append("OpusHead");
    ogg.push(1);
    ogg.push(1);
    ogg.append([0, 0]);
    ogg.append([128, 187, 0, 0]);
    for i in 200 { ogg.push((i * 3) as! u8); }
    let mimetype, audio_ok = goose_wa::audio_mimetype(ogg);
    assert(audio_ok);
    assert(mimetype == "audio/ogg; codecs=opus");
    let waveform = goose_wa::audio_waveform(ogg);
    assert(waveform.len == 64);
    for level in waveform { assert(level <= 100); }

    let audio_encrypted, audio_sha256, audio_enc_sha256, audio_enc_ok =
        goose_wa::encrypt_media_for(
            ogg, media_key, "WhatsApp Audio Keys");
    assert(audio_enc_ok);
    let audio_decrypted, audio_dec_ok = goose_wa::decrypt_media_for(
        audio_encrypted, media_key, audio_sha256, audio_enc_sha256,
        "WhatsApp Audio Keys");
    assert(audio_dec_ok);
    assert(audio_decrypted == ogg);

    var audio_uploaded = goose_wa::UploadedMedia {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: ogg.len,
        mimetype:        mimetype, width: 0, height: 0,
        seconds:         3, ptt: true, is_animated: false,
    };
    audio_uploaded.url = "https://mmg.whatsapp.net/audio";
    audio_uploaded.direct_path = "/v/t62.7118-24/audio?ccb=11-4";
    audio_uploaded.media_key = media_key;
    audio_uploaded.file_sha256 = audio_sha256;
    audio_uploaded.file_enc_sha256 = audio_enc_sha256;
    let audio_message =
        goose_wa::wa_audio_message_bytes(audio_uploaded, waveform);
    var audio = goose_wa::AudioInfo {};
    assert(goose_wa::parse_audio_info(audio_message, audio));
    assert(audio.url == audio_uploaded.url);
    assert(audio.direct_path == audio_uploaded.direct_path);
    assert(audio.mimetype == "audio/ogg; codecs=opus");
    assert(audio.media_key == media_key);
    assert(audio.file_sha256 == audio_sha256);
    assert(audio.file_enc_sha256 == audio_enc_sha256);
    assert(audio.file_length == ogg.len);
    assert(audio.seconds == 3);
    assert(audio.ptt);
    assert(audio.waveform == waveform);

    var dsm_inner: u8[>..] = [];
    signal::proto_field_bytes(dsm_inner, 1, "628123456789@s.whatsapp.net");
    signal::proto_field_bytes(dsm_inner, 2, sticker_message);
    var wrapped: u8[>..] = [];
    signal::proto_field_bytes(wrapped, 31, dsm_inner);
    var wrapped_sticker = goose_wa::StickerInfo {};
    assert(goose_wa::parse_sticker_info(wrapped, wrapped_sticker));
    assert(wrapped_sticker.direct_path == uploaded.direct_path);
}
