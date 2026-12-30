//! The disk's file system (`vm::diskfs` on the AHCI disk): mounted at boot as the VM's whole file
//! system (but `/dev`), committed at each `FSYNC` after a change and when the system stops.
//!
//! Command-line words: `nodisk` (files in memory only, the disk untouched), `disk-cut=N` (tests:
//! a simulated power cut, block writes after the first N are dropped).

use alloc::boxed::Box;
use alloc::vec::Vec;

use vm::diskfs::{DiskFs, Mounted};
use vm::fs::{self, Fs, MemFs};
use vm::sys::Mutex;

use crate::ahci::Ahci;

static DISK: Mutex<Option<DiskFs<Ahci>>> = Mutex::new(None);

/// Most bytes of files read from the disk at boot (they all live in memory).
const LIMIT: u64 = 256 << 20;

/// The VM's file system when the disk is mounted: every call goes to it.
struct DiskFiles;

impl Fs for DiskFiles {
    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        DISK.lock().unwrap().as_mut().map_or((-fs::EIO, Vec::new()), |d| d.call(op, a, b))
    }

    fn set_notifier(&mut self, n: fs::Notifier) {
        if let Some(d) = DISK.lock().unwrap().as_mut() {
            d.set_notifier(n);
        }
    }

    fn busy(&self) -> bool {
        DISK.lock().unwrap().as_ref().is_some_and(|d| d.busy())
    }
}

/// A key for the change detection of the file system: unpredictable enough from outside (time
/// stamp counter at boot, wall clock).
fn key() -> (u64, u64) {
    let t = crate::cpu::rdtsc();
    (
        t.rotate_left(17) ^ 0x9E37_79B9_7F4A_7C15,
        crate::wall_ns() ^ t.wrapping_mul(0xBF58_476D_1CE4_E5B9),
    )
}

/// The VM's file system: the disk's, mounted into `mem`, or `mem` alone (no disk, `nodisk`, or a
/// disk that is not ours: it is never written then).
pub fn files(mem: impl Fn() -> MemFs, has_word: impl Fn(&str) -> bool, cut: Option<u64>) -> Box<dyn Fs> {
    if has_word("nodisk") {
        crate::println!("st-os: disk not used (nodisk)");
        return Box::new(mem());
    }
    let Some(mut disk) = Ahci::init() else {
        crate::println!("st-os: no disk");
        return Box::new(mem());
    };
    disk.cut_after = cut;
    crate::println!("st-os: disk {} ({} MiB)", disk.model, disk.sectors() >> 11);
    match DiskFs::mount(disk, mem(), key(), LIMIT) {
        Ok((d, how)) => {
            let (total, free) = d.space();
            match how {
                Mounted::Blank => crate::println!("st-os: disk blank: a new file system"),
                Mounted::Generation(g) => {
                    crate::println!("st-os: disk mounted (generation {g}, {} of {} MiB free)", free >> 20, total >> 20)
                }
            }
            *DISK.lock().unwrap() = Some(d);
            Box::new(DiskFiles)
        }
        Err(e) => {
            crate::println!("st-os: disk not mounted ({e}): files in memory only");
            Box::new(mem())
        }
    }
}

/// A file of the mounted disk (the boot image).
pub fn read(path: &str) -> Option<Vec<u8>> {
    let mut d = DISK.lock().unwrap();
    let (n, bytes) = d.as_mut()?.mem().call(fs::READ_FILE, path.as_bytes(), b"");
    (n >= 0).then_some(bytes)
}

/// Commits the last changes (the system stops).
pub fn sync() {
    let mut d = DISK.lock().unwrap();
    let Some(d) = d.as_mut() else { return };
    let before = d.generation();
    match d.sync() {
        Ok(()) if d.generation() != before => crate::println!("st-os: disk synced (generation {})", d.generation()),
        Ok(()) => {}
        Err(e) => crate::println!("st-os: disk not synced: {e}"),
    }
    crate::println!(
        "st-os: disk: {} interrupts",
        crate::ahci::INTERRUPTS.load(core::sync::atomic::Ordering::Relaxed)
    );
}
