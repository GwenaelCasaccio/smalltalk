//! The machine code of regions kept from one run to the next, without files (#585): the entries,
//! their lookup by key and instructions, and the bytes to write. Compiled everywhere the JIT is,
//! `std` or not:
//! - with an operating system, `jitdisk.rs` (`st`: `native_cache_open`, `native_cache_save`) maps
//!   the `.native` files of the images directory and hands them here;
//! - without one, the host of the VM (the bare-metal kernel, `os/kernel`) loads the bytes itself
//!   and gives them with `native_memory_open` (a shipped, read-only cache and its own writable one),
//!   then takes back with `native_memory_take` the bytes to keep for the next boot.
//!
//! Cache bytes are untrusted until checked: the file's header and index when opened
//! (`nativefile::disk_index`, every size bounded by what remains), each region's data when it is
//! served (`Slot::verify`); a bad file or region is ignored and the region compiled instead.

use super::*;
use crate::vm::nativefile::{DISK_MAX_AGE, Out, Slot, disk_encode, disk_index, sig_bytes, sig_eq};

/// The bytes of a cache file (mapped from a file, or in memory) and its index.
pub(super) struct Mapped {
    data: Box<dyn AsRef<[u8]> + Send + Sync>,
    pub(super) slots: Vec<Slot>,
}

impl Mapped {
    /// The file of these bytes, if its header and index check.
    pub(super) fn new(data: Box<dyn AsRef<[u8]> + Send + Sync>) -> Option<Mapped> {
        let slots = disk_index((*data).as_ref())?;
        Some(Mapped { data, slots })
    }
    pub(super) fn bytes(&self) -> &[u8] {
        (*self.data).as_ref()
    }
}

enum Src {
    /// compiled during this run
    Own { sig: Vec<u64>, code: Vec<u8> },
    /// region `n` of the open file
    File(usize),
}

struct DiskEntry {
    key: (u64, u64),
    align: u64,
    age: u64,
    /// taken or compiled during this run (kept first when written)
    used: bool,
    /// data that do not match their checksum: never served nor written again
    bad: bool,
    src: Src,
}

/// A read-only file (#135, and the cache shipped in the bare-metal system's ISO): never written
/// again; its regions serve when the writable cache does not have them.
struct Shipped {
    file: Mapped,
    index: HashMap<(u64, u64), Vec<usize>>,
    /// regions whose data are damaged
    bad: BTreeSet<usize>,
}

pub(super) struct Disk {
    file: Option<Mapped>,
    shipped: Option<Shipped>,
    entries: Vec<DiskEntry>,
    index: HashMap<(u64, u64), Vec<usize>>,
    /// regions compiled during the run are kept (to be written)
    collect: bool,
    /// key of the bytes given by `native_memory_open` (none for files)
    mem_key: Option<[u8; 32]>,
}

impl Disk {
    /// Entry `i` has these instructions.
    fn same(&self, i: usize, sig: &[u64]) -> bool {
        match &self.entries[i].src {
            Src::Own { sig: s, .. } => s == sig,
            Src::File(n) => self.file.as_ref().is_some_and(|f| sig_eq(f.slots[*n].sig(f.bytes()), sig)),
        }
    }
    /// Entry `i` has these instructions (bytes).
    fn same_bytes(&self, i: usize, b: &[u8]) -> bool {
        match &self.entries[i].src {
            Src::Own { sig, .. } => sig_eq(b, sig),
            Src::File(n) => self.file.as_ref().is_some_and(|f| f.slots[*n].sig(f.bytes()) == b),
        }
    }
}

fn disk() -> &'static Mutex<Option<Disk>> {
    static D: OnceLock<Mutex<Option<Disk>>> = OnceLock::new();
    D.get_or_init(|| Mutex::new(None))
}

/// A cache is open and keeps the regions compiled now.
pub(super) fn disk_open() -> bool {
    disk().lock().map(|d| d.as_ref().is_some_and(|d| d.collect)).unwrap_or(false)
}

pub(super) fn disk_lookup(key: (u64, u64), sig: &[u64]) -> Option<(Vec<u8>, u64)> {
    let mut d = disk().lock().ok()?;
    let d = d.as_mut()?;
    let Some(found) = d
        .index
        .get(&key)
        .and_then(|v| v.iter().copied().find(|&i| !d.entries[i].bad && d.same(i, sig)))
    else {
        return shipped_lookup(d.shipped.as_mut()?, key, sig);
    };
    let code = match &d.entries[found].src {
        Src::Own { code, .. } => code.clone(),
        Src::File(n) => {
            let f = d.file.as_ref()?;
            let slot = &f.slots[*n];
            // data checked when served: a damaged region is never installed
            if !slot.verify(f.bytes()) {
                d.entries[found].bad = true;
                return None;
            }
            slot.code(f.bytes()).to_vec()
        }
    };
    let e = &mut d.entries[found];
    e.used = true;
    Some((code, e.align))
}

/// A region of the shipped file (data checked when served).
fn shipped_lookup(s: &mut Shipped, key: (u64, u64), sig: &[u64]) -> Option<(Vec<u8>, u64)> {
    let f = &s.file;
    let n = *s
        .index
        .get(&key)?
        .iter()
        .find(|&&n| !s.bad.contains(&n) && sig_eq(f.slots[n].sig(f.bytes()), sig))?;
    let slot = &f.slots[n];
    if !slot.verify(f.bytes()) {
        s.bad.insert(n);
        return None;
    }
    Some((slot.code(f.bytes()).to_vec(), slot.align))
}

pub(super) fn disk_add(key: (u64, u64), sig: &[u64], code: Vec<u8>, align: u64) {
    let Ok(mut d) = disk().lock() else { return };
    let Some(d) = d.as_mut() else { return };
    if !d.collect || d.index.get(&key).is_some_and(|v| v.iter().any(|&i| d.same(i, sig))) {
        return;
    }
    d.index.entry(key).or_default().push(d.entries.len());
    d.entries.push(DiskEntry {
        key,
        align,
        age: 0,
        used: true,
        bad: false,
        src: Src::Own { sig: sig.to_vec(), code },
    });
}

/// Opens a cache: the regions of `file` (writable: written again by `encode`), and keeps the
/// regions compiled from now on if `collect`. Replaces the cache open before.
pub(super) fn open(file: Option<Mapped>, collect: bool, mem_key: Option<[u8; 32]>) {
    let entries: Vec<DiskEntry> = file
        .iter()
        .flat_map(|f| f.slots.iter().enumerate())
        .map(|(n, s)| DiskEntry {
            key: s.key,
            align: s.align,
            age: s.age,
            used: false,
            bad: false,
            src: Src::File(n),
        })
        .collect();
    let mut index: HashMap<(u64, u64), Vec<usize>> = HashMap::new();
    for (i, e) in entries.iter().enumerate() {
        index.entry(e.key).or_default().push(i);
    }
    *disk().lock().unwrap_or_else(|e| e.into_inner()) = Some(Disk {
        file,
        shipped: None,
        entries,
        index,
        collect,
        mem_key,
    });
}

/// Adds the read-only file to the open cache. False if no cache is open.
pub(super) fn set_shipped(file: Mapped) -> bool {
    let mut d = disk().lock().unwrap_or_else(|e| e.into_inner());
    let Some(d) = d.as_mut() else { return false };
    let mut index: HashMap<(u64, u64), Vec<usize>> = HashMap::new();
    for (n, s) in file.slots.iter().enumerate() {
        index.entry(s.key).or_default().push(n);
    }
    d.shipped = Some(Shipped {
        file,
        index,
        bad: BTreeSet::new(),
    });
    true
}

/// Closes the cache (tests).
#[cfg(all(test, feature = "native"))]
pub(super) fn close() {
    *disk().lock().unwrap_or_else(|e| e.into_inner()) = None;
}

/// What `encode` wrote.
pub(super) struct Encoded {
    pub(super) data: Vec<u8>,
    pub(super) regions: usize,
    /// regions of `other` kept (written by another run since the cache was opened)
    pub(super) merged: usize,
}

/// Bytes of the open cache to write (`None` if nothing was used during the run, or, with
/// `only_new`, if nothing was compiled): the regions of this run, then the others from the most
/// recently used to the oldest, while the code stays under `max` bytes; a region unused for
/// `DISK_MAX_AGE` writes is dropped. `other`: the file as it is now (another run may have written
/// it since it was opened), whose new regions are kept too (merge).
pub(super) fn encode(other: Option<&Mapped>, max: usize, only_new: bool) -> Option<Encoded> {
    let d = disk().lock().ok()?;
    let d = d.as_ref()?;
    let wanted = |e: &DiskEntry| if only_new { matches!(e.src, Src::Own { .. }) } else { e.used };
    if !d.entries.iter().any(wanted) {
        return None;
    }
    // instructions of the regions compiled here, in bytes (the format keeps them so)
    let own: Vec<Vec<u8>> = d
        .entries
        .iter()
        .map(|e| match &e.src {
            Src::Own { sig, .. } => sig_bytes(sig),
            Src::File(_) => Vec::new(),
        })
        .collect();
    // a region taken from a file keeps its checksum (checked only when it serves): nothing
    // damaged is ever "blessed" by being written again
    let out_of = |i: usize, age: u64| -> Option<Out> {
        let e = &d.entries[i];
        Some(match &e.src {
            Src::Own { code, .. } => Out {
                key: e.key,
                align: e.align,
                age,
                sig: &own[i],
                code,
                hash: None,
            },
            Src::File(n) => {
                let f = d.file.as_ref()?;
                let s = &f.slots[*n];
                Out {
                    key: e.key,
                    align: e.align,
                    age,
                    sig: s.sig(f.bytes()),
                    code: s.code(f.bytes()),
                    hash: Some(s.hash),
                }
            }
        })
    };
    let mut order: Vec<Out> = (0..d.entries.len())
        .filter(|&i| d.entries[i].used && !d.entries[i].bad)
        .filter_map(|i| out_of(i, 0))
        .collect();
    let mut rest: Vec<Out> = (0..d.entries.len())
        .filter(|&i| !d.entries[i].used && !d.entries[i].bad && d.entries[i].age + 1 < DISK_MAX_AGE)
        .filter_map(|i| out_of(i, d.entries[i].age + 1))
        .collect();
    let mut merged = 0;
    if let Some(f) = other {
        for s in &f.slots {
            let sig = s.sig(f.bytes());
            if s.age < DISK_MAX_AGE && !d.index.get(&s.key).is_some_and(|v| v.iter().any(|&i| d.same_bytes(i, sig))) {
                merged += 1;
                rest.push(Out {
                    key: s.key,
                    align: s.align,
                    age: s.age,
                    sig,
                    code: s.code(f.bytes()),
                    hash: Some(s.hash),
                });
            }
        }
    }
    rest.sort_by_key(|o| o.age);
    order.extend(rest);
    let mut kept = Vec::new();
    let mut size = 0;
    for o in order {
        // the index and the instructions count too
        let cost = o.code.len() + o.sig.len() + 128;
        if size + cost > max {
            break;
        }
        size += cost;
        kept.push(o);
    }
    Some(Encoded {
        data: disk_encode(&kept),
        regions: kept.len(),
        merged,
    })
}

// --- without files: the bytes handed by the host (the bare-metal kernel) ---

/// Bytes of a cache in memory (`native_memory_open`, `native_memory_take`): this magic, the key
/// (32 bytes: program, ISA, target, see `native_memory_key`), then a `.native` file.
const MEM_MAGIC: &[u8; 8] = b"VMNATM1\n";
const MEM_HEAD: usize = 8 + 32;

/// Key of the cache in memory of a program of fingerprint `salt`: the program and everything the
/// code of a region depends on besides its instructions (`code_desc`: ISA, its options and
/// extensions, the target's floating-point exits). `None` without a JIT.
pub fn native_memory_key(salt: &[u8]) -> Option<[u8; 32]> {
    let desc = code_desc()?;
    Some(crate::image::fingerprint(&[b"vm-native-mem 1", salt, desc.as_bytes()]))
}

/// The bytes after the header of a cache in memory, without copying them.
struct After(Vec<u8>);

impl AsRef<[u8]> for After {
    fn as_ref(&self) -> &[u8] {
        &self.0[MEM_HEAD..]
    }
}

/// A cache in memory checked against `key`: its file, or why it is ignored.
fn mem_file(bytes: Vec<u8>, key: &[u8; 32]) -> Result<Mapped, &'static str> {
    if bytes.len() < MEM_HEAD || &bytes[..8] != MEM_MAGIC {
        return Err("not a cache");
    }
    if bytes[8..MEM_HEAD] != key[..] {
        return Err("made for another program or processor");
    }
    Mapped::new(Box::new(After(bytes))).ok_or("invalid")
}

/// Opens the cache of a system without files (the bare-metal kernel) for a program of fingerprint
/// `salt`: `shipped`, read-only (the ISO's, never written), and `own`, the bytes that
/// `native_memory_take` gave at the end of a previous run; regions compiled from now on are kept
/// if `collect`. Returns notes (what was loaded or ignored, and why). Bytes that do not check (other
/// program or processor, damaged) are ignored: their regions are compiled again.
pub fn native_memory_open(salt: &[u8], shipped: Option<Vec<u8>>, own: Option<Vec<u8>>, collect: bool) -> Vec<String> {
    let Some(key) = native_memory_key(salt) else {
        return vec!["native code cache: no JIT".into()];
    };
    let mut notes = Vec::new();
    let mut load = |what: &str, bytes: Vec<u8>| -> Option<Mapped> {
        let len = bytes.len();
        match mem_file(bytes, &key) {
            Ok(f) => {
                notes.push(format!("{what} native code: {} regions ({len} bytes)", f.slots.len()));
                Some(f)
            }
            Err(why) => {
                notes.push(format!("{what} native code ignored: {why}"));
                None
            }
        }
    };
    let own = own.and_then(|b| load("saved", b));
    let shipped = shipped.and_then(|b| load("shipped", b));
    open(own, collect, Some(key));
    if let Some(s) = shipped {
        set_shipped(s);
    }
    notes
}

/// Bytes to give to `native_memory_open` at the next run (header and key included): the regions
/// compiled during this run, then the others of the own cache, the code under `max` bytes.
/// `None` if nothing was compiled since `native_memory_open` (nothing new to keep), or if no cache
/// in memory is open. Also a note.
pub fn native_memory_take(max: usize) -> Option<(Vec<u8>, String)> {
    let key = disk().lock().ok()?.as_ref()?.mem_key?;
    let e = encode(None, max.saturating_sub(MEM_HEAD), true)?;
    let mut out = Vec::with_capacity(MEM_HEAD + e.data.len());
    out.extend_from_slice(MEM_MAGIC);
    out.extend_from_slice(&key);
    out.extend_from_slice(&e.data);
    let note = format!("native code to keep: {} regions ({} bytes)", e.regions, out.len());
    Some((out, note))
}
