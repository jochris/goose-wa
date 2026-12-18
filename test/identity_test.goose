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
    // Pairing code alphabet encoding is 8 chars for 5 bytes.
    var code_bytes: u8[5] = [0; 5];
    assert(goose_wa::linking_base32_encode(code_bytes) == "11111111");
}
