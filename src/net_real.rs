//! Vrai réseau (feature `native`) : sockets TCP ou Unix (`unix:CHEMIN`), en clair ou TLS (rustls),
//! un fil par connexion ; voir `net.rs`.

use super::*;
use std::io::{ErrorKind, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream, ToSocketAddrs};
use std::os::fd::AsRawFd;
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

/// Vérification du certificat du serveur par épingle : la signature de la poignée de main est
/// vérifiée (le serveur possède la clé), l'identité est l'empreinte SHA-256 du certificat.
#[derive(Debug)]
struct PinVerifier {
    pin: Option<String>,
    seen: Arc<Mutex<Option<String>>>,
    provider: Arc<rustls::crypto::CryptoProvider>,
}

impl rustls::client::danger::ServerCertVerifier for PinVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &rustls::pki_types::CertificateDer<'_>,
        _intermediates: &[rustls::pki_types::CertificateDer<'_>],
        _server_name: &rustls::pki_types::ServerName<'_>,
        _ocsp: &[u8],
        _now: rustls::pki_types::UnixTime,
    ) -> Result<rustls::client::danger::ServerCertVerified, rustls::Error> {
        let fp = sha256_hex(end_entity.as_ref());
        *self.seen.lock().unwrap() = Some(fp.clone());
        match &self.pin {
            Some(p) if !p.eq_ignore_ascii_case(&fp) => Err(rustls::Error::General(format!("certificate fingerprint mismatch (got {fp})"))),
            _ => Ok(rustls::client::danger::ServerCertVerified::assertion()),
        }
    }
    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &rustls::pki_types::CertificateDer<'_>,
        dss: &rustls::DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &rustls::pki_types::CertificateDer<'_>,
        dss: &rustls::DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(message, cert, dss, &self.provider.signature_verification_algorithms)
    }
    fn supported_verify_schemes(&self) -> Vec<rustls::SignatureScheme> {
        self.provider.signature_verification_algorithms.supported_schemes()
    }
}

fn provider() -> Arc<rustls::crypto::CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

/// Boucle d'une connexion établie : envoie la file, lit dans `inbound`, gère TLS ; jusqu'à la
/// fermeture par nous (`closed`) ou une erreur. La fin du pair n'arrête pas l'envoi.
/// Flot d'une connexion : TCP ou socket Unix.
trait Conn: Read + Write + AsRawFd + Send + 'static {
    fn set_nonblocking(&self, nb: bool) -> std::io::Result<()>;
    fn set_write_timeout(&self, d: Option<Duration>) -> std::io::Result<()>;
    fn shutdown(&self, how: Shutdown) -> std::io::Result<()>;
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

fn run<S: Conn>(sock: Arc<Sock>, mut tcp: S, mut tls: Option<rustls::Connection>, seen: Option<Arc<Mutex<Option<String>>>>, n: Notifier) {
    let fd = tcp.as_raw_fd();
    let _ = tcp.set_nonblocking(true);
    if tls.is_none() {
        let mut st = sock.st.lock().unwrap();
        st.connecting = false;
        st.connected = true;
        drop(st);
        n.notify(JOBS_VECTOR);
    }
    let mut raw_out: Vec<u8> = Vec::new();
    let mut buf = vec![0u8; 16384];
    loop {
        let (closed, want_read) = {
            let mut st = sock.st.lock().unwrap();
            if !st.outbound.is_empty() {
                let out = std::mem::take(&mut st.outbound);
                match &mut tls {
                    Some(c) => {
                        let _ = c.writer().write_all(&out);
                    }
                    None => raw_out.extend(out),
                }
            }
            (st.closed, st.inbound.len() < READ_LIMIT && !st.peer_eof)
        };
        if closed {
            match &mut tls {
                Some(c) => {
                    c.send_close_notify();
                    let _ = tcp.set_nonblocking(false);
                    let _ = tcp.set_write_timeout(Some(Duration::from_secs(2)));
                    while c.wants_write() && c.write_tls(&mut tcp).is_ok() {}
                }
                None => {
                    let _ = tcp.set_nonblocking(false);
                    let _ = tcp.set_write_timeout(Some(Duration::from_secs(2)));
                    let _ = tcp.write_all(&raw_out);
                }
            }
            let _ = tcp.shutdown(Shutdown::Both);
            break;
        }
        let want_write = match &tls {
            Some(c) => c.wants_write(),
            None => !raw_out.is_empty(),
        };
        let events = (if want_read { libc::POLLIN } else { 0 }) | (if want_write { libc::POLLOUT } else { 0 });
        let (re, _) = wait(fd, events, &sock.wake);
        let mut changed = false;
        let mut error: Option<String> = None;
        let mut eof = false;
        if want_read && re & (libc::POLLIN | libc::POLLHUP | libc::POLLERR) != 0 {
            let mut got: Vec<u8> = Vec::new();
            match &mut tls {
                Some(c) => match c.read_tls(&mut tcp) {
                    Ok(0) => eof = true,
                    Ok(_) => match c.process_new_packets() {
                        Ok(_) => loop {
                            match c.reader().read(&mut buf) {
                                Ok(0) => {
                                    eof = true;
                                    break;
                                }
                                Ok(k) => got.extend_from_slice(&buf[..k]),
                                Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                                Err(_) => {
                                    eof = true;
                                    break;
                                }
                            }
                        },
                        Err(e) => {
                            // l'alerte (ex. épingle refusée) part vers le pair avant de fermer
                            let _ = c.write_tls(&mut tcp);
                            error = Some(e.to_string());
                        }
                    },
                    Err(e) if e.kind() == ErrorKind::WouldBlock => {}
                    Err(e) => error = Some(e.to_string()),
                },
                None => match tcp.read(&mut buf) {
                    Ok(0) => eof = true,
                    Ok(k) => got.extend_from_slice(&buf[..k]),
                    Err(e) if e.kind() == ErrorKind::WouldBlock => {}
                    Err(e) => error = Some(e.to_string()),
                },
            }
            let mut st = sock.st.lock().unwrap();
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
                && !c.is_handshaking()
            {
                st.connecting = false;
                st.connected = true;
                st.fingerprint = seen.as_ref().and_then(|s| s.lock().unwrap().clone());
                changed = true;
            }
        }
        if error.is_none() && re & libc::POLLOUT != 0 {
            match &mut tls {
                Some(c) => {
                    while c.wants_write() {
                        match c.write_tls(&mut tcp) {
                            Ok(_) => {}
                            Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                            Err(e) => {
                                error = Some(e.to_string());
                                break;
                            }
                        }
                    }
                    // la poignée de main peut finir sur un envoi
                    let mut st = sock.st.lock().unwrap();
                    if !st.connected && !c.is_handshaking() {
                        st.connecting = false;
                        st.connected = true;
                        st.fingerprint = seen.as_ref().and_then(|s| s.lock().unwrap().clone());
                        changed = true;
                    }
                }
                None => match tcp.write(&raw_out) {
                    Ok(k) => {
                        raw_out.drain(..k);
                    }
                    Err(e) if e.kind() == ErrorKind::WouldBlock => {}
                    Err(e) => error = Some(e.to_string()),
                },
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

/// Les sockets et serveurs de `RealFs`.
#[derive(Default)]
pub struct Net {
    socks: Arc<Mutex<BTreeMap<u64, Arc<Sock>>>>,
    listeners: BTreeMap<u64, Arc<Listener>>,
    next: Arc<AtomicU64>,
    notifier: Notifier,
}

fn load_server_config(cert: &str, key: &str) -> Result<(Arc<rustls::ServerConfig>, String), String> {
    use rustls::pki_types::pem::PemObject;
    use rustls::pki_types::{CertificateDer, PrivateKeyDer};
    let certs: Vec<CertificateDer<'static>> = CertificateDer::pem_file_iter(cert)
        .map_err(|e| format!("{cert}: {e}"))?
        .collect::<Result<_, _>>()
        .map_err(|e| format!("{cert}: {e}"))?;
    let first = certs.first().ok_or_else(|| format!("{cert}: no certificate"))?;
    let fp = sha256_hex(first.as_ref());
    let key = PrivateKeyDer::from_pem_file(key).map_err(|e| format!("{key}: {e}"))?;
    let config = rustls::ServerConfig::builder_with_provider(provider())
        .with_safe_default_protocol_versions()
        .map_err(|e| e.to_string())?
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .map_err(|e| e.to_string())?;
    Ok((Arc::new(config), fp))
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
    fn serve<L: Accept>(&mut self, listener: L, tls: Option<(Arc<rustls::ServerConfig>, String)>, unix: Option<String>) -> R {
        let Some(wake) = Wake::new() else { return err(5) };
        let l = Arc::new(Listener {
            st: Mutex::new(ListenState::default()),
            wake,
        });
        {
            let mut st = l.st.lock().unwrap();
            st.local = listener.local();
            st.fingerprint = tls.as_ref().map(|(_, fp)| fp.clone());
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
                                st.fingerprint = tls.as_ref().map(|(_, fp)| fp.clone());
                            }
                            socks.lock().unwrap().insert(sid, sock.clone());
                            let n2 = n.tagged(crate::fs::sock_tag(sid));
                            let conn = match &tls {
                                Some((cfg, _)) => match rustls::ServerConnection::new(cfg.clone()) {
                                    Ok(c) => Some(rustls::Connection::Server(c)),
                                    Err(e) => {
                                        sock.set_error(e.to_string(), &n2);
                                        continue;
                                    }
                                },
                                None => None,
                            };
                            std::thread::spawn(move || run(sock, tcp, conn, None, n2));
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
                return run(sock, tcp, None, None, n);
            }
            let seen = Arc::new(Mutex::new(None));
            let p = provider();
            let verifier = PinVerifier {
                pin,
                seen: seen.clone(),
                provider: p.clone(),
            };
            let config = match rustls::ClientConfig::builder_with_provider(p).with_safe_default_protocol_versions() {
                Ok(b) => b
                    .dangerous()
                    .with_custom_certificate_verifier(Arc::new(verifier))
                    .with_no_client_auth(),
                Err(e) => return sock.set_error(e.to_string(), &n),
            };
            let name = match rustls::pki_types::ServerName::try_from(host.clone()) {
                Ok(n) => n,
                Err(e) => return sock.set_error(e.to_string(), &n),
            };
            match rustls::ClientConnection::new(Arc::new(config), name) {
                Ok(c) => run(sock, tcp, Some(rustls::Connection::Client(c)), Some(seen), n),
                Err(e) => sock.set_error(e.to_string(), &n),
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
                }
                run(sock, s, None, None, n)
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
