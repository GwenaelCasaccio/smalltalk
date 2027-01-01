//! Hardware for drivers written in Smalltalk (epic #81, step 6), as device files (no new
//! primitive; Smalltalk hands them out as narrow capabilities, `os/st/hardware.st`):
//! - `/dev/port`: I/O ports. `READ_AT` (`port width`) reads one port of 1, 2 or 4 bytes (`in`),
//!   little-endian; `WRITE_AT` (`port bytes`) writes one of 1, 2 or 4 bytes (`out`). The ports of
//!   the kernel's own devices (interrupt controllers, timer, first serial port, QEMU's exit port;
//!   PS/2 with `rustdrv=ps2`, the CMOS clock with `rustdrv=rtc`) are refused (`EPERM`).
//! - `/dev/irqN` (N in 0-15): an interrupt line. The first read claims it for Smalltalk and lets
//!   it through the interrupt controller; each read gives the number of interrupts since the last
//!   one, in decimal. Writing `release` gives it back (masked). The kernel's lines are refused.
//!   Each interrupt is counted by the handler, then delivered to the VM outside the handler, as an
//!   event of the job vector tagged `iN` (`fs::irq_tag`): a process that waits on it
//!   (`Job addWaiter:key:`) is woken, never during a primitive.
//! - `/dev/mem`: the memory-mapped registers of PCI devices (#88). `READ_AT` (`address width`)
//!   reads one register of 1, 2, 4 or 8 bytes, aligned on its width; `WRITE_AT` (`address
//!   bytes`) writes one. Only inside the memory BARs of the functions of bus 0 that the kernel
//!   does not drive (not its disk controller, network card or display adapter), as sized at
//!   boot (`init`), below 4 GiB (identity-mapped): anything else is refused (`EPERM`). Reading
//!   gives the window list (`base size` per line).
//! - `/dev/dma`: buffers for a device's DMA (#88). Writing a size (decimal, 1 byte to 1 MiB)
//!   makes a zeroed, page-aligned, physically contiguous buffer `/dev/dmaK`, whose number K is the
//!   status (at most `DMA_MAX` buffers and `DMA_TOTAL` bytes in all: `ENOSPC` beyond). Reading
//!   `/dev/dmaK` gives `address size`; `READ_AT` (`position length`) and `WRITE_AT` (`position
//!   bytes`) read and write inside it only; writing `release` frees it. A device given its address
//!   writes there by DMA: there is no IOMMU, so a driver that can program a device's DMA can
//!   reach all memory, and the capability that reaches `/dev/mem` and `/dev/dma` is as strong as
//!   the kernel (`os/st/hardware.st` hands out narrower objects).
//! - `/dev/drivers`: the devices a Rust driver can leave to a Smalltalk one (#617), a line
//!   `NAME rust` or `NAME smalltalk` each. The kernel word `rustdrv=NAME[,NAME…]` (or
//!   `rustdrv=all`) keeps the Rust driver; otherwise the kernel leaves the device untouched and
//!   its ports and lines are served here like any other.
//!
//! Interrupts of lines claimed by Smalltalk reach the VM two ways: from the handler itself, by
//! atomic marks only (`Notifier::raise_irq_lines`: the VM sees them within a few thousand
//! instructions even while it computes), and from `poll` outside the handler, which also wakes a
//! VM that waits. The delay from a line's first interrupt to the driver's read of its count is
//! measured (`latency_report`, printed at power-off).

use alloc::vec::Vec;
use core::alloc::Layout;
use core::sync::atomic::{AtomicPtr, AtomicU16, AtomicU32, AtomicU64, Ordering};

use vm::fs::{self, Notifier};
use vm::sys::Mutex;

use crate::cpu::{inb, outb};

/// Lines claimed by Smalltalk.
static CLAIMED: AtomicU16 = AtomicU16::new(0);
/// Claimed lines the handler masks at each interrupt until Smalltalk acknowledges (#620):
/// level-triggered ones (the I/O APIC's override or the ELCR), and those a driver asked for
/// (`level`).
static LEVEL: AtomicU16 = AtomicU16::new(0);
/// Lines masked by the handler and not yet acknowledged (`ack`).
static HELD: AtomicU16 = AtomicU16::new(0);
/// A kernel device's line (the disk's, the network card's) that a Smalltalk driver may share
/// (`share` written first): the kernel's handlers run first, then the line stays masked until
/// Smalltalk acknowledges, so the kernel device waits for the Smalltalk driver meanwhile.
static SHARE: AtomicU16 = AtomicU16::new(0);
/// Lines that interrupted since the last `poll`.
static PENDING: AtomicU16 = AtomicU16::new(0);
/// Interrupts per line since the last read of `/dev/irqN`.
static COUNTS: [AtomicU32; 16] = [const { AtomicU32::new(0) }; 16];
static NOTIFIER: Mutex<Option<Notifier>> = Mutex::new(None);

/// A Rust driver that can leave its device to a driver in Smalltalk (#617): its ports (first,
/// last) and interrupt lines, refused to Smalltalk while the Rust driver keeps them.
struct Handover {
    name: &'static str,
    ports: &'static [(u16, u16)],
    lines: &'static [u8],
}

const HANDOVERS: &[Handover] = &[
    Handover {
        name: "ps2",
        ports: &[(0x60, 0x60), (0x64, 0x64)],
        lines: &[1, 12],
    },
    // the kernel reads the clock once at boot (`rtc.rs`), before the VM runs (#619)
    Handover {
        name: "rtc",
        ports: &[(0x70, 0x71)],
        lines: &[8],
    },
    // the network card (#624): no port or fixed line (its line is the PCI function's); left to
    // Smalltalk, the card's memory and line are served like any free function's, and the
    // kernel's stack takes its frames through /dev/netif
    Handover {
        name: "e1000",
        ports: &[],
        lines: &[],
    },
    // the Bochs adapter's mode registers (#623): `fb.rs` sets the first mode up at boot (the
    // console and fatal errors need a screen before the VM), then Smalltalk may change it
    Handover {
        name: "fb",
        ports: &[(0x1CE, 0x1CF)],
        lines: &[],
    },
];

/// The handovers whose Rust driver is kept (bit i: `HANDOVERS[i]`).
static RUST_KEPT: AtomicU32 = AtomicU32::new(0);

/// The kernel words (`rustdrv=ps2,…`, `rustdrv=all`): called once at boot, before the drivers'
/// set-up. Unknown names are reported.
pub fn set_rust_drivers(cmdline: &str) {
    let mut kept = 0;
    for list in cmdline.split_whitespace().filter_map(|w| w.strip_prefix("rustdrv=")) {
        for name in list.split(',').filter(|n| !n.is_empty()) {
            match HANDOVERS.iter().position(|h| h.name == name) {
                Some(i) => kept |= 1 << i,
                None if name == "all" => kept |= (1 << HANDOVERS.len()) - 1,
                None => crate::println!("st-os: rustdrv: no Rust driver named {name}"),
            }
        }
    }
    RUST_KEPT.store(kept, Ordering::Relaxed);
    LAZY.store(cmdline.split_whitespace().any(|w| w == "irq-lazy"), Ordering::Relaxed);
}

/// `irq-lazy` (measurements): interrupts reach the VM only at its device calls and waits, as
/// before #617, not from the handler.
static LAZY: core::sync::atomic::AtomicBool = core::sync::atomic::AtomicBool::new(false);

/// Whether the Rust driver `name` drives its device (`rustdrv=`), else it is left to Smalltalk.
pub fn rust_driver(name: &str) -> bool {
    HANDOVERS
        .iter()
        .position(|h| h.name == name)
        .is_some_and(|i| RUST_KEPT.load(Ordering::Relaxed) & (1 << i) != 0)
}

fn kept_handovers() -> impl Iterator<Item = &'static Handover> {
    let kept = RUST_KEPT.load(Ordering::Relaxed);
    HANDOVERS
        .iter()
        .enumerate()
        .filter(move |(i, _)| kept & (1 << i) != 0)
        .map(|(_, h)| h)
}

/// Ports the kernel keeps: (first, last).
const KERNEL_PORTS: &[(u16, u16)] = &[
    (0x20, 0x21),   // master interrupt controller
    (0x40, 0x43),   // timer
    (0x61, 0x63),   // system control port B (speaker, timer 2), next to the PS/2 controller
    (0xA0, 0xA1),   // slave interrupt controller
    (0xF4, 0xF4),   // QEMU's exit port
    (0xCF8, 0xCFF), // PCI configuration: through /dev/pci, checked per function (#622)
    (0x3F8, 0x3FF), // first serial port: the console
];

fn kernel_port(port: u16, width: u16) -> bool {
    let last = port.saturating_add(width - 1);
    let hit = |&(a, b): &(u16, u16)| port <= b && last >= a;
    KERNEL_PORTS.iter().any(hit) || kept_handovers().any(|h| h.ports.iter().any(hit))
}

/// Lines of the kernel: timer, cascade, console, those of the Rust drivers kept (keyboard and
/// mouse with `rustdrv=ps2`), and those of its disk and network card.
fn kernel_line(n: u8) -> bool {
    matches!(n, 0 | 2 | 4) || kept_handovers().any(|h| h.lines.contains(&n)) || kernel_device_line(n)
}

/// The line of the kernel's disk or network card.
pub fn kernel_device_line(n: u8) -> bool {
    Some(n) == crate::ahci::irq() || Some(n) == crate::e1000::irq()
}

/// A line Smalltalk may not claim: the kernel's, unless it is a kernel device's that a driver
/// asked to share.
fn refused_line(n: u8) -> bool {
    kernel_line(n) && !(kernel_device_line(n) && SHARE.load(Ordering::Relaxed) & (1 << n) != 0 && !matches!(n, 0 | 2 | 4))
}

/// Delay from an event (the first interrupt of a line since its driver last read it, a byte
/// queued by a Rust driver) to Smalltalk taking it: count, total and longest, in nanoseconds.
pub struct Latency {
    first: AtomicU64,
    count: AtomicU64,
    total: AtomicU64,
    max: AtomicU64,
}

impl Latency {
    pub const fn new() -> Latency {
        Latency {
            first: AtomicU64::new(0),
            count: AtomicU64::new(0),
            total: AtomicU64::new(0),
            max: AtomicU64::new(0),
        }
    }
    /// An event (in a handler: atomics only); only the first one until `take` counts.
    pub fn mark(&self) {
        let _ = self
            .first
            .compare_exchange(0, crate::cpu::monotonic_ns().max(1), Ordering::Relaxed, Ordering::Relaxed);
    }
    /// Smalltalk took the events: the delay since the first one.
    pub fn take(&self) {
        let f = self.first.swap(0, Ordering::Relaxed);
        if f != 0 {
            let d = crate::cpu::monotonic_ns().saturating_sub(f);
            self.count.fetch_add(1, Ordering::Relaxed);
            self.total.fetch_add(d, Ordering::Relaxed);
            self.max.fetch_max(d, Ordering::Relaxed);
        }
    }
    /// `N, mean X us, max Y us`, if there was one.
    pub fn report(&self) -> Option<alloc::string::String> {
        let n = self.count.load(Ordering::Relaxed);
        (n > 0).then(|| {
            alloc::format!(
                "{n}, mean {} us, max {} us",
                self.total.load(Ordering::Relaxed) / n / 1000,
                self.max.load(Ordering::Relaxed) / 1000
            )
        })
    }
}

/// Interrupt to Smalltalk per line (the driver's read of `/dev/irqN` after it).
static IRQ_LATENCY: [Latency; 16] = [const { Latency::new() }; 16];

/// The lines whose interrupts reached Smalltalk drivers: `irqN: count, mean, max; …`.
pub fn latency_report() -> Option<alloc::string::String> {
    let mut s = alloc::string::String::new();
    for (n, l) in IRQ_LATENCY.iter().enumerate() {
        if let Some(r) = l.report() {
            s.push_str(&alloc::format!(" irq{n}: {r};"));
        }
    }
    (!s.is_empty()).then_some(s)
}

/// Memory windows a driver in Smalltalk may reach: (base, size), sized at boot.
static WINDOWS: Mutex<Vec<(u64, u64)>> = Mutex::new(Vec::new());

/// Functions the kernel drives itself (the predicates of `ahci.rs`, `e1000.rs`, `fb.rs`; of the AHCI
/// controllers, only the one of its disk).
fn kernel_device(d: &crate::pci::Device) -> bool {
    (d.class == 1 && d.subclass == 6 && d.prog_if == 1 && crate::ahci::is_controller(d))
        || (d.vendor == 0x8086 && matches!(d.device, 0x100E | 0x100F | 0x10D3 | 0x153A) && rust_driver("e1000"))
        || (d.class == 3 && matches!((d.vendor, d.device), (0x1234, 0x1111) | (0x80EE, 0xBEEF)))
}

/// Sizes the memory BARs of the other functions, on bus 0 and behind bridges (before the VM runs: writing ones to a
/// BAR moves it for a moment, its decoding off meanwhile), keeping those below 4 GiB.
pub fn init() {
    let mut w = Vec::new();
    for d in crate::pci::devices().filter(|d| !kernel_device(d) && d.class != 6) {
        let (bus, dev, func) = (d.bus, d.dev, d.func);
        let cmd = crate::pci::read(bus, dev, func, 4);
        crate::pci::write(bus, dev, func, 4, cmd & !0x2 & 0xFFFF);
        let mut i = 0u8;
        while i < 6 {
            let reg = 0x10 + 4 * i;
            let bar = crate::pci::read(bus, dev, func, reg);
            let wide = bar & 1 == 0 && (bar >> 1) & 3 == 2;
            if bar & 1 == 0 {
                crate::pci::write(bus, dev, func, reg, 0xFFFF_FFFF);
                let mask = crate::pci::read(bus, dev, func, reg) & !0xF;
                crate::pci::write(bus, dev, func, reg, bar);
                let high = if wide { crate::pci::read(bus, dev, func, reg + 4) } else { 0 };
                let base = (u64::from(high) << 32) | u64::from(bar & !0xF);
                let size = u64::from((!mask).wrapping_add(1));
                if mask != 0 && base != 0 && size <= 1 << 30 && base + size <= 1 << 32 {
                    w.push((base, size));
                }
            }
            i += if wide { 2 } else { 1 };
        }
        crate::pci::write(bus, dev, func, 4, cmd & 0xFFFF);
    }
    *WINDOWS.lock().unwrap() = w;
}

/// `address width` inside a window, aligned.
fn window(addr: u64, width: u64) -> bool {
    addr.is_multiple_of(width)
        && WINDOWS
            .lock()
            .unwrap()
            .iter()
            .any(|&(b, n)| addr >= b && addr.saturating_add(width) <= b + n)
}

fn mem(op: u64, b: &[u8]) -> (i64, Vec<u8>) {
    match op {
        fs::STAT_KIND | fs::LSTAT_KIND => (0, Vec::new()),
        fs::STAT_SIZE => (0, Vec::new()),
        fs::READ_FILE => {
            let mut t = alloc::string::String::new();
            for &(b, n) in WINDOWS.lock().unwrap().iter() {
                t.push_str(&alloc::format!("{b} {n}\n"));
            }
            (t.len() as i64, t.into_bytes())
        }
        fs::READ_AT => {
            let Some((a, w)) = fs::parse_range(b) else { return err(fs::EINVAL) };
            if !matches!(w, 1 | 2 | 4 | 8) {
                return err(fs::EINVAL);
            }
            if !window(a, w) {
                return err(fs::EPERM);
            }
            // SAFETY: a device register inside a BAR, identity-mapped, aligned on its width
            let v: u64 = unsafe {
                match w {
                    1 => u64::from(core::ptr::read_volatile(a as *const u8)),
                    2 => u64::from(core::ptr::read_volatile(a as *const u16)),
                    4 => u64::from(core::ptr::read_volatile(a as *const u32)),
                    _ => core::ptr::read_volatile(a as *const u64),
                }
            };
            (w as i64, v.to_le_bytes()[..w as usize].to_vec())
        }
        fs::WRITE_AT => {
            let Some((a, bytes)) = fs::parse_write_at(b) else {
                return err(fs::EINVAL);
            };
            if !matches!(bytes.len(), 1 | 2 | 4 | 8) {
                return err(fs::EINVAL);
            }
            if !window(a, bytes.len() as u64) {
                return err(fs::EPERM);
            }
            let mut v = [0u8; 8];
            v[..bytes.len()].copy_from_slice(bytes);
            let v = u64::from_le_bytes(v);
            // SAFETY: as above
            unsafe {
                match bytes.len() {
                    1 => core::ptr::write_volatile(a as *mut u8, v as u8),
                    2 => core::ptr::write_volatile(a as *mut u16, v as u16),
                    4 => core::ptr::write_volatile(a as *mut u32, v as u32),
                    _ => core::ptr::write_volatile(a as *mut u64, v),
                }
            }
            (bytes.len() as i64, Vec::new())
        }
        _ => err(fs::EPERM),
    }
}

/// DMA buffers at most, and bytes in all.
const DMA_MAX: usize = 64;
const DMA_TOTAL: usize = 16 << 20;
const DMA_ONE: usize = 1 << 20;

/// DMA buffers by number: (address, size asked, size taken), `None` once released.
static DMA: Mutex<Vec<Option<(usize, usize, usize)>>> = Mutex::new(Vec::new());

fn dma_new(b: &[u8]) -> (i64, Vec<u8>) {
    let Some(n) = core::str::from_utf8(b).ok().and_then(|t| t.trim().parse::<usize>().ok()) else {
        return err(fs::EINVAL);
    };
    if !(1..=DMA_ONE).contains(&n) {
        return err(fs::EINVAL);
    }
    let cap = n.next_multiple_of(4096);
    let mut g = DMA.lock().unwrap();
    let used: usize = g.iter().flatten().map(|e| e.2).sum();
    if g.iter().flatten().count() >= DMA_MAX || used + cap > DMA_TOTAL {
        return err(fs::ENOSPC);
    }
    // SAFETY: a valid layout; identity-mapped kernel heap, so its address is its physical one
    let p = unsafe { alloc::alloc::alloc_zeroed(Layout::from_size_align(cap, 4096).unwrap()) };
    if p.is_null() {
        return err(fs::ENOSPC);
    }
    let e = Some((p as usize, n, cap));
    let k = match g.iter().position(Option::is_none) {
        Some(k) => {
            g[k] = e;
            k
        }
        None => {
            g.push(e);
            g.len() - 1
        }
    };
    (k as i64, Vec::new())
}

fn dma(op: u64, k: usize, b: &[u8]) -> (i64, Vec<u8>) {
    let mut g = DMA.lock().unwrap();
    let Some(&Some((p, n, cap))) = g.get(k) else {
        return err(fs::ENOENT);
    };
    match op {
        fs::STAT_KIND | fs::LSTAT_KIND => (0, Vec::new()),
        fs::STAT_SIZE => (n as i64, Vec::new()),
        fs::READ_FILE => {
            let t = alloc::format!("{p} {n}").into_bytes();
            (t.len() as i64, t)
        }
        fs::READ_AT => {
            let Some((pos, len)) = fs::parse_range(b) else {
                return err(fs::EINVAL);
            };
            let (pos, len) = (pos as usize, len as usize);
            if pos > n || len > n - pos {
                return err(fs::EINVAL);
            }
            let mut out = alloc::vec![0u8; len];
            // SAFETY: inside the buffer; a device may write it meanwhile, so volatile bytes
            for (i, o) in out.iter_mut().enumerate() {
                *o = unsafe { core::ptr::read_volatile((p + pos + i) as *const u8) };
            }
            (len as i64, out)
        }
        fs::WRITE_AT => {
            let Some((pos, bytes)) = fs::parse_write_at(b) else {
                return err(fs::EINVAL);
            };
            let pos = pos as usize;
            if pos > n || bytes.len() > n - pos {
                return err(fs::EINVAL);
            }
            for (i, &c) in bytes.iter().enumerate() {
                // SAFETY: as above
                unsafe { core::ptr::write_volatile((p + pos + i) as *mut u8, c) };
            }
            (bytes.len() as i64, Vec::new())
        }
        fs::WRITE_FILE if b == b"release" => {
            g[k] = None;
            // SAFETY: allocated by `dma_new` with this layout; no longer reachable from Smalltalk
            // (a device still programmed with its address would write freed memory: the driver
            // stops it first)
            unsafe { alloc::alloc::dealloc(p as *mut u8, Layout::from_size_align(cap, 4096).unwrap()) };
            (0, Vec::new())
        }
        _ => err(fs::EPERM),
    }
}

/// DMA buffers now, and their bytes (for the console).
/// Runs `f` on DMA buffer `k`'s bytes `pos..pos + len` (its address and that length), if they
/// are inside it: the packet file copies frames between the stack and a driver's buffers this
/// way (`net.rs`). The buffer stays held meanwhile (the lock).
pub fn with_dma<R>(k: usize, pos: usize, len: usize, f: impl FnOnce(usize) -> R) -> Option<R> {
    let g = DMA.lock().unwrap();
    let &Some((p, n, _)) = g.get(k)? else { return None };
    (pos <= n && len <= n - pos).then(|| f(p + pos))
}

pub fn dma_stats() -> (usize, usize) {
    let g = DMA.lock().unwrap();
    (g.iter().flatten().count(), g.iter().flatten().map(|e| e.2).sum())
}

/// The notifier for the interrupt handler: set once per VM given the device files (the root
/// VM), never freed (a handler may still hold it), so a few bytes leak if it changes.
static ISR_NOTIFIER: AtomicPtr<Notifier> = AtomicPtr::new(core::ptr::null_mut());

pub fn set_notifier(n: Notifier) {
    let isr = alloc::boxed::Box::into_raw(alloc::boxed::Box::new(n.clone()));
    ISR_NOTIFIER.store(isr, Ordering::Release);
    *NOTIFIER.lock().unwrap() = Some(n);
}

/// A Smalltalk process may be waiting for an interrupt.
pub fn busy() -> bool {
    CLAIMED.load(Ordering::Relaxed) != 0
}

pub fn claimed(n: u8) -> bool {
    n < 16 && CLAIMED.load(Ordering::Relaxed) & (1 << n) != 0
}

/// In the interrupt handler: count, and leave the delivery to `poll`.
pub fn interrupt(n: u8) {
    if LEVEL.load(Ordering::Relaxed) & (1 << n) != 0 {
        // a level-triggered line stays asserted until the driver silences its device: masked
        // here (else it would interrupt again at once), let through again by `ack`
        crate::cpu::mask_irq(n);
        HELD.fetch_or(1 << n, Ordering::Relaxed);
    }
    COUNTS[n as usize].fetch_add(1, Ordering::Relaxed);
    PENDING.fetch_or(1 << n, Ordering::Relaxed);
    IRQ_LATENCY[n as usize].mark();
    let p = ISR_NOTIFIER.load(Ordering::Acquire);
    if !p.is_null() && !LAZY.load(Ordering::Relaxed) {
        // SAFETY: set by `set_notifier`, never freed; `raise_irq_lines` takes no lock
        unsafe { (*p).raise_irq_lines(1 << n) };
    }
}

/// Outside the handler (each wait of the processor, each device call): delivers the interrupts
/// counted since the last call as events. True if there were some.
pub fn poll() -> bool {
    let p = PENDING.swap(0, Ordering::Relaxed);
    if p == 0 {
        return false;
    }
    if let Some(n) = NOTIFIER.lock().unwrap().as_ref() {
        let tags: Vec<u64> = (0..16).filter(|i| p & (1 << i) != 0).map(fs::irq_tag).collect();
        n.notify_tags(&tags);
    }
    true
}

fn err(e: i64) -> (i64, Vec<u8>) {
    (-e, Vec::new())
}

pub fn names() -> impl Iterator<Item = &'static str> {
    const IRQS: [&str; 16] = [
        "irq0", "irq1", "irq2", "irq3", "irq4", "irq5", "irq6", "irq7", "irq8", "irq9", "irq10", "irq11", "irq12", "irq13", "irq14",
        "irq15",
    ];
    ["port", "mem", "dma", "drivers", "irqs", "pci"].into_iter().chain(IRQS)
}

/// The call `op` on `/dev/NAME`, if NAME is one of these files.
pub fn call(op: u64, name: &str, b: &[u8]) -> Option<(i64, Vec<u8>)> {
    match name {
        "port" => return Some(port(op, b)),
        "pci" => return Some(pci(op, b)),
        "mem" => return Some(mem(op, b)),
        "drivers" => {
            return Some(match op {
                fs::STAT_KIND | fs::LSTAT_KIND | fs::STAT_SIZE => (0, Vec::new()),
                fs::READ_FILE => {
                    let mut t = alloc::string::String::new();
                    for h in HANDOVERS {
                        t.push_str(&alloc::format!(
                            "{} {}\n",
                            h.name,
                            if rust_driver(h.name) { "rust" } else { "smalltalk" }
                        ));
                    }
                    (t.len() as i64, t.into_bytes())
                }
                _ => err(fs::EPERM),
            });
        }
        "irqs" => {
            return Some(match op {
                fs::STAT_KIND | fs::LSTAT_KIND | fs::STAT_SIZE => (0, Vec::new()),
                fs::READ_FILE => {
                    let t = irqs_text().into_bytes();
                    (t.len() as i64, t)
                }
                _ => err(fs::EPERM),
            });
        }
        "dma" => {
            return Some(match op {
                fs::STAT_KIND | fs::LSTAT_KIND => (0, Vec::new()),
                fs::STAT_SIZE => (0, Vec::new()),
                fs::WRITE_FILE => dma_new(b),
                _ => err(fs::EPERM),
            });
        }
        _ => {}
    }
    if let Some(k) = name.strip_prefix("dma") {
        let k: usize = k.parse().ok().filter(|_| !k.starts_with('0') || k == "0")?;
        return Some(dma(op, k, b));
    }
    let n: u8 = name.strip_prefix("irq")?.parse().ok().filter(|&n| n < 16)?;
    Some(irq(op, n, b))
}

fn port(op: u64, b: &[u8]) -> (i64, Vec<u8>) {
    match op {
        fs::STAT_KIND | fs::LSTAT_KIND => (0, Vec::new()),
        fs::STAT_SIZE => (0x10000, Vec::new()),
        fs::READ_AT => {
            let Some((p, w)) = fs::parse_range(b) else { return err(fs::EINVAL) };
            let (Ok(p), true) = (u16::try_from(p), matches!(w, 1 | 2 | 4)) else {
                return err(fs::EINVAL);
            };
            if kernel_port(p, w as u16) {
                return err(fs::EPERM);
            }
            let v = match w {
                1 => u32::from(inb(p)),
                2 => u32::from(crate::cpu::inw(p)),
                _ => crate::cpu::inl(p),
            };
            (w as i64, v.to_le_bytes()[..w as usize].to_vec())
        }
        fs::WRITE_AT => {
            let Some((p, bytes)) = fs::parse_write_at(b) else {
                return err(fs::EINVAL);
            };
            let (Ok(p), true) = (u16::try_from(p), matches!(bytes.len(), 1 | 2 | 4)) else {
                return err(fs::EINVAL);
            };
            if kernel_port(p, bytes.len() as u16) {
                return err(fs::EPERM);
            }
            match *bytes {
                [v] => outb(p, v),
                [a, b] => crate::cpu::outw(p, u16::from_le_bytes([a, b])),
                [a, b, c, d] => crate::cpu::outl(p, u32::from_le_bytes([a, b, c, d])),
                _ => unreachable!(),
            }
            (bytes.len() as i64, Vec::new())
        }
        _ => err(fs::EPERM),
    }
}

/// `/dev/irqs`: a line per interrupt line, `N STATE TRIGGER`: STATE `kernel` (refused), `free`,
/// `claimed` or `held` (masked by the handler until acknowledged), `shared` added for a kernel
/// device's line claimed by Smalltalk; TRIGGER `edge` or `level`.
fn irqs_text() -> alloc::string::String {
    let mut t = alloc::string::String::new();
    for n in 0..16u8 {
        let bit = 1 << n;
        let state = if claimed(n) {
            if HELD.load(Ordering::Relaxed) & bit != 0 {
                "held"
            } else {
                "claimed"
            }
        } else if refused_line(n) {
            "kernel"
        } else {
            "free"
        };
        let shared = if claimed(n) && kernel_device_line(n) { " shared" } else { "" };
        let level = crate::cpu::line_is_level(n) || LEVEL.load(Ordering::Relaxed) & bit != 0;
        t.push_str(&alloc::format!("{n} {state}{shared} {}\n", if level { "level" } else { "edge" }));
    }
    t
}

fn irq(op: u64, n: u8, b: &[u8]) -> (i64, Vec<u8>) {
    let bit = 1u16 << n;
    match op {
        fs::STAT_KIND | fs::LSTAT_KIND => (0, Vec::new()),
        fs::STAT_SIZE => (0, Vec::new()),
        fs::READ_FILE => {
            if refused_line(n) {
                return err(fs::EPERM);
            }
            if CLAIMED.load(Ordering::Relaxed) & bit == 0 {
                COUNTS[n as usize].store(0, Ordering::Relaxed);
                if crate::cpu::line_is_level(n) {
                    LEVEL.fetch_or(bit, Ordering::Relaxed);
                }
                CLAIMED.fetch_or(bit, Ordering::Relaxed);
                // a kernel device's line is open already (and routed to the device processor)
                if !kernel_device_line(n) {
                    crate::cpu::unmask_irq(n);
                }
            }
            let c = COUNTS[n as usize].swap(0, Ordering::Relaxed);
            IRQ_LATENCY[n as usize].take();
            let t = alloc::format!("{c}").into_bytes();
            (t.len() as i64, t)
        }
        // the driver silenced its device: the line held by the handler is let through again (if
        // the device still asserts it, it interrupts again at once and is held again)
        fs::WRITE_FILE if b == b"ack" => {
            if !claimed(n) {
                return err(fs::EINVAL);
            }
            if HELD.fetch_and(!bit, Ordering::Relaxed) & bit != 0 {
                crate::cpu::unmask_irq(n);
            }
            (0, Vec::new())
        }
        // a line the driver knows to be level-triggered even if the firmware did not say so
        fs::WRITE_FILE if b == b"level" => {
            if refused_line(n) {
                return err(fs::EPERM);
            }
            LEVEL.fetch_or(bit, Ordering::Relaxed);
            (0, Vec::new())
        }
        // asks to share a kernel device's line (before claiming it)
        fs::WRITE_FILE if b == b"share" => {
            if !kernel_device_line(n) || matches!(n, 0 | 2 | 4) || kept_handovers().any(|h| h.lines.contains(&n)) {
                return err(fs::EPERM);
            }
            SHARE.fetch_or(bit, Ordering::Relaxed);
            (0, Vec::new())
        }
        fs::WRITE_FILE if b == b"release" => {
            if claimed(n) {
                CLAIMED.fetch_and(!bit, Ordering::Relaxed);
                LEVEL.fetch_and(!bit, Ordering::Relaxed);
                let held = HELD.fetch_and(!bit, Ordering::Relaxed) & bit != 0;
                if kernel_device_line(n) {
                    // the kernel's device keeps its line open
                    if held {
                        crate::cpu::unmask_irq(n);
                    }
                } else {
                    crate::cpu::mask_irq(n);
                }
            }
            SHARE.fetch_and(!bit, Ordering::Relaxed);
            (0, Vec::new())
        }
        _ => err(fs::EPERM),
    }
}

/// A configuration register of `/dev/pci`: bus, device, function, register from an address
/// `bus << 16 | device << 11 | function << 8 | register` (the mechanism-1 layout, no enable bit),
/// and a width of 1, 2 or 4 bytes aligned on it. `None` if malformed.
fn pci_address(a: u64, w: u64) -> Option<(u8, u8, u8, u8, u8)> {
    if a >> 24 != 0 || !matches!(w, 1 | 2 | 4) || !a.is_multiple_of(w) {
        return None;
    }
    Some(((a >> 16) as u8, ((a >> 11) & 31) as u8, ((a >> 8) & 7) as u8, a as u8, w as u8))
}

/// Registers a driver may write: command and status, cache line size and latency timer, the
/// interrupt line, and everything from 0x40 (capabilities: power management, MSI; the device's
/// own). Not the identity, class, header type, BIST, base address registers (sized by the kernel
/// at boot: `/dev/mem`'s windows), subsystem, expansion ROM, capability pointer or pin.
fn pci_writable(reg: u8, w: u8) -> bool {
    let last = u16::from(reg) + u16::from(w) - 1;
    let within = |a: u16, b: u16| u16::from(reg) >= a && last <= b;
    within(0x04, 0x07) || within(0x0C, 0x0D) || within(0x3C, 0x3C) || within(0x40, 0xFF)
}

/// `/dev/pci` (#622): the configuration space for drivers in Smalltalk, instead of the raw ports
/// 0xCF8-0xCFF (now the kernel's). A read of the file lists the functions, one line each:
/// `BB:DD.F VVVV:DDDD CCSSPP OWNER LINE PIN` (hex; OWNER `kernel` for the functions it drives,
/// `bridge` for bridges (host, ISA, PCI: their registers route the machine), else `free`). `READ_AT 'address width'` reads any register of a
/// present function; `WRITE_AT 'address bytes'` writes one of a free function, only the registers
/// of `pci_writable`: a driver cannot turn the kernel's disk controller off, move a window the
/// kernel sized, or renumber a bridge's buses.
fn pci(op: u64, b: &[u8]) -> (i64, Vec<u8>) {
    let present = |bus: u8, dev: u8, func: u8| crate::pci::read(bus, dev, func, 0) & 0xFFFF != 0xFFFF;
    match op {
        fs::STAT_KIND | fs::LSTAT_KIND | fs::STAT_SIZE => (0, Vec::new()),
        fs::READ_FILE => {
            let mut t = alloc::string::String::new();
            for d in crate::pci::devices() {
                let owner = if kernel_device(&d) {
                    "kernel"
                } else if d.class == 6 {
                    "bridge"
                } else {
                    "free"
                };
                let irq = crate::pci::read(d.bus, d.dev, d.func, 0x3C);
                t.push_str(&alloc::format!(
                    "{:02x}:{:02x}.{} {:04x}:{:04x} {:02x}{:02x}{:02x} {owner} {:x} {:x}\n",
                    d.bus,
                    d.dev,
                    d.func,
                    d.vendor,
                    d.device,
                    d.class,
                    d.subclass,
                    d.prog_if,
                    irq & 0xFF,
                    (irq >> 8) & 0xFF
                ));
            }
            (t.len() as i64, t.into_bytes())
        }
        fs::READ_AT => {
            let Some((a, w)) = fs::parse_range(b) else { return err(fs::EINVAL) };
            let Some((bus, dev, func, reg, w)) = pci_address(a, w) else {
                return err(fs::EINVAL);
            };
            if !present(bus, dev, func) {
                return err(fs::ENOENT);
            }
            let v = crate::pci::read_width(bus, dev, func, reg, w);
            (i64::from(w), v.to_le_bytes()[..w as usize].to_vec())
        }
        fs::WRITE_AT => {
            let Some((a, bytes)) = fs::parse_write_at(b) else {
                return err(fs::EINVAL);
            };
            let Some((bus, dev, func, reg, w)) = pci_address(a, bytes.len() as u64) else {
                return err(fs::EINVAL);
            };
            let Some(d) = crate::pci::devices().find(|d| (d.bus, d.dev, d.func) == (bus, dev, func)) else {
                return err(fs::ENOENT);
            };
            if kernel_device(&d) || d.class == 6 || !pci_writable(reg, w) {
                return err(fs::EPERM);
            }
            let mut v = [0u8; 4];
            v[..bytes.len()].copy_from_slice(bytes);
            crate::pci::write_width(bus, dev, func, reg, w, u32::from_le_bytes(v));
            (i64::from(w), Vec::new())
        }
        _ => err(fs::EPERM),
    }
}
