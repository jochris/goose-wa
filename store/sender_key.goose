namespace goose_wa;

fn store_sender_key_count(store: SignalStore&) -> i64 {
    return store.sender_keys.len;
}

fn store_has_sender_key(store: SignalStore&, group: u8[:],
                        sender: JID) -> bool {
    return sender_key_record_index(store, group, sender) >= 0;
}

fn store_delete_sender_key(store: SignalStore&, group: u8[:],
                           sender: JID) -> bool {
    let address = signal_address_user(sender);
    var kept: SenderKeyRecord[>..] = [];
    var removed = false;
    for record in store.sender_keys {
        if record.group == group &&
           record.sender_address == address &&
           record.sender_device == sender.device {
            removed = true;
        } else {
            kept.push(record);
        }
    }
    if removed { store.sender_keys = copy(kept); }
    return removed;
}

fn store_clear_sender_keys_for_group(store: SignalStore&,
                                     group: u8[:]) -> i64 {
    var kept:    SenderKeyRecord[>..] = [];
    var removed: i64                  = 0;
    for record in store.sender_keys {
        if record.group == group {
            removed += 1;
        } else {
            kept.push(record);
        }
    }
    if removed > 0 { store.sender_keys = copy(kept); }
    return removed;
}

fn store_clear_sender_keys(store: SignalStore&) -> i64 {
    let removed = store.sender_keys.len;
    store.sender_keys = [];
    return removed;
}
