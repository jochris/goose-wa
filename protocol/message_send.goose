import os;
import std;

namespace goose_wa;

// Sending a one-to-one text message: resolve the recipient LID, list
// recipient and own devices, fetch prekey bundles for devices without
// a session, encrypt per device, and wait for the server ack. This
// mirrors whatsmeow's SendMessage/sendDM for the text case.

struct SendTextResult {
    id:           u8[..128],
    ack_error:    i64,
    ack_time:     i64,
    participants: i64,
    pkmsg_count:  i64,
    chat_is_lid:  bool,
}

fn wait_for_message_ack(transport: Transport&, session: NoiseSession&,
                        pending: PendingNodes&, id: u8[:],
                        timeout_ms: i64) -> i64, i64, bool {
    var deadline_ms: i64 = -1;
    if timeout_ms >= 0 { deadline_ms = time_ns() / 1000000 + timeout_ms; }
    loop {
        var frame: u8[>..] = [];
        var received = BinaryNodeTree {};
        let status = receive_node_timeout(
            transport, session, received, frame,
            remaining_timeout(deadline_ms));
        if status != 1 { return 0, 0, false; }
        let tag = node_tag(received, 0);
        if tag == "ack" {
            let ack_id, id_ok = node_attribute(received, 0, "id");
            if id_ok && ack_id == id {
                var error_code: i64 = 0;
                let error_value, error_ok =
                    node_attribute(received, 0, "error");
                if error_ok {
                    let parsed, parsed_ok = parse_int(error_value);
                    if parsed_ok { error_code = parsed; }
                }
                var ack_time: i64 = 0;
                let time_value, time_ok = node_attribute(received, 0, "t");
                if time_ok {
                    let parsed, parsed_ok = parse_int(time_value);
                    if parsed_ok { ack_time = parsed; }
                }
                return error_code, ack_time, true;
            }
        }
        if tag == "iq" && is_ping(received) {
            answer_ping(transport, session, received);
            continue;
        }
        ack_queued_stanza(transport, session, received);
        pending_push(pending, frame);
    }
}

// Tell the server we trust this chat, so the other side gets a privacy
// token for us. Best effort, like whatsmeow's post-send issuance.
fn issue_privacy_token(transport: Transport&, session: NoiseSession&,
                       pending: PendingNodes&, ids: RequestIds&,
                       chat: JID) -> bool {
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "privacy", "set", request);
    if root < 0 { return false; }
    let tokens_node = binary_node_add(request, root, "tokens");
    let token_node = binary_node_add(request, tokens_node, "token");
    binary_node_add_jid_attribute(request, token_node, "jid", to_non_ad(chat));
    var timestamp: u8[>..] = [];
    format(timestamp, time_ns() / 1000000000);
    binary_node_add_attribute(request, token_node, "t", timestamp);
    binary_node_add_attribute(request, token_node, "type", "trusted_contact");
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 75000) {
        return false;
    }
    return !iq_is_error(response);
}

fn device_list_contains(devices: JID[:], wanted: JID) -> bool {
    for device_jid in devices {
        if device_jid.user == wanted.user &&
           device_jid.server == wanted.server &&
           device_jid.device == wanted.device {
            return true;
        }
    }
    return false;
}

// Encrypt for every device that has (or just got) a session and append
// participant nodes. Returns participants added and pkmsg count, or
// -1 when the recipient primary device could not be encrypted for.
fn encrypt_for_devices(tree: BinaryNodeTree&, participants_node: i64,
                       device: DeviceIdentity, store: SignalStore&,
                       devices: JID[:], plaintext: u8[:],
                       require_primary: bool) -> i64, i64, bool {
    var added: i64 = 0;
    var pkmsg_count: i64 = 0;
    var primary_ok = !require_primary;
    let padded, pad_ok = wa_pad_message(plaintext);
    if !pad_ok { return 0, 0, false; }
    for device_jid in devices {
        let index = signal_session_for_jid(store, device_jid);
        if !store.sessions[index].established { continue; }
        let content, is_prekey, encrypt_ok =
            signal_encrypt(store.sessions[index], device, padded);
        if !encrypt_ok { continue; }
        let to_node = binary_node_add(tree, participants_node, "to");
        binary_node_add_jid_attribute(tree, to_node, "jid", device_jid);
        let enc_node = binary_node_add(tree, to_node, "enc");
        binary_node_add_attribute(tree, enc_node, "v", "2");
        binary_node_add_attribute(
            tree, enc_node, "type", if is_prekey { "pkmsg" } else { "msg" });
        binary_node_set_content(tree, enc_node, content);
        added += 1;
        if is_prekey { pkmsg_count += 1; }
        if device_jid.device == 0 { primary_ok = true; }
    }
    return added, pkmsg_count, primary_ok && added > 0;
}

// Send one text message to a phone number. store_path, when non-empty,
// is where the Signal store is saved before the stanza goes out, so
// session counters survive a crash. Exactly one message stanza is sent.
fn send_text_message(transport: Transport&, session: NoiseSession&,
                     pending: PendingNodes&, ids: RequestIds&,
                     device: DeviceIdentity, store: SignalStore&,
                     store_path: u8[:], recipient_phone: u8[:],
                     text: u8[:]) -> SendTextResult, bool {
    var result = SendTextResult {
        id: "", ack_error: 0, ack_time: 0, participants: 0,
        pkmsg_count: 0, chat_is_lid: false,
    };
    if device.jid_user.len == 0 || recipient_phone.len == 0 {
        noise_set_error(session, "not logged in or empty recipient");
        return result, false;
    }
    let recipient_pn = new_user_jid(recipient_phone);
    // Resolve the recipient LID first, like whatsmeow's send path.
    var chat = recipient_pn;
    let info_users, info_ok = usync_users(
        transport, session, pending, ids, [recipient_pn], true, store);
    if info_ok {
        let info_index = usync_find_user(info_users, recipient_pn);
        if info_index >= 0 && info_users[info_index].has_lid {
            chat = to_non_ad(info_users[info_index].lid);
            result.chat_is_lid = chat.server == SERVER_HIDDEN;
        }
    }
    var own_chat = new_user_jid(device.jid_user);
    if device.lid_user.len > 0 && result.chat_is_lid {
        own_chat = new_jid(device.lid_user, SERVER_HIDDEN);
    }
    // Device lists for the recipient and for our own account.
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
    // Fetch bundles only for devices without an established session.
    var need_bundles: JID[>..] = [];
    for device_jid in recipient_devices {
        if !signal_has_session(store, device_jid) {
            need_bundles.push(device_jid);
        }
    }
    for device_jid in own_devices {
        if !signal_has_session(store, device_jid) {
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
                signal_process_bundle(
                    store, device, bundle_result.jid, bundle_result.bundle);
            }
        }
    }
    let message_id, id_ok = generate_message_id(device.jid_user);
    if !id_ok { return result, false; }
    result.id = message_id;
    var tree = BinaryNodeTree {};
    let root = binary_node_add(tree, -1, "message");
    binary_node_add_attribute(tree, root, "id", message_id);
    binary_node_add_attribute(tree, root, "type", "text");
    binary_node_add_jid_attribute(tree, root, "to", chat);
    if result.chat_is_lid {
        binary_node_add_jid_attribute(
            tree, root, "peer_recipient_pn", recipient_pn);
    }
    let participants_node = binary_node_add(tree, root, "participants");
    let recipient_added, recipient_pkmsg, recipient_ok =
        encrypt_for_devices(
            tree, participants_node, device, store, recipient_devices,
            wa_text_message_bytes(text), true);
    if !recipient_ok {
        noise_set_error(session, "no session for recipient primary device");
        return result, false;
    }
    result.participants += recipient_added;
    result.pkmsg_count += recipient_pkmsg;
    if own_devices.len > 0 {
        let own_added, own_pkmsg, _ = encrypt_for_devices(
            tree, participants_node, device, store, own_devices,
            wa_device_sent_text_bytes(jid_string(chat), text), false);
        result.participants += own_added;
        result.pkmsg_count += own_pkmsg;
    }
    if result.pkmsg_count > 0 && device.account_identity.len > 0 {
        let identity_node = binary_node_add(tree, root, "device-identity");
        binary_node_set_content(
            tree, identity_node, device.account_identity);
    }
    let token, token_ok = signal_privacy_token(store, chat);
    if token_ok && token.len > 0 {
        let token_node = binary_node_add(tree, root, "tctoken");
        binary_node_set_content(tree, token_node, token);
    }
    if store_path.len > 0 && !save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return result, false;
    }
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send message node");
        return result, false;
    }
    let ack_error, ack_time, ack_ok =
        wait_for_message_ack(transport, session, pending, message_id, 75000);
    if !ack_ok {
        noise_set_error(session, "message ack timed out");
        return result, false;
    }
    result.ack_error = ack_error;
    result.ack_time = ack_time;
    if ack_error == 0 {
        issue_privacy_token(transport, session, pending, ids, chat);
    }
    return result, true;
}
