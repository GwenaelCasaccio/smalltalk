//! Réseau des `Fs` : sockets TCP, en clair ou TLS (rustls), sans jamais bloquer la VM. Chaque
//! connexion a son thread (boucle `poll` sur la socket et un tube de réveil) ; les données reçues
//! sont mises en mémoire (au plus `READ_LIMIT` octets non lus : au-delà, la lecture attend), celles
//! à envoyer sont mises en file ; chaque événement (connexion, données, fin, erreur, connexion
//! entrante) lève `JOBS_VECTOR` par le `Notifier` de la VM. TLS : le serveur présente un certificat
//! (souvent auto-signé, `cert_gen`) ; le client vérifie la signature du serveur et **épingle**
//! l'empreinte SHA-256 de son certificat (`pin=…` ; sans épingle, l'empreinte vue est rendue par
//! `info … fingerprint` : à l'appelant de la retenir, comme SSH). `MemNet` : réseau simulé,
//! déterministe, pour `MemFs`. Fonctions cryptographiques (`crypto`) : SHA-256, aléa, PBKDF2.

use crate::sys::prelude::*;

use alloc::collections::{BTreeMap, VecDeque};

use crate::fs::{EACCES, EAGAIN, EBADF, EBADMSG, EFBIG, EINVAL, EMFILE, ENOENT, EPIPE, ESPIPE, JOBS_VECTOR, Notifier};

/// Bits de `NET_STATE`.
pub const CONNECTED: i64 = 1;
pub const DATA: i64 = 2;
/// Le pair a fermé et toutes ses données ont été lues.
pub const EOF: i64 = 4;
pub const ERROR: i64 = 8;
pub const CONNECTING: i64 = 16;
/// Serveur : une connexion attend `NET_ACCEPT`.
pub const PENDING: i64 = 32;
/// Octets reçus et non lus au-delà desquels la lecture du réseau attend.
pub const READ_LIMIT: usize = 1 << 20;

/// Descriptor handles open at once in one `Fs` (op `FD`).
pub const FD_MAX_HANDLES: usize = 1024;
/// Descriptors attached to one `send` (libwayland's limit per message).
pub const FD_MAX_SEND: usize = 28;
/// Received descriptors waiting on one socket; more makes the connection fail.
pub const FD_MAX_QUEUED: usize = 1024;
/// Largest shared memory created or resized (`memfd`, `resize`).
pub const FD_MAX_MEMORY: u64 = 1 << 30;
/// Largest `read` (rows × bytes per row).
pub const FD_MAX_READ: u64 = 16 << 20;
/// bytes a simulated pipe holds (`MemFs`; a real one holds what the kernel gives it)
pub const FD_PIPE_CAPACITY: usize = 65536;
/// bytes written to a pipe in one `pwrite` (a real pipe takes `PIPE_BUF` at once without blocking
/// once it says it is writable)
pub const FD_PIPE_WRITE: usize = 4096;

type R = (i64, Vec<u8>);

fn data(b: Vec<u8>) -> R {
    (b.len() as i64, b)
}
fn err(code: i64) -> R {
    (-code, Vec::new())
}
fn fail(msg: &str) -> R {
    (-EINVAL, msg.as_bytes().to_vec())
}

pub fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}
fn unhex(s: &str) -> Option<Vec<u8>> {
    if !s.len().is_multiple_of(2) {
        return None;
    }
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).ok()).collect()
}
pub fn sha256_hex(b: &[u8]) -> String {
    hex(&crate::sha256::digest(b))
}

/// Options `mot` ou `clé=valeur` séparées par des blancs.
fn option<'a>(opts: &'a str, key: &str) -> Option<&'a str> {
    opts.split_whitespace().find_map(|o| {
        if o == key {
            Some("")
        } else {
            o.strip_prefix(key).and_then(|r| r.strip_prefix('='))
        }
    })
}

/// Socket Unix : `unix:CHEMIN` → le chemin (non vide).
fn unix_path(addr: &str) -> Option<&str> {
    addr.strip_prefix("unix:").filter(|p| !p.is_empty())
}

/// `rendezvous:SALLE` (réseau simulé et relais de la page) → la salle (1 à 128 octets).
pub fn rendezvous_room(addr: &str) -> Option<&str> {
    addr.strip_prefix("rendezvous:").filter(|r| !r.is_empty() && r.len() <= 128)
}

/// `hôte:port` (IPv6 entre crochets) → (hôte, port).
fn split_addr(addr: &str) -> Option<(String, u16)> {
    let i = addr.rfind(':')?;
    let host = addr[..i].trim_start_matches('[').trim_end_matches(']');
    Some((host.to_string(), addr[i + 1..].parse().ok()?))
}

// --- vrai réseau (sockets, TLS, fils) : feature `native`
#[cfg(feature = "native")]
#[path = "net_real.rs"]
mod real;
#[cfg(feature = "native")]
pub use real::*;

// --- cryptographie (CRYPTO) : `sha256` (données), `random N`, `pbkdf2 ITÉRATIONS SEL-HEX` (mot de
// passe en données) ; résultats en hexadécimal
pub fn crypto(cmd: &str, b: &[u8], random: &mut dyn FnMut(&mut [u8])) -> R {
    let mut it = cmd.split_whitespace();
    match it.next() {
        Some("sha256") => data(sha256_hex(b).into_bytes()),
        Some("random") => {
            let Some(n) = it.next().and_then(|x| x.parse::<usize>().ok()).filter(|&n| n > 0 && n <= 1024) else {
                return err(EINVAL);
            };
            let mut out = vec![0u8; n];
            random(&mut out);
            data(hex(&out).into_bytes())
        }
        Some("pbkdf2") => {
            let iters = it.next().and_then(|x| x.parse::<u32>().ok()).filter(|&n| n > 0);
            let salt = it.next().and_then(unhex);
            let (Some(iters), Some(salt)) = (iters, salt) else {
                return err(EINVAL);
            };
            data(hex(&crate::sha256::pbkdf2(b, &salt, iters)).into_bytes())
        }
        // `seal CLÉ-HEX` : nonce tiré ici (12 octets) suivi du chiffré et de l'étiquette (ChaCha20-
        // Poly1305) ; `open CLÉ-HEX` : le clair, EBADMSG si l'étiquette ne correspond pas (octets bruts)
        Some(c @ ("seal" | "open")) => {
            let Some(key) = it.next().and_then(unhex).and_then(|k| <[u8; crate::aead::KEY]>::try_from(k).ok()) else {
                return err(EINVAL);
            };
            if it.next().is_some() {
                return err(EINVAL);
            }
            if c == "seal" {
                let mut nonce = [0u8; crate::aead::NONCE];
                random(&mut nonce);
                let mut out = nonce.to_vec();
                out.extend(crate::aead::seal(&key, &nonce, b"", b));
                return data(out);
            }
            let Some((nonce, sealed)) = b.split_first_chunk::<{ crate::aead::NONCE }>() else {
                return err(EBADMSG);
            };
            match crate::aead::open(&key, nonce, b"", sealed) {
                Some(p) => data(p),
                None => err(EBADMSG),
            }
        }
        _ => err(EINVAL),
    }
}

// --- simulated network (MemFs): deterministic, no thread; a connection to a port without a server
// is refused. TLS is the real engine (`tls.rs`) with the pure-Rust provider: the client and the
// server sessions of a connection exchange their ciphertext synchronously (`pump`), with
// randomness from a seeded source (`tls_seed`) and the time of `MemFs`. A server without a
// certificate (`tls` alone) presents a deterministic one derived from its address
// (`identity_of`); `TLS_CERT` writes real deterministic certificates (`MemFs`).
#[derive(Default)]
struct MemSock {
    inbound: Vec<u8>,
    peer: Option<u64>,
    peer_eof: bool,
    connected: bool,
    error: Option<String>,
    fingerprint: Option<String>,
    port: u16,
    tls: Option<Box<crate::tls::TlsSession>>,
    /// a Unix socket (descriptors may be passed)
    unix: bool,
    /// descriptors received and not yet taken (`FD recv`): simulated memory objects
    in_fds: VecDeque<u64>,
}

/// Simulated shared memory (`FD memfd`): bytes past `data` up to `size` read as zeros, so a large
/// memory costs only what was written.
struct MemShm {
    data: Vec<u8>,
    size: u64,
    /// handles and queued descriptors that refer to it
    refs: usize,
    /// an end of a pipe (`FD pipe`): the pipe, and whether it is the end that writes
    pipe: Option<(u64, bool)>,
}

/// Simulated pipe (`FD pipe`): its bytes, and how many objects of each end are still referred to.
#[derive(Default)]
struct MemPipe {
    buf: VecDeque<u8>,
    readers: usize,
    writers: usize,
}

#[derive(Default)]
struct MemListener {
    /// le port (TCP), ou `unix:CHEMIN`
    key: String,
    port: u16,
    pending: VecDeque<u64>,
    identity: Option<crate::tls::ServerIdentity>,
}

#[derive(Default)]
pub struct MemNet {
    socks: BTreeMap<u64, MemSock>,
    listeners: BTreeMap<u64, MemListener>,
    /// `rendezvous:SALLE` : la connexion qui attend son pair dans chaque salle
    rendezvous: BTreeMap<String, u64>,
    next: u64,
    notifier: Notifier,
    counter: u64,
    /// seeds of the TLS sessions (apart from `counter`: TLS does not move `CRYPTO random`)
    tls_counter: u64,
    /// `MemFs`'s wall clock (seconds since 1970), for the TLS sessions
    pub(crate) now: u64,
    /// simulated memory objects, by number
    shm: BTreeMap<u64, MemShm>,
    next_shm: u64,
    pipes: BTreeMap<u64, MemPipe>,
    /// descriptor handles (`FD`): (memory object, writable)
    handles: BTreeMap<u64, (u64, bool)>,
    next_handle: u64,
}

/// Validity of the certificates `MemFs` makes (as `rcgen`'s defaults: 1975 to 4096).
pub const MEM_CERT_FROM: u64 = 157_766_400;
pub const MEM_CERT_TO: u64 = 67_043_865_600;

impl MemNet {
    pub fn set_notifier(&mut self, n: Notifier) {
        self.notifier = n;
    }
    /// clé d'un point d'écoute : le port (TCP), ou `unix:CHEMIN` (port 0)
    fn endpoint(addr: &str) -> Option<(String, u16)> {
        match unix_path(addr) {
            Some(path) => Some((format!("unix:{path}"), 0)),
            None => split_addr(addr).map(|(_, port)| (port.to_string(), port)),
        }
    }
    /// The certificate and key of a `tls` server without `cert=` at `key` (its port, or
    /// `unix:PATH`): deterministic, for `localhost`.
    pub fn identity_of(key: &str) -> (Vec<u8>, Vec<u8>) {
        let seed = crate::sha256::digest(format!("memfs:{key}").as_bytes());
        crate::tls::cert::self_signed(&["localhost", "127.0.0.1"], &seed, MEM_CERT_FROM, MEM_CERT_TO).expect("fixed names")
    }
    /// Fingerprint of the certificate of a `tls` server without `cert=` on `port`.
    pub fn fingerprint_of(port: u16) -> String {
        sha256_hex(&Self::identity_of(&port.to_string()).0)
    }
    fn next_id(&mut self) -> u64 {
        self.next += 1;
        self.next
    }
    /// Seed of the next TLS session (deterministic).
    fn tls_seed(&mut self) -> [u8; 32] {
        self.tls_counter += 1;
        crate::sha256::digest(format!("memnet-tls:{}", self.tls_counter).as_bytes())
    }
    pub fn listen(&mut self, addr: &str, opts: &str) -> R {
        self.listen_with(addr, opts, None)
    }
    /// `listen`, with the contents of the `cert=` and `key=` files (PEM) when `MemFs` read them.
    pub fn listen_with(&mut self, addr: &str, opts: &str, pem: Option<(&[u8], &[u8])>) -> R {
        let Some((key, port)) = Self::endpoint(addr) else {
            return fail("address must be host:port or unix:PATH");
        };
        if self.listeners.values().any(|l| l.key == key) {
            return (-98, b"address in use".to_vec());
        }
        let identity = if option(opts, "tls").is_some() {
            let parsed = match pem {
                Some((c, k)) => crate::tls::parse_pem(c, k),
                None => {
                    let (c, k) = Self::identity_of(&key);
                    Ok((
                        vec![rustls::pki_types::CertificateDer::from(c)],
                        rustls::pki_types::PrivateKeyDer::Pkcs8(k.into()),
                    ))
                }
            };
            match parsed.and_then(|(c, k)| crate::tls::server_identity(crate::tls::ProviderKind::Rust, c, k, self.now)) {
                Ok(id) => Some(id),
                Err(e) => return fail(&e),
            }
        } else {
            None
        };
        let id = self.next_id();
        self.listeners.insert(
            id,
            MemListener {
                key,
                port,
                pending: VecDeque::new(),
                identity,
            },
        );
        (id as i64, Vec::new())
    }
    pub fn accept(&mut self, id: u64) -> R {
        let Some(l) = self.listeners.get_mut(&id) else { return err(ENOENT) };
        l.pending.pop_front().map_or_else(|| err(EAGAIN), |s| (s as i64, Vec::new()))
    }
    pub fn connect(&mut self, addr: &str, opts: &str) -> R {
        if let Some(room) = rendezvous_room(addr) {
            return self.connect_rendezvous(room.to_string());
        }
        let Some((key, port)) = Self::endpoint(addr) else {
            return fail("address must be host:port or unix:PATH");
        };
        let c = self.next_id();
        let lid = self.listeners.iter().find(|(_, l)| l.key == key).map(|(k, _)| *k);
        let unix = key.starts_with("unix:");
        let mut sock = MemSock {
            port,
            unix,
            ..Default::default()
        };
        let mut tags = vec![crate::fs::sock_tag(c)];
        match lid {
            None => sock.error = Some("connection refused".into()),
            Some(lid) => {
                let tls = option(opts, "tls").is_some();
                if tls && self.listeners[&lid].identity.is_none() {
                    sock.error = Some("tls handshake failed (server is not tls)".into());
                } else {
                    let host = split_addr(addr).map_or_else(|| "localhost".to_string(), |(h, _)| h);
                    let client = if tls {
                        let o = crate::tls::ClientOptions::pinned(&host, option(opts, "pin"));
                        let seed = self.tls_seed();
                        match crate::tls::TlsSession::client(crate::tls::ProviderKind::Rust, &o, seed, self.now) {
                            Ok(t) => Some(Box::new(t)),
                            Err(e) => {
                                sock.error = Some(e);
                                None
                            }
                        }
                    } else {
                        None
                    };
                    let server = match &self.listeners[&lid].identity {
                        Some(identity) if sock.error.is_none() => {
                            let identity = identity.clone();
                            let seed = self.tls_seed();
                            match crate::tls::TlsSession::server(&identity, seed, self.now) {
                                Ok(t) => Some(Box::new(t)),
                                Err(e) => {
                                    sock.error = Some(e);
                                    None
                                }
                            }
                        }
                        _ => None,
                    };
                    if sock.error.is_none() {
                        let s = self.next_id();
                        sock.connected = server.is_none() && client.is_none();
                        sock.peer = Some(s);
                        sock.tls = client;
                        let srv = MemSock {
                            connected: server.is_none(),
                            peer: Some(c),
                            port,
                            unix,
                            fingerprint: server.as_ref().and_then(|t| t.info("fingerprint")),
                            tls: server,
                            ..Default::default()
                        };
                        self.socks.insert(s, srv);
                        self.socks.insert(c, sock);
                        // the handshake runs now: both sides are connected, or the client failed
                        self.pump(c);
                        let failed = self.socks[&c].error.is_some();
                        if failed {
                            // as a real server whose handshake failed: never accepted
                            self.socks.remove(&s);
                            if let Some(cs) = self.socks.get_mut(&c) {
                                cs.peer = None;
                            }
                        } else {
                            self.listeners.get_mut(&lid).unwrap().pending.push_back(s);
                        }
                        tags.push(crate::fs::sock_tag(lid));
                        self.notifier.notify_tags(&tags);
                        return (c as i64, Vec::new());
                    }
                }
            }
        }
        self.socks.insert(c, sock);
        tags.extend(lid.map(crate::fs::sock_tag));
        self.notifier.notify_tags(&tags);
        (c as i64, Vec::new())
    }
    /// Moves TLS records between the sessions of `id` and its peer until neither has anything to
    /// send; deciphered data goes to each side's `inbound`. A side without a session gets the
    /// other's ciphertext as data (a clear client talking to a TLS server, and back).
    fn pump(&mut self, id: u64) {
        let Some(p) = self.socks.get(&id).and_then(|s| s.peer) else {
            return;
        };
        let (Some(mut a), Some(mut b)) = (self.socks.remove(&id), self.socks.remove(&p)) else {
            return;
        };
        for _ in 0..10_000 {
            let ab = transfer(&mut a, &mut b);
            let ba = transfer(&mut b, &mut a);
            if !ab && !ba {
                break;
            }
        }
        for x in [&mut a, &mut b] {
            if let Some(t) = &mut x.tls {
                x.inbound.extend(t.read(usize::MAX));
                if let Some(e) = t.error() {
                    if x.error.is_none() {
                        x.error = Some(e.to_string());
                    }
                } else if t.is_ready() && !x.connected {
                    x.connected = true;
                    x.fingerprint = t.info("fingerprint");
                }
                if t.peer_closed() {
                    x.peer_eof = true;
                }
            }
        }
        self.socks.insert(id, a);
        self.socks.insert(p, b);
    }
    /// Rendez-vous (comme le relais de la page, `wasm/relay.mjs`) : la première connexion d'une
    /// salle attend, la deuxième la rejoint ; les deux sont alors connectées l'une à l'autre et la
    /// salle est libre pour la paire suivante.
    fn connect_rendezvous(&mut self, room: String) -> R {
        let c = self.next_id();
        let mut sock = MemSock::default();
        let mut tags = vec![crate::fs::sock_tag(c)];
        match self.rendezvous.remove(&room) {
            Some(w) if self.socks.contains_key(&w) => {
                sock.connected = true;
                sock.peer = Some(w);
                let other = self.socks.get_mut(&w).unwrap();
                other.connected = true;
                other.peer = Some(c);
                tags.push(crate::fs::sock_tag(w));
            }
            _ => {
                self.rendezvous.insert(room, c);
            }
        }
        self.socks.insert(c, sock);
        self.notifier.notify_tags(&tags);
        (c as i64, Vec::new())
    }
    pub fn write(&mut self, id: u64, b: &[u8]) -> R {
        let Some(s) = self.socks.get_mut(&id) else { return err(ENOENT) };
        if s.error.is_some() || !s.connected {
            return err(EPIPE);
        }
        let Some(p) = s.peer else { return err(EPIPE) };
        if s.tls.is_some() {
            // the simulated transport has no limit: the engine takes everything, pump by pump
            let mut off = 0;
            while off < b.len() {
                let Some(t) = self.socks.get_mut(&id).and_then(|s| s.tls.as_mut()) else {
                    break;
                };
                match t.write(&b[off..]) {
                    Ok(k) => off += k,
                    Err(_) => return err(EPIPE),
                }
                self.pump(id);
                if self.socks.get(&id).is_some_and(|s| s.error.is_some()) {
                    return err(EPIPE);
                }
            }
        } else {
            match self.socks.get_mut(&p) {
                Some(peer) => match &mut peer.tls {
                    // clear bytes to a TLS server: its session reads them as records
                    Some(_) => {
                        let Some(peer) = self.socks.get_mut(&p) else { return err(EPIPE) };
                        let t = peer.tls.as_mut().unwrap();
                        let mut off = 0;
                        while off < b.len() {
                            let k = t.feed(&b[off..]);
                            peer.inbound.extend(t.read(usize::MAX));
                            if k == 0 {
                                break;
                            }
                            off += k;
                        }
                        if let Some(e) = t.error() {
                            peer.error.get_or_insert_with(|| e.to_string());
                        }
                        self.pump(p);
                    }
                    None => peer.inbound.extend_from_slice(b),
                },
                None => return err(EPIPE),
            }
        }
        self.notifier.notify_tags(&[crate::fs::sock_tag(p)]);
        (b.len() as i64, Vec::new())
    }
    pub fn read(&mut self, id: u64, max: usize) -> R {
        let Some(s) = self.socks.get_mut(&id) else { return err(ENOENT) };
        let k = max.min(s.inbound.len());
        data(s.inbound.drain(..k).collect())
    }
    pub fn state(&self, id: u64) -> R {
        if let Some(l) = self.listeners.get(&id) {
            return (if l.pending.is_empty() { 0 } else { PENDING }, Vec::new());
        }
        let Some(s) = self.socks.get(&id) else { return err(ENOENT) };
        let mut bits = 0;
        if s.connected {
            bits |= CONNECTED;
        }
        if !s.inbound.is_empty() {
            bits |= DATA;
        }
        if s.inbound.is_empty() && s.peer_eof {
            bits |= EOF;
        }
        if s.error.is_some() {
            bits |= ERROR;
        }
        (bits, Vec::new())
    }
    pub fn close(&mut self, id: u64) -> R {
        if self.listeners.remove(&id).is_some() {
            return (0, Vec::new());
        }
        if let Some(t) = self.socks.get_mut(&id).and_then(|s| s.tls.as_mut()) {
            // close_notify to the peer first
            t.close();
            self.pump(id);
        }
        let Some(s) = self.socks.remove(&id) else { return err(ENOENT) };
        s.in_fds.iter().for_each(|&o| self.shm_release(o));
        self.rendezvous.retain(|_, w| *w != id);
        if let Some(p) = s.peer
            && let Some(peer) = self.socks.get_mut(&p)
        {
            peer.peer_eof = true;
            peer.peer = None;
            if let Some(t) = &mut peer.tls {
                // a peer gone without close_notify (or before the end of the handshake)
                t.transport_eof();
                if let Some(e) = t.error()
                    && peer.error.is_none()
                    && !peer.connected
                {
                    peer.error = Some(e.to_string());
                }
            }
        }
        let tags: Vec<u64> = s.peer.map(crate::fs::sock_tag).into_iter().collect();
        self.notifier.notify_tags(&tags);
        (0, Vec::new())
    }
    pub fn info(&self, id: u64, key: &str) -> R {
        if let Some(l) = self.listeners.get(&id) {
            return match key {
                "local" if l.key.starts_with("unix:") => data(l.key.clone().into_bytes()),
                "local" => data(format!("127.0.0.1:{}", l.port).into_bytes()),
                "fingerprint" => l
                    .identity
                    .as_ref()
                    .map_or_else(|| err(ENOENT), |i| data(i.fingerprint.clone().into_bytes())),
                _ => err(ENOENT),
            };
        }
        let Some(s) = self.socks.get(&id) else { return err(ENOENT) };
        let v = match key {
            "peer" => Some(format!("127.0.0.1:{}", s.port)),
            "local" => Some(format!("127.0.0.1:{}", 40000 + id)),
            "error" => s.error.clone(),
            "fingerprint" => s.fingerprint.clone(),
            "tls-version" => s.tls.as_ref().and_then(|t| t.info("version")),
            "tls-suite" => s.tls.as_ref().and_then(|t| t.info("suite")),
            "tls-provider" => s.tls.as_ref().and_then(|t| t.info("provider")),
            _ => return err(EINVAL),
        };
        v.map_or_else(|| err(ENOENT), |s| data(s.into_bytes()))
    }
    /// Aléa déterministe (tests) : SHA-256 d'un compteur.
    pub fn random(&mut self, out: &mut [u8]) {
        let mut i = 0;
        while i < out.len() {
            self.counter += 1;
            let d = crate::sha256::digest(&self.counter.to_le_bytes());
            for &b in d.iter() {
                if i < out.len() {
                    out[i] = b;
                    i += 1;
                }
            }
        }
    }
}

/// Moves `x`'s pending ciphertext to `y` (its session, or its data without one); rend whether
/// anything moved.
fn transfer(x: &mut MemSock, y: &mut MemSock) -> bool {
    let Some(t) = x.tls.as_mut() else { return false };
    let out = t.take_outgoing(usize::MAX);
    if out.is_empty() {
        return false;
    }
    match y.tls.as_mut() {
        Some(u) => {
            let mut off = 0;
            while off < out.len() {
                let k = u.feed(&out[off..]);
                y.inbound.extend(u.read(usize::MAX));
                if k == 0 {
                    break;
                }
                off += k;
            }
        }
        None => y.inbound.extend(out),
    }
    true
}

/// Opérations communes aux réseaux réel et simulé (`fs::net_call`).
pub trait NetOps {
    fn listen(&mut self, addr: &str, opts: &str) -> R;
    fn accept(&mut self, id: u64) -> R;
    fn connect(&mut self, addr: &str, opts: &str) -> R;
    fn write(&mut self, id: u64, b: &[u8]) -> R;
    fn read(&mut self, id: u64, max: usize) -> R;
    fn state(&self, id: u64) -> R;
    fn close(&mut self, id: u64) -> R;
    fn info(&self, id: u64, key: &str) -> R;
}

macro_rules! net_ops {
    ($t:ty) => {
        impl NetOps for $t {
            fn listen(&mut self, addr: &str, opts: &str) -> R {
                <$t>::listen(self, addr, opts)
            }
            fn accept(&mut self, id: u64) -> R {
                <$t>::accept(self, id)
            }
            fn connect(&mut self, addr: &str, opts: &str) -> R {
                <$t>::connect(self, addr, opts)
            }
            fn write(&mut self, id: u64, b: &[u8]) -> R {
                <$t>::write(self, id, b)
            }
            fn read(&mut self, id: u64, max: usize) -> R {
                <$t>::read(self, id, max)
            }
            fn state(&self, id: u64) -> R {
                <$t>::state(self, id)
            }
            fn close(&mut self, id: u64) -> R {
                <$t>::close(self, id)
            }
            fn info(&self, id: u64, key: &str) -> R {
                <$t>::info(self, id, key)
            }
        }
    };
}
#[cfg(feature = "native")]
net_ops!(Net);
net_ops!(MemNet);

// --- descriptors passed over Unix sockets and shared memory (`fs::FD`, epic #616)

/// Handle operations of `fs::FD`, for the real network (`RealFs`) and the simulated one (`MemFs`).
pub trait FdOps {
    /// next descriptor received on socket `sock`, as a new handle
    fn fd_recv(&mut self, sock: u64) -> R;
    /// descriptors waiting on socket `sock`
    fn fd_count(&self, sock: u64) -> R;
    /// `b` queued on `sock` with duplicates of `handles` attached to its first byte
    fn fd_send(&mut self, sock: u64, handles: &[u64], b: &[u8]) -> R;
    /// new writable shared memory of `size` bytes
    fn fd_memfd(&mut self, size: u64) -> R;
    fn fd_size(&self, h: u64) -> R;
    /// `KIND SIZE rw|ro`
    fn fd_info(&self, h: u64) -> R;
    /// `rows` rows of `n` bytes at `off`, `off + stride`…, concatenated; stops at the end of the memory
    fn fd_read(&self, h: u64, off: u64, n: u64, stride: u64, rows: u64) -> R;
    fn fd_write(&mut self, h: u64, off: u64, b: &[u8]) -> R;
    fn fd_resize(&mut self, h: u64, size: u64) -> R;
    fn fd_close(&mut self, h: u64) -> R;
    /// a new pipe: the read end as the status, the write end's handle as the result
    fn fd_pipe(&mut self) -> R;
    /// at most `max` bytes waiting in a pipe (status 0 and no bytes: the writers are gone; `EAGAIN`:
    /// nothing yet); never blocks
    fn fd_pread(&mut self, h: u64, max: u64) -> R;
    /// a prefix of `b` written to a pipe (at most `FD_PIPE_WRITE`; `EAGAIN`: full; `EPIPE`: no
    /// reader); never blocks
    fn fd_pwrite(&mut self, h: u64, b: &[u8]) -> R;
}

/// Op `fs::FD`: `cmd` is the command (see its documentation), `b` the bytes of `send` and `write`.
pub fn fd_call(ops: &mut dyn FdOps, cmd: &str, b: &[u8]) -> R {
    let mut words = cmd.split_whitespace();
    let verb = words.next().unwrap_or("");
    let nums: Option<Vec<u64>> = words.map(|w| w.parse::<u64>().ok()).collect();
    let Some(nums) = nums else { return err(EINVAL) };
    match (verb, nums.as_slice()) {
        ("recv", &[s]) => ops.fd_recv(s),
        ("count", &[s]) => ops.fd_count(s),
        ("send", [s, hs @ ..]) => {
            if hs.len() > FD_MAX_SEND || b.is_empty() {
                return err(EINVAL);
            }
            ops.fd_send(*s, hs, b)
        }
        ("memfd", &[n]) if n > FD_MAX_MEMORY => err(EFBIG),
        ("memfd", &[n]) => ops.fd_memfd(n),
        ("size", &[h]) => ops.fd_size(h),
        ("info", &[h]) => ops.fd_info(h),
        ("read", &[h, off, n]) => checked_read(ops, h, off, n, n, 1),
        ("read", &[h, off, n, stride, rows]) => checked_read(ops, h, off, n, stride, rows),
        ("write", &[h, off]) => ops.fd_write(h, off, b),
        ("resize", &[_, n]) if n > FD_MAX_MEMORY => err(EFBIG),
        ("resize", &[h, n]) => ops.fd_resize(h, n),
        ("close", &[h]) => ops.fd_close(h),
        ("pipe", &[]) => ops.fd_pipe(),
        ("pread", &[_, n]) if n > FD_MAX_READ => err(EINVAL),
        ("pread", &[h, n]) => ops.fd_pread(h, n),
        ("pwrite", &[h]) => ops.fd_pwrite(h, &b[..b.len().min(FD_PIPE_WRITE)]),
        _ => err(EINVAL),
    }
}

/// A `read` whose total size and positions fit the limits: rows that overlap are allowed (a stride
/// smaller than a row), positions must not overflow.
fn checked_read(ops: &dyn FdOps, h: u64, off: u64, n: u64, stride: u64, rows: u64) -> R {
    let total = n.checked_mul(rows);
    let last = rows
        .checked_sub(1)
        .map_or(Some(off), |r| stride.checked_mul(r).and_then(|d| d.checked_add(off)));
    match (total, last.and_then(|l| l.checked_add(n))) {
        (Some(t), Some(_)) if t <= FD_MAX_READ => ops.fd_read(h, off, n, stride, rows),
        _ => err(EINVAL),
    }
}

impl MemNet {
    fn shm_release(&mut self, o: u64) {
        if let Some(m) = self.shm.get_mut(&o) {
            m.refs -= 1;
            // the last reference of a pipe's end: one end fewer
            if m.refs == 0
                && let Some((p, w)) = self.shm.remove(&o).and_then(|m| m.pipe)
                && let Some(x) = self.pipes.get_mut(&p)
            {
                if w {
                    x.writers -= 1;
                } else {
                    x.readers -= 1;
                }
                if x.readers == 0 && x.writers == 0 {
                    self.pipes.remove(&p);
                }
            }
        }
    }
    fn new_object(&mut self, pipe: Option<(u64, bool)>) -> u64 {
        self.next_shm += 1;
        self.shm.insert(
            self.next_shm,
            MemShm {
                data: Vec::new(),
                size: 0,
                refs: 0,
                pipe,
            },
        );
        self.next_shm
    }
    /// the pipe of handle `h`, if it is the end `write`
    fn pipe_end(&mut self, h: u64, write: bool) -> Result<&mut MemPipe, R> {
        let &(o, _) = self.handles.get(&h).ok_or_else(|| err(EBADF))?;
        match self.shm.get(&o).and_then(|m| m.pipe) {
            Some((p, w)) if w == write => self.pipes.get_mut(&p).ok_or_else(|| err(EBADF)),
            Some(_) => Err(err(EBADF)),
            None => Err(err(ESPIPE)),
        }
    }
    fn is_pipe(&self, h: u64) -> bool {
        self.handles
            .get(&h)
            .and_then(|&(o, _)| self.shm.get(&o))
            .is_some_and(|m| m.pipe.is_some())
    }
    fn new_handle(&mut self, obj: u64, writable: bool) -> R {
        if self.handles.len() >= FD_MAX_HANDLES {
            return err(EMFILE);
        }
        self.next_handle += 1;
        self.handles.insert(self.next_handle, (obj, writable));
        if let Some(m) = self.shm.get_mut(&obj) {
            m.refs += 1;
        }
        (self.next_handle as i64, Vec::new())
    }
    fn handle_shm(&self, h: u64) -> Option<(&MemShm, bool)> {
        let &(o, w) = self.handles.get(&h)?;
        self.shm.get(&o).map(|m| (m, w))
    }
}

impl FdOps for MemNet {
    fn fd_recv(&mut self, sock: u64) -> R {
        let Some(s) = self.socks.get_mut(&sock) else { return err(ENOENT) };
        if self.handles.len() >= FD_MAX_HANDLES {
            return err(EMFILE);
        }
        let Some(o) = s.in_fds.pop_front() else { return err(EAGAIN) };
        let r = self.new_handle(o, false);
        // the queue's reference moves to the handle
        self.shm_release(o);
        r
    }
    fn fd_count(&self, sock: u64) -> R {
        self.socks
            .get(&sock)
            .map_or_else(|| err(ENOENT), |s| (s.in_fds.len() as i64, Vec::new()))
    }
    fn fd_send(&mut self, sock: u64, handles: &[u64], b: &[u8]) -> R {
        let Some(s) = self.socks.get(&sock) else { return err(ENOENT) };
        if !s.unix || s.fingerprint.is_some() {
            return err(EINVAL);
        }
        let mut objs = Vec::with_capacity(handles.len());
        for h in handles {
            match self.handles.get(h) {
                Some(&(o, _)) => objs.push(o),
                None => return err(EBADF),
            }
        }
        let peer = s.peer;
        let r = self.write(sock, b);
        if r.0 < 0 {
            return r;
        }
        let Some(p) = peer.filter(|p| self.socks.contains_key(p)) else {
            return r;
        };
        let ps = self.socks.get_mut(&p).unwrap();
        if ps.in_fds.len() + objs.len() > FD_MAX_QUEUED {
            // the receiving connection fails, as the real one does
            ps.error.get_or_insert_with(|| "too many descriptors".into());
            return r;
        }
        ps.in_fds.extend(objs.iter().copied());
        for o in objs {
            if let Some(m) = self.shm.get_mut(&o) {
                m.refs += 1;
            }
        }
        r
    }
    fn fd_memfd(&mut self, size: u64) -> R {
        if self.handles.len() >= FD_MAX_HANDLES {
            return err(EMFILE);
        }
        let o = self.new_object(None);
        self.shm.get_mut(&o).unwrap().size = size;
        self.new_handle(o, true)
    }
    fn fd_size(&self, h: u64) -> R {
        self.handle_shm(h).map_or_else(|| err(EBADF), |(m, _)| (m.size as i64, Vec::new()))
    }
    fn fd_info(&self, h: u64) -> R {
        self.handle_shm(h).map_or_else(
            || err(EBADF),
            |(m, w)| {
                let kind = if m.pipe.is_some() { "pipe" } else { "file" };
                data(format!("{kind} {} {}", m.size, if w { "rw" } else { "ro" }).into_bytes())
            },
        )
    }
    fn fd_read(&self, h: u64, off: u64, n: u64, stride: u64, rows: u64) -> R {
        let Some((m, _)) = self.handle_shm(h) else { return err(EBADF) };
        if m.pipe.is_some() {
            return err(ESPIPE);
        }
        let mut out = Vec::new();
        for r in 0..rows {
            let at = off + r * stride;
            let end = (at + n).min(m.size);
            if at >= end {
                break;
            }
            let len = m.data.len() as u64;
            let copied = end.min(len).saturating_sub(at);
            if copied > 0 {
                out.extend_from_slice(&m.data[at as usize..(at + copied) as usize]);
            }
            out.resize(out.len() + (end - at - copied) as usize, 0);
            if end < at + n {
                break;
            }
        }
        data(out)
    }
    fn fd_write(&mut self, h: u64, off: u64, b: &[u8]) -> R {
        let Some(&(o, w)) = self.handles.get(&h) else { return err(EBADF) };
        if self.is_pipe(h) {
            return err(ESPIPE);
        }
        if !w {
            return err(EACCES);
        }
        let m = self.shm.get_mut(&o).unwrap();
        let Some(end) = off.checked_add(b.len() as u64).filter(|&e| e <= m.size) else {
            return err(EINVAL);
        };
        if m.data.len() < end as usize {
            m.data.resize(end as usize, 0);
        }
        m.data[off as usize..end as usize].copy_from_slice(b);
        (b.len() as i64, Vec::new())
    }
    fn fd_resize(&mut self, h: u64, size: u64) -> R {
        let Some(&(o, w)) = self.handles.get(&h) else { return err(EBADF) };
        if self.is_pipe(h) {
            return err(ESPIPE);
        }
        if !w {
            return err(EACCES);
        }
        let m = self.shm.get_mut(&o).unwrap();
        m.size = size;
        m.data.truncate(size as usize);
        (0, Vec::new())
    }
    fn fd_close(&mut self, h: u64) -> R {
        let Some((o, _)) = self.handles.remove(&h) else { return err(EBADF) };
        self.shm_release(o);
        (0, Vec::new())
    }
    fn fd_pipe(&mut self) -> R {
        if self.handles.len() + 2 > FD_MAX_HANDLES {
            return err(EMFILE);
        }
        let p = self.next_shm + 1;
        let r = self.new_object(Some((p, false)));
        let w = self.new_object(Some((p, true)));
        self.pipes.insert(
            p,
            MemPipe {
                buf: VecDeque::new(),
                readers: 1,
                writers: 1,
            },
        );
        let hr = self.new_handle(r, false).0;
        let hw = self.new_handle(w, true).0;
        (hr, hw.to_string().into_bytes())
    }
    fn fd_pread(&mut self, h: u64, max: u64) -> R {
        let p = match self.pipe_end(h, false) {
            Ok(p) => p,
            Err(r) => return r,
        };
        if p.buf.is_empty() {
            return if p.writers == 0 { (0, Vec::new()) } else { err(EAGAIN) };
        }
        let n = p.buf.len().min(max as usize);
        let out: Vec<u8> = p.buf.drain(..n).collect();
        data(out)
    }
    fn fd_pwrite(&mut self, h: u64, b: &[u8]) -> R {
        let p = match self.pipe_end(h, true) {
            Ok(p) => p,
            Err(r) => return r,
        };
        if p.readers == 0 {
            return err(EPIPE);
        }
        let n = b.len().min(FD_PIPE_CAPACITY - p.buf.len());
        if n == 0 && !b.is_empty() {
            return err(EAGAIN);
        }
        p.buf.extend(&b[..n]);
        (n as i64, Vec::new())
    }
}
