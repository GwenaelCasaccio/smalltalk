//! Executable memory for the VM's JIT (epic #81, step 7): pages mapped by the kernel itself in a
//! region of their own, written then sealed (W^X), and the processor set up for the code
//! Cranelift produces.
//!
//! - **Region.** 64 GiB of virtual addresses at `BASE` (256 GiB, above the identity map of the
//!   first 4 GiB), entries 256-319 of the boot PDPT, 4 KiB pages; a page directory per GiB and a
//!   page table per 2 MiB, made when first used. Each page of code has a frame of its own from the
//!   heap (identity-mapped there, never executable there: see `init`).
//! - **Addresses never reused.** A freed page's frame goes back to the heap, but its virtual
//!   address is never given again: another processor may still hold its translation (no TLB
//!   shootdown is needed, since nothing jumps to freed code). 64 GiB is far more code than a run
//!   compiles.
//! - **W^X.** `alloc` maps the pages writable and not executable, `seal` makes them read-only and
//!   executable (one `invlpg` per page), `free` unmaps them and gives the frames back. `CR0.WP`
//!   makes the kernel itself respect read-only pages.
//! - **No execution of data.** With `EFER.NXE` (when the processor has NX), every 2 MiB page of the
//!   identity map above the kernel's image is marked not executable: the heap, the VM's memory,
//!   the modules, the devices. Only the kernel's code and the sealed pages of this region run.
//! - **SSE.** The kernel is built without SSE (soft float), but Cranelift's code uses SSE2 for the
//!   VM's floats: `CR4.OSFXSR`/`OSXMMEXCPT` are set and `CR0.EM` cleared. Nothing else uses the XMM
//!   registers, and Cranelift's calls save them, so interrupts need not. AVX is left off (it needs
//!   `XSAVE`): `vm::vm::jit` does not ask for it without an operating system.

use alloc::alloc::{Layout, alloc_zeroed, dealloc};
use core::sync::atomic::{AtomicBool, Ordering};

const PAGE: usize = 4096;
/// Start of the region (virtual).
const BASE: usize = 256 << 30;
/// Pages in the region (64 GiB).
const PAGES: usize = (64 << 30) / PAGE;

const P: u64 = 1;
const W: u64 = 2;
const PS: u64 = 1 << 7;
const NX: u64 = 1 << 63;
const ADDR: u64 = 0x000f_ffff_ffff_f000;

struct State {
    /// The boot PDPT (identity-mapped): its entries 256-319 are the region's directories.
    pdpt: u64,
    /// Next page of the region never given.
    next: usize,
    nx: u64,
    /// Pages mapped now (statistics).
    mapped: usize,
}

static mut STATE: Option<State> = None;
/// Several processors compile: one at a time here.
static LOCK: AtomicBool = AtomicBool::new(false);

/// The state, under the lock (never from an interrupt handler; set by `init` before any use).
fn with<R>(f: impl FnOnce(&mut State) -> R) -> R {
    // not preempted while it holds the lock (smp.rs)
    crate::smp::hold(true);
    while LOCK
        .compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed)
        .is_err()
    {
        core::hint::spin_loop();
    }
    // SAFETY: under the lock
    let r = f(unsafe { (*core::ptr::addr_of_mut!(STATE)).as_mut().expect("exec::init") });
    LOCK.store(false, Ordering::Release);
    crate::smp::hold(false);
    r
}

fn cpuid(leaf: u32) -> (u32, u32, u32, u32) {
    #[allow(unused_unsafe)]
    // SAFETY: `cpuid` exists on every x86_64 processor
    let r = unsafe { core::arch::x86_64::__cpuid(leaf) };
    (r.eax, r.ebx, r.ecx, r.edx)
}

fn page_alloc() -> *mut u64 {
    // SAFETY: a non-zero size
    let p = unsafe { alloc_zeroed(Layout::from_size_align(PAGE, PAGE).unwrap()) } as *mut u64;
    assert!(!p.is_null(), "exec: out of memory for page tables");
    p
}

fn invlpg(va: usize) {
    // SAFETY: invalidates one translation
    unsafe { core::arch::asm!("invlpg [{}]", in(reg) va, options(nostack, preserves_flags)) };
}

/// Sets the processor up (SSE, NX, write protection), marks the identity map above `image_end` not
/// executable, adds the region to the page tables. True if the processor has NX.
pub fn init(image_end: usize) -> bool {
    let nx = cpuid(0x8000_0000).0 >= 0x8000_0001 && cpuid(0x8000_0001).3 & (1 << 20) != 0;
    // SAFETY: control registers of this processor; the bits set keep the running code valid
    unsafe {
        let mut cr0: u64;
        core::arch::asm!("mov {}, cr0", out(reg) cr0, options(nomem, nostack, preserves_flags));
        // MP, not EM (SSE instructions run), WP (read-only pages hold for the kernel too)
        cr0 = (cr0 | (1 << 1) | (1 << 16)) & !(1 << 2);
        core::arch::asm!("mov cr0, {}", in(reg) cr0, options(nostack, preserves_flags));
        let mut cr4: u64;
        core::arch::asm!("mov {}, cr4", out(reg) cr4, options(nomem, nostack, preserves_flags));
        cr4 |= (1 << 9) | (1 << 10);
        core::arch::asm!("mov cr4, {}", in(reg) cr4, options(nostack, preserves_flags));
        if nx {
            let (lo, hi): (u32, u32);
            core::arch::asm!("rdmsr", in("ecx") 0xC000_0080u32, out("eax") lo, out("edx") hi, options(nomem, nostack));
            let lo = lo | (1 << 11);
            core::arch::asm!("wrmsr", in("ecx") 0xC000_0080u32, in("eax") lo, in("edx") hi, options(nostack));
        }
    }
    let cr3: u64;
    // SAFETY: reads the page-table root
    unsafe { core::arch::asm!("mov {}, cr3", out(reg) cr3, options(nomem, nostack, preserves_flags)) };
    let pml4 = (cr3 & ADDR) as *mut u64;
    // SAFETY: the boot page tables (boot.rs), identity-mapped, changed by this processor only
    unsafe {
        let pdpt = (*pml4 & ADDR) as *mut u64;
        if nx {
            // the identity map: 4 page directories of 512 pages of 2 MiB
            let first = image_end.next_multiple_of(2 << 20) >> 21;
            for i in 0..4 {
                let pd = (*pdpt.add(i) & ADDR) as *mut u64;
                for j in 0..512 {
                    if i * 512 + j >= first && *pd.add(j) & (P | PS) == P | PS {
                        *pd.add(j) |= NX;
                    }
                }
            }
        }
        // every translation changed: reload CR3
        core::arch::asm!("mov cr3, {}", in(reg) cr3, options(nostack, preserves_flags));
        *core::ptr::addr_of_mut!(STATE) = Some(State {
            pdpt: pdpt as u64,
            next: 0,
            nx: if nx { NX } else { 0 },
            mapped: 0,
        });
    }
    nx
}

/// Entry of the page table for page `i` of the region (its directory and table made when first
/// needed; the directory entry is shared by every processor through the boot PML4).
fn pte(s: &mut State, i: usize) -> *mut u64 {
    let pdpt = s.pdpt as *mut u64;
    // SAFETY: the boot PDPT and the region's directories and tables, identity-mapped
    unsafe {
        let d = pdpt.add((BASE >> 30) + i / (512 * 512));
        if *d & P == 0 {
            *d = page_alloc() as u64 | P | W;
        }
        let e = ((*d & ADDR) as *mut u64).add(i / 512 % 512);
        if *e & P == 0 {
            *e = page_alloc() as u64 | P | W;
        }
        ((*e & ADDR) as *mut u64).add(i % 512)
    }
}

/// `len` bytes (a multiple of the page) writable, not executable; null when the region or the
/// memory is full.
pub fn alloc(len: usize) -> *mut u8 {
    let n = len.div_ceil(PAGE);
    with(|s| {
        if n == 0 || s.next + n > PAGES {
            return core::ptr::null_mut();
        }
        let first = s.next;
        for i in first..first + n {
            // SAFETY: a non-zero size
            let frame = unsafe { alloc_zeroed(Layout::from_size_align(PAGE, PAGE).unwrap()) };
            if frame.is_null() {
                unmap(s, first, i - first);
                return core::ptr::null_mut();
            }
            let e = pte(s, i);
            // SAFETY: an entry of the region's tables; the page was never mapped
            unsafe { *e = frame as u64 | P | W | s.nx };
        }
        s.next = first + n;
        s.mapped += n;
        (BASE + first * PAGE) as *mut u8
    })
}

/// The pages of `alloc` become executable and read-only.
pub fn seal(p: *mut u8, len: usize) -> bool {
    with(|s| {
        let first = (p as usize - BASE) / PAGE;
        for i in first..first + len.div_ceil(PAGE) {
            let e = pte(s, i);
            // SAFETY: an entry of the region's tables, mapped by `alloc`
            unsafe { *e = (*e & ADDR) | P };
            invlpg(BASE + i * PAGE);
        }
        true
    })
}

/// Unmaps `n` pages from page `first` and gives their frames back (their addresses stay unused).
fn unmap(s: &mut State, first: usize, n: usize) {
    for i in first..first + n {
        let e = pte(s, i);
        // SAFETY: an entry of the region's tables, mapped by `alloc`; no code runs there any more
        unsafe {
            let frame = (*e & ADDR) as *mut u8;
            *e = 0;
            invlpg(BASE + i * PAGE);
            dealloc(frame, Layout::from_size_align(PAGE, PAGE).unwrap());
        }
    }
}

/// Unmaps the pages of `alloc` and gives their frames back.
pub fn free(p: *mut u8, len: usize) {
    with(|s| {
        let n = len.div_ceil(PAGE);
        unmap(s, (p as usize - BASE) / PAGE, n);
        s.mapped -= n;
    })
}

/// Pages of code mapped now.
pub fn mapped_pages() -> usize {
    with(|s| s.mapped)
}
