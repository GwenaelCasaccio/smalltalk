//! Identities, trust and verification of the TLS engine (epic #587, steps 3 and 4).
//!
//! - An [`Identity`] is a certificate chain and its private key, held by the VM (the session ops
//!   give Smalltalk a handle, never the key).
//! - A [`Trust`] says how a peer's certificate is accepted: a CA chain to `anchors` (with the
//!   server's name for a server certificate, and the time of the session), certificate pins
//!   (SHA-256 of the certificate), SPKI pins (SHA-256 of the public key: they survive a renewal
//!   with the same key), or first use (any certificate, reported: the caller remembers it). Anchors
//!   and pins together must both hold. Pins do not depend on the time.
//! - [`reason_of`] names every failure with one of a fixed set of words (`TLS_INFO reason`).

use super::*;

use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::server::danger::{ClientCertVerified, ClientCertVerifier};
use rustls::sign::CertifiedKey;
use rustls::{DigitallySignedStruct, DistinguishedName, RootCertStore, SignatureScheme};

/// Hexadecimal SHA-256 of the public key (SPKI) of a certificate.
pub fn spki_pin(cert: &[u8]) -> Option<String> {
    cert::spki_of(cert).map(sha256_hex)
}

/// A pin as given (hexadecimal, any case, optional `:` separators), normalized; `None` if it is
/// not 32 bytes of hexadecimal.
pub fn normalize_pin(p: &str) -> Option<String> {
    let h: String = p.chars().filter(|&c| c != ':').map(|c| c.to_ascii_lowercase()).collect();
    (h.len() == 64 && h.bytes().all(|c| c.is_ascii_hexdigit())).then_some(h)
}

// --- identities
/// A certificate chain (the first is ours) and its private key.
pub struct Identity {
    pub certs: Vec<CertificateDer<'static>>,
    key: PrivateKeyDer<'static>,
    pub fingerprint: String,
    pub spki: String,
}

impl Identity {
    /// Checks that the key is one our providers can use and matches the certificate.
    pub fn new(certs: Vec<CertificateDer<'static>>, key: PrivateKeyDer<'static>) -> Result<Identity, String> {
        let first = certs.first().ok_or("certificate: no certificate")?;
        let fingerprint = sha256_hex(first.as_ref());
        let spki = spki_pin(first.as_ref()).ok_or("certificate: unreadable certificate")?;
        let id = Identity {
            certs,
            key,
            fingerprint,
            spki,
        };
        // the key must be usable and match (ours knows P-256 and Ed25519; ring also RSA)
        let ours = id.certified(ProviderKind::Rust);
        #[cfg(feature = "native")]
        let ours = ours.or_else(|_| id.certified(ProviderKind::Ring));
        ours?;
        Ok(id)
    }

    /// From PEM texts (certificates, then a key: PKCS#8, SEC 1 or PKCS#1).
    pub fn from_pem(cert_pem: &[u8], key_pem: &[u8]) -> Result<Identity, String> {
        let (c, k) = parse_pem(cert_pem, key_pem)?;
        Identity::new(c, k)
    }

    /// The certificate and key ready for `kind`'s provider.
    pub fn certified(&self, kind: ProviderKind) -> Result<Arc<CertifiedKey>, String> {
        let ck = CertifiedKey::from_der(self.certs.clone(), self.key.clone_key(), &kind.provider()).map_err(|e| format!("key: {e}"))?;
        Ok(Arc::new(ck))
    }

    pub(crate) fn key_clone(&self) -> PrivateKeyDer<'static> {
        self.key.clone_key()
    }

    /// The private key (to sign certificates this identity issues).
    pub(crate) fn key_der(&self) -> &[u8] {
        self.key.secret_der()
    }

    /// The chain in PEM (public).
    pub fn chain_pem(&self) -> String {
        chain_pem(&self.certs)
    }
}

pub fn chain_pem(certs: &[CertificateDer<'_>]) -> String {
    certs.iter().map(|c| cert::pem("CERTIFICATE", c.as_ref())).collect()
}

// --- anchors
/// Largest PEM bundle of trust anchors read.
pub const ANCHORS_LIMIT: usize = 8 << 20;

/// The anchors of a PEM bundle: rend the store and the number of certificates that could not be
/// used (bundles carry some); none usable is an error.
pub fn anchors_from_pem(pem: &[u8]) -> Result<(RootCertStore, usize), String> {
    use rustls::pki_types::pem::PemObject;
    if pem.len() > ANCHORS_LIMIT {
        return Err("anchors: bundle too large".into());
    }
    let mut ders = Vec::new();
    for c in CertificateDer::pem_slice_iter(pem) {
        ders.push(c.map_err(|e| format!("anchors: {e}"))?);
    }
    let mut store = RootCertStore::empty();
    let (added, ignored) = store.add_parsable_certificates(ders);
    if added == 0 {
        return Err("anchors: no usable certificate".into());
    }
    Ok((store, ignored))
}

// --- trust
/// How a peer's certificate is accepted.
#[derive(Clone, Default)]
pub struct Trust {
    /// A chain to one of these (with the server's name and the session's time).
    pub anchors: Option<Arc<RootCertStore>>,
    /// SHA-256 of the accepted certificates (normalized hexadecimal).
    pub cert_pins: Vec<String>,
    /// SHA-256 of the accepted public keys.
    pub spki_pins: Vec<String>,
    /// Any certificate (whose handshake signature verifies), reported to the caller.
    pub first_use: bool,
}

impl Trust {
    pub fn is_set(&self) -> bool {
        self.anchors.is_some() || !self.cert_pins.is_empty() || !self.spki_pins.is_empty() || self.first_use
    }
    /// The trust of the host's sockets: a certificate pin, or first use without one.
    pub fn pin_or_first_use(pin: Option<&str>) -> Trust {
        match pin {
            Some(p) => Trust {
                cert_pins: vec![normalize_pin(p).unwrap_or_else(|| p.to_ascii_lowercase())],
                ..Trust::default()
            },
            None => Trust {
                first_use: true,
                ..Trust::default()
            },
        }
    }
    fn has_pins(&self) -> bool {
        !self.cert_pins.is_empty() || !self.spki_pins.is_empty()
    }
}

// --- what a session saw (shared with its verifiers and its certificate resolver)
#[derive(Default)]
pub(crate) struct Seen {
    /// the peer's certificate (even when it was refused)
    pub peer_fingerprint: Option<String>,
    pub peer_spki: Option<String>,
    /// a reason more precise than the error (`pinMismatch`)
    pub reason: Option<&'static str>,
    /// server: the name the client asked for (SNI)
    pub sni: Option<String>,
    /// server: the certificate presented
    pub own: Option<(String, String)>,
}

pub(crate) type Slot = Arc<crate::sys::Mutex<Seen>>;

/// The checks common to both directions: records the certificate, then the chain (`webpki`, when
/// there are anchors), then the pins.
fn check(
    trust: &Trust,
    seen: &Slot,
    ee: &CertificateDer<'_>,
    webpki: impl FnOnce() -> Result<(), rustls::Error>,
) -> Result<(), rustls::Error> {
    let fp = sha256_hex(ee.as_ref());
    let spki = spki_pin(ee.as_ref());
    {
        let mut s = seen.lock().unwrap();
        s.peer_fingerprint = Some(fp.clone());
        s.peer_spki = spki.clone();
    }
    if trust.anchors.is_some() {
        webpki()?;
    }
    if trust.has_pins() {
        let by_cert = trust.cert_pins.iter().any(|p| p.eq_ignore_ascii_case(&fp));
        let by_key = spki
            .as_ref()
            .is_some_and(|s| trust.spki_pins.iter().any(|p| p.eq_ignore_ascii_case(s)));
        if !by_cert && !by_key {
            seen.lock().unwrap().reason = Some("pinMismatch");
            return Err(rustls::Error::General(if trust.cert_pins.is_empty() {
                format!("public key pin mismatch (got {})", spki.unwrap_or_default())
            } else {
                format!("certificate fingerprint mismatch (got {fp})")
            }));
        }
    }
    if !trust.is_set() {
        return Err(rustls::Error::General("tls: no trust configured".into()));
    }
    Ok(())
}

/// Verifies a server's certificate (client side).
pub(crate) struct ServerVerifier {
    pub trust: Trust,
    pub provider: Arc<rustls::crypto::CryptoProvider>,
    pub seen: Slot,
    pub webpki: Option<Arc<rustls::client::WebPkiServerVerifier>>,
}

impl ServerVerifier {
    pub fn new(trust: Trust, provider: Arc<rustls::crypto::CryptoProvider>, seen: Slot) -> Result<ServerVerifier, String> {
        let webpki = match &trust.anchors {
            Some(a) => Some(
                rustls::client::WebPkiServerVerifier::builder_with_provider(a.clone(), provider.clone())
                    .build()
                    .map_err(|e| format!("tls: anchors: {e}"))?,
            ),
            None => None,
        };
        Ok(ServerVerifier {
            trust,
            provider,
            seen,
            webpki,
        })
    }
}

impl core::fmt::Debug for ServerVerifier {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.debug_struct("ServerVerifier").finish()
    }
}

impl ServerCertVerifier for ServerVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        intermediates: &[CertificateDer<'_>],
        server_name: &ServerName<'_>,
        ocsp: &[u8],
        now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        check(&self.trust, &self.seen, end_entity, || match &self.webpki {
            Some(w) => w.verify_server_cert(end_entity, intermediates, server_name, ocsp, now).map(|_| ()),
            None => Ok(()),
        })?;
        Ok(ServerCertVerified::assertion())
    }
    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider.signature_verification_algorithms.supported_schemes()
    }
}

/// Client certificates asked by a server.
#[derive(Clone, Default)]
pub enum ClientAuth {
    /// None asked.
    #[default]
    None,
    /// Asked; a client without one is accepted (one it presents must be trusted).
    Optional(Trust),
    /// Required.
    Required(Trust),
}

/// Verifies a client's certificate (server side).
pub(crate) struct ClientVerifier {
    trust: Trust,
    mandatory: bool,
    provider: Arc<rustls::crypto::CryptoProvider>,
    seen: Slot,
    webpki: Option<Arc<dyn ClientCertVerifier>>,
    hints: Vec<DistinguishedName>,
}

impl ClientVerifier {
    pub fn new(trust: Trust, mandatory: bool, provider: Arc<rustls::crypto::CryptoProvider>, seen: Slot) -> Result<ClientVerifier, String> {
        let (webpki, hints) = match &trust.anchors {
            Some(a) => {
                let b = rustls::server::WebPkiClientVerifier::builder_with_provider(a.clone(), provider.clone());
                let b = if mandatory { b } else { b.allow_unauthenticated() };
                (Some(b.build().map_err(|e| format!("tls: client anchors: {e}"))?), a.subjects())
            }
            None => (None, Vec::new()),
        };
        Ok(ClientVerifier {
            trust,
            mandatory,
            provider,
            seen,
            webpki,
            hints,
        })
    }
}

impl core::fmt::Debug for ClientVerifier {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.debug_struct("ClientVerifier").field("mandatory", &self.mandatory).finish()
    }
}

impl ClientCertVerifier for ClientVerifier {
    fn offer_client_auth(&self) -> bool {
        true
    }
    fn client_auth_mandatory(&self) -> bool {
        self.mandatory
    }
    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &self.hints
    }
    fn verify_client_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        intermediates: &[CertificateDer<'_>],
        now: UnixTime,
    ) -> Result<ClientCertVerified, rustls::Error> {
        check(&self.trust, &self.seen, end_entity, || match &self.webpki {
            Some(w) => w.verify_client_cert(end_entity, intermediates, now).map(|_| ()),
            None => Ok(()),
        })?;
        Ok(ClientCertVerified::assertion())
    }
    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider.signature_verification_algorithms.supported_schemes()
    }
}

/// The server's certificate by the name the client asked for (SNI), else the default one.
pub(crate) struct Resolver {
    pub keys: Vec<ServerKey>,
    pub seen: Slot,
}

/// A certificate a server presents, for a name (`None`: the default).
#[derive(Clone)]
pub struct ServerKey {
    pub name: Option<String>,
    pub key: Arc<CertifiedKey>,
    pub fingerprint: String,
    pub spki: String,
}

impl core::fmt::Debug for Resolver {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.debug_struct("Resolver").field("keys", &self.keys.len()).finish()
    }
}

impl rustls::server::ResolvesServerCert for Resolver {
    fn resolve(&self, hello: rustls::server::ClientHello<'_>) -> Option<Arc<CertifiedKey>> {
        let sni = hello.server_name().map(str::to_string);
        let by_name = sni.as_deref().and_then(|n| {
            self.keys
                .iter()
                .find(|k| k.name.as_deref().is_some_and(|m| m.eq_ignore_ascii_case(n)))
        });
        let k = by_name.or_else(|| self.keys.iter().find(|k| k.name.is_none()));
        let mut s = self.seen.lock().unwrap();
        s.sni = sni;
        match k {
            Some(k) => {
                s.own = Some((k.fingerprint.clone(), k.spki.clone()));
                Some(k.key.clone())
            }
            None => {
                s.reason = Some("unknownServerName");
                None
            }
        }
    }
}

// --- reasons
/// The words of `TLS_INFO reason`, one per kind of failure.
pub const REASONS: &[&str] = &[
    "badCertificate",
    "unknownCa",
    "expired",
    "notYetValid",
    "hostMismatch",
    "wrongUsage",
    "pinMismatch",
    "noCertificate",
    "unknownServerName",
    "handshakeFailure",
    "protocolVersion",
    "noApplicationProtocol",
    "badRecord",
    "truncated",
    "peerAlert",
    "protocolError",
];

/// The reason of a `rustls` error (`ready`: the handshake was done).
pub fn reason_of(e: &rustls::Error, ready: bool) -> &'static str {
    use rustls::{AlertDescription as A, CertificateError as C, Error as E};
    match e {
        E::InvalidCertificate(c) => match c {
            C::Expired | C::ExpiredContext { .. } => "expired",
            C::NotValidYet | C::NotValidYetContext { .. } => "notYetValid",
            C::UnknownIssuer => "unknownCa",
            C::NotValidForName | C::NotValidForNameContext { .. } => "hostMismatch",
            C::InvalidPurpose | C::InvalidPurposeContext { .. } => "wrongUsage",
            _ => "badCertificate",
        },
        E::NoCertificatesPresented => "noCertificate",
        E::NoApplicationProtocol => "noApplicationProtocol",
        E::AlertReceived(a) => match a {
            A::NoApplicationProtocol => "noApplicationProtocol",
            A::ProtocolVersion => "protocolVersion",
            // TLS 1.3 servers (OpenSSL, ours) refuse a missing client certificate after the
            // client's handshake, with this alert
            A::CertificateRequired => "noCertificate",
            _ => "peerAlert",
        },
        E::PeerIncompatible(p) => {
            let t = format!("{p:?}");
            if t.contains("Version") || t.contains("Tls12") || t.contains("Tls13") {
                "protocolVersion"
            } else {
                "handshakeFailure"
            }
        }
        E::DecryptError | E::InvalidMessage(_) | E::PeerSentOversizedRecord => "badRecord",
        _ if ready => "protocolError",
        _ => "handshakeFailure",
    }
}
