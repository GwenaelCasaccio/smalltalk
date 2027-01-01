//! The Smalltalk system on bare x86_64 (epic #81, step 2): a minimal kernel that boots from a
//! Multiboot loader, sets up memory, interrupts, the timer and the serial console, and runs the
//! VM (`vm` crate without `std`) on them.
//!
//! Kernel command line (QEMU `-append`, GRUB `multiboot ... ARGS`), words:
//! - `script`: run the Smalltalk file given as the second module, then power off (the headless
//!   tests); otherwise the REPL runs on the serial console;
//! - `virtual-clock`: the VM's clock counts instructions (1 µs per 100), like the test harness:
//!   test timeouts and outputs no longer depend on the machine's speed;
//! - `reboot`: restart the machine when the VM stops, instead of powering off;
//! - `desktop`: the Monolithe desktop full screen on the frame buffer (keyboard and mouse on
//!   PS/2) instead of the REPL;
//! - `fb=WIDTHxHEIGHT`: the screen size asked from the Bochs display adapter when the loader set
//!   none up (default 1024x768);
//! - `keymap=NAME`: the keyboard layout (`us` by default, `fr`), as `ST_KEYMAP`;
//! - `rustdrv=NAME[,NAME…]`, `rustdrv=all`: keep the Rust driver of a device that a Smalltalk
//!   driver takes otherwise (`ps2`, `rtc`, `fb`, `e1000`; `hw.rs`, #617);
//! - `net=rust`: the card's TCP/IP in the kernel's smoltcp (`net.rs`, through the packet file)
//!   instead of the stack in Smalltalk, the default since 2026-12-31 for the sockets of the root
//!   VM (#628; `ST_NET`; `net=smalltalk` is still accepted; `ip=`/`gw=` as `ST_NET_IP`/`ST_NET_GW`
//!   for either stack). With `rustdrv=e1000` the kernel's driver keeps the card, so smoltcp too.
//!
//! Devices reach Smalltalk as files under `/dev` (`devfs.rs`); the environment variable
//! `ST_PLATFORM` is `bare-metal` (`BareMetalPlatform`, `os/st/`).
//!
//! - `nocache`: no native code cache (every region of VM code compiled); `cache-check`: each
//!   region served from a cache is also compiled and the two codes compared (the shipped cache
//!   must hold exactly this kernel's code; the count is reported at the end).
//!
//! Modules: the image written by `os/mkimage` (resumed in well under a second; without it the
//! system loads the Smalltalk kernel from its sources, which takes minutes without a JIT), then
//! the script. A module whose name ends in `.native`, wherever it is, is the native code cache
//! shipped with the system (`st-os-mkimage --native`, #585): read-only, trusted like the kernel.

#![no_std]
#![no_main]

extern crate alloc;

use alloc::boxed::Box;
use alloc::string::String;
use alloc::vec::Vec;
use core::time::Duration;

mod ahci;
mod boot;
mod console;
mod cpu;
mod devfs;
mod disk;
mod e1000;
mod exec;
mod fatal;
mod fb;
mod font;
mod heap;
mod hw;
mod ioapic;
mod multiboot;
mod net;
mod netif;
mod pci;
mod power;
mod ps2;
mod ring;
mod rtc;
mod serial;
mod smp;
mod vmem;

include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

#[path = "../../recipe.rs"]
mod recipe;

/// Where the image is kept on the disk (`os/mkimage --disk`), when no module gives one.
const BOOT_IMAGE: &str = "/boot/st-os.img";

unsafe extern "C" {
    static __kernel_end: u8;
}

/// Wall-clock nanoseconds at monotonic zero (read from the RTC at boot).
static mut WALL_BASE_NS: u64 = 0;

fn wall_ns() -> u64 {
    // SAFETY: written once at boot, before the VM runs
    unsafe { WALL_BASE_NS }.saturating_add(cpu::monotonic_ns())
}

fn log_line(s: &str) {
    serial::write_str("st-os: ");
    serial::write_str(s);
    serial::write_str("\n");
}

#[unsafe(no_mangle)]
extern "C" fn kernel_main(magic: u32, info: u32) -> ! {
    serial::init();
    println!("st-os: starting");
    if magic != multiboot::MAGIC {
        println!("st-os: not started by a Multiboot loader (magic {magic:#x})");
        power::halt();
    }
    // SAFETY: the loader's information, checked by the magic number
    let mb = unsafe { multiboot::BootInfo::new(info) };

    // free memory: RAM above everything the loader placed (kernel, modules, information)
    let low = (core::ptr::addr_of!(__kernel_end) as usize).max(mb.end());
    let mut total = 0;
    let mut ram_end = 0;
    mb.ram(|start, end| {
        let start = start.max(low);
        if end > start {
            ram_end = ram_end.max(end);
            // SAFETY: RAM of the memory map, above the kernel and the modules, identity-mapped
            unsafe { heap::ALLOCATOR.add_region(start, end) };
            total += end - start;
        }
    });
    println!("st-os: {} MiB of memory", total >> 20);

    // the Rust drivers kept (`rustdrv=`, #617); the others' devices are left to Smalltalk
    hw::set_rust_drivers(mb.cmdline());
    let ps2 = if hw::rust_driver("ps2") { Some(ps2::init()) } else { None };
    cpu::init(ps2 == Some(true));
    // executable memory for the JIT (step 7), SSE for its code, data not executable
    let nx = exec::init(core::ptr::addr_of!(__kernel_end) as usize);
    vm::vm::jit::set_exec_memory(vm::vm::jit::ExecMemory {
        alloc: exec::alloc,
        seal: exec::seal,
        free: exec::free,
    });
    if !nx {
        println!("st-os: no NX bit: data pages stay executable");
    }
    // the VMs' memory, demand-paged: a VM pays for the pages it writes, not for its reservation
    vmem::init(nx, ram_end);
    vm::sys::set_memory_hooks(vm::sys::MemoryHooks {
        reserve: vmem::reserve,
        release: vmem::release,
        copy: vmem::copy,
        zero: vmem::zero,
        enter: vmem::enter,
    });
    // SAFETY: before the VM runs, one writer
    unsafe { WALL_BASE_NS = (rtc::unix_seconds().max(0) as u64) * 1_000_000_000 };
    vm::sys::set_host_hooks(vm::sys::HostHooks {
        monotonic_ns: cpu::monotonic_ns,
        wall_ns,
        sleep,
        log: log_line,
    });

    let cmdline = mb.cmdline();
    let has_word = |w: &str| cmdline.split_whitespace().any(|x| x == w);
    println!("st-os: command line: {cmdline}");
    fatal::STOP_ON_ERROR.store(has_word("stop-on-error"), core::sync::atomic::Ordering::Relaxed);
    // the other processors (step 8): the VM's thread pool runs child VMs on them
    // (the trampoline of the other processors goes to a page below the loader's information)
    if !has_word("nosmp") && mb.start() >= smp::TRAMPOLINE + 0x1000 && smp::init(nx, !has_word("noioapic")) {
        vm::sys::set_thread_hooks(vm::sys::ThreadHooks {
            spawn: smp::spawn,
            current: smp::current_thread,
            parallelism: smp::parallelism,
            hold: smp::hold,
        });
    }
    let size = cmdline
        .split_whitespace()
        .find_map(|w| w.strip_prefix("fb="))
        .and_then(|v| v.split_once('x'))
        .and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?)))
        .filter(|&(w, h): &(u32, u32)| (320..=4096).contains(&w) && (200..=4096).contains(&h))
        .unwrap_or((1024, 768));
    match fb::init(&mb, size).then(fb::get).flatten() {
        Some(f) => println!("st-os: frame buffer {}x{} at {:#x} ({})", f.width, f.height, f.addr, f.source),
        None => println!("st-os: no frame buffer"),
    }
    match ps2 {
        Some(false) => println!("st-os: no PS/2 controller"),
        Some(true) => {}
        None => println!("st-os: PS/2 left to Smalltalk"),
    }
    let all: Vec<multiboot::Mod> = mb.modules().collect();
    for m in &all {
        println!("st-os: module {} ({} KiB)", m.name, (m.end - m.start) >> 10);
    }
    // the shipped native code cache, by its name; the others by their place
    let is_cache = |m: &multiboot::Mod| m.name.split_whitespace().next().is_some_and(|n| n.ends_with(".native"));
    let bytes_of = |m: &multiboot::Mod| -> Vec<u8> {
        // SAFETY: a module loaded by the loader, below the free memory
        unsafe { core::slice::from_raw_parts(m.start as *const u8, m.end - m.start) }.to_vec()
    };
    let shipped_cache = all.iter().find(|m| is_cache(m)).map(bytes_of);
    let mods: Vec<&multiboot::Mod> = all.iter().filter(|m| !is_cache(m)).collect();
    let module_bytes = |i: usize| -> Option<Vec<u8>> { Some(bytes_of(mods.get(i)?)) };
    // the files: on the disk when there is one (the image too, when no module gives it)
    let virtual_clock = has_word("virtual-clock");
    let keymap = cmdline.split_whitespace().find_map(|w| w.strip_prefix("keymap="));
    // `net=rust` (or `net=smalltalk`, the default): which TCP/IP stack takes the card (#628), its
    // fixed address from `ip=`/`gw=`
    let net_env: Vec<(&str, &str)> = [("net=", "ST_NET"), ("ip=", "ST_NET_IP"), ("gw=", "ST_NET_GW")]
        .iter()
        .filter_map(|&(k, e)| cmdline.split_whitespace().find_map(|w| w.strip_prefix(k)).map(|v| (e, v)))
        .collect();
    let mem = || {
        let mut fs = vm::fs::MemFs::new().with_env("ST_PLATFORM", recipe::PLATFORM);
        if let Some(k) = keymap {
            fs = fs.with_env("ST_KEYMAP", k);
        }
        for &(e, v) in &net_env {
            fs = fs.with_env(e, v);
        }
        if !virtual_clock {
            // with the virtual clock, the fixed time of the test harness (deterministic screens)
            fs.set_time(wall_ns() as i64 / 1_000_000_000, 0);
        }
        fs
    };
    let cut = cmdline
        .split_whitespace()
        .find_map(|w| w.strip_prefix("disk-cut="))
        .and_then(|n| n.parse().ok());
    let files = disk::files(mem, has_word, cut);
    let word = |k: &str| {
        cmdline
            .split_whitespace()
            .find_map(|w| w.strip_prefix(k).and_then(|v| v.strip_prefix('=')))
            .map(String::from)
    };
    let mut seed = [0u8; 8];
    cpu::random_fill(&mut seed);
    match net::init(has_word, word, u64::from_le_bytes(seed)) {
        Some(card) => {
            println!("st-os: network: e1000 {card}");
            // with the I/O APIC, the card's interrupts and the stack's polls on the device processor
            if ioapic::active() && e1000::irq().is_some() {
                net::serve(smp::device_cpu().0);
            }
        }
        None => println!("st-os: no network card"),
    }
    // the memory windows of the devices left to drivers in Smalltalk
    hw::init();
    if cpu::rdrand().is_none() {
        println!("st-os: no RDRAND: random bytes from the time-stamp counter (predictable)");
    }
    let mut image = module_bytes(0).filter(|b| !b.is_empty());
    if image.is_none()
        && let Some(img) = disk::read(BOOT_IMAGE)
    {
        println!("st-os: image from the disk ({BOOT_IMAGE})");
        image = Some(img);
    }
    let script_mode = has_word("script");
    let mode = if has_word("desktop") && !script_mode {
        recipe::Mode::Script("Desktop openNative.\n".into())
    } else if script_mode {
        let text = module_bytes(1)
            .map(|b| String::from_utf8_lossy(&b).into_owned())
            .unwrap_or_default();
        recipe::Mode::Script(text)
    } else {
        recipe::Mode::Repl
    };
    println!(
        "st-os: {} ({})",
        if script_mode {
            "script"
        } else if has_word("desktop") {
            "desktop"
        } else {
            "REPL"
        },
        if image.is_some() {
            "image"
        } else {
            "no image: loading the kernel from its sources"
        }
    );

    let t0 = cpu::monotonic_ns();
    let (mut vm, program) = match recipe::make_vm(image, &mode) {
        Ok(v) => v,
        Err(e) => {
            println!("st-os: cannot build the VM: {e}");
            power::shutdown(2);
        }
    };
    vm.set_fs(Box::new(devfs::DevFs::new(files)));
    vm.set_io(Box::new(console::SerialIo::default()));
    if virtual_clock {
        vm.set_virtual_clock();
    }
    // the VM's JIT (step 7): on by default; `nojit` turns it off, `jit-threshold=N` compiles a
    // region after N entries (1: everything at once, the oracle tests)
    if has_word("nojit") {
        vm.set_jit(false);
    } else if let Some(t) = word("jit-threshold").and_then(|v| v.parse::<u32>().ok()) {
        vm.set_jit_threshold(true, t);
    }
    println!("st-os: JIT {}", if vm.jit_enabled() { "on" } else { "off" });
    // the native code cache (#585): regions compiled at an earlier boot or shipped with the system
    // (the shipped one read-only, the disk's kept in the kernel's area and written at power-off)
    let keep_cache = vm.jit_enabled() && !has_word("nocache") && disk::cache_room() > 0;
    if vm.jit_enabled() && !has_word("nocache") {
        let saved = match disk::read_cache() {
            Some(Ok(b)) => b,
            Some(Err(e)) => {
                println!("st-os: native code on the disk ignored: {e}");
                None
            }
            None => None,
        };
        for n in vm::vm::jit::native_memory_open(&program, shipped_cache, saved, keep_cache) {
            println!("st-os: {n}");
        }
        vm::vm::jit::set_cache_check(has_word("cache-check"));
    }
    let result = vm.run();
    let text = vm.text();
    for &b in &text {
        if b == b'\n' {
            serial::write_byte(b'\r');
        }
        serial::write_byte(b);
    }
    for n in vm.image_notes() {
        println!("st-os: {n}");
    }
    disk::sync();
    // the regions compiled during this session, with those kept before, for the next boot
    if keep_cache && let Some((bytes, note)) = vm::vm::jit::native_memory_take(disk::cache_room()) {
        match disk::write_cache(&bytes) {
            Ok(()) => println!("st-os: {note}: written to the kernel area of the disk"),
            Err(e) => println!("st-os: native code not written to the disk: {e}"),
        }
    }
    if let Some(s) = net::stats() {
        println!("st-os: network: {s}");
    }
    let secs = Duration::from_nanos(cpu::monotonic_ns() - t0).as_secs_f64();
    if let Some(j) = vm.jit_stats() {
        println!(
            "st-os: JIT: {} regions ({} from the cache), {} instructions, {} failed, {:.1} s compiling, {} pages of code",
            j.regions,
            j.disk,
            j.compiled_instructions,
            j.failed,
            j.compile_us as f64 / 1e6,
            exec::mapped_pages()
        );
        let (compared, different) = vm::vm::jit::cache_check_stats();
        if compared > 0 {
            println!("st-os: native code cache checked: {compared} regions compiled again, {different} different");
        }
    }
    if let Some(r) = hw::latency_report() {
        println!("st-os: interrupt latency to Smalltalk:{r}");
    }
    for (name, l) in [("keyboard", &ps2::KEYBOARD_LATENCY), ("mouse", &ps2::MOUSE_LATENCY)] {
        if let Some(r) = l.report() {
            println!("st-os: PS/2 {name} bytes to Smalltalk (Rust driver): {r}");
        }
    }
    let (dma, dma_bytes) = hw::dma_stats();
    if dma > 0 {
        println!("st-os: DMA buffers: {dma} still held ({} KiB)", dma_bytes >> 10);
    }
    if smp::online() > 1 {
        println!("st-os: processors:{}", smp::stats());
        println!("st-os: device interrupts:{}", cpu::irq_stats());
        let (live, dropped) = vm::sys::thread_values();
        println!("st-os: per-thread values: {live} kept, {dropped} dropped at their thread's end");
    }
    let (used, managed) = heap::ALLOCATOR.stats();
    let status = match result {
        Ok(()) => {
            let status = vm.exit_status().unwrap_or(0);
            println!("st-os: halted after {secs:.1} s, status {status}");
            status
        }
        Err(e) => {
            println!("st-os: VM error: {e}");
            fatal::show(format_args!("st-os: VM error: {e}"));
            println!("st-os: memory: {} of {} MiB in large blocks", used >> 20, managed >> 20);
            fatal::stop(2)
        }
    };
    println!("st-os: memory: {} of {} MiB in large blocks", used >> 20, managed >> 20);
    let (written, peak, reserved, shared, copied, faults) = vmem::stats();
    println!(
        "st-os: VM memory: {written} MiB written ({peak} MiB at most), {reserved} MiB reserved, {faults} page faults, {shared} pages shared by copies, {copied} copied at a write"
    );
    if has_word("reboot") {
        power::reboot()
    }
    power::shutdown(status)
}

/// The VM's sleep: the first processor waits for interrupts (and polls the devices), a thread
/// on another one lets its other threads run.
fn sleep(d: core::time::Duration) {
    if smp::cpu_index() == 0 { cpu::sleep(d) } else { smp::sleep(d) }
}

#[panic_handler]
fn panic(info: &core::panic::PanicInfo) -> ! {
    cpu::cli();
    println!("\nst-os: kernel panic: {info}");
    let (used, managed) = heap::ALLOCATOR.stats();
    let (written, peak, reserved, ..) = vmem::stats();
    println!(
        "st-os: memory: {} of {} MiB in large blocks; VM memory {written} MiB written ({peak} at most), {reserved} MiB reserved",
        used >> 20,
        managed >> 20
    );
    fatal::show(format_args!("st-os: kernel panic: {info}"));
    fatal::stop(4)
}

/// Work left for outside the interrupt handlers, after each wait of the processor: the network
/// stack and the interrupt lines of Smalltalk drivers. True if an event reached the VM.
pub fn idle() -> bool {
    vmem::flush_point();
    let net = net::idle();
    hw::poll() || net
}
