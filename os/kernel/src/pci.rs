//! PCI configuration space through the legacy ports (0xCF8, 0xCFC): enough to find the display
//! adapter and its frame buffer.

use crate::cpu::{inl, outl};

pub fn read(bus: u8, dev: u8, func: u8, offset: u8) -> u32 {
    let addr = 0x8000_0000 | (u32::from(bus) << 16) | (u32::from(dev) << 11) | (u32::from(func) << 8) | u32::from(offset & 0xFC);
    outl(0xCF8, addr);
    inl(0xCFC)
}

/// A function of bus 0 (no bridges: QEMU and VirtualBox put the display there).
pub struct Device {
    pub dev: u8,
    pub vendor: u16,
    pub device: u16,
    pub class: u8,
}

impl Device {
    pub fn bar(&self, i: u8) -> u32 {
        read(0, self.dev, 0, 0x10 + 4 * i)
    }
}

/// Functions 0 of the devices of bus 0.
pub fn devices() -> impl Iterator<Item = Device> {
    (0..32u8).filter_map(|dev| {
        let id = read(0, dev, 0, 0);
        if id & 0xFFFF == 0xFFFF {
            return None;
        }
        Some(Device {
            dev,
            vendor: id as u16,
            device: (id >> 16) as u16,
            class: (read(0, dev, 0, 8) >> 24) as u8,
        })
    })
}
