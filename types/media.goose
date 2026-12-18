namespace goose_wa;

enum MediaKind {
    Unknown,
    Image,
    Sticker,
    Audio,
    Voice,
    Document,
    Video,
}

struct MediaDescriptor {
    kind:         MediaKind  = MediaKind.Unknown,
    mimetype:     u8[..128]  = "",
    file_name:    u8[..512]  = "",
    caption:      u8[..1024] = "",
    file_length:  i64        = 0,
    width:        i64        = 0,
    height:       i64        = 0,
    seconds:      i64        = 0,
    page_count:   i64        = 0,
    ptt:          bool       = false,
    gif_playback: bool       = false,
    is_animated:  bool       = false,
}

fn media_kind_name(kind: MediaKind) -> u8[:] {
    return match kind {
        Image => "image",
        Sticker => "sticker",
        Audio => "audio",
        Voice => "voice",
        Document => "document",
        Video => "video",
        _ => "unknown",
    };
}

fn media_bytes_has_prefix(value: u8[:], prefix: u8[:]) -> bool {
    if value.len < prefix.len { return false; }
    for i in prefix.len {
        if value[i] != prefix[i] { return false; }
    }
    return true;
}

fn media_kind_from_mimetype(mimetype: u8[:]) -> MediaKind {
    if mimetype == "image/webp" { return MediaKind.Sticker; }
    if media_bytes_has_prefix(mimetype, "image/") {
        return MediaKind.Image;
    }
    if media_bytes_has_prefix(mimetype, "audio/") {
        return MediaKind.Audio;
    }
    if media_bytes_has_prefix(mimetype, "video/") {
        return MediaKind.Video;
    }
    if mimetype.len > 0 { return MediaKind.Document; }
    return MediaKind.Unknown;
}

fn incoming_media_kind(message: IncomingText&) -> MediaKind {
    if message.has_image { return MediaKind.Image; }
    if message.has_sticker { return MediaKind.Sticker; }
    if message.has_audio {
        if message.audio.ptt { return MediaKind.Voice; }
        return MediaKind.Audio;
    }
    if message.has_document { return MediaKind.Document; }
    if message.has_video { return MediaKind.Video; }
    return MediaKind.Unknown;
}

fn incoming_media_descriptor(message: IncomingText&) -> MediaDescriptor {
    if message.has_image {
        return MediaDescriptor {
            kind:        MediaKind.Image, mimetype: message.image.mimetype,
            caption:     message.image.caption,
            file_length: message.image.file_length,
            width:       message.image.width, height: message.image.height,
        };
    }
    if message.has_sticker {
        return MediaDescriptor {
            kind:        MediaKind.Sticker, mimetype: message.sticker.mimetype,
            file_length: message.sticker.file_length,
            width:       message.sticker.width, height: message.sticker.height,
            is_animated: message.sticker.is_animated,
        };
    }
    if message.has_audio {
        return MediaDescriptor {
            kind: if message.audio.ptt {
                MediaKind.Voice
            } else {
                MediaKind.Audio
            },
            mimetype:    message.audio.mimetype,
            file_length: message.audio.file_length,
            seconds:     message.audio.seconds, ptt: message.audio.ptt,
        };
    }
    if message.has_document {
        return MediaDescriptor {
            kind:        MediaKind.Document, mimetype: message.document.mimetype,
            file_name:   message.document.file_name,
            caption:     message.document.caption,
            file_length: message.document.file_length,
            page_count:  message.document.page_count,
        };
    }
    if message.has_video {
        return MediaDescriptor {
            kind:         MediaKind.Video, mimetype: message.video.mimetype,
            caption:      message.video.caption,
            file_length:  message.video.file_length,
            width:        message.video.width, height: message.video.height,
            seconds:      message.video.seconds,
            gif_playback: message.video.gif_playback,
        };
    }
    return MediaDescriptor {};
}
