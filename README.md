# Goose WA

A WhatsApp Web client library written in Goose.

The public API is being developed around client configuration, pairing,
JIDs, messages, and events. The current implementation is local-only; network
transport, cryptography, and session persistence are not yet implemented.

Implemented so far: JID construction, parsing, formatting, AD-JID agent
handling, and Signal address usernames. Client networking, authentication,
session persistence, and message transport remain unimplemented.

## Package layout

- `goose_wa.goose`: package entry point and module imports
- `client/`: client facade and connection state
- `pairing/`: QR and phone-pairing types
- `protocol/`: transport state and, later, wire protocol layers
- `store/`: device/session storage abstractions
- `types/`: JIDs and message data types
- `events/`: client event types
- `test/`: executable API smoke tests
- `examples/`: minimal package usage

Protocol modules can be organized under `protocol/` by transport, codec, and
cryptography concerns; storage backends belong under `store/`.

## Use locally

```goose
import goose_wa from "../";

fn main() {
    let client = goose_wa::new_client(goose_wa::ClientOptions {});
    print(client.connection_state());
}
```

Run the smoke test with:

```sh
goose test/client_test.goose
```

The Goose compiler fetches no dependencies for this scaffold.
