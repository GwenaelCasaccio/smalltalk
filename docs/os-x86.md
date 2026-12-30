# The system on bare x86_64 (QEMU, VirtualBox)

The Smalltalk system can boot without an operating system underneath: a small Rust kernel (`os/kernel`) starts the machine and runs the same VM as the host version (`vm` crate, compiled without `std`). This is epic #81; the work log is [`journal/os-x86.md`](journal/os-x86.md).

What works today (step 2 of the epic): the REPL on the serial console, Smalltalk scripts run headless (the tests), the image resumed at boot. Not yet: screen, keyboard and mouse (step 3), disk (step 4), network (step 5), drivers in Smalltalk (step 6), JIT (step 7), several processors (step 8).

## Build

Requirements: the Rust toolchain of the repository with the target `x86_64-unknown-none` (`rustup target add x86_64-unknown-none`), QEMU (`qemu-system-x86_64`); for an ISO, `grub-mkrescue` (packages `grub-pc-bin`, and `grub-efi-amd64-bin` plus `mtools` for UEFI) and `xorriso`.

```sh
os/build.sh          # os/out/st-os (the kernel) and os/out/st-os.img (its image)
```

The kernel is a Multiboot executable (ELF, loaded at 1 MiB). The image is written on the host by `os/mkimage`, which runs the same program as the kernel (`os/recipe.rs`) with the JIT: about 3 s. The kernel has no JIT yet, so loading the Smalltalk kernel from its sources would take minutes; it resumes the image in about a second. The image only fits the kernel built from the same sources: rebuild both together.

## Run

```sh
os/qemu.sh                          # REPL on the terminal (serial port); Ctrl-D powers off
os/qemu.sh --script hello.st        # runs hello.st, prints its output, powers off
os/qemu.sh --script t.st --virtual-clock   # the VM's clock counts instructions (tests)
os/qemu.sh -- -smp 2                # extra QEMU arguments after --
```

`os/qemu.sh` exits with the status of the system (0 = success; a failing script or test run gives its status), using QEMU's `isa-debug-exit` device. It uses KVM when it can and falls back to emulation (`--tcg` or `OS_TCG=1` to force it: about 6 times slower). `Ctrl-A X` leaves QEMU at any time.

A script is an ordinary Smalltalk file, like the files given to `st` (`Eval [ ... ]`, class definitions); its `Transcript` output goes to the console. Files live in memory (`MemFs`) and are lost at power-off until the disk driver of step 4.

## ISO, VirtualBox and real machines

```sh
os/mkiso.sh                    # os/out/st-os.iso: GRUB, the kernel and its image
os/mkiso.sh out/r.iso reboot   # kernel arguments after the file name
```

The ISO boots under BIOS and UEFI (GRUB). The console is the first serial port (COM1, 115200 bits/s); GRUB's menu is on the serial port and the screen. In VirtualBox: a machine of type "Other (64-bit)" with 1 GiB of memory, the ISO in its optical drive, and its serial port 1 (COM1) set to a raw file or a pipe/socket to talk to the REPL.

## Kernel command line

Words given to the kernel (QEMU `-append`, GRUB `multiboot /boot/st-os WORDS`):

| Word | Effect |
|---|---|
| `script` | run the second module as a Smalltalk file, then power off |
| `virtual-clock` | the VM's clock counts instructions (1 µs per 100), like the test harness |
| `reboot` | restart instead of powering off when the VM stops |

Modules (QEMU `-initrd image,script`, GRUB `module`): first the image (an empty module, or none, boots from the Smalltalk sources), then the script.

## Tests

```sh
os/build.sh && tests/os/run.sh      # all of them (about 15 s with KVM)
tests/os/run.sh 10-basics            # one script; `suites`, `repl`
OS_BLESS=1 tests/os/run.sh NAME      # write the expected output of tests/os/NAME.st
```

- `tests/os/NAME.st` runs as a script under the virtual clock; its output without the kernel's lines (`st-os: ...`) must equal `tests/os/NAME.txt`.
- `tests/os/suites.txt` lists SUnit suites of `tests/sunit/` that must pass on bare metal.
- The REPL test types `(3 + 4) * 6` on the serial port and waits for `=> 42`.

The CI job `os` checks that the VM core compiles without `std` (`cargo check --lib --target x86_64-unknown-none --no-default-features`), builds the kernel and the image, and runs these tests in QEMU without a screen.

## How it fits together

- **Core without `std`.** The `vm` crate is `no_std` when the target has no operating system (`target_os = "none"`); what it needed from `std` goes through `src/sys.rs` (locks, clocks, hash maps, environment, threads, logging), which only re-exports `std` on every hosted target. A host without an OS installs its clocks, sleep and log with `vm::sys::set_host_hooks`.
- **Kernel** (`os/kernel/src`): `boot.rs` (Multiboot entry, long mode), `cpu.rs` (interrupts, PIC, PIT, time-stamp counter), `serial.rs` (16550), `heap.rs` (allocator), `rtc.rs` (wall clock), `console.rs` (the VM's terminal on the serial port), `power.rs` (power off, reboot), `main.rs`.
- **Same program as the image.** `os/recipe.rs` is shared by the kernel and `os/mkimage`: heap sizes, boot items and the image fingerprint must match exactly, or the kernel ignores the image (`st-os: image ignored (...)` on the console) and boots from the sources.
- A CPU exception prints the registers on the console and powers off (status 3); a kernel panic prints its message (status 4); a VM error (trap) gives status 2.
