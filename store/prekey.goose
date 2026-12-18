namespace goose_wa;

fn store_prekey_count(store: SignalStore&) -> i64 {
    return store.prekeys.len;
}

fn store_ready_prekey_count(store: SignalStore&) -> i64 {
    var count: i64 = 0;
    for prekey in store.prekeys {
        if !prekey.uploaded { count += 1; }
    }
    return count;
}

fn store_uploaded_prekey_count(store: SignalStore&) -> i64 {
    return signal_uploaded_prekey_count(store);
}

fn store_generate_prekeys(store: SignalStore&, count: i64) -> i64, bool {
    return signal_generate_prekeys(store, count);
}

fn store_has_prekey(store: SignalStore&, prekey_id: u32) -> bool {
    for prekey in store.prekeys {
        if prekey.id == prekey_id { return true; }
    }
    return false;
}

fn store_delete_prekey(store: SignalStore&, prekey_id: u32) -> bool {
    if !store_has_prekey(store, prekey_id) { return false; }
    signal_remove_prekey(store, prekey_id);
    return true;
}

fn store_mark_prekey_uploaded(store: SignalStore&, prekey_id: u32)
    -> bool {
    for i in store.prekeys.len {
        if store.prekeys[i].id == prekey_id {
            store.prekeys[i].uploaded = true;
            return true;
        }
    }
    return false;
}

fn store_prune_uploaded_prekeys(store: SignalStore&) -> i64 {
    var kept:    OneTimePreKey[>..] = [];
    var removed: i64                = 0;
    for prekey in store.prekeys {
        if prekey.uploaded {
            removed += 1;
        } else {
            kept.push(prekey);
        }
    }
    if removed > 0 { store.prekeys = copy(kept); }
    return removed;
}

fn store_clear_prekeys(store: SignalStore&) -> i64 {
    let removed = store.prekeys.len;
    store.prekeys = [];
    return removed;
}
