import goose_wa from "../";
import os;

// Pair (when the identity has no JID yet) or log in with the stored
// identity, reconnecting the way whatsmeow does: after pair-success
// the confirmation is sent, the socket closes, and a fresh login
// payload with the assigned device id authenticates. A 515 stream
// error also reconnects. After login success an active IQ is sent
// and incoming nodes (pings answered) are printed for a while.
//
// Usage: goose run examples/pair.goose -- [phone] [identity-file]
fn main() {
    var phone: u8[>..] = [];
    if arg_count() > 1 { arg(1, phone); }
    var identity_path: u8[>..] = [];
    if arg_count() > 2 {
        arg(2, identity_path);
    } else {
        identity_path.append("goose-wa-device.bin");
    }
    var device, device_ok =
        goose_wa::load_or_create_device_identity(identity_path);
    if !device_ok {
        print("failed to load or create device identity");
        exit(1);
    }
    print("identity ready, registration id ", device.registration_id);
    if device.jid_user.len > 0 {
        print("stored jid user ", device.jid_user,
              " device ", device.device_id);
    }
    for reconnect_attempt in 4 {
        var transport = goose_wa::Transport {};
        var session = goose_wa::NoiseSession {};
        if !goose_wa::noise_connect(transport, session, device) {
            print("connect failed: ", session.error);
            exit(1);
        }
        print("noise handshake ok, connected",
              if device.jid_user.len > 0 { " (login)" } else { " (registration)" });
        var pairing = goose_wa::PairingState {};
        if device.jid_user.len == 0 && phone.len > 0 {
            let code, code_ok = goose_wa::pair_phone(
                transport, session, device, pairing, phone, true,
                "Chrome (Linux)");
            if !code_ok {
                print("pairing code request failed: ", session.error);
                exit(1);
            }
            print("pairing code: ", code);
        }
        var reconnect = false;
        var logged_in = false;
        for attempt in 128 {
            var tree = goose_wa::BinaryNodeTree {};
            if !goose_wa::receive_node(transport, session, tree) {
                print("receive failed: ", session.error);
                break;
            }
            print("recv: ", goose_wa::node_describe(tree, 0));
            let tag = goose_wa::node_tag(tree, 0);
            if tag == "notification" && pairing.active {
                if goose_wa::handle_code_pair_notification(
                    transport, session, device, pairing, tree) {
                    print("companion_finish sent");
                    goose_wa::save_device_identity(identity_path, device);
                } else {
                    print("code pair notification handling failed: ",
                          session.error);
                }
            }
            if tag == "iq" {
                let pair_success =
                    goose_wa::node_child(tree, 0, "pair-success");
                if pair_success >= 0 {
                    if goose_wa::handle_pair_success(
                        transport, session, device, tree) {
                        goose_wa::save_device_identity(
                            identity_path, device);
                        print("pair-success confirmed, jid user ",
                              device.jid_user, " device ",
                              device.device_id, ", reconnecting to log in");
                        reconnect = true;
                    } else {
                        print("pair-success handling failed: ",
                              session.error);
                    }
                    break;
                }
                if goose_wa::is_ping(tree) {
                    goose_wa::answer_ping(transport, session, tree);
                    print("ping answered");
                }
                let pair_device =
                    goose_wa::node_child(tree, 0, "pair-device");
                if pair_device >= 0 {
                    goose_wa::ack_pair_device(transport, session, tree);
                    print("pair-device refs received: ",
                          goose_wa::node_children(tree, pair_device).len);
                }
            }
            if tag == "success" {
                logged_in = true;
                print("login success");
                if goose_wa::send_active(
                    transport, session, "goose-active-1") {
                    print("active iq sent");
                } else {
                    print("active iq failed: ", session.error);
                }
            }
            if tag == "failure" {
                let reason, reason_ok =
                    goose_wa::node_attribute(tree, 0, "reason");
                print("login failure reason=", reason, " ok=", reason_ok);
                break;
            }
            if tag == "stream:error" {
                let code, code_ok =
                    goose_wa::stream_error_code(tree);
                print("stream error code=", code, " ok=", code_ok);
                if code_ok && code == "515" { reconnect = true; }
                break;
            }
            if tag == "xmlstreamend" {
                print("stream ended");
                if device.jid_user.len > 0 && !logged_in {
                    reconnect = true;
                }
                break;
            }
        }
        goose_wa::noise_close(transport);
        if logged_in {
            print("logged in and active, done");
            return;
        }
        if !reconnect {
            print("not reconnecting");
            return;
        }
        print("reconnecting...");
    }
    print("reconnect attempts exhausted");
}
