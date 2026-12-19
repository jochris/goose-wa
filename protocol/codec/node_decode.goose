namespace goose_wa;

fn codec_append_node(data: const u8[:], at: i64, parent: i64,
                     tree:       BinaryNodeTree&,
                     dictionary: CodecTokenDictionary&,
                     use_dictionary: bool) -> i64, i64, i64, bool {
    let field_count, list_end, list_ok = signal::codec_read_list_header(data, at);
    if !list_ok || field_count < 1 { return -1, at, 0, false; }
    let tag, tag_end, tag_ok =
        codec_decode_string_options(data, list_end, dictionary, use_dictionary);
    if !tag_ok || tag.len == 0 { return -1, at, 0, false; }
    let remaining_fields = field_count - 1;
    let has_content = remaining_fields % 2 != 0;
    var attribute_fields = remaining_fields;
    if has_content { attribute_fields -= 1; }
    let attribute_count = attribute_fields / 2;
    let tag_start = tree.bytes.len;
    tree.bytes.append(tag);
    let node_index = tree.nodes.len;
    tree.nodes.push(BinaryNode {
        parent:           parent,
        tag_start:        tag_start,
        tag_length:       tag.len,
        attribute_start:  tree.attributes.len,
        attribute_count:  0,
        content_start:    0,
        content_length:   0,
        has_content:      false,
        children_present: false,
    });
    var cursor = tag_end;
    for i in attribute_count {
        let key, key_end, key_ok =
            codec_decode_string_options(data, cursor, dictionary, use_dictionary);
        if !key_ok || key.len == 0 { return -1, at, 0, false; }
        let key_start = tree.bytes.len;
        tree.bytes.append(key);
        if key_end >= data.len { return -1, at, 0, false; }
        if data[key_end] == CODEC_JID_PAIR || data[key_end] == CODEC_AD_JID ||
           data[key_end] == CODEC_FB_JID || data[key_end] == CODEC_INTEROP_JID {
            let user, server, agent, device, integrator, value_end, jid_ok =
                codec_decode_jid_components(
                    data, key_end, dictionary, use_dictionary);
            if !jid_ok { return -1, at, 0, false; }
            let user_start = tree.bytes.len;
            tree.bytes.append(user);
            let server_start = tree.bytes.len;
            tree.bytes.append(server);
            tree.attributes.push(BinaryAttributeRef {
                key_start:         key_start,
                key_length:        key.len,
                value_start:       0,
                value_length:      0,
                is_jid:            true,
                jid_user_start:    user_start,
                jid_user_length:   user.len,
                jid_server_start:  server_start,
                jid_server_length: server.len,
                jid_agent:         agent,
                jid_device:        device,
                jid_integrator:    integrator,
            });
            cursor = value_end;
        } else {
            let value, value_end, value_ok =
                codec_decode_string_options(
                    data, key_end, dictionary, use_dictionary);
            if !value_ok { return -1, at, 0, false; }
            let value_start = tree.bytes.len;
            tree.bytes.append(value);
            tree.attributes.push(BinaryAttributeRef {
                key_start:         key_start,
                key_length:        key.len,
                value_start:       value_start,
                value_length:      value.len,
                is_jid:            false,
                jid_user_start:    0,
                jid_user_length:   0,
                jid_server_start:  0,
                jid_server_length: 0,
                jid_agent:         0,
                jid_device:        0,
                jid_integrator:    0,
            });
            cursor = value_end;
        }
        tree.nodes[node_index].attribute_count += 1;
    }
    var child_count: i64 = 0;
    if has_content {
        if cursor >= data.len { return -1, at, 0, false; }
        if data[cursor] == signal::CODEC_LIST_EMPTY || data[cursor] == CODEC_LIST_8 ||
           data[cursor] == CODEC_LIST_16 {
            let parsed_count, list_content_end, children_ok =
                signal::codec_read_list_header(data, cursor);
            if !children_ok { return -1, at, 0, false; }
            child_count = parsed_count;
            tree.nodes[node_index].children_present = true;
            cursor = list_content_end;
        } else {
            let content, content_end, content_ok =
                codec_decode_string_options(
                    data, cursor, dictionary, use_dictionary);
            if !content_ok { return -1, at, 0, false; }
            let content_start = tree.bytes.len;
            tree.bytes.append(content);
            tree.nodes[node_index].content_start = content_start;
            tree.nodes[node_index].content_length = content.len;
            tree.nodes[node_index].has_content = true;
            cursor = content_end;
        }
    }
    return node_index, cursor, child_count, true;
}

fn codec_decode_nodes_internal(data: const u8[:], at: i64,
                               tree:       BinaryNodeTree&,
                               dictionary: CodecTokenDictionary&,
                               use_dictionary: bool) -> i64, bool {
    signal::codec_clear_node_tree(tree);
    if at < 0 || at >= data.len { return at, false; }
    var frames: BinaryNodeFrame[>..] = [];
    let root_index, root_end, root_children, root_ok =
        codec_append_node(data, at, -1, tree, dictionary, use_dictionary);
    if !root_ok { signal::codec_clear_node_tree(tree); return at, false; }
    if root_children > 0 {
        frames.push(BinaryNodeFrame { node_index: root_index, remaining: root_children });
    }
    var cursor = root_end;
    while frames.len > 0 {
        if frames[frames.len - 1].remaining == 0 {
            frames.pop();
            continue;
        }
        let parent = frames[frames.len - 1].node_index;
        frames[frames.len - 1].remaining -= 1;
        let child_index, child_end, child_count, child_ok =
            codec_append_node(
                data, cursor, parent, tree, dictionary, use_dictionary);
        if !child_ok {
            signal::codec_clear_node_tree(tree);
            return at, false;
        }
        cursor = child_end;
        if child_count > 0 {
            frames.push(BinaryNodeFrame {
                node_index: child_index,
                remaining:  child_count,
            });
        }
    }
    return cursor, true;
}

fn codec_decode_nodes(data: const u8[:], at: i64,
                      tree: BinaryNodeTree&) -> i64, bool {
    var dictionary = CodecTokenDictionary {};
    return codec_decode_nodes_internal(data, at, tree, dictionary, false);
}

fn codec_decode_nodes_with_dictionary(data: const u8[:], at: i64,
                                      tree: BinaryNodeTree&,
                                      dictionary: CodecTokenDictionary&)
    -> i64, bool {
    return codec_decode_nodes_internal(data, at, tree, dictionary, true);
}
