//! Code d'une VM (`Vec<Instr>` en apparence). Sous Linux, dans une région projetée qui se partage en
//! copie à l'écriture avec les copies de la VM (multicœur, étape 1 : #226), comme sa mémoire
//! (`memory::cow`) : une VM copiée ne recopie pas les centaines de milliers d'instructions du
//! runtime (≈ 8 Mo), seules les pages qu'elle remplace (`CODE_PATCH`) ou ajoute deviennent privées.
//! Ailleurs, un `Vec`.

use crate::sys::prelude::*;

use crate::instr::Instr;
use core::ops::{Deref, DerefMut};

#[cfg(all(feature = "native", target_os = "linux"))]
pub struct CodeBuf {
    /// Région réservée (sans engager la mémoire) : `cap` instructions.
    map: memmap2::MmapMut,
    len: usize,
    cap: usize,
    cow: Option<alloc::sync::Arc<crate::memory::cow::Base>>,
}

#[cfg(all(feature = "native", target_os = "linux"))]
mod imp {
    use super::*;
    use crate::memory::cow;

    const SIZE: usize = core::mem::size_of::<Instr>();
    /// Réservation de départ : 16 M instructions (384 Mo d'adresses, rien d'engagé).
    const RESERVE: usize = 16 << 20;

    impl CodeBuf {
        pub fn new() -> CodeBuf {
            Self::with_capacity(RESERVE)
        }

        fn with_capacity(cap: usize) -> CodeBuf {
            let map = cow::anon(cap * SIZE).expect("réservation du code de la VM");
            CodeBuf {
                map,
                len: 0,
                cap,
                cow: None,
            }
        }

        pub fn len(&self) -> usize {
            self.len
        }

        pub fn is_empty(&self) -> bool {
            self.len == 0
        }

        fn ptr(&self) -> *const Instr {
            self.map.as_ptr().cast()
        }

        /// Place pour `n` instructions de plus : au-delà de la réservation, une région deux fois plus
        /// grande (la base partagée est perdue : la copie est privée).
        fn reserve(&mut self, n: usize) {
            let need = self.len.checked_add(n).expect("code de la VM trop grand");
            if need <= self.cap {
                return;
            }
            let mut b = Self::with_capacity(need.max(self.cap * 2));
            // SAFETY : len instructions valides, régions distinctes ; copie d'octets sans type.
            unsafe { core::ptr::copy_nonoverlapping(self.map.as_ptr(), b.map.as_mut_ptr(), self.len * SIZE) };
            b.len = self.len;
            *self = b;
        }

        pub fn push(&mut self, i: Instr) {
            self.reserve(1);
            // SAFETY : len < cap après reserve ; région alignée sur la page.
            unsafe { self.map.as_mut_ptr().cast::<Instr>().add(self.len).write(i) };
            self.len += 1;
        }

        pub fn extend<I: IntoIterator<Item = Instr>>(&mut self, it: I) {
            let it = it.into_iter();
            self.reserve(it.size_hint().0);
            for i in it {
                self.push(i);
            }
        }

        /// Copie pour une VM copiée : en copie à l'écriture si la base peut être posée, sinon une
        /// copie entière.
        pub fn fork(&mut self) -> CodeBuf {
            let (len, cap) = (self.len, self.cap);
            if len > 0
                && let Some((map, base)) = cow::copy(
                    &mut self.map,
                    &mut self.cow,
                    &mut None,
                    [0; 3],
                    len * SIZE,
                    cap * SIZE,
                    false,
                    false,
                )
            {
                return CodeBuf {
                    map,
                    len,
                    cap,
                    cow: Some(base),
                };
            }
            self.clone()
        }
    }

    impl Clone for CodeBuf {
        fn clone(&self) -> CodeBuf {
            let mut b = Self::with_capacity(self.cap);
            // SAFETY : comme reserve.
            unsafe { core::ptr::copy_nonoverlapping(self.map.as_ptr(), b.map.as_mut_ptr(), self.len * SIZE) };
            b.len = self.len;
            b
        }
    }

    impl Deref for CodeBuf {
        type Target = [Instr];
        #[inline]
        fn deref(&self) -> &[Instr] {
            // SAFETY : les len premières instructions ont été écrites par push (ou copiées d'une
            // région qui les tenait) ; région alignée, vivante tant que self.
            unsafe { core::slice::from_raw_parts(self.ptr(), self.len) }
        }
    }

    impl DerefMut for CodeBuf {
        #[inline]
        fn deref_mut(&mut self) -> &mut [Instr] {
            // SAFETY : comme deref, accès exclusif.
            unsafe { core::slice::from_raw_parts_mut(self.map.as_mut_ptr().cast(), self.len) }
        }
    }
}

/// Without an operating system (epic #81): in the host's demand-paged memory
/// (`sys::MemoryHooks`), shared in copy on write with the VM's copies like on Linux (each child
/// VM copied the runtime's 8 MB of code, and 86 children of `99-vmworld-nested` filled 1 GiB);
/// without the hooks, an ordinary heap block.
#[cfg(target_os = "none")]
pub struct CodeBuf {
    ptr: *mut Instr,
    len: usize,
    cap: usize,
    /// From the host's hooks (else from the heap, or nothing while `cap` is 0).
    hosted: bool,
}

// SAFETY: the buffer belongs to this value only (like a Vec); the host's copies share pages only
// in copy on write
#[cfg(target_os = "none")]
unsafe impl Send for CodeBuf {}
// SAFETY: shared reads of instructions, as for a Vec
#[cfg(target_os = "none")]
unsafe impl Sync for CodeBuf {}

#[cfg(target_os = "none")]
mod hosted {
    use super::*;

    const SIZE: usize = core::mem::size_of::<Instr>();
    /// Smallest buffer (instructions): the runtime's code fits, its added code then grows it.
    const FIRST: usize = 1 << 20;

    fn layout(cap: usize) -> core::alloc::Layout {
        core::alloc::Layout::from_size_align(cap * SIZE, 4096).expect("VM code too large")
    }

    impl CodeBuf {
        pub fn new() -> CodeBuf {
            CodeBuf {
                ptr: core::ptr::NonNull::dangling().as_ptr(),
                len: 0,
                cap: 0,
                hosted: false,
            }
        }

        fn with_capacity(cap: usize) -> CodeBuf {
            if let Some(h) = crate::sys::memory_hooks() {
                let p = (h.reserve)(cap * SIZE);
                assert!(!p.is_null(), "no memory for the VM's code");
                return CodeBuf {
                    ptr: p.cast(),
                    len: 0,
                    cap,
                    hosted: true,
                };
            }
            // SAFETY: a non-zero size
            let p = unsafe { alloc::alloc::alloc(layout(cap)) };
            assert!(!p.is_null(), "no memory for the VM's code");
            CodeBuf {
                ptr: p.cast(),
                len: 0,
                cap,
                hosted: false,
            }
        }

        pub fn len(&self) -> usize {
            self.len
        }

        pub fn is_empty(&self) -> bool {
            self.len == 0
        }

        /// Room for `n` more instructions: past the buffer, one twice as large.
        fn reserve(&mut self, n: usize) {
            let need = self.len.checked_add(n).expect("VM code too large");
            if need <= self.cap {
                return;
            }
            let mut b = Self::with_capacity(need.max(self.cap * 2).max(FIRST));
            // SAFETY: len valid instructions, distinct buffers
            unsafe { core::ptr::copy_nonoverlapping(self.ptr, b.ptr, self.len) };
            b.len = self.len;
            *self = b;
        }

        pub fn push(&mut self, i: Instr) {
            self.reserve(1);
            // SAFETY: len < cap after reserve
            unsafe { self.ptr.add(self.len).write(i) };
            self.len += 1;
        }

        pub fn extend<I: IntoIterator<Item = Instr>>(&mut self, it: I) {
            let it = it.into_iter();
            self.reserve(it.size_hint().0);
            for i in it {
                self.push(i);
            }
        }

        /// Copy for a copied VM: in copy on write in the host's memory, else a whole copy.
        pub fn fork(&mut self) -> CodeBuf {
            if self.hosted
                && self.len > 0
                && let Some(h) = crate::sys::memory_hooks()
            {
                let p = (h.copy)(self.ptr.cast(), self.cap * SIZE, self.len * SIZE);
                if !p.is_null() {
                    return CodeBuf {
                        ptr: p.cast(),
                        len: self.len,
                        cap: self.cap,
                        hosted: true,
                    };
                }
            }
            self.clone()
        }
    }

    impl Clone for CodeBuf {
        fn clone(&self) -> CodeBuf {
            if self.cap == 0 {
                return CodeBuf::new();
            }
            let mut b = Self::with_capacity(self.cap);
            // SAFETY: as in reserve
            unsafe { core::ptr::copy_nonoverlapping(self.ptr, b.ptr, self.len) };
            b.len = self.len;
            b
        }
    }

    impl Drop for CodeBuf {
        fn drop(&mut self) {
            if self.cap == 0 {
                return;
            }
            if self.hosted {
                if let Some(h) = crate::sys::memory_hooks() {
                    (h.release)(self.ptr.cast(), self.cap * SIZE);
                }
            } else {
                // SAFETY: allocated by with_capacity with this layout
                unsafe { alloc::alloc::dealloc(self.ptr.cast(), layout(self.cap)) };
            }
        }
    }

    impl Deref for CodeBuf {
        type Target = [Instr];
        #[inline]
        fn deref(&self) -> &[Instr] {
            // SAFETY: the first len instructions were written by push (or copied from a buffer
            // that held them)
            unsafe { core::slice::from_raw_parts(self.ptr, self.len) }
        }
    }

    impl DerefMut for CodeBuf {
        #[inline]
        fn deref_mut(&mut self) -> &mut [Instr] {
            // SAFETY: as deref, exclusive access
            unsafe { core::slice::from_raw_parts_mut(self.ptr, self.len) }
        }
    }
}

#[cfg(not(any(all(feature = "native", target_os = "linux"), target_os = "none")))]
#[derive(Clone)]
pub struct CodeBuf(Vec<Instr>);

#[cfg(not(any(all(feature = "native", target_os = "linux"), target_os = "none")))]
impl CodeBuf {
    pub fn new() -> CodeBuf {
        CodeBuf(Vec::new())
    }
    pub fn len(&self) -> usize {
        self.0.len()
    }
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
    pub fn push(&mut self, i: Instr) {
        self.0.push(i)
    }
    pub fn extend<I: IntoIterator<Item = Instr>>(&mut self, it: I) {
        self.0.extend(it)
    }
    pub fn fork(&mut self) -> CodeBuf {
        self.clone()
    }
}

#[cfg(not(any(all(feature = "native", target_os = "linux"), target_os = "none")))]
impl Deref for CodeBuf {
    type Target = [Instr];
    #[inline]
    fn deref(&self) -> &[Instr] {
        &self.0
    }
}

#[cfg(not(any(all(feature = "native", target_os = "linux"), target_os = "none")))]
impl DerefMut for CodeBuf {
    #[inline]
    fn deref_mut(&mut self) -> &mut [Instr] {
        &mut self.0
    }
}

impl Default for CodeBuf {
    fn default() -> CodeBuf {
        CodeBuf::new()
    }
}

impl From<Vec<Instr>> for CodeBuf {
    fn from(v: Vec<Instr>) -> CodeBuf {
        let mut b = CodeBuf::new();
        b.extend(v);
        b
    }
}

impl core::fmt::Debug for CodeBuf {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.debug_list().entries(self.iter()).finish()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::instr::Instr::*;

    #[test]
    fn push_extend_patch_and_fork() {
        let mut c = CodeBuf::from(vec![Push(1), Push(2), Add, Halt]);
        assert_eq!(&c[..], &[Push(1), Push(2), Add, Halt]);
        c.extend((0..10_000).map(Push));
        assert_eq!(c.len(), 10_004);
        let mut d = c.fork();
        let e = c.fork();
        d[0] = Push(7);
        c[1] = Push(9);
        d.push(Halt);
        assert_eq!((d[0], d[1], d.len()), (Push(7), Push(2), 10_005));
        assert_eq!((c[0], c[1], c.len()), (Push(1), Push(9), 10_004));
        assert_eq!((e[0], e[1], e[10_003]), (Push(1), Push(2), Push(9_999)));
        // copie après des changements de la source : ils y sont
        let f = c.fork();
        assert_eq!((f[1], f[10_003]), (Push(9), Push(9_999)));
        let g = d.fork();
        assert_eq!((g[0], g[10_004]), (Push(7), Halt));
    }
}

/// Valeurs dont la représentation tout à zéro est valide (et vaut la valeur par défaut).
///
/// # Safety
/// Un `T` dont tous les octets sont nuls doit être une valeur valide.
pub unsafe trait Zeroable: Copy {}
// SAFETY : entiers.
unsafe impl Zeroable for u32 {}
// SAFETY : entiers.
unsafe impl Zeroable for u64 {}

/// Table indexée par adresse d'instruction (tables du JIT : `vm::jit`), à zéro au départ, dans une
/// région anonyme réservée (multicœur, étape 1 : #226) : seules les pages écrites prennent de la
/// mémoire. Un `Vec` agrandi par `resize` écrivait toute la table (≈ 13 Mo par VM pour les trois
/// tables du JIT, à la première région compilée) ; et la mémoire de `calloc` ne reste pas
/// paresseuse une fois que glibc a relevé son seuil de `mmap`.
pub struct ZeroVec<T: Zeroable> {
    #[cfg(feature = "native")]
    map: Option<memmap2::MmapMut>,
    #[cfg(not(feature = "native"))]
    v: Vec<T>,
    len: usize,
    _t: core::marker::PhantomData<T>,
}

impl<T: Zeroable> Default for ZeroVec<T> {
    fn default() -> Self {
        ZeroVec {
            #[cfg(feature = "native")]
            map: None,
            #[cfg(not(feature = "native"))]
            v: Vec::new(),
            len: 0,
            _t: core::marker::PhantomData,
        }
    }
}

impl<T: Zeroable> ZeroVec<T> {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn len(&self) -> usize {
        self.len
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    /// Vide (la région est rendue).
    pub fn clear(&mut self) {
        *self = Self::default();
    }

    /// Au moins `n` cases (les nouvelles à zéro) ; ne raccourcit jamais.
    pub fn grow_to(&mut self, n: usize) {
        if n <= self.len {
            return;
        }
        #[cfg(feature = "native")]
        {
            let size = core::mem::size_of::<T>();
            let cap = self.map.as_ref().map_or(0, |m| m.len() / size);
            if n > cap {
                // réserve large : 2 × la demande (le code ajouté grandit par petites unités)
                let bytes = n.saturating_mul(2).max(4096).checked_mul(size).expect("table du JIT trop grande");
                let mut m = memmap2::MmapOptions::new()
                    .len(bytes)
                    .no_reserve_swap()
                    .map_anon()
                    .expect("réservation d'une table du JIT");
                if let Some(old) = &self.map {
                    m[..self.len * size].copy_from_slice(&old[..self.len * size]);
                }
                self.map = Some(m);
            }
        }
        #[cfg(not(feature = "native"))]
        {
            // SAFETY : T tout à zéro est valide (Zeroable).
            self.v.resize(n, unsafe { core::mem::zeroed() });
        }
        self.len = n;
    }

    pub fn as_ptr(&self) -> *const T {
        #[cfg(feature = "native")]
        {
            self.map
                .as_ref()
                .map_or(core::ptr::NonNull::dangling().as_ptr(), |m| m.as_ptr().cast())
        }
        #[cfg(not(feature = "native"))]
        {
            self.v.as_ptr()
        }
    }
}

impl<T: Zeroable> Deref for ZeroVec<T> {
    type Target = [T];
    #[inline]
    fn deref(&self) -> &[T] {
        // SAFETY : len cases dans la région (alignée sur la page), à zéro ou écrites (Zeroable).
        unsafe { core::slice::from_raw_parts(self.as_ptr(), self.len) }
    }
}

impl<T: Zeroable> DerefMut for ZeroVec<T> {
    #[inline]
    fn deref_mut(&mut self) -> &mut [T] {
        // SAFETY : comme deref, accès exclusif.
        unsafe { core::slice::from_raw_parts_mut(self.as_ptr().cast_mut(), self.len) }
    }
}

#[cfg(test)]
mod zero_tests {
    use super::ZeroVec;

    #[test]
    fn zerovec_grows_keeps_and_clears() {
        let mut z: ZeroVec<u64> = ZeroVec::new();
        assert!(z.is_empty() && z.as_ptr() == core::ptr::NonNull::dangling().as_ptr());
        z.grow_to(10);
        z[3] = 7;
        z.grow_to(1 << 20);
        assert_eq!((z[3], z[9], z[(1 << 20) - 1], z.len()), (7, 0, 0, 1 << 20));
        z.grow_to(5);
        assert_eq!(z.len(), 1 << 20);
        z.clear();
        assert_eq!(z.len(), 0);
    }
}
