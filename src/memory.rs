#[cfg(feature = "native")]
use memmap2::MmapMut;
#[cfg(not(feature = "native"))]
/// Sans la feature `native` (wasm32) : un tableau d'octets ordinaire.
type MmapMut = Vec<u8>;

use crate::error::VmError;

/// Taille par défaut : 1 Go de cellules u64.
pub const DEFAULT_CELLS: usize = (1 << 30) / 8;

/// Mémoire linéaire de cellules `u64` (little-endian), mmap anonyme (pages allouées paresseusement,
/// initialisées à 0). Les cellules sont adressées par index (pile) ; `load`/`store` accèdent à des
/// octets (adresses en octets, sans contrainte d'alignement).
pub struct Memory {
    map: MmapMut,
    cells: usize,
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
        let map = vec![0u8; bytes];
        Ok(Memory { map, cells })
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
        let bytes: [u8; 8] = self.map[i * 8..i * 8 + 8].try_into().unwrap();
        Ok(u64::from_le_bytes(bytes))
    }

    pub fn write(&mut self, addr: u64, value: u64) -> Result<(), VmError> {
        let i = self.index(addr)?;
        self.map[i * 8..i * 8 + 8].copy_from_slice(&value.to_le_bytes());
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
        let (pa, pb) = (a.div_ceil(page) * page, b / page * page);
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
