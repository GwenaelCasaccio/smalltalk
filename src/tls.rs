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
pub mod trust;

pub use trust::{ClientAuth, Identity, ServerKey, Trust, chain_pem, normalize_pin, reason_of, spki_pin};
use trust::{ClientVerifier, Resolver, Seen, ServerVerifier, Slot};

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

// --- configurations
/// Protocol versions: `Strict` is TLS 1.3 only; `Compatible` adds TLS 1.2 (ECDHE + AEAD) where the
/// provider has it (`ring` on hosts; ours is TLS 1.3 only, so it stays strict).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Policy {
    #[default]
    Strict,
    Compatible,
}

impl Policy {
    pub fn parse(s: &str) -> Option<Policy> {
        match s {
            "strict" => Some(Policy::Strict),
            "compatible" => Some(Policy::Compatible),
            _ => None,
        }
    }
}

/// Protocol versions of a provider under a policy.
fn versions(kind: ProviderKind, policy: Policy) -> &'static [&'static rustls::SupportedProtocolVersion] {
    match (kind, policy) {
        #[cfg(feature = "native")]
        (ProviderKind::Ring, Policy::Compatible) => rustls::DEFAULT_VERSIONS,
        _ => TLS13_ONLY,
    }
}

static TLS13_ONLY: &[&rustls::SupportedProtocolVersion] = &[&rustls::version::TLS13];

/// At most this many ALPN names, each 1 to 255 bytes.
pub const ALPN_LIMIT: usize = 16;

/// ALPN names from a comma-separated list.
pub fn parse_alpn(list: &str) -> Result<Vec<Vec<u8>>, String> {
    let v: Vec<Vec<u8>> = list.split(',').filter(|x| !x.is_empty()).map(|x| x.as_bytes().to_vec()).collect();
    if v.is_empty() || v.len() > ALPN_LIMIT || v.iter().any(|x| x.len() > 255) {
        return Err("tls: bad ALPN list".into());
    }
    Ok(v)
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

/// What a server presents and asks: its certificates (by name: SNI), ALPN, client
/// certificates, policy; ready for `kind`'s provider. Sessions are made from it (`TlsSession::server`).
#[derive(Clone)]
pub struct ServerIdentity {
    pub keys: Vec<ServerKey>,
    pub alpn: Vec<Vec<u8>>,
    pub client_auth: ClientAuth,
    pub policy: Policy,
    /// the default certificate's fingerprint
    pub fingerprint: String,
    pub provider: ProviderKind,
    /// tests: a provider with fewer suites
    custom: Option<Arc<rustls::crypto::CryptoProvider>>,
}

/// The options of a server.
#[derive(Clone, Default)]
pub struct ServerOptions {
    /// certificates by name (`None`: the default, presented without SNI or for an unknown name)
    pub identities: Vec<(Option<String>, Arc<Identity>)>,
    pub alpn: Vec<Vec<u8>>,
    pub client_auth: ClientAuth,
    pub policy: Policy,
}

impl ServerIdentity {
    pub fn new(kind: ProviderKind, opts: &ServerOptions) -> Result<ServerIdentity, String> {
        let mut keys = Vec::new();
        for (name, id) in &opts.identities {
            keys.push(ServerKey {
                name: name.clone(),
                key: id.certified(kind)?,
                fingerprint: id.fingerprint.clone(),
                spki: id.spki.clone(),
            });
        }
        if keys.is_empty() {
            return Err("tls: a server needs an identity".into());
        }
        let fingerprint = keys.iter().find(|k| k.name.is_none()).unwrap_or(&keys[0]).fingerprint.clone();
        Ok(ServerIdentity {
            keys,
            alpn: opts.alpn.clone(),
            client_auth: opts.client_auth.clone(),
            policy: opts.policy,
            fingerprint,
            provider: kind,
            custom: None,
        })
    }

    fn config(&self, now: u64, seen: &Slot) -> Result<rustls::ServerConfig, String> {
        let provider = self.custom.clone().unwrap_or_else(|| self.provider.provider());
        let b = rustls::ServerConfig::builder_with_details(provider.clone(), Arc::new(FixedTime(now)))
            .with_protocol_versions(versions(self.provider, self.policy))
            .map_err(|e| e.to_string())?;
        let b = match &self.client_auth {
            ClientAuth::None => b.with_no_client_auth(),
            ClientAuth::Optional(t) | ClientAuth::Required(t) => {
                let mandatory = matches!(self.client_auth, ClientAuth::Required(_));
                b.with_client_cert_verifier(Arc::new(ClientVerifier::new(t.clone(), mandatory, provider, seen.clone())?))
            }
        };
        let mut c = b.with_cert_resolver(Arc::new(Resolver {
            keys: self.keys.clone(),
            seen: seen.clone(),
        }));
        c.alpn_protocols = self.alpn.clone();
        Ok(c)
    }
}

/// A server of one certificate chain and its key (the host's sockets, `MemNet`); `now` = seconds
/// since 1970 (the `Fs`'s clock).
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
    _now: u64,
) -> Result<ServerIdentity, String> {
    let id = Identity::new(certs, key)?;
    // the host's sockets keep their versions: TLS 1.2 too with ring
    let mut s = ServerIdentity::new(
        kind,
        &ServerOptions {
            identities: vec![(None, Arc::new(id))],
            policy: Policy::Compatible,
            ..ServerOptions::default()
        },
    )?;
    s.custom = Some(provider);
    Ok(s)
}

/// What a client checks and offers.
#[derive(Clone, Default)]
pub struct ClientOptions {
    /// The server's name: sent (SNI, unless it is an address or `sni` is false) and checked
    /// against the certificate when the trust has anchors.
    pub server_name: String,
    pub trust: Trust,
    pub alpn: Vec<Vec<u8>>,
    /// A client certificate, when the server asks for one.
    pub identity: Option<Arc<Identity>>,
    pub policy: Policy,
    pub no_sni: bool,
}

impl ClientOptions {
    /// The options of the host's sockets: a name and a pin (or first use).
    pub fn pinned(server_name: &str, pin: Option<&str>) -> ClientOptions {
        ClientOptions {
            server_name: server_name.to_string(),
            trust: Trust::pin_or_first_use(pin),
            policy: Policy::Compatible,
            ..ClientOptions::default()
        }
    }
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
    /// the word of `error` (`trust::REASONS`)
    reason: Option<&'static str>,
}

impl Io {
    fn fail(&mut self, e: &rustls::Error) {
        self.error = Some(e.to_string());
        self.reason = Some(reason_of(e, self.ready));
    }
    fn fail_text(&mut self, text: String, reason: &'static str) {
        self.error = Some(text);
        self.reason = Some(reason);
    }
}

/// One TLS session (client or server), driven by its caller; see the module's documentation.
pub struct TlsSession {
    conn: Conn,
    incoming: Vec<u8>,
    io: Io,
    rng: Option<Drbg>,
    provider: ProviderKind,
    /// what the verifiers and the certificate resolver saw
    seen: Slot,
    /// client: the name asked for
    server_name: Option<String>,
    /// server: the default certificate (fingerprint, SPKI pin), before the client chose one
    own_default: Option<(String, String)>,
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
        if !opts.trust.is_set() {
            return Err("tls: a client needs a trust (anchors, pins or first use)".into());
        }
        let seen: Slot = Arc::new(crate::sys::Mutex::new(Seen::default()));
        let verifier = ServerVerifier::new(opts.trust.clone(), provider.clone(), seen.clone())?;
        let b = rustls::ClientConfig::builder_with_details(provider, Arc::new(FixedTime(now)))
            .with_protocol_versions(versions(kind, opts.policy))
            .map_err(|e| e.to_string())?
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(verifier));
        let mut config = match &opts.identity {
            Some(id) => b
                .with_client_auth_cert(id.certs.clone(), id.key_clone())
                .map_err(|e| format!("key: {e}"))?,
            None => b.with_no_client_auth(),
        };
        config.alpn_protocols = opts.alpn.clone();
        config.enable_sni = !opts.no_sni;
        let name = ServerName::try_from(opts.server_name.clone()).map_err(|e| format!("tls: server name: {e}"))?;
        let mut rng = Some(Drbg::new(seed));
        let conn = with_rng(&mut rng, || UnbufferedClientConnection::new(Arc::new(config), name)).map_err(|e| e.to_string())?;
        let mut s = TlsSession {
            conn: Conn::Client(conn),
            incoming: Vec::new(),
            io: Io::default(),
            rng,
            provider: kind,
            seen,
            server_name: Some(opts.server_name.clone()),
            own_default: None,
        };
        s.pump();
        Ok(s)
    }

    /// A server session presenting `id`; `now` = seconds since 1970 (client certificates).
    pub fn server(id: &ServerIdentity, seed: [u8; 32], now: u64) -> Result<TlsSession, String> {
        let seen: Slot = Arc::new(crate::sys::Mutex::new(Seen::default()));
        let config = id.config(now, &seen)?;
        let mut rng = Some(Drbg::new(seed));
        let conn = with_rng(&mut rng, || UnbufferedServerConnection::new(Arc::new(config))).map_err(|e| e.to_string())?;
        Ok(TlsSession {
            conn: Conn::Server(conn),
            incoming: Vec::new(),
            io: Io::default(),
            rng,
            provider: id.provider,
            seen,
            server_name: None,
            own_default: id
                .keys
                .iter()
                .find(|k| k.name.is_none())
                .or(id.keys.first())
                .map(|k| (k.fingerprint.clone(), k.spki.clone())),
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
            let text = if self.io.ready {
                "tls: connection truncated (closed without close_notify)"
            } else {
                "tls: connection closed during the handshake"
            };
            self.io.fail_text(text.into(), "truncated");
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

    /// The certificates the peer presented (the server's for a client; a client certificate for
    /// a server), once the handshake verified them.
    fn peer_certs(&self) -> Option<&[CertificateDer<'static>]> {
        match &self.conn {
            Conn::Client(c) => c.peer_certificates(),
            Conn::Server(c) => c.peer_certificates(),
        }
    }

    fn is_client(&self) -> bool {
        matches!(self.conn, Conn::Client(_))
    }

    /// Information (`None`: not known, or not yet):
    /// - `fingerprint`, `spki`: SHA-256 of the server's certificate and public key (the peer's
    ///   for a client, even a refused one; ours for a server);
    /// - `peer-fingerprint`, `peer-spki`, `peer-chain` (PEM): the peer's certificate (a client's
    ///   for a server, when it presented one);
    /// - `version`, `suite`, `alpn`, `server-name` (the name asked for: SNI), `provider`, `role`,
    ///   `error`, `reason` (a word of `trust::REASONS`).
    pub fn info(&self, key: &str) -> Option<String> {
        let seen = self.seen.lock().unwrap();
        match key {
            "fingerprint" if self.is_client() => seen.peer_fingerprint.clone(),
            "spki" if self.is_client() => seen.peer_spki.clone(),
            "fingerprint" => seen.own.as_ref().or(self.own_default.as_ref()).map(|o| o.0.clone()),
            "spki" => seen.own.as_ref().or(self.own_default.as_ref()).map(|o| o.1.clone()),
            "peer-fingerprint" => match self.peer_certs().and_then(|c| c.first()) {
                Some(c) => Some(sha256_hex(c.as_ref())),
                None if self.is_client() => seen.peer_fingerprint.clone(),
                None => None,
            },
            "peer-spki" => match self.peer_certs().and_then(|c| c.first()) {
                Some(c) => spki_pin(c.as_ref()),
                None if self.is_client() => seen.peer_spki.clone(),
                None => None,
            },
            "peer-chain" => self.peer_certs().filter(|c| !c.is_empty()).map(chain_pem),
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
            "alpn" => {
                let a = match &self.conn {
                    Conn::Client(c) => c.alpn_protocol(),
                    Conn::Server(c) => c.alpn_protocol(),
                };
                a.map(|a| String::from_utf8_lossy(a).into_owned())
            }
            "server-name" => match &self.conn {
                Conn::Client(_) => self.server_name.clone(),
                Conn::Server(_) => seen.sni.clone(),
            },
            "provider" => Some(self.provider.name().to_string()),
            "role" => Some(if self.is_client() { "client".into() } else { "server".into() }),
            "error" => self.io.error.clone(),
            "reason" => self.io.reason.map(str::to_string),
            _ => None,
        }
    }

    /// The word of the failure (`trust::REASONS`), if the session failed.
    pub fn reason(&self) -> Option<&'static str> {
        self.io.reason
    }

    /// Drives the connection until it needs something from outside (more ciphertext, room).
    fn pump(&mut self) {
        let TlsSession {
            conn,
            incoming,
            io,
            rng,
            seen,
            ..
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
                    // the records rustls queued before and on the error (a handshake message
                    // already made, then the alert) go to the peer: one call per queued record,
                    // and no call once the queue is empty, which would deframe the faulty input
                    // again and queue a second alert (found by fuzzing)
                    for _ in 0..8 {
                        let more = match conn {
                            Conn::Client(c) if c.wants_write() => flush_alert(c.process_tls_records(&mut incoming[..]), io),
                            Conn::Server(c) if c.wants_write() => flush_alert(c.process_tls_records(&mut incoming[..]), io),
                            _ => false,
                        };
                        if !more {
                            break;
                        }
                    }
                    incoming.clear();
                    if let Some(r) = seen.lock().unwrap().reason {
                        io.reason = Some(r);
                    }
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
                io.fail_text(format!("tls: {e}"), "protocolError");
                return;
            }
        }
    }
    if io.close_requested && !io.close_sent && io.plain_out.is_empty() {
        match append_with(&mut io.outgoing, 64, |b| w.queue_close_notify(b), encrypt_size) {
            Ok(()) => io.close_sent = true,
            Err(e) => io.fail_text(format!("tls: {e}"), "protocolError"),
        }
    }
}

/// One step of the state machine; rend (bytes to discard from the input, whether to go on).
fn step<D>(status: UnbufferedStatus<'_, '_, D>, io: &mut Io) -> (usize, bool) {
    let mut discard = status.discard;
    let state = match status.state {
        Ok(s) => s,
        Err(e) => {
            io.fail(&e);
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
                        io.fail(&e);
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
                io.fail_text(format!("tls: {err}"), "protocolError");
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
            io.fail_text("tls: unexpected early data".into(), "protocolError");
            (discard, false)
        }
        _ => {
            io.fail_text("tls: unknown connection state".into(), "protocolError");
            (discard, false)
        }
    }
}

/// After an error: encodes a record rustls queued, if any; rend whether there was one.
fn flush_alert<D>(status: UnbufferedStatus<'_, '_, D>, io: &mut Io) -> bool {
    match status.state {
        Ok(ConnectionState::EncodeTlsData(mut e)) => append_with(&mut io.outgoing, 64, |b| e.encode(b), encode_size).is_ok(),
        Ok(ConnectionState::TransmitTlsData(t)) => {
            t.done();
            true
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests;
