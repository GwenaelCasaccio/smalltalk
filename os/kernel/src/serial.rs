//! First serial port (16550 UART, COM1 at 0x3F8, IRQ 4): the console. Output by polling; input
//! by interrupt into a ring buffer read by the terminal of the VM (`console.rs`).

use core::cell::UnsafeCell;
use core::sync::atomic::{AtomicUsize, Ordering};

use crate::cpu::{inb, outb};

const COM1: u16 = 0x3F8;
const RING: usize = 1 << 14;

/// Bytes received, written by the interrupt handler only and read by the kernel only
/// (single producer, single consumer).
struct Ring {
    buf: UnsafeCell<[u8; RING]>,
    head: AtomicUsize,
    tail: AtomicUsize,
}

// SAFETY: one writer (the interrupt) and one reader, synchronized by `head` and `tail`
unsafe impl Sync for Ring {}

static INPUT: Ring = Ring {
    buf: UnsafeCell::new([0; RING]),
    head: AtomicUsize::new(0),
    tail: AtomicUsize::new(0),
};

/// 115200 bits/s, 8N1, FIFO, received-data interrupt on.
pub fn init() {
    outb(COM1 + 1, 0x00);
    outb(COM1 + 3, 0x80);
    outb(COM1, 0x01);
    outb(COM1 + 1, 0x00);
    outb(COM1 + 3, 0x03);
    outb(COM1 + 2, 0xC7);
    // DTR, RTS, OUT2 (routes the interrupt to the PIC)
    outb(COM1 + 4, 0x0B);
    outb(COM1 + 1, 0x01);
}

/// Writes a byte (waits until the transmitter can take it).
pub fn write_byte(b: u8) {
    while inb(COM1 + 5) & 0x20 == 0 {
        core::hint::spin_loop();
    }
    outb(COM1, b);
}

pub fn write_str(s: &str) {
    for b in s.bytes() {
        if b == b'\n' {
            write_byte(b'\r');
        }
        write_byte(b);
    }
}

/// Received-data interrupt: every waiting byte into the ring (dropped when it is full).
pub fn interrupt() {
    while inb(COM1 + 5) & 1 != 0 {
        let b = inb(COM1);
        let head = INPUT.head.load(Ordering::Relaxed);
        let next = (head + 1) % RING;
        if next != INPUT.tail.load(Ordering::Acquire) {
            // SAFETY: only the interrupt writes, at `head`, which the reader does not read yet
            unsafe { (*INPUT.buf.get())[head] = b };
            INPUT.head.store(next, Ordering::Release);
        }
    }
}

/// Whether a received byte waits.
pub fn has_byte() -> bool {
    INPUT.tail.load(Ordering::Relaxed) != INPUT.head.load(Ordering::Acquire)
}

/// Next received byte, without waiting.
pub fn read_byte() -> Option<u8> {
    let tail = INPUT.tail.load(Ordering::Relaxed);
    if tail == INPUT.head.load(Ordering::Acquire) {
        return None;
    }
    // SAFETY: the byte at `tail` was published by the interrupt (`head` moved past it)
    let b = unsafe { (*INPUT.buf.get())[tail] };
    INPUT.tail.store((tail + 1) % RING, Ordering::Release);
    Some(b)
}

/// `core::fmt` writer on the console (`print!`).
pub struct Writer;

impl core::fmt::Write for Writer {
    fn write_str(&mut self, s: &str) -> core::fmt::Result {
        write_str(s);
        Ok(())
    }
}

#[macro_export]
macro_rules! print {
    ($($a:tt)*) => {{
        let _ = core::fmt::Write::write_fmt(&mut $crate::serial::Writer, format_args!($($a)*));
    }};
}

#[macro_export]
macro_rules! println {
    ($($a:tt)*) => {{
        $crate::print!($($a)*);
        $crate::serial::write_str("\n");
    }};
}
