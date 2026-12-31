//! PCI configuration space through the legacy ports (0xCF8, 0xCFC): enough to find the display
//! adapter and its frame buffer, and the disk controller (AHCI). Bus 0 and the buses behind PCI
//! bridges (their secondary bus numbers, as the firmware set them).

use alloc::vec::Vec;

use crate::cpu::{inl, outl};

fn address(bus: u8, dev: u8, func: u8, offset: u8) -> u32 {
    0x8000_0000 | (u32::from(bus) << 16) | (u32::from(dev) << 11) | (u32::from(func) << 8) | u32::from(offset & 0xFC)
}

/// Interrupts are off meanwhile: the address and data ports are a pair, and Smalltalk reaches
/// them through `/dev/pci` (`hw.rs`) while a handler could come between.
pub fn read(bus: u8, dev: u8, func: u8, offset: u8) -> u32 {
    crate::cpu::without_interrupts(|| {
        outl(0xCF8, address(bus, dev, func, offset));
        inl(0xCFC)
    })
}

pub fn write(bus: u8, dev: u8, func: u8, offset: u8, v: u32) {
    crate::cpu::without_interrupts(|| {
        outl(0xCF8, address(bus, dev, func, offset));
        outl(0xCFC, v);
    })
}

/// A register of 1, 2 or 4 bytes (aligned on its width) through the data port's byte lanes, so a
/// narrow write does not rewrite its neighbours (the status register's bits clear when written).
pub fn read_width(bus: u8, dev: u8, func: u8, offset: u8, width: u8) -> u32 {
    crate::cpu::without_interrupts(|| {
        outl(0xCF8, address(bus, dev, func, offset));
        let port = 0xCFC + u16::from(offset & 3);
        match width {
            1 => u32::from(crate::cpu::inb(port)),
            2 => u32::from(crate::cpu::inw(port)),
            _ => inl(0xCFC),
        }
    })
}

pub fn write_width(bus: u8, dev: u8, func: u8, offset: u8, width: u8, v: u32) {
    crate::cpu::without_interrupts(|| {
        outl(0xCF8, address(bus, dev, func, offset));
        let port = 0xCFC + u16::from(offset & 3);
        match width {
            1 => crate::cpu::outb(port, v as u8),
            2 => crate::cpu::outw(port, v as u16),
            _ => outl(0xCFC, v),
        }
    })
}

/// A function on bus 0 or behind a bridge.
pub struct Device {
    pub bus: u8,
    pub dev: u8,
    pub func: u8,
    pub vendor: u16,
    pub device: u16,
    pub class: u8,
    pub subclass: u8,
    pub prog_if: u8,
}

impl Device {
    pub fn bar(&self, i: u8) -> u32 {
        read(self.bus, self.dev, self.func, 0x10 + 4 * i)
    }

    /// The legacy interrupt line given by the firmware (0xFF: none).
    pub fn irq_line(&self) -> u8 {
        read(self.bus, self.dev, self.func, 0x3C) as u8
    }

    /// Memory space and bus mastering (DMA) on, legacy interrupts allowed.
    pub fn enable_dma(&self) {
        let cmd = read(self.bus, self.dev, self.func, 4) & 0xFFFF;
        write(self.bus, self.dev, self.func, 4, (cmd | 0x6) & !0x400);
    }
}

/// The functions of bus `bus`'s devices (functions 1-7 of multi-function devices too: the AHCI
/// controller of the q35 machine is function 2 of device 31).
fn bus_devices(bus: u8) -> impl Iterator<Item = Device> {
    (0..32u8).flat_map(move |dev| {
        let multi = read(bus, dev, 0, 0xC) & 0x0080_0000 != 0;
        (0..if multi { 8u8 } else { 1 }).filter_map(move |func| {
            let id = read(bus, dev, func, 0);
            if id & 0xFFFF == 0xFFFF {
                return None;
            }
            let class = read(bus, dev, func, 8);
            Some(Device {
                bus,
                dev,
                func,
                vendor: id as u16,
                device: (id >> 16) as u16,
                class: (class >> 24) as u8,
                subclass: (class >> 16) as u8,
                prog_if: (class >> 8) as u8,
            })
        })
    })
}

/// Every function: bus 0, then the buses behind its PCI-to-PCI bridges (each bus once, at most
/// 256), in the order found.
pub fn devices() -> impl Iterator<Item = Device> {
    let mut out = Vec::new();
    let mut buses = alloc::collections::VecDeque::from([0u8]);
    let mut seen = [false; 256];
    while let Some(bus) = buses.pop_front() {
        if core::mem::replace(&mut seen[bus as usize], true) {
            continue;
        }
        for d in bus_devices(bus) {
            if d.class == 6 && d.subclass == 4 {
                let secondary = (read(d.bus, d.dev, d.func, 0x18) >> 8) as u8;
                if secondary != 0 {
                    buses.push_back(secondary);
                }
            }
            out.push(d);
        }
    }
    out.into_iter()
}
