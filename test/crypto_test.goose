import goose_wa from "../";

fn hex_bytes(text: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var i:   i64     = 0;
    while i + 1 < text.len {
        var hi: u8 = 0;
        var lo: u8 = 0;
        if text[i] >= '0' && text[i] <= '9' { hi = text[i] - '0'; }
        else { hi = text[i] - 'a' + 10; }
        if text[i + 1] >= '0' && text[i + 1] <= '9' { lo = text[i + 1] - '0'; }
        else { lo = text[i + 1] - 'a' + 10; }
        out.push((hi << 4) | lo);
        i += 2;
    }
    return out;
}

fn main() {
    // SHA-256("abc"), FIPS 180-4 example.
    let digest, digest_ok = goose_wa::sha256("abc");
    assert(digest_ok);
    assert(digest == hex_bytes(
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"));

    // X25519 RFC 7748 test vector.
    let alice_priv = hex_bytes(
        "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
    let alice_pub = hex_bytes(
        "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a");
    let bob_pub = hex_bytes(
        "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
    let alice, alice_ok = goose_wa::key_pair_from_private(alice_priv);
    assert(alice_ok);
    assert(alice.pub == alice_pub);
    let shared, shared_ok = goose_wa::x25519(alice_priv, bob_pub);
    assert(shared_ok);
    assert(shared == hex_bytes(
        "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"));

    // HKDF-SHA256 RFC 5869 test case 1.
    var ikm: u8[>..] = [];
    for i in 22 { ikm.push(11); }
    let salt = hex_bytes("000102030405060708090a0b0c");
    let info = hex_bytes("f0f1f2f3f4f5f6f7f8f9");
    let okm, okm_ok = goose_wa::hkdf_sha256(salt, ikm, info, 42);
    assert(okm_ok);
    assert(okm == hex_bytes(
        "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"));

    // AES-256-GCM round trip with AAD, and tamper rejection.
    var key: u8[>..] = [];
    for i in 32 { key.push(i as! u8); }
    var nonce: u8[>..] = [];
    for i in 12 { nonce.push((i + 40) as! u8); }
    let cipher, cipher_ok =
        goose_wa::aes_gcm_encrypt(key, nonce, "halo goose", "aad");
    assert(cipher_ok);
    assert(cipher.len == 10 + 16);
    let plain, plain_ok =
        goose_wa::aes_gcm_decrypt(key, nonce, cipher, "aad");
    assert(plain_ok);
    assert(plain == "halo goose");
    var tampered: u8[>..] = [];
    tampered.append(cipher);
    tampered[0] = tampered[0] ^ 1;
    let _, tamper_ok = goose_wa::aes_gcm_decrypt(key, nonce, tampered, "aad");
    assert(!tamper_ok);

    // AES-256-CTR round trip.
    var iv: u8[>..] = [];
    for i in 16 { iv.push((i + 7) as! u8); }
    let ctr, ctr_ok = goose_wa::aes_ctr_xor(key, iv, "pairing-code-wrap");
    assert(ctr_ok);
    let ctr_back, ctr_back_ok = goose_wa::aes_ctr_xor(key, iv, ctr);
    assert(ctr_back_ok);
    assert(ctr_back == "pairing-code-wrap");

    // PBKDF2-HMAC-SHA256, 1 iteration, RFC 7914 vector (first 32 bytes).
    let derived, derived_ok =
        goose_wa::pbkdf2_sha256("passwd", "salt", 1);
    assert(derived_ok);
    assert(derived == hex_bytes(
        "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc"));

    // XEdDSA sign/verify round trip and wrong-key rejection.
    let identity, identity_ok = goose_wa::new_key_pair();
    assert(identity_ok);
    let signature, signature_ok =
        goose_wa::xeddsa_sign(identity.priv, "signed prekey");
    assert(signature_ok);
    assert(goose_wa::xeddsa_verify(identity.pub, "signed prekey", signature));
    assert(!goose_wa::xeddsa_verify(identity.pub, "other message", signature));
    let other, other_ok = goose_wa::new_key_pair();
    assert(other_ok);
    assert(!goose_wa::xeddsa_verify(other.pub, "signed prekey", signature));

    // AES-256-CBC, NIST SP 800-38A F.2.5 first block (PKCS#7 padding
    // appends a full block after the 16-byte plaintext).
    let cbc_key = hex_bytes(
        "603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4");
    let cbc_iv = hex_bytes("000102030405060708090a0b0c0d0e0f");
    let cbc_plain = hex_bytes("6bc1bee22e409f96e93d7e117393172a");
    let cbc_cipher, cbc_ok =
        goose_wa::aes_cbc_encrypt(cbc_key, cbc_iv, cbc_plain);
    assert(cbc_ok);
    assert(cbc_cipher.len == 32);
    assert(cbc_cipher[..16] ==
           hex_bytes("f58c4c04d6e5f1ba779eabfb5f7bfbd6"));
    let cbc_back, cbc_back_ok =
        goose_wa::aes_cbc_decrypt(cbc_key, cbc_iv, cbc_cipher);
    assert(cbc_back_ok);
    assert(cbc_back == cbc_plain);
    var cbc_tampered: u8[>..] = [];
    cbc_tampered.append(cbc_cipher);
    cbc_tampered[cbc_tampered.len - 1] =
        cbc_tampered[cbc_tampered.len - 1] ^ 255;
    let _, cbc_tamper_ok =
        goose_wa::aes_cbc_decrypt(cbc_key, cbc_iv, cbc_tampered);
    assert(!cbc_tamper_ok);

    // MD5 of the WhatsApp web version string shape.
    let hash, hash_ok = goose_wa::md5("2.3000.1050728964");
    assert(hash_ok);
    assert(hash.len == 16);
}
