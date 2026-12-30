//! Hardware for drivers written in Smalltalk (epic #81, step 6), as device files (no new
//! primitive; Smalltalk hands them out as narrow capabilities, `os/st/hardware.st`):
//! - `/dev/port`: I/O ports. `READ_AT` (`port width`) reads one port of 1, 2 or 4 bytes (`in`),
//!   little-endian; `WRITE_AT` (`port bytes`) writes one of 1, 2 or 4 bytes (`out`). The ports of
//!   the kernel's own devices (interrupt controllers, timer, PS/2, first serial port, CMOS clock,
//!   QEMU's exit port) are refused (`EPERM`).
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

use alloc::vec::Vec;
use core::alloc::Layout;
use core::sync::atomic::{AtomicU16, AtomicU32, Ordering};

use vm::fs::{self, Notifier};
use vm::sys::Mutex;

use crate::cpu::{inb, outb};

/// Lines claimed by Smalltalk.
static CLAIMED: AtomicU16 = AtomicU16::new(0);
/// Lines that interrupted since the last `poll`.
static PENDING: AtomicU16 = AtomicU16::new(0);
/// Interrupts per line since the last read of `/dev/irqN`.
static COUNTS: [AtomicU32; 16] = [const { AtomicU32::new(0) }; 16];
static NOTIFIER: Mutex<Option<Notifier>> = Mutex::new(None);

/// Ports the kernel keeps: (first, last).
const KERNEL_PORTS: &[(u16, u16)] = &[
    (0x20, 0x21),   // master interrupt controller
    (0x40, 0x43),   // timer
    (0x60, 0x64),   // PS/2 controller
    (0x70, 0x71),   // CMOS clock
    (0xA0, 0xA1),   // slave interrupt controller
    (0xF4, 0xF4),   // QEMU's exit port
    (0x3F8, 0x3FF), // first serial port: the console
];

fn kernel_port(port: u16, width: u16) -> bool {
    let last = port.saturating_add(width - 1);
    KERNEL_PORTS.iter().any(|&(a, b)| port <= b && last >= a)
}

/// Lines of the kernel: timer, keyboard, cascade, console, mouse, and those of its disk and
/// network card.
fn kernel_line(n: u8) -> bool {
    matches!(n, 0 | 1 | 2 | 4 | 12) || Some(n) == crate::ahci::irq() || Some(n) == crate::e1000::irq()
}

/// Memory windows a driver in Smalltalk may reach: (base, size), sized at boot.
static WINDOWS: Mutex<Vec<(u64, u64)>> = Mutex::new(Vec::new());

/// Functions the kernel drives itself (the predicates of `ahci.rs`, `e1000.rs`, `fb.rs`).
fn kernel_device(d: &crate::pci::Device) -> bool {
    (d.class == 1 && d.subclass == 6 && d.prog_if == 1)
        || (d.vendor == 0x8086 && matches!(d.device, 0x100E | 0x100F | 0x10D3 | 0x153A))
        || (d.class == 3 && matches!((d.vendor, d.device), (0x1234, 0x1111) | (0x80EE, 0xBEEF)))
}

/// Sizes the memory BARs of the other functions of bus 0 (before the VM runs: writing ones to a
/// BAR moves it for a moment, its decoding off meanwhile), keeping those below 4 GiB.
pub fn init() {
    let mut w = Vec::new();
    for d in crate::pci::devices().filter(|d| !kernel_device(d) && d.class != 6) {
        let cmd = crate::pci::read(0, d.dev, d.func, 4);
        crate::pci::write(0, d.dev, d.func, 4, cmd & !0x2 & 0xFFFF);
        let mut i = 0u8;
        while i < 6 {
            let reg = 0x10 + 4 * i;
            let bar = crate::pci::read(0, d.dev, d.func, reg);
            let wide = bar & 1 == 0 && (bar >> 1) & 3 == 2;
            if bar & 1 == 0 {
                crate::pci::write(0, d.dev, d.func, reg, 0xFFFF_FFFF);
                let mask = crate::pci::read(0, d.dev, d.func, reg) & !0xF;
                crate::pci::write(0, d.dev, d.func, reg, bar);
                let high = if wide { crate::pci::read(0, d.dev, d.func, reg + 4) } else { 0 };
                let base = (u64::from(high) << 32) | u64::from(bar & !0xF);
                let size = u64::from((!mask).wrapping_add(1));
                if mask != 0 && base != 0 && size <= 1 << 30 && base + size <= 1 << 32 {
                    w.push((base, size));
                }
            }
            i += if wide { 2 } else { 1 };
        }
        crate::pci::write(0, d.dev, d.func, 4, cmd & 0xFFFF);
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
pub fn dma_stats() -> (usize, usize) {
    let g = DMA.lock().unwrap();
    (g.iter().flatten().count(), g.iter().flatten().map(|e| e.2).sum())
}

pub fn set_notifier(n: Notifier) {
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
    COUNTS[n as usize].fetch_add(1, Ordering::Relaxed);
    PENDING.fetch_or(1 << n, Ordering::Relaxed);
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
    ["port", "mem", "dma"].into_iter().chain(IRQS)
}

/// The call `op` on `/dev/NAME`, if NAME is one of these files.
pub fn call(op: u64, name: &str, b: &[u8]) -> Option<(i64, Vec<u8>)> {
    match name {
        "port" => return Some(port(op, b)),
        "mem" => return Some(mem(op, b)),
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

fn irq(op: u64, n: u8, b: &[u8]) -> (i64, Vec<u8>) {
    match op {
        fs::STAT_KIND | fs::LSTAT_KIND => (0, Vec::new()),
        fs::STAT_SIZE => (0, Vec::new()),
        fs::READ_FILE => {
            if kernel_line(n) {
                return err(fs::EPERM);
            }
            if CLAIMED.fetch_or(1 << n, Ordering::Relaxed) & (1 << n) == 0 {
                COUNTS[n as usize].store(0, Ordering::Relaxed);
                crate::cpu::unmask_irq(n);
            }
            let c = COUNTS[n as usize].swap(0, Ordering::Relaxed);
            let t = alloc::format!("{c}").into_bytes();
            (t.len() as i64, t)
        }
        fs::WRITE_FILE if b == b"release" => {
            if claimed(n) {
                crate::cpu::mask_irq(n);
                CLAIMED.fetch_and(!(1 << n), Ordering::Relaxed);
            }
            (0, Vec::new())
        }
        _ => err(fs::EPERM),
    }
}
