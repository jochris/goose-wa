import goose_wa from "../";
import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";
import os;


fn bundle_for(device: goose_wa::DeviceIdentity,
              store: goose_wa::SignalStore&) -> goose_wa::PreKeyBundle {
    var bundle = signal::empty_prekey_bundle();
    bundle.registration_id = device.registration_id;
    bundle.signed_prekey_id = device.signed_prekey_id;
    bundle.signed_prekey_pub = device.signed_prekey.pub;
    bundle.signed_prekey_sig = device.signed_prekey_sig;
    bundle.identity_pub = device.identity.pub;
    if store.prekeys.len > 0 {
        bundle.has_prekey = true;
        bundle.prekey_id = store.prekeys[0].id;
        bundle.prekey_pub = store.prekeys[0].key_pair.pub;
    }
    return bundle;
}

fn encrypt_text(store: goose_wa::SignalStore&,
                device: goose_wa::DeviceIdentity, to: goose_wa::JID,
                text: u8[:]) -> u8[>..], bool {
    let index = signal::signal_session_for_jid(store, to);
    let padded, pad_ok =
        signal::wa_pad_message(signal::wa_text_message_bytes(text));
    assert(pad_ok);
    let content, is_prekey, encrypt_ok =
        signal::signal_encrypt(store.sessions[index], device, padded);
    assert(encrypt_ok);
    return content, is_prekey;
}

fn decrypt_text(store: goose_wa::SignalStore&,
                device: goose_wa::DeviceIdentity, from: goose_wa::JID,
                enc_type: u8[:], content: u8[:]) -> u8[>..], bool {
    let padded, decrypt_ok = signal::decrypt_enc_node(
        store, device, from, enc_type, content);
    if !decrypt_ok { return [], false; }
    let plaintext, unpad_ok = signal::wa_unpad_message(padded);
    assert(unpad_ok);
    return signal::wa_parse_text_message(plaintext);
}

fn main() {
    let alice, alice_ok = signal::new_device_identity();
    let bob, bob_ok = signal::new_device_identity();
    assert(alice_ok && bob_ok);
    let alice_jid = signal::new_jid("111111111111111", "lid");
    let bob_jid = signal::new_jid("222222222222222", "lid");
    var alice_store = goose_wa::SignalStore {};
    var bob_store = goose_wa::SignalStore {};
    let generated, generated_ok =
        signal::signal_generate_prekeys(bob_store, 5);
    assert(generated_ok && generated == 5);
    let bob_prekeys_before = bob_store.prekeys.len;

    assert(signal::signal_process_bundle(
        alice_store, alice, bob_jid, bundle_for(bob, bob_store)));
    let first, first_is_prekey =
        encrypt_text(alice_store, alice, bob_jid, "halo bob");
    assert(first_is_prekey);
    let first_text, first_ok =
        decrypt_text(bob_store, bob, alice_jid, "pkmsg", first);
    assert(first_ok && first_text == "halo bob");
    assert(bob_store.prekeys.len == bob_prekeys_before - 1);

    let reply, reply_is_prekey =
        encrypt_text(bob_store, bob, alice_jid, "halo alice");
    assert(!reply_is_prekey);
    let reply_text, reply_ok =
        decrypt_text(alice_store, alice, bob_jid, "msg", reply);
    assert(reply_ok && reply_text == "halo alice");

    let second, second_is_prekey =
        encrypt_text(alice_store, alice, bob_jid, "pesan kedua");
    assert(!second_is_prekey);
    let second_text, second_ok =
        decrypt_text(bob_store, bob, alice_jid, "msg", second);
    assert(second_ok && second_text == "pesan kedua");

    let third, _ = encrypt_text(alice_store, alice, bob_jid, "ketiga");
    let fourth, _ = encrypt_text(alice_store, alice, bob_jid, "keempat");
    let fourth_text, fourth_ok =
        decrypt_text(bob_store, bob, alice_jid, "msg", fourth);
    assert(fourth_ok && fourth_text == "keempat");
    let third_text, third_ok =
        decrypt_text(bob_store, bob, alice_jid, "msg", third);
    assert(third_ok && third_text == "ketiga");

    let fifth, _ = encrypt_text(alice_store, alice, bob_jid, "kelima");
    var tampered: u8[>..] = [];
    tampered.append(fifth);
    tampered[tampered.len - 1] = tampered[tampered.len - 1] ^ 1;
    let _, tamper_ok =
        decrypt_text(bob_store, bob, alice_jid, "msg", tampered);
    assert(!tamper_ok);
    let fifth_text, fifth_ok =
        decrypt_text(bob_store, bob, alice_jid, "msg", fifth);
    assert(fifth_ok && fifth_text == "kelima");

    let bytes = signal::signal_store_bytes(alice_store);
    var reloaded = goose_wa::SignalStore {};
    assert(signal::signal_store_from_bytes(bytes, reloaded));
    assert(reloaded.sessions.len == 1);
    let after_reload, _ =
        encrypt_text(bob_store, bob, alice_jid, "setelah reload");
    let reload_text, reload_ok =
        decrypt_text(reloaded, alice, bob_jid, "msg", after_reload);
    assert(reload_ok && reload_text == "setelah reload");

    signal::signal_store_privacy_token(
        reloaded, "222222222222222", "lid", "token-bytes", 12345);
    let token, token_ok =
        signal::signal_privacy_token(reloaded, bob_jid);
    assert(token_ok && token == "token-bytes");

    let dsm = signal::wa_device_sent_text_bytes(
        "222222222222222@lid", "salinan sendiri");
    let dsm_text, dsm_ok = signal::wa_parse_text_message(dsm);
    assert(dsm_ok && dsm_text == "salinan sendiri");

    var tree = goose_wa::BinaryNodeTree {};
    let user_node = signal::binary_node_add(tree, -1, "user");
    let registration_node =
        signal::binary_node_add(tree, user_node, "registration");
    var registration: u8[4] = [0, 0, 0, 42];
    signal::binary_node_set_content(tree, registration_node, registration);
    let identity_node =
        signal::binary_node_add(tree, user_node, "identity");
    signal::binary_node_set_content(tree, identity_node, bob.identity.pub);
    signal::add_prekey_node(
        tree, user_node, "key", 7, bob_store.prekeys[0].key_pair.pub, "");
    signal::add_prekey_node(
        tree, user_node, "skey", bob.signed_prekey_id,
        bob.signed_prekey.pub, bob.signed_prekey_sig);
    let bundle, bundle_ok = signal::parse_prekey_bundle(tree, user_node, 0);
    assert(bundle_ok);
    assert(bundle.registration_id == 42);
    assert(bundle.has_prekey && bundle.prekey_id == 7);
    assert(bundle.signed_prekey_id == bob.signed_prekey_id);
    assert(bundle.identity_pub == bob.identity.pub);

    let path = "/tmp/goose-wa-signal-test.bin";
    delete_file(path);
    assert(signal::save_signal_store(path, bob_store));
    var loaded = goose_wa::SignalStore {};
    assert(signal::load_signal_store(path, loaded));
    assert(loaded.sessions.len == bob_store.sessions.len);
    assert(loaded.prekeys.len == bob_store.prekeys.len);
    delete_file(path);
}
