import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";

fn main() {
    var store = goose_wa::SignalStore {};
    let lid = signal::new_jid("111111111111111", "lid");
    let pn = signal::new_user_jid("6281111111111");
    assert(goose_wa::is_lid_jid(lid));
    assert(goose_wa::is_pn_jid(pn));
    assert(!goose_wa::is_pn_jid(lid));
    let missing, missing_ok = goose_wa::resolve_lid_to_pn(store, lid);
    assert(!missing_ok);
    assert(missing.user.len == 0);
    assert(goose_wa::lid_pn_remember_pair(store, pn, lid));
    assert(!goose_wa::lid_pn_remember_pair(store, lid, pn));
    assert(store.lid_mappings.len == 1);
    let resolved, resolved_ok = goose_wa::resolve_lid_to_pn(
        store, signal::with_device(lid, 3));
    assert(resolved_ok);
    assert(resolved.user == "6281111111111");
    assert(resolved.server == "s.whatsapp.net");
    assert(resolved.device == 3);
    let back, back_ok = goose_wa::resolve_pn_to_lid(store, pn);
    assert(back_ok);
    assert(back.user == "111111111111111");
    assert(back.server == "lid");
    let same, same_ok = goose_wa::resolve_lid_to_pn(store, pn);
    assert(same_ok && same.user == pn.user);

    var tree = goose_wa::BinaryNodeTree {};
    let root = signal::binary_node_add(tree, -1, "message");
    goose_wa::binary_node_add_jid_attribute(
        tree, root, "from",
        signal::new_jid("120363000000000000", "g.us"));
    goose_wa::binary_node_add_jid_attribute(
        tree, root, "participant",
        signal::with_device(
            signal::new_jid("222222222222222", "lid"), 2));
    goose_wa::binary_node_add_jid_attribute(
        tree, root, "participant_pn",
        signal::new_user_jid("6282222222222"));
    assert(goose_wa::lid_pn_harvest_node(store, tree, root) == 1);
    let group_pn, group_pn_ok = goose_wa::resolve_lid_to_pn(
        store, signal::new_jid("222222222222222", "lid"));
    assert(group_pn_ok && group_pn.user == "6282222222222");

    var dm = goose_wa::BinaryNodeTree {};
    let dm_root = signal::binary_node_add(dm, -1, "message");
    goose_wa::binary_node_add_jid_attribute(
        dm, dm_root, "from", signal::new_user_jid("6283333333333"));
    goose_wa::binary_node_add_jid_attribute(
        dm, dm_root, "sender_lid",
        signal::new_jid("333333333333333", "lid"));
    assert(goose_wa::lid_pn_harvest_node(store, dm, dm_root) == 1);

    var info = goose_wa::GroupInfo { jid: goose_wa::JID { .. } };
    info.participants.push(signal::new_jid("444444444444444", "lid"));
    info.alternates.push(signal::new_user_jid("6284444444444"));
    info.participants.push(signal::new_user_jid("6285555555555"));
    info.alternates.push(signal::new_jid("555555555555555", "lid"));
    assert(goose_wa::lid_pn_remember_group(store, info) == 2);
    assert(store.lid_mappings.len == 5);

    let bytes = signal::signal_store_bytes(store);
    var loaded = goose_wa::SignalStore {};
    assert(signal::signal_store_from_bytes(bytes, loaded));
    assert(loaded.lid_mappings.len == 5);
    let persisted, persisted_ok = goose_wa::resolve_lid_to_pn(
        loaded, signal::new_jid("444444444444444", "lid"));
    assert(persisted_ok && persisted.user == "6284444444444");
    print("ok");
}
