//! `st-os-mkimage OUT.img`: starts the bare-metal system's program on the host (same program,
//! boot items and fingerprint as `os/kernel`, see `os/recipe.rs`), from the kernel sources, until
//! it writes its image at the fixed point, and saves that image. The kernel then resumes it in
//! well under a second instead of loading the Smalltalk kernel without a JIT (minutes).

extern crate alloc;

use std::process::ExitCode;
use std::time::Instant;

include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

#[path = "../../recipe.rs"]
mod recipe;

fn main() -> ExitCode {
    let Some(out) = std::env::args().nth(1) else {
        eprintln!("usage: st-os-mkimage OUT.img");
        return ExitCode::from(2);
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
    loop {
        if let Some(img) = vm.take_saved_image() {
            if let Err(e) = std::fs::write(&out, &img) {
                eprintln!("st-os-mkimage: {out}: {e}");
                return ExitCode::FAILURE;
            }
            println!("{out}: {} bytes ({:.1} s)", img.len(), t0.elapsed().as_secs_f64());
            return ExitCode::SUCCESS;
        }
        match vm.run_slice(10_000_000) {
            Ok(vm::Status::Halted) | Err(_) => break,
            Ok(_) => {}
        }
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
