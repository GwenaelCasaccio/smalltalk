//! Byte ring buffer filled by an interrupt handler and drained by the kernel (single producer,
//! single consumer): the serial console input, the PS/2 keyboard and mouse bytes.

use core::cell::UnsafeCell;
use core::sync::atomic::{AtomicUsize, Ordering};

pub struct Ring<const N: usize> {
    buf: UnsafeCell<[u8; N]>,
    head: AtomicUsize,
    tail: AtomicUsize,
}

// SAFETY: one writer (an interrupt handler) and one reader, synchronized by `head` and `tail`
unsafe impl<const N: usize> Sync for Ring<N> {}

impl<const N: usize> Ring<N> {
    pub const fn new() -> Ring<N> {
        Ring {
            buf: UnsafeCell::new([0; N]),
            head: AtomicUsize::new(0),
            tail: AtomicUsize::new(0),
        }
    }

    /// Adds a byte (the writer only); dropped when the ring is full.
    pub fn push(&self, b: u8) {
        let head = self.head.load(Ordering::Relaxed);
        let next = (head + 1) % N;
        if next != self.tail.load(Ordering::Acquire) {
            // SAFETY: only the writer writes, at `head`, which the reader does not read yet
            unsafe { (*self.buf.get())[head] = b };
            self.head.store(next, Ordering::Release);
        }
    }

    pub fn is_empty(&self) -> bool {
        self.tail.load(Ordering::Relaxed) == self.head.load(Ordering::Acquire)
    }

    /// Next byte, without waiting (the reader only).
    pub fn pop(&self) -> Option<u8> {
        let tail = self.tail.load(Ordering::Relaxed);
        if tail == self.head.load(Ordering::Acquire) {
            return None;
        }
        // SAFETY: the byte at `tail` was published by the writer (`head` moved past it)
        let b = unsafe { (*self.buf.get())[tail] };
        self.tail.store((tail + 1) % N, Ordering::Release);
        Some(b)
    }
}
