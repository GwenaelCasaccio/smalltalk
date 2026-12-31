//! The TLS session ops of the VM (`fs::TLS_*`, epic #587 step 2): TLS on any byte stream from
//! Smalltalk. The VM keeps the sessions (`tls::TlsSession`) of this VM; randomness and time come
//! from its `Fs` (`CRYPTO random`, `TIME`), server certificates and keys from its files, so every
//! `Fs` (host, `MemFs`, bare metal, browser) has them. The inputs are billed as `CRYPTO`. A session
//! is never saved in an image: loading one forgets them all (`clear`); numbers are not reused
//! within a VM and start at a random value.

use super::{CRYPTO_BYTES_PER_INSTR, Vm, fs};
use crate::sys::prelude::*;
use crate::tls::{ClientAuth, ClientOptions, Identity, Policy, ProviderKind, ServerIdentity, ServerOptions, TlsSession, Trust};
use alloc::collections::BTreeMap;
use alloc::sync::Arc;

/// Sessions a VM may hold at once.
pub const MAX_SESSIONS: usize = 1024;
/// Identities a VM may hold at once.
pub const MAX_IDENTITIES: usize = 1024;
/// Anchor sets a VM may hold at once.
pub const MAX_ANCHORS: usize = 64;

#[derive(Default)]
pub(crate) struct TlsTable {
    sessions: BTreeMap<u64, Box<TlsSession>>,
    /// keys held by the VM: Smalltalk has their numbers only (`TLS_IDENTITY`)
    identities: BTreeMap<u64, Arc<Identity>>,
    /// anchor sets and their number of certificates (`TLS_ANCHORS`)
    anchors: BTreeMap<u64, (Arc<rustls::RootCertStore>, usize)>,
    /// sessions, identities and anchor sets share the numbers (`tls_number`)
    next: u64,
    secret: Option<[u8; 32]>,
}

impl TlsTable {
    /// Forgets every session, identity and anchor set (image load: their owners reload them).
    pub(crate) fn clear(&mut self) {
        self.sessions.clear();
        self.identities.clear();
        self.anchors.clear();
    }
}

/// `mot` or `clé=valeur` options separated by blanks.
fn option<'a>(opts: &'a str, key: &str) -> Option<&'a str> {
    opts.split_whitespace().find_map(|o| {
        if o == key {
            Some("")
        } else {
            o.strip_prefix(key).and_then(|r| r.strip_prefix('='))
        }
    })
}

/// `SESSION` or `SESSION MAX` (MAX at most `limit`; absent: `limit`).
fn session_and_max(a: &str, limit: usize) -> Option<(u64, usize)> {
    let mut it = a.split_whitespace();
    let id = it.next()?.parse::<u64>().ok()?;
    let max = match it.next() {
        // a decimal number, clamped (even beyond u64): a negative or other text is refused
        Some(m) if !m.is_empty() && m.bytes().all(|c| c.is_ascii_digit()) => {
            m.parse::<u64>().map_or(limit, |n| n.min(limit as u64) as usize)
        }
        Some(_) => return None,
        None => limit,
    };
    it.next().is_none().then_some((id, max))
}

impl Vm {
    /// One `TLS_*` op; `None` if `op` is not one.
    pub(crate) fn tls_sys(&mut self, op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Option<Result<i64, crate::error::VmError>> {
        if !(fs::TLS_NEW..=fs::TLS_LAST).contains(&op) {
            return None;
        }
        Some((|| {
            let a = self.mem.read_bytes(p1, l1)?;
            let b = self.mem.read_bytes(p2, l2)?;
            self.bill((a.len() + b.len()) as u64, CRYPTO_BYTES_PER_INSTR);
            let a = String::from_utf8_lossy(&a).into_owned();
            Ok(self.tls_op(op, &a, &b))
        })())
    }

    fn tls_fail(&mut self, code: i64, msg: impl Into<String>) -> i64 {
        self.sys_result = msg.into().into_bytes();
        -code
    }

    fn tls_op(&mut self, op: u64, a: &str, b: &[u8]) -> i64 {
        match op {
            fs::TLS_NEW => return self.tls_new(a),
            fs::TLS_IDENTITY => return self.tls_identity(a),
            fs::TLS_ANCHORS => return self.tls_anchors(a, b),
            _ => {}
        }
        let limit = crate::tls::READ_LIMIT;
        let parsed = if matches!(op, fs::TLS_PULL | fs::TLS_READ) {
            session_and_max(a, limit)
        } else {
            a.trim().parse::<u64>().ok().map(|id| (id, 0))
        };
        let Some((id, max)) = parsed else {
            return self.tls_fail(fs::EINVAL, "tls: bad arguments");
        };
        if op == fs::TLS_CLOSE && b.is_empty() {
            return match self.tls.sessions.remove(&id) {
                Some(_) => 0,
                None => self.tls_fail(fs::ENOENT, "tls: no such session"),
            };
        }
        let Some(s) = self.tls.sessions.get_mut(&id) else {
            return self.tls_fail(fs::ENOENT, "tls: no such session");
        };
        match op {
            fs::TLS_FEED => s.feed(b) as i64,
            fs::TLS_PULL => {
                self.sys_result = s.take_outgoing(max);
                self.sys_result.len() as i64
            }
            fs::TLS_READ => {
                self.sys_result = s.read(max);
                self.sys_result.len() as i64
            }
            fs::TLS_WRITE => match s.write(b) {
                Ok(k) => k as i64,
                Err(e) => self.tls_fail(fs::EPIPE, e),
            },
            fs::TLS_STATE => s.state(),
            fs::TLS_INFO => match s.info(core::str::from_utf8(b).unwrap_or("").trim()) {
                Some(v) => {
                    self.sys_result = v.into_bytes();
                    self.sys_result.len() as i64
                }
                None => -fs::ENOENT,
            },
            fs::TLS_CLOSE => match b {
                b"notify" => {
                    s.close();
                    0
                }
                b"eof" => {
                    s.transport_eof();
                    0
                }
                _ => self.tls_fail(fs::EINVAL, "tls: close takes notify, eof or nothing"),
            },
            _ => -fs::ENOSYS,
        }
    }

    /// Calls the `Fs` (or fails without one).
    fn tls_fs(&mut self, op: u64, a: &[u8]) -> Result<Vec<u8>, String> {
        match &mut self.fs {
            Some(f) => {
                let (st, out) = super::pool::blocking(|| f.call(op, a, b""));
                if st < 0 {
                    let msg = String::from_utf8_lossy(&out).into_owned();
                    Err(if msg.is_empty() { format!("error {}", -st) } else { msg })
                } else {
                    Ok(out)
                }
            }
            None => Err("no file system".into()),
        }
    }

    /// A new number (sessions, identities, anchors): 48 bits from a keyed hash, so that a number
    /// cannot be guessed from another (they are capabilities: a light vat that holds no session or
    /// identity cannot name one of the host's). The key comes from the `Fs`'s randomness once
    /// per VM (deterministic in the harness).
    fn tls_number(&mut self, seed: &[u8; 32]) -> u64 {
        if self.tls.secret.is_none() {
            self.tls.secret = Some(self.tls_seed().unwrap_or(*seed));
        }
        let secret = self.tls.secret.unwrap_or_default();
        loop {
            self.tls.next += 1;
            let mut m = secret.to_vec();
            m.extend_from_slice(&self.tls.next.to_le_bytes());
            let h = crate::sha256::digest(&m);
            let n = u64::from_le_bytes([h[0], h[1], h[2], h[3], h[4], h[5], 0, 0]);
            let used = self.tls.sessions.contains_key(&n) || self.tls.identities.contains_key(&n) || self.tls.anchors.contains_key(&n);
            if n > (1 << 32) && !used {
                return n;
            }
        }
    }

    /// 32 random bytes from the `Fs`.
    fn tls_seed(&mut self) -> Result<[u8; 32], String> {
        let hex = self.tls_fs(fs::CRYPTO, b"random 32").map_err(|e| format!("tls: randomness: {e}"))?;
        let hex = String::from_utf8_lossy(&hex).into_owned();
        let mut seed = [0u8; 32];
        for (i, x) in seed.iter_mut().enumerate() {
            *x = hex
                .get(2 * i..2 * i + 2)
                .and_then(|h| u8::from_str_radix(h, 16).ok())
                .ok_or("tls: randomness: bad answer")?;
        }
        Ok(seed)
    }

    /// The `Fs`'s wall clock (seconds since 1970).
    fn tls_now(&mut self) -> u64 {
        self.tls_fs(fs::TIME, b"")
            .ok()
            .and_then(|t| {
                String::from_utf8_lossy(&t)
                    .split_whitespace()
                    .next()
                    .and_then(|x| x.parse::<i64>().ok())
            })
            .map_or(0, |t| t.max(0) as u64)
    }

    /// An identity from its PEM files.
    fn tls_load_identity(&mut self, cert: &str, key: &str) -> Result<Identity, String> {
        let c = self.tls_fs(fs::READ_FILE, cert.as_bytes()).map_err(|e| format!("{cert}: {e}"))?;
        let k = self.tls_fs(fs::READ_FILE, key.as_bytes()).map_err(|e| format!("{key}: {e}"))?;
        Identity::from_pem(&c, &k)
    }

    fn tls_identity_ref(&self, id: &str) -> Result<Arc<Identity>, String> {
        id.parse::<u64>()
            .ok()
            .and_then(|n| self.tls.identities.get(&n).cloned())
            .ok_or_else(|| format!("tls: no such identity {id}"))
    }

    fn tls_anchors_ref(&self, id: &str) -> Result<Arc<rustls::RootCertStore>, String> {
        id.parse::<u64>()
            .ok()
            .and_then(|n| self.tls.anchors.get(&n).map(|a| a.0.clone()))
            .ok_or_else(|| format!("tls: no such anchor set {id}"))
    }

    /// A trust from `prefix`-named options (`anchors=`, `pin=`, `spki=`, `first-use`).
    fn tls_trust(&self, opts: &str, prefix: &str) -> Result<Trust, String> {
        let get = |k: &str| option(opts, &format!("{prefix}{k}"));
        let pins = |k: &str| -> Result<Vec<String>, String> {
            match get(k) {
                None => Ok(Vec::new()),
                Some(list) => {
                    let v: Option<Vec<String>> = list.split(',').map(crate::tls::normalize_pin).collect();
                    match v {
                        Some(v) if !v.is_empty() && v.len() <= 64 => Ok(v),
                        _ => Err(format!("tls: bad {prefix}{k}= (SHA-256 in hexadecimal)")),
                    }
                }
            }
        };
        Ok(Trust {
            anchors: match get("anchors") {
                Some(a) => Some(self.tls_anchors_ref(a)?),
                None => None,
            },
            cert_pins: pins("pin")?,
            spki_pins: pins("spki")?,
            first_use: get("first-use") == Some(""),
        })
    }

    fn tls_new(&mut self, opts: &str) -> i64 {
        match self.tls_new_session(opts) {
            Ok(id) => id as i64,
            Err((code, e)) => self.tls_fail(code, e),
        }
    }

    fn tls_new_session(&mut self, opts: &str) -> Result<u64, (i64, String)> {
        let inval = |e: String| (fs::EINVAL, e);
        if self.tls.sessions.len() >= MAX_SESSIONS {
            return Err((fs::EAGAIN, "tls: too many sessions".into()));
        }
        let kind = match option(opts, "provider") {
            Some(p) => ProviderKind::parse(p).ok_or_else(|| inval(format!("tls: unknown provider {p}")))?,
            // ours by default: its randomness is the Fs's (deterministic in the harness)
            None => crate::sys::env_var("ST_TLS_PROVIDER")
                .as_deref()
                .and_then(ProviderKind::parse)
                .unwrap_or(ProviderKind::Rust),
        };
        let policy = match option(opts, "policy") {
            Some(p) => Policy::parse(p).ok_or_else(|| inval(format!("tls: unknown policy {p}")))?,
            None => Policy::Strict,
        };
        let alpn = match option(opts, "alpn") {
            Some(a) => crate::tls::parse_alpn(a).map_err(inval)?,
            None => Vec::new(),
        };
        let seed = self.tls_seed().map_err(|e| (fs::EIO, e))?;
        let now = self.tls_now();
        let session = match opts.split_whitespace().next() {
            Some("client") => {
                let Some(name) = option(opts, "name").filter(|n| !n.is_empty()) else {
                    return Err(inval("tls: client needs name=HOST".into()));
                };
                let o = ClientOptions {
                    server_name: name.to_string(),
                    trust: self.tls_trust(opts, "").map_err(inval)?,
                    alpn,
                    identity: match option(opts, "identity") {
                        Some(i) => Some(self.tls_identity_ref(i).map_err(inval)?),
                        None => None,
                    },
                    policy,
                    no_sni: option(opts, "no-sni") == Some(""),
                };
                TlsSession::client(kind, &o, seed, now)
            }
            Some("server") => {
                let mut identities = Vec::new();
                match (option(opts, "identity"), option(opts, "cert"), option(opts, "key")) {
                    (Some(i), None, None) => identities.push((None, self.tls_identity_ref(i).map_err(inval)?)),
                    (None, Some(cert), Some(key)) => {
                        identities.push((None, Arc::new(self.tls_load_identity(cert, key).map_err(inval)?)));
                    }
                    _ => return Err(inval("tls: server needs identity=ID or cert=PATH key=PATH".into())),
                }
                if let Some(list) = option(opts, "sni") {
                    for item in list.split(',') {
                        let Some((name, id)) = item.split_once(':').filter(|(n, _)| !n.is_empty()) else {
                            return Err(inval("tls: sni= takes NAME:ID[,NAME:ID]".into()));
                        };
                        if identities.len() > 64 {
                            return Err(inval("tls: too many server names".into()));
                        }
                        identities.push((Some(name.to_string()), self.tls_identity_ref(id).map_err(inval)?));
                    }
                }
                let client_trust = self.tls_trust(opts, "client-").map_err(inval)?;
                let client_auth = match option(opts, "client-auth") {
                    None if client_trust.is_set() => return Err(inval("tls: client-… trust without client-auth=".into())),
                    None => ClientAuth::None,
                    Some(_) if !client_trust.is_set() => {
                        return Err(inval(
                            "tls: client-auth needs client-anchors=, client-pin=, client-spki= or client-first-use".into(),
                        ));
                    }
                    Some("required") => ClientAuth::Required(client_trust),
                    Some("optional") => ClientAuth::Optional(client_trust),
                    Some(o) => return Err(inval(format!("tls: client-auth={o}: required or optional"))),
                };
                let so = ServerOptions {
                    identities,
                    alpn,
                    client_auth,
                    policy,
                };
                ServerIdentity::new(kind, &so).and_then(|id| TlsSession::server(&id, seed, now))
            }
            _ => return Err(inval("tls: options start with client or server".into())),
        };
        let s = session.map_err(inval)?;
        let id = self.tls_number(&seed);
        self.tls.sessions.insert(id, Box::new(s));
        Ok(id)
    }

    /// `TLS_IDENTITY` (see `fs::TLS_IDENTITY`).
    fn tls_identity(&mut self, cmd: &str) -> i64 {
        match self.tls_identity_op(cmd) {
            Ok(st) => st,
            Err((code, e)) => self.tls_fail(code, e),
        }
    }

    fn tls_identity_op(&mut self, cmd: &str) -> Result<i64, (i64, String)> {
        let inval = |e: String| (fs::EINVAL, e);
        let mut words = cmd.split_whitespace();
        let verb = words.next().unwrap_or("");
        match verb {
            "load" | "generate" => {
                if self.tls.identities.len() >= MAX_IDENTITIES {
                    return Err((fs::EAGAIN, "tls: too many identities".into()));
                }
                let seed = self.tls_seed().map_err(|e| (fs::EIO, e))?;
                let id = if verb == "load" {
                    let (Some(c), Some(k)) = (option(cmd, "cert"), option(cmd, "key")) else {
                        return Err(inval("tls: load needs cert=PATH key=PATH".into()));
                    };
                    self.tls_load_identity(c, k).map_err(inval)?
                } else {
                    self.tls_generate(cmd, seed).map_err(inval)?
                };
                let n = self.tls_number(&seed);
                self.tls.identities.insert(n, Arc::new(id));
                Ok(n as i64)
            }
            "save" => {
                let id = self.tls_identity_ref(words.next().unwrap_or("")).map_err(inval)?;
                let (Some(c), Some(k)) = (option(cmd, "cert"), option(cmd, "key")) else {
                    return Err(inval("tls: save needs cert=PATH key=PATH".into()));
                };
                let key_pem = crate::tls::cert::pem("PRIVATE KEY", id.key_der());
                self.tls_write(c, id.chain_pem().as_bytes(), None).map_err(|e| (fs::EIO, e))?;
                self.tls_write(k, key_pem.as_bytes(), Some(0o600)).map_err(|e| (fs::EIO, e))?;
                Ok(0)
            }
            "info" => {
                let id = self.tls_identity_ref(words.next().unwrap_or("")).map_err(|e| (fs::ENOENT, e))?;
                let v = match words.next().unwrap_or("") {
                    "fingerprint" => id.fingerprint.clone(),
                    "spki" => id.spki.clone(),
                    "chain" => id.chain_pem(),
                    k => return Err(inval(format!("tls: unknown identity information {k}"))),
                };
                self.sys_result = v.into_bytes();
                Ok(self.sys_result.len() as i64)
            }
            "drop" => match words
                .next()
                .and_then(|w| w.parse::<u64>().ok())
                .and_then(|n| self.tls.identities.remove(&n))
            {
                Some(_) => Ok(0),
                None => Err((fs::ENOENT, "tls: no such identity".into())),
            },
            _ => Err(inval("tls: identity commands: load, generate, save, info, drop".into())),
        }
    }

    /// `generate` of `TLS_IDENTITY`.
    fn tls_generate(&mut self, cmd: &str, seed: [u8; 32]) -> Result<Identity, String> {
        let names: Vec<&str> = option(cmd, "names").unwrap_or("").split(',').filter(|n| !n.is_empty()).collect();
        let num = |k: &str| -> Result<Option<u64>, String> {
            option(cmd, k)
                .map(|v| v.parse::<u64>().map_err(|_| format!("tls: bad {k}=")))
                .transpose()
        };
        let now = self.tls_now();
        let from = num("from")?.unwrap_or(now.saturating_sub(86_400));
        let days = num("days")?.unwrap_or(3650).min(1_000_000);
        let to = num("to")?.unwrap_or(from.saturating_add(days * 86_400));
        if to > 253_402_300_799 {
            return Err("tls: to= after the year 9999".into());
        }
        let usage = match option(cmd, "usage") {
            None | Some("both") => crate::tls::cert::Usage::Both,
            Some("server") => crate::tls::cert::Usage::Server,
            Some("client") => crate::tls::cert::Usage::Client,
            Some("any") => crate::tls::cert::Usage::Any,
            Some(u) => return Err(format!("tls: unknown usage {u}")),
        };
        let issuer = match option(cmd, "issuer") {
            Some(i) => Some(self.tls_identity_ref(i)?),
            None => None,
        };
        let spec = crate::tls::cert::Spec {
            names: &names,
            seed,
            not_before: from,
            not_after: to,
            ca: option(cmd, "ca") == Some(""),
            usage,
            issuer: issuer.as_ref().map(|i| (i.certs[0].as_ref(), i.key_der())),
        };
        let (cert, key) = crate::tls::cert::issue(&spec)?;
        let mut chain = vec![rustls::pki_types::CertificateDer::from(cert)];
        if let Some(i) = &issuer {
            // the issuer's chain, without its root (peers have it as an anchor)
            chain.extend(i.certs.iter().filter(|c| !crate::tls::cert::is_self_issued(c.as_ref())).cloned());
        }
        Identity::new(chain, rustls::pki_types::PrivateKeyDer::Pkcs8(key.into()))
    }

    /// Writes a file through the `Fs` (`mode`: then `CHMOD`).
    fn tls_write(&mut self, path: &str, data: &[u8], mode: Option<u32>) -> Result<(), String> {
        let Some(f) = &mut self.fs else {
            return Err("no file system".into());
        };
        let (st, out) = super::pool::blocking(|| f.call(fs::WRITE_FILE, path.as_bytes(), data));
        if st < 0 {
            return Err(format!("{path}: {}", String::from_utf8_lossy(&out)));
        }
        if let Some(m) = mode {
            let (st, out) = super::pool::blocking(|| f.call(fs::CHMOD, path.as_bytes(), m.to_string().as_bytes()));
            if st < 0 {
                return Err(format!("{path}: {}", String::from_utf8_lossy(&out)));
            }
        }
        Ok(())
    }

    /// `TLS_ANCHORS` (see `fs::TLS_ANCHORS`).
    fn tls_anchors(&mut self, cmd: &str, pem: &[u8]) -> i64 {
        let mut words = cmd.split_whitespace();
        match words.next().unwrap_or("") {
            "add" => {
                if self.tls.anchors.len() >= MAX_ANCHORS {
                    return self.tls_fail(fs::EAGAIN, "tls: too many anchor sets");
                }
                match crate::tls::trust::anchors_from_pem(pem) {
                    Ok((store, ignored)) => {
                        let count = store.len();
                        let seed = crate::sha256::digest(pem);
                        let n = self.tls_number(&seed);
                        self.tls.anchors.insert(n, (Arc::new(store), count));
                        self.sys_result = format!("{count} {ignored}").into_bytes();
                        n as i64
                    }
                    Err(e) => self.tls_fail(fs::EINVAL, e),
                }
            }
            "info" => {
                let a = words
                    .next()
                    .and_then(|w| w.parse::<u64>().ok())
                    .and_then(|n| self.tls.anchors.get(&n));
                match (a, words.next()) {
                    (Some(a), Some("count")) => {
                        self.sys_result = a.1.to_string().into_bytes();
                        self.sys_result.len() as i64
                    }
                    (None, _) => self.tls_fail(fs::ENOENT, "tls: no such anchor set"),
                    _ => self.tls_fail(fs::EINVAL, "tls: anchors info ID count"),
                }
            }
            "drop" => match words
                .next()
                .and_then(|w| w.parse::<u64>().ok())
                .and_then(|n| self.tls.anchors.remove(&n))
            {
                Some(_) => 0,
                None => self.tls_fail(fs::ENOENT, "tls: no such anchor set"),
            },
            _ => self.tls_fail(fs::EINVAL, "tls: anchors commands: add, info, drop"),
        }
    }
}
