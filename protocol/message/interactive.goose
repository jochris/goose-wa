import os;
import std;

namespace goose_wa;

struct InteractiveButton {
    name:        u8[..64]   = "",
    params_json: u8[..4096] = "",
}

struct ListRow {
    title:       u8[..128] = "",
    description: u8[..256] = "",
    id:          u8[..256] = "",
}

struct ListSection {
    title:     u8[..128] = "",
    rows:      ListRow[16],
    row_count: i64 = 0,
}

struct InteractiveResponse {
    kind:         u8[..32]   = "",
    name:         u8[..64]   = "",
    id:           u8[..256]  = "",
    display_text: u8[..256]  = "",
    params_json:  u8[..4096] = "",
    version:      i64        = 0,
}

fn native_flow_button(name: u8[:], params_json: u8[:])
    -> InteractiveButton {
    return InteractiveButton { name: name, params_json: params_json };
}

fn quick_reply_button(display_text: u8[:], id: u8[:])
    -> InteractiveButton {
    var params: u8[>..] = [];
    params.append("{\"display_text\":\"");
    json_escape_into(params, display_text);
    params.append("\",\"id\":\"");
    json_escape_into(params, id);
    params.append("\"}");
    return native_flow_button("quick_reply", params);
}

fn list_row(title: u8[:], description: u8[:], id: u8[:]) -> ListRow {
    return ListRow { title: title, description: description, id: id };
}

fn list_section(title: u8[:], rows: ListRow[:]) -> ListSection {
    var section = ListSection {
        title: title, rows: [ListRow {}; 16], row_count: 0,
    };
    for row in rows {
        if section.row_count >= 16 { break; }
        section.rows[section.row_count] = row;
        section.row_count += 1;
    }
    return section;
}

fn single_select_button(title: u8[:], sections: ListSection[:])
    -> InteractiveButton {
    var params: u8[>..] = [];
    params.append("{\"title\":\"");
    json_escape_into(params, title);
    params.append("\",\"sections\":[");
    var section_index: i64 = 0;
    for section in sections {
        if section_index > 0 { params.push(','); }
        section_index += 1;
        params.append("{\"title\":\"");
        json_escape_into(params, section.title);
        params.append("\",\"rows\":[");
        for row_index in section.row_count {
            if row_index > 0 { params.push(','); }
            let row = section.rows[row_index];
            params.append("{\"title\":\"");
            json_escape_into(params, row.title);
            params.append("\",\"description\":\"");
            json_escape_into(params, row.description);
            params.append("\",\"id\":\"");
            json_escape_into(params, row.id);
            params.append("\"}");
        }
        params.append("]}");
    }
    params.append("]}");
    return native_flow_button("single_select", params);
}

fn wa_interactive_message_bytes(body: u8[:], footer: u8[:],
                                buttons: InteractiveButton[:])
    -> u8[>..] {
    var native_flow: u8[>..] = [];
    for button in buttons {
        var button_bytes: u8[>..] = [];
        signal::proto_field_bytes(button_bytes, 1, button.name);
        signal::proto_field_bytes(button_bytes, 2, button.params_json);
        signal::proto_field_bytes(native_flow, 1, button_bytes);
    }
    signal::proto_field_varint(native_flow, 3, 1);
    var body_bytes: u8[>..] = [];
    signal::proto_field_bytes(body_bytes, 1, body);
    var interactive: u8[>..] = [];
    signal::proto_field_bytes(interactive, 2, body_bytes);
    if footer.len > 0 {
        var footer_bytes: u8[>..] = [];
        signal::proto_field_bytes(footer_bytes, 1, footer);
        signal::proto_field_bytes(interactive, 3, footer_bytes);
    }
    signal::proto_field_bytes(interactive, 6, native_flow);
    var context: u8[>..] = [];
    signal::proto_field_bytes(context, 1, "");
    signal::proto_field_varint(context, 2, 2);
    var inner: u8[>..] = [];
    signal::proto_field_bytes(inner, 35, context);
    signal::proto_field_bytes(inner, 45, interactive);
    var view_once: u8[>..] = [];
    signal::proto_field_bytes(view_once, 1, inner);
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 37, view_once);
    return out;
}

fn add_native_flow_biz_node(tree: BinaryNodeTree&, root: i64) {
    let biz = signal::binary_node_add(tree, root, "biz");
    let interactive = signal::binary_node_add(tree, biz, "interactive");
    signal::binary_node_add_attribute(tree, interactive, "type", "native_flow");
    signal::binary_node_add_attribute(tree, interactive, "v", "1");
    let native_flow = signal::binary_node_add(tree, interactive, "native_flow");
    signal::binary_node_add_attribute(tree, native_flow, "v", "9");
    signal::binary_node_add_attribute(tree, native_flow, "name", "mixed");
}

fn copy_bounded_field(data: u8[:], wanted: i64, limit: i64)
    -> u8[>..], bool {
    let value, value_ok = proto_bytes_field(data, wanted);
    if !value_ok || value.len > limit { return [], false; }
    return value, true;
}

fn parse_interactive_response(data: u8[:],
                              response: InteractiveResponse&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let interactive, interactive_ok = proto_bytes_field(current, 48);
    if interactive_ok {
        let native_flow, native_ok = proto_bytes_field(interactive, 2);
        if !native_ok { return false; }
        response.kind = "native_flow";
        let name, name_ok = copy_bounded_field(native_flow, 1, 64);
        if name_ok { response.name = name; }
        let params, params_ok = copy_bounded_field(native_flow, 2, 4096);
        if params_ok {
            response.params_json = params;
            let id, id_ok = json_string_field(params, "id");
            if id_ok && id.len <= 256 { response.id = id; }
        }
        let version, version_ok = signal::proto_find_varint(native_flow, 3);
        if version_ok { response.version = version as i64; }
        let body, body_ok = proto_bytes_field(interactive, 1);
        if body_ok {
            let text, text_ok = copy_bounded_field(body, 1, 256);
            if text_ok { response.display_text = text; }
        }
        return response.id.len > 0 || response.name.len > 0;
    }
    let buttons, buttons_ok = proto_bytes_field(current, 43);
    if buttons_ok {
        let id, id_ok = copy_bounded_field(buttons, 1, 256);
        if !id_ok || id.len == 0 { return false; }
        response.kind = "buttons";
        response.name = "buttons_response";
        response.id = id;
        let display, display_ok = copy_bounded_field(buttons, 2, 256);
        if display_ok { response.display_text = display; }
        return true;
    }
    let list, list_ok = proto_bytes_field(current, 39);
    if list_ok {
        let reply, reply_ok = proto_bytes_field(list, 3);
        if !reply_ok { return false; }
        let id, id_ok = copy_bounded_field(reply, 1, 256);
        if !id_ok || id.len == 0 { return false; }
        response.kind = "list";
        response.name = "list_response";
        response.id = id;
        let title, title_ok = copy_bounded_field(list, 1, 256);
        if title_ok { response.display_text = title; }
        return true;
    }
    return false;
}

fn interactive_buttons_valid(buttons: InteractiveButton[:]) -> bool {
    if buttons.len == 0 || buttons.len > 10 { return false; }
    for button in buttons {
        if button.name.len == 0 || button.params_json.len == 0 {
            return false;
        }
    }
    return true;
}

fn send_interactive_message(transport: Transport&,
                            session:    NoiseSession&,
                            pending:    PendingNodes&, ids: RequestIds&,
                            device:     DeviceIdentity, store: SignalStore&,
                            store_path: u8[:], recipient_phone: u8[:],
                            body:       u8[:], footer: u8[:],
                            buttons: InteractiveButton[:])
    -> SendMediaResult, bool {
    var result = empty_send_media_result("interactive");
    if body.len == 0 || !interactive_buttons_valid(buttons) {
        noise_set_error(session, "interactive body or buttons are empty");
        return result, false;
    }
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone, wa_interactive_message_bytes(body, footer, buttons),
        "interactive", "", result);
    return result, sent;
}

fn send_group_interactive_message(transport: Transport&,
                                  session:    NoiseSession&,
                                  pending:    PendingNodes&,
                                  ids:        RequestIds&,
                                  device:     DeviceIdentity,
                                  store:      SignalStore&,
                                  store_path: u8[:], group: JID,
                                  body:       u8[:], footer: u8[:],
                                  buttons: InteractiveButton[:])
    -> SendMediaResult, bool {
    var result = empty_send_media_result("interactive");
    if body.len == 0 || !interactive_buttons_valid(buttons) {
        noise_set_error(session, "interactive body or buttons are empty");
        return result, false;
    }
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group, wa_interactive_message_bytes(body, footer, buttons),
        "interactive", "", result);
    return result, sent;
}
