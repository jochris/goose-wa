import std;

namespace goose_wa;

// USync queries for LID mapping and device lists, following whatsmeow's
// GetUserInfo and GetUserDevices.

struct UsyncUser {
    jid:          JID,
    lid:          JID,
    has_lid:      bool,
    devices:      JID[32],
    device_count: i64,
}

fn parse_usync_devices(tree: BinaryNodeTree&, user_node: i64, user: JID,
                       result: UsyncUser&) {
    let devices_node = node_child(tree, user_node, "devices");
    if devices_node < 0 { return; }
    let list_node = node_child(tree, devices_node, "device-list");
    if list_node < 0 { return; }
    for child in node_children(tree, list_node) {
        if node_tag(tree, child) != "device" { continue; }
        let id_value, id_ok = node_attribute(tree, child, "id");
        if !id_ok { continue; }
        let device_id, parsed_ok = parse_int(id_value);
        if !parsed_ok || device_id < 0 || device_id > 65535 { continue; }
        var device_jid = with_device(user, device_id as u16);
        let hosted, hosted_ok = node_attribute(tree, child, "is_hosted");
        if hosted_ok && hosted == "true" {
            device_jid.server =
                if user.server == SERVER_HIDDEN { SERVER_HOSTED_LID }
                else { SERVER_HOSTED };
        }
        if result.device_count < 32 {
            result.devices[result.device_count] = device_jid;
            result.device_count += 1;
        }
    }
}

fn parse_usync_user(tree: BinaryNodeTree&, user_node: i64)
    -> UsyncUser, bool {
    var result = UsyncUser {
        jid: JID { .. }, lid: JID { .. }, has_lid: false,
        devices: [JID { .. }; 32], device_count: 0,
    };
    let user, server, device, jid_ok =
        node_jid_attribute(tree, user_node, "jid");
    if !jid_ok { return result, false; }
    result.jid = JID { user: user, device: device, server: server };
    let lid_node = node_child(tree, user_node, "lid");
    if lid_node >= 0 {
        let lid_user, lid_server, lid_device, lid_ok =
            node_jid_attribute(tree, lid_node, "val");
        if lid_ok && lid_user.len > 0 {
            result.lid = JID {
                user: lid_user, device: lid_device, server: lid_server,
            };
            result.has_lid = true;
        }
    }
    parse_usync_devices(tree, user_node, result.jid, result);
    return result, true;
}

// One USync round trip. want_info adds the GetUserInfo query shape
// (business/status/picture/devices/lid, full/background); otherwise it
// is the device-list query (devices only, query/message).
fn usync_users(transport: Transport&, session: NoiseSession&,
               pending: PendingNodes&, ids: RequestIds&, jids: JID[:],
               want_info: bool, store: SignalStore&)
    -> UsyncUser[>..], bool {
    var results: UsyncUser[>..] = [];
    if jids.len == 0 { return results, true; }
    let id = next_request_id(ids);
    var request = BinaryNodeTree {};
    let root = iq_node(id, "usync", "get", request);
    if root < 0 { return results, false; }
    let usync_node = binary_node_add(request, root, "usync");
    binary_node_add_attribute(request, usync_node, "sid", id);
    binary_node_add_attribute(
        request, usync_node, "mode", if want_info { "full" } else { "query" });
    binary_node_add_attribute(request, usync_node, "last", "true");
    binary_node_add_attribute(request, usync_node, "index", "0");
    binary_node_add_attribute(
        request, usync_node, "context",
        if want_info { "background" } else { "message" });
    let query_node = binary_node_add(request, usync_node, "query");
    if want_info {
        let business_node = binary_node_add(request, query_node, "business");
        binary_node_add(request, business_node, "verified_name");
        binary_node_add(request, query_node, "status");
        binary_node_add(request, query_node, "picture");
    }
    let devices_node = binary_node_add(request, query_node, "devices");
    binary_node_add_attribute(request, devices_node, "version", "2");
    if want_info { binary_node_add(request, query_node, "lid"); }
    let list_node = binary_node_add(request, usync_node, "list");
    for jid in jids {
        let user_node = binary_node_add(request, list_node, "user");
        binary_node_add_jid_attribute(request, user_node, "jid", to_non_ad(jid));
        if want_info {
            let token, token_ok = signal_privacy_token(store, to_non_ad(jid));
            if token_ok && token.len > 0 {
                let token_node = binary_node_add(request, user_node, "tctoken");
                binary_node_set_content(request, token_node, token);
            }
        }
    }
    var response = BinaryNodeTree {};
    if !send_iq_and_wait(transport, session, pending, request, id,
                         response, 150000) {
        return results, false;
    }
    if iq_is_error(response) { return results, false; }
    let response_usync = node_child(response, 0, "usync");
    if response_usync < 0 { return results, false; }
    let response_list = node_child(response, response_usync, "list");
    if response_list < 0 { return results, false; }
    for child in node_children(response, response_list) {
        if node_tag(response, child) != "user" { continue; }
        let user, user_ok = parse_usync_user(response, child);
        if user_ok { results.push(user); }
    }
    return results, results.len > 0;
}

fn usync_find_user(users: UsyncUser[:], jid: JID) -> i64 {
    var index: i64 = 0;
    for user in users {
        if user.jid.user == jid.user && user.jid.server == jid.server {
            return index;
        }
        index += 1;
    }
    return -1;
}
