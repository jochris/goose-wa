import os;
import std;

namespace goose_wa;

struct QuotedMessage {
    stanza_id:   u8[..128] = "",
    participant: JID       = JID { .. },
    remote_jid:  JID       = JID { .. },
    text:        u8[..512] = "",
}

struct ReactionInfo {
    target_id:          u8[..128] = "",
    target_chat:        JID       = JID { .. },
    target_participant: JID       = JID { .. },
    from_me:            bool      = false,
    timestamp_ms:       i64       = 0,
    text:               u8[..64]  = "",
}

fn quoted_text_message(stanza_id: u8[:], participant: JID,
                       text: u8[:]) -> QuotedMessage {
    return QuotedMessage {
        stanza_id:  stanza_id, participant: participant,
        remote_jid: JID { .. },
        text:       if text.len <= 512 { text } else { text[..512] },
    };
}

fn wa_context_info_bytes(quoted: QuotedMessage) -> u8[>..] {
    var context: u8[>..] = [];
    signal::proto_field_bytes(context, 1, quoted.stanza_id);
    if quoted.participant.user.len > 0 {
        signal::proto_field_bytes(
            context, 2, signal::jid_string(signal::to_non_ad(quoted.participant)));
    }
    signal::proto_field_bytes(context, 3, signal::wa_text_message_bytes(quoted.text));
    if quoted.remote_jid.user.len > 0 {
        signal::proto_field_bytes(
            context, 4, signal::jid_string(signal::to_non_ad(quoted.remote_jid)));
    }
    return context;
}

fn wa_quoted_text_message_bytes(text: u8[:],
                                quoted: QuotedMessage) -> u8[>..] {
    var extended: u8[>..] = [];
    signal::proto_field_bytes(extended, 1, text);
    signal::proto_field_bytes(extended, 17, wa_context_info_bytes(quoted));
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 6, extended);
    return out;
}

fn wa_message_key_bytes(chat: JID, sender: JID, from_me: bool,
                        target_id: u8[:]) -> u8[>..] {
    var key: u8[>..] = [];
    signal::proto_field_bytes(key, 1, signal::jid_string(signal::to_non_ad(chat)));
    signal::proto_field_varint(key, 2, if from_me { 1 } else { 0 });
    signal::proto_field_bytes(key, 3, target_id);
    if chat.server == signal::SERVER_GROUP && sender.user.len > 0 {
        signal::proto_field_bytes(key, 4, signal::jid_string(signal::to_non_ad(sender)));
    }
    return key;
}

fn wa_reaction_message_bytes(chat: JID, sender: JID, from_me: bool,
                             target_id: u8[:], reaction: u8[:],
                             timestamp_ms: i64) -> u8[>..] {
    var body: u8[>..] = [];
    signal::proto_field_bytes(
        body, 1, wa_message_key_bytes(chat, sender, from_me, target_id));
    signal::proto_field_bytes(body, 2, reaction);
    var stamp = timestamp_ms;
    if stamp <= 0 { stamp = time_ns() / 1000000; }
    signal::proto_field_varint(body, 4, stamp as u64);
    var out: u8[>..] = [];
    signal::proto_field_bytes(out, 46, body);
    return out;
}

fn parse_jid_field(data: u8[:], wanted: i64, out: JID&) -> bool {
    let value, value_ok = proto_bytes_field(data, wanted);
    if !value_ok || value.len == 0 || value.len > 128 { return false; }
    let parsed, parsed_ok = signal::parse_jid(value);
    if !parsed_ok { return false; }
    out = parsed;
    return true;
}

fn parse_quoted_info(data: u8[:], quoted: QuotedMessage&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let extended, extended_ok = proto_bytes_field(current, 6);
    if !extended_ok { return false; }
    let context, context_ok = proto_bytes_field(extended, 17);
    if !context_ok { return false; }
    let stanza_id, stanza_ok = proto_bytes_field(context, 1);
    if !stanza_ok || stanza_id.len == 0 || stanza_id.len > 128 {
        return false;
    }
    quoted.stanza_id = stanza_id;
    var participant = JID { .. };
    if parse_jid_field(context, 2, participant) {
        quoted.participant = participant;
    }
    var remote_jid = JID { .. };
    if parse_jid_field(context, 4, remote_jid) {
        quoted.remote_jid = remote_jid;
    }
    let quoted_bytes, quoted_ok = proto_bytes_field(context, 3);
    if quoted_ok {
        let text, text_ok = signal::wa_parse_text_message(quoted_bytes);
        if text_ok && text.len <= 512 { quoted.text = text; }
    }
    return true;
}

fn parse_reaction_info(data: u8[:], reaction: ReactionInfo&) -> bool {
    let current, unwrap_ok = unwrap_wa_message(data);
    if !unwrap_ok { return false; }
    let body, body_ok = proto_bytes_field(current, 46);
    if !body_ok { return false; }
    let key, key_ok = proto_bytes_field(body, 1);
    if !key_ok { return false; }
    let target_id, target_ok = proto_bytes_field(key, 3);
    if !target_ok || target_id.len == 0 || target_id.len > 128 {
        return false;
    }
    reaction.target_id = target_id;
    var chat = JID { .. };
    if parse_jid_field(key, 1, chat) { reaction.target_chat = chat; }
    let from_me, from_me_ok = signal::proto_find_varint(key, 2);
    reaction.from_me = from_me_ok && from_me != 0;
    var participant = JID { .. };
    if parse_jid_field(key, 4, participant) {
        reaction.target_participant = participant;
    }
    let text, text_ok = proto_bytes_field(body, 2);
    if text_ok && text.len <= 64 { reaction.text = text; }
    let stamp, stamp_ok = signal::proto_find_varint(body, 4);
    if stamp_ok { reaction.timestamp_ms = stamp as i64; }
    return true;
}

fn resolve_dm_chat(transport: Transport&, session: NoiseSession&,
                   pending: PendingNodes&, ids: RequestIds&,
                   store: SignalStore&, recipient_phone: u8[:])
    -> JID {
    let recipient_pn = signal::new_user_jid(recipient_phone);
    let info_users, info_ok = usync_users(
        transport, session, pending, ids, [recipient_pn], true, store);
    if info_ok {
        let info_index = usync_find_user(info_users, recipient_pn);
        if info_index >= 0 && info_users[info_index].has_lid {
            return signal::to_non_ad(info_users[info_index].lid);
        }
    }
    return recipient_pn;
}

fn send_quoted_text_message(transport: Transport&,
                            session:    NoiseSession&,
                            pending:    PendingNodes&, ids: RequestIds&,
                            device:     DeviceIdentity, store: SignalStore&,
                            store_path: u8[:], recipient_phone: u8[:],
                            text: u8[:], quoted: QuotedMessage)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("quote");
    if quoted.stanza_id.len == 0 {
        noise_set_error(session, "quoted stanza id is empty");
        return result, false;
    }
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone, wa_quoted_text_message_bytes(text, quoted),
        "text", "", result);
    return result, sent;
}

fn send_group_quoted_text_message(transport: Transport&,
                                  session:    NoiseSession&,
                                  pending:    PendingNodes&,
                                  ids:        RequestIds&,
                                  device:     DeviceIdentity,
                                  store:      SignalStore&,
                                  store_path: u8[:], group: JID,
                                  text: u8[:], quoted: QuotedMessage)
    -> SendMediaResult, bool {
    var result = empty_send_media_result("quote");
    if quoted.stanza_id.len == 0 {
        noise_set_error(session, "quoted stanza id is empty");
        return result, false;
    }
    var group_quoted = quoted;
    if group_quoted.remote_jid.user.len == 0 {
        group_quoted.remote_jid = group;
    }
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group, wa_quoted_text_message_bytes(text, group_quoted),
        "text", "", result);
    return result, sent;
}

fn send_reaction_message(transport: Transport&, session: NoiseSession&,
                         pending:    PendingNodes&, ids: RequestIds&,
                         device:     DeviceIdentity, store: SignalStore&,
                         store_path: u8[:], recipient_phone: u8[:],
                         target_id:  u8[:], target_from_me: bool,
                         reaction: u8[:]) -> SendMediaResult, bool {
    var result = empty_send_media_result("reaction");
    if target_id.len == 0 {
        noise_set_error(session, "reaction target id is empty");
        return result, false;
    }
    let chat = resolve_dm_chat(
        transport, session, pending, ids, store, recipient_phone);
    let sender = signal::new_user_jid(recipient_phone);
    let sent = send_dm_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        recipient_phone,
        wa_reaction_message_bytes(
            chat, sender, target_from_me, target_id, reaction, 0),
        "reaction", "", result);
    return result, sent;
}

fn send_group_reaction_message(transport: Transport&,
                               session:       NoiseSession&,
                               pending:       PendingNodes&, ids: RequestIds&,
                               device:        DeviceIdentity,
                               store:         SignalStore&, store_path: u8[:],
                               group:         JID, target_id: u8[:],
                               target_sender: JID, target_from_me: bool,
                               reaction: u8[:])
    -> SendMediaResult, bool {
    var result = empty_send_media_result("reaction");
    if target_id.len == 0 {
        noise_set_error(session, "reaction target id is empty");
        return result, false;
    }
    let sent = send_group_prepared_message(
        transport, session, pending, ids, device, store, store_path,
        group,
        wa_reaction_message_bytes(
            group, target_sender, target_from_me, target_id, reaction, 0),
        "reaction", "", result);
    return result, sent;
}
