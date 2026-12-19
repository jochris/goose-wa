import os;
import std;

namespace goose_wa;

struct SendImageResult {
    id:           u8[..128],
    ack_error:    i64,
    ack_time:     i64,
    participants: i64,
    pkmsg_count:  i64,
    chat_is_lid:  bool,
    file_length:  i64,
    width:        i64,
    height:       i64,
    mimetype:     u8[..64],
    image:        ImageInfo,
}

fn wa_device_sent_message_bytes(destination_jid: u8[:],
                                message: u8[:]) -> u8[>..] {
    var inner: u8[>..] = [];
    signal::proto_field_bytes(inner, 1, destination_jid);
    signal::proto_field_bytes(inner, 2, message);
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 31, inner);
    return out;
}

fn encrypt_media_for_devices(tree: BinaryNodeTree&,
                             participants_node: i64,
                             device: DeviceIdentity, store: SignalStore&,
                             devices: JID[:], plaintext: u8[:],
                             require_primary: bool) -> i64, i64, bool {
    var added: i64 = 0;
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
        signal::binary_node_add_attribute(tree, enc_node, "mediatype", "image");
        signal::binary_node_set_content(tree, enc_node, content);
        added += 1;
        if is_prekey { pkmsg_count += 1; }
        if device_jid.device == 0 { primary_ok = true; }
    }
    return added, pkmsg_count, primary_ok && added > 0;
}

fn send_image_message(transport: Transport&, session: NoiseSession&,
                      pending: PendingNodes&, ids: RequestIds&,
                      device: DeviceIdentity, store: SignalStore&,
                      store_path: u8[:], recipient_phone: u8[:],
                      plaintext: const u8[:], caption: u8[:])
    -> SendImageResult, bool {
    var result = SendImageResult {
        id: "", ack_error: 0, ack_time: 0, participants: 0,
        pkmsg_count: 0, chat_is_lid: false,
        file_length: plaintext.len, width: 0, height: 0,
        mimetype: "", image: ImageInfo {},
    };
    if device.jid_user.len == 0 || recipient_phone.len == 0 ||
       plaintext.len == 0 {
        noise_set_error(session, "not logged in, empty recipient or image");
        return result, false;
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
        return result, false;
    }
    var recipient_devices: JID[>..] = [];
    var own_devices: JID[>..] = [];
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
            return result, false;
        }
        for bundle_result in bundles {
            if bundle_result.ok {
                signal::signal_process_bundle(
                    store, device, bundle_result.jid, bundle_result.bundle);
            }
        }
    }
    var connection = MediaConnection {};
    if !query_media_connection(transport, session, pending, ids,
                               connection) {
        return result, false;
    }
    let uploaded, upload_error, upload_ok =
        upload_image_media(connection, plaintext);
    if !upload_ok {
        noise_set_error(session, upload_error);
        return result, false;
    }
    result.width = uploaded.width;
    result.height = uploaded.height;
    result.mimetype = uploaded.mimetype;
    result.image.url = uploaded.url;
    result.image.direct_path = uploaded.direct_path;
    result.image.mimetype = uploaded.mimetype;
    result.image.caption = caption;
    result.image.media_key = uploaded.media_key;
    result.image.file_sha256 = uploaded.file_sha256;
    result.image.file_enc_sha256 = uploaded.file_enc_sha256;
    result.image.file_length = uploaded.file_length;
    result.image.width = uploaded.width;
    result.image.height = uploaded.height;
    let message_id, id_ok = generate_message_id(device.jid_user);
    if !id_ok { return result, false; }
    result.id = message_id;
    var tree = BinaryNodeTree {};
    let root = signal::binary_node_add(tree, -1, "message");
    signal::binary_node_add_attribute(tree, root, "id", message_id);
    signal::binary_node_add_attribute(tree, root, "type", "media");
    binary_node_add_jid_attribute(tree, root, "to", chat);
    if result.chat_is_lid {
        binary_node_add_jid_attribute(
            tree, root, "peer_recipient_pn", recipient_pn);
    }
    let participants_node = signal::binary_node_add(tree, root, "participants");
    let image_bytes = wa_image_message_bytes(uploaded, caption);
    let recipient_added, recipient_pkmsg, recipient_ok =
        encrypt_media_for_devices(
            tree, participants_node, device, store, recipient_devices,
            image_bytes, true);
    if !recipient_ok {
        noise_set_error(session, "no session for recipient primary device");
        return result, false;
    }
    result.participants += recipient_added;
    result.pkmsg_count += recipient_pkmsg;
    if own_devices.len > 0 {
        let own_added, own_pkmsg, _ = encrypt_media_for_devices(
            tree, participants_node, device, store, own_devices,
            wa_device_sent_message_bytes(signal::jid_string(chat), image_bytes),
            false);
        result.participants += own_added;
        result.pkmsg_count += own_pkmsg;
    }
    if result.pkmsg_count > 0 && device.account_identity.len == 0 {
        noise_set_error(session,
            "account identity missing for pkmsg, re-pair needed");
        return result, false;
    }
    if result.pkmsg_count > 0 {
        let identity_node = signal::binary_node_add(tree, root, "device-identity");
        signal::binary_node_set_content(
            tree, identity_node, device.account_identity);
    }
    let token, token_ok = signal::signal_privacy_token(store, chat);
    if token_ok && token.len > 0 {
        let token_node = signal::binary_node_add(tree, root, "tctoken");
        signal::binary_node_set_content(tree, token_node, token);
    }
    if store_path.len > 0 && !signal::save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return result, false;
    }
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send image node");
        return result, false;
    }
    let ack_error, ack_time, ack_ok =
        wait_for_message_ack(transport, session, pending, message_id, 150000);
    if !ack_ok {
        noise_set_error(session, "image ack timed out");
        return result, false;
    }
    result.ack_error = ack_error;
    result.ack_time = ack_time;
    if ack_error == 0 {
        issue_privacy_token(transport, session, pending, ids, chat);
    }
    return result, true;
}
