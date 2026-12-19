import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    let options = goose_wa::ClientOptions {
        auto_reconnect: false,
    };
    let client = goose_wa::new_client(options);

    assert(client.connection_state() == goose_wa::ConnectionState.Disconnected);
    assert(client.client_options().auto_reconnect == false);
    assert(client.device_store().kind == goose_wa::StoreKind.Memory);

    let user = signal::new_user_jid("628123456789");
    assert(user.server == signal::SERVER_USER);
    assert(user.device == 0);
    assert(user.with_device(3).device == 3);

    let parsed_user, user_ok = signal::parse_jid("628123456789:3@s.whatsapp.net");
    assert(user_ok);
    assert(parsed_user.user == "628123456789");
    assert(parsed_user.device == 3);
    assert(parsed_user.jid_string() == "628123456789:3@s.whatsapp.net");

    let parsed_ad, ad_ok = signal::parse_jid("user.7:12@custom.server");
    assert(ad_ok);
    assert(parsed_ad.raw_agent == 7);
    assert(parsed_ad.device == 12);
    assert(parsed_ad.jid_string() == "user.7:12@custom.server");
    assert(parsed_ad.ad_string() == "user.7:12@custom.server");

    let server_only, server_only_ok = signal::parse_jid("g.us");
    assert(server_only_ok);
    assert(server_only.user.len == 0);
    assert(server_only.jid_string() == "g.us");

    let group, group_ok = signal::parse_jid("123@g.us");
    assert(group_ok);
    assert(group.is_broadcast_list() == false);
    assert(group.jid_string() == "123@g.us");
    let broadcast, broadcast_ok = signal::parse_jid("status@broadcast");
    assert(broadcast_ok);
    assert(!broadcast.is_broadcast_list());
    let other_broadcast, other_broadcast_ok = signal::parse_jid("123@broadcast");
    assert(other_broadcast_ok);
    assert(other_broadcast.is_broadcast_list());

    let lid = signal::new_ad_jid("user", signal::AGENT_LID, 2);
    assert(lid.server == signal::SERVER_HIDDEN);
    assert(lid.actual_agent() == signal::AGENT_LID);
    assert(lid.signal_address_user() == "user_1");
    assert(lid.to_non_ad().device == 0);

    let invalid_jid, invalid_ok = signal::parse_jid("user.999:2@s.whatsapp.net");
    assert(!invalid_ok);
    assert(invalid_jid.is_empty());
    let device_overflow, device_overflow_ok =
        signal::parse_jid("user:65536@s.whatsapp.net");
    assert(!device_overflow_ok);
    let multiple_at, multiple_at_ok = signal::parse_jid("a@b@c");
    assert(!multiple_at_ok);

    let text = goose_wa::text_message("halo");
    assert(text.kind == goose_wa::MessageKind.Text);
    assert(text.text == "halo");
}
