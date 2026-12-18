import goose_wa from "../";

fn main() {
    let direct = goose_wa::new_user_jid("628123456789");
    assert(goose_wa::chat_kind(direct) == goose_wa::ChatKind.Direct);
    assert(goose_wa::is_direct_chat(direct));
    let group = goose_wa::new_group_jid("120207000000000000");
    assert(goose_wa::chat_kind(group) == goose_wa::ChatKind.Group);
    assert(goose_wa::chat_kind_name(goose_wa::chat_kind(group)) ==
           "group");
    let status = goose_wa::new_jid("status", goose_wa::SERVER_BROADCAST);
    assert(goose_wa::chat_kind(status) == goose_wa::ChatKind.Status);
    let chat = goose_wa::chat_info(group, "Only Me");
    assert(chat.kind == goose_wa::ChatKind.Group);
    assert(chat.name == "Only Me");

    assert(goose_wa::media_kind_from_mimetype("image/jpeg") ==
           goose_wa::MediaKind.Image);
    assert(goose_wa::media_kind_from_mimetype("image/webp") ==
           goose_wa::MediaKind.Sticker);
    assert(goose_wa::media_kind_from_mimetype("audio/ogg") ==
           goose_wa::MediaKind.Audio);
    assert(goose_wa::media_kind_from_mimetype("video/mp4") ==
           goose_wa::MediaKind.Video);
    assert(goose_wa::media_kind_from_mimetype("application/pdf") ==
           goose_wa::MediaKind.Document);
    assert(goose_wa::media_kind_name(goose_wa::MediaKind.Voice) ==
           "voice");

    assert(goose_wa::group_role_from_name("admin") ==
           goose_wa::GroupRole.Admin);
    assert(goose_wa::group_role_from_name("superadmin") ==
           goose_wa::GroupRole.SuperAdmin);
    assert(goose_wa::group_role_name(goose_wa::GroupRole.Member) ==
           "member");
    var info = goose_wa::GroupInfo { jid: group };
    info.subject = "Only Me";
    info.participants.push(direct);
    info.alternates.push(
        goose_wa::new_jid("123456789", goose_wa::SERVER_HIDDEN));
    info.participant_roles.push(2);
    let summary = goose_wa::group_info_summary(info);
    assert(summary.participant_count == 1);
    let participant, participant_ok =
        goose_wa::group_participant(info, 0);
    assert(participant_ok);
    assert(participant.role == goose_wa::GroupRole.SuperAdmin);
    assert(goose_wa::group_participant_is_admin(participant));
    let missing, missing_ok = goose_wa::group_participant(info, 9);
    assert(!missing_ok);
    assert(missing.role == goose_wa::GroupRole.Member);

    assert(goose_wa::presence_kind_from_name("composing") ==
           goose_wa::PresenceKind.Composing);
    assert(goose_wa::presence_is_typing(
        goose_wa::PresenceKind.Recording));
    assert(!goose_wa::presence_is_typing(goose_wa::PresenceKind.Paused));
    let presence = goose_wa::presence_info(
        direct, group, goose_wa::PresenceKind.Composing);
    assert(presence.chat.server == goose_wa::SERVER_GROUP);

    assert(goose_wa::receipt_kind_from_name("") ==
           goose_wa::ReceiptKind.Delivery);
    assert(goose_wa::receipt_kind_from_name("read") ==
           goose_wa::ReceiptKind.Read);
    assert(goose_wa::receipt_kind_from_name("retry") ==
           goose_wa::ReceiptKind.Retry);
    assert(goose_wa::receipt_is_read(goose_wa::ReceiptKind.Played));
    assert(goose_wa::receipt_kind_name(goose_wa::ReceiptKind.Sender) ==
           "sender");

    assert(goose_wa::event_kind_from_tag("message") ==
           goose_wa::EventKind.Message);
    assert(goose_wa::event_kind_from_tag("chatstate") ==
           goose_wa::EventKind.Presence);
    assert(goose_wa::event_kind_from_tag("notification") ==
           goose_wa::EventKind.Notification);
    assert(goose_wa::event_kind_name(goose_wa::EventKind.Receipt) ==
           "receipt");
    assert(goose_wa::message_kind_name(goose_wa::MessageKind.Sticker) ==
           "sticker");
}
