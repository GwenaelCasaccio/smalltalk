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

// --- réseau simulé (MemFs) : déterministe, pas de thread ; une connexion vers un port sans serveur
// est refusée ; TLS simulé (empreinte du « certificat » = SHA-256 du chemin du certificat, ou de
// `memfs:PORT` sans certificat), épingle vérifiée
#[derive(Default)]
struct MemSock {
    inbound: Vec<u8>,
    peer: Option<u64>,
    peer_eof: bool,
    connected: bool,
    error: Option<String>,
    fingerprint: Option<String>,
    port: u16,
}

#[derive(Default)]
struct MemListener {
    /// le port (TCP), ou `unix:CHEMIN`
    key: String,
    port: u16,
    pending: VecDeque<u64>,
    fingerprint: Option<String>,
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
}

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
    pub fn fingerprint_of(port: u16) -> String {
        sha256_hex(format!("memfs:{port}").as_bytes())
    }
    fn next_id(&mut self) -> u64 {
        self.next += 1;
        self.next
    }
    pub fn listen(&mut self, addr: &str, opts: &str) -> R {
        let Some((key, port)) = Self::endpoint(addr) else {
            return fail("address must be host:port or unix:PATH");
        };
        if self.listeners.values().any(|l| l.key == key) {
            return (-98, b"address in use".to_vec());
        }
        // empreinte stable pour un même certificat (redémarrage sur un autre port), sinon par port
        let fp = option(opts, "tls").map(|_| match option(opts, "cert") {
            Some(c) if !c.is_empty() => sha256_hex(format!("memfs-cert-file:{c}").as_bytes()),
            _ if key.starts_with("unix:") => sha256_hex(format!("memfs:{key}").as_bytes()),
            _ => Self::fingerprint_of(port),
        });
        let id = self.next_id();
        self.listeners.insert(
            id,
            MemListener {
                key,
                port,
                pending: VecDeque::new(),
                fingerprint: fp,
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
        match lid {
            None => sock.error = Some("connection refused".into()),
            Some(lid) => {
                let tls = option(opts, "tls").is_some();
                let fp = self.listeners[&lid].fingerprint.clone().unwrap_or_default();
                let pin = option(opts, "pin");
                if tls && self.listeners[&lid].fingerprint.is_none() {
                    sock.error = Some("tls handshake failed (server is not tls)".into());
                } else if tls && pin.is_some_and(|p| !p.eq_ignore_ascii_case(&fp)) {
                    sock.error = Some(format!("certificate fingerprint mismatch (got {fp})"));
                } else {
                    let s = self.next_id();
                    sock.connected = true;
                    sock.peer = Some(s);
                    sock.fingerprint = tls.then(|| fp.clone());
                    let server = MemSock {
                        connected: true,
                        peer: Some(c),
                        port,
                        fingerprint: self.listeners[&lid].fingerprint.clone(),
                        ..Default::default()
                    };
                    self.socks.insert(s, server);
                    self.listeners.get_mut(&lid).unwrap().pending.push_back(s);
                }
            }
        }
        self.socks.insert(c, sock);
        let mut tags = vec![crate::fs::sock_tag(c)];
        tags.extend(lid.map(crate::fs::sock_tag));
        self.notifier.notify_tags(&tags);
        (c as i64, Vec::new())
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
        let Some(s) = self.socks.get(&id) else { return err(ENOENT) };
        if s.error.is_some() || !s.connected {
            return err(EPIPE);
        }
        let Some(p) = s.peer else { return err(EPIPE) };
        match self.socks.get_mut(&p) {
            Some(peer) => peer.inbound.extend_from_slice(b),
            None => return err(EPIPE),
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
        let Some(s) = self.socks.remove(&id) else { return err(ENOENT) };
        self.rendezvous.retain(|_, w| *w != id);
        if let Some(p) = s.peer
            && let Some(peer) = self.socks.get_mut(&p)
        {
            peer.peer_eof = true;
            peer.peer = None;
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
                "fingerprint" => l.fingerprint.clone().map_or_else(|| err(ENOENT), |f| data(f.into_bytes())),
                _ => err(ENOENT),
            };
        }
        let Some(s) = self.socks.get(&id) else { return err(ENOENT) };
        let v = match key {
            "peer" => Some(format!("127.0.0.1:{}", s.port)),
            "local" => Some(format!("127.0.0.1:{}", 40000 + id)),
            "error" => s.error.clone(),
            "fingerprint" => s.fingerprint.clone(),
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
