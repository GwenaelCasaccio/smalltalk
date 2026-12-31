//! The pure-Rust crypto provider of the TLS engine (epic #587, option A3): our own small
//! `rustls` `CryptoProvider` over selected RustCrypto crates, used on targets where `ring` does
//! not build (bare metal, the browser) and selectable on hosts (`ST_TLS_PROVIDER=rust`), so that
//! the host CI exercises it. The glue is deliberately minimal:
//! - TLS 1.3 only, suites `TLS13_AES_128_GCM_SHA256`, `TLS13_AES_256_GCM_SHA384`,
//!   `TLS13_CHACHA20_POLY1305_SHA256` (ChaCha20 first where AES has no hardware support);
//! - key exchange X25519 and secp256r1 (P-256);
//! - signing (our own keys): ECDSA P-256 SHA-256 (deterministic, RFC 6979) and Ed25519;
//! - verification: ECDSA P-256 and P-384 (SHA-256, SHA-384), Ed25519 (strict), RSA PKCS#1 v1.5
//!   and PSS with SHA-256/384/512 (verification only: no RSA private key operation, so the
//!   Marvin timing attack, RUSTSEC-2023-0071, does not apply).
//!
//! Randomness comes from `super::fill_random` (the session's generator, seeded from the `Fs`):
//! the engine makes no other call to the operating system.

use crate::sys::prelude::*;

use alloc::sync::Arc;

use rustls::crypto::cipher::{
    self, AeadKey, BorrowedPayload, InboundOpaqueMessage, InboundPlainMessage, Iv, MessageDecrypter, MessageEncrypter,
    OutboundOpaqueMessage, OutboundPlainMessage, PrefixedPayload, Tls13AeadAlgorithm, UnsupportedOperationError,
};
use rustls::crypto::{
    self, ActiveKeyExchange, CipherSuiteCommon, CryptoProvider, GetRandomFailed, KeyProvider, SecureRandom, SharedSecret, SupportedKxGroup,
    WebPkiSupportedAlgorithms,
};
use rustls::pki_types::{AlgorithmIdentifier, InvalidSignature, PrivateKeyDer, SignatureVerificationAlgorithm, alg_id};
use rustls::sign::{Signer, SigningKey};
use rustls::{
    CipherSuite, ConnectionTrafficSecrets, ContentType, NamedGroup, ProtocolVersion, SignatureAlgorithm, SignatureScheme,
    SupportedCipherSuite, Tls13CipherSuite,
};

/// The provider.
pub fn provider() -> CryptoProvider {
    CryptoProvider {
        cipher_suites: SUITES.to_vec(),
        kx_groups: vec![&X25519 as &dyn SupportedKxGroup, &P256Kx],
        signature_verification_algorithms: ALGORITHMS,
        secure_random: &Random,
        key_provider: &Keys,
    }
}

// --- randomness and keys
#[derive(Debug)]
struct Random;

impl SecureRandom for Random {
    fn fill(&self, out: &mut [u8]) -> Result<(), GetRandomFailed> {
        super::fill_random(out);
        Ok(())
    }
}

#[derive(Debug)]
struct Keys;

impl KeyProvider for Keys {
    fn load_private_key(&self, der: PrivateKeyDer<'static>) -> Result<Arc<dyn SigningKey>, rustls::Error> {
        signing_key(&der)
    }
}

/// A signing key from its DER encoding: ECDSA P-256 (PKCS#8 or SEC 1) or Ed25519 (PKCS#8).
pub fn signing_key(der: &PrivateKeyDer<'_>) -> Result<Arc<dyn SigningKey>, rustls::Error> {
    use p256::pkcs8::DecodePrivateKey;
    let p256 = match der {
        PrivateKeyDer::Pkcs8(k) => p256::ecdsa::SigningKey::from_pkcs8_der(k.secret_pkcs8_der()).ok(),
        PrivateKeyDer::Sec1(k) => p256::SecretKey::from_sec1_der(k.secret_sec1_der()).ok().map(Into::into),
        _ => None,
    };
    if let Some(key) = p256 {
        return Ok(Arc::new(EcdsaP256Key(Arc::new(key))));
    }
    if let PrivateKeyDer::Pkcs8(k) = der
        && let Ok(key) = ed25519_dalek::SigningKey::from_pkcs8_der(k.secret_pkcs8_der())
    {
        return Ok(Arc::new(Ed25519Key(Arc::new(key))));
    }
    Err(rustls::Error::General(
        "unsupported private key (ECDSA P-256 or Ed25519 expected)".into(),
    ))
}

#[derive(Debug)]
struct EcdsaP256Key(Arc<p256::ecdsa::SigningKey>);

impl SigningKey for EcdsaP256Key {
    fn choose_scheme(&self, offered: &[SignatureScheme]) -> Option<Box<dyn Signer>> {
        offered
            .contains(&SignatureScheme::ECDSA_NISTP256_SHA256)
            .then(|| Box::new(EcdsaP256Signer(self.0.clone())) as Box<dyn Signer>)
    }
    fn algorithm(&self) -> SignatureAlgorithm {
        SignatureAlgorithm::ECDSA
    }
    // lets rustls check that a key matches its certificate (`CertifiedKey::keys_match`)
    fn public_key(&self) -> Option<rustls::pki_types::SubjectPublicKeyInfoDer<'_>> {
        let point = self.0.verifying_key().to_sec1_point(false);
        Some(rustls::sign::public_key_to_spki(
            &rustls::pki_types::alg_id::ECDSA_P256,
            point.as_bytes(),
        ))
    }
}

#[derive(Debug)]
struct EcdsaP256Signer(Arc<p256::ecdsa::SigningKey>);

impl Signer for EcdsaP256Signer {
    fn sign(&self, message: &[u8]) -> Result<Vec<u8>, rustls::Error> {
        // deterministic nonce (RFC 6979): no randomness, the same signature for the same message
        let sig: p256::ecdsa::DerSignature =
            signature::Signer::try_sign(&*self.0, message).map_err(|_| rustls::Error::General("signing failed".into()))?;
        Ok(sig.as_bytes().to_vec())
    }
    fn scheme(&self) -> SignatureScheme {
        SignatureScheme::ECDSA_NISTP256_SHA256
    }
}

#[derive(Debug)]
struct Ed25519Key(Arc<ed25519_dalek::SigningKey>);

impl SigningKey for Ed25519Key {
    fn choose_scheme(&self, offered: &[SignatureScheme]) -> Option<Box<dyn Signer>> {
        offered
            .contains(&SignatureScheme::ED25519)
            .then(|| Box::new(Ed25519Signer(self.0.clone())) as Box<dyn Signer>)
    }
    fn algorithm(&self) -> SignatureAlgorithm {
        SignatureAlgorithm::ED25519
    }
    fn public_key(&self) -> Option<rustls::pki_types::SubjectPublicKeyInfoDer<'_>> {
        Some(rustls::sign::public_key_to_spki(
            &rustls::pki_types::alg_id::ED25519,
            self.0.verifying_key().as_bytes(),
        ))
    }
}

#[derive(Debug)]
struct Ed25519Signer(Arc<ed25519_dalek::SigningKey>);

impl Signer for Ed25519Signer {
    fn sign(&self, message: &[u8]) -> Result<Vec<u8>, rustls::Error> {
        Ok(ed25519_dalek::Signer::sign(&*self.0, message).to_bytes().to_vec())
    }
    fn scheme(&self) -> SignatureScheme {
        SignatureScheme::ED25519
    }
}

// --- key exchange
#[derive(Debug)]
struct X25519;

impl SupportedKxGroup for X25519 {
    fn name(&self) -> NamedGroup {
        NamedGroup::X25519
    }
    fn start(&self) -> Result<Box<dyn ActiveKeyExchange>, rustls::Error> {
        let mut secret = [0u8; 32];
        super::fill_random(&mut secret);
        let public = x25519_dalek::x25519(secret, x25519_dalek::X25519_BASEPOINT_BYTES);
        Ok(Box::new(X25519Exchange { secret, public }))
    }
}

struct X25519Exchange {
    secret: [u8; 32],
    public: [u8; 32],
}

impl Drop for X25519Exchange {
    fn drop(&mut self) {
        zeroize::Zeroize::zeroize(&mut self.secret);
    }
}

impl ActiveKeyExchange for X25519Exchange {
    fn complete(self: Box<Self>, peer: &[u8]) -> Result<SharedSecret, rustls::Error> {
        let peer: [u8; 32] = peer.try_into().map_err(|_| rustls::PeerMisbehaved::InvalidKeyShare)?;
        let shared = x25519_dalek::x25519(self.secret, peer);
        // a low-order peer point gives zero (RFC 8446 section 7.4.2: must be refused)
        if shared.iter().fold(0u8, |a, &b| a | b) == 0 {
            return Err(rustls::PeerMisbehaved::InvalidKeyShare.into());
        }
        Ok(SharedSecret::from(&shared[..]))
    }
    fn pub_key(&self) -> &[u8] {
        &self.public
    }
    fn group(&self) -> NamedGroup {
        NamedGroup::X25519
    }
}

#[derive(Debug)]
struct P256Kx;

impl SupportedKxGroup for P256Kx {
    fn name(&self) -> NamedGroup {
        NamedGroup::secp256r1
    }
    fn start(&self) -> Result<Box<dyn ActiveKeyExchange>, rustls::Error> {
        // a uniformly random scalar: retry the (about 2^-32 likely) out-of-range draws
        let secret = loop {
            let mut b = [0u8; 32];
            super::fill_random(&mut b);
            if let Ok(s) = p256::SecretKey::from_bytes(&b.into()) {
                zeroize::Zeroize::zeroize(&mut b);
                break s;
            }
        };
        let public = p256::elliptic_curve::sec1::ToSec1Point::to_sec1_point(&secret.public_key(), false)
            .as_bytes()
            .to_vec();
        Ok(Box::new(P256Exchange { secret, public }))
    }
}

struct P256Exchange {
    secret: p256::SecretKey,
    public: Vec<u8>,
}

impl ActiveKeyExchange for P256Exchange {
    fn complete(self: Box<Self>, peer: &[u8]) -> Result<SharedSecret, rustls::Error> {
        // uncompressed points only (RFC 8446 section 4.2.8.2)
        if peer.first() != Some(&4) {
            return Err(rustls::PeerMisbehaved::InvalidKeyShare.into());
        }
        let peer = p256::PublicKey::from_sec1_bytes(peer).map_err(|_| rustls::PeerMisbehaved::InvalidKeyShare)?;
        let shared = p256::ecdh::diffie_hellman(self.secret.to_nonzero_scalar(), peer.as_affine());
        Ok(SharedSecret::from(&shared.raw_secret_bytes()[..]))
    }
    fn pub_key(&self) -> &[u8] {
        &self.public
    }
    fn group(&self) -> NamedGroup {
        NamedGroup::secp256r1
    }
}

// --- hashes and HMAC
macro_rules! hash {
    ($name:ident, $ctx:ident, $ty:ty, $alg:expr) => {
        struct $name;
        impl crypto::hash::Hash for $name {
            fn start(&self) -> Box<dyn crypto::hash::Context> {
                Box::new($ctx(<$ty as sha2::Digest>::new()))
            }
            fn hash(&self, data: &[u8]) -> crypto::hash::Output {
                crypto::hash::Output::new(&<$ty as sha2::Digest>::digest(data)[..])
            }
            fn output_len(&self) -> usize {
                <$ty as sha2::Digest>::output_size()
            }
            fn algorithm(&self) -> crypto::hash::HashAlgorithm {
                $alg
            }
        }
        struct $ctx($ty);
        impl crypto::hash::Context for $ctx {
            fn fork_finish(&self) -> crypto::hash::Output {
                crypto::hash::Output::new(&sha2::Digest::finalize(self.0.clone())[..])
            }
            fn fork(&self) -> Box<dyn crypto::hash::Context> {
                Box::new($ctx(self.0.clone()))
            }
            fn finish(self: Box<Self>) -> crypto::hash::Output {
                crypto::hash::Output::new(&sha2::Digest::finalize(self.0)[..])
            }
            fn update(&mut self, data: &[u8]) {
                sha2::Digest::update(&mut self.0, data);
            }
        }
    };
}
hash!(Sha256Hash, Sha256Ctx, sha2::Sha256, crypto::hash::HashAlgorithm::SHA256);
hash!(Sha384Hash, Sha384Ctx, sha2::Sha384, crypto::hash::HashAlgorithm::SHA384);

macro_rules! hmac {
    ($name:ident, $key:ident, $ty:ty) => {
        struct $name;
        impl crypto::hmac::Hmac for $name {
            fn with_key(&self, key: &[u8]) -> Box<dyn crypto::hmac::Key> {
                // HMAC accepts keys of any length
                Box::new($key(
                    <hmac::Hmac<$ty> as hmac::KeyInit>::new_from_slice(key).expect("hmac key of any length"),
                ))
            }
            fn hash_output_len(&self) -> usize {
                <$ty as sha2::Digest>::output_size()
            }
        }
        struct $key(hmac::Hmac<$ty>);
        impl crypto::hmac::Key for $key {
            fn sign_concat(&self, first: &[u8], middle: &[&[u8]], last: &[u8]) -> crypto::hmac::Tag {
                use hmac::Mac;
                let mut m = self.0.clone();
                m.update(first);
                middle.iter().for_each(|x| m.update(x));
                m.update(last);
                crypto::hmac::Tag::new(&m.finalize().into_bytes()[..])
            }
            fn tag_len(&self) -> usize {
                <$ty as sha2::Digest>::output_size()
            }
        }
    };
}
hmac!(HmacSha256, HmacSha256Key, sha2::Sha256);
hmac!(HmacSha384, HmacSha384Key, sha2::Sha384);

static SHA256: Sha256Hash = Sha256Hash;
static SHA384: Sha384Hash = Sha384Hash;
static HMAC_SHA256: HmacSha256 = HmacSha256;
static HMAC_SHA384: HmacSha384 = HmacSha384;

// --- AEADs (TLS 1.3 record protection)
const TAG: usize = 16;

/// `aead::Buffer` over the payload rustls gives to encrypt.
struct EncryptBuf<'a>(&'a mut PrefixedPayload);
impl AsRef<[u8]> for EncryptBuf<'_> {
    fn as_ref(&self) -> &[u8] {
        self.0.as_ref()
    }
}
impl AsMut<[u8]> for EncryptBuf<'_> {
    fn as_mut(&mut self) -> &mut [u8] {
        self.0.as_mut()
    }
}
impl aead::Buffer for EncryptBuf<'_> {
    fn extend_from_slice(&mut self, other: &[u8]) -> aead::Result<()> {
        self.0.extend_from_slice(other);
        Ok(())
    }
    fn truncate(&mut self, len: usize) {
        self.0.truncate(len)
    }
}

/// `aead::Buffer` over a received payload, decrypted in place (never grows).
struct DecryptBuf<'a, 'p>(&'a mut BorrowedPayload<'p>);
impl AsRef<[u8]> for DecryptBuf<'_, '_> {
    fn as_ref(&self) -> &[u8] {
        self.0
    }
}
impl AsMut<[u8]> for DecryptBuf<'_, '_> {
    fn as_mut(&mut self) -> &mut [u8] {
        self.0
    }
}
impl aead::Buffer for DecryptBuf<'_, '_> {
    fn extend_from_slice(&mut self, _: &[u8]) -> aead::Result<()> {
        Err(aead::Error)
    }
    fn truncate(&mut self, len: usize) {
        self.0.truncate(len)
    }
}

/// A TLS 1.3 record cipher over any RustCrypto AEAD with a 96-bit nonce.
struct Tls13Cipher<A>(A, Iv);

impl<A: aead::AeadInOut + Send + Sync> MessageEncrypter for Tls13Cipher<A> {
    fn encrypt(&mut self, m: OutboundPlainMessage<'_>, seq: u64) -> Result<OutboundOpaqueMessage, rustls::Error> {
        let total = self.encrypted_payload_len(m.payload.len());
        let mut payload = PrefixedPayload::with_capacity(total);
        payload.extend_from_chunks(&m.payload);
        payload.extend_from_slice(&m.typ.to_array());
        let nonce = aead::Nonce::<A>::try_from(&cipher::Nonce::new(&self.1, seq).0[..]).map_err(|_| rustls::Error::EncryptError)?;
        let aad = cipher::make_tls13_aad(total);
        self.0
            .encrypt_in_place(&nonce, &aad, &mut EncryptBuf(&mut payload))
            .map_err(|_| rustls::Error::EncryptError)?;
        Ok(OutboundOpaqueMessage::new(
            ContentType::ApplicationData,
            ProtocolVersion::TLSv1_2,
            payload,
        ))
    }
    fn encrypted_payload_len(&self, len: usize) -> usize {
        len + 1 + TAG
    }
}

impl<A: aead::AeadInOut + Send + Sync> MessageDecrypter for Tls13Cipher<A> {
    fn decrypt<'a>(&mut self, mut m: InboundOpaqueMessage<'a>, seq: u64) -> Result<InboundPlainMessage<'a>, rustls::Error> {
        let payload = &mut m.payload;
        if payload.len() < TAG {
            return Err(rustls::Error::DecryptError);
        }
        let nonce = aead::Nonce::<A>::try_from(&cipher::Nonce::new(&self.1, seq).0[..]).map_err(|_| rustls::Error::EncryptError)?;
        let aad = cipher::make_tls13_aad(payload.len());
        self.0
            .decrypt_in_place(&nonce, &aad, &mut DecryptBuf(payload))
            .map_err(|_| rustls::Error::DecryptError)?;
        m.into_tls13_unpadded_message()
    }
}

macro_rules! aead_alg {
    ($name:ident, $ty:ty, $key_len:expr, $secrets:ident) => {
        struct $name;
        impl Tls13AeadAlgorithm for $name {
            fn encrypter(&self, key: AeadKey, iv: Iv) -> Box<dyn MessageEncrypter> {
                Box::new(Tls13Cipher(
                    <$ty as aead::KeyInit>::new_from_slice(key.as_ref()).expect("aead key length"),
                    iv,
                ))
            }
            fn decrypter(&self, key: AeadKey, iv: Iv) -> Box<dyn MessageDecrypter> {
                Box::new(Tls13Cipher(
                    <$ty as aead::KeyInit>::new_from_slice(key.as_ref()).expect("aead key length"),
                    iv,
                ))
            }
            fn key_len(&self) -> usize {
                $key_len
            }
            fn extract_keys(&self, key: AeadKey, iv: Iv) -> Result<ConnectionTrafficSecrets, UnsupportedOperationError> {
                Ok(ConnectionTrafficSecrets::$secrets { key, iv })
            }
        }
    };
}
aead_alg!(Aes128Gcm, aes_gcm::Aes128Gcm, 16, Aes128Gcm);
aead_alg!(Aes256Gcm, aes_gcm::Aes256Gcm, 32, Aes256Gcm);
aead_alg!(ChaCha20Poly1305, chacha20poly1305::ChaCha20Poly1305, 32, Chacha20Poly1305);

// confidentiality limits as `rustls`'s own providers (2^24 full records for AES-GCM, none for
// ChaCha20-Poly1305)
static TLS13_AES_128_GCM_SHA256: Tls13CipherSuite = Tls13CipherSuite {
    common: CipherSuiteCommon {
        suite: CipherSuite::TLS13_AES_128_GCM_SHA256,
        hash_provider: &SHA256,
        confidentiality_limit: 1 << 24,
    },
    hkdf_provider: &crypto::tls13::HkdfUsingHmac(&HMAC_SHA256),
    aead_alg: &Aes128Gcm,
    quic: None,
};
static TLS13_AES_256_GCM_SHA384: Tls13CipherSuite = Tls13CipherSuite {
    common: CipherSuiteCommon {
        suite: CipherSuite::TLS13_AES_256_GCM_SHA384,
        hash_provider: &SHA384,
        confidentiality_limit: 1 << 24,
    },
    hkdf_provider: &crypto::tls13::HkdfUsingHmac(&HMAC_SHA384),
    aead_alg: &Aes256Gcm,
    quic: None,
};
static TLS13_CHACHA20_POLY1305_SHA256: Tls13CipherSuite = Tls13CipherSuite {
    common: CipherSuiteCommon {
        suite: CipherSuite::TLS13_CHACHA20_POLY1305_SHA256,
        hash_provider: &SHA256,
        confidentiality_limit: u64::MAX,
    },
    hkdf_provider: &crypto::tls13::HkdfUsingHmac(&HMAC_SHA256),
    aead_alg: &ChaCha20Poly1305,
    quic: None,
};

/// Preference order: where AES runs in software (bare metal, wasm32) ChaCha20-Poly1305 first,
/// as `ring` on hosts otherwise.
#[cfg(any(target_os = "none", target_arch = "wasm32"))]
static SUITES: &[SupportedCipherSuite] = &[
    SupportedCipherSuite::Tls13(&TLS13_CHACHA20_POLY1305_SHA256),
    SupportedCipherSuite::Tls13(&TLS13_AES_128_GCM_SHA256),
    SupportedCipherSuite::Tls13(&TLS13_AES_256_GCM_SHA384),
];
#[cfg(not(any(target_os = "none", target_arch = "wasm32")))]
static SUITES: &[SupportedCipherSuite] = &[
    SupportedCipherSuite::Tls13(&TLS13_AES_256_GCM_SHA384),
    SupportedCipherSuite::Tls13(&TLS13_AES_128_GCM_SHA256),
    SupportedCipherSuite::Tls13(&TLS13_CHACHA20_POLY1305_SHA256),
];

// --- signature verification (handshake signatures and, from step 3, certificate chains)
macro_rules! ecdsa_verify {
    ($name:ident, $curve:ident, $hash:ty, $pk:expr, $sig:expr) => {
        #[derive(Debug)]
        struct $name;
        impl SignatureVerificationAlgorithm for $name {
            fn public_key_alg_id(&self) -> AlgorithmIdentifier {
                $pk
            }
            fn signature_alg_id(&self) -> AlgorithmIdentifier {
                $sig
            }
            fn verify_signature(&self, public_key: &[u8], message: &[u8], signature: &[u8]) -> Result<(), InvalidSignature> {
                use $curve::ecdsa::signature::hazmat::PrehashVerifier;
                let sig = $curve::ecdsa::DerSignature::try_from(signature).map_err(|_| InvalidSignature)?;
                let key = $curve::ecdsa::VerifyingKey::from_sec1_bytes(public_key).map_err(|_| InvalidSignature)?;
                let digest = <$hash as sha2::Digest>::digest(message);
                key.verify_prehash(&digest, &sig).map_err(|_| InvalidSignature)
            }
        }
    };
}
ecdsa_verify!(EcdsaP256Sha256, p256, sha2::Sha256, alg_id::ECDSA_P256, alg_id::ECDSA_SHA256);
ecdsa_verify!(EcdsaP256Sha384, p256, sha2::Sha384, alg_id::ECDSA_P256, alg_id::ECDSA_SHA384);
ecdsa_verify!(EcdsaP384Sha256, p384, sha2::Sha256, alg_id::ECDSA_P384, alg_id::ECDSA_SHA256);
ecdsa_verify!(EcdsaP384Sha384, p384, sha2::Sha384, alg_id::ECDSA_P384, alg_id::ECDSA_SHA384);

#[derive(Debug)]
struct Ed25519Verify;
impl SignatureVerificationAlgorithm for Ed25519Verify {
    fn public_key_alg_id(&self) -> AlgorithmIdentifier {
        alg_id::ED25519
    }
    fn signature_alg_id(&self) -> AlgorithmIdentifier {
        alg_id::ED25519
    }
    fn verify_signature(&self, public_key: &[u8], message: &[u8], signature: &[u8]) -> Result<(), InvalidSignature> {
        let key: &[u8; 32] = public_key.try_into().map_err(|_| InvalidSignature)?;
        let sig = ed25519_dalek::Signature::from_slice(signature).map_err(|_| InvalidSignature)?;
        ed25519_dalek::VerifyingKey::from_bytes(key)
            .map_err(|_| InvalidSignature)?
            .verify_strict(message, &sig)
            .map_err(|_| InvalidSignature)
    }
}

/// Largest RSA modulus accepted (bits): bounds the cost of a verification on hostile input.
const RSA_MAX_BITS: usize = 8192;

macro_rules! rsa_verify {
    ($name:ident, $scheme:ident, $hash:ty, $sig:expr) => {
        #[derive(Debug)]
        struct $name;
        impl SignatureVerificationAlgorithm for $name {
            fn public_key_alg_id(&self) -> AlgorithmIdentifier {
                alg_id::RSA_ENCRYPTION
            }
            fn signature_alg_id(&self) -> AlgorithmIdentifier {
                $sig
            }
            fn verify_signature(&self, public_key: &[u8], message: &[u8], signature: &[u8]) -> Result<(), InvalidSignature> {
                use rsa::pkcs1::DecodeRsaPublicKey;
                use rsa::signature::Verifier;
                use rsa::traits::PublicKeyParts;
                let key = rsa::PublicKey::from_pkcs1_der(public_key).map_err(|_| InvalidSignature)?;
                let bits = key.n().bit_width() as usize;
                if !(2048..=RSA_MAX_BITS).contains(&bits) {
                    return Err(InvalidSignature);
                }
                let sig = rsa::$scheme::Signature::try_from(signature).map_err(|_| InvalidSignature)?;
                rsa::$scheme::VerifyingKey::<$hash>::new(key)
                    .verify(message, &sig)
                    .map_err(|_| InvalidSignature)
            }
        }
    };
}
rsa_verify!(RsaPkcs1Sha256, pkcs1v15, sha2::Sha256, alg_id::RSA_PKCS1_SHA256);
rsa_verify!(RsaPkcs1Sha384, pkcs1v15, sha2::Sha384, alg_id::RSA_PKCS1_SHA384);
rsa_verify!(RsaPkcs1Sha512, pkcs1v15, sha2::Sha512, alg_id::RSA_PKCS1_SHA512);
rsa_verify!(RsaPssSha256, pss, sha2::Sha256, alg_id::RSA_PSS_SHA256);
rsa_verify!(RsaPssSha384, pss, sha2::Sha384, alg_id::RSA_PSS_SHA384);
rsa_verify!(RsaPssSha512, pss, sha2::Sha512, alg_id::RSA_PSS_SHA512);

static ALGORITHMS: WebPkiSupportedAlgorithms = WebPkiSupportedAlgorithms {
    all: &[
        &EcdsaP256Sha256,
        &EcdsaP256Sha384,
        &EcdsaP384Sha256,
        &EcdsaP384Sha384,
        &Ed25519Verify,
        &RsaPkcs1Sha256,
        &RsaPkcs1Sha384,
        &RsaPkcs1Sha512,
        &RsaPssSha256,
        &RsaPssSha384,
        &RsaPssSha512,
    ],
    mapping: &[
        (SignatureScheme::ECDSA_NISTP384_SHA384, &[&EcdsaP384Sha384, &EcdsaP256Sha384]),
        (SignatureScheme::ECDSA_NISTP256_SHA256, &[&EcdsaP256Sha256, &EcdsaP384Sha256]),
        (SignatureScheme::ED25519, &[&Ed25519Verify]),
        (SignatureScheme::RSA_PSS_SHA512, &[&RsaPssSha512]),
        (SignatureScheme::RSA_PSS_SHA384, &[&RsaPssSha384]),
        (SignatureScheme::RSA_PSS_SHA256, &[&RsaPssSha256]),
        (SignatureScheme::RSA_PKCS1_SHA512, &[&RsaPkcs1Sha512]),
        (SignatureScheme::RSA_PKCS1_SHA384, &[&RsaPkcs1Sha384]),
        (SignatureScheme::RSA_PKCS1_SHA256, &[&RsaPkcs1Sha256]),
    ],
};
