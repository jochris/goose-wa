import goose_wa from "../";
import os;
import std;

// Log in with the stored identity, optionally list joined groups or
// send one text message to a group, then listen for incoming
// messages. Direct messages and group messages are decrypted and
// receipted, sender-key distributions are stored, privacy tokens are
// stored, and pings are answered while waiting.
//
// Usage: goose run examples/group.goose -- [identity-file]
//        [wait-seconds] [--list] [--send <group-jid>]
// With neither flag it only listens. --send sends exactly one test
// message to the given group, which the account must be a member of.

fn describe_safe(tree: goose_wa::BinaryNodeTree&) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(goose_wa::node_tag(tree, 0));
    let keys: const u8[:][4] = ["id", "type", "t", "error"];
    for key in keys {
        let value, value_ok = goose_wa::node_attribute(tree, 0, key);
        if value_ok {
            out.append(" ");
            out.append(key);
            out.append("=");
            out.append(value);
        }
    }
    let children = goose_wa::node_children(tree, 0);
    if children.len > 0 {
        out.append(" {");
        for child in children {
            out.append(" ");
            out.append(goose_wa::node_tag(tree, child));
        }
        out.append(" }");
    }
    return out;
}

// Last group message sent by this program, for retry receipts.
// Persisted next to the identity file so a retry receipt that
// arrives after a restart can still be answered.
var last_group_jid: u8[..128] = "";
var last_group_msg_id: u8[..128] = "";
var last_group_text: u8[..512] = "";

fn last_group_path(identity_path: u8[:]) -> u8[>..] {
    var path: u8[>..] = [];
    path.append(identity_path);
    path.append(".last-group.txt");
    return path;
}

fn save_last_group(identity_path: u8[:]) {
    var data: u8[>..] = [];
    data.append(last_group_jid);
    data.push('\n');
    data.append(last_group_msg_id);
    data.push('\n');
    data.append(last_group_text);
    data.push('\n');
    write_file_atomic(last_group_path(identity_path), data);
}

fn load_last_group(identity_path: u8[:]) {
    var data: u8[>..] = [];
    if !read_file(last_group_path(identity_path), data) { return; }
    var line: u8[>..] = [];
    var count: i64 = 0;
    for byte in data {
        if byte == '\n' {
            if count == 0 { last_group_jid = line; }
            if count == 1 { last_group_msg_id = line; }
            if count == 2 { last_group_text = line; }
            line = [];
            count += 1;
        } else {
            line.push(byte);
        }
    }
    if last_group_msg_id.len > 0 {
        print("last group message loaded for retry: ",
              last_group_msg_id);
    }
}

fn handle_node(transport: goose_wa::Transport&,
               session: goose_wa::NoiseSession&,
               pending: goose_wa::PendingNodes&,
               ids: goose_wa::RequestIds&,
               device:  goose_wa::DeviceIdentity,
               store:   goose_wa::SignalStore&, store_path: u8[:],
               tree: goose_wa::BinaryNodeTree&) {
    let tag = goose_wa::node_tag(tree, 0);
    if tag == "message" {
        let incoming, _ = goose_wa::handle_incoming_message(
            transport, session, device, store, store_path, tree);
        print("message id=", incoming.id,
              " chat=", goose_wa::jid_string(incoming.chat),
              " sender_server=", incoming.sender.server,
              " sender_device=", incoming.sender.device,
              " from_me=", incoming.is_from_me,
              " group=", incoming.is_group,
              " enc=", incoming.enc_type,
              " decrypted=", incoming.decrypted,
              " push_name=", incoming.push_name);
        if incoming.decrypted && incoming.text.len > 0 {
            print("message text: ", incoming.text);
        }
        if !incoming.decrypted {
            var children: u8[>..] = [];
            for child in goose_wa::node_children(tree, 0) {
                children.append(" ");
                children.append(goose_wa::node_tag(tree, child));
                let enc_type, type_ok =
                    goose_wa::node_attribute(tree, child, "type");
                if type_ok {
                    children.append(":");
                    children.append(enc_type);
                }
            }
            print("  undecrypted children:", children);
        }
        return;
    }
    if tag == "receipt" {
        let id, _ = goose_wa::node_attribute(tree, 0, "id");
        let type_value, type_ok = goose_wa::node_attribute(tree, 0, "type");
        let time_value, _ = goose_wa::node_attribute(tree, 0, "t");
        let from_user, from_server, from_device, from_ok =
            goose_wa::node_jid_attribute(tree, 0, "from");
        let part_user, part_server, part_device, part_ok =
            goose_wa::node_jid_attribute(tree, 0, "participant");
        print("receipt id=", id, " type=",
              if type_ok { type_value } else { "delivery" },
              " t=", time_value,
              " from=", if from_ok { from_user } else { "" },
              "@", if from_ok { from_server } else { "" },
              ":", from_device,
              " participant=", if part_ok { part_user } else { "" },
              "@", if part_ok { part_server } else { "" },
              ":", part_device);
        if type_ok && type_value == "retry" &&
           last_group_msg_id.len > 0 && id == last_group_msg_id {
            let group, group_ok = goose_wa::parse_jid(last_group_jid);
            if group_ok && goose_wa::handle_group_retry_receipt(
                transport, session, pending, ids, device, store,
                store_path, tree, group, last_group_msg_id,
                last_group_text) {
                print("retry resend sent for id=", id);
                goose_wa::save_signal_store(store_path, store);
            } else {
                print("retry resend failed: ", session.error);
            }
        }
        goose_wa::send_stanza_ack(transport, session, tree, 0);
        return;
    }
    if tag == "notification" {
        let stored = goose_wa::handle_privacy_token_notification(store, tree);
        if stored > 0 {
            print("privacy tokens stored: ", stored);
            goose_wa::save_signal_store(store_path, store);
        } else {
            print("recv: ", describe_safe(tree));
        }
        goose_wa::send_stanza_ack(transport, session, tree, 0);
        return;
    }
    if tag == "iq" && goose_wa::is_ping(tree) {
        goose_wa::answer_ping(transport, session, tree);
        print("ping answered");
        return;
    }
    if tag == "iq" &&
       goose_wa::node_child(tree, 0, "pair-device") >= 0 {
        goose_wa::ack_pair_device(transport, session, tree);
        print("pair-device acked");
        return;
    }
    print("recv: ", describe_safe(tree));
    if tag == "ack" || tag == "presence" || tag == "chatstate" ||
       tag == "ib" {
        return;
    }
    goose_wa::send_stanza_ack(transport, session, tree, 0);
}

fn listen(transport: goose_wa::Transport&,
          session: goose_wa::NoiseSession&,
          pending: goose_wa::PendingNodes&,
          ids: goose_wa::RequestIds&,
          device:  goose_wa::DeviceIdentity,
          store:   goose_wa::SignalStore&, store_path: u8[:],
          wait_seconds: i64) {
    print("listening ", wait_seconds, "s for incoming messages");
    let deadline = time_ns() / 1000000 + wait_seconds * 1000;
    loop {
        let remaining = deadline - time_ns() / 1000000;
        if remaining <= 0 {
            print("listen finished");
            return;
        }
        var tree = goose_wa::BinaryNodeTree {};
        let status = goose_wa::next_node(
            transport, session, pending, tree, remaining);
        if status == 0 {
            print("listen finished");
            return;
        }
        if status < 0 {
            print("receive failed: ", session.error);
            return;
        }
        handle_node(transport, session, pending, ids, device, store,
                    store_path, tree);
    }
}

// Drain nodes queued while waiting for IQ results, decrypting any
// messages among them.
fn drain_pending(transport: goose_wa::Transport&,
                 session: goose_wa::NoiseSession&,
                 pending: goose_wa::PendingNodes&,
                 ids: goose_wa::RequestIds&,
                 device:  goose_wa::DeviceIdentity,
                 store: goose_wa::SignalStore&, store_path: u8[:]) {
    loop {
        var tree = goose_wa::BinaryNodeTree {};
        if !goose_wa::pending_pop(pending, tree) { return; }
        handle_node(transport, session, pending, ids, device, store,
                    store_path, tree);
    }
}

// Handle stanzas until the server signals the offline queue is
// drained (ib/offline) or the deadline passes. Sending before that
// competes with a flood of offline stanzas and can starve IQ
// responses and message acks.
fn drain_offline(transport: goose_wa::Transport&,
                 session: goose_wa::NoiseSession&,
                 pending: goose_wa::PendingNodes&,
                 ids: goose_wa::RequestIds&,
                 device:  goose_wa::DeviceIdentity,
                 store:   goose_wa::SignalStore&, store_path: u8[:],
                 max_seconds: i64) {
    let deadline = time_ns() / 1000000 + max_seconds * 1000;
    loop {
        let remaining = deadline - time_ns() / 1000000;
        if remaining <= 0 { return; }
        var tree = goose_wa::BinaryNodeTree {};
        let status = goose_wa::next_node(
            transport, session, pending, tree, remaining);
        if status != 1 { return; }
        let is_offline_done = goose_wa::node_tag(tree, 0) == "ib" &&
            goose_wa::node_child(tree, 0, "offline") >= 0;
        handle_node(transport, session, pending, ids, device, store,
                    store_path, tree);
        if is_offline_done {
            print("offline queue drained");
            return;
        }
    }
}

fn list_groups(transport: goose_wa::Transport&,
               session: goose_wa::NoiseSession&,
               pending: goose_wa::PendingNodes&,
               ids: goose_wa::RequestIds&) {
    var groups: goose_wa::JoinedGroup[>..] = [];
    if !goose_wa::get_joined_groups(transport, session, pending, ids,
                                    groups) {
        print("joined groups query failed: ", session.error);
        return;
    }
    print("joined groups: ", groups.len);
    for group in groups {
        print("group ", goose_wa::jid_string(group.jid),
              " participants=", group.participant_count,
              " addressing=", group.addressing_mode,
              " subject=", group.subject);
    }
}

fn send_group(transport: goose_wa::Transport&,
              session: goose_wa::NoiseSession&,
              pending: goose_wa::PendingNodes&,
              ids:     goose_wa::RequestIds&,
              device:  goose_wa::DeviceIdentity,
              store:   goose_wa::SignalStore&, store_path: u8[:],
              group_jid_text: u8[:], fresh: bool) -> bool {
    let group, group_ok = goose_wa::parse_jid(group_jid_text);
    if !group_ok || group.server != "g.us" {
        print("not a group jid: ", group_jid_text);
        return false;
    }
    let text = "Halo, ini pesan uji grup pertama dari goose-wa (library WhatsApp bahasa Goose). Balas di grup ini ya buat ngetes terima pesan grup.";
    var result = goose_wa::SendGroupResult {
        id: "", ack_error: 0, ack_time: 0, participant_count: 0,
        devices: 0, pkmsg_count: 0, addressing_mode: "",
        wire_devices: "", phash: "", sender_iteration: -1,
    };
    var send_ok = false;
    if fresh {
        result, send_ok = goose_wa::send_group_text_message_fresh(
            transport, session, pending, ids, device, store, store_path,
            group, text);
    } else {
        result, send_ok = goose_wa::send_group_text_message(
            transport, session, pending, ids, device, store, store_path,
            group, text);
    }
    if !send_ok {
        print("group send failed: ", session.error);
        goose_wa::save_signal_store(store_path, store);
        return false;
    }
    goose_wa::save_signal_store(store_path, store);
    last_group_jid = group_jid_text;
    last_group_msg_id = result.id;
    last_group_text = text;
    save_last_group(store_path);
    print("group message sent id=", result.id,
          " ack_error=", result.ack_error,
          " ack_t=", result.ack_time,
          " participants=", result.participant_count,
          " devices=", result.devices,
          " pkmsg=", result.pkmsg_count,
          " addressing=", result.addressing_mode,
          " phash=", result.phash,
          " sender_iteration=", result.sender_iteration);
    print("group wire devices: ", result.wire_devices);
    return result.ack_error == 0;
}

fn print_group_info(transport: goose_wa::Transport&,
                    session: goose_wa::NoiseSession&,
                    pending: goose_wa::PendingNodes&,
                    ids: goose_wa::RequestIds&, group_jid_text: u8[:]) {
    let group, group_ok = goose_wa::parse_jid(group_jid_text);
    if !group_ok || group.server != "g.us" {
        print("not a group jid: ", group_jid_text);
        return;
    }
    var info = goose_wa::GroupInfo { jid: goose_wa::JID { .. } };
    if !goose_wa::get_group_info(transport, session, pending, ids,
                                 group, info) {
        print("group info query failed: ", session.error);
        return;
    }
    print("group info subject=", info.subject,
          " addressing=", info.addressing_mode,
          " participants=", info.participants.len);
    for p in info.participants.len {
        print("participant ", goose_wa::jid_string(info.participants[p]),
              " alternate=", goose_wa::jid_string(info.alternates[p]));
    }
}

fn main() {
    var identity_path: u8[>..] = [];
    identity_path.append("goose-wa-device.bin");
    var wait_seconds: i64 = 180;
    var list = false;
    var send_to:    u8[>..] = [];
    var info_to:    u8[>..] = [];
    var fresh = false;
    var positional: i64     = 0;
    var i:          i64     = 1;
    while i < arg_count() {
        var argument: u8[>..] = [];
        arg(i, argument);
        i += 1;
        if argument == "--list" {
            list = true;
            continue;
        }
        if argument == "--send" && i < arg_count() {
            arg(i, send_to);
            i += 1;
            continue;
        }
        if argument == "--fresh" {
            fresh = true;
            continue;
        }
        if argument == "--info" && i < arg_count() {
            arg(i, info_to);
            i += 1;
            continue;
        }
        positional += 1;
        if positional == 1 {
            identity_path = copy(argument);
        } else if positional == 2 {
            let parsed, parsed_ok = parse_int(argument);
            if parsed_ok && parsed > 0 { wait_seconds = parsed; }
        }
    }
    var device, device_ok =
        goose_wa::load_device_identity(identity_path);
    if !device_ok || device.jid_user.len == 0 {
        print("no paired identity in ", identity_path);
        exit(1);
    }
    var store_path: u8[>..] = [];
    store_path.append(identity_path);
    store_path.append(".signal.bin");
    var store = goose_wa::SignalStore {};
    if !goose_wa::load_or_create_signal_store(store_path, store) {
        print("signal store is corrupt: ", store_path);
        exit(1);
    }
    load_last_group(store_path);
    print("identity ready, device ", device.device_id,
          ", sessions ", store.sessions.len,
          ", prekeys ", store.prekeys.len,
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
        print("noise handshake ok, waiting for login success");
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
            let tag = goose_wa::node_tag(tree, 0);
            if tag == "success" {
                logged_in = true;
                let lid_user, lid_server, lid_device, lid_ok =
                    goose_wa::node_jid_attribute(tree, 0, "lid");
                if lid_ok && lid_user.len > 0 && lid_user.len <= 32 {
                    device.lid_user = lid_user;
                    goose_wa::save_device_identity(identity_path, device);
                }
                print("login success, lid ",
                      if device.lid_user.len > 0 { "known" }
                      else { "unknown" });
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
            if reconnect {
                print("reconnecting...");
                continue;
            }
            exit(1);
        }
        let server_count, count_ok = goose_wa::get_server_prekey_count(
            transport, session, pending, ids);
        if count_ok {
            print("server prekey count: ", server_count);
            if server_count < goose_wa::MIN_PREKEY_COUNT {
                if goose_wa::upload_prekeys(
                    transport, session, pending, ids, device, store,
                    store_path, goose_wa::WANTED_PREKEY_COUNT) {
                    goose_wa::save_signal_store(store_path, store);
                    print("prekeys uploaded");
                } else {
                    print("prekey upload failed: ", session.error);
                }
            }
        } else {
            print("prekey count query failed: ", session.error);
        }
        let active_id = goose_wa::next_request_id(ids);
        if goose_wa::send_active(transport, session, active_id) {
            var active_response = goose_wa::BinaryNodeTree {};
            if goose_wa::wait_for_iq(transport, session, pending,
                                     active_id, active_response, 75000) {
                print("active iq ok");
            } else {
                print("active iq response not seen: ", session.error);
            }
        }
        goose_wa::send_presence_available(transport, session, "goose-wa");
        drain_offline(transport, session, pending, ids, device, store,
                      store_path, 45);
        drain_pending(transport, session, pending, ids, device, store,
                      store_path);
        if list {
            list_groups(transport, session, pending, ids);
            drain_pending(transport, session, pending, ids, device, store,
                          store_path);
        }
        if info_to.len > 0 {
            print_group_info(transport, session, pending, ids, info_to);
            drain_pending(transport, session, pending, ids, device, store,
                          store_path);
        }
        if send_to.len > 0 {
            if !send_group(transport, session, pending, ids, device,
                           store, store_path, send_to, fresh) {
                drain_pending(transport, session, pending, ids, device,
                              store, store_path);
                goose_wa::noise_close(transport);
                exit(1);
            }
            drain_pending(transport, session, pending, ids, device, store,
                          store_path);
        }
        listen(transport, session, pending, ids, device, store, store_path,
               wait_seconds);
        goose_wa::save_signal_store(store_path, store);
        goose_wa::noise_close(transport);
        return;
    }
    print("reconnect attempts exhausted");
    exit(1);
}
