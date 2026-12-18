import base64;
import os;
import std;

namespace goose_wa;

// Group chats: joined-group list and group info over the w:g2 IQ
// namespace, and sending one text message with a sender key. The
// sender-key distribution message is encrypted per participant device
// over the normal Signal sessions (pkmsg/msg inside <participants>),
// and the message itself travels once as an skmsg enc node, mirroring
// whatsmeow's sendGroup.

root struct GroupInfo {
    jid:             JID,
    subject:         u8[..128] = "",
    addressing_mode: u8[..16]  = "",
    // Participant JIDs as the server lists them (phone number or LID,
    // depending on the group's addressing mode), with the alternate
    // identity (lid / phone_number attribute) alongside each one.
    participants: JID[>..] = [],
    alternates:   JID[>..] = [],
}

struct SendGroupResult {
    id:                u8[..128],
    ack_error:         i64,
    ack_time:          i64,
    participant_count: i64,
    devices:           i64,
    pkmsg_count:       i64,
    addressing_mode:   u8[..16],
    // Diagnostics: comma-separated wire device JIDs the distribution
    // was encrypted for, the phash sent, and the sender-key iteration
    // the skmsg used. No key material.
    wire_devices:      u8[..1024],
    phash:             u8[..32],
    sender_iteration:  i64,
}

// IQ node in the w:g2 namespace addressed to a group or to g.us.
fn group_iq_node(ids: RequestIds&, to: JID, tree: BinaryNodeTree&)
    -> i64, u8[>..] {
    let id = next_request_id(ids);
    let root = binary_node_add(tree, -1, "iq");
    if root < 0 { return -1, id; }
    binary_node_add_attribute(tree, root, "id", id);
    binary_node_add_attribute(tree, root, "xmlns", "w:g2");
    binary_node_add_attribute(tree, root, "type", "get");
    binary_node_add_jid_attribute(tree, root, "to", to);
    return root, id;
}

fn parse_group_participant(tree: BinaryNodeTree&, node: i64,
                           info: GroupInfo&) {
    let participant, participant_ok = jid_from_node(tree, node, "jid");
    if !participant_ok || participant.user.len == 0 { return; }
    var alternate = JID { .. };
    if participant.server == SERVER_HIDDEN {
        let phone, phone_ok = jid_from_node(tree, node, "phone_number");
        if phone_ok { alternate = to_non_ad(phone); }
    } else {
        let lid, lid_ok = jid_from_node(tree, node, "lid");
        if lid_ok { alternate = to_non_ad(lid); }
    }
    info.participants.push(to_non_ad(participant));
    info.alternates.push(alternate);
}

// Parse one <group> node (group info or joined-groups entry).
fn parse_group_node(tree: BinaryNodeTree&, node: i64, info: GroupInfo&)
    -> bool {
    if node_tag(tree, node) != "group" { return false; }
    let id, id_ok = node_attribute(tree, node, "id");
    if !id_ok || id.len == 0 || id.len > 64 { return false; }
    info.jid = new_group_jid(id);
    let subject, subject_ok = node_attribute(tree, node, "subject");
    if subject_ok && subject.len <= 128 { info.subject = subject; }
    let mode, mode_ok = node_attribute(tree, node, "addressing_mode");
    if mode_ok && mode.len <= 16 { info.addressing_mode = mode; }
    info.participants = [];
    info.alternates = [];
    for child in node_children(tree, node) {
        if node_tag(tree, child) == "participant" {
            parse_group_participant(tree, child, info);
        }
    }
    return true;
}

fn get_group_info(transport: Transport&, session: NoiseSession&,
                  pending: PendingNodes&, ids: RequestIds&, group: JID,
                  info: GroupInfo&) -> bool {
    var request = BinaryNodeTree {};
    let root, id = group_iq_node(ids, group, request);
    if root < 0 { return false; }
    let query_node = binary_node_add(request, root, "query");
    binary_node_add_attribute(request, query_node, "request", "interactive");
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return false;
    }
    if iq_is_error(response) { return false; }
    let group_node = node_child(response, 0, "group");
    if group_node < 0 { return false; }
    return parse_group_node(response, group_node, info);
}

struct JoinedGroup {
    jid:               JID,
    subject:           u8[..128],
    addressing_mode:   u8[..16],
    participant_count: i64,
}

// Groups this account participates in, with participants included.
fn get_joined_groups(transport: Transport&, session: NoiseSession&,
                     pending: PendingNodes&, ids: RequestIds&,
                     groups: JoinedGroup[>..]&) -> bool {
    var request = BinaryNodeTree {};
    let root, id = group_iq_node(ids, new_jid("", SERVER_GROUP), request);
    if root < 0 { return false; }
    let participating = binary_node_add(request, root, "participating");
    binary_node_add(request, participating, "participants");
    binary_node_add(request, participating, "description");
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return false;
    }
    if iq_is_error(response) { return false; }
    let groups_node = node_child(response, 0, "groups");
    if groups_node < 0 { return false; }
    for child in node_children(response, groups_node) {
        var info = GroupInfo { jid: JID { .. } };
        if parse_group_node(response, child, info) {
            groups.push(JoinedGroup {
                jid:               info.jid,
                subject:           info.subject,
                addressing_mode:   info.addressing_mode,
                participant_count: info.participants.len,
            });
        }
    }
    return true;
}

fn bytes_less(a: u8[:], b: u8[:]) -> bool {
    var i: i64 = 0;
    while i < a.len && i < b.len {
        if a[i] != b[i] { return a[i] < b[i]; }
        i += 1;
    }
    return a.len < b.len;
}

// whatsmeow's participantListHashV2: "2:" plus the first six bytes of
// the SHA-256 of the sorted AD strings, base64 without padding.
fn participant_list_hash(devices: JID[:]) -> u8[>..] {
    var order: i64[>..] = [];
    for i in devices.len { order.push(i); }
    for i in order.len {
        var j = i;
        while j > 0 &&
              bytes_less(ad_string(devices[order[j]]),
                         ad_string(devices[order[j - 1]])) {
                  let swap = order[j];
                  order[j] = order[j - 1];
                  order[j - 1] = swap;
                  j -= 1;
              }
    }
    var joined: u8[>..] = [];
    for index in order { joined.append(ad_string(devices[index])); }
    var out: u8[>..] = [];
    out.append("2:");
    let hash, hash_ok = sha256(joined);
    if hash_ok {
        var encoded: u8[>..] = [];
        base64::encode(encoded, hash[..6]);
        for byte in encoded {
            if byte != '=' { out.push(byte); }
        }
    }
    return out;
}

fn is_own_device(device: DeviceIdentity, jid: JID) -> bool {
    if jid.device != device.device_id { return false; }
    if jid.user == device.jid_user && jid.server == SERVER_USER {
        return true;
    }
    return device.lid_user.len > 0 && jid.user == device.lid_user &&
           jid.server == SERVER_HIDDEN;
}

// Our sender identity for group messages: the LID device, like
// whatsmeow, falling back to the phone-number device when no LID is
// known yet.
fn own_group_sender(device: DeviceIdentity) -> JID {
    if device.lid_user.len > 0 {
        return with_device(new_jid(device.lid_user, SERVER_HIDDEN),
                           device.device_id);
    }
    return with_device(new_user_jid(device.jid_user), device.device_id);
}

// Device list for every participant, hosted devices dropped, exact
// duplicates removed. Wire identities are the listed device JIDs;
// encryption identities prefer the participant's LID when known.
fn group_participant_devices(transport: Transport&,
                             session: NoiseSession&,
                             pending: PendingNodes&, ids: RequestIds&,
                             device:  DeviceIdentity,
                             store:   SignalStore&, info: GroupInfo&,
                             wire: JID[>..]&, encryption: JID[>..]&)
    -> bool {
    // The server occasionally drops a device-list query; retry once.
    var users, users_ok = usync_users(
        transport, session, pending, ids, info.participants, false, store);
    if !users_ok {
        sleep_ms(5000);
        users, users_ok = usync_users(
            transport, session, pending, ids, info.participants, false,
            store);
    }
    if !users_ok { return false; }
    for p in info.participants.len {
        let participant = info.participants[p];
        let user_index = usync_find_user(users, participant);
        if user_index < 0 { continue; }
        for d in users[user_index].device_count {
            let device_jid = users[user_index].devices[d];
            if device_jid.server == SERVER_HOSTED ||
               device_jid.server == SERVER_HOSTED_LID {
                continue;
            }
            // The local device is not a recipient: whatsmeow's
            // GetUserDevices excludes it, so it is not in the
            // participant list or the phash either.
            if is_own_device(device, device_jid) { continue; }
            if device_list_contains(wire, device_jid) { continue; }
            var encryption_jid = device_jid;
            let alternate = info.alternates[p];
            if device_jid.server == SERVER_USER &&
               alternate.server == SERVER_HIDDEN &&
               alternate.user.len > 0 {
                encryption_jid = with_device(alternate, device_jid.device);
            }
            wire.push(device_jid);
            encryption.push(encryption_jid);
        }
    }
    return true;
}

// Fetch bundles for encryption identities without a session.
fn group_fetch_missing_bundles(transport: Transport&,
                               session: NoiseSession&,
                               pending: PendingNodes&, ids: RequestIds&,
                               device:  DeviceIdentity,
                               store: SignalStore&, encryption: JID[:])
    -> bool {
    var need_bundles: JID[>..] = [];
    for encryption_jid in encryption {
        if signal_has_session(store, encryption_jid) { continue; }
        if device_list_contains(need_bundles, encryption_jid) { continue; }
        need_bundles.push(encryption_jid);
    }
    if need_bundles.len == 0 { return true; }
    let bundles, bundles_ok = fetch_prekey_bundles(
        transport, session, pending, ids, need_bundles);
    if !bundles_ok { return false; }
    for bundle_result in bundles {
        if bundle_result.ok {
            signal_process_bundle(
                store, device, bundle_result.jid, bundle_result.bundle);
        }
    }
    return true;
}

// Encrypt the distribution message for every device except our own
// and append the participant nodes. Returns devices encrypted and how
// many were pkmsg.
fn group_encrypt_distribution(tree: BinaryNodeTree&,
                              participants_node: i64,
                              device:            DeviceIdentity,
                              store:             SignalStore&, wire: JID[:],
                              encryption: JID[:], plaintext: u8[:])
    -> i64, i64 {
    var added:       i64 = 0;
    var pkmsg_count: i64 = 0;
    let padded, pad_ok = wa_pad_message(plaintext);
    if !pad_ok { return 0, 0; }
    for i in wire.len {
        if is_own_device(device, wire[i]) { continue; }
        let index = signal_session_for_jid(store, encryption[i]);
        if !store.sessions[index].established { continue; }
        let content, is_prekey, encrypt_ok =
            signal_encrypt(store.sessions[index], device, padded);
        if !encrypt_ok { continue; }
        let to_node = binary_node_add(tree, participants_node, "to");
        binary_node_add_jid_attribute(tree, to_node, "jid", wire[i]);
        let enc_node = binary_node_add(tree, to_node, "enc");
        binary_node_add_attribute(tree, enc_node, "v", "2");
        binary_node_add_attribute(
            tree, enc_node, "type", if is_prekey { "pkmsg" } else { "msg" });
        binary_node_set_content(tree, enc_node, content);
        added += 1;
        if is_prekey { pkmsg_count += 1; }
    }
    return added, pkmsg_count;
}

// Send exactly one text message to a group the account is a member
// of. The store is saved before the stanza goes out so sender-key
// and session counters survive a crash.
fn send_group_text_message(transport: Transport&, session: NoiseSession&,
                           pending: PendingNodes&, ids: RequestIds&,
                           device:  DeviceIdentity, store: SignalStore&,
                           store_path: u8[:], group: JID, text: u8[:])
    -> SendGroupResult, bool {
    return send_group_text_message_impl(
        transport, session, pending, ids, device, store, store_path,
        group, text, false);
}

// Like send_group_text_message, but recreates every participant
// Signal session from a fresh prekey bundle and rotates our sender
// key first. Use when recipients ack at the server but never show
// the message: their sessions or sender-key state are stale, which
// is also what a retry receipt with count >= 2 asks for.
fn send_group_text_message_fresh(transport: Transport&,
                                 session: NoiseSession&,
                                 pending: PendingNodes&, ids: RequestIds&,
                                 device:  DeviceIdentity,
                                 store: SignalStore&, store_path: u8[:],
                                 group: JID, text: u8[:])
    -> SendGroupResult, bool {
    return send_group_text_message_impl(
        transport, session, pending, ids, device, store, store_path,
        group, text, true);
}

fn send_group_text_message_impl(transport: Transport&,
                                session: NoiseSession&,
                                pending: PendingNodes&, ids: RequestIds&,
                                device:  DeviceIdentity,
                                store: SignalStore&, store_path: u8[:],
                                group: JID, text: u8[:], fresh: bool)
    -> SendGroupResult, bool {
    var result = SendGroupResult {
        id:      "", ack_error: 0, ack_time: 0, participant_count: 0,
        devices: 0, pkmsg_count: 0, addressing_mode: "",
        wire_devices: "", phash: "", sender_iteration: -1,
    };
    if device.jid_user.len == 0 || group.server != SERVER_GROUP ||
       group.user.len == 0 {
        noise_set_error(session, "not logged in or not a group jid");
        return result, false;
    }
    var info = GroupInfo { jid: JID { .. } };
    if !get_group_info(transport, session, pending, ids, group, info) {
        noise_set_error(session, "group info query failed");
        return result, false;
    }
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
    if fresh {
        // Recreate every session from a fresh bundle, deduplicated.
        var targets: JID[>..] = [];
        for encryption_jid in encryption {
            if !device_list_contains(targets, encryption_jid) {
                targets.push(encryption_jid);
            }
        }
        let bundles, bundles_ok = fetch_prekey_bundles(
            transport, session, pending, ids, targets);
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
    } else if !group_fetch_missing_bundles(
        transport, session, pending, ids, device, store, encryption) {
        noise_set_error(session, "prekey bundle fetch failed");
        return result, false;
    }
    let group_id = jid_string(group);
    let own = own_group_sender(device);
    if fresh {
        let existing = sender_key_record_index(store, group_id, own);
        if existing >= 0 {
            store.sender_keys[existing].state_count = 0;
        }
    }
    let record_index = sender_key_ensure_own(store, group_id, own);
    if record_index < 0 {
        noise_set_error(session, "sender key creation failed");
        return result, false;
    }
    // Distribution first (it carries the chain state at the iteration
    // the skmsg below will use), then encrypt the message itself.
    let distribution = wa_sender_key_distribution_bytes(
        group_id,
        sender_key_distribution_bytes(
            store.sender_keys[record_index].states[0]));
    result.sender_iteration =
        store.sender_keys[record_index].states[0].iteration as i64;
    let padded, pad_ok = wa_pad_message(wa_text_message_bytes(text));
    if !pad_ok { return result, false; }
    let skmsg, skmsg_ok = sender_key_encrypt(store, group_id, own, padded);
    if !skmsg_ok {
        noise_set_error(session, "sender key encrypt failed");
        return result, false;
    }
    let message_id, id_ok = generate_message_id(device.jid_user);
    if !id_ok { return result, false; }
    result.id = message_id;
    var tree = BinaryNodeTree {};
    let root = binary_node_add(tree, -1, "message");
    binary_node_add_attribute(tree, root, "id", message_id);
    binary_node_add_attribute(tree, root, "type", "text");
    binary_node_add_jid_attribute(tree, root, "to", group);
    if info.addressing_mode == "lid" {
        binary_node_add_attribute(tree, root, "addressing_mode", "lid");
    }
    result.phash = participant_list_hash(wire);
    for wire_jid in wire {
        if result.wire_devices.len > 0 {
            result.wire_devices.append(",");
        }
        result.wire_devices.append(ad_string(wire_jid));
    }
    binary_node_add_attribute(tree, root, "phash", result.phash);
    let participants_node = binary_node_add(tree, root, "participants");
    let added, pkmsg_count = group_encrypt_distribution(
        tree, participants_node, device, store, wire, encryption,
        distribution);
    result.devices = added;
    result.pkmsg_count = pkmsg_count;
    if added == 0 {
        noise_set_error(session, "no participant device could be encrypted for");
        return result, false;
    }
    if pkmsg_count > 0 && device.account_identity.len == 0 {
        // A pkmsg distribution without the device-identity node is
        // dropped by recipient devices: the server still acks, but
        // the message never appears and no retry receipt comes
        // back. Identity files paired before account identity was
        // stored hit this; re-pairing captures it from pair-success.
        noise_set_error(session,
            "account identity missing for pkmsg distribution, re-pair needed");
        return result, false;
    }
    if pkmsg_count > 0 {
        let identity_node = binary_node_add(tree, root, "device-identity");
        binary_node_set_content(
            tree, identity_node, device.account_identity);
    }
    let enc_node = binary_node_add(tree, root, "enc");
    binary_node_add_attribute(tree, enc_node, "v", "2");
    binary_node_add_attribute(tree, enc_node, "type", "skmsg");
    binary_node_set_content(tree, enc_node, skmsg);
    if store_path.len > 0 && !save_signal_store(store_path, store) {
        noise_set_error(session, "failed to save signal store");
        return result, false;
    }
    if !send_node(transport, session, tree) {
        noise_set_error(session, "failed to send group message node");
        return result, false;
    }
    let ack_error, ack_time, ack_ok =
        wait_for_message_ack(transport, session, pending, message_id, 150000);
    if !ack_ok {
        noise_set_error(session, "group message ack timed out");
        return result, false;
    }
    result.ack_error = ack_error;
    result.ack_time = ack_time;
    return result, true;
}
