import os;

namespace goose_wa;

// Cryptographic primitives for the Noise handshake and pairing, bound to
// libsodium and OpenSSL through extern blocks. Goose has no networking or
// crypto in its standard library yet, so these are the native seams; every
// protocol decision above them stays in Goose.

extern "libsodium.so.23" {
    fn sodium_init() -> i32;
    fn crypto_scalarmult_curve25519(q: u8&, n: const u8&, p: const u8&) -> i32;
    fn crypto_scalarmult_curve25519_base(q: u8&, n: const u8&) -> i32;
    fn crypto_scalarmult_ed25519_base_noclamp(q: u8&, n: const u8&) -> i32;
    fn crypto_core_ed25519_scalar_reduce(r: u8&, s: const u8&);
    fn crypto_core_ed25519_scalar_mul(z: u8&, x: const u8&, y: const u8&);
    fn crypto_core_ed25519_scalar_add(z: u8&, x: const u8&, y: const u8&);
    fn crypto_sign_ed25519_verify_detached(sig: const u8&, msg: const u8&,
                                           msg_len: u64, pk: const u8&) -> i32;
    fn crypto_hash_sha256(out: u8&, input: const u8&, len: u64) -> i32;
    fn crypto_hash_sha512(out: u8&, input: const u8&, len: u64) -> i32;
    fn crypto_auth_hmacsha256(out: u8&, input: const u8&, len: u64,
                              key: const u8&) -> i32;
}

extern "crypto" {
    fn EVP_CIPHER_CTX_new() -> u64;
    fn EVP_CIPHER_CTX_free(ctx: u64);
    fn EVP_aes_256_gcm() -> u64;
    fn EVP_aes_256_ctr() -> u64;
    fn EVP_aes_256_cbc() -> u64;
    fn EVP_EncryptInit_ex(ctx: u64, cipher: u64, engine: u64,
                          key: const u8&, iv: const u8&) -> i32;
    fn EVP_DecryptInit_ex(ctx: u64, cipher: u64, engine: u64,
                          key: const u8&, iv: const u8&) -> i32;
    fn EVP_CIPHER_CTX_ctrl(ctx: u64, typ: i32, arg: i32, ptr: u8&) -> i32;
    fn EVP_EncryptUpdate(ctx: u64, out: u8&, out_len: i32&,
                         input: const u8&, input_len: i32) -> i32;
    fn EVP_EncryptUpdate_aad(ctx: u64, out: u64, out_len: i32&,
                             input: const u8&, input_len: i32)
        -> i32 = "EVP_EncryptUpdate";
    fn EVP_DecryptUpdate_aad(ctx: u64, out: u64, out_len: i32&,
                             input: const u8&, input_len: i32)
        -> i32 = "EVP_DecryptUpdate";
    fn EVP_DecryptUpdate(ctx: u64, out: u8&, out_len: i32&,
                         input: const u8&, input_len: i32) -> i32;
    fn EVP_EncryptFinal_ex(ctx: u64, out: u8&, out_len: i32&) -> i32;
    fn EVP_DecryptFinal_ex(ctx: u64, out: u8&, out_len: i32&) -> i32;
    fn PKCS5_PBKDF2_HMAC(pass: const u8&, pass_len: i32,
                         salt: const u8&, salt_len: i32, iter: i32,
                         digest: u64, key_len: i32, out: u8&) -> i32;
    fn EVP_sha256() -> u64;
    fn MD5(data: const u8&, len: u64, out: u8&) -> u64;
    fn BN_new() -> u64;
    fn BN_free(bn: u64);
    fn BN_bin2bn(data: const u8&, len: i32, bn: u64) -> u64;
    fn BN_bn2binpad(bn: u64, out: u8&, out_len: i32) -> i32;
    fn BN_CTX_new() -> u64;
    fn BN_CTX_free(ctx: u64);
    fn BN_mod_add(r: u64, a: u64, b: u64, m: u64, ctx: u64) -> i32;
    fn BN_mod_sub(r: u64, a: u64, b: u64, m: u64, ctx: u64) -> i32;
    fn BN_mod_mul(r: u64, a: u64, b: u64, m: u64, ctx: u64) -> i32;
    fn BN_mod_inverse(r: u64, a: u64, m: u64, ctx: u64) -> u64;
}

var crypto_ready: bool = false;

fn crypto_init() -> bool {
    if crypto_ready { return true; }
    if sodium_init() < 0 { return false; }
    crypto_ready = true;
    return true;
}

struct KeyPair {
    priv: u8[32],
    pub:  u8[32],
}

fn clamp_curve25519(key: u8[32]&) {
    key[0] = key[0] & 248;
    key[31] = (key[31] & 127) | 64;
}

fn new_key_pair() -> KeyPair, bool {
    var pair = KeyPair { priv: [0; 32], pub: [0; 32] };
    if !crypto_init() { return pair, false; }
    if !random_bytes(pair.priv) { return pair, false; }
    clamp_curve25519(pair.priv);
    if crypto_scalarmult_curve25519_base(pair.pub[0], pair.priv[0]) != 0 {
        return pair, false;
    }
    return pair, true;
}

fn key_pair_from_private(priv: const u8[:]) -> KeyPair, bool {
    var pair = KeyPair { priv: [0; 32], pub: [0; 32] };
    if priv.len != 32 || !crypto_init() { return pair, false; }
    for i in 32 { pair.priv[i] = priv[i]; }
    clamp_curve25519(pair.priv);
    if crypto_scalarmult_curve25519_base(pair.pub[0], pair.priv[0]) != 0 {
        return pair, false;
    }
    return pair, true;
}

fn x25519(priv: const u8[:], pub: const u8[:]) -> u8[32], bool {
    var secret: u8[32] = [0; 32];
    if priv.len != 32 || pub.len != 32 || !crypto_init() {
        return secret, false;
    }
    var priv_copy: u8[32] = [0; 32];
    var pub_copy:  u8[32] = [0; 32];
    for i in 32 { priv_copy[i] = priv[i]; pub_copy[i] = pub[i]; }
    if crypto_scalarmult_curve25519(secret[0], priv_copy[0], pub_copy[0]) != 0 {
        return secret, false;
    }
    return secret, true;
}

fn sha256(data: const u8[:]) -> u8[32], bool {
    var out: u8[32] = [0; 32];
    if !crypto_init() { return out, false; }
    var input: u8[>..] = [];
    input.append(data);
    if input.len == 0 { input.push(0); }
    if crypto_hash_sha256(out[0], input[0], data.len as u64) != 0 {
        return out, false;
    }
    return out, true;
}

fn sha512(data: const u8[:]) -> u8[64], bool {
    var out: u8[64] = [0; 64];
    if !crypto_init() { return out, false; }
    var input: u8[>..] = [];
    input.append(data);
    if input.len == 0 { input.push(0); }
    if crypto_hash_sha512(out[0], input[0], data.len as u64) != 0 {
        return out, false;
    }
    return out, true;
}

fn hmac_sha256(key: const u8[:], data: const u8[:]) -> u8[32], bool {
    var out: u8[32] = [0; 32];
    if !crypto_init() { return out, false; }
    var key_block: u8[64] = [0; 64];
    if key.len > 64 {
        let hashed, hashed_ok = sha256(key);
        if !hashed_ok { return out, false; }
        for i in 32 { key_block[i] = hashed[i]; }
    } else {
        for i in key.len { key_block[i] = key[i]; }
    }
    var inner: u8[>..] = [];
    var outer: u8[>..] = [];
    for i in 64 {
        inner.push(key_block[i] ^ 54);
        outer.push(key_block[i] ^ 92);
    }
    inner.append(data);
    let inner_hash, inner_ok = sha256(inner);
    if !inner_ok { return out, false; }
    outer.append(inner_hash);
    return sha256(outer);
}

// HKDF-SHA256 with a 32-byte salt, as the Noise handshake uses it.
fn hkdf_sha256(salt: const u8[:], ikm: const u8[:], info: const u8[:],
               out_len: i64) -> u8[>..], bool {
    var out: u8[>..] = [];
    if out_len <= 0 || out_len > 255 * 32 { return out, false; }
    var salt_bytes: u8[>..] = [];
    if salt.len == 0 {
        for i in 32 { salt_bytes.push(0); }
    } else {
        salt_bytes.append(salt);
    }
    let prk, prk_ok = hmac_sha256(salt_bytes, ikm);
    if !prk_ok { return out, false; }
    var previous: u8[>..] = [];
    var counter:  u8      = 1;
    while out.len < out_len {
        var block_input: u8[>..] = [];
        block_input.append(previous);
        block_input.append(info);
        block_input.push(counter);
        let chunk, block_ok = hmac_sha256(prk, block_input);
        if !block_ok { return [], false; }
        previous = [];
        previous.append(chunk);
        out.append(chunk);
        counter += 1;
    }
    var trimmed: u8[>..] = [];
    trimmed.append(out[..out_len]);
    return trimmed, true;
}

fn md5(data: const u8[:]) -> u8[16], bool {
    var out:   u8[16]  = [0; 16];
    var input: u8[>..] = [];
    input.append(data);
    if input.len == 0 { input.push(0); }
    if MD5(input[0], data.len as u64, out[0]) == 0 { return out, false; }
    return out, true;
}

fn pbkdf2_sha256(password: const u8[:], salt: const u8[:],
                 iterations: i32) -> u8[32], bool {
    var out:  u8[32]  = [0; 32];
    var pass: u8[>..] = [];
    pass.append(password);
    var salt_copy: u8[>..] = [];
    salt_copy.append(salt);
    if pass.len == 0 || salt_copy.len == 0 { return out, false; }
    let ok = PKCS5_PBKDF2_HMAC(pass[0], pass.len as! i32,
                               salt_copy[0], salt_copy.len as! i32,
                               iterations, EVP_sha256(), 32, out[0]);
    return out, ok == 1;
}

// AES-256-GCM. The tag is appended to the ciphertext on encrypt and read
// from the end on decrypt, matching the Noise framing.
fn aes_gcm_encrypt(key: const u8[:], nonce: const u8[:],
                   plaintext: const u8[:], aad: const u8[:])
    -> u8[>..], bool {
    var out: u8[>..] = [];
    if key.len != 32 || nonce.len != 12 { return out, false; }
    var key_copy:   u8[32] = [0; 32];
    var nonce_copy: u8[12] = [0; 12];
    for i in 32 { key_copy[i] = key[i]; }
    for i in 12 { nonce_copy[i] = nonce[i]; }
    var input: u8[>..] = [];
    input.append(plaintext);
    if input.len == 0 { input.push(0); }
    var aad_copy: u8[>..] = [];
    aad_copy.append(aad);
    if aad_copy.len == 0 { aad_copy.push(0); }
    var buffer: u8[>..] = [];
    for i in plaintext.len + 16 { buffer.push(0); }
    let ctx = EVP_CIPHER_CTX_new();
    if ctx == 0 { return out, false; }
    var ok = EVP_EncryptInit_ex(ctx, EVP_aes_256_gcm(), 0,
                                key_copy[0], nonce_copy[0]) == 1;
    var written: i32 = 0;
    if ok && aad.len > 0 {
        ok = EVP_EncryptUpdate_aad(ctx, 0, written,
                               aad_copy[0], aad.len as! i32) == 1;
    }
    var cipher_len: i32 = 0;
    if ok {
        ok = EVP_EncryptUpdate(ctx, buffer[0], cipher_len,
                               input[0], plaintext.len as! i32) == 1;
    }
    var final_len: i32 = 0;
    if ok {
        var tail: u8[16] = [0; 16];
        ok = EVP_EncryptFinal_ex(ctx, tail[0], final_len) == 1;
    }
    var tag: u8[16] = [0; 16];
    if ok {
        // EVP_CTRL_GCM_GET_TAG = 0x10
        ok = EVP_CIPHER_CTX_ctrl(ctx, 16, 16, tag[0]) == 1;
    }
    EVP_CIPHER_CTX_free(ctx);
    if !ok { return out, false; }
    out.append(buffer[..cipher_len]);
    out.append(tag);
    return out, true;
}

fn aes_gcm_decrypt(key: const u8[:], nonce: const u8[:],
                   ciphertext: const u8[:], aad: const u8[:])
    -> u8[>..], bool {
    var out: u8[>..] = [];
    if key.len != 32 || nonce.len != 12 || ciphertext.len < 16 {
        return out, false;
    }
    let plain_len = ciphertext.len - 16;
    var key_copy:   u8[32] = [0; 32];
    var nonce_copy: u8[12] = [0; 12];
    for i in 32 { key_copy[i] = key[i]; }
    for i in 12 { nonce_copy[i] = nonce[i]; }
    var input: u8[>..] = [];
    input.append(ciphertext[..plain_len]);
    if input.len == 0 { input.push(0); }
    var aad_copy: u8[>..] = [];
    aad_copy.append(aad);
    if aad_copy.len == 0 { aad_copy.push(0); }
    var tag: u8[16] = [0; 16];
    for i in 16 { tag[i] = ciphertext[plain_len + i]; }
    var buffer: u8[>..] = [];
    for i in plain_len + 16 { buffer.push(0); }
    let ctx = EVP_CIPHER_CTX_new();
    if ctx == 0 { return out, false; }
    var ok = EVP_DecryptInit_ex(ctx, EVP_aes_256_gcm(), 0,
                                key_copy[0], nonce_copy[0]) == 1;
    var written: i32 = 0;
    if ok && aad.len > 0 {
        ok = EVP_DecryptUpdate_aad(ctx, 0, written,
                               aad_copy[0], aad.len as! i32) == 1;
    }
    var plain_written: i32 = 0;
    if ok {
        ok = EVP_DecryptUpdate(ctx, buffer[0], plain_written,
                               input[0], plain_len as! i32) == 1;
    }
    if ok {
        // EVP_CTRL_GCM_SET_TAG = 0x11
        ok = EVP_CIPHER_CTX_ctrl(ctx, 17, 16, tag[0]) == 1;
    }
    var final_len: i32 = 0;
    if ok {
        var tail: u8[16] = [0; 16];
        ok = EVP_DecryptFinal_ex(ctx, tail[0], final_len) == 1;
    }
    EVP_CIPHER_CTX_free(ctx);
    if !ok { return out, false; }
    out.append(buffer[..plain_written]);
    return out, true;
}

fn aes_ctr_xor(key: const u8[:], iv: const u8[:], data: const u8[:])
    -> u8[>..], bool {
    var out: u8[>..] = [];
    if key.len != 32 || iv.len != 16 { return out, false; }
    var key_copy: u8[32] = [0; 32];
    var iv_copy:  u8[16] = [0; 16];
    for i in 32 { key_copy[i] = key[i]; }
    for i in 16 { iv_copy[i] = iv[i]; }
    var input: u8[>..] = [];
    input.append(data);
    if input.len == 0 { input.push(0); }
    var buffer: u8[>..] = [];
    for i in data.len + 16 { buffer.push(0); }
    let ctx = EVP_CIPHER_CTX_new();
    if ctx == 0 { return out, false; }
    var ok = EVP_EncryptInit_ex(ctx, EVP_aes_256_ctr(), 0,
                                key_copy[0], iv_copy[0]) == 1;
    var written: i32 = 0;
    if ok {
        ok = EVP_EncryptUpdate(ctx, buffer[0], written,
                               input[0], data.len as! i32) == 1;
    }
    var final_len: i32 = 0;
    if ok {
        var tail: u8[16] = [0; 16];
        ok = EVP_EncryptFinal_ex(ctx, tail[0], final_len) == 1;
    }
    EVP_CIPHER_CTX_free(ctx);
    if !ok { return out, false; }
    out.append(buffer[..written]);
    return out, true;
}

// AES-256-CBC with PKCS#7 padding, as Signal message keys use it.
fn aes_cbc_encrypt(key: const u8[:], iv: const u8[:],
                   plaintext: const u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    if key.len != 32 || iv.len != 16 { return out, false; }
    var key_copy: u8[32] = [0; 32];
    var iv_copy:  u8[16] = [0; 16];
    for i in 32 { key_copy[i] = key[i]; }
    for i in 16 { iv_copy[i] = iv[i]; }
    var input: u8[>..] = [];
    input.append(plaintext);
    if input.len == 0 { input.push(0); }
    var buffer: u8[>..] = [];
    for i in plaintext.len + 32 { buffer.push(0); }
    let ctx = EVP_CIPHER_CTX_new();
    if ctx == 0 { return out, false; }
    var ok = EVP_EncryptInit_ex(ctx, EVP_aes_256_cbc(), 0,
                                key_copy[0], iv_copy[0]) == 1;
    var written: i32 = 0;
    if ok {
        ok = EVP_EncryptUpdate(ctx, buffer[0], written,
                               input[0], plaintext.len as! i32) == 1;
    }
    var final_len: i32 = 0;
    if ok {
        var tail: u8[32] = [0; 32];
        ok = EVP_EncryptFinal_ex(ctx, tail[0], final_len) == 1;
        if ok {
            for i in final_len { buffer[written + i] = tail[i]; }
        }
    }
    EVP_CIPHER_CTX_free(ctx);
    if !ok { return out, false; }
    out.append(buffer[..written + final_len]);
    return out, true;
}

fn aes_cbc_decrypt(key: const u8[:], iv: const u8[:],
                   ciphertext: const u8[:]) -> u8[>..], bool {
    var out: u8[>..] = [];
    if key.len != 32 || iv.len != 16 || ciphertext.len == 0 ||
       ciphertext.len % 16 != 0 {
        return out, false;
    }
    var key_copy: u8[32] = [0; 32];
    var iv_copy:  u8[16] = [0; 16];
    for i in 32 { key_copy[i] = key[i]; }
    for i in 16 { iv_copy[i] = iv[i]; }
    var input: u8[>..] = [];
    input.append(ciphertext);
    var buffer: u8[>..] = [];
    for i in ciphertext.len + 16 { buffer.push(0); }
    let ctx = EVP_CIPHER_CTX_new();
    if ctx == 0 { return out, false; }
    var ok = EVP_DecryptInit_ex(ctx, EVP_aes_256_cbc(), 0,
                                key_copy[0], iv_copy[0]) == 1;
    var written: i32 = 0;
    if ok {
        ok = EVP_DecryptUpdate(ctx, buffer[0], written,
                               input[0], ciphertext.len as! i32) == 1;
    }
    var final_len: i32 = 0;
    if ok {
        var tail: u8[32] = [0; 32];
        ok = EVP_DecryptFinal_ex(ctx, tail[0], final_len) == 1;
        if ok {
            for i in final_len { buffer[written + i] = tail[i]; }
        }
    }
    EVP_CIPHER_CTX_free(ctx);
    if !ok { return out, false; }
    out.append(buffer[..written + final_len]);
    return out, true;
}

// XEdDSA signing with a Curve25519 private key, as libsignal does it:
// A = a*B on Edwards25519 with the clamped scalar, r from the diversifier
// hash, S = r + H(R||A||M)*a (mod L), sign bit of A in the last byte.
fn xeddsa_sign(priv: const u8[:], message: const u8[:]) -> u8[64], bool {
    var signature: u8[64] = [0; 64];
    if priv.len != 32 || !crypto_init() { return signature, false; }
    var scalar: u8[32] = [0; 32];
    for i in 32 { scalar[i] = priv[i]; }
    clamp_curve25519(scalar);
    var public_ed: u8[32] = [0; 32];
    if crypto_scalarmult_ed25519_base_noclamp(public_ed[0], scalar[0]) != 0 {
        return signature, false;
    }
    var random: u8[64] = [0; 64];
    if !random_bytes(random) { return signature, false; }
    var hash_input: u8[>..] = [];
    hash_input.push(254);
    for i in 31 { hash_input.push(255); }
    hash_input.append(priv);
    hash_input.append(message);
    hash_input.append(random);
    let r_hash, r_ok = sha512(hash_input);
    if !r_ok { return signature, false; }
    var r_scalar:    u8[32] = [0; 32];
    var r_hash_copy: u8[64] = [0; 64];
    for i in 64 { r_hash_copy[i] = r_hash[i]; }
    crypto_core_ed25519_scalar_reduce(r_scalar[0], r_hash_copy[0]);
    var encoded_r: u8[32] = [0; 32];
    if crypto_scalarmult_ed25519_base_noclamp(encoded_r[0], r_scalar[0]) != 0 {
        return signature, false;
    }
    var hram_input: u8[>..] = [];
    hram_input.append(encoded_r);
    hram_input.append(public_ed);
    hram_input.append(message);
    let hram_hash, hram_ok = sha512(hram_input);
    if !hram_ok { return signature, false; }
    var hram_scalar: u8[32] = [0; 32];
    var hram_copy:   u8[64] = [0; 64];
    for i in 64 { hram_copy[i] = hram_hash[i]; }
    crypto_core_ed25519_scalar_reduce(hram_scalar[0], hram_copy[0]);
    var product: u8[32] = [0; 32];
    crypto_core_ed25519_scalar_mul(product[0], hram_scalar[0], scalar[0]);
    var s_scalar: u8[32] = [0; 32];
    crypto_core_ed25519_scalar_add(s_scalar[0], product[0], r_scalar[0]);
    for i in 32 { signature[i] = encoded_r[i]; signature[32 + i] = s_scalar[i]; }
    signature[63] = signature[63] | (public_ed[31] & 128);
    return signature, true;
}

// Convert a Montgomery u coordinate to the Edwards y coordinate,
// y = (u - 1) / (u + 1) mod 2^255 - 19, through OpenSSL bignums.
fn montgomery_to_edwards_y(u: const u8[:]) -> u8[32], bool {
    var out: u8[32] = [0; 32];
    if u.len != 32 { return out, false; }
    var u_be: u8[32] = [0; 32];
    for i in 32 { u_be[i] = u[31 - i]; }
    u_be[0] = u_be[0] & 127;
    var p_be: u8[32] = [0; 32];
    p_be[0] = 127;
    for i in 1..31 { p_be[i] = 255; }
    p_be[31] = 237;
    var one_be: u8[32] = [0; 32];
    one_be[31] = 1;
    let ctx = BN_CTX_new();
    let bn_u = BN_bin2bn(u_be[0], 32, 0);
    let bn_p = BN_bin2bn(p_be[0], 32, 0);
    let bn_one = BN_bin2bn(one_be[0], 32, 0);
    let bn_num = BN_new();
    let bn_den = BN_new();
    let bn_y = BN_new();
    var ok = ctx != 0 && bn_u != 0 && bn_p != 0 && bn_one != 0 &&
             bn_num != 0 && bn_den != 0 && bn_y != 0;
    if ok { ok = BN_mod_sub(bn_num, bn_u, bn_one, bn_p, ctx) == 1; }
    if ok { ok = BN_mod_add(bn_den, bn_u, bn_one, bn_p, ctx) == 1; }
    if ok { ok = BN_mod_inverse(bn_den, bn_den, bn_p, ctx) != 0; }
    if ok { ok = BN_mod_mul(bn_y, bn_num, bn_den, bn_p, ctx) == 1; }
    var y_be: u8[32] = [0; 32];
    if ok { ok = BN_bn2binpad(bn_y, y_be[0], 32) == 32; }
    if bn_u != 0 { BN_free(bn_u); }
    if bn_p != 0 { BN_free(bn_p); }
    if bn_one != 0 { BN_free(bn_one); }
    if bn_num != 0 { BN_free(bn_num); }
    if bn_den != 0 { BN_free(bn_den); }
    if bn_y != 0 { BN_free(bn_y); }
    if ctx != 0 { BN_CTX_free(ctx); }
    if !ok { return out, false; }
    for i in 32 { out[i] = y_be[31 - i]; }
    return out, true;
}

fn xeddsa_verify(pub: const u8[:], message: const u8[:],
                 signature: const u8[:]) -> bool {
    if pub.len != 32 || signature.len != 64 || !crypto_init() {
        return false;
    }
    var pub_copy: u8[32] = [0; 32];
    for i in 32 { pub_copy[i] = pub[i]; }
    pub_copy[31] = pub_copy[31] & 127;
    let ed_y, y_ok = montgomery_to_edwards_y(pub_copy);
    if !y_ok { return false; }
    var public_ed: u8[32] = [0; 32];
    for i in 32 { public_ed[i] = ed_y[i]; }
    public_ed[31] = public_ed[31] | (signature[63] & 128);
    var sig_copy: u8[64] = [0; 64];
    for i in 64 { sig_copy[i] = signature[i]; }
    sig_copy[63] = sig_copy[63] & 127;
    var msg: u8[>..] = [];
    msg.append(message);
    if msg.len == 0 { msg.push(0); }
    return crypto_sign_ed25519_verify_detached(
        sig_copy[0], msg[0], message.len as u64, public_ed[0]) == 0;
}
