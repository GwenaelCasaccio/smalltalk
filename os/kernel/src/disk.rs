//! The disk's file system (`vm::diskfs` on the AHCI disk): mounted at boot as the VM's whole file
//! system (but `/dev`), committed at each `FSYNC` after a change and when the system stops.
//!
//! Command-line words: `nodisk` (files in memory only, the disk untouched), `disk-cut=N` (tests:
//! a simulated power cut, block writes after the first N are dropped).
//!
//! The end of the disk is the kernel's own area (`vm::diskfs::host_area`, #585), outside the file
//! system: the file system sees the disk through `Head`, which refuses any block beyond it, so no
//! file operation of Smalltalk can read or write the area. It keeps the native code cache: regions
//! compiled at earlier boots, run in ring 0 (a file capability must never become code execution
//! in the kernel); its bytes are checked (SHA-256 of a header and of the data) when read. A disk
//! formatted on its whole size before the area existed has none.

use alloc::boxed::Box;
use alloc::vec::Vec;

use vm::diskfs::{DiskFs, Head, Mounted};
use vm::fs::{self, Fs, MemFs};
use vm::sys::Mutex;

use crate::ahci::Ahci;

static DISK: Mutex<Option<DiskFs<Head<Ahci>>>> = Mutex::new(None);
/// The kernel's area of the mounted disk: (first block, blocks).
static AREA: Mutex<Option<(u64, u64)>> = Mutex::new(None);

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
    use vm::diskfs::BlockDevice;
    let total = disk.blocks();
    let area = vm::diskfs::formatted_blocks(&mut disk)
        .ok()
        .and_then(|fs| vm::diskfs::host_area(total, fs));
    let head = Head {
        dev: disk,
        blocks: area.map_or(total, |a| a.0),
    };
    match DiskFs::mount(head, mem(), key(), LIMIT) {
        Ok((d, how)) => {
            let (total, free) = d.space();
            match how {
                Mounted::Blank => crate::println!("st-os: disk blank: a new file system"),
                Mounted::Generation(g) => {
                    crate::println!("st-os: disk mounted (generation {g}, {} of {} MiB free)", free >> 20, total >> 20)
                }
            }
            *DISK.lock().unwrap() = Some(d);
            match area {
                Some((_, n)) => crate::println!("st-os: kernel area at the end of the disk ({} MiB)", n >> 8),
                None => crate::println!("st-os: no kernel area on this disk (its file system takes it whole)"),
            }
            *AREA.lock().unwrap() = area;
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

/// The native code cache kept in the kernel's area: `None` without an area; inside, `None` if it
/// holds nothing yet, or why it is refused.
pub fn read_cache() -> Option<Result<Option<Vec<u8>>, alloc::string::String>> {
    let area = (*AREA.lock().unwrap())?;
    let mut d = DISK.lock().unwrap();
    let d = d.as_mut()?;
    Some(vm::diskfs::host_area_read(&mut d.device().dev, area).map_err(|e| e.0))
}

/// Bytes the kernel's area can hold at most (0 without one).
pub fn cache_room() -> usize {
    AREA.lock().unwrap().map_or(0, |(_, n)| (n as usize - 1) * vm::diskfs::BLOCK)
}

/// Keeps the native code cache in the kernel's area.
pub fn write_cache(data: &[u8]) -> Result<(), alloc::string::String> {
    let area = (*AREA.lock().unwrap()).ok_or("no kernel area")?;
    let mut d = DISK.lock().unwrap();
    let d = d.as_mut().ok_or("no disk")?;
    vm::diskfs::host_area_write(&mut d.device().dev, area, data).map_err(|e| e.0)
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
