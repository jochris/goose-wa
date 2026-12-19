import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";
import os;
import std;

fn describe_safe(tree: goose_wa::BinaryNodeTree&) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(signal::node_tag(tree, 0));
    let keys: const u8[:][4] = ["id", "type", "t", "error"];
    for key in keys {
        let value, value_ok = signal::node_attribute(tree, 0, key);
        if value_ok {
            out.append(" ");
            out.append(key);
            out.append("=");
            out.append(value);
        }
    }
    return out;
}

fn image_extension(mimetype: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if mimetype == "image/png" { out.append("png"); }
    else if mimetype == "image/gif" { out.append("gif"); }
    else { out.append("jpg"); }
    return out;
}

fn download_incoming(transport: goose_wa::Transport&,
                     session: goose_wa::NoiseSession&,
                     pending: goose_wa::PendingNodes&,
                     ids:     goose_wa::RequestIds&,
                     incoming: goose_wa::IncomingText&) {
    var connection = goose_wa::MediaConnection {};
    if !goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        print("image download media query failed: ", session.error);
        return;
    }
    let plaintext, error, download_ok =
        goose_wa::download_image_media(connection, incoming.image);
    if !download_ok {
        print("image download failed: ", error);
        return;
    }
    var path: u8[>..] = [];
    path.append("/tmp/goose-wa-incoming-");
    path.append(incoming.id);
    path.push('.');
    path.append(image_extension(incoming.image.mimetype));
    if !write_file_atomic(path, plaintext) {
        print("image download could not be saved");
        return;
    }
    let hash, hash_ok = signal::sha256(plaintext);
    var hash_text: u8[>..] = [];
    if hash_ok { hash_text.append(goose_wa::hex_encode_upper(hash)); }
    print("image downloaded bytes=", plaintext.len,
          " width=", incoming.image.width,
          " height=", incoming.image.height,
          " mimetype=", incoming.image.mimetype,
          " caption=", incoming.image.caption,
          " sha256=",
          hash_text,
          " path=", path);
}

fn download_incoming_sticker(transport: goose_wa::Transport&,
                             session: goose_wa::NoiseSession&,
                             pending: goose_wa::PendingNodes&,
                             ids:     goose_wa::RequestIds&,
                             incoming: goose_wa::IncomingText&) {
    var connection = goose_wa::MediaConnection {};
    if !goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        print("sticker download media query failed: ", session.error);
        return;
    }
    let plaintext, error, download_ok =
        goose_wa::download_sticker_media(connection, incoming.sticker);
    if !download_ok {
        print("sticker download failed: ", error);
        return;
    }
    var path: u8[>..] = [];
    path.append("/tmp/goose-wa-incoming-");
    path.append(incoming.id);
    path.append(".webp");
    if !write_file_atomic(path, plaintext) {
        print("sticker download could not be saved");
        return;
    }
    print("sticker downloaded bytes=", plaintext.len,
          " width=", incoming.sticker.width,
          " height=", incoming.sticker.height,
          " animated=", incoming.sticker.is_animated,
          " path=", path);
}

fn download_incoming_audio(transport: goose_wa::Transport&,
                           session: goose_wa::NoiseSession&,
                           pending: goose_wa::PendingNodes&,
                           ids:     goose_wa::RequestIds&,
                           incoming: goose_wa::IncomingText&) {
    var connection = goose_wa::MediaConnection {};
    if !goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        print("audio download media query failed: ", session.error);
        return;
    }
    let plaintext, error, download_ok =
        goose_wa::download_audio_media(connection, incoming.audio);
    if !download_ok {
        print("audio download failed: ", error);
        return;
    }
    var path: u8[>..] = [];
    path.append("/tmp/goose-wa-incoming-");
    path.append(incoming.id);
    if incoming.audio.mimetype == "audio/mpeg" { path.append(".mp3"); }
    else if incoming.audio.mimetype == "audio/mp4" { path.append(".m4a"); }
    else if incoming.audio.mimetype == "audio/wav" { path.append(".wav"); }
    else { path.append(".ogg"); }
    if !write_file_atomic(path, plaintext) {
        print("audio download could not be saved");
        return;
    }
    print("audio downloaded bytes=", plaintext.len,
          " seconds=", incoming.audio.seconds,
          " ptt=", incoming.audio.ptt,
          " mimetype=", incoming.audio.mimetype,
          " path=", path);
}

fn download_incoming_document(transport: goose_wa::Transport&,
                              session: goose_wa::NoiseSession&,
                              pending: goose_wa::PendingNodes&,
                              ids:     goose_wa::RequestIds&,
                              incoming: goose_wa::IncomingText&) {
    var connection = goose_wa::MediaConnection {};
    if !goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        print("document download media query failed: ", session.error);
        return;
    }
    let plaintext, error, download_ok =
        goose_wa::download_document_media(connection, incoming.document);
    if !download_ok {
        print("document download failed: ", error);
        return;
    }
    var path: u8[>..] = [];
    path.append("/tmp/goose-wa-incoming-");
    path.append(incoming.id);
    path.push('-');
    path.append(incoming.document.file_name);
    if !write_file_atomic(path, plaintext) {
        print("document download could not be saved");
        return;
    }
    print("document downloaded bytes=", plaintext.len,
          " file_name=", incoming.document.file_name,
          " mimetype=", incoming.document.mimetype,
          " caption=", incoming.document.caption,
          " path=", path);
}

fn download_incoming_video(transport: goose_wa::Transport&,
                           session: goose_wa::NoiseSession&,
                           pending: goose_wa::PendingNodes&,
                           ids:     goose_wa::RequestIds&,
                           incoming: goose_wa::IncomingText&) {
    var connection = goose_wa::MediaConnection {};
    if !goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        print("video download media query failed: ", session.error);
        return;
    }
    let plaintext, error, download_ok =
        goose_wa::download_video_media(connection, incoming.video);
    if !download_ok {
        print("video download failed: ", error);
        return;
    }
    var path: u8[>..] = [];
    path.append("/tmp/goose-wa-incoming-");
    path.append(incoming.id);
    if incoming.video.mimetype == "video/quicktime" { path.append(".mov"); }
    else if incoming.video.mimetype == "video/webm" { path.append(".webm"); }
    else if incoming.video.mimetype == "video/x-matroska" { path.append(".mkv"); }
    else { path.append(".mp4"); }
    if !write_file_atomic(path, plaintext) {
        print("video download could not be saved");
        return;
    }
    print("video downloaded bytes=", plaintext.len,
          " seconds=", incoming.video.seconds,
          " width=", incoming.video.width,
          " height=", incoming.video.height,
          " mimetype=", incoming.video.mimetype,
          " caption=", incoming.video.caption,
          " path=", path);
}

fn handle_node(transport: goose_wa::Transport&,
               session: goose_wa::NoiseSession&,
               pending: goose_wa::PendingNodes&,
               ids:     goose_wa::RequestIds&,
               device:  goose_wa::DeviceIdentity,
               store:   goose_wa::SignalStore&, store_path: u8[:],
               tree: goose_wa::BinaryNodeTree&) {
    let tag = signal::node_tag(tree, 0);
    if tag == "message" {
        let incoming, _ = goose_wa::handle_incoming_message(
            transport, session, device, store, store_path, tree);
        print("message id=", incoming.id,
              " group=", incoming.is_group,
              " from_me=", incoming.is_from_me,
              " enc=", incoming.enc_type,
              " decrypted=", incoming.decrypted,
              " has_image=", incoming.has_image,
              " has_sticker=", incoming.has_sticker,
              " has_audio=", incoming.has_audio,
              " has_document=", incoming.has_document,
              " has_video=", incoming.has_video);
        if incoming.has_image {
            download_incoming(transport, session, pending, ids, incoming);
        }
        if incoming.has_sticker {
            download_incoming_sticker(
                transport, session, pending, ids, incoming);
        }
        if incoming.has_audio {
            download_incoming_audio(
                transport, session, pending, ids, incoming);
        }
        if incoming.has_document {
            download_incoming_document(
                transport, session, pending, ids, incoming);
        }
        if incoming.has_video {
            download_incoming_video(
                transport, session, pending, ids, incoming);
        }
        if !incoming.has_image && !incoming.has_sticker &&
           !incoming.has_audio && !incoming.has_document &&
           !incoming.has_video && incoming.decrypted && incoming.text.len > 0 {
            print("message text: ", incoming.text);
        }
        return;
    }
    if tag == "receipt" {
        let id, _ = signal::node_attribute(tree, 0, "id");
        let type_value, type_ok = signal::node_attribute(tree, 0, "type");
        print("receipt id=", id, " type=",
              if type_ok { type_value } else { "delivery" });
        goose_wa::send_stanza_ack(transport, session, tree, 0);
        return;
    }
    if tag == "notification" {
        let stored = goose_wa::handle_privacy_token_notification(store, tree);
        if stored > 0 {
            signal::save_signal_store(store_path, store);
        }
        goose_wa::send_stanza_ack(transport, session, tree, 0);
        return;
    }
    if tag == "iq" && goose_wa::is_ping(tree) {
        goose_wa::answer_ping(transport, session, tree);
        return;
    }
    if tag == "iq" && signal::node_child(tree, 0, "pair-device") >= 0 {
        goose_wa::ack_pair_device(transport, session, tree);
        return;
    }
    print("recv: ", describe_safe(tree));
    if tag != "ack" && tag != "presence" && tag != "chatstate" &&
       tag != "ib" {
        goose_wa::send_stanza_ack(transport, session, tree, 0);
    }
}

fn drain(transport: goose_wa::Transport&, session: goose_wa::NoiseSession&,
         pending: goose_wa::PendingNodes&, ids: goose_wa::RequestIds&,
         device:  goose_wa::DeviceIdentity, store: goose_wa::SignalStore&,
         store_path: u8[:], max_seconds: i64, stop_offline: bool) {
    let deadline = time_ns() / 1000000 + max_seconds * 1000;
    loop {
        let remaining = deadline - time_ns() / 1000000;
        if remaining <= 0 { return; }
        var tree = goose_wa::BinaryNodeTree {};
        let status = goose_wa::next_node(
            transport, session, pending, tree, remaining);
        if status != 1 {
            if status < 0 {
                print("receive failed: ", session.error);
            }
            return;
        }
        let offline_done = signal::node_tag(tree, 0) == "ib" &&
            signal::node_child(tree, 0, "offline") >= 0;
        handle_node(transport, session, pending, ids, device, store,
                    store_path, tree);
        if stop_offline && offline_done {
            print("offline queue drained");
            return;
        }
    }
}

fn find_only_me(transport: goose_wa::Transport&,
                session: goose_wa::NoiseSession&,
                pending: goose_wa::PendingNodes&, ids: goose_wa::RequestIds&)
    -> goose_wa::JID, bool {
    var groups: goose_wa::JoinedGroup[>..] = [];
    if !goose_wa::get_joined_groups(
        transport, session, pending, ids, groups) {
        return goose_wa::JID { .. }, false;
    }
    for group in groups {
        if group.subject == "Only Me" { return group.jid, true; }
    }
    return goose_wa::JID { .. }, false;
}

fn send_image(transport: goose_wa::Transport&,
              session: goose_wa::NoiseSession&,
              pending: goose_wa::PendingNodes&, ids: goose_wa::RequestIds&,
              device:  goose_wa::DeviceIdentity,
              store:   goose_wa::SignalStore&, store_path: u8[:],
              group: goose_wa::JID, image_path: u8[:], caption: u8[:])
    -> bool {
    var plaintext: u8[>..] = [];
    if !read_file(image_path, plaintext) {
        print("image file could not be read: ", image_path);
        return false;
    }
    let result, send_ok = goose_wa::send_group_image_message(
        transport, session, pending, ids, device, store, store_path,
        group, plaintext, caption);
    signal::save_signal_store(store_path, store);
    if !send_ok {
        print("group image send failed: ", session.error);
        return false;
    }
    var connection = goose_wa::MediaConnection {};
    if goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        let downloaded, download_error, download_ok =
            goose_wa::download_image_media(connection, result.image);
        if download_ok {
            let hash, hash_ok = signal::sha256(downloaded);
            var hash_text: u8[>..] = [];
            if hash_ok {
                hash_text.append(goose_wa::hex_encode_upper(hash));
            }
            print("uploaded image download verified bytes=",
                  downloaded.len, " sha256=", hash_text);
        } else {
            print("uploaded image download failed: ", download_error);
        }
    }
    print("group image sent id=", result.id,
          " ack_error=", result.ack_error,
          " ack_t=", result.ack_time,
          " participants=", result.participant_count,
          " devices=", result.devices,
          " pkmsg=", result.pkmsg_count,
          " addressing=", result.addressing_mode,
          " bytes=", result.file_length,
          " width=", result.width,
          " height=", result.height,
          " mimetype=", result.mimetype);
    return result.ack_error == 0;
}

fn send_dm_image(transport: goose_wa::Transport&,
                 session: goose_wa::NoiseSession&,
                 pending: goose_wa::PendingNodes&, ids: goose_wa::RequestIds&,
                 device:  goose_wa::DeviceIdentity,
                 store:   goose_wa::SignalStore&, store_path: u8[:],
                 recipient: u8[:], image_path: u8[:], caption: u8[:])
    -> bool {
    var plaintext: u8[>..] = [];
    if !read_file(image_path, plaintext) {
        print("image file could not be read: ", image_path);
        return false;
    }
    let result, send_ok = goose_wa::send_image_message(
        transport, session, pending, ids, device, store, store_path,
        recipient, plaintext, caption);
    signal::save_signal_store(store_path, store);
    if !send_ok {
        print("dm image send failed: ", session.error);
        return false;
    }
    print("dm image sent id=", result.id,
          " ack_error=", result.ack_error,
          " ack_t=", result.ack_time,
          " participants=", result.participants,
          " pkmsg=", result.pkmsg_count,
          " chat_is_lid=", result.chat_is_lid,
          " bytes=", result.file_length,
          " width=", result.width,
          " height=", result.height,
          " mimetype=", result.mimetype);
    return result.ack_error == 0;
}

fn base_name(path: u8[:]) -> u8[>..] {
    var start: i64 = 0;
    for i in path.len {
        if path[i] == '/' { start = i + 1; }
    }
    var out: u8[>..] = [];
    out.append(path[start..]);
    return out;
}

fn print_typed_result(label: u8[:],
                      result: goose_wa::SendMediaResult&) {
    print(label, " sent id=", result.id,
          " ack_error=", result.ack_error,
          " ack_t=", result.ack_time,
          " participants=", result.participants,
          " devices=", result.devices,
          " pkmsg=", result.pkmsg_count,
          " media_type=", result.media_type,
          " bytes=", result.uploaded.file_length,
          " width=", result.uploaded.width,
          " height=", result.uploaded.height,
          " seconds=", result.uploaded.seconds,
          " ptt=", result.uploaded.ptt,
          " mimetype=", result.uploaded.mimetype,
          " file_name=", result.uploaded.file_name,
          " caption=", result.uploaded.caption);
}

fn verify_uploaded_download(transport: goose_wa::Transport&,
                            session: goose_wa::NoiseSession&,
                            pending: goose_wa::PendingNodes&,
                            ids:     goose_wa::RequestIds&,
                            result:  goose_wa::SendMediaResult&,
                            plaintext: u8[:]) {
    if result.media_type != "document" && result.media_type != "video" {
        return;
    }
    var connection = goose_wa::MediaConnection {};
    if !goose_wa::query_media_connection(
        transport, session, pending, ids, connection) {
        print("uploaded download media query failed: ", session.error);
        return;
    }
    var downloaded: u8[>..] = [];
    var error:      u8[>..] = [];
    var download_ok = false;
    if result.media_type == "document" {
        downloaded, error, download_ok =
            goose_wa::download_document_media(connection, result.document);
    } else {
        downloaded, error, download_ok =
            goose_wa::download_video_media(connection, result.video);
    }
    if !download_ok {
        print("uploaded ", result.media_type, " download failed: ", error);
        return;
    }
    let hash, hash_ok = signal::sha256(downloaded);
    var hash_text: u8[>..] = [];
    if hash_ok { hash_text.append(goose_wa::hex_encode_upper(hash)); }
    print("uploaded ", result.media_type,
          " download verified bytes=", downloaded.len,
          " matches=", downloaded == plaintext,
          " sha256=", hash_text);
}

fn send_typed_dm(transport: goose_wa::Transport&,
                 session:   goose_wa::NoiseSession&,
                 pending:   goose_wa::PendingNodes&, ids: goose_wa::RequestIds&,
                 device:    goose_wa::DeviceIdentity,
                 store:     goose_wa::SignalStore&, store_path: u8[:],
                 recipient: u8[:], path: u8[:], kind: u8[:],
                 seconds: i64, caption: u8[:]) -> bool {
    var plaintext: u8[>..] = [];
    if !read_file(path, plaintext) {
        print("media file could not be read: ", path);
        return false;
    }
    var result = goose_wa::SendMediaResult { .. };
    var send_ok = false;
    if kind == "sticker" {
        result, send_ok = goose_wa::send_sticker_message(
            transport, session, pending, ids, device, store, store_path,
            recipient, plaintext);
    } else if kind == "document" {
        result, send_ok = goose_wa::send_document_message(
            transport, session, pending, ids, device, store, store_path,
            recipient, plaintext, base_name(path), "", caption, 0);
    } else if kind == "video" {
        result, send_ok = goose_wa::send_video_message(
            transport, session, pending, ids, device, store, store_path,
            recipient, plaintext, base_name(path), "", caption, seconds, 0, 0, false);
    } else {
        result, send_ok = goose_wa::send_audio_message(
            transport, session, pending, ids, device, store, store_path,
            recipient, plaintext, seconds, kind == "voice");
    }
    signal::save_signal_store(store_path, store);
    if !send_ok {
        print("dm ", kind, " send failed: ", session.error);
        return false;
    }
    verify_uploaded_download(
        transport, session, pending, ids, result, plaintext);
    var label: u8[>..] = [];
    label.append("dm ");
    label.append(kind);
    print_typed_result(label, result);
    return result.ack_error == 0;
}

fn send_typed_group(transport: goose_wa::Transport&,
                    session: goose_wa::NoiseSession&,
                    pending: goose_wa::PendingNodes&,
                    ids:     goose_wa::RequestIds&,
                    device:  goose_wa::DeviceIdentity,
                    store:   goose_wa::SignalStore&, store_path: u8[:],
                    group:   goose_wa::JID, path: u8[:], kind: u8[:],
                    seconds: i64, caption: u8[:]) -> bool {
    var plaintext: u8[>..] = [];
    if !read_file(path, plaintext) {
        print("media file could not be read: ", path);
        return false;
    }
    var result = goose_wa::SendMediaResult { .. };
    var send_ok = false;
    if kind == "sticker" {
        result, send_ok = goose_wa::send_group_sticker_message(
            transport, session, pending, ids, device, store, store_path,
            group, plaintext);
    } else if kind == "document" {
        result, send_ok = goose_wa::send_group_document_message(
            transport, session, pending, ids, device, store, store_path,
            group, plaintext, base_name(path), "", caption, 0);
    } else if kind == "video" {
        result, send_ok = goose_wa::send_group_video_message(
            transport, session, pending, ids, device, store, store_path,
            group, plaintext, base_name(path), "", caption, seconds, 0, 0, false);
    } else {
        result, send_ok = goose_wa::send_group_audio_message(
            transport, session, pending, ids, device, store, store_path,
            group, plaintext, seconds, kind == "voice");
    }
    signal::save_signal_store(store_path, store);
    if !send_ok {
        print("group ", kind, " send failed: ", session.error);
        return false;
    }
    verify_uploaded_download(
        transport, session, pending, ids, result, plaintext);
    var label: u8[>..] = [];
    label.append("group ");
    label.append(kind);
    print_typed_result(label, result);
    return result.ack_error == 0;
}

fn main() {
    var identity_path: u8[>..] = [];
    identity_path.append("goose-wa-device.bin");
    var wait_seconds: i64 = 60;
    var only_me = false;
    var dm_to:      u8[>..] = [];
    var send_to:    u8[>..] = [];
    var image_path: u8[>..] = [];
    var caption:    u8[>..] = [];
    var media_kind: u8[>..] = [];
    media_kind.append("image");
    var audio_seconds: i64 = 0;
    caption.append("goose-wa media test");
    var positional: i64 = 0;
    var i:          i64 = 1;
    while i < arg_count() {
        var argument: u8[>..] = [];
        arg(i, argument);
        i += 1;
        if argument == "--only-me" && i < arg_count() {
            only_me = true;
            arg(i, image_path);
            i += 1;
            if i < arg_count() {
                arg(i, caption);
                i += 1;
            }
            continue;
        }
        if argument == "--dm" && i + 1 < arg_count() {
            arg(i, dm_to);
            arg(i + 1, image_path);
            i += 2;
            if i < arg_count() {
                arg(i, caption);
                i += 1;
            }
            continue;
        }
        if argument == "--send" && i + 1 < arg_count() {
            arg(i, send_to);
            arg(i + 1, image_path);
            i += 2;
            if i < arg_count() {
                arg(i, caption);
                i += 1;
            }
            continue;
        }
        if (argument == "--only-me-sticker" ||
            argument == "--only-me-audio" ||
            argument == "--only-me-document" ||
            argument == "--only-me-video" ||
            argument == "--only-me-voice") && i < arg_count() {
            only_me = true;
            if argument == "--only-me-sticker" { media_kind = []; media_kind.append("sticker"); }
            else if argument == "--only-me-voice" { media_kind = []; media_kind.append("voice"); }
            else if argument == "--only-me-document" { media_kind = []; media_kind.append("document"); }
            else if argument == "--only-me-video" { media_kind = []; media_kind.append("video"); }
            else { media_kind = []; media_kind.append("audio"); }
            arg(i, image_path);
            i += 1;
            if i < arg_count() {
                if media_kind == "document" || media_kind == "video" {
                    caption = [];
                    arg(i, caption);
                } else {
                    var seconds_text: u8[>..] = [];
                    arg(i, seconds_text);
                    let parsed_seconds, seconds_ok = parse_int(seconds_text);
                    if seconds_ok { audio_seconds = parsed_seconds; }
                }
                i += 1;
            }
            continue;
        }
        if (argument == "--dm-sticker" || argument == "--dm-audio" ||
            argument == "--dm-document" || argument == "--dm-video" ||
            argument == "--dm-voice") && i + 1 < arg_count() {
            if argument == "--dm-sticker" { media_kind = []; media_kind.append("sticker"); }
            else if argument == "--dm-voice" { media_kind = []; media_kind.append("voice"); }
            else if argument == "--dm-document" { media_kind = []; media_kind.append("document"); }
            else if argument == "--dm-video" { media_kind = []; media_kind.append("video"); }
            else { media_kind = []; media_kind.append("audio"); }
            arg(i, dm_to);
            arg(i + 1, image_path);
            i += 2;
            if i < arg_count() {
                if media_kind == "document" || media_kind == "video" {
                    caption = [];
                    arg(i, caption);
                } else {
                    var seconds_text: u8[>..] = [];
                    arg(i, seconds_text);
                    let parsed_seconds, seconds_ok = parse_int(seconds_text);
                    if seconds_ok { audio_seconds = parsed_seconds; }
                }
                i += 1;
            }
            continue;
        }
        if (argument == "--send-sticker" || argument == "--send-audio" ||
            argument == "--send-document" || argument == "--send-video" ||
            argument == "--send-voice") && i + 1 < arg_count() {
            if argument == "--send-sticker" { media_kind = []; media_kind.append("sticker"); }
            else if argument == "--send-voice" { media_kind = []; media_kind.append("voice"); }
            else if argument == "--send-document" { media_kind = []; media_kind.append("document"); }
            else if argument == "--send-video" { media_kind = []; media_kind.append("video"); }
            else { media_kind = []; media_kind.append("audio"); }
            arg(i, send_to);
            arg(i + 1, image_path);
            i += 2;
            if i < arg_count() {
                if media_kind == "document" || media_kind == "video" {
                    caption = [];
                    arg(i, caption);
                } else {
                    var seconds_text: u8[>..] = [];
                    arg(i, seconds_text);
                    let parsed_seconds, seconds_ok = parse_int(seconds_text);
                    if seconds_ok { audio_seconds = parsed_seconds; }
                }
                i += 1;
            }
            continue;
        }
        positional += 1;
        if positional == 1 {
            identity_path = copy(argument);
        } else if positional == 2 {
            let parsed, parsed_ok = parse_int(argument);
            if parsed_ok && parsed >= 0 { wait_seconds = parsed; }
        }
    }
    var device, device_ok = signal::load_device_identity(identity_path);
    if !device_ok || device.jid_user.len == 0 {
        print("no paired identity in ", identity_path);
        exit(1);
    }
    var store_path: u8[>..] = [];
    store_path.append(identity_path);
    store_path.append(".signal.bin");
    var store = goose_wa::SignalStore {};
    if !signal::load_or_create_signal_store(store_path, store) {
        print("signal store is corrupt: ", store_path);
        exit(1);
    }
    print("identity ready, device ", device.device_id,
          ", sessions ", store.sessions.len,
          ", sender_keys ", store.sender_keys.len);
    var ids = goose_wa::new_request_ids();
    for reconnect_attempt in 4 {
        var transport = goose_wa::Transport {};
        var session = goose_wa::NoiseSession {};
        var pending = goose_wa::PendingNodes {};
        if !goose_wa::noise_connect(transport, session, device) {
            print("connect failed: ", session.error);
            exit(1);
        }
        var logged_in = false;
        var reconnect = false;
        for attempt in 256 {
            var tree = goose_wa::BinaryNodeTree {};
            let status = goose_wa::next_node(
                transport, session, pending, tree, 60000);
            if status != 1 {
                print("receive failed before login: ", session.error);
                break;
            }
            let tag = signal::node_tag(tree, 0);
            if tag == "success" {
                logged_in = true;
                let lid_user, lid_server, lid_device, lid_ok =
                    signal::node_jid_attribute(tree, 0, "lid");
                if lid_ok && lid_user.len > 0 && lid_user.len <= 32 {
                    device.lid_user = lid_user;
                    signal::save_device_identity(identity_path, device);
                }
                print("login success");
                break;
            }
            if tag == "failure" {
                print("login failure: ", describe_safe(tree));
                break;
            }
            if tag == "stream:error" {
                let code, code_ok = goose_wa::stream_error_code(tree);
                print("stream error code=", code);
                if code_ok && code == "515" { reconnect = true; }
                break;
            }
            handle_node(transport, session, pending, ids, device, store,
                        store_path, tree);
        }
        if !logged_in {
            goose_wa::noise_close(transport);
            if reconnect { continue; }
            exit(1);
        }
        let server_count, count_ok = goose_wa::get_server_prekey_count(
            transport, session, pending, ids);
        if count_ok && server_count < signal::MIN_PREKEY_COUNT {
            if goose_wa::upload_prekeys(
                transport, session, pending, ids, device, store, store_path,
                signal::WANTED_PREKEY_COUNT) {
                signal::save_signal_store(store_path, store);
                print("prekeys uploaded");
            }
        }
        let active_id = goose_wa::next_request_id(ids);
        if goose_wa::send_active(transport, session, active_id) {
            var active_response = goose_wa::BinaryNodeTree {};
            goose_wa::wait_for_iq(
                transport, session, pending, active_id, active_response,
                75000);
        }
        goose_wa::send_presence_available(transport, session, "goose-wa");
        drain(transport, session, pending, ids, device, store, store_path,
              30, true);
        var sent = true;
        if only_me {
            let group, group_ok = find_only_me(
                transport, session, pending, ids);
            if !group_ok {
                print("Only Me group was not found");
                sent = false;
            } else {
                print("Only Me group found");
                if media_kind == "image" {
                    sent = send_image(
                        transport, session, pending, ids, device, store,
                        store_path, group, image_path, caption);
                } else {
                    sent = send_typed_group(
                        transport, session, pending, ids, device, store,
                        store_path, group, image_path, media_kind,
                        audio_seconds, caption);
                }
            }
        } else if dm_to.len > 0 {
            if media_kind == "image" {
                sent = send_dm_image(
                    transport, session, pending, ids, device, store,
                    store_path, dm_to, image_path, caption);
            } else {
                sent = send_typed_dm(
                    transport, session, pending, ids, device, store,
                    store_path, dm_to, image_path, media_kind,
                    audio_seconds, caption);
            }
        } else if send_to.len > 0 {
            let group, group_ok = signal::parse_jid(send_to);
            if !group_ok || group.server != "g.us" {
                print("not a group jid");
                sent = false;
            } else {
                if media_kind == "image" {
                    sent = send_image(
                        transport, session, pending, ids, device, store,
                        store_path, group, image_path, caption);
                } else {
                    sent = send_typed_group(
                        transport, session, pending, ids, device, store,
                        store_path, group, image_path, media_kind,
                        audio_seconds, caption);
                }
            }
        }
        if wait_seconds > 0 {
            print("listening ", wait_seconds, "s");
            drain(transport, session, pending, ids, device, store,
                  store_path, wait_seconds, false);
        }
        signal::save_signal_store(store_path, store);
        goose_wa::noise_close(transport);
        if !sent { exit(1); }
        return;
    }
    print("reconnect attempts exhausted");
    exit(1);
}
