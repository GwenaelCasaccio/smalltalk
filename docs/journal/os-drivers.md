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
