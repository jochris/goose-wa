import os;

namespace goose_wa;

fn store_backup_bundle(identity_bytes: u8[:], signal_bytes: u8[:])
    -> u8[>..], bool {
    if identity_bytes.len == 0 || signal_bytes.len == 0 {
        return [], false;
    }
    var payload: u8[>..] = [];
    signal::store_push_u32(payload, identity_bytes.len as u32);
    payload.append(identity_bytes);
    signal::store_push_u32(payload, signal_bytes.len as u32);
    payload.append(signal_bytes);
    let checksum, checksum_ok = signal::sha256(payload);
    if !checksum_ok { return [], false; }
    var out: u8[>..] = [];
    out.append("GWBAK");
    out.push(1);
    out.append(payload);
    out.append(checksum);
    return out, true;
}

fn store_backup_bytes(device: DeviceIdentity, store: SignalStore&)
    -> u8[>..], bool {
    return store_backup_bundle(
        signal::device_identity_bytes(device), signal::signal_store_bytes(store));
}

fn store_backup_unbundle(data: u8[:], identity_bytes: u8[>..]&,
                         signal_bytes: u8[>..]&) -> bool {
    if data.len < 5 + 1 + 4 + 4 + 32 { return false; }
    if data[..5] != "GWBAK" || data[5] != 1 { return false; }
    let payload = data[6..data.len - 32];
    let checksum, checksum_ok = signal::sha256(payload);
    if !checksum_ok || checksum != data[data.len - 32..] {
        return false;
    }
    var reader = StoreReader { data: [], cursor: 0, ok: true };
    reader.data.append(payload);
    let identity_len = signal::store_read_u32(reader) as i64;
    if !reader.ok || identity_len <= 0 ||
       identity_len > payload.len {
        return false;
    }
    let identity = signal::store_read_bytes(reader, identity_len);
    let signal_len = signal::store_read_u32(reader) as i64;
    if !reader.ok || signal_len <= 0 || signal_len > payload.len {
        return false;
    }
    let signal = signal::store_read_bytes(reader, signal_len);
    if !reader.ok || reader.cursor != payload.len { return false; }
    identity_bytes = [];
    identity_bytes.append(identity);
    signal_bytes = [];
    signal_bytes.append(signal);
    return true;
}

fn store_backup_from_bytes(data: u8[:], device: DeviceIdentity&,
                           store: SignalStore&) -> bool {
    var identity_bytes: u8[>..] = [];
    var signal_bytes:   u8[>..] = [];
    if !store_backup_unbundle(data, identity_bytes, signal_bytes) {
        return false;
    }
    let restored_device, device_ok =
        signal::device_identity_from_bytes(identity_bytes);
    if !device_ok { return false; }
    var restored_store = SignalStore {};
    if !signal::signal_store_from_bytes(signal_bytes, restored_store) {
        return false;
    }
    device = restored_device;
    store.sessions = copy(restored_store.sessions);
    store.prekeys = copy(restored_store.prekeys);
    store.privacy_tokens = copy(restored_store.privacy_tokens);
    store.sender_keys = copy(restored_store.sender_keys);
    store.lid_mappings = copy(restored_store.lid_mappings);
    store.next_prekey_id = restored_store.next_prekey_id;
    return true;
}

fn save_store_backup(path: u8[:], device: DeviceIdentity,
                     store: SignalStore&) -> bool {
    let bytes, bytes_ok = store_backup_bytes(device, store);
    if !bytes_ok { return false; }
    return write_file_atomic(path, bytes);
}

fn load_store_backup(path: u8[:], device: DeviceIdentity&,
                     store: SignalStore&) -> bool {
    var data: u8[>..] = [];
    if !read_file(path, data) { return false; }
    return store_backup_from_bytes(data, device, store);
}

fn backup_store_files(identity_path: u8[:], store_path: u8[:],
                      backup_path: u8[:]) -> bool {
    var identity_bytes: u8[>..] = [];
    if !read_file(identity_path, identity_bytes) { return false; }
    var signal_bytes: u8[>..] = [];
    if !read_file(store_path, signal_bytes) {
        var empty_store = SignalStore {};
        signal_bytes.append(signal::signal_store_bytes(empty_store));
    }
    let bytes, bytes_ok =
        store_backup_bundle(identity_bytes, signal_bytes);
    if !bytes_ok { return false; }
    return write_file_atomic(backup_path, bytes);
}

fn restore_store_backup(backup_path: u8[:], identity_path: u8[:],
                        store_path: u8[:]) -> bool {
    var data: u8[>..] = [];
    if !read_file(backup_path, data) { return false; }
    var identity_bytes: u8[>..] = [];
    var signal_bytes:   u8[>..] = [];
    if !store_backup_unbundle(data, identity_bytes, signal_bytes) {
        return false;
    }
    let device, device_ok = signal::device_identity_from_bytes(identity_bytes);
    if !device_ok { return false; }
    var store = SignalStore {};
    if !signal::signal_store_from_bytes(signal_bytes, store) { return false; }
    if !write_file_atomic(identity_path, identity_bytes) {
        return false;
    }
    return write_file_atomic(store_path, signal_bytes);
}
