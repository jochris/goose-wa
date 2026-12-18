import goose_wa from "../";

fn main() {
    var client, client_ok =
        goose_wa::new_wa_client("/tmp/goose-wa-facade-test.bin");
    assert(client_ok);
    assert(!client.wa_client_is_paired());
    assert(!client.wa_client_is_connected());
    assert(client.wa_client_state() ==
           goose_wa::ConnectionState.Disconnected);
    assert(!client.wa_client_connect());
    assert(client.wa_client_error().len > 0);
    let result, send_ok = client.wa_client_send_text("628123", "test");
    assert(!send_ok);
    assert(result.ack_error == 0);
    let group = goose_wa::new_group_jid("123");
    let group_result, group_ok =
        client.wa_client_send_group_text(group, "test");
    assert(!group_ok);
    assert(group_result.participant_count == 0);
    assert(!client.wa_client_send_typing(group, true));
    assert(!client.wa_client_send_presence("goose-wa"));
    var groups: goose_wa::JoinedGroup[>..] = [];
    assert(!client.wa_client_joined_groups(groups));
    let event, event_ok = client.wa_client_next_event(10);
    assert(!event_ok);
    assert(event.kind == goose_wa::EventKind.Unknown);
    let pn = goose_wa::new_user_jid("628123456789");
    let resolved, resolved_ok = client.wa_client_resolve_pn(pn);
    assert(!resolved_ok || resolved.server == goose_wa::SERVER_HIDDEN);
}
