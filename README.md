# Goose WA

A WhatsApp Web client library written in Goose.

The public API is being developed around client configuration, pairing,
JIDs, messages, and events.

Implemented so far: JID construction, parsing, formatting, AD-JID agent
handling, Signal address usernames, the complete binary string/node codec
(all 235 single-byte and 1024 double-byte tokens, dictionary version 3),
WebSocket transport over TLS (with HTTP CONNECT proxy support), the
Noise_XX_25519_AESGCM_SHA256 handshake with server certificate
verification, device registration and login payloads, persistent device
identity (noise/identity/signed-prekey keys), and phone-number pairing
codes including the companion_finish key bundle, pair-success
confirmation (device-identity HMAC and account signature verified,
pair-device-sign sent, assigned JID/device id persisted), and
reconnect login with the stored identity, including 515 stream-error
reconnect, ping replies, and the post-login active IQ. One-to-one text
messages work end to end: Signal sessions (X3DH plus double ratchet,
skipped message keys, out-of-order delivery), prekey count/upload and
bundle fetch over the encrypt IQ, LID resolution and device lists over
USync, pkmsg/msg encryption per device (including device-sent copies
to own devices), privacy tokens, stanza acks, and delivery receipts.
Sessions, prekeys, and privacy tokens persist in a signal store file
next to the device identity. Verified live against web.whatsapp.com:
handshake, pairing, reconnect login, prekey upload, USync device
lists, and decrypting incoming pkmsg stanzas. Media and group
sender-key messages are not yet implemented.

Native dependencies are bound through `extern` blocks: libsodium
(`libsodium.so.23`) for Curve25519/Ed25519 and hashes, OpenSSL
(`libssl`/`libcrypto`) for TLS, AES-GCM/CTR/CBC, PBKDF2, and bignums,
and libz for compressed binary nodes.

## Package layout

- `goose_wa.goose`: package entry point and module imports
- `client/`: client facade, connection state, and event types
- `pairing/`: pairing types and phone-number pairing code flow
- `protocol/`: websocket transport, Noise handshake, crypto, protobuf
  wire encoding, and node query helpers
- `protocol/codec/`: binary string and node-tree encoding and decoding
- `store/`: device/session storage abstractions
- `types/`: JIDs and message data types
- `test/`: executable API smoke tests
- `examples/`: minimal package usage

Protocol modules can be organized under `protocol/` by transport, codec, and
cryptography concerns; storage backends belong under `store/`.

The codec supports raw lengths, packed numeric/hex strings, the complete
single- and double-byte token dictionaries, nested binary-node trees, and
JID-pair, AD-JID, FB-JID, and Interop-JID encodings. A runtime dictionary
can still be supplied for experiments.

## Use locally

```goose
import goose_wa from "../";

fn main() {
    let client = goose_wa::new_client(goose_wa::ClientOptions {});
    print(client.connection_state());
}
```

Run the API and codec tests with:

```sh
goose run test/client_test.goose
goose run test/codec_test.goose
goose run test/token_test.goose
goose run test/crypto_test.goose
goose run test/identity_test.goose
goose run test/signal_test.goose
```

Request a pairing code (identity persists in the given file):

```sh
goose run examples/pair.goose -- 6281234567890 goose-wa-device.bin
```

Send one text message with the paired identity and wait for receipts
and a reply (`--dry-run` only checks login, prekeys, and the
recipient device list):

```sh
goose run examples/message.goose -- 6281234567890 goose-wa-device.bin 180
```
