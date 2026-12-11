namespace goose_wa;

enum ConnectionState {
    Disconnected,
    Pairing,
    Connected,
    Closed,
}

struct ClientOptions {
    auto_reconnect: bool = true,
    auto_read_receipt: bool = false,
    auto_composing_presence: bool = false,
}

struct Client {
    options: ClientOptions,
    state: ConnectionState,
    device: DeviceStore,
}

fn new_client(options: ClientOptions) -> Client {
    return new_client_with_store(options, memory_device_store());
}

fn new_client_with_store(options: ClientOptions, device: DeviceStore) -> Client {
    return Client {
        options: options,
        state: ConnectionState.Disconnected,
        device: device,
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
