//! The I/O APIC (epic #81, #90): with several processors, the device interrupts leave the 8259s
//! for the I/O APIC, which can send each line to any processor. The disk's and the network card's
//! lines go to one of the other processors (the device processor), where a kernel thread serves
//! the network stack (`net::serve`); the console, PS/2, the timer and the lines of Smalltalk
//! drivers stay on the first processor, with the VM.
//!
//! - The I/O APIC and the interrupt source overrides (ISA line to global system interrupt,
//!   polarity, trigger) come from the ACPI MADT (`smp::madt`). Only the first I/O APIC, and the
//!   ISA lines 0-15 (the PCI lines of QEMU and VirtualBox are among them, as the PCI header's
//!   interrupt line says): vector `IRQ_BASE + line` as with the 8259s, so the handlers do not
//!   change. A line without an override is ISA's (edge, active high).
//! - The 8259s are masked once every line is in the I/O APIC; an interrupt ends at the local APIC
//!   (`smp::eoi`), not at the 8259s.
//! - One processor, `nosmp` or `noioapic`: the 8259s as before.

use core::sync::atomic::{AtomicBool, AtomicU8, AtomicU16, AtomicU32, AtomicU64, Ordering};

use crate::cpu;

/// Registers (identity-mapped), 0 when the 8259s are in use.
static BASE: AtomicU64 = AtomicU64::new(0);
/// Global system interrupt of the I/O APIC's first pin, and its pins.
static GSI_BASE: AtomicU32 = AtomicU32::new(0);
static PINS: AtomicU32 = AtomicU32::new(0);
/// Per ISA line: its global system interrupt and the override's flags (`u16::MAX`: none).
static GSI: [AtomicU32; 16] = [const { AtomicU32::new(0) }; 16];
static FLAGS: [AtomicU16; 16] = [const { AtomicU16::new(u16::MAX) }; 16];
/// Per ISA line: the local APIC id it goes to.
static DEST: [AtomicU8; 16] = [const { AtomicU8::new(0) }; 16];

/// What the MADT says of the I/O APICs: the first one's address and first global system
/// interrupt, and the overrides of the ISA lines (line, global system interrupt, flags).
pub struct Info {
    pub ioapic: Option<(u64, u32)>,
    pub overrides: [Option<(u32, u16)>; 16],
}

fn read(reg: u32) -> u32 {
    let b = BASE.load(Ordering::Relaxed) as usize;
    // SAFETY: the I/O APIC's index and data registers, identity-mapped (below 4 GiB)
    unsafe {
        core::ptr::write_volatile(b as *mut u32, reg);
        core::ptr::read_volatile((b + 0x10) as *const u32)
    }
}

fn write(reg: u32, v: u32) {
    let b = BASE.load(Ordering::Relaxed) as usize;
    // SAFETY: as above
    unsafe {
        core::ptr::write_volatile(b as *mut u32, reg);
        core::ptr::write_volatile((b + 0x10) as *mut u32, v);
    }
}

/// Whether the device interrupts go through the I/O APIC.
pub fn active() -> bool {
    BASE.load(Ordering::Relaxed) != 0
}

/// The redirection entry's pin of ISA line `irq`, if the I/O APIC has it.
fn pin(irq: u8) -> Option<u32> {
    let gsi = GSI[irq as usize].load(Ordering::Relaxed);
    let p = gsi.checked_sub(GSI_BASE.load(Ordering::Relaxed))?;
    (p < PINS.load(Ordering::Relaxed)).then_some(p)
}

/// Held while an entry is read or written through the index and data registers: a handler on
/// another processor may mask a line meanwhile (#620). Taken with interrupts off.
static LOCK: AtomicBool = AtomicBool::new(false);

fn locked<R>(f: impl FnOnce() -> R) -> R {
    cpu::without_interrupts(|| {
        while LOCK
            .compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed)
            .is_err()
        {
            core::hint::spin_loop();
        }
        let r = f();
        LOCK.store(false, Ordering::Release);
        r
    })
}

/// Whether line `irq` is level-triggered (the MADT's override; ISA lines without one are edge).
pub fn is_level(irq: u8) -> bool {
    let flags = FLAGS[irq as usize].load(Ordering::Relaxed);
    flags != u16::MAX && (flags >> 2) & 3 == 3
}

/// Writes the redirection entry of line `irq` (vector, polarity, trigger, destination, mask).
fn program(irq: u8, masked: bool) {
    locked(|| program_locked(irq, masked))
}

fn program_locked(irq: u8, masked: bool) {
    let Some(p) = pin(irq) else { return };
    let flags = FLAGS[irq as usize].load(Ordering::Relaxed);
    // MPS INTI flags: polarity bits 0-1 (3: active low), trigger bits 2-3 (3: level); 0 or no
    // override: the bus's (ISA: active high, edge)
    let (low, level) = if flags == u16::MAX {
        (false, false)
    } else {
        (flags & 3 == 3, (flags >> 2) & 3 == 3)
    };
    let lo =
        u32::from(cpu::IRQ_BASE + irq) | if low { 1 << 13 } else { 0 } | if level { 1 << 15 } else { 0 } | if masked { 1 << 16 } else { 0 };
    let hi = u32::from(DEST[irq as usize].load(Ordering::Relaxed)) << 24;
    write(0x10 + 2 * p, 1 << 16);
    write(0x11 + 2 * p, hi);
    write(0x10 + 2 * p, lo);
}

/// Moves the device interrupts to the I/O APIC (all to `bsp`, its local APIC id): the lines
/// open at the 8259s stay open, then the 8259s are masked. False without an I/O APIC.
pub fn init(info: &Info, bsp: u8) -> bool {
    let Some((addr, gsi_base)) = info.ioapic else { return false };
    if addr == 0 || addr >= 1 << 32 {
        return false;
    }
    BASE.store(addr, Ordering::Relaxed);
    GSI_BASE.store(gsi_base, Ordering::Relaxed);
    PINS.store(((read(1) >> 16) & 0xFF) + 1, Ordering::Relaxed);
    let open = !(u16::from(cpu::inb(0x21)) | (u16::from(cpu::inb(0xA1)) << 8));
    for irq in 0..16u8 {
        let (gsi, flags) = info.overrides[irq as usize].unwrap_or((u32::from(irq), u16::MAX));
        GSI[irq as usize].store(gsi, Ordering::Relaxed);
        FLAGS[irq as usize].store(flags, Ordering::Relaxed);
        DEST[irq as usize].store(bsp, Ordering::Relaxed);
    }
    // a pin shared by two lines (an override onto another line's pin, like the timer's onto 2):
    // only the overriding line keeps it
    for irq in 0..16u8 {
        if irq != 2 && pin(irq).is_some() {
            program(irq, open & (1 << irq) == 0);
        }
    }
    cpu::outb(0x21, 0xFF);
    cpu::outb(0xA1, 0xFF);
    true
}

/// Lets line `irq` through (or masks it again).
pub fn set_masked(irq: u8, masked: bool) {
    if irq < 16 && irq != 2 {
        program(irq, masked);
    }
}

/// Sends line `irq` to the processor of local APIC id `apic` (its mask unchanged).
pub fn route(irq: u8, apic: u8) {
    if irq >= 16 {
        return;
    }
    DEST[irq as usize].store(apic, Ordering::Relaxed);
    if let Some(p) = pin(irq) {
        locked(|| {
            let masked = read(0x10 + 2 * p) & (1 << 16) != 0;
            program_locked(irq, masked);
        });
    }
}
