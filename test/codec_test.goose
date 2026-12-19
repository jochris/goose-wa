import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    let token_bytes, token_encoded = goose_wa::codec_encode_string("message");
    assert(token_encoded);
    assert(token_bytes.len == 1 && token_bytes[0] == 19);
    let token_text, token_end, token_decoded =
        goose_wa::codec_decode_string(token_bytes, 0);
    assert(token_decoded && token_end == 1 && token_text == "message");

    let dictionary_0, dictionary_0_ok =
        goose_wa::codec_encode_string("reaction");
    assert(dictionary_0_ok);
    assert(dictionary_0 == [goose_wa::CODEC_DICTIONARY_0, 4]);
    let dictionary_0_text, dictionary_0_end, dictionary_0_decoded =
        goose_wa::codec_decode_string(dictionary_0, 0);
    assert(dictionary_0_decoded && dictionary_0_end == 2);
    assert(dictionary_0_text == "reaction");

    let dictionary_1, dictionary_1_ok = goose_wa::codec_encode_string("body");
    assert(dictionary_1_ok);
    assert(dictionary_1 == [goose_wa::CODEC_DICTIONARY_1, 117]);
    let dictionary_1_text, dictionary_1_end, dictionary_1_decoded =
        goose_wa::codec_decode_string(dictionary_1, 0);
    assert(dictionary_1_decoded && dictionary_1_end == 2);
    assert(dictionary_1_text == "body");

    let dictionary_2, dictionary_2_ok = goose_wa::codec_encode_string("product");
    assert(dictionary_2_ok);
    assert(dictionary_2 == [goose_wa::CODEC_DICTIONARY_2, 165]);
    let dictionary_2_text, dictionary_2_end, dictionary_2_decoded =
        goose_wa::codec_decode_string(dictionary_2, 0);
    assert(dictionary_2_decoded && dictionary_2_end == 2);
    assert(dictionary_2_text == "product");

    let dictionary_3, dictionary_3_ok = goose_wa::codec_encode_string("modify");
    assert(dictionary_3_ok);
    assert(dictionary_3 == [goose_wa::CODEC_DICTIONARY_3, 219]);
    let dictionary_3_text, dictionary_3_end, dictionary_3_decoded =
        goose_wa::codec_decode_string(dictionary_3, 0);
    assert(dictionary_3_decoded && dictionary_3_end == 2);
    assert(dictionary_3_text == "modify");
    let dictionary_extra, dictionary_extra_ok =
        goose_wa::codec_encode_string("relay");
    assert(dictionary_extra_ok);
    assert(dictionary_extra == [goose_wa::CODEC_DICTIONARY_0, 117]);

    let last_dictionary: u8[2] = [goose_wa::CODEC_DICTIONARY_3, 255];
    let last_dictionary_text, last_dictionary_end, last_dictionary_ok =
        goose_wa::codec_decode_string(last_dictionary, 0);
    assert(last_dictionary_ok && last_dictionary_end == 2);
    assert(last_dictionary_text == "1961");

    var runtime_dictionary = goose_wa::CodecTokenDictionary {
        entries: [],
        bytes:   [],
    };
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 0, 250, "custom-page-zero"));
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 1, 251, "custom-page-one"));
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 2, 252, "custom-page-two"));
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 3, 253, "custom-page-three"));
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 1, 254, "interop"));
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 2, 253, "jid-user"));
    for page in 4 {
        let custom_text = if page == 0 { "custom-page-zero" }
                          else if page == 1 { "custom-page-one" }
                          else if page == 2 { "custom-page-two" }
                          else { "custom-page-three" };
        let custom_encoded, custom_encode_ok =
            goose_wa::codec_encode_string_with_dictionary(
                custom_text, runtime_dictionary);
        assert(custom_encode_ok && custom_encoded[0] == 236 + page);
        let custom_decoded, custom_end, custom_decode_ok =
            goose_wa::codec_decode_string_with_dictionary(
                custom_encoded, 0, runtime_dictionary);
        assert(custom_decode_ok && custom_end == 2 && custom_decoded == custom_text);
    }
    assert(goose_wa::codec_dictionary_add(
        runtime_dictionary, 0, 250, "replacement-token"));
    let replacement, replacement_ok =
        goose_wa::codec_encode_string_with_dictionary(
            "replacement-token", runtime_dictionary);
    assert(replacement_ok && replacement == [goose_wa::CODEC_DICTIONARY_0, 250]);
    let replaced_text, replaced_end, replaced_ok =
        goose_wa::codec_decode_string_with_dictionary(
            replacement, 0, runtime_dictionary);
    assert(replaced_ok && replaced_end == 2 && replaced_text == "replacement-token");
    var dictionary_node = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let dictionary_node_root =
        signal::binary_node_add(dictionary_node, -1, "replacement-token");
    assert(signal::binary_node_add_attribute(
        dictionary_node, dictionary_node_root, "custom-page-two", "custom-page-three"));
    let dictionary_node_bytes, dictionary_node_encoded =
        goose_wa::codec_encode_nodes_with_dictionary(
            dictionary_node, runtime_dictionary);
    assert(dictionary_node_encoded);
    let dictionary_node_expected: u8[8] = [
        goose_wa::CODEC_LIST_8, 3,
        goose_wa::CODEC_DICTIONARY_0, 250,
        goose_wa::CODEC_DICTIONARY_2, 252,
        goose_wa::CODEC_DICTIONARY_3, 253,
    ];
    assert(dictionary_node_bytes == dictionary_node_expected);
    var dictionary_node_decoded = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let dictionary_node_end, dictionary_node_ok =
        goose_wa::codec_decode_nodes_with_dictionary(
            dictionary_node_bytes, 0, dictionary_node_decoded, runtime_dictionary);
    assert(dictionary_node_ok && dictionary_node_end == dictionary_node_bytes.len);
    let dictionary_tag = dictionary_node_decoded.nodes[0];
    assert(dictionary_node_decoded.bytes[
        dictionary_tag.tag_start..dictionary_tag.tag_start + dictionary_tag.tag_length
    ] == "replacement-token");
    let dictionary_jid = goose_wa::JID {
        user:       "jid-user",
        device:     16,
        integrator: 21,
        server:     signal::SERVER_INTEROP,
    };
    var dictionary_jid_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let dictionary_jid_root =
        signal::binary_node_add(dictionary_jid_tree, -1, "message");
    assert(goose_wa::binary_node_add_jid_attribute(
        dictionary_jid_tree, dictionary_jid_root, "to", dictionary_jid));
    let dictionary_jid_bytes, dictionary_jid_encoded =
        goose_wa::codec_encode_nodes_with_dictionary(
            dictionary_jid_tree, runtime_dictionary);
    assert(dictionary_jid_encoded);
    var decoded_dictionary_jid_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let dictionary_jid_end, dictionary_jid_ok =
        goose_wa::codec_decode_nodes_with_dictionary(
            dictionary_jid_bytes, 0, decoded_dictionary_jid_tree, runtime_dictionary);
    assert(dictionary_jid_ok && dictionary_jid_end == dictionary_jid_bytes.len);
    let decoded_dictionary_jid, decoded_dictionary_jid_ok =
        goose_wa::binary_node_jid_attribute(decoded_dictionary_jid_tree, 0, 0);
    assert(decoded_dictionary_jid_ok);
    assert(decoded_dictionary_jid.user == "jid-user");
    assert(decoded_dictionary_jid.integrator == 21);
    assert(decoded_dictionary_jid.server == signal::SERVER_INTEROP);
    let custom_missing, custom_missing_end, custom_missing_ok =
        goose_wa::codec_decode_string_with_dictionary(
            last_dictionary, 0, runtime_dictionary);
    assert(!custom_missing_ok && custom_missing_end == 0);
    assert(custom_missing.len == 0);

    let digits_bytes, digits_encoded = goose_wa::codec_encode_string("62812345");
    assert(digits_encoded && digits_bytes[0] == goose_wa::CODEC_NIBBLE_8);
    let digits_text, digits_end, digits_decoded =
        goose_wa::codec_decode_string(digits_bytes, 0);
    assert(digits_decoded && digits_end == digits_bytes.len);
    assert(digits_text == "62812345");

    let odd_bytes, odd_encoded = goose_wa::codec_encode_string("12345");
    assert(odd_encoded && (odd_bytes[1] & 128) != 0);
    let odd_text, odd_end, odd_decoded = goose_wa::codec_decode_string(odd_bytes, 0);
    assert(odd_decoded && odd_end == odd_bytes.len && odd_text == "12345");

    let hex_bytes, hex_encoded = goose_wa::codec_encode_string("A1B2");
    assert(hex_encoded && hex_bytes[0] == goose_wa::CODEC_HEX_8);
    let hex_text, hex_end, hex_decoded = goose_wa::codec_decode_string(hex_bytes, 0);
    assert(hex_decoded && hex_end == hex_bytes.len && hex_text == "A1B2");

    let raw_bytes, raw_encoded = goose_wa::codec_encode_string("Hello, world!");
    assert(raw_encoded && raw_bytes[0] == goose_wa::CODEC_BINARY_8);
    let raw_text, raw_end, raw_decoded = goose_wa::codec_decode_string(raw_bytes, 0);
    assert(raw_decoded && raw_end == raw_bytes.len && raw_text == "Hello, world!");

    var long: u8[>..] = [];
    for i in 256 { long.push('x'); }
    let long_bytes, long_encoded = goose_wa::codec_encode_string(long);
    assert(long_encoded && long_bytes[0] == goose_wa::CODEC_BINARY_20);
    let long_text, long_end, long_decoded = goose_wa::codec_decode_string(long_bytes, 0);
    assert(long_decoded && long_end == long_bytes.len && long_text == long);

    var length_header: u8[>..] = [];
    assert(goose_wa::codec_write_length(length_header, 1048576));
    assert(length_header == [goose_wa::CODEC_BINARY_32, 0, 16, 0, 0]);

    let truncated: u8[2] = [goose_wa::CODEC_BINARY_8, 5];
    let truncated_text, truncated_end, truncated_ok =
        goose_wa::codec_decode_string(truncated, 0);
    assert(!truncated_ok && truncated_end == 0 && truncated_text.len == 0);

    let first_dictionary: u8[2] = [goose_wa::CODEC_DICTIONARY_0, 0];
    let first_dictionary_text, first_dictionary_end, first_dictionary_ok =
        goose_wa::codec_decode_string(first_dictionary, 0);
    assert(first_dictionary_ok && first_dictionary_end == 2);
    assert(first_dictionary_text == "read-self");

    let standard_jid, standard_jid_ok =
        signal::parse_jid("62812345@s.whatsapp.net");
    assert(standard_jid_ok);
    let standard_jid_bytes, standard_jid_encoded =
        goose_wa::codec_encode_jid(standard_jid);
    assert(standard_jid_encoded);
    let jid_pair_prefix: u8[2] = [
        goose_wa::CODEC_JID_PAIR, goose_wa::CODEC_NIBBLE_8,
    ];
    assert(standard_jid_bytes[0..2] == jid_pair_prefix);
    let decoded_standard_jid, standard_jid_end, standard_jid_decoded =
        goose_wa::codec_decode_jid(standard_jid_bytes, 0);
    assert(standard_jid_decoded && standard_jid_end == standard_jid_bytes.len);
    assert(decoded_standard_jid.jid_string() == "62812345@s.whatsapp.net");
    let domain_jid, domain_jid_ok = signal::parse_jid("g.us");
    assert(domain_jid_ok);
    let domain_jid_bytes, domain_jid_encoded =
        goose_wa::codec_encode_jid(domain_jid);
    assert(domain_jid_encoded && domain_jid_bytes[0] == goose_wa::CODEC_JID_PAIR);
    assert(domain_jid_bytes[1] == signal::CODEC_LIST_EMPTY);
    let decoded_domain_jid, domain_jid_end, domain_jid_decoded =
        goose_wa::codec_decode_jid(domain_jid_bytes, 0);
    assert(domain_jid_decoded && domain_jid_end == domain_jid_bytes.len);
    assert(decoded_domain_jid.user.len == 0 && decoded_domain_jid.server == "g.us");

    let ad_jid = signal::new_ad_jid("user", signal::AGENT_LID, 12);
    let ad_jid_bytes, ad_jid_encoded = goose_wa::codec_encode_jid(ad_jid);
    assert(ad_jid_encoded && ad_jid_bytes[0] == goose_wa::CODEC_AD_JID);
    assert(ad_jid_bytes[1] == signal::AGENT_LID && ad_jid_bytes[2] == 12);
    let decoded_ad_jid, ad_jid_end, ad_jid_decoded =
        goose_wa::codec_decode_jid(ad_jid_bytes, 0);
    assert(ad_jid_decoded && ad_jid_end == ad_jid_bytes.len);
    assert(decoded_ad_jid.user == "user" && decoded_ad_jid.device == 12);
    assert(decoded_ad_jid.server == signal::SERVER_HIDDEN);
    assert(decoded_ad_jid.actual_agent() == signal::AGENT_LID);

    let hosted_jid = signal::new_ad_jid("user", signal::AGENT_HOSTED, 0);
    let hosted_jid_bytes, hosted_jid_encoded =
        goose_wa::codec_encode_jid(hosted_jid);
    assert(hosted_jid_encoded && hosted_jid_bytes[0] == goose_wa::CODEC_AD_JID);
    let decoded_hosted_jid, hosted_jid_end, hosted_jid_decoded =
        goose_wa::codec_decode_jid(hosted_jid_bytes, 0);
    assert(hosted_jid_decoded && hosted_jid_end == hosted_jid_bytes.len);
    assert(decoded_hosted_jid.server == signal::SERVER_HOSTED);
    assert(decoded_hosted_jid.actual_agent() == signal::AGENT_HOSTED);

    let messenger_jid = goose_wa::JID {
        user:   "12345",
        device: 258,
        server: signal::SERVER_MESSENGER,
    };
    let messenger_jid_bytes, messenger_jid_encoded =
        goose_wa::codec_encode_jid(messenger_jid);
    assert(messenger_jid_encoded);
    let messenger_jid_prefix: u8[9] = [
        goose_wa::CODEC_FB_JID, goose_wa::CODEC_NIBBLE_8, 131,
        18, 52, 95, 1, 2, 204,
    ];
    assert(messenger_jid_bytes == messenger_jid_prefix);
    let decoded_messenger_jid, messenger_jid_end, messenger_jid_decoded =
        goose_wa::codec_decode_jid(messenger_jid_bytes, 0);
    assert(messenger_jid_decoded && messenger_jid_end == messenger_jid_bytes.len);
    assert(decoded_messenger_jid.user == "12345" &&
           decoded_messenger_jid.device == 258);
    assert(decoded_messenger_jid.server == signal::SERVER_MESSENGER);

    let interop_jid = goose_wa::JID {
        user:       "abc",
        device:     258,
        integrator: 772,
        server:     signal::SERVER_INTEROP,
    };
    let interop_jid_bytes, interop_jid_encoded =
        goose_wa::codec_encode_jid(interop_jid);
    assert(interop_jid_encoded && interop_jid_bytes[0] == goose_wa::CODEC_INTEROP_JID);
    let decoded_interop_jid, interop_jid_end, interop_jid_decoded =
        goose_wa::codec_decode_jid(interop_jid_bytes, 0);
    assert(interop_jid_decoded && interop_jid_end == interop_jid_bytes.len);
    assert(decoded_interop_jid.user == "abc" && decoded_interop_jid.device == 258);
    assert(decoded_interop_jid.integrator == 772);
    assert(decoded_interop_jid.server == signal::SERVER_INTEROP);

    let oversized_ad, oversized_ad_ok =
        goose_wa::codec_encode_jid(signal::with_device(ad_jid, 256));
    assert(!oversized_ad_ok && oversized_ad.len == 0);

    var tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let root = signal::binary_node_add(tree, -1, "message");
    assert(root == 0);
    assert(signal::binary_node_add_attribute(tree, root, "to", "62812345"));
    let meta = signal::binary_node_add(tree, root, "meta");
    assert(meta == 1);
    assert(signal::binary_node_add_attribute(tree, meta, "state", "active"));
    let value = signal::binary_node_add(tree, meta, "value");
    assert(value == 2);
    assert(signal::binary_node_set_content(tree, value, "ready"));
    let body = signal::binary_node_add(tree, root, "body");
    assert(body == 3);
    assert(signal::binary_node_set_content(tree, body, "Hello!"));

    let node_bytes, nodes_encoded = goose_wa::codec_encode_nodes(tree);
    assert(nodes_encoded);
    let node_prefix: u8[12] = [
        goose_wa::CODEC_LIST_8, 4, 19, 17, goose_wa::CODEC_NIBBLE_8,
        4, 98, 129, 35, 69, goose_wa::CODEC_LIST_8, 2,
    ];
    assert(node_bytes[0..12] == node_prefix);
    var decoded_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let node_end, nodes_decoded =
        goose_wa::codec_decode_nodes(node_bytes, 0, decoded_tree);
    assert(nodes_decoded && node_end == node_bytes.len);
    assert(decoded_tree.nodes.len == 4);
    assert(decoded_tree.nodes[1].parent == 0);
    assert(decoded_tree.nodes[2].parent == 1);
    assert(decoded_tree.nodes[3].parent == 0);
    assert(decoded_tree.bytes[
        decoded_tree.nodes[2].content_start..
        decoded_tree.nodes[2].content_start + decoded_tree.nodes[2].content_length
    ] == "ready");
    let root_attribute =
        decoded_tree.attributes[decoded_tree.nodes[0].attribute_start];
    assert(decoded_tree.bytes[
        root_attribute.key_start..root_attribute.key_start + root_attribute.key_length
    ] == "to");
    assert(decoded_tree.bytes[
        root_attribute.value_start..
        root_attribute.value_start + root_attribute.value_length
    ] == "62812345");
    let node_bytes_again, nodes_reencoded =
        goose_wa::codec_encode_nodes(decoded_tree);
    assert(nodes_reencoded && node_bytes_again == node_bytes);

    var empty_children_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let empty_root = signal::binary_node_add(empty_children_tree, -1, "message");
    assert(signal::binary_node_mark_children(empty_children_tree, empty_root));
    let empty_children_bytes, empty_children_encoded =
        goose_wa::codec_encode_nodes(empty_children_tree);
    assert(empty_children_encoded);
    var empty_children_decoded = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let empty_children_end, empty_children_ok =
        goose_wa::codec_decode_nodes(
            empty_children_bytes, 0, empty_children_decoded);
    assert(empty_children_ok && empty_children_end == empty_children_bytes.len);
    assert(empty_children_decoded.nodes[0].children_present);

    var jid_attribute_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let jid_attribute_root =
        signal::binary_node_add(jid_attribute_tree, -1, "message");
    assert(goose_wa::binary_node_add_jid_attribute(
        jid_attribute_tree, jid_attribute_root, "to", ad_jid));
    let jid_attribute_bytes, jid_attribute_encoded =
        goose_wa::codec_encode_nodes(jid_attribute_tree);
    assert(jid_attribute_encoded);
    var jid_attribute_decoded = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let jid_attribute_end, jid_attribute_ok =
        goose_wa::codec_decode_nodes(
            jid_attribute_bytes, 0, jid_attribute_decoded);
    assert(jid_attribute_ok && jid_attribute_end == jid_attribute_bytes.len);
    let decoded_attribute_jid, decoded_attribute_jid_ok =
        goose_wa::binary_node_jid_attribute(jid_attribute_decoded, 0, 0);
    assert(decoded_attribute_jid_ok);
    assert(decoded_attribute_jid.user == "user" &&
           decoded_attribute_jid.actual_agent() == signal::AGENT_LID);

    var interop_attribute_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let interop_attribute_root =
        signal::binary_node_add(interop_attribute_tree, -1, "message");
    assert(goose_wa::binary_node_add_jid_attribute(
        interop_attribute_tree, interop_attribute_root, "to", interop_jid));
    let interop_attribute_bytes, interop_attribute_encoded =
        goose_wa::codec_encode_nodes(interop_attribute_tree);
    assert(interop_attribute_encoded);
    var interop_attribute_decoded = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let interop_attribute_end, interop_attribute_ok =
        goose_wa::codec_decode_nodes(
            interop_attribute_bytes, 0, interop_attribute_decoded);
    assert(interop_attribute_ok &&
           interop_attribute_end == interop_attribute_bytes.len);
    let decoded_interop_attribute, decoded_interop_attribute_ok =
        goose_wa::binary_node_jid_attribute(interop_attribute_decoded, 0, 0);
    assert(decoded_interop_attribute_ok);
    assert(decoded_interop_attribute.device == 258);
    assert(decoded_interop_attribute.integrator == 772);
    assert(decoded_interop_attribute.server == signal::SERVER_INTEROP);

    var wide_tree = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let wide_root = signal::binary_node_add(wide_tree, -1, "message");
    for i in 256 { assert(signal::binary_node_add(wide_tree, wide_root, "item") >= 0); }
    let wide_bytes, wide_encoded = goose_wa::codec_encode_nodes(wide_tree);
    assert(wide_encoded && wide_bytes[3] == goose_wa::CODEC_LIST_16);
    var wide_decoded = goose_wa::BinaryNodeTree {
        nodes:      [],
        attributes: [],
        bytes:      [],
    };
    let wide_end, wide_ok = goose_wa::codec_decode_nodes(wide_bytes, 0, wide_decoded);
    assert(wide_ok && wide_end == wide_bytes.len && wide_decoded.nodes.len == 257);

    let malformed_node: u8[4] = [
        goose_wa::CODEC_LIST_8, 1, goose_wa::CODEC_BINARY_8, 5,
    ];
    let malformed_node_end, malformed_node_ok =
        goose_wa::codec_decode_nodes(malformed_node, 0, empty_children_decoded);
    assert(!malformed_node_ok && malformed_node_end == 0);
    assert(empty_children_decoded.nodes.len == 0);
}
