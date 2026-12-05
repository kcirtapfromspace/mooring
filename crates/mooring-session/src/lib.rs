//! Experimental authenticated duplex session for the Mooring LAN prototype.
//!
//! Every native connection starts with ephemeral ML-KEM-768. Noise mixes
//! that secret with X25519 and authenticates pinned host and device keys.
//! A new device also proves a one-time secret from a code or a SPAKE2 PIN.
//! See the session README for the protocol and authentication limits.
//!
//! Rust owns the session protocol: sockets, framing, deadlines, typed wire
//! formats and their validation, per-role direction and rate policy, the host's
//! held-input state, shared-clipboard validation, pairing codes, saved peer
//! metadata, and the host's approved devices. Swift owns Apple media/input/pasteboard APIs, Keychain storage,
//! caller buffers and the UI. Nothing listens automatically.

mod addresses;
mod audio;
mod clipboard;
mod clock;
mod control;
mod cursor;
mod devices;
pub mod ffi;
mod files;
mod flow;
mod input;
pub mod internet_ffi;
pub mod linux_ffi;
mod pairing;
mod peers;
mod pin;
mod policy;
mod post_quantum;
mod telemetry;
mod transport;
mod video;
pub mod vnc_ffi;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub(crate) enum Error {
    Invalid = -1,
    Io = -2,
    Timeout = -3,
    Auth = -4,
    Protocol = -5,
    Closed = -6,
    Buffer = -7,
    Busy = -8,
    Internal = -9,
    RateLimited = -10,
    Stalled = -11,
    Storage = -12,
    /// The other Mac answered, but nothing accepts connections there:
    /// Mooring isn't sharing, as while that Mac is locked or asleep.
    Unavailable = -13,
    PostQuantum = -14,
}
pub(crate) type Result<T> = std::result::Result<T, Error>;

#[cfg(test)]
mod tests;
