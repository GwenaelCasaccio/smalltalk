//! Accès au système de fichiers et aux processus, vu par la VM via l'instruction `Sys`.
//!
//! `Sys` dépile `op l2 p2 l1 p1` (`op` au sommet) : `(p1, l1)` et `(p2, l2)` sont deux zones d'octets de
//! la mémoire de la VM (chemin, contenu…) et le résultat est un statut signé (`-errno` en cas d'erreur).
//! Les résultats de longueur variable sont gardés par la VM : `LEN` donne leur taille et `FETCH`
//! (`p1` = tampon, `l1` = capacité) les copie en mémoire.

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;
use std::time::Duration;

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
/// Définit la variable `p1` à la valeur `p2` (vue des processus lancés ensuite).
pub const SETENV: u64 = 17;
pub const UNSETENV: u64 = 18;
/// Toutes les variables : `NOM=valeur\0` triées par nom.
pub const ENVLIST: u64 = 19;
/// Traitées par la VM elle-même.
pub const LEN: u64 = 20;
pub const FETCH: u64 = 21;
/// Lance un programme sans shell : `p1` = arguments terminés chacun par `\0` (le premier est le programme,
/// cherché dans PATH), `p2` = stdin ; stderr fusionné ; statut = code de sortie, résultat = sortie.
/// Programme introuvable : `-ENOENT`.
pub const EXEC: u64 = 22;
/// Droits (bits 0o7777) en suivant les liens.
pub const STAT_MODE: u64 = 23;
/// Change les droits de `p1` ; `p2` = nombre en décimal.
pub const CHMOD: u64 = 24;
/// Met la date de modification de `p1` à maintenant ; crée le fichier vide s'il n'existe pas.
pub const TOUCH: u64 = 25;
/// Crée le lien symbolique `p2` qui pointe vers `p1`.
pub const SYMLINK: u64 = 26;
pub const READLINK: u64 = 27;
/// `propriétaire groupe` (texte séparé par une espace).
pub const STAT_OWNER: u64 = 28;
/// `total libre` en octets pour le volume qui contient `p1` (texte séparé par une espace).
pub const DISK: u64 = 29;
/// Comme `EXEC` mais le programme hérite du terminal (stdin/stdout/stderr) : programmes interactifs.
/// La VM libère le terminal pendant l'appel (voir `Io::suspend`). Statut = code de sortie ; le résultat
/// est du texte à afficher après coup (vide pour un vrai terminal ; utilisé par `MemFs`).
pub const EXEC_TTY: u64 = 30;
/// Lance un programme en arrière-plan (arguments comme `EXEC`, `p2` = stdin) ; statut = numéro de job (> 0).
/// La sortie (stderr fusionné) est capturée.
pub const SPAWN: u64 = 31;
/// `p1` = job (décimal). Statut = code de sortie, ou `-EAGAIN` tant qu'il tourne ; résultat = sortie capturée jusqu'ici.
pub const POLL: u64 = 32;
/// Comme `POLL` en attendant au plus `p2` millisecondes (décimal) que le job se termine.
pub const WAIT: u64 = 33;
/// Termine le job `p1` (SIGTERM) ; sans effet s'il est fini.
pub const KILL: u64 = 34;
/// Oublie le job terminé `p1` (libère ses ressources) ; sans effet s'il tourne encore.
pub const FORGET: u64 = 35;
/// Répertoire de travail `p1` des programmes lancés ensuite (`RUN`, `EXEC`, `EXEC_TTY`, `SPAWN`) ;
/// vide = celui du processus. Le runtime l'envoie juste avant chaque lancement (répertoire courant
/// propre à chaque processus Smalltalk) ; le répertoire n'est pas vérifié ici.
pub const EXEC_DIR: u64 = 36;

pub const ENOENT: i64 = 2;
pub const EIO: i64 = 5;
pub const EEXIST: i64 = 17;
pub const ENOTDIR: i64 = 20;
pub const EISDIR: i64 = 21;
pub const EINVAL: i64 = 22;
pub const EAGAIN: i64 = 11;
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
pub struct RealFs {
    /// Modifications de l'environnement (`None` = variable supprimée) ; évite `set_var` dans un processus multi-thread.
    env: BTreeMap<String, Option<String>>,
    jobs: BTreeMap<u64, RealJob>,
    next_job: u64,
    /// Répertoire de travail des programmes lancés (`EXEC_DIR`).
    exec_dir: Option<String>,
}

struct RealJob {
    child: std::process::Child,
    out: std::sync::Arc<std::sync::Mutex<Vec<u8>>>,
    reader: Option<std::thread::JoinHandle<()>>,
    status: Option<i64>,
}

fn job_id(a: &[u8]) -> Option<u64> {
    text(a)?.parse().ok()
}

fn exit_code(st: std::process::ExitStatus) -> i64 {
    use std::os::unix::process::ExitStatusExt;
    st.code().map_or_else(|| st.signal().map_or(255, |s| 128 + i64::from(s)), i64::from)
}

fn valid_name(n: &str) -> bool {
    !n.is_empty() && !n.contains(['=', '\0'])
}

fn split_argv(a: &[u8]) -> Option<Vec<&str>> {
    let body = a.strip_suffix(&[0])?;
    let v: Option<Vec<&str>> = body.split(|&c| c == 0).map(text).collect();
    v.filter(|v| !v[0].is_empty())
}

fn env_list(vars: &BTreeMap<String, String>) -> Vec<u8> {
    let mut out = Vec::new();
    for (k, v) in vars {
        out.extend_from_slice(format!("{k}={v}\0").as_bytes());
    }
    out
}

#[cfg(unix)]
fn real_mode(m: &std::fs::Metadata) -> i64 {
    use std::os::unix::fs::PermissionsExt;
    i64::from(m.permissions().mode() & 0o7777)
}

#[cfg(not(unix))]
fn real_mode(_: &std::fs::Metadata) -> i64 {
    0o644
}

#[cfg(unix)]
fn real_owner(m: &std::fs::Metadata) -> String {
    use std::ffi::CStr;
    use std::os::unix::fs::MetadataExt;
    let mut buf = vec![0 as libc::c_char; 4096];
    let user = unsafe {
        let mut pw: libc::passwd = std::mem::zeroed();
        let mut res: *mut libc::passwd = std::ptr::null_mut();
        if libc::getpwuid_r(m.uid(), &mut pw, buf.as_mut_ptr(), buf.len(), &mut res) == 0 && !res.is_null() {
            CStr::from_ptr(pw.pw_name).to_string_lossy().into_owned()
        } else {
            m.uid().to_string()
        }
    };
    let group = unsafe {
        let mut gr: libc::group = std::mem::zeroed();
        let mut res: *mut libc::group = std::ptr::null_mut();
        if libc::getgrgid_r(m.gid(), &mut gr, buf.as_mut_ptr(), buf.len(), &mut res) == 0 && !res.is_null() {
            CStr::from_ptr(gr.gr_name).to_string_lossy().into_owned()
        } else {
            m.gid().to_string()
        }
    };
    format!("{user} {group}")
}

#[cfg(not(unix))]
fn real_owner(_: &std::fs::Metadata) -> String {
    "user group".into()
}

#[cfg(unix)]
fn real_disk(path: &str) -> (i64, Vec<u8>) {
    let Ok(c) = std::ffi::CString::new(path) else { return err(EINVAL) };
    let mut st: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(c.as_ptr(), &mut st) } != 0 {
        return io_err(&std::io::Error::last_os_error());
    }
    #[allow(clippy::unnecessary_cast)]
    let (frsize, blocks, avail) = (st.f_frsize as u64, st.f_blocks as u64, st.f_bavail as u64);
    data(format!("{} {}", blocks * frsize, avail * frsize).into_bytes())
}

#[cfg(not(unix))]
fn real_disk(_: &str) -> (i64, Vec<u8>) {
    err(ENOSYS)
}

fn real_chmod(path: &str, mode: u32) -> std::io::Result<()> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(path, std::fs::Permissions::from_mode(mode))
    }
    #[cfg(not(unix))]
    {
        let _ = (path, mode);
        Err(std::io::Error::from_raw_os_error(ENOSYS as i32))
    }
}

fn real_symlink(target: &str, link: &str) -> std::io::Result<()> {
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink(target, link)
    }
    #[cfg(not(unix))]
    {
        let _ = (target, link);
        Err(std::io::Error::from_raw_os_error(ENOSYS as i32))
    }
}

impl RealFs {
    fn vars(&self) -> BTreeMap<String, String> {
        let mut m: BTreeMap<String, String> = std::env::vars_os()
            .filter_map(|(k, v)| Some((k.into_string().ok()?, v.into_string().ok()?)))
            .collect();
        for (k, v) in &self.env {
            match v {
                Some(v) => m.insert(k.clone(), v.clone()),
                None => m.remove(k),
            };
        }
        m
    }

    fn command(&self, argv: &[&str]) -> std::process::Command {
        let mut cmd = std::process::Command::new(argv[0]);
        cmd.args(&argv[1..]);
        if let Some(d) = &self.exec_dir {
            cmd.current_dir(d);
        }
        for (k, v) in &self.env {
            match v {
                Some(v) => cmd.env(k, v),
                None => cmd.env_remove(k),
            };
        }
        cmd
    }

    fn spawn(&mut self, argv: &[&str], input: &[u8]) -> (i64, Vec<u8>) {
        use std::io::{Read, Write};
        use std::process::Stdio;
        let Ok((mut reader, writer)) = std::io::pipe() else { return err(EIO) };
        let Ok(w2) = writer.try_clone() else { return err(EIO) };
        let mut cmd = self.command(argv);
        cmd.stdin(Stdio::piped()).stdout(writer).stderr(w2);
        let mut child = match cmd.spawn() {
            Ok(c) => c,
            Err(e) => return io_err(&e),
        };
        drop(cmd);
        let mut stdin = child.stdin.take();
        let input = input.to_vec();
        std::thread::spawn(move || {
            if let Some(si) = stdin.as_mut() {
                let _ = si.write_all(&input);
            }
        });
        let out = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
        let sink = std::sync::Arc::clone(&out);
        let handle = std::thread::spawn(move || {
            let mut buf = [0u8; 4096];
            while let Ok(n) = reader.read(&mut buf) {
                if n == 0 {
                    break;
                }
                sink.lock().unwrap().extend_from_slice(&buf[..n]);
            }
        });
        self.next_job += 1;
        let id = self.next_job;
        self.jobs.insert(id, RealJob { child, out, reader: Some(handle), status: None });
        (id as i64, Vec::new())
    }

    fn poll_job(&mut self, id: Option<u64>, wait_ms: u64) -> (i64, Vec<u8>) {
        let Some(job) = id.and_then(|i| self.jobs.get_mut(&i)) else { return err(ENOENT) };
        let deadline = std::time::Instant::now() + Duration::from_millis(wait_ms);
        while job.status.is_none() {
            match job.child.try_wait() {
                Ok(Some(st)) => {
                    if let Some(r) = job.reader.take() {
                        let _ = r.join();
                    }
                    job.status = Some(exit_code(st));
                }
                Ok(None) if std::time::Instant::now() < deadline => {
                    std::thread::sleep(Duration::from_millis(5));
                }
                Ok(None) => break,
                Err(e) => return io_err(&e),
            }
        }
        let out = job.out.lock().unwrap().clone();
        (job.status.unwrap_or(-EAGAIN), out)
    }

    fn kill_job(&mut self, id: Option<u64>) -> (i64, Vec<u8>) {
        let Some(job) = id.and_then(|i| self.jobs.get_mut(&i)) else { return err(ENOENT) };
        if job.status.is_none() {
            // SAFETY: pid d'un enfant que nous possédons et n'avons pas encore attendu.
            unsafe {
                libc::kill(job.child.id() as libc::pid_t, libc::SIGTERM);
            }
        }
        ok()
    }

    fn exec_tty(&self, argv: &[&str]) -> (i64, Vec<u8>) {
        match self.command(argv).status() {
            Ok(st) => (i64::from(st.code().unwrap_or(255)), Vec::new()),
            Err(e) => io_err(&e),
        }
    }

    fn exec(&self, argv: &[&str], input: &[u8]) -> (i64, Vec<u8>) {
        use std::io::{Read, Write};
        use std::process::Stdio;
        let Ok((mut reader, writer)) = std::io::pipe() else { return err(EIO) };
        let mut cmd = self.command(argv);
        cmd.stdin(Stdio::piped());
        let Ok(w2) = writer.try_clone() else { return err(EIO) };
        cmd.stdout(writer).stderr(w2);
        let mut child = match cmd.spawn() {
            Ok(c) => c,
            Err(e) => return io_err(&e),
        };
        drop(cmd);
        let mut stdin = child.stdin.take();
        let input = input.to_vec();
        let feeder = std::thread::spawn(move || {
            if let Some(si) = stdin.as_mut() {
                let _ = si.write_all(&input);
            }
        });
        let mut out = Vec::new();
        let _ = reader.read_to_end(&mut out);
        let _ = feeder.join();
        match child.wait() {
            Ok(st) => (i64::from(st.code().unwrap_or(255)), out),
            Err(e) => io_err(&e),
        }
    }
}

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
            EXEC_DIR => {
                self.exec_dir = (!pa.is_empty()).then(|| pa.to_string());
                ok()
            }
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
            STAT_MODE => std::fs::metadata(pa).map_or_else(|e| io_err(&e), |m| (real_mode(&m), Vec::new())),
            STAT_OWNER => std::fs::metadata(pa).map_or_else(|e| io_err(&e), |m| data(real_owner(&m).into_bytes())),
            CHMOD => match text(b).and_then(|t| t.parse::<u32>().ok()) {
                Some(mode) => unit(real_chmod(pa, mode)),
                None => err(EINVAL),
            },
            TOUCH => unit(
                std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(pa)
                    .and_then(|f| f.set_modified(std::time::SystemTime::now())),
            ),
            SYMLINK => match text(b) {
                Some(link) => unit(real_symlink(pa, link)),
                None => err(EINVAL),
            },
            READLINK => std::fs::read_link(pa).map_or_else(|e| io_err(&e), |t| data(t.to_string_lossy().into_owned().into_bytes())),
            DISK => real_disk(pa),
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
            RUN => self.exec(&["sh", "-c", &format!("({pa}) 2>&1")], b""),
            GETENV => self.vars().remove(pa).map_or_else(|| err(ENOENT), |v| data(v.into_bytes())),
            SETENV => match text(b) {
                Some(v) if valid_name(pa) => {
                    self.env.insert(pa.to_string(), Some(v.to_string()));
                    ok()
                }
                _ => err(EINVAL),
            },
            UNSETENV if valid_name(pa) => {
                self.env.insert(pa.to_string(), None);
                ok()
            }
            ENVLIST => data(env_list(&self.vars())),
            EXEC => split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec(&argv, b)),
            EXEC_TTY => split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec_tty(&argv)),
            SPAWN => match split_argv(a) {
                Some(argv) => self.spawn(&argv, b),
                None => err(EINVAL),
            },
            POLL => self.poll_job(job_id(a), 0),
            WAIT => self.poll_job(job_id(a), job_id(b).unwrap_or(0)),
            KILL => self.kill_job(job_id(a)),
            FORGET => {
                let id = job_id(a);
                if id.and_then(|i| self.jobs.get(&i)).is_some_and(|j| j.status.is_some()) {
                    self.jobs.remove(&id.unwrap_or(0));
                }
                ok()
            }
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
    links: BTreeMap<String, String>,
    modes: BTreeMap<String, u32>,
    jobs: BTreeMap<u64, MemJob>,
    next_job: u64,
    /// Répertoire de travail des programmes simulés (`EXEC_DIR`, affiché par `pwd`).
    exec_dir: Option<String>,
}

/// Job simulé : les programmes sont instantanés, sauf `sleep` qui ne finit qu'au premier `WAIT` (ou `KILL`, statut 143).
struct MemJob {
    status: Option<i64>,
    out: Vec<u8>,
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
            links: BTreeMap::new(),
            modes: BTreeMap::new(),
            jobs: BTreeMap::new(),
            next_job: 0,
            exec_dir: None,
        }
    }
}

impl MemFs {
    /// Programmes simulés : echo, cat (stdin), printenv NOM, pwd (répertoire de `EXEC_DIR`), true, false.
    fn exec(&self, argv: &[&str], input: &[u8]) -> (i64, Vec<u8>) {
        let args = &argv[1..];
        match argv[0] {
            "pwd" => (0, format!("{}\n", self.exec_dir.as_deref().unwrap_or(&self.cwd)).into_bytes()),
            "echo" => (0, format!("{}\n", args.join(" ")).into_bytes()),
            "cat" => (0, input.to_vec()),
            "true" => (0, Vec::new()),
            "false" => (1, Vec::new()),
            "printenv" => match args.first().and_then(|n| self.env.get(*n)) {
                Some(v) => (0, format!("{v}\n").into_bytes()),
                None => (1, Vec::new()),
            },
            _ => err(ENOENT),
        }
    }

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

    /// Suit les liens symboliques (au plus 8 niveaux).
    fn follow(&self, mut p: String) -> String {
        for _ in 0..8 {
            match self.links.get(&p) {
                Some(t) => p = self.resolve_from(&p, t),
                None => break,
            }
        }
        p
    }

    fn resolve_from(&self, link: &str, target: &str) -> String {
        if target.starts_with('/') {
            self.resolve(target)
        } else {
            let dir = Path::new(link).parent().map_or("/".to_string(), |d| d.to_string_lossy().into_owned());
            self.resolve(&format!("{dir}/{target}"))
        }
    }

    fn exists(&self, p: &str) -> bool {
        self.files.contains_key(p) || self.dirs.contains(p) || self.links.contains_key(p)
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
            .chain(self.links.keys())
            .filter(|k| k.len() > prefix.len() && k.starts_with(&prefix) && !k[prefix.len()..].contains('/'))
            .map(|k| k[prefix.len()..].to_string())
            .collect();
        v.sort();
        v
    }

    fn rename(&mut self, from: &str, to: &str) -> (i64, Vec<u8>) {
        if let Some(t) = self.links.remove(from) {
            if !self.parent_is_dir(to) || self.exists(to) {
                self.links.insert(from.to_string(), t);
                return err(if self.exists(to) { EEXIST } else { ENOENT });
            }
            self.links.insert(to.to_string(), t);
            return ok();
        }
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
            if let Some(mode) = self.modes.remove(from) {
                self.modes.insert(to.to_string(), mode);
            }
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
        if op == EXEC_DIR {
            self.exec_dir = (!pa.is_empty()).then(|| pa.to_string());
            return ok();
        }
        match op {
            GETENV => return self.env.get(pa).map_or_else(|| err(ENOENT), |v| data(v.clone().into_bytes())),
            SETENV => {
                return match text(b) {
                    Some(v) if valid_name(pa) => {
                        self.env.insert(pa.to_string(), v.to_string());
                        ok()
                    }
                    _ => err(EINVAL),
                };
            }
            UNSETENV if valid_name(pa) => {
                self.env.remove(pa);
                return ok();
            }
            ENVLIST => return data(env_list(&self.env)),
            EXEC => return split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec(&argv, b)),
            EXEC_TTY => return split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec(&argv, b"")),
            SPAWN => {
                let Some(argv) = split_argv(a) else { return err(EINVAL) };
                let job = if argv[0] == "sleep" {
                    MemJob { status: None, out: Vec::new() }
                } else {
                    let (status, out) = self.exec(&argv, b);
                    if status < 0 {
                        return (status, Vec::new());
                    }
                    MemJob { status: Some(status), out }
                };
                self.next_job += 1;
                self.jobs.insert(self.next_job, job);
                return (self.next_job as i64, Vec::new());
            }
            FORGET => {
                let id = job_id(a).unwrap_or(0);
                if self.jobs.get(&id).is_some_and(|j| j.status.is_some()) {
                    self.jobs.remove(&id);
                }
                return ok();
            }
            POLL | WAIT | KILL => {
                let Some(job) = job_id(a).and_then(|i| self.jobs.get_mut(&i)) else { return err(ENOENT) };
                match op {
                    WAIT if job_id(b).is_some() => job.status = job.status.or(Some(0)),
                    KILL => job.status = job.status.or(Some(143)),
                    _ => {}
                }
                if op == KILL {
                    return ok();
                }
                return (job.status.unwrap_or(-EAGAIN), job.out.clone());
            }
            _ => {}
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
        let mut p = self.resolve(pa);
        if matches!(op, CHDIR | STAT_KIND | STAT_SIZE | STAT_MTIME | STAT_MODE | STAT_OWNER | READ_FILE | READDIR | CHMOD) {
            p = self.follow(p);
        }
        match op {
            STAT_MODE => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    let default = if self.dirs.contains(&p) { 0o755 } else { 0o644 };
                    (i64::from(self.modes.get(&p).copied().unwrap_or(default)), Vec::new())
                } else {
                    err(ENOENT)
                }
            }
            CHMOD => match text(b).and_then(|t| t.parse::<u32>().ok()) {
                Some(mode) if mode <= 0o7777 => {
                    if self.dirs.contains(&p) || self.files.contains_key(&p) {
                        self.modes.insert(p, mode);
                        ok()
                    } else {
                        err(ENOENT)
                    }
                }
                _ => err(EINVAL),
            },
            STAT_OWNER => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    data(b"user staff".to_vec())
                } else {
                    err(ENOENT)
                }
            }
            TOUCH => {
                if self.dirs.contains(&p) {
                    self.touch(&p);
                    ok()
                } else {
                    let p = self.follow(p);
                    if self.files.contains_key(&p) {
                        self.touch(&p);
                        ok()
                    } else {
                        self.write(&p, b"", true)
                    }
                }
            }
            SYMLINK => match text(b) {
                Some(link) => {
                    let l = self.resolve(link);
                    if self.exists(&l) {
                        err(EEXIST)
                    } else if !self.parent_is_dir(&l) {
                        err(ENOENT)
                    } else {
                        self.links.insert(l, pa.to_string());
                        ok()
                    }
                }
                None => err(EINVAL),
            },
            READLINK => self.links.get(&p).map_or_else(|| err(if self.exists(&p) { EINVAL } else { ENOENT }), |t| data(t.clone().into_bytes())),
            DISK => {
                let used: usize = self.files.values().map(Vec::len).sum();
                data(format!("1000000000 {}", 1_000_000_000 - used).into_bytes())
            }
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
                if op == LSTAT_KIND && self.links.contains_key(&p) {
                    (2, Vec::new())
                } else if self.dirs.contains(&p) {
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
                } else if self.files.remove(&p).is_some() || self.links.remove(&p).is_some() {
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
    fn exec_dir_sets_the_working_directory_of_launched_programs() {
        let mut m = MemFs::new();
        assert_eq!(m.call(EXEC, b"pwd\0", b""), (0, b"/\n".to_vec()));
        assert_eq!(m.call(EXEC_DIR, b"/projets", b""), (0, Vec::new()));
        assert_eq!(m.call(EXEC, b"pwd\0", b""), (0, b"/projets\n".to_vec()));
        m.call(EXEC_DIR, b"", b"");
        assert_eq!(m.call(EXEC, b"pwd\0", b""), (0, b"/\n".to_vec()));
        // vrai programme : lancé dans le répertoire demandé, sans changer celui du processus
        let mut r = RealFs::default();
        let dir = std::env::temp_dir().canonicalize().unwrap();
        let before = std::env::current_dir().unwrap();
        r.call(EXEC_DIR, dir.to_str().unwrap().as_bytes(), b"");
        let (st, out) = r.call(EXEC, b"pwd\0", b"");
        assert_eq!(st, 0);
        assert_eq!(String::from_utf8(out).unwrap().trim(), dir.to_str().unwrap());
        assert_eq!(std::env::current_dir().unwrap(), before);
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
    fn env_set_unset_list_and_exec() {
        let mut f = MemFs::new().with_env("A", "1");
        assert_eq!(f.call(SETENV, b"B", b"2").0, 0);
        assert_eq!(f.call(SETENV, b"", b"2").0, -EINVAL);
        assert_eq!(f.call(SETENV, b"X=Y", b"2").0, -EINVAL);
        assert_eq!(s(f.call(ENVLIST, b"", b"")).1, "A=1\0B=2\0");
        assert_eq!(f.call(UNSETENV, b"A", b"").0, 0);
        assert_eq!(f.call(GETENV, b"A", b"").0, -ENOENT);
        assert_eq!(s(f.call(EXEC, b"printenv\0B\0", b"")).1, "2\n");
        assert_eq!(s(f.call(EXEC, b"echo\0a b\0c\0", b"")).1, "a b c\n");
        assert_eq!(s(f.call(EXEC, b"cat\0", b"in")), (0, "in".into()));
        assert_eq!(f.call(EXEC, b"false\0", b"").0, 1);
        assert_eq!(f.call(EXEC, b"nope\0", b"").0, -ENOENT);
        assert_eq!(f.call(EXEC, b"echo", b"").0, -EINVAL);
        assert_eq!(f.call(EXEC, b"\0", b"").0, -EINVAL);
        assert_eq!(s(f.call(EXEC_TTY, b"echo\0hi\0", b"")), (0, "hi\n".into()));
        assert_eq!(f.call(EXEC_TTY, b"nope\0", b"").0, -ENOENT);
        // jobs : programme instantané, `sleep` qui attend, kill, jobs inconnus
        assert_eq!(f.call(SPAWN, b"echo\0hi\0", b"").0, 1);
        assert_eq!(s(f.call(POLL, b"1", b"")), (0, "hi\n".into()));
        assert_eq!(f.call(SPAWN, b"sleep\x001\0", b"").0, 2);
        assert_eq!(f.call(POLL, b"2", b"").0, -EAGAIN);
        assert_eq!(f.call(WAIT, b"2", b"10").0, 0);
        assert_eq!(f.call(SPAWN, b"sleep\x001\0", b"").0, 3);
        assert_eq!(f.call(KILL, b"3", b"").0, 0);
        assert_eq!(f.call(POLL, b"3", b"").0, 143);
        assert_eq!(f.call(POLL, b"99", b"").0, -ENOENT);
        assert_eq!(f.call(SPAWN, b"nope\0", b"").0, -ENOENT);
        assert_eq!(f.call(FORGET, b"3", b"").0, 0);
        assert_eq!(f.call(POLL, b"3", b"").0, -ENOENT);
        assert_eq!(f.call(FORGET, b"2", b"").0, 0);
    }

    #[test]
    fn memfs_modes_links_touch_disk() {
        let mut f = MemFs::new();
        f.call(MKDIR, b"/d", b"");
        f.call(WRITE_FILE, b"/d/a", b"hello");
        assert_eq!(f.call(STAT_MODE, b"/d/a", b"").0, 0o644);
        assert_eq!(f.call(STAT_MODE, b"/d", b"").0, 0o755);
        assert_eq!(f.call(CHMOD, b"/d/a", b"493").0, 0);
        assert_eq!(f.call(STAT_MODE, b"/d/a", b"").0, 0o755);
        assert_eq!(f.call(CHMOD, b"/d/a", b"x").0, -EINVAL);
        assert_eq!(f.call(CHMOD, b"/nope", b"420").0, -ENOENT);
        assert_eq!(s(f.call(STAT_OWNER, b"/d/a", b"")).1, "user staff");
        let before = f.call(STAT_MTIME, b"/d/a", b"").0;
        assert_eq!(f.call(TOUCH, b"/d/a", b"").0, 0);
        assert!(f.call(STAT_MTIME, b"/d/a", b"").0 > before);
        assert_eq!(f.call(TOUCH, b"/d/new", b"").0, 0);
        assert_eq!(f.call(STAT_SIZE, b"/d/new", b"").0, 0);
        assert_eq!(f.call(SYMLINK, b"a", b"/d/l").0, 0);
        assert_eq!(f.call(SYMLINK, b"a", b"/d/l").0, -EEXIST);
        assert_eq!(f.call(LSTAT_KIND, b"/d/l", b"").0, 2);
        assert_eq!(f.call(STAT_KIND, b"/d/l", b"").0, 0);
        assert_eq!(f.call(STAT_SIZE, b"/d/l", b"").0, 5);
        assert_eq!(s(f.call(READ_FILE, b"/d/l", b"")).1, "hello");
        assert_eq!(s(f.call(READLINK, b"/d/l", b"")).1, "a");
        assert_eq!(f.call(READLINK, b"/d/a", b"").0, -EINVAL);
        assert_eq!(s(f.call(READDIR, b"/d", b"")).1, "a\0l\0new\0");
        assert_eq!(f.call(UNLINK, b"/d/l", b"").0, 0);
        assert_eq!(f.call(STAT_KIND, b"/d/l", b"").0, -ENOENT);
        let (total, free) = {
            let t = s(f.call(DISK, b"/", b"")).1;
            let mut it = t.split(' ').map(|x| x.parse::<u64>().unwrap());
            (it.next().unwrap(), it.next().unwrap())
        };
        assert_eq!(total - free, 5);
    }

    #[test]
    fn realfs_modes_links_touch_disk() {
        let dir = std::env::temp_dir().join(format!("vmfs2-{}", std::process::id()));
        let d = dir.to_string_lossy().into_owned();
        let mut f = RealFs::default();
        let p = |n: &str| format!("{d}/{n}").into_bytes();
        assert_eq!(f.call(MKDIR, d.as_bytes(), b"").0, 0);
        assert_eq!(f.call(TOUCH, &p("a"), b"").0, 0);
        assert_eq!(f.call(STAT_SIZE, &p("a"), b"").0, 0);
        assert_eq!(f.call(CHMOD, &p("a"), b"384").0, 0);
        #[cfg(unix)]
        assert_eq!(f.call(STAT_MODE, &p("a"), b"").0, 0o600);
        assert!(s(f.call(STAT_OWNER, &p("a"), b"")).1.contains(' '));
        #[cfg(unix)]
        {
            assert_eq!(f.call(SYMLINK, b"a", &p("l")).0, 0);
            assert_eq!(s(f.call(READLINK, &p("l"), b"")).1, "a");
            assert_eq!(f.call(LSTAT_KIND, &p("l"), b"").0, 2);
            assert_eq!(f.call(UNLINK, &p("l"), b"").0, 0);
            assert!(s(f.call(DISK, d.as_bytes(), b"")).1.split(' ').all(|x| x.parse::<u64>().is_ok()));
        }
        assert_eq!(f.call(UNLINK, &p("a"), b"").0, 0);
        assert_eq!(f.call(RMDIR, d.as_bytes(), b"").0, 0);
    }

    #[test]
    fn realfs_env_and_exec() {
        let mut f = RealFs::default();
        assert_eq!(f.call(SETENV, b"VM_TEST_VAR", b"hello world").0, 0);
        assert_eq!(s(f.call(GETENV, b"VM_TEST_VAR", b"")).1, "hello world");
        assert!(s(f.call(ENVLIST, b"", b"")).1.contains("VM_TEST_VAR=hello world\0"));
        assert_eq!(s(f.call(EXEC, b"printenv\0VM_TEST_VAR\0", b"")).1, "hello world\n");
        assert_eq!(s(f.call(EXEC, b"sh\0-c\0echo $VM_TEST_VAR\0", b"")).1, "hello world\n");
        assert_eq!(f.call(UNSETENV, b"VM_TEST_VAR", b"").0, 0);
        assert_eq!(f.call(GETENV, b"VM_TEST_VAR", b"").0, -ENOENT);
        assert_eq!(f.call(EXEC, b"printenv\0VM_TEST_VAR\0", b"").0, 1);
        assert_eq!(s(f.call(EXEC, b"cat\0", b"stdin data")), (0, "stdin data".into()));
        assert_eq!(s(f.call(EXEC, b"sh\0-c\0echo o; echo e >&2; exit 4\0", b"")), (4, "o\ne\n".into()));
        assert_eq!(f.call(EXEC, b"definitely-not-a-binary\0", b"").0, -ENOENT);
        assert_eq!(f.call(EXEC_TTY, b"sh\0-c\0exit 3\0", b""), (3, Vec::new()));
        let id = f.call(SPAWN, b"sh\0-c\0read x; echo got:$x; sleep 5\0", b"in\n").0;
        assert!(id > 0);
        let idb = id.to_string().into_bytes();
        assert_eq!(f.call(POLL, b"0", b"").0, -ENOENT);
        let (st, out) = f.call(WAIT, &idb, b"300");
        assert_eq!(st, -EAGAIN);
        assert_eq!(String::from_utf8_lossy(&out), "got:in\n");
        assert_eq!(f.call(KILL, &idb, b"").0, 0);
        assert_eq!(f.call(WAIT, &idb, b"3000").0, 143);
        let id = f.call(SPAWN, b"sh\0-c\0echo a; echo b >&2; exit 4\0", b"").0;
        let (st, out) = f.call(WAIT, id.to_string().as_bytes(), b"3000");
        assert_eq!((st, String::from_utf8_lossy(&out).into_owned()), (4, "a\nb\n".into()));
        assert_eq!(f.call(SPAWN, b"definitely-not-a-binary\0", b"").0, -ENOENT);
        assert_eq!(f.call(FORGET, &idb, b"").0, 0);
        assert_eq!(f.call(POLL, &idb, b"").0, -ENOENT);
        assert_eq!(f.call(EXEC_TTY, b"definitely-not-a-binary\0", b"").0, -ENOENT);
    }

    #[test]
    fn realfs_roundtrip() {
        let dir = std::env::temp_dir().join(format!("vmfs-{}", std::process::id()));
        let d = dir.to_string_lossy().into_owned();
        let mut f = RealFs::default();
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
