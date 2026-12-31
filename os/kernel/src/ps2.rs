//! The i8042 PS/2 controller: keyboard (IRQ 1) and mouse (IRQ 12). The kernel only moves the raw
//! bytes into two rings: scan codes (set 1, translated by the controller) and 3-byte mouse
//! packets. Smalltalk reads them from `/dev/kbd` and `/dev/mouse` (`devfs.rs`) and decodes them
//! (layout, modifiers, pointer position: `os/st/` on the image).
//!
//! Since #618 this driver is the fallback (`rustdrv=ps2`): by default the kernel leaves the
//! controller untouched and a driver in Smalltalk (`Ps2Controller`, `os/st/hardware.st`) sets it
//! up and takes its bytes at each interrupt.

use crate::cpu::{inb, outb};
use crate::ring::Ring;

const DATA: u16 = 0x60;
const STATUS: u16 = 0x64;

pub static KEYBOARD: Ring<4096> = Ring::new();
pub static MOUSE: Ring<4096> = Ring::new();

/// From a byte queued to Smalltalk's read of `/dev/kbd` or `/dev/mouse` (compared with the
/// Smalltalk driver's interrupt latency).
pub static KEYBOARD_LATENCY: crate::hw::Latency = crate::hw::Latency::new();
pub static MOUSE_LATENCY: crate::hw::Latency = crate::hw::Latency::new();

/// Whether a controller answered (`init`).
static mut PRESENT: bool = false;

pub fn present() -> bool {
    // SAFETY: written once by `init`, before the VM runs
    unsafe { PRESENT }
}

/// Waits until the controller takes a byte; false after a bounded wait.
fn wait_write() -> bool {
    (0..100_000).any(|_| inb(STATUS) & 2 == 0)
}

/// Waits for a byte from the controller; None after a bounded wait.
fn read() -> Option<u8> {
    (0..100_000).find(|_| inb(STATUS) & 1 != 0).map(|_| inb(DATA))
}

fn command(c: u8) -> bool {
    wait_write() && {
        outb(STATUS, c);
        true
    }
}

fn write(b: u8) -> bool {
    wait_write() && {
        outb(DATA, b);
        true
    }
}

/// Sends a byte to the mouse and waits for its acknowledgement (0xFA).
fn mouse_send(b: u8) -> bool {
    command(0xD4) && write(b) && read() == Some(0xFA)
}

/// Sets up the controller: both ports on with their interrupts, scan code translation on, the
/// mouse reporting movements. Called with interrupts off, before the PIC unmasks IRQ 1 and 12.
pub fn init() -> bool {
    // ports off, output buffer emptied
    if !(command(0xAD) && command(0xA7)) {
        return false;
    }
    while inb(STATUS) & 1 != 0 {
        inb(DATA);
    }
    if !command(0x20) {
        return false;
    }
    let Some(config) = read() else { return false };
    // interrupts of both ports, translation to set 1; clocks on
    let config = (config | 0b0100_0011) & !0b0011_0000;
    if !(command(0x60) && write(config) && command(0xAE) && command(0xA8)) {
        return false;
    }
    // mouse: defaults (100 samples/s, 4 counts/mm), then streaming
    let mouse = mouse_send(0xF6) && mouse_send(0xF4);
    // keyboard: typematic 500 ms delay, 30 repeats/s (the repetition comes from the keyboard)
    if write(0xF3) && read() == Some(0xFA) {
        let _ = write(0x20) && read() == Some(0xFA);
    }
    while inb(STATUS) & 1 != 0 {
        inb(DATA);
    }
    // SAFETY: before the VM runs, one writer
    unsafe { PRESENT = true };
    if !mouse {
        crate::println!("st-os: PS/2 mouse not answering");
    }
    true
}

/// IRQ 1 or 12: every waiting byte into its ring (bit 5 of the status: from the mouse).
pub fn interrupt() {
    for _ in 0..64 {
        let s = inb(STATUS);
        if s & 1 == 0 {
            break;
        }
        let b = inb(DATA);
        if s & 0x20 != 0 {
            MOUSE.push(b);
            MOUSE_LATENCY.mark();
        } else {
            KEYBOARD.push(b);
            KEYBOARD_LATENCY.mark();
        }
    }
}
