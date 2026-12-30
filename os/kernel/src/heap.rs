//! The kernel's memory allocator, on the free memory of the Multiboot memory map.
//!
//! - Small blocks (up to 4 KiB): size classes 16, 32, ... 4096 bytes, each with a free list;
//!   carved from 64 KiB chunks taken as large blocks, never given back (like most `malloc`s).
//! - Large blocks: whole 4 KiB pages, first fit in an address-ordered free list, merged with
//!   their neighbours when freed. The VM memory (hundreds of MiB) is one such block.
//!
//! One processor and no allocation in interrupt handlers: a spin flag is enough.

use core::alloc::{GlobalAlloc, Layout};
use core::ptr::null_mut;
use core::sync::atomic::{AtomicBool, Ordering};

const PAGE: usize = 4096;
const CLASSES: usize = 9;
const CHUNK: usize = 64 * 1024;

/// A free large block: its size in bytes, then the next free block (address order).
struct Free {
    size: usize,
    next: *mut Free,
}

struct Heap {
    small: [*mut u8; CLASSES],
    large: *mut Free,
    /// Bytes in large blocks taken (statistics).
    used: usize,
    total: usize,
}

pub struct Allocator {
    lock: AtomicBool,
    heap: core::cell::UnsafeCell<Heap>,
}

// SAFETY: every access to `heap` holds `lock`
unsafe impl Sync for Allocator {}

#[global_allocator]
pub static ALLOCATOR: Allocator = Allocator {
    lock: AtomicBool::new(false),
    heap: core::cell::UnsafeCell::new(Heap {
        small: [null_mut(); CLASSES],
        large: null_mut(),
        used: 0,
        total: 0,
    }),
};

impl Allocator {
    fn with<R>(&self, f: impl FnOnce(&mut Heap) -> R) -> R {
        // not preempted while it holds the lock (smp.rs)
        crate::smp::hold(true);
        while self
            .lock
            .compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed)
            .is_err()
        {
            core::hint::spin_loop();
        }
        // SAFETY: under the lock
        let r = f(unsafe { &mut *self.heap.get() });
        self.lock.store(false, Ordering::Release);
        crate::smp::hold(false);
        r
    }

    /// Gives the allocator the memory `[start, end)` (page-aligned inside).
    ///
    /// # Safety
    /// The range is free RAM, identity-mapped, used by nothing else.
    pub unsafe fn add_region(&self, start: usize, end: usize) {
        let start = start.next_multiple_of(PAGE);
        let end = end & !(PAGE - 1);
        if end <= start {
            return;
        }
        self.with(|h| {
            h.total += end - start;
            // SAFETY: free memory given by the caller
            unsafe { h.free_large(start as *mut u8, end - start) };
        });
    }

    /// (bytes in use in large blocks, bytes managed)
    pub fn stats(&self) -> (usize, usize) {
        self.with(|h| (h.used, h.total))
    }
}

fn class_of(size: usize, align: usize) -> Option<usize> {
    let n = size.max(align).max(16);
    if n > PAGE {
        return None;
    }
    Some(n.next_power_of_two().trailing_zeros() as usize - 4)
}

impl Heap {
    /// First fit of `size` bytes (a multiple of `PAGE`) at a multiple of `align`.
    unsafe fn alloc_large(&mut self, size: usize, align: usize) -> *mut u8 {
        let mut prev: *mut *mut Free = &mut self.large;
        // SAFETY: the free list holds free blocks only, written by `free_large`
        unsafe {
            while !(*prev).is_null() {
                let b = *prev;
                let start = b as usize;
                let bsize = (*b).size;
                let at = start.next_multiple_of(align);
                if at + size <= start + bsize {
                    let next = (*b).next;
                    // unlink, then give back what is left before and after
                    *prev = next;
                    let tail = start + bsize - (at + size);
                    if tail > 0 {
                        self.free_large((at + size) as *mut u8, tail);
                    }
                    if at > start {
                        self.free_large(start as *mut u8, at - start);
                    }
                    self.used += size;
                    return at as *mut u8;
                }
                prev = &mut (*b).next;
            }
        }
        null_mut()
    }

    /// Puts `[p, p + size)` back in the address-ordered list, merged with its neighbours.
    unsafe fn free_large(&mut self, p: *mut u8, size: usize) {
        let addr = p as usize;
        let mut prev: *mut Free = null_mut();
        let mut cur = self.large;
        // SAFETY: free blocks only
        unsafe {
            while !cur.is_null() && (cur as usize) < addr {
                prev = cur;
                cur = (*cur).next;
            }
            let b = p as *mut Free;
            (*b).size = size;
            (*b).next = cur;
            if !cur.is_null() && addr + size == cur as usize {
                (*b).size += (*cur).size;
                (*b).next = (*cur).next;
            }
            if prev.is_null() {
                self.large = b;
            } else if prev as usize + (*prev).size == addr {
                (*prev).size += (*b).size;
                (*prev).next = (*b).next;
            } else {
                (*prev).next = b;
            }
        }
    }

    unsafe fn alloc_small(&mut self, class: usize) -> *mut u8 {
        let p = self.small[class];
        if !p.is_null() {
            // SAFETY: a free block of this class holds the next one in its first word
            self.small[class] = unsafe { *(p as *mut *mut u8) };
            return p;
        }
        // a new chunk, cut into blocks of the class
        // SAFETY: the allocator's own memory
        let chunk = unsafe { self.alloc_large(CHUNK, PAGE) };
        if chunk.is_null() {
            return null_mut();
        }
        let n = 16 << class;
        let mut off = n;
        while off + n <= CHUNK {
            // SAFETY: inside the new chunk
            unsafe { self.free_small(chunk.add(off), class) };
            off += n;
        }
        chunk
    }

    unsafe fn free_small(&mut self, p: *mut u8, class: usize) {
        // SAFETY: the block is free and at least 16 bytes
        unsafe { *(p as *mut *mut u8) = self.small[class] };
        self.small[class] = p;
    }
}

unsafe impl GlobalAlloc for Allocator {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        self.with(|h| match class_of(l.size(), l.align()) {
            // SAFETY: the allocator's own lists
            Some(c) => unsafe { h.alloc_small(c) },
            None => unsafe { h.alloc_large(l.size().next_multiple_of(PAGE), l.align().max(PAGE)) },
        })
    }

    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        self.with(|h| match class_of(l.size(), l.align()) {
            // SAFETY: `p` was allocated with this layout
            Some(c) => unsafe { h.free_small(p, c) },
            None => {
                let size = l.size().next_multiple_of(PAGE);
                h.used -= size;
                // SAFETY: as above
                unsafe { h.free_large(p, size) }
            }
        })
    }
}
