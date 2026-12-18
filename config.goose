namespace goose_wa;

let GOOSE_WA_NAME = "goose-wa";
let GOOSE_WA_VERSION = "0.2.0-dev";
let GOOSE_WA_VERSION_MAJOR: i64 = 0;
let GOOSE_WA_VERSION_MINOR: i64 = 2;
let GOOSE_WA_VERSION_PATCH: i64 = 0;

let DEFAULT_IDENTITY_PATH = "goose-wa-device.bin";
let DEFAULT_STORE_SUFFIX = ".signal.bin";
let DEFAULT_HOST = "web.whatsapp.com";
let DEFAULT_WS_PATH = "/ws/chat";
let DEFAULT_PROXY_ENV = "https_proxy";
let DEFAULT_PAIRING_TIMEOUT_MS: i64 = 20000;
let DEFAULT_QR_REFRESH_MS:      i64 = 20000;
let DEFAULT_REQUEST_TIMEOUT_MS: i64 = 30000;
let DEFAULT_PREKEY_WANTED:      i64 = 50;
let DEFAULT_PREKEY_MIN:         i64 = 5;

struct Config {
    identity_path:           u8[..512] = DEFAULT_IDENTITY_PATH,
    store_suffix:            u8[..64]  = DEFAULT_STORE_SUFFIX,
    host:                    u8[..128] = DEFAULT_HOST,
    ws_path:                 u8[..128] = DEFAULT_WS_PATH,
    proxy_env:               u8[..64]  = DEFAULT_PROXY_ENV,
    pairing_timeout_ms:      i64       = DEFAULT_PAIRING_TIMEOUT_MS,
    qr_refresh_ms:           i64       = DEFAULT_QR_REFRESH_MS,
    request_timeout_ms:      i64       = DEFAULT_REQUEST_TIMEOUT_MS,
    prekey_wanted:           i64       = DEFAULT_PREKEY_WANTED,
    prekey_min:              i64       = DEFAULT_PREKEY_MIN,
    auto_reconnect:          bool      = true,
    auto_read_receipt:       bool      = false,
    auto_composing_presence: bool      = false,
    log_level:               LogLevel  = LogLevel.Off,
}

fn library_name() -> u8[:] {
    return GOOSE_WA_NAME;
}

fn library_version() -> u8[:] {
    return GOOSE_WA_VERSION;
}

fn default_config() -> Config {
    return Config {};
}

fn config_with_identity_path(identity_path: u8[:]) -> Config {
    var config = default_config();
    if identity_path.len > 0 {
        config.identity_path = identity_path;
    }
    return config;
}

fn config_normalize(config: Config) -> Config {
    var out = config;
    if out.identity_path.len == 0 {
        out.identity_path = DEFAULT_IDENTITY_PATH;
    }
    if out.store_suffix.len == 0 {
        out.store_suffix = DEFAULT_STORE_SUFFIX;
    }
    if out.host.len == 0 {
        out.host = DEFAULT_HOST;
    }
    if out.ws_path.len == 0 {
        out.ws_path = DEFAULT_WS_PATH;
    }
    if out.proxy_env.len == 0 {
        out.proxy_env = DEFAULT_PROXY_ENV;
    }
    if out.pairing_timeout_ms <= 0 {
        out.pairing_timeout_ms = DEFAULT_PAIRING_TIMEOUT_MS;
    }
    if out.qr_refresh_ms <= 0 {
        out.qr_refresh_ms = DEFAULT_QR_REFRESH_MS;
    }
    if out.request_timeout_ms <= 0 {
        out.request_timeout_ms = DEFAULT_REQUEST_TIMEOUT_MS;
    }
    if out.prekey_wanted <= 0 {
        out.prekey_wanted = DEFAULT_PREKEY_WANTED;
    }
    if out.prekey_min < 0 {
        out.prekey_min = DEFAULT_PREKEY_MIN;
    }
    if out.prekey_min > out.prekey_wanted {
        out.prekey_min = out.prekey_wanted;
    }
    return out;
}

fn config_is_valid(config: Config) -> bool {
    if config.identity_path.len == 0 { return false; }
    if config.store_suffix.len == 0 { return false; }
    if config.host.len == 0 { return false; }
    if config.ws_path.len == 0 { return false; }
    if config.proxy_env.len == 0 { return false; }
    if config.pairing_timeout_ms <= 0 { return false; }
    if config.qr_refresh_ms <= 0 { return false; }
    if config.request_timeout_ms <= 0 { return false; }
    if config.prekey_wanted <= 0 { return false; }
    if config.prekey_min < 0 { return false; }
    if config.prekey_min > config.prekey_wanted { return false; }
    return true;
}

fn config_store_path(config: Config) -> u8[>..] {
    var path: u8[>..] = [];
    path.append(config.identity_path);
    path.append(config.store_suffix);
    return path;
}

fn config_client_options(config: Config) -> ClientOptions {
    return ClientOptions {
        auto_reconnect:          config.auto_reconnect,
        auto_read_receipt:       config.auto_read_receipt,
        auto_composing_presence: config.auto_composing_presence,
    };
}
