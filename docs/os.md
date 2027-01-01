# The system on bare x86_64 (QEMU, VirtualBox)

The Smalltalk system can boot without an operating system underneath: a small Rust kernel (`os/kernel`) starts the machine and runs the same VM as the host version (`vm` crate, compiled without `std`). This is epic #81; the work log is [`journal/os-x86.md`](journal/os-x86.md).

What works today (step 8 of the epic): the REPL on the serial console, Smalltalk scripts run headless (the tests), the image resumed at boot, the Monolithe desktop full screen on the frame buffer with a PS/2 keyboard and mouse (driven from Smalltalk since #618), files kept on a SATA disk (AHCI) and the system booting from an image on that disk, TCP/IP on an e1000 network card (its driver in Smalltalk since #624, the stack still the kernel's; DHCP, DNS, distributed nodes between machines), drivers written in Smalltalk with hardware capabilities (I/O ports, interrupt lines, the PCI bus, device memory, DMA buffers; a 16550 serial driver, QEMU's edu device), the VM's JIT (Cranelift) with executable memory managed by the kernel, a native code cache shipped with the system and kept on the disk, the method JIT of Smalltalk, several processors running child VMs (the VM's thread pool on the other processors, preempted, the disk's and, with `rustdrv=e1000`, the network card's interrupts on another processor). Not yet: TLS; the adaptive optimizer is there but kept off (see JIT); the root VM stays on the first processor (a VM is single-threaded: parallelism is child VMs, as on a host).

## Build

Requirements: the Rust toolchain of the repository with the target `x86_64-unknown-none` (`rustup target add x86_64-unknown-none`), QEMU (`qemu-system-x86_64`); for an ISO, `grub-mkrescue` (packages `grub-common`, `grub-pc-bin`, and `grub-efi-amd64-bin` plus `mtools` for UEFI) and `xorriso`; `ovmf` to boot it under UEFI in QEMU; `gdb` to debug the kernel.

```sh
os/build.sh          # os/out/st-os (the kernel) and os/out/st-os.img (its image)
os/dist.sh           # also os/out/st-os.iso (BIOS + UEFI) and os/out/st-os.disk (data disk with the image)
os/dist.sh --archive NAME   # and os/out/NAME.tar.gz: kernel, image, ISO, disk, qemu.sh, vbox.sh, this guide
```

Each release publishes that archive (`vm-vX.Y.Z-os-x86_64.tar.gz`, job `os` of `release.yml`, after checking that the ISO boots by BIOS and UEFI). Unpacked, `./qemu.sh` and `./vbox.sh` use the files next to them.

The kernel is a Multiboot executable (ELF, loaded at 1 MiB). The image is written on the host by `os/mkimage`, which runs the same program as the kernel (`os/recipe.rs`) with the JIT: about 3 s. Loading the Smalltalk kernel from its sources takes about 35 s even with the JIT; the kernel resumes the image in about a second. The image only fits the kernel built from the same sources: rebuild both together.

## Run

```sh
os/qemu.sh                          # REPL on the terminal (serial port); Ctrl-D powers off
os/qemu.sh --script hello.st        # runs hello.st, prints its output, powers off
os/qemu.sh --script t.st --virtual-clock   # the VM's clock counts instructions (tests)
os/qemu.sh --desktop                # the desktop full screen in a QEMU window
os/qemu.sh --gui                    # the REPL, with the screen in a window (empty until used)
os/qemu.sh --append "fb=800x600 keymap=fr" --desktop   # more kernel command-line words
os/qemu.sh --disk st.disk           # with a SATA disk backed by the raw file st.disk
os/qemu.sh --no-image --disk st.disk   # boot from the image kept on the disk
os/qemu.sh --net user              # an e1000 card on QEMU's user network (NAT, DHCP)
os/qemu.sh --net user,hostfwd=tcp:127.0.0.1:7000-:7000   # port 7000 of the host reaches the machine
os/qemu.sh --iso os/out/st-os.iso   # boot the ISO through GRUB (BIOS)
os/qemu.sh --iso os/out/st-os.iso --uefi   # the same under UEFI (OVMF, q35 machine)
os/qemu.sh --gdb --script t.st      # stopped before the first instruction, gdb server on :1234
os/qemu.sh -- -smp 2                # extra QEMU arguments after --
```

`os/qemu.sh` exits with the status of the system (0 = success; a failing script or test run gives its status), using QEMU's `isa-debug-exit` device. It uses KVM when it can and falls back to emulation (`--tcg` or `OS_TCG=1` to force it: about 6 times slower). `Ctrl-A X` leaves QEMU at any time.

A script is an ordinary Smalltalk file, like the files given to `st` (`Eval [ ... ]`, class definitions); its `Transcript` output goes to the console. Without a disk, files live in memory (`MemFs`) and are lost at power-off.

## Disk

With a SATA disk on an AHCI controller (VirtualBox's default controller; QEMU's q35 machine has one built in, `os/qemu.sh --disk FILE` adds one to the pc machine), the system's files are kept on it:

- **Driver** (`os/kernel/src/ahci.rs`): the first port with a disk of the first controller that has one (the other controllers are left to Smalltalk, below), DMA through a 1 MiB bounce buffer, the processor halted (`hlt`) until the controller's interrupt (or the next timer tick) ends each command; `FLUSH CACHE` at each commit. 512-byte sectors only.
- **File system** (`src/diskfs.rs`, in the VM core, tested on the host): the files live in memory as before (`MemFs`) and the disk holds the last *committed* state. A commit happens at each `Fs fsync:` after a change, and when the system stops (power-off, reboot, VM error). A commit is atomic: a power cut during one leaves the state before it. Copy on write (a commit never overwrites a block of the committed state), two superblock slots written in turn, SHA-256 of the metadata and of every extent checked at mount; unchanged, renamed and copied files keep their blocks, an append writes only the new bytes. Details in the module's documentation.
- Everything goes on the disk: the image store (`~/.st/images`: pages addressed by content and manifests), saved images, object databases, any file. All the files must fit in memory (256 MiB of them at most are read at boot).
- **Blank disks** (first 8 KiB zero) get a new file system at the first commit. A disk with anything else and no valid superblock is never written: the system runs on memory files and says so (`st-os: disk not mounted`). `nodisk` on the command line leaves any disk alone.
- **Boot from the disk**: without an image module, the kernel resumes `/boot/st-os.img` of the disk. `os/mkimage/target/release/st-os-mkimage OUT.img --disk OUT.disk [MIB]` writes such a disk (raw, 128 MiB by default, its last quarter left to the kernel's area: the native code cache, see JIT).
- Preserved images and snapshots (`docs/migration-image.md`) work on the disk like any file, but writing one is slow: about 3 minutes for the whole system with the VM's JIT (5 without), measured before the method JIT was on.

## Screen, keyboard and mouse

The desktop is the native one (`docs/ihm-native.md`): Smalltalk paints the screen and talks to a display helper through the protocol of `91-display.st`. On bare metal the helper is `FramebufferDisplay` (`os/st/baremetal.st`), a `DisplaySimulator` inside the VM that copies every change to the frame buffer and draws the mouse pointer there. `Platform current` is `BareMetalPlatform` (the kernel sets `ST_PLATFORM=bare-metal`), so `DisplaySession open`, `NativeCellDevice open` and `Desktop openNative` work as on the host. The window is the whole screen.

- Frame buffer: the one GRUB set up (VBE under BIOS, GOP under UEFI; the kernel asks for 1024 x 768 x 32 in its Multiboot header), else the Bochs display adapter of QEMU (`-vga std`) and VirtualBox (VBoxVGA, VBoxSVGA), programmed by the kernel (`fb=WxH`, 1024 x 768 by default). 32 bits per pixel only.
- Keyboard and mouse: PS/2 (i8042), driven from Smalltalk (`Ps2Controller`, see Drivers in Smalltalk): it sets the controller up and takes the bytes at each interrupt; with `rustdrv=ps2` the kernel's driver does and queues them for `/dev/kbd` and `/dev/mouse`. Smalltalk decodes the scan codes (set 1) with a layout (`us` by default, `keymap=fr` for AZERTY with AltGr) and the 3-byte mouse packets, and sends the helper's `key` and `mouse` events. The keyboard repeats keys itself (500 ms, 30 per second). No wheel (plain PS/2 mouse).
- Devices are files of the kernel's file system (`os/kernel/src/devfs.rs`), so Smalltalk uses `Fs` and no new primitive: `/dev/fb0` (pixels, written with the system call `WRITE_AT`), `/dev/fbinfo` (`width height pitch`; writing `mode` after a mode change from Smalltalk, #623), `/dev/kbd` and `/dev/mouse` (with `rustdrv=ps2` only: bytes since the last read; read every 10 ms), `/dev/fbsum` and `/dev/checksum` (the helper's pixel checksum, computed by the kernel: Smalltalk took minutes for it without a JIT).
- Speed (QEMU with KVM, 640 x 480; the native caches are warmed up in the image by `os/mkimage`): the first desktop frame about 1.4 s with the JIT (13 s without), a window opened 0.8 s, a full repaint 0.1 s; later frames repaint what changed.

## Network

With an Intel PRO/1000 card (`8086:100e`: QEMU's `e1000`, VirtualBox's "Intel PRO/1000 MT Desktop"; `os/qemu.sh --net SPEC`, without it the machine has no card), the sockets of Smalltalk (`Socket`, `ServerSocket`, `88-net.st`) and everything above them (nodes, CapTP, chat, the object database server) reach the network:

- **Driver**: in Smalltalk since #624 (`E1000Driver`, `os/st/hardware.st`): bound at boot by the machine's device manager (`BareMetalPlatform startDrivers`, `DeviceManager system`) and run supervised in its light vat; two rings of 128 descriptors and their 2 KiB buffers in DMA buffers, its registers through `MmioRegister`s (requests prepared once), its methods translated by the method JIT before it runs (`PciDriver>>hotMethods:`, `Optimizer translateSoon:`), its level-triggered line acknowledged after the cause register is read. It hands the frames to the kernel's stack through the packet file `/dev/netif` (`os/kernel/src/netif.rs`): the kernel copies them between its queues and the driver's DMA buffers (`rx K OFF:LEN…`, `tx K OFF STRIDE N`, or their binary forms `rxb `/`txb `, which the driver uses), so the bytes do not pass through Smalltalk; the driver writes `up MAC` once the card is set up and the stack is made then (kept if the driver restarts). Frames to send wake the driver like an interrupt (pseudo-line 32 in its `InterruptSet`). With `rustdrv=e1000` the kernel's driver (`os/kernel/src/e1000.rs`) runs instead, its interrupt only waking the processor. The Smalltalk driver is still slower (see the journal, after step 7): 4-30 MB/s against 6-120 MB/s, 2.4-14 ms round trips against 1.1-4.3 ms on a loaded host; about 150 k VM instructions per pass of the driver.
- **Stack** (`os/kernel/src/net.rs`): `smoltcp` (IPv4, TCP, DHCP, DNS), behind the VM's `NET_*` operations: nothing blocks, the stack is polled at each network operation and while the processor waits, and each socket change raises the VM's job vector tagged with the socket, as on the host.
- **Stack in Smalltalk** (#631, under way; `st/kernel/88-netip.st`): `IpStack` (Ethernet, ARP with a cache and bounded waiting queues, IPv4 without fragments, ICMP echo answered and sent, UDP ports, a DHCP client (`startDhcp`), a DNS resolver (`resolve:`) and TCP (`st/kernel/88-nettcp.st`: `tcpConnect:port:`, `tcpListen:backlog:`; retransmission with an estimated RTO, NewReno congestion control, window scaling, keep-alive, RFC 5961 checks, bounded queues and backlogs); everything received is parsed with bounds and only `NetFormatError` is raised, then counted in `stats`). On a machine it runs in its own process (`IpStackRunner`: frames by `deliver:`, requests by `sync:`/`do:`, timers every 100 ms) and takes the card from the kernel's stack with `IpStackLink takeCardFor: aStack` (the device manager's driver stopped, a new one started on an `IpStackLink`): `runner sync: [:s | s ping: '10.0.2.2']`. Not the default: sockets use the kernel's stack, which is about 50 times cheaper per byte (journal, steps 10-11); the kernel word `net=smalltalk` gives the card to the Smalltalk stack at boot (fixed address from `ip=`/`gw=`, else DHCP) and sends the root VM's sockets to other machines through it (`TcpSockets`: `Socket`, `ServerSocket` and TLS work unchanged; loopback, the machine's own address and child VMs stay on the kernel's sockets). By hand: `runner sync: [:s | s tcpConnect: '10.0.2.2' port: 80]` gives a `TcpConnection` with the byte-stream protocol of a `Socket` (`send:`, `nextLine`, `receive`, `waitUntil:timeoutMs:`, `close`). The kernel's stack now answers echoes (smoltcp's `auto-icmp-echo-reply`).
- **Local connections** (`127.0.0.1`, `localhost`, `unix:`, `rendezvous:`) stay inside the machine, in the simulated network of the core (`MemNet`, as on the web page); a listener listens on both. So the suites with local sockets pass with or without a card.
- **Addresses**: DHCP at boot (3 s at most; with the Smalltalk driver, when it starts, before the script or the REPL), or `ip=A.B.C.D/N`, `gw=A.B.C.D`, `dns=A.B.C.D` on the command line; `nonet` leaves the card alone.
- **Random bytes** (`Crypto randomHex:`, keys, the TCP stack's seed): the processor's `RDRAND` (`os/qemu.sh` gives QEMU `-cpu max`); without it, the time-stamp counter mixed by SplitMix64, which is predictable (the console says so at boot).
- **No TLS yet**: `tls` in the options of a connection or a listener is refused (`NetError`). What is known (journal, 2026-12-30): `rustls` with `ring` does not build for the kernel's soft-float target (ring requires SSE2); `rustls` with the RustCrypto provider (`rustls-rustcrypto`, alpha, not audited) does, with the software back ends of its crates (`--cfg polyval_force_soft`, `aes_force_soft`, `poly1305_force_soft`, `chacha20_force_soft`, `curve25519_dalek_backend="serial"`) and `getrandom`'s custom source (RDRAND). Left to do: the TLS layer over smoltcp's sockets with `rustls`'s unbuffered API (the only one without `std`), certificates and keys read from the disk, the fingerprint pinning of the host, a time source, tests against a TLS server of the host.
- Two machines on one wire: `os/qemu.sh --net socket,listen=127.0.0.1:P --mac 52:54:00:00:00:01 --append ip=10.0.0.1/24` and `--net socket,connect=127.0.0.1:P --mac 52:54:00:00:00:02 --append ip=10.0.0.2/24`.

## JIT

The VM's JIT (`src/vm/jit.rs`, `docs/jit.md`: regions of VM instructions compiled by Cranelift, the interpreter as oracle) runs on bare metal as on a host, without `cranelift-jit` and without `std`:

- **Its own module**: Cranelift's `Context::compile` makes the machine code of a region, which has no relocation (helpers are called through `JitCtx`, other regions through the entry table); the code is copied into executable memory that the kernel gives (`vm::vm::jit::set_exec_memory`). On a host the same module runs with `VM_JIT_MODULE=own` (tests).
- **Executable memory** (`os/kernel/src/exec.rs`): pages of a region of their own (64 GiB of addresses at 256 GiB, never reused), mapped writable and not executable, then read-only and executable once the code is in (W^X, `CR0.WP` so the kernel respects it too). With NX, the identity map above the kernel (heap, VM memory, devices) is not executable.
- **Processor**: the ISA is x86-64 at a named level, the highest of `x86-64` and `x86-64-v2` that `cpuid` reports (no AVX: the kernel does not enable its state); SSE is enabled for the code; the kernel stays soft-float. NaN results of float operations go back to the interpreter, whose software floats make other NaN bits.
- **Kernel words**: on by default; `nojit` turns it off, `jit-threshold=N` compiles a region at its N-th entry (1 for the oracle tests: `OS_APPEND=jit-threshold=1 tests/os/run.sh`). The console reports the regions, the compile time and the pages of code at the end.
- **Speed** (QEMU with KVM): a loop of 300 000 additions 0.2-0.4 s (3.2 s without), the first desktop frame 1.4 s (13 s), `Object compile:` of a short method 7 ms (121 ms). Compiling costs 6-25 ms per region (measured on a loaded host), which the native code cache saves.
- **Native code cache** (#585): the machine code of regions, taken at a region's second entry instead of compiling it. Two of them, both read by the kernel only:
  - **shipped**, read-only: `os/build.sh` makes `os/out/st-os.native` with `st-os-mkimage --native` (the image resumed on the host with exactly the kernel's code: `vm::vm::jit::set_bare_metal_target`, then `os/warm.st`, the desktop included); `os/qemu.sh` gives it as a module (`--native F`, `--no-native`), the ISO and the release archive carry it. The kernel finds it by its name (`*.native`); it is trusted like the kernel itself;
  - **on the disk**: the regions compiled during a session, written at power-off to the **kernel's area**, the last quarter of the disk (128 MiB at most, none under 16 MiB) outside the file system, and read at the next boot. Its content runs in ring 0, so no file operation can reach it: the file system sees the disk without that area, a file named like a cache is only a file, and the area's bytes are checked (SHA-256 of its header and data) when read. A disk formatted before (its file system takes it whole) has no area; `st-os-mkimage --disk` leaves it.
  - A cache made for another image, kernel or processor level, or damaged, is ignored (the console says why) and its regions compiled; a damaged region alone is refused when it would serve. `nocache` turns both off; `cache-check` compiles each served region again and compares (the console reports how many differed: always 0 so far).
  - Measured with `os/bench.st`: a whole run 1.5 s with the cache, 3.4 s without; the desktop's first frame 0.2 s against 0.9 s (method JIT on).
- The method JIT of Smalltalk (`SysRtJit`) is on (`ST_JIT` in `os/recipe.rs`): with the cache, loops run 2.6 times faster and collections 1.3; the desktop's first frame is 70 ms slower than without it (the translations themselves). The adaptive optimizer stays off (`ST_OPT`): no measurable gain on top of it there (measurements in the journal).

## VM memory

Each VM reserves 768 MiB (the two blocks of the Smalltalk heap at their 128 MiB maximum, and 512 MiB for the runtime's own memory: `HEAP_MAX` and `RUNTIME` in `os/recipe.rs`) but pays only for the pages it writes, as with `mmap` on a host (`os/kernel/src/vmem.rs`, through `vm::sys::MemoryHooks`):

- **Demand paging**: the memory is a range of 192 GiB of addresses at 320 GiB; a page is mapped at its first access by the page-fault handler (the shared zero page for a read, a zeroed frame of the heap for a write). Clearing a range (`zero_cells`, the heap's reservation at start) only clears the pages already written.
- **Copy on write**: a child VM (`VmWorld`, `Workers`, the template's copies) starts as a copy of its parent's memory and code that shares their written pages read-only; the first write to a shared page copies it. Twelve containers alive at once take about 100 MiB in all, and `99-vmworld-nested` (86 VMs over its run) runs in 1 GiB.
- **Processors**: a write fault that gives a page a new frame (copy on write, the zero page) drops the old translation on its own processor only; before each slice of a pool VM, which may have run on another processor just before, the kernel flushes the processor's translations if such a fault happened since (`MemoryHooks::enter`).
- **Released memory**: its frames go back to the heap at once; its addresses serve again once every processor has dropped its translations (each one does at its timer tick, 1 ms). Making a parent's pages read-only for a copy waits until the other processors have (an IPI).
- The console reports at the end the VM memory written now and at most, the reservations, the page faults and the pages shared by copies.

## Several processors

With more than one processor (QEMU `-smp N`, `os/qemu.sh ... -- -smp 4 -m 3G`), the kernel starts the others and the VM's thread pool (`src/vm/pool.rs`, `docs/parallelisme.md`) runs child VMs on them, as on a host:

- **Start** (`os/kernel/src/smp.rs`): processors listed by the ACPI MADT, started by INIT and STARTUP IPIs into a trampoline at 0x8000 that goes to long mode on the boot page tables. The console says `st-os: N processors`. `nosmp` keeps one processor; without an ACPI table (some UEFI firmware), one processor too.
- **Roles**: the first processor runs the root VM, the console, PS/2, the timer and the lines of Smalltalk drivers; the last one also takes the disk's and the network card's interrupts and serves the network stack; the others run kernel threads: the pool's workers and monitor, each child VM's slices. Each has its local APIC timer (1 ms) to end its waits; a new thread wakes its processor by an IPI.
- **Device interrupts** (`os/kernel/src/ioapic.rs`): with several processors they go through the I/O APIC (from the MADT, with its interrupt source overrides) instead of the 8259s, which are masked. The AHCI and e1000 lines go to the last processor: a disk command's end wakes the first one by an IPI (it waits in `hlt`), the card's interrupt makes a kernel thread there poll the network stack (also every 10 ms for its timers; the first processor still polls it while the VM waits). `noioapic` keeps the 8259s and every interrupt on the first processor. The console reports interrupts per line and processor (`device interrupts: irq11 cpu3: 10`).
- **Kernel threads**: 1 MiB stack each, placed on the processor with the fewest; they switch when one sleeps (a condition wait, the monitor's tick) or ends, and a thread that ran 10 ms while another of its processor is ready is preempted at the timer tick (its SSE state saved: JIT code keeps floats in XMM registers). A thread holding a lock (the core's `Mutex`, the kernel heap's, `vmem`'s, `exec`'s) is not preempted, so no thread spins on a lock held by a thread of its own processor. `thread_local!` of the VM core gives each thread its own value (`vm::sys::ThreadHooks`), dropped when the thread ends.
- **Child VMs**: without the virtual clock, `VmWorld`, `Workers`, vats in their own VM go to the pool as on a host (with `virtual-clock`, the deterministic queue of the first processor, as before). Child VMs have no file system of their own, so only the root VM touches devices.
- At the end, the console reports per processor its threads, how many times they ran and were preempted, and the per-thread values kept and dropped.
- Speed (QEMU with KVM, 4 processors): a computation split over 3 `Workers` takes half the time it takes on 1 worker (1.4 s against 2.7 s).
- **The root VM on one processor**: a VM is single-threaded by design (one interpreter, green processes, a stop-the-world GC, as on a host): its processes never run on two processors. Parallel work goes to child VMs (`Workers`, `VmWorld`, vats in their own VM), which the other processors run; the root VM's processor is the one that touches devices and files. Not planned otherwise.
- Not yet: MSI (the PCI lines go through the I/O APIC), more than one I/O APIC, the disk served by its own thread (a command still waits on the first processor).

## Drivers in Smalltalk

The kernel keeps the devices it needs to boot and to run the VM (console, timer, disk, network card, screen); the keyboard and mouse are driven from Smalltalk, and the other drivers follow (epic #631, `journal/os-drivers.md`). Other devices can be driven from Smalltalk, changed while the system runs (`compile:`), and tested against devices simulated in Smalltalk (`os/st/hardware.st`):

```smalltalk
hw := Hardware system.                       "the root: needs a capability allowing system calls"
hw pci functions.                            "the PCI functions (bridges followed), through /dev/pci"
com2 := hw ports: 16r2F8 size: 8.            "an IoPorts: at:, at:put:, wordAt:, longAt:put:, from:size:"
uart := Uart16550 ports: com2 irq: (hw irq: 3).
uart open: 115200.
uart send: 'hello'.
uart receive: 5 timeoutMs: 1000.             "woken by interrupt line 3"
uart close.
"the same driver against a simulated 16550"
dev := SimulatedUart new.
(Uart16550 ports: dev irq: dev line) open: 9600; send: 'x'.
dev output.
"device memory and DMA (QEMU's -device edu)"
edu := EduDevice findIn: hw.                 "its BAR 0 as a MmioRegion: longAt:, quadAt:put:, from:size:, readOnly"
edu factorial: 10.
buf := hw dmaBuffer: 4096.                   "a DmaBuffer: bytesAt:put:, bytesAt:count:, deviceAddress, from:size:, readOnly"
buf bytesAt: 0 put: 'hello'.
edu send: buf count: 5 at: 0.                "the device reads the buffer by DMA"
buf release.
```

- **Capabilities in the object sense.** `Hardware` is the only holder of a `Capability` that allows system calls; it hands out narrow objects: `IoPorts` (a range of ports; offsets outside it raise `HardwareError`), `InterruptLine` (one line), `PciBus` (the configuration space through `/dev/pci`). These make their system calls under the held capability, whatever the capability of the process using them. A driver given only them, running under an attenuated capability (`Fs useCapability: (Capability system attenuateTo: #(#output)) during: […]`) or in a light vat (`Capability system` is nil there), cannot reach any other port: its own calls on `/dev/port` are refused.
- **Device files** (`os/kernel/src/hw.rs`): `/dev/port` (`READ_AT 'port width'`, `WRITE_AT 'port bytes'`, one access of 1, 2 or 4 bytes) and `/dev/irqN` (a read claims the line and answers the interrupts since the last read; `release` gives it back). The kernel's own ports (interrupt controllers, timer, system control port 0x61-0x63, COM1, QEMU's exit port; PS/2 with `rustdrv=ps2`, the CMOS clock with `rustdrv=rtc`) and lines (0, 2, 4, its disk's; the network card's with `rustdrv=e1000`, 1 and 12 with `rustdrv=ps2`, 8 with `rustdrv=rtc`) are refused to everyone.
- **Device memory** (`/dev/mem`, `MmioRegion`): one register of 1, 2, 4 or 8 bytes, aligned, per access (`READ_AT 'address width'`, `WRITE_AT 'address bytes'`), only inside the memory BARs of the functions that the kernel does not drive (bus 0 and behind bridges), sized at boot and below 4 GiB; a read of `/dev/mem` lists them. The disk controller's, the network card's and the display adapter's memory are refused. `Hardware>>memoryOf:bar:` gives a function's BAR as a `MmioRegion`, which checks its range and alignment, and attenuates: `from:size:` (a narrower part), `readOnly`.
- **DMA buffers** (`/dev/dma`, `DmaBuffer`): writing a size (1 byte to 1 MiB) to `/dev/dma` makes a zeroed, page-aligned, physically contiguous kernel buffer `/dev/dmaK` (K the status; at most 64 buffers and 16 MiB in all). Reading `/dev/dmaK` gives `address size`; `READ_AT`/`WRITE_AT` reach its bytes only; `release` frees it. `Hardware>>dmaBuffer:` gives a `DmaBuffer` (`deviceAddress` for the device; `from:size:`, `readOnly`). **There is no IOMMU**: a device given an address writes wherever it is told, so whoever can program a device's DMA (its registers, or the PCI configuration ports that turn bus mastering on) can reach all memory. These capabilities are as strong as the kernel; hand out only the narrow objects, and only to trusted drivers. A driver must stop its device before releasing a buffer.
- **Interrupts as VM events.** The kernel's handler counts and marks the line in the VM's notifier with atomic operations only (#617), so the VM sees the job vector within a few thousand instructions even while it computes; outside the handler (each wait of the processor, each device call) the count also becomes an event tagged `iN`, which wakes a VM that waits. The processes waiting for that line (`Job addWaiter:key:`, like a socket) are woken. Nothing runs during a primitive. `InterruptSet` (`hw irqs: #(1 12)`) waits on several lines at once. Level-triggered lines (PCI, #620): the kernel masks the line at each interrupt and the driver, having silenced its device, acknowledges it (`InterruptLine>>acknowledge`, `ack` written to `/dev/irqN`), so a device that keeps its line asserted cannot flood the machine; the trigger comes from the MADT's overrides (I/O APIC) or the chipset's ELCR (8259s), and `level` asks for it on another line. Several Smalltalk drivers may hold one line: each sees every interrupt, and the line is let through once all acknowledged. A kernel device's line (the disk's, the card's) is refused unless shared (`Hardware>>sharedIrq:`, `share`): the kernel's handlers then run first and the line waits for the Smalltalk driver's acknowledgement. `/dev/irqs` lists the lines and their state; `Hardware>>irqOf: aPciFunction` gives a function's line. The kernel reports at power-off the delay from a line's interrupt to its driver's read of the count (`st-os: interrupt latency to Smalltalk: irq1: N, mean X us, max Y us`); `irq-lazy` turns the delivery from the handler off (measurements).
- **Hand-over from the kernel's drivers** (#617). A Rust driver that has a Smalltalk replacement leaves its device unless the kernel word `rustdrv=NAME` keeps it (`rustdrv=all` for all): its ports and lines are then served by `/dev/port` and `/dev/irqN`. `/dev/drivers` lists them (`ps2 smalltalk` or `ps2 rust`); `Hardware>>drivers` and `leavesToSmalltalk: 'ps2'` read it. Today: `ps2` (ports 0x60 and 0x64, lines 1 and 12), `rtc` (ports 0x70-0x71 and line 8: the kernel reads the clock once at boot, before the VM), `fb` (ports 0x1CE-0x1CF: the kernel sets the first mode at boot) and `e1000` (the network card: its memory, line and configuration are served like a free function's, and the kernel's stack takes its frames through `/dev/netif`).
- **Isolated and supervised drivers** (#621): `DriverSupervisor name: 'x' grant: [{hw ports: … . hw irq: …}] run: [:objects | …loop…]` runs the loop in a process of a light vat of its own, given only the objects the `grant:` block makes (afresh at each start); in the vat no system call, global or compilation is allowed, only those objects. An error ends the driver; its objects are released and it is started again, at most `maxRestarts:inMs:` times, then the supervisor gives up and runs its `fallback:`. `history`, `restarts`, `stop`. The desktop runs the PS/2 driver this way (it hands the bytes to the desktop's input process, which decodes them one priority below).
- **PCI** (#622): `/dev/pci` is the configuration space (the raw ports 0xCF8-0xCFF are the kernel's): the functions as the kernel found them, on bus 0 and behind bridges, with their owner (`kernel`, `bridge`, `free`); any register read, and only free functions' command and status, interrupt line and capabilities (from 0x40) written. `hw pci functions`; `DeviceManager on: hw` with `register: (PciDriver name: 'edu' vendor: 16r1234 device: 16r11E8) grant: [:fn :hw | objects] run: [:objects | loop]`, `scan` (each free function bound to the first matching driver, started supervised), `report`, `stop`.
- **Display mode** (#623): `BochsDisplay on: hw` programs the Bochs adapter's mode registers (ports 0x1CE-0x1CF; `rustdrv=fb` keeps them the kernel's); `FramebufferDisplay setModeWidth: 800 height: 600` changes the screen's size while the desktop runs (the helper reopens the screen and sends the new size as an event). The kernel takes a new mode when told (`mode` written to `/dev/fbinfo`), after checking it; the pixels stay a `/dev/fb0` copy.
- **CMOS clock** (#619): `CmosClock on: hw` reads the date (`date`: year, month, day, hour, minute, second; BCD or binary, 12 or 24 hours), sets it (`setDate:`), and gives its periodic interrupt (`startPeriodic: rate`, `waitTickMs:`, which acknowledges it). `SimulatedCmos` for tests.
- **PS/2** (#618): `Ps2Controller current` sets the machine's controller up once (as `ps2.rs` did) when the kernel leaves it; `runKeyboard: [:b | …] mouse: [:b | …] while: [...]` gives each byte to its device's block, woken by lines 1 and 12 (or every 100 ms). `FramebufferDisplay` runs it at priority 7, above the compositor, since the devices hold only a few bytes. `SimulatedPs2` is a controller in Smalltalk for tests. Measured: interrupt to driver 1.5-3 ms on average, below the 8 ms of the Rust path (which Smalltalk polls every 10 ms); see the journal.
- **Cost** (QEMU with KVM): a port access through `IoPorts` about 33 µs with the method JIT and the native code cache on an idle host (#585; 170-670 µs measured on a heavily loaded one), below the 87 µs per byte of a 16550 at 115 200 baud. `os/bench-drivers.st` and `os/bench-input.sh` measure the PS/2 path.
- **Other disks** (#629): the AHCI controllers other than the kernel's disk's are driven from Smalltalk (`AhciDriver`, `os/st/hardware.st`), bound at boot (`BareMetalPlatform startDisks`) and supervised: the first port with a disk, its command list, received FIS and one command table in a DMA page, data through a 64 KiB DMA buffer (128 sectors a command), the controller's line shared with the kernel's device when it is the same. `AhciDriver all`, `AhciDriver current`; `read: lba count: n` (a String), `write: lba bytes: s` (whole sectors), `flush`, `sectors`, `model`, from any process (the driver's process runs the commands in turn, 30 s at most per request). The boot disk stays the kernel's: the image is read before any Smalltalk runs and every file operation of the VM is a synchronous call into the kernel's file system, which cannot wait for a Smalltalk process. No file system on these disks yet (sectors only), no NCQ, one command at a time. Measured under QEMU with KVM on a loaded host: 30-37 MiB/s (7-22 M VM instructions per MiB), the kernel's driver writing a file at about 60 MiB/s.
- Not yet: MSI, BARs above 4 GiB, an IOMMU.
- **Where the epic stands** (#630, details in the journal): in Smalltalk by default: PS/2, the CMOS clock at run time, the display mode, the e1000 card, other AHCI disks; Rust fallbacks kept behind `rustdrv=ps2|rtc|fb|e1000` until tried on real machines (and, for e1000, until its cost is closer to the Rust driver's); TCP/IP stays smoltcp by default (`net=smalltalk` for the stack in Smalltalk, about 50 times the cost per byte). Stays in Rust by design: COM1, memory and paging, processors and interrupt controllers, executable memory, ACPI power-off, the boot disk and its file system, the boot-time PCI enumeration.

## Debugging

- **Console log**: everything the kernel and the VM print goes to the first serial port (`os/qemu.sh`: the terminal; VirtualBox: the file of `os/vbox.sh`). A CPU exception prints the registers there and powers off (status 3), a kernel panic its message (status 4), a VM error its trap and backtrace (status 2).
- **Fatal errors on the screen**: the same three are also drawn over the top of the frame buffer, white on red (`os/kernel/src/fatal.rs`, an 8 x 16 font made from JetBrains Mono by `os/kernel/tools/font.py`). With `stop-on-error` (the desktop entry of the ISO) the machine then stops instead of powering off, so the message stays readable.
- **gdb**: the kernel ELF (`os/out/st-os`) keeps its symbols and line tables (release profile with debug info).

  ```sh
  os/qemu.sh --gdb --script t.st &      # or with the REPL in another terminal
  gdb os/out/st-os -ex 'set architecture i386:x86-64' -ex 'target remote :1234' \
      -ex 'hbreak kernel_main' -ex continue
  ```

  Use `hbreak` for a breakpoint set before the kernel runs (the machine starts in 32-bit mode); `set architecture i386:x86-64` avoids gdb's confusion when the mode changes. Smalltalk code is debugged from Smalltalk (backtraces on the console, the REPL).

## ISO, VirtualBox and real machines

```sh
os/mkiso.sh                    # os/out/st-os.iso: GRUB, the kernel and its image
os/mkiso.sh out/r.iso reboot   # kernel arguments after the file name
os/vbox.sh                     # a VirtualBox machine st-os from os/dist.sh's ISO and disk
os/vbox.sh other --recreate    # another name; --recreate replaces an existing machine
```

The ISO boots under BIOS and UEFI (GRUB; without `mtools`, `os/mkiso.sh` makes a BIOS-only ISO and says so). Under QEMU with OVMF, use the q35 machine (`os/qemu.sh --uefi` does): OVMF fails to read the pc machine's IDE optical drive under GRUB. The ISO is hybrid: written to a USB key (`dd`), it boots a PC the same way. `os/vbox.sh` makes the machine described below (VBoxManage: ISO on IDE, the data disk converted to VDI on SATA/AHCI, e1000 on NAT, COM1 into `os/out/NAME-serial.log`); start it with `VBoxManage startvm st-os`. Its menu has two entries: the REPL on the serial port (the default) and the desktop full screen. The console is the first serial port (COM1, 115200 bits/s); GRUB's menu is on the serial port and the screen. In VirtualBox: a machine of type "Other (64-bit)" with 1 GiB of memory, the graphics controller VBoxVGA or VBoxSVGA, PS/2 mouse and keyboard, the ISO in its optical drive, the network card "Intel PRO/1000 MT Desktop" (NAT gives DHCP), a SATA (AHCI) hard disk for the files (a new, empty one is formatted at the first commit; `VBoxManage convertfromraw` turns a disk of `os/mkimage --disk` into a VDI), and its serial port 1 (COM1) set to a raw file or a pipe/socket to talk to the REPL.

## Kernel command line

Words given to the kernel (QEMU `-append`, GRUB `multiboot /boot/st-os WORDS`):

| Word | Effect |
|---|---|
| `script` | run the second module as a Smalltalk file, then power off |
| `virtual-clock` | the VM's clock counts instructions (1 µs per 100), like the test harness |
| `reboot` | restart instead of powering off when the VM stops |
| `desktop` | the desktop full screen instead of the REPL |
| `fb=WxH` | size asked from the Bochs adapter when the loader set up no frame buffer (1024x768) |
| `keymap=NAME` | keyboard layout: `us` (default), `fr` |
| `rustdrv=NAME[,NAME…]` | keep the kernel's Rust driver of a device otherwise left to Smalltalk: `ps2`, `rtc`, `fb` (the display adapter's mode registers), `e1000` (the network card); `all` |
| `irq-lazy` | measurements: interrupts reach Smalltalk drivers only at device calls and waits, not from the handler |
| `nodisk` | do not use the disk (files in memory only) |
| `nonet` | do not use the network card |
| `ip=A.B.C.D/N`, `gw=A.B.C.D`, `dns=A.B.C.D` | a static address instead of DHCP |
| `nojit` | the VM's JIT off (interpreter only) |
| `nocache` | no native code cache (shipped or on the disk): every region compiled |
| `cache-check` | each region served from a cache also compiled, the codes compared (count reported at the end) |
| `nosmp` | one processor even if the machine has more |
| `noioapic` | with several processors, device interrupts stay on the 8259s and the first processor |
| `stop-on-error` | after a fatal error, stop with the message on the screen instead of powering off |
| `jit-threshold=N` | compile a region of VM code at its N-th entry (1000 by default; 1 in the oracle tests) |
| `disk-cut=N` | tests: a simulated power cut, the disk drops the block writes after the first `N` |

Modules (QEMU `-initrd image,script`, GRUB `module`): first the image (an empty module, or none: the image of the disk, else the Smalltalk sources), then the script; a module whose name ends in `.native`, anywhere, is the shipped native code cache.

## Tests

```sh
os/build.sh && tests/os/run.sh      # all of them (about 35 s with KVM)
tests/os/run.sh 10-basics            # one script; `input`, `suites`, `repl`, `smp/`, `fatal`
OS_BLESS=1 tests/os/run.sh NAME      # write the expected output of tests/os/NAME.st
tests/os/run.sh cache/               # the native code cache: kept on the disk, damaged, other level
OS_APPEND=jit-threshold=1 tests/os/run.sh   # every script with more kernel words (the JIT oracle; nojit)
```

- `tests/os/NAME.st` runs as a script under the virtual clock with a 640 x 480 frame buffer; its output without the kernel's lines (`st-os: ...`) must equal `tests/os/NAME.txt`. `20-screen.st` compares checksums of the screen with those of the images the desktop painted (never screenshots, never printed values). `30-vms.st` keeps twelve containers alive at once in the 1 GiB of the machine, then a template's copy that writes, collects and verifies its heap, and a nested chain (VM memory).
- `tests/os/input/NAME.st` likewise, once it prints `ready` the lines of `NAME.monitor` go to the QEMU monitor (`sendkey`, `mouse_move`, `mouse_button`): the decoded keys and mouse events are part of its output. Each runs twice, with the PS/2 driver in Smalltalk and with `rustdrv=ps2` (`input/NAME-rust`), against the same expected output; the kernel's latency report is printed.
- `tests/os/disk/N-*.st` run in order on one blank disk, each boot finding what the previous ones left; a first line `"os: ARGS"` gives more `os/qemu.sh` arguments (`2-change-cut.st`: `--append disk-cut=1`, a power cut in the middle of a commit, after which `3-after-cut.st` finds the state before it). `disk/boot.st` boots from a disk written by `os/mkimage --disk`, without an image module.
- `tests/os/net/`: `client.st` connects to a server of the host (started by `run.sh`) over QEMU's user network, `server.st` is reached from the host by port forwarding, `wire-*` and `node-*` are pairs of machines on one wire (A prints `ready`, then B starts): plain TCP, then distributed nodes (handshake with a shared secret, remote sends with a block). Ports 47311-47313 of the host's loopback.
- `tests/os/drivers/`: the 16550 driver against `SimulatedUart`; the PCI walk and the driver on COM2 (QEMU's second serial port on a pipe: loopback, a change of the driver's code while it runs, a line from the host received by interrupts, the answer read by the host); what a driver without the capability cannot do (attenuated capability, light vat, ports and lines of the kernel); `8-supervised`: the COM2 driver in a supervised vat, refused outside its objects, restarted after an error, given up after too many, stopped; QEMU's edu device driven through its device memory and its DMA engine, and what is refused there (read-only views, the frame buffer's memory, a 16th MiB of DMA buffers, `/dev/mem` and `/dev/dma` without the capability). Skipped when QEMU has no edu device. `5-handover` (twice: without and with `rustdrv=ps2`): `/dev/drivers`, the PS/2 ports and lines served or refused, and the PS/2 driver against `SimulatedPs2`. `6-rtc` (twice: without and with `rustdrv=rtc`; QEMU's clock from a fixed date): the CMOS clock read, set and its periodic interrupt, then against `SimulatedCmos`. `7-level` (8259s, then I/O APIC): edu's level-triggered line, its factorials and DMA ended by interrupt, the hold-until-acknowledged state machine, two holders of one line; `7-shared` (with a network card, both controllers): edu on the card's line, shared with the kernel. `9-pci`: the device manager, edu behind a PCI bridge bound and driven by interrupt, what `/dev/pci` refuses. `10-mode` (and under `rustdrv=fb`, with `20-screen`): the screen changed to 800 x 600 and back. `11-e1000` (QEMU's user network and edu, then on 4 processors): the network card's Smalltalk driver started at boot, DHCP, connections to the host's server, edu sharing the card's line, the driver killed and restarted by its supervisor, malformed writes to `/dev/netif` refused, 1500 random frames given to the stack. `12-e1000-simulated`: the driver against `SimulatedE1000` (rings going round, a full ring, hostile descriptors dropped, frames waiting for descriptors, the card stopped). `7-shared` and `9-pci` run with `rustdrv=e1000` (the card the kernel's); `net/` runs over the Smalltalk driver, and `smp/network` with `rustdrv=e1000` (its interrupts on another processor) then over the Smalltalk driver (`smp/network-st`). `os/bench-net.sh [--append rustdrv=e1000] [--no-native]` measures round trips and bulk transfers. `net/ip-user` (QEMU's user network) and the pair `net/ip-a`/`net/ip-b` (one wire, the kernel's smoltcp on A): the stack in Smalltalk on the card (ARP, echoes to the router and to A, an address nobody has given up after three requests); `net/udp-user`: DHCP from QEMU, datagrams echoed and names resolved by servers of the host. `net/tcp-user`: TCP in Smalltalk to and from the host (256 KiB each way, checked), a refused port, a listener reached by port forwarding; the pair `net/tcp-a`/`net/tcp-b`: TCP in Smalltalk against the kernel's smoltcp both ways. `os/bench-net.sh --smalltalk` measures TCP in Smalltalk (`os/bench-tcp.st`). `net/sockets-user` (`net=smalltalk`): `Socket`, TLS and `ServerSocket` over it against servers of the host; `net/wire-*` and `net/node-*` run a second time with `net=smalltalk` on both machines.
- tools (`tests/os/run.sh tools`): the ISO booted by BIOS and by UEFI, the REPL answering through GRUB; gdb stopping the kernel at `kernel_main` through QEMU's gdb server. Each part is skipped, and says so, when its tools are missing.
- `tests/os/suites.txt` lists SUnit suites of `tests/sunit/` that must pass on bare metal.
- `tests/os/run.sh smp/`: `tests/os/smp/NAME.st` and some programs of `tests/stl` (data parallelism, vats, containers) run on 4 processors and 3 GiB without the virtual clock, against their expected output; the kernel's report must show threads that ran on two other processors at least. `preempt.st` keeps every pool worker busy with looping VMs: without preemption the pool's monitor never ran and a child's deadline never came (it hung); the report must show per-thread values dropped at their threads' end. Then the first disk script and the network client run on 4 processors and their interrupts must have been taken by another processor.
- `tests/os/run.sh fatal`: a VM error with `stop-on-error`; QEMU's monitor dumps the screen, whose top-left pixel must be the red of the message.
- The REPL test types `(3 + 4) * 6` on the serial port and waits for `=> 42`.

The CI job `os` checks that the VM core compiles without `std` (`cargo check --lib --target x86_64-unknown-none --no-default-features`), builds the kernel and the image, and runs these tests in QEMU without a screen.

## How it fits together

- **Core without `std`.** The `vm` crate is `no_std` when the target has no operating system (`target_os = "none"`); what it needed from `std` goes through `src/sys.rs` (locks, clocks, hash maps, environment, threads, logging), which only re-exports `std` on every hosted target. A host without an OS installs its clocks, sleep and log with `vm::sys::set_host_hooks`, and its threads, if it has some, with `vm::sys::set_thread_hooks`.
- **JIT without `std`.** The `jit` feature of `vm` (part of `native`) builds `src/vm/jit.rs` with `cranelift-codegen` and `cranelift-frontend` without `std`. The published `cranelift-frontend` always asks for `std`, so the kernel uses a copy with a corrected manifest (`os/kernel/vendor/cranelift-frontend`, `[patch.crates-io]` of the kernel only).
- **Kernel** (`os/kernel/src`): `boot.rs` (Multiboot entry, long mode), `cpu.rs` (interrupts, PIC, PIT, time-stamp counter), `serial.rs` (16550), `ps2.rs` (keyboard and mouse bytes, with `rustdrv=ps2`), `pci.rs` (bus 0, every function), `fb.rs` (frame buffer), `ahci.rs` (SATA disk), `disk.rs` (the disk's file system), `e1000.rs` (network card, with `rustdrv=e1000`), `netif.rs` (the packet file of the Smalltalk driver), `net.rs` (TCP/IP), `hw.rs` (ports and interrupt lines for Smalltalk drivers), `exec.rs` (executable memory for the JIT), `vmem.rs` (the VMs' demand-paged, copy-on-write memory), `devfs.rs` (`/dev` files over the files), `heap.rs` (allocator), `rtc.rs` (wall clock, read once at boot), `console.rs` (the VM's terminal on the serial port), `power.rs` (power off, reboot), `main.rs`.
- **Smalltalk of the bare machine** (`os/st/*.st`: `baremetal.st` platform, screen, input; `hardware.st` drivers): embedded after the Smalltalk kernel and compiled into the image by `os/mkimage`; not part of the host system.
- **Same program as the image.** `os/recipe.rs` is shared by the kernel and `os/mkimage`: heap sizes, boot items and the image fingerprint must match exactly, or the kernel ignores the image (`st-os: image ignored (...)` on the console) and boots from the sources.
- A CPU exception prints the registers on the console and powers off (status 3); a kernel panic prints its message (status 4); a VM error (trap) gives status 2.
