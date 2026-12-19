namespace goose_wa;

fn wa_client_store_stats(client: WaClient&) -> StoreStats {
    return signal::store_stats(wa_client_store);
}

fn wa_client_backup(client: WaClient&, backup_path: u8[:]) -> bool {
    if !wa_client_active {
        wa_client_set_error(client, "client is not initialized");
        return false;
    }
    if !save_store_backup(backup_path, client.device, wa_client_store) {
        wa_client_set_error(client, "failed to write store backup");
        return false;
    }
    return true;
}

fn wa_client_restore_backup(client: WaClient&, backup_path: u8[:])
    -> bool {
    if client.state == ConnectionState.Connected ||
       client.state == ConnectionState.Pairing {
        wa_client_set_error(client, "disconnect before restoring backup");
        return false;
    }
    if !load_store_backup(backup_path, client.device, wa_client_store) {
        wa_client_set_error(client, "failed to load store backup");
        return false;
    }
    if !signal::save_device_identity(client.identity_path, client.device) {
        wa_client_set_error(client, "failed to save restored identity");
        return false;
    }
    if !wa_client_save_store(client) {
        wa_client_set_error(client, "failed to save restored store");
        return false;
    }
    client.state = ConnectionState.Disconnected;
    return true;
}

fn wa_client_clear_store(client: WaClient&) -> StoreStats, bool {
    if client.state == ConnectionState.Connected ||
       client.state == ConnectionState.Pairing {
        wa_client_set_error(client, "disconnect before clearing store");
        return signal::store_stats(wa_client_store), false;
    }
    let stats = signal::store_clear_all(wa_client_store);
    return stats, wa_client_save_store(client);
}
