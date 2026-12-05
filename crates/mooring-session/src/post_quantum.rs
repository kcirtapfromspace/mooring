//! Ephemeral ML-KEM-768 for every native handshake. The KEM supplies Noise
//! psk0. Noise authenticates the public transcript and the peer identities,
//! mixes its X25519 exchanges, and confirms the resulting transport keys.
use crate::transport::{Mode, read_record, write_record};
use crate::{Error, Result};
use aws_lc_rs::kem::{Ciphertext, DecapsulationKey, EncapsulationKey, ML_KEM_768, SharedSecret};
use sha2::{Digest, Sha256};
use snow::{Builder, HandshakeState};
use std::{net::TcpStream, time::Instant};

const SUITE: &[u8] = b"Mooring native ML-KEM-768 v1\0";
const PUBLIC_BYTES: usize = 1184;
const CIPHERTEXT_BYTES: usize = 1088;

pub(crate) enum Identity<'a> {
    Host(&'a [u8; 32]),
    Viewer {
        pinned: &'a [u8; 32],
        device: Option<&'a [u8; 32]>,
    },
}

pub(crate) struct Exchange {
    // AWS-LC's SharedSecret wipes its bytes on drop.
    secret: SharedSecret,
    transcript: [u8; 32],
}

impl Exchange {
    fn new(secret: SharedSecret, offer: &[u8], ciphertext: &[u8]) -> Self {
        Self {
            secret,
            transcript: Sha256::new()
                .chain_update(offer)
                .chain_update(ciphertext)
                .finalize()
                .into(),
        }
    }

    pub(crate) fn initiate(stream: &TcpStream, end: Instant) -> Result<Self> {
        let private = DecapsulationKey::generate(&ML_KEM_768).map_err(|_| Error::Internal)?;
        let public = private
            .encapsulation_key()
            .and_then(|key| key.key_bytes())
            .map_err(|_| Error::Internal)?;
        let offer = [SUITE, public.as_ref()].concat();
        // Earlier builds close on this first record. Report an incomplete
        // exchange separately from a rejected PIN or revoked device key.
        let compatibility = |error| match error {
            Error::Closed | Error::Protocol => Error::PostQuantum,
            other => other,
        };
        write_record(stream, &offer, end).map_err(compatibility)?;
        let mut reply = [0; CIPHERTEXT_BYTES];
        if read_record(stream, &mut reply, end, &mut 0).map_err(compatibility)? != reply.len() {
            return Err(Error::PostQuantum);
        }
        let secret = private
            .decapsulate(Ciphertext::from(reply.as_slice()))
            .map_err(|_| Error::Auth)?;
        Ok(Self::new(secret, &offer, &reply))
    }

    pub(crate) fn respond(stream: &TcpStream, end: Instant) -> Result<Self> {
        let mut offer = [0; SUITE.len() + PUBLIC_BYTES];
        let len = read_record(stream, &mut offer, end, &mut 0)?;
        if len != offer.len() || !offer.starts_with(SUITE) {
            return Err(Error::PostQuantum);
        }
        let key = EncapsulationKey::new(&ML_KEM_768, &offer[SUITE.len()..])
            .map_err(|_| Error::Protocol)?;
        let (reply, secret) = key.encapsulate().map_err(|_| Error::Internal)?;
        write_record(stream, reply.as_ref(), end)?;
        Ok(Self::new(secret, &offer, reply.as_ref()))
    }

    pub(crate) fn handshake(
        &self,
        mode: Mode,
        identity: Identity<'_>,
        approval: Option<&[u8; 32]>,
        pin_transcript: &[u8],
    ) -> Result<HandshakeState> {
        let pattern = match mode {
            Mode::Device => "Noise_IKpsk0_25519_ChaChaPoly_BLAKE2s",
            Mode::Legacy => "Noise_NKpsk0+psk1_25519_ChaChaPoly_BLAKE2s",
            Mode::Pair | Mode::Migrate | Mode::Pin => "Noise_IKpsk0+psk1_25519_ChaChaPoly_BLAKE2s",
        };
        let prologue = Sha256::new()
            .chain_update(self.transcript)
            .chain_update([mode as u8])
            .chain_update(pin_transcript)
            .finalize();
        let mut builder = Builder::new(pattern.parse().map_err(|_| Error::Internal)?)
            .prologue(&prologue)
            .map_err(|_| Error::Internal)?
            .psk(
                0,
                self.secret
                    .as_ref()
                    .try_into()
                    .map_err(|_| Error::Internal)?,
            )
            .map_err(|_| Error::Internal)?;
        if mode != Mode::Device {
            builder = builder
                .psk(1, approval.ok_or(Error::Internal)?)
                .map_err(|_| Error::Internal)?;
        }
        match identity {
            Identity::Host(private) => builder
                .local_private_key(private)
                .and_then(Builder::build_responder),
            Identity::Viewer { pinned, device } => {
                if let Some(private) = device {
                    builder = builder
                        .local_private_key(private)
                        .map_err(|_| Error::Auth)?;
                }
                builder
                    .remote_public_key(pinned)
                    .and_then(Builder::build_initiator)
            }
        }
        .map_err(|_| Error::Auth)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_device_handshake_requires_both_the_kem_secret_and_the_transcript() {
        let host = crate::transport::generate_keypair().unwrap();
        let device = crate::transport::generate_keypair().unwrap();
        let private = DecapsulationKey::generate(&ML_KEM_768).unwrap();
        let public = private.encapsulation_key().unwrap();
        let (ciphertext, sender) = public.encapsulate().unwrap();
        let offer = public.key_bytes().unwrap();
        let viewer_exchange = Exchange::new(sender, offer.as_ref(), ciphertext.as_ref());
        let mut viewer = viewer_exchange
            .handshake(
                Mode::Device,
                Identity::Viewer {
                    pinned: host.public.as_slice().try_into().unwrap(),
                    device: Some(device.private.as_slice().try_into().unwrap()),
                },
                None,
                &[],
            )
            .unwrap();
        let mut first = [0; 256];
        let len = viewer.write_message(b"offer", &mut first).unwrap();
        let authenticate = |exchange: Exchange| {
            let mut responder = exchange
                .handshake(
                    Mode::Device,
                    Identity::Host(host.private.as_slice().try_into().unwrap()),
                    None,
                    &[],
                )
                .unwrap();
            responder.read_message(&first[..len], &mut [0; 256]).is_ok()
        };
        let secret = || {
            private
                .decapsulate(Ciphertext::from(ciphertext.as_ref()))
                .unwrap()
        };
        assert!(authenticate(Exchange::new(
            secret(),
            offer.as_ref(),
            ciphertext.as_ref()
        )));
        assert!(!authenticate(Exchange::new(
            secret(),
            b"different offer",
            ciphertext.as_ref()
        )));
        let (_, different_secret) = public.encapsulate().unwrap();
        assert!(!authenticate(Exchange::new(
            different_secret,
            offer.as_ref(),
            ciphertext.as_ref()
        )));
    }
}
