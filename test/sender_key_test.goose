import goose_wa from "../";
import os;

// Group sender-key simulation: distribution, skmsg encrypt/decrypt,
// out-of-order delivery through skipped keys, signature tamper
// rejection, store persistence (including loading a version 1 store),
// the participant list hash, and group node parsing.

fn encrypt_group_text(store: goose_wa::SignalStore&, group: u8[:],
                      own: goose_wa::JID, text: u8[:]) -> u8[>..] {
    let padded, pad_ok =
        goose_wa::wa_pad_message(goose_wa::wa_text_message_bytes(text));
    assert(pad_ok);
    let content, encrypt_ok =
        goose_wa::sender_key_encrypt(store, group, own, padded);
    assert(encrypt_ok);
    return content;
}

fn decrypt_group_text(store: goose_wa::SignalStore&, group: u8[:],
                      sender: goose_wa::JID, content: u8[:])
    -> u8[>..], bool {
    let padded, decrypt_ok =
        goose_wa::sender_key_decrypt(store, group, sender, content);
    if !decrypt_ok { return [], false; }
    let plaintext, unpad_ok = goose_wa::wa_unpad_message(padded);
    assert(unpad_ok);
    return goose_wa::wa_parse_text_message(plaintext);
}

fn main() {
    let group = "120363000000000000@g.us";
    let alice = goose_wa::with_device(
        goose_wa::new_jid("111111111111111", "lid"), 3);
    let bob = goose_wa::with_device(
        goose_wa::new_jid("222222222222222", "lid"), 0);
    var alice_store = goose_wa::SignalStore {};
    var bob_store = goose_wa::SignalStore {};

    // Alice creates her sender key and encrypts one message before
    // distributing, so the distribution carries iteration 1.
    let record = goose_wa::sender_key_ensure_own(alice_store, group, alice);
    assert(record >= 0);
    let zeroth = encrypt_group_text(alice_store, group, alice, "nol");
    let distribution = goose_wa::wa_sender_key_distribution_bytes(
        group,
        goose_wa::sender_key_distribution_bytes(
            alice_store.sender_keys[record].states[0]));

    // Bob extracts and processes the distribution message the way the
    // receive path does.
    let axolotl, inside_group, distribution_ok =
        goose_wa::wa_parse_sender_key_distribution(distribution);
    assert(distribution_ok && inside_group == group);
    assert(goose_wa::sender_key_process_distribution(
        bob_store, group, alice, axolotl));

    // The pre-distribution message is too old for Bob's chain.
    let _, zeroth_ok = decrypt_group_text(bob_store, group, alice, zeroth);
    assert(!zeroth_ok);

    // In-order decrypt.
    let first = encrypt_group_text(alice_store, group, alice, "satu");
    let first_text, first_ok =
        decrypt_group_text(bob_store, group, alice, first);
    assert(first_ok && first_text == "satu");

    // Out-of-order delivery: decrypt the third message first, then
    // the skipped second one from its stored message key.
    let second = encrypt_group_text(alice_store, group, alice, "dua");
    let third = encrypt_group_text(alice_store, group, alice, "tiga");
    let third_text, third_ok =
        decrypt_group_text(bob_store, group, alice, third);
    assert(third_ok && third_text == "tiga");
    let second_text, second_ok =
        decrypt_group_text(bob_store, group, alice, second);
    assert(second_ok && second_text == "dua");
    // Replaying a consumed message fails.
    let _, replay_ok = decrypt_group_text(bob_store, group, alice, second);
    assert(!replay_ok);

    // A tampered signature is rejected and does not move the chain.
    let fourth = encrypt_group_text(alice_store, group, alice, "empat");
    var tampered: u8[>..] = [];
    tampered.append(fourth);
    tampered[tampered.len - 1] = tampered[tampered.len - 1] ^ 1;
    let _, tamper_ok = decrypt_group_text(bob_store, group, alice, tampered);
    assert(!tamper_ok);
    let fourth_text, fourth_ok =
        decrypt_group_text(bob_store, group, alice, fourth);
    assert(fourth_ok && fourth_text == "empat");

    // Wrong group or wrong sender device has no record.
    let fifth = encrypt_group_text(alice_store, group, alice, "lima");
    let _, wrong_group_ok = decrypt_group_text(
        bob_store, "999@g.us", alice, fifth);
    assert(!wrong_group_ok);
    let _, wrong_sender_ok = decrypt_group_text(
        bob_store, group, bob, fifth);
    assert(!wrong_sender_ok);

    // Store persistence: Bob's record (with the chain position)
    // survives a round trip, and Alice keeps encrypting after reload
    // with the next iteration.
    let bob_bytes = goose_wa::signal_store_bytes(bob_store);
    var bob_reloaded = goose_wa::SignalStore {};
    assert(goose_wa::signal_store_from_bytes(bob_bytes, bob_reloaded));
    assert(bob_reloaded.sender_keys.len == 1);
    let fifth_text, fifth_ok =
        decrypt_group_text(bob_reloaded, group, alice, fifth);
    assert(fifth_ok && fifth_text == "lima");

    let alice_bytes = goose_wa::signal_store_bytes(alice_store);
    var alice_reloaded = goose_wa::SignalStore {};
    assert(goose_wa::signal_store_from_bytes(alice_bytes, alice_reloaded));
    let sixth = encrypt_group_text(alice_reloaded, group, alice, "enam");
    let sixth_text, sixth_ok =
        decrypt_group_text(bob_reloaded, group, alice, sixth);
    assert(sixth_ok && sixth_text == "enam");

    // Skipped keys persist too: jump ahead, reload, then decrypt the
    // skipped message.
    let seventh = encrypt_group_text(alice_reloaded, group, alice, "tujuh");
    let eighth = encrypt_group_text(alice_reloaded, group, alice, "delapan");
    let eighth_text, eighth_ok =
        decrypt_group_text(bob_reloaded, group, alice, eighth);
    assert(eighth_ok && eighth_text == "delapan");
    var bob_again = goose_wa::SignalStore {};
    assert(goose_wa::signal_store_from_bytes(
        goose_wa::signal_store_bytes(bob_reloaded), bob_again));
    let seventh_text, seventh_ok =
        decrypt_group_text(bob_again, group, alice, seventh);
    assert(seventh_ok && seventh_text == "tujuh");

    // A version 1 store (no sender-key section) still loads, and
    // saving it upgrades to version 2.
    var v1: u8[>..] = [];
    v1.append("GWSG");
    v1.push(1);
    v1.append([0, 0, 0, 7]);       // next_prekey_id
    v1.append([0, 0]);             // prekey_count
    v1.append([0, 0]);             // token_count
    v1.append([0, 0]);             // session_count
    var legacy = goose_wa::SignalStore {};
    assert(goose_wa::signal_store_from_bytes(v1, legacy));
    assert(legacy.next_prekey_id == 7);
    assert(legacy.sender_keys.len == 0);
    let upgraded = goose_wa::signal_store_bytes(legacy);
    assert(upgraded[4] == 2);
    var legacy_reloaded = goose_wa::SignalStore {};
    assert(goose_wa::signal_store_from_bytes(upgraded, legacy_reloaded));

    // Participant list hash against a known vector (sorted AD
    // strings, SHA-256, first six bytes, raw base64).
    let devices: goose_wa::JID[2] = [
        goose_wa::new_user_jid("111"),
        goose_wa::with_device(goose_wa::new_jid("222", "lid"), 1),
    ];
    assert(goose_wa::participant_list_hash(devices) == "2:uNItmLQh");
    let reversed: goose_wa::JID[2] = [devices[1], devices[0]];
    assert(goose_wa::participant_list_hash(reversed) == "2:uNItmLQh");

    // Group node parsing: participants with lid / phone_number
    // alternates, subject, and addressing mode.
    var tree = goose_wa::BinaryNodeTree {};
    let group_node = goose_wa::binary_node_add(tree, -1, "group");
    goose_wa::binary_node_add_attribute(tree, group_node, "id",
                                        "120363000000000000");
    goose_wa::binary_node_add_attribute(tree, group_node, "subject",
                                        "Grup Uji");
    goose_wa::binary_node_add_attribute(tree, group_node,
                                        "addressing_mode", "lid");
    let first_participant =
        goose_wa::binary_node_add(tree, group_node, "participant");
    goose_wa::binary_node_add_jid_attribute(
        tree, first_participant, "jid",
        goose_wa::new_jid("111111111111111", "lid"));
    goose_wa::binary_node_add_jid_attribute(
        tree, first_participant, "phone_number",
        goose_wa::new_user_jid("6281111111111"));
    let second_participant =
        goose_wa::binary_node_add(tree, group_node, "participant");
    goose_wa::binary_node_add_jid_attribute(
        tree, second_participant, "jid",
        goose_wa::new_user_jid("6282222222222"));
    goose_wa::binary_node_add_jid_attribute(
        tree, second_participant, "lid",
        goose_wa::new_jid("222222222222222", "lid"));
    var info = goose_wa::GroupInfo { jid: goose_wa::JID { .. } };
    assert(goose_wa::parse_group_node(tree, group_node, info));
    assert(info.jid.server == "g.us");
    assert(info.jid.user == "120363000000000000");
    assert(info.subject == "Grup Uji");
    assert(info.addressing_mode == "lid");
    assert(info.participants.len == 2);
    assert(info.participants[0].server == "lid");
    assert(info.alternates[0].server == "s.whatsapp.net");
    assert(info.participants[1].server == "s.whatsapp.net");
    assert(info.alternates[1].server == "lid");
    assert(info.alternates[1].user == "222222222222222");
}
