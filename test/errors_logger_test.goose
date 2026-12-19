import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    let none = goose_wa::no_error();
    assert(goose_wa::error_is_none(none));
    assert(goose_wa::error_describe(none) == "[none]");
    assert(!goose_wa::log_wa_error(none));

    let timeout = goose_wa::wa_error(goose_wa::ErrorKind.Timeout,
                                     "message ack timed out");
    assert(goose_wa::error_is_kind(timeout, goose_wa::ErrorKind.Timeout));
    assert(goose_wa::error_is_retryable(timeout));
    assert(goose_wa::error_kind_name(timeout.kind) == "timeout");
    assert(goose_wa::error_kind_from_name("timeout") ==
           goose_wa::ErrorKind.Timeout);
    assert(goose_wa::error_kind_from_name("bogus") ==
           goose_wa::ErrorKind.Unknown);
    assert(goose_wa::error_describe(timeout) ==
           "[timeout] message ack timed out");

    let coded = goose_wa::wa_error_with_code(
        goose_wa::ErrorKind.Server, 515, "stream error");
    assert(coded.code == 515);
    assert(goose_wa::error_describe(coded) == "[server 515] stream error");
    assert(goose_wa::error_is_retryable(coded));

    assert(goose_wa::error_kind_from_message("") ==
           goose_wa::ErrorKind.None);
    assert(goose_wa::error_kind_from_message("client is not connected") ==
           goose_wa::ErrorKind.NotConnected);
    assert(goose_wa::error_kind_from_message("client is already paired") ==
           goose_wa::ErrorKind.AlreadyPaired);
    assert(goose_wa::error_kind_from_message("signal store is corrupt") ==
           goose_wa::ErrorKind.Store);
    assert(goose_wa::error_kind_from_message("websocket closed by server") ==
           goose_wa::ErrorKind.Transport);
    assert(goose_wa::error_kind_from_message("prekey bundle fetch failed") ==
           goose_wa::ErrorKind.Crypto);
    assert(goose_wa::error_kind_from_message("quoted stanza id is empty") ==
           goose_wa::ErrorKind.InvalidArgument);
    assert(goose_wa::error_kind_from_message("something odd") ==
           goose_wa::ErrorKind.Unknown);
    assert(goose_wa::error_message_contains("hello world", "o w"));
    assert(!goose_wa::error_message_contains("hello", "hello world"));

    assert(goose_wa::log_level_name(goose_wa::LogLevel.Warn) == "warn");
    assert(goose_wa::log_level_from_name("warning") ==
           goose_wa::LogLevel.Warn);
    assert(goose_wa::log_level_from_name("bogus") ==
           goose_wa::LogLevel.Off);
    assert(goose_wa::log_level_value(goose_wa::LogLevel.Debug) <
           goose_wa::log_level_value(goose_wa::LogLevel.Error));

    let quiet = goose_wa::default_logger();
    assert(quiet.min_level == goose_wa::LogLevel.Off);
    assert(!goose_wa::logger_should_log(quiet, goose_wa::LogLevel.Error));
    let loud = goose_wa::logger_with_level(goose_wa::LogLevel.Warn);
    assert(!goose_wa::logger_should_log(loud, goose_wa::LogLevel.Info));
    assert(goose_wa::logger_should_log(loud, goose_wa::LogLevel.Warn));
    assert(goose_wa::logger_should_log(loud, goose_wa::LogLevel.Error));
    assert(!goose_wa::logger_should_log(loud, goose_wa::LogLevel.Off));
    assert(goose_wa::log_format(loud, goose_wa::LogLevel.Warn, "careful") ==
           "[goose-wa warn] careful");

    assert(goose_wa::current_log_level() == goose_wa::LogLevel.Off);
    assert(!goose_wa::log_error("hidden"));
    goose_wa::set_log_level(goose_wa::LogLevel.Error);
    assert(goose_wa::current_log_level() == goose_wa::LogLevel.Error);
    assert(!goose_wa::log_info("hidden"));
    assert(goose_wa::log_error("shown"));
    assert(goose_wa::log_wa_error(timeout));

    var config = goose_wa::default_config();
    assert(config.log_level == goose_wa::LogLevel.Off);
    config.log_level = goose_wa::LogLevel.Warn;
    goose_wa::config_apply_logger(config);
    assert(goose_wa::current_log_level() == goose_wa::LogLevel.Warn);
    goose_wa::set_log_level(goose_wa::LogLevel.Off);
}
