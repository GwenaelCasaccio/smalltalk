//! Accès au système de fichiers et aux processus, vu par la VM via l'instruction `Sys`.
//!
//! `Sys` dépile `op l2 p2 l1 p1` (`op` au sommet) : `(p1, l1)` et `(p2, l2)` sont deux zones d'octets de
//! la mémoire de la VM (chemin, contenu…) et le résultat est un statut signé (`-errno` en cas d'erreur).
//! Les résultats de longueur variable sont gardés par la VM : `LEN` donne leur taille et `FETCH`
//! (`p1` = tampon, `l1` = capacité) les copie en mémoire.

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

pub const CWD: u64 = 1;
pub const CHDIR: u64 = 2;
/// 0 = fichier, 1 = répertoire.
pub const STAT_KIND: u64 = 3;
pub const STAT_SIZE: u64 = 4;
/// Secondes depuis l'epoch.
pub const STAT_MTIME: u64 = 5;
/// Noms des entrées triés, chacun suivi d'un octet 0.
pub const READDIR: u64 = 6;
pub const MKDIR: u64 = 7;
pub const UNLINK: u64 = 8;
pub const RMDIR: u64 = 9;
/// `p1` = ancien chemin, `p2` = nouveau.
pub const RENAME: u64 = 10;
pub const READ_FILE: u64 = 11;
/// `p1` = chemin, `p2` = contenu (le fichier est créé ou tronqué).
pub const WRITE_FILE: u64 = 12;
pub const APPEND_FILE: u64 = 13;
/// Exécute la commande `p1` par `sh -c` (stdin fermé, stderr fusionné) ; statut = code de sortie, résultat = sortie.
pub const RUN: u64 = 14;
pub const GETENV: u64 = 15;
/// Comme `STAT_KIND` sans suivre les liens symboliques : 2 = lien symbolique.
pub const LSTAT_KIND: u64 = 16;
/// Traitées par la VM elle-même.
pub const LEN: u64 = 20;
pub const FETCH: u64 = 21;

pub const ENOENT: i64 = 2;
pub const EIO: i64 = 5;
pub const EEXIST: i64 = 17;
pub const ENOTDIR: i64 = 20;
pub const EISDIR: i64 = 21;
pub const EINVAL: i64 = 22;
pub const ENOSYS: i64 = 38;
pub const ENOTEMPTY: i64 = 39;

/// Système d'exploitation vu par la VM. Renvoie `(statut, données)` : pour les opérations qui produisent
/// des octets, le statut est leur nombre.
pub trait Fs {
    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>);
}

fn data(bytes: Vec<u8>) -> (i64, Vec<u8>) {
    (bytes.len() as i64, bytes)
}

fn err(code: i64) -> (i64, Vec<u8>) {
    (-code, Vec::new())
}

fn ok() -> (i64, Vec<u8>) {
    (0, Vec::new())
}

/// Système réel (`std::fs`, `sh`). Le répertoire courant est celui du processus.
#[derive(Default)]
pub struct RealFs;

fn io_err(e: &std::io::Error) -> (i64, Vec<u8>) {
    (-i64::from(e.raw_os_error().unwrap_or(EIO as i32)), Vec::new())
}

fn unit(r: std::io::Result<()>) -> (i64, Vec<u8>) {
    r.map_or_else(|e| io_err(&e), |()| ok())
}

fn text(b: &[u8]) -> Option<&str> {
    std::str::from_utf8(b).ok()
}

impl Fs for RealFs {
    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        use std::io::Write;
        let Some(pa) = text(a) else { return err(EINVAL) };
        match op {
            CWD => match std::env::current_dir() {
                Ok(d) => data(d.to_string_lossy().into_owned().into_bytes()),
                Err(e) => io_err(&e),
            },
            CHDIR => unit(std::env::set_current_dir(pa)),
            LSTAT_KIND => match std::fs::symlink_metadata(pa) {
                Ok(m) => (if m.is_symlink() { 2 } else { i64::from(m.is_dir()) }, Vec::new()),
                Err(e) => io_err(&e),
            },
            STAT_KIND | STAT_SIZE | STAT_MTIME => match std::fs::metadata(pa) {
                Ok(m) => (
                    match op {
                        STAT_KIND => i64::from(m.is_dir()),
                        STAT_SIZE => m.len() as i64,
                        _ => m
                            .modified()
                            .ok()
                            .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                            .map_or(0, |d| d.as_secs() as i64),
                    },
                    Vec::new(),
                ),
                Err(e) => io_err(&e),
            },
            READDIR => match std::fs::read_dir(pa) {
                Ok(rd) => {
                    let mut names: Vec<String> = rd.filter_map(|e| e.ok()).map(|e| e.file_name().to_string_lossy().into_owned()).collect();
                    names.sort();
                    let mut out = Vec::new();
                    for n in names {
                        out.extend_from_slice(n.as_bytes());
                        out.push(0);
                    }
                    data(out)
                }
                Err(e) => io_err(&e),
            },
            MKDIR => unit(std::fs::create_dir(pa)),
            UNLINK => unit(std::fs::remove_file(pa)),
            RMDIR => unit(std::fs::remove_dir(pa)),
            RENAME => match text(b) {
                Some(pb) => unit(std::fs::rename(pa, pb)),
                None => err(EINVAL),
            },
            READ_FILE => std::fs::read(pa).map_or_else(|e| io_err(&e), data),
            WRITE_FILE => unit(std::fs::write(pa, b)),
            APPEND_FILE => unit(
                std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(pa)
                    .and_then(|mut f| f.write_all(b)),
            ),
            RUN => {
                let out = std::process::Command::new("sh")
                    .arg("-c")
                    .arg(format!("({pa}) 2>&1"))
                    .stdin(std::process::Stdio::null())
                    .output();
                match out {
                    Ok(o) => (i64::from(o.status.code().unwrap_or(-1)), o.stdout),
                    Err(e) => io_err(&e),
                }
            }
            GETENV => match std::env::var_os(pa) {
                Some(v) => data(v.to_string_lossy().into_owned().into_bytes()),
                None => err(ENOENT),
            },
            _ => err(ENOSYS),
        }
    }
}

/// Système de fichiers en mémoire pour les tests : chemins absolus normalisés, `echo` comme seule commande.
pub struct MemFs {
    files: BTreeMap<String, Vec<u8>>,
    dirs: BTreeSet<String>,
    mtimes: BTreeMap<String, u64>,
    clock: u64,
    cwd: String,
    env: BTreeMap<String, String>,
}

impl Default for MemFs {
    fn default() -> Self {
        MemFs {
            files: BTreeMap::new(),
            dirs: BTreeSet::from(["/".to_string()]),
            mtimes: BTreeMap::new(),
            clock: 1000,
            cwd: "/".into(),
            env: BTreeMap::new(),
        }
    }
}

impl MemFs {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn with_env(mut self, k: &str, v: &str) -> Self {
        self.env.insert(k.into(), v.into());
        self
    }

    fn resolve(&self, p: &str) -> String {
        let joined = if p.starts_with('/') { p.to_string() } else { format!("{}/{p}", self.cwd) };
        let mut parts: Vec<&str> = Vec::new();
        for c in joined.split('/') {
            match c {
                "" | "." => {}
                ".." => {
                    parts.pop();
                }
                c => parts.push(c),
            }
        }
        format!("/{}", parts.join("/"))
    }

    fn parent_is_dir(&self, p: &str) -> bool {
        let parent = Path::new(p).parent().map_or("/".to_string(), |d| d.to_string_lossy().into_owned());
        self.dirs.contains(&parent)
    }

    fn touch(&mut self, p: &str) {
        self.clock += 1;
        self.mtimes.insert(p.to_string(), self.clock);
    }

    fn write(&mut self, p: &str, content: &[u8], append: bool) -> (i64, Vec<u8>) {
        if self.dirs.contains(p) {
            return err(EISDIR);
        }
        if !self.parent_is_dir(p) {
            return err(ENOENT);
        }
        let f = self.files.entry(p.to_string()).or_default();
        if !append {
            f.clear();
        }
        f.extend_from_slice(content);
        self.touch(p);
        ok()
    }

    fn children(&self, dir: &str) -> Vec<String> {
        let prefix = if dir == "/" { "/".to_string() } else { format!("{dir}/") };
        let mut v: Vec<String> = self
            .files
            .keys()
            .chain(self.dirs.iter())
            .filter(|k| k.len() > prefix.len() && k.starts_with(&prefix) && !k[prefix.len()..].contains('/'))
            .map(|k| k[prefix.len()..].to_string())
            .collect();
        v.sort();
        v
    }

    fn rename(&mut self, from: &str, to: &str) -> (i64, Vec<u8>) {
        let is_dir = self.dirs.contains(from);
        if !is_dir && !self.files.contains_key(from) {
            return err(ENOENT);
        }
        if !self.parent_is_dir(to) {
            return err(ENOENT);
        }
        if self.dirs.contains(to) && !is_dir {
            return err(EISDIR);
        }
        if is_dir {
            if self.files.contains_key(to) {
                return err(ENOTDIR);
            }
            if to.starts_with(&format!("{from}/")) {
                return err(EINVAL);
            }
            if self.dirs.contains(to) && !self.children(to).is_empty() {
                return err(ENOTEMPTY);
            }
            let moved_dirs: Vec<String> = self.dirs.iter().filter(|d| *d == from || d.starts_with(&format!("{from}/"))).cloned().collect();
            let moved_files: Vec<String> = self.files.keys().filter(|f| f.starts_with(&format!("{from}/"))).cloned().collect();
            for d in moved_dirs {
                self.dirs.remove(&d);
                self.dirs.insert(format!("{to}{}", &d[from.len()..]));
            }
            for f in moved_files {
                let c = self.files.remove(&f).unwrap();
                self.files.insert(format!("{to}{}", &f[from.len()..]), c);
            }
        } else {
            let c = self.files.remove(from).unwrap();
            self.files.insert(to.to_string(), c);
            let m = self.mtimes.remove(from).unwrap_or(0);
            self.mtimes.insert(to.to_string(), m);
        }
        ok()
    }
}

impl Fs for MemFs {
    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        let Some(pa) = text(a) else { return err(EINVAL) };
        if op == CWD {
            return data(self.cwd.clone().into_bytes());
        }
        if op == GETENV {
            return self.env.get(pa).map_or_else(|| err(ENOENT), |v| data(v.clone().into_bytes()));
        }
        if op == RUN {
            return match pa.strip_prefix("echo") {
                Some(rest) if rest.is_empty() || rest.starts_with(' ') => {
                    let mut out = rest.trim().as_bytes().to_vec();
                    out.push(b'\n');
                    (0, out)
                }
                _ => (127, b"sh: command not found\n".to_vec()),
            };
        }
        let p = self.resolve(pa);
        match op {
            CHDIR => {
                if self.dirs.contains(&p) {
                    self.cwd = p;
                    ok()
                } else if self.files.contains_key(&p) {
                    err(ENOTDIR)
                } else {
                    err(ENOENT)
                }
            }
            STAT_KIND | LSTAT_KIND => {
                if self.dirs.contains(&p) {
                    (1, Vec::new())
                } else if self.files.contains_key(&p) {
                    (0, Vec::new())
                } else {
                    err(ENOENT)
                }
            }
            STAT_SIZE => match self.files.get(&p) {
                Some(f) => (f.len() as i64, Vec::new()),
                None if self.dirs.contains(&p) => (0, Vec::new()),
                None => err(ENOENT),
            },
            STAT_MTIME => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    (self.mtimes.get(&p).copied().unwrap_or(0) as i64, Vec::new())
                } else {
                    err(ENOENT)
                }
            }
            READDIR => {
                if !self.dirs.contains(&p) {
                    return err(if self.files.contains_key(&p) { ENOTDIR } else { ENOENT });
                }
                let mut out = Vec::new();
                for n in self.children(&p) {
                    out.extend_from_slice(n.as_bytes());
                    out.push(0);
                }
                data(out)
            }
            MKDIR => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    err(EEXIST)
                } else if !self.parent_is_dir(&p) {
                    err(ENOENT)
                } else {
                    self.dirs.insert(p.clone());
                    self.touch(&p);
                    ok()
                }
            }
            UNLINK => {
                if self.dirs.contains(&p) {
                    err(EISDIR)
                } else if self.files.remove(&p).is_some() {
                    ok()
                } else {
                    err(ENOENT)
                }
            }
            RMDIR => {
                if !self.dirs.contains(&p) {
                    err(if self.files.contains_key(&p) { ENOTDIR } else { ENOENT })
                } else if !self.children(&p).is_empty() {
                    err(ENOTEMPTY)
                } else if p == "/" {
                    err(EINVAL)
                } else {
                    self.dirs.remove(&p);
                    ok()
                }
            }
            RENAME => match text(b) {
                Some(pb) => {
                    let to = self.resolve(pb);
                    self.rename(&p, &to)
                }
                None => err(EINVAL),
            },
            READ_FILE => match self.files.get(&p) {
                Some(f) => data(f.clone()),
                None => err(if self.dirs.contains(&p) { EISDIR } else { ENOENT }),
            },
            WRITE_FILE => self.write(&p, b, false),
            APPEND_FILE => self.write(&p, b, true),
            _ => err(ENOSYS),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn s(r: (i64, Vec<u8>)) -> (i64, String) {
        (r.0, String::from_utf8_lossy(&r.1).into_owned())
    }

    #[test]
    fn memfs_files_and_dirs() {
        let mut f = MemFs::new();
        assert_eq!(f.call(MKDIR, b"a", b"").0, 0);
        assert_eq!(f.call(MKDIR, b"a", b"").0, -EEXIST);
        assert_eq!(f.call(MKDIR, b"x/y", b"").0, -ENOENT);
        assert_eq!(f.call(WRITE_FILE, b"a/f", b"hello").0, 0);
        assert_eq!(f.call(APPEND_FILE, b"a/f", b" you").0, 0);
        assert_eq!(s(f.call(READ_FILE, b"/a/f", b"")), (9, "hello you".into()));
        assert_eq!(f.call(STAT_SIZE, b"a/f", b"").0, 9);
        assert_eq!(f.call(STAT_KIND, b"a", b"").0, 1);
        assert_eq!(f.call(STAT_KIND, b"a/f", b"").0, 0);
        assert_eq!(f.call(LSTAT_KIND, b"a", b"").0, 1);
        assert_eq!(f.call(STAT_KIND, b"zz", b"").0, -ENOENT);
        assert!(f.call(STAT_MTIME, b"a/f", b"").0 > 1000);
        assert_eq!(f.call(WRITE_FILE, b"a", b"x").0, -EISDIR);
        assert_eq!(f.call(READ_FILE, b"a", b"").0, -EISDIR);
        assert_eq!(f.call(RMDIR, b"a", b"").0, -ENOTEMPTY);
        assert_eq!(f.call(UNLINK, b"a", b"").0, -EISDIR);
        assert_eq!(f.call(UNLINK, b"a/f", b"").0, 0);
        assert_eq!(f.call(RMDIR, b"a", b"").0, 0);
        assert_eq!(f.call(RMDIR, b"a", b"").0, -ENOENT);
    }

    #[test]
    fn memfs_cwd_and_paths() {
        let mut f = MemFs::new();
        f.call(MKDIR, b"a", b"");
        f.call(MKDIR, b"a/b", b"");
        assert_eq!(f.call(CHDIR, b"a/b", b"").0, 0);
        assert_eq!(s(f.call(CWD, b"", b"")).1, "/a/b");
        f.call(WRITE_FILE, b"../x", b"1");
        assert_eq!(f.call(STAT_KIND, b"/a/x", b"").0, 0);
        assert_eq!(f.call(CHDIR, b"/a/x", b"").0, -ENOTDIR);
        assert_eq!(f.call(CHDIR, b"nope", b"").0, -ENOENT);
        assert_eq!(f.call(CHDIR, b"../..", b"").0, 0);
        assert_eq!(s(f.call(CWD, b"", b"")).1, "/");
        assert_eq!(s(f.call(READDIR, b"a", b"")).1, "b\0x\0");
    }

    #[test]
    fn memfs_rename_moves_trees() {
        let mut f = MemFs::new();
        f.call(MKDIR, b"d", b"");
        f.call(MKDIR, b"d/s", b"");
        f.call(WRITE_FILE, b"d/s/f", b"z");
        assert_eq!(f.call(RENAME, b"d", b"e").0, 0);
        assert_eq!(s(f.call(READ_FILE, b"e/s/f", b"")).1, "z");
        assert_eq!(f.call(STAT_KIND, b"d", b"").0, -ENOENT);
        assert_eq!(f.call(RENAME, b"e", b"e/s/q").0, -EINVAL);
        f.call(WRITE_FILE, b"g", b"1");
        assert_eq!(f.call(RENAME, b"g", b"e/h").0, 0);
        assert_eq!(f.call(RENAME, b"g", b"e/h").0, -ENOENT);
        assert_eq!(f.call(RENAME, b"e/h", b"missing/h").0, -ENOENT);
    }

    #[test]
    fn memfs_env_and_run() {
        let mut f = MemFs::new().with_env("HOME", "/h");
        assert_eq!(s(f.call(GETENV, b"HOME", b"")).1, "/h");
        assert_eq!(f.call(GETENV, b"NOPE", b"").0, -ENOENT);
        assert_eq!(s(f.call(RUN, b"echo hi  there", b"")), (0, "hi  there\n".into()));
        assert_eq!(f.call(RUN, b"ls", b"").0, 127);
        assert_eq!(f.call(99, b"", b"").0, -ENOSYS);
    }

    #[test]
    fn realfs_roundtrip() {
        let dir = std::env::temp_dir().join(format!("vmfs-{}", std::process::id()));
        let d = dir.to_string_lossy().into_owned();
        let mut f = RealFs;
        let p = |n: &str| format!("{d}/{n}").into_bytes();
        assert_eq!(f.call(MKDIR, d.as_bytes(), b"").0, 0);
        assert_eq!(f.call(MKDIR, d.as_bytes(), b"").0, -EEXIST);
        assert_eq!(f.call(WRITE_FILE, &p("a"), b"abc").0, 0);
        assert_eq!(f.call(APPEND_FILE, &p("a"), b"d").0, 0);
        assert_eq!(s(f.call(READ_FILE, &p("a"), b"")), (4, "abcd".into()));
        assert_eq!(f.call(STAT_SIZE, &p("a"), b"").0, 4);
        assert_eq!(f.call(STAT_KIND, d.as_bytes(), b"").0, 1);
        assert!(f.call(STAT_MTIME, &p("a"), b"").0 > 0);
        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(&d, format!("{d}/lnk")).unwrap();
            assert_eq!(f.call(LSTAT_KIND, &p("lnk"), b"").0, 2);
            assert_eq!(f.call(STAT_KIND, &p("lnk"), b"").0, 1);
            assert_eq!(f.call(UNLINK, &p("lnk"), b"").0, 0);
        }
        assert_eq!(f.call(RENAME, &p("a"), &p("b")).0, 0);
        assert_eq!(s(f.call(READDIR, d.as_bytes(), b"")).1, "b\0");
        assert_eq!(f.call(STAT_KIND, &p("a"), b"").0, -ENOENT);
        assert_eq!(f.call(UNLINK, &p("b"), b"").0, 0);
        assert_eq!(f.call(RMDIR, d.as_bytes(), b"").0, 0);
        assert_eq!(s(f.call(RUN, b"echo out; echo err >&2; exit 3", b"")), (3, "out\nerr\n".into()));
        assert!(!f.call(CWD, b"", b"").1.is_empty());
        assert!(f.call(GETENV, b"PATH", b"").0 > 0);
    }
}
