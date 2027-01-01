//! Vrai réseau (feature `native`) : sockets TCP ou Unix (`unix:CHEMIN`), en clair ou TLS (rustls),
//! un fil par connexion ; voir `net.rs`.

use super::*;
use std::io::{ErrorKind, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream, ToSocketAddrs};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::net::{UnixListener, UnixStream};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

// --- tube de réveil (le thread d'une connexion attend la socket ou ce tube)
struct Wake {
    r: i32,
    w: i32,
}

impl Wake {
    fn new() -> Option<Wake> {
        let mut fds = [0i32; 2];
        // SAFETY: pipe/fcntl sur un tableau local de deux descripteurs.
        unsafe {
            if libc::pipe(fds.as_mut_ptr()) != 0 {
                return None;
            }
            for fd in fds {
                libc::fcntl(fd, libc::F_SETFL, libc::fcntl(fd, libc::F_GETFL) | libc::O_NONBLOCK);
                libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC);
            }
        }
        Some(Wake { r: fds[0], w: fds[1] })
    }
    fn ring(&self) {
        // SAFETY: écriture d'un octet dans notre tube non bloquant (plein : déjà réveillé).
        unsafe {
            libc::write(self.w, [1u8].as_ptr().cast(), 1);
        }
    }
    fn drain(&self) {
        let mut b = [0u8; 64];
        // SAFETY: lecture non bloquante de notre tube dans un tampon local.
        while unsafe { libc::read(self.r, b.as_mut_ptr().cast(), b.len()) } > 0 {}
    }
}

impl Drop for Wake {
    fn drop(&mut self) {
        // SAFETY: fermeture des descripteurs du tube, qui n'appartiennent qu'à nous.
        unsafe {
            libc::close(self.r);
            libc::close(self.w);
        }
    }
}

/// Attend que `fd` soit prêt (`events`) ou que le tube de réveil sonne ; rend (revents de fd, réveil).
fn wait(fd: i32, events: i16, wake: &Wake) -> (i16, bool) {
    // rien à attendre sur la socket (pair fini, tampon plein, rien à écrire) : seulement le réveil ;
    // sinon poll signale POLLHUP sur elle à chaque tour et le fil tourne en boucle jusqu'à sa
    // fermeture (des centaines de fils sous charge)
    let fd = if events == 0 { -1 } else { fd };
    let mut fds = [
        libc::pollfd { fd, events, revents: 0 },
        libc::pollfd {
            fd: wake.r,
            events: libc::POLLIN,
            revents: 0,
        },
    ];
    // SAFETY: poll sur un tableau local de deux pollfd valides.
    let n = unsafe { libc::poll(fds.as_mut_ptr(), 2, -1) };
    if n < 0 {
        return (0, false);
    }
    let woke = fds[1].revents != 0;
    if woke {
        wake.drain();
    }
    (fds[0].revents, woke)
}

// --- une connexion
#[derive(Default)]
struct SockState {
    inbound: Vec<u8>,
    outbound: Vec<u8>,
    connecting: bool,
    connected: bool,
    peer_eof: bool,
    error: Option<String>,
    closed: bool,
    done: bool,
    peer: String,
    local: String,
    fingerprint: Option<String>,
    /// a plain Unix socket: descriptors may be passed (`FD`)
    fd_capable: bool,
    /// bytes ever queued for sending: the stream position of the next queued byte
    queued: u64,
    /// descriptors to send, attached to the byte at a stream position
    out_fds: VecDeque<(u64, Vec<OwnedFd>)>,
    /// descriptors received and not yet taken
    in_fds: VecDeque<OwnedFd>,
}

struct Sock {
    st: Mutex<SockState>,
    wake: Wake,
}

impl Sock {
    fn new() -> Option<Arc<Sock>> {
        Some(Arc::new(Sock {
            st: Mutex::new(SockState::default()),
            wake: Wake::new()?,
        }))
    }
    fn set_error(&self, e: String, n: &Notifier) {
        let mut st = self.st.lock().unwrap();
        if st.error.is_none() {
            st.error = Some(e);
        }
        drop(st);
        n.notify(JOBS_VECTOR);
    }
}

/// Seed of a session's randomness, and the wall clock (seconds since 1970), for the TLS engine.
fn tls_seed() -> [u8; 32] {
    let mut seed = [0u8; 32];
    system_random(&mut seed);
    seed
}
fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// Boucle d'une connexion établie : envoie la file, lit dans `inbound`, gère TLS ; jusqu'à la
/// fermeture par nous (`closed`) ou une erreur. La fin du pair n'arrête pas l'envoi.
/// Flot d'une connexion : TCP ou socket Unix.
trait Conn: Read + Write + AsRawFd + Send + 'static {
    fn set_nonblocking(&self, nb: bool) -> std::io::Result<()>;
    fn set_write_timeout(&self, d: Option<Duration>) -> std::io::Result<()>;
    fn shutdown(&self, how: Shutdown) -> std::io::Result<()>;
    /// read, keeping the descriptors that came with the bytes (Unix sockets only)
    fn read_fds(&mut self, buf: &mut [u8], _fds: &mut Vec<OwnedFd>) -> std::io::Result<usize> {
        self.read(buf)
    }
    /// write, with descriptors attached to the first byte (Unix sockets only)
    fn write_fds(&mut self, buf: &[u8], fds: &[RawFd]) -> std::io::Result<usize> {
        if fds.is_empty() {
            self.write(buf)
        } else {
            Err(std::io::Error::from(ErrorKind::InvalidInput))
        }
    }
}
impl Conn for TcpStream {
    fn set_nonblocking(&self, nb: bool) -> std::io::Result<()> {
        TcpStream::set_nonblocking(self, nb)
    }
    fn set_write_timeout(&self, d: Option<Duration>) -> std::io::Result<()> {
        TcpStream::set_write_timeout(self, d)
    }
    fn shutdown(&self, how: Shutdown) -> std::io::Result<()> {
        TcpStream::shutdown(self, how)
    }
}
impl Conn for UnixStream {
    fn set_nonblocking(&self, nb: bool) -> std::io::Result<()> {
        UnixStream::set_nonblocking(self, nb)
    }
    fn set_write_timeout(&self, d: Option<Duration>) -> std::io::Result<()> {
        UnixStream::set_write_timeout(self, d)
    }
    fn shutdown(&self, how: Shutdown) -> std::io::Result<()> {
        UnixStream::shutdown(self, how)
    }
    fn read_fds(&mut self, buf: &mut [u8], fds: &mut Vec<OwnedFd>) -> std::io::Result<usize> {
        recv_fds(self.as_raw_fd(), buf, fds)
    }
    fn write_fds(&mut self, buf: &[u8], fds: &[RawFd]) -> std::io::Result<usize> {
        if fds.is_empty() {
            self.write(buf)
        } else {
            send_fds(self.as_raw_fd(), buf, fds)
        }
    }
}

/// Where a descriptor can only be made close on exec after it exists (`pipe` then `fcntl`,
/// `recvmsg` then `fcntl`: no `pipe2` nor `MSG_CMSG_CLOEXEC`, as on macOS), a child spawned by
/// another thread in between inherits it and keeps it open while it runs: a pipe would then never
/// reach end of file. These two-step paths hold this lock for reading, `RealFs` spawns for writing.
pub(crate) static SPAWN_LOCK: std::sync::RwLock<()> = std::sync::RwLock::new(());

/// Held around a two-step close-on-exec descriptor creation.
#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn two_step_cloexec() -> std::sync::RwLockReadGuard<'static, ()> {
    SPAWN_LOCK.read().unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// Held around `Command::spawn` by `RealFs`: no two-step descriptor creation runs meanwhile.
pub(crate) fn spawn_guard() -> std::sync::RwLockWriteGuard<'static, ()> {
    SPAWN_LOCK.write().unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// Room for the descriptors of one `recvmsg`: `SCM_MAX_FD` (253) of them, header included.
const CMSG_ROOM: usize = 1280;

/// `recvmsg` with `SCM_RIGHTS`: the descriptors that came with the bytes are added to `fds` (close
/// on exec). Descriptors cut by a too small buffer (`MSG_CTRUNC`) are an error.
fn recv_fds(fd: RawFd, buf: &mut [u8], fds: &mut Vec<OwnedFd>) -> std::io::Result<usize> {
    let mut cbuf = [0u64; CMSG_ROOM / 8];
    let mut iov = libc::iovec {
        iov_base: buf.as_mut_ptr().cast(),
        iov_len: buf.len(),
    };
    // SAFETY: a zeroed msghdr is valid; it points to local buffers that outlive the call.
    let mut msg: libc::msghdr = unsafe { std::mem::zeroed() };
    msg.msg_iov = &mut iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cbuf.as_mut_ptr().cast();
    msg.msg_controllen = CMSG_ROOM as _;
    #[cfg(any(target_os = "linux", target_os = "android"))]
    let flags = libc::MSG_CMSG_CLOEXEC;
    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    let flags = 0;
    // no MSG_CMSG_CLOEXEC: no spawn between recvmsg and the fcntl below
    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    let _no_spawn = two_step_cloexec();
    // SAFETY: recvmsg on our socket with the header above.
    let n = unsafe { libc::recvmsg(fd, &mut msg, flags) };
    if n < 0 {
        return Err(std::io::Error::last_os_error());
    }
    // SAFETY: walking the control messages the kernel wrote into cbuf, with the libc macros;
    // each SCM_RIGHTS payload is an array of descriptors now owned by us.
    unsafe {
        let mut c = libc::CMSG_FIRSTHDR(&msg);
        while !c.is_null() {
            if (*c).cmsg_level == libc::SOL_SOCKET && (*c).cmsg_type == libc::SCM_RIGHTS {
                let data = libc::CMSG_DATA(c);
                let len = ((*c).cmsg_len as usize).saturating_sub(data as usize - c as usize);
                for i in 0..len / size_of::<RawFd>() {
                    let r = std::ptr::read_unaligned(data.cast::<RawFd>().add(i));
                    #[cfg(not(any(target_os = "linux", target_os = "android")))]
                    libc::fcntl(r, libc::F_SETFD, libc::FD_CLOEXEC);
                    fds.push(OwnedFd::from_raw_fd(r));
                }
            }
            c = libc::CMSG_NXTHDR(&msg, c);
        }
    }
    if msg.msg_flags & libc::MSG_CTRUNC != 0 {
        return Err(std::io::Error::other("too many descriptors in one message"));
    }
    Ok(n as usize)
}

/// `sendmsg` with `SCM_RIGHTS`: `fds` (at most `FD_MAX_SEND`) attached to the first byte of `buf`.
fn send_fds(fd: RawFd, buf: &[u8], fds: &[RawFd]) -> std::io::Result<usize> {
    let mut cbuf = [0u64; 32];
    let bytes = std::mem::size_of_val(fds);
    let mut iov = libc::iovec {
        iov_base: buf.as_ptr().cast_mut().cast(),
        iov_len: buf.len(),
    };
    // SAFETY: as in recv_fds; the control buffer (256 bytes) holds 28 descriptors and the header,
    // filled with the libc macros before sendmsg.
    unsafe {
        let mut msg: libc::msghdr = std::mem::zeroed();
        msg.msg_iov = &mut iov;
        msg.msg_iovlen = 1;
        msg.msg_control = cbuf.as_mut_ptr().cast();
        msg.msg_controllen = libc::CMSG_SPACE(bytes as u32) as _;
        let c = libc::CMSG_FIRSTHDR(&msg);
        (*c).cmsg_level = libc::SOL_SOCKET;
        (*c).cmsg_type = libc::SCM_RIGHTS;
        (*c).cmsg_len = libc::CMSG_LEN(bytes as u32) as _;
        let data = libc::CMSG_DATA(c).cast::<RawFd>();
        for (i, &f) in fds.iter().enumerate() {
            std::ptr::write_unaligned(data.add(i), f);
        }
        #[cfg(any(target_os = "linux", target_os = "android"))]
        let flags = libc::MSG_NOSIGNAL;
        #[cfg(not(any(target_os = "linux", target_os = "android")))]
        let flags = 0;
        let n = libc::sendmsg(fd, &msg, flags);
        if n < 0 {
            Err(std::io::Error::last_os_error())
        } else {
            Ok(n as usize)
        }
    }
}

/// Sends some of `out` (which starts at stream position `sent`), attaching each group of
/// descriptors to the byte at its position; never sends past the next group.
fn send_some<S: Conn>(conn: &mut S, out: &mut Vec<u8>, fds: &mut VecDeque<(u64, Vec<OwnedFd>)>, sent: &mut u64) -> std::io::Result<usize> {
    let rel = |p: u64, sent: u64| (p - sent) as usize;
    let (limit, attach) = match fds.front() {
        Some(&(p, _)) if p == *sent => (fds.get(1).map_or(out.len(), |g| rel(g.0, *sent)), true),
        Some(&(p, _)) => (rel(p, *sent), false),
        None => (out.len(), false),
    };
    let raw: Vec<RawFd> = if attach {
        fds[0].1.iter().map(|f| f.as_raw_fd()).collect()
    } else {
        Vec::new()
    };
    let k = conn.write_fds(&out[..limit.min(out.len())], &raw)?;
    if attach && k > 0 {
        fds.pop_front();
    }
    out.drain(..k);
    *sent += k as u64;
    Ok(k)
}

/// Serveur : TCP ou socket Unix ; `accept` rend la connexion et le nom de l'autre bout.
trait Accept: AsRawFd + Send + 'static {
    type C: Conn;
    fn accept_conn(&self) -> std::io::Result<(Self::C, String)>;
    fn local(&self) -> String;
}
impl Accept for TcpListener {
    type C = TcpStream;
    fn accept_conn(&self) -> std::io::Result<(TcpStream, String)> {
        // sans Nagle : un petit message (requête, réponse de CapTP) part tout de suite, sinon
        // l'acquittement retardé de l'autre bout ajoute ≈ 40 ms à chaque aller-retour
        self.accept().map(|(s, a)| {
            let _ = s.set_nodelay(true);
            (s, a.to_string())
        })
    }
    fn local(&self) -> String {
        self.local_addr().map(|a| a.to_string()).unwrap_or_default()
    }
}
impl Accept for UnixListener {
    type C = UnixStream;
    fn accept_conn(&self) -> std::io::Result<(UnixStream, String)> {
        self.accept().map(|(s, _)| (s, "unix".to_string()))
    }
    fn local(&self) -> String {
        self.local_addr()
            .ok()
            .and_then(|a| a.as_pathname().map(|p| format!("unix:{}", p.display())))
            .unwrap_or_default()
    }
}

fn run<S: Conn>(sock: Arc<Sock>, mut tcp: S, mut tls: Option<crate::tls::TlsSession>, n: Notifier) {
    let fd = tcp.as_raw_fd();
    let _ = tcp.set_nonblocking(true);
    if tls.is_none() {
        let mut st = sock.st.lock().unwrap();
        st.connecting = false;
        st.connected = true;
        drop(st);
        n.notify(JOBS_VECTOR);
    }
    // ciphertext (TLS) or data (clear) to send
    let mut raw_out: Vec<u8> = Vec::new();
    let mut out_fds: VecDeque<(u64, Vec<OwnedFd>)> = VecDeque::new();
    let mut sent: u64 = 0;
    let mut buf = vec![0u8; 16384];
    loop {
        let (closed, want_read) = {
            let mut st = sock.st.lock().unwrap();
            if !st.outbound.is_empty() {
                let out = std::mem::take(&mut st.outbound);
                match &mut tls {
                    // the engine takes what fits; the rest waits for the next turn
                    Some(c) => {
                        let k = c.write(&out).unwrap_or(out.len());
                        st.outbound = out[k..].to_vec();
                    }
                    None => raw_out.extend(out),
                }
            }
            out_fds.append(&mut st.out_fds);
            (st.closed, st.inbound.len() < READ_LIMIT && !st.peer_eof)
        };
        if let Some(c) = &mut tls {
            raw_out.extend(c.take_outgoing(usize::MAX));
        }
        if closed {
            if let Some(c) = &mut tls {
                c.close();
                raw_out.extend(c.take_outgoing(usize::MAX));
            }
            let _ = tcp.set_nonblocking(false);
            let _ = tcp.set_write_timeout(Some(Duration::from_secs(2)));
            while !raw_out.is_empty() && send_some(&mut tcp, &mut raw_out, &mut out_fds, &mut sent).is_ok_and(|k| k > 0) {}
            let _ = tcp.shutdown(Shutdown::Both);
            break;
        }
        let want_write = !raw_out.is_empty();
        let events = (if want_read { libc::POLLIN } else { 0 }) | (if want_write { libc::POLLOUT } else { 0 });
        let (re, _) = wait(fd, events, &sock.wake);
        let mut changed = false;
        let mut error: Option<String> = None;
        let mut eof = false;
        if want_read && re & (libc::POLLIN | libc::POLLHUP | libc::POLLERR) != 0 {
            let mut got: Vec<u8> = Vec::new();
            let mut got_fds: Vec<OwnedFd> = Vec::new();
            match tcp.read_fds(&mut buf, &mut got_fds) {
                Ok(0) => eof = true,
                Ok(k) => match &mut tls {
                    Some(c) => {
                        let mut off = 0;
                        while off < k {
                            let taken = c.feed(&buf[off..k]);
                            got.extend(c.read(usize::MAX));
                            if taken == 0 {
                                break;
                            }
                            off += taken;
                        }
                        got.extend(c.read(usize::MAX));
                        if let Some(e) = c.error().map(str::to_string) {
                            // the alert (e.g. a refused pin) goes to the peer before closing
                            raw_out.extend(c.take_outgoing(usize::MAX));
                            let _ = tcp.write(&raw_out);
                            error = Some(e);
                        } else if c.peer_closed() {
                            eof = true;
                        }
                    }
                    None => got.extend_from_slice(&buf[..k]),
                },
                Err(e) if e.kind() == ErrorKind::WouldBlock => {}
                Err(e) => error = Some(e.to_string()),
            }
            let mut st = sock.st.lock().unwrap();
            if !got_fds.is_empty() {
                // a peer that sends descriptors nobody takes: the connection fails (they are closed)
                if st.in_fds.len() + got_fds.len() > FD_MAX_QUEUED {
                    error = Some("too many descriptors".into());
                } else {
                    st.in_fds.extend(got_fds);
                }
            }
            if !got.is_empty() {
                st.inbound.extend(got);
                changed = true;
            }
            if eof {
                st.peer_eof = true;
                changed = true;
            }
            if let Some(c) = &tls
                && !st.connected
                && c.is_ready()
            {
                st.connecting = false;
                st.connected = true;
                st.fingerprint = c.info("fingerprint");
                changed = true;
            }
        }
        if let Some(c) = &mut tls {
            // the handshake can produce data to send after a read
            raw_out.extend(c.take_outgoing(usize::MAX));
        }
        if error.is_none() && !raw_out.is_empty() && (re & libc::POLLOUT != 0 || !want_write) {
            match send_some(&mut tcp, &mut raw_out, &mut out_fds, &mut sent) {
                Ok(_) => {}
                Err(e) if e.kind() == ErrorKind::WouldBlock => {}
                Err(e) => error = Some(e.to_string()),
            }
        }
        if let Some(e) = error {
            sock.set_error(e, &n);
            break;
        }
        if changed {
            n.notify(JOBS_VECTOR);
        }
    }
    let mut st = sock.st.lock().unwrap();
    st.done = true;
    st.connecting = false;
    drop(st);
    n.notify(JOBS_VECTOR);
}

// --- un serveur
#[derive(Default)]
struct ListenState {
    pending: VecDeque<u64>,
    error: Option<String>,
    closed: bool,
    local: String,
    fingerprint: Option<String>,
}

struct Listener {
    st: Mutex<ListenState>,
    wake: Wake,
}

/// A descriptor handle (`FD`): writable only when we created the memory.
struct Handle {
    fd: OwnedFd,
    writable: bool,
}

/// Les sockets et serveurs de `RealFs`.
#[derive(Default)]
pub struct Net {
    socks: Arc<Mutex<BTreeMap<u64, Arc<Sock>>>>,
    listeners: BTreeMap<u64, Arc<Listener>>,
    next: Arc<AtomicU64>,
    notifier: Notifier,
    handles: BTreeMap<u64, Handle>,
    next_handle: u64,
}

fn load_server_config(cert: &str, key: &str) -> Result<crate::tls::ServerIdentity, String> {
    let certs = std::fs::read(cert).map_err(|e| format!("{cert}: {e}"))?;
    let keys = std::fs::read(key).map_err(|e| format!("{key}: {e}"))?;
    let (certs, key_der) =
        crate::tls::parse_pem(&certs, &keys).map_err(|e| format!("{}: {e}", if e.starts_with("key") { key } else { cert }))?;
    crate::tls::server_identity(crate::tls::ProviderKind::default_for_host(), certs, key_der, now_secs())
}

impl Net {
    pub fn set_notifier(&mut self, n: Notifier) {
        self.notifier = n;
    }
    fn next_id(&self) -> u64 {
        self.next.fetch_add(1, Ordering::SeqCst) + 1
    }
    /// Une socket ou un serveur peut-il encore produire un événement ?
    pub fn busy(&self) -> bool {
        self.listeners.values().any(|l| !l.st.lock().unwrap().closed)
            || self.socks.lock().unwrap().values().any(|s| !s.st.lock().unwrap().done)
    }

    /// `addr` = `hôte:port` à écouter ; options `tls cert=… key=…`.
    pub fn listen(&mut self, addr: &str, opts: &str) -> R {
        let tls = if option(opts, "tls").is_some() {
            let (Some(cert), Some(key)) = (option(opts, "cert"), option(opts, "key")) else {
                return fail("tls needs cert=PATH key=PATH");
            };
            match load_server_config(cert, key) {
                Ok(c) => Some(c),
                Err(e) => return fail(&e),
            }
        } else {
            None
        };
        if addr == "unix:" {
            return fail("address must be host:port or unix:PATH");
        }
        match unix_path(addr) {
            Some(path) => match UnixListener::bind(path) {
                Ok(l) => {
                    let _ = l.set_nonblocking(true);
                    self.serve(l, tls, Some(path.to_string()))
                }
                Err(e) => (-(e.raw_os_error().unwrap_or(5) as i64), e.to_string().into_bytes()),
            },
            None => match TcpListener::bind(addr) {
                Ok(l) => {
                    let _ = l.set_nonblocking(true);
                    self.serve(l, tls, None)
                }
                Err(e) => (-(e.raw_os_error().unwrap_or(5) as i64), e.to_string().into_bytes()),
            },
        }
    }

    /// Fil d'un serveur : accepte les connexions, un fil chacune ; une socket Unix est retirée du
    /// système de fichiers à la fermeture du serveur.
    fn serve<L: Accept>(&mut self, listener: L, tls: Option<crate::tls::ServerIdentity>, unix: Option<String>) -> R {
        let Some(wake) = Wake::new() else { return err(5) };
        let l = Arc::new(Listener {
            st: Mutex::new(ListenState::default()),
            wake,
        });
        {
            let mut st = l.st.lock().unwrap();
            st.local = listener.local();
            st.fingerprint = tls.as_ref().map(|id| id.fingerprint.clone());
        }
        let id = self.next_id();
        self.listeners.insert(id, l.clone());
        let socks = self.socks.clone();
        let next = self.next.clone();
        // événements du serveur marqués de son numéro, ceux d'une connexion acceptée du sien
        let n = self.notifier.tagged(crate::fs::sock_tag(id));
        std::thread::spawn(move || {
            let fd = listener.as_raw_fd();
            loop {
                if l.st.lock().unwrap().closed {
                    if let Some(path) = &unix {
                        let _ = std::fs::remove_file(path);
                    }
                    break;
                }
                let (re, _) = wait(fd, libc::POLLIN, &l.wake);
                if re == 0 {
                    continue;
                }
                loop {
                    match listener.accept_conn() {
                        Ok((tcp, peer)) => {
                            let Some(sock) = Sock::new() else { break };
                            let sid = next.fetch_add(1, Ordering::SeqCst) + 1;
                            {
                                let mut st = sock.st.lock().unwrap();
                                st.peer = peer;
                                st.local = listener.local();
                                st.connecting = true;
                                st.fingerprint = tls.as_ref().map(|id| id.fingerprint.clone());
                                st.fd_capable = unix.is_some() && tls.is_none();
                            }
                            socks.lock().unwrap().insert(sid, sock.clone());
                            let n2 = n.tagged(crate::fs::sock_tag(sid));
                            let conn = match &tls {
                                Some(id) => match crate::tls::TlsSession::server(id, tls_seed(), now_secs()) {
                                    Ok(c) => Some(c),
                                    Err(e) => {
                                        sock.set_error(e, &n2);
                                        continue;
                                    }
                                },
                                None => None,
                            };
                            std::thread::spawn(move || run(sock, tcp, conn, n2));
                            l.st.lock().unwrap().pending.push_back(sid);
                            n.notify(JOBS_VECTOR);
                        }
                        Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                        Err(e) => {
                            l.st.lock().unwrap().error = Some(e.to_string());
                            n.notify(JOBS_VECTOR);
                            break;
                        }
                    }
                }
            }
        });
        (id as i64, Vec::new())
    }

    pub fn accept(&mut self, id: u64) -> R {
        let Some(l) = self.listeners.get(&id) else { return err(ENOENT) };
        match l.st.lock().unwrap().pending.pop_front() {
            Some(s) => (s as i64, Vec::new()),
            None => err(EAGAIN),
        }
    }

    /// Connexion (asynchrone) à `hôte:port` ; options `tls`, `pin=EMPREINTE`.
    pub fn connect(&mut self, addr: &str, opts: &str) -> R {
        if addr.starts_with("rendezvous:") {
            return fail("rendezvous: only through the relay of a web page (wasm/relay.mjs)");
        }
        if let Some(path) = unix_path(addr) {
            return self.connect_unix(path.to_string());
        }
        if addr == "unix:" {
            return fail("address must be host:port or unix:PATH");
        }
        let Some((host, port)) = split_addr(addr) else {
            return fail("address must be host:port or unix:PATH");
        };
        let Some(sock) = Sock::new() else { return err(5) };
        sock.st.lock().unwrap().connecting = true;
        let id = self.next_id();
        self.socks.lock().unwrap().insert(id, sock.clone());
        let tls = option(opts, "tls").is_some();
        let pin = option(opts, "pin").map(|p| p.to_string());
        let n = self.notifier.tagged(crate::fs::sock_tag(id));
        std::thread::spawn(move || {
            let addrs: Vec<_> = match (host.as_str(), port).to_socket_addrs() {
                Ok(a) => a.collect(),
                Err(e) => return sock.set_error(e.to_string(), &n),
            };
            let mut last = String::from("no address");
            let mut stream = None;
            for a in addrs {
                match TcpStream::connect_timeout(&a, Duration::from_secs(10)) {
                    Ok(s) => {
                        // sans Nagle (voir accept_conn)
                        let _ = s.set_nodelay(true);
                        stream = Some(s);
                        break;
                    }
                    Err(e) => last = e.to_string(),
                }
            }
            let Some(tcp) = stream else {
                sock.set_error(last, &n);
                sock.st.lock().unwrap().done = true;
                return;
            };
            {
                let mut st = sock.st.lock().unwrap();
                st.peer = tcp.peer_addr().map(|a| a.to_string()).unwrap_or_default();
                st.local = tcp.local_addr().map(|a| a.to_string()).unwrap_or_default();
            }
            if !tls {
                return run(sock, tcp, None, n);
            }
            let opts = crate::tls::ClientOptions::pinned(&host, pin.as_deref());
            match crate::tls::TlsSession::client(crate::tls::ProviderKind::default_for_host(), &opts, tls_seed(), now_secs()) {
                Ok(c) => run(sock, tcp, Some(c), n),
                Err(e) => sock.set_error(e, &n),
            }
        });
        (id as i64, Vec::new())
    }

    /// Connexion (asynchrone) à une socket Unix, en clair.
    fn connect_unix(&mut self, path: String) -> R {
        let Some(sock) = Sock::new() else { return err(5) };
        sock.st.lock().unwrap().connecting = true;
        let id = self.next_id();
        self.socks.lock().unwrap().insert(id, sock.clone());
        let n = self.notifier.tagged(crate::fs::sock_tag(id));
        std::thread::spawn(move || match UnixStream::connect(&path) {
            Ok(s) => {
                {
                    let mut st = sock.st.lock().unwrap();
                    st.peer = format!("unix:{path}");
                    st.local = "unix".to_string();
                    st.fd_capable = true;
                }
                run(sock, s, None, n)
            }
            Err(e) => {
                sock.set_error(e.to_string(), &n);
                sock.st.lock().unwrap().done = true;
            }
        });
        (id as i64, Vec::new())
    }

    fn sock(&self, id: u64) -> Option<Arc<Sock>> {
        self.socks.lock().unwrap().get(&id).cloned()
    }

    pub fn write(&mut self, id: u64, b: &[u8]) -> R {
        let Some(s) = self.sock(id) else { return err(ENOENT) };
        let mut st = s.st.lock().unwrap();
        if st.closed || st.error.is_some() || st.done {
            return err(EPIPE);
        }
        st.outbound.extend_from_slice(b);
        st.queued += b.len() as u64;
        drop(st);
        s.wake.ring();
        (b.len() as i64, Vec::new())
    }

    pub fn read(&mut self, id: u64, max: usize) -> R {
        let Some(s) = self.sock(id) else { return err(ENOENT) };
        let mut st = s.st.lock().unwrap();
        let full = st.inbound.len() >= READ_LIMIT;
        let k = max.min(st.inbound.len());
        let out: Vec<u8> = st.inbound.drain(..k).collect();
        drop(st);
        if full {
            s.wake.ring();
        }
        data(out)
    }

    pub fn state(&self, id: u64) -> R {
        if let Some(l) = self.listeners.get(&id) {
            let st = l.st.lock().unwrap();
            let bits = (if st.pending.is_empty() { 0 } else { PENDING }) | (if st.error.is_some() { ERROR } else { 0 });
            return (bits, Vec::new());
        }
        let Some(s) = self.sock(id) else { return err(ENOENT) };
        let st = s.st.lock().unwrap();
        let mut bits = 0;
        if st.connected {
            bits |= CONNECTED;
        }
        if !st.inbound.is_empty() {
            bits |= DATA;
        }
        if st.inbound.is_empty() && (st.peer_eof || (st.done && st.connected)) {
            bits |= EOF;
        }
        if st.error.is_some() {
            bits |= ERROR;
        }
        if st.connecting {
            bits |= CONNECTING;
        }
        (bits, Vec::new())
    }

    pub fn close(&mut self, id: u64) -> R {
        if let Some(l) = self.listeners.remove(&id) {
            l.st.lock().unwrap().closed = true;
            l.wake.ring();
            return (0, Vec::new());
        }
        let Some(s) = self.socks.lock().unwrap().remove(&id) else {
            return err(ENOENT);
        };
        s.st.lock().unwrap().closed = true;
        s.wake.ring();
        (0, Vec::new())
    }

    /// `peer`, `local`, `error`, `fingerprint` (TLS : certificat du serveur).
    pub fn info(&self, id: u64, key: &str) -> R {
        let v = if let Some(l) = self.listeners.get(&id) {
            let st = l.st.lock().unwrap();
            match key {
                "local" => Some(st.local.clone()),
                "error" => st.error.clone(),
                "fingerprint" => st.fingerprint.clone(),
                _ => None,
            }
        } else {
            let Some(s) = self.sock(id) else { return err(ENOENT) };
            let st = s.st.lock().unwrap();
            match key {
                "peer" => Some(st.peer.clone()),
                "local" => Some(st.local.clone()),
                "error" => st.error.clone(),
                "fingerprint" => st.fingerprint.clone(),
                _ => return err(EINVAL),
            }
        };
        v.map_or_else(|| err(ENOENT), |s| data(s.into_bytes()))
    }
}

impl Drop for Net {
    fn drop(&mut self) {
        for l in self.listeners.values() {
            l.st.lock().unwrap().closed = true;
            l.wake.ring();
        }
        for s in self.socks.lock().unwrap().values() {
            s.st.lock().unwrap().closed = true;
            s.wake.ring();
        }
    }
}

pub fn system_random(out: &mut [u8]) {
    use ring::rand::SecureRandom;
    let _ = ring::rand::SystemRandom::new().fill(out);
}

/// Certificat auto-signé pour les noms `hosts` (séparés par des virgules) : (cert PEM, clé PEM,
/// empreinte SHA-256 du certificat).
pub fn cert_gen(hosts: &str) -> Result<(String, String, String), String> {
    let names: Vec<String> = hosts.split(',').map(|h| h.trim().to_string()).filter(|h| !h.is_empty()).collect();
    let ck = rcgen::generate_simple_self_signed(names).map_err(|e| e.to_string())?;
    Ok((ck.cert.pem(), ck.key_pair.serialize_pem(), sha256_hex(ck.cert.der())))
}

// --- descriptors (`fs::FD`)

fn os_err(e: &std::io::Error) -> R {
    err(e.raw_os_error().map_or(crate::fs::EIO, i64::from))
}

fn last_err() -> R {
    os_err(&std::io::Error::last_os_error())
}

/// `fstat`: (mode, size).
fn fd_stat(fd: RawFd) -> Result<(libc::mode_t, u64), R> {
    // SAFETY: fstat into a zeroed local stat.
    let mut st: libc::stat = unsafe { std::mem::zeroed() };
    if unsafe { libc::fstat(fd, &mut st) } != 0 {
        return Err(last_err());
    }
    Ok((st.st_mode, st.st_size.max(0) as u64))
}

/// Anonymous shared memory: `memfd_create` on Linux, else an unlinked file of the temporary directory.
fn anonymous_memory() -> Result<OwnedFd, R> {
    #[cfg(any(target_os = "linux", target_os = "android"))]
    {
        // SAFETY: memfd_create with a static name; the new descriptor is ours.
        let fd = unsafe { libc::memfd_create(c"st-shm".as_ptr(), libc::MFD_CLOEXEC) };
        if fd < 0 {
            return Err(last_err());
        }
        // SAFETY: fd was just created and is owned by nobody else.
        Ok(unsafe { OwnedFd::from_raw_fd(fd) })
    }
    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    {
        use std::os::unix::fs::OpenOptionsExt;
        static N: AtomicU64 = AtomicU64::new(0);
        let path = std::env::temp_dir().join(format!("st-shm-{}-{}", crate::sys::process_id(), N.fetch_add(1, Ordering::SeqCst)));
        let f = std::fs::OpenOptions::new()
            .read(true)
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&path)
            .map_err(|e| os_err(&e))?;
        let _ = std::fs::remove_file(&path);
        Ok(OwnedFd::from(f))
    }
}

/// Positional read of up to `n` bytes at `off`, appended to `out`; stops at the end of the file.
fn pread_into(fd: RawFd, off: u64, n: u64, out: &mut Vec<u8>) -> Result<u64, R> {
    let start = out.len();
    out.resize(start + n as usize, 0);
    let mut got = 0u64;
    while got < n {
        // SAFETY: pread into the part of `out` reserved above.
        let k = unsafe {
            libc::pread(
                fd,
                out[start + got as usize..].as_mut_ptr().cast(),
                (n - got) as usize,
                (off + got) as libc::off_t,
            )
        };
        if k < 0 {
            let e = std::io::Error::last_os_error();
            if e.kind() == ErrorKind::Interrupted {
                continue;
            }
            out.truncate(start);
            return Err(os_err(&e));
        }
        if k == 0 {
            break;
        }
        got += k as u64;
    }
    out.truncate(start + got as usize);
    Ok(got)
}

/// The descriptor of handle `h` if it is a pipe (`ESPIPE` otherwise), and whether `events` are ready
/// now (`poll` without waiting).
fn pipe_ready(x: Option<&Handle>, events: libc::c_short) -> Result<(RawFd, libc::c_short), R> {
    let Some(x) = x else { return Err(err(EBADF)) };
    let fd = x.fd.as_raw_fd();
    let (mode, _) = fd_stat(fd)?;
    if mode & libc::S_IFMT != libc::S_IFIFO {
        return Err(err(crate::fs::ESPIPE));
    }
    // the wrong end (poll would only say "not ready")
    // SAFETY: fcntl on a descriptor we hold.
    let acc = unsafe { libc::fcntl(fd, libc::F_GETFL) } & libc::O_ACCMODE;
    let want = if events == libc::POLLOUT { libc::O_RDONLY } else { libc::O_WRONLY };
    if acc == want {
        return Err(err(EBADF));
    }
    let mut p = libc::pollfd { fd, events, revents: 0 };
    // SAFETY: poll of one descriptor we hold, without waiting.
    if unsafe { libc::poll(&mut p, 1, 0) } < 0 {
        return Err(last_err());
    }
    Ok((fd, p.revents))
}

impl Net {
    fn add_handle(&mut self, fd: OwnedFd, writable: bool) -> R {
        if self.handles.len() >= FD_MAX_HANDLES {
            return err(crate::fs::EMFILE);
        }
        self.next_handle += 1;
        self.handles.insert(self.next_handle, Handle { fd, writable });
        (self.next_handle as i64, Vec::new())
    }
    fn writable_handle(&self, h: u64) -> Result<RawFd, R> {
        match self.handles.get(&h) {
            None => Err(err(EBADF)),
            Some(x) if !x.writable => Err(err(EACCES)),
            Some(x) => Ok(x.fd.as_raw_fd()),
        }
    }
}

impl FdOps for Net {
    fn fd_recv(&mut self, sock: u64) -> R {
        let Some(s) = self.sock(sock) else { return err(ENOENT) };
        if self.handles.len() >= FD_MAX_HANDLES {
            return err(crate::fs::EMFILE);
        }
        let fd = s.st.lock().unwrap().in_fds.pop_front();
        match fd {
            Some(fd) => self.add_handle(fd, false),
            None => err(EAGAIN),
        }
    }
    fn fd_count(&self, sock: u64) -> R {
        self.sock(sock)
            .map_or_else(|| err(ENOENT), |s| (s.st.lock().unwrap().in_fds.len() as i64, Vec::new()))
    }
    fn fd_send(&mut self, sock: u64, handles: &[u64], b: &[u8]) -> R {
        let Some(s) = self.sock(sock) else { return err(ENOENT) };
        let mut dups = Vec::with_capacity(handles.len());
        for h in handles {
            let Some(x) = self.handles.get(h) else { return err(EBADF) };
            match x.fd.try_clone() {
                Ok(d) => dups.push(d),
                Err(e) => return os_err(&e),
            }
        }
        let mut st = s.st.lock().unwrap();
        if !st.fd_capable {
            return err(EINVAL);
        }
        if st.closed || st.error.is_some() || st.done {
            return err(EPIPE);
        }
        let at = st.queued;
        st.outbound.extend_from_slice(b);
        st.queued += b.len() as u64;
        if !dups.is_empty() {
            st.out_fds.push_back((at, dups));
        }
        drop(st);
        s.wake.ring();
        (b.len() as i64, Vec::new())
    }
    fn fd_memfd(&mut self, size: u64) -> R {
        if self.handles.len() >= FD_MAX_HANDLES {
            return err(crate::fs::EMFILE);
        }
        let fd = match anonymous_memory() {
            Ok(fd) => fd,
            Err(r) => return r,
        };
        // SAFETY: ftruncate of the descriptor we just created.
        if unsafe { libc::ftruncate(fd.as_raw_fd(), size as libc::off_t) } != 0 {
            return last_err();
        }
        self.add_handle(fd, true)
    }
    fn fd_size(&self, h: u64) -> R {
        let Some(x) = self.handles.get(&h) else { return err(EBADF) };
        fd_stat(x.fd.as_raw_fd()).map_or_else(|r| r, |(_, n)| (n as i64, Vec::new()))
    }
    fn fd_info(&self, h: u64) -> R {
        let Some(x) = self.handles.get(&h) else { return err(EBADF) };
        let (mode, size) = match fd_stat(x.fd.as_raw_fd()) {
            Ok(m) => m,
            Err(r) => return r,
        };
        let kind = match mode & libc::S_IFMT {
            m if m == libc::S_IFREG => "file",
            m if m == libc::S_IFIFO => "pipe",
            m if m == libc::S_IFSOCK => "socket",
            m if m == libc::S_IFDIR => "directory",
            _ => "other",
        };
        data(format!("{kind} {size} {}", if x.writable { "rw" } else { "ro" }).into_bytes())
    }
    fn fd_read(&self, h: u64, off: u64, n: u64, stride: u64, rows: u64) -> R {
        let Some(x) = self.handles.get(&h) else { return err(EBADF) };
        let mut out = Vec::new();
        for r in 0..rows {
            let at = off + r * stride;
            if at.checked_add(n).is_none_or(|e| e > i64::MAX as u64) {
                return err(EINVAL);
            }
            match pread_into(x.fd.as_raw_fd(), at, n, &mut out) {
                Ok(k) if k < n => break,
                Ok(_) => {}
                Err(r) => return r,
            }
        }
        data(out)
    }
    fn fd_write(&mut self, h: u64, off: u64, b: &[u8]) -> R {
        let fd = match self.writable_handle(h) {
            Ok(fd) => fd,
            Err(r) => return r,
        };
        let size = match fd_stat(fd) {
            Ok((m, _)) if m & libc::S_IFMT == libc::S_IFIFO => return err(crate::fs::ESPIPE),
            Ok((_, n)) => n,
            Err(r) => return r,
        };
        if off.checked_add(b.len() as u64).is_none_or(|e| e > size) {
            return err(EINVAL);
        }
        let mut done = 0usize;
        while done < b.len() {
            // SAFETY: pwrite from the caller's slice to our descriptor.
            let k = unsafe { libc::pwrite(fd, b[done..].as_ptr().cast(), b.len() - done, (off + done as u64) as libc::off_t) };
            if k < 0 {
                let e = std::io::Error::last_os_error();
                if e.kind() == ErrorKind::Interrupted {
                    continue;
                }
                return os_err(&e);
            }
            if k == 0 {
                return err(crate::fs::EIO);
            }
            done += k as usize;
        }
        (b.len() as i64, Vec::new())
    }
    fn fd_resize(&mut self, h: u64, size: u64) -> R {
        let fd = match self.writable_handle(h) {
            Ok(fd) => fd,
            Err(r) => return r,
        };
        // SAFETY: ftruncate of memory we created.
        if unsafe { libc::ftruncate(fd, size as libc::off_t) } != 0 {
            return last_err();
        }
        (0, Vec::new())
    }
    fn fd_close(&mut self, h: u64) -> R {
        self.handles.remove(&h).map_or_else(|| err(EBADF), |_| (0, Vec::new()))
    }
    fn fd_pipe(&mut self) -> R {
        if self.handles.len() + 2 > FD_MAX_HANDLES {
            return err(crate::fs::EMFILE);
        }
        let mut fds = [0 as RawFd; 2];
        // Close on exec from the start: an end inherited by a child that another thread spawns
        // stays open as long as that child runs, so the reader would see no end of file.
        #[cfg(any(target_os = "linux", target_os = "android"))]
        // SAFETY: pipe2 into a local array; both descriptors are ours.
        let made = unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_CLOEXEC) };
        #[cfg(not(any(target_os = "linux", target_os = "android")))]
        let made = {
            let _no_spawn = two_step_cloexec();
            // SAFETY: pipe into a local array, then fcntl on the two new descriptors.
            unsafe {
                let made = libc::pipe(fds.as_mut_ptr());
                if made == 0 {
                    for fd in fds {
                        libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC);
                    }
                }
                made
            }
        };
        if made != 0 {
            return last_err();
        }
        // SAFETY: the two descriptors the call just made, owned from here on.
        let (r, w) = unsafe { (OwnedFd::from_raw_fd(fds[0]), OwnedFd::from_raw_fd(fds[1])) };
        let hr = self.add_handle(r, false).0;
        let hw = self.add_handle(w, true).0;
        (hr, hw.to_string().into_bytes())
    }
    fn fd_pread(&mut self, h: u64, max: u64) -> R {
        let (fd, ev) = match pipe_ready(self.handles.get(&h), libc::POLLIN) {
            Ok(x) => x,
            Err(r) => return r,
        };
        if ev & (libc::POLLIN | libc::POLLHUP | libc::POLLERR) == 0 {
            return err(EAGAIN);
        }
        let mut out = vec![0u8; max.min(1 << 20) as usize];
        loop {
            // SAFETY: read into our buffer; poll said it will not wait.
            let k = unsafe { libc::read(fd, out.as_mut_ptr().cast(), out.len()) };
            if k < 0 {
                let e = std::io::Error::last_os_error();
                if e.kind() == ErrorKind::Interrupted {
                    continue;
                }
                return os_err(&e);
            }
            out.truncate(k as usize);
            return data(out);
        }
    }
    fn fd_pwrite(&mut self, h: u64, b: &[u8]) -> R {
        let (fd, ev) = match pipe_ready(self.handles.get(&h), libc::POLLOUT) {
            Ok(x) => x,
            Err(r) => return r,
        };
        // no reader left: Linux says POLLERR; macOS says POLLHUP, and then never POLLOUT
        if ev & (libc::POLLERR | libc::POLLHUP) != 0 {
            return err(EPIPE);
        }
        if ev & libc::POLLOUT == 0 {
            return err(EAGAIN);
        }
        loop {
            // SAFETY: write from the caller's slice; at most PIPE_BUF once poll said writable, so it
            // does not wait (SIGPIPE is ignored by the Rust runtime: EPIPE instead).
            let k = unsafe { libc::write(fd, b.as_ptr().cast(), b.len()) };
            if k < 0 {
                let e = std::io::Error::last_os_error();
                if e.kind() == ErrorKind::Interrupted {
                    continue;
                }
                return os_err(&e);
            }
            return (k as i64, Vec::new());
        }
    }
}
