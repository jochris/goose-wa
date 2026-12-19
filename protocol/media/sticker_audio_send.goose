import os;
import std;

namespace goose_wa;

struct SendMediaResult {
    id:              u8[..128],
    ack_error:       i64,
    ack_time:        i64,
    participants:    i64,
    devices:         i64,
    pkmsg_count:     i64,
    chat_is_lid:     bool,
    addressing_mode: u8[..16],
    media_type:      u8[..16],
    uploaded:        UploadedMedia,
    sticker:         StickerInfo,
    audio:           AudioInfo,
    document:        DocumentInfo = DocumentInfo {},
    video:           VideoInfo    = VideoInfo {},
}

fn empty_send_media_result(media_type: u8[:]) -> SendMediaResult {
    return SendMediaResult {
        id:          "", ack_error: 0, ack_time: 0, participants: 0, devices: 0,
        pkmsg_count: 0, chat_is_lid: false, addressing_mode: "",
        media_type:  media_type,
        uploaded: UploadedMedia {
            url:             "", direct_path: "", media_key: "", file_sha256: "",
            file_enc_sha256: "", file_length: 0, mimetype: "",
            width:           0, height: 0, seconds: 0, ptt: false,
            is_animated:     false,
        },
        sticker: StickerInfo {}, audio: AudioInfo {},
    };
}

fn fill_send_media_info(result: SendMediaResult&) {
    result.sticker.url = result.uploaded.url;
    result.sticker.direct_path = result.uploaded.direct_path;
    result.sticker.mimetype = result.uploaded.mimetype;
    result.sticker.media_key = result.uploaded.media_key;
    result.sticker.file_sha256 = result.uploaded.file_sha256;
    result.sticker.file_enc_sha256 = result.uploaded.file_enc_sha256;
    result.sticker.file_length = result.uploaded.file_length;
    result.sticker.width = result.uploaded.width;
    result.sticker.height = result.uploaded.height;
    result.sticker.is_animated = result.uploaded.is_animated;
    result.audio.url = result.uploaded.url;
    result.audio.direct_path = result.uploaded.direct_path;
    result.audio.mimetype = result.uploaded.mimetype;
    result.audio.media_key = result.uploaded.media_key;
    result.audio.file_sha256 = result.uploaded.file_sha256;
    result.audio.file_enc_sha256 = result.uploaded.file_enc_sha256;
    result.audio.file_length = result.uploaded.file_length;
    result.audio.seconds = result.uploaded.seconds;
    result.audio.ptt = result.uploaded.ptt;
    result.document.url = result.uploaded.url;
    result.document.direct_path = result.uploaded.direct_path;
    result.document.mimetype = result.uploaded.mimetype;
    result.document.title = result.uploaded.title;
    result.document.file_name = result.uploaded.file_name;
    result.document.caption = result.uploaded.caption;
    result.document.media_key = result.uploaded.media_key;
    result.document.file_sha256 = result.uploaded.file_sha256;
    result.document.file_enc_sha256 = result.uploaded.file_enc_sha256;
    result.document.file_length = result.uploaded.file_length;
    result.document.page_count = result.uploaded.page_count;
    result.video.url = result.uploaded.url;
    result.video.direct_path = result.uploaded.direct_path;
    result.video.mimetype = result.uploaded.mimetype;
    result.video.caption = result.uploaded.caption;
    result.video.media_key = result.uploaded.media_key;
    result.video.file_sha256 = result.uploaded.file_sha256;
    result.video.file_enc_sha256 = result.uploaded.file_enc_sha256;
    result.video.file_length = result.uploaded.file_length;
    result.video.seconds = result.uploaded.seconds;
    result.video.width = result.uploaded.width;
    result.video.height = result.uploaded.height;
    result.video.gif_playback = result.uploaded.gif_playback;
}

fn encrypt_typed_media_for_devices(tree: BinaryNodeTree&,
                                   participants_node: i64,
                                   device:            DeviceIdentity,
                                   store:             SignalStore&,
                                   devices:           JID[:], plaintext: u8[:],
                                   media_type:        u8[:],
                                   stanza_type:       u8[:],
                                   require_primary: bool)
    -> i64, i64, bool {
    var added:       i64 = 0;
    var pkmsg_count: i64 = 0;
    var primary_ok = !require_primary;
    let padded, pad_ok = signal::wa_pad_message(plaintext);
    if !pad_ok { return 0, 0, false; }
    for device_jid in devices {
        let index = signal::signal_session_for_jid(store, device_jid);
        if !store.sessions[index].established { continue; }
        let content, is_prekey, encrypt_ok =
            signal::signal_encrypt(store.sessions[index], device, padded);
        if !encrypt_ok { continue; }
        let to_node = signal::binary_node_add(tree, participants_node, "to");
        binary_node_add_jid_attribute(tree, to_node, "jid", device_jid);
        let enc_node = signal::binary_node_add(tree, to_node, "enc");
        signal::binary_node_add_attribute(tree, enc_node, "v", "2");
        signal::binary_node_add_attribute(
            tree, enc_node, "type", if is_prekey { "pkmsg" } else { "msg" });
        if media_type.len > 0 {
            signal::binary_node_add_attribute(
                tree, enc_node, "mediatype", media_type);
        }
        if stanza_type == "reaction" {
            signal::binary_node_add_attribute(
                tree, enc_node, "decrypt-fail", "hide");
        }
        signal::binary_node_set_content(tree, enc_node, content);
        added += 1;
        if is_prekey { pkmsg_count += 1; }
        if device_jid.device == 0 { primary_ok = true; }
    }
    return added, pkmsg_count, primary_ok && added > 0;
}

fn send_dm_prepared_message(transport: Transport&, session: NoiseSession&,
                          pending:       PendingNodes&, ids: RequestIds&,
                          device:        DeviceIdentity, store: SignalStore&,
                          store_path:    u8[:], recipient_phone: u8[:],
                          message_bytes: u8[:], stanza_type: u8[:],
                          media_type:    u8[:],
                          result: SendMediaResult&) -> bool {
    if device.jid_user.len == 0 || recipient_phone.len == 0 {
        noise_set_error(session, "not logged in or empty recipient");
        return false;
    }
    let recipient_pn = signal::new_user_jid(recipient_phone);
    var chat = recipient_pn;
    let info_users, info_ok = usync_users(
        transport, session, pending, ids, [recipient_pn], true, store);
    if info_ok {
        let info_index = usync_find_user(info_users, recipient_pn);
        if info_index >= 0 && info_users[info_index].has_lid {
            chat = signal::to_non_ad(info_users[info_index].lid);
            result.chat_is_lid = chat.server == signal::SERVER_HIDDEN;
        }
    }
    var own_chat = signal::new_user_jid(device.jid_user);
    if device.lid_user.len > 0 && result.chat_is_lid {
        own_chat = signal::new_jid(device.lid_user, signal::SERVER_HIDDEN);
    }
    let device_users, devices_ok = usync_users(
        transport, session, pending, ids, [chat, own_chat], false, store);
    if !devices_ok {
        noise_set_error(session, "device list query failed");
        return false;
    }
    var recipient_devices: JID[>..] = [];
    var own_devices:       JID[>..] = [];
    let recipient_index = usync_find_user(device_users, chat);
    if recipient_index >= 0 {
        for i in device_users[recipient_index].device_count {
            recipient_devices.push(device_users[recipient_index].devices[i]);
        }
    }
    if recipient_devices.len == 0 { recipient_devices.push(chat); }
    let own_index = usync_find_user(device_users, own_chat);
    if own_index >= 0 {
        for i in device_users[own_index].device_count {
            let own_device = device_users[own_index].devices[i];
            let is_self = own_device.user == own_chat.user &&
                          own_device.server == own_chat.server &&
                          own_device.device == device.device_id;
            if !is_self { own_devices.push(own_device); }
        }
    }
    var need_bundles: JID[>..] = [];
    for device_jid in recipient_devices {
        if !signal::signal_has_session(store, device_jid) {
            need_bundles.push(device_jid);
        }
    }
    for device_jid in own_devices {
        if !signal::signal_has_session(store, device_jid) {
            need_bundles.push(device_jid);
        }
    }
    if need_bundles.len > 0 {
        let bundles, bundles_ok = fetch_prekey_bundles(
            transport, session, pending, ids, need_bundles);
        if !bundles_ok {
            noise_set_error(session, "prekey bundle fetch failed");
            return false;
        }
        for bundle_result in bundles {
            if bundle_result.ok {
                signal::signal_process_bundle(
                    store, device, bundle_result.jid, bundle_result.bundle);
            }
        }
    }
    let message_id, id_ok = generate_message_id(device.jid_user);
    if !id_ok { return false; }
    result.id = message_id;
    var tree = BinaryNodeTree {};
    let root = signal::binary_node_add(tree, -1, "message");
    signal::binary_node_add_attribute(tree, root, "id", message_id);
    signal::binary_node_add_attribute(tree, root, "type",
        if stanza_type == "interactive" { "text" } else { stanza_type });
    binary_node_add_jid_attribute(tree, root, "to", chat);
    if result.chat_is_lid {
        binary_node_add_jid_attribute(
            tree, root, "peer_recipient_pn", recipient_pn);
    }
    let participants_node = signal::binary_node_add(tree, root, "participants");
    let recipient_added, recipient_pkmsg, recipient_ok =
        encrypt_typed_media_for_devices(
            tree, participants_node, device, store, recipient_devices,
            message_bytes, media_type, stanza_type, true);
    if !recipient_ok {
        noise_set_error(session, "no session for recipient primary device");
        return false;
    }
    result.participants += recipient_added;
    result.devices += recipient_added;
    result.pkmsg_count += recipient_pkmsg;
    if own_devices.len > 0 {
        let own_added, own_pkmsg, _ = encrypt_typed_media_for_devices(
            tree, participants_node, device, store, own_devices,
            wa_device_sent_message_bytes(signal::jid_string(chat), message_bytes),
            media_type, stanza_type, false);
        result.participants += own_added;
        result.devices += own_added;
        result.pkmsg_count += own_pkmsg;
    }
    if result.pkmsg_count > 0 && device.account_identity.len == 0 {
        noise_set_error(session,
            "account identity missing for pkmsg, re-pair needed");
        return false;
    }
    if result.pkmsg_count > 0 {
        let identity_node = signal::binary_node_add(tree, root, "device-identity");
        signal::binary_node_set_content(
            tree, identity_node, device.account_identity);
    }
    if stanza_type == "interactive" {
        add_native_flow_biz_node(tree, root);
    }
    let token, token_ok = signal::signal_privacy_token(store, chat);
    if token_ok && token.len > 0 {
        let token_node = signal::binary_node_add(tree, root, "tctoken");
        signal::binary_node_set_content(tree, token_node, token);
    }
    if store_path.len > 0 && !signal::save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return false;
    }
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send message node");
        return false;
    }
    let ack_error, ack_time, ack_ok =
        wait_for_message_ack(transport, session, pending, message_id, 150000);
    if !ack_ok {
        noise_set_error(session, "message ack timed out");
        return false;
    }
    result.ack_error = ack_error;
    result.ack_time = ack_time;
    if ack_error == 0 {
        issue_privacy_token(transport, session, pending, ids, chat);
    }
    return true;
}

fn send_group_prepared_message(transport: Transport&,
                             session:       NoiseSession&,
                             pending:       PendingNodes&, ids: RequestIds&,
                             device:        DeviceIdentity, store: SignalStore&,
                             store_path:    u8[:], group: JID,
                             message_bytes: u8[:], stanza_type: u8[:],
                             media_type:    u8[:],
                             result: SendMediaResult&) -> bool {
    if device.jid_user.len == 0 || group.server != signal::SERVER_GROUP ||
       group.user.len == 0 {
        noise_set_error(session, "not logged in or not a group");
        return false;
    }
    var info = GroupInfo { jid: JID { .. } };
    if !get_group_info(transport, session, pending, ids, group, info) {
        noise_set_error(session, "group info query failed");
        return false;
    }
    lid_pn_remember_group(store, info);
    result.participants = info.participants.len;
    result.addressing_mode = info.addressing_mode;
    if info.participants.len == 0 {
        noise_set_error(session, "group has no participants");
        return false;
    }
    var wire:       JID[>..] = [];
    var encryption: JID[>..] = [];
    if !group_participant_devices(transport, session, pending, ids,
                                  device, store, info, wire, encryption) {
        noise_set_error(session, "group device list query failed");
        return false;
    }
    if !group_fetch_missing_bundles(
        transport, session, pending, ids, device, store, encryption) {
        noise_set_error(session, "prekey bundle fetch failed");
        return false;
    }
    let group_id = signal::jid_string(group);
    let own = own_group_sender(device);
    let record_index = signal::sender_key_ensure_own(store, group_id, own);
    if record_index < 0 {
        noise_set_error(session, "sender key creation failed");
        return false;
    }
    let distribution = signal::wa_sender_key_distribution_bytes(
        group_id,
        signal::sender_key_distribution_bytes(
            store.sender_keys[record_index].states[0]));
    let padded, pad_ok = signal::wa_pad_message(message_bytes);
    if !pad_ok { return false; }
    let skmsg, skmsg_ok = signal::sender_key_encrypt(store, group_id, own, padded);
    if !skmsg_ok {
        noise_set_error(session, "sender key encrypt failed");
        return false;
    }
    let message_id, id_ok = generate_message_id(device.jid_user);
    if !id_ok { return false; }
    result.id = message_id;
    var tree = BinaryNodeTree {};
    let root = signal::binary_node_add(tree, -1, "message");
    signal::binary_node_add_attribute(tree, root, "id", message_id);
    signal::binary_node_add_attribute(tree, root, "type",
        if stanza_type == "interactive" { "text" } else { stanza_type });
    binary_node_add_jid_attribute(tree, root, "to", group);
    if info.addressing_mode == "lid" {
        signal::binary_node_add_attribute(tree, root, "addressing_mode", "lid");
    }
    signal::binary_node_add_attribute(
        tree, root, "phash", participant_list_hash(wire));
    let participants_node = signal::binary_node_add(tree, root, "participants");
    let added, pkmsg_count = group_encrypt_distribution(
        tree, participants_node, device, store, wire, encryption,
        distribution, stanza_type);
    result.devices = added;
    result.pkmsg_count = pkmsg_count;
    if added == 0 {
        noise_set_error(session, "no participant device could be encrypted for");
        return false;
    }
    if pkmsg_count > 0 && device.account_identity.len == 0 {
        noise_set_error(session,
            "account identity missing for pkmsg distribution, re-pair needed");
        return false;
    }
    if pkmsg_count > 0 {
        let identity_node = signal::binary_node_add(tree, root, "device-identity");
        signal::binary_node_set_content(
            tree, identity_node, device.account_identity);
    }
    let enc_node = signal::binary_node_add(tree, root, "enc");
    signal::binary_node_add_attribute(tree, enc_node, "v", "2");
    signal::binary_node_add_attribute(tree, enc_node, "type", "skmsg");
    if media_type.len > 0 {
        signal::binary_node_add_attribute(tree, enc_node, "mediatype", media_type);
    }
    signal::binary_node_set_content(tree, enc_node, skmsg);
    if stanza_type == "interactive" {
        add_native_flow_biz_node(tree, root);
    }
    if store_path.len > 0 && !signal::save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return false;
    }
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send group message node");
        return false;
    }
    let ack_error, ack_time, ack_ok =
        wait_for_message_ack(transport, session, pending, message_id, 150000);
    if !ack_ok {
        noise_set_error(session, "group message ack timed out");
        return false;
    }
    result.ack_error = ack_error;
    result.ack_time = ack_time;
    return true;
}

fn send_sticker_message(transport: Transport&, session: NoiseSession&,
                        pending:    PendingNodes&, ids: RequestIds&,
                        device:     DeviceIdentity, store: SignalStore&,
                        store_path: u8[:], recipient_phone: u8[:],
                        plaintext: const u8[:])
    -> SendMediaResult, bool {
    var result = empty_send_media_result("sticker");
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_sticker_media(connection, plaintext);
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

fn send_group_sticker_message(transport: Transport&,
                              session:    NoiseSession&,
                              pending:    PendingNodes&, ids: RequestIds&,
                              device:     DeviceIdentity, store: SignalStore&,
                              store_path: u8[:], group: JID,
                              plaintext: const u8[:])
    -> SendMediaResult, bool {
    var result = empty_send_media_result("sticker");
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_sticker_media(connection, plaintext);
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

fn send_audio_message(transport: Transport&, session: NoiseSession&,
                      pending:    PendingNodes&, ids: RequestIds&,
                      device:     DeviceIdentity, store: SignalStore&,
                      store_path: u8[:], recipient_phone: u8[:],
                      plaintext: const u8[:], seconds: i64, ptt: bool)
    -> SendMediaResult, bool {
    var result = empty_send_media_result(if ptt { "ptt" } else { "audio" });
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_audio_media(connection, plaintext, seconds, ptt);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let waveform = audio_waveform(plaintext);
    result.audio.waveform = waveform;
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone, wa_audio_message_bytes(uploaded, waveform),
        "media", result.media_type, result);
    return result, sent;
}

fn send_group_audio_message(transport: Transport&,
                            session:    NoiseSession&,
                            pending:    PendingNodes&, ids: RequestIds&,
                            device:     DeviceIdentity, store: SignalStore&,
                            store_path: u8[:], group: JID,
                            plaintext:  const u8[:], seconds: i64,
                            ptt: bool) -> SendMediaResult, bool {
    var result = empty_send_media_result(if ptt { "ptt" } else { "audio" });
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_audio_media(connection, plaintext, seconds, ptt);
    result.uploaded = uploaded;
    fill_send_media_info(result);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    let waveform = audio_waveform(plaintext);
    result.audio.waveform = waveform;
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group, wa_audio_message_bytes(uploaded, waveform),
        "media", result.media_type, result);
    return result, sent;
}
