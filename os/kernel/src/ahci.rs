//! SATA disk on an AHCI controller (the default disk controller of VirtualBox, built into the q35
//! machine of QEMU, `-device ahci` on its pc machine): reads and writes by DMA, the processor
//! waiting with `hlt` until the controller's interrupt (or the next timer tick) says the command
//! is done. The first port with a disk of the first controller that has one is used; it is the
//! `BlockDevice` of the file system (`vm::diskfs`). Other controllers are left to drivers in
//! Smalltalk (`AhciDriver`, #629).
//!
//! Memory is identity-mapped and below 4 GiB, so the controller is given the kernel's own
//! addresses: a command list, a received-FIS area and one command table, and a bounce buffer of
//! `BOUNCE` bytes (one physical region per command).

use alloc::alloc::{Layout, alloc_zeroed};
use core::sync::atomic::{AtomicU64, AtomicUsize, Ordering};

use vm::diskfs::{BLOCK, BlockDevice, DiskError};

use crate::{cpu, pci};

const SECTOR: usize = 512;
/// Bytes moved by one command at most (2048 sectors).
const BOUNCE: usize = 1 << 20;
/// Longest wait for one command.
const TIMEOUT_NS: u64 = 10_000_000_000;

// HBA registers
const GHC: usize = 0x04;
const HBA_IS: usize = 0x08;
const PI: usize = 0x0C;
// port registers (from 0x100 + 0x80 × port)
const P_CLB: usize = 0x00;
const P_CLBU: usize = 0x04;
const P_FB: usize = 0x08;
const P_FBU: usize = 0x0C;
const P_IS: usize = 0x10;
const P_IE: usize = 0x14;
const P_CMD: usize = 0x18;
const P_TFD: usize = 0x20;
const P_SIG: usize = 0x24;
const P_SSTS: usize = 0x28;
const P_SERR: usize = 0x30;
const P_CI: usize = 0x38;
const CMD_ST: u32 = 1;
const CMD_FRE: u32 = 1 << 4;
const CMD_FR: u32 = 1 << 14;
const CMD_CR: u32 = 1 << 15;
/// Task file error (port interrupt status).
const IS_TFES: u32 = 1 << 30;
const SIG_ATA: u32 = 0x0000_0101;

const ATA_READ_DMA_EXT: u8 = 0x25;
const ATA_WRITE_DMA_EXT: u8 = 0x35;
const ATA_FLUSH_CACHE_EXT: u8 = 0xEA;
const ATA_IDENTIFY: u8 = 0xEC;

/// Port registers of the disk in use (0: none), for the interrupt handler.
static PORT_REGS: AtomicUsize = AtomicUsize::new(0);
static HBA_REGS: AtomicUsize = AtomicUsize::new(0);
/// The controller in use, `bus << 16 | device << 8 | function` (`usize::MAX`: none).
static CONTROLLER: AtomicUsize = AtomicUsize::new(usize::MAX);

/// Is this function the controller of the kernel's disk?
pub fn is_controller(d: &pci::Device) -> bool {
    CONTROLLER.load(Ordering::Relaxed) == (u32::from(d.bus) << 16 | u32::from(d.dev) << 8 | u32::from(d.func)) as usize
}

/// Interrupts received from the controller.
pub static INTERRUPTS: AtomicU64 = AtomicU64::new(0);
/// Its interrupt line (0xFF: none).
static IRQ: AtomicUsize = AtomicUsize::new(0xFF);

fn rd(base: usize, off: usize) -> u32 {
    // SAFETY: a register of the controller's memory, identity-mapped
    unsafe { core::ptr::read_volatile((base + off) as *const u32) }
}

fn wr(base: usize, off: usize, v: u32) {
    // SAFETY: as above
    unsafe { core::ptr::write_volatile((base + off) as *mut u32, v) }
}

/// The controller's interrupt line, if a disk is in use.
pub fn irq() -> Option<u8> {
    match IRQ.load(Ordering::Relaxed) {
        0xFF => None,
        n => Some(n as u8),
    }
}

/// Interrupt handler: acknowledges the port and the controller (the line is level-triggered).
pub fn interrupt() {
    let (port, hba) = (PORT_REGS.load(Ordering::Relaxed), HBA_REGS.load(Ordering::Relaxed));
    if port == 0 {
        return;
    }
    let is = rd(port, P_IS);
    wr(port, P_IS, is);
    wr(hba, HBA_IS, rd(hba, HBA_IS));
    INTERRUPTS.fetch_add(1, Ordering::Relaxed);
}

pub struct Ahci {
    port: usize,
    /// Command list (1 KiB), received FIS (256 B), command table (256 B), one page.
    ctl: *mut u8,
    bounce: *mut u8,
    sectors: u64,
    /// Simulated power cut (`disk-cut=N` on the command line, tests): block writes after the
    /// first N are dropped.
    pub cut_after: Option<u64>,
    written: u64,
    pub model: alloc::string::String,
}

// SAFETY: one processor; the buffers belong to this value only
unsafe impl Send for Ahci {}

fn wait_clear(port: usize, reg: usize, bits: u32) -> bool {
    let end = cpu::monotonic_ns() + 500_000_000;
    while rd(port, reg) & bits != 0 {
        if cpu::monotonic_ns() > end {
            return false;
        }
        core::hint::spin_loop();
    }
    true
}

impl Ahci {
    /// The first disk of the first AHCI controller of bus 0, set up; `None` without one.
    /// The first AHCI controller with a disk: the kernel's (the others are left to drivers in
    /// Smalltalk, #629).
    pub fn init() -> Option<Ahci> {
        pci::devices()
            .filter(|d| d.class == 1 && d.subclass == 6 && d.prog_if == 1)
            .find_map(|d| {
                let disk = Self::init_on(&d)?;
                CONTROLLER.store(
                    (u32::from(d.bus) << 16 | u32::from(d.dev) << 8 | u32::from(d.func)) as usize,
                    Ordering::Relaxed,
                );
                Some(disk)
            })
    }

    fn init_on(d: &pci::Device) -> Option<Ahci> {
        d.enable_dma();
        let hba = (d.bar(5) & !0xF) as usize;
        if hba == 0 {
            return None;
        }
        // AHCI mode, interrupts on
        wr(hba, GHC, rd(hba, GHC) | (1 << 31));
        let pi = rd(hba, PI);
        let port = (0..32).filter(|i| pi & (1 << i) != 0).map(|i| hba + 0x100 + 0x80 * i).find(|&p| {
            let ssts = rd(p, P_SSTS);
            ssts & 0xF == 3 && (ssts >> 8) & 0xF == 1 && rd(p, P_SIG) == SIG_ATA
        })?;
        // stop the port (the firmware may have used it), then give it our structures
        wr(port, P_CMD, rd(port, P_CMD) & !CMD_ST);
        if !wait_clear(port, P_CMD, CMD_CR) {
            return None;
        }
        wr(port, P_CMD, rd(port, P_CMD) & !CMD_FRE);
        if !wait_clear(port, P_CMD, CMD_FR) {
            return None;
        }
        // SAFETY: page-aligned, zeroed, never freed (the controller owns them)
        let (ctl, bounce) = unsafe {
            (
                alloc_zeroed(Layout::from_size_align(4096, 4096).ok()?),
                alloc_zeroed(Layout::from_size_align(BOUNCE, 4096).ok()?),
            )
        };
        if ctl.is_null() || bounce.is_null() {
            return None;
        }
        let a = ctl as u64;
        wr(port, P_CLB, a as u32);
        wr(port, P_CLBU, (a >> 32) as u32);
        wr(port, P_FB, (a + 1024) as u32);
        wr(port, P_FBU, ((a + 1024) >> 32) as u32);
        wr(port, P_SERR, 0xFFFF_FFFF);
        wr(port, P_IS, 0xFFFF_FFFF);
        wr(hba, HBA_IS, 0xFFFF_FFFF);
        // device-to-host register FIS, PIO setup, DMA setup, set device bits, descriptor done, error
        wr(port, P_IE, 0b10_1111 | IS_TFES);
        wr(port, P_CMD, rd(port, P_CMD) | CMD_FRE);
        if !wait_clear(port, P_TFD, 0x88) {
            return None;
        }
        wr(port, P_CMD, rd(port, P_CMD) | CMD_ST);
        PORT_REGS.store(port, Ordering::Relaxed);
        HBA_REGS.store(hba, Ordering::Relaxed);
        let line = d.irq_line();
        if line < 16 {
            IRQ.store(usize::from(line), Ordering::Relaxed);
            wr(hba, GHC, rd(hba, GHC) | 2);
            cpu::unmask_device_irq(line);
        }
        let mut disk = Ahci {
            port,
            ctl,
            bounce,
            sectors: 0,
            cut_after: None,
            written: 0,
            model: alloc::string::String::new(),
        };
        disk.command(ATA_IDENTIFY, 0, 0, false, SECTOR).ok()?;
        // SAFETY: the 512 bytes just received
        let id = unsafe { core::slice::from_raw_parts(bounce as *const u16, 256) };
        let lba48 = id[83] & (1 << 10) != 0;
        disk.sectors = if lba48 {
            (0..4).fold(0u64, |s, i| s | (u64::from(id[100 + i]) << (16 * i)))
        } else {
            u64::from(id[60]) | (u64::from(id[61]) << 16)
        };
        // logical sectors of 512 bytes only
        if id[106] & 0xC000 == 0x4000 && id[106] & (1 << 12) != 0 {
            return None;
        }
        let model: alloc::vec::Vec<u8> = id[27..47].iter().flat_map(|w| w.to_be_bytes()).collect();
        disk.model = alloc::string::String::from_utf8_lossy(&model).trim().into();
        Some(disk)
    }

    /// One command on slot 0: `bytes` moved through the bounce buffer (to the disk with `write`).
    fn command(&mut self, cmd: u8, lba: u64, count: u16, write: bool, bytes: usize) -> Result<(), DiskError> {
        let port = self.port;
        let base = self.ctl as u64;
        let table = base + 1024 + 256;
        // SAFETY: our page (see `init`): header 0 of the command list, then the command table
        unsafe {
            let h = self.ctl as *mut u32;
            let flags = 5 | if write { 1 << 6 } else { 0 } | if bytes > 0 { 1 << 16 } else { 0 };
            h.write_volatile(flags);
            h.add(1).write_volatile(0);
            h.add(2).write_volatile(table as u32);
            h.add(3).write_volatile((table >> 32) as u32);
            let t = table as *mut u8;
            core::ptr::write_bytes(t, 0, 256);
            let fis = [
                0x27,
                0x80,
                cmd,
                0,
                lba as u8,
                (lba >> 8) as u8,
                (lba >> 16) as u8,
                0x40,
                (lba >> 24) as u8,
                (lba >> 32) as u8,
                (lba >> 40) as u8,
                0,
                count as u8,
                (count >> 8) as u8,
                0,
                0,
            ];
            core::ptr::copy_nonoverlapping(fis.as_ptr(), t, fis.len());
            let prd = t.add(0x80) as *mut u32;
            let b = self.bounce as u64;
            prd.write_volatile(b as u32);
            prd.add(1).write_volatile((b >> 32) as u32);
            prd.add(3).write_volatile((bytes.max(2) as u32 - 1) | (1 << 31));
        }
        if !wait_clear(port, P_TFD, 0x88) {
            return Err(DiskError("disk busy".into()));
        }
        core::sync::atomic::fence(Ordering::SeqCst);
        wr(port, P_CI, 1);
        let end = cpu::monotonic_ns() + TIMEOUT_NS;
        loop {
            // interrupts off while testing, then `sti; hlt`: the interrupt cannot be missed
            cpu::cli();
            if rd(port, P_IS) & IS_TFES != 0 || rd(port, P_TFD) & 1 != 0 {
                cpu::sti();
                wr(port, P_IS, IS_TFES);
                return Err(DiskError(alloc::format!(
                    "disk error (command {cmd:#x}, status {:#x})",
                    rd(port, P_TFD)
                )));
            }
            if rd(port, P_CI) & 1 == 0 {
                cpu::sti();
                return Ok(());
            }
            if cpu::monotonic_ns() > end {
                cpu::sti();
                return Err(DiskError(alloc::format!("disk timeout (command {cmd:#x})")));
            }
            cpu::wait_interrupt();
        }
    }

    pub fn sectors(&self) -> u64 {
        self.sectors
    }
}

impl BlockDevice for Ahci {
    fn blocks(&self) -> u64 {
        self.sectors / (BLOCK / SECTOR) as u64
    }

    fn read(&mut self, block: u64, buf: &mut [u8]) -> Result<(), DiskError> {
        if block.saturating_add(buf.len().div_ceil(BLOCK) as u64) > self.blocks() {
            return Err(DiskError("read outside the disk".into()));
        }
        let mut lba = block * (BLOCK / SECTOR) as u64;
        for chunk in buf.chunks_mut(BOUNCE) {
            let n = chunk.len().div_ceil(SECTOR);
            self.command(ATA_READ_DMA_EXT, lba, n as u16, false, n * SECTOR)?;
            // SAFETY: the bytes the command just read
            chunk.copy_from_slice(unsafe { core::slice::from_raw_parts(self.bounce, chunk.len()) });
            lba += n as u64;
        }
        Ok(())
    }

    fn write(&mut self, block: u64, data: &[u8]) -> Result<(), DiskError> {
        if block.saturating_add(data.len().div_ceil(BLOCK) as u64) > self.blocks() {
            return Err(DiskError("write outside the disk".into()));
        }
        let mut b = block;
        for chunk in data.chunks(BOUNCE) {
            let blocks = chunk.len().div_ceil(BLOCK);
            let keep = match self.cut_after {
                Some(c) => c.saturating_sub(self.written).min(blocks as u64) as usize,
                None => blocks,
            };
            self.written += blocks as u64;
            if keep > 0 {
                let len = (keep * BLOCK).min(chunk.len());
                // SAFETY: the bounce buffer holds BOUNCE bytes; the end of the last block is zeroed
                unsafe {
                    core::ptr::copy_nonoverlapping(chunk.as_ptr(), self.bounce, len);
                    core::ptr::write_bytes(self.bounce.add(len), 0, keep * BLOCK - len);
                }
                let sectors = keep * BLOCK / SECTOR;
                self.command(ATA_WRITE_DMA_EXT, b * (BLOCK / SECTOR) as u64, sectors as u16, true, keep * BLOCK)?;
            }
            b += blocks as u64;
        }
        Ok(())
    }

    fn flush(&mut self) -> Result<(), DiskError> {
        self.command(ATA_FLUSH_CACHE_EXT, 0, 0, false, 0)
    }
}
