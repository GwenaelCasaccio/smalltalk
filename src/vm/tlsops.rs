//! The TLS session ops of the VM (`fs::TLS_*`, epic #587 step 2): TLS on any byte stream from
//! Smalltalk. The VM keeps the sessions (`tls::TlsSession`) of this VM; randomness and time come
//! from its `Fs` (`CRYPTO random`, `TIME`), server certificates and keys from its files, so every
//! `Fs` (host, `MemFs`, bare metal, browser) has them. The inputs are billed as `CRYPTO`. A session
//! is never saved in an image: loading one forgets them all (`clear`); numbers are not reused
//! within a VM and start at a random value.

use super::{CRYPTO_BYTES_PER_INSTR, Vm, fs};
use crate::sys::prelude::*;
use crate::tls::{ClientOptions, ProviderKind, TlsSession};
use alloc::collections::BTreeMap;

/// Sessions a VM may hold at once.
pub const MAX_SESSIONS: usize = 1024;

#[derive(Default)]
pub(crate) struct TlsTable {
    sessions: BTreeMap<u64, Box<TlsSession>>,
    next: u64,
}

impl TlsTable {
    /// Forgets every session (image load).
    pub(crate) fn clear(&mut self) {
        self.sessions.clear();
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
        if !(fs::TLS_NEW..=fs::TLS_CLOSE).contains(&op) {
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
        if op == fs::TLS_NEW {
            return self.tls_new(a);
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

    fn tls_new(&mut self, opts: &str) -> i64 {
        if self.tls.sessions.len() >= MAX_SESSIONS {
            return self.tls_fail(fs::EAGAIN, "tls: too many sessions");
        }
        let kind = match option(opts, "provider") {
            Some(p) => match ProviderKind::parse(p) {
                Some(k) => k,
                None => return self.tls_fail(fs::EINVAL, format!("tls: unknown provider {p}")),
            },
            // ours by default: its randomness is the Fs's (deterministic in the harness)
            None => match crate::sys::env_var("ST_TLS_PROVIDER").as_deref().and_then(ProviderKind::parse) {
                Some(k) => k,
                None => ProviderKind::Rust,
            },
        };
        // seed and time from the Fs
        let seed = match self.tls_fs(fs::CRYPTO, b"random 32") {
            Ok(hex) => {
                let hex = String::from_utf8_lossy(&hex).into_owned();
                let mut seed = [0u8; 32];
                for (i, x) in seed.iter_mut().enumerate() {
                    *x = hex.get(2 * i..2 * i + 2).and_then(|h| u8::from_str_radix(h, 16).ok()).unwrap_or(0);
                }
                seed
            }
            Err(e) => return self.tls_fail(fs::EIO, format!("tls: randomness: {e}")),
        };
        let now = self
            .tls_fs(fs::TIME, b"")
            .ok()
            .and_then(|t| {
                String::from_utf8_lossy(&t)
                    .split_whitespace()
                    .next()
                    .and_then(|x| x.parse::<u64>().ok())
            })
            .unwrap_or(0);
        let session = match opts.split_whitespace().next() {
            Some("client") => {
                let Some(name) = option(opts, "name").filter(|n| !n.is_empty()) else {
                    return self.tls_fail(fs::EINVAL, "tls: client needs name=HOST");
                };
                let o = ClientOptions {
                    server_name: name.to_string(),
                    pin: option(opts, "pin").map(str::to_string),
                };
                TlsSession::client(kind, &o, seed, now)
            }
            Some("server") => {
                let (Some(cert), Some(key)) = (option(opts, "cert"), option(opts, "key")) else {
                    return self.tls_fail(fs::EINVAL, "tls: server needs cert=PATH key=PATH");
                };
                let pems = self
                    .tls_fs(fs::READ_FILE, cert.as_bytes())
                    .map_err(|e| format!("{cert}: {e}"))
                    .and_then(|c| {
                        self.tls_fs(fs::READ_FILE, key.as_bytes())
                            .map_err(|e| format!("{key}: {e}"))
                            .map(|k| (c, k))
                    });
                pems.and_then(|(c, k)| crate::tls::parse_pem(&c, &k))
                    .and_then(|(c, k)| crate::tls::server_identity(kind, c, k, now))
                    .and_then(|id| TlsSession::server(&id, seed))
            }
            _ => return self.tls_fail(fs::EINVAL, "tls: options start with client or server"),
        };
        match session {
            Ok(s) => {
                if self.tls.next == 0 {
                    // a random first number: a stream of an image saved by another run does not
                    // name a session of this one by chance
                    let h = crate::sha256::digest(&seed);
                    self.tls.next = (u64::from(u16::from_le_bytes([h[0], h[1]])) + 1) << 16;
                }
                self.tls.next += 1;
                let id = self.tls.next;
                self.tls.sessions.insert(id, Box::new(s));
                id as i64
            }
            Err(e) => self.tls_fail(fs::EINVAL, e),
        }
    }
}
