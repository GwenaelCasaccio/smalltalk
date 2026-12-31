//! Processor and legacy PC devices: I/O ports, interrupt table, exceptions, the 8259 interrupt
//! controllers, the 8254 timer (PIT) and the time-stamp counter.

use core::sync::atomic::{AtomicU64, Ordering};

use crate::serial;

/// Writes a byte to an I/O port.
pub fn outb(port: u16, v: u8) {
    // SAFETY: port I/O has no memory effect; the kernel owns every device it touches
    unsafe { core::arch::asm!("out dx, al", in("dx") port, in("al") v, options(nomem, nostack, preserves_flags)) }
}

/// Reads a byte from an I/O port.
pub fn inb(port: u16) -> u8 {
    let v: u8;
    // SAFETY: as `outb`
    unsafe { core::arch::asm!("in al, dx", out("al") v, in("dx") port, options(nomem, nostack, preserves_flags)) }
    v
}

/// Writes a 16-bit word to an I/O port.
pub fn outw(port: u16, v: u16) {
    // SAFETY: as `outb`
    unsafe { core::arch::asm!("out dx, ax", in("dx") port, in("ax") v, options(nomem, nostack, preserves_flags)) }
}

/// Reads a 16-bit word from an I/O port.
pub fn inw(port: u16) -> u16 {
    let v: u16;
    // SAFETY: as `outb`
    unsafe { core::arch::asm!("in ax, dx", out("ax") v, in("dx") port, options(nomem, nostack, preserves_flags)) }
    v
}

/// Writes a 32-bit word to an I/O port.
pub fn outl(port: u16, v: u32) {
    // SAFETY: as `outb`
    unsafe { core::arch::asm!("out dx, eax", in("dx") port, in("eax") v, options(nomem, nostack, preserves_flags)) }
}

/// Reads a 32-bit word from an I/O port.
pub fn inl(port: u16) -> u32 {
    let v: u32;
    // SAFETY: as `outb`
    unsafe { core::arch::asm!("in eax, dx", out("eax") v, in("dx") port, options(nomem, nostack, preserves_flags)) }
    v
}

/// Enables interrupts.
pub fn sti() {
    // SAFETY: the interrupt table is loaded before the first call (`init`)
    unsafe { core::arch::asm!("sti", options(nomem, nostack)) }
}

/// Disables interrupts.
pub fn cli() {
    // SAFETY: only masks interrupts
    unsafe { core::arch::asm!("cli", options(nomem, nostack)) }
}

/// Runs `f` with interrupts disabled on this processor, then restores the interrupt flag as it
/// was (so it can be called from a handler, where they are already off).
pub fn without_interrupts<R>(f: impl FnOnce() -> R) -> R {
    let flags: u64;
    // SAFETY: reads the flags register
    unsafe { core::arch::asm!("pushfq", "pop {}", out(reg) flags, options(nomem, preserves_flags)) };
    cli();
    let r = f();
    if flags & (1 << 9) != 0 {
        sti();
    }
    r
}

/// Waits for the next interrupt (interrupts enabled first, atomically with `hlt`).
pub fn wait_interrupt() {
    // SAFETY: `sti; hlt` cannot miss an interrupt between the two instructions
    unsafe { core::arch::asm!("sti", "hlt", options(nomem, nostack)) }
}

/// Time-stamp counter.
pub fn rdtsc() -> u64 {
    // SAFETY: reads a counter
    unsafe { core::arch::x86_64::_rdtsc() }
}

fn cr2() -> u64 {
    let v: u64;
    // SAFETY: reads the page-fault address
    unsafe { core::arch::asm!("mov {}, cr2", out(reg) v, options(nomem, nostack, preserves_flags)) }
    v
}

/// Registers saved by `isr_common`, then what the processor pushed.
#[repr(C)]
pub struct Frame {
    r15: u64,
    r14: u64,
    r13: u64,
    r12: u64,
    r11: u64,
    r10: u64,
    r9: u64,
    r8: u64,
    rbp: u64,
    rdi: u64,
    rsi: u64,
    rdx: u64,
    rcx: u64,
    rbx: u64,
    rax: u64,
    vector: u64,
    error: u64,
    rip: u64,
    cs: u64,
    rflags: u64,
    rsp: u64,
    ss: u64,
}

// One stub per vector 0..47, 48 (the local APIC's timer and wake-up IPI, several processors) and
// 255 (its spurious interrupts): push a zero error code when the processor does not, push the vector,
// save the general registers and call `isr_dispatch(frame)`. The stack is 16-byte aligned at the
// call (the processor aligns it before its 5 words; 2 + 15 more words keep the alignment even).
core::arch::global_asm!(
    r#"
    .macro ISR_NOERR n
    .global isr\n
isr\n:
    push $0
    push $\n
    jmp isr_common
    .endm

    .macro ISR_ERR n
    .global isr\n
isr\n:
    push $\n
    jmp isr_common
    .endm

    .text
    .irp n, 0,1,2,3,4,5,6,7,9,15,16,18,19,20,22,23,24,25,26,27,28,31
    ISR_NOERR \n
    .endr
    .irp n, 8,10,11,12,13,14,17,21,29,30
    ISR_ERR \n
    .endr
    .irp n, 32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,255
    ISR_NOERR \n
    .endr

isr_common:
    push %rax
    push %rbx
    push %rcx
    push %rdx
    push %rsi
    push %rdi
    push %rbp
    push %r8
    push %r9
    push %r10
    push %r11
    push %r12
    push %r13
    push %r14
    push %r15
    mov %rsp, %rdi
    cld
    call isr_dispatch
    pop %r15
    pop %r14
    pop %r13
    pop %r12
    pop %r11
    pop %r10
    pop %r9
    pop %r8
    pop %rbp
    pop %rdi
    pop %rsi
    pop %rdx
    pop %rcx
    pop %rbx
    pop %rax
    add $16, %rsp
    iretq

    .section .rodata
    .balign 8
    .global isr_table
isr_table:
    .irp n, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,255
    .quad isr\n
    .endr
"#,
    options(att_syntax)
);

unsafe extern "C" {
    static isr_table: [u64; 50];
}

/// First vector of the hardware interrupts (IRQ 0..15 after the PIC remapping).
pub const IRQ_BASE: u8 = 32;
/// Timer frequency (Hz).
pub const TIMER_HZ: u64 = 1000;

#[repr(C, align(16))]
struct Idt([u64; 512]);

static mut IDT: Idt = Idt([0; 512]);

/// Timer interrupts since the start.
static TICKS: AtomicU64 = AtomicU64::new(0);
/// Time-stamp counter ticks per millisecond (calibrated against the PIT at boot; 0 before).
static TSC_PER_MS: AtomicU64 = AtomicU64::new(0);
static TSC0: AtomicU64 = AtomicU64::new(0);

const EXCEPTIONS: [&str; 32] = [
    "divide error",
    "debug",
    "non-maskable interrupt",
    "breakpoint",
    "overflow",
    "bound range exceeded",
    "invalid opcode",
    "device not available",
    "double fault",
    "coprocessor segment overrun",
    "invalid TSS",
    "segment not present",
    "stack-segment fault",
    "general protection fault",
    "page fault",
    "reserved",
    "x87 floating-point error",
    "alignment check",
    "machine check",
    "SIMD floating-point error",
    "virtualization error",
    "control protection error",
    "reserved",
    "reserved",
    "reserved",
    "reserved",
    "reserved",
    "reserved",
    "hypervisor injection",
    "VMM communication",
    "security exception",
    "reserved",
];

#[unsafe(no_mangle)]
extern "C" fn isr_dispatch(f: &mut Frame) {
    let v = f.vector as u8;
    if v == crate::smp::WAKE {
        // the local APIC's timer or a wake-up IPI: ends a `hlt`, and drops the translations of
        // VM memory that lost rights (vmem.rs)
        crate::smp::eoi();
        crate::vmem::flush_point();
        crate::smp::preempt();
        return;
    }
    if v == crate::smp::SPURIOUS {
        return;
    }
    // a page of a VM's memory touched for the first time (vmem.rs)
    if v == 14 && crate::vmem::fault(cr2(), f.error & 2 != 0) {
        return;
    }
    if v < IRQ_BASE {
        // an exception in the kernel: report it on the console and stop the machine
        serial::write_str("\r\nst-os: CPU exception: ");
        serial::write_str(EXCEPTIONS[v as usize]);
        crate::println!(
            " (vector {v}, error {:#x}, processor {})\r\nst-os:   rip {:#x} rsp {:#x} rflags {:#x} cr2 {:#x}\r\nst-os:   rax {:#x} rbx {:#x} rcx {:#x} rdx {:#x}\r\nst-os:   rsi {:#x} rdi {:#x} rbp {:#x}",
            f.error,
            crate::smp::cpu_index(),
            f.rip,
            f.rsp,
            f.rflags,
            cr2(),
            f.rax,
            f.rbx,
            f.rcx,
            f.rdx,
            f.rsi,
            f.rdi,
            f.rbp
        );
        crate::fatal::show(format_args!(
            "st-os: CPU exception: {} (vector {v}, error {:#x}, processor {})\nrip {:#x} rsp {:#x} cr2 {:#x}",
            EXCEPTIONS[v as usize],
            f.error,
            crate::smp::cpu_index(),
            f.rip,
            f.rsp,
            cr2()
        ));
        crate::fatal::stop(3);
    }
    let irq = v - IRQ_BASE;
    if irq < 16 {
        IRQ_COUNTS[crate::smp::cpu_index()][irq as usize].fetch_add(1, Ordering::Relaxed);
    }
    match irq {
        0 => {
            TICKS.fetch_add(1, Ordering::Relaxed);
            crate::vmem::flush_point();
        }
        4 => serial::interrupt(),
        // a kernel device's line shared with a Smalltalk driver (#620): its handlers below first
        n if crate::hw::claimed(n) && !crate::hw::kernel_device_line(n) => crate::hw::interrupt(n),
        1 | 12 if crate::ps2::present() => crate::ps2::interrupt(),
        n if Some(n) == crate::ahci::irq() || Some(n) == crate::e1000::irq() => {
            // a shared line: both handlers only acknowledge their own device
            if Some(n) == crate::ahci::irq() {
                crate::ahci::interrupt();
                // served on the device processor: the first one waits for the command (`hlt`)
                if crate::smp::cpu_index() != 0 {
                    crate::smp::wake_bsp();
                }
            }
            if Some(n) == crate::e1000::irq() {
                crate::e1000::interrupt();
                crate::net::kick();
            }
            if crate::hw::claimed(n) {
                crate::hw::interrupt(n);
            }
        }
        _ => {}
    }
    // end of interrupt: at the local APIC with the I/O APIC, else at the 8259s (the slave
    // controller too for IRQ 8..15)
    if crate::ioapic::active() {
        crate::smp::eoi();
        return;
    }
    if irq >= 8 {
        outb(0xA0, 0x20);
    }
    outb(0x20, 0x20);
}

fn set_gate(v: usize, handler: u64) {
    let low = (handler & 0xFFFF) | (0x08 << 16) | (0x8E00 << 32) | ((handler >> 16) & 0xFFFF) << 48;
    let high = handler >> 32;
    // SAFETY: written before `lidt` and interrupts, by the only processor
    unsafe {
        let idt = &mut *core::ptr::addr_of_mut!(IDT);
        idt.0[2 * v] = low;
        idt.0[2 * v + 1] = high;
    }
}

/// Loads the interrupt table (shared by every processor).
pub fn load_idt() {
    #[repr(C, packed)]
    struct Ptr {
        limit: u16,
        base: u64,
    }
    let ptr = Ptr {
        limit: (512 * 8 - 1) as u16,
        base: core::ptr::addr_of!(IDT) as u64,
    };
    // SAFETY: a valid table of 256 gates
    unsafe { core::arch::asm!("lidt [{}]", in(reg) &ptr, options(readonly, nostack, preserves_flags)) };
}

/// Interrupt table, controllers, timer at `TIMER_HZ`; interrupts enabled; time-stamp counter
/// calibrated. `ps2`: the Rust PS/2 driver runs (its lines 1 and 12 open; otherwise they stay
/// masked until a Smalltalk driver claims them).
pub fn init(ps2: bool) {
    // SAFETY: the table of the stubs above
    let table = unsafe { &*core::ptr::addr_of!(isr_table) };
    for (v, &h) in table.iter().enumerate().take(49) {
        set_gate(v, h);
    }
    set_gate(crate::smp::SPURIOUS as usize, table[49]);
    load_idt();

    // 8259: master at IRQ_BASE, slave at IRQ_BASE + 8, cascade on IRQ 2
    outb(0x20, 0x11);
    outb(0xA0, 0x11);
    outb(0x21, IRQ_BASE);
    outb(0xA1, IRQ_BASE + 8);
    outb(0x21, 4);
    outb(0xA1, 2);
    outb(0x21, 1);
    outb(0xA1, 1);
    // the timer (IRQ 0), the keyboard (1), the cascade (2), the first serial port (4), the mouse
    // (12); the PS/2 controller is set up before (`ps2::init`)
    if ps2 {
        outb(0x21, !0b0001_0111);
        outb(0xA1, !0b0001_0000);
    } else {
        outb(0x21, !0b0001_0101);
        outb(0xA1, 0xFF);
    }

    // 8254 channel 0, mode 2 (rate generator), TIMER_HZ
    let divisor = (1_193_182 / TIMER_HZ) as u16;
    outb(0x43, 0x34);
    outb(0x40, divisor as u8);
    outb(0x40, (divisor >> 8) as u8);
    sti();

    // time-stamp counter against 20 timer ticks
    let t = TICKS.load(Ordering::Relaxed);
    while TICKS.load(Ordering::Relaxed) == t {
        wait_interrupt();
    }
    let (t0, c0) = (TICKS.load(Ordering::Relaxed), rdtsc());
    while TICKS.load(Ordering::Relaxed) < t0 + 20 {
        wait_interrupt();
    }
    let (t1, c1) = (TICKS.load(Ordering::Relaxed), rdtsc());
    let ms = (t1 - t0) * 1000 / TIMER_HZ;
    let per_ms = (c1 - c0) / ms.max(1);
    TSC_PER_MS.store(per_ms.max(1), Ordering::Relaxed);
    TSC0.store(c0, Ordering::Relaxed);
}

/// Lets interrupt line `irq` through (0-15): the I/O APIC's entry when it is in use, else the
/// 8259's (a slave line also opens the cascade).
/// Interrupts are off meanwhile: a handler masking a line (a level-triggered line of a Smalltalk
/// driver, #620) cannot come between the read and the write of a mask register.
pub fn unmask_irq(irq: u8) {
    without_interrupts(|| {
        if crate::ioapic::active() {
            crate::ioapic::set_masked(irq, false);
        } else if irq < 8 {
            outb(0x21, inb(0x21) & !(1 << irq));
        } else if irq < 16 {
            outb(0xA1, inb(0xA1) & !(1 << (irq - 8)));
            outb(0x21, inb(0x21) & !(1 << 2));
        }
    })
}

/// Lets the interrupt line of the disk or the network card through: with the I/O APIC, to the
/// device processor (`smp::device_cpu`).
pub fn unmask_device_irq(irq: u8) {
    if crate::ioapic::active() {
        crate::ioapic::route(irq, crate::smp::device_cpu().1);
    }
    unmask_irq(irq);
}

/// Device interrupts per processor and line (statistics).
static IRQ_COUNTS: [[AtomicU64; 16]; crate::smp::MAX_CPUS] = [const { [const { AtomicU64::new(0) }; 16] }; crate::smp::MAX_CPUS];

/// `irqN: cpuK M, ...` of the device interrupts taken so far (not the timer's), for the console.
pub fn irq_stats() -> alloc::string::String {
    let mut s = alloc::string::String::new();
    for irq in 1..16 {
        for (k, c) in IRQ_COUNTS.iter().enumerate().take(crate::smp::online()) {
            let n = c[irq].load(Ordering::Relaxed);
            if n > 0 {
                s.push_str(&alloc::format!(" irq{irq} cpu{k}: {n};"));
            }
        }
    }
    s
}

/// Masks interrupt line `irq` again (0-15); also from a handler.
pub fn mask_irq(irq: u8) {
    without_interrupts(|| {
        if crate::ioapic::active() {
            crate::ioapic::set_masked(irq, true);
        } else if irq < 8 {
            outb(0x21, inb(0x21) | (1 << irq));
        } else if irq < 16 {
            outb(0xA1, inb(0xA1) | (1 << (irq - 8)));
        }
    })
}

/// Whether line `irq` is level-triggered: the I/O APIC's override from the MADT when it is in
/// use, else the chipset's edge/level control registers (ELCR, ports 0x4D0-0x4D1, where the
/// firmware marks the PCI lines).
pub fn line_is_level(irq: u8) -> bool {
    if irq >= 16 {
        return false;
    }
    if crate::ioapic::active() {
        return crate::ioapic::is_level(irq);
    }
    let elcr = u16::from(inb(0x4D0)) | (u16::from(inb(0x4D1)) << 8);
    elcr & (1 << irq) != 0
}

/// Monotonic nanoseconds since the calibration (time-stamp counter; the timer ticks before).
pub fn monotonic_ns() -> u64 {
    let per_ms = TSC_PER_MS.load(Ordering::Relaxed);
    if per_ms == 0 {
        return TICKS.load(Ordering::Relaxed) * (1_000_000_000 / TIMER_HZ);
    }
    let d = rdtsc().saturating_sub(TSC0.load(Ordering::Relaxed));
    (u128::from(d) * 1_000_000 / u128::from(per_ms)) as u64
}

/// Sleeps until `d` has passed (or returns early at the next interrupt after it, never before).
pub fn sleep(d: core::time::Duration) {
    let end = monotonic_ns().saturating_add(d.as_nanos().min(u128::from(u64::MAX)) as u64);
    while monotonic_ns() < end {
        wait_interrupt();
        // the network moves while the VM waits (an event ends the wait early)
        if crate::idle() {
            return;
        }
    }
}

/// 64 random bits from the processor (RDRAND), if it has the instruction and it answers.
pub fn rdrand() -> Option<u64> {
    // cpuid leaf 1 exists on every x86_64 processor
    let ecx = core::arch::x86_64::__cpuid(1).ecx;
    if ecx & (1 << 30) == 0 {
        return None;
    }
    for _ in 0..10 {
        let (v, ok): (u64, u8);
        // SAFETY: the instruction exists (checked above)
        unsafe { core::arch::asm!("rdrand {}", "setc {}", out(reg) v, out(reg_byte) ok, options(nomem, nostack)) };
        if ok == 1 {
            return Some(v);
        }
    }
    None
}

/// Random bytes: RDRAND, else (old processors) the time-stamp counter mixed by SplitMix64,
/// which is not unpredictable.
pub fn random_fill(out: &mut [u8]) {
    static STATE: AtomicU64 = AtomicU64::new(0);
    for chunk in out.chunks_mut(8) {
        let v = rdrand().unwrap_or_else(|| {
            let mut z = STATE
                .fetch_add(0x9E37_79B9_7F4A_7C15 ^ rdtsc(), Ordering::Relaxed)
                .wrapping_add(rdtsc());
            z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
            z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
            z ^ (z >> 31)
        });
        chunk.copy_from_slice(&v.to_le_bytes()[..chunk.len()]);
    }
}
