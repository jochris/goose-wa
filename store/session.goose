namespace goose_wa;

struct StoreStats {
    sessions:         i64,
    prekeys:          i64,
    uploaded_prekeys: i64,
    sender_keys:      i64,
    lid_mappings:     i64,
    privacy_tokens:   i64,
}

fn store_stats(store: SignalStore&) -> StoreStats {
    return StoreStats {
        sessions:         store.sessions.len,
        prekeys:          store.prekeys.len,
        uploaded_prekeys: signal_uploaded_prekey_count(store),
        sender_keys:      store.sender_keys.len,
        lid_mappings:     store.lid_mappings.len,
        privacy_tokens:   store.privacy_tokens.len,
    };
}

fn store_session_count(store: SignalStore&) -> i64 {
    return store.sessions.len;
}

fn store_has_session(store: SignalStore&, jid: JID) -> bool {
    return signal_has_session(store, jid);
}

fn store_delete_session(store: SignalStore&, jid: JID) -> bool {
    let address = signal_address_user(jid);
    var kept: SignalSession[>..] = [];
    var removed = false;
    for session in store.sessions {
        if session.address == address && session.device == jid.device {
            removed = true;
        } else {
            kept.push(session);
        }
    }
    if removed { store.sessions = copy(kept); }
    return removed;
}

fn store_delete_sessions_for_user(store: SignalStore&, jid: JID) -> i64 {
    let address = signal_address_user(jid);
    var kept:    SignalSession[>..] = [];
    var removed: i64                = 0;
    for session in store.sessions {
        if session.address == address {
            removed += 1;
        } else {
            kept.push(session);
        }
    }
    if removed > 0 { store.sessions = copy(kept); }
    return removed;
}

fn store_prune_unestablished_sessions(store: SignalStore&) -> i64 {
    var kept:    SignalSession[>..] = [];
    var removed: i64                = 0;
    for session in store.sessions {
        if session.established {
            kept.push(session);
        } else {
            removed += 1;
        }
    }
    if removed > 0 { store.sessions = copy(kept); }
    return removed;
}

fn store_clear_sessions(store: SignalStore&) -> i64 {
    let removed = store.sessions.len;
    store.sessions = [];
    return removed;
}

fn store_clear_all(store: SignalStore&) -> StoreStats {
    let stats = store_stats(store);
    store.sessions = [];
    store.prekeys = [];
    store.privacy_tokens = [];
    store.sender_keys = [];
    store.lid_mappings = [];
    return stats;
}
