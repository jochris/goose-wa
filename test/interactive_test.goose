import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    let quick = goose_wa::quick_reply_button("test", "test");
    assert(quick.name == "quick_reply");
    assert(quick.params_json ==
           "{\"display_text\":\"test\",\"id\":\"test\"}");
    let escaped = goose_wa::quick_reply_button("a\"b", "c\\d");
    assert(escaped.params_json ==
           "{\"display_text\":\"a\\\"b\",\"id\":\"c\\\\d\"}");

    let section = goose_wa::list_section("test", [
        goose_wa::list_row("test", "test", "test"),
        goose_wa::list_row("menu", "", ".menu"),
    ]);
    let select = goose_wa::single_select_button("test", [section]);
    assert(select.name == "single_select");
    var expected_params: u8[>..] = [];
    expected_params.append(
        "{\"title\":\"test\",\"sections\":[{\"title\":\"test\",");
    expected_params.append(
        "\"rows\":[{\"title\":\"test\",\"description\":\"test\",");
    expected_params.append(
        "\"id\":\"test\"},{\"title\":\"menu\",\"description\":\"\",");
    expected_params.append("\"id\":\".menu\"}]}]}");
    assert(select.params_json == expected_params);

    let bytes = goose_wa::wa_interactive_message_bytes(
        "test", "test", [quick, select]);
    let view_once, view_once_ok = goose_wa::proto_bytes_field(bytes, 37);
    assert(view_once_ok);
    let inner, inner_ok = goose_wa::proto_bytes_field(view_once, 1);
    assert(inner_ok);
    let context, context_ok = goose_wa::proto_bytes_field(inner, 35);
    assert(context_ok);
    let version, version_ok = signal::proto_find_varint(context, 2);
    assert(version_ok);
    assert(version == 2);
    let interactive, interactive_ok =
        goose_wa::proto_bytes_field(inner, 45);
    assert(interactive_ok);
    let body, body_ok = goose_wa::proto_bytes_field(interactive, 2);
    assert(body_ok);
    let body_text, body_text_ok = goose_wa::proto_bytes_field(body, 1);
    assert(body_text_ok);
    assert(body_text == "test");
    let footer, footer_ok = goose_wa::proto_bytes_field(interactive, 3);
    assert(footer_ok);
    let footer_text, footer_text_ok =
        goose_wa::proto_bytes_field(footer, 1);
    assert(footer_text_ok);
    assert(footer_text == "test");
    let native_flow, native_ok =
        goose_wa::proto_bytes_field(interactive, 6);
    assert(native_ok);
    let message_version, message_version_ok =
        signal::proto_find_varint(native_flow, 3);
    assert(message_version_ok);
    assert(message_version == 1);
    var button_count: i64 = 0;
    var cursor:       i64 = 0;
    while cursor < native_flow.len {
        let field, next, field_ok =
            signal::proto_next_field(native_flow, cursor);
        assert(field_ok);
        if field.number == 1 { button_count += 1; }
        cursor = next;
    }
    assert(button_count == 2);

    var tree = goose_wa::BinaryNodeTree {};
    let root = signal::binary_node_add(tree, -1, "message");
    goose_wa::add_native_flow_biz_node(tree, root);
    let biz = signal::node_child(tree, root, "biz");
    assert(biz >= 0);
    let biz_interactive = signal::node_child(tree, biz, "interactive");
    assert(biz_interactive >= 0);
    let biz_type, biz_type_ok =
        signal::node_attribute(tree, biz_interactive, "type");
    assert(biz_type_ok);
    assert(biz_type == "native_flow");
    let biz_v, biz_v_ok =
        signal::node_attribute(tree, biz_interactive, "v");
    assert(biz_v_ok);
    assert(biz_v == "1");
    let biz_flow = signal::node_child(
        tree, biz_interactive, "native_flow");
    assert(biz_flow >= 0);
    let flow_v, flow_v_ok = signal::node_attribute(tree, biz_flow, "v");
    assert(flow_v_ok);
    assert(flow_v == "9");
    let flow_name, flow_name_ok =
        signal::node_attribute(tree, biz_flow, "name");
    assert(flow_name_ok);
    assert(flow_name == "mixed");

    var native_response: u8[>..] = [];
    var native_body:     u8[>..] = [];
    signal::proto_field_bytes(native_body, 1, "test");
    signal::proto_field_bytes(native_response, 1, native_body);
    var native_reply: u8[>..] = [];
    signal::proto_field_bytes(native_reply, 1, "quick_reply");
    signal::proto_field_bytes(
        native_reply, 2, "{\"id\":\"test\"}");
    signal::proto_field_varint(native_reply, 3, 1);
    signal::proto_field_bytes(native_response, 2, native_reply);
    var native_message: u8[>..] = [];
    signal::proto_field_bytes(native_message, 48, native_response);
    var parsed = goose_wa::InteractiveResponse {};
    assert(goose_wa::parse_interactive_response(native_message, parsed));
    assert(parsed.kind == "native_flow");
    assert(parsed.name == "quick_reply");
    assert(parsed.id == "test");
    assert(parsed.display_text == "test");
    assert(parsed.version == 1);

    var buttons_response: u8[>..] = [];
    signal::proto_field_bytes(buttons_response, 1, "test");
    signal::proto_field_bytes(buttons_response, 2, "test");
    var buttons_message: u8[>..] = [];
    signal::proto_field_bytes(buttons_message, 43, buttons_response);
    var parsed_buttons = goose_wa::InteractiveResponse {};
    assert(goose_wa::parse_interactive_response(
        buttons_message, parsed_buttons));
    assert(parsed_buttons.kind == "buttons");
    assert(parsed_buttons.id == "test");
    assert(parsed_buttons.display_text == "test");

    var single_reply: u8[>..] = [];
    signal::proto_field_bytes(single_reply, 1, "test");
    var list_response: u8[>..] = [];
    signal::proto_field_bytes(list_response, 1, "test");
    signal::proto_field_bytes(list_response, 3, single_reply);
    var list_message: u8[>..] = [];
    signal::proto_field_bytes(list_message, 39, list_response);
    var parsed_list = goose_wa::InteractiveResponse {};
    assert(goose_wa::parse_interactive_response(
        list_message, parsed_list));
    assert(parsed_list.kind == "list");
    assert(parsed_list.id == "test");
    assert(parsed_list.display_text == "test");
}
