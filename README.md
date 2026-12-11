# Goose WA

A WhatsApp Web client library written in Goose.

The public API is being developed around client configuration, pairing,
JIDs, messages, and events. The current implementation is local-only; network
transport, cryptography, and session persistence are not yet implemented.

Implemented so far: JID construction, parsing, formatting, AD-JID agent
handling, Signal address usernames, and partial binary string/node codecs.
Client networking, authentication, session persistence, and message transport
remain unimplemented.

## Package layout

- `goose_wa.goose`: package entry point and module imports
- `client/`: client facade and connection state
- `pairing/`: QR and phone-pairing types
- `protocol/`: transport state and, later, wire protocol layers
- `protocol/codec/`: binary string and node-tree encoding and decoding
- `store/`: device/session storage abstractions
- `types/`: JIDs and message data types
- `events/`: client event types
- `test/`: executable API smoke tests
- `examples/`: minimal package usage
- `test/codec_test.goose`: codec round-trip and malformed-input tests

Protocol modules can be organized under `protocol/` by transport, codec, and
cryptography concerns; storage backends belong under `store/`.

The codec currently supports raw lengths, packed numeric/hex strings, selected
single- and double-byte tokens, nested binary-node trees, and JID-pair,
AD-JID, FB-JID, and Interop-JID encodings. All four double-byte dictionary
pages can be supplied at runtime; the bundled token list remains partial.
Network functionality remains unimplemented.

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
```

The Goose compiler fetches no dependencies for this scaffold.
