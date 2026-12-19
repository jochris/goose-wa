import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";
import os;

fn main() {
    var identity_path: u8[>..] = [];
    if arg_count() > 1 {
        arg(1, identity_path);
    } else {
        identity_path.append("goose-wa-device.bin");
    }
    var client, client_ok = goose_wa::new_wa_client(identity_path);
    if !client_ok {
        print("client init failed: ", client.wa_client_error());
        exit(1);
    }
    print("paired: ", client.wa_client_is_paired());
    if !client.wa_client_connect() {
        print("connect failed: ", client.wa_client_error());
        exit(1);
    }
    print("connected, own device ", client.wa_client_own_jid().device);
    client.wa_client_send_presence("goose-wa");
    var groups: goose_wa::JoinedGroup[>..] = [];
    if client.wa_client_joined_groups(groups) {
        print("joined groups: ", groups.len);
        for group in groups {
            print("group: ", group.subject,
                  " participants=", group.participant_count);
        }
    } else {
        print("joined groups failed: ", client.wa_client_error());
    }
    let event, event_ok = client.wa_client_next_event(3000);
    print("event ok=", event_ok, " kind=", event.kind);
    client.wa_client_disconnect();
}
