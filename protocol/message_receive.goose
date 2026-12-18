import std;

namespace goose_wa;

// Receiving one-to-one messages: decrypt pkmsg/msg enc nodes, send the
// delivery receipt, ack other stanzas, and store privacy tokens from
// notifications. Group sender-key messages are acknowledged but not
// decrypted yet.

struct IncomingText {
    id:           u8[..128],
    chat:         JID,
    sender:       JID,
    timestamp:    i64,
    push_name:    u8[..128],
    enc_type:     u8[..16],
    is_from_me:   bool,
    decrypted:    bool,
    text:         u8[>..],
}

fn copy_jid_attribute(out: BinaryNodeTree&, out_node: i64, key: u8[:],
                      tree: BinaryNodeTree&, node: i64) -> bool {
    let user, server, device, ok = node_jid_attribute(tree, node, key);
    if !ok { return false; }
    return binary_node_add_jid_attribute(
        out, out_node, key,
        JID { user: user, device: device, server: server });
}

// Ack a stanza the way whatsmeow's sendAck does.
fn send_stanza_ack(transport: Transport&, session: NoiseSession&,
                   tree: BinaryNodeTree&, error_code: i64) -> bool {
    let id, id_ok = node_attribute(tree, 0, "id");
    if !id_ok { return false; }
    var ack = BinaryNodeTree {};
    let root = binary_node_add(ack, -1, "ack");
    binary_node_add_attribute(ack, root, "class", node_tag(tree, 0));
    binary_node_add_attribute(ack, root, "id", id);
    let from, from_ok = jid_from_node(tree, 0, "from");
    if from_ok {
        binary_node_add_jid_attribute(ack, root, "to", from);
    }
    copy_jid_attribute(ack, root, "participant", tree, 0);
    copy_jid_attribute(ack, root, "recipient", tree, 0);
    if node_tag(tree, 0) != "message" {
        let type_value, type_ok = node_attribute(tree, 0, "type");
        if type_ok {
            binary_node_add_attribute(ack, root, "type", type_value);
        }
    }
    if error_code != 0 {
        var error_text: u8[>..] = [];
        format(error_text, error_code);
        binary_node_add_attribute(ack, root, "error", error_text);
    }
    return send_node(transport, session, ack);
}

// Delivery receipt for a decrypted message.
fn send_delivery_receipt(transport: Transport&, session: NoiseSession&,
                         tree: BinaryNodeTree&, is_from_me: bool) -> bool {
    let id, id_ok = node_attribute(tree, 0, "id");
    if !id_ok { return false; }
    var receipt = BinaryNodeTree {};
    let root = binary_node_add(receipt, -1, "receipt");
    binary_node_add_attribute(receipt, root, "id", id);
    let from_user, from_server, from_device, from_ok =
        node_jid_attribute(tree, 0, "from");
    if from_ok {
        binary_node_add_jid_attribute(
            receipt, root, "to",
            JID { user: from_user, device: from_device, server: from_server });
    }
    copy_jid_attribute(receipt, root, "recipient", tree, 0);
    copy_jid_attribute(receipt, root, "participant", tree, 0);
    if is_from_me {
        binary_node_add_attribute(receipt, root, "type", "sender");
    }
    return send_node(transport, session, receipt);
}

fn send_presence_available(transport: Transport&, session: NoiseSession&,
                           name: u8[:]) -> bool {
    var tree = BinaryNodeTree {};
    let root = binary_node_add(tree, -1, "presence");
    binary_node_add_attribute(tree, root, "type", "available");
    if name.len > 0 {
        binary_node_add_attribute(tree, root, "name", name);
    }
    return send_node(transport, session, tree);
}

fn jid_from_node(tree: BinaryNodeTree&, node: i64, key: u8[:])
    -> JID, bool {
    let user, server, device, ok = node_jid_attribute(tree, node, key);
    if !ok { return JID { .. }, false; }
    return JID { user: user, device: device, server: server }, true;
}

fn is_own_jid(device: DeviceIdentity, jid: JID) -> bool {
    if jid.user.len == 0 { return false; }
    if jid.user == device.jid_user { return true; }
    return device.lid_user.len > 0 && jid.user == device.lid_user;
}

// Decrypt the first pkmsg/msg enc child. On failure the previous
// session state is restored.
fn decrypt_enc_node(store: SignalStore&, device: DeviceIdentity,
                    sender: JID, enc_type: u8[:], content: u8[:])
    -> u8[>..], bool {
    var out: u8[>..] = [];
    let index = signal_session_for_jid(store, sender);
    let previous = store.sessions[index];
    if enc_type == "pkmsg" {
        let parsed, parsed_ok = signal_parse_prekey_message(content);
        if !parsed_ok { return out, false; }
        let same_session = previous.established &&
            previous.sender_base_pub == parsed.base_pub &&
            previous.remote_identity_pub == parsed.identity_pub;
        var consumed_prekey: i64 = -1;
        if !same_session {
            let consumed, process_ok = signal_process_prekey_message(
                store, device, sender, parsed.identity_pub, parsed.base_pub,
                parsed.signed_prekey_id, parsed.has_prekey,
                parsed.prekey_id, parsed.registration_id);
            if !process_ok {
                store.sessions[index] = previous;
                return out, false;
            }
            consumed_prekey = consumed;
        }
        var inner = ParsedSignalMessage {
            ratchet_pub: [0; 32], counter: 0, previous_counter: 0,
            ciphertext: [], mac: [0; 8], without_mac: [],
        };
        let inner_ok = signal_parse_message(parsed.message, inner);
        if !inner_ok {
            store.sessions[index] = previous;
            return out, false;
        }
        let plaintext, decrypt_ok = signal_decrypt_message(
            store.sessions[index], device, inner);
        if !decrypt_ok {
            store.sessions[index] = previous;
            return out, false;
        }
        if consumed_prekey >= 0 {
            signal_remove_prekey(store, consumed_prekey as u32);
        }
        out.append(plaintext);
        return out, true;
    }
    if enc_type == "msg" {
        if !previous.established { return out, false; }
        var parsed = ParsedSignalMessage {
            ratchet_pub: [0; 32], counter: 0, previous_counter: 0,
            ciphertext: [], mac: [0; 8], without_mac: [],
        };
        let parsed_ok = signal_parse_message(content, parsed);
        if !parsed_ok { return out, false; }
        return signal_decrypt_message(store.sessions[index], device, parsed);
    }
    return out, false;
}

// Handle one incoming <message> node: decrypt, receipt, and report.
// Returns the parsed message and whether it was a message node at all.
fn handle_incoming_message(transport: Transport&, session: NoiseSession&,
                           device: DeviceIdentity, store: SignalStore&,
                           store_path: u8[:], tree: BinaryNodeTree&)
    -> IncomingText, bool {
    var incoming = IncomingText {
        id: "", chat: JID { .. }, sender: JID { .. }, timestamp: 0,
        push_name: "", text: [], enc_type: "", is_from_me: false,
        decrypted: false,
    };
    if node_tag(tree, 0) != "message" { return incoming, false; }
    let id, id_ok = node_attribute(tree, 0, "id");
    if id_ok && id.len <= 128 { incoming.id = id; }
    let timestamp_value, timestamp_ok = node_attribute(tree, 0, "t");
    if timestamp_ok {
        let parsed, parsed_ok = parse_int(timestamp_value);
        if parsed_ok { incoming.timestamp = parsed; }
    }
    let push_name, push_ok = node_attribute(tree, 0, "notify");
    if push_ok && push_name.len <= 128 { incoming.push_name = push_name; }
    let from, from_ok = jid_from_node(tree, 0, "from");
    if !from_ok {
        send_stanza_ack(transport, session, tree, 487);
        return incoming, true;
    }
    var sender = from;
    var chat = to_non_ad(from);
    if from.server == SERVER_GROUP || from.server == SERVER_BROADCAST {
        let participant, participant_ok =
            jid_from_node(tree, 0, "participant");
        if participant_ok { sender = participant; }
        chat = from;
    } else if is_own_jid(device, from) {
        incoming.is_from_me = true;
        let recipient, recipient_ok = jid_from_node(tree, 0, "recipient");
        if recipient_ok { chat = to_non_ad(recipient); }
    }
    incoming.chat = chat;
    incoming.sender = sender;
    // Encryption identity: LID when the sender is addressed by phone
    // number but a sender_lid / participant_lid alt is present.
    var encryption_sender = sender;
    if sender.server == SERVER_USER {
        var alt, alt_ok = jid_from_node(tree, 0, "sender_lid");
        if !alt_ok {
            alt, alt_ok = jid_from_node(tree, 0, "participant_lid");
        }
        if alt_ok && alt.user.len > 0 {
            encryption_sender = with_device(alt, sender.device);
        }
    }
    var recognized = false;
    for child in node_children(tree, 0) {
        if node_tag(tree, child) != "enc" { continue; }
        let enc_type, type_ok = node_attribute(tree, child, "type");
        if !type_ok { continue; }
        if enc_type != "pkmsg" && enc_type != "msg" { continue; }
        recognized = true;
        if enc_type.len <= 16 { incoming.enc_type = enc_type; }
        let content, content_ok = node_content(tree, child);
        if !content_ok { continue; }
        let padded, decrypt_ok = decrypt_enc_node(
            store, device, encryption_sender, enc_type, content);
        if !decrypt_ok { continue; }
        let plaintext, unpad_ok = wa_unpad_message(padded);
        if !unpad_ok { continue; }
        let text, text_ok = wa_parse_text_message(plaintext);
        incoming.text = copy(text);
        incoming.decrypted = true;
        if store_path.len > 0 { save_signal_store(store_path, store); }
        send_delivery_receipt(
            transport, session, tree, incoming.is_from_me);
        return incoming, true;
    }
    // Nothing decryptable (group sender-key, unavailable, ...): ack so
    // the server does not redeliver forever.
    if recognized {
        send_stanza_ack(transport, session, tree, 0);
    } else {
        send_stanza_ack(transport, session, tree, 0);
    }
    return incoming, true;
}

// Store privacy tokens from a privacy_token notification. Returns how
// many tokens were stored.
fn handle_privacy_token_notification(store: SignalStore&,
                                     tree: BinaryNodeTree&) -> i64 {
    var stored: i64 = 0;
    if node_tag(tree, 0) != "notification" { return 0; }
    let type_value, type_ok = node_attribute(tree, 0, "type");
    if !type_ok || type_value != "privacy_token" { return 0; }
    var sender, sender_ok = jid_from_node(tree, 0, "sender_lid");
    if !sender_ok || sender.user.len == 0 {
        sender, sender_ok = jid_from_node(tree, 0, "from");
    }
    if !sender_ok { return 0; }
    let tokens_node = node_child(tree, 0, "tokens");
    if tokens_node < 0 { return 0; }
    for child in node_children(tree, tokens_node) {
        if node_tag(tree, child) != "token" { continue; }
        let token_type, token_type_ok = node_attribute(tree, child, "type");
        if !token_type_ok || token_type != "trusted_contact" { continue; }
        let token, token_ok = node_content(tree, child);
        if !token_ok { continue; }
        var timestamp: i64 = 0;
        let time_value, time_ok = node_attribute(tree, child, "t");
        if time_ok {
            let parsed, parsed_ok = parse_int(time_value);
            if parsed_ok { timestamp = parsed; }
        }
        signal_store_privacy_token(
            store, sender.user, sender.server, token, timestamp);
        stored += 1;
    }
    return stored;
}
