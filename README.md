# Goose WA

A WhatsApp Web client library written in [Goose](https://goose-lang.dev),
implementing the WhatsApp multi-device protocol from scratch: binary node
codec, Noise handshake, pairing, Signal end-to-end encryption for direct
messages, sender-key encryption for group messages, and encrypted media
upload/download (image, sticker, and audio).

> **Status: alpha.** The protocol core works end to end against
> `web.whatsapp.com` (pairing, reconnect login, direct text messages, and
> group text and media messages), but the API is still low-level and
> blocking: the
> caller drives the connection loop, like the programs in `examples/`.
> The high-level `Client` facade in `client/` is only a skeleton and is
> not wired to the protocol yet. Expect breaking changes.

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

| Area | Status |
| --- | --- |
| Binary node/string codec (dictionary v3, all 235 single-byte and 1024 double-byte tokens) | Implemented, unit-tested |
| JIDs: user, LID, group, broadcast, newsletter, hosted, AD (agent/device) forms | Implemented, unit-tested |
| WebSocket transport over TLS, HTTP CONNECT proxy via `https_proxy` | Implemented, live-verified |
| Noise_XX_25519_AESGCM_SHA256 handshake with server certificate verification | Implemented, live-verified |
| Phone-number pairing code, pair-success confirmation, reconnect login (incl. 515 stream-error reconnect) | Implemented, live-verified |
| QR pairing | Not implemented |
| Prekey count/upload, prekey bundle fetch | Implemented, live-verified |
| USync: LID resolution and device lists | Implemented, live-verified |
| Direct text messages: Signal sessions (X3DH + double ratchet), skipped message keys, out-of-order delivery | Implemented, unit-tested and live-verified |
| Privacy tokens (`tctoken`), stanza acks, delivery receipts, retry receipts | Implemented, live-verified |
| Group info and joined-group list (`w:g2`) | Implemented, live-verified |
| Group text messages: sender-key distribution, `skmsg` encrypt/decrypt, skipped keys, participant list hash | Implemented, unit-tested (incl. cross-checked against libsignal) and live-verified |
| Image media: encrypted upload, DM and group send, incoming parse, download/decrypt | Implemented, unit-tested and live-verified |
| Sticker media: WebP upload, DM and group send, incoming parse, download/decrypt, EXIF pack/author metadata | Implemented, unit-tested and live-verified (DM) |
| Audio media: Ogg/MP3/WAV/MP4/FLAC upload, audio and voice-note (PTT) DM/group send, incoming parse, download/decrypt | Implemented, unit-tested and live-verified (DM voice note) |
| Other media (video/document) | Not implemented |
| Quoted replies (context info) and reactions: DM and group send, incoming parse | Implemented, unit-tested and live-verified (DM) |
| Interactive native-flow buttons (quick reply, single select list): DM and group send, incoming click parse | Implemented, unit-tested and live-verified (DM and group send) |
| Polls, edits, revokes | Not implemented |
| Group management (create/join/leave/promote/remove, invite links) | Not implemented |
| Broadcast lists, status, newsletters/channels, communities | Not implemented |
| History sync, app state sync, contacts/profile, blocklist, presence subscription | Not implemented |
| Calls | Not implemented |

"Live-verified" means the flow has been run against the real WhatsApp
servers with a paired account; "unit-tested" means covered by the tests in
`test/` without a network connection.

## Requirements

- The **Goose compiler** (developed against `goose-v2026.6`). The examples
  below assume a `goose` binary on your `PATH`; substitute the full path
  to your compiler if needed.
- Native libraries, bound through Goose `extern` blocks:
  - **libsodium** (`libsodium.so.23`) for Curve25519/Ed25519 and hashes
  - **OpenSSL** (`libssl` / `libcrypto`) for TLS, AES-GCM/CTR/CBC,
    PBKDF2, and bignums
  - **zlib** (`libz`) for compressed binary nodes
- A WhatsApp account you can pair as a companion device.

The library is developed and tested on Linux x86-64.

## Install

There is no package registry entry yet; use the repository directly:

```sh
git clone https://github.com/jochris/goose-wa.git
cd goose-wa
```

Import it from a Goose program by relative path. A program in a sibling
directory, for example, does:

```goose
import goose_wa from "../goose-wa/";

fn main() {
    let client = goose_wa::new_client(goose_wa::ClientOptions {});
    print(client.connection_state());
}
```

Programs inside this repository (see `examples/`) import it as
`import goose_wa from "../";`. Everything public lives in the single
`goose_wa` namespace.

## Quickstart

### 1. Pair your account

Pairing uses a phone-number pairing code. The device identity (noise,
identity, and signed-prekey keys, plus the assigned JID/device id after
pairing) is persisted in the file you name:

```sh
goose run examples/pair.goose -- 6281234567890 goose-wa-device.bin
```

The program prints an 8-character pairing code. On your phone, open
**WhatsApp → Settings → Linked devices → Link a device → Link with phone
number instead**, and enter the code. After pair-success the program
confirms the pairing, reconnects, and logs in with the stored identity.
Running the same command again just logs in (no new code) as long as the
identity file still holds a paired JID.

### 2. Send and receive a direct message

```sh
# Send one text message to a phone number, then wait up to 180s for
# receipts and a reply (incoming messages are decrypted and printed):
goose run examples/message.goose -- 6281234567890 goose-wa-device.bin 180

# Dry run: log in, check prekeys and the recipient device list, send
# nothing, and only listen:
goose run examples/message.goose -- 6281234567890 goose-wa-device.bin 180 --dry-run
```

### 3. Groups: list, send, listen

```sh
# List joined groups, then listen for incoming DM/group messages:
goose run examples/group.goose -- goose-wa-device.bin 180 --list

# Send one test text message to a group, then listen:
goose run examples/group.goose -- goose-wa-device.bin 180 \
    --send 120363000000000000@g.us

# Listen only (direct and group messages are decrypted and printed):
goose run examples/group.goose -- goose-wa-device.bin 180
```

### 4. Group image: send, verify download, listen

```sh
# Send a JPEG/PNG/GIF to a group, download the uploaded copy back and
# verify it, then listen (incoming images are downloaded to /tmp):
goose run examples/media.goose -- goose-wa-device.bin 60 \
    --send 120363000000000000@g.us photo.jpg "halo gambar"

# Or send to the joined group whose subject is exactly "Only Me":
goose run examples/media.goose -- goose-wa-device.bin 60 \
    --only-me photo.jpg "halo gambar"

# Stickers (WebP) and voice notes (Ogg Opus) work the same way, in DMs
# and groups; incoming stickers/audio are downloaded to /tmp too:
goose run examples/media.goose -- goose-wa-device.bin 60 \
    --dm-sticker 6281234567890 sticker.webp
goose run examples/media.goose -- goose-wa-device.bin 60 \
    --dm-voice 6281234567890 voice.ogg 2
goose run examples/media.goose -- goose-wa-device.bin 60 \
    --only-me-sticker sticker.webp
goose run examples/media.goose -- goose-wa-device.bin 60 \
    --only-me-voice voice.ogg 2
```

### 5. Quoted reply, reaction, sticker metadata

```sh
# Send a text, a quoted reply to it, a reaction to it, and a sticker
# carrying EXIF pack/author metadata, all in one DM (or group):
goose run examples/quote_reaction.goose -- goose-wa-device.bin 30 \
    --dm 6281234567890 sticker.webp
goose run examples/quote_reaction.goose -- goose-wa-device.bin 30 \
    --only-me sticker.webp
```

### 6. Interactive buttons and list

```sh
# Send a native-flow card with a quick-reply button and a single
# select list, then listen and print clicks:
goose run examples/interactive.goose -- goose-wa-device.bin 60 \
    --dm 6281234567890
goose run examples/interactive.goose -- goose-wa-device.bin 60 --only-me
```

## Concepts

### Identity and signal store files

Two files hold all persistent state, and both are credentials:

- **Device identity** (`goose-wa-device.bin` in the examples): noise,
  identity, and signed-prekey key pairs, registration id, the assigned
  JID user and device id, the account LID, and the account identity
  blob. Created by `load_or_create_device_identity`, updated after
  pairing and login.
- **Signal store** (`<identity-file>.signal.bin`): Signal sessions,
  one-time prekeys, privacy tokens, and group sender keys, in a flat
  binary format (currently version 2; version 1 files still load and are
  upgraded on the next save). Managed with `load_or_create_signal_store`
  / `save_signal_store`.

Keep both files private and out of version control (the repository's
`.gitignore` already ignores `*.bin`). Anyone holding them can impersonate
the linked device. Deleting them means pairing again from scratch.

The store is saved before a message stanza goes out and after every
decrypted incoming message, so ratchet and sender-key counters survive a
crash. If you embed the library, follow the same rule: persist the store
whenever a send or receive function has run.

### JIDs

`JID` is `{ user, raw_agent, device, integrator, server }`. Servers in
use include `s.whatsapp.net` (phone-number users), `lid` (hidden/LID
users), `g.us` (groups), `broadcast`, `newsletter`, and the hosted
variants. Helpers: `new_user_jid`, `new_jid`, `new_group_jid`,
`new_ad_jid`, `parse_jid`, `jid_string`, `ad_string`, `to_non_ad`,
`with_device`, `actual_agent`, `signal_address_user`.

WhatsApp increasingly addresses users by LID instead of phone number.
The send paths resolve LIDs over USync and encrypt to LID Signal
addresses when known; the receive path maps a phone-number sender to its
`sender_lid` / `participant_lid` alternate for decryption. Group
participants are listed by the server in the group's addressing mode
(`pn` or `lid`), with the alternate identity attached to each
participant.

### Connection model

There is no background thread and no event loop inside the library. A
program owns a `Transport`, a `NoiseSession`, and a `PendingNodes` queue,
connects with `noise_connect`, then repeatedly calls `next_node` and
dispatches on the node tag — exactly what `examples/message.goose` and
`examples/group.goose` do. IQ helpers (`send_iq_and_wait`) queue unrelated
stanzas into `PendingNodes` instead of dropping them; drain that queue
through the same dispatch after each request so messages that arrived
mid-request are still decrypted and receipted.

## Pairing and reconnect

`noise_connect(transport, session, device)` opens the WebSocket, runs the
Noise handshake, verifies the server certificate, and sends either a
registration payload (identity has no JID yet) or a login payload
(identity already paired). What happens next is driven by incoming nodes:

1. **Pairing** (registration only): call
   `pair_phone(transport, session, device, pairing, phone, true, "Chrome (Linux)")`
   to request a pairing code, show the code to the user, and keep reading
   nodes. A `notification` of type `companion_reg` goes to
   `handle_code_pair_notification`, which sends the `companion_finish`
   key bundle. The `pair-success` IQ goes to `handle_pair_success`, which
   verifies the device-identity HMAC and account signature, sends
   `pair-device-sign`, and persists the assigned JID/device id into the
   identity. The server then closes the socket; reconnect and log in.
2. **Login**: a `success` node means logged in (it also carries the
   account LID, which the examples persist). A `stream:error` with code
   `515` means "reconnect now" — close, reconnect, log in again. A
   `failure` node means the identity is no longer accepted (for example
   the device was unlinked); pairing again is required.
3. **Post-login**, in the order WhatsApp Web does it: check the server
   prekey count (`get_server_prekey_count`) and top up when low
   (`upload_prekeys`), send the active IQ (`send_active`), and announce
   presence (`send_presence_available`).
4. **While connected**: answer `iq` pings (`is_ping` / `answer_ping`),
   ack `pair-device` IQs (`ack_pair_device`), store privacy tokens from
   notifications (`handle_privacy_token_notification`), and hand
   `message` nodes to `handle_incoming_message`.

`examples/pair.goose` is a complete, minimal implementation of this flow.

## Direct messages

### Sending

```goose
let result, ok = goose_wa::send_text_message(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", "halo!");
// result: id, ack_error, ack_time, participants, pkmsg_count, chat_is_lid
```

`send_text_message` resolves the recipient's LID, lists recipient and own
devices over USync, fetches prekey bundles for devices without a session,
encrypts per device (`pkmsg` for a fresh session, `msg` afterwards,
including device-sent copies to your own other devices), attaches the
device identity and privacy token when needed, saves the store, sends one
message stanza, and waits for the server ack. `ack_error == 0` means the
server accepted the message; delivery/read receipts arrive later as
`receipt` nodes in the receive loop.

### Receiving

Hand every `message` node to `handle_incoming_message`. It decrypts
`pkmsg`/`msg` enc nodes (creating the session from a prekey message when
needed, consuming the one-time prekey), unpads, extracts text, saves the
store, and sends the delivery receipt. It returns an `IncomingText`:

```goose
struct IncomingText {
    id:         u8[..128],
    chat:       JID,        // conversation (group JID for group messages)
    sender:     JID,        // participant for group messages
    timestamp:  i64,
    push_name:  u8[..128],
    enc_type:   u8[..16],   // "pkmsg", "msg", or "skmsg"
    is_from_me: bool,
    is_group:   bool,
    decrypted:  bool,
    has_image:  bool,
    image:      ImageInfo,  // valid when has_image is true
    has_sticker: bool,
    sticker:    StickerInfo, // valid when has_sticker is true
    has_audio:  bool,
    audio:      AudioInfo,   // valid when has_audio is true
    has_quote:  bool,
    quoted:     QuotedMessage, // valid when has_quote is true
    has_reaction: bool,
    reaction:   ReactionInfo,  // valid when has_reaction is true
    text:       u8[>..],    // text, or the image caption
}
```

Text extraction covers conversation text, extended text, device-sent
wrappers, and the ephemeral/view-once wrappers. Image messages set
`has_image`, fill `image` (URL, direct path, mimetype, caption, media
key, file hashes, length, dimensions), and copy the caption into
`text`. Sticker and audio messages set `has_sticker` / `has_audio` and
fill `sticker` / `audio` the same way. Quoted replies set `has_quote`
and fill `quoted` (stanza id, participant, remote JID, quoted text);
reactions set `has_reaction` and fill `reaction` (target id/chat/
participant, from-me flag, emoji text, sender timestamp). Other message
types decrypt successfully but yield empty `text` for now.

If a recognized enc node cannot be decrypted, a retry receipt is sent
(with our key bundle when a group sender key is missing or on later
retries), so the sender resends the message with a fresh session /
sender-key distribution. The resent copy arrives as a new message node
with a `count` attribute and decrypts through the same path.

## Group messages

### Listing groups and group info

```goose
var groups: goose_wa::JoinedGroup[>..] = [];
goose_wa::get_joined_groups(transport, session, pending, ids, groups);
// each: jid, subject, addressing_mode, participant_count

var info = goose_wa::GroupInfo { jid: goose_wa::JID { .. } };
goose_wa::get_group_info(transport, session, pending, ids, group_jid, info);
// info: jid, subject, addressing_mode, participants, alternates
```

`participants` are the member JIDs as the server lists them (phone number
or LID, per the group's addressing mode); `alternates[i]` is the other
identity of `participants[i]` when the server provides it.

### Sending

```goose
let result, ok = goose_wa::send_group_text_message(
    transport, session, pending, ids, device, store, store_path,
    group_jid, "halo grup!");
// result: id, ack_error, ack_time, participant_count, devices,
//         pkmsg_count, addressing_mode, plus diagnostics
//         wire_devices, phash, sender_iteration
```

`send_group_text_message_fresh` is the same send after recreating every
participant Signal session from a fresh prekey bundle and rotating our
sender key — the recovery move when a group message acks at the server
but never appears on recipient devices.

This mirrors WhatsApp's sender-key group encryption:

1. Fetch group info (participants and addressing mode).
2. List every participant's devices over USync (hosted devices and the
   local device itself dropped, so neither appears in the participant
   list or the `phash`).
3. Make sure our sender key for the group exists, creating it (random key
   id, chain key, and signing key pair) on first use. Our sender identity
   is our LID device.
4. Encrypt the **sender-key distribution message** to every participant
   device over the normal one-to-one Signal sessions (`pkmsg`/`msg`
   inside `<participants>`), fetching prekey bundles where needed.
5. Encrypt the text once with the sender key and attach it as the `skmsg`
   enc node, together with the participant list hash (`phash`) and, for
   LID-addressed groups, `addressing_mode="lid"`.
6. Save the store, send, and wait for the server ack.

When any distribution goes out as `pkmsg`, the stanza must also carry
the `device-identity` node (the signed account identity captured at
pair-success); recipient devices silently drop a `pkmsg` distribution
without it — the server still acks, no retry receipt comes back, and
the message never appears. Identity files paired before that identity
was stored therefore fail group sends with a clear re-pair error
instead of sending an invisible message.

The reverse direction matters too: when a participant device cannot
decrypt our `skmsg`, it answers with a retry receipt, and
`handle_group_retry_receipt` resends the same message id directly
Signal-encrypted to that device, carrying the conversation plus a
fresh sender-key distribution (recreating the session from the
receipt's key bundle, or from a fresh bundle at retry count 2 and
above). The group example wires this up for the last message it sent,
persisted next to the signal store so a restart can still answer.

### Receiving

Group messages arrive through the same `handle_incoming_message` call.
A group stanza may carry the distribution message in a direct
`pkmsg`/`msg` enc node first and the `skmsg` enc node after it; both are
processed in order, so a message from a sender whose key you have never
seen decrypts in the same stanza that introduces the key. Senders do not
necessarily include the distribution in every stanza, though: when an
`skmsg` arrives without a known sender key, a retry receipt (with our
key bundle) asks the sender to resend; the resend may carry the
distribution plus a fresh `skmsg`, or the message directly encrypted to
this device as `pkmsg`/`msg` (both observed live, both handled).
Some group stanzas arrive with no enc node at all, only
`<unavailable type="sender_drop"/>`: the server has no payload for this
device, so there is nothing to decrypt and no retry is sent; recovering
those needs a peer message request to the phone, which is not
implemented.
`IncomingText.is_group` is true, `chat` is the group JID, `sender` is the
participant, and `enc_type` is `"skmsg"` for the group payload.
Sender-key state — including skipped message keys for out-of-order
delivery — persists in the signal store.

## Image media

JPEG, PNG, and GIF images are supported. Sending to a group uploads the
encrypted image first, then sends the image protobuf through the normal
sender-key group path:

```goose
var plaintext: u8[>..] = [];
read_file("photo.jpg", plaintext);
let result, ok = goose_wa::send_group_image_message(
    transport, session, pending, ids, device, store, store_path,
    group_jid, plaintext, "halo gambar");
// result: id, ack_error, ack_time, participant_count, devices,
//         pkmsg_count, addressing_mode, direct_path, file_length,
//         width, height, mimetype, image
```

The upload follows WhatsApp's media protocol: query `media_conn`
(`w:m` IQ) for an auth token and hosts, generate a random 32-byte media
key, expand it with HKDF-SHA256 (info `WhatsApp Image Keys`, 112 bytes)
into IV, AES-256-CBC key, and HMAC key, encrypt, append the first 10
bytes of `HMAC-SHA256(mac_key, IV || ciphertext)`, and POST the result
to `/mms/image/<token>` on a media host, where the token is the
base64url SHA-256 of the encrypted bytes. The returned URL and direct
path go into the `ImageMessage` protobuf together with the mimetype,
caption, plaintext and encrypted SHA-256 hashes, file length,
dimensions, media key, and media-key timestamp. The group stanza uses
`type="media"` and the `skmsg` enc node carries `mediatype="image"`.

Downloading reverses it. For an incoming image, hand
`incoming.image` to `download_image_media` with a fresh
`MediaConnection`; it GETs the direct path from a media host, verifies
the encrypted SHA-256, the truncated HMAC, and the plaintext SHA-256,
and returns the decrypted bytes:

```goose
var connection = goose_wa::MediaConnection {};
goose_wa::query_media_connection(transport, session, pending, ids,
                                connection);
let plaintext, error, ok =
    goose_wa::download_image_media(connection, incoming.image);
```

`upload_image_media` and `download_image_media` are also usable
directly. Media HTTP runs over TLS with certificate verification and
honors the same `https_proxy` CONNECT tunnel as the WebSocket
transport. No JPEG thumbnail is generated yet; recipients fetch the
full image from the direct path.

## Sticker and audio media

Stickers are WebP images (static or animated; dimensions are read from
the VP8/VP8L/VP8X header). They reuse the image media path — HKDF info
`WhatsApp Image Keys`, upload to `/mms/image/<token>` — but travel as a
`StickerMessage` protobuf (waE2E field 26) with `mediatype="sticker"`
on the enc node:

```goose
var plaintext: u8[>..] = [];
read_file("sticker.webp", plaintext);
let result, ok = goose_wa::send_sticker_message(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", plaintext);
// or send_group_sticker_message(..., group_jid, plaintext)
// result: SendMediaResult with id, ack_error, participants/devices,
//         pkmsg_count, media_type, uploaded, sticker, audio
```

Audio files (Ogg/Opus, MP3, WAV, MP4/M4A, FLAC, detected from the file
header) use HKDF info `WhatsApp Audio Keys` and upload to
`/mms/audio/<token>`. They travel as an `AudioMessage` protobuf (waE2E
field 8). Pass `ptt=true` for a voice note (`mediatype="ptt"`, the
blue-microphone bubble) or `ptt=false` for a plain audio file
(`mediatype="audio"`). `seconds` is the duration shown in the bubble;
pass 0 to have it derived from an Ogg Opus stream's granule position.
A 64-bucket waveform is generated and attached:

```goose
var plaintext: u8[>..] = [];
read_file("voice.ogg", plaintext);
let result, ok = goose_wa::send_audio_message(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", plaintext, 0, true);
// or send_group_audio_message(..., group_jid, plaintext, 0, true)
```

Incoming stickers and audio arrive through `handle_incoming_message`
as `incoming.sticker` / `incoming.audio` (URL, direct path, mimetype,
media key, hashes, length, dimensions or duration/PTT/waveform).
Download and decrypt them with `download_sticker_media` /
`download_audio_media` and a fresh `MediaConnection`, exactly like
images; hashes and the truncated HMAC are verified before the
plaintext is returned. The media example downloads incoming stickers
to `/tmp/goose-wa-incoming-<id>.webp` and audio to
`/tmp/goose-wa-incoming-<id>.ogg` (or `.mp3`/`.m4a`/`.wav`).

Sticker pack metadata (pack name, publisher/author, emojis) lives in a
WebP `EXIF` chunk holding the WhatsApp sticker JSON, not in the
protobuf. `webp_with_sticker_metadata` rewrites a WebP in place
semantics: it drops any existing `EXIF` chunk, sets the EXIF flag in
`VP8X` (synthesizing a `VP8X` chunk for plain VP8/VP8L files), and
appends the new chunk. `parse_sticker_metadata` reads it back, for
example from a downloaded incoming sticker. The send helpers do the
rewrite before upload:

```goose
let metadata = goose_wa::sticker_metadata("test", "test", "🔥");
let result, ok = goose_wa::send_sticker_message_with_metadata(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", plaintext, metadata);
// or send_group_sticker_message_with_metadata(..., group_jid,
//                                              plaintext, metadata)
```

`sticker_metadata(pack_name, publisher, emojis)` takes a
comma-separated emoji list; the pack id defaults to
`publisher/pack_name` unless `StickerMetadata.pack_id` is set directly.

## Quoted replies and reactions

A quoted reply is an `ExtendedTextMessage` (waE2E field 6) whose
`ContextInfo` (field 17) names the quoted stanza id, its sender
(`participant`), the quoted message itself, and, in groups, the group
as `remoteJid`. Build the quote from the id a send returned (or an
incoming message's id) and the quoted sender's JID:

```goose
let quoted = goose_wa::quoted_text_message(
    first_result.id, own_jid, "test");
let result, ok = goose_wa::send_quoted_text_message(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", "test", quoted);
// or send_group_quoted_text_message(..., group_jid, "test", quoted)
```

A reaction is a `ReactionMessage` (waE2E field 46) keyed by the target
message: chat JID, from-me flag, target id, and the target sender as
`participant` for other people's group messages. It travels with stanza
`type="reaction"` and `decrypt-fail="hide"` on the enc nodes. An empty
reaction text removes a previous reaction:

```goose
let result, ok = goose_wa::send_reaction_message(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", first_result.id, true, "🔥");
// or send_group_reaction_message(..., group_jid, target_id,
//                                target_sender_jid, false, "🔥")
```

Both return `SendMediaResult` with `media_type` `"quote"` or
`"reaction"` and the usual id/ack fields. Incoming quoted replies and
reactions are parsed by `handle_incoming_message` into
`incoming.quoted` / `incoming.reaction`.

## Interactive buttons and lists

An interactive card is a native-flow `InteractiveMessage` (waE2E
field 45) wrapped in a view-once message (field 37) with
`MessageContextInfo` device-list metadata version 2. The stanza must
also carry the companion `biz` node
(`interactive type="native_flow" v="1"` containing
`native_flow v="9" name="mixed"`); without it WhatsApp silently
drops the message even though the server acks it. The send functions
attach that node for both DMs and groups.

Buttons are native-flow entries with a name and a JSON params string.
Helpers build the two common kinds:

```goose
var buttons: goose_wa::InteractiveButton[>..] = [];
buttons.push(goose_wa::quick_reply_button("test", "test"));
let section = goose_wa::list_section("test", [
    goose_wa::list_row("test", "test", "test"),
]);
buttons.push(goose_wa::single_select_button("test", [section]));
let result, ok = goose_wa::send_interactive_message(
    transport, session, pending, ids, device, store, store_path,
    "6281234567890", "test", "test", buttons);
// or send_group_interactive_message(..., group_jid, "test", "test",
//                                   buttons)
```

`quick_reply_button(display_text, id)` sends
`{"display_text": ..., "id": ...}`; `single_select_button(title,
sections)` sends `{"title": ..., "sections": [{"title": ...,
"rows": [{"title": ..., "description": ..., "id": ...}]}]}` with at
most 16 rows per section. `native_flow_button(name, params_json)`
passes any other native-flow button through unchanged. The result is
a `SendMediaResult` with `media_type` `"interactive"`.

Clicks come back as `InteractiveResponseMessage` (field 48) whose
native-flow `paramsJSON` carries the chosen `id`; legacy
`ButtonsResponseMessage` (field 43) and `ListResponseMessage`
(field 39) clicks are parsed too. `handle_incoming_message` fills
`incoming.interactive_response` (`kind`, `name`, `id`,
`display_text`, `params_json`, `version`) and copies the chosen id
into `incoming.text`, so command dispatch can treat a click like a
typed command.


## API reference

Everything is in the `goose_wa` namespace. Functions that can fail return
a trailing `bool` (or a status code where noted) and set `session.error`
on the `NoiseSession` for connection-level failures. This section lists
the intended public surface; lower-level helpers exist in the same
namespace but may change without notice.

### Client skeleton (`client/`)

Not yet wired to the protocol; provided for API shape only.

| Function / type | Notes |
| --- | --- |
| `new_client(options) -> Client` | `ClientOptions { auto_reconnect, auto_read_receipt, auto_composing_presence }` |
| `new_client_with_store(options, device_store) -> Client` | With `memory_device_store()` / `file_device_store(path)` |
| `connection_state(client)`, `client_options(client)`, `device_store(client)` | Accessors |
| `ConnectionState`, `EventKind`, `ConnectedEvent`, `DisconnectedEvent`, `PairSuccessEvent`, `MessageEvent` | Event/state types |

### JIDs and message types (`types/`)

| Function / type | Notes |
| --- | --- |
| `JID { user, raw_agent, device, integrator, server }` | Core address type |
| `new_user_jid(phone)`, `new_jid(user, server)`, `new_group_jid(id)`, `new_ad_jid(user, agent, device)` | Constructors |
| `parse_jid(text) -> JID, bool` | Parses `user@server`, `user:device@server`, `user.agent:device@server` |
| `jid_string(jid)`, `ad_string(jid)` | Formatting (`ad_string` always includes agent and device) |
| `to_non_ad(jid)`, `with_device(jid, device)`, `actual_agent(jid)` | Normalization helpers |
| `signal_address_user(jid)` | Signal address username (`user` or `user_agent`) |
| `is_empty(jid)`, `is_broadcast_list(jid)` | Predicates |
| `SERVER_USER`, `SERVER_HIDDEN`, `SERVER_GROUP`, `SERVER_BROADCAST`, `SERVER_NEWSLETTER`, `SERVER_HOSTED`, `SERVER_HOSTED_LID`, … | Server constants |
| `MessageKind`, `TextMessage`, `MessageInfo`, `text_message(text)`, `text_message_info(...)` | Message data types |

### Identity and stores (`store/`)

| Function / type | Notes |
| --- | --- |
| `DeviceIdentity` | Noise/identity/signed-prekey keys, registration id, JID user, device id, LID user, account identity |
| `new_device_identity() -> DeviceIdentity, bool` | Fresh unpaired identity |
| `load_or_create_device_identity(path)`, `load_device_identity(path)`, `save_device_identity(path, device)` | Identity file persistence |
| `SignalStore` | Sessions, prekeys, privacy tokens, sender keys |
| `load_or_create_signal_store(path, store)`, `load_signal_store(path, store)`, `save_signal_store(path, store)` | Signal store file persistence (v2 write, v1+v2 read) |
| `signal_store_bytes(store)`, `signal_store_from_bytes(data, store)` | In-memory serialization |

### Connection, Noise, and requests (`protocol/transport.goose`, `noise.goose`, `request.goose`, `connection.goose`)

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
| `PairingState` | State carried through the pairing flow |
| `pair_phone(transport, session, device, pairing, phone, show_push, client_name) -> u8[>..], bool` | Request a pairing code; returns the code to show the user |
| `handle_code_pair_notification(transport, session, device, pairing, tree) -> bool` | Sends `companion_finish` |
| `handle_pair_success(transport, session, device, identity_path, tree) -> bool` | Verifies and confirms pair-success, persists JID/device id |
| `ack_pair_device(transport, session, tree) -> bool` | Ack a `pair-device` IQ |
| `pair_phone_request(phone, ...)`, `PairPhoneRequest`, `PairPhoneResult`, `PairClientType` | Pairing request types |

### Prekeys and USync (`protocol/prekeys.goose`, `usync.goose`)

| Function / type | Notes |
| --- | --- |
| `get_server_prekey_count(transport, session, pending, ids) -> i64, bool` | One-time prekeys left on the server |
| `upload_prekeys(transport, session, pending, ids, device, store, store_path, count) -> bool` | Generate and upload prekeys |
| `WANTED_PREKEY_COUNT` (50), `MIN_PREKEY_COUNT` (5) | Top-up thresholds used by the examples |
| `fetch_prekey_bundles(transport, session, pending, ids, devices) -> BundleResult[>..], bool` | Fetch bundles (consumes one prekey per device server-side) |
| `usync_users(transport, session, pending, ids, jids, want_info, store) -> UsyncUser[>..], bool` | LID mapping (`want_info`) and/or device lists |
| `usync_find_user(users, jid) -> i64` | Index of a user in a USync result, or `-1` |
| `UsyncUser { jid, lid, has_lid, devices, device_count }` | USync result entry |

### Direct messages (`protocol/message_send.goose`, `message_receive.goose`)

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
| `decrypt_enc_node(store, device, sender, enc_type, content) -> u8[>..], bool` | Decrypt one `pkmsg`/`msg` payload (padded plaintext) |

### Groups and sender keys (`protocol/group_message.goose`, `sender_key.goose`)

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
| `sender_key_ensure_own(store, group, own) -> i64` | Create our sender key for a group if needed; record index |
| `sender_key_distribution_bytes(state) -> u8[>..]` | Serialized distribution message for a state |
| `wa_sender_key_distribution_bytes(group, axolotl) -> u8[>..]` | Wrap it in a waE2E message |
| `wa_parse_sender_key_distribution(data) -> u8[>..], u8[>..], bool` | Extract distribution bytes and group id from a decrypted message |
| `sender_key_process_distribution(store, group, sender, data) -> bool` | Store an incoming distribution message |
| `sender_key_encrypt(store, group, own, padded) -> u8[>..], bool` | Encrypt padded plaintext; signed `SenderKeyMessage` bytes |
| `sender_key_decrypt(store, group, sender, content) -> u8[>..], bool` | Verify and decrypt an `skmsg` payload (padded plaintext) |
| `SenderKeyRecord`, `SenderKeyState` | Persisted sender-key state (in `SignalStore.sender_keys`) |

### Image media (`protocol/media.goose`, `group_media.goose`, `http_client.goose`)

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

### Sticker and audio media (`protocol/media_generic.goose`, `sticker_audio.goose`, `sticker_audio_send.goose`, `sticker_metadata.goose`)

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

### Quoted replies and reactions (`protocol/quote_reaction.goose`)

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

### Interactive buttons and lists (`protocol/interactive.goose`)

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

### Binary nodes and codec (`protocol/codec/`, `protocol/node_query.goose`, `goose_wa.goose`)

| Function / type | Notes |
| --- | --- |
| `BinaryNodeTree` | Decoded/encodable node tree (flat node/attribute arrays over one byte buffer) |
| `binary_node_add(tree, parent, tag) -> i64` | Add a node; returns its index (`parent = -1` for the root) |
| `binary_node_add_attribute(tree, node, key, value) -> bool` | String attribute |
| `binary_node_add_jid_attribute(tree, node, key, jid) -> bool` | JID attribute |
| `binary_node_set_content(tree, node, content) -> bool` | Byte content (leaf nodes only) |
| `node_tag(tree, node)`, `node_content(tree, node)`, `node_attribute(tree, node, key)`, `node_jid_attribute(tree, node, key)` | Read helpers |
| `node_child(tree, parent, tag) -> i64`, `node_children(tree, parent) -> i64[>..]` | Child lookup |
| `node_describe(tree, node)`, `node_tree_string(tree)` | Human-readable rendering for logs |
| `codec_encode_nodes(tree) -> u8[>..], bool`, `codec_decode_nodes(data, at, tree) -> i64, bool` | Binary node encode/decode (dictionary v3) |
| `codec_encode_string(value)`, `codec_decode_string(data, at)` | Binary string encode/decode |
| `codec_encode_jid(jid)`, `codec_decode_jid(data, at)` | JID encode/decode |
| `CodecTokenDictionary`, `codec_dictionary_add/lookup/index`, `codec_*_with_dictionary` | Runtime dictionary variants, for experiments |

### Signal and crypto primitives (`protocol/signal_session.goose`, `signal_message.goose`, `crypto.goose`, `protobuf.goose`)

Lower-level building blocks, exposed for tests and advanced use:
`signal_process_bundle`, `signal_process_prekey_message`,
`signal_encrypt`, `signal_decrypt_message`, `signal_has_session`,
`signal_generate_prekeys`, `wa_pad_message` / `wa_unpad_message`,
`wa_text_message_bytes`, `wa_parse_text_message`, `KeyPair`,
`new_key_pair`, `key_pair_from_private`, `x25519`, `xeddsa_sign`,
`xeddsa_verify`, `sha256`, `sha512`, `hmac_sha256`, `hkdf_sha256`,
`aes_gcm_encrypt/decrypt`, `aes_cbc_encrypt/decrypt`, `aes_ctr_xor`,
`proto_field_bytes`, `proto_field_varint`, `proto_find_bytes`,
`proto_find_varint`.

## Project structure

```text
goose-wa/
├── goose_wa.goose          Package entry point; imports every module
├── client/                 Client facade skeleton and event types
│   ├── client.goose
│   └── events.goose
├── pairing/                Phone-number pairing code flow
│   ├── code.goose
│   └── types.goose
├── protocol/
│   ├── codec/              Binary string/node codec and token dictionaries
│   │   ├── jid.goose
│   │   ├── node.goose, node_decode.goose, node_encode.goose
│   │   ├── string.goose, string_decode.goose
│   │   └── token.goose, token_single.goose, token_double.goose
│   ├── transport.goose     WebSocket over TLS (OpenSSL), proxy support
│   ├── noise.goose         Noise handshake, registration/login payloads
│   ├── connection.goose    Ping, active IQ, stream errors
│   ├── request.goose       Pending-stanza queue, IQ request/response
│   ├── node_query.goose    Read helpers over decoded node trees
│   ├── crypto.goose        Curve25519/XEdDSA (libsodium), AES/HMAC/HKDF (OpenSSL)
│   ├── protobuf.goose      Minimal protobuf wire encoding
│   ├── compression.goose   zlib inflate for compressed nodes
│   ├── prekeys.goose       Prekey count/upload, bundle fetch
│   ├── usync.goose         LID resolution and device lists
│   ├── signal_session.goose  Signal sessions, X3DH, store contents
│   ├── signal_message.goose  Signal message encrypt/decrypt, padding, waE2E text
│   ├── retry_receipt.goose Answer retry receipts for sent group messages
│   ├── sender_key.goose    Group sender keys (distribution, skmsg, skipped keys)
│   ├── message_send.goose  Direct text message sending
│   ├── message_receive.goose Message receiving, receipts, acks, privacy tokens
│   ├── http_client.goose   Minimal HTTPS client for media hosts
│   ├── media.goose         Image media connection, upload/download, protobuf
│   ├── dm_media.goose      Direct image message sending
│   ├── group_media.goose   Group image message sending
│   ├── media_generic.goose Generic media encrypt/upload/download, WebP/audio headers
│   ├── sticker_audio.goose Sticker/audio upload, download, protobuf
│   ├── sticker_audio_send.goose Sticker/audio DM and group sending
│   ├── sticker_metadata.goose Sticker EXIF pack/author metadata
│   ├── quote_reaction.goose Quoted replies and reactions, DM and group
│   ├── interactive.goose   Interactive native-flow buttons and lists
│   └── group_message.goose Group info/list, group text message sending
├── store/
│   ├── device.goose        Device store kinds
│   ├── identity.goose      Device identity persistence
│   └── signal_store.goose  Signal store file format (v1 read, v2 write)
├── types/
│   ├── jid.goose           JIDs and server constants
│   └── message.goose       Message data types
├── examples/
│   ├── basic.goose         Minimal package usage
│   ├── pair.goose          Pairing code and reconnect login
│   ├── message.goose       Send one DM, wait for receipts/reply
│   ├── group.goose         List groups, send one group message, listen
│   ├── media.goose         Send image/sticker/audio media, listen and download incoming media
│   ├── quote_reaction.goose Send text, quoted reply, reaction, tagged sticker
│   └── interactive.goose   Send button/list card, listen for clicks
└── test/                   Executable tests (see below)
```

Modules are organized by concern: transport/codec/crypto under
`protocol/`, storage backends under `store/`, data types under `types/`.
New protocol features get their own file rather than growing an existing
one.

## Examples

| Program | Usage | What it does |
| --- | --- | --- |
| `examples/basic.goose` | `goose run examples/basic.goose` | Constructs a client and prints its state |
| `examples/pair.goose` | `goose run examples/pair.goose -- [phone] [identity-file]` | Pairing code (when unpaired) or reconnect login; prints incoming nodes |
| `examples/message.goose` | `goose run examples/message.goose -- [recipient] [identity-file] [wait-seconds] [--dry-run]` | Sends one DM (unless `--dry-run`), waits for receipts and a reply |
| `examples/group.goose` | `goose run examples/group.goose -- [identity-file] [wait-seconds] [--list] [--info <group-jid>] [--send <group-jid>] [--fresh]` | Lists joined groups and/or sends one group message, then listens and answers retry receipts |
| `examples/quote_reaction.goose` | `goose run examples/quote_reaction.goose -- [identity-file] [wait-seconds] [--dm <phone> <webp> \| --only-me <webp> \| --send <group-jid> <webp>]` | Sends a text, a quoted reply, a reaction, and an EXIF-tagged sticker, then listens |
| `examples/interactive.goose` | `goose run examples/interactive.goose -- [identity-file] [wait-seconds] [--dm <phone> \| --only-me \| --send <group-jid>]` | Sends a quick-reply button and single-select list card, then listens and prints clicks |
| `examples/media.goose` | `goose run examples/media.goose -- [identity-file] [wait-seconds] [--send <group-jid> <image> [caption] \| --only-me <image> [caption] \| --dm <phone> <image> [caption] \| --dm-sticker <phone> <webp> \| --dm-audio <phone> <audio> [seconds] \| --dm-voice <phone> <ogg> [seconds] \| --only-me-sticker <webp> \| --only-me-audio <audio> [seconds] \| --only-me-voice <ogg> [seconds] \| --send-sticker <group-jid> <webp> \| --send-audio <group-jid> <audio> [seconds] \| --send-voice <group-jid> <ogg> [seconds]]` | Sends image/sticker/audio media to a DM or group, then listens and downloads incoming media to `/tmp` |

All examples default to `goose-wa-device.bin` as the identity file and
keep the signal store next to it as `goose-wa-device.bin.signal.bin`.

## Tests

Tests are plain Goose programs with assertions; a passing test exits
silently with status 0.

```sh
goose run test/client_test.goose       # client skeleton, JID parsing
goose run test/codec_test.goose        # binary string/node codec
goose run test/token_test.goose        # token dictionaries
goose run test/crypto_test.goose       # crypto primitives
goose run test/identity_test.goose     # device identity persistence
goose run test/signal_test.goose       # two-party Signal sessions, store round trip
goose run test/sender_key_test.goose   # group sender keys, store v1/v2, phash, group parsing
goose run test/media_test.goose        # image dimensions, media encrypt/decrypt, protobuf, HTTP helpers
goose run test/sticker_audio_test.goose # WebP/audio headers, sticker/audio encrypt, protobuf
goose run test/quote_reaction_test.goose # sticker EXIF metadata, quoted reply and reaction protobuf
goose run test/interactive_test.goose    # button/list params, interactive protobuf, click parse, biz node
```

The sender-key implementation has additionally been cross-checked
against libsignal (the Go implementation WhatsApp clients use): a
distribution message and `skmsg` payloads produced by libsignal decrypt
in Goose WA (including out of order), and Goose WA output decrypts in
libsignal.

## Protocol notes

- **Codec.** Binary nodes use token dictionary version 3: all 235
  single-byte and 1024 double-byte tokens, raw and packed (nibble/hex)
  strings, JID-pair, AD-JID, FB-JID, and Interop-JID encodings, and
  zlib-compressed frames.
- **Transport.** WebSocket to `web.whatsapp.com` over TLS with
  certificate verification; when `https_proxy`/`HTTPS_PROXY` is set, the
  TCP connection goes through an HTTP CONNECT tunnel first. Frames carry
  the `WA` header with the dictionary version on the first frame.
- **Noise.** `Noise_XX_25519_AESGCM_SHA256` with verification of the
  server's certificate chain against WhatsApp's pinned key, then a
  registration or login payload (WAWebProtobufsWa6).
- **Signal (direct).** X3DH session setup from prekey bundles, double
  ratchet with up to 8 receiver chains and 64 skipped message keys per
  session, `pkmsg` wrapping until the session is acknowledged, WhatsApp
  1–15 byte plaintext padding, and the minimal waE2E text protobuf.
  Sessions are keyed by Signal address (LID preferred) plus device.
- **Sender keys (groups).** One record per (group, sender address,
  device), up to 5 states per record (newest first), 64 skipped message
  keys per state. Message keys derive as
  `HKDF-SHA256(HMAC-SHA256(chain, [1]), info="WhisperGroup", 48)` =
  IV ‖ AES-256-CBC key; the chain advances with
  `HMAC-SHA256(chain, [2])`. Each `SenderKeyMessage` is XEdDSA-signed
  with the state's signing key, and the signature is verified before the
  chain moves; state is committed only after a successful decrypt, so a
  bad message cannot corrupt the record. The distribution message is
  sent with every group message, matching WhatsApp Web behavior.
- **Addressing.** LID addressing is supported end to end: LID resolution
  over USync, `peer_recipient_pn` on LID direct messages,
  `addressing_mode="lid"` on LID groups, and alternate-identity mapping
  on receive. Hosted devices are excluded from group sends.
- **Receipts and acks.** Decrypted messages get a delivery receipt
  (`type="sender"` for own messages); undecryptable recognized messages
  get a retry receipt (key bundle included when a sender key is missing
  or on later retries, capped below 5 retries); other stanzas are acked
  so the server does not redeliver them forever. Stanzas that arrive
  while waiting for an IQ result are acked and queued for the main loop.
- **Media.** `media_conn` auth/hosts over the `w:m` IQ, HKDF media keys
  (`WhatsApp Image Keys` for image/sticker, `WhatsApp Audio Keys` for
  audio), AES-256-CBC plus a 10-byte truncated HMAC, upload to
  `/mms/<image|audio>/<base64url enc-hash>`, and download by direct path
  with encrypted-hash, HMAC, and plaintext-hash verification. Media
  stanzas are `type="media"`; the enc node carries `mediatype` of
  `image`, `sticker`, `audio`, or `ptt` (voice note). Sticker pack
  metadata is a WebP `EXIF` chunk with the WhatsApp sticker JSON
  (`sticker-pack-id/name/publisher`, `emojis`) under a TIFF header.
- **Quotes and reactions.** Quoted replies use `ExtendedTextMessage`
  with `ContextInfo` (stanza id, participant, quoted message, group
  remote JID); reactions use `ReactionMessage` keyed by chat/from-me/
  target id/participant, stanza `type="reaction"`, and
  `decrypt-fail="hide"` on the enc nodes.
- **Privacy tokens.** `trusted_contact` tokens are stored from
  notifications, attached to direct messages and USync queries, and
  issued back after a successful direct send.
- **Server latency.** IQ results (USync device lists, prekey bundles,
  group info) and group message acks can take well over the usual 75 s
  on a busy account, especially while the offline queue is still
  draining after login; the library therefore waits up to 150 s for
  those, and the examples drain the offline queue (until `ib/offline`)
  before listing or sending.

## Limitations

- Media covers images (JPEG/PNG/GIF), WebP stickers, and audio/voice
  notes (Ogg/MP3/WAV/MP4/FLAC), DM and group send, with incoming parse
  and download in DMs and groups. No video/document media, JPEG or PNG
  thumbnails, polls, edits/revokes, location, or contacts.
  Interactive messages cover native-flow quick reply and single
  select lists with a text body/footer (no header media). Quoted
  replies and reactions cover text quotes
  (quoted media is not reconstructed) and plain emoji reactions. Other
  incoming non-text messages decrypt but expose no payload yet.
- No QR pairing, group management, broadcast/status/newsletter sending,
  history or app-state sync, presence/chatstate beyond "available", or
  calls.
- Group messages the server marks `unavailable`/`sender_drop` carry no
  encrypted payload for this device and cannot be decrypted; requesting
  them from the phone (peer data operation) is not implemented.
- Sender keys are not rotated when group membership changes; a removed
  member keeps the chain state they already received, as with any
  sender-key system without rekeying. Distribution is re-sent with every
  message, so new members can read from the first message after they
  join.
- The client facade is a skeleton; embedding programs drive the
  connection loop themselves (see the examples). The API is blocking and
  single-connection.
- Identity trust is trust-on-first-use with no verification UI, matching
  typical WhatsApp Web client behavior.
- The identity and signal store files are unencrypted. Protect them like
  passwords.
- Very large groups have not been stress-tested; device lists, bundle
  fetches, and distribution encryption are one pass over all participant
  devices.

## Security notes

- `*.bin` identity/store files are full account credentials for the
  linked device. Never commit, share, or upload them.
- Pair only accounts you own or are authorized to operate, and respect
  WhatsApp's terms of service; unofficial clients can get numbers
  restricted or banned.
- Incoming data is treated as untrusted: lengths, counters, and
  signatures are checked before state changes, and session/sender-key
  state is committed only after MAC/signature verification and a
  successful decrypt.

## Development

- Keep files focused and reasonably small; split large functions instead
  of growing a file past roughly a thousand lines (the token dictionary
  tables are the exception).
- Add a test program under `test/` for new protocol logic, and keep the
  whole suite green:

  ```sh
  for t in test/*_test.goose; do goose run "$t" || echo "FAIL $t"; done
  ```

- Run `goose format` on changed files before committing.
- Never commit identity or signal store files (`*.bin` is gitignored).
