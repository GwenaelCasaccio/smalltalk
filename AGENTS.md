# Stack VM in Rust + Smalltalk system — agent guide

A Rust stack VM (crate `vm`, edition 2024, `publish = false`, `rust-version = 1.92`) running a complete Smalltalk system.
- **Runtime**: written in *system Smalltalk*, a typed low-level dialect: interpreter, GC, primitives, method JIT.
- **Kernel**: plain Smalltalk, including the compiler, desktop and tools.

The old Lisp layer is gone. Runtime functions keep their Lisp names (`<lisp: 'name'>`): these are the names used by the linker, metadata, backtraces and the profiler.

Dependencies: `memmap2`, `libc`, TLS `rustls` (ring on hosts; our pure-Rust provider over RustCrypto crates everywhere, `src/tls/rustcrypto.rs`), `ring`, `rcgen`, `cranelift-*` 0.131 (the last release for Rust 1.92).

This file holds the rules. History, plans and measurements are in [`docs/journal/`](docs/journal/README.md), user guides in `docs/`.

## Working conventions
- **Language: English** for everything: code (identifiers, comments, messages), docs, journal entries and commit messages. The project is being migrated from French; write what you add or rewrite in English, and leave the bulk translation to the migration's own changes.
- Commit or push only when asked. Commit message: one long English summary line, then the attribution lines the environment requires.
- `cargo clippy --all-targets` has no warnings (CI uses `-D warnings`). `cargo fmt` (140 columns) is checked by CI.
- **When you add or change a feature**: add an entry to the topic's journal file (what, why, measurements, tests) and update the topic's guide if there is one. Here, add only a new rule, pitfall or command.
- User preference: **no new "acceleration" primitives**. Look for a generic mechanism first.

## Repository map
| Topic | Code | Journal / guide |
|---|---|---|
| VM, instructions, memory, interrupts, `Sys` ops | `src/vm.rs`, `src/instr.rs`, `src/memory.rs`, `src/fs.rs` (`Sys` ops, `RealFs`, `MemFs`), `src/term.rs`, `src/signal*.rs` | [vm](docs/journal/vm.md) |
| VM JIT (Cranelift / WASM) | `src/vm/jit.rs`, `src/vm/wasmjit.rs`, `src/vm/nojit.rs` | [jit](docs/journal/jit.md), `docs/jit.md` |
| Child VMs, thread pool, deterministic queues, data parallelism, shared buffers | `src/vm/children.rs`, `src/vm/pool.rs`, `src/vm/shared.rs`, `src/executor.rs`, `st/kernel/88-vmworldparallel.st`, `88-vmworldshared.st`, `99-multicoretool.st` | [conteneurs](docs/journal/conteneurs.md), [multicoeur](docs/journal/multicoeur.md), `docs/parallelisme.md` |
| Linker, boot object, metadata | `src/lang/link.rs`, `bootobj.rs`, `metadata.rs`, `debug.rs` | [lisp](docs/journal/lisp.md) |
| System Smalltalk (dialect, analyzer, machine types and effects, compiler) | `st/kernel/99-xsystem.st` (`SysAnalyzer`, `SysDialect`), `99-xsystemtypes.st` (`SysTypeChecker`), `99-xsystemcompile.st` (`SysCompiler`), `99-xsystemfacts.st` | [runtime-smalltalk](docs/journal/runtime-smalltalk.md), `docs/smalltalk-systeme.md` |
| Runtime modules (`SysRt*`) | `st/kernel/99-xsystemzruntime.st`, `st/boot/runtime.sysobj` | [smalltalk](docs/journal/smalltalk.md), [performance](docs/journal/performance.md) |
| GC, become, shape change, low-space alert | `SysRtGc`, `SysRtReflect`, `st/kernel/81-lowspace.st` | [gc](docs/journal/gc.md), `docs/memoire.md` |
| Method JIT, adaptive optimizer (optimized versions, deoptimization), SSA IR, LIR | `SysRtJit`, `SysRtLir`, `st/kernel/85-optimizer.st`, `85-optimizerssa.st` (`SsaOptimizer`, `SsaVerifier`) | [jit](docs/journal/jit.md), `docs/jit.md` |
| Kernel Smalltalk | `st/kernel/NN-*.st` | by topic: [compilateur](docs/journal/compilateur.md), [types](docs/journal/types.md), [shell](docs/journal/shell.md), [bureau](docs/journal/bureau.md), [code](docs/journal/code.md), [odb](docs/journal/odb.md), [vats](docs/journal/vats.md), [plans](docs/journal/plans.md), [discussion](docs/journal/discussion.md), [registre](docs/journal/registre.md), [profileur](docs/journal/profileur.md), [tests-framework](docs/journal/tests-framework.md) |
| Class hashes (shape, code, sync) | `st/kernel/82-classhash.st`, `82-datareg.st`, `89-db.st`, `88-vmworld.st` | [registre](docs/journal/registre.md) |
| Class history, shape migrations | `st/kernel/89-classhistory.st`, `89-classmigrate.st`, `94-classversions.st` | [code](docs/journal/code.md), `docs/history.md` |
| Composite classes | `st/kernel/83-composite.st`, `StCompiler>>scope:` | [composites](docs/journal/composites.md), `docs/composites.md` |
| Domains, units and linking, edges, bindings | `st/kernel/89-domain.st`, `82-units.st` (`Unit`, `UnitLinker`, `Assembly`, `ClassRegistry`), `82-domainlocal.st`, `89-vatmembrane.st`, `99-domaintool.st` | [domaines](docs/journal/domaines.md), `docs/domaines.md` |
| Distribution: nodes, CapTP, remote VMs, supervisors, simulated network | `st/kernel/89-vatnode.st`, `99-nodetool.st`, `wasm/relay.mjs`, `MemNet` (`src/net.rs`) | [distribution](docs/journal/distribution.md), `docs/distribution.md` |
| Croquet-style replicated VMs | `Vm::replica`, `src/aead.rs`, `src/lz.rs`, `st/kernel/89-replica.st`, `89-reflector.st`, `89-replicasession.st`, `93-shared*.st`, `wasm/reflector.mjs` | [croquet](docs/journal/croquet.md), `docs/croquet.md` |
| TLS (one sans-I/O engine, providers, session ops `TLS_*`, identities and trust, `TlsStream`, hosts, bare metal, web page) | `src/tls.rs`, `src/tls/`, `src/vm/tlsops.rs`, `src/net_real.rs`, `MemNet` (`src/net.rs`), `st/kernel/88-tls.st`, `tests/tls/` (test PKI, `interop.sh` against OpenSSL) | [tls](docs/journal/tls.md), `docs/tls.md` |
| Proxies | `SysRtPrims`, `st/kernel/81-proxy.st` | [proxys](docs/journal/proxys.md), `docs/proxys.md` |
| Edges (membranes), declared views | `st/kernel/89-vatmembrane.st` (`Edge`, `MembraneRef`) | [bords](docs/journal/bords.md) |
| Declared primitives, capabilities, kernel units, per-domain state | `SysRtPrims`, `st/kernel/82-units.st`, `82-domainlocal.st`, `82-inventory.st` | [explicite](docs/journal/explicite.md), `docs/explicite.md` |
| Object primitives, per-process ports, RPC, remote FFI | `st/kernel/82-ports.st`, `88-rpc.st`, `88-rpcprims.st`, `88-ffi.st`, `ffi/` | [primitives](docs/journal/primitives.md), `docs/primitives.md` |
| Structure safety (verification, freezing) | `SysRtVerify`, `SysRtObject` | [vats](docs/journal/vats.md) |
| Image, boot items | `src/image.rs`, `SysRtImage`, `SysRtKernel` | [compilateur](docs/journal/compilateur.md) |
| Saved images, offline migration, snapshots | `st/kernel/88-image*.st`, `SysRtImage`, `st/contract/N.txt` | [migration-image](docs/journal/migration-image.md), `docs/migration-image.md` |
| Native GUI (pixels, Monolithe theme, display helper) | `st/kernel/91-*.st`, `93-desktopnative.st`, `93-desktopmonolithe.st`, `ffi/st-display.c`, `ffi/display-core.c`, `web/www/display.js` | [ihm-native](docs/journal/ihm-native.md), `docs/ihm-native.md` |
| File manager, I/O manager (file jobs), `MemFs` test bed | `st/kernel/86-iojob.st` (`IoJob`, `IoProgress`, `IoCopyFile`), `86-iojobs.st` (copy, move, delete, trash, mkdir, rename, scan jobs, `IoUndoManager`, the `io` shell command), `94-iojobstool.st` (jobs panel, question dialogs, desktop watcher and top-bar indicator, drops as copy jobs), `IoPromptAnswerer` (shell prompt), `86-iomanager.st` (`IoManager`, `IoQuestion`, observers), `94-filemanager.st` (`FileManager` app, `FileListing` background listing, `FileListView`, `FilePlacesFile` places parser), `94-filewatcher.st` (`FileWatcher`: `GioFileEvents` through the remote FFI helper, `PollFileEvents` fallback), `86-trash.st` (`Trash`, `TrashInfo`), `86-filekinds.st` (`FileKind`, MIME globs and magic, desktop entries, `mimeapps.list`), `86-archives.st` (inflate, deflate, gzip, tar, zip), `src/fs/testbed.rs`, `MemFsControl` (`85-files.st`) | [fichiers](docs/journal/fichiers.md), `docs/files.md` |
| Window manager (X11 client library, simulated X server, ICCCM/EWMH manager, desktop as an X client, workspaces and tiling, hostile clients) | `st/kernel/88-x11.st`, `88-x11server.st`, `95-wm*.st`, `tests/x11/` | [wm](docs/journal/wm.md), `docs/wm.md` |
| Wayland compositor (descriptor passing and shared memory `Sys` op `FD`, wire protocol from the XML, simulated peers and transcripts, core compositor, xdg-shell, seat, decorations, nested output, real clients `tests/wayland/run.sh`, Xwayland, hostile clients, clipboard, the desktop as a Wayland client, the session on a text console) | `src/fs.rs` (`FD`), `src/net.rs`, `src/net_real.rs`, `st/kernel/88-net.st` (`Descriptor`), `88-wayland.st`, `88-waylandprotocols.st` (generated), `88-waylandsim.st`, `95-wlserver.st`, `95-wlshell.st`, `95-wlzseat.st`, `95-wlznested.st` (`st wayland`), `95-wlzclipboard.st`, `95-wlzdisplay.st` (`WlDisplay`, `Desktop openWayland`), `95-wlzsession.st` (`WlDrmOutput`, `SessionSimulator`), `ffi/st-session.c`, `95-xwayland.st` (`WlXwm`), `95-wmpolicy.st` (shared with the X11 manager), `tests/wayland/` | [wayland](docs/journal/wayland.md), `docs/wayland.md` |
| Desktop and applications | `st/kernel/93-desktop*.st`, `92-widgets.st`, `92-w*.st` | [bureau](docs/journal/bureau.md), `docs/bureau.md`, `docs/applications.md` |
| Spreadsheet, slides, calendar | `st/kernel/99-sheet*.st`, `99-deck*.st`, `86-datetime.st`, `99-calendar*.st`, `99-planner*.st` | [tableur](docs/journal/tableur.md), [presentation](docs/journal/presentation.md), [agenda](docs/journal/agenda.md) and guides |
| Language model behind a local command (Claude CLI): `LlmClient`, cache, journal, package `Llm` | `st/kernel/89-llm.st` | [llm](docs/journal/llm.md) |
| Shared vector engine (`VecScene`, SVG, raster, Braille, `VecView`), geometry figures with constraints (`GeoFigure`), package `Vectoriel` | `st/kernel/93-vector.st`, `93-vectorfigure.st` | [ihm-native](docs/journal/ihm-native.md) |
| Web page | `web/`, `wasm/` | [wasm](docs/journal/wasm.md), `docs/web.md` |
| Fuzzing | `src/fuzz.rs`, `tests/fuzz.rs`, `fuzz/`, `SysRtFuzz`, `st/kernel/99-zfuzz.st` | [fuzz](docs/journal/fuzz.md), `docs/fuzz.md` |
| Tooling, CI, release | `.github/`, `bench/`, `deny.toml` | [outillage](docs/journal/outillage.md) |
| Benchmarks against other configurations and languages (Are We Fast Yet) | `bench/compare.py`, `bench/awfy/` | [benchmarks](docs/journal/benchmarks.md), `docs/benchmarks.md` |
| Bare-metal x86_64 system: core without `std`, kernel, image tool, QEMU tests | `src/sys.rs`, `os/` (`kernel/`, `mkimage/`, `recipe.rs`), `tests/os/` | [os-x86](docs/journal/os-x86.md), `docs/os.md` |
| Bare-metal drivers in Smalltalk: hand-over from Rust drivers (`rustdrv=`), hardware capabilities, interrupt delivery | `os/kernel/src/hw.rs`, `os/st/hardware.st`, `tests/os/drivers/`, `os/bench-drivers.st`, `os/bench-input.sh` | [os-drivers](docs/journal/os-drivers.md), `docs/os.md` |

Other guides: `docs/types.md`, `docs/tests.md`, `docs/vats.md`, `docs/numbers.md`, `docs/shell.md`, `docs/odb-serveur.md`, `docs/i18n.md`, `docs/grammars.md`.

## Build and run
- `cargo build --release`. Binaries: `st` (the system; `st --help`), `vm` (demo).
- **`st` embeds the runtime object and the kernel at compile time** (`build.rs`, `lang::bootobj`): rebuild after changing a `.st` file or anything in `st/boot`.
- `st [-i] [--gui | --gui=native] files.st`. Native GUI needs `make -C ffi st-display` (GTK 4 via `dlopen`; Cocoa backend `st-display-mac.m` on macOS), or `ST_DISPLAY=path`.
- Never use the `st` CLI to run a test that touches files: it uses the real filesystem. Go through the harness.
- Saved images: `st [FILES.st] image info|verify|migrate|start|save …`, snapshots `image list|snapshot|open|diff|tag|export|import|delete|prune` (`--store DIR`, `$ST_IMAGE_STORE`); see `docs/migration-image.md`.
  - CI job `image-corpus`, `tests/image-corpus/run.sh REF`: the `st` of REF writes an image, the current one migrates and starts it.
- Image recipes: `st --recipe bureau|serveur|minimale|FILE.st` (`ImageRecipe`, `st/recipes/`, packages in `st/packages.st`). A new kernel unit goes into a package of the manifest (checked by `tests/sunit/kernelpackages.st`).
- Native code cache of regions (`<fingerprint>.native` next to the images):
  - `st --warm` fills it in advance;
  - `VM_JIT_CPU=x86-64` makes portable code;
  - `ST_NO_NATIVE_CACHE=1` disables it.
  Details: `docs/jit.md`.
- Library without the `native` feature: `cargo check --target wasm32-unknown-unknown --no-default-features` (and clippy); this is CI job `wasm`. Also `cargo deny check`.
- Library without `std` (bare metal, `target_os = "none"`): `cargo check --lib --target x86_64-unknown-none --no-default-features` (CI job `os`).
  - Code outside `native` uses `core`/`alloc` paths and `crate::sys` (locks, clocks, `HashMap`, environment, threads, `log`), never `std::`; each module starts with `use crate::sys::prelude::*;`.
- Bare-metal system (`docs/os.md`): `os/build.sh` (kernel and image in `os/out/`), `os/qemu.sh [--script F] [--virtual-clock] [--desktop]`, `os/mkiso.sh`; tests `tests/os/run.sh [NAME]` (`OS_BLESS=1`, `OS_TCG=1`, `OS_APPEND=jit-threshold=1` for the JIT oracle).
  - Native code cache (#585): `os/build.sh` also makes `os/out/st-os.native` (`st-os-mkimage --native`, the host JIT in its bare-metal mode, `VM_JIT_TARGET=bare-metal`); the kernel keeps what it compiles in an area at the end of the disk that the file system never reaches. Kernel words `nocache`, `cache-check`; tests `tests/os/run.sh cache/`, `tests/jitcache.rs`.
  - The JIT without `std` (feature `jit`) is checked by building `os/kernel`: from the root, `--features jit` for `x86_64-unknown-none` fails (the kernel patches `cranelift-frontend`). `VM_JIT_MODULE=own` runs the bare-metal JIT module on a host (`tests/jit.rs`).
  - Devices reach Smalltalk as `/dev` files of the kernel's file system (`os/kernel/src/devfs.rs`), never as primitives; Smalltalk for the bare machine only goes in `os/st/` (compiled into its image, after `st/kernel`).
  - The kernel and `os/mkimage` share `os/recipe.rs`: change the boot items or heap sizes there only, or the kernel ignores the image.
  - Disk: `os/qemu.sh --disk F` (raw file; a blank one is formatted at the first commit). Its file system (`src/diskfs.rs`) commits at `FSYNC` and at power-off, atomically; a test that needs data on the disk syncs or stops the system, never kills QEMU.
  - Network: `os/qemu.sh --net user|socket,…` (no card without it). Local addresses stay in the machine (`MemNet`); the stack (`os/kernel/src/net.rs`) is polled at each `NET_*` operation and while the processor waits: kernel code must never sleep while holding its lock.
  - Distribution and debugging: `os/dist.sh [--archive NAME]` (ISO, data disk, release archive), `os/qemu.sh --iso F [--uefi]`, `os/qemu.sh --gdb` (gdb on :1234, `hbreak`), `os/vbox.sh`; `tests/os/run.sh tools` skips what its host lacks.
  - Drivers in Smalltalk (`os/st/hardware.st`) reach hardware only through `Hardware` objects (`IoPorts`, `InterruptLine`, `PciBus`) over `/dev/port` and `/dev/irqN`; a port or line the kernel uses goes into `KERNEL_PORTS`/`kernel_line` of `os/kernel/src/hw.rs`. Interrupt handlers only count; events reach the VM outside them (`crate::idle`).
- Web page:
  - `./wasm/build-web.sh` (`VM_RELAY_URL=wss://…` for a relay on another domain) and `node wasm/relay.mjs` (`--allow-origin`, `--verbose`).
  - It builds `st-64.img` (the page, 64 MB heap that grows up to 8×, 512 MB max, `?heap=32`) and `st.img` (32 MB, Node tests).
  - An image only resumes in a heap of the size it was written with.
  - Smoke test: `node wasm/display-smoke.mjs web/www/vm_web.wasm web/www/st.img`.
- Remote FFI helper (C, outside cargo, GLib ≥ 2.80): `make -C ffi`, `ffi/test.sh` (`FFI_GTK=1`, `FFI_FUZZ_SECONDS=n`; CI job `ffi`). Its stdout carries only channel frames.
- Display helper tests:
  - `ST_DISPLAY=ffi/st-display ./target/release/st --test ffi/tests/display.st` (`--headless`);
  - session helper (Linux): `make -C ffi st-session`, `ST_SESSION=ffi/st-session ./target/release/st --test ffi/tests/session.st` (its `--fake` mode: no GPU, no logind); `ffi/st-session --probe` is read-only; never run `st wayland --drm` from an agent (it takes the VT);
  - `FFI_DISPLAY_ONLY=1 FFI_WINDOW=1 ffi/test.sh`;
  - CI job `ffi-macos`.

## Boot objects (`st/boot/`) — the self-hosting loop
- The runtime is linked at build time from `st/boot/runtime.sysobj` only (`lang::link`). The kernel is loaded from `st/boot/kernel.stobj` (`KernelObject`, `SysRtKernel`). There is no stage 0: a broken object is recovered from git (`git checkout <rev> -- st/boot`).
- **After changing any `st/kernel/*.st` file, run `st/boot/regen.sh`** (about 1 min 30 to 3 min; the kernel object is split over 4 child VMs), then rebuild. Its last lines say which objects were remade.
  - Checks: `cargo test --release --test smalltalk kernel_object_is_a_fixed_point` (it writes `kernel.stobj.new`), and `boot_object_is_a_fixed_point` for runtime modules (it writes `runtime.sysobj.new`).
  - When the current runtime cannot start on the new kernel object, the script makes a transition runtime first.
  - A new primitive used by a kernel file (`<primitive: #name>`) is unknown to the runtime in place, so the startup reload fails ("unknown primitive name"). Regenerate in two stages: without the pragma until `regen.sh` reaches a fixed point (the runtime then declares it), then with it.
- Each runtime module compiles against the **running** runtime: a `Lisp call:` or `Lisp addressOf:` of a function that another module adds in the same change fails ("fonction ou globale Lisp inconnue"), even through the transition step. Add the function first (called only inside its module), run `regen.sh`, then add the cross-module uses and run it again.
- Until the objects are remade, `st` and the harnesses recompile changed kernel files at startup (`StLoader reloadKernelFile:`). That run is not identical to a booted object: it can show spurious failures (wrong translations, heap full in long suites), and instruction counts are inflated. **Regenerate before trusting an unrelated-looking failure or a measurement.**
- The compiler recompiles itself when its file changed: a new method must come before the methods that call it in the file.
- A driver is the zero-argument call of an object function: `(st-cli-main!)`, `(stt-main!)`, `(rt-test!)`.
- `ST_BOOT_DIR=dir`: `st` starts on the objects of that directory (no image, no cache).
- The objects are kept in git but never merged: `st/boot/regen.sh --git` declares the `boot-object` merge driver (a merge keeps our side); then remake them with the script.
- Each runtime module is compiled against the **running** runtime (`SysEnvironment`): a new runtime global, or a call from one module to a function new in another module, fails ("globale/fonction Lisp inconnue") until the running runtime has it. Regenerate in steps: the new globals alone, then the new functions with their callers in the same module, then the callers in other modules.
- Merging or rebasing two branches that **both change the runtime**: the running runtime (either side's boot objects) lacks the other side's functions or primitives, so `regen.sh` fails on the merged tree. Regenerate in two stages: first a transition runtime that has both sides' functions and primitives, with the kernel file that needs a primitive the running runtime lacks held back (its version from the side whose objects you start from); then restore that file and regenerate the full tree to a fixed point.
- An instance variable removed from a kernel class stays in the live class of the system that rebuilds the object. `KernelObject` compiles against the shape declared by the source (`StLoader reloadedShapeOf:`, `KernelObject>>scopeFor:`).
- Adding an instance variable to a kernel class that **already has a subclass** in `st/boot` fails at startup ("cannot add instance variables": `class-add-ivars!` refuses a used class), so `regen.sh` cannot run. Transition: regenerate once with the subclasses removed from the source, then put them back with the new variables and regenerate again.

## Tests
- **Locally, run only targeted tests.** The whole suite, its variants and `./bench/check.sh` take more than 20 min: they are for CI. No local command over about 2 minutes: split it.
  - Run the programs and suites of the topic, the ratchets you touched (`kernelunits`, `inventory`, `38-typesprims`), and the relevant benches with `./bench/run.sh name…`, compared with their line in `bench/baseline.txt`.
- Harness `tests/smalltalk.rs`:
  - `runtime_tests`: `tests/st/*.st`, runtime test modules (see below);
  - `smalltalk_programs`: `tests/stl/*.st` with an exact `.txt` or an `.err`;
  - `smalltalk_suites`: `tests/sunit/*.st`, `TestCase` framework;
  - `smalltalk_features`: `tests/features/*.feature`.
  - Other harnesses: `tests/shell.rs` (REPL), `tests/tui.rs` (real desktop, VT emulator).
  - `tests/common` is the kernel image shared by a test binary.
- Typical commands:
  - one suite: `SUNIT_VERBOSE=1 SUNIT_ONLY=monolithe cargo test --release --test smalltalk smalltalk_suites -- --nocapture`;
  - programs: `STL_ONLY=89-vat cargo test --release --test smalltalk smalltalk_programs`.
- Variables:
  - selection: `SUNIT_ONLY` (substring), `STL_ONLY` (prefix), `FEATURE_ONLY`;
  - output: `SUNIT_VERBOSE=1`, `STL_BLESS=1` (writes the obtained `.txt`: review the diff), `STL_TIMES=1`;
  - sharding: `ST_SHARD=k/n` (balanced by `tests/shard-times.txt`; `ST_SHARD_TIMES=f`; refresh the table from green `variantes.yml` runs with `tests/shard-times.sh RUN_ID…`);
  - JIT and optimizer: `ST_JIT_THRESHOLD=1`, `ST_OPT_THRESHOLD=1` (with the previous: the CI variant), `ST_JIT_EMIT=3` (verify every LIR, stop at the first rejected one; CI job `jit`), `VM_JIT=0`;
  - GC: `ST_GC_VERIFY=1`, `ST_GC_YOUNG=bytes`, `ST_GC_STEP=n`;
  - debugging: `TUI_DEBUG=1`, `VM_CODE_STATS=1`.
- `smalltalk_programs` reports only the **first** failing program: after a fix, rerun them all.
- The method JIT cache is shared by the programs of one run: a rhythm-sensitive test can pass alone and fail in the full run under a variant.
- Rhythm races: `tests/rhythm.sh [-v] suites|programs PATTERN` reruns a selection under `ST_RHYTHM=seed` (timer and child-VM slices of random length, deterministic per seed; see `docs/tests.md`). Run it on tests you add or change that involve processes, vats, child VMs, the desktop, the network or the JIT.
- Harnesses use **`MemFs`** and a **virtual clock** (deterministic; 1 µs per 100 VM instructions; heap from 16 MB up to 128 MB (64 MB on wasm32), `ST_HEAP_MAX`/`ST_HEAP_CELLS` in `tests/common`; containers in the deterministic queue).
- Every feature is tested: nominal case, bounds (`i64::MIN/MAX`, `SmallInteger maxVal`), stack, errors. JIT, GC and compiler changes are also tested under the variants.
  - Check that a new regression test fails without the fix.
- `TestCase` details:
  - the default timeout is 5 virtual seconds (`defaultTimeoutMs`, `<timeout: ms>`);
  - in parameterized tests (`<data: #sel>`), each test is named by its datum's `printString`: give data a distinctive `printOn:`.
- Exact process order: start with `Processor timeSlice: 0`. Wait for a process on a semaphore or flag, never on a single `Processor yield`.
- Real desktop (`tests/tui.rs`):
  - feed keys with `feed_keys_at`;
  - set `unresponsiveMicros` very high;
  - search the screen text, not the raw output.
- Native GUI tests compare checksums (`DisplaySimulator checksumOf:`, the screen's `#checksum`), never screenshots. A useful oracle is "incremental paint = full repaint" (`fullRepaintChecksum` in `tests/sunit/monolithe.st`).
- **VM test programs** (`tests/vm/NAME.st`):
  - standalone system-Smalltalk modules with entry `<lisp: 'main!'>`, compiled by `tests/vm/regen.sh` into `NAME.sysobj` (versioned; fixed point `vm_programs_are_fixed_points`);
  - output in `NAME.out` or `NAME.err` (`tests/vmprograms.rs`, `VM_BLESS=1`);
  - they are the JIT oracle corpus (`tests/jit.rs`, `wasmjit.rs`);
  - first line `"avec kids"` prepends `tests/vm/lib/kids.st` (child VMs);
  - a function that is called by another and redirected at run time is `<noinline>`.
- **Runtime tests** (`tests/st/NAME.st`):
  - a `SysModule` whose class methods `testX` are tests, compiled by `tests/st/regen.sh` into `NAME.sysobj` (fixed point `runtime_tests_are_fixed_points`);
  - first line `"avec rt"` prepends `tests/st/lib/rt.st` (`Rt eq:to:`…; trap 7 on the first mismatch);
  - each test runs in a fresh VM after `setUp`.
- VM unit tests: `Vm::with_memory(code, 64)` (never 1 GB except in a dedicated test); `Asm` methods are named after the mnemonics (`rem` for `Mod`).
- Fuzzing (`docs/fuzz.md`):
  - `./fuzz/run.sh target [seconds]` (formats read in the VM);
  - `cargo test --release --features fuzz --test fuzz` (short CI campaigns);
  - cargo-fuzz in `fuzz/` for the Rust decoders.
  - A found defect becomes a regression test in `tests/sunit/fuzzregressions.st` or `tests/fuzz_regressions.rs`.
- Type checking, `st typecheck --all|--class C|--package P [--jobs N] [--baseline F [--update]] [--stats] [--facts] [--coverage] [--init] [--extract [--output F]]` (`docs/types.md`):
  - CI runs `./bench/types.sh` (in job `image-corpus`; baseline `tests/types/baseline.txt`) and it is blocking: fix a new problem, or rewrite the baseline when it is intended; it must not grow in a PR;
  - type coverage floors are in `tests/sunit/typecoverage.st`.

## Benchmarks and profiling
- `./bench/check.sh`:
  - deterministic VM instructions per unit, counted during `Eval`s only (`st --profile-evals`);
  - compared with `bench/baseline.txt`, failing above `BENCH_THRESHOLD` % (3);
  - `--update` only after an intended, accepted change;
  - locally, empty `~/.st/images` first (a cached image written by another `st` run skews counts).
- `./bench/run.sh [name…]`: one bench.
- Wall time across configurations and against Pharo: `./bench/compare.py [-b bench|awfy|micro|system,…] [-i st-interp,st-jit,st-opt,pharo,…] [-n iterations] [-r runs]` (AWFY ports in `bench/awfy/`, micro-benchmarks in `bench/micro/`, report, JSON and SVG in `target/bench-compare/`; Pharo installed into `target/` by `./bench/pharo-setup.sh`; `docs/benchmarks.md`).
  - Noise protocol: compare times only as ratios within one interleaved invocation (`-r 2` or more); the VM instruction counts are the arbiter.
  - `./bench/compare.py --ratchet [--update]`: AWFY VM instructions against `bench/awfy-baseline.txt` (3 %; an informational, non-blocking step of CI job `bench`, shown in its summary).
- Other scripts:
  - interpreter: `./bench/interp.sh` (cost per category), `./bench/cycles.sh` (`perf stat`), `./bench/native.sh` (`perf record`; `ST_FUNCTIONS=f`), `st --st-jit 0 --st-opt 0 --opstats f.st`;
  - `./bench/handlers.sh`;
  - types: `./bench/observe.sh PACKAGE SUITE` (observed types, `EXTRACT=1`);
  - multicore: `./bench/multicore.sh` (`VM_POOL_STATS=1`);
  - object DB: `./bench/odbscale.sh`, `odbwriters.sh`, `odblatency.sh`, `bench/realtime/odb*.st` (`ODB_DIR`, `ODB_SERVER=1`).
- Smalltalk profiler, from a script or a do-it:
  - `(Profiler spyOn: [...]) reportString` or `reportTop: n threshold: pct`;
  - `Profiler start` … `Profiler stop` covers all processes, which is useful for the desktop: drive it from a script with a simulated display (`NativeCellDevice on: DisplaySession simulated settings: UiSettings new`, then `dev handle: event`).
  - It reports self cost and a call tree in VM instructions; `Desktop>>stats` gives frame times.
  - Trust shares, not absolute costs: sampled interpreted code costs about 2.5 times more. Exact counts (the default) break `#noProfiler` and turn the fast sends off: pass `counts: false` to measure costs. In translated code, a short callee is charged to its caller (details: `docs/bureau.md`, Profil).
  - `--opstats` runs in a hooked mode: use its bytecode counts, never its instruction total.
- A real hang: run with a small `--heap-max` to force a trap with a backtrace, or `perf record` with the JIT's perf map.

## VM model
- Cell = `u64`; arithmetic and comparisons in `i64`. Unified memory: the stack grows from 0, `sp` = next free cell (in cells). **`Load`/`Store` addresses are in bytes** (cell c = 8c). Code is separate (`Vec<Instr>`), `ip` = instruction index.
- Binary ops: `a` pushed first, `b` on top, result `a op b`. Comparisons and `Not` give 0/1; jumps: 0 = false.
  - `Add Sub Mul Div Mod Neg` raise `Overflow`/`DivByZero`; `AddOvf…` push the result then a flag.
  - A shift ≥ 64 raises `InvalidShift`.
- Call: arguments then `Call{addr,nargs}`, which pushes `[ret_ip][old_fp][nargs]` and sets `fp = sp`.
  - `LoadLocal(-1)` = last argument, `-nargs` = first, `k >= 0` = locals; `Ret(n)` keeps the top n values.
  - `Pop`/`Free`/`Dup` never go below `fp`; `Load*`/`Store*` require `address + size <= 8 sp`.
  - Running off the end of the code without `Halt` raises `IpOutOfRange`.
- **Stable encoding** (`Instr::encode`/`decode`, `OPCODES`, three words `[opcode a b]`): opcode = declaration order. **Never reorder**; new instructions go at the end. The encoding is used by images, added code, the JIT and the disassembler.
- **`Sys` ops** (`p1 l1 p2 l2 op` → status `-errno`, result via `FETCH`):
  - numbers are in `src/fs.rs`; a new op takes the next free number;
  - implement it for both `RealFs` **and** `MemFs` (deterministic);
  - on the Smalltalk side it goes through `Fs sys:a:b:` (paths made absolute against the process directory);
  - some ops are handled by the VM itself (introspection, added code, child VMs).
- Interrupts:
  - IF (`Sti`/`Cli`), 32 vectors, delivered at the start of an instruction;
  - `SetQuantum` slices count **VM instructions**;
  - `run_slice` never blocks (parked VM).
- **Billed work** (`Vm::bill`): a block instruction or `Sys` op that processes many bytes adds time instructions to the virtual clock, to container budgets and to the current slice (64 bytes per instruction, 8 for `CRYPTO`), without changing the instruction count. Any new op handling an arbitrary size must bill.
- The JIT has the interpreter as **oracle**: same outputs, errors, instruction count, `sp`/`ip` (`tests/jit.rs`, `tests/wasmjit.rs`). Native code is dropped on every `CODE_PATCH`.
- Feature `native` (default) covers everything host-dependent: mmap, POSIX signals, real terminal, `RealFs`, network, Cranelift, binaries.
  - Without it: `Vec` memory, `signal_none.rs`, `MemFs`, the WASM JIT or none.
  - Keep the library compiling for `wasm32-unknown-unknown` and `wasm32-wasip1` (no threads; a panic stops everything).
  - On wasm32, large VM memory comes from `memory.grow` and is paid only on write: never `vec![0; n]` for a huge size.

## System Smalltalk runtime
- 64-bit words, no dynamic checks, no modular arithmetic: any overflow is a VM error (hashes masked to 30/32 bits).
- Memory: `xmalloc` (trap 2 when out of memory) for every structure; `malloc` returns 0 on failure.
  - **`malloc` memory is always zeroed**; `free` only a block nothing points to.
  - Runtime `malloc` memory is never returned. Watch it with `Smalltalk memoryReport`; `tests/sunit/lispmemory.st` fails if an operation starts consuming.
- From Smalltalk:
  - `Lisp call: 'f' with: args` (0–4 `SmallInteger`s);
  - `Lisp swapGlobal: 'g' with: n` (not a folded global);
  - `SysCompiler evaluate: '^…'` compiles a method body of the dialect (about 13 M instructions); handy to read raw memory, e.g. `Memory at:`.
- Closed boot object (`sysobj 2`):
  - header: runtime globals with their values (`SysRuntime globalsSource`); top level as `init@…` functions;
  - checked by `runtime_object_defines_every_function_it_calls` and `runtime_object_declares_every_global_it_uses`.
- Safe-point facts (`99-xsystemfacts.st`, `SysLispFacts`: what collects, what returns an object, roots, transients) feed the verifier's call effects. Keep them up to date with the modules, in the same change.
- Live runtime changes:
  - a change is a module method (`module:method:`), a state transfer (`named:transfer:`) or broken invariants (`breaking:`);
  - validate it with `RuntimeUpdate validate` (two child VMs, same replayed load) before `apply`;
  - the transfer must stay correct for old code still active.
- Runtime invariants (`99-runtimeinvariants.st`, `RuntimeInvariant`, `RuntimePolicy`):
  - each invariant is a global set to 1, read only by functions tagged `<invariant: 'inv-…'>`; `SysCompiler` folds the read while the fact holds;
  - the only writer is `invariant-break!` (through `break:`), which redirects dependents to their precompiled `name@deopt`;
  - a new writer of the fact fails while the invariant holds, and breaks it in its fallback.
- Runtime probes (`RuntimeProbe`, `99-lispprobes.st`): compiled by `SysCompiler`; the entry point becomes a jump to them.

## Smalltalk object model and runtime (`SysRt*`)
- **Values**:
  - SmallInteger is tagged (bit 0 = 1, 63 bits); SmallFloat64 is immediate (low bits 010); everything else is an address aligned on 8.
  - **Test `ptr?` before reading a header.**
- Object layout: `[class][meta][fields]`, with meta = `size << 8 | format`.
  - Formats: 0 pointers, 1 bytes, 2 words, 3 free block.
  - Bits: 3 frozen, 4 marked/copied, 5 forwarded, 6 watched (object DB), 7 escaped (contexts) or vat code (methods).
  - `meta-used` on a class: it has had an instance or a subclass.
- Fixed layouts (classes created by `om-init!`; never change the ivar order from Smalltalk):
  - **CompiledMethod** `[nargs][ntemps][stack][literals][bytes][selector][class][primitive][source][lines][tempNames][jitState]`; blocks are separate CompiledMethods (literal of `PUSH_BLOCK`);
  - **Context** `[sender][pc][sp][method][receiver][outer][temps][stack]`;
  - **BlockClosure** `[outerContext][method][receiver][selector]`;
  - **Process** `[ctx][priority][state][name][seq][sem][main][mask][env][sysResult][onTerminated][vat][allocated][allocBudget]`.
- **Methods are verified and frozen**:
  - every install goes through `method-install!` (`method-verify!`); `class-add-method!` is the raw write, for tests only;
  - fields the runtime reads at a fixed place are read-only from Smalltalk (`runtime-field?`); symbols and class tables are frozen.
- **Primitives**:
  - Declare each primitive once in the primitive table (`SysRtVerify class >> primTableInit`): number, unique name, authority kind, `run-primK!` group (checked by `tests/sunit/primgroups.st`; group 0 always fails).
    - Source code names it `<primitive: #name>`; numbers are rejected in the kernel (`tests/explicit_ratchet.rs`).
    - **Every new primitive method is also declared in `st/kernel/84-typesprims.st`** (checked by `tests/stl/38-typesprims.st`).
  - Dispatch: groups switch with `(case n …)`. Add a `((K) …)` clause, never a `cond` test.
  - Inside a primitive:
    - **re-read receiver and arguments (`arg!`) after `gc-ensure!`**;
    - a failing primitive runs the method's fallback code, which must give the same result or error;
    - a primitive never blocks the VM long: above a size it fails and its fallback works in bounded calls;
    - the GC does only bounded work there (`gc-ensure!`; `gc-ensure-bounded!` for `basicNew`, `basicNew:`, `shallowCopy`).
  - Authority:
    - an authority primitive called with a `Capability` as last argument depends only on it;
    - system calls go through `Fs class>>primSys:…` with `Fs capability` (`Fs useCapability:during:`);
    - the process port receives authority kinds 1–9, so a new primitive of these kinds must make sense when a port refuses or simulates it;
    - kinds denied in a light vat are in the table (`vat-denied?`); in a sealed container, `vmw-sealed-denied?`.
- **Interpreter** (`SysRtInterp`, `run-fast!`):
  - `ip-code`/`ip-lits` are recomputed by `ctx-cache!`: **any code that sets `ip-ctx` other than via `ctx-load!` calls it**;
  - the pc and sp fields of the active context are not kept up to date (`activate!` does not even set them; `ip-pc`/`ip-sp` are the truth): **code that hands `ip-ctx` to Smalltalk or keeps it for later without a send calls `ctx-save!` first** (as `thisContext`, the first block, prim 125, `step-stop!` do);
  - a context is recycled only if its meta is exactly `size << 8`, and one taken from the free list (which ends with 1, not nil or 0) keeps its header;
  - stop `run!` with `(st-abort! 1|2)`;
  - inline bytecodes neither collect, allocate nor switch context;
  - **interrupts are delivered only after an `op-table` handler** (send, return, back jump…), so a loop entirely inside JIT code that never reaches one cannot be interrupted;
  - code that replaces `op-table` entries calls `op-hook!`.
- **Sealed fast paths**:
  - `SEND_ARITH` and `==` execute sealed primitive methods (`SmallInteger>>+`, `Float>>+` on a `SmallFloat64` receiver through `arith-float`, `Object>>==`, `prim-fast!`): redefining them without their primitive is refused;
  - `SEND_SPECIAL` (`special-sels`, same list as `SpecialSels` in `84-stcompiler.st`) respects redefinitions: primitives 1–24 are reached through lookup or `^self other args` forwards.
  - `isNil`, `notNil`, `ifNil:`, `ifNotNil:`, `ifNil:ifNotNil:`, `ifNotNil:ifNil:` (literal blocks) and `timesRepeat:` are compiled inline, as in Pharo (#659): `== nil`, no send. A class (proxy, query witness, mock) that redefines them is reached only by `perform:`; nil, true and false must stay unique (`shallowCopy` answers self).
- **Adaptive optimizer and deoptimization**: code on the uncommon-trap path (`Context>>deoptimizeUncommon`, `Deoptimizer class>>mapOf:`, `DeoptMap`) must not send a message that an optimized version could take, such as `do:` over a collection. Otherwise the trap re-enters itself forever, inside native code. Use inline loops (`to:do:`, `whileTrue:`); `tests/sunit/deoptimization.st` checks it.
- **Runtime ↔ image contract** (`SysRtImage`, `st/contract/N.txt`):
  - When to bump: changing object layouts, a field read at a fixed place, the roots of `roots-map!`, the opcodes or the primitive table requires incrementing `image-contract-version` and adding `st/contract/N+1.txt` (`image_contract_matches_its_version` writes the obtained text).
  - Retiring a primitive: `(prim-retire! n "name")`, only if the fallback gives the same result; its number is never reused, and migration resets the primitive field of the methods that carried it.
  - Importing a saved image (`image-install-prim!`) rebuilds the runtime tables that designate objects: new runtime state pointing to objects outside the roots must be rebuilt or reset there.
- Class names are symbols created before `Symbol` (`fix-symbol-classes!`).
- Debugging: `st-disasm`, `st-backtrace`, `heap-verify` (0 = consistent), `malloc-verify` (runtime malloc blocks, 0 = consistent).
- Traps: 2 heap full, 3 fatal doesNotUnderstand, 4 quota, 5 time, 9 fatal runtime error.

## GC and roots (mandatory in runtime code)
- **Design**:
  - generational: eden + survivors (copying, Cheney), non-moving old space (incremental mark & sweep), cards for large objects;
  - compaction only for cloning a world, images and fragmentation;
  - the old space grows (`heap-grow!`, toward 4 × live, up to `sth-max`; `st --heap`/`--heap-max`): `sth-end` is not fixed, never keep it across safe points.
- **Collection only at safe points**: `gc-check!` (before send, super send, push block) and `gc-ensure! n` (allocating primitives).
- **Never keep an object in a runtime variable across a safe point**: young objects move. Re-read it from the stack or context, or use `root-add!`/`root-get`.
  - `SysTypeChecker` rejects stale objects after a safe point.
  - An address kept for an identity comparison is valid only if `gc-moves` did not change.
- **Every new runtime global that designates an object is a root**: add it to `roots-map!` (`SysRtGc class >> rootsMap:`).
- **Write barrier**:
  - every pointer store into an object goes through `oop-at-put!` (`wb-at!`) or `wb!`;
  - `ctx-at-put!` (no barrier) is only for contexts, freshly allocated objects and integers;
  - an old context stays remembered;
  - during marking the barrier shades the stored value (`gc-shade!`, only while `gc-marking`); block copies call `remember-range!`/`gc-regray!`.
  - Check with `ST_GC_VERIFY=1`; its walk is wrapped in `CLOCK_HIDE` (op 89), so it costs no virtual time or budget.
- **Shared segment** `[sth-base, perm-hi)`:
  - objects there are live without marks;
  - a pointer write that bypasses the barrier calls `perm-dirty!`;
  - test liveness at the end of marking with `gc-marked?`;
  - its pages are copy-on-write between copies of the template: write there only when needed.
- Forwarded objects (lazy `becomeForward:`, `fwd-live`): code that compares identities or reads a received object follows `fwd`/`fwd-same?`.
- Contexts are scanned whole (above `sp` too); `ctx-alloc` nils a recycled context; an escaped context is never recycled.
- Heap walks:
  - in the runtime, `(heap-first)`/`(heap-after o)` only;
  - from Smalltalk, `HeapWalker` (`allInstances`).
  - `nil` is a heap object, never a "not started" marker.
- `Smalltalk gc` collects in preemptible slices (prim 349); `Smalltalk gcAtOnce` in one go. A value left above `sp` can keep an object alive for one collection: a release test does two collections.
- **After any GC change**: run the suite under `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` and `ST_JIT_THRESHOLD=1` (in CI).

## Kernel Smalltalk (`st/kernel/*.st`)
- **Files and syntax**:
  - loaded in alphabetical order after the runtime; GNU class syntax (`Object subclass: Foo [ | a | m [ ] Foo class >> n [ ] Var := expr. ]`, `Foo extend [ ]`, `Eval [ ]`);
  - methods are looked up at run time: a file may use classes loaded after it, but an `Eval` or a class-variable initializer may not;
  - a new kernel file gets its category from `SystemOrganizer class >> kernelUnits` (`82-categories.st`).
- **Free names**: every kernel file ends with `"requires: …"`, its exact free names. `tests/sunit/kernelunits.st` checks it and its message gives the list to write.
  - Brace arrays `{…}` need `Array`.
  - The kernel names no global without a value.
- **Containers**: their reduced kernel (`OutlineSandbox kernelFiles`) contains only some files; `99-x*` and `99-z*` load after the container template.
- **Class variables**: a mutable one is a constant, a `DomainLocal`, or declared shared (`Foo class >> sharedVariables [ ^#(#Var) ]`, after the declarations). Undeclared ones are a ratchet in `tests/sunit/inventory.st`.
- Outside an interactive domain, `Behavior>>compile:` refuses unknown names (`UndeclaredNameError`).
- **Compiler**: `84-st*.st` is the only Smalltalk compiler.
- **Domains** (`docs/domaines.md`):
  - a new kind of object space is a `DomainSpec` preset, not a separate API;
  - units declare `requires:`, `capabilities:`, `private:`, `overrides:`; `UnitLinker` names each service in one place;
  - a private class of a module is written `unit::Class`.
- **Light vats**:
  - with their own symbol table, `asSymbol` gives the vat's symbol, so host code that must run there uses `Vat forHostCode:`;
  - the host translates a vat selector with `aVat symbolFor:`;
  - desktop apps placed in a light vat reach files through `FileAccess`, and their caches are class variables (no `Smalltalk at:put:`).
- **Class history**: `compile:`, `removeSelector:`, `subclass:` and `instanceVariableNames:` notify `ClassHistoryStore`. A multi-change operation runs under `ClassHistoryStore muteDuring:`. A class whose stored data must survive a field change declares `shapeMigrations` (`docs/history.md`).
- **Shell external commands** `!prog args!` exist in the shell only, never in Smalltalk source. A shell line goes through `ShellSyntax expand:` only.
- **Host-specific code** is a method of `Platform` (`Platform current`: `NativePlatform`, `WebPlatform`), not a platform test.
- **Processes**:
  - strict priorities, 10 ms slices, no preemption inside a primitive;
  - each process has its environment (`#cwd`, env vars, Transcript redirection), inherited by copy;
  - desktop: a compositor (priority 6), **one process per application** (5), computations (4);
  - only an application's process touches its views (`post:`/`sync:`, `desktop defer:`/`sync:`); the compositor never waits for an application.
- **Object database**:
  - a persistent object is written only in a transaction of its own process's session;
  - send `DbStub`s only `==`, `dbIsStub`, `identityHash`, `dbStubOid`, `dbStubDb` (anything else loads them);
  - close `ObjectDB read:` views;
  - in server mode, quote sources with `quotedLiteral`.
- **Nodes**: a peer has only the service offered to it. A waiting service returns a promise and works in its own process. Make the container template (`VmWorld makeTemplate`) before any session data on a node that launches VMs for peers.
- **Vats**:
  - strict E semantics (`wait` is forbidden during a turn);
  - send a `FarRef`/`Promise`/`LightRef` only its protocol (`aFarRef -> x` is an eventual send; use `Association key:value:`);
  - `ifTrue:` on a non-boolean sends `mustBeBoolean`.

## Native GUI (`docs/ihm-native.md`)
- The desktop stays cell-based. What does not fit is a **decoration** recorded on cells, only under `c isDecorating` (the terminal must pay nothing: bench `desktop`).
  - A new decoration kind is declared in `PixelLook` (`kinds`, encoding, `isValid:data:`: data may come from untrusted child VMs).
  - Non-overlay decorations are opaque over their whole rectangle (their image starts filled with the paper).
- Rendering is in Smalltalk, without transparency: compose once on a known background, cache (`Color caches`), copy by rows. No rendering primitive.
- `CellPainter` paints changed cell spans, then decorations. Proportional text is positioned by its whole run (`proportionalSpans:of:`): never cut a span inside a run.
- **Display protocol** (versioned, `hello`; currently 10):
  - a new message goes into `ffi/display-core.c` (shared by GTK and Cocoa), then `DisplaySimulator` (`91-display.st`) and `web/www/display.js`;
  - bump the version and guard the sender (`DisplaySession>>canX`);
  - bound every size the helper reads.
- Pixel-precise window drag (`lift`, `liftHole`, `pointer`, `drop`): the helper moves a pixel copy; the transparent title strip (`Desktop>>seeThroughOf:`) is not part of it.
- **Settings**: `UiSettings` (`~/.st/ui-settings`); themes `platine` (GEM menus) and `nuit` (NeXT menus: `menus #vertical`); `Desktop>>menuStyle`.
- **Menus**: an entry is chosen by the **first letter of its label**, so a new label must not reuse another entry's initial.

## Pitfalls
- `1 to: n do: [:i | … [ … i … ] …]` (inlined): all blocks share `i`. Use `(1 to: n) do:` to capture per iteration.
- A double quote inside a Smalltalk comment closes it. `nil`, `true` and `false` are reserved (hence `Is nilValue`). The parser does not keep `true` as a pragma argument.
- Cascade: `(self expect: x) to beAtLeast: 1; beAtMost: 5` (`; to …` is invalid).
- Pipes: `sortBy:` takes a block.
- Strings: `String>>lines` gives words; use `splitLines`.
- Collections:
  - `Dictionary>>copy` and `Set>>copy` share storage (use `Set withAll:` for a real copy);
  - `Dictionary =` is identity.
- Two kernel classes are named `View` (`89-views.st`, edge views; `92-widgets.st`, widgets, which replaces the first): **changing `92-widgets.st` breaks `st/boot/regen.sh`** ("View : undefined variable owner"). Extend widgets with a subclass or an `extend` in another file (e.g. `93-i18nui.st` extends `PopupMenu`), and keep per-instance state in `propertyAt:put:`.
- `ShellTool`, `Debugger` and other tools inherit from `Application`: do not reuse its ivar names (`process`, `desktop`, `state`…).
- Tests:
  - a test that runs a suite containing its own class loops forever;
  - an object captured by a live block stays alive (weak-reference tests create objects and actions in separate methods).
- A runtime global is not per container: a container is a separate VM; exchanges go through copied (Wire) messages.
- **Proxies**:
  - a new one is a `Proxy` (`ProxyHandler`, or `ProxyCore`), never a class without a superclass;
  - recognize proxies with `LiveObjectMirror isProxy:`.
- **Edges**:
  - a `MembraneRef` answers only its own protocol;
  - code that classifies arbitrary values tests `x class == MembraneRef` first (after `dbIsStub`);
  - do not import `signalerContext`, `sender` or `receiver` into a confined vat's view.
- **Untrusted bytes** (network, files, containers, object DB, images, fonts, child-VM decorations, display helper):
  - bound every size or count read by what remains;
  - raise only the format's error (`WireError`, `DbError`, `OutlineError`), never another `Error` or a trap;
  - when there are two implementations (primitive and Smalltalk, two parsers), they must agree exactly; fuzzing checks this;
  - reset a reused buffer with `sb-reset!`.
- **Replicated sessions**: `ReplicatedSession>>outputs` returns each publication once. A replica gets only the stream (use `Replica now`/`random`). Everything a peer sends to a view goes through a verified format.
- **Class hashes**: without `Crypto` (light vat, sealed container, reduced kernel), `Sha256` runs in Smalltalk (about 2.5 M instructions per 64-byte block), so compute fingerprints outside timed paths. Both ends of a registry must declare a class identically (otherwise "shape mismatch").
- Added VM code only grows (mostly live method-JIT translations, which converge). Measure with `Smalltalk memoryReport` and `bench/realtime/session.st`; see [journal/memoire.md](docs/journal/memoire.md).

## CI and release
Workflows in `.github/workflows/`:

| Workflow | What it runs | When |
|---|---|---|
| `ci.yml` | jobs `lint` (fmt, clippy), `wasm`, `systeme` (Linux x86_64/aarch64 builds and tests, blocking `jit` job; steps in `systeme.yml`, shared with `macos.yml`; aarch64 runs only the JIT job on PRs), `bench`, `ffi`, `recettes`, `image-corpus` (also runs `bench/types.sh`), `fuzz` | every PR and push. Each job waits for a machine: add one only if worth it |
| `macos.yml` | the same steps on macOS | optional, outside the CI verdict: master, manually, on PRs labelled `macos` or touching OS code; blocking for a release |
| `variantes.yml` | GC and compiler variants, minimal and latest Rust | weekly, and on GC or compiler PRs |
| `audit.yml` | cargo-deny | — |
| `benchmarks.yml` | `bench/compare.py` against Pharo: AWFY, micro-benchmarks, system workloads, start-up; reports and charts as artifacts | weekly and manually, outside the CI verdict |
| `fuzz.yml` | fuzz campaigns | weekly |
| `release.yml` | full CI, archives per target plus the web page, `SHA256SUMS`, attestation, then `pages.yml` | on a `v*` tag |

- The toolchain is pinned by `RUST_TOOLCHAIN` in each workflow: bump it everywhere at once.
- Actions are pinned by SHA.
- Nothing is pushed automatically.

Details: [journal/outillage.md](docs/journal/outillage.md).
