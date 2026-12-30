//! Tampons d'octets partagés entre VM (multicœur, étape 7 : #232), à la manière du
//! `SharedArrayBuffer` de JavaScript : un tableau d'octets tenu hors des mémoires des VM, **sans
//! pointeurs d'objets** (des octets et des mots de 64 bits seulement), que plusieurs VM lisent et
//! écrivent sans le copier ni le transférer. Op `fs::SHARED_BUFFER`, traitée par la VM.
//!
//! **Capacité** : chaque VM a sa table de tampons (`SharedTable`) ; elle ne se sert que de ceux
//! qu'elle a créés ou qu'on lui a donnés (`give` à un de ses enfants). Un numéro de tampon est le
//! même dans toutes les VM qui l'ont, mais le connaître ne donne rien. Une copie d'une VM
//! (`VM_SPAWN from=`) et une réplique n'en ont aucun (une réplique n'a pas l'op).
//!
//! **Mémoire** : les opérations atomiques (`load`, `store`, `cas`, `add`, `xchg`) sont
//! séquentiellement cohérentes ; les lectures et écritures d'octets (`read`, `write`) n'ont aucune
//! garantie d'ordre entre VM (deux écritures du même octet en même temps : l'une ou l'autre ; un
//! mot écrit en partie ne perd pas les octets voisins écrits par une autre VM). Dans la file
//! déterministe, les VM ne tournent qu'une à la fois : les accès sont ordonnés par elle.

use crate::sys::prelude::*;

use crate::sys::Mutex;
use alloc::collections::BTreeMap;
use alloc::sync::Arc;
use core::sync::atomic::{AtomicU64, Ordering};

use crate::fs;

/// Taille d'un tampon au plus (octets).
pub const MAX_SHARED_BYTES: u64 = 1 << 30;
/// Octets lus par une seule op `read` au plus.
pub const MAX_SHARED_READ: u64 = 1 << 24;

/// Un tampon : des mots atomiques (les octets en petit-boutiste dans chaque mot).
pub(crate) struct SharedBuf {
    words: Box<[AtomicU64]>,
    len: u64,
}

/// Les tampons qu'une VM peut utiliser, par numéro.
pub(crate) type SharedTable = Arc<Mutex<BTreeMap<u64, Arc<SharedBuf>>>>;

pub(crate) fn new_table() -> SharedTable {
    Arc::new(Mutex::new(BTreeMap::new()))
}

static NEXT_ID: AtomicU64 = AtomicU64::new(1);

impl SharedBuf {
    fn new(len: u64) -> Option<SharedBuf> {
        let n = usize::try_from(len.div_ceil(8)).ok()?;
        let mut v = Vec::new();
        v.try_reserve_exact(n).ok()?;
        v.resize_with(n, || AtomicU64::new(0));
        Some(SharedBuf {
            words: v.into_boxed_slice(),
            len,
        })
    }

    /// `[off, off + n)` dans le tampon.
    fn range_ok(&self, off: u64, n: u64) -> bool {
        off.checked_add(n).is_some_and(|e| e <= self.len)
    }

    /// Le mot aligné `off` (multiple de 8, dans le tampon).
    fn word(&self, off: u64) -> Option<&AtomicU64> {
        if !off.is_multiple_of(8) || !self.range_ok(off, 8) {
            return None;
        }
        self.words.get(usize::try_from(off / 8).ok()?)
    }

    fn read(&self, off: u64, n: u64) -> Vec<u8> {
        let mut out = Vec::with_capacity(n as usize);
        let mut p = off;
        let end = off + n;
        while p < end {
            let w = self.words[(p / 8) as usize].load(Ordering::Relaxed).to_le_bytes();
            let from = (p % 8) as usize;
            let to = (8u64.min(end - (p - p % 8))) as usize;
            out.extend_from_slice(&w[from..to]);
            p = p - p % 8 + 8;
        }
        out
    }

    fn write(&self, off: u64, bytes: &[u8]) {
        let mut p = off;
        let mut i = 0usize;
        while i < bytes.len() {
            let from = (p % 8) as usize;
            let take = (8 - from).min(bytes.len() - i);
            let w = &self.words[(p / 8) as usize];
            if take == 8 {
                let mut b = [0u8; 8];
                b.copy_from_slice(&bytes[i..i + 8]);
                w.store(u64::from_le_bytes(b), Ordering::Relaxed);
            } else {
                // mot écrit en partie : les autres octets gardent ce qu'une autre VM y a mis
                let mut mask = 0u64;
                let mut val = 0u64;
                for k in 0..take {
                    mask |= 0xff << (8 * (from + k));
                    val |= u64::from(bytes[i + k]) << (8 * (from + k));
                }
                let mut cur = w.load(Ordering::Relaxed);
                loop {
                    match w.compare_exchange_weak(cur, (cur & !mask) | val, Ordering::Relaxed, Ordering::Relaxed) {
                        Ok(_) => break,
                        Err(x) => cur = x,
                    }
                }
            }
            p += take as u64;
            i += take;
        }
    }
}

/// Ce que rend une commande : statut (`-errno`, ou positif) et éventuel résultat à lire par
/// `FETCH`, octets traités (à facturer).
pub(crate) struct Reply {
    pub(crate) status: i64,
    pub(crate) result: Option<Vec<u8>>,
    pub(crate) bytes: u64,
}

fn reply(status: i64) -> Reply {
    Reply {
        status,
        result: None,
        bytes: 0,
    }
}

fn text(v: i64) -> Reply {
    let r = v.to_string().into_bytes();
    Reply {
        status: r.len() as i64,
        result: Some(r),
        bytes: 0,
    }
}

/// Une commande de `fs::SHARED_BUFFER` (voir sa documentation) sur la table `table` ; `give` passe
/// par `give_to` (la table de l'enfant, ou `None` : enfant inconnu, ou sans table à lui).
pub(crate) fn command(table: &SharedTable, args: &str, data: &[u8], give_to: &dyn Fn(u64) -> Option<SharedTable>) -> Reply {
    let w: Vec<&str> = args.split_whitespace().collect();
    let num = |i: usize| w.get(i).and_then(|s| s.parse::<u64>().ok());
    let int = |i: usize| w.get(i).and_then(|s| s.parse::<i64>().ok());
    let get =
        |i: usize| -> Option<Arc<SharedBuf>> { num(i).and_then(|id| table.lock().unwrap_or_else(|e| e.into_inner()).get(&id).cloned()) };
    let Some(&cmd) = w.first() else { return reply(-fs::EINVAL) };
    let arity = match cmd {
        "new" | "size" | "drop" => 2,
        "read" | "cas" => {
            if cmd == "read" {
                4
            } else {
                5
            }
        }
        "write" | "load" | "give" => 3,
        "store" | "add" | "xchg" => 4,
        _ => return reply(-fs::EINVAL),
    };
    if w.len() != arity {
        return reply(-fs::EINVAL);
    }
    if cmd == "new" {
        let Some(n) = num(1).filter(|&n| n > 0) else {
            return reply(-fs::EINVAL);
        };
        if n > MAX_SHARED_BYTES {
            return reply(-fs::EFBIG);
        }
        let Some(b) = SharedBuf::new(n) else { return reply(-fs::EFBIG) };
        let id = NEXT_ID.fetch_add(1, Ordering::SeqCst);
        table.lock().unwrap_or_else(|e| e.into_inner()).insert(id, Arc::new(b));
        return reply(id as i64);
    }
    let Some(buf) = get(1) else { return reply(-fs::ENOENT) };
    match cmd {
        "size" => reply(buf.len as i64),
        "drop" => {
            table.lock().unwrap_or_else(|e| e.into_inner()).remove(&num(1).unwrap_or(0));
            reply(0)
        }
        "give" => {
            let Some(child) = num(2).and_then(give_to) else {
                return reply(-fs::ESRCH);
            };
            child.lock().unwrap_or_else(|e| e.into_inner()).insert(num(1).unwrap_or(0), buf);
            reply(0)
        }
        "read" => {
            let (Some(off), Some(n)) = (num(2), num(3)) else {
                return reply(-fs::EINVAL);
            };
            if n > MAX_SHARED_READ || !buf.range_ok(off, n) {
                return reply(-fs::EINVAL);
            }
            Reply {
                status: n as i64,
                result: Some(buf.read(off, n)),
                bytes: n,
            }
        }
        "write" => {
            let Some(off) = num(2) else { return reply(-fs::EINVAL) };
            if !buf.range_ok(off, data.len() as u64) {
                return reply(-fs::EINVAL);
            }
            buf.write(off, data);
            Reply {
                status: 0,
                result: None,
                bytes: data.len() as u64,
            }
        }
        _ => {
            let Some(word) = num(2).and_then(|o| buf.word(o)) else {
                return reply(-fs::EINVAL);
            };
            match cmd {
                "load" => text(word.load(Ordering::SeqCst) as i64),
                "store" => match int(3) {
                    Some(v) => {
                        word.store(v as u64, Ordering::SeqCst);
                        reply(0)
                    }
                    None => reply(-fs::EINVAL),
                },
                "xchg" => match int(3) {
                    Some(v) => text(word.swap(v as u64, Ordering::SeqCst) as i64),
                    None => reply(-fs::EINVAL),
                },
                "cas" => match (int(3), int(4)) {
                    (Some(e), Some(v)) => text(
                        match word.compare_exchange(e as u64, v as u64, Ordering::SeqCst, Ordering::SeqCst) {
                            Ok(old) | Err(old) => old as i64,
                        },
                    ),
                    _ => reply(-fs::EINVAL),
                },
                // "add" : dépassement → -EINVAL, mot inchangé (comme `FetchAdd` : pas de modulaire)
                _ => match int(3) {
                    Some(d) => {
                        let mut cur = word.load(Ordering::SeqCst);
                        loop {
                            let Some(n) = (cur as i64).checked_add(d) else {
                                return reply(-fs::EINVAL);
                            };
                            match word.compare_exchange(cur, n as u64, Ordering::SeqCst, Ordering::SeqCst) {
                                Ok(_) => break text(cur as i64),
                                Err(x) => cur = x,
                            }
                        }
                    }
                    None => reply(-fs::EINVAL),
                },
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(t: &SharedTable, a: &str, d: &[u8]) -> Reply {
        command(t, a, d, &|_| None)
    }

    #[test]
    fn bytes_words_and_atomics() {
        let t = new_table();
        let id = run(&t, "new 24", b"").status;
        assert!(id > 0);
        assert_eq!(run(&t, &format!("size {id}"), b"").status, 24);
        assert_eq!(run(&t, &format!("write {id} 3"), b"abcdefghij").status, 0);
        assert_eq!(run(&t, &format!("read {id} 0 16"), b"").result.unwrap(), b"\0\0\0abcdefghij\0\0\0");
        assert_eq!(run(&t, &format!("store {id} 16 -5"), b"").status, 0);
        assert_eq!(run(&t, &format!("load {id} 16"), b"").result.unwrap(), b"-5");
        assert_eq!(run(&t, &format!("add {id} 16 7"), b"").result.unwrap(), b"-5");
        assert_eq!(run(&t, &format!("cas {id} 16 1 9"), b"").result.unwrap(), b"2");
        assert_eq!(run(&t, &format!("cas {id} 16 2 9"), b"").result.unwrap(), b"2");
        assert_eq!(run(&t, &format!("xchg {id} 16 4"), b"").result.unwrap(), b"9");
        assert_eq!(run(&t, &format!("store {id} 16 {}", i64::MAX), b"").status, 0);
        assert_eq!(run(&t, &format!("add {id} 16 1"), b"").status, -fs::EINVAL);
        assert_eq!(
            run(&t, &format!("load {id} 16"), b"").result.unwrap(),
            i64::MAX.to_string().as_bytes()
        );
    }

    #[test]
    fn bounds_are_refused() {
        let t = new_table();
        let id = run(&t, "new 20", b"").status;
        for a in [
            format!("read {id} 0 21"),
            format!("read {id} 20 1"),
            format!("read {id} {} 1", u64::MAX),
            format!("write {id} 18"),
            format!("load {id} 4"),
            format!("load {id} 16"),
            format!("store {id} 24 1"),
            format!("cas {id} 8 1"),
            format!("add {id} 0 x"),
            "new 0".to_string(),
            "bogus 1".to_string(),
            String::new(),
        ] {
            let d: &[u8] = if a.starts_with("write") { b"abc" } else { b"" };
            assert!(run(&t, &a, d).status < 0, "{a}");
        }
        assert_eq!(run(&t, &format!("new {}", MAX_SHARED_BYTES + 1), b"").status, -fs::EFBIG);
        assert_eq!(run(&t, "size 999999", b"").status, -fs::ENOENT);
        // un tampon d'une autre table n'est pas utilisable ici
        let other = new_table();
        assert_eq!(run(&other, &format!("size {id}"), b"").status, -fs::ENOENT);
    }

    #[test]
    fn random_ranges_agree_with_a_plain_vector() {
        // fuzz des bornes : écritures et lectures au hasard comparées à un Vec<u8>
        let t = new_table();
        let n = 61u64;
        let id = run(&t, &format!("new {n}"), b"").status;
        let mut model = vec![0u8; n as usize];
        let mut s = 0x2545_F491_4F6C_DD1Du64;
        let mut next = |m: u64| {
            s ^= s << 13;
            s ^= s >> 7;
            s ^= s << 17;
            s % m
        };
        for _ in 0..5000 {
            let off = next(n + 4);
            let len = next(20);
            if next(2) == 0 {
                let bytes: Vec<u8> = (0..len).map(|_| next(256) as u8).collect();
                let r = run(&t, &format!("write {id} {off}"), &bytes);
                if off + len <= n {
                    assert_eq!(r.status, 0);
                    model[off as usize..(off + len) as usize].copy_from_slice(&bytes);
                } else {
                    assert_eq!(r.status, -fs::EINVAL);
                }
            } else {
                let r = run(&t, &format!("read {id} {off} {len}"), b"");
                if off + len <= n {
                    assert_eq!(r.result.unwrap(), &model[off as usize..(off + len) as usize]);
                } else {
                    assert_eq!(r.status, -fs::EINVAL);
                }
            }
        }
    }

    /// Sous WASI, pas de fils (une panique y arrête tout).
    #[cfg(feature = "native")]
    #[test]
    fn concurrent_adds_and_partial_writes_lose_nothing() {
        let t = new_table();
        let id = run(&t, "new 64", b"").status;
        std::thread::scope(|sc| {
            for k in 0..8u8 {
                let t = &t;
                sc.spawn(move || {
                    for _ in 0..1000 {
                        assert!(run(t, &format!("add {id} 0 1"), b"").status > 0);
                        // chaque fil écrit son propre octet d'un même mot
                        assert_eq!(run(t, &format!("write {id} {}", 8 + u64::from(k)), &[k + 1]).status, 0);
                    }
                });
            }
        });
        assert_eq!(run(&t, &format!("load {id} 0"), b"").result.unwrap(), b"8000");
        assert_eq!(run(&t, &format!("read {id} 8 8"), b"").result.unwrap(), [1, 2, 3, 4, 5, 6, 7, 8]);
    }
}
