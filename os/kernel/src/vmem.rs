//! Demand-paged, copy-on-write memory for the VMs (epic #81). A VM reserves its whole memory at
//! once (768 MiB on bare metal: the two blocks of the Smalltalk heap at their maximum, and the
//! rest) but writes only a part of it, and a child VM starts as a copy of its parent. Taking each
//! memory whole from the heap took every page at once, so a third VM did not fit in 1 GiB
//! ("memory allocation of 302547384 bytes failed"), and copying the parent's live zones cost
//! about 50 MiB per child. Here a VM pays only for the pages it writes, and a copy shares its
//! parent's pages until one of them writes, as with `mmap` and the copy-on-write base on a Linux
//! host (`vm::sys::MemoryHooks`).
//!
//! - **Region.** 192 GiB of virtual addresses at `BASE` (320 GiB), entries 320-511 of the boot
//!   PDPT (after the JIT's code, `exec.rs`), 4 KiB pages. A reservation is a range of whole 2 MiB
//!   chunks, recorded in a sorted list (`live`); its page directories and tables are made when a
//!   page is first touched (a reservation costs nothing more), and kept afterwards for the next
//!   ranges there.
//! - **Pages.** A page of a live range whose entry is empty was never touched. The first read maps
//!   the shared zero frame read-only; the first write a zeroed frame of the heap, writable. A copy marks the written pages of both sides `COW`, read-only, sharing the frame
//!   (`count` counts the entries per frame); a write to such a page copies the frame, unless no
//!   other entry holds it any more. All of it from the page-fault handler (`fault`), which runs
//!   with interrupts off and never on behalf of the heap or of this module (they do not touch VM
//!   memory), so its locks (this module's, then the heap's) are never held by its own processor.
//! - **Other processors' translations.** A processor may hold translations of a range it ran a VM
//!   on. Each change that removes rights (a release, a copy making pages read-only) increments
//!   `EPOCH`; each processor records the epoch of its last full flush (`flush_point`: at each
//!   tick of its timer, each wake-up interrupt, an AP's scheduler loop, each reservation). A
//!   released range is reserved again only once every running processor's flush has reached its
//!   epoch (fresh addresses meanwhile); a copy waits, after sending the wake-up interrupt to the
//!   others, until they all have (a shootdown, at most a timer tick late).

use alloc::alloc::{Layout, alloc_zeroed, dealloc};
use alloc::vec::Vec;
use core::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};

use crate::smp;

const PAGE: usize = 4096;
/// A page table covers 2 MiB: reservations are made of whole ones.
const CHUNK: usize = 2 << 20;
/// Start of the region (virtual): after the JIT's 64 GiB at 256 GiB.
const BASE: usize = 320 << 30;
/// Size of the region (up to the end of the boot PDPT, 512 GiB).
const SIZE: usize = 192 << 30;

const P: u64 = 1;
const W: u64 = 2;
/// An available bit of the entry: a frame shared by copies.
const COW: u64 = 1 << 10;
const NX: u64 = 1 << 63;
const ADDR: u64 = 0x000f_ffff_ffff_f000;

/// A released range waiting until every processor flushed its translations.
struct Quarantined {
    start: usize,
    len: usize,
    epoch: u64,
}

struct State {
    pdpt: u64,
    nx: u64,
    /// The shared zero frame (mapped read-only on reads of a page never written).
    zero: u64,
    /// Offset of the first address never reserved.
    next: usize,
    /// Released ranges (offsets).
    free: Vec<Quarantined>,
    /// Live ranges (offset, length), sorted.
    live: Vec<(usize, usize)>,
    /// Entries mapping each frame of the heap (by physical page number), the zero frame aside.
    count: Vec<u32>,
}

static mut STATE: Option<State> = None;
static LOCK: AtomicBool = AtomicBool::new(false);
/// Changes that removed rights so far.
static EPOCH: AtomicU64 = AtomicU64::new(0);
/// Per processor: `EPOCH` at its last full flush of translations.
static FLUSHED: [AtomicU64; smp::MAX_CPUS] = [const { AtomicU64::new(0) }; smp::MAX_CPUS];
/// Frames mapped now, and at most (statistics).
static FRAMES: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);
/// Bytes reserved now (statistics).
static RESERVED: AtomicUsize = AtomicUsize::new(0);
/// Pages shared by copies, frames copied at a write (statistics).
static SHARED: AtomicUsize = AtomicUsize::new(0);
static COPIED: AtomicUsize = AtomicUsize::new(0);
/// Page faults in the region (statistics).
static FAULTS: AtomicUsize = AtomicUsize::new(0);

fn with<R>(f: impl FnOnce(&mut State) -> R) -> R {
    // not preempted while it holds the lock (smp.rs)
    crate::smp::hold(true);
    while LOCK
        .compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed)
        .is_err()
    {
        core::hint::spin_loop();
    }
    // SAFETY: under the lock; set by `init` before any use
    let r = f(unsafe { (*core::ptr::addr_of_mut!(STATE)).as_mut().expect("vmem::init") });
    LOCK.store(false, Ordering::Release);
    crate::smp::hold(false);
    r
}

fn frame() -> u64 {
    // SAFETY: a non-zero size
    unsafe { alloc_zeroed(Layout::from_size_align(PAGE, PAGE).unwrap()) as u64 }
}

fn invlpg(va: usize) {
    // SAFETY: invalidates one translation
    unsafe { core::arch::asm!("invlpg [{}]", in(reg) va, options(nostack, preserves_flags)) };
}

fn reload_cr3() {
    // SAFETY: reloads the same page-table root: every non-global translation is dropped
    unsafe {
        let cr3: u64;
        core::arch::asm!("mov {}, cr3", out(reg) cr3, options(nomem, nostack, preserves_flags));
        core::arch::asm!("mov cr3, {}", in(reg) cr3, options(nostack, preserves_flags));
    }
}

/// Sets the region up (after `exec::init`, which enables NX). `nx`: the processor has NX;
/// `ram_end`: the end of the memory the heap manages (frames are counted below it).
pub fn init(nx: bool, ram_end: usize) {
    let cr3: u64;
    // SAFETY: reads the page-table root
    unsafe { core::arch::asm!("mov {}, cr3", out(reg) cr3, options(nomem, nostack, preserves_flags)) };
    // SAFETY: the boot PML4, identity-mapped
    let pdpt = unsafe { *((cr3 & ADDR) as *const u64) } & ADDR;
    let zero = frame();
    assert!(zero != 0, "vmem: no memory for the zero frame");
    // SAFETY: before any use, one processor
    unsafe {
        *core::ptr::addr_of_mut!(STATE) = Some(State {
            pdpt,
            nx: if nx { NX } else { 0 },
            zero,
            next: 0,
            free: Vec::new(),
            live: Vec::new(),
            count: alloc::vec![0; ram_end.div_ceil(PAGE)],
        })
    };
}

/// The page table entry of the page at offset `off` of the region; with `make`, its directory and
/// table are made when missing (null if the memory is full); without, null when missing.
fn pte(s: &State, off: usize, make: bool) -> *mut u64 {
    let va = BASE + off;
    let pdpt = s.pdpt as *mut u64;
    // SAFETY: the boot PDPT and the region's directories and tables, identity-mapped; the
    // directory entries are shared by every processor through the boot PML4
    unsafe {
        let d = pdpt.add(va >> 30);
        if *d & P == 0 {
            if !make {
                return core::ptr::null_mut();
            }
            let f = frame();
            if f == 0 {
                return core::ptr::null_mut();
            }
            *d = f | P | W;
        }
        let e = ((*d & ADDR) as *mut u64).add((va >> 21) & 511);
        if *e & P == 0 {
            if !make {
                return core::ptr::null_mut();
            }
            let f = frame();
            if f == 0 {
                return core::ptr::null_mut();
            }
            *e = f | P | W;
        }
        ((*e & ADDR) as *mut u64).add((va >> 12) & 511)
    }
}

/// The smallest flush epoch of the running processors (`except` aside).
fn flushed_by_all(except: Option<usize>) -> u64 {
    (0..smp::online())
        .filter(|&i| Some(i) != except)
        .map(|i| FLUSHED[i].load(Ordering::Acquire))
        .min()
        .unwrap_or(u64::MAX)
}

/// Drops this processor's translations if rights were removed since its last flush. Cheap when
/// nothing changed (one load): called at each timer tick and wake-up interrupt.
/// Faults that moved a present page to another frame (the zero page or a shared one to a page
/// of its own), and per processor the count it last flushed for (`enter`).
static MOVED: AtomicU64 = AtomicU64::new(0);
static MOVED_SEEN: [AtomicU64; smp::MAX_CPUS] = [const { AtomicU64::new(0) }; smp::MAX_CPUS];

/// A VM's slice starts on this processor (`vm::sys::MemoryHooks::enter`). A fault moves a page
/// to a new frame on the faulting processor only (`invlpg`); a processor where the VM ran before
/// may still translate that page to the old frame (the zero page, or a frame the other side of a
/// copy now writes in place). The VMs of the thread pool go from processor to processor between
/// slices: each slice drops the old translations here if a page moved since this processor last
/// did (one counter for all VMs: a flush of the whole TLB, rare once the VMs are warm).
pub fn enter() {
    let m = MOVED.load(Ordering::Acquire);
    let me = smp::cpu_index();
    if MOVED_SEEN[me].load(Ordering::Relaxed) != m {
        reload_cr3();
        MOVED_SEEN[me].store(m, Ordering::Relaxed);
    }
}

pub fn flush_point() {
    let e = EPOCH.load(Ordering::Acquire);
    let me = smp::cpu_index();
    if FLUSHED[me].load(Ordering::Relaxed) < e {
        reload_cr3();
        FLUSHED[me].store(e, Ordering::Release);
    }
}

/// Waits until every other processor flushed up to `epoch` (they are sent the wake-up interrupt;
/// their timer would do it within a millisecond anyway). Never under the lock: a processor in the
/// page-fault handler waits for it with interrupts off.
fn shootdown(epoch: u64) {
    flush_point();
    if smp::online() < 2 {
        return;
    }
    smp::wake_others();
    let me = smp::cpu_index();
    let end = crate::cpu::monotonic_ns() + 2_000_000_000;
    while flushed_by_all(Some(me)) < epoch {
        assert!(crate::cpu::monotonic_ns() < end, "vmem: a processor did not flush its translations");
        core::hint::spin_loop();
    }
}

/// A free range of `len` bytes (offset), made live: a released one every processor has flushed
/// since, the smallest that fits; else fresh addresses.
fn take_range(s: &mut State, len: usize) -> Option<usize> {
    let safe = flushed_by_all(None);
    let reuse = (0..s.free.len())
        .filter(|&i| s.free[i].epoch <= safe && s.free[i].len >= len)
        .min_by_key(|&i| s.free[i].len);
    let start = match reuse {
        Some(i) => {
            let q = &mut s.free[i];
            let start = q.start;
            if q.len == len {
                s.free.swap_remove(i);
            } else {
                q.start += len;
                q.len -= len;
            }
            start
        }
        None if s.next + len <= SIZE => {
            s.next += len;
            s.next - len
        }
        None => return None,
    };
    // its entries are empty: fresh, or cleared at its release
    let at = s.live.partition_point(|&(a, _)| a < start);
    s.live.insert(at, (start, len));
    RESERVED.fetch_add(len, Ordering::Relaxed);
    Some(start)
}

/// Whether the page at offset `off` is in a live range.
fn is_live(s: &State, off: usize) -> bool {
    let at = s.live.partition_point(|&(a, _)| a <= off);
    at > 0 && off < s.live[at - 1].0 + s.live[at - 1].1
}

/// Ends the live range starting at `start`.
fn end_range(s: &mut State, start: usize) {
    if let Ok(at) = s.live.binary_search_by_key(&start, |&(a, _)| a) {
        s.live.remove(at);
    }
}

/// `n` bytes reading as zero, pages taken when written; null when the region or the memory is
/// full. `vm::sys::MemoryHooks::reserve`.
pub fn reserve(n: usize) -> *mut u8 {
    if n == 0 || n > SIZE {
        return core::ptr::null_mut();
    }
    flush_point();
    with(|s| take_range(s, n.next_multiple_of(CHUNK))).map_or(core::ptr::null_mut(), |start| (BASE + start) as *mut u8)
}

/// One entry less maps the frame of `v` (a present entry): freed at the last one.
fn unref(s: &mut State, v: u64) {
    let f = v & ADDR;
    if f == s.zero {
        return;
    }
    let c = &mut s.count[f as usize / PAGE];
    *c -= 1;
    if *c == 0 {
        // SAFETY: a frame of the heap that no entry maps any more
        unsafe { dealloc(f as *mut u8, Layout::from_size_align(PAGE, PAGE).unwrap()) };
        FRAMES.fetch_sub(1, Ordering::Relaxed);
    }
}

/// A new frame of a VM page, counted.
fn take_frame(s: &mut State) -> u64 {
    let f = frame();
    if f != 0 {
        s.count[f as usize / PAGE] = 1;
        let now = FRAMES.fetch_add(1, Ordering::Relaxed) + 1;
        PEAK.fetch_max(now, Ordering::Relaxed);
    }
    f
}

/// Clears the entries of `[start, start + len)` (whole chunks) and drops their frames.
fn clear(s: &mut State, start: usize, len: usize) {
    for chunk in (start..start + len).step_by(CHUNK) {
        let first = pte(s, chunk, false);
        if first.is_null() {
            continue;
        }
        for k in 0..CHUNK / PAGE {
            // SAFETY: an entry of the chunk's table; nothing uses the range any more
            let v = unsafe { core::ptr::replace(first.add(k), 0) };
            if v & P != 0 {
                invlpg(BASE + chunk + k * PAGE);
                unref(s, v);
            }
        }
    }
}

/// Gives back what `reserve` or `copy` gave (`n`: the size asked). `vm::sys::MemoryHooks::release`.
pub fn release(p: *mut u8, n: usize) {
    let len = n.next_multiple_of(CHUNK);
    let start = p as usize - BASE;
    with(|s| {
        end_range(s, start);
        clear(s, start, len);
        let epoch = EPOCH.fetch_add(1, Ordering::AcqRel) + 1;
        s.free.push(Quarantined { start, len, epoch });
    });
    RESERVED.fetch_sub(len, Ordering::Relaxed);
    flush_point();
}

/// A copy of the `n` bytes at `p` whose bytes from `len` on are zero, sharing the written pages
/// until either side writes; null when the region or the memory is full.
/// `vm::sys::MemoryHooks::copy`.
pub fn copy(p: *mut u8, n: usize, len: usize) -> *mut u8 {
    let size = n.next_multiple_of(CHUNK);
    let src = p as usize - BASE;
    let len = len.min(n);
    flush_point();
    let r = with(|s| {
        let dst = take_range(s, size)?;
        // out of memory for a table or a frame: the copy goes back, its frames dropped
        let fail = |s: &mut State| {
            end_range(s, dst);
            clear(s, dst, size);
            s.free.push(Quarantined {
                start: dst,
                len: size,
                epoch: 0,
            });
            None
        };
        let mut downgraded = false;
        let full = len / PAGE * PAGE;
        for chunk in (0..full).step_by(CHUNK) {
            let first = pte(s, src + chunk, false);
            if first.is_null() {
                continue;
            }
            for k in 0..((full - chunk) / PAGE).min(CHUNK / PAGE) {
                // SAFETY: an entry of the source's table (a live range), under the lock
                let se = unsafe { first.add(k) };
                let v = unsafe { *se };
                if v & P == 0 {
                    continue;
                }
                let off = chunk + k * PAGE;
                let de = pte(s, dst + off, true);
                if de.is_null() {
                    return fail(s);
                }
                let f = v & ADDR;
                let shared = if f == s.zero {
                    v
                } else {
                    s.count[f as usize / PAGE] += 1;
                    SHARED.fetch_add(1, Ordering::Relaxed);
                    (v & !W) | COW
                };
                if shared != v {
                    // SAFETY: as above; the source's other translations are flushed before it
                    // returns
                    unsafe { *se = shared };
                    invlpg(BASE + src + off);
                    downgraded |= v & W != 0;
                }
                // SAFETY: an entry of the copy's range
                unsafe { *de = shared };
            }
        }
        // the page holding `len`: its bytes before `len` in a frame of its own, the rest zero
        let tail = len - full;
        if tail > 0 {
            let de = pte(s, dst + full, true);
            let f = if de.is_null() { 0 } else { take_frame(s) };
            if f == 0 {
                return fail(s);
            }
            let se = pte(s, src + full, false);
            // SAFETY: entries of the two ranges; the source frame is read through the identity map
            unsafe {
                if !se.is_null() && *se & P != 0 {
                    core::ptr::copy_nonoverlapping((*se & ADDR) as *const u8, f as *mut u8, tail);
                }
                *de = f | P | W | s.nx;
            }
        }
        let epoch = if downgraded { EPOCH.fetch_add(1, Ordering::AcqRel) + 1 } else { 0 };
        Some((dst, epoch))
    });
    let Some((dst, epoch)) = r else {
        return core::ptr::null_mut();
    };
    if epoch > 0 {
        shootdown(epoch);
    }
    (BASE + dst) as *mut u8
}

/// Sets the bytes `[p, p + n)` of a live range to zero without touching the pages never written
/// (they read as zero already): a private page is cleared through the identity map, a page shared
/// by copies is written through `p` (its fault gives it a frame of its own). A VM clears its whole
/// heap reservation at start (`Memory::zero_cells`): reading it took 196 000 faults for its 768 MiB.
/// `vm::sys::MemoryHooks::zero`.
pub fn zero(p: *mut u8, n: usize) {
    let start = p as usize - BASE;
    let end = start + n;
    let shared = with(|s| {
        let mut shared = Vec::new();
        let mut off = start;
        while off < end {
            let first = pte(s, off & !(CHUNK - 1), false);
            if first.is_null() {
                off = (off & !(CHUNK - 1)) + CHUNK;
                continue;
            }
            let page = off & !(PAGE - 1);
            let stop = (page + PAGE).min(end);
            // SAFETY: an entry of the chunk's table, under the lock
            let v = unsafe { *first.add((page % CHUNK) / PAGE) };
            if v & P != 0 && v & ADDR != s.zero {
                if v & W != 0 {
                    // SAFETY: the page's own frame, identity-mapped
                    unsafe { core::ptr::write_bytes(((v & ADDR) as usize + off - page) as *mut u8, 0, stop - off) };
                } else {
                    shared.push((off, stop - off));
                }
            }
            off = stop;
        }
        shared
    });
    for (off, len) in shared {
        // SAFETY: bytes of the live range; the write faults and the page gets its own frame
        unsafe { core::ptr::write_bytes((BASE + off) as *mut u8, 0, len) };
    }
}

/// The page-fault handler's part: true if `addr` is a page of a live reservation, now mapped
/// (`write`: the access was a write).
pub fn fault(addr: u64, write: bool) -> bool {
    let a = addr as usize;
    if !(BASE..BASE + SIZE).contains(&a) {
        return false;
    }
    let off = (a - BASE) & !(PAGE - 1);
    FAULTS.fetch_add(1, Ordering::Relaxed);
    with(|s| {
        if !is_live(s, off) {
            return false;
        }
        let e = pte(s, off, true);
        if e.is_null() {
            crate::println!("\r\nst-os: out of memory for a page table of a VM");
            return false;
        }
        // SAFETY: an entry of the region's tables, under the lock
        let v = unsafe { *e };
        // mapped meanwhile by another processor, or a stale translation here
        if v & P != 0 && (!write || v & W != 0) {
            invlpg(BASE + off);
            return true;
        }
        let new = if !write {
            s.zero | P | s.nx
        } else if v & COW != 0 && s.count[(v & ADDR) as usize / PAGE] == 1 {
            // the other sides let it go: this one owns it
            (v & ADDR) | P | W | s.nx
        } else {
            let f = take_frame(s);
            if f == 0 {
                crate::println!("\r\nst-os: out of memory for a page of a VM ({} MiB written)", stats().0);
                return false;
            }
            if v & COW != 0 {
                // SAFETY: both frames are identity-mapped; the shared one is only read
                unsafe { core::ptr::copy_nonoverlapping((v & ADDR) as *const u8, f as *mut u8, PAGE) };
                unref(s, v);
                COPIED.fetch_add(1, Ordering::Relaxed);
            }
            f | P | W | s.nx
        };
        if v & P != 0 && (v & ADDR) != (new & ADDR) {
            // other processors may keep the old frame's translation (`enter`)
            MOVED.fetch_add(1, Ordering::AcqRel);
        }
        // SAFETY: as above
        unsafe { *e = new };
        invlpg(BASE + off);
        true
    })
}

/// (MiB of frames now, at most, MiB reserved now, pages shared by copies, frames copied at a
/// write, page faults), for the console.
pub fn stats() -> (usize, usize, usize, usize, usize, usize) {
    (
        (FRAMES.load(Ordering::Relaxed) * PAGE) >> 20,
        (PEAK.load(Ordering::Relaxed) * PAGE) >> 20,
        RESERVED.load(Ordering::Relaxed) >> 20,
        SHARED.load(Ordering::Relaxed),
        COPIED.load(Ordering::Relaxed),
        FAULTS.load(Ordering::Relaxed),
    )
}
