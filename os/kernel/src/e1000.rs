//! Intel PRO/1000 network card (82540EM, `8086:100e`: QEMU's `e1000`, VirtualBox's "Intel
//! PRO/1000 MT Desktop"): two rings of 32 descriptors with 2 KiB buffers, the frames moved by DMA.
//! It is the `smoltcp` device of the network stack (`net.rs`), polled when the system is idle and
//! at each network operation; its interrupt (received frame, link change) only wakes the
//! processor sooner.

use alloc::alloc::{Layout, alloc_zeroed};
use core::sync::atomic::{AtomicU64, AtomicUsize, Ordering};

use smoltcp::phy::{self, Device, DeviceCapabilities, Medium};
use smoltcp::time::Instant;

use crate::{cpu, pci};

const CTRL: usize = 0x0000;
const STATUS: usize = 0x0008;
const ICR: usize = 0x00C0;
const IMS: usize = 0x00D0;
const IMC: usize = 0x00D8;
const RCTL: usize = 0x0100;
const TCTL: usize = 0x0400;
const TIPG: usize = 0x0410;
const RDBAL: usize = 0x2800;
const RDBAH: usize = 0x2804;
const RDLEN: usize = 0x2808;
const RDH: usize = 0x2810;
const RDT: usize = 0x2818;
const TDBAL: usize = 0x3800;
const TDBAH: usize = 0x3804;
const TDLEN: usize = 0x3808;
const TDH: usize = 0x3810;
const TDT: usize = 0x3818;
const MTA: usize = 0x5200;
const RAL: usize = 0x5400;
const RAH: usize = 0x5404;

const RING: usize = 32;
const BUF: usize = 2048;
/// Descriptor done, end of packet.
const DD: u8 = 1;
const EOP: u8 = 2;

static REGS: AtomicUsize = AtomicUsize::new(0);
static IRQ: AtomicUsize = AtomicUsize::new(0xFF);
pub static INTERRUPTS: AtomicU64 = AtomicU64::new(0);

fn rd(base: usize, off: usize) -> u32 {
    // SAFETY: a register of the card's memory, identity-mapped
    unsafe { core::ptr::read_volatile((base + off) as *const u32) }
}

fn wr(base: usize, off: usize, v: u32) {
    // SAFETY: as above
    unsafe { core::ptr::write_volatile((base + off) as *mut u32, v) }
}

pub fn irq() -> Option<u8> {
    match IRQ.load(Ordering::Relaxed) {
        0xFF => None,
        n => Some(n as u8),
    }
}

/// Interrupt handler: reading the cause acknowledges it (the frames are taken at the next poll).
pub fn interrupt() {
    let base = REGS.load(Ordering::Relaxed);
    if base != 0 {
        rd(base, ICR);
        INTERRUPTS.fetch_add(1, Ordering::Relaxed);
    }
}

#[repr(C)]
#[derive(Clone, Copy)]
struct Desc {
    addr: u64,
    len: u16,
    /// receive: checksum; transmit: checksum offset and command
    csum_or_cso_cmd: u16,
    status: u8,
    errors_or_css: u8,
    special: u16,
}

pub struct E1000 {
    base: usize,
    rx: *mut Desc,
    tx: *mut Desc,
    rx_bufs: *mut u8,
    tx_bufs: *mut u8,
    rx_next: usize,
    tx_next: usize,
    pub mac: [u8; 6],
    /// Frames received and sent.
    pub received: u64,
    pub sent: u64,
}

// SAFETY: one processor; the rings belong to this value only
unsafe impl Send for E1000 {}

fn page_alloc(size: usize) -> Option<*mut u8> {
    // SAFETY: a valid layout; zeroed memory the card owns for ever
    let p = unsafe { alloc_zeroed(Layout::from_size_align(size, 4096).ok()?) };
    (!p.is_null()).then_some(p)
}

impl E1000 {
    pub fn init() -> Option<E1000> {
        let d = pci::devices().find(|d| d.vendor == 0x8086 && matches!(d.device, 0x100E | 0x100F | 0x10D3 | 0x153A))?;
        d.enable_dma();
        let base = (d.bar(0) & !0xF) as usize;
        if base == 0 {
            return None;
        }
        // reset, then link up
        wr(base, IMC, 0xFFFF_FFFF);
        wr(base, CTRL, rd(base, CTRL) | (1 << 26));
        let end = cpu::monotonic_ns() + 100_000_000;
        while rd(base, CTRL) & (1 << 26) != 0 && cpu::monotonic_ns() < end {
            core::hint::spin_loop();
        }
        wr(base, IMC, 0xFFFF_FFFF);
        rd(base, ICR);
        wr(
            base,
            CTRL,
            (rd(base, CTRL) | (1 << 6) | (1 << 5)) & !((1 << 3) | (1 << 31) | (1 << 7)),
        );
        let (lo, hi) = (rd(base, RAL), rd(base, RAH));
        let mac = [
            lo as u8,
            (lo >> 8) as u8,
            (lo >> 16) as u8,
            (lo >> 24) as u8,
            hi as u8,
            (hi >> 8) as u8,
        ];
        // receive address valid, no multicast filter
        wr(base, RAH, hi | (1 << 31));
        for i in 0..128 {
            wr(base, MTA + 4 * i, 0);
        }
        let rx = page_alloc(RING * 16)? as *mut Desc;
        let tx = page_alloc(RING * 16)? as *mut Desc;
        let rx_bufs = page_alloc(RING * BUF)?;
        let tx_bufs = page_alloc(RING * BUF)?;
        for i in 0..RING {
            // SAFETY: inside the rings just allocated
            unsafe {
                (*rx.add(i)).addr = rx_bufs.add(i * BUF) as u64;
                (*tx.add(i)).addr = tx_bufs.add(i * BUF) as u64;
                (*tx.add(i)).status = DD;
            }
        }
        wr(base, RDBAL, rx as u64 as u32);
        wr(base, RDBAH, (rx as u64 >> 32) as u32);
        wr(base, RDLEN, (RING * 16) as u32);
        wr(base, RDH, 0);
        wr(base, RDT, (RING - 1) as u32);
        // receiver on, broadcast accepted, 2 KiB buffers, CRC stripped
        wr(base, RCTL, (1 << 1) | (1 << 15) | (1 << 26));
        wr(base, TDBAL, tx as u64 as u32);
        wr(base, TDBAH, (tx as u64 >> 32) as u32);
        wr(base, TDLEN, (RING * 16) as u32);
        wr(base, TDH, 0);
        wr(base, TDT, 0);
        // transmitter on, pad short packets, collision threshold and distance
        wr(base, TCTL, (1 << 1) | (1 << 3) | (0x0F << 4) | (0x40 << 12));
        wr(base, TIPG, 0x0060_200A);
        REGS.store(base, Ordering::Relaxed);
        let line = d.irq_line();
        if line < 16 {
            IRQ.store(usize::from(line), Ordering::Relaxed);
            cpu::unmask_device_irq(line);
            // received frame (timer), link status change
            wr(base, IMS, (1 << 7) | (1 << 2));
        }
        Some(E1000 {
            base,
            rx,
            tx,
            rx_bufs,
            tx_bufs,
            rx_next: 0,
            tx_next: 0,
            mac,
            received: 0,
            sent: 0,
        })
    }

    pub fn link_up(&self) -> bool {
        rd(self.base, STATUS) & 2 != 0
    }

    fn rx_desc(&mut self) -> &mut Desc {
        // SAFETY: an index of the ring
        unsafe { &mut *self.rx.add(self.rx_next) }
    }
}

/// Tokens of `smoltcp`: a receive token and the transmit token given with it both reach the card
/// (they touch different rings), hence a pointer rather than two `&mut`.
pub struct Rx<'a> {
    dev: *mut E1000,
    _life: core::marker::PhantomData<&'a mut E1000>,
}

pub struct Tx<'a> {
    dev: *mut E1000,
    _life: core::marker::PhantomData<&'a mut E1000>,
}

impl phy::RxToken for Rx<'_> {
    fn consume<R, F: FnOnce(&[u8]) -> R>(self, f: F) -> R {
        // SAFETY: the card outlives the token; only the receive ring is touched here
        let dev = unsafe { &mut *self.dev };
        let i = dev.rx_next;
        let len = usize::from(dev.rx_desc().len).min(BUF);
        // SAFETY: the buffer of descriptor i, filled by the card (DD seen in `receive`)
        let r = f(unsafe { core::slice::from_raw_parts(dev.rx_bufs.add(i * BUF), len) });
        dev.rx_desc().status = 0;
        dev.rx_next = (i + 1) % RING;
        dev.received += 1;
        // the descriptor goes back to the card
        wr(dev.base, RDT, i as u32);
        r
    }
}

impl phy::TxToken for Tx<'_> {
    fn consume<R, F: FnOnce(&mut [u8]) -> R>(self, len: usize, f: F) -> R {
        // SAFETY: the card outlives the token; only the transmit ring is touched here
        let dev = unsafe { &mut *self.dev };
        let i = dev.tx_next;
        let len = len.min(BUF);
        // a reply token comes without checking the ring: let the card finish that descriptor
        let end = cpu::monotonic_ns() + 10_000_000;
        // SAFETY: descriptor i of the ring
        while unsafe { core::ptr::read_volatile(&(*dev.tx.add(i)).status) } & DD == 0 && cpu::monotonic_ns() < end {
            core::hint::spin_loop();
        }
        // SAFETY: the buffer of descriptor i (free: DD seen in `transmit`, or the reply to a
        // received frame, whose descriptor smoltcp takes only once)
        let r = f(unsafe { core::slice::from_raw_parts_mut(dev.tx_bufs.add(i * BUF), len) });
        // SAFETY: descriptor i of the ring
        let d = unsafe { &mut *dev.tx.add(i) };
        d.len = len as u16;
        // end of packet, insert the CRC, report status
        d.csum_or_cso_cmd = u16::from(1u8 | 2 | 8) << 8;
        d.status = 0;
        core::sync::atomic::fence(Ordering::SeqCst);
        dev.tx_next = (i + 1) % RING;
        dev.sent += 1;
        wr(dev.base, TDT, dev.tx_next as u32);
        r
    }
}

impl Device for E1000 {
    type RxToken<'a> = Rx<'a>;
    type TxToken<'a> = Tx<'a>;

    fn receive(&mut self, _t: Instant) -> Option<(Rx<'_>, Tx<'_>)> {
        // SAFETY: descriptor rx_next of the ring, written by the card
        let d = unsafe { core::ptr::read_volatile(self.rx.add(self.rx_next)) };
        if d.status & DD == 0 {
            return None;
        }
        if d.status & EOP == 0 || d.errors_or_css != 0 {
            // a frame over several buffers (never with 2 KiB buffers and a 1500 MTU) or in error:
            // dropped
            let i = self.rx_next;
            self.rx_desc().status = 0;
            self.rx_next = (i + 1) % RING;
            wr(self.base, RDT, i as u32);
            return None;
        }
        let me = self as *mut E1000;
        let life = core::marker::PhantomData;
        Some((Rx { dev: me, _life: life }, Tx { dev: me, _life: life }))
    }

    fn transmit(&mut self, _t: Instant) -> Option<Tx<'_>> {
        // SAFETY: descriptor tx_next of the ring, written by the card
        let free = unsafe { core::ptr::read_volatile(&(*self.tx.add(self.tx_next)).status) } & DD != 0;
        free.then_some(Tx {
            dev: self,
            _life: core::marker::PhantomData,
        })
    }

    fn capabilities(&self) -> DeviceCapabilities {
        let mut c = DeviceCapabilities::default();
        c.medium = Medium::Ethernet;
        c.max_transmission_unit = 1514;
        c.max_burst_size = Some(RING / 2);
        c
    }
}
