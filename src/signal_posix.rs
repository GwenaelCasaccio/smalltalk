//! Signaux POSIX (feature `native`) : voir `signal.rs`.

use super::*;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering};

/// Signal du système correspondant au vecteur, s'il est interceptable.
pub fn os_signal(vector: u64) -> Option<libc::c_int> {
    Some(match vector {
        SIGHUP => libc::SIGHUP,
        SIGINT => libc::SIGINT,
        SIGQUIT => libc::SIGQUIT,
        SIGUSR1 => libc::SIGUSR1,
        SIGUSR2 => libc::SIGUSR2,
        SIGPIPE => libc::SIGPIPE,
        SIGALRM => libc::SIGALRM,
        SIGTERM => libc::SIGTERM,
        SIGCHLD => libc::SIGCHLD,
        SIGCONT => libc::SIGCONT,
        SIGTSTP => libc::SIGTSTP,
        SIGTTIN => libc::SIGTTIN,
        SIGTTOU => libc::SIGTTOU,
        SIGURG => libc::SIGURG,
        SIGXCPU => libc::SIGXCPU,
        SIGXFSZ => libc::SIGXFSZ,
        SIGVTALRM => libc::SIGVTALRM,
        SIGPROF => libc::SIGPROF,
        SIGWINCH => libc::SIGWINCH,
        SIGIO => libc::SIGIO,
        _ => return None,
    })
}

/// Réciproque de `os_signal` (utilisée dans le handler : pas d'allocation).
pub(crate) fn vector_of(sig: libc::c_int) -> Option<u64> {
    (1..crate::vm::VECTORS).find(|&v| os_signal(v) == Some(sig))
}

/// Vecteurs reçus et pas encore récupérés par la VM.
static PENDING: AtomicU64 = AtomicU64::new(0);
/// Une VM reçoit-elle déjà les signaux ?
static ATTACHED: AtomicBool = AtomicBool::new(false);
/// Extrémités du tube de réveil (-1 tant qu'il n'existe pas).
static WAKE_READ: AtomicI32 = AtomicI32::new(-1);
static WAKE_WRITE: AtomicI32 = AtomicI32::new(-1);
static PIPE: OnceLock<bool> = OnceLock::new();

#[cfg(target_os = "linux")]
fn errno_ptr() -> *mut libc::c_int {
    // SAFETY: renvoie l'adresse de errno du thread courant.
    unsafe { libc::__errno_location() }
}

#[cfg(target_os = "macos")]
fn errno_ptr() -> *mut libc::c_int {
    // SAFETY: renvoie l'adresse de errno du thread courant.
    unsafe { libc::__error() }
}

extern "C" fn on_signal(sig: libc::c_int) {
    let Some(v) = vector_of(sig) else { return };
    PENDING.fetch_or(1 << v, Ordering::SeqCst);
    let fd = WAKE_WRITE.load(Ordering::Relaxed);
    if fd >= 0 {
        let e = errno_ptr();
        // SAFETY: write et errno sont utilisables dans un handler de signal ; tube non bloquant
        // (un tube plein suffit à réveiller le lecteur).
        unsafe {
            let saved = *e;
            let b = 1u8;
            libc::write(fd, (&b as *const u8).cast(), 1);
            *e = saved;
        }
    }
}

fn make_pipe() -> bool {
    let mut fds = [0 as libc::c_int; 2];
    // SAFETY: pipe/fcntl sur un tableau local de deux descripteurs.
    unsafe {
        if libc::pipe(fds.as_mut_ptr()) != 0 {
            return false;
        }
        for fd in fds {
            libc::fcntl(fd, libc::F_SETFL, libc::fcntl(fd, libc::F_GETFL) | libc::O_NONBLOCK);
            libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC);
        }
    }
    WAKE_READ.store(fds[0], Ordering::Relaxed);
    WAKE_WRITE.store(fds[1], Ordering::Relaxed);
    true
}

/// Crée le tube de réveil s'il n'existe pas encore (aussi utilisé par les événements des jobs).
pub(crate) fn ensure_pipe() {
    PIPE.get_or_init(make_pipe);
}

/// Réveille une VM qui attend (`Idle`, `ReadKey`) : un octet dans le tube de réveil.
pub(crate) fn wake() {
    let fd = WAKE_WRITE.load(Ordering::Relaxed);
    if fd >= 0 {
        let b = 1u8;
        // SAFETY: écriture non bloquante d'un octet local (un tube plein suffit à réveiller).
        unsafe {
            libc::write(fd, (&b as *const u8).cast(), 1);
        }
    }
}

/// Réserve la réception des signaux pour l'appelant ; faux si une autre VM l'a déjà.
pub(crate) fn attach() -> bool {
    if ATTACHED.swap(true, Ordering::SeqCst) {
        return false;
    }
    PIPE.get_or_init(make_pipe);
    PENDING.store(0, Ordering::SeqCst);
    drain();
    true
}

pub(crate) fn detach() {
    ATTACHED.store(false, Ordering::SeqCst);
}

/// Descripteur à surveiller pour être réveillé par un signal (-1 si aucun).
pub fn wake_fd() -> libc::c_int {
    WAKE_READ.load(Ordering::Relaxed)
}

/// Attend un signal (tube de réveil) au plus `timeout` ; sans tube, attend simplement le délai.
/// Faux si le délai est écoulé.
pub(crate) fn wait(timeout: Option<std::time::Duration>) -> bool {
    let fd = wake_fd();
    if fd < 0 {
        if let Some(t) = timeout {
            std::thread::sleep(t);
        }
        return false;
    }
    let mut p = libc::pollfd {
        fd,
        events: libc::POLLIN,
        revents: 0,
    };
    let ms = timeout.map_or(-1, |t| t.as_micros().div_ceil(1000).min(i32::MAX as u128) as i32);
    // SAFETY: un pollfd valide.
    unsafe { libc::poll(&mut p, 1, ms) != 0 }
}

/// Vide le tube de réveil.
pub(crate) fn drain() {
    let fd = wake_fd();
    if fd < 0 {
        return;
    }
    let mut buf = [0u8; 64];
    // SAFETY: lecture non bloquante dans un tampon local.
    while unsafe { libc::read(fd, buf.as_mut_ptr().cast(), buf.len()) } > 0 {}
}

/// Un signal reçu attend-il d'être récupéré ?
pub(crate) fn any() -> bool {
    PENDING.load(Ordering::Relaxed) != 0
}

/// Récupère les vecteurs reçus depuis le dernier appel. Le tube est vidé *avant* de lire
/// `PENDING` : un signal reçu entre les deux laisse au pire un réveil en trop, jamais un bit sans
/// réveil.
pub(crate) fn take() -> u64 {
    if PENDING.load(Ordering::Relaxed) == 0 {
        return 0;
    }
    drain();
    PENDING.swap(0, Ordering::SeqCst)
}

/// Action précédente d'un signal, rétablie quand le handler est retiré.
pub(crate) struct Saved(libc::sigaction);

/// Installe le handler POSIX du vecteur ; `None` si le vecteur n'a pas de signal.
pub(crate) fn install(vector: u64) -> Option<Saved> {
    let sig = os_signal(vector)?;
    // SAFETY: sigaction avec des structures locales initialisées ; `on_signal` est un handler
    // `extern "C"` qui ne fait que des opérations autorisées.
    unsafe {
        let mut act: libc::sigaction = std::mem::zeroed();
        act.sa_sigaction = on_signal as extern "C" fn(libc::c_int) as libc::sighandler_t;
        act.sa_flags = libc::SA_RESTART;
        libc::sigemptyset(&mut act.sa_mask);
        let mut old: libc::sigaction = std::mem::zeroed();
        if libc::sigaction(sig, &act, &mut old) != 0 {
            return None;
        }
        Some(Saved(old))
    }
}

/// Rétablit l'action d'avant `install`.
pub(crate) fn uninstall(vector: u64, saved: Saved) {
    if let Some(sig) = os_signal(vector) {
        // SAFETY: `saved` vient de sigaction.
        unsafe {
            libc::sigaction(sig, &saved.0, std::ptr::null_mut());
        }
    }
}
