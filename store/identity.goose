import os;

namespace goose_wa;

// Persistent device identity: noise key, identity key, signed prekey and
// registration id, generated once and stored in a flat binary file with
// owner-only permissions handled by the caller directory. Layout v2:
//   magic "GWID" | version u8 | registration_id u32be | signed_prekey_id u32be
//   noise_priv 32 | identity_priv 32 | signed_prekey_priv 32
//   adv_secret 32 | jid_user_len u8 | jid_user | device u16be
//   lid_user_len u8 | lid_user | account_identity_len u16be | account_identity
// Version 1 files end after the device id; they load with an empty LID and
// account identity, which later logins and pair-success fill in. The account
// identity is the ADVSignedDeviceIdentity protobuf from pair-success (with
// our device signature), sent as the device-identity node on pkmsg stanzas.
// Public keys are derived on load, never stored.

struct DeviceIdentity {
    noise:             KeyPair,
    identity:          KeyPair,
    signed_prekey:     KeyPair,
    signed_prekey_sig: u8[64],
    registration_id:   u32,
    signed_prekey_id:  u32,
    adv_secret:        u8[32],
    jid_user:          u8[..32],
    device_id:         u16,
    lid_user:          u8[..32],
    account_identity:  u8[..512],
}

fn empty_device_identity() -> DeviceIdentity {
    return DeviceIdentity {
        noise:             KeyPair { priv: [0; 32], pub: [0; 32] },
        identity:          KeyPair { priv: [0; 32], pub: [0; 32] },
        signed_prekey:     KeyPair { priv: [0; 32], pub: [0; 32] },
        signed_prekey_sig: [0; 64],
        registration_id:   0,
        signed_prekey_id:  1,
        adv_secret:        [0; 32],
        jid_user:          "",
        device_id:         0,
        lid_user:          "",
        account_identity:  "",
    };
}

fn new_device_identity() -> DeviceIdentity, bool {
    var device = empty_device_identity();
    var ok = false;
    device.noise, ok = new_key_pair();
    if !ok { return device, false; }
    device.identity, ok = new_key_pair();
    if !ok { return device, false; }
    device.signed_prekey, ok = new_key_pair();
    if !ok { return device, false; }
    var random: u8[36] = [0; 36];
    if !random_bytes(random) { return device, false; }
    device.registration_id =
        ((random[0] as u32) << 24) | ((random[1] as u32) << 16) |
        ((random[2] as u32) << 8) | (random[3] as u32);
    device.registration_id = device.registration_id & 16383;
    if device.registration_id == 0 { device.registration_id = 1; }
    for i in 32 { device.adv_secret[i] = random[4 + i]; }
    var signed_message: u8[>..] = [];
    signed_message.push(5);
    signed_message.append(device.signed_prekey.pub);
    device.signed_prekey_sig, ok =
        xeddsa_sign(device.identity.priv, signed_message);
    return device, ok;
}

fn device_identity_bytes(device: DeviceIdentity) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("GWID");
    out.push(2);
    out.push((device.registration_id >> 24) as! u8);
    out.push((device.registration_id >> 16) as! u8);
    out.push((device.registration_id >> 8) as! u8);
    out.push(device.registration_id as! u8);
    out.push((device.signed_prekey_id >> 24) as! u8);
    out.push((device.signed_prekey_id >> 16) as! u8);
    out.push((device.signed_prekey_id >> 8) as! u8);
    out.push(device.signed_prekey_id as! u8);
    out.append(device.noise.priv);
    out.append(device.identity.priv);
    out.append(device.signed_prekey.priv);
    out.append(device.adv_secret);
    out.push(device.jid_user.len as! u8);
    out.append(device.jid_user);
    out.push((device.device_id >> 8) as! u8);
    out.push(device.device_id as! u8);
    out.push(device.lid_user.len as! u8);
    out.append(device.lid_user);
    out.push((device.account_identity.len >> 8) as! u8);
    out.push(device.account_identity.len as! u8);
    out.append(device.account_identity);
    return out;
}

fn device_identity_from_bytes(data: const u8[:]) -> DeviceIdentity, bool {
    var device = empty_device_identity();
    // 4 magic + 1 version + 4 + 4 + 32*4 + 1 length + 2 device
    if data.len < 144 { return device, false; }
    if data[..4] != "GWID" || (data[4] != 1 && data[4] != 2) {
        return device, false;
    }
    let version = data[4];
    device.registration_id =
        ((data[5] as u32) << 24) | ((data[6] as u32) << 16) |
        ((data[7] as u32) << 8) | (data[8] as u32);
    device.signed_prekey_id =
        ((data[9] as u32) << 24) | ((data[10] as u32) << 16) |
        ((data[11] as u32) << 8) | (data[12] as u32);
    var ok = false;
    device.noise, ok = key_pair_from_private(data[13..45]);
    if !ok { return device, false; }
    device.identity, ok = key_pair_from_private(data[45..77]);
    if !ok { return device, false; }
    device.signed_prekey, ok = key_pair_from_private(data[77..109]);
    if !ok { return device, false; }
    for i in 32 { device.adv_secret[i] = data[109 + i]; }
    let jid_len = data[141] as i64;
    if jid_len > 32 || data.len < 144 + jid_len { return device, false; }
    device.jid_user = data[142..142 + jid_len];
    device.device_id =
        ((data[142 + jid_len] as u16) << 8) | (data[143 + jid_len] as u16);
    var cursor = 144 + jid_len;
    if version == 1 {
        if data.len != cursor { return device, false; }
    } else {
        if cursor >= data.len { return device, false; }
        let lid_len = data[cursor] as i64;
        cursor += 1;
        if lid_len > 32 || cursor + lid_len + 2 > data.len {
            return device, false;
        }
        device.lid_user = data[cursor..cursor + lid_len];
        cursor += lid_len;
        let account_len =
            ((data[cursor] as i64) << 8) | (data[cursor + 1] as i64);
        cursor += 2;
        if account_len > 512 || cursor + account_len != data.len {
            return device, false;
        }
        device.account_identity = data[cursor..cursor + account_len];
    }
    var signed_message: u8[>..] = [];
    signed_message.push(5);
    signed_message.append(device.signed_prekey.pub);
    device.signed_prekey_sig, ok =
        xeddsa_sign(device.identity.priv, signed_message);
    return device, ok;
}

fn save_device_identity(path: u8[:], device: DeviceIdentity) -> bool {
    return write_file_atomic(path, device_identity_bytes(device));
}

fn load_device_identity(path: u8[:]) -> DeviceIdentity, bool {
    var data: u8[>..] = [];
    if !read_file(path, data) {
        return empty_device_identity(), false;
    }
    return device_identity_from_bytes(data);
}

// Load the identity at path, generating and persisting a fresh one when
// the file does not exist yet.
fn load_or_create_device_identity(path: u8[:]) -> DeviceIdentity, bool {
    let existing, found = load_device_identity(path);
    if found { return existing, true; }
    let created, created_ok = new_device_identity();
    if !created_ok { return created, false; }
    if !save_device_identity(path, created) { return created, false; }
    return created, true;
}
