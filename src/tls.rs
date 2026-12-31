//! The TLS engine of the VM (epic #587): one sans-I/O session type over `rustls`'s unbuffered
//! API, the only one without `std`, so the same code runs on hosts, on bare metal
//! (`x86_64-unknown-none`) and in wasm32. A [`TlsSession`] only transforms bytes: ciphertext
//! received from any transport is given to [`TlsSession::feed`], ciphertext to send is taken by
//! [`TlsSession::take_outgoing`], plaintext goes through [`TlsSession::write`] and
//! [`TlsSession::read`]. Its users: the host's network threads (`net_real.rs`, the `tls` options
//! of `NET_CONNECT`/`NET_LISTEN`), the simulated network of `MemFs` (`MemNet`) and the generic
//! session ops `TLS_*` of the VM (`fs.rs`), which put TLS on any byte stream from Smalltalk.
//!
//! - **Providers** ([`ProviderKind`]): `ring` on hosts (feature `native`), and our own pure-Rust
//!   provider (`rustcrypto.rs`) everywhere; `ST_TLS_PROVIDER=ring|rust` chooses on hosts.
//! - **Randomness**: each session has its own generator ([`Drbg`]) seeded by its creator from the
//!   `Fs` (system randomness on hosts, `MemNet`'s seeded source in the harness); the provider
//!   reads it through a per-thread slot installed around every call into `rustls`. The `ring`
//!   provider draws from the system instead. Time: fixed at the session's creation (the `Fs`'s
//!   clock, given by the creator). The engine makes no other call to the operating system.
//! - **Bounds**: at most [`INCOMING_LIMIT`] bytes of unprocessed ciphertext, [`READ_LIMIT`] (plus
//!   what that ciphertext holds) of unread plaintext (beyond it, `feed` takes nothing), and [`OUTGOING_LIMIT`] of
//!   ciphertext not yet taken (beyond it, `write` accepts nothing): a peer that sends more waits;
//!   memory never grows without bound.
//! - **Errors** are texts (`rustls`'s errors and ours): the transports turn them into `NetError`s.
//! - **Trust**: in this step, the client pins the SHA-256 of the server's certificate or accepts
//!   any certificate and reports its fingerprint (trust on first use); the handshake signature is
//!   always verified (the server holds the key). Chains, host names and SPKI pins: step 3 (#591).

use crate::sys::prelude::*;

use alloc::collections::VecDeque;
use alloc::sync::Arc;
use core::cell::RefCell;

use rustls::client::UnbufferedClientConnection;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, ServerName, UnixTime};
use rustls::server::UnbufferedServerConnection;
use rustls::unbuffered::{ConnectionState, EncodeError, EncryptError, InsufficientSizeError, UnbufferedStatus};

pub mod cert;
pub mod rustcrypto;

/// Unread plaintext beyond which received records wait (as `net::READ_LIMIT`).
pub const READ_LIMIT: usize = 1 << 20;
/// Unprocessed ciphertext accepted by `feed` (four maximal records).
pub const INCOMING_LIMIT: usize = 4 * (5 + (1 << 14) + 256);
/// Ciphertext not yet taken beyond which `write` accepts nothing.
pub const OUTGOING_LIMIT: usize = 1 << 20;
/// Plaintext encrypted per step (one call of `WriteTraffic::encrypt`).
const WRITE_CHUNK: usize = 1 << 16;

// --- state bits (`TLS_STATE`)
/// The handshake is in progress.
pub const HANDSHAKING: i64 = 1;
/// The handshake is done: data flows both ways.
pub const READY: i64 = 2;
/// Plaintext waits to be read.
pub const DATA: i64 = 4;
/// The peer closed cleanly (`close_notify`) and all its data has been read.
pub const PEER_CLOSED: i64 = 8;
/// The session failed (`info error`); nothing more will happen except the alert to send.
pub const ERROR: i64 = 16;
/// Ciphertext waits to be sent (`take_outgoing`).
pub const OUTGOING: i64 = 32;
/// We sent `close_notify` (after `close`).
pub const CLOSED: i64 = 64;
/// More ciphertext is useful (the session is not full and not finished).
pub const WANTS_INPUT: i64 = 128;

/// The crypto provider of a session.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ProviderKind {
    /// `ring` (hosts only: feature `native`).
    Ring,
    /// Our pure-Rust provider over RustCrypto crates (every target).
    Rust,
}

impl ProviderKind {
    /// The host's default: `ST_TLS_PROVIDER=ring|rust`, else `ring` where it is built, else ours.
    pub fn default_for_host() -> ProviderKind {
        match crate::sys::env_var("ST_TLS_PROVIDER").as_deref() {
            Some("rust") => ProviderKind::Rust,
            Some("ring") if cfg!(feature = "native") => ProviderKind::Ring,
            _ if cfg!(feature = "native") => ProviderKind::Ring,
            _ => ProviderKind::Rust,
        }
    }
    pub fn parse(s: &str) -> Option<ProviderKind> {
        match s {
            "rust" => Some(ProviderKind::Rust),
            "ring" if cfg!(feature = "native") => Some(ProviderKind::Ring),
            _ => None,
        }
    }
    pub fn name(self) -> &'static str {
        match self {
            ProviderKind::Ring => "ring",
            ProviderKind::Rust => "rust",
        }
    }
    pub fn provider(self) -> Arc<rustls::crypto::CryptoProvider> {
        match self {
            #[cfg(feature = "native")]
            ProviderKind::Ring => Arc::new(rustls::crypto::ring::default_provider()),
            _ => Arc::new(rustcrypto::provider()),
        }
    }
}

// --- randomness: a generator per session, reachable by the provider during a call
/// Deterministic random bit generator of a session: SHA-256 in counter mode over a 32-byte seed
/// (the seed comes from the `Fs`: system randomness, or `MemNet`'s seeded source).
pub struct Drbg {
    key: [u8; 32],
    counter: u64,
}

impl Drbg {
    pub fn new(seed: [u8; 32]) -> Drbg {
        Drbg { key: seed, counter: 0 }
    }
    pub fn fill(&mut self, out: &mut [u8]) {
        use sha2::Digest;
        for chunk in out.chunks_mut(32) {
            self.counter += 1;
            let mut h = sha2::Sha256::new();
            h.update(b"st-tls-drbg");
            h.update(self.key);
            h.update(self.counter.to_le_bytes());
            let block = h.finalize();
            chunk.copy_from_slice(&block[..chunk.len()]);
        }
    }
}

impl Drop for Drbg {
    fn drop(&mut self) {
        zeroize::Zeroize::zeroize(&mut self.key);
    }
}

#[cfg(target_os = "none")]
use crate::thread_local;

thread_local! {
    static RANDOM: RefCell<Option<Drbg>> = const { RefCell::new(None) };
}

/// Runs `f` with `rng` as the randomness of the pure-Rust provider (this thread only).
fn with_rng<R>(rng: &mut Option<Drbg>, f: impl FnOnce() -> R) -> R {
    RANDOM.with(|slot| core::mem::swap(&mut *slot.borrow_mut(), rng));
    let r = f();
    RANDOM.with(|slot| core::mem::swap(&mut *slot.borrow_mut(), rng));
    r
}

/// Randomness for the provider: the generator of the session being driven. Outside a session
/// call there is none: that is a bug of the engine, never silently zero bytes.
pub(crate) fn fill_random(out: &mut [u8]) {
    RANDOM.with(|slot| match &mut *slot.borrow_mut() {
        Some(g) => g.fill(out),
        None => panic!("tls: randomness asked outside a session"),
    })
}

/// Time of a session (the `Fs`'s clock when it was created).
#[derive(Debug)]
struct FixedTime(u64);

impl rustls::time_provider::TimeProvider for FixedTime {
    fn current_time(&self) -> Option<UnixTime> {
        Some(UnixTime::since_unix_epoch(core::time::Duration::from_secs(self.0)))
    }
}

pub fn sha256_hex(b: &[u8]) -> String {
    use sha2::Digest;
    sha2::Sha256::digest(b).iter().map(|x| format!("{x:02x}")).collect()
}

// --- certificate verification by pin (from the host's sockets, unchanged)
/// Verifies the server's certificate by pin: the handshake signature is verified (the server
/// holds the key), the identity is the SHA-256 fingerprint of the certificate. Without a pin,
/// any certificate is accepted and its fingerprint kept (trust on first use).
struct PinVerifier {
    pin: Option<String>,
    seen: Arc<crate::sys::Mutex<Option<String>>>,
    provider: Arc<rustls::crypto::CryptoProvider>,
}

impl core::fmt::Debug for PinVerifier {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.debug_struct("PinVerifier").field("pin", &self.pin).finish()
    }
}

impl rustls::client::danger::ServerCertVerifier for PinVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp: &[u8],
        _now: UnixTime,
    ) -> Result<rustls::client::danger::ServerCertVerified, rustls::Error> {
        let fp = sha256_hex(end_entity.as_ref());
        *self.seen.lock().unwrap() = Some(fp.clone());
        match &self.pin {
            Some(p) if !p.eq_ignore_ascii_case(&fp) => Err(rustls::Error::General(format!("certificate fingerprint mismatch (got {fp})"))),
            _ => Ok(rustls::client::danger::ServerCertVerified::assertion()),
        }
    }
    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &rustls::DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &rustls::DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn supported_verify_schemes(&self) -> Vec<rustls::SignatureScheme> {
        self.provider.signature_verification_algorithms.supported_schemes()
    }
}

// --- configurations
/// What a server presents: its configuration and the fingerprint of its certificate.
#[derive(Clone)]
pub struct ServerIdentity {
    pub config: Arc<rustls::ServerConfig>,
    pub fingerprint: String,
    pub provider: ProviderKind,
}

/// Certificates (PEM, the first is the server's) and private key (PEM: PKCS#8, SEC 1 or PKCS#1)
/// decoded; errors name the faulty file by `what`.
pub fn parse_pem(cert_pem: &[u8], key_pem: &[u8]) -> Result<(Vec<CertificateDer<'static>>, PrivateKeyDer<'static>), String> {
    use rustls::pki_types::pem::PemObject;
    let certs: Vec<CertificateDer<'static>> = CertificateDer::pem_slice_iter(cert_pem)
        .collect::<Result<_, _>>()
        .map_err(|e| format!("certificate: {e}"))?;
    if certs.is_empty() {
        return Err("certificate: no certificate".into());
    }
    let key = PrivateKeyDer::from_pem_slice(key_pem).map_err(|e| format!("key: {e}"))?;
    Ok((certs, key))
}

/// Server configuration of a certificate chain and its key, with `kind`'s provider; `now` =
/// seconds since 1970 (the `Fs`'s clock).
pub fn server_identity(
    kind: ProviderKind,
    certs: Vec<CertificateDer<'static>>,
    key: PrivateKeyDer<'static>,
    now: u64,
) -> Result<ServerIdentity, String> {
    server_identity_with(kind, kind.provider(), certs, key, now)
}

/// `server_identity` with a given provider (tests: one suite at a time).
pub(crate) fn server_identity_with(
    kind: ProviderKind,
    provider: Arc<rustls::crypto::CryptoProvider>,
    certs: Vec<CertificateDer<'static>>,
    key: PrivateKeyDer<'static>,
    now: u64,
) -> Result<ServerIdentity, String> {
    let fingerprint = sha256_hex(certs.first().ok_or("certificate: no certificate")?.as_ref());
    let config = rustls::ServerConfig::builder_with_details(provider, Arc::new(FixedTime(now)))
        .with_protocol_versions(versions(kind))
        .map_err(|e| e.to_string())?
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .map_err(|e| e.to_string())?;
    Ok(ServerIdentity {
        config: Arc::new(config),
        fingerprint,
        provider: kind,
    })
}

/// Protocol versions: TLS 1.3, plus TLS 1.2 with `ring` on hosts (as before the engine; our
/// provider is TLS 1.3 only until the version policy of step 4).
fn versions(kind: ProviderKind) -> &'static [&'static rustls::SupportedProtocolVersion] {
    match kind {
        #[cfg(feature = "native")]
        ProviderKind::Ring => rustls::DEFAULT_VERSIONS,
        _ => TLS13_ONLY,
    }
}

static TLS13_ONLY: &[&rustls::SupportedProtocolVersion] = &[&rustls::version::TLS13];

/// What a client checks: the server's name (SNI and, from step 3, verification) and an optional
/// pin (SHA-256 of the server's certificate, hexadecimal).
#[derive(Clone, Debug, Default)]
pub struct ClientOptions {
    pub server_name: String,
    pub pin: Option<String>,
}

// --- sessions
enum Conn {
    Client(UnbufferedClientConnection),
    Server(UnbufferedServerConnection),
}

/// The buffers and flags of a session, apart from its connection (borrowed separately).
#[derive(Default)]
struct Io {
    outgoing: Vec<u8>,
    plain_in: VecDeque<u8>,
    plain_out: VecDeque<u8>,
    ready: bool,
    peer_closed: bool,
    close_requested: bool,
    close_sent: bool,
    finished: bool,
    error: Option<String>,
}

/// One TLS session (client or server), driven by its caller; see the module's documentation.
pub struct TlsSession {
    conn: Conn,
    incoming: Vec<u8>,
    io: Io,
    rng: Option<Drbg>,
    provider: ProviderKind,
    /// client: the fingerprint of the server's certificate, once seen
    seen: Option<Arc<crate::sys::Mutex<Option<String>>>>,
    /// server: the fingerprint of our certificate
    own_fingerprint: Option<String>,
}

impl TlsSession {
    /// A client session; `seed` seeds its randomness, `now` = seconds since 1970.
    pub fn client(kind: ProviderKind, opts: &ClientOptions, seed: [u8; 32], now: u64) -> Result<TlsSession, String> {
        Self::client_with(kind, kind.provider(), opts, seed, now)
    }

    /// `client` with a given provider (tests: one suite at a time).
    pub(crate) fn client_with(
        kind: ProviderKind,
        provider: Arc<rustls::crypto::CryptoProvider>,
        opts: &ClientOptions,
        seed: [u8; 32],
        now: u64,
    ) -> Result<TlsSession, String> {
        let seen = Arc::new(crate::sys::Mutex::new(None));
        let verifier = PinVerifier {
            pin: opts.pin.clone(),
            seen: seen.clone(),
            provider: provider.clone(),
        };
        let config = rustls::ClientConfig::builder_with_details(provider, Arc::new(FixedTime(now)))
            .with_protocol_versions(versions(kind))
            .map_err(|e| e.to_string())?
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(verifier))
            .with_no_client_auth();
        let name = ServerName::try_from(opts.server_name.clone()).map_err(|e| e.to_string())?;
        let mut rng = Some(Drbg::new(seed));
        let conn = with_rng(&mut rng, || UnbufferedClientConnection::new(Arc::new(config), name)).map_err(|e| e.to_string())?;
        let mut s = TlsSession {
            conn: Conn::Client(conn),
            incoming: Vec::new(),
            io: Io::default(),
            rng,
            provider: kind,
            seen: Some(seen),
            own_fingerprint: None,
        };
        s.pump();
        Ok(s)
    }

    /// A server session presenting `id`.
    pub fn server(id: &ServerIdentity, seed: [u8; 32]) -> Result<TlsSession, String> {
        let mut rng = Some(Drbg::new(seed));
        let conn = with_rng(&mut rng, || UnbufferedServerConnection::new(id.config.clone())).map_err(|e| e.to_string())?;
        Ok(TlsSession {
            conn: Conn::Server(conn),
            incoming: Vec::new(),
            io: Io::default(),
            rng,
            provider: id.provider,
            seen: None,
            own_fingerprint: Some(id.fingerprint.clone()),
        })
    }

    /// Gives received ciphertext; rend the number of bytes taken (fewer when the session is
    /// full: give the rest later, after reading).
    pub fn feed(&mut self, data: &[u8]) -> usize {
        if self.io.error.is_some() || self.io.finished || self.io.plain_in.len() >= READ_LIMIT {
            return 0;
        }
        let k = data.len().min(INCOMING_LIMIT.saturating_sub(self.incoming.len()));
        self.incoming.extend_from_slice(&data[..k]);
        self.pump();
        k
    }

    /// The transport ended (no more ciphertext will come). Before the peer's `close_notify`, this
    /// is a truncation: an error.
    pub fn transport_eof(&mut self) {
        if !self.io.peer_closed && self.io.error.is_none() {
            self.io.error = Some(if self.io.ready {
                "tls: connection truncated (closed without close_notify)".into()
            } else {
                "tls: connection closed during the handshake".into()
            });
        }
    }

    /// Ciphertext to send (at most `max` bytes), removed from the session.
    pub fn take_outgoing(&mut self, max: usize) -> Vec<u8> {
        let k = max.min(self.io.outgoing.len());
        let out: Vec<u8> = self.io.outgoing.drain(..k).collect();
        if k > 0 {
            // room again: pending plaintext can be encrypted
            self.pump();
        }
        out
    }

    /// Queues plaintext; rend the number of bytes taken (fewer when the ciphertext not yet taken
    /// is over `OUTGOING_LIMIT`). Before the end of the handshake the data waits in the session.
    pub fn write(&mut self, data: &[u8]) -> Result<usize, String> {
        if let Some(e) = &self.io.error {
            return Err(e.clone());
        }
        if self.io.close_requested {
            return Err("tls: session closed".into());
        }
        let room = OUTGOING_LIMIT.saturating_sub(self.io.outgoing.len() + self.io.plain_out.len());
        let k = data.len().min(room);
        self.io.plain_out.extend(&data[..k]);
        self.pump();
        Ok(k)
    }

    /// Received plaintext (at most `max` bytes), removed from the session.
    pub fn read(&mut self, max: usize) -> Vec<u8> {
        let k = max.min(self.io.plain_in.len());
        self.io.plain_in.drain(..k).collect()
    }

    /// Asks for a clean close: `close_notify` is sent after the pending plaintext.
    pub fn close(&mut self) {
        self.io.close_requested = true;
        self.pump();
    }

    pub fn is_ready(&self) -> bool {
        self.io.ready
    }
    pub fn error(&self) -> Option<&str> {
        self.io.error.as_deref()
    }
    pub fn peer_closed(&self) -> bool {
        self.io.peer_closed && self.io.plain_in.is_empty()
    }

    /// State bits (`HANDSHAKING`, `READY`, …).
    pub fn state(&self) -> i64 {
        let io = &self.io;
        let mut bits = 0;
        if !io.ready && io.error.is_none() {
            bits |= HANDSHAKING;
        }
        if io.ready {
            bits |= READY;
        }
        if !io.plain_in.is_empty() {
            bits |= DATA;
        }
        if io.peer_closed && io.plain_in.is_empty() {
            bits |= PEER_CLOSED;
        }
        if io.error.is_some() {
            bits |= ERROR;
        }
        if !io.outgoing.is_empty() {
            bits |= OUTGOING;
        }
        if io.close_sent {
            bits |= CLOSED;
        }
        if io.error.is_none() && !io.peer_closed && !io.finished && self.incoming.len() < INCOMING_LIMIT && io.plain_in.len() < READ_LIMIT {
            bits |= WANTS_INPUT;
        }
        bits
    }

    /// Information: `fingerprint` (SHA-256 of the server's certificate: the peer's for a client,
    /// ours for a server), `version`, `suite`, `provider`, `role`, `error`. `None`: not known (yet).
    pub fn info(&self, key: &str) -> Option<String> {
        match key {
            "fingerprint" => match &self.seen {
                Some(s) => s.lock().unwrap().clone(),
                None => self.own_fingerprint.clone(),
            },
            "version" => {
                let v = match &self.conn {
                    Conn::Client(c) => c.protocol_version(),
                    Conn::Server(c) => c.protocol_version(),
                };
                v.map(|v| match v {
                    rustls::ProtocolVersion::TLSv1_3 => "TLSv1.3".to_string(),
                    rustls::ProtocolVersion::TLSv1_2 => "TLSv1.2".to_string(),
                    other => format!("{other:?}"),
                })
            }
            "suite" => {
                let s = match &self.conn {
                    Conn::Client(c) => c.negotiated_cipher_suite(),
                    Conn::Server(c) => c.negotiated_cipher_suite(),
                };
                s.and_then(|s| s.suite().as_str().map(|n| n.to_string()))
            }
            "provider" => Some(self.provider.name().to_string()),
            "role" => Some(match self.conn {
                Conn::Client(_) => "client".into(),
                Conn::Server(_) => "server".into(),
            }),
            "error" => self.io.error.clone(),
            _ => None,
        }
    }

    /// Drives the connection until it needs something from outside (more ciphertext, room).
    fn pump(&mut self) {
        let TlsSession {
            conn, incoming, io, rng, ..
        } = self;
        with_rng(rng, || {
            // a guard against a state machine that would not progress (never seen)
            for _ in 0..100_000 {
                if io.error.is_some() || io.finished {
                    break;
                }
                // the whole input every time: rustls keeps positions into it between calls
                let (discard, more) = match conn {
                    Conn::Client(c) => step(c.process_tls_records(&mut incoming[..]), io),
                    Conn::Server(c) => step(c.process_tls_records(&mut incoming[..]), io),
                };
                incoming.drain(..discard);
                if io.error.is_some() {
                    // the alert that rustls queued on the error goes to the peer: one call only,
                    // which returns that queued record first; a second one would deframe the
                    // faulty input again and queue a second alert (found by fuzzing)
                    match conn {
                        Conn::Client(c) => flush_alert(c.process_tls_records(&mut incoming[..]), io),
                        Conn::Server(c) => flush_alert(c.process_tls_records(&mut incoming[..]), io),
                    }
                    incoming.clear();
                    break;
                }
                if !more {
                    break;
                }
            }
        });
    }
}

/// Appends to `out` what `f` writes into a buffer of its required size.
fn append_with<E>(
    out: &mut Vec<u8>,
    guess: usize,
    mut f: impl FnMut(&mut [u8]) -> Result<usize, E>,
    size: impl Fn(&E) -> Option<usize>,
) -> Result<(), E> {
    let start = out.len();
    out.resize(start + guess, 0);
    match f(&mut out[start..]) {
        Ok(n) => {
            out.truncate(start + n);
            Ok(())
        }
        Err(e) => match size(&e) {
            Some(required) => {
                out.resize(start + required, 0);
                match f(&mut out[start..]) {
                    Ok(n) => {
                        out.truncate(start + n);
                        Ok(())
                    }
                    Err(e) => {
                        out.truncate(start);
                        Err(e)
                    }
                }
            }
            None => {
                out.truncate(start);
                Err(e)
            }
        },
    }
}

fn encode_size(e: &EncodeError) -> Option<usize> {
    match e {
        EncodeError::InsufficientSize(InsufficientSizeError { required_size }) => Some(*required_size),
        _ => None,
    }
}
fn encrypt_size(e: &EncryptError) -> Option<usize> {
    match e {
        EncryptError::InsufficientSize(InsufficientSizeError { required_size }) => Some(*required_size),
        _ => None,
    }
}

/// Encrypts pending plaintext (and the `close_notify` once asked) while there is room.
fn write_traffic<D>(w: &mut rustls::unbuffered::WriteTraffic<'_, D>, io: &mut Io) {
    while !io.plain_out.is_empty() && io.outgoing.len() < OUTGOING_LIMIT {
        let n = io.plain_out.len().min(WRITE_CHUNK);
        let chunk: Vec<u8> = io.plain_out.iter().take(n).copied().collect();
        match append_with(&mut io.outgoing, n + 512, |b| w.encrypt(&chunk, b), encrypt_size) {
            Ok(()) => {
                io.plain_out.drain(..n);
            }
            Err(e) => {
                io.error = Some(format!("tls: {e}"));
                return;
            }
        }
    }
    if io.close_requested && !io.close_sent && io.plain_out.is_empty() {
        match append_with(&mut io.outgoing, 64, |b| w.queue_close_notify(b), encrypt_size) {
            Ok(()) => io.close_sent = true,
            Err(e) => io.error = Some(format!("tls: {e}")),
        }
    }
}

/// One step of the state machine; rend (bytes to discard from the input, whether to go on).
fn step<D>(status: UnbufferedStatus<'_, '_, D>, io: &mut Io) -> (usize, bool) {
    let mut discard = status.discard;
    let state = match status.state {
        Ok(s) => s,
        Err(e) => {
            io.error = Some(e.to_string());
            return (discard, false);
        }
    };
    match state {
        ConnectionState::ReadTraffic(mut r) => {
            while let Some(rec) = r.next_record() {
                match rec {
                    Ok(rec) => {
                        discard += rec.discard;
                        io.plain_in.extend(rec.payload);
                    }
                    Err(e) => {
                        io.error = Some(e.to_string());
                        return (discard, false);
                    }
                }
            }
            (discard, true)
        }
        ConnectionState::PeerClosed => {
            io.peer_closed = true;
            (discard, true)
        }
        ConnectionState::Closed => {
            io.peer_closed = true;
            io.finished = true;
            (discard, false)
        }
        ConnectionState::EncodeTlsData(mut e) => {
            if let Err(err) = append_with(&mut io.outgoing, 4096, |b| e.encode(b), encode_size) {
                io.error = Some(format!("tls: {err}"));
                return (discard, false);
            }
            (discard, true)
        }
        ConnectionState::TransmitTlsData(mut t) => {
            // the ciphertext is in `outgoing`, in order: for the engine it is sent
            if let Some(mut w) = t.may_encrypt_app_data() {
                write_traffic(&mut w, io);
            }
            t.done();
            (discard, io.error.is_none())
        }
        ConnectionState::BlockedHandshake => (discard, false),
        ConnectionState::WriteTraffic(mut w) => {
            io.ready = true;
            write_traffic(&mut w, io);
            (discard, false)
        }
        ConnectionState::ReadEarlyData(_) => {
            io.error = Some("tls: unexpected early data".into());
            (discard, false)
        }
        _ => {
            io.error = Some("tls: unknown connection state".into());
            (discard, false)
        }
    }
}

/// After an error: encodes the alert rustls queued, if any; rend whether there was one.
fn flush_alert<D>(status: UnbufferedStatus<'_, '_, D>, io: &mut Io) {
    if let Ok(ConnectionState::EncodeTlsData(mut e)) = status.state {
        let _ = append_with(&mut io.outgoing, 64, |b| e.encode(b), encode_size);
    }
}

#[cfg(test)]
mod tests;
