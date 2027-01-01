//! The packet file (`/dev/netif`, #624): the network card driven from Smalltalk (`E1000Driver`,
//! `os/st/hardware.st`) hands its frames to the kernel's stack (`smoltcp`, `net.rs`) and takes
//! the stack's frames to send, while the stack itself is still the kernel's (until the Smalltalk
//! stack replaces it, epic #631). `rustdrv=e1000` keeps the Rust driver (`e1000.rs`) instead.
//!
//! - Writing `up MAC` (`52:54:00:12:34:56`) when the driver has set the card up: the stack is made
//!   (or kept, after a restart of the driver: its sockets survive) with that address and starts
//!   DHCP (or the static address of the command line).
//! - Writing frames: one or more records `[length: 2 bytes, little-endian][frame]` (at most 64
//!   frames of 14 to 2048 bytes; a malformed write is refused whole): they go to the stack's
//!   receive queue (at most `QUEUE` frames: the oldest dropped beyond), and the stack is polled.
//! - Its size (`STAT_SIZE`): the frames waiting to be sent.
//! - Reading: the frames the stack wants sent, the same records (at most 64 per read; the rest at
//!   the next read). When frames wait, the VM gets an event tagged `i32` (a line number above the
//!   real ones: `fs::irq_tag(32)`), which wakes the driver like an interrupt.
//! - Without the frames passing through Smalltalk (#624: copying bytes there costs more than
//!   the rest of the driver), between the stack and the driver's DMA buffers (`/dev/dmaK`):
//!   - writing `rx K OFF:LEN OFF:LEN …` (at most 64): the frames at those places of buffer K
//!     (each 14 to 2048 bytes, inside the buffer; a bad one refuses the write whole) go to the
//!     receive queue, as frames written;
//!   - writing `tx K OFF STRIDE N` (N at most 64, STRIDE 2048 at least): up to N frames to send
//!     copied to K at OFF, OFF + STRIDE…; the status is their number, the result their lengths
//!     (2 bytes each, little-endian); those not taken wait in the queue;
//!   - the same in binary (#631), so the driver does not print numbers: `rxb ` then K and BASE
//!     and records OFF LEN (each a little-endian `u32`; the frame at BASE + OFF), `txb ` then K,
//!     OFF, STRIDE and N.
//! - `/dev/netaddr`: the stack's address (`A.B.C.D/N`), empty while it has none.

use alloc::collections::VecDeque;
use alloc::vec::Vec;

use smoltcp::phy::{self, Device, DeviceCapabilities, Medium};
use smoltcp::time::Instant;

/// Frames kept in each direction.
pub const QUEUE: usize = 128;
/// Frames per read or write.
pub const BATCH: usize = 64;
/// The pseudo-line whose event says frames wait to be sent.
pub const LINE: u64 = 32;

/// Frame sizes accepted from the driver: an Ethernet header at least, a 2 KiB buffer at most.
const MIN: usize = 14;
const MAX: usize = 2048;

#[derive(Default)]
pub struct Netif {
    pub mac: [u8; 6],
    rx: VecDeque<Vec<u8>>,
    tx: VecDeque<Vec<u8>>,
    /// Frames received from the driver, sent to it, and dropped (queue full).
    pub received: u64,
    pub sent: u64,
    pub dropped: u64,
}

/// `MAC` as six hex bytes separated by `:`.
pub fn parse_mac(s: &str) -> Option<[u8; 6]> {
    let mut m = [0u8; 6];
    let mut parts = s.trim().split(':');
    for b in &mut m {
        let p = parts.next()?;
        if p.len() != 2 {
            return None;
        }
        *b = u8::from_str_radix(p, 16).ok()?;
    }
    parts.next().is_none().then_some(m)
}

/// The frames of a write (records `[len u16 LE][bytes]`), or `None` if any is malformed: the
/// records must fill the write exactly, each frame `MIN..=MAX` bytes, at most `BATCH` of them.
pub fn parse_frames(b: &[u8]) -> Option<Vec<&[u8]>> {
    let mut out = Vec::new();
    let mut rest = b;
    while !rest.is_empty() {
        if rest.len() < 2 || out.len() >= BATCH {
            return None;
        }
        let n = usize::from(u16::from_le_bytes([rest[0], rest[1]]));
        if !(MIN..=MAX).contains(&n) || rest.len() - 2 < n {
            return None;
        }
        out.push(&rest[2..2 + n]);
        rest = &rest[2 + n..];
    }
    Some(out)
}

/// A splice command (`rx …` or `tx …`, above).
pub enum Splice {
    Rx(usize, Vec<(usize, usize)>),
    Tx(usize, usize, usize, usize),
}

/// A little-endian `u32` at `i` of `b`.
fn u32_at(b: &[u8], i: usize) -> Option<usize> {
    let w = b.get(i..i.checked_add(4)?)?;
    Some(u32::from_le_bytes([w[0], w[1], w[2], w[3]]) as usize)
}

pub fn parse_splice(b: &[u8]) -> Option<Splice> {
    // the binary forms (#631: built in Smalltalk with a few word writes instead of printing
    // numbers): `rxb ` K BASE then records OFF LEN (u32 each, little-endian; a frame at BASE + OFF);
    // `txb ` K OFF STRIDE N
    if let Some(r) = b.strip_prefix(b"rxb ") {
        let (k, base) = (u32_at(r, 0)?, u32_at(r, 4)?);
        let recs = &r[8..];
        if !recs.len().is_multiple_of(8) || recs.len() / 8 > BATCH {
            return None;
        }
        let mut v = Vec::with_capacity(recs.len() / 8);
        for rec in recs.as_chunks::<8>().0 {
            let (o, l) = (u32_at(rec, 0)?, u32_at(rec, 4)?);
            if !(MIN..=MAX).contains(&l) {
                return None;
            }
            v.push((base.checked_add(o)?, l));
        }
        return Some(Splice::Rx(k, v));
    }
    if let Some(r) = b.strip_prefix(b"txb ") {
        if r.len() != 16 {
            return None;
        }
        let (k, off, stride, n) = (u32_at(r, 0)?, u32_at(r, 4)?, u32_at(r, 8)?, u32_at(r, 12)?);
        return (stride >= MAX && n <= BATCH).then_some(Splice::Tx(k, off, stride, n));
    }
    let t = core::str::from_utf8(b).ok()?;
    let mut w = t.split_ascii_whitespace();
    let kind = w.next()?;
    let k: usize = w.next()?.parse().ok()?;
    match kind {
        "rx" => {
            let mut v = Vec::new();
            for item in w {
                if v.len() >= BATCH {
                    return None;
                }
                let (o, l) = item.split_once(':')?;
                let (o, l): (usize, usize) = (o.parse().ok()?, l.parse().ok()?);
                if !(MIN..=MAX).contains(&l) {
                    return None;
                }
                v.push((o, l));
            }
            Some(Splice::Rx(k, v))
        }
        "tx" => {
            let off: usize = w.next()?.parse().ok()?;
            let stride: usize = w.next()?.parse().ok()?;
            let n: usize = w.next()?.parse().ok()?;
            (w.next().is_none() && stride >= MAX && n <= BATCH).then_some(Splice::Tx(k, off, stride, n))
        }
        _ => None,
    }
}

impl Netif {
    /// One frame to send, for the driver's buffer (at most `MAX` bytes).
    pub fn pop_sent(&mut self) -> Option<Vec<u8>> {
        self.tx.pop_front()
    }

    pub fn new(mac: [u8; 6]) -> Netif {
        Netif { mac, ..Netif::default() }
    }

    /// Frames from the driver (already checked by `parse_frames`).
    pub fn push_received(&mut self, frames: &[&[u8]]) {
        for f in frames {
            if self.rx.len() >= QUEUE {
                self.rx.pop_front();
                self.dropped += 1;
            }
            self.rx.push_back(f.to_vec());
            self.received += 1;
        }
    }

    /// Frames for the driver, as records.
    pub fn take_sent(&mut self) -> Vec<u8> {
        let mut out = Vec::new();
        for _ in 0..BATCH {
            let Some(f) = self.tx.pop_front() else { break };
            out.extend_from_slice(&(f.len() as u16).to_le_bytes());
            out.extend_from_slice(&f);
        }
        out
    }

    pub fn has_sent(&self) -> bool {
        !self.tx.is_empty()
    }

    pub fn waiting(&self) -> usize {
        self.tx.len()
    }
}

pub struct Rx(Vec<u8>);

/// Copies `len` bytes from `src` (DMA memory, which the device may write meanwhile: volatile).
///
/// # Safety
/// `src..src + len` is readable.
pub unsafe fn read_volatile_bytes(src: usize, len: usize) -> Vec<u8> {
    // SAFETY: as the caller promises
    (0..len)
        .map(|i| unsafe { core::ptr::read_volatile((src + i) as *const u8) })
        .collect()
}

/// Copies `b` to `dst` (DMA memory).
///
/// # Safety
/// `dst..dst + b.len()` is writable.
pub unsafe fn write_volatile_bytes(dst: usize, b: &[u8]) {
    for (i, &c) in b.iter().enumerate() {
        // SAFETY: as the caller promises
        unsafe { core::ptr::write_volatile((dst + i) as *mut u8, c) };
    }
}

pub struct Tx<'a>(&'a mut VecDeque<Vec<u8>>, &'a mut u64);

impl phy::RxToken for Rx {
    fn consume<R, F: FnOnce(&[u8]) -> R>(self, f: F) -> R {
        f(&self.0)
    }
}

impl phy::TxToken for Tx<'_> {
    fn consume<R, F: FnOnce(&mut [u8]) -> R>(self, len: usize, f: F) -> R {
        let mut v = alloc::vec![0u8; len.min(MAX)];
        let r = f(&mut v);
        self.0.push_back(v);
        *self.1 += 1;
        r
    }
}

impl Device for Netif {
    type RxToken<'a> = Rx;
    type TxToken<'a> = Tx<'a>;

    fn receive(&mut self, _t: Instant) -> Option<(Rx, Tx<'_>)> {
        if self.tx.len() >= QUEUE {
            return None;
        }
        let f = self.rx.pop_front()?;
        Some((Rx(f), Tx(&mut self.tx, &mut self.sent)))
    }

    fn transmit(&mut self, _t: Instant) -> Option<Tx<'_>> {
        (self.tx.len() < QUEUE).then_some(Tx(&mut self.tx, &mut self.sent))
    }

    fn capabilities(&self) -> DeviceCapabilities {
        let mut c = DeviceCapabilities::default();
        c.medium = Medium::Ethernet;
        c.max_transmission_unit = 1514;
        c.max_burst_size = Some(BATCH / 2);
        c
    }
}
