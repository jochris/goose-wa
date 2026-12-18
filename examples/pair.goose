import goose_wa from "../";
import os;

// Connect, request a pairing code for the phone number given as the
// first argument, then keep reading nodes: answer the code-pair
// notification and report pair-success / stream errors as they arrive.
// The device identity persists in the file given as the second argument
// (default goose-wa-device.bin in the working directory).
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
    var transport = goose_wa::Transport {};
    var session = goose_wa::NoiseSession {};
    if !goose_wa::noise_connect(transport, session, device) {
        print("connect failed: ", session.error);
        exit(1);
    }
    print("noise handshake ok, connected");
    var pairing = goose_wa::PairingState {};
    if phone.len > 0 {
        let code, code_ok = goose_wa::pair_phone(
            transport, session, device, pairing, phone, true,
            "Chrome (Linux)");
        if !code_ok {
            print("pairing code request failed: ", session.error);
            exit(1);
        }
        print("pairing code: ", code);
    }
    for attempt in 64 {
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
            let pair_success = goose_wa::node_child(tree, 0, "pair-success");
            if pair_success >= 0 {
                let device_node =
                    goose_wa::node_child(tree, pair_success, "device");
                if device_node >= 0 {
                    let jid, jid_ok =
                        goose_wa::node_attribute(tree, device_node, "jid");
                    print("pair-success jid: ", jid, " ok=", jid_ok);
                }
                break;
            }
            let xmlns, xmlns_ok = goose_wa::node_attribute(tree, 0, "xmlns");
            if xmlns_ok && xmlns == "urn:xmpp:ping" {
                var pong = goose_wa::BinaryNodeTree {};
                let id, id_ok = goose_wa::node_attribute(tree, 0, "id");
                let root = goose_wa::binary_node_add(pong, -1, "iq");
                goose_wa::binary_node_add_attribute(pong, root, "id", id);
                goose_wa::binary_node_add_attribute(
                    pong, root, "type", "result");
                goose_wa::binary_node_add_jid_attribute_components(
                    pong, root, "to", "", "s.whatsapp.net", 0, 0, 0);
                goose_wa::send_node(transport, session, pong);
                print("ping answered, id ok=", id_ok);
            }
            let pair_device = goose_wa::node_child(tree, 0, "pair-device");
            if pair_device >= 0 {
                print("pair-device refs received: ",
                      goose_wa::node_children(tree, pair_device).len);
            }
        }
        if tag == "success" {
            print("login success");
            break;
        }
        if tag == "stream:error" || tag == "xmlstreamend" {
            print("stream ended");
            break;
        }
    }
    goose_wa::noise_close(transport);
}
