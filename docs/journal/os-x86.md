# Bare-metal x86_64 system (epic #81)

Work log of epic #81: the Smalltalk system booting directly on QEMU and VirtualBox, a minimal Rust kernel hosting the VM, drivers moving to Smalltalk. Rules to keep in mind are in [`AGENTS.md`](../../AGENTS.md); the user guide is [`docs/os-x86.md`](../os-x86.md). Index: [README.md](README.md).

## Step 0 (#82): inventory of `std`, split, boot choice (2026-12-30)

**Trial build.** `cargo check --lib --target x86_64-unknown-none --no-default-features` on the unchanged crate fails on `std` being absent; with a plain `#![no_std]` it gives **884 errors**: 880 are the `std` prelude (`Vec`, `String`, `Box`, `format!`, `vec!`, `Option`/`Some` re-exported by the prelude) and `std::` paths that exist in `core`/`alloc` (`fmt`, `mem`, `collections::BTreeMap`, `sync::Arc`, atomics…), mechanical to fix. What really needs `std` in the configuration without `native`:

| Use | Where | Replacement |
|---|---|---|
| `Mutex`, `Condvar`, `OnceLock`, `MutexGuard` | `fs.rs` (`Notifier`, job streams), `vm/pool.rs` (deterministic queue, thread pool), `vm/children.rs` (mailboxes, quota lock), `vm/shared.rs`, `codestats.rs`, `bootobj.rs` | single-threaded versions (spin flag; a condition wait sleeps then returns) |
| `mpsc` | `fs.rs` (`IoJob`, jobs of real programs) | the job code is only for `RealFs`: compiled out |
| `Instant`, `SystemTime` | `vm.rs` (park deadlines, start), `vm/pool.rs`, `snapshot.rs`, `children.rs`, `image.rs`, `fs.rs` | clocks installed by the host (`sys::set_host_hooks`) |
| `std::thread` (`spawn`, `sleep`, `available_parallelism`, `thread_local!`) | `vm/pool.rs` (workers, monitor), `remote.rs`, `fs.rs` | no thread: `spawn_thread` fails, the pool placement becomes the deterministic queue (already so without `native`); `thread_local!` = one value per static |
| `catch_unwind` | `vm/pool.rs` (a panicking slice kills only its VM) | `panic = "abort"` on bare metal: the slice just runs |
| `HashMap`, `HashSet` | `link.rs`, `bootobj.rs`, `metadata.rs`, `asm.rs`, `profile.rs`, `remote.rs`, `wasmjit.rs` | `hashbrown` (only for `target_os = "none"`); iteration order is never relied on (the link iterates vectors) |
| `Path`, `PathBuf` | `fs.rs` (`MemFs` parents), `image.rs`, `vm.rs` (`ImageConfig`), `bootobj.rs` (`ST_BOOT_DIR`) | `fs::path_parent` (string version, checked against `Path` in a test); a name-only `PathBuf` |
| `std::fs`, `std::process`, `std::env` | `RealFs` helpers compiled without `native`, image files, `ST_BOOT_DIR`, `VM_CODE_STATS`, `VM_POOL_THREADS` | compiled out without an OS; `sys::env_var` gives `None` |
| `eprintln!` | `vm.rs` (`code_report`) | `sys::log` (host hook) |
| `f64::trunc` | `vm.rs` (`FTrunc`) | `libm::trunc` (same bits, already the crate's float library) |

**Split.** The issue proposed a separate `vm-core` crate. Measured, the `std` uses are few and local, so the crate stays one: it is `no_std` **when the target has no operating system** (`#![cfg_attr(target_os = "none", no_std)]`), and everything above goes through one module, `src/sys.rs`, which on every hosted target only re-exports `std`. Why not a feature: the wasm jobs build with `--no-default-features` and expect `std` (threads in tests, `std::time`); a target condition changes nothing for Linux, macOS and the web, keeps the git history of every file, and needs no change in the web crate or the fuzz crate. The VM, memory, instructions, image, linker, runtime object, `MemFs`, `MemNet`, interpreter without JIT (`nojit.rs`), child VMs on the deterministic queue: all compile without `std`. Outside the core on bare metal: `RealFs`, `net_real.rs`, POSIX signals, Cranelift (all `native`).

**Boot.** Candidates: the `bootloader` crate (BIOS stages need a nightly toolchain and `-Zbuild-std`), Limine (binaries fetched from its repository, its own protocol), and **Multiboot 1**. Chosen: Multiboot 1 with the "a.out kludge" header and a small 32 → 64-bit trampoline in the kernel (identity map of 4 GiB with 2 MiB pages): QEMU loads it directly with `-kernel` (fast tests, no disk image to build), and GRUB (`grub-mkrescue`) boots the same file from an ISO under BIOS and UEFI, for VirtualBox. Modules carry the image and test scripts (`-initrd a,b`, GRUB `module`). A framebuffer for step 3 can be asked of GRUB in the same header, or set through the Bochs/VirtualBox VBE registers.

**Startup cost.** The kernel has no JIT until step 7. Loading the Smalltalk kernel from its object without any JIT takes **144 s** on the host (`st --no-jit`, 7 s with the JIT); resuming an image takes **0.36 s**. So the system does not boot from the sources: `os/mkimage`, a host program built on the same `os/recipe.rs` (same program, boot items and fingerprint), writes the image with the JIT in 3 s, and the kernel resumes it. Without the image module the kernel still boots from the sources (minutes).

**Order of the next steps.** Unchanged: the core (step 1) is small enough to come first, then the kernel and its console (step 2), on which every later step is tested.

## Step 1 (#83): the VM core without `std` (2026-12-30)

- `src/sys.rs`: prelude (`use crate::sys::prelude::*;` in every module), `Mutex`/`MutexGuard`/`Condvar`/`OnceLock`, `Instant`/`SystemTime`/`UNIX_EPOCH`, `HashMap`/`HashSet`, `Path`/`PathBuf`, `env_var`, `sleep`, `process_id`, `available_parallelism`, `spawn_thread`, `catch_panic`, `log`, a `thread_local!` macro, and `HostHooks` (`monotonic_ns`, `wall_ns`, `sleep`, `log`) given by a host without an OS through `set_host_hooks`. Hosted targets: re-exports of `std`, unchanged behaviour.
- `std::` paths that exist in `core` or `alloc` rewritten to them; the real-file-system helpers of `fs.rs` (`real_stat_*`, `read_at`, `IoJob`, `RealJob`, `real_chmod`…) compiled only with an OS.
- Dependency `hashbrown` (already in the lock file through Cranelift) only for `target_os = "none"`.
- Tests: `cargo check`/`clippy --lib --target x86_64-unknown-none --no-default-features` clean (new CI job `os`); host `cargo clippy --all-targets`, `wasm32-unknown-unknown` check and clippy clean; library tests (262) pass, plus `path_parent_without_std_matches_path` (the string version against `std::path::Path` on 22 paths). Nothing changes on hosted targets: the VM executes the same instructions (benches count instructions).

## Step 2 (#84): minimal kernel, serial REPL (2026-12-30)

- `os/kernel` (crate `st-os`, its own workspace, target `x86_64-unknown-none` by `.cargo/config.toml`, `panic = "abort"`, static relocation model, linked at 1 MiB by `linker.ld` in one loadable segment):
  - `boot.rs`: Multiboot header (a.out kludge, so QEMU accepts the ELF64 file), 32-bit entry, page tables (identity map of 4 GiB, 2 MiB pages), long mode, 64-bit GDT, 8 MiB stack;
  - `cpu.rs`: port I/O, IDT with 48 assembly stubs (exceptions print the registers and `cr2` on the console, then power off with status 3), 8259 PICs remapped to 32-47, PIT at 1 kHz, time-stamp counter calibrated on 20 timer ticks (monotonic clock in ns), `sleep` = `sti; hlt` until the deadline;
  - `serial.rs`: 16550 COM1 at 115200 bits/s, output by polling, input by interrupt into a 16 KiB ring;
  - `heap.rs`: global allocator on the Multiboot memory map above the kernel and modules: size classes 16 B-4 KiB with free lists, page-granular first fit with merging for large blocks;
  - `rtc.rs`: CMOS clock read at boot (BCD or binary, 12/24 h, century register), Unix time;
  - `console.rs`: `vm::term::Io` on the serial port, bytes decoded by `KeyDecoder` like a terminal, Ctrl-D = end of input;
  - `power.rs`: power off (QEMU `isa-debug-exit` for the tests' exit status, then ACPI S5 at the fixed PM1a ports of QEMU and VirtualBox), reboot (8042 reset, then triple fault);
  - `main.rs`: memory, interrupts, clocks given to the core (`set_host_hooks`), VM built by `os/recipe.rs` with `MemFs` (time from the RTC) and the serial terminal; command-line words `script`, `virtual-clock`, `reboot`.
- `os/recipe.rs`: program (heap 32 MiB growing to 128 MiB; VM memory 288 MiB), boot items (REPL or script), fingerprint `os-x86 …`; `os/mkimage`: writes the image on the host (3 s, 50 MB).
- Scripts: `os/build.sh` (kernel and image into `os/out/`), `os/qemu.sh` (serial console on the terminal, `--script`, `--virtual-clock`, `--tcg`, `--no-image`; exit status = the system's), `os/mkiso.sh` (GRUB ISO, BIOS and UEFI).
- Measures (this machine, QEMU 10.2): script `3 + 4` from power-on to power-off 1.8 s with KVM (VM run 1.4 s), 9.2 s with TCG; the REPL answers `3 + 4` → `7`. SUnit suite `substrings`: 10.2 s in QEMU/KVM, 7.7 s on the host with `st --no-jit` (same interpreter; the rest is the zeroing of 288 MiB, soft float and the image copy). Memory in use after a run: 326 MiB of large blocks (VM memory, image).
- Tests (`tests/os/run.sh`, CI job `os`, 14 s with KVM, 3 min 40 with TCG): `tests/os/10-basics.st` (integers, large integers, fractions, floats, strings, collections, exceptions, a class, a process, a `Delay`) compared with `10-basics.txt` (the same output as the host `st` but for `StExecutable`); the SUnit suites of `tests/os/suites.txt` (`sorted`, `substrings`) under the virtual clock (with the real clock, a slow test can pass the 5 s timeout: without JIT, the time limits of the suites are those of a much faster machine); the REPL typed on the serial port (`(3 + 4) * 6` → `=> 42`, Ctrl-D powers off).
- Pitfall met: the loader puts its information (command line, module list, memory map) anywhere above the kernel, and QEMU moves it depending on the modules; the allocator's free-list headers overwrote the command line when no module was given. The free memory now starts above everything the information designates (`BootInfo::end`).
- Checked by hand: the ISO boots under BIOS (SeaBIOS) and UEFI (OVMF, q35) in QEMU, REPL answers; a page fault (read above 4 GiB) and an invalid opcode print their registers and power off with status 3 (temporary command-line words, not kept); `reboot` restarts (QEMU `-no-reboot` exits). **VirtualBox not checked**: its kernel module is not loaded on this machine.
