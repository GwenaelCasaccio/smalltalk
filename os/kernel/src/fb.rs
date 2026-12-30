//! The linear frame buffer: the one the loader set up (Multiboot video information: VBE from the
//! BIOS, GOP from UEFI, through GRUB), else the Bochs display adapter (QEMU `-vga std`,
//! VirtualBox VBoxVGA and VBoxSVGA) programmed here. 32 bits per pixel, bytes B G R x: the layout
//! of a Smalltalk `Form`, so damage rectangles are copied as they are (`devfs.rs`).

use crate::cpu::{inw, outw};
use crate::{multiboot, pci};

#[derive(Clone, Copy)]
pub struct Fb {
    pub addr: usize,
    pub width: u32,
    pub height: u32,
    /// Bytes per row.
    pub pitch: u32,
    /// Who set it up: `loader` (Multiboot information) or `Bochs adapter`.
    pub source: &'static str,
}

impl Fb {
    pub fn size(&self) -> usize {
        self.pitch as usize * self.height as usize
    }
}

static mut FB: Option<Fb> = None;

pub fn get() -> Option<Fb> {
    // SAFETY: written once by `init`, before the VM runs
    unsafe { FB }
}

const BGA_INDEX: u16 = 0x1CE;
const BGA_DATA: u16 = 0x1CF;

fn bga_write(index: u16, v: u16) {
    outw(BGA_INDEX, index);
    outw(BGA_DATA, v);
}

fn bga_read(index: u16) -> u16 {
    outw(BGA_INDEX, index);
    inw(BGA_DATA)
}

/// The Bochs adapter in `width` × `height` × 32, frame buffer at its first memory BAR.
fn bga(width: u32, height: u32) -> Option<Fb> {
    let dev = pci::devices().find(|d| d.class == 3 && matches!((d.vendor, d.device), (0x1234, 0x1111) | (0x80EE, 0xBEEF)))?;
    let id = bga_read(0);
    if !(0xB0C0..=0xB0C5).contains(&id) {
        return None;
    }
    let bar = dev.bar(0);
    if bar & 1 != 0 {
        return None;
    }
    bga_write(4, 0); // off
    bga_write(1, width as u16);
    bga_write(2, height as u16);
    bga_write(3, 32);
    bga_write(4, 0x41); // on, linear frame buffer
    if bga_read(1) != width as u16 || bga_read(2) != height as u16 {
        return None;
    }
    Some(Fb {
        addr: (bar & !0xF) as usize,
        width,
        height,
        pitch: width * 4,
        source: "Bochs adapter",
    })
}

/// Finds the frame buffer (`size`: the wanted size for the Bochs adapter), clears it and keeps
/// it; false without one. Below 4 GiB only: identity-mapped by `boot.rs`.
pub fn init(mb: &multiboot::BootInfo, size: (u32, u32)) -> bool {
    let fb = mb
        .framebuffer()
        .filter(|f| f.bpp == 32 && f.kind == 1 && f.addr + u64::from(f.pitch) * u64::from(f.height) <= 1 << 32)
        .map(|f| Fb {
            addr: f.addr as usize,
            width: f.width,
            height: f.height,
            pitch: f.pitch,
            source: "loader",
        })
        .or_else(|| bga(size.0, size.1));
    let Some(fb) = fb else { return false };
    // SAFETY: the device's memory, identity-mapped, `size()` bytes
    unsafe { core::ptr::write_bytes(fb.addr as *mut u8, 0, fb.size()) };
    // SAFETY: before the VM runs, one writer
    unsafe { FB = Some(fb) };
    true
}
