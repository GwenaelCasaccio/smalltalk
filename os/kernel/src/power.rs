//! Stopping the machine.
//!
//! First the `isa-debug-exit` device of QEMU (port 0xF4, the tests: QEMU exits with status
//! `2 * code + 1`), then the ACPI sleep state S5 at the fixed PM1a control ports of QEMU (q35 and
//! i440fx) and of VirtualBox; then the keyboard controller's reset for a reboot. A full ACPI
//! table walk (FADT) comes with the later steps of the epic.

use crate::cpu::{cli, inb, outb, outw};

/// Powers the machine off; `code` is the exit status seen by a QEMU test (0 = success).
pub fn shutdown(code: u8) -> ! {
    crate::serial::write_str("st-os: power off\n");
    outb(0xF4, code);
    // QEMU (ACPI of q35 and recent i440fx), older QEMU and Bochs, VirtualBox
    outw(0x604, 0x2000);
    outw(0xB004, 0x2000);
    outw(0x4004, 0x3400);
    halt()
}

/// Restarts the machine (8042 reset line, then a triple fault).
pub fn reboot() -> ! {
    crate::serial::write_str("st-os: reboot\n");
    for _ in 0..100_000 {
        if inb(0x64) & 2 == 0 {
            break;
        }
    }
    outb(0x64, 0xFE);
    // SAFETY: an empty interrupt table makes the next interrupt a triple fault: a reset
    unsafe {
        let null = [0u16; 5];
        core::arch::asm!("lidt [{}]", "int3", in(reg) &null, options(nostack));
    }
    halt()
}

/// Stops the processor for good.
pub fn halt() -> ! {
    cli();
    loop {
        // SAFETY: interrupts are off: the processor stays here
        unsafe { core::arch::asm!("hlt", options(nomem, nostack)) };
    }
}
