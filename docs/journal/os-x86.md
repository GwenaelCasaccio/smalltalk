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
