//! `st-os-mkimage OUT.img`: starts the bare-metal system's program on the host (same program,
//! boot items and fingerprint as `os/kernel`, see `os/recipe.rs`), from the kernel sources, until
//! it writes its image at the fixed point, and saves that image. The kernel then resumes it in
//! well under a second instead of loading the Smalltalk kernel without a JIT (minutes).
//!
//! `st-os-mkimage OUT.img --disk OUT.disk [MIB]` also writes a disk (raw, `MIB` MiB, 128 by
//! default) whose file system (`vm::diskfs`) holds the image as `/boot/st-os.img`: the kernel
//! boots from it without any module.

extern crate alloc;

use std::process::ExitCode;
use std::time::Instant;

include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

#[path = "../../recipe.rs"]
mod recipe;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (out, disk) = match args.as_slice() {
        [out] => (out.clone(), None),
        [out, flag, disk] if flag == "--disk" => (out.clone(), Some((disk.clone(), 128))),
        [out, flag, disk, mib] if flag == "--disk" && mib.parse::<u64>().is_ok_and(|m| m >= 1) => {
            (out.clone(), Some((disk.clone(), mib.parse().unwrap())))
        }
        _ => {
            eprintln!("usage: st-os-mkimage OUT.img [--disk OUT.disk [MIB]]");
            return ExitCode::from(2);
        }
    };
    let t0 = Instant::now();
    let mut vm = match recipe::make_vm(None, &recipe::Mode::Repl) {
        Ok(vm) => vm,
        Err(e) => {
            eprintln!("st-os-mkimage: {e}");
            return ExitCode::FAILURE;
        }
    };
    // the platform of the machine (`BareMetalPlatform`): its warm-up goes into the image
    vm.set_fs(Box::new(vm::fs::MemFs::new().with_env("ST_PLATFORM", recipe::PLATFORM)));
    let mut done = false;
    loop {
        // also after the last slice: the image may be saved just before the VM halts
        if let Some(img) = vm.take_saved_image() {
            if let Err(e) = std::fs::write(&out, &img) {
                eprintln!("st-os-mkimage: {out}: {e}");
                return ExitCode::FAILURE;
            }
            println!("{out}: {} bytes ({:.1} s)", img.len(), t0.elapsed().as_secs_f64());
            if let Some((path, mib)) = disk {
                return match write_disk(&path, mib, &img) {
                    Ok(()) => {
                        println!("{path}: {mib} MiB, the image as /boot/st-os.img");
                        ExitCode::SUCCESS
                    }
                    Err(e) => {
                        eprintln!("st-os-mkimage: {path}: {e}");
                        ExitCode::FAILURE
                    }
                };
            }
            return ExitCode::SUCCESS;
        }
        if done {
            break;
        }
        done = matches!(vm.run_slice(10_000_000), Ok(vm::Status::Halted) | Err(_));
        if t0.elapsed().as_secs() > 600 {
            break;
        }
    }
    for n in vm.image_notes() {
        eprintln!("st-os-mkimage: {n}");
    }
    eprintln!("st-os-mkimage: no image written");
    ExitCode::FAILURE
}

/// A disk of `mib` MiB holding the image in its file system.
fn write_disk(path: &str, mib: u64, img: &[u8]) -> Result<(), String> {
    use vm::diskfs::{BLOCK, DiskFs, MemDisk};
    use vm::fs::{Fs, MKDIR, WRITE_FILE};
    let blocks = mib * (1 << 20) / BLOCK as u64;
    let (mut fs, _) = DiskFs::mount(MemDisk::new(blocks), vm::fs::MemFs::new(), (1, 2), u64::MAX).map_err(|e| e.0)?;
    fs.call(MKDIR, b"/boot", b"");
    if fs.call(WRITE_FILE, b"/boot/st-os.img", img).0 < 0 {
        return Err("cannot write the image".into());
    }
    fs.sync().map_err(|e| e.0)?;
    std::fs::write(path, &fs.into_device().data).map_err(|e| e.to_string())
}
