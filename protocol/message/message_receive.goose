import std;

namespace goose_wa;

struct IncomingText {
    id:                       u8[..128],
    chat:                     JID,
    sender:                   JID,
    sender_pn:                JID,
    sender_lid:               JID,
    timestamp:                i64,
    push_name:                u8[..128],
    enc_type:                 u8[..16],
    is_from_me:               bool,
    is_group:                 bool,
    decrypted:                bool,
    has_image:                bool,
    image:                    ImageInfo,
    has_sticker:              bool,
    sticker:                  StickerInfo,
    has_audio:                bool,
    audio:                    AudioInfo,
    has_document:             bool         = false,
    document:                 DocumentInfo = DocumentInfo {},
    has_video:                bool         = false,
    video:                    VideoInfo    = VideoInfo {},
    has_quote:                bool,
    quoted:                   QuotedMessage,
    has_reaction:             bool,
    reaction:                 ReactionInfo,
    has_interactive_response: bool,
    interactive_response:     InteractiveResponse,
    text:                     u8[>..],
}

fn copy_jid_attribute(out: BinaryNodeTree&, out_node: i64, key: u8[:],
                      tree: BinaryNodeTree&, node: i64) -> bool {
    let user, server, device, ok = node_jid_attribute(tree, node, key);
    if !ok { return false; }
    return binary_node_add_jid_attribute(
        out, out_node, key,
        JID { user: user, device: device, server: server });
}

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

fn add_retry_prekey_node(tree: BinaryNodeTree&, parent: i64, tag: u8[:],
                         id: u32, pub: u8[:], signature: u8[:]) {
    let key_node = binary_node_add(tree, parent, tag);
    let id_node = binary_node_add(tree, key_node, "id");
    binary_node_set_content(tree, id_node, prekey_id_bytes(id));
    let value_node = binary_node_add(tree, key_node, "value");
    binary_node_set_content(tree, value_node, pub);
    if signature.len == 64 {
        let signature_node = binary_node_add(tree, key_node, "signature");
        binary_node_set_content(tree, signature_node, signature);
    }
}

fn send_retry_receipt(transport: Transport&, session: NoiseSession&,
                      device:     DeviceIdentity, store: SignalStore&,
                      store_path: u8[:], tree: BinaryNodeTree&,
                      retry_count: i64, include_keys: bool) -> bool {
    let id, id_ok = node_attribute(tree, 0, "id");
    if !id_ok || retry_count >= 5 { return false; }
    var receipt = BinaryNodeTree {};
    let root = binary_node_add(receipt, -1, "receipt");
    binary_node_add_attribute(receipt, root, "id", id);
    let from, from_ok = jid_from_node(tree, 0, "from");
    if from_ok {
        binary_node_add_jid_attribute(receipt, root, "to", from);
    }
    copy_jid_attribute(receipt, root, "recipient", tree, 0);
    copy_jid_attribute(receipt, root, "participant", tree, 0);
    binary_node_add_attribute(receipt, root, "type", "retry");
    let retry_node = binary_node_add(receipt, root, "retry");
    var count_text: u8[>..] = [];
    format(count_text, retry_count);
    binary_node_add_attribute(receipt, retry_node, "count", count_text);
    binary_node_add_attribute(receipt, retry_node, "id", id);
    let time_value, time_ok = node_attribute(tree, 0, "t");
    if time_ok {
        binary_node_add_attribute(receipt, retry_node, "t", time_value);
    }
    binary_node_add_attribute(receipt, retry_node, "v", "1");
    let registration_node = binary_node_add(receipt, root, "registration");
    var registration: u8[4] = [
        (device.registration_id >> 24) as! u8,
        (device.registration_id >> 16) as! u8,
        (device.registration_id >> 8) as! u8,
        device.registration_id as! u8,
    ];
    binary_node_set_content(receipt, registration_node, registration);
    if retry_count > 1 || include_keys {
        let _, generated_ok = signal_generate_prekeys(store, 1);
        var prekey_index: i64 = -1;
        for i in store.prekeys.len {
            if !store.prekeys[i].uploaded { prekey_index = i; break; }
        }
        if generated_ok && prekey_index >= 0 {
            let keys_node = binary_node_add(receipt, root, "keys");
            let type_node = binary_node_add(receipt, keys_node, "type");
            var type_byte: u8[1] = [5];
            binary_node_set_content(receipt, type_node, type_byte);
            let identity_node =
                binary_node_add(receipt, keys_node, "identity");
            binary_node_set_content(
                receipt, identity_node, device.identity.pub);
            add_retry_prekey_node(
                receipt, keys_node, "key",
                store.prekeys[prekey_index].id,
                store.prekeys[prekey_index].key_pair.pub, "");
            add_retry_prekey_node(
                receipt, keys_node, "skey", device.signed_prekey_id,
                device.signed_prekey.pub, device.signed_prekey_sig);
            if device.account_identity.len > 0 {
                let identity_blob_node =
                    binary_node_add(receipt, keys_node, "device-identity");
                binary_node_set_content(
                    receipt, identity_blob_node, device.account_identity);
            }
            if store_path.len > 0 { save_signal_store(store_path, store); }
        }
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
            ciphertext:  [], mac: [0; 8], without_mac: [],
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
            ciphertext:  [], mac: [0; 8], without_mac: [],
        };
        let parsed_ok = signal_parse_message(content, parsed);
        if !parsed_ok { return out, false; }
        let plaintext, decrypt_ok = signal_decrypt_message(
            store.sessions[index], device, parsed);
        if !decrypt_ok { return out, false; }
        out.append(plaintext);
        return out, true;
    }
    return out, false;
}

fn handle_incoming_message(transport: Transport&, session: NoiseSession&,
                           device: DeviceIdentity, store: SignalStore&,
                           store_path: u8[:], tree: BinaryNodeTree&)
    -> IncomingText, bool {
    var incoming = IncomingText {
        id:                       "", chat: JID { .. }, sender: JID { .. },
        sender_pn:                JID { .. }, sender_lid: JID { .. }, timestamp: 0,
        push_name:                "", enc_type: "", is_from_me: false, is_group: false,
        decrypted:                false, has_image: false, image: ImageInfo {},
        has_sticker:              false, sticker: StickerInfo {}, has_audio: false,
        audio:                    AudioInfo {}, has_quote: false, quoted: QuotedMessage {},
        has_reaction:             false, reaction: ReactionInfo {},
        has_interactive_response: false,
        interactive_response:     InteractiveResponse {}, text: [],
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
        incoming.is_group = from.server == SERVER_GROUP;
        incoming.is_from_me = is_own_jid(device, sender);
    } else if is_own_jid(device, from) {
        incoming.is_from_me = true;
        let recipient, recipient_ok = jid_from_node(tree, 0, "recipient");
        if recipient_ok { chat = to_non_ad(recipient); }
    }
    incoming.chat = chat;
    incoming.sender = sender;
    var learned = lid_pn_harvest_node(store, tree, 0);
    if lid_pn_remember_own(store, device) { learned += 1; }
    let resolved_pn, resolved_pn_ok = resolve_lid_to_pn(store, sender);
    if resolved_pn_ok { incoming.sender_pn = resolved_pn; }
    let resolved_lid, resolved_lid_ok = resolve_pn_to_lid(store, sender);
    if resolved_lid_ok { incoming.sender_lid = resolved_lid; }
    if learned > 0 && store_path.len > 0 {
        save_signal_store(store_path, store);
    }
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
    var any_decrypted = false;
    var decryptable = false;
    var missing_sender_key = false;
    var retry_count: i64 = 1;
    for child in node_children(tree, 0) {
        if node_tag(tree, child) != "enc" { continue; }
        recognized = true;
        let enc_type, type_ok = node_attribute(tree, child, "type");
        if !type_ok { continue; }
        if enc_type.len <= 16 && incoming.enc_type.len == 0 {
            incoming.enc_type = enc_type;
        }
        let count_value, count_ok = node_attribute(tree, child, "count");
        if count_ok {
            let parsed_count, parsed_ok = parse_int(count_value);
            if parsed_ok && parsed_count >= retry_count {
                retry_count = parsed_count + 1;
            }
        }
        let content, content_ok = node_content(tree, child);
        if !content_ok { continue; }
        var padded: u8[>..] = [];
        var decrypt_ok = false;
        if enc_type == "pkmsg" || enc_type == "msg" {
            decryptable = true;
            padded, decrypt_ok = decrypt_enc_node(
                store, device, encryption_sender, enc_type, content);
        } else if enc_type == "skmsg" && incoming.is_group {
            decryptable = true;
            if sender_key_record_index(
                store, jid_string(chat), encryption_sender) < 0 {
                missing_sender_key = true;
            }
            padded, decrypt_ok = sender_key_decrypt(
                store, jid_string(chat), encryption_sender, content);
        } else {
            continue;
        }
        if !decrypt_ok { continue; }
        let plaintext, unpad_ok = wa_unpad_message(padded);
        if !unpad_ok { continue; }
        any_decrypted = true;
        if enc_type.len <= 16 { incoming.enc_type = enc_type; }
        if incoming.is_group {
            let axolotl, _, distribution_ok =
                wa_parse_sender_key_distribution(plaintext);
            if distribution_ok {
                sender_key_process_distribution(
                    store, jid_string(chat), encryption_sender, axolotl);
            }
        }
        let text, text_ok = wa_parse_text_message(plaintext);
        if text_ok {
            incoming.text = copy(text);
            incoming.decrypted = true;
        }
        var image = ImageInfo {};
        if parse_image_info(plaintext, image) {
            incoming.has_image = true;
            incoming.image = image;
            incoming.decrypted = true;
            if image.caption.len > 0 {
                incoming.text = copy(image.caption);
            }
        }
        var sticker = StickerInfo {};
        if parse_sticker_info(plaintext, sticker) {
            incoming.has_sticker = true;
            incoming.sticker = sticker;
            incoming.decrypted = true;
        }
        var audio = AudioInfo {};
        if parse_audio_info(plaintext, audio) {
            incoming.has_audio = true;
            incoming.audio = audio;
            incoming.decrypted = true;
        }
        var document = DocumentInfo {};
        if parse_document_info(plaintext, document) {
            incoming.has_document = true;
            incoming.document = document;
            incoming.decrypted = true;
            if document.caption.len > 0 {
                incoming.text = copy(document.caption);
            }
        }
        var video = VideoInfo {};
        if parse_video_info(plaintext, video) {
            incoming.has_video = true;
            incoming.video = video;
            incoming.decrypted = true;
            if video.caption.len > 0 {
                incoming.text = copy(video.caption);
            }
        }
        var quoted = QuotedMessage {};
        if parse_quoted_info(plaintext, quoted) {
            incoming.has_quote = true;
            incoming.quoted = quoted;
            incoming.decrypted = true;
        }
        var reaction = ReactionInfo {};
        if parse_reaction_info(plaintext, reaction) {
            incoming.has_reaction = true;
            incoming.reaction = reaction;
            incoming.decrypted = true;
        }
        var interactive_response = InteractiveResponse {};
        if parse_interactive_response(plaintext, interactive_response) {
            incoming.has_interactive_response = true;
            incoming.interactive_response = interactive_response;
            incoming.decrypted = true;
            if interactive_response.id.len > 0 {
                incoming.text = copy(interactive_response.id);
            }
        }
        if store_path.len > 0 { save_signal_store(store_path, store); }
    }
    if any_decrypted {
        if !incoming.decrypted { incoming.decrypted = true; }
        send_delivery_receipt(
            transport, session, tree, incoming.is_from_me);
        return incoming, true;
    }
    if decryptable {
        send_retry_receipt(
            transport, session, device, store, store_path, tree,
            retry_count, missing_sender_key);
    }
    if recognized {
        send_stanza_ack(transport, session, tree, 0);
    } else {
        send_stanza_ack(transport, session, tree, 0);
    }
    return incoming, true;
}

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
