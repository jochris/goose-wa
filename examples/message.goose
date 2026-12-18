import goose_wa from "../";
import os;
import std;

// Log in with the stored identity, upload prekeys when the server is
// running low, send exactly one text message, then wait for receipts
// and a reply. Incoming messages are decrypted and receipted, privacy
// tokens are stored, and pings are answered while waiting.
//
// Usage: goose run examples/message.goose -- [recipient] [identity-file]
//        [wait-seconds] [--dry-run]
// With --dry-run no message is sent; the recipient LID/device list and
// prekey state are printed instead.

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

// Handle one node while waiting. Returns true when a decrypted reply
// from the recipient arrived.
fn handle_node(transport: goose_wa::Transport&,
               session: goose_wa::NoiseSession&,
               device: goose_wa::DeviceIdentity,
               store: goose_wa::SignalStore&, store_path: u8[:],
               tree: goose_wa::BinaryNodeTree&,
               recipient_phone: u8[:]) -> bool {
    let tag = goose_wa::node_tag(tree, 0);
    if tag == "message" {
        let incoming, _ = goose_wa::handle_incoming_message(
            transport, session, device, store, store_path, tree);
        print("message id=", incoming.id,
              " from_server=", incoming.sender.server,
              " from_device=", incoming.sender.device,
              " chat_server=", incoming.chat.server,
              " from_me=", incoming.is_from_me,
              " enc=", incoming.enc_type,
              " decrypted=", incoming.decrypted,
              " push_name=", incoming.push_name);
        if incoming.decrypted {
            print("message text: ", incoming.text);
            if !incoming.is_from_me &&
               incoming.chat.server != "g.us" &&
               (incoming.chat.user == recipient_phone ||
                incoming.sender.user == recipient_phone ||
                incoming.chat.server == "lid") {
                return true;
            }
        }
        return false;
    }
    if tag == "receipt" {
        let id, _ = goose_wa::node_attribute(tree, 0, "id");
        let type_value, type_ok = goose_wa::node_attribute(tree, 0, "type");
        let time_value, _ = goose_wa::node_attribute(tree, 0, "t");
        print("receipt id=", id, " type=",
              if type_ok { type_value } else { "delivery" },
              " t=", time_value);
        goose_wa::send_stanza_ack(transport, session, tree, 0);
        return false;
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
        return false;
    }
    if tag == "iq" && goose_wa::is_ping(tree) {
        goose_wa::answer_ping(transport, session, tree);
        print("ping answered");
        return false;
    }
    if tag == "iq" &&
       goose_wa::node_child(tree, 0, "pair-device") >= 0 {
        goose_wa::ack_pair_device(transport, session, tree);
        print("pair-device acked");
        return false;
    }
    print("recv: ", describe_safe(tree));
    if tag == "ack" || tag == "presence" || tag == "chatstate" ||
       tag == "ib" {
        return false;
    }
    goose_wa::send_stanza_ack(transport, session, tree, 0);
    return false;
}

fn wait_for_reply(transport: goose_wa::Transport&,
                  session: goose_wa::NoiseSession&,
                  pending: goose_wa::PendingNodes&,
                  device: goose_wa::DeviceIdentity,
                  store: goose_wa::SignalStore&, store_path: u8[:],
                  recipient_phone: u8[:], wait_seconds: i64) -> bool {
    let deadline = time_ns() / 1000000 + wait_seconds * 1000;
    loop {
        let remaining = deadline - time_ns() / 1000000;
        if remaining <= 0 {
            print("wait finished, no reply within ", wait_seconds, "s");
            return false;
        }
        var tree = goose_wa::BinaryNodeTree {};
        let status = goose_wa::next_node(
            transport, session, pending, tree, remaining);
        if status == 0 {
            print("wait finished, no reply within ", wait_seconds, "s");
            return false;
        }
        if status < 0 {
            print("receive failed: ", session.error);
            return false;
        }
        if handle_node(transport, session, device, store, store_path,
                       tree, recipient_phone) {
            print("reply received");
            return true;
        }
    }
}

fn main() {
    var recipient: u8[>..] = [];
    var identity_path: u8[>..] = [];
    identity_path.append("goose-wa-device.bin");
    var wait_seconds: i64 = 180;
    var dry_run = false;
    var positional: i64 = 0;
    for i in 1..arg_count() {
        var argument: u8[>..] = [];
        arg(i, argument);
        if argument == "--dry-run" {
            dry_run = true;
            continue;
        }
        positional += 1;
        if positional == 1 {
            recipient = copy(argument);
        } else if positional == 2 {
            identity_path = copy(argument);
        } else if positional == 3 {
            let parsed, parsed_ok = parse_int(argument);
            if parsed_ok && parsed > 0 { wait_seconds = parsed; }
        }
    }
    if recipient.len == 0 {
        print("usage: message.goose -- [recipient] [identity-file] ",
              "[wait-seconds] [--dry-run]");
        exit(1);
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
    print("identity ready, device ", device.device_id,
          ", account identity ",
          if device.account_identity.len > 0 { "present" } else { "missing" },
          ", sessions ", store.sessions.len,
          ", prekeys ", store.prekeys.len);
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
            handle_node(transport, session, device, store, store_path,
                        tree, recipient);
        }
        if !logged_in {
            goose_wa::noise_close(transport);
            if reconnect {
                print("reconnecting...");
                continue;
            }
            exit(1);
        }
        // Post-login: prekey top-up, then active IQ and presence,
        // in the same order whatsmeow does after login success.
        let server_count, count_ok = goose_wa::get_server_prekey_count(
            transport, session, pending, ids);
        if count_ok {
            print("server prekey count: ", server_count);
            if server_count < goose_wa::MIN_PREKEY_COUNT {
                if goose_wa::upload_prekeys(
                    transport, session, pending, ids, device, store,
                    store_path, goose_wa::WANTED_PREKEY_COUNT) {
                    goose_wa::save_signal_store(store_path, store);
                    let after_count, after_ok =
                        goose_wa::get_server_prekey_count(
                            transport, session, pending, ids);
                    print("prekeys uploaded, server count now ",
                          if after_ok { after_count } else { -1 });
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
        if dry_run {
            let recipient_pn = goose_wa::new_user_jid(recipient);
            let users, users_ok = goose_wa::usync_users(
                transport, session, pending, ids, [recipient_pn], true,
                store);
            if users_ok {
                let index = goose_wa::usync_find_user(users, recipient_pn);
                if index >= 0 {
                    print("recipient lid ",
                          if users[index].has_lid { "known" }
                          else { "unknown" },
                          ", pn devices ", users[index].device_count);
                    if users[index].has_lid {
                        let lid_users, lid_ok = goose_wa::usync_users(
                            transport, session, pending, ids,
                            [goose_wa::to_non_ad(users[index].lid)], false,
                            store);
                        if lid_ok && lid_users.len > 0 {
                            print("recipient lid devices ",
                                  lid_users[0].device_count);
                            for i in lid_users[0].device_count {
                                print("  device ",
                                      lid_users[0].devices[i].device,
                                      " server ",
                                      lid_users[0].devices[i].server);
                            }
                        }
                    }
                }
            } else {
                print("usync failed: ", session.error);
            }
            print("dry run, waiting ", wait_seconds,
                  "s for incoming nodes, no message sent");
            wait_for_reply(transport, session, pending, device, store,
                           store_path, recipient, wait_seconds);
            goose_wa::noise_close(transport);
            return;
        }
        let text = "Halo Nathan, ini pesan uji pertama dari goose-wa (library WhatsApp bahasa Goose). Balas pesan ini ya buat ngetes terima pesan.";
        let result, send_ok = goose_wa::send_text_message(
            transport, session, pending, ids, device, store, store_path,
            recipient, text);
        if !send_ok {
            print("send failed: ", session.error);
            goose_wa::save_signal_store(store_path, store);
            goose_wa::noise_close(transport);
            exit(1);
        }
        goose_wa::save_signal_store(store_path, store);
        print("message sent id=", result.id,
              " ack_error=", result.ack_error,
              " ack_t=", result.ack_time,
              " participants=", result.participants,
              " pkmsg=", result.pkmsg_count,
              " chat_is_lid=", result.chat_is_lid);
        if result.ack_error != 0 {
            print("server acked with error ", result.ack_error);
            goose_wa::noise_close(transport);
            exit(1);
        }
        wait_for_reply(transport, session, pending, device, store,
                       store_path, recipient, wait_seconds);
        goose_wa::save_signal_store(store_path, store);
        goose_wa::noise_close(transport);
        return;
    }
    print("reconnect attempts exhausted");
    exit(1);
}
