# Goose WA

A WhatsApp Web client library written in [Goose](https://github.com/aardappel/goose),
implementing the WhatsApp multi-device protocol from scratch: binary node codec,
Noise handshake, pairing, and encrypted media upload/download
(image, sticker, audio, document, and video). Signal end-to-end encryption
for direct messages and sender-key encryption for group messages come from
the [signal](https://github.com/jochris/signal) package, imported as a Goose
package dependency instead of being copied into this repository.

> **Status: alpha.** The protocol core works end to end against `web.whatsapp.com` (pairing,
> reconnect login, direct text messages, and group text and media messages), but
> the API is still low-level and blocking: the caller drives the connection
> loop, like the programs in `examples/`. The high-level `WaClient` facade in `client/` wraps
> connect/pairing, send, media, group, presence, and receive so callers do not
> have to thread transport/session/store through every call. Expect breaking
> changes.

## Contents

- [Features and status](#features-and-status)
- [Requirements](#requirements)
- [Install](#install)
- [Quickstart](#quickstart)
- [Concepts](#concepts)
- [Pairing and reconnect](#pairing-and-reconnect)
- [Direct messages](#direct-messages)
- [Group messages](#group-messages)
- [Image media](#image-media)
- [Sticker and audio media](#sticker-and-audio-media)
- [Document and video media](#document-and-video-media)
- [Quoted replies and reactions](#quoted-replies-and-reactions)
- [Interactive buttons and lists](#interactive-buttons-and-lists)
- [API reference](#api-reference)
- [Project structure](#project-structure)
- [Examples](#examples)
- [Tests](#tests)
- [Protocol notes](#protocol-notes)
- [Limitations](#limitations)
- [Security notes](#security-notes)
- [Development](#development)

## Features and status

| Area | Verification |
| --- | --- |
| Binary node/string codec (dictionary v3, all 235 single-byte and 1024 double-byte tokens) | Unit-tested |
| JIDs: user, LID, group, broadcast, newsletter, hosted, AD (agent/device) forms | Unit-tested |
| WebSocket transport over TLS, HTTP CONNECT proxy via `https_proxy` | Live-verified |
| Noise_XX_25519_AESGCM_SHA256 handshake with server certificate verification | Live-verified |
| Phone-number pairing code, pair-success confirmation, reconnect login (incl. 515 stream-error reconnect) | Live-verified |
| QR pairing (pair-device refs, QR payload, ref rotation), pairing wait loop, logout (remove-companion-device) | Unit-tested; QR scan and logout not yet live-verified |
| Store management: session/prekey/sender-key/LID-cache CRUD, stats, checksummed identity+store backup and restore | Unit-tested |
| Prekey count/upload, prekey bundle fetch | Live-verified |
| USync: LID resolution and device lists | Live-verified |
| Automatic LID to phone-number mapping (message alternates, group metadata, USync), persistent cache, `sender_pn` on incoming messages | Unit-tested, live-verified |
| Direct text messages: Signal sessions (X3DH + double ratchet), skipped message keys, out-of-order delivery | Unit-tested, live-verified |
| Privacy tokens (`tctoken`), stanza acks, delivery receipts, retry receipts | Live-verified |
| Group info and joined-group list (`w:g2`) | Live-verified |
| Group text messages: sender-key distribution, `skmsg` encrypt/decrypt, skipped keys, participant list hash | Unit-tested (incl. cross-checked against libsignal) and live-verified |
| Image media: encrypted upload, DM and group send, incoming parse, download/decrypt | Unit-tested, live-verified |
| Sticker media: WebP upload, DM and group send, incoming parse, download/decrypt, EXIF pack/author metadata | Unit-tested, live-verified (DM) |
| Audio media: Ogg/MP3/WAV/MP4/FLAC upload, audio and voice-note (PTT) DM/group send, incoming parse, download/decrypt | Unit-tested, live-verified (DM voice note) |
| Document media: encrypted upload, DM and group send with file name/mimetype/caption, incoming parse, download/decrypt | Unit-tested, live-verified (DM and group) |
| Video media: MP4/MOV/WebM/MKV/AVI/3GP/OGV upload, DM and group send with caption, incoming parse, download/decrypt | Unit-tested, live-verified (DM and group) |
| Quoted replies (context info) and reactions: DM and group send, incoming parse | Unit-tested, live-verified (DM) |
| Interactive native-flow buttons (quick reply, single select list): DM and group send, incoming click parse | Unit-tested, live-verified (DM and group send) |
| High-level `WaClient` facade: connect, pairing, send, media, group, presence/typing, event receive | Unit-tested, live-verified (connect, presence, joined groups) |
| Typed data model: chat, media, group participant/role, presence, receipt, and event kinds with name/parse helpers | Unit-tested |
| Library config and version: `config.goose` defaults (identity/store paths, host, timeouts, prekey counts, client flags), normalize/validate helpers | Unit-tested |
| Typed errors and logger: `errors.goose` `WaError`/`ErrorKind` with message classification and retryable check, `logger.goose` leveled logger (off by default) wired into `WaClient` errors and `Config.log_level` | Unit-tested |

Not implemented yet:

- Polls, edits, revokes.
- Group management (create/join/leave/promote/remove, invite links).
- Broadcast lists, status, newsletters/channels, communities.
- History sync, app state sync, contacts/profile, blocklist, presence
  subscription.
- Calls.

"Live-verified" means the flow has been run against the real WhatsApp servers
with a paired account; "unit-tested" means covered by the tests in `test/` without a
network connection.

## Requirements

- The **Goose compiler** (developed against `goose-v2026.6`). The examples below assume a
  `goose` binary on your `PATH`; substitute the full path to your compiler if needed.
- Native libraries, bound through Goose `extern` blocks:
  - **libsodium** (`libsodium.so.23`) for Curve25519/Ed25519 and hashes
  - **OpenSSL** (`libssl` / `libcrypto`) for TLS, AES-GCM/CTR/CBC, PBKDF2, and bignums
  - **zlib** (`libz`) for compressed binary nodes
- A WhatsApp account you can pair as a companion device.

The library is developed and tested on Linux x86-64.

## Install

Goose packages are declared in the program's root file, with no registry in
between. Declare this library and its `signal` dependency there, pinned to a
commit: `import goose_wa from "jochris/goose-wa@main";` together with
`import signal from "jochris/signal@df84044ee76756ef89c6d79acf68b3a5e97b109e";`.
Only the root file declares packages, so every program using goose-wa needs
both lines; the compiler fetches each package from GitHub into `~/.goose/pkg`
on first use. Programs inside this repository (see `examples/` and `test/`)
import the library as `import goose_wa from "../";` and declare `signal` the
same pinned way. WhatsApp-facing API lives in the `goose_wa` namespace;
Signal, crypto, JID, binary-node, and protobuf primitives live in the
`signal` namespace, with their types re-exported as aliases in
`types/signal.goose` so `goose_wa::SignalStore`, `goose_wa::JID`, and
`goose_wa::BinaryNodeTree` are the same types as their `signal::` forms.

## Quickstart

Each step below is a runnable program in `examples/`; the identity file defaults to `goose-wa-device.bin`
and the signal store lives next to it as `goose-wa-device.bin.signal.bin`.

1. **Pair your account.** Pairing uses a phone-number pairing code or a QR
   payload: the program prints an 8-character code to enter under **WhatsApp →
   Settings → Linked devices → Link a device → Link with phone number instead**,
   or with `--qr` prints the QR payload string to render as a QR code and scan from
   **Linked devices → Link a device**, rotating to the next server ref every 20
   seconds until pair-success, then reconnects and logs in with the stored
   identity. Running it again just logs in as long as the identity file still
   holds a paired JID.
   - Example: `goose run examples/pair.goose -- 6281234567890 goose-wa-device.bin` or `goose run examples/pair.goose -- --qr goose-wa-device.bin`
   - Implementation: `pair_phone` at `pairing/code.goose` line 83, `wa_client_pair_qr` at `client/pairing.goose` line 5, `noise_connect` at `protocol/transport/noise.goose` line 274.
2. **Send and receive a direct message.** Sends one text message to a phone
   number, then waits for receipts and a reply, decrypting and printing incoming
   messages; `--dry-run` only logs in, checks prekeys and the recipient device list, and
   listens.
   - Example: `goose run examples/message.goose -- 6281234567890 goose-wa-device.bin 180`
   - Implementation: `send_text_message` at `protocol/message/message_send.goose` line 119, `handle_incoming_message` at `protocol/message/message_receive.goose` line 200.
3. **Groups: list, send, listen.** Lists joined groups (`--list`), sends one test
   text message to a group (`--send <group-jid>`), or just listens, decrypting direct and group
   messages.
   - Example: `goose run examples/group.goose -- goose-wa-device.bin 180 --list`
   - Implementation: `get_joined_groups` at `protocol/group/group_message.goose` line 109, `send_group_text_message` at line 297.
4. **Media: image, sticker, audio, document, video.** Sends a JPEG/PNG/GIF
   image, a WebP sticker, an audio/voice note, a document, or a video to a DM or
   group, then listens and downloads incoming media to `/tmp`. `--only-me` targets the
   joined group whose subject is exactly "Only Me"; document and video modes
   take an optional caption after the file path.
   - Example: `goose run examples/media.goose -- goose-wa-device.bin 60 --only-me photo.jpg "halo gambar"`
   - Implementation: `send_image_message` at `protocol/media/dm_media.goose` line 61, `send_sticker_message` at `protocol/media/sticker_audio_send.goose` line 393, `send_audio_message` at line 448,
     `send_document_message` at `protocol/media/document_video_send.goose` line 6, `send_video_message` at line 65.
5. **Quoted reply, reaction, sticker metadata.** Sends a text, a quoted reply to
   it, a reaction to it, and a sticker carrying EXIF pack/author metadata, in a
   DM (`--dm`) or group (`--only-me` / `--send`).
   - Example: `goose run examples/quote_reaction.goose -- goose-wa-device.bin 30 --dm 6281234567890 sticker.webp`
   - Implementation: `send_quoted_text_message` at `protocol/message/quote_reaction.goose` line 163, `send_reaction_message` at line 207, `send_sticker_message_with_metadata` at `protocol/media/sticker_metadata.goose` line 263.
6. **High-level client facade.** Connects with a paired identity, announces
   presence, lists joined groups, and reads one event, all through `WaClient` without
   touching transport/session/store.
   - Example: `goose run examples/client.goose -- goose-wa-device.bin`
   - Implementation: `new_wa_client` at `client/client.goose` line 68, `wa_client_connect` at `client/connect.goose` line 62, `wa_client_next_event` at `client/receive.goose` line
     168.
7. **Interactive buttons and list.** Sends a native-flow card with a quick-reply
   button and a single select list, then listens and prints clicks.
   - Example: `goose run examples/interactive.goose -- goose-wa-device.bin 60 --dm 6281234567890`
   - Implementation: `quick_reply_button` at `protocol/message/interactive.goose` line 37, `single_select_button` at line 64, `send_interactive_message` at line 208.

## Concepts

### Identity and signal store files

Two files hold all persistent state, and both are credentials:

- **Device identity** (`goose-wa-device.bin` in the examples): noise, identity, and signed-prekey
  key pairs, registration id, the assigned JID user and device id, the account
  LID, and the account identity blob. Created by `signal::load_or_create_device_identity`, updated after pairing and
  login.
- **Signal store** (`<identity-file>.signal.bin`): Signal sessions, one-time prekeys, privacy tokens, and
  group sender keys, in a flat binary format (currently version 3; version 1 and
  2 files still load and are upgraded on the next save). Managed with `signal::load_or_create_signal_store` / `signal::save_signal_store`,
  inspected and pruned through the `signal::store_*` helpers and the local LID-cache helpers in `store/lid_cache.goose`, and
  backed up together with the identity as one checksummed file through `store/backup.goose` (`store_backup_bytes`
  at line 25). A backup file is a full credential, exactly like the two files it
  bundles.

Keep both files private and out of version control (the repository's `.gitignore` already
ignores `*.bin`). Anyone holding them can impersonate the linked device. Deleting
them means pairing again from scratch.

The store is saved before a message stanza goes out and after every decrypted
incoming message, so ratchet and sender-key counters survive a crash. If you
embed the library, follow the same rule: persist the store whenever a send or
receive function has run.

### JIDs

`JID` is `{ user, raw_agent, device, integrator, server }`. Servers in use include `s.whatsapp.net` (phone-number users), `lid` (hidden/LID
users), `g.us` (groups), `broadcast`, `newsletter`, and the hosted variants. Helpers live in the signal package: `signal::new_user_jid`, `signal::new_jid`, `signal::new_group_jid`,
`signal::new_ad_jid`, `signal::parse_jid`, `signal::jid_string`, `signal::ad_string`, `signal::to_non_ad`, `signal::with_device`, `signal::actual_agent`, `signal::signal_address_user`.

WhatsApp increasingly addresses users by LID instead of phone number. The send
paths resolve LIDs over USync and encrypt to LID Signal addresses when known;
the receive path maps a phone-number sender to its `sender_lid` / `participant_lid` alternate for
decryption. Group participants are listed by the server in the group's
addressing mode (`pn` or `lid`), with the alternate identity attached to each
participant.

LID to phone-number conversion is built in, no user code needed. The library
learns LID/PN pairs automatically from incoming message alternates (`sender_lid` / `sender_pn`,
`participant_lid` / `participant_pn`, `recipient_lid` / `recipient_pn`), from group metadata (`phone_number` / `lid` on each participant,
harvested on every group send), and from USync results, then persists them in
the signal store (format v3; v1/v2 files still load). Incoming messages carry
the resolved `sender_pn` (and `sender_lid`) next to the wire `sender`, and `resolve_lid_to_pn(store, jid)` / `resolve_pn_to_lid(store, jid)` convert any
JID from the cache (implementation: `resolve_lid_to_pn` at `protocol/identity/lid_pn.goose` line 42).

### Connection model

There is no background thread and no event loop inside the library. A program
owns a `Transport`, a `NoiseSession`, and a `PendingNodes` queue, connects with `noise_connect`, then repeatedly calls `next_node`
and dispatches on the node tag (`next_node` at `protocol/transport/request.goose` line 83). IQ helpers (`send_iq_and_wait`) queue
unrelated stanzas into `PendingNodes` instead of dropping them; drain that queue through
the same dispatch after each request so messages that arrived mid-request are
still decrypted and receipted.

## Pairing and reconnect

`noise_connect(transport, session, device)` opens the WebSocket, runs the Noise handshake, verifies the server
certificate, and sends either a registration payload (identity has no JID yet)
or a login payload (identity already paired). What happens next is driven by
incoming nodes:

1. **Pairing** (registration only), two ways. Phone code: call `pair_phone(transport, session, device, pairing, phone, true, "Chrome (Linux)")` to request a
   pairing code and show the code to the user. QR: the server sends a `pair-device` IQ
   carrying several `ref` children; `pair_qr_capture` stores them and `pair_qr_current` builds the QR payload
   (`ref`, base64 noise public key, base64 identity public key, base64 ADV secret,
   comma-joined) to render and scan. Refs expire quickly, so rotate with `pair_qr_advance` on
   a timer (the example uses 20 seconds) and re-render; a fresh `pair-device` IQ replaces
   the ref set. Either way, drive the wait with `wait_for_pairing(transport, session, device, pairing, qr, timeout_ms)`, which answers pings, acks
   `pair-device`, sends `companion_finish` for code-pair notifications, and returns `PairWaitStatus` (`QrRefreshed`, `TimedOut`,
   `Paired`, `Failed`, or `StreamEnded`) so the caller can re-render the QR between calls. The
   `pair-success` IQ goes to `handle_pair_success`, which verifies the device-identity HMAC and account
   signature, sends `pair-device-sign`, and records the assigned JID/device id in the identity
   (persist it with `save_device_identity`). The server then closes the socket; reconnect and log
   in. Through the facade this is `wa_client_pair(client, phone)` or `wa_client_pair_qr(client)`, then `wa_client_wait_pairing_timeout(client, timeout_ms)` (or the blocking
   `wa_client_wait_pairing(client)`), which saves the identity and reconnects into login on pair-success.
   **Logout**: `send_logout` (facade: `wa_client_logout(client)`) sends the `remove-companion-device` IQ for the own device; the
   facade then clears the pairing from the identity (fresh ADV secret, no
   JID/LID/account identity), wipes sessions, prekeys, sender keys, privacy
   tokens, and LID mappings from the store, and saves both files, so the next
   connect pairs from scratch.
2. **Login**: a `success` node means logged in (it also carries the account LID, which
   the examples persist). A `stream:error` with code `515` means "reconnect now" — close,
   reconnect, log in again. A `failure` node means the identity is no longer accepted
   (for example the device was unlinked); pairing again is required.
3. **Post-login**, in the order WhatsApp Web does it: check the server prekey
   count (`get_server_prekey_count`) and top up when low (`upload_prekeys`), send the active IQ (`send_active`), and announce
   presence (`send_presence_available`).
4. **While connected**: answer `iq` pings (`is_ping` / `answer_ping`), ack `pair-device` IQs (`ack_pair_device`), store
   privacy tokens from notifications (`handle_privacy_token_notification`), and hand `message` nodes to `handle_incoming_message`.

Implementation: `pair_phone` at `pairing/code.goose` line 83, `handle_pair_success` at line 275, `pair_qr_payload` at `pairing/qr.goose` line 15, `wait_for_pairing` at
`pairing/wait.goose` line 52, `send_logout` at `pairing/logout.goose` line 17, and `noise_connect` at `protocol/transport/noise.goose` line 274.

## Direct messages

### Sending

Implementation: `send_text_message` at `protocol/message/message_send.goose` line 119 sends one DM and waits for receipts and a
reply. It resolves the recipient's LID, lists recipient and own devices over
USync, fetches prekey bundles for devices without a session, encrypts per device
(`pkmsg` for a fresh session, `msg` afterwards, including device-sent copies to your
own other devices), attaches the device identity and privacy token when needed,
saves the store, sends one message stanza, and waits for the server ack. `ack_error == 0`
means the server accepted the message; delivery/read receipts arrive later as
`receipt` nodes in the receive loop.

### Receiving

Hand every `message` node to `handle_incoming_message`. It decrypts `pkmsg`/`msg` enc nodes (creating the session
from a prekey message when needed, consuming the one-time prekey), unpads,
extracts text, saves the store, and sends the delivery receipt. It returns an
`IncomingText` with fields `id`, `chat` (the group JID for group messages), `sender` (the
participant for group messages), `timestamp`, `push_name`, `enc_type` (`"pkmsg"`, `"msg"`, or `"skmsg"`), `sender_pn` /
`sender_lid` (the sender resolved through the automatic LID/PN cache, empty when
unknown), `is_from_me`, `is_group`, `decrypted`, `has_image` / `image`, `has_sticker` / `sticker`, `has_audio` / `audio`, `has_document` / `document`,
`has_video` / `video`, `has_quote` / `quoted`, `has_reaction` / `reaction`, `interactive_response` (the parsed button/list click), and
`text` (the text, or the image/document/video caption).

Text extraction covers conversation text, extended text, device-sent wrappers,
and the ephemeral/view-once wrappers. Image messages set `has_image`, fill `image` (URL,
direct path, mimetype, caption, media key, file hashes, length, dimensions), and
copy the caption into `text`. Sticker and audio messages set `has_sticker` / `has_audio` and fill `sticker`
/ `audio` the same way. Document and video messages set `has_document` / `has_video` and fill `document` /
`video` (URL, direct path, mimetype, caption, media key, hashes, length, plus file
name/title/page count or duration/dimensions/GIF playback), copying the caption
into `text`. Quoted replies set `has_quote` and fill `quoted` (stanza id, participant, remote
JID, quoted text); reactions set `has_reaction` and fill `reaction` (target id/chat/
participant, from-me flag, emoji text, sender timestamp). Other message types
decrypt successfully but yield empty `text` for now.

If a recognized enc node cannot be decrypted, a retry receipt is sent (with our
key bundle when a group sender key is missing or on later retries), so the
sender resends the message with a fresh session / sender-key distribution. The
resent copy arrives as a new message node with a `count` attribute and decrypts
through the same path.

## Group messages

### Listing groups and group info

`get_joined_groups` fills a list of `JoinedGroup` (`jid`, `subject`, `addressing_mode`, `participant_count`); `get_group_info` fills a `GroupInfo` (`jid`, `subject`, `addressing_mode`,
`participants`, `alternates`). Implementation: `get_joined_groups` at `protocol/group/group_message.goose` line 109. `participants` are the member JIDs as
the server lists them (phone number or LID, per the group's addressing mode);
`alternates[i]` is the other identity of `participants[i]` when the server provides it.

### Sending

Implementation: `send_group_text_message` at `protocol/group/group_message.goose` line 297 sends one group text message and waits for
the ack; `send_group_text_message_fresh` is the same send after recreating every participant Signal session
from a fresh prekey bundle and rotating our sender key — the recovery move when
a group message acks at the server but never appears on recipient devices.

This mirrors WhatsApp's sender-key group encryption:

1. Fetch group info (participants and addressing mode).
2. List every participant's devices over USync (hosted devices and the local
   device itself dropped, so neither appears in the participant list or the
   `phash`).
3. Make sure our sender key for the group exists, creating it (random key id,
   chain key, and signing key pair) on first use. Our sender identity is our LID
   device.
4. Encrypt the **sender-key distribution message** to every participant device
   over the normal one-to-one Signal sessions (`pkmsg`/`msg` inside `<participants>`), fetching
   prekey bundles where needed.
5. Encrypt the text once with the sender key and attach it as the `skmsg` enc node,
   together with the participant list hash (`phash`) and, for LID-addressed groups,
   `addressing_mode="lid"`.
6. Save the store, send, and wait for the server ack.

When any distribution goes out as `pkmsg`, the stanza must also carry the `device-identity` node
(the signed account identity captured at pair-success); recipient devices
silently drop a `pkmsg` distribution without it — the server still acks, no retry
receipt comes back, and the message never appears. Identity files paired before
that identity was stored therefore fail group sends with a clear re-pair error
instead of sending an invisible message.

The reverse direction matters too: when a participant device cannot decrypt our
`skmsg`, it answers with a retry receipt, and `handle_group_retry_receipt` resends the same message id
directly Signal-encrypted to that device, carrying the conversation plus a fresh
sender-key distribution (recreating the session from the receipt's key bundle,
or from a fresh bundle at retry count 2 and above). The group example wires this
up for the last message it sent, persisted next to the signal store so a restart
can still answer.

### Receiving

Group messages arrive through the same `handle_incoming_message` call. A group stanza may carry the
distribution message in a direct `pkmsg`/`msg` enc node first and the `skmsg` enc node
after it; both are processed in order, so a message from a sender whose key you
have never seen decrypts in the same stanza that introduces the key. Senders do
not necessarily include the distribution in every stanza, though: when an `skmsg`
arrives without a known sender key, a retry receipt (with our key bundle) asks
the sender to resend; the resend may carry the distribution plus a fresh `skmsg`, or
the message directly encrypted to this device as `pkmsg`/`msg` (both observed live,
both handled). Some group stanzas arrive with no enc node at all, only `<unavailable type="sender_drop"/>`: the
server has no payload for this device, so there is nothing to decrypt and no
retry is sent; recovering those needs a peer message request to the phone, which
is not implemented. `IncomingText.is_group` is true, `chat` is the group JID, `sender` is the participant,
and `enc_type` is `"skmsg"` for the group payload. Sender-key state — including skipped
message keys for out-of-order delivery — persists in the signal store.

## Image media

JPEG, PNG, and GIF images are supported. Sending to a group uploads the
encrypted image first, then sends the image protobuf through the normal
sender-key group path. Implementation: `send_image_message` at `protocol/media/dm_media.goose` line 61, `send_group_image_message` at `protocol/media/group_media.goose` line 22,
and `download_image_media` at `protocol/media/media.goose` line 383.

The upload follows WhatsApp's media protocol: query `media_conn` (`w:m` IQ) for an auth
token and hosts, generate a random 32-byte media key, expand it with HKDF-SHA256
(info `WhatsApp Image Keys`, 112 bytes) into IV, AES-256-CBC key, and HMAC key, encrypt, append
the first 10 bytes of `HMAC-SHA256(mac_key, IV || ciphertext)`, and POST the result to `/mms/image/<token>` on a media host, where the
token is the base64url SHA-256 of the encrypted bytes. The returned URL and
direct path go into the `ImageMessage` protobuf together with the mimetype, caption,
plaintext and encrypted SHA-256 hashes, file length, dimensions, media key, and
media-key timestamp. The group stanza uses `type="media"` and the `skmsg` enc node carries `mediatype="image"`.

Downloading reverses it. For an incoming image, hand `incoming.image` to `download_image_media` with a fresh
`MediaConnection`; it GETs the direct path from a media host, verifies the encrypted SHA-256,
the truncated HMAC, and the plaintext SHA-256, and returns the decrypted bytes.

`upload_image_media` and `download_image_media` are also usable directly. Media HTTP runs over TLS with certificate
verification and honors the same `https_proxy` CONNECT tunnel as the WebSocket transport.
No JPEG thumbnail is generated yet; recipients fetch the full image from the
direct path.

## Sticker and audio media

Stickers are WebP images (static or animated; dimensions are read from the
VP8/VP8L/VP8X header). They reuse the image media path — HKDF info `WhatsApp Image Keys`, upload
to `/mms/image/<token>` — but travel as a `StickerMessage` protobuf (waE2E field 26) with `mediatype="sticker"` on the enc node.
Implementation: `send_sticker_message` at `protocol/media/sticker_audio_send.goose` line 393 and `send_audio_message` at line 448 (group variants at lines
420 and 477).

Audio files (Ogg/Opus, MP3, WAV, MP4/M4A, FLAC, detected from the file header)
use HKDF info `WhatsApp Audio Keys` and upload to `/mms/audio/<token>`. They travel as an `AudioMessage` protobuf (waE2E field
8). Pass `ptt=true` for a voice note (`mediatype="ptt"`, the blue-microphone bubble) or `ptt=false` for a
plain audio file (`mediatype="audio"`). `seconds` is the duration shown in the bubble; pass 0 to have
it derived from an Ogg Opus stream's granule position. A 64-bucket waveform is
generated and attached.

Incoming stickers and audio arrive through `handle_incoming_message` as `incoming.sticker` / `incoming.audio` (URL, direct path,
mimetype, media key, hashes, length, dimensions or duration/PTT/waveform).
Download and decrypt them with `download_sticker_media` / `download_audio_media` and a fresh `MediaConnection`, exactly like images;
hashes and the truncated HMAC are verified before the plaintext is returned. The
media example downloads incoming stickers to `/tmp/goose-wa-incoming-<id>.webp` and audio to `/tmp/goose-wa-incoming-<id>.ogg` (or
`.mp3`/`.m4a`/`.wav`).

Sticker pack metadata (pack name, publisher/author, emojis) lives in a WebP `EXIF`
chunk holding the WhatsApp sticker JSON, not in the protobuf. `webp_with_sticker_metadata` rewrites a
WebP in place semantics: it drops any existing `EXIF` chunk, sets the EXIF flag in
`VP8X` (synthesizing a `VP8X` chunk for plain VP8/VP8L files), and appends the new
chunk. `parse_sticker_metadata` reads it back, for example from a downloaded incoming sticker. The
send helpers do the rewrite before upload.

`sticker_metadata(pack_name, publisher, emojis)` takes a comma-separated emoji list; the pack id defaults to `publisher/pack_name` unless `StickerMetadata.pack_id`
is set directly.

## Document and video media

Documents use HKDF info `WhatsApp Document Keys` and upload to `/mms/document/<token>`. They travel as a `DocumentMessage` protobuf
(waE2E field 7) with `mediatype="document"` on the enc node. The file name is required; an empty
mimetype is detected from the file header and extension (PDF, Office formats,
archives, text, and more, falling back to `application/octet-stream`), and an explicit mimetype always
wins. A caption travels in the document-with-caption wrapper (waE2E field 53) so
clients render it under the file; `page_count` is optional. Implementation: `send_document_message` at `protocol/media/document_video_send.goose`
line 6 and `send_group_document_message` at line 35.

Videos use HKDF info `WhatsApp Video Keys` and upload to `/mms/video/<token>`. They travel as a `VideoMessage` protobuf (waE2E
field 9) with `mediatype="video"` on the enc node. MP4, MOV, WebM, MKV, AVI, 3GP, and OGV are
detected from the file header or extension; an explicit mimetype always wins.
For MP4/MOV, duration and dimensions are read from the `mvhd`/`tkhd` boxes when the
caller passes 0, and `gif_playback` marks the video as a looping GIF-style clip.
Implementation: `send_video_message` at `protocol/media/document_video_send.goose` line 65 and `send_group_video_message` at line 95; MP4 metadata parsing is
`mp4_video_metadata` at `protocol/media/document_video.goose` line 197.

Incoming documents and videos arrive through `handle_incoming_message` as `incoming.document` / `incoming.video`. Download and
decrypt them with `download_document_media` / `download_video_media` and a fresh `MediaConnection`; hashes and the truncated HMAC are
verified before the plaintext is returned. The media example downloads incoming
documents under their original file name and videos with an extension matching
the mimetype, both to `/tmp`. No JPEG thumbnail is generated yet for either type.

## Quoted replies and reactions

A quoted reply is an `ExtendedTextMessage` (waE2E field 6) whose `ContextInfo` (field 17) names the quoted
stanza id, its sender (`participant`), the quoted message itself, and, in groups, the
group as `remoteJid`. Build the quote from the id a send returned (or an incoming
message's id) and the quoted sender's JID. Implementation: `send_quoted_text_message` at `protocol/message/quote_reaction.goose` line 163,
`send_reaction_message` at line 207, and `send_sticker_message_with_metadata` at `protocol/media/sticker_metadata.goose` line 263.

A reaction is a `ReactionMessage` (waE2E field 46) keyed by the target message: chat JID,
from-me flag, target id, and the target sender as `participant` for other people's group
messages. It travels with stanza `type="reaction"` and `decrypt-fail="hide"` on the enc nodes. An empty reaction
text removes a previous reaction.

Both return `SendMediaResult` with `media_type` `"quote"` or `"reaction"` and the usual id/ack fields. Incoming quoted
replies and reactions are parsed by `handle_incoming_message` into `incoming.quoted` / `incoming.reaction`.

## Interactive buttons and lists

An interactive card is a native-flow `InteractiveMessage` (waE2E field 45) wrapped in a view-once
message (field 37) with `MessageContextInfo` device-list metadata version 2. The stanza must also
carry the companion `biz` node (`interactive type="native_flow" v="1"` containing `native_flow v="9" name="mixed"`); without it WhatsApp silently
drops the message even though the server acks it. The send functions attach that
node for both DMs and groups.

Buttons are native-flow entries with a name and a JSON params string. Helpers
build the two common kinds. Implementation: `quick_reply_button` at `protocol/message/interactive.goose` line 37, `single_select_button` at line 64,
`send_interactive_message` at line 208, and `parse_interactive_response` at line 145.

`quick_reply_button(display_text, id)` sends `{"display_text": ..., "id": ...}`; `single_select_button(title, sections)` sends `{"title": ..., "sections": [{"title": ..., "rows": [{"title": ..., "description": ..., "id": ...}]}]}` with at most 16 rows per section. `native_flow_button(name, params_json)` passes any
other native-flow button through unchanged. The result is a `SendMediaResult` with `media_type` `"interactive"`.

Clicks come back as `InteractiveResponseMessage` (field 48) whose native-flow `paramsJSON` carries the chosen `id`;
legacy `ButtonsResponseMessage` (field 43) and `ListResponseMessage` (field 39) clicks are parsed too. `handle_incoming_message` fills `incoming.interactive_response`
(`kind`, `name`, `id`, `display_text`, `params_json`, `version`) and copies the chosen id into `incoming.text`, so command
dispatch can treat a click like a typed command.

## API reference

Everything is in the `goose_wa` namespace. Functions that can fail return a trailing
`bool` (or a status code where noted) and set `session.error` on the `NoiseSession` for connection-level
failures. This section lists the intended public surface; lower-level helpers exist in the same
namespace but may change without notice.

[Config and version](#config-and-version-configgoose) ·
[Errors and logger](#errors-and-logger-errorsgoose-loggergoose) ·
[Client facade](#client-facade-client) ·
[JIDs and message types](#jids-and-message-types-types) ·
[Identity and stores](#identity-and-stores-store) ·
[Connection and Noise](#connection-noise-and-requests-protocoltransport) ·
[Pairing](#pairing-pairing) ·
[Prekeys and USync](#prekeys-and-usync-protocoltransportprekeysgoose-protocolidentityusyncgoose) ·
[Direct messages](#direct-messages-protocolmessagemessage_sendgoose-protocolmessagemessage_receivegoose) ·
[Groups and sender keys](#groups-and-sender-keys-protocolgroup-signal-package) ·
[Image media](#image-media-protocolmediamediagoose-protocolmediagroup_mediagoose-protocolmediahttp_clientgoose) ·
[Sticker and audio media](#sticker-and-audio-media-protocolmedia) ·
[Document and video media](#document-and-video-media-protocolmediadocument_videogoose-protocolmediadocument_video_sendgoose) ·
[Quoted replies and reactions](#quoted-replies-and-reactions-protocolmessagequote_reactiongoose) ·
[Interactive buttons and lists](#interactive-buttons-and-lists-protocolmessageinteractivegoose) ·
[Binary nodes and codec](#binary-nodes-and-codec-protocolcodec-goose_wagoose-signal-package) ·
[Signal and crypto](#signal-and-crypto-primitives-signal-package)

### Config and version (`config.goose`)

Internal library defaults live in one root file so version, file paths, host,
timeouts, and prekey counts are defined once instead of being scattered as
literals. `default_config()` returns a `Config` with every default filled; `config_normalize(config)` repairs empty or
non-positive fields back to the defaults, and `config_is_valid(config)` checks a config without
modifying it. The client facade already uses these defaults for its identity and
signal store paths.

| Function / type | Notes |
| --- | --- |
| `GOOSE_WA_NAME`, `GOOSE_WA_VERSION`, `GOOSE_WA_VERSION_MAJOR/MINOR/PATCH`, `library_name()`, `library_version()` | Library identity and version (`0.2.0-dev`) |
| `DEFAULT_IDENTITY_PATH`, `DEFAULT_STORE_SUFFIX`, `DEFAULT_HOST`, `DEFAULT_WS_PATH`, `DEFAULT_PROXY_ENV` | Default file paths, WhatsApp host, WebSocket path, proxy environment variable |
| `DEFAULT_PAIRING_TIMEOUT_MS`, `DEFAULT_QR_REFRESH_MS`, `DEFAULT_REQUEST_TIMEOUT_MS`, `DEFAULT_PREKEY_WANTED`, `DEFAULT_PREKEY_MIN` | Default timeouts and prekey counts |
| `Config { identity_path, store_suffix, host, ws_path, proxy_env, pairing_timeout_ms, qr_refresh_ms, request_timeout_ms, prekey_wanted, prekey_min, auto_reconnect, auto_read_receipt, auto_composing_presence, log_level }` | Library configuration with defaults; `log_level` defaults to `LogLevel.Off` |
| `default_config() -> Config`, `config_with_identity_path(path) -> Config` | Constructors; empty path falls back to the default identity file |
| `config_normalize(config) -> Config`, `config_is_valid(config) -> bool` | Repair empty/non-positive fields; validate without modifying |
| `config_store_path(config) -> u8[>..]`, `config_client_options(config) -> ClientOptions` | Signal store path (`<identity>.signal.bin`); bridge to facade options |

Implementation: `default_config` at `config.goose` line 45, `config_normalize` at line 57, `config_is_valid` at line 95.

### Errors and logger (`errors.goose`, `logger.goose`)

Failures carry a typed kind instead of only a free-form string. `WaError { kind, code, message }` pairs an `ErrorKind`
with an optional numeric code (for example a stream-error code) and the existing
human-readable message, so callers can branch on the kind and decide whether a
retry makes sense. Existing string errors are classified by `error_kind_from_message`, which is how
`wa_client_last_error(client)` turns the facade's `last_error` string (or the session error) into a `WaError` without
changing the string-based API. The logger is off by default so the library stays
quiet; `set_log_level(LogLevel.Warn)` (or `config_apply_logger` with `Config.log_level`) opts in, after which client errors are logged
through `log_wa_error` automatically.

| Function / type | Notes |
| --- | --- |
| `ErrorKind` | `None`, `InvalidArgument`, `NotConnected`, `NotPaired`, `AlreadyPaired`, `Timeout`, `Transport`, `Protocol`, `Crypto`, `Store`, `Media`, `Server`, `Unknown` |
| `WaError { kind, code, message }`, `no_error()`, `wa_error(kind, message)`, `wa_error_with_code(kind, code, message)` | Typed error value and constructors |
| `error_is_none/is_kind/is_retryable(error)` | Checks; timeout, transport, and server errors are retryable |
| `error_kind_name(kind)`, `error_kind_from_name(name)` | Stable kebab-case names, for example `not-connected` |
| `error_kind_from_message(message)`, `wa_error_from_message(message)` | Classify existing string errors into a kind / `WaError` |
| `error_describe(error) -> u8[>..]` | One-line form, for example `[timeout] message ack timed out` or `[server 515] stream error` |
| `LogLevel` | `Debug`, `Info`, `Warn`, `Error`, `Off` |
| `Logger { min_level, prefix }`, `default_logger()`, `logger_with_level(level)` | Logger value; default is off with prefix `goose-wa` |
| `log_level_name/from_name/value(level)`, `logger_should_log(logger, level)`, `log_format(logger, level, message)` | Level helpers and pure line formatting (`[goose-wa warn] careful`) |
| `set_logger(logger)`, `set_log_level(level)`, `current_logger()`, `current_log_level()`, `config_apply_logger(config)` | Process-wide logger state, one active logger per process like the client facade |
| `log_line(level, message)`, `log_debug/info/warn/error(message)`, `log_wa_error(error)` | Emit when the level passes; each returns whether the line was printed |

Implementation: `error_kind_from_message` at `errors.goose` line 102, `error_describe` at line 187, `logger_should_log` at `logger.goose` line 54, `log_line` at
line 97.

### Client facade (`client/`)

`WaClient` owns the identity and signal store files and drives the connection; the
transport, Noise session, pending queue, and signal store live in library
globals because Goose root structs cannot be nested, so one `WaClient` is active per
process. Methods are plain functions taking `client: WaClient&` first, callable as `client.wa_client_connect()`.

| Function / type | Notes |
| --- | --- |
| `new_wa_client(identity_path) -> WaClient, bool` | Load or create identity + signal store (`<identity>.signal.bin`) |
| `new_wa_client_with_options(identity_path, options)` | With `ClientOptions { auto_reconnect, auto_read_receipt, auto_composing_presence }` |
| `wa_client_connect(client) -> bool` | Noise connect, login (515 reconnect), active IQ, prekey top-up |
| `wa_client_pair(client, phone) -> u8[>..], bool` | Request pairing code for an unpaired identity |
| `wa_client_pair_qr(client) -> u8[>..], bool` | Connect for registration and return the first QR payload to render |
| `wa_client_pair_qr_current(client)`, `wa_client_pair_qr_advance(client)` | Current QR payload; rotate to the next ref and return its payload |
| `wa_client_wait_pairing(client) -> bool` | Wait for pair-success, then reconnect and log in |
| `wa_client_wait_pairing_timeout(client, timeout_ms) -> PairWaitStatus` | Bounded pairing wait; `TimedOut`/`QrRefreshed` mean re-render the QR and call again, `Paired` means saved and logged in |
| `wa_client_logout(client) -> bool` | Remove this companion device server-side, clear pairing, wipe and save the store |
| `wa_client_backup(client, path)`, `wa_client_restore_backup(client, path)` | Checksummed identity+store backup file; restore only while disconnected |
| `wa_client_store_stats(client) -> StoreStats`, `wa_client_clear_store(client)` | Store counts; wipe the store while disconnected |
| `wa_client_disconnect(client)` | Close the connection |
| `wa_client_state/is_paired/is_connected/own_jid/own_lid/error(client)` | Accessors |
| `wa_client_last_error(client) -> WaError`, `wa_client_set_wa_error(client, error)`, `wa_client_clear_error(client)` | Typed view of the last failure; setting an error also logs it when the logger is enabled |
| `wa_client_send_text(client, phone, text)`, `wa_client_send_group_text(client, group, text)` | Text DM/group |
| `wa_client_send_quoted`, `wa_client_send_group_quoted`, `wa_client_send_reaction`, `wa_client_send_group_reaction` | Quoted replies and reactions |
| `wa_client_send_interactive`, `wa_client_send_group_interactive` | Button/list cards |
| `wa_client_send_image/group_image/sticker/group_sticker/sticker_metadata/audio/group_audio/document/group_document/video/group_video` | Media DM/group from plaintext bytes |
| `wa_client_joined_groups(client, groups)`, `wa_client_group_info(client, group, info)` | Group list/info; info also feeds the LID/PN cache |
| `wa_client_resolve_lid(client, jid)`, `wa_client_resolve_pn(client, jid)` | LID/PN conversion from the automatic cache |
| `wa_client_send_presence(client, name)`, `wa_client_send_typing(client, chat, composing)`, `wa_client_send_chat_state(client, chat, PresenceKind)`, `wa_client_mark_read(client, chat, id, participant)` | Presence, typing/recording chat state, read receipt |
| `wa_client_next_event(client, timeout_ms) -> ClientEvent, bool` | Next message/receipt/presence event; pings and acks handled inside |
| `wa_client_wait_message(client, timeout_ms) -> IncomingText, bool` | Skip non-message events until a message arrives |
| `ClientEvent { kind, receipt_id, receipt_type, receipt, presence, from, tag, message }`, `client_event_summary(event)` | Event envelope; `receipt`/`presence` are typed `ReceiptInfo`/`PresenceInfo`, `message` is the decrypted `IncomingText` |
| `Client`, `new_client(options)`, `ConnectionState`, `EventKind` | Earlier skeleton types, kept for compatibility |

### JIDs and message types (`types/`)

| Function / type | Notes |
| --- | --- |
| `JID { user, raw_agent, device, integrator, server }` | Core address type (alias of `signal::JID`, see `types/signal.goose`) |
| `signal::new_user_jid(phone)`, `signal::new_jid(user, server)`, `signal::new_group_jid(id)`, `signal::new_ad_jid(user, agent, device)` | Constructors (signal package) |
| `signal::parse_jid(text) -> JID, bool` | Parses `user@server`, `user:device@server`, `user.agent:device@server` |
| `signal::jid_string(jid)`, `signal::ad_string(jid)` | Formatting (`ad_string` always includes agent and device) |
| `signal::to_non_ad(jid)`, `signal::with_device(jid, device)`, `signal::actual_agent(jid)` | Normalization helpers |
| `signal::signal_address_user(jid)` | Signal address username (`user` or `user_agent`) |
| `signal::is_empty(jid)`, `signal::is_broadcast_list(jid)` | Predicates |
| `signal::SERVER_USER`, `signal::SERVER_HIDDEN`, `signal::SERVER_GROUP`, `signal::SERVER_BROADCAST`, `signal::SERVER_NEWSLETTER`, `signal::SERVER_HOSTED`, `signal::SERVER_HOSTED_LID`, … | Server constants (signal package) |
| `MessageKind`, `TextMessage`, `MessageInfo`, `text_message(text)`, `text_message_info(...)`, `message_kind_name(kind)`, `incoming_message_kind(message)` | Message data types (`types/message.goose`) |
| `ChatKind`, `ChatInfo`, `chat_kind(jid)`, `chat_kind_name(kind)`, `is_direct_chat(jid)`, `is_group_chat(jid)`, `chat_info(jid, name)` | Chat classification: direct, group, broadcast, newsletter, status (`types/chat.goose`) |
| `MediaKind`, `MediaDescriptor`, `media_kind_name(kind)`, `media_kind_from_mimetype(mimetype)`, `incoming_media_kind(message)`, `incoming_media_descriptor(message)` | Unified media kind/descriptor across image, sticker, audio, voice, document, video (`types/media.goose`) |
| `GroupRole`, `GroupParticipant`, `GroupSummary`, `group_role_name/from_name`, `group_summary(group)`, `group_info_summary(info)`, `group_participant(info, index)` | Group participant with alternate JID and member/admin/superadmin role; roles are parsed from group metadata (`types/group.goose`) |
| `PresenceKind`, `PresenceInfo`, `presence_kind_name/from_name`, `presence_is_typing(kind)`, `presence_info(from, chat, kind)` | Available/unavailable/composing/paused/recording presence (`types/presence.goose`) |
| `ReceiptKind`, `ReceiptInfo`, `receipt_kind_name/from_name`, `receipt_is_read(kind)` | Delivery/read/read-self/played/sender/retry/inactive receipts (`types/receipt.goose`) |
| `EventSummary`, `event_kind_name(kind)`, `event_kind_from_tag(tag)`, `event_is_message(kind)` | Event kind helpers; `EventKind` also covers `Notification` (`types/event.goose`) |

### Identity and stores (`store/`)

| Function / type | Notes |
| --- | --- |
| `DeviceIdentity` | Noise/identity/signed-prekey keys, registration id, JID user, device id, LID user, account identity |
| `signal::new_device_identity() -> DeviceIdentity, bool` | Fresh unpaired identity |
| `signal::load_or_create_device_identity(path)`, `signal::load_device_identity(path)`, `signal::save_device_identity(path, device)` | Identity file persistence (signal package) |
| `SignalStore` | Sessions, prekeys, privacy tokens, sender keys, LID/PN mappings |
| `signal::load_or_create_signal_store(path, store)`, `signal::load_signal_store(path, store)`, `signal::save_signal_store(path, store)` | Signal store file persistence (v3 write, v1+v2+v3 read; signal package) |
| `signal::signal_store_bytes(store)`, `signal::signal_store_from_bytes(data, store)` | In-memory serialization |
| `signal::store_stats(store) -> StoreStats`, `signal::store_clear_all(store) -> StoreStats` | Counts per section; wipe every section (signal package) |
| `signal::store_session_count/has_session/delete_session/delete_sessions_for_user/prune_unestablished_sessions/clear_sessions(store, ...)` | Signal session management |
| `signal::store_prekey_count/ready_prekey_count/uploaded_prekey_count/generate_prekeys/has_prekey/delete_prekey/mark_prekey_uploaded/prune_uploaded_prekeys/clear_prekeys(store, ...)` | One-time prekey management |
| `signal::store_sender_key_count/has_sender_key/delete_sender_key/clear_sender_keys_for_group/clear_sender_keys(store, ...)` | Group sender-key management |
| `store_lid_mapping_count/remember_lid_pn/forget_lid/forget_pn/clear_lid_mappings(store, ...)` | LID/PN cache management (`store/lid_cache.goose`) |
| `store_backup_bytes(device, store)`, `store_backup_from_bytes(data, device, store)` | Checksummed identity+store bundle (`GWBAK` v1, SHA-256 trailer) |
| `save_store_backup(path, device, store)`, `load_store_backup(path, device, store)` | Backup file persistence |
| `backup_store_files(identity_path, store_path, backup_path)`, `restore_store_backup(backup_path, identity_path, store_path)` | Bundle/restore the two credential files; restore validates checksum and both formats before writing |

### Connection, Noise, and requests (`protocol/transport/`)

| Function / type | Notes |
| --- | --- |
| `Transport`, `NoiseSession`, `PendingNodes`, `RequestIds` | Connection state owned by the caller |
| `noise_connect(transport, session, device) -> bool` | WebSocket + Noise handshake + registration/login payload |
| `noise_close(transport)` | Close the connection |
| `next_node(transport, session, pending, tree, timeout_ms) -> i64` | Next stanza: `1` node, `0` timeout, `-1` error; queued nodes first |
| `pending_pop(pending, tree) -> bool`, `pending_count(pending)` | Drain/inspect the queued-stanza queue |
| `send_node(transport, session, tree) -> bool` | Encode and send one binary node |
| `new_request_ids()`, `next_request_id(ids)` | IQ request id generator |
| `send_iq_and_wait(transport, session, pending, request, id, response, timeout_ms) -> bool` | Send an IQ and wait for its result, queueing other stanzas |
| `iq_is_error(tree) -> bool` | Whether an IQ response is an error |
| `is_ping(tree)`, `answer_ping(transport, session, tree)` | Server ping handling |
| `send_active(transport, session, id) -> bool` | Post-login active IQ |
| `stream_error_code(tree) -> u8[>..], bool` | Code of a `stream:error` node (e.g. `"515"`) |
| `generate_message_id(own_user) -> u8[>..], bool` | WhatsApp-format message id |

### Pairing (`pairing/`)

| Function / type | Notes |
| --- | --- |
| `PairingState` | State carried through the phone-code pairing flow |
| `pair_phone(transport, session, device, pairing, phone, show_push, client_name) -> u8[>..], bool` | Request a pairing code; returns the code to show the user |
| `handle_code_pair_notification(transport, session, device, pairing, tree) -> bool` | Sends `companion_finish` |
| `handle_pair_success(transport, session, device, tree) -> bool` | Verifies and confirms pair-success, records JID/device id in the identity |
| `ack_pair_device(transport, session, tree) -> bool` | Ack a `pair-device` IQ |
| `PairQrState`, `PairQrRef` | QR refs captured from `pair-device`, with rotation index |
| `pair_qr_payload(device, ref) -> u8[>..]` | QR payload string: ref and base64 noise/identity public keys and ADV secret |
| `pair_qr_ref_count(tree)`, `pair_qr_ref_at(tree, index)` | Inspect refs on a `pair-device` node |
| `pair_qr_capture(qr, tree)`, `pair_qr_current(qr, device)`, `pair_qr_advance(qr)`, `pair_qr_remaining(qr)`, `pair_qr_reset(qr)` | Capture refs, current payload, rotate to the next ref, count left, clear |
| `PairWaitStatus` | `Waiting`, `QrRefreshed`, `Paired`, `Failed`, `StreamEnded`, `TimedOut` |
| `pairing_handle_node(transport, session, device, pairing, qr, tree) -> PairWaitStatus` | Process one stanza during pairing (ping, pair-device, code notification, pair-success) |
| `wait_for_pairing(transport, session, device, pairing, qr, timeout_ms) -> PairWaitStatus` | Bounded pairing wait loop for both code and QR flows |
| `logout_node(device, id, tree)`, `send_logout(transport, session, pending, ids, device) -> bool` | Build/send the `remove-companion-device` IQ |
| `device_clear_pairing(device) -> bool`, `pairing_clear_state(pairing, qr)` | Forget the pairing locally (fresh ADV secret) and clear pairing state |
| `pair_phone_request(phone, ...)`, `PairPhoneRequest`, `PairPhoneResult`, `PairClientType` | Pairing request types |

### Prekeys and USync (`protocol/transport/prekeys.goose`, `protocol/identity/usync.goose`)

| Function / type | Notes |
| --- | --- |
| `get_server_prekey_count(transport, session, pending, ids) -> i64, bool` | One-time prekeys left on the server |
| `upload_prekeys(transport, session, pending, ids, device, store, store_path, count) -> bool` | Generate and upload prekeys |
| `signal::WANTED_PREKEY_COUNT` (50), `signal::MIN_PREKEY_COUNT` (5) | Top-up thresholds used by the examples |
| `fetch_prekey_bundles(transport, session, pending, ids, devices) -> BundleResult[>..], bool` | Fetch bundles (consumes one prekey per device server-side) |
| `usync_users(transport, session, pending, ids, jids, want_info, store) -> UsyncUser[>..], bool` | LID mapping (`want_info`) and/or device lists |
| `usync_find_user(users, jid) -> i64` | Index of a user in a USync result, or `-1` |
| `UsyncUser { jid, lid, has_lid, devices, device_count }` | USync result entry |
| `resolve_lid_to_pn(store, jid) -> JID, bool`, `resolve_pn_to_lid(store, jid) -> JID, bool` | Convert between LID and phone-number JIDs from the automatic cache (device preserved; a JID already in the target form passes through) |
| `lid_pn_remember(store, lid, pn)`, `lid_pn_remember_pair(store, a, b)` | Record a LID/PN pair manually (either order for the pair form) |
| `lid_pn_harvest_node(store, tree, node)`, `lid_pn_remember_group(store, info)`, `lid_pn_remember_usync(store, users)` | Learn pairs from a stanza, group metadata, or USync results (called automatically by receive, group send, and USync) |
| `is_lid_jid(jid)`, `is_pn_jid(jid)`, `LidPnMapping { lid, pn }` | Predicates and the persisted mapping entry |

### Direct messages (`protocol/message/message_send.goose`, `protocol/message/message_receive.goose`)

| Function / type | Notes |
| --- | --- |
| `send_text_message(transport, session, pending, ids, device, store, store_path, recipient_phone, text) -> SendTextResult, bool` | Send one text message and wait for the ack |
| `handle_incoming_message(transport, session, device, store, store_path, tree) -> IncomingText, bool` | Decrypt a `message` node (DM or group), receipt it, report it |
| `IncomingText`, `SendTextResult` | Result types (see above) |
| `send_stanza_ack(transport, session, tree, error_code) -> bool` | Ack a stanza the way WhatsApp expects |
| `send_delivery_receipt(transport, session, tree, is_from_me) -> bool` | Delivery receipt for a message node |
| `send_retry_receipt(transport, session, device, store, store_path, tree, retry_count, include_keys) -> bool` | Ask the sender to resend an undecryptable message |
| `send_presence_available(transport, session, name) -> bool` | Announce presence |
| `handle_privacy_token_notification(store, tree) -> i64` | Store privacy tokens from a notification; returns how many |
| `signal::decrypt_enc_node(store, device, sender, enc_type, content) -> u8[>..], bool` | Decrypt one `pkmsg`/`msg` payload (padded plaintext; signal package) |

### Groups and sender keys (`protocol/group/`, signal package)

| Function / type | Notes |
| --- | --- |
| `get_joined_groups(transport, session, pending, ids, groups) -> bool` | Fill `groups: JoinedGroup[>..]` |
| `get_group_info(transport, session, pending, ids, group, info) -> bool` | Fill `info: GroupInfo` (participants + alternates) |
| `send_group_text_message(transport, session, pending, ids, device, store, store_path, group, text) -> SendGroupResult, bool` | Send one group text message and wait for the ack |
| `send_group_text_message_fresh(...)` | Same, after recreating all participant sessions and rotating our sender key |
| `handle_group_retry_receipt(transport, session, pending, ids, device, store, store_path, tree, group, message_id, text) -> bool` | Answer a retry receipt for a sent group message with a direct encrypted resend |
| `GroupInfo`, `JoinedGroup`, `SendGroupResult` | Result types (see above) |
| `parse_group_node(tree, node, info) -> bool` | Parse a `<group>` node |
| `participant_list_hash(devices) -> u8[>..]` | The `phash` value for a device list |
| `signal::sender_key_ensure_own(store, group, own) -> i64` | Create our sender key for a group if needed; record index |
| `signal::sender_key_distribution_bytes(state) -> u8[>..]` | Serialized distribution message for a state |
| `signal::wa_sender_key_distribution_bytes(group, axolotl) -> u8[>..]` | Wrap it in a waE2E message |
| `signal::wa_parse_sender_key_distribution(data) -> u8[>..], u8[>..], bool` | Extract distribution bytes and group id from a decrypted message |
| `signal::sender_key_process_distribution(store, group, sender, data) -> bool` | Store an incoming distribution message |
| `signal::sender_key_encrypt(store, group, own, padded) -> u8[>..], bool` | Encrypt padded plaintext; signed `SenderKeyMessage` bytes |
| `signal::sender_key_decrypt(store, group, sender, content) -> u8[>..], bool` | Verify and decrypt an `skmsg` payload (padded plaintext) |
| `SenderKeyRecord`, `SenderKeyState` | Persisted sender-key state (in `SignalStore.sender_keys`) |

### Image media (`protocol/media/media.goose`, `protocol/media/group_media.goose`, `protocol/media/http_client.goose`)

| Function / type | Notes |
| --- | --- |
| `query_media_connection(transport, session, pending, ids, connection) -> bool` | Fill `MediaConnection` (auth token and media hosts) via the `w:m` IQ |
| `upload_image_media(connection, plaintext) -> UploadedImage, u8[>..], bool` | Encrypt and upload a JPEG/PNG/GIF; error text on failure |
| `download_image_media(connection, image) -> u8[>..], u8[>..], bool` | Download, verify hashes/HMAC, and decrypt an image |
| `send_group_image_message(transport, session, pending, ids, device, store, store_path, group, plaintext, caption) -> SendGroupImageResult, bool` | Upload, then send to a group and wait for the ack |
| `parse_image_info(data, image) -> bool` | Extract `ImageInfo` from a decrypted waE2E message |
| `wa_image_message_bytes(uploaded, caption) -> u8[>..]` | Build the waE2E image message protobuf |
| `encrypt_image_media(plaintext, media_key)`, `decrypt_image_media(encrypted, media_key, file_sha256, file_enc_sha256)` | Media encryption primitives |
| `image_dimensions(data) -> i64, i64, u8[>..], bool` | Width, height, and mimetype for JPEG/PNG/GIF |
| `MediaConnection`, `UploadedImage`, `ImageInfo`, `SendGroupImageResult` | Result types (see above) |
| `https_request(host, method, path, body, content_type) -> HttpResponse, u8[>..], bool` | Minimal HTTPS client used for media hosts |

### Sticker and audio media (`protocol/media/`)

| Function / type | Notes |
| --- | --- |
| `send_sticker_message(transport, session, pending, ids, device, store, store_path, recipient_phone, plaintext) -> SendMediaResult, bool` | Upload a WebP sticker, then send to a DM and wait for the ack |
| `send_group_sticker_message(transport, session, pending, ids, device, store, store_path, group, plaintext) -> SendMediaResult, bool` | Same, to a group via sender key |
| `send_audio_message(transport, session, pending, ids, device, store, store_path, recipient_phone, plaintext, seconds, ptt) -> SendMediaResult, bool` | Upload audio, then send to a DM; `ptt=true` is a voice note, `seconds=0` derives Ogg Opus duration |
| `send_group_audio_message(transport, session, pending, ids, device, store, store_path, group, plaintext, seconds, ptt) -> SendMediaResult, bool` | Same, to a group via sender key |
| `upload_sticker_media(connection, plaintext)`, `download_sticker_media(connection, sticker)` | Encrypted WebP upload/download (image media keys) |
| `upload_audio_media(connection, plaintext, seconds, ptt)`, `download_audio_media(connection, audio)` | Encrypted audio upload/download (audio media keys) |
| `parse_sticker_info(data, sticker) -> bool`, `parse_audio_info(data, audio) -> bool` | Extract `StickerInfo` / `AudioInfo` from a decrypted waE2E message |
| `wa_sticker_message_bytes(uploaded)`, `wa_audio_message_bytes(uploaded, waveform)` | Build the waE2E sticker/audio protobufs |
| `webp_dimensions(data) -> i64, i64, bool, bool` | Width, height, animated flag, ok for VP8/VP8L/VP8X WebP |
| `audio_mimetype(data)`, `ogg_opus_seconds(data)`, `audio_waveform(data)` | Audio header detection, Ogg Opus duration, 64-bucket waveform |
| `encrypt_media_for(plaintext, media_key, info)`, `decrypt_media_for(encrypted, media_key, file_sha256, file_enc_sha256, info)` | Generic media encryption primitives keyed by HKDF info string |
| `UploadedMedia`, `StickerInfo`, `AudioInfo`, `SendMediaResult` | Result types (see above) |
| `sticker_metadata(pack_name, publisher, emojis) -> StickerMetadata` | EXIF pack/author metadata; `emojis` is comma-separated |
| `webp_with_sticker_metadata(webp, metadata) -> u8[>..], bool` | Rewrite a WebP with the WhatsApp sticker EXIF chunk (replaces any existing one) |
| `parse_sticker_metadata(webp, metadata) -> bool` | Read pack id/name/publisher/emojis back from a WebP EXIF chunk |
| `send_sticker_message_with_metadata(..., recipient_phone, plaintext, metadata) -> SendMediaResult, bool` | Tag with EXIF metadata, upload, send to a DM |
| `send_group_sticker_message_with_metadata(..., group, plaintext, metadata) -> SendMediaResult, bool` | Same, to a group via sender key |

### Document and video media (`protocol/media/document_video.goose`, `protocol/media/document_video_send.goose`)

| Function / type | Notes |
| --- | --- |
| `send_document_message(transport, session, pending, ids, device, store, store_path, recipient_phone, plaintext, file_name, mimetype, caption, page_count) -> SendMediaResult, bool` | Upload a document, then send to a DM and wait for the ack; empty mimetype is auto-detected |
| `send_group_document_message(transport, session, pending, ids, device, store, store_path, group, plaintext, file_name, mimetype, caption, page_count) -> SendMediaResult, bool` | Same, to a group via sender key |
| `send_video_message(transport, session, pending, ids, device, store, store_path, recipient_phone, plaintext, file_name, mimetype, caption, seconds, width, height, gif_playback) -> SendMediaResult, bool` | Upload a video, then send to a DM; 0 seconds/width/height are derived from MP4/MOV metadata |
| `send_group_video_message(transport, session, pending, ids, device, store, store_path, group, plaintext, file_name, mimetype, caption, seconds, width, height, gif_playback) -> SendMediaResult, bool` | Same, to a group via sender key |
| `upload_document_media(connection, plaintext, file_name, mimetype, caption, page_count)`, `download_document_media(connection, document)` | Encrypted document upload/download (document media keys) |
| `upload_video_media(connection, plaintext, file_name, mimetype, caption, seconds, width, height, gif_playback)`, `download_video_media(connection, video)` | Encrypted video upload/download (video media keys) |
| `parse_document_info(data, document) -> bool`, `parse_video_info(data, video) -> bool` | Extract `DocumentInfo` / `VideoInfo` from a decrypted waE2E message, including the document-with-caption wrapper |
| `wa_document_message_bytes(uploaded)`, `wa_video_message_bytes(uploaded)` | Build the waE2E document/video protobufs |
| `document_mimetype(data, file_name)`, `video_mimetype(data, file_name)`, `mp4_video_metadata(data)` | Header/extension detection and MP4 duration/dimensions |
| `DocumentInfo`, `VideoInfo` | Incoming document/video descriptors; also filled on `SendMediaResult.document` / `.video` |

### Quoted replies and reactions (`protocol/message/quote_reaction.goose`)

| Function / type | Notes |
| --- | --- |
| `quoted_text_message(stanza_id, participant, text) -> QuotedMessage` | Quote descriptor for a text message |
| `send_quoted_text_message(..., recipient_phone, text, quoted) -> SendMediaResult, bool` | Send a quoted reply in a DM and wait for the ack |
| `send_group_quoted_text_message(..., group, text, quoted) -> SendMediaResult, bool` | Same, to a group via sender key |
| `send_reaction_message(..., recipient_phone, target_id, target_from_me, reaction) -> SendMediaResult, bool` | React in a DM; empty `reaction` removes it |
| `send_group_reaction_message(..., group, target_id, target_sender, target_from_me, reaction) -> SendMediaResult, bool` | Same, to a group via sender key |
| `parse_quoted_info(data, quoted) -> bool`, `parse_reaction_info(data, reaction) -> bool` | Extract `QuotedMessage` / `ReactionInfo` from a decrypted waE2E message |
| `wa_quoted_text_message_bytes(text, quoted)`, `wa_reaction_message_bytes(chat, sender, from_me, target_id, reaction, timestamp_ms)`, `wa_context_info_bytes(quoted)`, `wa_message_key_bytes(chat, sender, from_me, target_id)` | Build the waE2E protobufs |
| `QuotedMessage`, `ReactionInfo` | Quote/reaction descriptors (see above) |

### Interactive buttons and lists (`protocol/message/interactive.goose`)

| Function / type | Notes |
| --- | --- |
| `quick_reply_button(display_text, id) -> InteractiveButton` | Native-flow quick-reply button |
| `list_row(title, description, id) -> ListRow`, `list_section(title, rows) -> ListSection` | Single-select list building blocks, max 16 rows per section |
| `single_select_button(title, sections) -> InteractiveButton` | Native-flow single-select list button |
| `native_flow_button(name, params_json) -> InteractiveButton` | Any other native-flow button, params passed through |
| `send_interactive_message(..., recipient_phone, body, footer, buttons) -> SendMediaResult, bool` | Send an interactive card in a DM and wait for the ack |
| `send_group_interactive_message(..., group, body, footer, buttons) -> SendMediaResult, bool` | Same, to a group via sender key |
| `parse_interactive_response(data, response) -> bool` | Extract a click from a decrypted waE2E message (native flow, buttons, or list response) |
| `wa_interactive_message_bytes(body, footer, buttons)`, `add_native_flow_biz_node(tree, root)` | Build the waE2E protobuf and the companion biz node |
| `InteractiveButton`, `ListRow`, `ListSection`, `InteractiveResponse` | Button/list descriptors and parsed click |

### Binary nodes and codec (`protocol/codec/`, `goose_wa.goose`, signal package)

| Function / type | Notes |
| --- | --- |
| `BinaryNodeTree` | Decoded/encodable node tree (flat node/attribute arrays over one byte buffer; alias of `signal::BinaryNodeTree`) |
| `signal::binary_node_add(tree, parent, tag) -> i64` | Add a node; returns its index (`parent = -1` for the root) |
| `signal::binary_node_add_attribute(tree, node, key, value) -> bool` | String attribute |
| `binary_node_add_jid_attribute(tree, node, key, jid) -> bool` | JID attribute |
| `signal::binary_node_set_content(tree, node, content) -> bool` | Byte content (leaf nodes only) |
| `signal::node_tag(tree, node)`, `signal::node_content(tree, node)`, `signal::node_attribute(tree, node, key)`, `signal::node_jid_attribute(tree, node, key)` | Read helpers (signal package) |
| `signal::node_child(tree, parent, tag) -> i64`, `signal::node_children(tree, parent) -> i64[>..]` | Child lookup |
| `signal::node_describe(tree, node)`, `node_tree_string(tree)` | Human-readable rendering for logs |
| `codec_encode_nodes(tree) -> u8[>..], bool`, `codec_decode_nodes(data, at, tree) -> i64, bool` | Binary node encode/decode (dictionary v3) |
| `codec_encode_string(value)`, `codec_decode_string(data, at)` | Binary string encode/decode |
| `codec_encode_jid(jid)`, `codec_decode_jid(data, at)` | JID encode/decode |
| `CodecTokenDictionary`, `codec_dictionary_add/lookup/index`, `codec_*_with_dictionary` | Runtime dictionary variants, for experiments |

### Signal and crypto primitives (signal package)

These live in the [signal](https://github.com/jochris/signal) package and are
called through its namespace; only their types are re-exported here as
aliases (`types/signal.goose`). Lower-level building blocks, exposed for
tests and advanced use: `signal::signal_process_bundle`,
`signal::signal_process_prekey_message`, `signal::signal_encrypt`,
`signal::signal_decrypt_message`, `signal::signal_has_session`,
`signal::signal_generate_prekeys`, `signal::wa_pad_message` /
`signal::wa_unpad_message`, `signal::wa_text_message_bytes`,
`signal::wa_parse_text_message`, `KeyPair`, `signal::new_key_pair`,
`signal::key_pair_from_private`, `signal::x25519`, `signal::xeddsa_sign`,
`signal::xeddsa_verify`, `signal::sha256`, `signal::sha512`,
`signal::hmac_sha256`, `signal::hkdf_sha256`,
`signal::aes_gcm_encrypt/decrypt`, `signal::aes_cbc_encrypt/decrypt`,
`signal::aes_ctr_xor`, `signal::proto_field_bytes`,
`signal::proto_field_varint`, `signal::proto_find_bytes`,
`signal::proto_find_varint`.

## Project structure

```text
goose-wa/
├── README.md               This document
├── goose_wa.goose          Package entry point; declares the signal dependency, imports every module
├── config.goose            Library version and internal config defaults
├── errors.goose            Typed WaError/ErrorKind, message classification
├── logger.goose            Leveled logger, off by default, config-driven
├── client/                 WaClient facade (connect, send, media, group, receive)
│   ├── client.goose, connect.goose, events.goose, pairing.goose
│   └── send.goose, media.goose, group.goose, presence.goose, receive.goose, store.goose
├── pairing/                Pairing code and QR flows, pairing wait loop, logout
│   ├── code.goose, qr.goose, wait.goose
│   └── logout.goose, types.goose
├── protocol/
│   ├── codec/              Binary string/node codec, token dictionaries, compression
│   │   ├── jid.goose, node_decode.goose, node_encode.goose
│   │   ├── string.goose, string_decode.goose
│   │   └── token.goose, token_single.goose, token_double.goose, compression.goose
│   ├── transport/          WebSocket/TLS, Noise handshake, connection, IQ requests, prekey transport
│   │   ├── transport.goose, noise.goose, prekeys.goose
│   │   └── connection.goose, request.goose
│   ├── message/            Direct messages, quoted replies, reactions, interactive buttons/lists
│   │   ├── message_send.goose, message_receive.goose
│   │   └── quote_reaction.goose, interactive.goose
│   ├── group/              Group info/list, group text sending, retry receipts
│   │   └── group_message.goose, retry_receipt.goose
│   ├── media/              Media upload, download, sending, and metadata
│   │   ├── http_client.goose, media.goose, media_generic.goose
│   │   ├── dm_media.goose, group_media.goose
│   │   ├── sticker_audio.goose, sticker_audio_send.goose, sticker_metadata.goose
│   │   └── document_video.goose, document_video_send.goose
│   └── identity/           LID to phone-number mapping and USync device lists
│       └── lid_pn.goose, usync.goose
├── store/
│   ├── device.goose        Device store kinds
│   ├── lid_cache.goose     LID/PN cache management
│   └── backup.goose        Checksummed identity+store backup and restore
├── types/
│   ├── signal.goose        Type aliases re-exporting signal package types
│   ├── message.goose       Message kinds and message data types
│   ├── chat.goose          Chat kinds and chat info
│   ├── media.goose         Media kinds and unified media descriptor
│   ├── group.goose         Group roles, participants, and summaries
│   ├── presence.goose      Presence and chat-state kinds
│   ├── receipt.goose       Receipt kinds and receipt info
│   └── event.goose         Event kind helpers and event summary
├── examples/
│   ├── basic.goose         Minimal package usage
│   ├── client.goose        WaClient facade walkthrough
│   ├── pair.goose          Pairing code or QR payload and reconnect login
│   ├── message.goose       Send one DM, wait for receipts/reply
│   ├── group.goose         List groups, send one group message, listen
│   ├── media.goose         Send media; listen and download incoming media
│   ├── quote_reaction.goose  Quote, reaction, tagged sticker
│   └── interactive.goose   Send button/list card, listen for clicks
└── test/                   Executable tests (see below)
```

Modules are organized by concern: `protocol/` is split by topic into codec, transport,
crypto, message, group, media, and identity folders; storage backends live under
`store/`, data types under `types/`. New protocol features get their own file rather than
growing an existing one.

## Examples

| Program | Usage | What it does |
| --- | --- | --- |
| `examples/basic.goose` | `goose run examples/basic.goose` | Constructs a client and prints its state |
| `examples/client.goose` | `goose run examples/client.goose -- [identity-file]` | WaClient facade: connect, presence, joined groups, one event |
| `examples/pair.goose` | `goose run examples/pair.goose -- [phone \| --qr] [identity-file]` | Pairing code or QR payload (when unpaired) or reconnect login; prints incoming nodes |
| `examples/message.goose` | `goose run examples/message.goose -- [recipient] [identity-file] [wait-seconds] [--dry-run]` | Sends one DM (unless `--dry-run`), waits for receipts and a reply |
| `examples/group.goose` | `goose run examples/group.goose -- [identity-file] [wait-seconds] [--list] [--info <group-jid>] [--send <group-jid>] [--fresh]` | Lists joined groups and/or sends one group message, then listens and answers retry receipts |
| `examples/quote_reaction.goose` | `goose run examples/quote_reaction.goose -- [identity-file] [wait-seconds] [--dm <phone> <webp> \| --only-me <webp> \| --send <group-jid> <webp>]` | Sends a text, a quoted reply, a reaction, and an EXIF-tagged sticker, then listens |
| `examples/interactive.goose` | `goose run examples/interactive.goose -- [identity-file] [wait-seconds] [--dm <phone> \| --only-me \| --send <group-jid>]` | Sends a quick-reply button and single-select list card, then listens and prints clicks |
| `examples/media.goose` | `goose run examples/media.goose -- [identity-file] [wait-seconds] [--send <group-jid> <image> [caption] \| --only-me <image> [caption] \| --dm <phone> <image> [caption] \| --dm-sticker <phone> <webp> \| --dm-audio <phone> <audio> [seconds] \| --dm-voice <phone> <ogg> [seconds] \| --dm-document <phone> <file> [caption] \| --dm-video <phone> <video> [caption] \| --only-me-sticker <webp> \| --only-me-audio <audio> [seconds] \| --only-me-voice <ogg> [seconds] \| --only-me-document <file> [caption] \| --only-me-video <video> [caption] \| --send-sticker <group-jid> <webp> \| --send-audio <group-jid> <audio> [seconds] \| --send-voice <group-jid> <ogg> [seconds] \| --send-document <group-jid> <file> [caption] \| --send-video <group-jid> <video> [caption]]` | Sends image/sticker/audio/document/video media to a DM or group, then listens and downloads incoming media to `/tmp` |

All examples default to `goose-wa-device.bin` as the identity file and keep the signal store next
to it as `goose-wa-device.bin.signal.bin`.

## Tests

Tests are plain Goose programs with assertions; a passing test exits silently
with status 0. Run one with `goose run test/codec_test.goose` (codec implementation: `codec_decode_nodes` at `protocol/codec/node_decode.goose` line 155), or
the whole suite as shown under [Development](#development).

| Test | Covers |
| --- | --- |
| `client_test` | Client skeleton and JID parsing |
| `client_facade_test` | `WaClient` facade offline guards |
| `codec_test` | Binary string/node codec |
| `token_test` | Token dictionaries |
| `crypto_test` | Crypto primitives |
| `identity_test` | Device identity persistence |
| `signal_test` | Two-party Signal sessions and store round trip |
| `sender_key_test` | Group sender keys, store v1/v2, `phash`, group parsing |
| `media_test` | Image dimensions, media encrypt/decrypt, protobuf, HTTP helpers |
| `sticker_audio_test` | WebP/audio headers, sticker/audio encrypt and protobuf |
| `document_video_test` | Document/video mimetype detection, MP4 metadata, encrypt and protobuf |
| `quote_reaction_test` | Sticker EXIF metadata, quoted reply and reaction protobuf |
| `interactive_test` | Button/list params, interactive protobuf, click parse, biz node |
| `lid_pn_test` | Automatic LID/PN mapping, stanza harvest, store persistence |
| `pairing_store_test` | QR payload/ref rotation, pairing node handling, logout node, store management, backup round trip with tamper rejection |
| `types_test` | Chat/media/group/presence/receipt/event type kinds and helpers |
| `config_test` | Library version, config defaults, normalize/validate, store-path helpers |
| `errors_logger_test` | Typed error classification/describe, logger levels, formatting, config wiring |

The sender-key implementation has additionally been cross-checked against
libsignal (the Go implementation WhatsApp clients use): a distribution message
and `skmsg` payloads produced by libsignal decrypt in Goose WA (including out of
order), and Goose WA output decrypts in libsignal.

## Protocol notes

- **Codec.** Binary nodes use token dictionary version 3: all 235 single-byte
  and 1024 double-byte tokens, raw and packed (nibble/hex) strings, JID-pair,
  AD-JID, FB-JID, and Interop-JID encodings, and zlib-compressed frames.
- **Transport.** WebSocket to `web.whatsapp.com` over TLS with certificate verification; when
  `https_proxy`/`HTTPS_PROXY` is set, the TCP connection goes through an HTTP CONNECT tunnel first.
  Frames carry the `WA` header with the dictionary version on the first frame.
- **Noise.** `Noise_XX_25519_AESGCM_SHA256` with verification of the server's certificate chain against
  WhatsApp's pinned key, then a registration or login payload
  (WAWebProtobufsWa6).
- **Signal (direct).** X3DH session setup from prekey bundles, double ratchet
  with up to 8 receiver chains and 64 skipped message keys per session, `pkmsg`
  wrapping until the session is acknowledged, WhatsApp 1–15 byte plaintext
  padding, and the minimal waE2E text protobuf. Sessions are keyed by Signal
  address (LID preferred) plus device.
- **Sender keys (groups).** One record per (group, sender address, device), up
  to 5 states per record (newest first), 64 skipped message keys per state.
  Message keys derive as `HKDF-SHA256(HMAC-SHA256(chain, [1]), info="WhisperGroup", 48)` = IV ‖ AES-256-CBC key; the chain advances with
  `HMAC-SHA256(chain, [2])`. Each `SenderKeyMessage` is XEdDSA-signed with the state's signing key, and the signature
  is verified before the chain moves; state is committed only after a successful
  decrypt, so a bad message cannot corrupt the record. The distribution message
  is sent with every group message, matching WhatsApp Web behavior.
- **Addressing.** LID addressing is supported end to end: LID resolution over
  USync, `peer_recipient_pn` on LID direct messages, `addressing_mode="lid"` on LID groups, and alternate-identity
  mapping on receive. Learned LID/PN pairs persist in the signal store, so `sender_pn`
  resolves even when a later stanza carries no alternate. Hosted devices are
  excluded from group sends.
- **Receipts and acks.** Decrypted messages get a delivery receipt (`type="sender"` for own
  messages); undecryptable recognized messages get a retry receipt (key bundle
  included when a sender key is missing or on later retries, capped below 5
  retries); other stanzas are acked so the server does not redeliver them
  forever. Stanzas that arrive while waiting for an IQ result are acked and
  queued for the main loop.
- **Media.** `media_conn` auth/hosts over the `w:m` IQ, HKDF media keys (`WhatsApp Image Keys` for
  image/sticker, `WhatsApp Audio Keys` for audio, `WhatsApp Document Keys` and `WhatsApp Video Keys` for document/video), AES-256-CBC
  plus a 10-byte truncated HMAC, upload to `/mms/<kind>/<base64url enc-hash>`, and download by direct path with
  encrypted-hash, HMAC, and plaintext-hash verification. Media stanzas are `type="media"`;
  the enc node carries `mediatype` of `image`, `sticker`, `audio`, `ptt` (voice note), `document`, or `video`.
  Sticker pack metadata is a WebP `EXIF` chunk with the WhatsApp sticker JSON
  (`sticker-pack-id/name/publisher`, `emojis`) under a TIFF header.
- **Quotes and reactions.** Quoted replies use `ExtendedTextMessage` with `ContextInfo` (stanza id,
  participant, quoted message, group remote JID); reactions use `ReactionMessage` keyed by
  chat/from-me/ target id/participant, stanza `type="reaction"`, and `decrypt-fail="hide"` on the enc nodes.
- **Privacy tokens.** `trusted_contact` tokens are stored from notifications, attached to
  direct messages and USync queries, and issued back after a successful direct
  send.
- **Server latency.** IQ results (USync device lists, prekey bundles, group
  info) and group message acks can take well over the usual 75 s on a busy
  account, especially while the offline queue is still draining after login; the
  library therefore waits up to 150 s for those, and the examples drain the
  offline queue (until `ib/offline`) before listing or sending.

## Limitations

- Media covers images (JPEG/PNG/GIF), WebP stickers, audio/voice notes
  (Ogg/MP3/WAV/MP4/FLAC), documents, and video, DM and group send, with incoming
  parse and download in DMs and groups. No JPEG thumbnails, polls,
  edits/revokes, location, or contacts. Interactive messages cover native-flow
  quick reply and single select lists with a text body/footer (no header media).
  Quoted replies and reactions cover text quotes (quoted media is not
  reconstructed) and plain emoji reactions. Other incoming non-text messages
  decrypt but expose no payload yet.
- No group management, broadcast/status/newsletter sending, history or app-state
  sync, presence subscription, or calls. QR pairing and logout are implemented
  and unit-tested but have not yet been live-verified against a real
  scan/logout; the QR payload is returned as a string for the caller to render.
- Group messages the server marks `unavailable`/`sender_drop` carry no encrypted payload for this
  device and cannot be decrypted; requesting them from the phone (peer data
  operation) is not implemented.
- Sender keys are not rotated when group membership changes; a removed member
  keeps the chain state they already received, as with any sender-key system
  without rekeying. Distribution is re-sent with every message, so new members
  can read from the first message after they join.
- One `WaClient` is active per process (Goose root structs cannot be nested, so
  transport/session/store live in library globals); the low-level API remains
  available for embedding programs that drive the connection loop themselves
  (see the examples). The API is blocking and single-connection.
- Identity trust is trust-on-first-use with no verification UI, matching typical
  WhatsApp Web client behavior.
- The identity and signal store files are unencrypted. Protect them like
  passwords.
- Very large groups have not been stress-tested; device lists, bundle fetches,
  and distribution encryption are one pass over all participant devices.

## Security notes

- `*.bin` identity/store files, and any store backup file, are full account
  credentials for the linked device. Never commit, share, or upload them.
- Pair only accounts you own or are authorized to operate, and respect
  WhatsApp's terms of service; unofficial clients can get numbers restricted or
  banned.
- Incoming data is treated as untrusted: lengths, counters, and signatures are
  checked before state changes, and session/sender-key state is committed only
  after MAC/signature verification and a successful decrypt.

## Development

- Keep files focused and reasonably small; split large functions instead of
  growing a file past roughly a thousand lines (the token dictionary tables are
  the exception).
- Add a test program under `test/` for new protocol logic, and keep the whole suite
  green, for example: `for t in test/*_test.goose; do goose run "$t" || echo "FAIL $t"; done`
- Run `goose format` on changed files before committing.
- Never commit identity or signal store files (`*.bin` is gitignored).
