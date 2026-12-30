//! `st-os-mkimage OUT.img`: starts the bare-metal system's program on the host (same program,
//! boot items and fingerprint as `os/kernel`, see `os/recipe.rs`), from the kernel sources, until
//! it writes its image at the fixed point, and saves that image. The kernel then resumes it in
//! well under a second instead of loading the Smalltalk kernel without a JIT (minutes).
//!
//! `st-os-mkimage OUT.img --disk OUT.disk [MIB]` also writes a disk (raw, `MIB` MiB, 128 by
//! default) whose file system (`vm::diskfs`) holds the image as `/boot/st-os.img`: the kernel
//! boots from it without any module.
//!
//! `st-os-mkimage --native IMG OUT.native [LEVEL]` (#585) resumes the image IMG on the host with
//! the code of the bare-metal system (`vm::vm::jit::set_bare_metal_target`: the kernel's ISA at a
//! named level, `x86-64-v2` by default, its own module, the NaN exits of float operations), runs
//! `os/warm.st` (the desktop on a simulated frame buffer) and writes the regions it compiled: the
//! native code cache shipped, read-only, with the system (a module of the kernel, `os/qemu.sh`,
//! `os/mkiso.sh`). The kernel takes a region from it at its second entry instead of compiling it.

extern crate alloc;

use std::process::ExitCode;
use std::time::Instant;

include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

#[path = "../../recipe.rs"]
mod recipe;

/// The script of `--native`.
const WARM: &str = include_str!("../../warm.st");

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.first().is_some_and(|a| a == "--native") {
        return match args.as_slice() {
            [_, img, out] => native(img, out, None),
            [_, img, out, level] => native(img, out, Some(level)),
            _ => {
                eprintln!("usage: st-os-mkimage --native IMG OUT.native [LEVEL]");
                ExitCode::from(2)
            }
        };
    }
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
        Ok((vm, _)) => vm,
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

/// A disk of `mib` MiB holding the image in its file system, its end left to the kernel's area
/// (`vm::diskfs::host_area`: the native code cache of the machine, out of the file system's reach).
fn write_disk(path: &str, mib: u64, img: &[u8]) -> Result<(), String> {
    use vm::diskfs::{BLOCK, DiskFs, Head, MemDisk};
    use vm::fs::{Fs, MKDIR, WRITE_FILE};
    let blocks = mib * (1 << 20) / BLOCK as u64;
    let fs_blocks = vm::diskfs::host_area(blocks, None).map_or(blocks, |a| a.0);
    let head = Head {
        dev: MemDisk::new(blocks),
        blocks: fs_blocks,
    };
    let (mut fs, _) = DiskFs::mount(head, vm::fs::MemFs::new(), (1, 2), u64::MAX).map_err(|e| e.0)?;
    fs.call(MKDIR, b"/boot", b"");
    if fs.call(WRITE_FILE, b"/boot/st-os.img", img).0 < 0 {
        return Err("cannot write the image".into());
    }
    fs.sync().map_err(|e| e.0)?;
    std::fs::write(path, &fs.into_device().dev.data).map_err(|e| e.to_string())
}

/// `--native IMG OUT [LEVEL]`: the native code cache of the bare-metal system for the image IMG.
fn native(img: &str, out: &str, level: Option<&String>) -> ExitCode {
    let t0 = Instant::now();
    if let Some(l) = level {
        // SAFETY: before any thread of this process (the JIT's start with the first VM)
        unsafe { std::env::set_var("VM_JIT_CPU", l) };
    }
    if !vm::vm::jit::set_bare_metal_target() {
        eprintln!("st-os-mkimage: the bare-metal target is not available");
        return ExitCode::FAILURE;
    }
    let image = match std::fs::read(img) {
        Ok(b) => b,
        Err(e) => {
            eprintln!("st-os-mkimage: {img}: {e}");
            return ExitCode::FAILURE;
        }
    };
    let (mut vm, salt) = match recipe::make_vm(Some(image), &recipe::Mode::Script(WARM.into())) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("st-os-mkimage: {e}");
            return ExitCode::FAILURE;
        }
    };
    vm.set_fs(Box::new(simulated_devices()));
    for n in vm::vm::jit::native_memory_open(&salt, None, None, true) {
        eprintln!("st-os-mkimage: {n}");
    }
    // compiled in this thread, at the kernel's threshold (its compilations are never in the
    // background either): the regions the kernel would compile for the same work
    if !vm.set_jit_options(true, vm::vm::jit::DEFAULT_THRESHOLD, false) {
        eprintln!("st-os-mkimage: no JIT for the bare-metal target ({:?})", vm::vm::jit::bare_level());
        return ExitCode::FAILURE;
    }
    if let Err(e) = vm.run() {
        eprintln!("st-os-mkimage: {out}: VM error: {e}");
        return ExitCode::FAILURE;
    }
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    if vm.exit_status().unwrap_or(0) != 0 || text.contains("Error") {
        eprintln!("st-os-mkimage: {out}: the warm-up script failed:\n{text}");
        return ExitCode::FAILURE;
    }
    let Some((bytes, _)) = vm::vm::jit::native_memory_take(usize::MAX) else {
        eprintln!("st-os-mkimage: {out}: no region compiled");
        return ExitCode::FAILURE;
    };
    if let Err(e) = std::fs::write(out, &bytes) {
        eprintln!("st-os-mkimage: {out}: {e}");
        return ExitCode::FAILURE;
    }
    let regions = vm.jit_stats().map_or(0, |s| s.regions);
    println!(
        "{out}: {} bytes, {regions} regions [{}] ({:.1} s)",
        bytes.len(),
        vm::vm::jit::bare_level().unwrap_or("?"),
        t0.elapsed().as_secs_f64()
    );
    ExitCode::SUCCESS
}

/// Files in memory with what the desktop of the bare-metal system reads (`os/st/baremetal.st`): a
/// 640 x 480 frame buffer, no key, no mouse movement.
fn simulated_devices() -> vm::fs::MemFs {
    use vm::fs::{Fs, MKDIR, WRITE_FILE};
    let (w, h) = (640usize, 480usize);
    let mut fs = vm::fs::MemFs::new().with_env("ST_PLATFORM", recipe::PLATFORM);
    fs.call(MKDIR, b"/dev", b"");
    fs.call(WRITE_FILE, b"/dev/fb0", &vec![0; w * 4 * h]);
    fs.call(WRITE_FILE, b"/dev/fbinfo", format!("{w} {h} {}", w * 4).as_bytes());
    fs.call(WRITE_FILE, b"/dev/fbsum", b"0");
    fs.call(WRITE_FILE, b"/dev/kbd", b"");
    fs.call(WRITE_FILE, b"/dev/mouse", b"");
    fs
}
