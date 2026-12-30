//! Test bed of `MemFs` for long file operations (epic #573, step 1): injected faults, a quota (disk
//! full), read-only places, volumes (`EXDEV`), huge virtual files whose bytes are computed from
//! their offset (`memfs-pattern`) and sinks that keep only the size and a running digest of what is
//! written under them (`memfs-sink`). Everything is driven by simulated programs run through `EXEC`
//! (`memfs-quota`, `memfs-fault`, `memfs-readonly`, `memfs-volume`, `memfs-pattern`, `memfs-populate`,
//! `memfs-unpopulate`, `memfs-sink`,
//! `memfs-digest`), like `memfs-crash`; there is no new `Sys` op and nothing changes for `RealFs`.
//! Faults trigger on counts (calls, bytes), never on time, so runs stay deterministic.

use super::*;

/// Classes of operations a fault can target (`memfs-fault OP …`).
const FAULT_OPS: &[(&str, &[u64])] = &[
    ("read", &[READ_FILE, READ_AT]),
    ("write", &[WRITE_FILE, APPEND_FILE, WRITE_AT, TRUNCATE]),
    ("mkdir", &[MKDIR]),
    ("unlink", &[UNLINK]),
    ("rmdir", &[RMDIR]),
    ("rename", &[RENAME]),
    ("fsync", &[FSYNC]),
    ("chmod", &[CHMOD]),
    ("touch", &[TOUCH]),
    ("symlink", &[SYMLINK]),
    ("readdir", &[READDIR]),
    ("stat", &[STAT_KIND, LSTAT_KIND, STAT_SIZE, STAT_MTIME, STAT_MODE, STAT_OWNER]),
];

/// Largest number of faults, read-only places, volumes, sinks and patterns (arguments are bounded).
const MAX_ENTRIES: usize = 4096;

/// Operations refused under a read-only place.
const WRITE_OPS: &[u64] = &[
    WRITE_FILE,
    APPEND_FILE,
    WRITE_AT,
    TRUNCATE,
    MKDIR,
    UNLINK,
    RMDIR,
    RENAME,
    CHMOD,
    TOUCH,
    SYMLINK,
];

/// An injected fault: the operations `ops` on paths under `prefix` fail with `errno`, after `skip`
/// matching calls have succeeded and once `after` bytes have been moved by matching calls, `times`
/// times (`None` = forever).
#[derive(Clone, Debug)]
struct Fault {
    ops: &'static [u64],
    any: bool,
    prefix: String,
    errno: i64,
    after: Option<u64>,
    moved: u64,
    skip: u64,
    times: Option<u64>,
}

/// Running digest of a byte stream, independent of how the stream is cut (64-bit words, mixed).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Digest {
    h: u64,
    len: u64,
    buf: [u8; 8],
    nbuf: usize,
}

const MIX: u64 = 0x9E37_79B9_7F4A_7C15;

impl Digest {
    fn word(&mut self, w: u64) {
        self.h = (self.h ^ w).wrapping_mul(MIX).rotate_left(31) ^ (self.h >> 17);
    }

    pub fn absorb(&mut self, mut bytes: &[u8]) {
        self.len += bytes.len() as u64;
        if self.nbuf > 0 {
            let n = (8 - self.nbuf).min(bytes.len());
            self.buf[self.nbuf..self.nbuf + n].copy_from_slice(&bytes[..n]);
            self.nbuf += n;
            bytes = &bytes[n..];
            if self.nbuf < 8 {
                return;
            }
            let w = u64::from_le_bytes(self.buf);
            self.word(w);
            self.nbuf = 0;
        }
        let (words, rest) = bytes.as_chunks::<8>();
        for w in words {
            self.word(u64::from_le_bytes(*w));
        }
        self.buf[..rest.len()].copy_from_slice(rest);
        self.nbuf = rest.len();
    }

    /// `len hex` (the partial last word is padded with its length).
    pub fn hex(&self) -> String {
        let mut d = self.clone();
        if d.nbuf > 0 {
            let mut b = [0u8; 8];
            b[..d.nbuf].copy_from_slice(&d.buf[..d.nbuf]);
            d.word(u64::from_le_bytes(b) ^ ((d.nbuf as u64) << 56));
        }
        d.word(d.len);
        format!("{} {:016x}", self.len, d.h)
    }
}

/// Word `k` of the pattern of `seed` (splitmix64).
fn pattern_word(k: u64, seed: u64) -> u64 {
    let mut z = (k ^ seed).wrapping_add(MIX);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

/// Bytes `[pos, pos + len)` of the pattern of `seed` (the caller bounds `len`).
pub fn pattern_bytes(pos: u64, len: usize, seed: u64) -> Vec<u8> {
    let mut out = Vec::with_capacity(len);
    let mut o = pos;
    // up to the next word boundary
    while out.len() < len && !o.is_multiple_of(8) {
        out.push(pattern_word(o / 8, seed).to_le_bytes()[(o % 8) as usize]);
        o += 1;
    }
    while len - out.len() >= 8 {
        out.extend_from_slice(&pattern_word(o / 8, seed).to_le_bytes());
        o += 8;
    }
    while out.len() < len {
        out.push(pattern_word(o / 8, seed).to_le_bytes()[(o % 8) as usize]);
        o += 1;
    }
    out
}

/// Size and digest of a sink file.
#[derive(Clone, Debug, Default)]
pub struct Sunk {
    pub size: u64,
    pub digest: Digest,
}

/// State of the test bed (empty: `MemFs` behaves as before).
#[derive(Default)]
pub struct TestBed {
    quota: Option<u64>,
    faults: Vec<Fault>,
    readonly: Vec<String>,
    volumes: Vec<String>,
    sinks: Vec<String>,
    /// Virtual files: path → (size, seed); their entry in `files` stays empty.
    pub patterns: BTreeMap<String, (u64, u64)>,
    /// Files written under a sink: path → size and digest; their entry in `files` stays empty.
    pub sunk: BTreeMap<String, Sunk>,
}

/// `p` is `prefix` or below it (by components).
pub fn under(p: &str, prefix: &str) -> bool {
    prefix == "/" || p == prefix || (p.starts_with(prefix) && p.as_bytes().get(prefix.len()) == Some(&b'/'))
}

fn parse_u64(s: Option<&&str>) -> Option<u64> {
    let s = s?;
    if s.is_empty() || !s.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    s.parse().ok()
}

impl TestBed {
    pub fn is_readonly(&self, p: &str) -> bool {
        self.readonly.iter().any(|r| under(p, r))
    }

    fn volume_of(&self, p: &str) -> &str {
        self.volumes
            .iter()
            .filter(|v| under(p, v))
            .max_by_key(|v| v.len())
            .map_or("/", String::as_str)
    }

    pub fn in_sink(&self, p: &str) -> bool {
        self.sinks.iter().any(|s| under(p, s) && p != s)
    }

    pub fn quota(&self) -> Option<u64> {
        self.quota
    }

    /// Path-independent bytes moved by `op` (for `after BYTES`).
    fn moved(op: u64, b: &[u8], size: u64) -> u64 {
        match op {
            READ_AT => parse_range(b).map_or(0, |(pos, len)| len.min(size.saturating_sub(pos))),
            READ_FILE => size,
            WRITE_AT => parse_write_at(b).map_or(0, |(_, bytes)| bytes.len() as u64),
            WRITE_FILE | APPEND_FILE => b.len() as u64,
            _ => 0,
        }
    }

    /// The error of an injected fault for `op` on `p` (`size` = current size of `p` for reads).
    pub fn fault(&mut self, op: u64, p: &str, b: &[u8], size: u64) -> Option<i64> {
        let n = Self::moved(op, b, size);
        let mut hit = None;
        for (i, f) in self.faults.iter_mut().enumerate() {
            if !(f.any || f.ops.contains(&op)) || !under(p, &f.prefix) {
                continue;
            }
            if f.skip > 0 {
                f.skip -= 1;
                continue;
            }
            if let Some(after) = f.after
                && f.moved.saturating_add(n) <= after
            {
                f.moved += n;
                continue;
            }
            hit = Some((i, f.errno));
            break;
        }
        let (i, errno) = hit?;
        if let Some(t) = &mut self.faults[i].times {
            *t -= 1;
            if *t == 0 {
                self.faults.remove(i);
            }
        }
        Some(errno)
    }

    /// `memfs-fault OP PREFIX ERRNO [after BYTES] [skip N] [times N]`, `memfs-fault clear`.
    fn add_fault(&mut self, args: &[&str]) -> i64 {
        if args == ["clear"] {
            self.faults.clear();
            return 0;
        }
        if args.len() < 3 || self.faults.len() >= MAX_ENTRIES {
            return -EINVAL;
        }
        let (ops, any): (&'static [u64], bool) = match FAULT_OPS.iter().find(|(n, _)| *n == args[0]) {
            Some((_, ops)) => (ops, false),
            None if args[0] == "any" => (&[], true),
            None => return -EINVAL,
        };
        if !args[1].starts_with('/') {
            return -EINVAL;
        }
        let Some(errno) = parse_u64(args.get(2)).filter(|e| (1..=4095).contains(e)) else {
            return -EINVAL;
        };
        let mut f = Fault {
            ops,
            any,
            prefix: normalize(args[1]),
            errno: errno as i64,
            after: None,
            moved: 0,
            skip: 0,
            times: None,
        };
        let mut rest = args[3..].chunks(2);
        for kv in &mut rest {
            let Some(v) = parse_u64(kv.get(1)) else { return -EINVAL };
            match kv[0] {
                "after" => f.after = Some(v),
                "skip" => f.skip = v,
                "times" if v > 0 => f.times = Some(v),
                _ => return -EINVAL,
            }
        }
        self.faults.push(f);
        0
    }
}

/// `/a//b/./c/` → `/a/b/c` (no `..` resolution: arguments are absolute test paths).
fn normalize(p: &str) -> String {
    let parts: Vec<&str> = p.split('/').filter(|c| !c.is_empty() && *c != ".").collect();
    format!("/{}", parts.join("/"))
}

impl MemFs {
    /// Used bytes counted by the quota: stored files and sinks (virtual patterns are free).
    pub(super) fn used_bytes(&self) -> u64 {
        let stored: u64 = self.files.values().map(|f| f.len() as u64).sum();
        stored + self.bed.sunk.values().map(|s| s.size).sum::<u64>()
    }

    /// Simulated programs of the test bed (`None`: not one of them).
    pub(super) fn testbed_exec(&mut self, argv: &[&str]) -> Option<(i64, Vec<u8>)> {
        let args = &argv[1..];
        let status = match argv[0] {
            // probe (prints `memfs`), or `reset`: no quota, faults, read-only places, volumes nor
            // sinks (patterns and sink files stay, as files)
            "memfs-testbed" => match args {
                [] => return Some((0, b"memfs\n".to_vec())),
                ["reset"] => {
                    let bed = &mut self.bed;
                    bed.quota = None;
                    bed.faults.clear();
                    bed.readonly.clear();
                    bed.volumes.clear();
                    bed.sinks.clear();
                    0
                }
                _ => -EINVAL,
            },
            "memfs-quota" => match args {
                ["none"] => {
                    self.bed.quota = None;
                    0
                }
                [n] => match parse_u64(Some(n)) {
                    Some(q) => {
                        self.bed.quota = Some(q);
                        0
                    }
                    None => -EINVAL,
                },
                _ => -EINVAL,
            },
            "memfs-fault" => self.bed.add_fault(args),
            "memfs-readonly" | "memfs-volume" | "memfs-sink" => {
                let list = match argv[0] {
                    "memfs-readonly" => &mut self.bed.readonly,
                    "memfs-volume" => &mut self.bed.volumes,
                    _ => &mut self.bed.sinks,
                };
                match args {
                    ["clear"] => {
                        list.clear();
                        0
                    }
                    [p] if p.starts_with('/') && list.len() < MAX_ENTRIES => {
                        let p = normalize(p);
                        if !list.contains(&p) {
                            list.push(p);
                        }
                        0
                    }
                    _ => -EINVAL,
                }
            }
            "memfs-pattern" => self.add_pattern(args),
            "memfs-populate" => self.populate(args),
            "memfs-unpopulate" => self.unpopulate(args),
            "memfs-digest" => {
                // exit status 0 and the digest as output (like any simulated program)
                return Some(match args {
                    [p] => match self.digest(&self.resolve(p)) {
                        (r, out) if r >= 0 => (0, out),
                        e => e,
                    },
                    _ => err(EINVAL),
                });
            }
            _ => return None,
        };
        Some((status, Vec::new()))
    }

    /// `memfs-pattern PATH SIZE SEED`: a virtual file of SIZE bytes (at most `i64::MAX`).
    fn add_pattern(&mut self, args: &[&str]) -> i64 {
        let [p, size, seed] = args else { return -EINVAL };
        let (Some(size), Some(seed)) = (parse_u64(Some(size)), parse_u64(Some(seed))) else {
            return -EINVAL;
        };
        if size > i64::MAX as u64 || !p.starts_with('/') || self.bed.patterns.len() >= MAX_ENTRIES {
            return -EINVAL;
        }
        let p = self.resolve(p);
        if self.exists(&p) {
            return -EEXIST;
        }
        let r = self.write(&p, b"", false);
        if r.0 < 0 {
            return r.0;
        }
        self.bed.patterns.insert(p, (size, seed));
        0
    }

    /// `memfs-populate DIR COUNT`: COUNT empty files `DIR/f0000001`… in an existing directory (huge
    /// folders without one `Sys` call per file); at most 1 000 000, none of them may exist.
    fn populate(&mut self, args: &[&str]) -> i64 {
        let [d, n] = args else { return -EINVAL };
        let Some(n) = parse_u64(Some(n)) else { return -EINVAL };
        if n > 1_000_000 || !d.starts_with('/') {
            return -EINVAL;
        }
        let d = self.resolve(d);
        if !self.dirs.contains(&d) {
            return -ENOENT;
        }
        let sep = if d.ends_with('/') { "" } else { "/" };
        let names: Vec<String> = (1..=n).map(|i| format!("{d}{sep}f{i:07}")).collect();
        if names.iter().any(|p| self.exists(p)) {
            return -EEXIST;
        }
        for p in &names {
            let r = self.write(p, b"", false);
            if r.0 < 0 {
                return r.0;
            }
        }
        0
    }

    /// `memfs-unpopulate DIR COUNT`: removes the files `memfs-populate DIR COUNT` made (those that are
    /// still there), so a test leaves no huge folder behind without one `Sys` call per file.
    fn unpopulate(&mut self, args: &[&str]) -> i64 {
        let [d, n] = args else { return -EINVAL };
        let Some(n) = parse_u64(Some(n)) else { return -EINVAL };
        if n > 1_000_000 || !d.starts_with('/') {
            return -EINVAL;
        }
        let d = self.resolve(d);
        if !self.dirs.contains(&d) {
            return -ENOENT;
        }
        let sep = if d.ends_with('/') { "" } else { "/" };
        for i in 1..=n {
            let p = format!("{d}{sep}f{i:07}");
            if self.files.contains_key(&p) {
                self.call(UNLINK, p.as_bytes(), b"");
            }
        }
        0
    }

    /// `memfs-digest PATH` → `size hex` of a stored file, a pattern or a sink file.
    fn digest(&self, p: &str) -> (i64, Vec<u8>) {
        let mut d = Digest::default();
        if let Some(s) = self.bed.sunk.get(p) {
            return data(s.digest.hex().into_bytes());
        }
        if let Some(&(size, seed)) = self.bed.patterns.get(p) {
            let mut pos = 0;
            while pos < size {
                let n = (size - pos).min(1 << 20);
                d.absorb(&pattern_bytes(pos, n as usize, seed));
                pos += n;
            }
            return data(d.hex().into_bytes());
        }
        match self.files.get(p) {
            Some(f) => {
                d.absorb(f);
                data(d.hex().into_bytes())
            }
            None => err(if self.dirs.contains(p) { EISDIR } else { ENOENT }),
        }
    }

    /// Size of a file as `STAT_SIZE` sees it (patterns and sinks included).
    pub(super) fn file_size(&self, p: &str) -> Option<u64> {
        if let Some(&(size, _)) = self.bed.patterns.get(p) {
            return Some(size);
        }
        if let Some(s) = self.bed.sunk.get(p) {
            return Some(s.size);
        }
        self.files.get(p).map(|f| f.len() as u64)
    }

    /// The test bed's answer for `op` on the resolved path `p`, before the ordinary one (`None`:
    /// carry on). `b` is the second argument of the call.
    pub(super) fn testbed_call(&mut self, op: u64, p: &str, b: &[u8]) -> Option<(i64, Vec<u8>)> {
        let size = self.file_size(p).unwrap_or(0);
        if let Some(e) = self.bed.fault(op, p, b, size) {
            return Some(err(e));
        }
        if WRITE_OPS.contains(&op) {
            let other = match op {
                RENAME | SYMLINK => text(b).map(|t| self.resolve(t)),
                _ => None,
            };
            let target = if op == SYMLINK { other.as_deref().unwrap_or(p) } else { p };
            if self.bed.is_readonly(target) || (op == RENAME && other.as_deref().is_some_and(|o| self.bed.is_readonly(o))) {
                return Some(err(EACCES));
            }
            if op == RENAME
                && let Some(to) = &other
                && self.exists(p)
                && self.bed.volume_of(p) != self.bed.volume_of(to)
            {
                return Some(err(EXDEV));
            }
        }
        if let Some(&(psize, seed)) = self.bed.patterns.get(p) {
            return match op {
                STAT_SIZE => Some((psize.min(i64::MAX as u64) as i64, Vec::new())),
                READ_AT => Some(match parse_range(b) {
                    Some((pos, len)) => {
                        let n = len.min(psize.saturating_sub(pos));
                        data(pattern_bytes(pos, n as usize, seed))
                    }
                    None => err(EINVAL),
                }),
                READ_FILE if psize > 16 << 20 => Some(err(EFBIG)),
                READ_FILE => Some(data(pattern_bytes(0, psize as usize, seed))),
                WRITE_FILE | APPEND_FILE | WRITE_AT | TRUNCATE => Some(err(EACCES)),
                _ => None,
            };
        }
        if op == STAT_SIZE
            && let Some(s) = self.bed.sunk.get(p)
        {
            return Some((s.size.min(i64::MAX as u64) as i64, Vec::new()));
        }
        if matches!(op, WRITE_FILE | APPEND_FILE | WRITE_AT | TRUNCATE) {
            if self.bed.in_sink(p) {
                return Some(self.sink_write(op, p, b));
            }
            return self.quota_write(op, p, b);
        }
        if self.bed.sunk.contains_key(p) && matches!(op, READ_FILE | READ_AT) {
            return Some(err(EINVAL));
        }
        None
    }

    /// A write under a sink: only the size and the digest change.
    fn sink_write(&mut self, op: u64, p: &str, b: &[u8]) -> (i64, Vec<u8>) {
        if self.dirs.contains(p) {
            return err(EISDIR);
        }
        if !self.parent_is_dir(p) {
            return err(ENOENT);
        }
        if op != WRITE_FILE && op != APPEND_FILE && !self.files.contains_key(p) {
            return err(ENOENT);
        }
        let cur = self.bed.sunk.get(p).map_or(0, |s| s.size);
        let (reset, bytes): (bool, &[u8]) = match op {
            WRITE_FILE => (true, b),
            APPEND_FILE => (false, b),
            WRITE_AT => match parse_write_at(b) {
                Some((pos, bytes)) if pos == cur => (false, bytes),
                _ => return err(EINVAL),
            },
            _ => match text(b).and_then(|t| t.trim().parse::<u64>().ok()) {
                Some(0) => (true, &[][..]),
                Some(n) if n == cur => (false, &[][..]),
                _ => return err(EINVAL),
            },
        };
        let base = if reset { 0 } else { cur };
        let mut take = bytes.len();
        let mut full = false;
        if let Some(q) = self.bed.quota {
            let others = self.used_bytes() - cur;
            let room = q.saturating_sub(others).saturating_sub(base);
            if (take as u64) > room {
                take = room as usize;
                full = true;
            }
        }
        self.files.entry(p.to_string()).or_default();
        let s = self.bed.sunk.entry(p.to_string()).or_default();
        if reset {
            *s = Sunk::default();
        }
        s.size += take as u64;
        s.digest.absorb(&bytes[..take]);
        self.touch(p);
        if full {
            err(ENOSPC)
        } else if op == WRITE_AT {
            (take as i64, Vec::new())
        } else {
            ok()
        }
    }

    /// An ordinary write under a quota: what fits is written, then `ENOSPC` (`None`: no quota, or
    /// the write fits).
    fn quota_write(&mut self, op: u64, p: &str, b: &[u8]) -> Option<(i64, Vec<u8>)> {
        let q = self.bed.quota?;
        let cur = self.files.get(p).map_or(0, |f| f.len() as u64);
        let used = self.used_bytes();
        let (end, bytes) = match op {
            WRITE_FILE => (b.len() as u64, b),
            APPEND_FILE => (cur + b.len() as u64, b),
            WRITE_AT => {
                let (pos, bytes) = parse_write_at(b)?;
                (pos.saturating_add(bytes.len() as u64).max(cur), bytes)
            }
            _ => (text(b).and_then(|t| t.trim().parse::<u64>().ok())?, &[][..]),
        };
        let base = if op == WRITE_FILE { 0 } else { cur };
        if used - cur + end <= q {
            return None;
        }
        // partial write: as much as the quota leaves
        let room = q.saturating_sub(used - cur).saturating_sub(base);
        let take = (bytes.len() as u64).min(room) as usize;
        match op {
            WRITE_FILE => {
                let r = self.write(p, &bytes[..take], false);
                if r.0 < 0 {
                    return Some(r);
                }
            }
            APPEND_FILE if take > 0 => {
                let r = self.write(p, &bytes[..take], true);
                if r.0 < 0 {
                    return Some(r);
                }
            }
            _ => {}
        }
        Some(err(ENOSPC))
    }

    /// Moves the patterns and sink entries of `from` (and below) to `to`, after a rename.
    pub(super) fn testbed_rename(&mut self, from: &str, to: &str) {
        for map in [&mut self.bed.patterns as &mut dyn MovePrefix, &mut self.bed.sunk] {
            map.move_prefix(from, to);
        }
    }

    pub(super) fn testbed_forget(&mut self, p: &str) {
        self.bed.patterns.remove(p);
        self.bed.sunk.remove(p);
    }

    /// After a crash, entries of vanished files go.
    pub(super) fn testbed_after_crash(&mut self) {
        let files = &self.files;
        self.bed.patterns.retain(|p, _| files.contains_key(p));
        self.bed.sunk.retain(|p, _| files.contains_key(p));
    }
}

trait MovePrefix {
    fn move_prefix(&mut self, from: &str, to: &str);
}

impl<V> MovePrefix for BTreeMap<String, V> {
    fn move_prefix(&mut self, from: &str, to: &str) {
        let keys: Vec<String> = self.keys().filter(|k| under(k, from)).cloned().collect();
        for k in keys {
            if let Some(v) = self.remove(&k) {
                self.insert(format!("{to}{}", &k[from.len()..]), v);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(m: &mut MemFs, args: &str) -> (i64, String) {
        let argv: Vec<u8> = args.split(' ').flat_map(|a| a.bytes().chain([0])).collect();
        let (r, out) = m.call(EXEC, &argv, b"");
        (r, String::from_utf8_lossy(&out).into_owned())
    }

    fn bed() -> MemFs {
        let mut m = MemFs::default();
        for d in ["/a", "/b", "/ro", "/vol", "/sink"] {
            assert_eq!(m.call(MKDIR, d.as_bytes(), b"").0, 0);
        }
        m
    }

    fn digest_of(bytes: &[u8]) -> String {
        let mut d = Digest::default();
        d.absorb(bytes);
        d.hex()
    }

    #[test]
    fn quota_writes_what_fits_then_enospc() {
        let mut m = bed();
        assert_eq!(run(&mut m, "memfs-quota 10").0, 0);
        assert_eq!(m.call(WRITE_FILE, b"/a/x", b"123456").0, 0);
        assert_eq!(m.call(APPEND_FILE, b"/a/x", b"789abc").0, -ENOSPC);
        assert_eq!(m.call(READ_FILE, b"/a/x", b"").1, b"123456789a");
        assert_eq!(m.call(DISK, b"/", b"").1, b"10 0");
        assert_eq!(m.call(WRITE_FILE, b"/a/y", b"z").0, -ENOSPC);
        assert_eq!(m.call(UNLINK, b"/a/x", b"").0, 0);
        assert_eq!(m.call(WRITE_FILE, b"/a/y", b"z").0, 0);
        assert_eq!(m.call(TRUNCATE, b"/a/y", b"20").0, -ENOSPC);
        assert_eq!(run(&mut m, "memfs-quota none").0, 0);
        assert_eq!(m.call(TRUNCATE, b"/a/y", b"20").0, 0);
    }

    #[test]
    fn faults_after_bytes_skip_and_times() {
        let mut m = bed();
        m.call(WRITE_FILE, b"/a/f", &[7u8; 100]);
        // EIO on the 3rd READ_AT
        assert_eq!(run(&mut m, "memfs-fault read /a 5 skip 2 times 1").0, 0);
        for i in 0..4 {
            let r = m.call(READ_AT, b"/a/f", b"0 10").0;
            assert_eq!(r, if i == 2 { -EIO } else { 10 }, "read {i}");
        }
        // after 25 bytes, forever
        assert_eq!(run(&mut m, "memfs-fault read /a/f 5 after 25").0, 0);
        assert_eq!(m.call(READ_AT, b"/a/f", b"0 10").0, 10);
        assert_eq!(m.call(READ_AT, b"/a/f", b"10 10").0, 10);
        assert_eq!(m.call(READ_AT, b"/a/f", b"20 10").0, -EIO);
        assert_eq!(m.call(READ_AT, b"/a/f", b"20 10").0, -EIO);
        // other paths and ops are untouched; clear
        assert_eq!(m.call(READ_AT, b"/a/f", b"").0, -EINVAL);
        assert_eq!(run(&mut m, "memfs-fault mkdir /b 13").0, 0);
        assert_eq!(m.call(MKDIR, b"/b/c", b"").0, -EACCES);
        assert_eq!(m.call(MKDIR, b"/bc", b"").0, 0);
        assert_eq!(run(&mut m, "memfs-fault clear").0, 0);
        assert_eq!(m.call(MKDIR, b"/b/c2", b"").0, 0);
        assert_eq!(run(&mut m, "memfs-fault mkdir /b 13").0, 0);
        assert_eq!(run(&mut m, "memfs-testbed reset").0, 0);
        assert_eq!(run(&mut m, "memfs-testbed"), (0, "memfs\n".into()));
        assert_eq!(m.call(READ_AT, b"/a/f", b"20 10").0, 10);
        assert_eq!(m.call(MKDIR, b"/b/c", b"").0, 0);
    }

    #[test]
    fn readonly_places_and_volumes() {
        let mut m = bed();
        m.call(WRITE_FILE, b"/ro/f", b"x");
        m.call(WRITE_FILE, b"/a/f", b"x");
        assert_eq!(run(&mut m, "memfs-readonly /ro").0, 0);
        assert_eq!(m.call(WRITE_FILE, b"/ro/g", b"x").0, -EACCES);
        assert_eq!(m.call(MKDIR, b"/ro/d", b"").0, -EACCES);
        assert_eq!(m.call(UNLINK, b"/ro/f", b"").0, -EACCES);
        assert_eq!(m.call(RENAME, b"/a/f", b"/ro/f2").0, -EACCES);
        assert_eq!(m.call(RENAME, b"/ro/f", b"/a/f2").0, -EACCES);
        assert_eq!(m.call(SYMLINK, b"/a/f", b"/ro/l").0, -EACCES);
        assert_eq!(m.call(STAT_MODE, b"/ro/f", b"").0, 0o444);
        assert_eq!(m.call(READ_FILE, b"/ro/f", b"").1, b"x");
        assert_eq!(run(&mut m, "memfs-volume /vol").0, 0);
        assert_eq!(m.call(RENAME, b"/a/f", b"/vol/f").0, -EXDEV);
        assert_eq!(m.call(RENAME, b"/a/f", b"/b/f").0, 0);
        m.call(WRITE_FILE, b"/vol/g", b"y");
        assert_eq!(m.call(RENAME, b"/vol/g", b"/vol/h").0, 0);
        assert_eq!(m.call(RENAME, b"/vol/h", b"/b/h").0, -EXDEV);
        assert_eq!(m.call(RENAME, b"/missing", b"/vol/h").0, -ENOENT);
    }

    #[test]
    fn patterns_are_read_without_being_stored() {
        let mut m = bed();
        let max = i64::MAX.to_string();
        assert_eq!(run(&mut m, &format!("memfs-pattern /a/huge {max} 7")).0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/a/huge", b"").0, i64::MAX);
        let last = format!("{} 10", i64::MAX - 1);
        let (r, tail) = m.call(READ_AT, b"/a/huge", last.as_bytes());
        assert_eq!((r, tail.len()), (1, 1));
        assert_eq!(tail[0], pattern_bytes(i64::MAX as u64 - 1, 1, 7)[0]);
        let past = format!("{} 10", i64::MAX);
        assert_eq!(m.call(READ_AT, b"/a/huge", past.as_bytes()).0, 0);
        assert_eq!(m.call(READ_FILE, b"/a/huge", b"").0, -EFBIG);
        assert_eq!(m.call(APPEND_FILE, b"/a/huge", b"x").0, -EACCES);
        // reading in any cut gives the same bytes
        assert_eq!(run(&mut m, "memfs-pattern /a/p 1000 3").0, 0);
        let whole = m.call(READ_FILE, b"/a/p", b"").1;
        assert_eq!(whole.len(), 1000);
        let mut parts = Vec::new();
        for (pos, len) in [(0, 3), (3, 13), (16, 500), (516, 600)] {
            parts.extend(m.call(READ_AT, b"/a/p", format!("{pos} {len}").as_bytes()).1);
        }
        assert_eq!(parts, whole);
        assert_eq!(run(&mut m, "memfs-digest /a/p"), (0, digest_of(&whole)));
        assert_eq!(m.call(DISK, b"/", b"").1, b"1000000000 1000000000");
        // renamed with its directory, then removed
        assert_eq!(m.call(RENAME, b"/a", b"/c").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/c/p", b"").0, 1000);
        assert_eq!(m.call(UNLINK, b"/c/p", b"").0, 0);
        assert_eq!(run(&mut m, "memfs-pattern /c/p 5 1").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/c/p", b"").0, 5);
        assert_eq!(run(&mut m, "memfs-pattern /c/p 5 1").0, -EEXIST);
    }

    #[test]
    fn sinks_keep_size_and_digest() {
        let mut m = bed();
        assert_eq!(run(&mut m, "memfs-sink /sink").0, 0);
        assert_eq!(run(&mut m, "memfs-pattern /a/p 100000 9").0, 0);
        let mut pos = 0;
        while pos < 100_000 {
            let chunk = m.call(READ_AT, b"/a/p", format!("{pos} 4096").as_bytes()).1;
            assert_eq!(m.call(APPEND_FILE, b"/sink/x.part", &chunk).0, 0);
            pos += chunk.len();
        }
        assert_eq!(m.call(RENAME, b"/sink/x.part", b"/sink/x").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/sink/x", b"").0, 100_000);
        assert_eq!(run(&mut m, "memfs-digest /sink/x").1, run(&mut m, "memfs-digest /a/p").1);
        // the same bytes stored normally give the same digest
        let bytes = m.call(READ_FILE, b"/a/p", b"").1;
        m.call(WRITE_FILE, b"/b/stored", &bytes);
        assert_eq!(run(&mut m, "memfs-digest /b/stored").1, run(&mut m, "memfs-digest /sink/x").1);
        assert_eq!(m.call(READ_FILE, b"/sink/x", b"").0, -EINVAL);
        assert_eq!(m.call(WRITE_AT, b"/sink/x", b"5 ab").0, -EINVAL);
        assert_eq!(m.call(WRITE_AT, b"/sink/x", b"100000 ab").0, 2);
        assert_eq!(m.call(TRUNCATE, b"/sink/x", b"0").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/sink/x", b"").0, 0);
        // a sink counts for the quota
        assert_eq!(run(&mut m, "memfs-quota 100010").0, 0);
        assert_eq!(m.call(APPEND_FILE, b"/sink/y", &[1u8; 20]).0, -ENOSPC);
        assert_eq!(m.call(STAT_SIZE, b"/sink/y", b"").0, 10);
        assert_eq!(m.call(UNLINK, b"/sink/y", b"").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/sink/y", b"").0, -ENOENT);
    }

    #[test]
    fn digest_does_not_depend_on_the_cut() {
        let bytes: Vec<u8> = (0..1000u32).map(|i| (i * 31 % 251) as u8).collect();
        let whole = digest_of(&bytes);
        for cut in [1, 3, 7, 8, 9, 64, 999] {
            let mut d = Digest::default();
            bytes.chunks(cut).for_each(|c| d.absorb(c));
            assert_eq!(d.hex(), whole, "cut {cut}");
        }
        assert_ne!(digest_of(&bytes[..999]), whole);
        assert_ne!(digest_of(b"\0"), digest_of(b""));
    }

    #[test]
    fn crash_keeps_working_with_the_test_bed() {
        let mut m = bed();
        run(&mut m, "memfs-sink /sink");
        run(&mut m, "memfs-pattern /a/p 50 1");
        m.call(FSYNC, b"/a", b"");
        m.call(APPEND_FILE, b"/sink/x", b"abc");
        assert_eq!(run(&mut m, "memfs-crash 0").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/a/p", b"").0, 50);
        assert_eq!(m.call(STAT_KIND, b"/sink/x", b"").0, -ENOENT);
        assert_eq!(m.call(APPEND_FILE, b"/sink/x", b"abcd").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/sink/x", b"").0, 4);
    }

    #[test]
    fn populate_makes_a_huge_folder() {
        let mut m = bed();
        assert_eq!(run(&mut m, "memfs-populate /b 1500").0, 0);
        let (r, names) = m.call(READDIR, b"/b", b"");
        assert!(r >= 0);
        let names: Vec<&[u8]> = names.split(|&c| c == 0).filter(|n| !n.is_empty()).collect();
        assert_eq!(names.len(), 1500);
        assert_eq!(m.call(STAT_SIZE, b"/b/f0001500", b"").0, 0);
        // nothing is made when one name is taken, nor in a missing directory
        assert_eq!(run(&mut m, "memfs-populate /b 2").0, -EEXIST);
        assert_eq!(run(&mut m, "memfs-populate /nodir 2").0, -ENOENT);
        assert_eq!(run(&mut m, "memfs-populate /a 0").0, 0);
        // and removed again (twice: what is gone is skipped)
        assert_eq!(run(&mut m, "memfs-unpopulate /b 1500").0, 0);
        assert_eq!(run(&mut m, "memfs-unpopulate /b 1500").0, 0);
        assert_eq!(m.call(STAT_SIZE, b"/b/f0000001", b"").0, -ENOENT);
        assert_eq!(m.call(RMDIR, b"/b", b"").0, 0);
    }

    #[test]
    fn malformed_arguments_are_einval() {
        let mut m = bed();
        for a in [
            "memfs-quota",
            "memfs-quota -1",
            "memfs-quota 99999999999999999999999",
            "memfs-quota 1 2",
            "memfs-fault",
            "memfs-fault read /a",
            "memfs-fault nope /a 5",
            "memfs-fault read a 5",
            "memfs-fault read /a 0",
            "memfs-fault read /a 5000",
            "memfs-fault read /a x",
            "memfs-fault read /a 5 after",
            "memfs-fault read /a 5 after -3",
            "memfs-fault read /a 5 times 0",
            "memfs-fault read /a 5 often 2",
            "memfs-readonly",
            "memfs-readonly rel",
            "memfs-volume /a /b",
            "memfs-sink",
            "memfs-pattern /a/p",
            "memfs-pattern /a/p 9223372036854775808 1",
            "memfs-pattern /a/p 10 -1",
            "memfs-pattern a/p 10 1",
            "memfs-digest",
            "memfs-testbed nope",
            "memfs-populate /a",
            "memfs-populate /a -1",
            "memfs-populate /a 1000001",
            "memfs-populate a 3",
            "memfs-unpopulate /a",
            "memfs-unpopulate a 3",
        ] {
            assert_eq!(run(&mut m, a).0, -EINVAL, "{a}");
        }
        assert_eq!(run(&mut m, "memfs-pattern /nodir/p 10 1").0, -ENOENT);
        assert_eq!(run(&mut m, "memfs-digest /nofile").0, -ENOENT);
    }
}
