import goose_wa from "../";
import os;

fn main() {
    let device, ok = goose_wa::new_device_identity();
    assert(ok);
    assert(device.registration_id > 0);
    assert(device.registration_id < 16384);
    // Signed prekey signature verifies against the identity key.
    var message: u8[>..] = [];
    message.push(5);
    message.append(device.signed_prekey.pub);
    assert(goose_wa::xeddsa_verify(
        device.identity.pub, message, device.signed_prekey_sig));
    // Serialization round trip preserves keys and ids.
    let bytes = goose_wa::device_identity_bytes(device);
    let loaded, loaded_ok = goose_wa::device_identity_from_bytes(bytes);
    assert(loaded_ok);
    assert(loaded.noise.pub == device.noise.pub);
    assert(loaded.identity.pub == device.identity.pub);
    assert(loaded.signed_prekey.pub == device.signed_prekey.pub);
    assert(loaded.registration_id == device.registration_id);
    assert(loaded.adv_secret == device.adv_secret);
    // File persistence round trip.
    let path = "/tmp/goose-wa-identity-test.bin";
    delete_file(path);
    let created, created_ok =
        goose_wa::load_or_create_device_identity(path);
    assert(created_ok);
    let reloaded, reloaded_ok =
        goose_wa::load_or_create_device_identity(path);
    assert(reloaded_ok);
    assert(reloaded.identity.pub == created.identity.pub);
    delete_file(path);
    // Version 2 fields (LID and account identity) round trip, and a
    // version 1 file still loads with them empty.
    var paired = device;
    paired.jid_user = "6281234567890";
    paired.device_id = 3;
    paired.lid_user = "123456789012345";
    paired.account_identity = "account-identity-bytes";
    let paired_bytes = goose_wa::device_identity_bytes(paired);
    let paired_loaded, paired_ok =
        goose_wa::device_identity_from_bytes(paired_bytes);
    assert(paired_ok);
    assert(paired_loaded.jid_user == "6281234567890");
    assert(paired_loaded.device_id == 3);
    assert(paired_loaded.lid_user == "123456789012345");
    assert(paired_loaded.account_identity == "account-identity-bytes");
    var v1_bytes: u8[>..] = [];
    v1_bytes.append(paired_bytes[..144 + paired.jid_user.len]);
    v1_bytes[4] = 1;
    let v1_loaded, v1_ok = goose_wa::device_identity_from_bytes(v1_bytes);
    assert(v1_ok);
    assert(v1_loaded.jid_user == "6281234567890");
    assert(v1_loaded.lid_user.len == 0);
    assert(v1_loaded.account_identity.len == 0);

    // Pairing code alphabet encoding is 8 chars for 5 bytes.
    var code_bytes: u8[5] = [0; 5];
    assert(goose_wa::linking_base32_encode(code_bytes) == "11111111");
}
