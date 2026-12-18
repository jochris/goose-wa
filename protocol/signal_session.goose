namespace goose_wa;

// Signal session state and the X3DH / double-ratchet key agreement,
// following libsignal's session builder and ratchet (version 3). One
// session per Signal address (user[_agent] + device). Sessions keep up
// to eight receiver chains and 64 skipped message keys, which covers
// out-of-order delivery for text messages without a full record archive.

struct ReceiverChain {
    ratchet_pub: u8[32],
    chain_key:   u8[32],
    counter:     u32,
    active:      bool,
}

struct SkippedMessageKey {
    ratchet_pub: u8[32],
    counter:     u32,
    material:    u8[80],
    active:      bool,
}

struct SignalSession {
    address:                 u8[..80],
    device:                  u16,
    established:             bool,
    root_key:                u8[32],
    sender_ratchet:          KeyPair,
    sender_chain_key:        u8[32],
    sender_counter:          u32,
    previous_counter:        u32,
    receiver_chains:         ReceiverChain[8],
    receiver_chain_count:    i64,
    skipped:                 SkippedMessageKey[64],
    skipped_count:           i64,
    remote_identity_pub:     u8[32],
    remote_registration_id:  u32,
    sender_base_pub:         u8[32],
    has_unack:               bool,
    unack_has_prekey:        bool,
    unack_prekey_id:         u32,
    unack_signed_prekey_id:  u32,
    unack_base_pub:          u8[32],
}

// A prekey bundle fetched from the server for one device.
struct PreKeyBundle {
    registration_id:    u32,
    device_id:          u32,
    has_prekey:         bool,
    prekey_id:          u32,
    prekey_pub:         u8[32],
    signed_prekey_id:   u32,
    signed_prekey_pub:  u8[32],
    signed_prekey_sig:  u8[64],
    identity_pub:       u8[32],
}

struct OneTimePreKey {
    id:       u32,
    key_pair: KeyPair,
    uploaded: bool,
}

struct PrivacyToken {
    user:      u8[..64],
    server:    u8[..64],
    token:     u8[..256],
    timestamp: i64,
}

root struct SignalStore {
    sessions:       SignalSession[>..]    = [],
    prekeys:        OneTimePreKey[>..]    = [],
    privacy_tokens: PrivacyToken[>..]     = [],
    sender_keys:    SenderKeyRecord[>..]  = [],
    next_prekey_id: u32                   = 1,
}

fn empty_receiver_chain() -> ReceiverChain {
    return ReceiverChain {
        ratchet_pub: [0; 32], chain_key: [0; 32], counter: 0, active: false,
    };
}

fn empty_skipped_key() -> SkippedMessageKey {
    return SkippedMessageKey {
        ratchet_pub: [0; 32], counter: 0, material: [0; 80], active: false,
    };
}

fn empty_signal_session(address: u8[:], device: u16) -> SignalSession {
    return SignalSession {
        address:                address,
        device:                 device,
        established:            false,
        root_key:               [0; 32],
        sender_ratchet:         KeyPair { priv: [0; 32], pub: [0; 32] },
        sender_chain_key:       [0; 32],
        sender_counter:         0,
        previous_counter:       0,
        receiver_chains:        [empty_receiver_chain(); 8],
        receiver_chain_count:   0,
        skipped:                [empty_skipped_key(); 64],
        skipped_count:          0,
        remote_identity_pub:    [0; 32],
        remote_registration_id: 0,
        sender_base_pub:        [0; 32],
        has_unack:              false,
        unack_has_prekey:       false,
        unack_prekey_id:        0,
        unack_signed_prekey_id: 0,
        unack_base_pub:         [0; 32],
    };
}

fn signal_session_index(store: SignalStore&, address: u8[:], device: u16)
    -> i64 {
    for i in store.sessions.len {
        if store.sessions[i].address == address &&
           store.sessions[i].device == device {
            return i;
        }
    }
    return -1;
}

// Index of the session for a device JID, creating an empty one if needed.
fn signal_session_for_jid(store: SignalStore&, jid: JID) -> i64 {
    let address = signal_address_user(jid);
    let index = signal_session_index(store, address, jid.device);
    if index >= 0 { return index; }
    store.sessions.push(empty_signal_session(address, jid.device));
    return store.sessions.len - 1;
}

fn signal_has_session(store: SignalStore&, jid: JID) -> bool {
    let address = signal_address_user(jid);
    let index = signal_session_index(store, address, jid.device);
    return index >= 0 && store.sessions[index].established;
}

fn signal_add_receiver_chain(session: SignalSession&, ratchet_pub: u8[:],
                             chain_key: u8[:]) {
    for i in session.receiver_chain_count {
        if session.receiver_chains[i].ratchet_pub == ratchet_pub {
            for j in 32 {
                session.receiver_chains[i].chain_key[j] = chain_key[j];
            }
            session.receiver_chains[i].counter = 0;
            session.receiver_chains[i].active = true;
            return;
        }
    }
    var slot = session.receiver_chain_count;
    if slot >= 8 {
        // Evict the oldest chain.
        for i in 7 {
            session.receiver_chains[i] = session.receiver_chains[i + 1];
        }
        slot = 7;
    } else {
        session.receiver_chain_count += 1;
    }
    for j in 32 {
        session.receiver_chains[slot].ratchet_pub[j] = ratchet_pub[j];
        session.receiver_chains[slot].chain_key[j] = chain_key[j];
    }
    session.receiver_chains[slot].counter = 0;
    session.receiver_chains[slot].active = true;
}

fn signal_receiver_chain_index(session: SignalSession&, ratchet_pub: u8[:])
    -> i64 {
    for i in session.receiver_chain_count {
        if session.receiver_chains[i].active &&
           session.receiver_chains[i].ratchet_pub == ratchet_pub {
            return i;
        }
    }
    return -1;
}

// HKDF output split into the next root key and a chain key.
fn signal_ratchet_chain(root_key: u8[:], shared_secret: u8[:])
    -> u8[32], u8[32], bool {
    var new_root: u8[32]  = [0; 32];
    var chain_key: u8[32] = [0; 32];
    let derived, ok =
        hkdf_sha256(root_key, shared_secret, "WhisperRatchet", 64);
    if !ok { return new_root, chain_key, false; }
    for i in 32 {
        new_root[i] = derived[i];
        chain_key[i] = derived[32 + i];
    }
    return new_root, chain_key, true;
}

fn signal_x3dh_derived(master_secret: u8[:]) -> u8[32], u8[32], bool {
    var root_key: u8[32]  = [0; 32];
    var chain_key: u8[32] = [0; 32];
    let derived, ok = hkdf_sha256("", master_secret, "WhisperText", 64);
    if !ok { return root_key, chain_key, false; }
    for i in 32 {
        root_key[i] = derived[i];
        chain_key[i] = derived[32 + i];
    }
    return root_key, chain_key, true;
}

fn signal_master_secret_prefix() -> u8[>..] {
    var master: u8[>..] = [];
    for i in 32 { master.push(255); }
    return master;
}

fn signal_append_dh(master: u8[>..]&, priv: u8[:], pub: u8[:]) -> bool {
    let secret, ok = x25519(priv, pub);
    if !ok { return false; }
    master.append(secret);
    return true;
}

// Build a sender session from a fetched prekey bundle (X3DH as the
// initiator), replacing any previous session for the address. The
// session stays in the unacknowledged-prekey state, so encrypted
// messages are wrapped as pkmsg until a reply decrypts successfully.
fn signal_process_bundle(store: SignalStore&, device: DeviceIdentity,
                         jid: JID, bundle: PreKeyBundle) -> bool {
    var signed_message: u8[>..] = [];
    signed_message.push(5);
    signed_message.append(bundle.signed_prekey_pub);
    if !xeddsa_verify(bundle.identity_pub, signed_message,
                      bundle.signed_prekey_sig) {
        return false;
    }
    let base_key, base_ok = new_key_pair();
    let sending_ratchet, ratchet_ok = new_key_pair();
    if !base_ok || !ratchet_ok { return false; }
    var master = signal_master_secret_prefix();
    if !signal_append_dh(master, device.identity.priv,
                         bundle.signed_prekey_pub) { return false; }
    if !signal_append_dh(master, base_key.priv, bundle.identity_pub) {
        return false;
    }
    if !signal_append_dh(master, base_key.priv, bundle.signed_prekey_pub) {
        return false;
    }
    if bundle.has_prekey {
        if !signal_append_dh(master, base_key.priv, bundle.prekey_pub) {
            return false;
        }
    }
    let root0, chain0, derived_ok = signal_x3dh_derived(master);
    if !derived_ok { return false; }
    let shared, shared_ok =
        x25519(sending_ratchet.priv, bundle.signed_prekey_pub);
    if !shared_ok { return false; }
    let root_key, sender_chain, chain_ok =
        signal_ratchet_chain(root0, shared);
    if !chain_ok { return false; }
    let index = signal_session_for_jid(store, jid);
    var session = empty_signal_session(signal_address_user(jid), jid.device);
    session.established = true;
    session.root_key = root_key;
    session.sender_ratchet = sending_ratchet;
    session.sender_chain_key = sender_chain;
    session.remote_identity_pub = bundle.identity_pub;
    session.remote_registration_id = bundle.registration_id;
    session.sender_base_pub = base_key.pub;
    session.has_unack = true;
    session.unack_has_prekey = bundle.has_prekey;
    session.unack_prekey_id = bundle.prekey_id;
    session.unack_signed_prekey_id = bundle.signed_prekey_id;
    session.unack_base_pub = base_key.pub;
    signal_add_receiver_chain(session, bundle.signed_prekey_pub, chain0);
    store.sessions[index] = session;
    return true;
}

// Build a receiver session from an incoming prekey message (X3DH as the
// responder). Returns the one-time prekey id that was consumed, or -1
// when the message carried none. The caller removes it from the store
// after the bundled message decrypts.
fn signal_process_prekey_message(store: SignalStore&,
                                 device: DeviceIdentity, jid: JID,
                                 sender_identity_pub: u8[:],
                                 base_pub: u8[:], signed_prekey_id: u32,
                                 has_prekey: bool, prekey_id: u32,
                                 registration_id: u32) -> i64, bool {
    if signed_prekey_id != device.signed_prekey_id { return -1, false; }
    if sender_identity_pub.len != 32 || base_pub.len != 32 {
        return -1, false;
    }
    var one_time_priv: u8[32] = [0; 32];
    var found_prekey = false;
    if has_prekey {
        for prekey in store.prekeys {
            if prekey.id == prekey_id {
                one_time_priv = prekey.key_pair.priv;
                found_prekey = true;
            }
        }
        if !found_prekey { return -1, false; }
    }
    var master = signal_master_secret_prefix();
    if !signal_append_dh(master, device.signed_prekey.priv,
                         sender_identity_pub) { return -1, false; }
    if !signal_append_dh(master, device.identity.priv, base_pub) {
        return -1, false;
    }
    if !signal_append_dh(master, device.signed_prekey.priv, base_pub) {
        return -1, false;
    }
    if has_prekey {
        if !signal_append_dh(master, one_time_priv, base_pub) {
            return -1, false;
        }
    }
    let root_key, chain_key, derived_ok = signal_x3dh_derived(master);
    if !derived_ok { return -1, false; }
    let index = signal_session_for_jid(store, jid);
    var session = empty_signal_session(signal_address_user(jid), jid.device);
    session.established = true;
    session.root_key = root_key;
    session.sender_ratchet = device.signed_prekey;
    session.sender_chain_key = chain_key;
    for i in 32 {
        session.remote_identity_pub[i] = sender_identity_pub[i];
        session.sender_base_pub[i] = base_pub[i];
    }
    session.remote_registration_id = registration_id;
    store.sessions[index] = session;
    if has_prekey { return prekey_id as i64, true; }
    return -1, true;
}

fn signal_remove_prekey(store: SignalStore&, prekey_id: u32) {
    var kept: OneTimePreKey[>..] = [];
    for prekey in store.prekeys {
        if prekey.id != prekey_id { kept.push(prekey); }
    }
    store.prekeys = copy(kept);
}

// Generate one-time prekeys until at least count unuploaded ones exist,
// the way whatsmeow's GetOrGenPreKeys tops up a batch. Returns how many
// unuploaded prekeys are ready.
fn signal_generate_prekeys(store: SignalStore&, count: i64) -> i64, bool {
    var ready: i64 = 0;
    for prekey in store.prekeys {
        if !prekey.uploaded { ready += 1; }
    }
    while ready < count {
        let key_pair, ok = new_key_pair();
        if !ok { return ready, false; }
        store.prekeys.push(OneTimePreKey {
            id: store.next_prekey_id, key_pair: key_pair, uploaded: false,
        });
        store.next_prekey_id += 1;
        if store.next_prekey_id == 0 { store.next_prekey_id = 1; }
        ready += 1;
    }
    return ready, true;
}

fn signal_uploaded_prekey_count(store: SignalStore&) -> i64 {
    var count: i64 = 0;
    for prekey in store.prekeys {
        if prekey.uploaded { count += 1; }
    }
    return count;
}

fn signal_store_privacy_token(store: SignalStore&, user: u8[:],
                              server: u8[:], token: u8[:],
                              timestamp: i64) {
    if token.len == 0 || token.len > 256 { return; }
    for i in store.privacy_tokens.len {
        if store.privacy_tokens[i].user == user &&
           store.privacy_tokens[i].server == server {
            store.privacy_tokens[i].token = token;
            store.privacy_tokens[i].timestamp = timestamp;
            return;
        }
    }
    store.privacy_tokens.push(PrivacyToken {
        user: user, server: server, token: token, timestamp: timestamp,
    });
}

fn signal_privacy_token(store: SignalStore&, jid: JID) -> u8[>..], bool {
    var out: u8[>..] = [];
    for entry in store.privacy_tokens {
        if entry.user == jid.user && entry.server == jid.server {
            out.append(entry.token);
            return out, true;
        }
    }
    return out, false;
}
