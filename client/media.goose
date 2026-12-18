namespace goose_wa;

fn wa_client_send_image(client: WaClient&, phone: u8[:],
                        plaintext: const u8[:], caption: u8[:])
    -> SendImageResult, bool {
    if !wa_client_require_connected(client) {
        return SendImageResult { .. }, false;
    }
    return send_image_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, plaintext, caption);
}

fn wa_client_send_group_image(client: WaClient&, group: JID,
                              plaintext: const u8[:], caption: u8[:])
    -> SendGroupImageResult, bool {
    if !wa_client_require_connected(client) {
        return SendGroupImageResult { .. }, false;
    }
    return send_group_image_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, plaintext, caption);
}

fn wa_client_send_sticker(client: WaClient&, phone: u8[:],
                          plaintext: const u8[:])
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("sticker"), false;
    }
    return send_sticker_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, plaintext);
}

fn wa_client_send_group_sticker(client: WaClient&, group: JID,
                                plaintext: const u8[:])
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("sticker"), false;
    }
    return send_group_sticker_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, plaintext);
}

fn wa_client_send_sticker_metadata(client: WaClient&, phone: u8[:],
                                   plaintext: const u8[:],
                                   metadata: StickerMetadata)
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("sticker"), false;
    }
    return send_sticker_message_with_metadata(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, plaintext,
        metadata);
}

fn wa_client_send_audio(client: WaClient&, phone: u8[:],
                        plaintext: const u8[:], seconds: i64,
                        ptt: bool) -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("audio"), false;
    }
    return send_audio_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, plaintext, seconds,
        ptt);
}

fn wa_client_send_group_audio(client: WaClient&, group: JID,
                              plaintext: const u8[:], seconds: i64,
                              ptt: bool) -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("audio"), false;
    }
    return send_group_audio_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, plaintext, seconds,
        ptt);
}

fn wa_client_send_document(client: WaClient&, phone: u8[:],
                           plaintext: const u8[:], file_name: u8[:],
                           mimetype:  u8[:], caption: u8[:],
                           page_count: i64) -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("document"), false;
    }
    return send_document_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, plaintext,
        file_name, mimetype, caption, page_count);
}

fn wa_client_send_group_document(client: WaClient&, group: JID,
                                 plaintext: const u8[:],
                                 file_name: u8[:], mimetype: u8[:],
                                 caption: u8[:], page_count: i64)
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("document"), false;
    }
    return send_group_document_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, plaintext,
        file_name, mimetype, caption, page_count);
}

fn wa_client_send_video(client: WaClient&, phone: u8[:],
                        plaintext: const u8[:], file_name: u8[:],
                        mimetype:  u8[:], caption: u8[:], seconds: i64,
                        width: i64, height: i64, gif_playback: bool)
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("video"), false;
    }
    return send_video_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, phone, plaintext,
        file_name, mimetype, caption, seconds, width, height,
        gif_playback);
}

fn wa_client_send_group_video(client: WaClient&, group: JID,
                              plaintext: const u8[:], file_name: u8[:],
                              mimetype:  u8[:], caption: u8[:],
                              seconds:   i64, width: i64, height: i64,
                              gif_playback: bool)
    -> SendMediaResult, bool {
    if !wa_client_require_connected(client) {
        return empty_send_media_result("video"), false;
    }
    return send_group_video_message(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, client.device,
        wa_client_store, client.store_path, group, plaintext,
        file_name, mimetype, caption, seconds, width, height,
        gif_playback);
}
