namespace goose_wa;

fn wa_client_joined_groups(client: WaClient&,
                           groups: JoinedGroup[>..]&) -> bool {
    if !wa_client_require_connected(client) { return false; }
    return get_joined_groups(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, groups);
}

fn wa_client_group_info(client: WaClient&, group: JID,
                        info: GroupInfo&) -> bool {
    if !wa_client_require_connected(client) { return false; }
    let ok = get_group_info(
        wa_client_transport, wa_client_session,
        wa_client_pending_nodes, client.ids, group, info);
    if ok { lid_pn_remember_group(wa_client_store, info); }
    return ok;
}

fn wa_client_resolve_lid(client: WaClient&, jid: JID) -> JID, bool {
    return resolve_lid_to_pn(wa_client_store, jid);
}

fn wa_client_resolve_pn(client: WaClient&, jid: JID) -> JID, bool {
    return resolve_pn_to_lid(wa_client_store, jid);
}
