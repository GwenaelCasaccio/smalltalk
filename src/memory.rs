use crate::sys::prelude::*;
#[cfg(feature = "native")]
use memmap2::MmapMut;
#[cfg(not(feature = "native"))]
/// Sans la feature `native` (wasm32) : des octets ordinaires, pris à l'écriture pour une grande
/// mémoire sous wasm32 (`pages`).
type MmapMut = pages::Pages;

/// Mémoire d'une VM sans la feature `native`. Un `vec![0; n]` passe par `calloc`, qui met toute la
/// zone à zéro et prend donc toutes ses pages (sous Node, 308 Mo de mémoire réelle pour 256 Mo
/// réservés) ; sous wasm32, une grande mémoire est prise directement par `memory.grow`, dont les
/// pages neuves sont à zéro et ne sont prises qu'à la première écriture (47 Mo pour les mêmes
/// 256 Mo) : la page réserve un tas maximal sans le payer. Une zone de `memory.grow` ne se rend
/// pas à la mémoire wasm : rendue, elle va dans une liste et resert (remise à zéro) à la mémoire
/// suivante qui y tient.
#[cfg(not(feature = "native"))]
mod pages {
    use crate::sys::prelude::*;

    /// Taille à partir de laquelle la mémoire vient de `memory.grow` (sous wasm32).
    #[cfg(target_arch = "wasm32")]
    const GROW_MIN: usize = 16 << 20;

    pub enum Pages {
        Vec(Vec<u8>),
        /// `[ptr, ptr + len)` taken by `memory.grow` (wasm32) or from the host's `MemoryHooks` (no
        /// operating system); `cap` bytes in all
        #[allow(dead_code)]
        Grown {
            ptr: *mut u8,
            len: usize,
            cap: usize,
        },
    }

    // SAFETY: la zone n'appartient qu'à cette valeur (comme un Vec) ; sous wasm32, un seul fil.
    unsafe impl Send for Pages {}
    // SAFETY: lecture partagée d'octets, comme pour un Vec.
    unsafe impl Sync for Pages {}

    /// Size from which the memory comes from the host's [`crate::sys::MemoryHooks`] (without an
    /// operating system).
    #[cfg(target_os = "none")]
    const HOST_MIN: usize = 1 << 20;

    #[cfg(target_arch = "wasm32")]
    static FREE: crate::sys::Mutex<Vec<(usize, usize)>> = crate::sys::Mutex::new(Vec::new());

    impl Pages {
        /// `n` octets à zéro, ou None si la mémoire wasm ne peut plus grandir.
        pub fn zeroed(n: usize) -> Option<Pages> {
            #[cfg(target_arch = "wasm32")]
            if n >= GROW_MIN {
                let mut free = FREE.lock().unwrap();
                // la plus petite zone rendue qui suffit, remise à zéro ; sinon des pages neuves
                if let Some(i) = (0..free.len()).filter(|&i| free[i].1 >= n).min_by_key(|&i| free[i].1) {
                    let (ptr, cap) = free.swap_remove(i);
                    let ptr = ptr as *mut u8;
                    // SAFETY: zone de memory.grow rendue par un Drop, à personne d'autre
                    unsafe { core::ptr::write_bytes(ptr, 0, n) };
                    return Some(Pages::Grown { ptr, len: n, cap });
                }
                let pages = n.div_ceil(65536);
                let old = core::arch::wasm32::memory_grow(0, pages);
                if old == usize::MAX {
                    return None;
                }
                return Some(Pages::Grown {
                    ptr: (old * 65536) as *mut u8,
                    len: n,
                    cap: pages * 65536,
                });
            }
            // without an operating system: the host's demand-paged memory (epic #81), so that
            // the reservation of a VM (288 MiB on bare metal) costs only the pages it writes
            #[cfg(target_os = "none")]
            if n >= HOST_MIN
                && let Some(h) = crate::sys::memory_hooks()
            {
                let cap = n.next_multiple_of(4096);
                let ptr = (h.reserve)(cap);
                if ptr.is_null() {
                    return None;
                }
                return Some(Pages::Grown { ptr, len: n, cap });
            }
            Some(Pages::Vec(vec![0u8; n]))
        }
    }

    impl Drop for Pages {
        fn drop(&mut self) {
            #[cfg(target_arch = "wasm32")]
            if let Pages::Grown { ptr, cap, .. } = *self {
                FREE.lock().unwrap().push((ptr as usize, cap));
            }
            #[cfg(target_os = "none")]
            if let Pages::Grown { ptr, cap, .. } = *self
                && let Some(h) = crate::sys::memory_hooks()
            {
                (h.release)(ptr, cap);
            }
        }
    }

    impl core::ops::Deref for Pages {
        type Target = [u8];
        fn deref(&self) -> &[u8] {
            match self {
                Pages::Vec(v) => v,
                // SAFETY: zone de memory.grow de len octets, à cette valeur seule
                Pages::Grown { ptr, len, .. } => unsafe { core::slice::from_raw_parts(*ptr, *len) },
            }
        }
    }

    impl core::ops::DerefMut for Pages {
        fn deref_mut(&mut self) -> &mut [u8] {
            match self {
                Pages::Vec(v) => v,
                // SAFETY: zone de memory.grow de len octets, à cette valeur seule
                Pages::Grown { ptr, len, .. } => unsafe { core::slice::from_raw_parts_mut(*ptr, *len) },
            }
        }
    }
}

use crate::error::VmError;

/// Taille par défaut : 1 Go de cellules u64.
pub const DEFAULT_CELLS: usize = (1 << 30) / 8;

/// Mémoire linéaire de cellules `u64` (little-endian), mmap anonyme (pages allouées paresseusement,
/// initialisées à 0). Les cellules sont adressées par index (pile) ; `load`/`store` accèdent à des
/// octets (adresses en octets, sans contrainte d'alignement).
pub struct Memory {
    map: MmapMut,
    cells: usize,
    /// Base partagée projetée en copie à l'écriture sur le début de la mémoire (`cow_copy`).
    #[cfg(all(feature = "native", target_os = "linux"))]
    cow: Option<alloc::sync::Arc<cow::Base>>,
    /// Pages écrites depuis la base, relevées à la dernière copie, et l'état de la VM d'alors.
    #[cfg(all(feature = "native", target_os = "linux"))]
    cow_dirty: Option<cow::Dirty>,
}

#[cfg(all(feature = "native", target_os = "linux"))]
impl Drop for Memory {
    fn drop(&mut self) {
        // VM_COW_DEBUG=1 : pages écrites depuis la base, par tranche de 16 Mo (mise au point)
        if self.cow.is_some() && std::env::var_os("VM_COW_DEBUG").is_some() {
            eprintln!("mémoire : pages écrites depuis la base {:?}", cow::dirty_histogram(&self.map, 24));
        }
    }
}

impl Memory {
    pub fn new(cells: usize) -> Result<Self, VmError> {
        if cells == 0 {
            return Err(VmError::Memory("size must be > 0".into()));
        }
        let bytes = cells.checked_mul(8).ok_or_else(|| VmError::Memory("size overflow".into()))?;
        // réservée sans compter dans la mémoire engagée (MAP_NORESERVE) : la CLI réserve la taille
        // maximale du tas (1 Gio de tas Smalltalk = 8 Gio de cellules), que l'overcommit
        // heuristique de Linux refusait d'un bloc sur une machine sans assez de RAM + swap ; seules
        // les pages touchées sont prises
        #[cfg(feature = "native")]
        let map = memmap2::MmapOptions::new()
            .len(bytes)
            .no_reserve_swap()
            .map_anon()
            .map_err(|e| VmError::Memory(e.to_string()))?;
        #[cfg(not(feature = "native"))]
        let map = pages::Pages::zeroed(bytes).ok_or_else(|| VmError::Memory("out of wasm memory".into()))?;
        Ok(Memory {
            map,
            cells,
            #[cfg(all(feature = "native", target_os = "linux"))]
            cow: None,
            #[cfg(all(feature = "native", target_os = "linux"))]
            cow_dirty: None,
        })
    }

    /// Copie de cette mémoire dont seuls les octets `[0, len)` comptent (le reste est à zéro),
    /// en copie à l'écriture (multicœur, étape 1 : #226) : la mémoire écrite est placée une fois
    /// dans une base partagée (fichier en mémoire), que cette mémoire et ses copies projettent en
    /// privé ; une copie ne reçoit en propre que les pages que cette mémoire a écrites depuis la
    /// base. Le coût ne dépend plus de la réservation (pages jamais écrites : ni lues, ni copiées),
    /// et les pages que personne n'écrit restent communes. None : pas de base possible (autre
    /// système, `memfd` refusé), l'appelant copie lui-même. `stamp` : état de la VM (instructions,
    /// pile, instruction) ; inchangé depuis la copie précédente, la mémoire n'a pas été écrite et
    /// les pages écrites relevées alors resservent (sans relire `/proc/self/pagemap`, dont la
    /// lecture est proportionnelle à la plage, réservation comprise).
    pub fn cow_copy(&mut self, len: usize, stamp: [u64; 3]) -> Option<Memory> {
        self.cow_copy_with(len, stamp, false)
    }

    /// `cow_copy`, where `refresh` lets the base be brought up to date in place when no copy maps
    /// it any more (research track #96: copies of a running VM, made one after the other). The
    /// pages written since the base go into it, at the cost of those pages, instead of a new base
    /// at the cost of the whole written memory.
    pub fn cow_copy_with(&mut self, len: usize, stamp: [u64; 3], refresh: bool) -> Option<Memory> {
        #[cfg(all(feature = "native", target_os = "linux"))]
        {
            let (map, base) = cow::copy(
                &mut self.map,
                &mut self.cow,
                &mut self.cow_dirty,
                stamp,
                len,
                self.cells * 8,
                true,
                refresh,
            )?;
            Some(Memory {
                map,
                cells: self.cells,
                cow: Some(base),
                cow_dirty: None,
            })
        }
        // without an operating system: the host's copy on write (epic #81), if the memory is its
        #[cfg(target_os = "none")]
        {
            let _ = (stamp, refresh);
            if let pages::Pages::Grown { ptr, len: n, cap } = self.map
                && let Some(h) = crate::sys::memory_hooks()
            {
                let p = (h.copy)(ptr, cap, len.min(n));
                if !p.is_null() {
                    return Some(Memory {
                        map: pages::Pages::Grown { ptr: p, len: n, cap },
                        cells: self.cells,
                    });
                }
            }
            None
        }
        #[cfg(not(any(all(feature = "native", target_os = "linux"), target_os = "none")))]
        {
            let _ = (len, stamp, refresh);
            None
        }
    }

    /// Octets de la base partagée projetée par cette mémoire (0 : aucune).
    pub fn cow_shared_bytes(&self) -> usize {
        #[cfg(all(feature = "native", target_os = "linux"))]
        {
            self.cow.as_ref().map_or(0, |b| b.len)
        }
        #[cfg(not(all(feature = "native", target_os = "linux")))]
        {
            0
        }
    }

    pub fn len(&self) -> usize {
        self.cells
    }

    /// Adresse du début de la mémoire, pour le code natif du JIT (`vm::jit`), qui ne lit et
    /// n'écrit qu'après avoir vérifié les mêmes bornes que les accès de la VM. Stable tant que la
    /// mémoire vit (mmap jamais déplacé).
    pub(crate) fn base_ptr(&mut self) -> *mut u8 {
        self.map.as_mut_ptr()
    }

    pub fn is_empty(&self) -> bool {
        self.cells == 0
    }

    pub fn read(&self, addr: u64) -> Result<u64, VmError> {
        let i = self.index(addr)?;
        // SAFETY: `i < cells` and the map holds `8 cells` bytes: the one bound check of the access
        Ok(u64::from_le(unsafe { core::ptr::read_unaligned(self.cell_ptr(i)) }))
    }

    pub fn write(&mut self, addr: u64, value: u64) -> Result<(), VmError> {
        let i = self.index(addr)?;
        // SAFETY: as in `read`
        unsafe { core::ptr::write_unaligned(self.cell_ptr(i) as *mut u64, value.to_le()) };
        Ok(())
    }

    /// Lit `width` (1..=8) octets à l'adresse `addr` (en octets), étendus par des zéros.
    pub fn load(&self, addr: u64, width: usize) -> Result<u64, VmError> {
        let start = self.byte_range(addr, width)?;
        let mut buf = [0u8; 8];
        buf[..width].copy_from_slice(&self.map[start..start + width]);
        Ok(u64::from_le_bytes(buf))
    }

    /// Écrit les `width` (1..=8) octets de poids faible de `value` à l'adresse `addr` (en octets).
    pub fn store(&mut self, addr: u64, width: usize, value: u64) -> Result<(), VmError> {
        let start = self.byte_range(addr, width)?;
        self.map[start..start + width].copy_from_slice(&value.to_le_bytes()[..width]);
        Ok(())
    }

    /// Cell `i` (`i < cells`), for the accesses whose bound is already checked (the map holds
    /// `8 cells` bytes, `Memory::new`).
    #[inline(always)]
    fn cell_ptr(&self, i: usize) -> *const u64 {
        debug_assert!(i < self.cells && self.map.len() >= self.cells * 8);
        // SAFETY: in the map (above)
        unsafe { self.map.as_ptr().add(i * 8) as *const u64 }
    }

    /// Cell `i`, whose bound the caller checked.
    ///
    /// # Safety
    /// `i < self.len()`.
    #[inline(always)]
    pub unsafe fn read_checked(&self, i: u64) -> u64 {
        // SAFETY: `i < cells` (caller)
        u64::from_le(unsafe { core::ptr::read_unaligned(self.cell_ptr(i as usize)) })
    }

    /// Writes cell `i`, whose bound the caller checked.
    ///
    /// # Safety
    /// `i < self.len()`.
    #[inline(always)]
    pub unsafe fn write_checked(&mut self, i: u64, value: u64) {
        // SAFETY: `i < cells` (caller)
        unsafe { core::ptr::write_unaligned(self.cell_ptr(i as usize) as *mut u64, value.to_le()) }
    }

    /// `load` of an access that must also end at or below cell `sp` (`Load*`): one bound,
    /// `8 min(sp, cells)`, for both (same error, `BadAddress(addr)`; no saturating `8 sp`), and a
    /// copy of a width the caller inlines as a constant.
    #[inline(always)]
    pub fn load_below(&self, addr: u64, width: usize, sp: u64) -> Result<u64, VmError> {
        let start = self.range_below(addr, width, sp)?;
        let mut buf = [0u8; 8];
        // SAFETY: `[start, start + width)` is in the map (`range_below`)
        unsafe { core::ptr::copy_nonoverlapping(self.map.as_ptr().add(start), buf.as_mut_ptr(), width) };
        Ok(u64::from_le_bytes(buf))
    }

    /// `store` under `limit` bytes, as `load_below`.
    #[inline(always)]
    pub fn store_below(&mut self, addr: u64, width: usize, value: u64, sp: u64) -> Result<(), VmError> {
        let start = self.range_below(addr, width, sp)?;
        // SAFETY: as in `load_below`
        unsafe { core::ptr::copy_nonoverlapping(value.to_le_bytes().as_ptr(), self.map.as_mut_ptr().add(start), width) };
        Ok(())
    }

    #[inline(always)]
    fn range_below(&self, addr: u64, width: usize, sp: u64) -> Result<usize, VmError> {
        debug_assert!(width <= 8 && self.map.len() >= self.cells * 8);
        let limit = sp.min(self.cells as u64) * 8;
        match addr.checked_add(width as u64) {
            Some(end) if end <= limit => Ok(addr as usize),
            _ => Err(VmError::BadAddress(addr)),
        }
    }

    /// Copie `len` octets à partir de l'adresse `addr` (en octets).
    pub fn read_bytes(&self, addr: u64, len: u64) -> Result<Vec<u8>, VmError> {
        let n = usize::try_from(len).map_err(|_| VmError::BadAddress(addr))?;
        let start = self.byte_range(addr, n)?;
        Ok(self.map[start..start + n].to_vec())
    }

    pub fn write_bytes(&mut self, addr: u64, bytes: &[u8]) -> Result<(), VmError> {
        let start = self.byte_range(addr, bytes.len())?;
        self.map[start..start + bytes.len()].copy_from_slice(bytes);
        Ok(())
    }

    /// Vue sur `len` octets à partir de `addr`.
    pub fn bytes(&self, addr: u64, len: u64) -> Result<&[u8], VmError> {
        let n = usize::try_from(len).map_err(|_| VmError::BadAddress(addr))?;
        let start = self.byte_range(addr, n)?;
        Ok(&self.map[start..start + n])
    }

    /// Copie `len` octets de `src` vers `dst` (zones qui se chevauchent permises).
    pub fn copy_within(&mut self, src: u64, dst: u64, len: u64) -> Result<(), VmError> {
        let n = usize::try_from(len).map_err(|_| VmError::BadAddress(src))?;
        let s = self.byte_range(src, n)?;
        let d = self.byte_range(dst, n)?;
        self.map.copy_within(s..s + n, d);
        Ok(())
    }

    /// Met à 0 les cellules `[from, from + n)` (indices de cellules). Seules les pages qui ne sont pas
    /// déjà à zéro sont écrites : lire une page jamais écrite d'un mmap anonyme la montre par la page
    /// zéro partagée du noyau, sans la rendre résidente ; un programme qui réserve d'un coup tout son
    /// tas (`Alloc` du cadre principal) ne touche donc pas toute sa mémoire.
    pub fn zero_cells(&mut self, from: usize, n: usize) -> Result<(), VmError> {
        let end = from.checked_add(n).filter(|&e| e <= self.cells).ok_or(VmError::StackOverflow)?;
        let (a, b) = (from * 8, end * 8);
        // grande plage (réservation du tas au démarrage) : les pages entières sont remplacées par
        // des pages neuves, sans être lues (les parcourir coûtait plus de la moitié du démarrage)
        #[cfg(all(feature = "native", unix))]
        if let Some((pa, pb)) = self.remap_zero(a, b) {
            self.scan_zero(a, pa);
            self.scan_zero(pb, b);
            return Ok(());
        }
        // without an operating system: the host clears what was written, without reading the rest
        #[cfg(target_os = "none")]
        if let pages::Pages::Grown { ptr, .. } = self.map
            && let Some(h) = crate::sys::memory_hooks()
        {
            // SAFETY: [a, b) is inside the host's block (b <= cells * 8 <= len)
            (h.zero)(unsafe { ptr.add(a) }, b - a);
            return Ok(());
        }
        self.scan_zero(a, b);
        Ok(())
    }

    /// Remplace par un mmap anonyme `MAP_FIXED` (pages neuves, à zéro, allouées paresseusement)
    /// les pages entières de la plage d'octets [a, b) si elle en compte au moins 1 Mo ; rend les
    /// bornes remplacées, ou None (plage trop petite, ou mmap refusé : l'appelant parcourt tout).
    #[cfg(all(feature = "native", unix))]
    fn remap_zero(&mut self, a: usize, b: usize) -> Option<(usize, usize)> {
        // SAFETY : sysconf n'a pas d'effet de bord.
        let page = usize::try_from(unsafe { libc::sysconf(libc::_SC_PAGESIZE) })
            .ok()
            .filter(|&p| p > 0)?;
        #[allow(unused_mut)]
        let (mut pa, pb) = (a.div_ceil(page) * page, b / page * page);
        // over a copy-on-write base, a page remapped anonymous looks unwritten to `cow::copy`,
        // whose next copies would see the base there instead of zeros: the pages the base covers
        // are left to the scan, which writes them
        #[cfg(target_os = "linux")]
        if let Some(base) = self.cow.as_ref() {
            pa = pa.max(base.len.div_ceil(page) * page);
        }
        if pb <= pa || pb - pa < 1 << 20 {
            return None;
        }
        // SAFETY : [pa, pb) est dans notre propre mmap (base alignée sur les pages, pb <= sa
        // taille), remplacé au même endroit avec les mêmes droits : les pointeurs (JIT) restent bons.
        let r = unsafe {
            libc::mmap(
                self.map.as_mut_ptr().add(pa).cast(),
                pb - pa,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_PRIVATE | libc::MAP_ANON | libc::MAP_FIXED,
                -1,
                0,
            )
        };
        (r != libc::MAP_FAILED).then_some((pa, pb))
    }

    /// Met à zéro les octets [a, b) page par page, sans écrire une page déjà à zéro (une page
    /// jamais touchée n'est pas allouée).
    fn scan_zero(&mut self, mut a: usize, b: usize) {
        const PAGE: usize = 4096;
        while a < b {
            // jusqu'à la fin de la page (mmap aligné sur les pages)
            let e = ((a / PAGE + 1) * PAGE).min(b);
            let chunk = &mut self.map[a..e];
            if chunk.iter().any(|&x| x != 0) {
                chunk.fill(0);
            }
            a = e;
        }
    }

    /// Écrit `value` dans `words` mots de 64 bits à partir de l'adresse `addr` (en octets).
    pub fn fill_words(&mut self, addr: u64, words: u64, value: u64) -> Result<(), VmError> {
        let n = usize::try_from(words)
            .ok()
            .and_then(|w| w.checked_mul(8))
            .ok_or(VmError::BadAddress(addr))?;
        let start = self.byte_range(addr, n)?;
        let pattern = value.to_le_bytes();
        for chunk in self.map[start..start + n].as_chunks_mut::<8>().0 {
            chunk.copy_from_slice(&pattern);
        }
        Ok(())
    }

    fn byte_range(&self, addr: u64, width: usize) -> Result<usize, VmError> {
        usize::try_from(addr)
            .ok()
            .filter(|s| s.checked_add(width).is_some_and(|e| e <= self.cells * 8))
            .ok_or(VmError::BadAddress(addr))
    }

    fn index(&self, addr: u64) -> Result<usize, VmError> {
        usize::try_from(addr)
            .ok()
            .filter(|&i| i < self.cells)
            .ok_or(VmError::BadAddress(addr))
    }
}

/// Base en copie à l'écriture (Linux) : un `memfd` qui garde une région (mémoire d'une VM, son
/// code : `crate::codebuf`) à un instant, projeté `MAP_PRIVATE | MAP_FIXED` au début de la région
/// et de celle de ses copies (même adresse de base : le code natif du JIT n'est pas touché). Les
/// pages qu'une région écrit ensuite deviennent privées (anonymes) : `/proc/self/pagemap` les
/// distingue des pages de la base (bit 61, page d'un fichier) sans privilège. Un fichier déjà
/// projeté n'est jamais réécrit (les pages qu'une copie n'a pas écrites y verraient le changement) :
/// une base périmée est remplacée.
#[cfg(all(feature = "native", target_os = "linux"))]
pub(crate) mod cow {
    use alloc::sync::Arc;
    use memmap2::MmapMut;
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};

    pub(crate) struct Base {
        fd: OwnedFd,
        /// octets projetés (multiple de la page)
        pub(crate) len: usize,
    }

    /// Pages écrites depuis la base (rangs), relevées pour une copie de `len` octets quand l'état de
    /// la VM était `stamp`.
    pub(crate) struct Dirty {
        stamp: [u64; 3],
        len: usize,
        pages: Vec<usize>,
    }

    impl Dirty {
        /// Pages copied into the last copy besides the base.
        #[cfg(test)]
        pub(crate) fn count(&self) -> usize {
            self.pages.len()
        }
    }

    const PRESENT: u64 = 1 << 63;
    const SWAPPED: u64 = 1 << 62;
    const FILE: u64 = 1 << 61;

    fn page_size() -> Option<usize> {
        // SAFETY : sysconf n'a pas d'effet de bord.
        usize::try_from(unsafe { libc::sysconf(libc::_SC_PAGESIZE) })
            .ok()
            .filter(|&p| p > 0)
    }

    /// Région anonyme de `bytes` octets, réservée sans engager la mémoire (`Memory::new`).
    pub(crate) fn anon(bytes: usize) -> Option<MmapMut> {
        memmap2::MmapOptions::new().len(bytes).no_reserve_swap().map_anon().ok()
    }

    /// Entrées de `/proc/self/pagemap` des `n` pages qui commencent à `addr`.
    fn pagemap(addr: usize, page: usize, n: usize) -> Option<Vec<u64>> {
        use std::os::unix::fs::FileExt;
        let f = std::fs::File::open("/proc/self/pagemap").ok()?;
        let mut buf = vec![0u8; n * 8];
        let mut off = 0;
        while off < buf.len() {
            let k = f.read_at(&mut buf[off..], ((addr / page) * 8 + off) as u64).ok()?;
            if k == 0 {
                return None;
            }
            off += k;
        }
        Some(buf.as_chunks::<8>().0.iter().map(|c| u64::from_le_bytes(*c)).collect())
    }

    /// Ranks of the `n` pages from `addr` written since the base (`dirty`). The `PAGEMAP_SCAN`
    /// ioctl (Linux 6.7) returns only the ranges of such pages, at a cost that follows the pages
    /// mapped rather than the address range (research track #96: a copy of a VM whose memory is
    /// reserved for a 1 GB heap read 2 million `pagemap` entries); otherwise `pagemap` is read whole.
    pub(crate) fn written(addr: usize, page: usize, n: usize) -> Option<Vec<usize>> {
        if let Some(v) = scan_written(addr, page, n) {
            return Some(v);
        }
        let flags = pagemap(addr, page, n)?;
        Some(flags.iter().enumerate().filter(|(_, f)| dirty(**f)).map(|(i, _)| i).collect())
    }

    /// `written` by `PAGEMAP_SCAN` and by `pagemap` (tests: both must agree).
    #[cfg(test)]
    pub(crate) fn written_both_ways(addr: usize, n: usize) -> (Option<Vec<usize>>, Option<Vec<usize>>) {
        let page = page_size().unwrap();
        let by_pagemap = pagemap(addr, page, n).map(|f| f.iter().enumerate().filter(|(_, f)| dirty(**f)).map(|(i, _)| i).collect());
        (scan_written(addr, page, n), by_pagemap)
    }

    /// `struct pm_scan_arg` of `linux/fs.h`.
    #[repr(C)]
    struct PmScanArg {
        size: u64,
        flags: u64,
        start: u64,
        end: u64,
        walk_end: u64,
        vec: u64,
        vec_len: u64,
        max_pages: u64,
        category_inverted: u64,
        category_mask: u64,
        category_anyof_mask: u64,
        return_mask: u64,
    }

    /// `struct page_region` of `linux/fs.h`.
    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct PageRegion {
        start: u64,
        end: u64,
        categories: u64,
    }

    /// `_IOWR('f', 16, struct pm_scan_arg)`.
    const PAGEMAP_SCAN: u64 = 0xC060_6610;
    const PAGE_IS_FILE: u64 = 1 << 2;
    const PAGE_IS_PRESENT: u64 = 1 << 3;
    const PAGE_IS_SWAPPED: u64 = 1 << 4;

    /// `written` by `PAGEMAP_SCAN`: pages neither of a file nor absent; None if the ioctl is not
    /// there (older kernel) or fails.
    fn scan_written(addr: usize, page: usize, n: usize) -> Option<Vec<usize>> {
        use std::os::fd::AsRawFd;
        let f = std::fs::File::open("/proc/self/pagemap").ok()?;
        let end = (addr + n * page) as u64;
        let mut regions = [PageRegion::default(); 256];
        let mut out = Vec::new();
        let mut start = addr as u64;
        while start < end {
            let mut arg = PmScanArg {
                size: std::mem::size_of::<PmScanArg>() as u64,
                flags: 0,
                start,
                end,
                walk_end: 0,
                vec: regions.as_mut_ptr() as u64,
                vec_len: regions.len() as u64,
                max_pages: 0,
                // not of a file, and present or swapped
                category_inverted: PAGE_IS_FILE,
                category_mask: PAGE_IS_FILE,
                category_anyof_mask: PAGE_IS_PRESENT | PAGE_IS_SWAPPED,
                return_mask: PAGE_IS_PRESENT | PAGE_IS_SWAPPED,
            };
            // SAFETY: the kernel reads `arg` and writes at most `vec_len` regions into `regions`,
            // both ours and alive during the call.
            let r = unsafe { libc::ioctl(f.as_raw_fd(), PAGEMAP_SCAN as _, &mut arg as *mut PmScanArg) };
            if r < 0 {
                return None;
            }
            for g in &regions[..r as usize] {
                let (a, b) = (g.start.max(addr as u64), g.end.min(end));
                let mut p = a;
                while p < b {
                    out.push((p as usize - addr) / page);
                    p += page as u64;
                }
            }
            if arg.walk_end <= start {
                return None;
            }
            start = arg.walk_end;
        }
        Some(out)
    }

    /// Page écrite depuis la base (anonyme : présente hors du fichier, ou dans le swap).
    fn dirty(f: u64) -> bool {
        (f & PRESENT != 0 && f & FILE == 0) || f & SWAPPED != 0
    }

    /// Projette `[0, len)` du fichier en privé au début de `map`.
    fn map_private(map: &mut MmapMut, fd: &OwnedFd, len: usize) -> bool {
        if len > map.len() {
            return false;
        }
        // SAFETY : [0, len) est dans le mmap (len <= sa taille), remplacé au même endroit avec les
        // mêmes droits ; le fichier fait au moins len octets.
        let r = unsafe {
            libc::mmap(
                map.as_mut_ptr().cast(),
                len,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_PRIVATE | libc::MAP_FIXED,
                fd.as_raw_fd(),
                0,
            )
        };
        r != libc::MAP_FAILED
    }

    /// Plages de données (pas des trous) du fichier dans `[0, len)`.
    fn data_ranges(fd: &OwnedFd, len: usize) -> Vec<(usize, usize)> {
        let mut out = Vec::new();
        let mut p = 0usize;
        while p < len {
            // SAFETY : lseek sur notre propre descripteur.
            let d = unsafe { libc::lseek(fd.as_raw_fd(), p as libc::off_t, libc::SEEK_DATA) };
            if d < 0 || d as usize >= len {
                break;
            }
            // SAFETY : idem.
            let h = unsafe { libc::lseek(fd.as_raw_fd(), d, libc::SEEK_HOLE) };
            let h = if h < 0 { len } else { (h as usize).min(len) };
            out.push((d as usize, h));
            p = h;
        }
        out
    }

    /// Nouvelle base : les pages de `map` qui peuvent ne pas être nulles (écrites, ou tenues par sa
    /// base actuelle), écrites dans un nouveau fichier, puis projetées sur `map` (contenu inchangé).
    /// `words` : les octets sont des mots entiers (mémoire d'une VM) et une page nulle est sautée
    /// sans être écrite ; sinon (code : octets de remplissage des instructions) rien n'est lu en Rust,
    /// le noyau copie les pages.
    fn rebuild(
        map: &mut MmapMut,
        cur: &mut Option<Arc<Base>>,
        len: usize,
        page: usize,
        written: &[usize],
        words: bool,
    ) -> Option<Arc<Base>> {
        // SAFETY : nom constant terminé par 0.
        let raw = unsafe { libc::memfd_create(c"vm-cow".as_ptr(), libc::MFD_CLOEXEC) };
        if raw < 0 {
            return None;
        }
        // SAFETY : descripteur neuf, à nous seuls.
        let fd = unsafe { OwnedFd::from_raw_fd(raw) };
        // SAFETY : notre descripteur.
        if unsafe { libc::ftruncate(fd.as_raw_fd(), len as libc::off_t) } != 0 {
            return None;
        }
        // the pages written since the current base (all the pages present, when there is none),
        // and the data of the current base
        let mut keep = vec![false; len / page];
        for &i in written {
            keep[i] = true;
        }
        if let Some(old) = cur.as_ref() {
            for (a, b) in data_ranges(&old.fd, old.len.min(len)) {
                keep[a / page..b.div_ceil(page)].fill(true);
            }
        }
        let zero = |i: usize| words && map[i * page..(i + 1) * page].iter().all(|&x| x == 0);
        let mut i = 0;
        while i < keep.len() {
            if !keep[i] || zero(i) {
                i += 1;
                continue;
            }
            // suite de pages écrites d'un coup
            let mut j = i + 1;
            while j < keep.len() && keep[j] && !zero(j) {
                j += 1;
            }
            let (a, b) = (i * page, j * page);
            let mut off = a;
            while off < b {
                // SAFETY : octets de notre mmap (le noyau les lit), notre descripteur.
                let k = unsafe { libc::pwrite(fd.as_raw_fd(), map.as_ptr().add(off).cast(), b - off, off as libc::off_t) };
                if k <= 0 {
                    return None;
                }
                off += k as usize;
            }
            i = j;
        }
        if !map_private(map, &fd, len) {
            return None;
        }
        let base = Arc::new(Base { fd, len });
        *cur = Some(base.clone());
        Some(base)
    }

    /// Copie de `[0, len)` de `map` (base `cur`) dans une région neuve de `size` octets (le reste à
    /// zéro) : la base, posée ou refaite au besoin, et les pages que `map` a écrites depuis
    /// (relevées, ou reprises de `known` si l'état `stamp` n'a pas changé).
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn copy(
        map: &mut MmapMut,
        cur: &mut Option<Arc<Base>>,
        known: &mut Option<Dirty>,
        stamp: [u64; 3],
        len: usize,
        size: usize,
        words: bool,
        refresh: bool,
    ) -> Option<(MmapMut, Arc<Base>)> {
        let page = page_size()?;
        let len = len
            .div_ceil(page)
            .checked_mul(page)?
            .min(map.len() / page * page)
            .min(size / page * page);
        if len == 0 {
            return None;
        }
        let reuse = match (cur.as_ref(), known.as_ref()) {
            (Some(b), Some(k)) if b.len >= len && k.stamp == stamp && k.len == len => Some((b.clone(), k.pages.clone())),
            _ => None,
        };
        let (base, dirty_pages): (Arc<Base>, Vec<usize>) = match reuse {
            Some(x) => x,
            None => {
                let d = written(map.as_ptr() as usize, page, len / page)?;
                match cur.as_ref() {
                    Some(b) if b.len >= len => {
                        // nothing else maps the base (its copies are gone): the pages written since
                        // are put into it in place, and mapped from it again (cost of the written
                        // pages, not of the whole memory as `rebuild`)
                        if refresh && Arc::strong_count(b) == 1 {
                            let b = b.clone();
                            if refresh_in_place(map, &b, page, &d) {
                                *known = Some(Dirty {
                                    stamp,
                                    len,
                                    pages: Vec::new(),
                                });
                                return finish(&b, Vec::new(), map, size);
                            }
                        }
                        // trop d'écrit depuis : une base neuve (sinon chaque copie le recopie)
                        if d.len() * page > (b.len / 8).clamp(1 << 20, 4 << 20) {
                            (rebuild(map, cur, len, page, &d, words)?, Vec::new())
                        } else {
                            (b.clone(), d)
                        }
                    }
                    _ => (rebuild(map, cur, len, page, &d, words)?, Vec::new()),
                }
            }
        };
        *known = Some(Dirty {
            stamp,
            len,
            pages: dirty_pages.clone(),
        });
        finish(&base, dirty_pages, map, size)
    }

    /// The copy itself: a new region of `size` bytes mapping `base`, plus the pages of `map` written
    /// since (`dirty_pages`).
    fn finish(base: &Arc<Base>, dirty_pages: Vec<usize>, map: &MmapMut, size: usize) -> Option<(MmapMut, Arc<Base>)> {
        let page = page_size()?;
        let mut c = anon(size)?;
        if !map_private(&mut c, &base.fd, base.len) {
            return None;
        }
        for i in dirty_pages {
            // SAFETY : la page i est dans les deux régions (i * page < len <= tailles) ; copie
            // d'octets sans type (octets de remplissage du code compris)
            unsafe { core::ptr::copy_nonoverlapping(map.as_ptr().add(i * page), c.as_mut_ptr().add(i * page), page) };
        }
        Some((c, base.clone()))
    }

    /// Writes the pages `dirty` of `map` into the file of `base` (which nothing else maps) and maps
    /// them from it again; false if a write or a mapping failed (the base is then unusable for
    /// sharing: the caller rebuilds).
    fn refresh_in_place(map: &mut MmapMut, base: &Arc<Base>, page: usize, dirty: &[usize]) -> bool {
        let mut i = 0;
        while i < dirty.len() {
            let mut j = i + 1;
            while j < dirty.len() && dirty[j] == dirty[j - 1] + 1 {
                j += 1;
            }
            let (a, b) = (dirty[i] * page, (dirty[j - 1] + 1) * page);
            let mut off = a;
            while off < b {
                // SAFETY: bytes of our mmap (read by the kernel), our descriptor.
                let k = unsafe { libc::pwrite(base.fd.as_raw_fd(), map.as_ptr().add(off).cast(), b - off, off as libc::off_t) };
                if k <= 0 {
                    return false;
                }
                off += k as usize;
            }
            // SAFETY: [a, b) is inside the mmap and inside the file (b <= len <= base.len), replaced
            // in place with the same rights.
            let r = unsafe {
                libc::mmap(
                    map.as_mut_ptr().add(a).cast(),
                    b - a,
                    libc::PROT_READ | libc::PROT_WRITE,
                    libc::MAP_PRIVATE | libc::MAP_FIXED,
                    base.fd.as_raw_fd(),
                    a as libc::off_t,
                )
            };
            if r == libc::MAP_FAILED {
                return false;
            }
            i = j;
        }
        true
    }

    /// Pages écrites depuis la base, par tranche de `1 << shift` octets (mise au point).
    pub(crate) fn dirty_histogram(map: &MmapMut, shift: u32) -> alloc::collections::BTreeMap<usize, usize> {
        let mut h = alloc::collections::BTreeMap::new();
        let Some(page) = page_size() else { return h };
        if let Some(flags) = pagemap(map.as_ptr() as usize, page, map.len() / page) {
            for (i, f) in flags.iter().enumerate() {
                if dirty(*f) {
                    *h.entry((i * page) >> shift).or_insert(0usize) += 1;
                }
            }
        }
        h
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zero_cells_clears_dirty_pages_and_skips_clean_ones() {
        let mut m = Memory::new(4096).unwrap();
        // cellules sales de part et d'autre d'une limite de page (512 cellules par page)
        for a in [3u64, 511, 512, 700, 2000] {
            m.write(a, 0xdead).unwrap();
        }
        m.zero_cells(500, 1000).unwrap();
        for a in [511u64, 512, 700] {
            assert_eq!(m.read(a).unwrap(), 0);
        }
        // hors de la plage : gardées
        assert_eq!(m.read(3).unwrap(), 0xdead);
        assert_eq!(m.read(2000).unwrap(), 0xdead);
        assert!(m.zero_cells(4000, 200).is_err());
    }

    #[test]
    fn zero_cells_large_range_remaps_pages() {
        // 4 Mo : la partie en pages entières est remplacée, les bords sont parcourus
        let cells = (4 << 20) / 8;
        let mut m = Memory::new(cells).unwrap();
        for a in [0u64, 3, 1000, 70_000, 300_000, cells as u64 - 1] {
            m.write(a, 0xbeef).unwrap();
        }
        m.zero_cells(3, cells - 4).unwrap();
        for a in [3u64, 1000, 70_000, 300_000] {
            assert_eq!(m.read(a).unwrap(), 0);
        }
        assert_eq!(m.read(0).unwrap(), 0xbeef);
        assert_eq!(m.read(cells as u64 - 1).unwrap(), 0xbeef);
        // la mémoire reste utilisable après
        m.write(300_000, 7).unwrap();
        assert_eq!(m.read(300_000).unwrap(), 7);
    }

    #[cfg(all(feature = "native", target_os = "linux"))]
    #[test]
    fn pagemap_scan_finds_the_pages_pagemap_finds() {
        // a large reservation, a base, then scattered writes (single pages, a run, the last page)
        let cells = (256 << 20) / 8;
        let mut m = Memory::new(cells).unwrap();
        m.fill_words(0, (2 << 20) / 8, 3).unwrap();
        let c = m.cow_copy(64 << 20, [0; 3]).expect("memfd");
        for a in [7u64, 70_000, 1_000_000, 2_000_000, 2_000_600, 4_000_000, (64 << 20) / 8 - 1] {
            m.write(a, 9).unwrap();
        }
        let page = page_size_for_tests();
        let n = (64 << 20) / page;
        let (scan, by_pagemap) = cow::written_both_ways(m.map.as_ptr() as usize, n);
        let by_pagemap = by_pagemap.expect("pagemap");
        assert!(by_pagemap.len() >= 6);
        // (None: kernel without PAGEMAP_SCAN, before 6.7)
        if let Some(scan) = scan {
            assert_eq!(scan, by_pagemap);
        }
        drop(c);
    }

    #[cfg(all(feature = "native", target_os = "linux"))]
    fn page_size_for_tests() -> usize {
        // SAFETY: sysconf has no side effect.
        unsafe { libc::sysconf(libc::_SC_PAGESIZE) as usize }
    }

    #[cfg(all(feature = "native", target_os = "linux"))]
    #[test]
    fn zero_cells_of_a_large_range_after_a_cow_copy_reaches_the_next_copies() {
        // 4 MB written, copied (a base holds them), then zeroed in the source: a copy made after
        // must see zeros, not the base (a range remapped anonymous looks unwritten to pagemap)
        let cells = (64 << 20) / 8;
        let mut m = Memory::new(cells).unwrap();
        m.fill_words(0, (4 << 20) / 8, 7).unwrap();
        let c1 = m.cow_copy(8 << 20, [0; 3]).expect("memfd");
        m.zero_cells(0, (4 << 20) / 8).unwrap();
        let c2 = m.cow_copy(8 << 20, [1, 0, 0]).unwrap();
        for a in [0u64, 1000, 300_000, (4 << 20) / 8 - 1] {
            assert_eq!((m.read(a).unwrap(), c1.read(a).unwrap(), c2.read(a).unwrap()), (0, 7, 0));
        }
        drop((c1, c2));
        let c3 = m.cow_copy_with(8 << 20, [2, 0, 0], true).unwrap();
        assert_eq!(c3.read(300_000).unwrap(), 0);
    }

    #[cfg(all(feature = "native", target_os = "linux"))]
    #[test]
    fn cow_copy_refreshes_the_base_in_place_only_when_no_copy_maps_it() {
        let cells = (64 << 20) / 8;
        let mut m = Memory::new(cells).unwrap();
        for a in [0u64, 7, 70_000, 1_000_000] {
            m.write(a, a + 1).unwrap();
        }
        let c1 = m.cow_copy_with(8 << 20, [0; 3], true).expect("memfd");
        // a copy is alive: the pages written since are copied, the base is left alone
        m.write(7, 70).unwrap();
        let c2 = m.cow_copy_with(8 << 20, [1, 0, 0], true).unwrap();
        assert_eq!((c1.read(7).unwrap(), c2.read(7).unwrap()), (8, 70));
        assert_eq!(m.cow_dirty.as_ref().map(|d| d.count()), Some(1));
        drop(c1);
        drop(c2);
        // no copy left: the written pages go into the base, the next copy shares them
        m.write(7, 71).unwrap();
        m.write(70_000, 5).unwrap();
        let mut c3 = m.cow_copy_with(8 << 20, [2, 0, 0], true).unwrap();
        assert_eq!(
            (c3.read(7).unwrap(), c3.read(70_000).unwrap(), c3.read(1_000_000).unwrap()),
            (71, 5, 1_000_001)
        );
        assert_eq!(m.cow_dirty.as_ref().map(|d| d.count()), Some(0));
        // the source and the copy stay isolated after the refresh
        m.write(7, 72).unwrap();
        c3.write(70_000, 6).unwrap();
        assert_eq!((m.read(7).unwrap(), m.read(70_000).unwrap()), (72, 5));
        assert_eq!((c3.read(7).unwrap(), c3.read(70_000).unwrap()), (71, 6));
        let c4 = m.cow_copy_with(8 << 20, [3, 0, 0], true).unwrap();
        assert_eq!((c4.read(7).unwrap(), c4.read(70_000).unwrap()), (72, 5));
        assert_eq!(c3.read(7).unwrap(), 71);
    }

    #[cfg(all(feature = "native", target_os = "linux"))]
    #[test]
    fn cow_copy_shares_and_isolates() {
        // 64 Mo réservés, quelques pages écrites
        let cells = (64 << 20) / 8;
        let mut m = Memory::new(cells).unwrap();
        for a in [0u64, 7, 70_000, 1_000_000] {
            m.write(a, a + 1).unwrap();
        }
        let mut c1 = m.cow_copy(8 << 20, [0; 3]).expect("memfd");
        assert!(m.cow_shared_bytes() >= 8 << 20);
        for a in [0u64, 7, 70_000, 1_000_000] {
            assert_eq!(c1.read(a).unwrap(), a + 1);
        }
        // hors de [0, len) : à zéro dans la copie
        m.write(2_000_000, 5).unwrap();
        let c2 = m.cow_copy(8 << 20, [1, 0, 0]).unwrap();
        assert_eq!(c1.read(2_000_000).unwrap(), 0);
        assert_eq!(c2.read(2_000_000).unwrap(), 0);
        // une écriture ne se voit que là où elle est faite
        c1.write(7, 99).unwrap();
        m.write(70_000, 42).unwrap();
        assert_eq!(c1.read(7).unwrap(), 99);
        assert_eq!(c2.read(7).unwrap(), 8);
        assert_eq!(m.read(7).unwrap(), 8);
        assert_eq!(c1.read(70_000).unwrap(), 70_001);
        assert_eq!(c2.read(70_000).unwrap(), 70_001);
        // copie suivante : la base reste, les pages écrites depuis par m sont recopiées
        let c3 = m.cow_copy(8 << 20, [2, 0, 0]).unwrap();
        assert_eq!(c3.read(70_000).unwrap(), 42);
        assert_eq!(c3.read(7).unwrap(), 8);
        // copie d'une copie
        let c4 = c1.cow_copy(8 << 20, [0; 3]).unwrap();
        assert_eq!(c4.read(7).unwrap(), 99);
        assert_eq!(c4.read(1_000_000).unwrap(), 1_000_001);
        // base refaite (plus grande) : contenu gardé
        // même état que pour c3 (rien d'écrit depuis) : les pages écrites relevées resservent
        let c3b = m.cow_copy(8 << 20, [2, 0, 0]).unwrap();
        assert_eq!((c3b.read(70_000).unwrap(), c3b.read(7).unwrap()), (42, 8));
        let c5 = m.cow_copy(16 << 20, [2, 0, 0]).unwrap();
        assert_eq!(c5.read(70_000).unwrap(), 42);
        assert_eq!(c5.read(1_000_000).unwrap(), 1_000_001);
        assert_eq!(m.read(1_000_000).unwrap(), 1_000_001);
        assert_eq!(c3.read(70_000).unwrap(), 42);
    }

    #[test]
    fn zero_initialized() {
        let m = Memory::new(16).unwrap();
        assert_eq!(m.read(0).unwrap(), 0);
        assert_eq!(m.read(15).unwrap(), 0);
    }

    #[test]
    fn write_then_read() {
        let mut m = Memory::new(16).unwrap();
        m.write(3, u64::MAX).unwrap();
        m.write(4, 42).unwrap();
        assert_eq!(m.read(3).unwrap(), u64::MAX);
        assert_eq!(m.read(4).unwrap(), 42);
        assert_eq!(m.read(2).unwrap(), 0);
    }

    #[test]
    fn byte_access_is_little_endian() {
        let mut m = Memory::new(4).unwrap();
        m.write(0, 0x0807_0605_0403_0201).unwrap();
        assert_eq!(m.load(0, 1).unwrap(), 0x01);
        assert_eq!(m.load(1, 2).unwrap(), 0x0302);
        assert_eq!(m.load(3, 4).unwrap(), 0x0706_0504);
        assert_eq!(m.load(0, 8).unwrap(), 0x0807_0605_0403_0201);
        m.store(9, 2, 0xAABB_CCDD).unwrap();
        assert_eq!(m.read(1).unwrap(), 0xCCDD << 8);
        assert_eq!(m.load(9, 2).unwrap(), 0xCCDD);
    }

    #[test]
    fn byte_access_bounds() {
        let mut m = Memory::new(2).unwrap();
        assert_eq!(m.load(15, 1).unwrap(), 0);
        assert_eq!(m.load(9, 8), Err(VmError::BadAddress(9)));
        assert_eq!(m.store(16, 1, 1), Err(VmError::BadAddress(16)));
        assert_eq!(m.load(u64::MAX, 4), Err(VmError::BadAddress(u64::MAX)));
    }

    #[test]
    fn out_of_bounds() {
        let mut m = Memory::new(16).unwrap();
        assert_eq!(m.read(16), Err(VmError::BadAddress(16)));
        assert_eq!(m.write(u64::MAX, 1), Err(VmError::BadAddress(u64::MAX)));
    }

    #[test]
    fn zero_size_rejected() {
        assert!(matches!(Memory::new(0), Err(VmError::Memory(_))));
    }

    #[test]
    fn default_size_is_lazy_and_usable() {
        let mut m = Memory::new(DEFAULT_CELLS).unwrap();
        assert_eq!(m.len(), 1 << 27);
        let last = (DEFAULT_CELLS - 1) as u64;
        m.write(last, 7).unwrap();
        assert_eq!(m.read(last).unwrap(), 7);
    }
}
