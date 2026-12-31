//! How the bare-metal system starts (epic #81): the program, the boot items and the image
//! fingerprint. Shared, by `#[path]`, by the kernel (`os/kernel`, without `std`) and by the host
//! tool that writes its image (`os/mkimage`): an image only resumes in the program that wrote it,
//! so both must build exactly the same VM.
//!
//! The including crate defines `KERNEL` (the Smalltalk kernel sources, `os/embed.rs`).

use alloc::format;
use alloc::string::{String, ToString};
use alloc::vec;
use alloc::vec::Vec;

use vm::Vm;
use vm::lang::{CompileOptions, Compiled, compile_runtime};

/// Starting size of the old Smalltalk heap (bytes).
pub const HEAP: u64 = 32 << 20;
/// Largest size the old heap may grow to (bytes; reserved in the VM memory).
pub const HEAP_MAX: u64 = 128 << 20;

/// VM memory besides the heap's two blocks (bytes): the runtime's own memory (`malloc`: its
/// tables, inline caches, Lisp units; `heap-verify` of a container's 64 MB heap needs more than
/// 20 MB of it). The kernel's memory is demand-paged (`os/kernel/src/vmem.rs`): reserving it
/// costs only the pages written. It was 32 MiB, and `99-vmworld-shared` ran out of it (trap 2,
/// "heap full"), where the host gives about 800 MiB.
pub const RUNTIME: u64 = 512 << 20;

/// Threshold of the method JIT (`st --st-jit`: entries of a method before its translation into VM
/// code; 0 = off) and sampling of the adaptive optimizer (`st --st-opt`; 0 = off). The method JIT
/// is on since the native code cache shipped with the system (#585): its translations are VM code
/// that the VM's JIT compiled again at each boot (6-25 ms per region); the kernel now takes most
/// of them from the cache. Measured with the cache (os/bench.st): loops 2.6 times faster, collections 1.3, the
/// desktop's first frame 70 ms slower (the translations themselves), the whole script as fast;
/// without the cache the first frame took 0.9 s against 0.13. The optimizer adds nothing measurable
/// on top of it there and stays off (docs/journal/os-x86.md, #585).
pub const ST_JIT: u64 = 10000;
pub const ST_OPT: u64 = 0;

/// `ST_PLATFORM` of the machine (`BareMetalPlatform`, `os/st/baremetal.st`), in the kernel and
/// when the image is written.
pub const PLATFORM: &str = "bare-metal";

/// What the system runs once started.
pub enum Mode {
    /// The Smalltalk REPL on the console.
    Repl,
    /// A Smalltalk file (its text), then the machine stops: the headless tests.
    #[allow(dead_code)] // the kernel's only: `mkimage` writes the image in the REPL mode
    Script(String),
}

/// Smalltalk string literal.
fn st_string(s: &str) -> String {
    format!("'{}'", s.replace('\'', "''"))
}

/// The runtime program, linked for the heap above (the same in the kernel and in `mkimage`).
pub fn compile() -> Result<Compiled, String> {
    let driver = ("(driver)", "(st-cli-main!)\n");
    // VM memory, in cells: the two blocks of the Smalltalk heap (reserved at the maximum size,
    // like the web page) and `RUNTIME` for the rest
    let opts = CompileOptions {
        heap_cells: (2 * HEAP_MAX + RUNTIME) / 8,
        spare_globals: 1024,
    };
    compile_runtime(&driver, &opts).map_err(|e| e.to_string())
}

/// Fingerprint of the image: encoded code, settings, kernel sources (not the mode: the image is
/// written before it matters).
pub fn fingerprint(compiled: &Compiled) -> [u8; 32] {
    let code: Vec<u8> = compiled.code.iter().flat_map(|i| i.encode()).flat_map(u64::to_le_bytes).collect();
    let cfg = format!(
        "os-x86 {} {} {HEAP} {HEAP_MAX} {} {ST_OPT} {PLATFORM}",
        env!("CARGO_PKG_VERSION"),
        compiled.memory_cells,
        ST_JIT + 1
    );
    let mut parts: Vec<&[u8]> = vec![&code, cfg.as_bytes()];
    for (n, s) in crate::KERNEL {
        parts.push(n.as_bytes());
        parts.push(s.as_bytes());
    }
    vm::image::fingerprint(&parts)
}

/// Boot items of `st-cli-main!` (see `src/bin/st.rs` and `web/src/lib.rs`): settings, kernel
/// sources, then the late sources (system globals, then the script in `Mode::Script`).
pub fn boot_items(mode: &Mode) -> Vec<Vec<u8>> {
    let mut late = vec![
        format!(
            "Smalltalk at: #StExecutable put: {}.\nSmalltalk at: #KernelDirectory put: nil.\n",
            st_string("st-os")
        ),
        "Smalltalk at: #ExtensionFiles put: {}.\n".to_string(),
        // the drivers in Smalltalk the machine starts (#624; nothing on the host)
        "BareMetalPlatform startDrivers.\n".to_string(),
    ];
    let mode_number = match mode {
        Mode::Repl => 1,
        Mode::Script(text) => {
            late.push(text.clone());
            0
        }
    };
    // heap, no container template, mode, kernel size, late sources, Smalltalk compiler after
    // boot, no bootstrap, method JIT threshold (`ST_JIT`, off), maximum
    // heap, the native screen's caches warmed up in the image (`Platform warmUpBinaryImage`:
    // the first desktop frame at 640 x 480 drops from 9.9 s to 1.9 s of VM time, the image grows
    // by 3 MB), the optimizer (`ST_OPT`, off), no opstats
    let mut boot: Vec<Vec<u8>> = vec![
        format!(
            "{HEAP} 0 {mode_number} {} {} 1 0 {} {HEAP_MAX} 1 {ST_OPT} 0",
            crate::KERNEL.len(),
            late.len(),
            ST_JIT + 1
        )
        .into_bytes(),
    ];
    for (name, src) in crate::KERNEL {
        boot.push(name.as_bytes().to_vec());
        boot.push(src.as_bytes().to_vec());
    }
    for s in late {
        boot.push(s.into_bytes());
    }
    boot
}

/// The VM of the system: program, boot items, kernel object, image (in memory: `image` is the
/// one to resume, `None` to start from the sources; the image written at the fixed point is then
/// given by `Vm::take_saved_image`). The caller gives it a terminal and a file system. Also the
/// program's fingerprint (the key of its native code cache, `vm::vm::jit::native_memory_open`).
pub fn make_vm(image: Option<Vec<u8>>, mode: &Mode) -> Result<(Vm, [u8; 32]), String> {
    let compiled = compile()?;
    let mut vm = compiled.vm(1 << 16).map_err(|e| e.to_string())?;
    let fp = fingerprint(&compiled);
    vm.set_image_memory(fp, image);
    vm.set_boot_items(boot_items(mode));
    vm.set_kernel_object(vm::lang::bootobj::kernel_object());
    Ok((vm, fp))
}
