# A stack VM in Rust, a Smalltalk system on top

A complete Smalltalk system built layer by layer on a small stack virtual machine written in Rust.
The VM knows nothing about objects: the Smalltalk runtime (interpreter, GC, primitives, JIT of
methods) is written in a typed low-level dialect of Smalltalk, compiled to VM instructions by the
system itself.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ Desktop (terminal or native GUI) and tools: Workspace, Browser, debugger,  │
│ shell, editor, spreadsheet, slides, calendar, outliner, chat…  st/kernel/  │
├────────────────────────────────────────────────────────────────────────────┤
│ Smalltalk kernel: classes, collections, processes, exceptions, files,      │
│ network, gradual types, object database, vats, nodes, replicas  st/kernel/ │
├────────────────────────────────────────────────────────────────────────────┤
│ Runtime in system Smalltalk: bytecode interpreter, generational GC,        │
│ primitives, method JIT and adaptive optimizer      st/kernel/99-xsystem*.st│
├────────────────────────────────────────────────────────────────────────────┤
│ Stack VM in Rust: linear memory, calls, interrupts, files, sockets, TLS,   │
│ child VMs, Cranelift JIT (WASM JIT in the browser)                 src/    │
└────────────────────────────────────────────────────────────────────────────┘
```

Highlights:

- Self-hosted: the Smalltalk compiler is written in Smalltalk, and the boot objects in `st/boot/` are rebuilt by the system itself.
- Performance: a Cranelift JIT for hot VM code, and a JIT plus a Sista-like adaptive optimizer (SSA IR, deoptimization) for Smalltalk methods.
- Gradual structural types, with type checking and inference.
- Isolation: containers (separate VMs), E-style vats with promises, membranes, capabilities and proxies.
- Distribution: nodes talking CapTP over the network, and Croquet-style replicated sessions.
- Persistence: a transactional object database with a server mode, and saved images with offline migration.
- Runs on Linux, macOS and in the browser (WebAssembly).

The project is being migrated from French to English: much of the existing code and documentation is still in French.

## Building

Requirements: Rust 1.92 or later (edition 2024), on Linux or macOS.

```sh
cargo build --release
```

This builds two binaries in `target/release/`:
- `st`: the Smalltalk system. It embeds its runtime and kernel, so it can be copied anywhere.
- `vm`: a small demo of the bare VM.

Optional parts:

```sh
make -C ffi st-display        # native GUI helper (GTK 4, or Cocoa on macOS)
make -C ffi                   # remote FFI helper (GObject Introspection, GLib >= 2.80)
./wasm/build-web.sh           # web page: VM in WebAssembly, served from web/www/
```

Prebuilt archives (Linux x86_64 and aarch64, macOS arm64) are attached to each `v*` release.

## Running

```sh
./target/release/st file.st          # load the kernel, then run file.st
./target/release/st -i               # interactive shell
./target/release/st --gui            # full-screen desktop in the terminal
./target/release/st --gui=native     # desktop in a native window (needs ffi/st-display)
./target/release/st --help           # all options (images, JIT, profiling, type checking…)
```

## Tests

```sh
cargo test                                  # everything
cargo test --release --test smalltalk       # Smalltalk programs and suites
SUNIT_ONLY=name cargo test --release --test smalltalk smalltalk_suites   # one suite
cargo clippy --all-targets && cargo fmt --check
```

The full suite and its variants (GC, JIT, compiler) run in CI.

## Documentation

- [`docs/`](docs/): user guides (in French). Good starting points:
  - [desktop](docs/bureau.md) and [desktop applications](docs/applications.md);
  - [native GUI](docs/ihm-native.md) and [web page](docs/web.md);
  - [types](docs/types.md), [JIT](docs/jit.md), [tests](docs/tests.md);
  - [vats](docs/vats.md), [distribution](docs/distribution.md), [replicated sessions](docs/croquet.md);
  - [system Smalltalk](docs/smalltalk-systeme.md) and [images](docs/migration-image.md).
- [`docs/journal/`](docs/journal/README.md): design notes, history and measurements, by topic.
- [`AGENTS.md`](AGENTS.md): working rules, commands and pitfalls for contributors.

## License

MIT, see [LICENSE](LICENSE).
