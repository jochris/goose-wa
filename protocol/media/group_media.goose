import os;
import std;

namespace goose_wa;

struct SendGroupImageResult {
    id:                u8[..128],
    ack_error:         i64,
    ack_time:          i64,
    participant_count: i64,
    devices:           i64,
    pkmsg_count:       i64,
    addressing_mode:   u8[..16],
    direct_path:       u8[..1024],
    file_length:       i64,
    width:             i64,
    height:            i64,
    mimetype:          u8[..64],
    image:             ImageInfo,
}

fn send_group_image_message(transport: Transport&, session: NoiseSession&,
                            pending:    PendingNodes&, ids: RequestIds&,
                            device:     DeviceIdentity, store: SignalStore&,
                            store_path: u8[:], group: JID,
                            plaintext: const u8[:], caption: u8[:])
    -> SendGroupImageResult, bool {
    var result = SendGroupImageResult {
        id:          "", ack_error: 0, ack_time: 0, participant_count: 0,
        devices:     0, pkmsg_count: 0, addressing_mode: "",
        direct_path: "", file_length: plaintext.len, width: 0, height: 0,
        mimetype:    "", image: ImageInfo {},
    };
    if device.jid_user.len == 0 || group.server != signal::SERVER_GROUP ||
       group.user.len == 0 || plaintext.len == 0 {
        noise_set_error(session, "not logged in, not a group, or empty image");
        return result, false;
    }
    var info = GroupInfo { jid: JID { .. } };
    if !get_group_info(transport, session, pending, ids, group, info) {
        noise_set_error(session, "group info query failed");
        return result, false;
    }
    lid_pn_remember_group(store, info);
    result.participant_count = info.participants.len;
    result.addressing_mode = info.addressing_mode;
    if info.participants.len == 0 {
        noise_set_error(session, "group has no participants");
        return result, false;
    }
    var wire:       JID[>..] = [];
    var encryption: JID[>..] = [];
    if !group_participant_devices(transport, session, pending, ids,
                                  device, store, info, wire, encryption) {
        noise_set_error(session, "group device list query failed");
        return result, false;
    }
    if !group_fetch_missing_bundles(
        transport, session, pending, ids, device, store, encryption) {
        noise_set_error(session, "prekey bundle fetch failed");
        return result, false;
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
    result.direct_path = uploaded.direct_path;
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
    let group_id = signal::jid_string(group);
    let own = own_group_sender(device);
    let record_index = signal::sender_key_ensure_own(store, group_id, own);
    if record_index < 0 {
        noise_set_error(session, "sender key creation failed");
        return result, false;
    }
    let distribution = signal::wa_sender_key_distribution_bytes(
        group_id,
        signal::sender_key_distribution_bytes(
            store.sender_keys[record_index].states[0]));
    let padded, pad_ok =
        signal::wa_pad_message(wa_image_message_bytes(uploaded, caption));
    if !pad_ok { return result, false; }
    let skmsg, skmsg_ok = signal::sender_key_encrypt(store, group_id, own, padded);
    if !skmsg_ok {
        noise_set_error(session, "sender key encrypt failed");
        return result, false;
    }
    let message_id, id_ok = generate_message_id(device.jid_user);
    if !id_ok { return result, false; }
    result.id = message_id;
    var tree = BinaryNodeTree {};
    let root = signal::binary_node_add(tree, -1, "message");
    signal::binary_node_add_attribute(tree, root, "id", message_id);
    signal::binary_node_add_attribute(tree, root, "type", "media");
    binary_node_add_jid_attribute(tree, root, "to", group);
    if info.addressing_mode == "lid" {
        signal::binary_node_add_attribute(tree, root, "addressing_mode", "lid");
    }
    signal::binary_node_add_attribute(
        tree, root, "phash", participant_list_hash(wire));
    let participants_node = signal::binary_node_add(tree, root, "participants");
    let added, pkmsg_count = group_encrypt_distribution(
        tree, participants_node, device, store, wire, encryption,
        distribution, "media");
    result.devices = added;
    result.pkmsg_count = pkmsg_count;
    if added == 0 {
        noise_set_error(session, "no participant device could be encrypted for");
        return result, false;
    }
    if pkmsg_count > 0 && device.account_identity.len == 0 {
        noise_set_error(session,
            "account identity missing for pkmsg distribution, re-pair needed");
        return result, false;
    }
    if pkmsg_count > 0 {
        let identity_node = signal::binary_node_add(tree, root, "device-identity");
        signal::binary_node_set_content(
            tree, identity_node, device.account_identity);
    }
    let enc_node = signal::binary_node_add(tree, root, "enc");
    signal::binary_node_add_attribute(tree, enc_node, "v", "2");
    signal::binary_node_add_attribute(tree, enc_node, "type", "skmsg");
    signal::binary_node_add_attribute(tree, enc_node, "mediatype", "image");
    signal::binary_node_set_content(tree, enc_node, skmsg);
    if store_path.len > 0 && !signal::save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return result, false;
    }
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send group image node");
        return result, false;
    }
    let ack_error, ack_time, ack_ok =
        wait_for_message_ack(transport, session, pending, message_id, 150000);
    if !ack_ok {
        noise_set_error(session, "group image ack timed out");
        return result, false;
    }
    result.ack_error = ack_error;
    result.ack_time = ack_time;
    return result, true;
}
