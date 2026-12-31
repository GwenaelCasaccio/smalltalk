//! Réseau de la page (plan WASM, étape 5) : un navigateur n'ouvre pas de connexion TCP ; chaque
//! socket de la VM (`NET_CONNECT`…) est une WebSocket vers un relais (`wasm/relay.mjs`), qui ouvre
//! la connexion TCP et transmet les octets dans les deux sens. TLS runs in the VM (epic #587,
//! step 7): `tls` is refused with `EOPNOTSUPP` and Smalltalk puts a `TlsStream` over the clear
//! relayed connection, so the relay sees only ciphertext. `relay-tls` (deprecated) still asks the
//! relay to make the TLS connection itself and to answer the certificate's fingerprint, checked
//! against `pin=…`: that relay sees the plaintext. Pas d'écoute (`NET_LISTEN`) : une page n'est
//! pas un serveur.
//!
//! Côté JavaScript (`web/www/net.js`) : imports `vmnet.connect` / `send` / `close` ; ce qui arrive
//! est remis par `web_net_event` (connectée, données, fin, erreur), qui réveille la VM.

use std::cell::RefCell;
use std::collections::BTreeMap;
use vm::fs::{Notifier, sock_tag};
use vm::net::NetOps;

type R = (i64, Vec<u8>);

const EINVAL: i64 = 22;
const ENOENT: i64 = 2;
const EPIPE: i64 = 32;
const EOPNOTSUPP: i64 = 95;

#[cfg(target_family = "wasm")]
#[link(wasm_import_module = "vmnet")]
unsafe extern "C" {
    /// Ouvre la WebSocket de la socket `id` vers `addr` (`tls` : 1) ; 0, ou -1 sans relais.
    #[link_name = "connect"]
    fn host_connect(id: u32, addr: *const u8, len: usize, tls: i32) -> i32;
    #[link_name = "send"]
    fn host_send(id: u32, ptr: *const u8, len: usize);
    #[link_name = "close"]
    fn host_close(id: u32);
}

#[cfg(not(target_family = "wasm"))]
unsafe fn host_connect(_id: u32, _addr: *const u8, _len: usize, _tls: i32) -> i32 {
    -1
}
#[cfg(not(target_family = "wasm"))]
unsafe fn host_send(_id: u32, _ptr: *const u8, _len: usize) {}
#[cfg(not(target_family = "wasm"))]
unsafe fn host_close(_id: u32) {}

/// Événements remis par `web_net_event`.
pub const EV_CONNECTED: i32 = 0;
pub const EV_DATA: i32 = 1;
pub const EV_EOF: i32 = 2;
pub const EV_ERROR: i32 = 3;

#[derive(Default)]
struct Sock {
    peer: String,
    inbound: Vec<u8>,
    connected: bool,
    eof: bool,
    error: Option<String>,
    tls: bool,
    pin: Option<String>,
    fingerprint: Option<String>,
}

#[derive(Default)]
pub struct WebNet {
    socks: BTreeMap<u64, Sock>,
    next: u64,
    notifier: Notifier,
}

thread_local! {
    pub static NET: RefCell<WebNet> = RefCell::new(WebNet::default());
}

fn option<'a>(opts: &'a str, key: &str) -> Option<&'a str> {
    opts.split_whitespace().find_map(|o| {
        if o == key {
            Some("")
        } else {
            o.strip_prefix(key).and_then(|r| r.strip_prefix('='))
        }
    })
}

impl WebNet {
    pub fn set_notifier(&mut self, n: Notifier) {
        self.notifier = n;
    }
    /// Une socket vit encore : quelque chose peut arriver (la VM ne doit pas conclure qu'elle est
    /// bloquée).
    pub fn busy(&self) -> bool {
        !self.socks.is_empty()
    }
    fn woke(&self, id: u64) {
        self.notifier.notify_tags(&[sock_tag(id)]);
    }
    /// Ce que rend la WebSocket de la socket `id`.
    pub fn event(&mut self, id: u64, kind: i32, data: &[u8]) {
        let Some(s) = self.socks.get_mut(&id) else { return };
        match kind {
            EV_CONNECTED => {
                let fp = String::from_utf8_lossy(data).into_owned();
                if s.tls && s.pin.as_deref().is_some_and(|p| !p.eq_ignore_ascii_case(&fp)) {
                    s.error = Some(format!("certificate fingerprint mismatch (got {fp})"));
                    // SAFETY: appel de l'hôte sans pointeur.
                    unsafe { host_close(id as u32) };
                } else {
                    s.connected = true;
                    s.fingerprint = (s.tls && !fp.is_empty()).then_some(fp);
                }
            }
            EV_DATA => s.inbound.extend_from_slice(data),
            EV_EOF => s.eof = true,
            EV_ERROR => {
                s.error = Some(String::from_utf8_lossy(data).into_owned());
                s.connected = false;
            }
            _ => return,
        }
        self.woke(id);
    }
}

impl NetOps for WebNet {
    fn listen(&mut self, _addr: &str, _opts: &str) -> R {
        (-EINVAL, b"listening is not available in a web page".to_vec())
    }
    fn accept(&mut self, _id: u64) -> R {
        (-ENOENT, Vec::new())
    }
    fn connect(&mut self, addr: &str, opts: &str) -> R {
        if !addr.contains(':') {
            return (-EINVAL, b"address must be host:port".to_vec());
        }
        self.next += 1;
        let id = self.next;
        // TLS runs in the VM (epic #587, step 7): `tls` is refused, and Smalltalk puts a
        // `TlsStream` over a clear connection, so the relay sees only ciphertext. The relay's own
        // TLS (it saw the plaintext) stays reachable as `relay-tls`, deprecated.
        if option(opts, "tls").is_some() {
            return (-EOPNOTSUPP, b"no TLS in the relay: TlsStream over a clear connection".to_vec());
        }
        let tls = option(opts, "relay-tls").is_some();
        let mut s = Sock {
            peer: addr.to_string(),
            tls,
            pin: option(opts, "pin").filter(|p| !p.is_empty()).map(str::to_string),
            ..Sock::default()
        };
        // SAFETY: l'hôte lit len octets à addr pendant l'appel.
        if unsafe { host_connect(id as u32, addr.as_ptr(), addr.len(), i32::from(tls)) } < 0 {
            s.error = Some("no network relay (see wasm/relay.mjs)".into());
        }
        self.socks.insert(id, s);
        self.woke(id);
        (id as i64, Vec::new())
    }
    fn write(&mut self, id: u64, b: &[u8]) -> R {
        let Some(s) = self.socks.get(&id) else {
            return (-ENOENT, Vec::new());
        };
        if !s.connected || s.error.is_some() {
            return (-EPIPE, Vec::new());
        }
        // SAFETY: l'hôte copie len octets à ptr pendant l'appel.
        unsafe { host_send(id as u32, b.as_ptr(), b.len()) };
        (b.len() as i64, Vec::new())
    }
    fn read(&mut self, id: u64, max: usize) -> R {
        let Some(s) = self.socks.get_mut(&id) else {
            return (-ENOENT, Vec::new());
        };
        let k = max.min(s.inbound.len());
        let d: Vec<u8> = s.inbound.drain(..k).collect();
        (d.len() as i64, d)
    }
    fn state(&self, id: u64) -> R {
        let Some(s) = self.socks.get(&id) else {
            return (-ENOENT, Vec::new());
        };
        let mut bits = 0;
        if s.connected {
            bits |= vm::net::CONNECTED;
        }
        if !s.inbound.is_empty() {
            bits |= vm::net::DATA;
        }
        if s.inbound.is_empty() && s.eof {
            bits |= vm::net::EOF;
        }
        if s.error.is_some() {
            bits |= vm::net::ERROR;
        }
        if !s.connected && s.error.is_none() && !s.eof {
            bits |= vm::net::CONNECTING;
        }
        (bits, Vec::new())
    }
    fn close(&mut self, id: u64) -> R {
        if self.socks.remove(&id).is_none() {
            return (-ENOENT, Vec::new());
        }
        // SAFETY: appel de l'hôte sans pointeur.
        unsafe { host_close(id as u32) };
        (0, Vec::new())
    }
    fn info(&self, id: u64, key: &str) -> R {
        let Some(s) = self.socks.get(&id) else {
            return (-ENOENT, Vec::new());
        };
        let v = match key {
            "peer" => Some(s.peer.clone()),
            "local" => Some("0.0.0.0:0".to_string()),
            "error" => s.error.clone(),
            "fingerprint" => s.fingerprint.clone(),
            _ => return (-EINVAL, Vec::new()),
        };
        v.map_or_else(|| (-ENOENT, Vec::new()), |v| (v.len() as i64, v.into_bytes()))
    }
}

/// Aléa du navigateur (`crypto.getRandomValues`, par le `random_get` de WASI) : sels, mots de
/// passe, nonces (`MemFs` a un aléa déterministe, pour les tests).
pub fn random(out: &mut [u8]) {
    #[cfg(target_family = "wasm")]
    {
        #[link(wasm_import_module = "wasi_snapshot_preview1")]
        unsafe extern "C" {
            fn random_get(buf: *mut u8, len: usize) -> u16;
        }
        // SAFETY: l'hôte écrit len octets à buf.
        unsafe { random_get(out.as_mut_ptr(), out.len()) };
    }
    #[cfg(not(target_family = "wasm"))]
    out.fill(0);
}
