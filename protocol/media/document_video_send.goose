import os;
import std;

namespace goose_wa;

fn send_document_message(transport: Transport&, session: NoiseSession&,
                         pending:    PendingNodes&, ids: RequestIds&,
                         device:     DeviceIdentity, store: SignalStore&,
                         store_path: u8[:], recipient_phone: u8[:],
                         plaintext:  const u8[:], file_name: u8[:],
                         mimetype:   u8[:], caption: u8[:],
                         page_count: i64)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("document");
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok = upload_document_media(
        connection, plaintext, file_name, mimetype, caption, page_count);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone, wa_document_message_bytes(uploaded), "media",
        "document", result);
    return result, sent;
}

fn send_group_document_message(transport: Transport&,
                               session:    NoiseSession&,
                               pending:    PendingNodes&, ids: RequestIds&,
                               device:     DeviceIdentity, store: SignalStore&,
                               store_path: u8[:], group: JID,
                               plaintext:  const u8[:], file_name: u8[:],
                               mimetype:   u8[:], caption: u8[:],
                               page_count: i64)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("document");
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok = upload_document_media(
        connection, plaintext, file_name, mimetype, caption, page_count);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group, wa_document_message_bytes(uploaded), "media", "document",
        result);
    return result, sent;
}

fn send_video_message(transport: Transport&, session: NoiseSession&,
                      pending:    PendingNodes&, ids: RequestIds&,
                      device:     DeviceIdentity, store: SignalStore&,
                      store_path: u8[:], recipient_phone: u8[:],
                      plaintext:  const u8[:], file_name: u8[:],
                      mimetype:   u8[:], caption: u8[:], seconds: i64,
                      width: i64, height: i64, gif_playback: bool)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("video");
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok = upload_video_media(
        connection, plaintext, file_name, mimetype, caption, seconds,
        width, height, gif_playback);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone, wa_video_message_bytes(uploaded), "media",
        "video", result);
    return result, sent;
}

fn send_group_video_message(transport: Transport&,
                            session:    NoiseSession&,
                            pending:    PendingNodes&, ids: RequestIds&,
                            device:     DeviceIdentity, store: SignalStore&,
                            store_path: u8[:], group: JID,
                            plaintext:  const u8[:], file_name: u8[:],
                            mimetype:   u8[:], caption: u8[:], seconds: i64,
                            width: i64, height: i64, gif_playback: bool)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("video");
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok = upload_video_media(
        connection, plaintext, file_name, mimetype, caption, seconds,
        width, height, gif_playback);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group, wa_video_message_bytes(uploaded), "media", "video",
        result);
    return result, sent;
}
