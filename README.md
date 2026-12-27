<p><img src="site/assets/icon.svg" width="64" height="64" alt="Mooring icon"></p>

# Mooring

**Your other desktop. On your Mac.**

Control another Mac or Linux desktop from your Mac. Free and open source. Apple silicon, macOS 14+, no Mooring account.

**[Download](https://github.com/kcirtapfromspace/mooring/releases/latest)** · **[Watch the demo](https://kcirtapfromspace.github.io/mooring/#demo)** · **[Get started](docs/GETTING-STARTED.md)**

[![Mooring Mac session](site/assets/demo-poster.jpg)](https://kcirtapfromspace.github.io/mooring/#demo)

## Features

| Feature | Availability |
| --- | --- |
| Paired Mac control, clipboard, sound, and gestures | Signed preview 47 |
| Matched display and camera-notch support | Signed preview 47 |
| Omarchy/Hyprland through SSH and wayvnc | Signed preview 47; experimental |
| Ubuntu/X11 and Jetson through x11vnc | Signed preview 47 |
| Rust/Iroh Internet Links: direct QUIC or HTTPS relay | Signed preview 47; experimental |
| Owned SSH session for concurrent Linux channels | Signed preview 47; advanced workflow |
| Required hybrid post-quantum key exchange | [Signed preview 47](docs/release-notes-v0.3.0-preview.47.md) |

The signed download is preview 47. It cannot connect to preview 45 or older, so update both Macs.

## Post-quantum connections

Preview 47 and later require a hybrid ML-KEM-768 and X25519 key exchange for
desktop connections. Install the updated build on both Macs, including Macs
already paired. Saved pairings work after the upgrade. Pairing, reconnects,
and Internet Links enforce the same requirement.

For Linux desktops, the Mac's `/usr/bin/ssh` and the Linux SSH server must
support `mlkem768x25519-sha256` (OpenSSH 9.9 or later). Internet Links
also requires an updated helper on Linux and, when used, a TLS 1.3 relay
supporting `X25519MLKEM768`. A peer without the required exchange cannot
open a session. This change protects session keys. Device authentication and
software-update signing still use classical cryptography.
[Native protocol](crates/mooring-session/README.md#transport) · [NIST FIPS 203](https://csrc.nist.gov/pubs/fips/203/final) · [OpenSSH compatibility](https://www.openssh.org/pq.html)

<details>
<summary>Internet Links</summary>

Approve an Internet ID and exchange an expiring locator. Noise or SSH still authenticates the connection.
Mooring does not operate a hosted relay.

Forced-relay SSH passed on Omarchy and Jetson. A Jetson desktop was demonstrated.
Direct-only testing timed out; real Mac Internet desktop acceptance remains open.

[Setup and commands](docs/INTERNET-CONNECTIVITY.md) · [Validation](docs/INTERNET-VALIDATION.md)

</details>

<details>
<summary>Architecture and limits</summary>

Swift supplies AppKit and Apple media adapters. Rust owns domain rules, protocols, storage, and process lifetimes.
Noise, Iroh/QUIC, OpenSSH, Keychain, and Sparkle retain separate responsibilities.

One viewed Mac and one viewer per host. Linux sound, clipboard, and gestures are not included.
Automatic stream quality selection remains simulated.

[Architecture](docs/ARCHITECTURE.md) · [Telemetry](docs/TELEMETRY.md) · [Dependency notices](docs/THIRD-PARTY-NOTICES.txt)

</details>

## Build

Run on the local Apple silicon Mac with the [pinned toolchains](build/native-targets.json).

```sh
./scripts/ci-local.sh
./scripts/build-app.sh
open dist/Mooring.app
```

Source builds include the experimental Internet menu and helper. Set `MOORING_EXPERIMENTAL_INTERNET=0` to omit them.

```sh
./scripts/build-internet-helper-linux.sh
```

The Linux helper targets arm64 and glibc 2.27+. All builds run locally. GitHub Actions remains disabled.
Development builds use ad hoc signing.

[Release delivery](docs/NOTARIZATION.md) · [Documentation style](docs/DOCUMENTATION.md) · [Recording brief](docs/DEMO-RECORDING.md)
