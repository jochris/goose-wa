namespace goose_wa;

fn codec_encode_node_record(out: u8[>..]&, tree: BinaryNodeTree&,
                            node_index: i64, child_count: i64,
                            dictionary: CodecTokenDictionary&,
                            use_dictionary: bool) -> bool {
    let node = tree.nodes[node_index];
    if node.has_content && (child_count > 0 || node.children_present) {
        return false;
    }
    let has_content_field = node.has_content || child_count > 0 || node.children_present;
    var field_count = 1 + node.attribute_count * 2;
    if has_content_field { field_count += 1; }
    if !signal::codec_write_list_header(out, field_count) { return false; }
    let tag_end = node.tag_start + node.tag_length;
    let tag_bytes, tag_ok =
        codec_encode_string_options(
            tree.bytes[node.tag_start..tag_end], dictionary, use_dictionary);
    if !tag_ok { return false; }
    out.append(tag_bytes);
    for i in node.attribute_start..node.attribute_start + node.attribute_count {
        let attribute = tree.attributes[i];
        let key_end = attribute.key_start + attribute.key_length;
        let key_bytes, key_ok =
            codec_encode_string_options(
                tree.bytes[attribute.key_start..key_end], dictionary, use_dictionary);
        if !key_ok { return false; }
        out.append(key_bytes);
        var value_bytes: u8[>..] = [];
        var value_ok = false;
        if attribute.is_jid {
            let user_end = attribute.jid_user_start + attribute.jid_user_length;
            let server_end = attribute.jid_server_start + attribute.jid_server_length;
            value_bytes, value_ok = codec_encode_jid_components(
                tree.bytes[attribute.jid_user_start..user_end],
                tree.bytes[attribute.jid_server_start..server_end],
                attribute.jid_agent, attribute.jid_device,
                attribute.jid_integrator, dictionary, use_dictionary);
        } else {
            let value_end = attribute.value_start + attribute.value_length;
            value_bytes, value_ok =
                codec_encode_string_options(
                    tree.bytes[attribute.value_start..value_end],
                    dictionary, use_dictionary);
        }
        if !value_ok { return false; }
        out.append(value_bytes);
    }
    if child_count > 0 || node.children_present {
        return signal::codec_write_list_header(out, child_count);
    }
    if node.has_content {
        if !codec_write_length(out, node.content_length) { return false; }
        let content_end = node.content_start + node.content_length;
        out.append(tree.bytes[node.content_start..content_end]);
    }
    return true;
}

fn codec_encode_nodes_internal(tree: BinaryNodeTree&,
                               dictionary: CodecTokenDictionary&,
                               use_dictionary: bool) -> u8[>..], bool {
    var out: u8[>..] = [];
    if !signal::codec_validate_nodes(tree) { return out, false; }
    let child_counts = signal::codec_count_children(tree);
    if !codec_encode_node_record(
        out, tree, 0, child_counts[0], dictionary, use_dictionary) {
        return [], false;
    }
    for i in 1..tree.nodes.len {
        if !codec_encode_node_record(
            out, tree, i, child_counts[i], dictionary, use_dictionary) {
            return [], false;
        }
    }
    return out, true;
}

fn codec_encode_nodes(tree: BinaryNodeTree&) -> u8[>..], bool {
    var dictionary = CodecTokenDictionary {};
    return codec_encode_nodes_internal(tree, dictionary, false);
}

fn codec_encode_nodes_with_dictionary(tree: BinaryNodeTree&,
                                      dictionary: CodecTokenDictionary&)
    -> u8[>..], bool {
    return codec_encode_nodes_internal(tree, dictionary, true);
}
