import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    assert(goose_wa::library_name() == "goose-wa");
    assert(goose_wa::library_version() == goose_wa::GOOSE_WA_VERSION);
    assert(goose_wa::GOOSE_WA_VERSION_MAJOR == 0);
    assert(goose_wa::GOOSE_WA_VERSION_MINOR == 2);
    assert(goose_wa::GOOSE_WA_VERSION_PATCH == 0);

    let config = goose_wa::default_config();
    assert(goose_wa::config_is_valid(config));
    assert(config.identity_path == goose_wa::DEFAULT_IDENTITY_PATH);
    assert(config.host == goose_wa::DEFAULT_HOST);
    assert(config.ws_path == goose_wa::DEFAULT_WS_PATH);
    assert(config.pairing_timeout_ms ==
           goose_wa::DEFAULT_PAIRING_TIMEOUT_MS);
    assert(config.prekey_wanted == goose_wa::DEFAULT_PREKEY_WANTED);
    assert(config.prekey_min == goose_wa::DEFAULT_PREKEY_MIN);
    assert(config.auto_reconnect);
    assert(!config.auto_read_receipt);
    assert(goose_wa::config_store_path(config) ==
           "goose-wa-device.bin.signal.bin");

    let custom = goose_wa::config_with_identity_path("bot.bin");
    assert(custom.identity_path == "bot.bin");
    assert(goose_wa::config_store_path(custom) == "bot.bin.signal.bin");
    let fallback = goose_wa::config_with_identity_path("");
    assert(fallback.identity_path == goose_wa::DEFAULT_IDENTITY_PATH);

    var broken = goose_wa::Config {};
    broken.identity_path = "";
    broken.host = "";
    broken.pairing_timeout_ms = 0;
    broken.prekey_wanted = 10;
    broken.prekey_min = 99;
    assert(!goose_wa::config_is_valid(broken));
    let fixed = goose_wa::config_normalize(broken);
    assert(goose_wa::config_is_valid(fixed));
    assert(fixed.identity_path == goose_wa::DEFAULT_IDENTITY_PATH);
    assert(fixed.host == goose_wa::DEFAULT_HOST);
    assert(fixed.pairing_timeout_ms ==
           goose_wa::DEFAULT_PAIRING_TIMEOUT_MS);
    assert(fixed.prekey_min == fixed.prekey_wanted);

    var tuned = goose_wa::default_config();
    tuned.auto_reconnect = false;
    tuned.auto_read_receipt = true;
    tuned.auto_composing_presence = true;
    let options = goose_wa::config_client_options(tuned);
    assert(!options.auto_reconnect);
    assert(options.auto_read_receipt);
    assert(options.auto_composing_presence);
}
