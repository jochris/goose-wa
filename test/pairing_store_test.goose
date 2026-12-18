import goose_wa from "../";
import os;

fn count_commas(data: u8[:]) -> i64 {
    var count: i64 = 0;
    for byte in data {
        if byte == ',' { count += 1; }
    }
    return count;
}

fn main() {
    let device, device_ok = goose_wa::new_device_identity();
    assert(device_ok);

    var tree = goose_wa::BinaryNodeTree {};
    let root = goose_wa::binary_node_add(tree, -1, "iq");
    goose_wa::binary_node_add_attribute(tree, root, "id", "pair-1");
    goose_wa::binary_node_add_attribute(tree, root, "type", "set");
    let pair_device = goose_wa::binary_node_add(tree, root, "pair-device");
    let ref_one = goose_wa::binary_node_add(tree, pair_device, "ref");
    goose_wa::binary_node_set_content(tree, ref_one, "ref-one");
    let ref_two = goose_wa::binary_node_add(tree, pair_device, "ref");
    goose_wa::binary_node_set_content(tree, ref_two, "ref-two");
    assert(goose_wa::pair_qr_ref_count(tree) == 2);
    let first_ref, first_ref_ok = goose_wa::pair_qr_ref_at(tree, 0);
    assert(first_ref_ok && first_ref == "ref-one");
    let missing_ref, missing_ref_ok = goose_wa::pair_qr_ref_at(tree, 2);
    assert(!missing_ref_ok && missing_ref.len == 0);

    var qr = goose_wa::PairQrState {};
    assert(goose_wa::pair_qr_capture(qr, tree));
    assert(goose_wa::pair_qr_remaining(qr) == 2);
    let payload, payload_ok = goose_wa::pair_qr_current(qr, device);
    assert(payload_ok);
    assert(payload[..8] == "ref-one,");
    assert(count_commas(payload) == 3);
    assert(payload.len == 8 + 44 + 1 + 44 + 1 + 44);
    assert(goose_wa::pair_qr_advance(qr));
    let second, second_ok = goose_wa::pair_qr_current(qr, device);
    assert(second_ok && second[..8] == "ref-two,");
    assert(!goose_wa::pair_qr_advance(qr));
    assert(goose_wa::pair_qr_remaining(qr) == 0);
    goose_wa::pair_qr_reset(qr);
    assert(!qr.active && qr.refs.len == 0);

    var pairing = goose_wa::PairingState {};
    var transport = goose_wa::Transport {};
    var session = goose_wa::NoiseSession {};
    var mutable_device = device;
    assert(goose_wa::pairing_handle_node(
        transport, session, mutable_device, pairing, qr, tree) ==
           goose_wa::PairWaitStatus.QrRefreshed);
    assert(qr.active && goose_wa::pair_qr_remaining(qr) == 2);
    var ping = goose_wa::BinaryNodeTree {};
    let ping_root = goose_wa::binary_node_add(ping, -1, "iq");
    goose_wa::binary_node_add_attribute(ping, ping_root, "id", "ping-1");
    goose_wa::binary_node_add(ping, ping_root, "ping");
    assert(goose_wa::pairing_handle_node(
        transport, session, mutable_device, pairing, qr, ping) ==
           goose_wa::PairWaitStatus.Waiting);
    var ended = goose_wa::BinaryNodeTree {};
    goose_wa::binary_node_add(ended, -1, "failure");
    assert(goose_wa::pairing_handle_node(
        transport, session, mutable_device, pairing, qr, ended) ==
           goose_wa::PairWaitStatus.StreamEnded);

    var paired = device;
    paired.jid_user = "6281234567890";
    paired.device_id = 9;
    paired.lid_user = "123456789012345";
    paired.account_identity = "account-identity";
    var logout = goose_wa::BinaryNodeTree {};
    assert(goose_wa::logout_node(paired, "logout-1", logout));
    assert(goose_wa::node_tag(logout, 0) == "iq");
    let xmlns, xmlns_ok = goose_wa::node_attribute(logout, 0, "xmlns");
    assert(xmlns_ok && xmlns == "md");
    let remove = goose_wa::node_child(logout, 0, "remove-companion-device");
    assert(remove >= 0);
    let reason, reason_ok =
        goose_wa::node_attribute(logout, remove, "reason");
    assert(reason_ok && reason == "user_initiated");
    let jid_user, jid_server, jid_device, jid_ok =
        goose_wa::node_jid_attribute(logout, remove, "jid");
    assert(jid_ok && jid_user == "6281234567890");
    assert(jid_server == "s.whatsapp.net" && jid_device == 9);
    var unpaired = device;
    var empty_logout = goose_wa::BinaryNodeTree {};
    assert(!goose_wa::logout_node(unpaired, "logout-2", empty_logout));
    assert(goose_wa::device_clear_pairing(paired));
    assert(paired.jid_user.len == 0 && paired.device_id == 0);
    assert(paired.lid_user.len == 0);
    assert(paired.account_identity.len == 0);

    var store = goose_wa::SignalStore {};
    let ready, ready_ok = goose_wa::store_generate_prekeys(store, 5);
    assert(ready_ok && ready == 5);
    assert(goose_wa::store_prekey_count(store) == 5);
    assert(goose_wa::store_ready_prekey_count(store) == 5);
    let first_prekey_id = store.prekeys[0].id;
    assert(goose_wa::store_has_prekey(store, first_prekey_id));
    assert(goose_wa::store_mark_prekey_uploaded(store, first_prekey_id));
    assert(goose_wa::store_uploaded_prekey_count(store) == 1);
    assert(goose_wa::store_prune_uploaded_prekeys(store) == 1);
    assert(goose_wa::store_delete_prekey(store, store.prekeys[0].id));
    assert(!goose_wa::store_delete_prekey(store, 999999));
    assert(goose_wa::store_prekey_count(store) == 3);

    let alice = goose_wa::with_device(
        goose_wa::new_user_jid("6281111111111"), 2);
    let alice_main = goose_wa::new_user_jid("6281111111111");
    goose_wa::signal_session_for_jid(store, alice);
    goose_wa::signal_session_for_jid(store, alice_main);
    assert(goose_wa::store_session_count(store) == 2);
    assert(!goose_wa::store_has_session(store, alice));
    assert(goose_wa::store_prune_unestablished_sessions(store) == 2);
    goose_wa::signal_session_for_jid(store, alice);
    goose_wa::signal_session_for_jid(store, alice_main);
    assert(goose_wa::store_delete_session(store, alice));
    assert(goose_wa::store_session_count(store) == 1);
    assert(goose_wa::store_delete_sessions_for_user(store, alice) == 1);
    assert(goose_wa::store_session_count(store) == 0);

    let group = "120363000000000000@g.us";
    let own = goose_wa::new_user_jid("6281234567890");
    goose_wa::sender_key_ensure_own(store, group, own);
    assert(goose_wa::store_sender_key_count(store) == 1);
    assert(goose_wa::store_has_sender_key(store, group, own));
    assert(goose_wa::store_delete_sender_key(store, group, own));
    goose_wa::sender_key_ensure_own(store, group, own);
    goose_wa::sender_key_ensure_own(store, "120363111111111111@g.us", own);
    assert(goose_wa::store_clear_sender_keys_for_group(store, group) == 1);
    assert(goose_wa::store_clear_sender_keys(store) == 1);

    let lid = goose_wa::new_jid("111111111111111", "lid");
    let pn = goose_wa::new_user_jid("6281111111111");
    assert(goose_wa::store_remember_lid_pn(store, lid, pn));
    assert(goose_wa::store_lid_mapping_count(store) == 1);
    assert(goose_wa::store_forget_lid(store, lid));
    assert(goose_wa::store_remember_lid_pn(store, lid, pn));
    assert(goose_wa::store_forget_pn(store, pn));
    assert(goose_wa::store_remember_lid_pn(store, lid, pn));
    assert(goose_wa::store_clear_lid_mappings(store) == 1);
    assert(goose_wa::store_remember_lid_pn(store, lid, pn));

    let stats = goose_wa::store_stats(store);
    assert(stats.prekeys == 3);
    assert(stats.lid_mappings == 1);
    assert(stats.sessions == 0 && stats.sender_keys == 0);

    var backup_device = device;
    backup_device.jid_user = "6281234567890";
    backup_device.device_id = 9;
    let backup, backup_ok =
        goose_wa::store_backup_bytes(backup_device, store);
    assert(backup_ok && backup[..5] == "GWBAK");
    var restored_device = goose_wa::empty_device_identity();
    var restored_store = goose_wa::SignalStore {};
    assert(goose_wa::store_backup_from_bytes(
        backup, restored_device, restored_store));
    assert(restored_device.jid_user == "6281234567890");
    assert(restored_device.device_id == 9);
    assert(restored_device.identity.pub == backup_device.identity.pub);
    assert(goose_wa::store_prekey_count(restored_store) == 3);
    assert(goose_wa::store_lid_mapping_count(restored_store) == 1);
    var tampered: u8[>..] = [];
    tampered.append(backup);
    tampered[10] = tampered[10] ^ 255;
    var tamper_device = goose_wa::empty_device_identity();
    var tamper_store = goose_wa::SignalStore {};
    assert(!goose_wa::store_backup_from_bytes(
        tampered, tamper_device, tamper_store));

    let backup_path = "/tmp/goose-wa-backup-test.bin";
    let identity_path = "/tmp/goose-wa-backup-identity.bin";
    let store_path = "/tmp/goose-wa-backup-store.bin";
    delete_file(backup_path);
    delete_file(identity_path);
    delete_file(store_path);
    assert(goose_wa::save_store_backup(backup_path, backup_device, store));
    assert(goose_wa::restore_store_backup(
        backup_path, identity_path, store_path));
    let loaded_identity, loaded_identity_ok =
        goose_wa::load_device_identity(identity_path);
    assert(loaded_identity_ok);
    assert(loaded_identity.jid_user == "6281234567890");
    var loaded_store = goose_wa::SignalStore {};
    assert(goose_wa::load_signal_store(store_path, loaded_store));
    assert(goose_wa::store_prekey_count(loaded_store) == 3);
    let second_backup_path = "/tmp/goose-wa-backup-test-2.bin";
    delete_file(second_backup_path);
    assert(goose_wa::backup_store_files(
        identity_path, store_path, second_backup_path));
    var second_device = goose_wa::empty_device_identity();
    var second_store = goose_wa::SignalStore {};
    assert(goose_wa::load_store_backup(
        second_backup_path, second_device, second_store));
    assert(second_device.device_id == 9);
    delete_file(backup_path);
    delete_file(second_backup_path);
    delete_file(identity_path);
    delete_file(store_path);

    let cleared = goose_wa::store_clear_all(store);
    assert(cleared.prekeys == 3 && cleared.lid_mappings == 1);
    assert(goose_wa::store_prekey_count(store) == 0);
    assert(goose_wa::store_clear_prekeys(store) == 0);
    print("ok");
}
