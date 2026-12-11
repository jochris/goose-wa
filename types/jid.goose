import std;

namespace goose_wa;

let SERVER_USER = "s.whatsapp.net";
let SERVER_LEGACY_USER = "c.us";
let SERVER_HIDDEN = "lid";
let SERVER_GROUP = "g.us";
let SERVER_BROADCAST = "broadcast";
let SERVER_NEWSLETTER = "newsletter";
let SERVER_HOSTED = "hosted";
let SERVER_HOSTED_LID = "hosted.lid";
let SERVER_MESSENGER = "msgr";
let SERVER_INTEROP = "interop";
let AGENT_USER:       u8 = 0;
let AGENT_LID:        u8 = 1;
let AGENT_HOSTED:     u8 = 128;
let AGENT_HOSTED_LID: u8 = 129;

struct JID {
    user:       u8[..64],
    raw_agent:  u8  = 0,
    device:     u16 = 0,
    integrator: u16 = 0,
    server:     u8[..64],
}

fn new_user_jid(phone: u8[:]) -> JID {
    return JID { user: phone, server: SERVER_USER };
}

fn new_jid(user: u8[:], server: u8[:]) -> JID {
    return JID { user: user, server: server };
}

fn new_group_jid(id: u8[:]) -> JID {
    return new_jid(id, SERVER_GROUP);
}

fn new_ad_jid(user: u8[:], agent: u8, device: u8) -> JID {
    let server = match agent {
        AGENT_LID => SERVER_HIDDEN,
        AGENT_HOSTED => SERVER_HOSTED,
        AGENT_HOSTED_LID => SERVER_HOSTED_LID,
        _ => SERVER_USER,
    };
    let raw_agent = if agent == AGENT_LID || agent == AGENT_HOSTED ||
                       agent == AGENT_HOSTED_LID {
        AGENT_USER
    } else {
        agent
    };
    return JID {
        user:      user,
        raw_agent: raw_agent,
        device:    device,
        server:    server,
    };
}

fn with_device(jid: JID, device: u16) -> JID {
    return JID {
        user:       jid.user,
        raw_agent:  jid.raw_agent,
        device:     device,
        integrator: jid.integrator,
        server:     jid.server,
    };
}

fn parse_jid(value: u8[:]) -> JID, bool {
    let at = find(value, "@");
    if at < 0 { return new_jid("", value), true; }
    if find(value[at + 1..], "@") >= 0 { return JID { .. }, false; }

    let encoded_user = value[..at];
    let server = value[at + 1..];
    if server.len == 0 { return JID { .. }, false; }

    let dot = find(encoded_user, ".");
    if dot >= 0 {
        if dot == 0 || dot + 1 >= encoded_user.len ||
           find(encoded_user[dot + 1..], ".") >= 0 {
            return JID { .. }, false;
        }
        let ad = encoded_user[dot + 1..];
        let colon = find(ad, ":");
        if colon >= 0 && find(ad[colon + 1..], ":") >= 0 {
            return JID { .. }, false;
        }
        let agent_text = if colon < 0 { ad } else { ad[..colon] };
        let agent, agent_ok = parse_int(agent_text);
        if !agent_ok || agent < 0 || agent > 255 {
            return JID { .. }, false;
        }
        var device: i64 = 0;
        if colon >= 0 {
            let parsed_device, device_ok = parse_int(ad[colon + 1..]);
            if !device_ok || parsed_device < 0 || parsed_device > 65535 {
                return JID { .. }, false;
            }
            device = parsed_device;
        }
        return JID {
            user:      encoded_user[..dot],
            raw_agent: agent as u8,
            device:    device as u16,
            server:    server,
        }, true;
    }

    let colon = find(encoded_user, ":");
    if colon >= 0 {
        if colon == 0 || find(encoded_user[colon + 1..], ":") >= 0 {
            return JID { .. }, false;
        }
        let parsed_device, device_ok = parse_int(encoded_user[colon + 1..]);
        if !device_ok || parsed_device < 0 || parsed_device > 65535 {
            return JID { .. }, false;
        }
        return JID {
            user:   encoded_user[..colon],
            device: parsed_device as u16,
            server: server,
        }, true;
    }

    return JID { user: encoded_user, server: server }, true;
}

fn actual_agent(jid: JID) -> u8 {
    if jid.server == SERVER_USER { return AGENT_USER; }
    if jid.server == SERVER_HIDDEN { return AGENT_LID; }
    if jid.server == SERVER_HOSTED { return AGENT_HOSTED; }
    if jid.server == SERVER_HOSTED_LID { return AGENT_HOSTED_LID; }
    return jid.raw_agent;
}

fn to_non_ad(jid: JID) -> JID {
    return JID {
        user:       jid.user,
        integrator: jid.integrator,
        server:     jid.server,
    };
}

fn jid_string(jid: JID) -> u8[>..] {
    var out: u8[>..] = [];
    if jid.server.len == 0 { return out; }
    if jid.raw_agent > 0 {
        out.append(jid.user);
        out.push('.');
        format_uint(out, jid.raw_agent);
        out.push(':');
        format_uint(out, jid.device);
        out.push('@');
        out.append(jid.server);
    } else if jid.device > 0 {
        out.append(jid.user);
        out.push(':');
        format_uint(out, jid.device);
        out.push('@');
        out.append(jid.server);
    } else if jid.user.len > 0 {
        out.append(jid.user);
        out.push('@');
        out.append(jid.server);
    } else {
        out.append(jid.server);
    }
    return out;
}

fn ad_string(jid: JID) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(jid.user);
    out.push('.');
    format_uint(out, jid.raw_agent);
    out.push(':');
    format_uint(out, jid.device);
    out.push('@');
    out.append(jid.server);
    return out;
}

fn signal_address_user(jid: JID) -> u8[>..] {
    let agent = actual_agent(jid);
    if agent == AGENT_USER { return jid.user; }
    var out: u8[>..] = [];
    out.append(jid.user);
    out.push('_');
    format_uint(out, agent);
    return out;
}

fn is_empty(jid: JID) -> bool {
    return jid.server.len == 0;
}

fn is_broadcast_list(jid: JID) -> bool {
    return jid.server == SERVER_BROADCAST && jid.user != "status";
}
