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

use crate::fs::{EAGAIN, EBADMSG, EINVAL, ENOENT, EPIPE, JOBS_VECTOR, Notifier};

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
        let mut sock = MemSock {
            port,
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
                        let o = crate::tls::ClientOptions {
                            server_name: host,
                            pin: option(opts, "pin").map(str::to_string),
                        };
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
                            match crate::tls::TlsSession::server(&identity, seed) {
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
