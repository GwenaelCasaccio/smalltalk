//! PCI configuration space through the legacy ports (0xCF8, 0xCFC): enough to find the display
//! adapter and its frame buffer, and the disk controller (AHCI).

use crate::cpu::{inl, outl};

fn address(bus: u8, dev: u8, func: u8, offset: u8) -> u32 {
    0x8000_0000 | (u32::from(bus) << 16) | (u32::from(dev) << 11) | (u32::from(func) << 8) | u32::from(offset & 0xFC)
}

pub fn read(bus: u8, dev: u8, func: u8, offset: u8) -> u32 {
    outl(0xCF8, address(bus, dev, func, offset));
    inl(0xCFC)
}

pub fn write(bus: u8, dev: u8, func: u8, offset: u8, v: u32) {
    outl(0xCF8, address(bus, dev, func, offset));
    outl(0xCFC, v);
}

/// A function of bus 0 (no bridges: QEMU and VirtualBox put the display and the disk
/// controller there).
pub struct Device {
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
        read(0, self.dev, self.func, 0x10 + 4 * i)
    }

    /// The legacy interrupt line given by the firmware (0xFF: none).
    pub fn irq_line(&self) -> u8 {
        read(0, self.dev, self.func, 0x3C) as u8
    }

    /// Memory space and bus mastering (DMA) on, legacy interrupts allowed.
    pub fn enable_dma(&self) {
        let cmd = read(0, self.dev, self.func, 4) & 0xFFFF;
        write(0, self.dev, self.func, 4, (cmd | 0x6) & !0x400);
    }
}

/// The functions of the devices of bus 0 (functions 1-7 of multi-function devices too: the
/// AHCI controller of the q35 machine is function 2 of device 31).
pub fn devices() -> impl Iterator<Item = Device> {
    (0..32u8).flat_map(|dev| {
        let multi = read(0, dev, 0, 0xC) & 0x0080_0000 != 0;
        (0..if multi { 8u8 } else { 1 }).filter_map(move |func| {
            let id = read(0, dev, func, 0);
            if id & 0xFFFF == 0xFFFF {
                return None;
            }
            let class = read(0, dev, func, 8);
            Some(Device {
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
