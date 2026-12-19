namespace goose_wa;

fn is_lid_jid(jid: JID) -> bool {
    return jid.user.len > 0 &&
           (jid.server == signal::SERVER_HIDDEN || jid.server == signal::SERVER_HOSTED_LID);
}

fn is_pn_jid(jid: JID) -> bool {
    return jid.user.len > 0 &&
           (jid.server == signal::SERVER_USER || jid.server == signal::SERVER_LEGACY_USER ||
            jid.server == signal::SERVER_HOSTED);
}

fn lid_pn_remember(store: SignalStore&, lid: JID, pn: JID) -> bool {
    if !is_lid_jid(lid) || !is_pn_jid(pn) { return false; }
    if lid.user.len > 64 || pn.user.len > 64 { return false; }
    for i in store.lid_mappings.len {
        if store.lid_mappings[i].lid == lid.user {
            if store.lid_mappings[i].pn == pn.user { return false; }
            store.lid_mappings[i].pn = pn.user;
            return true;
        }
        if store.lid_mappings[i].pn == pn.user {
            store.lid_mappings[i].lid = lid.user;
            return true;
        }
    }
    store.lid_mappings.push(LidPnMapping { lid: lid.user, pn: pn.user });
    return true;
}

fn lid_pn_remember_pair(store: SignalStore&, a: JID, b: JID) -> bool {
    if is_lid_jid(a) && is_pn_jid(b) {
        return lid_pn_remember(store, a, b);
    }
    if is_pn_jid(a) && is_lid_jid(b) {
        return lid_pn_remember(store, b, a);
    }
    return false;
}

fn resolve_lid_to_pn(store: SignalStore&, jid: JID) -> JID, bool {
    if is_pn_jid(jid) { return jid, true; }
    if !is_lid_jid(jid) { return JID { .. }, false; }
    for mapping in store.lid_mappings {
        if mapping.lid == jid.user {
            return signal::with_device(signal::new_user_jid(mapping.pn), jid.device), true;
        }
    }
    return JID { .. }, false;
}

fn resolve_pn_to_lid(store: SignalStore&, jid: JID) -> JID, bool {
    if is_lid_jid(jid) { return jid, true; }
    if !is_pn_jid(jid) { return JID { .. }, false; }
    for mapping in store.lid_mappings {
        if mapping.pn == jid.user {
            return signal::with_device(signal::new_jid(mapping.lid, signal::SERVER_HIDDEN),
                               jid.device), true;
        }
    }
    return JID { .. }, false;
}

fn lid_pn_harvest_pair(store: SignalStore&, tree: BinaryNodeTree&,
                       node: i64, key_a: u8[:], key_b: u8[:]) -> i64 {
    let a, a_ok = jid_from_node(tree, node, key_a);
    if !a_ok { return 0; }
    let b, b_ok = jid_from_node(tree, node, key_b);
    if !b_ok { return 0; }
    return if lid_pn_remember_pair(store, a, b) { 1 } else { 0 };
}

fn lid_pn_harvest_node(store: SignalStore&, tree: BinaryNodeTree&,
                       node: i64) -> i64 {
    var learned: i64 = 0;
    learned += lid_pn_harvest_pair(store, tree, node, "from", "sender_lid");
    learned += lid_pn_harvest_pair(store, tree, node, "from", "sender_pn");
    learned += lid_pn_harvest_pair(
        store, tree, node, "participant", "participant_lid");
    learned += lid_pn_harvest_pair(
        store, tree, node, "participant", "participant_pn");
    learned += lid_pn_harvest_pair(
        store, tree, node, "recipient", "recipient_lid");
    learned += lid_pn_harvest_pair(
        store, tree, node, "recipient", "recipient_pn");
    learned += lid_pn_harvest_pair(
        store, tree, node, "jid", "phone_number");
    learned += lid_pn_harvest_pair(store, tree, node, "jid", "lid");
    return learned;
}

fn lid_pn_remember_group(store: SignalStore&, info: GroupInfo&) -> i64 {
    var learned: i64 = 0;
    for p in info.participants.len {
        if p < info.alternates.len &&
           lid_pn_remember_pair(
               store, info.participants[p], info.alternates[p]) {
               learned += 1;
           }
    }
    return learned;
}

fn lid_pn_remember_usync(store: SignalStore&, users: UsyncUser[:]) -> i64 {
    var learned: i64 = 0;
    for user in users {
        if user.has_lid && lid_pn_remember_pair(store, user.jid, user.lid) {
            learned += 1;
        }
    }
    return learned;
}

fn lid_pn_remember_own(store: SignalStore&, device: DeviceIdentity)
    -> bool {
    if device.jid_user.len == 0 || device.lid_user.len == 0 {
        return false;
    }
    return lid_pn_remember(
        store, signal::new_jid(device.lid_user, signal::SERVER_HIDDEN),
        signal::new_user_jid(device.jid_user));
}
