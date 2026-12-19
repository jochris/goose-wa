import os;
import std;

namespace goose_wa;

struct DocumentInfo {
    url:             u8[..1024] = "",
    direct_path:     u8[..1024] = "",
    mimetype:        u8[..128]  = "",
    title:           u8[..512]  = "",
    file_name:       u8[..512]  = "",
    caption:         u8[..1024] = "",
    media_key:       u8[..64]   = "",
    file_sha256:     u8[..64]   = "",
    file_enc_sha256: u8[..64]   = "",
    file_length:     i64        = 0,
    page_count:      i64        = 0,
}

struct VideoInfo {
    url:             u8[..1024] = "",
    direct_path:     u8[..1024] = "",
    mimetype:        u8[..128]  = "",
    caption:         u8[..1024] = "",
    media_key:       u8[..64]   = "",
    file_sha256:     u8[..64]   = "",
    file_enc_sha256: u8[..64]   = "",
    file_length:     i64        = 0,
    seconds:         i64        = 0,
    width:           i64        = 0,
    height:          i64        = 0,
    gif_playback:    bool       = false,
}

fn lower_ascii_byte(byte: u8) -> u8 {
    if byte >= 'A' && byte <= 'Z' { return byte + 32; }
    return byte;
}

fn file_extension_lower(file_name: u8[:]) -> u8[>..] {
    var dot: i64 = -1;
    for i in file_name.len {
        if file_name[i] == '.' { dot = i; }
        if file_name[i] == '/' || file_name[i] == '\\' { dot = -1; }
    }
    var out: u8[>..] = [];
    if dot < 0 || dot + 1 >= file_name.len { return out; }
    var cursor = dot + 1;
    while cursor < file_name.len {
        out.push(lower_ascii_byte(file_name[cursor]));
        cursor += 1;
    }
    return out;
}

fn document_mimetype(data: const u8[:], file_name: u8[:])
    -> u8[>..] {
    if data.len >= 5 && data[0..5] == "%PDF-" {
        return "application/pdf";
    }
    if data.len >= 4 && data[0] == 80 && data[1] == 75 &&
       data[2] == 3 && data[3] == 4 {
        let extension = file_extension_lower(file_name);
        if extension == "docx" {
            return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
        }
        if extension == "xlsx" {
            return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
        }
        if extension == "pptx" {
            return "application/vnd.openxmlformats-officedocument.presentationml.presentation";
        }
        if extension == "apk" {
            return "application/vnd.android.package-archive";
        }
        return "application/zip";
    }
    let extension = file_extension_lower(file_name);
    if extension == "pdf" { return "application/pdf"; }
    if extension == "doc" { return "application/msword"; }
    if extension == "docx" {
        return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
    }
    if extension == "xls" { return "application/vnd.ms-excel"; }
    if extension == "xlsx" {
        return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
    }
    if extension == "ppt" { return "application/vnd.ms-powerpoint"; }
    if extension == "pptx" {
        return "application/vnd.openxmlformats-officedocument.presentationml.presentation";
    }
    if extension == "txt" || extension == "log" {
        return "text/plain";
    }
    if extension == "csv" { return "text/csv"; }
    if extension == "json" { return "application/json"; }
    if extension == "zip" { return "application/zip"; }
    if extension == "rar" { return "application/vnd.rar"; }
    if extension == "7z" { return "application/x-7z-compressed"; }
    if extension == "tar" { return "application/x-tar"; }
    if extension == "gz" { return "application/gzip"; }
    if extension == "apk" {
        return "application/vnd.android.package-archive";
    }
    if extension == "epub" { return "application/epub+zip"; }
    if extension == "rtf" { return "application/rtf"; }
    if extension == "odt" {
        return "application/vnd.oasis.opendocument.text";
    }
    if extension == "ods" {
        return "application/vnd.oasis.opendocument.spreadsheet";
    }
    if extension == "odp" {
        return "application/vnd.oasis.opendocument.presentation";
    }
    return "application/octet-stream";
}

fn video_mimetype(data: const u8[:], file_name: u8[:])
    -> u8[>..], bool {
    if data.len >= 12 && data[4..8] == "ftyp" {
        let brand = data[8..12];
        if brand == "qt  " { return "video/quicktime", true; }
        if brand[0] == '3' && brand[1] == 'g' {
            return "video/3gpp", true;
        }
        return "video/mp4", true;
    }
    if data.len >= 4 && data[0] == 26 && data[1] == 69 &&
       data[2] == 223 && data[3] == 163 {
        let extension = file_extension_lower(file_name);
        if extension == "mkv" { return "video/x-matroska", true; }
        return "video/webm", true;
    }
    if data.len >= 12 && data[0..4] == "RIFF" &&
       data[8..12] == "AVI " {
        return "video/x-msvideo", true;
    }
    if data.len >= 4 && data[0..4] == "OggS" {
        return "video/ogg", true;
    }
    let extension = file_extension_lower(file_name);
    if extension == "mp4" || extension == "m4v" {
        return "video/mp4", true;
    }
    if extension == "mov" { return "video/quicktime", true; }
    if extension == "webm" { return "video/webm", true; }
    if extension == "mkv" { return "video/x-matroska", true; }
    if extension == "avi" { return "video/x-msvideo", true; }
    if extension == "3gp" { return "video/3gpp", true; }
    if extension == "ogv" { return "video/ogg", true; }
    return [], false;
}

fn read_be_u32(data: const u8[:], at: i64) -> i64, bool {
    if at < 0 || at + 4 > data.len { return 0, false; }
    return ((data[at] as i64) << 24) | ((data[at + 1] as i64) << 16) |
           ((data[at + 2] as i64) << 8) | (data[at + 3]), true;
}

fn read_be_u64(data: const u8[:], at: i64) -> i64, bool {
    if at < 0 || at + 8 > data.len { return 0, false; }
    var value: i64 = 0;
    for i in 8 {
        value = (value << 8) | data[at + i];
    }
    return value, true;
}

fn mp4_box_range(data: const u8[:], start: i64, finish: i64,
                 wanted: u8[:]) -> i64, i64, bool {
    var cursor = start;
    while cursor + 8 <= finish && cursor + 8 <= data.len {
        var size, size_ok = read_be_u32(data, cursor);
        if !size_ok { return 0, 0, false; }
        var header: i64 = 8;
        if size == 1 {
            let large, large_ok = read_be_u64(data, cursor + 8);
            if !large_ok { return 0, 0, false; }
            size = large;
            header = 16;
        } else if size == 0 {
            size = finish - cursor;
        }
        if size < header || cursor + size > finish ||
           cursor + size > data.len {
            return 0, 0, false;
        }
        if data[cursor + 4..cursor + 8] == wanted {
            return cursor + header, cursor + size, true;
        }
        cursor += size;
    }
    return 0, 0, false;
}

fn mp4_video_metadata(data: const u8[:]) -> i64, i64, i64 {
    var seconds: i64 = 0;
    var width:   i64 = 0;
    var height:  i64 = 0;
    if data.len < 12 || data[4..8] != "ftyp" {
        return seconds, width, height;
    }
    let moov_start, moov_finish, moov_ok =
        mp4_box_range(data, 0, data.len, "moov");
    if !moov_ok { return seconds, width, height; }
    let mvhd_start, mvhd_finish, mvhd_ok =
        mp4_box_range(data, moov_start, moov_finish, "mvhd");
    if mvhd_ok && mvhd_start < mvhd_finish {
        let version = data[mvhd_start];
        var timescale: i64 = 0;
        var duration:  i64 = 0;
        if version == 1 {
            let scale, scale_ok = read_be_u32(data, mvhd_start + 20);
            let length, length_ok = read_be_u64(data, mvhd_start + 24);
            if scale_ok && length_ok {
                timescale = scale;
                duration = length;
            }
        } else {
            let scale, scale_ok = read_be_u32(data, mvhd_start + 12);
            let length, length_ok = read_be_u32(data, mvhd_start + 16);
            if scale_ok && length_ok {
                timescale = scale;
                duration = length;
            }
        }
        if timescale > 0 && duration > 0 {
            seconds = (duration + timescale - 1) / timescale;
        }
    }
    var cursor = moov_start;
    while cursor < moov_finish {
        let trak_start, trak_finish, trak_ok =
            mp4_box_range(data, cursor, moov_finish, "trak");
        if !trak_ok { break; }
        let tkhd_start, tkhd_finish, tkhd_ok =
            mp4_box_range(data, trak_start, trak_finish, "tkhd");
        if tkhd_ok && tkhd_finish - tkhd_start >= 8 {
            let raw_width, width_ok =
                read_be_u32(data, tkhd_finish - 8);
            let raw_height, height_ok =
                read_be_u32(data, tkhd_finish - 4);
            if width_ok && height_ok {
                let candidate_width = raw_width >> 16;
                let candidate_height = raw_height >> 16;
                if candidate_width > width {
                    width = candidate_width;
                    height = candidate_height;
                }
            }
        }
        cursor = trak_finish;
        if cursor <= trak_start { break; }
    }
    return seconds, width, height;
}

fn empty_uploaded_media(file_length: i64) -> UploadedMedia {
    return UploadedMedia {
        url:             "", direct_path: "", media_key: "", file_sha256: "",
        file_enc_sha256: "", file_length: file_length, mimetype: "",
        width:           0, height: 0, seconds: 0, ptt: false,
        is_animated:     false,
    };
}

fn upload_document_media(connection: MediaConnection,
                         plaintext: const u8[:], file_name: u8[:],
                         mimetype:  u8[:], caption: u8[:],
                         page_count: i64)
    -> UploadedMedia, u8[>..], bool {
    if file_name.len == 0 || file_name.len > 512 {
        return empty_uploaded_media(plaintext.len),
               "document file name is required", false;
    }
    if caption.len > 1024 {
        return empty_uploaded_media(plaintext.len),
               "document caption is too long", false;
    }
    var resolved_mimetype: u8[>..] = [];
    if mimetype.len > 0 {
        if mimetype.len > 128 {
            return empty_uploaded_media(plaintext.len),
                   "document mimetype is too long", false;
        }
        resolved_mimetype.append(mimetype);
    } else {
        resolved_mimetype = document_mimetype(plaintext, file_name);
    }
    var uploaded, error, upload_ok = upload_media_for(
        connection, plaintext, "document", "WhatsApp Document Keys");
    uploaded.mimetype = resolved_mimetype;
    uploaded.file_name = file_name;
    uploaded.title = file_name;
    uploaded.caption = caption;
    uploaded.page_count = page_count;
    return uploaded, error, upload_ok;
}

fn download_document_media(connection: MediaConnection,
                           document: DocumentInfo)
    -> u8[>..], u8[>..], bool {
    return download_media_for(
        connection, document.direct_path, document.media_key,
        document.file_sha256, document.file_enc_sha256,
        document.file_length, "document", "WhatsApp Document Keys");
}

fn wa_document_message_bytes(uploaded: UploadedMedia) -> u8[>..] {
    var document: u8[>..] = [];
    signal::proto_field_bytes(document, 1, uploaded.url);
    signal::proto_field_bytes(document, 2, uploaded.mimetype);
    signal::proto_field_bytes(document, 3, uploaded.title);
    signal::proto_field_bytes(document, 4, uploaded.file_sha256);
    signal::proto_field_varint(document, 5, uploaded.file_length as u64);
    if uploaded.page_count > 0 {
        signal::proto_field_varint(document, 6, uploaded.page_count as u64);
    }
    signal::proto_field_bytes(document, 7, uploaded.media_key);
    signal::proto_field_bytes(document, 8, uploaded.file_name);
    signal::proto_field_bytes(document, 9, uploaded.file_enc_sha256);
    signal::proto_field_bytes(document, 10, uploaded.direct_path);
    signal::proto_field_varint(document, 11, (time_ns() / 1000000000) as u64);
    if uploaded.caption.len > 0 {
        signal::proto_field_bytes(document, 20, uploaded.caption);
    }
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 7, document);
    if uploaded.caption.len == 0 { return out; }
    var wrapper: u8[>..] = [];
    signal::proto_field_bytes(wrapper, 1, out);
    out = [];
    signal::proto_field_bytes(out, 53, wrapper);
    return out;
}

fn parse_document_info(data: u8[:], document: DocumentInfo&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let bytes, bytes_ok = proto_bytes_field(current, 7);
    if !bytes_ok { return false; }
    let url, url_ok = proto_bytes_field(bytes, 1);
    let mimetype, mimetype_ok = proto_bytes_field(bytes, 2);
    let title, title_ok = proto_bytes_field(bytes, 3);
    let file_sha256, file_hash_ok = proto_bytes_field(bytes, 4);
    let file_length, file_length_ok = signal::proto_find_varint(bytes, 5);
    let page_count, page_count_ok = signal::proto_find_varint(bytes, 6);
    let media_key, media_key_ok = proto_bytes_field(bytes, 7);
    let file_name, file_name_ok = proto_bytes_field(bytes, 8);
    let file_enc_sha256, enc_hash_ok = proto_bytes_field(bytes, 9);
    let direct_path, direct_ok = proto_bytes_field(bytes, 10);
    let caption, caption_ok = proto_bytes_field(bytes, 20);
    if !file_hash_ok || !media_key_ok || !enc_hash_ok || !direct_ok {
        return false;
    }
    if (url_ok && url.len > 1024) ||
       (mimetype_ok && mimetype.len > 128) ||
       (title_ok && title.len > 512) ||
       (file_name_ok && file_name.len > 512) ||
       (caption_ok && caption.len > 1024) ||
       file_sha256.len > 64 || media_key.len > 64 ||
       file_enc_sha256.len > 64 || direct_path.len > 1024 {
        return false;
    }
    if url_ok { document.url = url; }
    if mimetype_ok { document.mimetype = mimetype; }
    if title_ok { document.title = title; }
    if file_name_ok { document.file_name = file_name; }
    if caption_ok { document.caption = caption; }
    document.file_sha256 = file_sha256;
    document.file_length =
        if file_length_ok { file_length as i64 } else { 0 };
    document.page_count =
        if page_count_ok { page_count as i64 } else { 0 };
    document.media_key = media_key;
    document.file_enc_sha256 = file_enc_sha256;
    document.direct_path = direct_path;
    return true;
}

fn upload_video_media(connection: MediaConnection,
                      plaintext: const u8[:], file_name: u8[:],
                      mimetype:  u8[:], caption: u8[:], seconds: i64,
                      width: i64, height: i64, gif_playback: bool)
    -> UploadedMedia, u8[>..], bool {
    if caption.len > 1024 {
        return empty_uploaded_media(plaintext.len),
               "video caption is too long", false;
    }
    var resolved_mimetype: u8[>..] = [];
    if mimetype.len > 0 {
        if mimetype.len > 128 {
            return empty_uploaded_media(plaintext.len),
                   "video mimetype is too long", false;
        }
        resolved_mimetype.append(mimetype);
    } else {
        let detected, detected_ok = video_mimetype(plaintext, file_name);
        if !detected_ok {
            return empty_uploaded_media(plaintext.len),
                   "video must be MP4, MOV, WebM, MKV, AVI, 3GP, or OGV",
                   false;
        }
        resolved_mimetype = copy(detected);
    }
    var uploaded, error, upload_ok = upload_media_for(
        connection, plaintext, "video", "WhatsApp Video Keys");
    uploaded.mimetype = resolved_mimetype;
    uploaded.caption = caption;
    uploaded.file_name = file_name;
    let detected_seconds, detected_width, detected_height =
        mp4_video_metadata(plaintext);
    uploaded.seconds = if seconds > 0 { seconds } else { detected_seconds };
    uploaded.width = if width > 0 { width } else { detected_width };
    uploaded.height = if height > 0 { height } else { detected_height };
    uploaded.gif_playback = gif_playback;
    return uploaded, error, upload_ok;
}

fn download_video_media(connection: MediaConnection, video: VideoInfo)
    -> u8[>..], u8[>..], bool {
    return download_media_for(
        connection, video.direct_path, video.media_key,
        video.file_sha256, video.file_enc_sha256, video.file_length,
        "video", "WhatsApp Video Keys");
}

fn wa_video_message_bytes(uploaded: UploadedMedia) -> u8[>..] {
    var video: u8[>..] = [];
    signal::proto_field_bytes(video, 1, uploaded.url);
    signal::proto_field_bytes(video, 2, uploaded.mimetype);
    signal::proto_field_bytes(video, 3, uploaded.file_sha256);
    signal::proto_field_varint(video, 4, uploaded.file_length as u64);
    if uploaded.seconds > 0 {
        signal::proto_field_varint(video, 5, uploaded.seconds as u64);
    }
    signal::proto_field_bytes(video, 6, uploaded.media_key);
    if uploaded.caption.len > 0 {
        signal::proto_field_bytes(video, 7, uploaded.caption);
    }
    if uploaded.gif_playback {
        signal::proto_field_varint(video, 8, 1);
    }
    if uploaded.height > 0 {
        signal::proto_field_varint(video, 9, uploaded.height as u64);
    }
    if uploaded.width > 0 {
        signal::proto_field_varint(video, 10, uploaded.width as u64);
    }
    signal::proto_field_bytes(video, 11, uploaded.file_enc_sha256);
    signal::proto_field_bytes(video, 13, uploaded.direct_path);
    signal::proto_field_varint(video, 14, (time_ns() / 1000000000) as u64);
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 9, video);
    return out;
}

fn parse_video_info(data: u8[:], video: VideoInfo&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let bytes, bytes_ok = proto_bytes_field(current, 9);
    if !bytes_ok { return false; }
    let url, url_ok = proto_bytes_field(bytes, 1);
    let mimetype, mimetype_ok = proto_bytes_field(bytes, 2);
    let file_sha256, file_hash_ok = proto_bytes_field(bytes, 3);
    let file_length, file_length_ok = signal::proto_find_varint(bytes, 4);
    let seconds, seconds_ok = signal::proto_find_varint(bytes, 5);
    let media_key, media_key_ok = proto_bytes_field(bytes, 6);
    let caption, caption_ok = proto_bytes_field(bytes, 7);
    let gif_playback, gif_ok = signal::proto_find_varint(bytes, 8);
    let height, height_ok = signal::proto_find_varint(bytes, 9);
    let width, width_ok = signal::proto_find_varint(bytes, 10);
    let file_enc_sha256, enc_hash_ok = proto_bytes_field(bytes, 11);
    let direct_path, direct_ok = proto_bytes_field(bytes, 13);
    if !file_hash_ok || !media_key_ok || !enc_hash_ok || !direct_ok {
        return false;
    }
    if (url_ok && url.len > 1024) ||
       (mimetype_ok && mimetype.len > 128) ||
       (caption_ok && caption.len > 1024) ||
       file_sha256.len > 64 || media_key.len > 64 ||
       file_enc_sha256.len > 64 || direct_path.len > 1024 {
        return false;
    }
    if url_ok { video.url = url; }
    if mimetype_ok { video.mimetype = mimetype; }
    if caption_ok { video.caption = caption; }
    video.file_sha256 = file_sha256;
    video.file_length =
        if file_length_ok { file_length as i64 } else { 0 };
    video.seconds = if seconds_ok { seconds as i64 } else { 0 };
    video.media_key = media_key;
    video.gif_playback = gif_ok && gif_playback != 0;
    video.height = if height_ok { height as i64 } else { 0 };
    video.width = if width_ok { width as i64 } else { 0 };
    video.file_enc_sha256 = file_enc_sha256;
    video.direct_path = direct_path;
    return true;
}
