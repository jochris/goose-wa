namespace goose_wa;

// Read helpers over a decoded BinaryNodeTree, for IQ handling.

fn node_tag(tree: BinaryNodeTree&, index: i64) -> u8[>..] {
    var out: u8[>..] = [];
    if index < 0 || index >= tree.nodes.len { return out; }
    let node = tree.nodes[index];
    out.append(tree.bytes[node.tag_start..node.tag_start + node.tag_length]);
    return out;
}

fn node_content(tree: BinaryNodeTree&, index: i64) -> u8[>..], bool {
    var out: u8[>..] = [];
    if index < 0 || index >= tree.nodes.len { return out, false; }
    let node = tree.nodes[index];
    if !node.has_content { return out, false; }
    out.append(tree.bytes[node.content_start..
                          node.content_start + node.content_length]);
    return out, true;
}

fn node_attribute(tree: BinaryNodeTree&, index: i64, key: u8[:])
    -> u8[>..], bool {
    var out: u8[>..] = [];
    if index < 0 || index >= tree.nodes.len { return out, false; }
    let node = tree.nodes[index];
    for i in node.attribute_start..node.attribute_start + node.attribute_count {
        let attribute = tree.attributes[i];
        let attr_key =
            tree.bytes[attribute.key_start..
                       attribute.key_start + attribute.key_length];
        if attr_key == key {
            if attribute.is_jid {
                let user = tree.bytes[attribute.jid_user_start..
                                      attribute.jid_user_start +
                                      attribute.jid_user_length];
                let server = tree.bytes[attribute.jid_server_start..
                                        attribute.jid_server_start +
                                        attribute.jid_server_length];
                if user.len > 0 {
                    out.append(user);
                    out.append("@");
                }
                out.append(server);
                return out, true;
            }
            out.append(tree.bytes[attribute.value_start..
                                  attribute.value_start +
                                  attribute.value_length]);
            return out, true;
        }
    }
    return out, false;
}

// JID attribute components by key: user, server, device, found.
fn node_jid_attribute(tree: BinaryNodeTree&, index: i64, key: u8[:])
    -> u8[>..], u8[>..], u16, bool {
    var user: u8[>..] = [];
    var server: u8[>..] = [];
    if index < 0 || index >= tree.nodes.len { return user, server, 0, false; }
    let node = tree.nodes[index];
    for i in node.attribute_start..node.attribute_start + node.attribute_count {
        let attribute = tree.attributes[i];
        let attr_key =
            tree.bytes[attribute.key_start..
                       attribute.key_start + attribute.key_length];
        if attr_key == key && attribute.is_jid {
            user.append(tree.bytes[attribute.jid_user_start..
                                   attribute.jid_user_start +
                                   attribute.jid_user_length]);
            server.append(tree.bytes[attribute.jid_server_start..
                                     attribute.jid_server_start +
                                     attribute.jid_server_length]);
            return user, server, attribute.jid_device, true;
        }
    }
    return user, server, 0, false;
}

fn node_child(tree: BinaryNodeTree&, parent: i64, tag: u8[:]) -> i64 {
    for i in tree.nodes.len {
        if tree.nodes[i].parent == parent && node_tag(tree, i) == tag {
            return i;
        }
    }
    return -1;
}

fn node_children(tree: BinaryNodeTree&, parent: i64) -> i64[>..] {
    var out: i64[>..] = [];
    for i in tree.nodes.len {
        if tree.nodes[i].parent == parent { out.push(i); }
    }
    return out;
}

// Compact one-line rendering for logs: tag, attributes, child tags.
fn node_describe(tree: BinaryNodeTree&, index: i64) -> u8[>..] {
    var out: u8[>..] = [];
    if index < 0 || index >= tree.nodes.len { return out; }
    out.append(node_tag(tree, index));
    let node = tree.nodes[index];
    for i in node.attribute_start..node.attribute_start + node.attribute_count {
        let attribute = tree.attributes[i];
        let key = tree.bytes[attribute.key_start..
                             attribute.key_start + attribute.key_length];
        out.append(" ");
        out.append(key);
        out.append("=");
        let value, value_ok = node_attribute(tree, index, key);
        if value_ok { out.append(value); }
    }
    let children = node_children(tree, index);
    if children.len > 0 {
        out.append(" {");
        for child in children {
            out.append(" ");
            out.append(node_tag(tree, child));
        }
        out.append(" }");
    } else if node.has_content {
        out.append(" (");
        format(out, node.content_length);
        out.append(" bytes)");
    }
    return out;
}
