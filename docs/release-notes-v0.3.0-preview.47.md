# Mooring 0.3.0 preview 47

Build 52 requires hybrid post-quantum key exchange by default. **Upgrade both Macs before connecting.** Older Mooring builds cannot connect to build 52. Saved device pairings work again once both Macs are updated.

## Connection requirements

- Native Mac pairing, desktop sessions, and reconnects combine ephemeral ML-KEM-768 with the existing X25519 Noise handshake. Both peers must confirm the resulting session keys before a desktop session opens.
- Linux desktop connections require the Mac's system SSH client and the Linux SSH server to support `mlkem768x25519-sha256`. OpenSSH added support in 9.9. An existing SSH control connection with different settings cannot bypass the requirement.
- Experimental Internet Links requires the TLS 1.3 group `X25519MLKEM768` for direct QUIC connections and HTTPS relays. Update the arm64 Linux helper if you use it. A relay must also support the group. [Internet Links setup](INTERNET-CONNECTIVITY.md)

ML-KEM-768 implements the NIST FIPS 203 key-encapsulation standard. This change protects session keys. Device authentication and software-update signatures still use classical cryptography. The native handshake has not undergone independent review or FIPS 140 validation. [Native protocol](../crates/mooring-session/README.md#transport) · [NIST FIPS 203](https://csrc.nist.gov/pubs/fips/203/final)

## Also included since preview 45

This build includes the experimental direct and relay Internet Links, concurrent SSH video and control channels on Linux, and X11 desktop support first described in preview 46. [Preview 46 changes](release-notes-v0.3.0-preview.46.md)

## Validation

The local release checks passed on Apple silicon, including 373 Rust tests, native application tests, packaging, and SSH compatibility checks.

A Mac Studio with an M1 Ultra hosted generated 1080p video for an M5 Max viewer. The Macs paired with a PIN, opened a LAN session, reconnected with the saved device credential, and opened a direct QUIC session over the same network. Across the three sessions the viewer hardware-decoded all 72 H.264 frames and completed 72 control round trips. Full desktop capture and an off-network relay were outside this hardware test.
