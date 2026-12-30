//! A file system on a block device, for the bare-metal system (epic #81, step 4): the files of
//! `MemFs` kept on a disk, so that the image store (pages addressed by content and manifests),
//! saved images, object databases and every other file survive a power-off.
//!
//! **Model.** The files live in memory (`MemFs`, every operation unchanged); the disk holds the
//! last *committed* state. A commit happens at each `FSYNC` that follows a change, and when the
//! host asks (`DiskFs::sync`, the kernel at power-off). A commit is atomic: after a power cut
//! during one, the disk gives back either the state before it or the state after it, never a mix.
//! That is more than `fsync` promises (it makes every change durable, not only the synced file),
//! which keeps the guarantees of the object database and the image store.
//!
//! **Format** (blocks of 4 KiB, all numbers little-endian):
//! - blocks 0 and 1: two superblock slots, written in turn (generation `g` goes to slot `g % 2`):
//!   magic `STDISK01`, version, block size, generation, size of the file system in blocks, the
//!   metadata's first block, its length in bytes and its SHA-256, then the SHA-256 of all that;
//! - the metadata (contiguous blocks): magic `STMETA01`, the generation, then one entry per
//!   directory (`d` path mode date), file (`f` path mode date size extents) and symbolic link
//!   (`l` path target); an extent is a run of blocks (first block, length in bytes, SHA-256 of
//!   its bytes); a file is the concatenation of its extents;
//! - everything else: extents of files, and free blocks.
//!
//! **Copy on write.** A commit never writes a block that the committed state uses: changed files
//! go to free blocks (an append adds an extent after the old ones), then the metadata, then a
//! flush, then the superblock of the next generation in the other slot, then a flush. A file
//! whose content did not change keeps its extents; so does a renamed file, or a copy (files with
//! the same content share their extents). Changes are found by a keyed hash (SipHash-1-3, key
//! chosen by the host) of each file at each commit: no file operation needs to be tracked.
//!
//! **Mount.** The valid superblock of the highest generation whose metadata and extents verify
//! (SHA-256) wins; otherwise the other slot. A disk whose first two blocks are zero is blank (a new
//! file system, written at the first commit); any other disk without a valid superblock is
//! refused, never formatted. The reader bounds every size by what the disk holds and the content
//! by a limit of memory, and fails only with `DiskError` (fuzzed: `fuzz/fuzz_targets/diskfs.rs`).

use crate::sys::prelude::*;

use crate::fs::{self, Fs, MemFs};
use alloc::collections::BTreeMap;

/// Block size of the file system (bytes).
pub const BLOCK: usize = 4096;
const MAGIC: &[u8; 8] = b"STDISK01";
const META_MAGIC: &[u8; 8] = b"STMETA01";
const VERSION: u32 = 1;
/// Smallest file system (blocks): two superblocks and a little room.
pub const MIN_BLOCKS: u64 = 16;
/// Largest metadata (bytes) and path or link target (bytes).
const META_MAX: u64 = 64 << 20;
const PATH_MAX: usize = 4096;
/// Blocks written by one extent at most (16 MiB): bounded device requests.
const EXTENT_BLOCKS: u64 = 4096;
/// Extents a file may have before a commit rewrites it whole (appends add one each).
const EXTENTS_MAX: usize = 64;
/// Bytes of a superblock before its own checksum.
const SUPER_LEN: usize = 80;

/// A device or format error (the only error of this module).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DiskError(pub String);

impl core::fmt::Display for DiskError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.write_str(&self.0)
    }
}

fn bad<T>(what: &str) -> Result<T, DiskError> {
    Err(DiskError(what.to_string()))
}

/// A disk seen in blocks of `BLOCK` bytes.
pub trait BlockDevice {
    /// Size in blocks.
    fn blocks(&self) -> u64;
    /// Reads `buf.len()` bytes from block `block` on (whole blocks are read; the end of the last
    /// one is dropped).
    fn read(&mut self, block: u64, buf: &mut [u8]) -> Result<(), DiskError>;
    /// Writes `data` from block `block` on, the rest of its last block filled with zeros.
    fn write(&mut self, block: u64, data: &[u8]) -> Result<(), DiskError>;
    /// Makes every write done so far durable (the drive's cache flushed).
    fn flush(&mut self) -> Result<(), DiskError>;
}

/// A disk in memory, for tests and the fuzzer, which can simulate a power cut: after `cut_after`
/// block writes, the next writes are lost (with `torn`, the block written at the cut keeps only
/// its first half).
#[derive(Clone, Default)]
pub struct MemDisk {
    pub data: Vec<u8>,
    pub cut_after: Option<u64>,
    pub torn: bool,
    /// Blocks written so far (all of them, lost ones included).
    pub writes: u64,
    pub flushes: u64,
}

impl MemDisk {
    pub fn new(blocks: u64) -> MemDisk {
        MemDisk {
            data: vec![0; blocks as usize * BLOCK],
            ..MemDisk::default()
        }
    }
}

impl BlockDevice for MemDisk {
    fn blocks(&self) -> u64 {
        (self.data.len() / BLOCK) as u64
    }

    fn read(&mut self, block: u64, buf: &mut [u8]) -> Result<(), DiskError> {
        let start = (block as usize)
            .checked_mul(BLOCK)
            .filter(|s| s.saturating_add(buf.len()) <= self.data.len());
        let Some(start) = start else { return bad("read outside the disk") };
        buf.copy_from_slice(&self.data[start..start + buf.len()]);
        Ok(())
    }

    fn write(&mut self, block: u64, data: &[u8]) -> Result<(), DiskError> {
        let n = data.len().div_ceil(BLOCK);
        if block.saturating_add(n as u64) > self.blocks() {
            return bad("write outside the disk");
        }
        for i in 0..n {
            let mut b = [0u8; BLOCK];
            let src = &data[i * BLOCK..data.len().min((i + 1) * BLOCK)];
            b[..src.len()].copy_from_slice(src);
            let at = (block as usize + i) * BLOCK;
            match self.cut_after {
                Some(c) if self.writes > c => {}
                Some(c) if self.writes == c => {
                    if self.torn {
                        self.data[at..at + BLOCK / 2].copy_from_slice(&b[..BLOCK / 2]);
                    }
                }
                _ => self.data[at..at + BLOCK].copy_from_slice(&b),
            }
            self.writes += 1;
        }
        Ok(())
    }

    fn flush(&mut self) -> Result<(), DiskError> {
        self.flushes += 1;
        Ok(())
    }
}

/// SipHash-1-3 of `data` under `key`: finds the files a commit must write.
pub fn siphash(key: (u64, u64), data: &[u8]) -> u64 {
    let mut v = [
        key.0 ^ 0x736f_6d65_7073_6575,
        key.1 ^ 0x646f_7261_6e64_6f6d,
        key.0 ^ 0x6c79_6765_6e65_7261,
        key.1 ^ 0x7465_6462_7974_6573,
    ];
    fn round(v: &mut [u64; 4]) {
        v[0] = v[0].wrapping_add(v[1]);
        v[1] = v[1].rotate_left(13) ^ v[0];
        v[0] = v[0].rotate_left(32);
        v[2] = v[2].wrapping_add(v[3]);
        v[3] = v[3].rotate_left(16) ^ v[2];
        v[0] = v[0].wrapping_add(v[3]);
        v[3] = v[3].rotate_left(21) ^ v[0];
        v[2] = v[2].wrapping_add(v[1]);
        v[1] = v[1].rotate_left(17) ^ v[2];
        v[2] = v[2].rotate_left(32);
    }
    let (words, tail) = data.as_chunks::<8>();
    for c in words {
        let m = u64::from_le_bytes(*c);
        v[3] ^= m;
        round(&mut v);
        v[0] ^= m;
    }
    let mut last = [0u8; 8];
    last[..tail.len()].copy_from_slice(tail);
    let m = u64::from_le_bytes(last) | ((data.len() as u64) << 56);
    v[3] ^= m;
    round(&mut v);
    v[0] ^= m;
    v[2] ^= 0xff;
    for _ in 0..3 {
        round(&mut v);
    }
    v[0] ^ v[1] ^ v[2] ^ v[3]
}

/// A run of blocks holding `len` bytes of a file.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Extent {
    start: u64,
    len: u64,
    sha: [u8; 32],
}

fn blocks_of(len: u64) -> u64 {
    len.div_ceil(BLOCK as u64)
}

/// A committed file: its size, keyed hash (not on disk) and extents.
#[derive(Clone)]
struct FileRec {
    size: u64,
    hash: u64,
    extents: Vec<Extent>,
}

/// One bit per block.
#[derive(Clone)]
struct Bitmap(Vec<u64>);

impl Bitmap {
    fn new(blocks: u64) -> Bitmap {
        Bitmap(vec![0; blocks.div_ceil(64) as usize])
    }
    fn get(&self, b: u64) -> bool {
        self.0[(b / 64) as usize] & (1 << (b % 64)) != 0
    }
    fn set_run(&mut self, start: u64, n: u64) {
        for b in start..start + n {
            self.0[(b / 64) as usize] |= 1 << (b % 64);
        }
    }
    fn count(&self) -> u64 {
        self.0.iter().map(|w| u64::from(w.count_ones())).sum()
    }
}

/// Blocks for a commit: free in the committed state and not yet taken by this commit.
struct Alloc<'a> {
    committed: &'a Bitmap,
    taken: Bitmap,
    cursor: u64,
    total: u64,
}

impl Alloc<'_> {
    fn free(&self, b: u64) -> bool {
        !self.committed.get(b) && !self.taken.get(b)
    }

    /// A run of free blocks, `want` long at most (first fit from the cursor, once around).
    fn run(&mut self, want: u64) -> Option<(u64, u64)> {
        let span = self.total - 2;
        for i in 0..span {
            let b = 2 + (self.cursor - 2 + i) % span;
            if self.free(b) {
                let mut n = 1;
                while n < want && b + n < self.total && self.free(b + n) {
                    n += 1;
                }
                self.taken.set_run(b, n);
                self.cursor = if b + n >= self.total { 2 } else { b + n };
                return Some((b, n));
            }
        }
        None
    }

    /// `n` contiguous free blocks.
    fn contiguous(&mut self, n: u64) -> Option<u64> {
        let mut b = 2;
        while b + n <= self.total {
            match (b..b + n).find(|&x| !self.free(x)) {
                None => {
                    self.taken.set_run(b, n);
                    return Some(b);
                }
                Some(x) => b = x + 1,
            }
        }
        None
    }

    fn keep(&mut self, extents: &[Extent]) {
        for e in extents {
            self.taken.set_run(e.start, blocks_of(e.len));
        }
    }
}

enum CommitError {
    NoSpace,
    Device(DiskError),
}

impl From<DiskError> for CommitError {
    fn from(e: DiskError) -> Self {
        CommitError::Device(e)
    }
}

/// Writes `bytes` to new extents.
fn write_extents(dev: &mut dyn BlockDevice, alloc: &mut Alloc<'_>, bytes: &[u8]) -> Result<Vec<Extent>, CommitError> {
    let mut out = Vec::new();
    let mut rest = bytes;
    while !rest.is_empty() {
        let (start, n) = alloc
            .run(blocks_of(rest.len() as u64).min(EXTENT_BLOCKS))
            .ok_or(CommitError::NoSpace)?;
        let len = (n as usize * BLOCK).min(rest.len());
        let (chunk, tail) = rest.split_at(len);
        dev.write(start, chunk)?;
        out.push(Extent {
            start,
            len: len as u64,
            sha: crate::sha256::digest_pure(chunk),
        });
        rest = tail;
    }
    Ok(out)
}

/// Little-endian writer.
struct W(Vec<u8>);

impl W {
    fn u8(&mut self, v: u8) {
        self.0.push(v);
    }
    fn u32(&mut self, v: u32) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    fn u64(&mut self, v: u64) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    fn text(&mut self, s: &str) {
        self.u32(s.len() as u32);
        self.0.extend_from_slice(s.as_bytes());
    }
}

/// Bounded reader: every length is checked against what remains.
struct R<'a>(&'a [u8]);

impl<'a> R<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8], DiskError> {
        if self.0.len() < n {
            return bad("metadata cut short");
        }
        let (a, b) = self.0.split_at(n);
        self.0 = b;
        Ok(a)
    }
    fn u8(&mut self) -> Result<u8, DiskError> {
        Ok(self.take(1)?[0])
    }
    fn u32(&mut self) -> Result<u32, DiskError> {
        Ok(u32::from_le_bytes(self.take(4)?.try_into().unwrap()))
    }
    fn u64(&mut self) -> Result<u64, DiskError> {
        Ok(u64::from_le_bytes(self.take(8)?.try_into().unwrap()))
    }
    fn text(&mut self) -> Result<String, DiskError> {
        let n = self.u32()? as usize;
        if n > PATH_MAX {
            return bad("path too long");
        }
        String::from_utf8(self.take(n)?.to_vec()).or_else(|_| bad("path not in UTF-8"))
    }
}

/// A superblock slot.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Super {
    generation: u64,
    blocks: u64,
    meta_start: u64,
    meta_len: u64,
    meta_sha: [u8; 32],
}

fn encode_super(s: &Super) -> Vec<u8> {
    let mut w = W(Vec::with_capacity(BLOCK));
    w.0.extend_from_slice(MAGIC);
    w.u32(VERSION);
    w.u32(BLOCK as u32);
    w.u64(s.generation);
    w.u64(s.blocks);
    w.u64(s.meta_start);
    w.u64(s.meta_len);
    w.0.extend_from_slice(&s.meta_sha);
    let sha = crate::sha256::digest_pure(&w.0);
    w.0.extend_from_slice(&sha);
    w.0
}

fn decode_super(b: &[u8], device_blocks: u64) -> Result<Super, DiskError> {
    if b.len() < SUPER_LEN + 32 || &b[..8] != MAGIC {
        return bad("no superblock");
    }
    if crate::sha256::digest_pure(&b[..SUPER_LEN])[..] != b[SUPER_LEN..SUPER_LEN + 32] {
        return bad("superblock checksum");
    }
    let mut r = R(&b[8..SUPER_LEN]);
    if r.u32()? != VERSION || r.u32()? != BLOCK as u32 {
        return bad("unknown version or block size");
    }
    let s = Super {
        generation: r.u64()?,
        blocks: r.u64()?,
        meta_start: r.u64()?,
        meta_len: r.u64()?,
        meta_sha: r.take(32)?.try_into().unwrap(),
    };
    let meta_end = s.meta_start.checked_add(blocks_of(s.meta_len));
    // the next commit writes generation + 1
    if s.generation == u64::MAX
        || s.blocks < MIN_BLOCKS
        || s.blocks > device_blocks
        || s.meta_start < 2
        || s.meta_len > META_MAX
        || s.meta_len < 16
        || meta_end.is_none_or(|e| e > s.blocks)
    {
        return bad("superblock out of bounds");
    }
    Ok(s)
}

/// A volume read from the disk, before it goes into `MemFs`.
struct Volume {
    dirs: Vec<(String, Option<u32>, u64)>,
    files: Vec<(String, Option<u32>, u64, Vec<Extent>)>,
    links: Vec<(String, String)>,
}

fn mode_of(m: u32) -> Option<u32> {
    (m != u32::MAX).then_some(m & 0o7777)
}

fn encode_meta(generation: u64, mem: &MemFs, recs: &BTreeMap<String, FileRec>) -> Vec<u8> {
    let mut w = W(Vec::new());
    w.0.extend_from_slice(META_MAGIC);
    w.u64(generation);
    for (p, mode, t) in mem.disk_dirs() {
        w.u8(b'd');
        w.text(p);
        w.u32(mode.unwrap_or(u32::MAX));
        w.u64(t);
    }
    for (p, _, mode, t) in mem.disk_files() {
        let rec = &recs[p];
        w.u8(b'f');
        w.text(p);
        w.u32(mode.unwrap_or(u32::MAX));
        w.u64(t);
        w.u64(rec.size);
        w.u32(rec.extents.len() as u32);
        for e in &rec.extents {
            w.u64(e.start);
            w.u64(e.len);
            w.0.extend_from_slice(&e.sha);
        }
    }
    for (l, t) in mem.disk_links() {
        w.u8(b'l');
        w.text(l);
        w.text(t);
    }
    w.0
}

/// Parses the metadata of generation `generation` on a file system of `blocks` blocks; the sizes
/// of the files add up to `limit` bytes at most.
fn decode_meta(bytes: &[u8], generation: u64, blocks: u64, limit: u64) -> Result<Volume, DiskError> {
    let mut r = R(bytes);
    if r.take(8)? != META_MAGIC || r.u64()? != generation {
        return bad("metadata of another generation");
    }
    let mut v = Volume {
        dirs: Vec::new(),
        files: Vec::new(),
        links: Vec::new(),
    };
    let mut total: u64 = 0;
    while !r.0.is_empty() {
        match r.u8()? {
            b'd' => {
                let p = r.text()?;
                let mode = mode_of(r.u32()?);
                v.dirs.push((p, mode, r.u64()?));
            }
            b'f' => {
                let p = r.text()?;
                let mode = mode_of(r.u32()?);
                let t = r.u64()?;
                let size = r.u64()?;
                let n = r.u32()? as usize;
                // 48 bytes per extent: bounded by what remains
                if n > r.0.len() / 48 {
                    return bad("too many extents");
                }
                total = total
                    .checked_add(size)
                    .filter(|&t| t <= limit)
                    .ok_or_else(|| DiskError("files larger than memory".into()))?;
                let mut extents = Vec::with_capacity(n);
                let mut sum: u64 = 0;
                for _ in 0..n {
                    let e = Extent {
                        start: r.u64()?,
                        len: r.u64()?,
                        sha: r.take(32)?.try_into().unwrap(),
                    };
                    let end = e.start.checked_add(blocks_of(e.len));
                    if e.len == 0 || e.start < 2 || end.is_none_or(|x| x > blocks) {
                        return bad("extent out of bounds");
                    }
                    sum = sum.checked_add(e.len).ok_or_else(|| DiskError("file size".into()))?;
                    extents.push(e);
                }
                if sum != size {
                    return bad("extents do not add up to the file size");
                }
                v.files.push((p, mode, t, extents));
            }
            b'l' => {
                let l = r.text()?;
                v.links.push((l, r.text()?));
            }
            _ => return bad("unknown metadata entry"),
        }
    }
    Ok(v)
}

/// The files of a `MemFs` kept on a block device (see the module's documentation).
pub struct DiskFs<D: BlockDevice> {
    mem: MemFs,
    dev: D,
    key: (u64, u64),
    /// Generation of the committed state (0: nothing on the disk yet).
    generation: u64,
    /// Size of the file system in blocks.
    blocks: u64,
    /// The committed files.
    files: BTreeMap<String, FileRec>,
    /// Blocks of the committed state (superblocks, metadata, extents).
    used: Bitmap,
    /// A change since the last commit.
    dirty: bool,
}

/// How `DiskFs::mount` found the disk.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mounted {
    /// Blank: a new file system, written at the first commit.
    Blank,
    /// The state of this generation.
    Generation(u64),
}

impl<D: BlockDevice> DiskFs<D> {
    /// Reads the file system of `dev` into `mem` (normally empty), whose files then go to the
    /// disk at each commit; `key` keys the change detection (random on a real machine); the files
    /// must fit in `limit` bytes. A disk that is neither blank nor ours is refused untouched.
    pub fn mount(mut dev: D, mut mem: MemFs, key: (u64, u64), limit: u64) -> Result<(DiskFs<D>, Mounted), DiskError> {
        let total = dev.blocks();
        if total < MIN_BLOCKS {
            return bad("disk too small");
        }
        let mut head = vec![0u8; 2 * BLOCK];
        dev.read(0, &mut head)?;
        let mut supers: Vec<Super> = [&head[..BLOCK], &head[BLOCK..]]
            .iter()
            .filter_map(|b| decode_super(b, total).ok())
            .collect();
        if supers.is_empty() {
            if head.iter().any(|&b| b != 0) {
                return bad("not a disk of this system (and not blank)");
            }
            let mut used = Bitmap::new(total);
            used.set_run(0, 2);
            let fs = DiskFs {
                mem,
                dev,
                key,
                generation: 0,
                blocks: total,
                files: BTreeMap::new(),
                used,
                dirty: true,
            };
            return Ok((fs, Mounted::Blank));
        }
        supers.sort_by_key(|s| core::cmp::Reverse(s.generation));
        let mut last = DiskError("no superblock".into());
        for s in supers {
            match Self::read_volume(&mut dev, &s, limit) {
                Ok((vol, contents)) => {
                    // the tree is checked on an empty system first: `mem` stays untouched on error
                    let mut probe = MemFs::new();
                    if let Err(e) = Self::restore(&mut probe, &vol, vol.files.iter().map(|_| Vec::new()).collect()) {
                        last = e;
                        continue;
                    }
                    let mut files = BTreeMap::new();
                    for ((p, _, _, extents), c) in vol.files.iter().zip(&contents) {
                        let rec = FileRec {
                            size: c.len() as u64,
                            hash: siphash(key, c),
                            extents: extents.clone(),
                        };
                        files.insert(p.clone(), rec);
                    }
                    Self::restore(&mut mem, &vol, contents)?;
                    let mut used = Bitmap::new(total);
                    used.set_run(0, 2);
                    used.set_run(s.meta_start, blocks_of(s.meta_len));
                    for r in files.values() {
                        for e in &r.extents {
                            used.set_run(e.start, blocks_of(e.len));
                        }
                    }
                    let fs = DiskFs {
                        mem,
                        dev,
                        key,
                        generation: s.generation,
                        blocks: s.blocks,
                        files,
                        used,
                        dirty: false,
                    };
                    return Ok((fs, Mounted::Generation(s.generation)));
                }
                Err(e) => last = e,
            }
        }
        Err(last)
    }

    /// The metadata of `s` and the contents of its files, every checksum verified.
    fn read_volume(dev: &mut D, s: &Super, limit: u64) -> Result<(Volume, Vec<Vec<u8>>), DiskError> {
        let mut meta = vec![0u8; s.meta_len as usize];
        dev.read(s.meta_start, &mut meta)?;
        if crate::sha256::digest_pure(&meta) != s.meta_sha {
            return bad("metadata checksum");
        }
        let vol = decode_meta(&meta, s.generation, s.blocks, limit)?;
        let mut contents = Vec::with_capacity(vol.files.len());
        for (_, _, _, extents) in &vol.files {
            let mut c = Vec::with_capacity(extents.iter().map(|e| e.len as usize).sum());
            for e in extents {
                let at = c.len();
                c.resize(at + e.len as usize, 0);
                dev.read(e.start, &mut c[at..])?;
                if crate::sha256::digest_pure(&c[at..]) != e.sha {
                    return bad("file checksum");
                }
            }
            contents.push(c);
        }
        Ok((vol, contents))
    }

    fn restore(mem: &mut MemFs, vol: &Volume, contents: Vec<Vec<u8>>) -> Result<(), DiskError> {
        for (p, mode, t) in &vol.dirs {
            if !mem.restore_dir(p, *mode, *t) {
                return bad("bad directory entry");
            }
        }
        for ((p, mode, t, _), c) in vol.files.iter().zip(contents) {
            if !mem.restore_file(p, c, *mode, *t) {
                return bad("bad file entry");
            }
        }
        for (l, t) in &vol.links {
            if !mem.restore_link(l, t) {
                return bad("bad link entry");
            }
        }
        Ok(())
    }

    /// Commits the current state if it changed since the last commit.
    pub fn sync(&mut self) -> Result<(), DiskError> {
        if !self.dirty {
            return Ok(());
        }
        match self.commit() {
            Ok(()) => Ok(()),
            Err(CommitError::NoSpace) => bad("disk full"),
            Err(CommitError::Device(e)) => Err(e),
        }
    }

    fn commit(&mut self) -> Result<(), CommitError> {
        let generation = self.generation + 1;
        let mut alloc = Alloc {
            committed: &self.used,
            taken: Bitmap::new(self.blocks),
            cursor: 2,
            total: self.blocks,
        };
        alloc.taken.set_run(0, 2);
        let by_content: BTreeMap<(u64, u64), &FileRec> = self.files.values().map(|r| ((r.size, r.hash), r)).collect();
        let mut recs: BTreeMap<String, FileRec> = BTreeMap::new();
        for (p, content, _, _) in self.mem.disk_files() {
            let size = content.len() as u64;
            let hash = siphash(self.key, content);
            let old = self.files.get(p);
            let rec = if let Some(r) = old.filter(|r| r.size == size && r.hash == hash) {
                r.clone()
            } else if let Some(r) = by_content.get(&(size, hash)) {
                // renamed or copied
                (*r).clone()
            } else if let Some(r) = old.filter(|r| {
                r.size > 0 && r.size < size && r.extents.len() < EXTENTS_MAX && siphash(self.key, &content[..r.size as usize]) == r.hash
            }) {
                // appended to: the old extents, then the new bytes
                alloc.keep(&r.extents);
                let mut extents = r.extents.clone();
                extents.extend(write_extents(&mut self.dev, &mut alloc, &content[r.size as usize..])?);
                FileRec { size, hash, extents }
            } else {
                let extents = write_extents(&mut self.dev, &mut alloc, content)?;
                FileRec { size, hash, extents }
            };
            alloc.keep(&rec.extents);
            recs.insert(p.to_string(), rec);
        }
        let meta = encode_meta(generation, &self.mem, &recs);
        if meta.len() as u64 > META_MAX {
            return Err(CommitError::NoSpace);
        }
        let meta_start = alloc.contiguous(blocks_of(meta.len() as u64)).ok_or(CommitError::NoSpace)?;
        self.dev.write(meta_start, &meta)?;
        self.dev.flush()?;
        let s = Super {
            generation,
            blocks: self.blocks,
            meta_start,
            meta_len: meta.len() as u64,
            meta_sha: crate::sha256::digest_pure(&meta),
        };
        self.dev.write(generation % 2, &encode_super(&s))?;
        self.dev.flush()?;
        self.used = alloc.taken;
        self.files = recs;
        self.generation = generation;
        self.dirty = false;
        Ok(())
    }

    /// Generation of the committed state (0: nothing written yet).
    pub fn generation(&self) -> u64 {
        self.generation
    }

    /// Size of the file system and its free space, in bytes.
    pub fn space(&self) -> (u64, u64) {
        let b = BLOCK as u64;
        (self.blocks * b, (self.blocks - self.used.count()) * b)
    }

    pub fn mem(&mut self) -> &mut MemFs {
        &mut self.mem
    }

    pub fn device(&mut self) -> &mut D {
        &mut self.dev
    }

    pub fn into_device(self) -> D {
        self.dev
    }
}

// --- the host's area (#585): blocks at the end of the disk, outside the file system ---

/// Blocks kept at the end of a disk of `total` blocks for its host, outside the file system: the
/// bare-metal kernel keeps its native code cache there, out of reach of every file operation (its
/// content runs in ring 0, so a file capability must never write it). A quarter of the disk, at
/// most 128 MiB; none on a disk under 16 MiB.
pub fn host_area_blocks(total: u64) -> u64 {
    if total < (16 << 20) / BLOCK as u64 {
        0
    } else {
        (total / 4).min((128 << 20) / BLOCK as u64)
    }
}

/// A device seen through its first `blocks` blocks only: the file system's view of a disk whose
/// end is the host's area. A request beyond them fails.
pub struct Head<D: BlockDevice> {
    pub dev: D,
    pub blocks: u64,
}

impl<D: BlockDevice> Head<D> {
    fn inside(&self, block: u64, len: usize) -> Result<(), DiskError> {
        let n = (len as u64).div_ceil(BLOCK as u64);
        if block.checked_add(n).is_none_or(|end| end > self.blocks) {
            return bad("outside the file system's part of the disk");
        }
        Ok(())
    }
}

impl<D: BlockDevice> BlockDevice for Head<D> {
    fn blocks(&self) -> u64 {
        self.blocks.min(self.dev.blocks())
    }
    fn read(&mut self, block: u64, buf: &mut [u8]) -> Result<(), DiskError> {
        self.inside(block, buf.len())?;
        self.dev.read(block, buf)
    }
    fn write(&mut self, block: u64, data: &[u8]) -> Result<(), DiskError> {
        self.inside(block, data.len())?;
        self.dev.write(block, data)
    }
    fn flush(&mut self) -> Result<(), DiskError> {
        self.dev.flush()
    }
}

/// The size of the file system on `dev` as its valid superblocks say (the largest), `None` if it
/// has none (blank, or not ours).
pub fn formatted_blocks<D: BlockDevice>(dev: &mut D) -> Result<Option<u64>, DiskError> {
    let total = dev.blocks();
    if total < 2 {
        return Ok(None);
    }
    let mut head = vec![0u8; 2 * BLOCK];
    dev.read(0, &mut head)?;
    Ok([&head[..BLOCK], &head[BLOCK..]]
        .iter()
        .filter_map(|b| decode_super(b, total).ok())
        .map(|s| s.blocks)
        .max())
}

/// Where a file system of `fs_blocks` (`None`: blank) leaves the host's area on a disk of `total`
/// blocks: `(first block, blocks)`, or `None` when the file system takes the whole disk (one
/// formatted before the area existed: no area then).
pub fn host_area(total: u64, fs_blocks: Option<u64>) -> Option<(u64, u64)> {
    let area = host_area_blocks(total);
    let start = total - area;
    (area >= 2 && fs_blocks.is_none_or(|n| n <= start)).then_some((start, area))
}

const AREA_MAGIC: &[u8; 8] = b"STHOST01";
/// Bytes of the area's header before its own checksum: magic, length, checksum of the data.
const AREA_HEAD: usize = 8 + 8 + 32;

/// The bytes kept in the host's area (`host_area_write`): `Ok(None)` if it holds none (never
/// written), an error if they do not check (a write cut by a power loss, a damaged disk). Their
/// length is bounded by the area; both checksums (header, data) are verified.
pub fn host_area_read<D: BlockDevice>(dev: &mut D, (start, blocks): (u64, u64)) -> Result<Option<Vec<u8>>, DiskError> {
    let mut head = vec![0u8; BLOCK];
    dev.read(start, &mut head)?;
    if head.iter().all(|&b| b == 0) {
        return Ok(None);
    }
    if &head[..8] != AREA_MAGIC || crate::sha256::digest_pure(&head[..AREA_HEAD])[..] != head[AREA_HEAD..AREA_HEAD + 32] {
        return bad("header checksum");
    }
    let len = u64::from_le_bytes(head[8..16].try_into().unwrap());
    if len > (blocks - 1) * BLOCK as u64 {
        return bad("length out of bounds");
    }
    let mut data = vec![0u8; len as usize];
    dev.read(start + 1, &mut data)?;
    if crate::sha256::digest_pure(&data)[..] != head[16..48] {
        return bad("data checksum");
    }
    Ok(Some(data))
}

/// Keeps `data` in the host's area: the data, a flush, then the header that designates them and a
/// flush (a power loss before the header leaves a header that no longer matches: refused at the
/// next read, never half-read). Fails if they do not fit.
pub fn host_area_write<D: BlockDevice>(dev: &mut D, (start, blocks): (u64, u64), data: &[u8]) -> Result<(), DiskError> {
    if blocks < 2 || data.len() as u64 > (blocks - 1) * BLOCK as u64 {
        return bad("does not fit in the area");
    }
    dev.write(start + 1, data)?;
    dev.flush()?;
    let mut head = AREA_MAGIC.to_vec();
    head.extend((data.len() as u64).to_le_bytes());
    head.extend(crate::sha256::digest_pure(data));
    let sum = crate::sha256::digest_pure(&head);
    head.extend(sum);
    dev.write(start, &head)?;
    dev.flush()
}

/// A disk for the fuzzer (`fuzz/fuzz_targets/diskfs.rs`): `data` = the length of the metadata
/// (2 bytes), the metadata, then the bytes of the blocks from 2 on (32 blocks at most); a valid
/// superblock designates the metadata (its checksum computed here: random bytes would never pass
/// it), so the forged metadata reaches the parser and the tree checks.
pub fn fuzz_disk(data: &[u8]) -> MemDisk {
    let n = data.get(..2).map_or(0, |b| usize::from(u16::from_le_bytes([b[0], b[1]])));
    let rest = data.get(2..).unwrap_or(&[]);
    let (meta, blocks) = rest.split_at(n.min(rest.len()));
    let blocks = &blocks[..blocks.len().min(32 * BLOCK)];
    let meta_start = 2 + blocks_of(blocks.len() as u64);
    let total = (meta_start + blocks_of(meta.len() as u64)).max(MIN_BLOCKS);
    let mut d = MemDisk::new(total);
    d.data[2 * BLOCK..2 * BLOCK + blocks.len()].copy_from_slice(blocks);
    let at = meta_start as usize * BLOCK;
    d.data[at..at + meta.len()].copy_from_slice(meta);
    let generation = meta.get(8..16).map_or(1, |g| u64::from_le_bytes(g.try_into().unwrap()));
    let s = Super {
        generation,
        blocks: total,
        meta_start,
        meta_len: meta.len() as u64,
        meta_sha: crate::sha256::digest_pure(meta),
    };
    let slot = (generation % 2) as usize * BLOCK;
    let sb = encode_super(&s);
    d.data[slot..slot + sb.len()].copy_from_slice(&sb);
    d
}

/// The input of `fuzz_disk` for the newest generation of `disk` (fuzzer seeds), if it has one.
pub fn fuzz_input_of(disk: &MemDisk) -> Option<Vec<u8>> {
    let total = disk.blocks();
    let s = [0, 1]
        .iter()
        .filter_map(|&i| decode_super(disk.data.get(i * BLOCK..(i + 1) * BLOCK)?, total).ok())
        .max_by_key(|s| s.generation)?;
    let meta = &disk.data[s.meta_start as usize * BLOCK..][..s.meta_len as usize];
    let mut v = u16::try_from(meta.len()).ok()?.to_le_bytes().to_vec();
    v.extend_from_slice(meta);
    v.extend_from_slice(&disk.data[2 * BLOCK..disk.data.len().min(34 * BLOCK)]);
    Some(v)
}

/// The fuzzer's property: a disk mounts or fails with `DiskError`; once mounted, a change commits
/// and the disk mounts again with the same files.
pub fn fuzz_check(data: &[u8]) {
    let key = (3, 4);
    let Ok((mut fs, _)) = DiskFs::mount(fuzz_disk(data), MemFs::new(), key, 1 << 20) else {
        return;
    };
    fs.mem().call(fs::WRITE_FILE, b"/fuzz-written", b"x");
    fs.dirty = true;
    if fs.sync().is_err() {
        return;
    }
    let before = fs.mem().save_files();
    let (mut again, _) = DiskFs::mount(fs.into_device(), MemFs::new(), key, 1 << 20).expect("a committed disk mounts");
    assert_eq!(again.mem().save_files(), before, "the committed files read back");
}

/// Operations that change nothing on the disk.
fn read_only(op: u64) -> bool {
    matches!(
        op,
        fs::CWD
            | fs::CHDIR
            | fs::STAT_KIND
            | fs::STAT_SIZE
            | fs::STAT_MTIME
            | fs::READDIR
            | fs::READ_FILE
            | fs::GETENV
            | fs::LSTAT_KIND
            | fs::SETENV
            | fs::UNSETENV
            | fs::ENVLIST
            | fs::STAT_MODE
            | fs::READLINK
            | fs::STAT_OWNER
            | fs::DISK
            | fs::TIME
            | fs::READ_AT
            | fs::STAT_ALL
            | fs::READDIR_STAT
            | fs::CRYPTO
            | fs::FSYNC
            | fs::NET_LISTEN..=fs::NET_INFO | fs::NET_EVENTS
    )
}

impl<D: BlockDevice + Send> Fs for DiskFs<D> {
    fn set_notifier(&mut self, n: fs::Notifier) {
        self.mem.set_notifier(n);
    }

    fn busy(&self) -> bool {
        self.mem.busy()
    }

    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        if op == fs::DISK {
            let (total, free) = self.space();
            return (0, format!("{total} {free}").into_bytes());
        }
        let r = self.mem.call(op, a, b);
        if !read_only(op) {
            self.dirty = true;
        }
        if op == fs::FSYNC && r.0 >= 0 {
            return match self.sync() {
                Ok(()) => r,
                Err(e) if e.0 == "disk full" => (-fs::ENOSPC, Vec::new()),
                Err(_) => (-fs::EIO, Vec::new()),
            };
        }
        r
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: (u64, u64) = (1, 2);
    const LIMIT: u64 = 64 << 20;

    fn call(fs: &mut dyn Fs, op: u64, a: &str, b: &[u8]) -> i64 {
        fs.call(op, a.as_bytes(), b).0
    }

    /// Everything a `MemFs` keeps of files (`save_files`), to compare two states.
    fn state(fs: &mut DiskFs<MemDisk>) -> Vec<u8> {
        fs.mem().save_files()
    }

    fn mount(d: MemDisk) -> (DiskFs<MemDisk>, Mounted) {
        DiskFs::mount(d, MemFs::new(), KEY, LIMIT).unwrap()
    }

    fn populated() -> DiskFs<MemDisk> {
        let (mut fs, m) = mount(MemDisk::new(256));
        assert_eq!(m, Mounted::Blank);
        assert_eq!(call(&mut fs, fs::MKDIR, "/a", b""), 0);
        assert_eq!(call(&mut fs, fs::MKDIR, "/a/b", b""), 0);
        assert_eq!(call(&mut fs, fs::WRITE_FILE, "/a/x", b"hello"), 0);
        let big: Vec<u8> = (0..20_000u32).map(|i| (i * 7) as u8).collect();
        assert_eq!(call(&mut fs, fs::WRITE_FILE, "/a/b/big", &big), 0);
        assert_eq!(call(&mut fs, fs::WRITE_FILE, "/empty", b""), 0);
        assert_eq!(call(&mut fs, fs::CHMOD, "/a/x", b"384"), 0);
        assert_eq!(call(&mut fs, fs::SYMLINK, "/a/x", b"/l"), 0);
        assert_eq!(call(&mut fs, fs::FSYNC, "/a/x", b""), 0);
        fs
    }

    #[test]
    fn files_survive_a_remount() {
        let mut fs = populated();
        assert_eq!(fs.generation(), 1);
        let before = state(&mut fs);
        let (mut again, m) = mount(fs.into_device());
        assert_eq!(m, Mounted::Generation(1));
        assert_eq!(state(&mut again), before);
        assert_eq!(again.mem().call(fs::READ_FILE, b"/l", b"").1, b"hello");
        assert_eq!(again.mem().call(fs::STAT_MODE, b"/a/x", b"").0, 384);
    }

    #[test]
    fn nothing_is_written_before_a_sync_and_an_unchanged_state_is_not_rewritten() {
        let (mut fs, _) = mount(MemDisk::new(64));
        call(&mut fs, fs::WRITE_FILE, "/f", b"x");
        assert_eq!(fs.device().writes, 0);
        fs.sync().unwrap();
        let w = fs.device().writes;
        assert_eq!(call(&mut fs, fs::FSYNC, "/f", b""), 0);
        call(&mut fs, fs::READ_FILE, "/f", b"");
        fs.sync().unwrap();
        assert_eq!(fs.device().writes, w, "no change, no commit");
        assert_eq!(fs.generation(), 1);
    }

    #[test]
    fn unchanged_renamed_and_appended_files_keep_their_blocks() {
        let mut fs = populated();
        let w0 = fs.device().writes;
        // a rename and a copy: only the metadata and the superblock are written
        call(&mut fs, fs::RENAME, "/a/b/big", b"/a/big2");
        let big = fs.mem().call(fs::READ_FILE, b"/a/big2", b"").1;
        call(&mut fs, fs::WRITE_FILE, "/copy", &big);
        fs.sync().unwrap();
        assert_eq!(fs.device().writes - w0, 2);
        // an append writes the new bytes only (one block), then metadata and superblock
        let w1 = fs.device().writes;
        call(&mut fs, fs::APPEND_FILE, "/a/x", b" world");
        fs.sync().unwrap();
        assert_eq!(fs.device().writes - w1, 3);
        let before = state(&mut fs);
        let (mut again, _) = mount(fs.into_device());
        assert_eq!(state(&mut again), before);
        assert_eq!(again.mem().call(fs::READ_FILE, b"/a/x", b"").1, b"hello world");
    }

    #[test]
    fn a_power_cut_during_a_commit_leaves_the_old_or_the_new_state() {
        let mut fs = populated();
        let old = state(&mut fs);
        let disk = fs.device().clone();
        // what the next commit writes, without a cut
        let change = |fs: &mut DiskFs<MemDisk>| {
            call(fs, fs::WRITE_FILE, "/a/x", b"changed");
            call(fs, fs::APPEND_FILE, "/a/b/big", &[9; 5000]);
            call(fs, fs::UNLINK, "/empty", b"");
            call(fs, fs::MKDIR, "/new", b"");
            call(fs, fs::WRITE_FILE, "/new/f", &[1; 9000]);
            fs.sync().unwrap();
        };
        let (mut probe, _) = mount(disk.clone());
        let base = probe.device().writes;
        change(&mut probe);
        let total = probe.device().writes - base;
        let new = state(&mut probe);
        assert!(total >= 5);
        for torn in [false, true] {
            for cut in 0..=total {
                let mut d = disk.clone();
                d.cut_after = Some(d.writes + cut);
                d.torn = torn;
                let (mut fs, _) = mount(d);
                change(&mut fs);
                let mut d = fs.into_device();
                d.cut_after = None;
                let (mut after, _) = mount(d);
                let s = state(&mut after);
                if cut + 1 == total && torn {
                    // the superblock fits in the first sector: a torn last write committed it
                    assert!(s == old || s == new);
                } else if cut < total {
                    assert_eq!(s, old, "cut after {cut} of {total} writes (torn: {torn})");
                } else {
                    assert_eq!(s, new);
                }
            }
        }
    }

    #[test]
    fn a_full_disk_refuses_the_commit_and_keeps_the_old_state() {
        let (mut fs, _) = mount(MemDisk::new(MIN_BLOCKS));
        call(&mut fs, fs::WRITE_FILE, "/f", b"small");
        assert_eq!(call(&mut fs, fs::FSYNC, "/f", b""), 0);
        let old = state(&mut fs);
        call(&mut fs, fs::WRITE_FILE, "/g", &vec![1; 20 * BLOCK]);
        assert_eq!(call(&mut fs, fs::FSYNC, "/g", b""), -fs::ENOSPC);
        let (mut again, _) = mount(fs.into_device());
        assert_eq!(state(&mut again), old);
    }

    /// #585: the file system of a disk with a host area never reaches it, even full; the area's
    /// bytes are checked when read back.
    #[test]
    fn the_host_area_is_out_of_reach_of_the_file_system() {
        let total = (32 << 20) / BLOCK as u64;
        assert_eq!(host_area_blocks(total), total / 4);
        assert_eq!(host_area_blocks(1000), 0);
        let area = host_area(total, None).unwrap();
        assert_eq!(area, (total - total / 4, total / 4));
        // a file system on the whole disk (formatted before the area existed): no area
        assert_eq!(host_area(total, Some(total)), None);
        let mut disk = MemDisk::new(total);
        host_area_write(&mut disk, area, b"cache").unwrap();
        let (mut fs, _) = DiskFs::mount(Head { dev: disk, blocks: area.0 }, MemFs::new(), KEY, LIMIT).unwrap();
        // fill the file system until a commit fails
        let mut full = false;
        for i in 0..64 {
            call(&mut fs, fs::WRITE_FILE, &format!("/f{i}"), &vec![i as u8; 1 << 20]);
            if call(&mut fs, fs::FSYNC, &format!("/f{i}"), b"") == -fs::ENOSPC {
                full = true;
                break;
            }
        }
        assert!(full);
        let mut head = fs.into_device();
        assert!(head.write(area.0, b"x").is_err() && head.read(total - 1, &mut [0; 8]).is_err());
        let mut disk = head.dev;
        assert_eq!(formatted_blocks(&mut disk).unwrap(), Some(area.0));
        assert_eq!(host_area_read(&mut disk, area).unwrap().as_deref(), Some(&b"cache"[..]));
        // damaged data, a damaged header, a write cut before its header: refused
        let at = (area.0 as usize + 1) * BLOCK;
        disk.data[at] ^= 1;
        assert_eq!(host_area_read(&mut disk, area).unwrap_err().0, "data checksum");
        disk.data[at] ^= 1;
        disk.data[area.0 as usize * BLOCK + 9] ^= 1;
        assert_eq!(host_area_read(&mut disk, area).unwrap_err().0, "header checksum");
        disk.data[area.0 as usize * BLOCK + 9] ^= 1;
        disk.cut_after = Some(disk.writes + 1);
        host_area_write(&mut disk, area, b"longer cache").unwrap();
        assert_eq!(host_area_read(&mut disk, area).unwrap_err().0, "data checksum");
        assert!(host_area_write(&mut MemDisk::new(total), area, &vec![0; area.1 as usize * BLOCK]).is_err());
        assert_eq!(host_area_read(&mut MemDisk::new(total), area), Ok(None));
    }

    #[test]
    fn a_foreign_disk_is_refused_and_a_corrupt_slot_falls_back_to_the_other() {
        let mut d = MemDisk::new(64);
        d.data[100] = 1;
        assert!(DiskFs::mount(d, MemFs::new(), KEY, LIMIT).is_err());
        // two generations, then the newest superblock damaged: the older one is mounted
        let mut fs = populated();
        let old = state(&mut fs);
        call(&mut fs, fs::WRITE_FILE, "/a/x", b"two");
        fs.sync().unwrap();
        let mut d = fs.into_device();
        d.data[30] ^= 1; // slot 0 holds generation 2
        let (mut again, m) = mount(d);
        assert_eq!(m, Mounted::Generation(1));
        assert_eq!(state(&mut again), old);
    }

    #[test]
    fn a_damaged_file_block_falls_back_to_the_older_generation() {
        let mut fs = populated();
        call(&mut fs, fs::WRITE_FILE, "/fresh", &[5; 3 * BLOCK]);
        fs.sync().unwrap();
        let start = fs.files["/fresh"].extents[0].start as usize;
        let mut d = fs.into_device();
        d.data[start * BLOCK + 7] ^= 0x40;
        // generation 1 did not have /fresh and its blocks are intact
        let (mut again, m) = mount(d);
        assert_eq!(m, Mounted::Generation(1));
        assert_eq!(again.mem().call(fs::STAT_KIND, b"/fresh", b"").0, -fs::ENOENT);
    }

    #[test]
    fn the_space_answers_the_disk_operation() {
        let mut fs = populated();
        let (total, free) = fs.space();
        assert_eq!(total, 256 * BLOCK as u64);
        assert!(free < total && free > 200 * BLOCK as u64);
        assert_eq!(fs.call(fs::DISK, b"/", b"").1, format!("{total} {free}").into_bytes());
    }

    /// A short deterministic campaign of the fuzzer's property: real metadata (and the blocks of
    /// its files) with bytes changed, cut, or repeated.
    #[test]
    fn mutated_metadata_mounts_or_fails_cleanly() {
        let mut fs = populated();
        call(&mut fs, fs::WRITE_FILE, "/a/b/c", b"third");
        fs.sync().unwrap();
        let d = fs.into_device();
        let seed = fuzz_input_of(&d).unwrap();
        let n = usize::from(u16::from_le_bytes([seed[0], seed[1]]));
        let meta = seed[2..2 + n].to_vec();
        let blocks = seed[2 + n..].to_vec();
        let input = |meta: &[u8]| {
            let mut v = (meta.len() as u16).to_le_bytes().to_vec();
            v.extend_from_slice(meta);
            v.extend_from_slice(&blocks);
            v
        };
        // unchanged: the files are there
        let (mut ok, _) = DiskFs::mount(fuzz_disk(&input(&meta)), MemFs::new(), KEY, LIMIT).unwrap();
        assert_eq!(ok.mem().call(fs::READ_FILE, b"/a/b/c", b"").1, b"third");
        let mut x: u64 = 0x9e37_79b9_7f4a_7c15;
        let mut next = move || {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            x
        };
        for _ in 0..3000 {
            let mut m = meta.clone();
            match next() % 4 {
                0 => {
                    for _ in 0..1 + next() % 4 {
                        let i = (next() as usize) % m.len();
                        m[i] = next() as u8;
                    }
                }
                1 => m.truncate((next() as usize) % m.len()),
                2 => {
                    let i = 16 + (next() as usize) % (m.len() - 16);
                    let j = i + (next() as usize) % (m.len() - i);
                    let piece = m[i..j].to_vec();
                    m.splice(i..i, piece);
                }
                _ => {
                    // a length or count field set to a large value
                    let i = 16 + (next() as usize) % (m.len() - 24);
                    m[i..i + 4].copy_from_slice(&[0xff, 0xff, 0xff, 0x7f]);
                }
            }
            fuzz_check(&input(&m));
        }
    }

    #[test]
    fn siphash_depends_on_the_key_the_length_and_the_bytes() {
        let k = (0x0706050403020100, 0x0f0e0d0c0b0a0908);
        let h0 = siphash(k, b"");
        assert_ne!(h0, siphash(k, &[0]));
        assert_ne!(siphash(k, b"abc"), siphash((0, 0), b"abc"));
        assert_ne!(siphash(k, &[0; 8]), siphash(k, &[0; 9]));
        assert_eq!(h0, siphash(k, b""));
    }
}
