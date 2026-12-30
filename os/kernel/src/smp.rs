//! Several processors (epic #81, step 8): the other processors started, each running kernel
//! threads, on which the VM's thread pool runs its child VMs.
//!
//! - **Discovery**: the processors of the ACPI MADT (`APIC` table, found through the RSDP in the
//!   BIOS areas). No RSDP (some UEFI firmware under GRUB) or `nosmp`: one processor, as before.
//! - **Start**: the local APIC of the first processor (`BSP`) sends INIT, then two STARTUP IPIs, to
//!   each other one (`AP`), which runs a trampoline copied to `TRAMPOLINE` (real mode, protected
//!   mode, long mode on the boot page tables) and enters `ap_main` on a stack of its own, one AP
//!   at a time.
//! - **Per processor**: `GS` holds the address of its `Cpu` (its number first); the interrupt table
//!   is shared; an AP's local APIC timer interrupts it every millisecond (vector `WAKE`), only to end
//!   its `hlt`; the BSP keeps the 8259 controllers, the PIT and every device interrupt.
//! - **Kernel threads**: `spawn` (the VM's `sys::spawn_thread`) puts a thread on the AP that has the
//!   fewest and wakes it by an IPI. An AP switches threads when one sleeps (`sleep`: a condition
//!   wait, the pool's monitor) or ends, and preempts one that ran `SLICE` while another is ready
//!   (`preempt`, at the AP's timer tick), unless it holds a lock (`hold`: the core's `Mutex`, the
//!   heap's, `vmem`'s and `exec`'s locks), so a thread never spins on a lock held by a thread of
//!   its own processor. A preempted thread's SSE and x87 state is saved (`fxsave`): the JIT's code
//!   keeps floats in XMM registers. Each thread has a 1 MiB stack and a number that is never reused
//!   (`vm::sys::ThreadHooks::current`, for `thread_local!`). The BSP runs no such thread: it is
//!   the VM's, and the devices'.

use alloc::boxed::Box;
use alloc::collections::VecDeque;
use alloc::vec::Vec;
use core::cell::UnsafeCell;
use core::sync::atomic::{AtomicBool, AtomicPtr, AtomicU64, AtomicUsize, Ordering};
use vm::sys::Mutex;

use crate::cpu;

/// Processors at most.
pub const MAX_CPUS: usize = 32;
/// Where the trampoline is copied (below 1 MiB; QEMU's Multiboot information is at 0x9000).
pub const TRAMPOLINE: usize = 0x8000;
/// Vector of the AP timer and of the wake-up IPI.
pub const WAKE: u8 = 48;
/// Vector of the local APIC's spurious interrupts.
pub const SPURIOUS: u8 = 255;
const STACK: usize = 1 << 20;
/// A thread runs this long (ns) before another ready thread of its processor takes its turn.
const SLICE: u64 = 10_000_000;

/// The `fxsave` area of a preempted thread (SSE and x87 registers).
#[repr(C, align(16))]
struct Fx([u8; 512]);

/// A kernel thread.
struct Thread {
    id: u64,
    /// Saved stack pointer while it does not run.
    rsp: u64,
    _stack: Vec<u8>,
    entry: Option<Box<dyn FnOnce() + Send>>,
    /// Monotonic ns before which it does not run again.
    wake_at: u64,
    /// Monotonic ns at which it last started to run.
    since: u64,
    /// Its registers while preempted.
    fx: Box<Fx>,
    done: bool,
}

/// One processor. `index` first: `cpu_index` reads it at `gs:[0]`.
#[repr(C)]
pub struct Cpu {
    index: usize,
    apic_id: AtomicUsize,
    alive: AtomicBool,
    /// Threads ready or sleeping (not the running one).
    queue: Mutex<VecDeque<Box<Thread>>>,
    /// Threads of this processor (statistics, placement).
    threads: AtomicUsize,
    /// The running thread (null in the scheduler).
    current: AtomicPtr<Thread>,
    /// Stack pointer of the scheduler while a thread runs.
    sched_rsp: UnsafeCell<u64>,
    /// Threads run, switches (statistics).
    switches: AtomicU64,
    /// Preemptions (statistics).
    preemptions: AtomicU64,
    /// Locks held on this processor now (`hold`): no preemption meanwhile.
    held: AtomicU64,
}

// SAFETY: `sched_rsp` is touched only by its own processor; the rest is atomic or locked
unsafe impl Sync for Cpu {}

#[allow(clippy::declare_interior_mutable_const)]
const CPU: Cpu = Cpu {
    index: 0,
    apic_id: AtomicUsize::new(0),
    alive: AtomicBool::new(false),
    queue: Mutex::new(VecDeque::new()),
    threads: AtomicUsize::new(0),
    current: AtomicPtr::new(core::ptr::null_mut()),
    sched_rsp: UnsafeCell::new(0),
    switches: AtomicU64::new(0),
    preemptions: AtomicU64::new(0),
    held: AtomicU64::new(0),
};

static mut CPUS: [Cpu; MAX_CPUS] = [CPU; MAX_CPUS];
/// Processors running (the BSP included).
static ONLINE: AtomicUsize = AtomicUsize::new(1);
/// `GS` is set on the BSP: `cpu_index` may read it.
static READY: AtomicBool = AtomicBool::new(false);
static LAPIC: AtomicU64 = AtomicU64::new(0);
/// Local APIC timer counts per millisecond (divided by 16).
static TIMER_PER_MS: AtomicU64 = AtomicU64::new(0);
static NEXT_THREAD: AtomicU64 = AtomicU64::new(1);

fn cpus() -> &'static [Cpu; MAX_CPUS] {
    // SAFETY: changed only before the APs start (their `index`), then read
    unsafe { &*core::ptr::addr_of!(CPUS) }
}

/// This processor's number (0: the BSP).
pub fn cpu_index() -> usize {
    if !READY.load(Ordering::Acquire) {
        return 0;
    }
    let i: usize;
    // SAFETY: GS points to this processor's `Cpu`, whose first field is its number
    unsafe { core::arch::asm!("mov {}, gs:[0]", out(reg) i, options(nostack, readonly, preserves_flags)) };
    i
}

fn this() -> &'static Cpu {
    &cpus()[cpu_index()]
}

/// Processors running.
pub fn online() -> usize {
    ONLINE.load(Ordering::Acquire)
}

fn lapic_read(reg: usize) -> u32 {
    // SAFETY: the local APIC's registers, identity-mapped
    unsafe { core::ptr::read_volatile((LAPIC.load(Ordering::Relaxed) as usize + reg) as *const u32) }
}

fn lapic_write(reg: usize, v: u32) {
    // SAFETY: the local APIC's registers, identity-mapped
    unsafe { core::ptr::write_volatile((LAPIC.load(Ordering::Relaxed) as usize + reg) as *mut u32, v) }
}

/// End of the local APIC's interrupt (vector `WAKE`).
pub fn eoi() {
    lapic_write(0xB0, 0);
}

fn set_gs(c: &Cpu) {
    let v = c as *const Cpu as u64;
    // SAFETY: IA32_GS_BASE; nothing else uses GS
    unsafe { core::arch::asm!("wrmsr", in("ecx") 0xC000_0101u32, in("eax") v as u32, in("edx") (v >> 32) as u32, options(nostack)) };
}

/// Sends an IPI (`icr`: delivery mode and vector) to the local APIC `apic`; waits for its delivery.
fn ipi(apic: usize, icr: u32) {
    lapic_write(0x310, (apic as u32) << 24);
    lapic_write(0x300, icr);
    for _ in 0..1_000_000 {
        if lapic_read(0x300) & (1 << 12) == 0 {
            break;
        }
        core::hint::spin_loop();
    }
}

fn busy_wait_us(us: u64) {
    let end = cpu::monotonic_ns() + us * 1000;
    while cpu::monotonic_ns() < end {
        core::hint::spin_loop();
    }
}

// --- ACPI: the processors of the MADT

fn checksum_ok(p: usize, len: usize) -> bool {
    // SAFETY: firmware tables, identity-mapped below 4 GiB
    let b = unsafe { core::slice::from_raw_parts(p as *const u8, len) };
    b.iter().fold(0u8, |a, &x| a.wrapping_add(x)) == 0
}

fn find_rsdp() -> Option<usize> {
    // SAFETY: the BIOS data area, identity-mapped
    let ebda = (unsafe { core::ptr::read_volatile(0x40E as *const u16) } as usize) << 4;
    let areas = [(ebda, ebda + 1024), (0xE0000, 0x100000)];
    for (start, end) in areas {
        if start == 0 {
            continue;
        }
        let mut p = start;
        while p + 20 <= end {
            // SAFETY: memory of the BIOS areas
            if unsafe { core::slice::from_raw_parts(p as *const u8, 8) } == b"RSD PTR " && checksum_ok(p, 20) {
                return Some(p);
            }
            p += 16;
        }
    }
    None
}

/// The local APIC address, the APIC ids of the enabled processors (the MADT's order), the first
/// I/O APIC and the overrides of the ISA interrupt lines.
fn madt() -> Option<(u64, Vec<usize>, crate::ioapic::Info)> {
    let rsdp = find_rsdp()?;
    let rd32 = |a: usize| -> u32 {
        // SAFETY: firmware tables, identity-mapped below 4 GiB
        unsafe { core::ptr::read_unaligned(a as *const u32) }
    };
    let rd64 = |a: usize| -> u64 {
        // SAFETY: as above
        unsafe { core::ptr::read_unaligned(a as *const u64) }
    };
    // SAFETY: the RSDP's revision byte
    let rev = unsafe { core::ptr::read_volatile((rsdp + 15) as *const u8) };
    let (root, wide) = if rev >= 2 && rd64(rsdp + 24) != 0 && rd64(rsdp + 24) < 1 << 32 {
        (rd64(rsdp + 24) as usize, true)
    } else {
        (rd32(rsdp + 16) as usize, false)
    };
    let len = rd32(root + 4) as usize;
    if !(36..1 << 16).contains(&len) || !checksum_ok(root, len) {
        return None;
    }
    let step = if wide { 8 } else { 4 };
    let mut e = root + 36;
    while e + step <= root + len {
        let t = if wide { rd64(e) } else { u64::from(rd32(e)) } as usize;
        e += step;
        if t == 0 || t >= 1 << 32 {
            continue;
        }
        // SAFETY: a table of the root
        if unsafe { core::slice::from_raw_parts(t as *const u8, 4) } != b"APIC" {
            continue;
        }
        let tl = rd32(t + 4) as usize;
        if !(44..1 << 16).contains(&tl) || !checksum_ok(t, tl) {
            return None;
        }
        let lapic = u64::from(rd32(t + 36));
        let mut ids = Vec::new();
        let mut io = crate::ioapic::Info {
            ioapic: None,
            overrides: [None; 16],
        };
        let mut p = t + 44;
        while p + 2 <= t + tl {
            // SAFETY: entries of the MADT, bounded by its length
            let (kind, elen) = unsafe { (*(p as *const u8), *((p + 1) as *const u8) as usize) };
            if elen < 2 || p + elen > t + tl {
                break;
            }
            if kind == 0 && elen >= 8 {
                // SAFETY: a processor entry: id at 3, flags at 4
                let (id, flags) = unsafe { (*((p + 3) as *const u8) as usize, rd32(p + 4)) };
                if flags & 1 != 0 && ids.len() < MAX_CPUS {
                    ids.push(id);
                }
            }
            if kind == 1 && elen >= 12 && io.ioapic.is_none() {
                // an I/O APIC: address at 4, first global system interrupt at 8
                io.ioapic = Some((u64::from(rd32(p + 4)), rd32(p + 8)));
            }
            if kind == 2 && elen >= 10 {
                // an interrupt source override: bus at 2 (0: ISA), line at 3, interrupt at 4,
                // flags at 8
                // SAFETY: inside the entry
                let (bus, line, fl) = unsafe {
                    (
                        *((p + 2) as *const u8),
                        *((p + 3) as *const u8),
                        core::ptr::read_unaligned((p + 8) as *const u16),
                    )
                };
                if bus == 0 && line < 16 {
                    io.overrides[line as usize] = Some((rd32(p + 4), fl));
                }
            }
            p += elen;
        }
        return Some((lapic, ids, io));
    }
    None
}

// --- the trampoline: real mode at TRAMPOLINE, then protected mode, then long mode

core::arch::global_asm!(
    r#"
    .section .rodata.ap_trampoline, "a"
    .global ap_tramp_start, ap_tramp_end, ap_tramp_cr3, ap_tramp_efer, ap_tramp_stack, ap_tramp_arg, ap_tramp_entry
    .code16
ap_tramp_start:
    cli
    cld
    xor %ax, %ax
    mov %ax, %ds
    lgdtl (0x8000 + ap_tramp_gdt_ptr - ap_tramp_start)
    mov %cr0, %eax
    or $1, %eax
    mov %eax, %cr0
    ljmpl $0x18, $(0x8000 + ap_tramp_32 - ap_tramp_start)
    .code32
ap_tramp_32:
    mov $0x10, %ax
    mov %ax, %ds
    mov %ax, %es
    mov %ax, %ss
    /* PAE, OSFXSR, OSXMMEXCPT */
    mov %cr4, %eax
    or $0x620, %eax
    mov %eax, %cr4
    mov (0x8000 + ap_tramp_cr3 - ap_tramp_start), %eax
    mov %eax, %cr3
    mov $0xC0000080, %ecx
    rdmsr
    or (0x8000 + ap_tramp_efer - ap_tramp_start), %eax
    wrmsr
    /* paging, write protection, MP; not EM */
    mov %cr0, %eax
    or $0x80010002, %eax
    and $0xFFFFFFFB, %eax
    mov %eax, %cr0
    ljmp $0x08, $(0x8000 + ap_tramp_64 - ap_tramp_start)
    .code64
ap_tramp_64:
    mov $0x10, %ax
    mov %ax, %ds
    mov %ax, %es
    mov %ax, %ss
    xor %ax, %ax
    mov %ax, %fs
    mov %ax, %gs
    mov (0x8000 + ap_tramp_stack - ap_tramp_start), %rsp
    mov (0x8000 + ap_tramp_arg - ap_tramp_start), %rdi
    mov (0x8000 + ap_tramp_entry - ap_tramp_start), %rax
    xor %rbp, %rbp
    call *%rax
1:
    cli
    hlt
    jmp 1b
    .balign 8
    /* the boot GDT's selectors (0x08 64-bit code: the interrupt gates use it; 0x10 data), and a
       32-bit code segment at 0x18 for the way up; the AP keeps this table */
ap_tramp_gdt:
    .quad 0
    .quad 0x00AF9A000000FFFF
    .quad 0x00CF92000000FFFF
    .quad 0x00CF9A000000FFFF
ap_tramp_gdt_ptr:
    .word 31
    .long 0x8000 + ap_tramp_gdt - ap_tramp_start
    .balign 8
ap_tramp_cr3:
    .quad 0
ap_tramp_efer:
    .quad 0
ap_tramp_stack:
    .quad 0
ap_tramp_arg:
    .quad 0
ap_tramp_entry:
    .quad 0
ap_tramp_end:

    .text
    .code64
    /* switch_stack(save: *mut u64, to: u64): callee-saved registers on the stack, its pointer
       saved, the other stack's taken, its registers popped, `ret` to where it left */
    .global switch_stack
switch_stack:
    push %rbp
    push %rbx
    push %r12
    push %r13
    push %r14
    push %r15
    mov %rsp, (%rdi)
    mov %rsi, %rsp
    pop %r15
    pop %r14
    pop %r13
    pop %r12
    pop %rbx
    pop %rbp
    ret
"#,
    options(att_syntax)
);

unsafe extern "C" {
    static ap_tramp_start: u8;
    static ap_tramp_end: u8;
    static ap_tramp_cr3: u8;
    static ap_tramp_efer: u8;
    static ap_tramp_stack: u8;
    static ap_tramp_arg: u8;
    static ap_tramp_entry: u8;
    fn switch_stack(save: *mut u64, to: u64);
}

/// Address of a trampoline field once copied.
fn tramp_field(sym: *const u8) -> *mut u64 {
    (TRAMPOLINE + (sym as usize - core::ptr::addr_of!(ap_tramp_start) as usize)) as *mut u64
}

/// Finds and starts the other processors; true if there are some. Before the VM runs. With
/// `ioapic`, the device interrupts then go through the I/O APIC (`ioapic.rs`).
pub fn init(nx: bool, ioapic: bool) -> bool {
    // the BSP's GS, and the local APIC
    let bsp = &cpus()[0];
    set_gs(bsp);
    READY.store(true, Ordering::Release);
    let Some((lapic, ids, io)) = madt() else {
        crate::println!("st-os: one processor (no ACPI MADT)");
        return false;
    };
    LAPIC.store(lapic, Ordering::Relaxed);
    // software-enabled, spurious vector; LINT0 stays as the firmware left it (the 8259s)
    lapic_write(0xF0, 0x100 | u32::from(SPURIOUS));
    let me = (lapic_read(0x20) >> 24) as usize;
    bsp.apic_id.store(me, Ordering::Relaxed);
    bsp.alive.store(true, Ordering::Release);
    // the AP timer: counts per millisecond at a division by 16
    lapic_write(0x3E0, 0x3);
    lapic_write(0x320, (1 << 16) | u32::from(WAKE));
    lapic_write(0x380, u32::MAX);
    busy_wait_us(10_000);
    let per_ms = (u32::MAX - lapic_read(0x390)) / 10;
    lapic_write(0x380, 0);
    TIMER_PER_MS.store(u64::from(per_ms.max(1)), Ordering::Relaxed);

    // the trampoline below 1 MiB
    // SAFETY: the trampoline's bytes, copied to free low memory (below the kernel, above the BIOS
    // data area; the heap only takes memory above the kernel)
    unsafe {
        let start = core::ptr::addr_of!(ap_tramp_start);
        let len = core::ptr::addr_of!(ap_tramp_end) as usize - start as usize;
        assert!(len < 0x1000);
        core::ptr::copy_nonoverlapping(start, TRAMPOLINE as *mut u8, len);
        let cr3: u64;
        core::arch::asm!("mov {}, cr3", out(reg) cr3, options(nomem, nostack, preserves_flags));
        *tramp_field(core::ptr::addr_of!(ap_tramp_cr3)) = cr3;
        *tramp_field(core::ptr::addr_of!(ap_tramp_efer)) = (1 << 8) | if nx { 1 << 11 } else { 0 };
        *tramp_field(core::ptr::addr_of!(ap_tramp_entry)) = ap_main as *const () as u64;
    }
    let mut n = 1;
    for &id in ids.iter().filter(|&&id| id != me) {
        if n >= MAX_CPUS {
            break;
        }
        // SAFETY: before this AP runs; `index` is read by it only after `alive`
        unsafe { (*core::ptr::addr_of_mut!(CPUS))[n].index = n };
        let c = &cpus()[n];
        c.apic_id.store(id, Ordering::Relaxed);
        let stack = Box::leak(alloc::vec![0u8; 64 * 1024].into_boxed_slice());
        // SAFETY: the fields of the copied trampoline, read by the AP being started only
        unsafe {
            *tramp_field(core::ptr::addr_of!(ap_tramp_stack)) = (stack.as_ptr() as u64 + stack.len() as u64) & !15;
            *tramp_field(core::ptr::addr_of!(ap_tramp_arg)) = n as u64;
        }
        core::sync::atomic::fence(Ordering::SeqCst);
        // INIT, then STARTUP at TRAMPOLINE (vector = page number) twice if needed
        ipi(id, 0x4500);
        busy_wait_us(10_000);
        for _ in 0..2 {
            ipi(id, 0x4600 | (TRAMPOLINE >> 12) as u32);
            let end = cpu::monotonic_ns() + 100_000_000;
            while !c.alive.load(Ordering::Acquire) && cpu::monotonic_ns() < end {
                core::hint::spin_loop();
            }
            if c.alive.load(Ordering::Acquire) {
                break;
            }
        }
        if c.alive.load(Ordering::Acquire) {
            n += 1;
            ONLINE.store(n, Ordering::Release);
        } else {
            crate::println!("st-os: processor with APIC id {id} did not start");
        }
    }
    crate::println!("st-os: {n} processors ({} in the MADT)", ids.len());
    if n > 1 && ioapic && crate::ioapic::init(&io, me as u8) {
        crate::println!(
            "st-os: device interrupts through the I/O APIC (disk and network on processor {})",
            n - 1
        );
    }
    n > 1
}

/// An AP, from the trampoline: its state, then its threads for ever.
extern "C" fn ap_main(index: usize) -> ! {
    let c = &cpus()[index];
    set_gs(c);
    cpu::load_idt();
    lapic_write(0xF0, 0x100 | u32::from(SPURIOUS));
    // the timer: periodic, every millisecond, only to end `hlt`
    lapic_write(0x3E0, 0x3);
    lapic_write(0x320, (1 << 17) | u32::from(WAKE));
    lapic_write(0x380, TIMER_PER_MS.load(Ordering::Relaxed) as u32);
    c.alive.store(true, Ordering::Release);
    loop {
        // the scheduler runs with interrupts off (but in `wait_interrupt`): a timer tick never
        // preempts it, nor a thread in the middle of a switch
        cpu::cli();
        // translations of released VM memory dropped (vmem.rs)
        crate::vmem::flush_point();
        let now = cpu::monotonic_ns();
        let next = {
            let mut q = c.queue.lock().unwrap_or_else(|e| e.into_inner());
            let k = q.iter().position(|t| t.wake_at <= now);
            k.and_then(|k| q.remove(k))
        };
        match next {
            Some(mut t) => {
                t.since = now;
                c.current.store(&mut *t, Ordering::Release);
                c.switches.fetch_add(1, Ordering::Relaxed);
                // SAFETY: the thread's saved stack; the scheduler's own is saved for its return
                unsafe { switch_stack(c.sched_rsp.get(), t.rsp) };
                c.current.store(core::ptr::null_mut(), Ordering::Release);
                if t.done {
                    // its stack is dropped here, on the scheduler's
                    c.threads.fetch_sub(1, Ordering::Relaxed);
                    drop(t);
                } else {
                    c.queue.lock().unwrap_or_else(|e| e.into_inner()).push_back(t);
                }
            }
            // nothing to run before the next tick or IPI
            None => cpu::wait_interrupt(),
        }
    }
}

/// First code of a thread: runs its closure, then leaves for good.
extern "C" fn thread_start() -> ! {
    // the scheduler may run with interrupts off (after a preemption)
    cpu::sti();
    let c = this();
    let t = c.current.load(Ordering::Acquire);
    // SAFETY: the running thread of this processor
    let f = unsafe { (*t).entry.take() };
    if let Some(f) = f {
        f();
    }
    // SAFETY: as above; the scheduler frees it once back on its own stack
    unsafe {
        cpu::cli();
        (*t).done = true;
        let mut dead = 0;
        switch_stack(&mut dead, *c.sched_rsp.get());
    }
    unreachable!()
}

/// Sends the wake-up interrupt to every other processor (they flush their translations then:
/// `vmem::flush_point`).
pub fn wake_others() {
    if online() < 2 {
        return;
    }
    // fixed delivery, assert, shorthand "all excluding self"
    lapic_write(0x300, (3 << 18) | (1 << 14) | u32::from(WAKE));
    for _ in 0..1_000_000 {
        if lapic_read(0x300) & (1 << 12) == 0 {
            break;
        }
        core::hint::spin_loop();
    }
}

/// The processor the disk's and the network card's interrupts go to with the I/O APIC (the last
/// one), and its local APIC id.
pub fn device_cpu() -> (usize, u8) {
    let k = online() - 1;
    (k, cpus()[k].apic_id.load(Ordering::Relaxed) as u8)
}

/// Wakes the first processor from its `hlt` (a device interrupt served elsewhere ended its wait).
pub fn wake_bsp() {
    if online() > 1 {
        ipi(cpus()[0].apic_id.load(Ordering::Relaxed), 0x4000 | u32::from(WAKE));
    }
}

/// Runs `f` on a thread of its own on the AP with the fewest threads; false without APs.
pub fn spawn(f: Box<dyn FnOnce() + Send>) -> bool {
    let n = online();
    if n < 2 {
        return false;
    }
    let k = (1..n).min_by_key(|&k| cpus()[k].threads.load(Ordering::Relaxed)).unwrap();
    spawn_on(k, f)
}

/// Runs `f` on a thread of its own on processor `k` (an AP); false if there is none.
pub fn spawn_on(k: usize, f: Box<dyn FnOnce() + Send>) -> bool {
    if k == 0 || k >= online() {
        return false;
    }
    let mut stack = alloc::vec![0u8; STACK];
    // `ret` of `switch_stack` enters `thread_start` with the stack as after a call (8 mod 16)
    let top = (stack.as_mut_ptr() as u64 + STACK as u64) & !15;
    let entry_at = top - 16;
    // SAFETY: inside the new stack
    unsafe { *(entry_at as *mut u64) = thread_start as *const () as u64 };
    let rsp = entry_at - 6 * 8;
    let t = Box::new(Thread {
        id: NEXT_THREAD.fetch_add(1, Ordering::Relaxed),
        rsp,
        _stack: stack,
        entry: Some(f),
        wake_at: 0,
        since: 0,
        fx: Box::new(Fx([0; 512])),
        done: false,
    });
    let c = &cpus()[k];
    c.threads.fetch_add(1, Ordering::Relaxed);
    c.queue.lock().unwrap_or_else(|e| e.into_inner()).push_back(t);
    ipi(c.apic_id.load(Ordering::Relaxed), 0x4000 | u32::from(WAKE));
    true
}

/// Number of the calling thread (0 on the BSP, which runs the VM).
pub fn current_thread() -> u64 {
    if cpu_index() == 0 {
        return 0;
    }
    let t = this().current.load(Ordering::Acquire);
    // SAFETY: the running thread of this processor
    if t.is_null() { u64::MAX } else { unsafe { (*t).id } }
}

/// Processors for the VM's threads: the APs.
pub fn parallelism() -> usize {
    online().saturating_sub(1).max(1)
}

/// Sleep of a thread on an AP: the processor runs its other threads meanwhile.
pub fn sleep(d: core::time::Duration) {
    let c = this();
    let t = c.current.load(Ordering::Acquire);
    if t.is_null() {
        busy_wait_us(d.as_micros() as u64);
        return;
    }
    // SAFETY: the running thread of this processor; the scheduler takes it back. Interrupts off
    // during the switch: a preemption in its middle would save this stack twice
    unsafe {
        cpu::cli();
        (*t).wake_at = cpu::monotonic_ns().saturating_add(d.as_nanos().min(u128::from(u64::MAX)) as u64);
        switch_stack(&mut (*t).rsp, *c.sched_rsp.get());
    }
    cpu::sti();
}

/// A lock is taken (`true`) or released on this processor: its thread is not preempted while it
/// holds one (`vm::sys::ThreadHooks::hold`, and the kernel's own locks).
pub fn hold(on: bool) {
    let c = this();
    if on {
        c.held.fetch_add(1, Ordering::Relaxed);
    } else {
        c.held.fetch_sub(1, Ordering::Relaxed);
    }
}

/// At an AP's timer tick (interrupts off, after the end of interrupt): the running thread gives
/// its processor to another ready one if it ran `SLICE` and holds no lock; it goes on from here
/// at its next turn, and the interrupt returns to where it was.
pub fn preempt() {
    let i = cpu_index();
    if i == 0 {
        return;
    }
    let c = &cpus()[i];
    let t = c.current.load(Ordering::Acquire);
    if t.is_null() || c.held.load(Ordering::Relaxed) != 0 {
        return;
    }
    let now = cpu::monotonic_ns();
    // SAFETY: the running thread of this processor
    if now.saturating_sub(unsafe { (*t).since }) < SLICE {
        return;
    }
    let other = {
        let q = c.queue.lock().unwrap_or_else(|e| e.into_inner());
        q.iter().any(|x| x.wake_at <= now)
    };
    if !other {
        return;
    }
    c.preemptions.fetch_add(1, Ordering::Relaxed);
    // SAFETY: the running thread of this processor, which the scheduler puts back in its queue
    // (ready at once); its SSE state saved around the switch
    unsafe {
        let fx = (*t).fx.0.as_mut_ptr();
        core::arch::asm!("fxsave64 [{}]", in(reg) fx, options(nostack, preserves_flags));
        (*t).wake_at = 0;
        switch_stack(&mut (*t).rsp, *c.sched_rsp.get());
        let fx = (*t).fx.0.as_ptr();
        core::arch::asm!("fxrstor64 [{}]", in(reg) fx, options(nostack, preserves_flags));
    }
}

/// `threads switches` per AP, for the console.
pub fn stats() -> alloc::string::String {
    let mut s = alloc::string::String::new();
    for c in cpus().iter().take(online()).skip(1) {
        s.push_str(&alloc::format!(
            " cpu{}: {} threads, {} runs, {} preempted;",
            c.index,
            c.threads.load(Ordering::Relaxed),
            c.switches.load(Ordering::Relaxed),
            c.preemptions.load(Ordering::Relaxed)
        ));
    }
    s
}
