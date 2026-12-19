import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";
import os;
import std;

fn handle_node(transport: goose_wa::Transport&,
               session: goose_wa::NoiseSession&,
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
              " decrypted=", incoming.decrypted,
              " has_quote=", incoming.has_quote,
              " has_reaction=", incoming.has_reaction,
              " has_sticker=", incoming.has_sticker);
        if incoming.has_quote {
            print("quoted id=", incoming.quoted.stanza_id,
                  " quoted text=", incoming.quoted.text);
        }
        if incoming.has_reaction {
            print("reaction target=", incoming.reaction.target_id,
                  " reaction=", incoming.reaction.text);
        }
        if incoming.decrypted && incoming.text.len > 0 {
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
    if tag != "ack" && tag != "presence" && tag != "chatstate" &&
       tag != "ib" {
        goose_wa::send_stanza_ack(transport, session, tree, 0);
    }
}

fn drain(transport: goose_wa::Transport&, session: goose_wa::NoiseSession&,
         pending: goose_wa::PendingNodes&,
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
        handle_node(transport, session, device, store, store_path, tree);
        if stop_offline && offline_done {
            print("offline queue drained");
            return;
        }
    }
}

fn own_jid(device: goose_wa::DeviceIdentity) -> goose_wa::JID {
    if device.lid_user.len > 0 {
        return signal::new_jid(device.lid_user, signal::SERVER_HIDDEN);
    }
    return signal::new_user_jid(device.jid_user);
}

fn print_result(label: u8[:], result: goose_wa::SendMediaResult&) {
    print(label, " sent id=", result.id,
          " ack_error=", result.ack_error,
          " participants=", result.participants,
          " devices=", result.devices,
          " pkmsg=", result.pkmsg_count,
          " media_type=", result.media_type);
}

fn run_dm(transport: goose_wa::Transport&, session: goose_wa::NoiseSession&,
          pending: goose_wa::PendingNodes&, ids: goose_wa::RequestIds&,
          device:  goose_wa::DeviceIdentity, store: goose_wa::SignalStore&,
          store_path: u8[:], recipient: u8[:], sticker_path: u8[:])
    -> bool {
    let first, first_ok = goose_wa::send_text_message(
        transport, session, pending, ids, device, store, store_path,
        recipient, "test");
    signal::save_signal_store(store_path, store);
    if !first_ok || first.ack_error != 0 {
        print("dm text send failed: ", session.error,
              " ack_error=", first.ack_error);
        return false;
    }
    print("dm text sent id=", first.id, " ack_error=", first.ack_error);
    let quoted = goose_wa::quoted_text_message(
        first.id, own_jid(device), "test");
    let reply, reply_ok = goose_wa::send_quoted_text_message(
        transport, session, pending, ids, device, store, store_path,
        recipient, "test", quoted);
    signal::save_signal_store(store_path, store);
    if !reply_ok || reply.ack_error != 0 {
        print("dm quote send failed: ", session.error,
              " ack_error=", reply.ack_error);
        return false;
    }
    print_result("dm quote", reply);
    let reaction, reaction_ok = goose_wa::send_reaction_message(
        transport, session, pending, ids, device, store, store_path,
        recipient, first.id, true, "🔥");
    signal::save_signal_store(store_path, store);
    if !reaction_ok || reaction.ack_error != 0 {
        print("dm reaction send failed: ", session.error,
              " ack_error=", reaction.ack_error);
        return false;
    }
    print_result("dm reaction", reaction);
    var plaintext: u8[>..] = [];
    if !read_file(sticker_path, plaintext) {
        print("sticker file could not be read: ", sticker_path);
        return false;
    }
    let sticker, sticker_ok =
        goose_wa::send_sticker_message_with_metadata(
            transport, session, pending, ids, device, store, store_path,
            recipient, plaintext,
            goose_wa::sticker_metadata("test", "test", "🔥"));
    signal::save_signal_store(store_path, store);
    if !sticker_ok || sticker.ack_error != 0 {
        print("dm sticker send failed: ", session.error,
              " ack_error=", sticker.ack_error);
        return false;
    }
    print_result("dm sticker metadata", sticker);
    return true;
}

fn run_group(transport: goose_wa::Transport&,
             session: goose_wa::NoiseSession&,
             pending: goose_wa::PendingNodes&, ids: goose_wa::RequestIds&,
             device:  goose_wa::DeviceIdentity,
             store:   goose_wa::SignalStore&, store_path: u8[:],
             group: goose_wa::JID, sticker_path: u8[:]) -> bool {
    let first, first_ok = goose_wa::send_group_text_message(
        transport, session, pending, ids, device, store, store_path,
        group, "test");
    signal::save_signal_store(store_path, store);
    if !first_ok || first.ack_error != 0 {
        print("group text send failed: ", session.error,
              " ack_error=", first.ack_error);
        return false;
    }
    print("group text sent id=", first.id,
          " ack_error=", first.ack_error);
    let quoted = goose_wa::quoted_text_message(
        first.id, own_jid(device), "test");
    let reply, reply_ok = goose_wa::send_group_quoted_text_message(
        transport, session, pending, ids, device, store, store_path,
        group, "test", quoted);
    signal::save_signal_store(store_path, store);
    if !reply_ok || reply.ack_error != 0 {
        print("group quote send failed: ", session.error,
              " ack_error=", reply.ack_error);
        return false;
    }
    print_result("group quote", reply);
    let reaction, reaction_ok = goose_wa::send_group_reaction_message(
        transport, session, pending, ids, device, store, store_path,
        group, first.id, own_jid(device), true, "🔥");
    signal::save_signal_store(store_path, store);
    if !reaction_ok || reaction.ack_error != 0 {
        print("group reaction send failed: ", session.error,
              " ack_error=", reaction.ack_error);
        return false;
    }
    print_result("group reaction", reaction);
    var plaintext: u8[>..] = [];
    if !read_file(sticker_path, plaintext) {
        print("sticker file could not be read: ", sticker_path);
        return false;
    }
    let sticker, sticker_ok =
        goose_wa::send_group_sticker_message_with_metadata(
            transport, session, pending, ids, device, store, store_path,
            group, plaintext,
            goose_wa::sticker_metadata("test", "test", "🔥"));
    signal::save_signal_store(store_path, store);
    if !sticker_ok || sticker.ack_error != 0 {
        print("group sticker send failed: ", session.error,
              " ack_error=", sticker.ack_error);
        return false;
    }
    print_result("group sticker metadata", sticker);
    return true;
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

fn main() {
    var identity_path: u8[>..] = [];
    identity_path.append("goose-wa-device.bin");
    var wait_seconds: i64     = 30;
    var mode:         u8[>..] = [];
    var target:       u8[>..] = [];
    var sticker_path: u8[>..] = [];
    var positional:   i64     = 0;
    var i:            i64     = 1;
    while i < arg_count() {
        var argument: u8[>..] = [];
        arg(i, argument);
        i += 1;
        if argument == "--dm" && i + 1 < arg_count() {
            mode = copy(argument);
            arg(i, target);
            arg(i + 1, sticker_path);
            i += 2;
            continue;
        }
        if argument == "--only-me" && i < arg_count() {
            mode = copy(argument);
            arg(i, sticker_path);
            i += 1;
            continue;
        }
        if argument == "--send" && i + 1 < arg_count() {
            mode = copy(argument);
            arg(i, target);
            arg(i + 1, sticker_path);
            i += 2;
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
    if mode.len == 0 {
        print("usage: quote_reaction.goose -- [identity-file] ",
              "[wait-seconds] --dm <phone> <sticker.webp> | ",
              "--only-me <sticker.webp> | ",
              "--send <group-jid> <sticker.webp>");
        exit(1);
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
    print("identity ready, device ", device.device_id);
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
                print("login failure");
                break;
            }
            if tag == "stream:error" {
                let code, code_ok = goose_wa::stream_error_code(tree);
                print("stream error code=", code);
                if code_ok && code == "515" { reconnect = true; }
                break;
            }
            handle_node(transport, session, device, store, store_path, tree);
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
        drain(transport, session, pending, device, store, store_path,
              30, true);
        var sent = false;
        if mode == "--dm" {
            sent = run_dm(transport, session, pending, ids, device, store,
                          store_path, target, sticker_path);
        } else if mode == "--only-me" {
            let group, group_ok = find_only_me(
                transport, session, pending, ids);
            if !group_ok {
                print("Only Me group was not found");
            } else {
                print("Only Me group found");
                sent = run_group(transport, session, pending, ids, device,
                                 store, store_path, group, sticker_path);
            }
        } else {
            let group, group_ok = signal::parse_jid(target);
            if !group_ok || group.server != "g.us" {
                print("not a group jid");
            } else {
                sent = run_group(transport, session, pending, ids, device,
                                 store, store_path, group, sticker_path);
            }
        }
        if wait_seconds > 0 {
            print("listening ", wait_seconds, "s");
            drain(transport, session, pending, device, store,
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
