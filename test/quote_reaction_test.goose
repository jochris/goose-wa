import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    var webp: u8[>..] = [];
    let vp8l_header: u8[34] = [
        'R', 'I', 'F', 'F', 26, 0, 0, 0, 'W', 'E', 'B', 'P',
        'V', 'P', '8', 'L', 5, 0, 0, 0, 47, 255, 193, 127, 0, 0,
        'J', 'U', 'N', 'K', 0, 0, 0, 0,
    ];
    webp.append(vp8l_header);
    let metadata = goose_wa::sticker_metadata("test", "test", "🔥,😂");
    let tagged, tagged_ok =
        goose_wa::webp_with_sticker_metadata(webp, metadata);
    assert(tagged_ok);
    let width, height, animated, dims_ok =
        goose_wa::webp_dimensions(tagged);
    assert(dims_ok);
    assert(width == 512);
    assert(height == 512);
    assert(!animated);
    assert(tagged[12..16] == "VP8X");
    assert((tagged[20] & 8) == 8);
    var parsed_metadata = goose_wa::StickerMetadata {};
    assert(goose_wa::parse_sticker_metadata(tagged, parsed_metadata));
    assert(parsed_metadata.pack_name == "test");
    assert(parsed_metadata.publisher == "test");
    assert(parsed_metadata.pack_id == "test/test");
    assert(parsed_metadata.emojis == "🔥,😂");

    let retagged, retagged_ok = goose_wa::webp_with_sticker_metadata(
        tagged, goose_wa::sticker_metadata("pack2", "author2"));
    assert(retagged_ok);
    var reparsed = goose_wa::StickerMetadata {};
    assert(goose_wa::parse_sticker_metadata(retagged, reparsed));
    assert(reparsed.pack_name == "pack2");
    assert(reparsed.publisher == "author2");
    assert(reparsed.emojis.len == 0);
    var exif_count: i64 = 0;
    var cursor:     i64 = 12;
    while cursor + 8 <= retagged.len {
        let size = retagged[cursor + 4] |
                   ((retagged[cursor + 5] as i64) << 8) |
                   ((retagged[cursor + 6] as i64) << 16) |
                   ((retagged[cursor + 7] as i64) << 24);
        if retagged[cursor..cursor + 4] == "EXIF" { exif_count += 1; }
        cursor += 8 + size + (size % 2);
    }
    assert(exif_count == 1);
    assert(cursor == retagged.len);

    let quoted = goose_wa::quoted_text_message(
        "3EB0ABC", signal::new_user_jid("6281234567890"), "test");
    let quoted_bytes =
        goose_wa::wa_quoted_text_message_bytes("test", quoted);
    var parsed_quoted = goose_wa::QuotedMessage {};
    assert(goose_wa::parse_quoted_info(quoted_bytes, parsed_quoted));
    assert(parsed_quoted.stanza_id == "3EB0ABC");
    assert(parsed_quoted.participant.user == "6281234567890");
    assert(parsed_quoted.participant.server == "s.whatsapp.net");
    assert(parsed_quoted.text == "test");
    let text, text_ok = signal::wa_parse_text_message(quoted_bytes);
    assert(text_ok);
    assert(text == "test");

    var group_quoted = quoted;
    group_quoted.remote_jid =
        signal::new_group_jid("120363000000000000");
    let group_bytes =
        goose_wa::wa_quoted_text_message_bytes("test", group_quoted);
    var parsed_group_quoted = goose_wa::QuotedMessage {};
    assert(goose_wa::parse_quoted_info(group_bytes, parsed_group_quoted));
    assert(parsed_group_quoted.remote_jid.server == "g.us");
    assert(parsed_group_quoted.remote_jid.user == "120363000000000000");

    let reaction_bytes = goose_wa::wa_reaction_message_bytes(
        signal::new_user_jid("6281234567890"),
        signal::new_user_jid("6281234567890"), true, "3EB0ABC",
        "🔥", 1797580000000);
    var parsed_reaction = goose_wa::ReactionInfo {};
    assert(goose_wa::parse_reaction_info(reaction_bytes, parsed_reaction));
    assert(parsed_reaction.target_id == "3EB0ABC");
    assert(parsed_reaction.from_me);
    assert(parsed_reaction.text == "🔥");
    assert(parsed_reaction.timestamp_ms == 1797580000000);
    assert(parsed_reaction.target_chat.user == "6281234567890");

    let group_reaction_bytes = goose_wa::wa_reaction_message_bytes(
        signal::new_group_jid("120363000000000000"),
        signal::new_user_jid("6281234567890"), false, "3EB0DEF",
        "", 1797580000001);
    var parsed_group_reaction = goose_wa::ReactionInfo {};
    assert(goose_wa::parse_reaction_info(
        group_reaction_bytes, parsed_group_reaction));
    assert(parsed_group_reaction.target_id == "3EB0DEF");
    assert(!parsed_group_reaction.from_me);
    assert(parsed_group_reaction.text.len == 0);
    assert(parsed_group_reaction.target_chat.server == "g.us");
    assert(parsed_group_reaction.target_participant.user ==
           "6281234567890");

    let own_group_reaction_bytes = goose_wa::wa_reaction_message_bytes(
        signal::new_group_jid("120363000000000000"),
        signal::new_jid("159494432633032", signal::SERVER_HIDDEN),
        true, "3EB0GHI", "🔥", 1797580000002);
    var parsed_own_group_reaction = goose_wa::ReactionInfo {};
    assert(goose_wa::parse_reaction_info(
        own_group_reaction_bytes, parsed_own_group_reaction));
    assert(parsed_own_group_reaction.from_me);
    assert(parsed_own_group_reaction.target_participant.user ==
           "159494432633032");
    assert(parsed_own_group_reaction.target_participant.server ==
           signal::SERVER_HIDDEN);
}
