# Bare metal: drivers in Smalltalk (epic #631)

Follows epic #81 (`os-x86.md`). The drivers of the bare-metal kernel (`os/kernel/src/`) move from Rust to Smalltalk, now that the method JIT runs on bare metal with a native code cache (#585, #586). The user also decided that the network moves whole: the e1000 driver **and** the TCP/IP stack (smoltcp kept as a fallback until parity, then removed).

## Plan (2026-12-31)

Inventory of the Rust drivers (lines of `os/kernel/src/`):

| Driver | Lines | What it does | Decision |
|---|---|---|---|
| `serial.rs` (COM1) | 82 | kernel console, panics, the REPL's terminal | stays: needed before the VM and when it dies; COM2-4 already have `Uart16550` (#88) |
| `ps2.rs` | 98 | controller set-up, bytes into two rings (decoding already in Smalltalk) | step 1 (#618): Smalltalk by default, Rust behind `rustdrv=ps2` |
| `rtc.rs` | 63 | one read of the CMOS clock at boot | the boot read stays; step 2 (#619) a run-time driver |
| `pci.rs` | 71 | bus 0 at boot, for the kernel's own devices | boot part stays; step 5 (#622) a device manager |
| `fb.rs` | 94 | the loader's frame buffer, or the Bochs adapter programmed | discovery and the `/dev/fb0` bulk copy stay; step 6 (#623) mode setting |
| `e1000.rs` | 301 | rings, DMA | step 7 (#624) |
| `net.rs` (smoltcp) | 644 | TCP/IP, DHCP, DNS behind `NET_*` | steps 8-11 (#625-#628) in Smalltalk, smoltcp behind `rustnet`, removed in step 13 (#630) |
| `ahci.rs`, `disk.rs` | 476 | the boot disk: image, file system, native code area | boot disk stays (read before the VM; every file operation is a synchronous call into the file system, which cannot wait for a Smalltalk process of the same VM); step 12 (#629) other disks |
| `cpu.rs`, `ioapic.rs`, `smp.rs`, `vmem.rs`, `exec.rs`, `heap.rs`, `power.rs` | ~2100 | the machine under the VM | stay |

Order: the generic pieces (step 0, #617), then the simplest and least critical drivers (PS/2, whose kernel part only moves bytes; the RTC), then what PCI devices need (level-triggered and shared lines #620, isolation in a vat #621, a device manager and checked configuration space #622), the display mode, the network bottom-up (driver, Ethernet/ARP/IPv4/ICMP with a deterministic test bed and fuzzed parsers, UDP/DHCP/DNS, TCP, then the socket API switch with TLS #587 on top), the second disk, and the close (#630). Each driver keeps its Rust version behind `rustdrv=NAME` until parity.

The user allowed a new primitive for interrupt delivery (and checksums for the network) if measurements show the need; none was needed so far (below).

## Step 0 (#617): hand-over, interrupt delivery from the handler, latency measured (2026-12-31)

- **Hand-over** (`os/kernel/src/hw.rs`): a table of the Rust drivers that can leave their device (`Handover`: name, ports, lines). The kernel word `rustdrv=NAME[,NAME…]` (or `rustdrv=all`) keeps a Rust driver; otherwise its ports and lines are no longer the kernel's (`kernel_port`, `kernel_line`) and `/dev/port`, `/dev/irqN` serve them. `/dev/drivers` says `NAME rust` or `NAME smalltalk` per line, so the image takes its path without probing (`Hardware>>drivers`, `leavesToSmalltalk:`).
- **Interrupts reach the VM from the handler.** Until now an interrupt of a Smalltalk driver's line became a VM event only at the VM's next device call or wait of the processor (`hw::poll`). A VM that computes without touching a device (a loop, a repaint in memory) left the driver asleep until its own timeout. Now the handler also marks the line in the root VM's notifier with atomic operations only (`Notifier::raise_irq_lines` in `src/fs.rs`: a bit per line and the job vector's bit, no lock, no allocation, no wake-up: safe whatever the interrupted code holds); the VM sees the job vector at its next poll of the notifier (every `SIGNAL_POLL` instructions at most), and `take_ready` turns the bits into `i<n>` entries, once each with what `poll` reported. A VM that waits is still woken by `poll` (each wait of the processor). The notifier given to the handler is set once and never freed (a few bytes if it changes). `irq-lazy` gives the old behaviour, for measurements.
- **Latency measured** (`hw::Latency`): the time of the first interrupt of a line since its driver last read it, and the delay to that read (count, mean, max per line), printed at power-off: `st-os: interrupt latency to Smalltalk: irq1: N, mean X us, max Y us`. The same for the Rust PS/2 path (byte queued → Smalltalk's read of `/dev/kbd` or `/dev/mouse`).
- **Several lines for one process**: `InterruptSet` (`Hardware>>irqs: #(1 12)`), waiting on all its lines' keys with one semaphore; it answers the protocol of `InterruptLine` (`count`, `waitTimeoutMs:`, `release`), simulated lines included.
- The table is empty in this step: the first entry (PS/2) comes with its Smalltalk driver (#618), so no device changes hands here.
- Tests: host `interrupt_lines_raised_from_a_handler_join_the_ready_list_once` (`src/fs.rs`); QEMU `tests/os/run.sh drivers/` (the 16550 on COM2 woken by its line, now also from the handler; the kernel's latency report) and `input`. Measurements come with the first driver that needs them (#618).

## Step 1 (#618): PS/2 keyboard and mouse in Smalltalk (2026-12-31)

- **Driver** `Ps2Controller` (`os/st/hardware.st`): the set-up of `ps2.rs` (ports off, output emptied, configuration byte with both interrupts and set-1 translation, ports on, mouse defaults then streaming, typematic 500 ms / 30 per second), bounded waits on the status register, then `runKeyboard:mouse:while:`: at each interrupt of line 1 or 12 (or every 100 ms, so a missed edge cannot stall it) every waiting byte goes to the keyboard's or the mouse's block by status bit 5. The controller holds one byte; the devices keep theirs meanwhile. `Ps2Controller current` sets the machine's controller up once, when `/dev/drivers` says `ps2 smalltalk`.
- **Kernel**: the hand-over table's first entry, `ps2` (ports 0x60 and 0x64, lines 1 and 12; ports 0x61-0x63, the system control port next to the controller, stay the kernel's). Without `rustdrv=ps2` it neither sets the controller up nor opens lines 1 and 12 (they stay masked until claimed); its handler serves them only for the Rust driver; the reboot through the controller's reset line needs no set-up. The console says `PS/2 left to Smalltalk`.
- **Desktop**: `FramebufferDisplay` sets the controller up before announcing the screen size (its set-up empties the controller: keys typed after `ready` wait in it), then its input process runs the driver at priority 7, above the compositor: the devices hold only a few bytes (QEMU 16 per device), and at the desktop's priority a flood of 100 keys lost 4-6 of them in two runs out of two. The scan code and packet decoding is unchanged. With `rustdrv=ps2` it reads `/dev/kbd` and `/dev/mouse` every 10 ms as before.
- **Simulated controller** `SimulatedPs2`: the commands the driver uses, the configuration byte, acknowledgements, one output byte at a time with the mouse bit, lines 1 and 12 raised when a byte becomes readable, a log of what it received; it answers the protocol of `IoPorts` and its lines that of `InterruptSet`. Deterministic (no hardware touched), run under QEMU by `drivers/5-handover` like `SimulatedUart` in `drivers/1-simulated` (the bare-metal Smalltalk, `os/st/`, is not loaded by the host's harness).
- **Tests**: `drivers/5-handover` (the device left to Smalltalk: its port and lines served, no `/dev/kbd`, the port next to it refused) and `drivers/5-handover-rust` (the same script under `rustdrv=ps2`: refused, `/dev/kbd` there); `drivers/3-refused` now checks port 0x61 instead of 0x60. `tests/os/run.sh input` now runs each input script twice, with the Smalltalk driver and with `rustdrv=ps2`, against the same expected events (keys, modifiers, function keys, mouse moves and buttons), and prints the kernel's latency report; `drivers/5-handover` checks the driver against `SimulatedPs2` (set-up sequence `cmd AD, cmd A7, cmd 20, cmd 60, config 47, cmd AE, cmd A8, cmd D4, mouse F6, cmd D4, mouse F4, kbd F3, kbd 20`, keyboard and mouse bytes told apart, a port outside the controller refused). Also run: `10-basics`, `20-screen` (the desktop sets the controller up), `fatal`, `drivers/`, and the input bench on 4 processors (lines 1 and 12 through the I/O APIC).

### Measured (QEMU with KVM, 2026-12-31)

**The host was heavily loaded** (load average 16-23 on 16 threads, other builds running): absolute times are several times those of an idle machine (the journal of #585 measured a port read at 33 µs; here 170-670 µs), so compare columns of the same run, not with earlier tables. Two or more runs each.

`os/bench-drivers.st` (µs per operation; the round trip injects a byte with the controller's command 0xD2, "as if from the keyboard", waits for line 1 and takes the byte):

| | method JIT, cache | `irq-lazy` | `nocache` |
|---|---|---|---|
| port read (`IoPorts at:`) | 175-667 | 170-289 | 776-852 |
| both lines' counts read | 98-435 | 96-136 | 319-328 |
| empty drain (one status read) | 56-190 | 54-56 | 131 |
| round trip, VM idle (mean) | 1210-3036 | 984-1009 | 2985-3395 |
| round trip, a process computing below the driver (mean) | 936-3873 | 766-797 | 1249-2374 |
| kernel: interrupt → driver (mean) | 371-1014 | 246-249 | 744-919 |

The Rust path's poll (`/dev/kbd` and `/dev/mouse` read) costs 150 µs, 100 times a second whether or not a key is pressed; the Smalltalk driver idles at 10 wake-ups a second (its 100 ms timeout: a count of both lines and a status read, about 0.2-0.6 ms). The injected round trip does not show `irq-lazy`'s cost: the interrupt arrives during the driver's own port write and is delivered at its next device call. Keys typed by the host do:

`os/bench-input.sh` (keys and mouse moves through QEMU's monitor; kernel report, mean / max interrupt → driver, ms):

| | VM idle | VM computing (a loop below the driver) |
|---|---|---|
| Smalltalk driver, delivery from the handler | 1.6-2.9 / 50-181 | 1.5-2.0 / 67-105 |
| Smalltalk driver, `irq-lazy` | — | 44-46 / 133-143 |
| Rust driver (byte → `/dev/kbd` read, polled every 10 ms) | 7.7 / 75 | 8.6 / 199 |

- Delivery from the handler is what makes a Smalltalk driver usable while the VM computes: 2 ms instead of 45 ms (the driver's 100 ms timeout). With it the Smalltalk driver's latency is below the Rust path's (which adds the 10 ms poll). Maxima are the first events (JIT compilation of new regions) and the load.
- Throughput: 100 keys sent as fast as the monitor takes them (QEMU holds each key 100 ms: about 50 keys a second, its limit, not the driver's): 100 of 100 decoded with both drivers (after the priority change). The round trip above says the driver takes a byte in about 1-3 ms under this load, 300-1000 bytes a second, against the mouse's 300 bytes a second at 100 samples (3-byte packets) and a keyboard's tens. QEMU merges monitor mouse moves into a few packets, so mouse floods are not measurable through the monitor.
- CPU: the background loop of `bench-input --busy` kept 39-42 % of its idle rate during the key flood with the Smalltalk driver and 54 % with the Rust driver, most of it the decoding and the session's events, common to both (noisy under the load).
- Without the native code cache every operation is 2.5-4 times slower (the driver's code compiled at its first uses).

**Decision**: no new primitive (the user allowed one for interrupt delivery): the generic delivery from the handler brings the latency to a few ms, below the Rust path's. The Smalltalk PS/2 driver is the default; `ps2.rs` stays behind `rustdrv=ps2` until step 13 (#630) decides, after a run on real hardware and VirtualBox (not done: QEMU only).

Not done: the wheel (IntelliMouse), keyboard LEDs, a mouse flood measured (needs a device that does not merge moves: the controller's 0xD3 command could inject mouse bytes like 0xD2 does for the keyboard), measurements on an idle host.

## Step 2 (#619): the CMOS real-time clock in Smalltalk (2026-12-31)

- **Kernel**: the hand-over table's second entry, `rtc` (ports 0x70-0x71, line 8). `rtc.rs` still reads the clock once at boot (the wall clock the VM starts with, before any Smalltalk runs) and never again, so after boot the ports are left to Smalltalk unless `rustdrv=rtc`.
- **Driver** `CmosClock` (`os/st/hardware.st`): registers through the index and data ports (the index keeps NMIs enabled, as `rtc.rs` does), `date` (read outside an update, twice equal, BCD or binary, 12 or 24 hours, the century register or 20, like `rtc.rs`), `setDate:` (updates stopped by register B's bit 7 meanwhile, written in the clock's own format), the periodic interrupt (`startPeriodic: rate`, 2 to 8192 Hz; `waitTickMs:` waits for line 8 and reads register C, without which the clock raises no more), `release`.
- **Simulated** `SimulatedCmos`: 128 registers behind the two ports, an update in progress for the first reads, a periodic flag held until register C is read.
- **Tests** `drivers/6-rtc` (QEMU's clock from 2020-02-03 04:05:06 following the machine, `-rtc base=…,clock=vm`): the date read in Smalltalk, a date set and read back, 20 periodic interrupts; then the simulated clock in BCD and binary, 12 and 24 hours, without century, a date set at noon on a 12-hour clock (hour register 0x92), ticks held until acknowledged, the interrupt stopped, a port outside the clock. `drivers/6-rtc-rust` runs the same script under `rustdrv=rtc`: the ports and the line refused.
- **Measured** (the same loaded host as step 1; 2 s per rate, interrupts acknowledged per second by a driver loop that waits for the line and reads register C): with the native code cache 2 of 2, 61 of 64, 306 of 1024 and 1184 of 8192; without it 2, 27, 203 and 336. Interrupt to driver 0.6 ms on average with the cache (2.5 ms without). So a Smalltalk driver serves about a thousand interrupts a second on this host: enough for the clock's alarms and slow periodic rates, not for a fast periodic tick (which the kernel's own timers give anyway).
- Not done: alarms (registers 1, 3, 5 and the alarm interrupt), the update-ended interrupt, changing the VM's wall clock after a `setDate:` (the kernel's base stays).

## Step 3 (#620): level-triggered and shared lines (2026-12-31)

- **Kernel** (`hw.rs`, `cpu.rs`, `ioapic.rs`): when Smalltalk claims a line, the kernel notes whether it is level-triggered: the MADT's override with the I/O APIC, else the chipset's ELCR (ports 0x4D0-0x4D1, where the firmware marks the PCI lines). At each interrupt of such a line the handler masks it (`HELD`) besides counting and marking it; writing `ack` to `/dev/irqN` unmasks it, the scheme of Linux's UIO. A device still asserting its line then interrupts again at once and is held again: no storm whatever the driver does. `level` written to `/dev/irqN` asks for the same on a line the firmware did not mark. Edge-triggered lines are unchanged (`ack` does nothing there). `/dev/irqs` lists the lines (`N kernel|free|claimed|held [shared] edge|level`).
- **Shared with a kernel device**: QEMU gives a PCI device added after the network card the card's line (edu on line 11 with e1000). Claiming it is refused unless the driver writes `share` first (`Hardware>>sharedIrq:`); then the kernel's handlers serve the disk and the card first, and the line stays masked until the Smalltalk driver acknowledges, so the kernel's device waits for it meanwhile (the network stack is also polled every 10 ms, so it keeps working, slower). Released, the line goes back to the kernel, unmasked.
- Mask and unmask now run with interrupts off (`cpu::without_interrupts`), and the I/O APIC's index/data pair under a spin lock: a handler on another processor (the device processor, for a line shared with the card) may mask a line while the root VM unmasks another.
- **Smalltalk** (`os/st/hardware.st`): `InterruptLine>>acknowledge`, `isLevelTriggered`, `state`; several `InterruptLine`s may hold one line (shared PCI lines between Smalltalk drivers): each holder sees every interrupt of the line (each checks its own device, like Linux's shared handlers), and the line is acknowledged to the kernel once every holder that saw an interrupt acknowledged it. `PciFunction>>interruptPin`, `Hardware>>irqOf:` (the line the firmware wrote in the configuration space; the I/O APIC routes it per the MADT, no AML `_PRT`). `EduDevice withInterruptsIn:` waits for the end of its factorials and DMA transfers on its line instead of polling (`waitInterrupt`: status 16r24, lowered by 16r64, line acknowledged).
- **Tests**: `drivers/7-level` (edu without a network card, through the 8259s and, `-smp 4`, through the I/O APIC): the line is the configuration space's and level-triggered, factorials and DMA ended by interrupt; the state machine: raised and neither silenced nor acknowledged, no more interrupts (held); acknowledged while the device still asserts, one more at once and held again; silenced and acknowledged, quiet and claimed; two holders both see an interrupt, the line held until both acknowledged; one released, the other keeps the line. `drivers/7-shared` (with a card, 8259s and I/O APIC): edu on the card's line, refused without `share`, factorials by interrupt while the card serves a connection (refused by the host), the line given back. The existing `drivers/` and `input` tests pass.
- **Measured** (`os/bench-level.st`, QEMU with KVM, the host very loaded again: load average 46 on 16 threads; µs, mean):

| | cache, 8259 | cache, I/O APIC | `nocache`, 8259 | `nocache`, I/O APIC |
|---|---|---|---|---|
| edu factorial polled | 1885 | 1366 | 8850 | 8920 |
| edu factorial by interrupt | 5325 | 2556 | 10052 | 17782 |
| raise → wait → lower → ack | 2027 | 5284 | 2888 | 6940 |
| the same, a process computing below | 2070 | 5363 | 4126 | 6679 |
| `acknowledge` alone | 204 | 201 | 202 | 287 |
| kernel: interrupt → driver | 985 | 1484 | 1824 | 3093 |

  The acknowledgement is one more device-file call (about 200 µs on this host, like a count). Polling edu's factorial is faster than its interrupt (the factorial is done by a QEMU thread almost at once; the interrupt path adds a wait, a status read, a lower and an acknowledgement): the interrupt is for devices that take time, and frees the processor meanwhile. There is no Rust driver doing the same to compare with; the kernel's own e1000 and AHCI handlers acknowledge in the handler. No new primitive.
- Not done: MSI (out of scope), a real machine's PCI routing (only the firmware's line and the MADT's overrides; no AML), more than 16 lines.

## Step 4 (#621): drivers isolated in a light vat, supervised (2026-12-31)

- **`DriverSupervisor`** (`os/st/hardware.st`): at each start the host makes the driver's narrow objects afresh (`grant:`, a block: its `IoPorts`, `InterruptLine`, `MmioRegion`, `DmaBuffer`, the device set up anew), creates a light vat of its own (`Vat light: name`, at most 4 processes) and runs the driver's loop (`run:`, given those objects) in a process of that vat (`Vat>>newProcess:`): out of the vat's turns, so it may wait for its interrupts (E semantics forbid `wait` in a turn only), with the vat's refusals (no system calls, no globals, no compilation: in the vat, `Hardware system` and a direct `Fs sys:` on `/dev/port` are refused; only its objects work, and only in their range). When the loop fails or ends, a supervisor process (one priority above the driver) stops the vat, releases the objects (`cleanup:`, by default `release` to those that answer it: the line goes back) and starts the driver again with fresh objects, unless it ended more than `maxRestarts` times in the last `ms` milliseconds: then it gives up and runs its `fallback:`. `history` keeps each end (time and error text, or `#normal`); `stop` ends the driver and releases its objects.
- **Child VMs** have no devices (the root VM's file system holds the device files): a driver there would get its objects as far references to the root VM's, one round trip per register access; not done (light vats give the isolation without that cost).
- **PS/2 in a vat**: the desktop (`FramebufferDisplay>>inputLoop`) now runs `Ps2Controller supervisedKeyboard:mouse:`: the driver at priority 7 in its vat only hands the bytes over (a `SharedQueue`, mouse bytes + 256), and the desktop's input process decodes them one priority below, so decoding (which draws the pointer through `/dev/fb0`, refused in the vat anyway) never delays the driver. A restart sets the controller up again. Giving up writes a line on the Transcript: the kernel cannot take PS/2 back while running (`rustdrv=ps2` is decided at boot). `Ps2Controller direct: true` (`os/bench-input.sh --direct`) keeps the earlier path, for measurements.
- **Tests**: `drivers/8-supervised`: the 16550 driver on COM2 in its vat, taking requests from the host through a `SharedQueue`: an echo by interrupts in loopback; `Hardware system` and a direct system call refused there; the line claimed; a port outside its range ends it with that error and it is started again (echo again); a normal end restarts it too; past 2 restarts in a minute the supervisor gives up, runs its fallback and the line is free; a supervisor stopped while its driver waits releases the line. `input` (both drivers) and `20-screen` pass with the PS/2 driver in its vat.
- **Measured** (`os/bench-input.sh`, three runs each alternated, the host at load average 35 on 16 threads): flood of 100 keys decoded 100, 99, 100 with the vat and 100, 95, 100 with the direct path; interrupt to driver 5.7-11.9 ms mean in the vat, 4.2-8.7 ms direct; at load 15-27, 1.7-2.6 ms in the vat against 1.3-1.7 ms direct (two runs each). The difference is within the noise of this host; the isolation costs no new primitive and no measurable throughput. Losses (a few keys of 100) happen with both paths when the host starves QEMU's processor (the controller holds 16 bytes).
- Not done: a driver in a child VM (above); restarting the kernel's Rust driver as a fallback (decided at boot); memory quotas for the driver's vat (`maxMemory:` needs the host's periodic guard, `maxTurnBytes:` applies to turns, and a driver runs out of turns).
