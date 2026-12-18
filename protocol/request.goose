import os;
import std;

namespace goose_wa;

// Request/response plumbing over the single socket: nodes that arrive
// while waiting for an IQ result or a message ack are queued as raw
// frames and handed to the main receive loop afterwards, the way
// whatsmeow's response waiters separate them from event dispatch.

root struct PendingNodes {
    bytes:   u8[>..]  = [],
    starts:  i64[>..] = [],
    lengths: i64[>..] = [],
    head:    i64      = 0,
}

fn pending_push(pending: PendingNodes&, frame: u8[:]) {
    pending.starts.push(pending.bytes.len);
    pending.lengths.push(frame.len);
    pending.bytes.append(frame);
}

fn pending_count(pending: PendingNodes&) -> i64 {
    return pending.starts.len - pending.head;
}

fn decode_node_frame(frame: u8[:], tree: BinaryNodeTree&) -> bool {
    if frame.len < 2 { return false; }
    if (frame[0] & 2) != 0 {
        let inflated, inflate_ok = zlib_inflate(frame[1..]);
        if !inflate_ok { return false; }
        let end, decode_ok = codec_decode_nodes(inflated, 0, tree);
        return decode_ok && end == inflated.len;
    }
    let end, decode_ok = codec_decode_nodes(frame, 1, tree);
    return decode_ok && end == frame.len;
}

fn pending_pop_frame(pending: PendingNodes&, frame: u8[>..]&) -> bool {
    if pending.head >= pending.starts.len { return false; }
    let start = pending.starts[pending.head];
    let length = pending.lengths[pending.head];
    frame = [];
    frame.append(pending.bytes[start..start + length]);
    pending.head += 1;
    if pending.head == pending.starts.len {
        pending.bytes = [];
        pending.starts = [];
        pending.lengths = [];
        pending.head = 0;
    }
    return true;
}

fn pending_pop(pending: PendingNodes&, tree: BinaryNodeTree&) -> bool {
    if pending.head >= pending.starts.len { return false; }
    let start = pending.starts[pending.head];
    let length = pending.lengths[pending.head];
    var frame: u8[>..] = [];
    frame.append(pending.bytes[start..start + length]);
    pending.head += 1;
    if pending.head == pending.starts.len {
        pending.bytes = [];
        pending.starts = [];
        pending.lengths = [];
        pending.head = 0;
    }
    return decode_node_frame(frame, tree);
}

// Receive and decode one node, also returning the raw frame so callers
// can queue it. Status: 1 node, 0 timeout, -1 error.
fn receive_node_timeout(transport: Transport&, session: NoiseSession&,
                        tree: BinaryNodeTree&, frame: u8[>..]&,
                        timeout_ms: i64) -> i64 {
    let received, status =
        noise_receive_timeout(transport, session, timeout_ms);
    if status != 1 { return status; }
    frame = [];
    frame.append(received);
    if !decode_node_frame(frame, tree) {
        noise_set_error(session, "failed to decode binary node");
        return -1;
    }
    return 1;
}

// Next node for the main loop: queued nodes first, then the socket.
fn next_node(transport: Transport&, session: NoiseSession&,
             pending: PendingNodes&, tree: BinaryNodeTree&,
             timeout_ms: i64) -> i64 {
    if pending_count(pending) > 0 {
        if pending_pop(pending, tree) { return 1; }
        noise_set_error(session, "failed to decode queued node");
        return -1;
    }
    var frame: u8[>..] = [];
    return receive_node_timeout(transport, session, tree, frame, timeout_ms);
}

fn remaining_timeout(deadline_ms: i64) -> i64 {
    if deadline_ms < 0 { return -1; }
    let remaining = deadline_ms - time_ns() / 1000000;
    if remaining < 0 { return 0; }
    return remaining;
}

// Stanzas that arrive while waiting are acked immediately (the server
// drops connections that leave offline stanzas unacked) and queued as
// raw frames for the main loop to decrypt and receipt afterwards.
fn ack_queued_stanza(transport: Transport&, session: NoiseSession&,
                     tree: BinaryNodeTree&) {
    let tag = node_tag(tree, 0);
    if tag == "message" || tag == "receipt" || tag == "notification" ||
       tag == "call" || tag == "status" {
        send_stanza_ack(transport, session, tree, 0);
    }
}

// Wait for the IQ result/error with the given id. Pings are answered,
// everything else is queued for the main loop.
fn wait_for_iq(transport: Transport&, session: NoiseSession&,
               pending: PendingNodes&, id: u8[:], tree: BinaryNodeTree&,
               timeout_ms: i64) -> bool {
    var deadline_ms: i64 = -1;
    if timeout_ms >= 0 { deadline_ms = time_ns() / 1000000 + timeout_ms; }
    // The response may already be queued from an earlier wait.
    var queued = pending_count(pending);
    var held: u8[>..] = [];
    var held_starts: i64[>..] = [];
    var held_lengths: i64[>..] = [];
    var found = false;
    for i in queued {
        var frame: u8[>..] = [];
        if !pending_pop_frame(pending, frame) { break; }
        if decode_node_frame(frame, tree) &&
           node_tag(tree, 0) == "iq" {
            let response_id, id_ok = node_attribute(tree, 0, "id");
            if id_ok && response_id == id {
                found = true;
                break;
            }
        }
        held_starts.push(held.len);
        held_lengths.push(frame.len);
        held.append(frame);
    }
    for i in held_starts.len {
        pending_push(
            pending, held[held_starts[i]..held_starts[i] + held_lengths[i]]);
    }
    if found { return true; }
    loop {
        var frame: u8[>..] = [];
        let status = receive_node_timeout(
            transport, session, tree, frame,
            remaining_timeout(deadline_ms));
        if status != 1 { return false; }
        if node_tag(tree, 0) == "iq" {
            let response_id, id_ok = node_attribute(tree, 0, "id");
            if id_ok && response_id == id {
                return true;
            }
            if is_ping(tree) {
                answer_ping(transport, session, tree);
                continue;
            }
        }
        ack_queued_stanza(transport, session, tree);
        pending_push(pending, frame);
    }
}

// Send an IQ node and wait for its result. The request tree must carry
// the id attribute; the response lands in the response tree.
fn send_iq_and_wait(transport: Transport&, session: NoiseSession&,
                    pending: PendingNodes&, request: BinaryNodeTree&,
                    id: u8[:], response: BinaryNodeTree&,
                    timeout_ms: i64) -> bool {
    if !send_node(transport, session, request) { return false; }
    return wait_for_iq(transport, session, pending, id, response, timeout_ms);
}

fn iq_is_error(tree: BinaryNodeTree&) -> bool {
    let type_value, type_ok = node_attribute(tree, 0, "type");
    return type_ok && type_value == "error";
}

struct RequestIds {
    prefix:  u8[..32],
    counter: u64,
}

fn new_request_ids() -> RequestIds {
    var random: u8[4] = [0; 4];
    random_bytes(random);
    var prefix: u8[>..] = [];
    prefix.append("goose-");
    for byte in random {
        format(prefix, byte);
        prefix.push('-');
    }
    return RequestIds { prefix: prefix, counter: 0 };
}

fn next_request_id(ids: RequestIds&) -> u8[>..] {
    ids.counter += 1;
    var out: u8[>..] = [];
    out.append(ids.prefix);
    format(out, ids.counter);
    return out;
}

fn hex_encode_upper(data: u8[:]) -> u8[>..] {
    let digits = "0123456789ABCDEF";
    var out: u8[>..] = [];
    for byte in data {
        out.push(digits[(byte >> 4) as i64]);
        out.push(digits[(byte & 15) as i64]);
    }
    return out;
}

// Message id in the web format: 3EB0 plus 18 hex chars from a hash of
// the timestamp, our user id, and random bytes, like whatsmeow.
fn generate_message_id(own_user: u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    var random: u8[16] = [0; 16];
    if !random_bytes(random) { return out, false; }
    var input: u8[>..] = [];
    let seconds = time_ns() / 1000000000;
    for shift in 8 {
        input.push((seconds >> (56 - shift * 8)) as! u8);
    }
    input.append(own_user);
    input.append("@c.us");
    input.append(random);
    let hash, hash_ok = sha256(input);
    if !hash_ok { return out, false; }
    out.append("3EB0");
    out.append(hex_encode_upper(hash[..9]));
    return out, true;
}

// Recursive one-node-per-line rendering for logs and debugging.
recursive fn node_describe_tree(tree: BinaryNodeTree&, index: i64, depth: i64,
                      out: u8[>..]&) {
    for i in depth { out.append("  "); }
    out.append(node_describe(tree, index));
    out.push('\n');
    for child in tree.nodes.len {
        if tree.nodes[child].parent == index {
            node_describe_tree(tree, child, depth + 1, out);
        }
    }
}

fn node_tree_string(tree: BinaryNodeTree&) -> u8[>..] {
    var out: u8[>..] = [];
    if tree.nodes.len > 0 { node_describe_tree(tree, 0, 0, out); }
    return out;
}
