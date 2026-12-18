namespace goose_wa;

enum LogLevel {
    Debug,
    Info,
    Warn,
    Error,
    Off,
}

struct Logger {
    min_level: LogLevel = LogLevel.Off,
    prefix:    u8[..64] = "goose-wa",
}

var logger_state: Logger = Logger {};

fn log_level_value(level: LogLevel) -> i64 {
    return match level {
        Debug => 0,
        Info => 1,
        Warn => 2,
        Error => 3,
        _ => 4,
    };
}

fn log_level_name(level: LogLevel) -> u8[:] {
    return match level {
        Debug => "debug",
        Info => "info",
        Warn => "warn",
        Error => "error",
        _ => "off",
    };
}

fn log_level_from_name(name: u8[:]) -> LogLevel {
    if name == "debug" { return LogLevel.Debug; }
    if name == "info" { return LogLevel.Info; }
    if name == "warn" || name == "warning" { return LogLevel.Warn; }
    if name == "error" { return LogLevel.Error; }
    return LogLevel.Off;
}

fn default_logger() -> Logger {
    return Logger {};
}

fn logger_with_level(level: LogLevel) -> Logger {
    return Logger { min_level: level };
}

fn logger_should_log(logger: Logger, level: LogLevel) -> bool {
    if level == LogLevel.Off { return false; }
    return log_level_value(level) >= log_level_value(logger.min_level);
}

fn log_format(logger: Logger, level: LogLevel,
              message: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("[");
    if logger.prefix.len > 0 {
        out.append(logger.prefix);
        out.append(" ");
    }
    out.append(log_level_name(level));
    out.append("]");
    out.append(" ");
    out.append(message);
    return out;
}

fn set_logger(logger: Logger) {
    logger_state = logger;
}

fn set_log_level(level: LogLevel) {
    logger_state.min_level = level;
    if logger_state.prefix.len == 0 {
        logger_state.prefix = "goose-wa";
    }
}

fn current_logger() -> Logger {
    return logger_state;
}

fn current_log_level() -> LogLevel {
    return logger_state.min_level;
}

fn config_apply_logger(config: Config) {
    set_log_level(config.log_level);
}

fn log_line(level: LogLevel, message: u8[:]) -> bool {
    if !logger_should_log(logger_state, level) { return false; }
    print(log_format(logger_state, level, message));
    return true;
}

fn log_debug(message: u8[:]) -> bool {
    return log_line(LogLevel.Debug, message);
}

fn log_info(message: u8[:]) -> bool {
    return log_line(LogLevel.Info, message);
}

fn log_warn(message: u8[:]) -> bool {
    return log_line(LogLevel.Warn, message);
}

fn log_error(message: u8[:]) -> bool {
    return log_line(LogLevel.Error, message);
}

fn log_wa_error(error: WaError) -> bool {
    if error_is_none(error) { return false; }
    return log_error(error_describe(error));
}
