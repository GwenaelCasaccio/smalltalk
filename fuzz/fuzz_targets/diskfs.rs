//! Disk file system of the bare-metal system (`vm::diskfs`, epic #81): forged metadata behind a
//! valid superblock mounts or fails with `DiskError` (never a panic), and a mounted disk commits a
//! change and mounts again with the same files.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    vm::diskfs::fuzz_check(data);
});
