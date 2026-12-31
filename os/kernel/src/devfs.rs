//! The VM's file system: the files (in memory, `MemFs`, or kept on the disk, `disk.rs`) plus device files under `/dev`, the way
//! Smalltalk reaches the screen and the input devices (no new primitive):
//! - `/dev/fb0`: the frame buffer, bytes B G R x row after row (`pitch` bytes each): written
//!   with `WRITE_AT` (`position bytes`), read with `READ_AT`; its size is `pitch × height`;
//! - `/dev/fbinfo`: `width height pitch`; writing `mode` makes the kernel take the mode the Bochs
//!   adapter is in after Smalltalk programmed it (#623, `fb::reread`);
//! - `/dev/fbsum`: the checksum of the screen, the display helper's (FNV-1a 32 bits of the B G R
//!   bytes of every pixel, `DisplaySimulator class>>checksumOf:`), computed here since Smalltalk
//!   takes minutes for it without a JIT;
//! - `/dev/checksum`: the same checksum of other pixels (a `Form`'s bits): written, then read
//!   (tests: the screen against the image the desktop painted);
//! - `/dev/kbd`, `/dev/mouse`: reading drains the bytes received from the PS/2 keyboard (scan
//!   codes, set 1) and mouse (3-byte packets) since the last read (only with the Rust driver,
//!   `rustdrv=ps2`);
//! - `/dev/port`, `/dev/irqN`: I/O ports and interrupt lines for drivers in Smalltalk (`hw.rs`).

use alloc::vec::Vec;

use alloc::boxed::Box;

use vm::fs::{self, Fs};

use crate::{fb, ps2};

pub struct DevFs {
    files: Box<dyn Fs>,
    /// Checksum of the last pixels written to `/dev/checksum`.
    sum: u32,
}

const DEV: &str = "/dev";

impl DevFs {
    pub fn new(files: Box<dyn Fs>) -> DevFs {
        DevFs { files, sum: FNV_START }
    }

    fn names() -> Vec<&'static str> {
        let mut v = alloc::vec!["checksum"];
        if fb::get().is_some() {
            v.extend(["fb0", "fbinfo", "fbsum"]);
        }
        if ps2::present() {
            v.extend(["kbd", "mouse"]);
        }
        v.extend(crate::hw::names());
        v.extend(crate::net::names());
        v
    }

    fn device(&mut self, op: u64, name: &str, b: &[u8]) -> (i64, Vec<u8>) {
        let err = |e: i64| (-e, Vec::new());
        let data = |d: Vec<u8>| (d.len() as i64, d);
        if name.is_empty() {
            return match op {
                fs::STAT_KIND | fs::LSTAT_KIND => (1, Vec::new()),
                fs::READDIR => {
                    let mut out = Vec::new();
                    for n in Self::names() {
                        out.extend_from_slice(n.as_bytes());
                        out.push(0);
                    }
                    data(out)
                }
                _ => err(fs::EPERM),
            };
        }
        if let Some(r) = crate::hw::call(op, name, b) {
            return r;
        }
        if let Some(r) = crate::net::device(op, name, b) {
            return r;
        }
        if !Self::names().contains(&name) {
            return err(fs::ENOENT);
        }
        match (op, name) {
            (fs::STAT_KIND | fs::LSTAT_KIND, _) => (0, Vec::new()),
            (fs::STAT_SIZE, "fb0") => (fb::get().map_or(0, |f| f.size()) as i64, Vec::new()),
            (fs::STAT_SIZE, _) => (0, Vec::new()),
            (fs::READ_FILE, "fbinfo") => {
                let f = fb::get().expect("listed");
                data(alloc::format!("{} {} {}", f.width, f.height, f.pitch).into_bytes())
            }
            // the Bochs adapter's mode changed from Smalltalk (#623): the frame buffer follows
            (fs::WRITE_FILE, "fbinfo") if b == b"mode" => {
                if crate::hw::rust_driver("fb") || !fb::reread() {
                    return err(fs::EINVAL);
                }
                (0, Vec::new())
            }
            (fs::WRITE_FILE, "checksum") => {
                self.sum = pixels_checksum(FNV_START, b);
                (0, Vec::new())
            }
            (fs::READ_FILE, "checksum") => data(alloc::format!("{}", self.sum).into_bytes()),
            (fs::READ_FILE, "fbsum") => data(alloc::format!("{}", checksum(fb::get().expect("listed"))).into_bytes()),
            (fs::READ_FILE, "kbd") => {
                ps2::KEYBOARD_LATENCY.take();
                data(core::iter::from_fn(|| ps2::KEYBOARD.pop()).collect())
            }
            (fs::READ_FILE, "mouse") => {
                ps2::MOUSE_LATENCY.take();
                data(core::iter::from_fn(|| ps2::MOUSE.pop()).collect())
            }
            (fs::READ_AT, "fb0") => {
                let f = fb::get().expect("listed");
                let Some((pos, len)) = fs::parse_range(b) else {
                    return err(fs::EINVAL);
                };
                let start = (pos as usize).min(f.size());
                let end = start.saturating_add(len as usize).min(f.size());
                // SAFETY: inside the frame buffer, identity-mapped
                data(unsafe { core::slice::from_raw_parts((f.addr + start) as *const u8, end - start) }.to_vec())
            }
            (fs::WRITE_AT, "fb0") => {
                let f = fb::get().expect("listed");
                let Some((pos, bytes)) = fs::parse_write_at(b) else {
                    return err(fs::EINVAL);
                };
                if pos.saturating_add(bytes.len() as u64) > f.size() as u64 {
                    return err(fs::EFBIG);
                }
                // SAFETY: inside the frame buffer (checked above), identity-mapped
                unsafe { core::ptr::copy_nonoverlapping(bytes.as_ptr(), (f.addr + pos as usize) as *mut u8, bytes.len()) };
                (bytes.len() as i64, Vec::new())
            }
            _ => err(fs::EPERM),
        }
    }
}

const FNV_START: u32 = 2_166_136_261;

/// FNV-1a (32 bits) continued over the B G R bytes of pixels B G R x (every fourth byte skipped).
fn pixels_checksum(mut h: u32, bytes: &[u8]) -> u32 {
    for (i, &b) in bytes.iter().enumerate() {
        if i % 4 != 3 {
            h = (h ^ u32::from(b)).wrapping_mul(16_777_619);
        }
    }
    h
}

/// The checksum of the screen, row after row.
fn checksum(f: fb::Fb) -> u32 {
    (0..f.height as usize).fold(FNV_START, |h, y| {
        // SAFETY: a row of the frame buffer, identity-mapped
        pixels_checksum(h, unsafe {
            core::slice::from_raw_parts((f.addr + y * f.pitch as usize) as *const u8, f.width as usize * 4)
        })
    })
}

impl Fs for DevFs {
    fn set_notifier(&mut self, n: fs::Notifier) {
        crate::net::set_notifier(n.clone());
        crate::hw::set_notifier(n.clone());
        self.files.set_notifier(n);
    }

    fn busy(&self) -> bool {
        self.files.busy() || crate::net::busy() || crate::hw::busy()
    }

    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        crate::hw::poll();
        if let Some(r) = crate::net::call(op, a, b) {
            return r;
        }
        if op == fs::CRYPTO {
            // random bytes from the processor (`random N`), the rest computed by the core
            let cmd = core::str::from_utf8(a).unwrap_or("");
            return vm::net::crypto(cmd, b, &mut crate::cpu::random_fill);
        }
        if let Ok(path) = core::str::from_utf8(a) {
            if path == DEV {
                return self.device(op, "", b);
            }
            if let Some(name) = path.strip_prefix("/dev/") {
                return self.device(op, name, b);
            }
        }
        self.files.call(op, a, b)
    }
}
