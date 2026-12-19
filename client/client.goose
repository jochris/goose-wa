namespace goose_wa;

enum ConnectionState {
    Disconnected,
    Pairing,
    Connected,
    Closed,
}

struct ClientOptions {
    auto_reconnect:          bool = true,
    auto_read_receipt:       bool = false,
    auto_composing_presence: bool = false,
}

struct Client {
    options: ClientOptions,
    state:   ConnectionState,
    device:  DeviceStore,
}

fn new_client(options: ClientOptions) -> Client {
    return new_client_with_store(options, memory_device_store());
}

fn new_client_with_store(options: ClientOptions, device: DeviceStore) -> Client {
    return Client {
        options: options,
        state:   ConnectionState.Disconnected,
        device:  device,
    };
}

fn connection_state(client: Client) -> ConnectionState {
    return client.state;
}

fn client_options(client: Client) -> ClientOptions {
    return client.options;
}

fn device_store(client: Client) -> DeviceStore {
    return client.device;
}

fn set_connection_state(var client: Client, state: ConnectionState) {
    client.state = state;
}

var wa_client_transport:     Transport;
var wa_client_session:       NoiseSession;
var wa_client_pending_nodes: PendingNodes;
var wa_client_store:         SignalStore;
var wa_client_pairing:       PairingState;
var wa_client_active:        bool = false;

struct WaClient {
    options:       ClientOptions   = ClientOptions {},
    state:         ConnectionState = ConnectionState.Disconnected,
    identity_path: u8[..512]       = "",
    store_path:    u8[..512]       = "",
    device:        DeviceIdentity,
    ids:           RequestIds,
    pairing_code:  u8[..16]  = "",
    last_error:    u8[..256] = "",
}

fn new_wa_client(identity_path: u8[:]) -> WaClient, bool {
    return new_wa_client_with_options(identity_path, ClientOptions {});
}

fn new_wa_client_with_options(identity_path: u8[:],
                              options: ClientOptions) -> WaClient, bool {
    var client = WaClient { device: signal::empty_device_identity(), ids: RequestIds { prefix: "", counter: 0 } };
    client.options = options;
    if identity_path.len > 0 {
        client.identity_path = identity_path;
    } else {
        client.identity_path = DEFAULT_IDENTITY_PATH;
    }
    var store_path = config_store_path(
        config_with_identity_path(client.identity_path));
    client.store_path = store_path;
    var device, device_ok =
        signal::load_or_create_device_identity(client.identity_path);
    if !device_ok {
        client.last_error = "failed to load device identity";
        return client, false;
    }
    client.device = device;
    wa_client_session.error = [];
    wa_client_session.write_counter = 0;
    wa_client_session.read_counter = 0;
    wa_client_pending_nodes.bytes = [];
    wa_client_pending_nodes.starts = [];
    wa_client_pending_nodes.lengths = [];
    wa_client_pending_nodes.head = 0;
    wa_client_pairing.active = false;
    wa_client_active = true;
    if !signal::load_or_create_signal_store(client.store_path, wa_client_store) {
        client.last_error = "signal store is corrupt";
        return client, false;
    }
    client.ids = new_request_ids();
    return client, true;
}

fn wa_client_state(client: WaClient&) -> ConnectionState {
    return client.state;
}

fn wa_client_error(client: WaClient&) -> u8[>..] {
    if client.last_error.len > 0 {
        var out: u8[>..] = [];
        out.append(client.last_error);
        return out;
    }
    if wa_client_active {
        return copy(wa_client_session.error);
    }
    return [];
}

fn wa_client_is_paired(client: WaClient&) -> bool {
    return client.device.jid_user.len > 0;
}

fn wa_client_is_connected(client: WaClient&) -> bool {
    return client.state == ConnectionState.Connected;
}

fn wa_client_own_jid(client: WaClient&) -> JID {
    return JID {
        user:   client.device.jid_user,
        device: client.device.device_id,
        server: signal::SERVER_USER,
    };
}

fn wa_client_own_lid(client: WaClient&) -> JID {
    return JID {
        user:   client.device.lid_user,
        device: client.device.device_id,
        server: signal::SERVER_HIDDEN,
    };
}

fn wa_client_set_error(client: WaClient&, message: u8[:]) {
    client.last_error = message;
    if message.len > 0 {
        log_wa_error(wa_error_from_message(message));
    }
}

fn wa_client_set_wa_error(client: WaClient&, error: WaError) {
    client.last_error = error.message;
    log_wa_error(error);
}

fn wa_client_last_error(client: WaClient&) -> WaError {
    if client.last_error.len > 0 {
        return wa_error_from_message(client.last_error);
    }
    if wa_client_active && wa_client_session.error.len > 0 {
        return wa_error_from_message(wa_client_session.error);
    }
    return no_error();
}

fn wa_client_clear_error(client: WaClient&) {
    client.last_error = "";
}

fn wa_client_require_connected(client: WaClient&) -> bool {
    if client.state == ConnectionState.Connected && wa_client_active {
        return true;
    }
    wa_client_set_error(client, "client is not connected");
    return false;
}

fn wa_client_save_store(client: WaClient&) -> bool {
    if !wa_client_active { return false; }
    return signal::save_signal_store(client.store_path, wa_client_store);
}
