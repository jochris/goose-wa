namespace goose_wa;

let CODEC_LIST_EMPTY: u8 = 0;

struct BinaryAttributeRef {
    key_start:         i64,
    key_length:        i64,
    value_start:       i64,
    value_length:      i64,
    is_jid:            bool,
    jid_user_start:    i64,
    jid_user_length:   i64,
    jid_server_start:  i64,
    jid_server_length: i64,
    jid_agent:         u8,
    jid_device:        u16,
    jid_integrator:    u16,
}

struct BinaryNode {
    parent:           i64,
    tag_start:        i64,
    tag_length:       i64,
    attribute_start:  i64,
    attribute_count:  i64,
    content_start:    i64,
    content_length:   i64,
    has_content:      bool,
    children_present: bool,
}

struct BinaryNodeFrame {
    node_index: i64,
    remaining:  i64,
}

root struct BinaryNodeTree {
    nodes:      BinaryNode[>..]         = [],
    attributes: BinaryAttributeRef[>..] = [],
    bytes:      u8[>..]                 = [],
}

fn binary_node_add(tree: BinaryNodeTree&, parent: i64, tag: u8[:]) -> i64 {
    if tag.len == 0 { return -1; }
    if parent == -1 {
        if tree.nodes.len != 0 { return -1; }
    } else {
        if parent < 0 || parent >= tree.nodes.len { return -1; }
        if tree.nodes[parent].has_content { return -1; }
    }
    let tag_start = tree.bytes.len;
    tree.bytes.append(tag);
    let index = tree.nodes.len;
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
    return index;
}

fn binary_node_add_attribute(tree: BinaryNodeTree&, node_index: i64,
                             key: u8[:], value: u8[:]) -> bool {
    if node_index < 0 || node_index >= tree.nodes.len || key.len == 0 {
        return false;
    }
    let node = tree.nodes[node_index];
    if node.has_content || node.attribute_count >= 32767 { return false; }
    let key_start = tree.bytes.len;
    tree.bytes.append(key);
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
    tree.nodes[node_index].attribute_count += 1;
    return true;
}

fn binary_node_add_jid_attribute_components(tree: BinaryNodeTree&, node_index: i64,
                                            key:    u8[:], user: u8[:],
                                            server: u8[:], agent: u8,
                                            device: u16,
                                            integrator: u16) -> bool {
    if node_index < 0 || node_index >= tree.nodes.len || key.len == 0 {
        return false;
    }
    let node = tree.nodes[node_index];
    if node.has_content || node.attribute_count >= 32767 ||
       user.len > 64 || server.len == 0 || server.len > 64 {
        return false;
    }
    let key_start = tree.bytes.len;
    tree.bytes.append(key);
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
    tree.nodes[node_index].attribute_count += 1;
    return true;
}

fn binary_node_set_content(tree: BinaryNodeTree&, node_index: i64,
                           content: u8[:]) -> bool {
    if node_index < 0 || node_index >= tree.nodes.len { return false; }
    if tree.nodes[node_index].children_present { return false; }
    for node in tree.nodes {
        if node.parent == node_index { return false; }
    }
    let content_start = tree.bytes.len;
    tree.bytes.append(content);
    tree.nodes[node_index].content_start = content_start;
    tree.nodes[node_index].content_length = content.len;
    tree.nodes[node_index].has_content = true;
    return true;
}

fn binary_node_mark_children(tree: BinaryNodeTree&, node_index: i64) -> bool {
    if node_index < 0 || node_index >= tree.nodes.len { return false; }
    if tree.nodes[node_index].has_content { return false; }
    tree.nodes[node_index].children_present = true;
    return true;
}

fn codec_write_list_header(out: u8[>..]&, count: i64) -> bool {
    if count < 0 || count > 65535 { return false; }
    if count == 0 {
        out.push(CODEC_LIST_EMPTY);
    } else if count < 256 {
        out.push(CODEC_LIST_8);
        out.push(count as! u8);
    } else {
        out.push(CODEC_LIST_16);
        out.push((count >> 8) as! u8);
        out.push(count as! u8);
    }
    return true;
}

fn codec_read_list_header(data: const u8[:], at: i64) -> i64, i64, bool {
    if at < 0 || at >= data.len { return 0, at, false; }
    if data[at] == CODEC_LIST_EMPTY { return 0, at + 1, true; }
    if data[at] == CODEC_LIST_8 {
        if at + 2 > data.len { return 0, at, false; }
        return data[at + 1], at + 2, true;
    }
    if data[at] == CODEC_LIST_16 {
        if at + 3 > data.len { return 0, at, false; }
        let count = ((data[at + 1] as i64) << 8) | data[at + 2];
        return count, at + 3, true;
    }
    return 0, at, false;
}

fn codec_clear_node_tree(tree: BinaryNodeTree&) {
    while tree.nodes.len > 0 { tree.nodes.pop(); }
    while tree.attributes.len > 0 { tree.attributes.pop(); }
    while tree.bytes.len > 0 { tree.bytes.pop(); }
}

fn codec_count_children(tree: BinaryNodeTree&) -> i64[>..] {
    var counts: i64[>..] = [];
    for i in tree.nodes.len { counts.push(0); }
    for i in 1..tree.nodes.len {
        let parent = tree.nodes[i].parent;
        if parent >= 0 && parent < tree.nodes.len { counts[parent] += 1; }
    }
    return counts;
}

fn codec_validate_nodes(tree: BinaryNodeTree&) -> bool {
    if tree.nodes.len == 0 || tree.nodes[0].parent != -1 { return false; }
    var ancestors: i64[>..] = [0];
    for i in 1..tree.nodes.len {
        let parent = tree.nodes[i].parent;
        while ancestors.len > 0 && ancestors[ancestors.len - 1] != parent {
            ancestors.pop();
        }
        if ancestors.len == 0 { return false; }
        if tree.nodes[parent].has_content { return false; }
        ancestors.push(i);
    }
    for node in tree.nodes {
        if node.has_content && node.children_present { return false; }
        if node.attribute_start < 0 ||
           node.attribute_start + node.attribute_count > tree.attributes.len {
            return false;
        }
        for i in node.attribute_start..node.attribute_start + node.attribute_count {
            let attribute = tree.attributes[i];
            if attribute.key_start < 0 || attribute.key_length <= 0 ||
               attribute.key_start + attribute.key_length > tree.bytes.len {
                return false;
            }
            if attribute.is_jid {
                if attribute.jid_user_start < 0 || attribute.jid_user_length < 0 ||
                   attribute.jid_user_length > 64 ||
                   attribute.jid_user_start + attribute.jid_user_length > tree.bytes.len {
                    return false;
                }
                if attribute.jid_server_start < 0 || attribute.jid_server_length <= 0 ||
                   attribute.jid_server_length > 64 ||
                   attribute.jid_server_start + attribute.jid_server_length >
                   tree.bytes.len {
                    return false;
                }
            } else if attribute.value_start < 0 || attribute.value_length < 0 ||
                      attribute.value_start + attribute.value_length > tree.bytes.len {
                return false;
            }
        }
        if node.tag_start < 0 || node.tag_length <= 0 ||
           node.tag_start + node.tag_length > tree.bytes.len {
            return false;
        }
        if node.has_content &&
           (node.content_start < 0 || node.content_length < 0 ||
            node.content_start + node.content_length > tree.bytes.len) {
               return false;
           }
    }
    return true;
}
