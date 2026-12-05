# Mooring session

Experimental C ABI for the direct LAN companion and viewer. Link the static
`libmooring_session.a` and import `include/mooring_session.h`. Session calls block
and belong on background queues. No service starts without an explicit listen call.

Rust owns the session protocol: sockets, framing, deadlines, typed wire formats and
their validation, per-role direction and rate policy, the host's held-input state,
pairing codes, saved peer metadata, and live telemetry and tuning. Swift converts Apple types to and from the
header's fixed-layout structs, stores secrets in Keychain, drives ScreenCaptureKit,
VideoToolbox and CGEvent, and owns the UI. Struct layouts are asserted at compile
time on both sides of the boundary.

## Pairing

Each viewing Mac has its own Noise static key; the sharing Mac approves keys,
with a PIN or a one-time code.

A PIN is six characters of Crockford base32 (no I, L, O or U; typing ignores case,
spaces and dashes, and reads O, I and L as 0, 1 and 1). A separate pairing
listener (`ml_pin_listen`, port 45901) holds it in memory while the sharing Mac
shows it. It never starts a session, so it works whether or not that Mac is
sharing or being viewed. A PIN pairs one Mac, within ten minutes and five
attempts, each counted as it starts. About 30 bits is far too little for a key,
so SPAKE2 over Ed25519 (RustCrypto's `spake2` 0.4, MIT OR Apache-2.0, unaudited)
turns it into one. Each side gets the same 32-byte key only if both used the same
PIN, so every guess needs a live attempt. The sharing Mac's public key is bound
into the exchange through its SPAKE2 identity, and small-order points are
refused. The key is then the secret of the usual pairing handshake (mode 4,
below), whose answer also carries the sharing Mac's name and addresses as JSON
(`name`, `address`, `addresses`). The viewer checks them strictly before it
confirms, then saves a device pairing as for a code. Macs nearby find a pairing
listener through Bonjour (`_mooring-pair._tcp`), which advertises its name, peer
ID and addresses. None of that is trusted: a false entry can only fail the PIN.

A one-time code supplies the sharing Mac's public key and a 32-byte random secret
that approves one key, once, within ten minutes. It is `MLP2.` followed by strict
padded base64 of a JSON object with exactly `version` (2), `address`, `name`,
`publicKey` and `secret`, and optionally `addresses`: the sharing Mac's other
addresses (`ml_local_addresses`: IPv4 on Ethernet and Wi-Fi, then tunnels), at most
seven, each valid by the host rule. The secret lives only in the listener's memory,
and a newer code replaces an unused one. After approval the viewer saves a device pairing: the
same fields at `version` 3 with no secret. Codes from before per-device keys are
`MLP1.` at `version` 1 with the sharing Mac's long-lived secret. Keychain credentials
hold that JSON for earlier pairings. The native Keychain boundary also accepts a
versioned envelope containing the Rust-encoded credential and a per-peer device
private key; fresh pairings use independent keys for each sharing Mac. Existing
pairings keep using their earlier device key until explicitly paired again.

The sharing Mac's approved devices (`native-devices.json`) hold each key's ID,
public key, name, and when it paired and last connected, at most 32, with the peer
list's file conventions. The same file says whether the long-lived secret is still
accepted: only on a sharing Mac whose identity existed before per-device keys, and
until a week after the first Mac moves over, or until stopped. Removed key IDs are
remembered while that legacy code is accepted, preventing a removed key from
migrating again with it. A fresh one-time code can authorize the key again. The
history holds at most 128 IDs; at capacity, legacy approval stops instead of
forgetting revoked keys, and already approved devices remain authorized. Reset
clears approvals and revocation history.

Protocol 5 capability `ML_CAPABILITY_PAIRING_REVOCATION` enables the all-zero
`ML_CONTROL_REVOKE_PAIRING` control in either direction. On the sharing side Rust
removes only the key authenticated by that session, persists that removal before
delivering the notice, and closes on a storage failure. The native shell stops
capture/input or viewer reconnection immediately. Notices are sent before bounded
channel close and only to a peer that announced support. Offline or older-peer
removal still erases the local credential and requires a new one-time code, but
cannot clean up an unreachable/older host's approval list.

`ml_local_network_info` supplies a separate bounded display inventory of assigned
IPv4/IPv6 addresses, scope labels and active state by interface; it includes
loopback, link-local, bridges, tunnels and inactive interfaces. It never expands
the seven alternate addresses in pairing codes or feeds scoped IPv6 addresses
into the connection rule.
Addresses use the project's single host rule (`mooring_platform::validate_host`) and
are normalized. Names are 1–160 UTF-8 bytes without control or format characters;
the sharing Mac's own computer name is normalized rather than rejected. A peer ID is
the lowercase hex SHA-256 of the public key. Secrets are never logged, and heap
copies made while encoding or decoding them are zeroized.

Saved peers (`native-peers.json` in `MOORING_HOME` or Application Support) hold only
ID, name, the address that last connected and up to seven others, at most 32, most
recent first. `ml_session_connect_paired` takes all of a peer's addresses: it
starts a TCP connection to each, 200 ms apart, and gives each that connects the
handshake in turn, at most 2 s while others are pending, reconnecting one that
waited over 500 ms. It reports the address that worked, which
`ml_peers_connected` moves to the front. The file uses the CLI store's
conventions: bounded size, strict validation, owner-only permissions, atomic
replacement and a cross-process lock; an unreadable file is never overwritten. The
earlier preference list is imported once.

## Transport

Every native connection, including PIN pairing, requires a fresh ML-KEM-768
exchange. This applies to LAN, VPN and Internet Links, and to every retry.
Update both Macs to a build with this exchange. Existing Keychain credentials
and device approvals continue to work. An older build closes before pairing
or desktop data can be sent.

The viewer sends one length-prefixed record containing the ASCII label
`Mooring native ML-KEM-768 v1`, a NUL byte, and a fresh 1184-byte encapsulation
key. The host returns the 1088-byte ciphertext in one record. Both sides use the
32-byte ML-KEM secret at Noise PSK position 0. The Noise prologue is
`SHA256(SHA256(offer || ciphertext) || mode_byte || pin_transcript)`.
The offer includes the label and NUL. Neither record length prefix is hashed.
The PIN transcript is empty except in mode 4, where it is the SHA-256 of the
host's full SPAKE2 offer and the viewer's reply, in that order.

| Mode | Peer authentication | Noise pattern |
| --- | --- | --- |
| 0 | Previously issued long-lived secret, while the host accepts it | NKpsk0+psk1 |
| 1 | One-time code approves a device key | IKpsk0+psk1 |
| 2 | Pinned host key and approved viewer key | IKpsk0 |
| 3 | Long-lived secret authorizes migration to a device key | IKpsk0+psk1 |
| 4 | SPAKE2 with the displayed PIN approves a device key | IKpsk0+psk1 |

All patterns use `25519_ChaChaPoly_BLAKE2s`. Modes 1–4 send the existing
16-byte mode record after ML-KEM. Mode 0 starts Noise immediately after ML-KEM.
PSK position 1 carries the separate code, migration secret or SPAKE2 key.
Application versions are negotiated inside Noise. Each peer confirms the
resulting hybrid transport keys with an encrypted ready record at directional
nonce zero. The host commits a pairing after the viewer's confirmation and
before its own. Application records begin at nonce one.

ML-KEM protects session key establishment against capture now and decryption
later. Device identities use X25519, PIN authentication uses SPAKE2, and
release signatures use Sparkle EdDSA and Apple code signing. Mooring's native
handshake is an application-specific composition with no independent security
audit or FIPS 140 validation. [NIST FIPS 203](https://csrc.nist.gov/pubs/fips/203/final) · [Noise Protocol Framework](https://noiseprotocol.org/noise.html)

Each TCP record has a two-byte big-endian ciphertext length, bounded to 65535.
Receivers authenticate before interpreting any application metadata. Application
plaintext contains version byte 1, type byte, two reserved zero bytes, big-endian
u64 message sequence, u32 total payload length and u32 chunk offset, followed by at
most 65499 payload bytes. Every chunk authenticates the same type, sequence and
total, and must have the expected next offset. Video messages are bounded to 12 MiB,
input to 256 bytes, control to 1 KiB and telemetry to 512 bytes. TCP_NODELAY is enabled.

## Messages and policy

An accepted session is the sharing host; a connected session is the viewer.

- **Video** (host → viewer): one H.264 access unit, `MLV1` header with dimensions,
  sequence and capture timestamp, then SPS, PPS and an AVCC bitstream. Dimensions
  are even, 16–4096, at most 3840×2160 pixels. Only slice, IDR, SEI, AUD and filler
  NAL units are allowed: in-band parameter sets are rejected. The keyframe flag must
  match the presence of an IDR slice.
- **Input** (viewer → host): 44 bytes. Key events carry key codes 0–127 and only
  non-modifier key-downs may repeat; pointer events carry normalized coordinates,
  buttons 0–2 and click counts 1–3; scrolls are bounded to ±1200. Release-all
  carries nothing.
- **Control**: 52 bytes. Hosts send geometry (with input permission), input state
  and pong; viewers send ping and keyframe requests.
- **Telemetry**: stats (up to 32 distinct metric IDs with finite values from 0 to
  1e9) from either side about once a second, and tuning from the viewer only:
  bitrate 1–80 Mbps, maximum capture width 640–3840 (even), frame rate 1–60,
  frames in flight 1–2 and keyframe interval 1–10 s or `ML_KEYFRAMES_ON_DEMAND` (255,
  the default: only when needed), where zero means unchanged.

Fields a kind does not use must be zero. Invalid or misdirected sends return
`INVALID` before any byte is written and leave the session open. On receive, a
viewer needs geometry before video; hosts accept at most 1000 messages and viewers
32 control and telemetry messages per second (`RATE_LIMITED`); hosts skip pings under 250 ms and
keyframe requests under 500 ms apart (viewers retry at 750 ms); ten seconds without
a complete message ends the session (`STALLED`). Any peer violation closes the
session and clears the rejected plaintext.

The host's input state releases only keys and buttons the connection pressed,
bounds autorepeat to 120 Hz, and releases ordinary keys before modifiers and then
buttons at the latest position. `accept` stages a transition; the caller commits
after posting the returned events.

## Local telemetry

Each app serves an owner-only (0600) Unix socket, `telemetry/telemetry.sock`, in an
owner-only (0700) folder of the Mooring data directory. Clients read one JSON snapshot per line (this Mac's measurements,
the peer's latest, and the sharing settings) and write `{"tune": {...}}` lines,
which are validated, acknowledged and merged into one pending update the app takes
each second. At most four clients are served; a slow client or a command line over
1 KiB disconnects that client. A second running copy leaves the socket to the
first, and a non-socket file at that path is never replaced. No network port is
opened. See `docs/TELEMETRY.md` and the CLI's `telemetry` and `tune` commands.

## Protocol versions and capabilities

Builds speak protocol versions 4–5, and each connection negotiates the highest
version both sides support. The initiator offers `maclink-session/5`. The
responder answers with the lower of that and its own highest version. The legacy-credential entry point can retry an application-version offer within the same deadline. Each attempt starts a new ML-KEM exchange.

Version 5 sessions start with each side's `Hello` control message: capability
bits in the `ping_id` field, sent automatically by Rust, received at most once.
Unknown bits are kept, so later builds can add capabilities without breaking
earlier ones. `ml_capabilities_set` fixes this process's bits for sessions
started afterwards.

`ML_CAPABILITY_HEVC_444` means "this side decodes HEVC 4:4:4 in hardware".
Rust refuses to send HEVC video unless the peer announced it, and treats HEVC
arriving without the local capability as a protocol violation. H.264 packets
keep the `MLV1` format. HEVC uses `MLV2`, which adds a VPS. Both are checked for
parameter sets, NAL types and a keyframe flag that matches the picture type.
`ml_video_hevc_chroma_format` reads `chroma_format_idc` from an SPS, so
Mooring can confirm the encoder really produced 4:4:4.

`ML_CAPABILITY_VIRTUAL_DISPLAY` means "this host can share a virtual display
of the viewer's size". Viewers send `ML_CONTROL_DISPLAY_REQUEST` with the size
in points (`geometry.width`/`height`) and pixels (`pixel_width`/`pixel_height`).
Scale must be exactly 1 or 2, pixels must fit the video limits, and an all-zero
request releases it. Rust refuses to send a request to a host that didn't
announce the capability, and a host that didn't announce it treats one as a
protocol violation.

`ML_CAPABILITY_MENU_BAR_GAP` means "this viewer lays the host's menu bar out
beside its camera housing" or "this host keeps a requested part of its menu bar
clear". Viewers send `ML_CONTROL_MENU_BAR_GAP` with the gap's left edge and
width in whole points (`geometry.x`/`width`, ending by 7680); all zero removes
it. Hosts answer with `ML_CONTROL_MENU_BAR`, the shared display's menu bar
height in whole points (`geometry.height`, 0 to 100, 0 when it shows none).
Rust refuses either message to a peer that didn't announce the capability, and
treats one arriving without the local capability, or in the wrong direction,
as a protocol violation.

`ML_CAPABILITY_CURSOR` means "this viewer draws the host's pointer shape".
Hosts send `ML_SESSION_CURSOR` messages to such viewers, at most 20 per second:
size and hotspot in points (at most 256), then a PNG (64 KiB at most).

`ML_CAPABILITY_WAITS` means "this host waits for a viewer whose session
dropped". Previews 22 to 28 announce it: after an end without
`ML_CONTROL_LEAVING`, they keep their display on and keep taking connections for
up to 12 hours. A viewer that ends a session on purpose sends such a host
`ML_CONTROL_LEAVING`, all fields zero, just before closing. Rust refuses to send
it to other hosts, and hosts without the capability treat one as a protocol
violation. Later hosts don't announce it. With automatic sharing they keep
listening while their display sleeps or their screen is covered, and wake it for
an approved viewer, waiting up to `ML_HOST_WAKE_WAIT_MS` for it to share.

## Shared clipboard

Either side may send a clipboard message: one to three representations of one
copied item (UTF-8 text, RTF, PNG) in ascending kind order, each non-empty and
carrying its format's signature, at most 4 MiB in total. Rust validates it before
sending and after receiving, and at most four arrive per second. Received
representations land in the caller's large-message buffer, so hosts now pass a
buffer of at least `ML_CLIPBOARD_MAX_MESSAGE` bytes.

## Viewer shortcuts and reconnects

`ml_input_keeps_local` names the chords that stay on the viewing Mac while it
captures system shortcuts such as ⌘-Tab for the remote Mac: Force Quit, Lock
Screen, full screen, the diagnostic footer (⌃⌘D), and Stats for Nerds (⌃⌘I).
`ml_reconnect_delay_ms` is the viewer's bounded
automatic-reconnect backoff: five attempts, 0.5 s to 8 s apart, with a fresh
budget after a session stays connected for 20 s.

## Lifecycle

Deadlines are absolute across each operation, 1–30000 ms, with two graces: a
connection accepted near the end of an accept window gets up to 1 s to
authenticate, and a message whose first byte has arrived gets 10 s to finish even
past the receive deadline, which bounds only the wait for a new message. An idle
receive timeout is retryable. A message still incomplete after its grace
(`STALLED`), malformed input, an authentication failure or a failed send closes
the session. Each direction has independent counters and a
separate operation lock; a video writer cannot hold the input reader's lock. Close
removes the numeric handle and shuts down sockets; in-flight calls keep Arc
ownership rather than dereferencing freed handles. IDs are not reused. The registry
holds at most 128 handles, and at most four bounded-wait DNS workers can be
outstanding.

## Dependencies and verification

AWS-LC supplies ML-KEM through `aws-lc-rs`. Snow supplies Noise and its
X25519, ChaChaPoly and BLAKE2s providers. The workspace lockfile pins the
versions and checksums. Dependency licenses and notices ship in the app.

Run `cargo test -p mooring-session` for loopback authentication, duplex transfer,
tamper/replay, framing, direction and rate policy, idle limits, typed wire formats,
input state, pairing, the peer store, telemetry and its local socket, and the C ABI. `scripts/test-native.sh` covers
the Swift side of the boundary and a hardware-codec loopback stream. These tests do
not establish real-network performance or streaming quality.
