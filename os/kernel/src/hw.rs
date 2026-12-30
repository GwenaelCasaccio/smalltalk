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

use alloc::vec::Vec;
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
    core::iter::once("port").chain(IRQS)
}

/// The call `op` on `/dev/NAME`, if NAME is one of these files.
pub fn call(op: u64, name: &str, b: &[u8]) -> Option<(i64, Vec<u8>)> {
    if name == "port" {
        return Some(port(op, b));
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
