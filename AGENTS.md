# Agent notes for goose-wa

## Project intent

This repository is an experimental WhatsApp Web client library written in
Goose. The goal is to grow it incrementally as a readable, well-organized
library, rather than as a bot application. Keep protocol work, public types,
client APIs, and storage concerns in their existing domain directories.

Do not describe the project as production-ready or fully interoperable.
WebSocket networking, cryptography, authentication, session persistence, and
message transport are not implemented yet.

## Structure and implementation style

- `goose_wa.goose` is the package entry point and imports the modules exposed
  by the library.
- Keep each source file focused on a coherent responsibility. When a file
  becomes difficult to navigate or grows substantially (around 10 KB is a
  useful review signal, not a hard limit), split it by responsibility. Do not
  create one file per function when related functions are clearer together.
- Keep public descriptions accurate about partial protocol support.
- The binary node tree uses fixed-size records and a separate byte arena to
  fit Goose's current collection and struct constraints.

## Current protocol state

- JID support includes parsing, formatting, AD-JID handling, and FB/Interop
  wire encodings.
- `protocol/codec/` contains separate modules for runtime dictionaries,
  bundled single/double token mappings, string encoding/decoding, JID wire
  components, and binary-node tree/encoding/decoding.
- Runtime token dictionaries can provide entries for all four double-byte
  pages. The bundled token list is intentionally partial; do not claim it is
  complete or add unverified entries.
- Keep `README.md` aligned with these implementation limits.

## Validation

Use the Goose compiler available in the environment (`goose` on `PATH`, or
`/tmp/goose-compiler-v2026.6/build/goose` in the current setup):

```sh
goose format protocol/codec goose_wa.goose test/codec_test.goose
goose check goose_wa.goose
goose check test/codec_test.goose
goose run test/codec_test.goose
goose run test/client_test.goose
goose format --check protocol/codec goose_wa.goose test/codec_test.goose
git diff --check
```

Run the relevant checks after changing codec behavior, and preserve the
existing API smoke tests.
