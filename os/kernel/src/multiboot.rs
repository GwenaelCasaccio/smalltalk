//! The Multiboot (version 1) information given by the loader: memory map, command line,
//! modules, frame buffer. All addresses are physical, below 4 GiB, identity-mapped by `boot.rs`.

pub const MAGIC: u32 = 0x2BAD_B002;

#[repr(C)]
struct Info {
    flags: u32,
    mem_lower: u32,
    mem_upper: u32,
    boot_device: u32,
    cmdline: u32,
    mods_count: u32,
    mods_addr: u32,
    syms: [u32; 4],
    mmap_length: u32,
    mmap_addr: u32,
    drives: [u32; 2],
    config_table: u32,
    boot_loader_name: u32,
    apm_table: u32,
    vbe: [u32; 4],
    fb_addr: u64,
    fb_pitch: u32,
    fb_width: u32,
    fb_height: u32,
    fb_bpp: u8,
    fb_type: u8,
}

/// The frame buffer set up by the loader (flag 12): `kind` 1 is direct RGB.
pub struct Framebuffer {
    pub addr: u64,
    pub pitch: u32,
    pub width: u32,
    pub height: u32,
    pub bpp: u8,
    pub kind: u8,
}

#[repr(C)]
struct Module {
    start: u32,
    end: u32,
    cmdline: u32,
    reserved: u32,
}

/// A module loaded with the kernel (QEMU `-initrd a,b`, GRUB `module`).
pub struct Mod {
    pub start: usize,
    pub end: usize,
    pub name: &'static str,
}

pub struct BootInfo {
    info: &'static Info,
}

/// C string at a physical address (empty when absent or not UTF-8).
fn c_str(addr: u32) -> &'static str {
    if addr == 0 {
        return "";
    }
    let p = addr as usize as *const u8;
    let mut n = 0;
    // SAFETY: the loader gives NUL-terminated strings; bounded for safety
    unsafe {
        while n < 4096 && *p.add(n) != 0 {
            n += 1;
        }
        core::str::from_utf8(core::slice::from_raw_parts(p, n)).unwrap_or("")
    }
}

impl BootInfo {
    /// # Safety
    /// `addr` is the information pointer given with `MAGIC`.
    pub unsafe fn new(addr: u32) -> BootInfo {
        // SAFETY: by the caller
        BootInfo {
            info: unsafe { &*(addr as usize as *const Info) },
        }
    }

    /// Address of the loader's information structure (the strings and lists it points to are
    /// above it: QEMU and GRUB place them so).
    pub fn start(&self) -> usize {
        self.info as *const Info as usize
    }

    /// First byte above everything the loader wrote for the kernel: this structure, the command
    /// lines, the module list, the modules, the memory map. Free memory starts above it.
    pub fn end(&self) -> usize {
        let i = self.info;
        let str_end = |addr: u32| if addr == 0 { 0 } else { addr as usize + c_str(addr).len() + 1 };
        let mut end = i as *const Info as usize + core::mem::size_of::<Info>();
        if i.flags & 4 != 0 {
            end = end.max(str_end(i.cmdline));
        }
        if i.flags & 8 != 0 {
            end = end.max(i.mods_addr as usize + i.mods_count as usize * core::mem::size_of::<Module>());
            let base = i.mods_addr as usize as *const Module;
            for k in 0..i.mods_count as usize {
                // SAFETY: `mods_count` entries at `mods_addr`
                let m = unsafe { &*base.add(k) };
                end = end.max(m.end as usize).max(str_end(m.cmdline));
            }
        }
        if i.flags & 64 != 0 {
            end = end.max(i.mmap_addr as usize + i.mmap_length as usize);
        }
        end
    }

    pub fn framebuffer(&self) -> Option<Framebuffer> {
        let i = self.info;
        (i.flags & (1 << 12) != 0).then_some(Framebuffer {
            addr: i.fb_addr,
            pitch: i.fb_pitch,
            width: i.fb_width,
            height: i.fb_height,
            bpp: i.fb_bpp,
            kind: i.fb_type,
        })
    }

    pub fn cmdline(&self) -> &'static str {
        if self.info.flags & 4 != 0 { c_str(self.info.cmdline) } else { "" }
    }

    pub fn modules(&self) -> impl Iterator<Item = Mod> {
        let n = if self.info.flags & 8 != 0 {
            self.info.mods_count as usize
        } else {
            0
        };
        let base = self.info.mods_addr as usize as *const Module;
        (0..n).map(move |i| {
            // SAFETY: `mods_count` entries at `mods_addr`
            let m = unsafe { &*base.add(i) };
            Mod {
                start: m.start as usize,
                end: m.end as usize,
                name: c_str(m.cmdline),
            }
        })
    }

    /// Available RAM ranges `[start, end)` below 4 GiB (memory map, else `mem_upper`).
    pub fn ram(&self, mut f: impl FnMut(usize, usize)) {
        const LIMIT: u64 = 1 << 32;
        if self.info.flags & 64 != 0 {
            let mut p = self.info.mmap_addr as usize;
            let end = p + self.info.mmap_length as usize;
            while p < end {
                // SAFETY: entries of the loader's map: size (not counting itself), base, length, type
                let (size, base, len, kind) = unsafe {
                    (
                        core::ptr::read_unaligned(p as *const u32),
                        core::ptr::read_unaligned((p + 4) as *const u64),
                        core::ptr::read_unaligned((p + 12) as *const u64),
                        core::ptr::read_unaligned((p + 20) as *const u32),
                    )
                };
                if kind == 1 && base < LIMIT {
                    f(base as usize, (base + len).min(LIMIT) as usize);
                }
                p += size as usize + 4;
            }
        } else if self.info.flags & 1 != 0 {
            f(1 << 20, (1 << 20) + self.info.mem_upper as usize * 1024);
        }
    }
}
