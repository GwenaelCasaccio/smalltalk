//! The network of the VM (`NET_*` operations, `vm::net::NetOps`) on bare metal:
//! - local connections (`127.0.0.1`, `localhost`, `unix:`, `rendezvous:`) stay inside the machine,
//!   in the simulated network of the core (`MemNet`), as on the web page;
//! - the others go through the e1000 card and `smoltcp` (IPv4, TCP, DHCP, DNS); a listener listens
//!   on both.
//!
//! Nothing blocks: the stack is polled at each network operation and whenever the processor
//! waits (`idle`, from `cpu::sleep` and the console), and every change of a socket raises the
//! VM's job vector through its notifier, tagged with the socket (`NET_EVENTS`), like the host's
//! network threads.
//!
//! Addresses: DHCP by default; `ip=A.B.C.D/N`, `gw=A.B.C.D`, `dns=A.B.C.D` on the command line
//! (a static address, no DHCP); `nonet` leaves the card alone. `tls` is refused with `EOPNOTSUPP`:
//! the kernel's Smalltalk puts a `TlsStream` over a clear connection (`Socket class>>tlsOver:options:`).
//!
//! The card: the Rust driver (`e1000.rs`) with `rustdrv=e1000`; otherwise the driver in Smalltalk
//! (#624), which hands the frames over through the packet file (`netif.rs`): the stack is made
//! when the driver says the card is up, and kept if the driver restarts.

use alloc::collections::{BTreeMap, VecDeque};
use alloc::format;
use alloc::string::{String, ToString};
use alloc::vec;
use alloc::vec::Vec;

use smoltcp::iface::{Config, Interface, SocketHandle, SocketSet};
use smoltcp::socket::{dhcpv4, dns, tcp};
use smoltcp::time::Instant;
use smoltcp::wire::{DnsQueryType, EthernetAddress, IpAddress, IpCidr, IpEndpoint, Ipv4Address, Ipv4Cidr};
use vm::fs::{self, Notifier};
use vm::net::{self as vnet, MemNet, NetOps};
use vm::sys::Mutex;

use crate::cpu;
use crate::e1000::{self, E1000};
use crate::netif::{self, Netif};

/// The stack's device: the Rust driver, or the packet file of the Smalltalk driver.
enum Card {
    Rust(E1000),
    Netif(Netif),
}

enum CardRx<'a> {
    Rust(e1000::Rx<'a>),
    Netif(netif::Rx),
}

enum CardTx<'a> {
    Rust(e1000::Tx<'a>),
    Netif(netif::Tx<'a>),
}

impl smoltcp::phy::RxToken for CardRx<'_> {
    fn consume<R, F: FnOnce(&[u8]) -> R>(self, f: F) -> R {
        match self {
            CardRx::Rust(t) => t.consume(f),
            CardRx::Netif(t) => t.consume(f),
        }
    }
}

impl smoltcp::phy::TxToken for CardTx<'_> {
    fn consume<R, F: FnOnce(&mut [u8]) -> R>(self, len: usize, f: F) -> R {
        match self {
            CardTx::Rust(t) => t.consume(len, f),
            CardTx::Netif(t) => t.consume(len, f),
        }
    }
}

impl smoltcp::phy::Device for Card {
    type RxToken<'a> = CardRx<'a>;
    type TxToken<'a> = CardTx<'a>;

    fn receive(&mut self, t: Instant) -> Option<(CardRx<'_>, CardTx<'_>)> {
        match self {
            Card::Rust(d) => d.receive(t).map(|(r, x)| (CardRx::Rust(r), CardTx::Rust(x))),
            Card::Netif(d) => d.receive(t).map(|(r, x)| (CardRx::Netif(r), CardTx::Netif(x))),
        }
    }

    fn transmit(&mut self, t: Instant) -> Option<CardTx<'_>> {
        match self {
            Card::Rust(d) => d.transmit(t).map(CardTx::Rust),
            Card::Netif(d) => d.transmit(t).map(CardTx::Netif),
        }
    }

    fn capabilities(&self) -> smoltcp::phy::DeviceCapabilities {
        match self {
            Card::Rust(d) => d.capabilities(),
            Card::Netif(d) => d.capabilities(),
        }
    }
}

impl Card {
    fn mac(&self) -> [u8; 6] {
        match self {
            Card::Rust(d) => d.mac,
            Card::Netif(d) => d.mac,
        }
    }
    fn counts(&self) -> (u64, u64) {
        match self {
            Card::Rust(d) => (d.received, d.sent),
            Card::Netif(d) => (d.received, d.sent),
        }
    }
}

/// The addresses of the command line, kept for a stack made later (the Smalltalk driver's).
#[derive(Clone)]
struct Addresses {
    fixed: Option<Ipv4Cidr>,
    gw: Option<Ipv4Address>,
    dns: Vec<IpAddress>,
    seed: u64,
}

type R = (i64, Vec<u8>);

fn err(code: i64) -> R {
    (-code, Vec::new())
}

/// TLS is not in the network: Smalltalk puts a `TlsStream` over a clear connection (epic #587,
/// step 6), so the session runs in the VM like everywhere else.
fn no_tls() -> R {
    (
        -fs::EOPNOTSUPP,
        b"no TLS in the network: TlsStream over a clear connection".to_vec(),
    )
}

fn fail(msg: &str) -> R {
    (-fs::EINVAL, msg.as_bytes().to_vec())
}

/// Identifiers of the sockets of the card, above those of `MemNet` (which keeps its own, so that
/// its notifications name the right sockets).
const EXTERNAL: u64 = 1 << 32;
const TCP_BUF: usize = 64 * 1024;
const EADDRINUSE: i64 = 98;

/// A connection through the card.
struct Conn {
    handle: Option<SocketHandle>,
    /// A name being resolved, and the port to connect to then.
    resolving: Option<(dns::QueryHandle, u16)>,
    inbound: Vec<u8>,
    outbound: VecDeque<u8>,
    error: Option<String>,
    connected_once: bool,
    /// Bits of `NET_STATE` at the last notification.
    bits: i64,
}

struct Listener {
    port: u16,
    socket: Option<SocketHandle>,
    /// Accepted connections not yet taken by `NET_ACCEPT`.
    pending: VecDeque<u64>,
    bits: i64,
}

struct Stack {
    iface: Interface,
    dev: Card,
    sockets: SocketSet<'static>,
    dhcp: Option<SocketHandle>,
    dns: SocketHandle,
    address: Option<Ipv4Cidr>,
}

pub struct Net {
    local: MemNet,
    stack: Option<Stack>,
    conns: BTreeMap<u64, Conn>,
    /// Card listeners, by the id of their `MemNet` listener.
    listeners: BTreeMap<u64, Listener>,
    /// Sockets closed by the VM, still finishing (FIN) in the stack.
    closing: Vec<SocketHandle>,
    next: u64,
    notifier: Notifier,
    port_seed: u16,
    /// The card left to the Smalltalk driver (#624): the addresses for its stack, made at `up`.
    netif: Option<Addresses>,
    /// An event for the driver already raised and not yet read.
    netif_raised: bool,
}

static NET: Mutex<Option<Net>> = Mutex::new(None);

fn now() -> Instant {
    Instant::from_micros((cpu::monotonic_ns() / 1000) as i64)
}

fn parse_ip(s: &str) -> Option<Ipv4Address> {
    s.parse().ok()
}

fn is_local(addr: &str) -> bool {
    addr.starts_with("unix:")
        || addr.starts_with("rendezvous:")
        || addr
            .rsplit_once(':')
            .is_some_and(|(h, _)| matches!(h.trim_matches(['[', ']']), "127.0.0.1" | "localhost" | "::1"))
}

fn option<'a>(opts: &'a str, key: &str) -> Option<&'a str> {
    opts.split_whitespace().find_map(|w| match w.split_once('=') {
        Some((k, v)) if k == key => Some(v),
        None if w == key => Some(""),
        _ => None,
    })
}

/// Whether the machine has an Intel PRO/1000 card (`e1000.rs`'s models).
pub fn card_present() -> bool {
    crate::pci::devices().any(|d| d.vendor == 0x8086 && matches!(d.device, 0x100E | 0x100F | 0x10D3 | 0x153A))
}

/// Sets up the card and its addresses (DHCP: waits for a lease at most 3 s); `None` without a
/// card or with `nonet`. Gives the address it got. Without `rustdrv=e1000` the card is left to
/// the Smalltalk driver: the stack is made when it writes `up` to `/dev/netif`.
pub fn init(has_word: impl Fn(&str) -> bool, word: impl Fn(&str) -> Option<String>, seed: u64) -> Option<String> {
    let fixed = word("ip").and_then(|ip| {
        let (a, n) = ip.split_once('/').unwrap_or((&ip, "24"));
        Some(Ipv4Cidr::new(parse_ip(a)?, n.parse().ok().filter(|&n: &u8| n <= 32)?))
    });
    let addresses = Addresses {
        fixed,
        gw: word("gw").and_then(|g| parse_ip(&g)),
        dns: word("dns").and_then(|d| parse_ip(&d)).map(IpAddress::Ipv4).into_iter().collect(),
        seed,
    };
    let mut net = Net {
        local: MemNet::default(),
        stack: None,
        conns: BTreeMap::new(),
        listeners: BTreeMap::new(),
        closing: Vec::new(),
        next: EXTERNAL,
        notifier: Notifier::default(),
        port_seed: 49152 + (seed % 8192) as u16,
        netif: None,
        netif_raised: false,
    };
    if has_word("nonet") {
        *NET.lock().unwrap() = Some(net);
        return None;
    }
    if !crate::hw::rust_driver("e1000") {
        let present = card_present();
        if present {
            net.netif = Some(addresses);
        }
        *NET.lock().unwrap() = Some(net);
        return present.then(|| "left to Smalltalk (/dev/netif)".to_string());
    }
    let Some(dev) = E1000::init() else {
        *NET.lock().unwrap() = Some(net);
        return None;
    };
    let mut stack = Stack::new(Card::Rust(dev), &addresses);
    if stack.dhcp.is_some() {
        let end = cpu::monotonic_ns() + 3_000_000_000;
        while stack.address.is_none() && cpu::monotonic_ns() < end {
            stack.poll();
            cpu::wait_interrupt();
        }
    }
    let mac = stack.dev.mac();
    let addr = stack.address.map_or_else(|| "no address yet".to_string(), |a| a.to_string());
    let link = match &stack.dev {
        Card::Rust(d) if d.link_up() => "up",
        _ => "down",
    };
    net.stack = Some(stack);
    *NET.lock().unwrap() = Some(net);
    Some(format!(
        "{:02x}:{:02x}:{:02x}:{:02x}:{:02x}:{:02x}, link {link}, {addr}",
        mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]
    ))
}

impl Stack {
    /// The interface on `dev` with the command line's addresses, or DHCP.
    fn new(mut dev: Card, a: &Addresses) -> Stack {
        let mut cfg = Config::new(EthernetAddress(dev.mac()).into());
        cfg.random_seed = a.seed;
        let iface = Interface::new(cfg, &mut dev, now());
        let mut sockets = SocketSet::new(Vec::new());
        let dns = sockets.add(dns::Socket::new(&a.dns, Vec::new()));
        let mut stack = Stack {
            iface,
            dev,
            sockets,
            dhcp: None,
            dns,
            address: None,
        };
        match a.fixed {
            Some(cidr) => {
                stack.set_address(cidr);
                if let Some(gw) = a.gw {
                    let _ = stack.iface.routes_mut().add_default_ipv4_route(gw);
                }
            }
            None => stack.dhcp = Some(stack.sockets.add(dhcpv4::Socket::new())),
        }
        stack
    }

    fn set_address(&mut self, cidr: Ipv4Cidr) {
        self.iface.update_ip_addrs(|a| {
            a.clear();
            let _ = a.push(IpCidr::Ipv4(cidr));
        });
        self.address = Some(cidr);
    }

    /// Moves frames; follows DHCP.
    fn poll(&mut self) {
        self.iface.poll(now(), &mut self.dev, &mut self.sockets);
        let Some(h) = self.dhcp else { return };
        match self.sockets.get_mut::<dhcpv4::Socket>(h).poll() {
            Some(dhcpv4::Event::Configured(c)) => {
                let (address, router) = (c.address, c.router);
                let servers: Vec<IpAddress> = c.dns_servers.iter().map(|&s| IpAddress::Ipv4(s)).collect();
                self.set_address(address);
                match router {
                    Some(r) => {
                        let _ = self.iface.routes_mut().add_default_ipv4_route(r);
                    }
                    None => {
                        self.iface.routes_mut().remove_default_ipv4_route();
                    }
                }
                self.sockets.get_mut::<dns::Socket>(self.dns).update_servers(&servers);
            }
            Some(dhcpv4::Event::Deconfigured) => {
                self.iface.update_ip_addrs(|a| a.clear());
                self.iface.routes_mut().remove_default_ipv4_route();
                self.address = None;
            }
            None => {}
        }
    }

    fn new_tcp(&mut self) -> SocketHandle {
        let s = tcp::Socket::new(tcp::SocketBuffer::new(vec![0; TCP_BUF]), tcp::SocketBuffer::new(vec![0; TCP_BUF]));
        self.sockets.add(s)
    }
}

impl Conn {
    fn new(handle: Option<SocketHandle>) -> Conn {
        Conn {
            handle,
            resolving: None,
            inbound: Vec::new(),
            outbound: VecDeque::new(),
            error: None,
            connected_once: false,
            bits: 0,
        }
    }
}

impl Net {
    /// Polls the stack, moves the bytes between the sockets and their buffers, accepts, and
    /// notifies every socket whose state changed. True if it notified something.
    fn pump(&mut self) -> bool {
        let Some(st) = self.stack.as_mut() else { return false };
        st.poll();
        // frames for the Smalltalk driver: one event until it reads them
        if let Card::Netif(d) = &st.dev
            && d.has_sent()
            && !self.netif_raised
        {
            self.netif_raised = true;
            self.notifier.notify_tags(&[fs::irq_tag(netif::LINE)]);
        }
        let mut changed = Vec::new();
        // listeners: a socket that left `Listen` has a connection; a new one listens
        for (&id, l) in self.listeners.iter_mut() {
            if let Some(h) = l.socket {
                let state = st.sockets.get::<tcp::Socket>(h).state();
                if state != tcp::State::Listen && state != tcp::State::Closed {
                    let cid = self.next;
                    self.next += 1;
                    let mut c = Conn::new(Some(h));
                    c.connected_once = state == tcp::State::Established;
                    self.conns.insert(cid, c);
                    l.pending.push_back(cid);
                    let n = st.new_tcp();
                    l.socket = st.sockets.get_mut::<tcp::Socket>(n).listen(l.port).is_ok().then_some(n);
                } else if state == tcp::State::Closed {
                    let _ = st.sockets.get_mut::<tcp::Socket>(h).listen(l.port);
                }
            }
            let bits = if l.pending.is_empty() { 0 } else { vnet::PENDING };
            if bits != l.bits {
                l.bits = bits;
                changed.push(id);
            }
        }
        for (&id, c) in self.conns.iter_mut() {
            if let Some((q, port)) = c.resolving {
                match st.sockets.get_mut::<dns::Socket>(st.dns).get_query_result(q) {
                    Ok(addrs) => {
                        c.resolving = None;
                        match addrs.first() {
                            Some(&a) => {
                                let h = st.new_tcp();
                                self.port_seed = if self.port_seed >= 65000 { 49152 } else { self.port_seed + 1 };
                                let cx = st.iface.context();
                                if let Err(e) = st
                                    .sockets
                                    .get_mut::<tcp::Socket>(h)
                                    .connect(cx, IpEndpoint::new(a, port), self.port_seed)
                                {
                                    c.error = Some(format!("cannot connect: {e:?}"));
                                }
                                c.handle = Some(h);
                            }
                            None => c.error = Some("name not found".into()),
                        }
                    }
                    Err(dns::GetQueryResultError::Pending) => {}
                    Err(dns::GetQueryResultError::Failed) => {
                        c.resolving = None;
                        c.error = Some("name not found".into());
                    }
                }
            }
            if let Some(h) = c.handle {
                let s = st.sockets.get_mut::<tcp::Socket>(h);
                if s.state() == tcp::State::Established {
                    c.connected_once = true;
                }
                while !c.outbound.is_empty() && s.can_send() {
                    let (a, _) = c.outbound.as_slices();
                    match s.send_slice(a) {
                        Ok(0) | Err(_) => break,
                        Ok(n) => {
                            c.outbound.drain(..n);
                        }
                    }
                }
                while s.can_recv() && c.inbound.len() < vnet::READ_LIMIT {
                    let at = c.inbound.len();
                    c.inbound.resize(at + 16384, 0);
                    let n = s.recv_slice(&mut c.inbound[at..]).unwrap_or(0);
                    c.inbound.truncate(at + n);
                    if n == 0 {
                        break;
                    }
                }
                if s.state() == tcp::State::Closed && !c.connected_once && c.error.is_none() {
                    c.error = Some("connection refused".into());
                }
            }
            let bits = Self::bits_of(st, c);
            if bits != c.bits {
                c.bits = bits;
                changed.push(id);
            }
        }
        // sockets closed by the VM: dropped once the stack is done with them
        let sockets = &mut st.sockets;
        self.closing.retain(|&h| {
            let done = matches!(sockets.get::<tcp::Socket>(h).state(), tcp::State::Closed | tcp::State::TimeWait);
            if done {
                sockets.remove(h);
            }
            !done
        });
        if changed.is_empty() {
            return false;
        }
        let tags: Vec<u64> = changed.into_iter().map(fs::sock_tag).collect();
        self.notifier.notify_tags(&tags);
        true
    }

    fn bits_of(st: &Stack, c: &Conn) -> i64 {
        let mut bits = 0;
        if !c.inbound.is_empty() {
            bits |= vnet::DATA;
        }
        if c.error.is_some() {
            return bits | vnet::ERROR;
        }
        if c.resolving.is_some() {
            return bits | vnet::CONNECTING;
        }
        let Some(h) = c.handle else { return bits };
        let s = st.sockets.get::<tcp::Socket>(h);
        match s.state() {
            tcp::State::SynSent | tcp::State::SynReceived => bits |= vnet::CONNECTING,
            tcp::State::Established => bits |= vnet::CONNECTED,
            _ if c.connected_once => {
                bits |= vnet::CONNECTED;
                if !s.may_recv() && c.inbound.is_empty() {
                    bits |= vnet::EOF;
                }
            }
            _ => {}
        }
        bits
    }

    fn listen(&mut self, addr: &str, opts: &str) -> R {
        if option(opts, "tls").is_some() {
            return no_tls();
        }
        let r = self.local.listen(addr, opts);
        if r.0 < 0 || is_local(addr) {
            return r;
        }
        let Some(st) = self.stack.as_mut() else { return r };
        let Some(port) = addr.rsplit_once(':').and_then(|(_, p)| p.parse::<u16>().ok()).filter(|&p| p != 0) else {
            return r;
        };
        if self.listeners.values().any(|l| l.port == port) {
            self.local.close(r.0 as u64);
            return (-EADDRINUSE, b"address in use".to_vec());
        }
        let h = st.new_tcp();
        let socket = st.sockets.get_mut::<tcp::Socket>(h).listen(port).is_ok().then_some(h);
        self.listeners.insert(
            r.0 as u64,
            Listener {
                port,
                socket,
                pending: VecDeque::new(),
                bits: 0,
            },
        );
        r
    }

    fn connect(&mut self, addr: &str, opts: &str) -> R {
        if option(opts, "tls").is_some() {
            return no_tls();
        }
        if is_local(addr) {
            return self.local.connect(addr, opts);
        }
        let Some((host, port)) = addr
            .rsplit_once(':')
            .and_then(|(h, p)| Some((h.trim_matches(['[', ']']), p.parse::<u16>().ok()?)))
        else {
            return fail("address must be host:port or unix:PATH");
        };
        let Some(st) = self.stack.as_mut() else {
            return fail("no network card");
        };
        let id = self.next;
        self.next += 1;
        let mut c = Conn::new(None);
        match parse_ip(host) {
            Some(ip) => {
                let h = st.new_tcp();
                self.port_seed = if self.port_seed >= 65000 { 49152 } else { self.port_seed + 1 };
                let cx = st.iface.context();
                if let Err(e) = st
                    .sockets
                    .get_mut::<tcp::Socket>(h)
                    .connect(cx, IpEndpoint::new(IpAddress::Ipv4(ip), port), self.port_seed)
                {
                    c.error = Some(format!("cannot connect: {e:?}"));
                }
                c.handle = Some(h);
            }
            None => {
                let cx = st.iface.context();
                match st.sockets.get_mut::<dns::Socket>(st.dns).start_query(cx, host, DnsQueryType::A) {
                    Ok(q) => c.resolving = Some((q, port)),
                    Err(e) => c.error = Some(format!("cannot resolve {host}: {e:?}")),
                }
            }
        }
        self.conns.insert(id, c);
        self.pump();
        (id as i64, Vec::new())
    }

    fn accept(&mut self, id: u64) -> R {
        let r = self.local.accept(id);
        if r.0 >= 0 {
            return r;
        }
        match self.listeners.get_mut(&id).and_then(|l| l.pending.pop_front()) {
            Some(c) => (c as i64, Vec::new()),
            None => r,
        }
    }

    fn state(&self, id: u64) -> R {
        if let Some(c) = self.conns.get(&id) {
            return (c.bits, Vec::new());
        }
        let r = self.local.state(id);
        match self.listeners.get(&id) {
            Some(l) if r.0 >= 0 && !l.pending.is_empty() => (r.0 | vnet::PENDING, Vec::new()),
            _ => r,
        }
    }

    fn write(&mut self, id: u64, b: &[u8]) -> R {
        let Some(c) = self.conns.get_mut(&id) else {
            return self.local.write(id, b);
        };
        if c.error.is_some() || (c.connected_once && c.bits & vnet::CONNECTED == 0) {
            return err(fs::EPIPE);
        }
        c.outbound.extend(b);
        self.pump();
        (b.len() as i64, Vec::new())
    }

    fn read(&mut self, id: u64, max: usize) -> R {
        let Some(c) = self.conns.get_mut(&id) else {
            return self.local.read(id, max);
        };
        let k = max.min(c.inbound.len());
        let out: Vec<u8> = c.inbound.drain(..k).collect();
        // the state changes (data read): recomputed and notified by the pump
        self.pump();
        (out.len() as i64, out)
    }

    fn close(&mut self, id: u64) -> R {
        if let Some(l) = self.listeners.remove(&id) {
            if let Some(st) = self.stack.as_mut()
                && let Some(h) = l.socket
            {
                st.sockets.get_mut::<tcp::Socket>(h).abort();
                self.closing.push(h);
            }
            for c in l.pending {
                self.close(c);
            }
            return self.local.close(id);
        }
        let Some(c) = self.conns.remove(&id) else {
            return self.local.close(id);
        };
        if let (Some(st), Some(h)) = (self.stack.as_mut(), c.handle) {
            st.sockets.get_mut::<tcp::Socket>(h).close();
            self.closing.push(h);
        }
        self.pump();
        (0, Vec::new())
    }

    fn info(&self, id: u64, key: &str) -> R {
        let Some(c) = self.conns.get(&id) else {
            if let (Some(l), "local") = (self.listeners.get(&id), key) {
                let a = self
                    .stack
                    .as_ref()
                    .and_then(|s| s.address)
                    .map_or_else(|| "0.0.0.0".to_string(), |a| a.address().to_string());
                let s = format!("{a}:{}", l.port);
                return (s.len() as i64, s.into_bytes());
            }
            return self.local.info(id, key);
        };
        let s = c.handle.zip(self.stack.as_ref()).map(|(h, st)| st.sockets.get::<tcp::Socket>(h));
        let v = match key {
            "peer" => s.and_then(|s| s.remote_endpoint()).map(|e| e.to_string()),
            "local" => s.and_then(|s| s.local_endpoint()).map(|e| e.to_string()),
            "error" => c.error.clone(),
            "fingerprint" => None,
            _ => return err(fs::EINVAL),
        };
        v.map_or_else(|| err(fs::ENOENT), |s| (s.len() as i64, s.into_bytes()))
    }
}

/// A network operation of the VM (`NET_*`), or `None` for any other.
pub fn call(op: u64, a: &[u8], b: &[u8]) -> Option<R> {
    if !matches!(op, fs::NET_LISTEN..=fs::NET_INFO) {
        return None;
    }
    let mut g = NET.lock().unwrap();
    let net = g.as_mut()?;
    net.pump();
    let pa = core::str::from_utf8(a).unwrap_or("");
    fs::net_call(net, op, pa, b)
}

impl NetOps for Net {
    fn listen(&mut self, addr: &str, opts: &str) -> R {
        Net::listen(self, addr, opts)
    }
    fn accept(&mut self, id: u64) -> R {
        Net::accept(self, id)
    }
    fn connect(&mut self, addr: &str, opts: &str) -> R {
        Net::connect(self, addr, opts)
    }
    fn write(&mut self, id: u64, b: &[u8]) -> R {
        Net::write(self, id, b)
    }
    fn read(&mut self, id: u64, max: usize) -> R {
        Net::read(self, id, max)
    }
    fn state(&self, id: u64) -> R {
        Net::state(self, id)
    }
    fn close(&mut self, id: u64) -> R {
        Net::close(self, id)
    }
    fn info(&self, id: u64, key: &str) -> R {
        Net::info(self, id, key)
    }
}

/// The packet file's names, when the card is left to Smalltalk.
pub fn names() -> impl Iterator<Item = &'static str> {
    let on = NET.lock().unwrap().as_ref().is_some_and(|n| n.netif.is_some());
    ["netif", "netaddr"].into_iter().filter(move |_| on)
}

/// `/dev/netif` and `/dev/netaddr` (`netif.rs`).
pub fn device(op: u64, name: &str, b: &[u8]) -> Option<R> {
    if name != "netif" && name != "netaddr" {
        return None;
    }
    let mut g = NET.lock().unwrap();
    let net = g.as_mut()?;
    let addresses = net.netif.clone()?;
    Some(match (op, name) {
        // the size of the packet file: frames waiting to be sent
        (fs::STAT_SIZE, "netif") => match net.stack.as_ref().map(|s| &s.dev) {
            Some(Card::Netif(d)) => (d.waiting() as i64, Vec::new()),
            _ => (0, Vec::new()),
        },
        (fs::STAT_KIND | fs::LSTAT_KIND | fs::STAT_SIZE, _) => (0, Vec::new()),
        (fs::READ_FILE, "netaddr") => {
            let t = net
                .stack
                .as_ref()
                .and_then(|s| s.address)
                .map_or_else(String::new, |a| a.to_string());
            (t.len() as i64, t.into_bytes())
        }
        (fs::READ_FILE, "netif") => {
            net.netif_raised = false;
            let out = match net.stack.as_mut().map(|s| &mut s.dev) {
                Some(Card::Netif(d)) => d.take_sent(),
                _ => Vec::new(),
            };
            (out.len() as i64, out)
        }
        (fs::WRITE_FILE, "netif") if b.starts_with(b"up ") => {
            let Some(mac) = core::str::from_utf8(&b[3..]).ok().and_then(netif::parse_mac) else {
                return Some(err(fs::EINVAL));
            };
            match &net.stack {
                Some(st) if st.dev.mac() == mac => {}
                _ => net.stack = Some(Stack::new(Card::Netif(Netif::new(mac)), &addresses)),
            }
            net.pump();
            (0, Vec::new())
        }
        (fs::WRITE_FILE, "netif") if b.starts_with(b"rx ") || b.starts_with(b"tx ") || b.starts_with(b"rxb ") || b.starts_with(b"txb ") => {
            let Some(Card::Netif(d)) = net.stack.as_mut().map(|s| &mut s.dev) else {
                return Some(err(fs::EINVAL));
            };
            match netif::parse_splice(b) {
                Some(netif::Splice::Rx(k, items)) => {
                    let mut frames = Vec::with_capacity(items.len());
                    for (o, l) in items {
                        // SAFETY: `with_dma` checked the range inside the buffer
                        let Some(f) = crate::hw::with_dma(k, o, l, |p| unsafe { netif::read_volatile_bytes(p, l) }) else {
                            return Some(err(fs::EINVAL));
                        };
                        frames.push(f);
                    }
                    let refs: Vec<&[u8]> = frames.iter().map(|f| f.as_slice()).collect();
                    d.push_received(&refs);
                    net.pump();
                    (0, Vec::new())
                }
                Some(netif::Splice::Tx(k, off, stride, n)) => {
                    if crate::hw::with_dma(k, off, stride.saturating_mul(n), |_| ()).is_none() {
                        return Some(err(fs::EINVAL));
                    }
                    let mut lens = Vec::new();
                    for i in 0..n {
                        let Some(f) = d.pop_sent() else { break };
                        // SAFETY: inside the range checked above (a frame is at most `stride`)
                        crate::hw::with_dma(k, off + i * stride, f.len(), |p| unsafe { netif::write_volatile_bytes(p, &f) });
                        lens.extend_from_slice(&(f.len() as u16).to_le_bytes());
                    }
                    net.netif_raised = false;
                    net.pump();
                    ((lens.len() / 2) as i64, lens)
                }
                None => err(fs::EINVAL),
            }
        }
        (fs::WRITE_FILE, "netif") => {
            let Some(frames) = netif::parse_frames(b) else {
                return Some(err(fs::EINVAL));
            };
            match net.stack.as_mut().map(|s| &mut s.dev) {
                Some(Card::Netif(d)) => d.push_received(&frames),
                _ => return Some(err(fs::EINVAL)),
            }
            net.pump();
            (0, Vec::new())
        }
        _ => err(fs::EPERM),
    })
}

pub fn set_notifier(n: Notifier) {
    if let Some(net) = NET.lock().unwrap().as_mut() {
        net.local.set_notifier(n.clone());
        net.notifier = n;
    }
}

/// Sockets or listeners open on the card: an event may still come.
pub fn busy() -> bool {
    NET.lock()
        .unwrap()
        .as_ref()
        .is_some_and(|n| !n.conns.is_empty() || !n.listeners.is_empty())
}

/// The card interrupted (its handler, on the device processor with the I/O APIC): `serve` polls.
static KICKED: core::sync::atomic::AtomicBool = core::sync::atomic::AtomicBool::new(false);

pub fn kick() {
    KICKED.store(true, core::sync::atomic::Ordering::Release);
}

/// The network stack served on processor `k` (the device processor, which takes the card's
/// interrupts with the I/O APIC): a kernel thread polls it after each interrupt of the card, and
/// every 10 ms for its timers; the first processor still polls it while the VM waits.
pub fn serve(k: usize) -> bool {
    crate::smp::spawn_on(
        k,
        alloc::boxed::Box::new(|| {
            let mut next = 0;
            loop {
                let now = crate::cpu::monotonic_ns();
                if KICKED.swap(false, core::sync::atomic::Ordering::AcqRel) || now >= next {
                    POLLS_AWAY.fetch_add(1, core::sync::atomic::Ordering::Relaxed);
                    idle();
                    next = now + 10_000_000;
                }
                crate::smp::sleep(core::time::Duration::from_millis(1));
            }
        }),
    )
}

/// Polls of the stack by `serve`'s thread (statistics).
static POLLS_AWAY: core::sync::atomic::AtomicU64 = core::sync::atomic::AtomicU64::new(0);

/// The processor waits: the stack is polled; true if a socket changed (the VM has an event).
pub fn idle() -> bool {
    NET.lock().unwrap().as_mut().is_some_and(Net::pump)
}

/// Frames moved and interrupts, for the console at power-off.
pub fn stats() -> Option<String> {
    let g = NET.lock().unwrap();
    let st = g.as_ref()?.stack.as_ref()?;
    let (received, sent) = st.dev.counts();
    if let Card::Netif(d) = &st.dev {
        return Some(format!(
            "{received} frames received, {sent} sent through /dev/netif, {} dropped",
            d.dropped
        ));
    }
    Some(format!(
        "{} frames received, {} sent, {} interrupts, {} polls on the device processor",
        received,
        sent,
        crate::e1000::INTERRUPTS.load(core::sync::atomic::Ordering::Relaxed),
        POLLS_AWAY.load(core::sync::atomic::Ordering::Relaxed)
    ))
}
