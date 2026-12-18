namespace goose_wa;

fn store_lid_mapping_count(store: SignalStore&) -> i64 {
    return store.lid_mappings.len;
}

fn store_remember_lid_pn(store: SignalStore&, lid: JID, pn: JID) -> bool {
    return lid_pn_remember(store, lid, pn);
}

fn store_forget_lid(store: SignalStore&, lid: JID) -> bool {
    if !is_lid_jid(lid) { return false; }
    var kept: LidPnMapping[>..] = [];
    var removed = false;
    for mapping in store.lid_mappings {
        if mapping.lid == lid.user {
            removed = true;
        } else {
            kept.push(mapping);
        }
    }
    if removed { store.lid_mappings = copy(kept); }
    return removed;
}

fn store_forget_pn(store: SignalStore&, pn: JID) -> bool {
    if !is_pn_jid(pn) { return false; }
    var kept: LidPnMapping[>..] = [];
    var removed = false;
    for mapping in store.lid_mappings {
        if mapping.pn == pn.user {
            removed = true;
        } else {
            kept.push(mapping);
        }
    }
    if removed { store.lid_mappings = copy(kept); }
    return removed;
}

fn store_clear_lid_mappings(store: SignalStore&) -> i64 {
    let removed = store.lid_mappings.len;
    store.lid_mappings = [];
    return removed;
}
