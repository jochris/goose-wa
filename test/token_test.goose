import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    assert(goose_wa::CODEC_DICT_VERSION == 3);

    let xmlstreamstart_index, xmlstreamstart_ok =
        goose_wa::codec_single_token_index("xmlstreamstart");
    assert(xmlstreamstart_ok && xmlstreamstart_index == 1);
    let xmlstreamstart_value, xmlstreamstart_value_ok =
        goose_wa::codec_single_token_value(1);
    assert(xmlstreamstart_value_ok && xmlstreamstart_value == "xmlstreamstart");

    let offline_index, offline_ok = goose_wa::codec_single_token_index("offline");
    assert(offline_ok && offline_index == 18);
    let offline_value, offline_value_ok = goose_wa::codec_single_token_value(18);
    assert(offline_value_ok && offline_value == "offline");

    let last_single_index, last_single_ok =
        goose_wa::codec_single_token_index("screen_height");
    assert(last_single_ok && last_single_index == 235);
    let last_single_value, last_single_value_ok =
        goose_wa::codec_single_token_value(235);
    assert(last_single_value_ok && last_single_value == "screen_height");

    let empty_index, empty_ok = goose_wa::codec_single_token_index("");
    assert(!empty_ok && empty_index == 0);
    let zero_value, zero_ok = goose_wa::codec_single_token_value(0);
    assert(!zero_ok && zero_value.len == 0);
    let beyond_value, beyond_ok = goose_wa::codec_single_token_value(236);
    assert(!beyond_ok && beyond_value.len == 0);
    let max_value, max_ok = goose_wa::codec_single_token_value(255);
    assert(!max_ok && max_value.len == 0);
    let unknown_index, unknown_ok =
        goose_wa::codec_single_token_index("token-yang-tidak-ada");
    assert(!unknown_ok && unknown_index == 0);

    let heartbeat_page, heartbeat_index, heartbeat_ok =
        goose_wa::codec_double_token_index("heartbeat");
    assert(heartbeat_ok && heartbeat_page == 0 && heartbeat_index == 6);
    let heartbeat_value, heartbeat_value_ok =
        goose_wa::codec_double_token_value(0, 6);
    assert(heartbeat_value_ok && heartbeat_value == "heartbeat");

    let pair_device_page, pair_device_index, pair_device_ok =
        goose_wa::codec_double_token_index("pair-device");
    assert(pair_device_ok && pair_device_page == 1 && pair_device_index == 238);
    let pair_device_value, pair_device_value_ok =
        goose_wa::codec_double_token_value(1, 238);
    assert(pair_device_value_ok && pair_device_value == "pair-device");

    let page_0_first, page_0_first_ok = goose_wa::codec_double_token_value(0, 0);
    assert(page_0_first_ok && page_0_first == "read-self");
    let page_0_last, page_0_last_ok = goose_wa::codec_double_token_value(0, 255);
    assert(page_0_last_ok && page_0_last == "mute_v2");
    let page_1_first, page_1_first_ok = goose_wa::codec_double_token_value(1, 0);
    assert(page_1_first_ok && page_1_first == "reject");
    let page_1_last, page_1_last_ok = goose_wa::codec_double_token_value(1, 255);
    assert(page_1_last_ok && page_1_last == "u_aud_limit_sil_restarts_test1");
    let page_2_first, page_2_first_ok = goose_wa::codec_double_token_value(2, 0);
    assert(page_2_first_ok && page_2_first == "64");
    let page_2_last, page_2_last_ok = goose_wa::codec_double_token_value(2, 255);
    assert(page_2_last_ok && page_2_last == "1537");
    let page_3_first, page_3_first_ok = goose_wa::codec_double_token_value(3, 0);
    assert(page_3_first_ok && page_3_first == "1724");
    let page_3_last, page_3_last_ok = goose_wa::codec_double_token_value(3, 255);
    assert(page_3_last_ok && page_3_last == "1961");

    let bad_page_value, bad_page_ok = goose_wa::codec_double_token_value(4, 0);
    assert(!bad_page_ok && bad_page_value.len == 0);
    let unknown_page, unknown_double_index, unknown_double_ok =
        goose_wa::codec_double_token_index("token-yang-tidak-ada");
    assert(!unknown_double_ok && unknown_page == 0 && unknown_double_index == 0);

    for i in 235 {
        let index = (i + 1) as! u8;
        let value, value_ok = goose_wa::codec_single_token_value(index);
        assert(value_ok && value.len > 0);
        let found_index, found_ok = goose_wa::codec_single_token_index(value);
        assert(found_ok && found_index == index);
    }

    for page in 4 {
        for i in 256 {
            let value, value_ok =
                goose_wa::codec_double_token_value(page as! u8, i as! u8);
            assert(value_ok && value.len > 0);
            let found_page, found_index, found_ok =
                goose_wa::codec_double_token_index(value);
            assert(found_ok && found_page == (page as! u8) &&
                   found_index == (i as! u8));
        }
    }

    let offline_bytes, offline_encoded = goose_wa::codec_encode_string("offline");
    let offline_expected: u8[1] = [18];
    assert(offline_encoded && offline_bytes == offline_expected);
    let heartbeat_bytes, heartbeat_encoded =
        goose_wa::codec_encode_string("heartbeat");
    assert(heartbeat_encoded &&
           heartbeat_bytes == [goose_wa::CODEC_DICTIONARY_0, 6]);
    let read_self: u8[2] = [goose_wa::CODEC_DICTIONARY_0, 0];
    let read_self_text, read_self_end, read_self_ok =
        goose_wa::codec_decode_string(read_self, 0);
    assert(read_self_ok && read_self_end == 2 && read_self_text == "read-self");
    let last_double: u8[2] = [goose_wa::CODEC_DICTIONARY_3, 255];
    let last_double_text, last_double_end, last_double_ok =
        goose_wa::codec_decode_string(last_double, 0);
    assert(last_double_ok && last_double_end == 2 && last_double_text == "1961");
}
