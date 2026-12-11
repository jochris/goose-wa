namespace goose_wa;

fn codec_double_token_index(value: u8[:]) -> u8, u8, bool {
    if value == "active" { return 0, 1, true; }
    if value == "protocol" { return 0, 3, true; }
    if value == "reaction" { return 0, 4, true; }
    if value == "retry" { return 0, 11, true; }
    if value == "sender" { return 0, 37, true; }
    if value == "delete" { return 0, 82, true; }
    if value == "admin" { return 0, 86, true; }
    if value == "connected" { return 0, 87, true; }
    if value == "invite" { return 0, 97, true; }
    if value == "relay" { return 0, 117, true; }
    if value == "subject" { return 0, 127, true; }
    if value == "timestamp" { return 0, 154, true; }
    if value == "creator" { return 0, 166, true; }
    if value == "group" { return 0, 170, true; }
    if value == "online" { return 0, 177, true; }
    if value == "blocklist" { return 0, 217, true; }
    if value == "body" { return 1, 117, true; }
    if value == "poll" { return 1, 161, true; }
    if value == "height" { return 1, 176, true; }
    if value == "order" { return 1, 179, true; }
    if value == "ephemeral" { return 1, 200, true; }
    if value == "size" { return 1, 198, true; }
    if value == "action" { return 1, 211, true; }
    if value == "width" { return 1, 213, true; }
    if value == "mute" { return 2, 29, true; }
    if value == "biz" { return 2, 84, true; }
    if value == "product" { return 2, 165, true; }
    if value == "modify" { return 3, 219, true; }
    return 0, 0, false;
}

fn codec_double_token_value(page: u8, index: u8) -> u8[:], bool {
    if page == 0 && index == 1 { return "active", true; }
    if page == 0 && index == 3 { return "protocol", true; }
    if page == 0 && index == 4 { return "reaction", true; }
    if page == 0 && index == 11 { return "retry", true; }
    if page == 0 && index == 37 { return "sender", true; }
    if page == 0 && index == 82 { return "delete", true; }
    if page == 0 && index == 86 { return "admin", true; }
    if page == 0 && index == 87 { return "connected", true; }
    if page == 0 && index == 97 { return "invite", true; }
    if page == 0 && index == 117 { return "relay", true; }
    if page == 0 && index == 127 { return "subject", true; }
    if page == 0 && index == 154 { return "timestamp", true; }
    if page == 0 && index == 166 { return "creator", true; }
    if page == 0 && index == 170 { return "group", true; }
    if page == 0 && index == 177 { return "online", true; }
    if page == 0 && index == 217 { return "blocklist", true; }
    if page == 1 && index == 117 { return "body", true; }
    if page == 1 && index == 161 { return "poll", true; }
    if page == 1 && index == 176 { return "height", true; }
    if page == 1 && index == 179 { return "order", true; }
    if page == 1 && index == 198 { return "size", true; }
    if page == 1 && index == 200 { return "ephemeral", true; }
    if page == 1 && index == 211 { return "action", true; }
    if page == 1 && index == 213 { return "width", true; }
    if page == 2 && index == 29 { return "mute", true; }
    if page == 2 && index == 84 { return "biz", true; }
    if page == 2 && index == 165 { return "product", true; }
    if page == 3 && index == 219 { return "modify", true; }
    return "", false;
}
