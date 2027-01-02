//! JIT des instructions de la VM (Cranelift). Une **région** = les instructions atteintes depuis une
//! entrée chaude (cible d'appel, tête de boucle) sans suivre les appels ; elle est compilée en une
//! fonction native à plusieurs entrées (une par début de bloc : `block` en argument, table de
//! sauts). Le code natif fait exactement ce que ferait l'interpréteur :
//! - une valeur empilée reste dans un registre tant que le bloc ne sort pas : elle n'est écrite dans
//!   la mémoire de la VM qu'avant une sortie (chemin froid de chaque garde), un saut, une aide, un
//!   appel (`sp`, `fp` dans des variables) ; une valeur dépilée avant n'y est jamais écrite (la
//!   mémoire au-dessus de `sp` n'est pas observable). Un `Load`/`Store` qui atteindrait une cellule
//!   gardée en registre rend la main à l'interpréteur, et la garde de profondeur de chaque bloc
//!   assure qu'un `LoadLocal`/`StoreLocal` n'en atteint aucune (les locaux Lisp sont réservés sous
//!   la pile des opérandes, à l'entrée des fonctions) ;
//! - le compte des instructions reste exact : à l'entrée d'un bloc de `n` instructions, si
//!   `countdown <= n` la main revient à l'interpréteur (fin de tranche, interruption à livrer à
//!   l'intérieur du bloc), sinon `countdown -= n` ;
//! - the countdown, stack depth and stack room of the blocks reached by forward jumps are checked by
//!   the entry of their source block (`Gen::plan_checks`, #759): once per iteration of a loop;
//! - toute garde qui échoue (débordement, division par zéro, adresse, pile, cible invalide) et
//!   toute instruction non compilée (appels système, terminal, interruptions…) rendent la main à
//!   l'interpréteur **avant** l'instruction, état exact : il l'exécute lui-même (même erreur, même
//!   effet) ;
//! - `Call`, `Ret` et `CallIndirect` passent par le trampoline (`Vm::run`) : pas de récursion
//!   native, la profondeur des appels reste celle de la pile de la VM.
//!
//! Seul `Vm::run` utilise le JIT (`Vm::step` reste l'interpréteur : débogueur, trace, profileur).
//! Tout changement du code (`CODE_APPEND`, `CODE_PATCH`, image) jette le code natif.

use super::Vm;
use crate::instr::Instr;
use crate::sys::prelude::*;
use crate::sys::{HashMap, Mutex, OnceLock};
use alloc::collections::{BTreeMap, BTreeSet, VecDeque};
use alloc::sync::Arc;
use core::sync::atomic::{AtomicU64, Ordering};
use cranelift_codegen::ir::condcodes::{FloatCC, IntCC};
use cranelift_codegen::ir::{AbiParam, Block, InstBuilder, JumpTableData, MemFlags, Type, Value, types};
use cranelift_codegen::settings::{self, Configurable};
use cranelift_frontend::{FunctionBuilder, FunctionBuilderContext, Variable};
#[cfg(feature = "native")]
use cranelift_jit::{JITBuilder, JITModule};
#[cfg(feature = "native")]
use cranelift_module::{Linkage, Module, default_libcall_names};
#[cfg(feature = "native")]
use std::sync::mpsc;

// the machine code kept from one run to the next: entries and lookup without `std` (bytes in
// memory, the bare-metal kernel's), files with an operating system (`st`)
#[path = "nativecache.rs"]
mod cache;
use cache::{disk_add, disk_lookup, disk_open};
pub use cache::{native_memory_key, native_memory_open, native_memory_take};
#[cfg(feature = "native")]
#[path = "jitdisk.rs"]
mod disk;
#[cfg(feature = "native")]
pub use disk::{cache_dir_prepare, cache_file_trusted, cache_file_write, native_cache_open, native_cache_save, native_shipped_open};

/// Debugging line on standard error (the host's log without an operating system).
macro_rules! jit_log {
    ($($t:tt)*) => { crate::sys::log(&format!($($t)*)) };
}

/// Taille d'une région (instructions parcourues) : au-delà, les cibles non encore vues sont des
/// sorties vers le trampoline (la suite sera compilée à part si elle devient chaude).
const MAX_REGION: usize = 2_000;
/// Entrées (appels, sauts arrière) interprétées avant la compilation d'une région.
pub const DEFAULT_THRESHOLD: u32 = 1000;

/// État partagé avec le code natif.
#[repr(C)]
pub struct JitCtx {
    pub mem: *mut u8,
    /// Taille de la mémoire en cellules.
    pub mem_len: u64,
    pub sp: u64,
    pub fp: u64,
    pub ip: u64,
    pub countdown: u64,
    /// `fp` du cadre d'interruption en cours (`u64::MAX` si aucun) : son `Ret` passe par
    /// l'interpréteur (IF rétabli, valeurs jetées).
    pub irq_fp: u64,
    /// Table des entrées natives (une par instruction : `NativeEntry`), sa taille, et la
    /// profondeur des appels natifs en cours (au-delà de `MAX_DEPTH` : trampoline).
    pub table: *const NativeEntry,
    pub table_len: u64,
    pub depth: u64,
    /// La VM (pour `jit_step` : une instruction non compilée exécutée par l'interpréteur sans
    /// quitter le code natif).
    pub vm: *mut Vm,
    pub step_fn: usize,
    /// Taille du code (borne de `CallIndirect` : le code natif ne dépend pas de la taille du code,
    /// une région se partage entre programmes qui ne diffèrent qu'ailleurs).
    pub code_len: u64,
    /// `jit_sti_cli` : la paire `Sti; Cli` sans effet (rien à livrer) faite sans l'interpréteur.
    pub sti_cli_fn: usize,
    /// `jit_bulk` : `MemCopy` ou `MemFill` courte faite sans l'interpréteur.
    pub bulk_fn: usize,
    /// `jit_irq_wanted` : `IrqWanted` faite sans l'interpréteur.
    pub irq_wanted_fn: usize,
    /// Words of the interrupt poll of the VM, read in line (#761).
    pub(crate) irq: *const super::IrqWords,
}

/// Entrée native d'une adresse : fonction (0 = aucune), numéro de bloc, et base de son unité de
/// code ajouté (régions relogeables : voir `Jit::units`).
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct NativeEntry {
    pub f: usize,
    pub block: u64,
    pub base: u64,
}

// SAFETY : trois entiers ; tout à zéro = `NativeEntry::default()` (pas d'entrée).
unsafe impl crate::codebuf::Zeroable for NativeEntry {}

/// Entrée native d'une adresse (`Jit::entries`) : `(f + 1) << 32 | bloc`, 0 = aucune.
fn pack_entry(f: u32, i: u32) -> u64 {
    ((f as u64 + 1) << 32) | i as u64
}
fn unpack_entry(e: u64) -> Option<(u32, u32)> {
    (e != 0).then(|| (((e >> 32) - 1) as u32, e as u32))
}

/// Appels natifs imbriqués au plus (la pile Rust) ; au-delà, l'appel passe par le trampoline.
const MAX_DEPTH: i64 = 200;

const OFF_MEM: i32 = 0;
const OFF_LEN: i32 = 8;
const OFF_SP: i32 = 16;
const OFF_FP: i32 = 24;
const OFF_IP: i32 = 32;
const OFF_COUNTDOWN: i32 = 40;
const OFF_IRQ: i32 = 48;
const OFF_TABLE: i32 = 56;
const OFF_TABLE_LEN: i32 = 64;
const OFF_DEPTH: i32 = 72;
const OFF_STEP: i32 = 88;
const OFF_CODE_LEN: i32 = 96;
const OFF_STI_CLI: i32 = 104;
const OFF_BULK: i32 = 112;
const OFF_IRQ_WANTED: i32 = 120;
const OFF_IRQ_WORDS: i32 = 128;
// `IrqWords`, read in line by `IrqWanted` (#761). Native code reads only `repr(C)` structs: the cache
// shipped with the bare-metal kernel is made by a host build, and `Vm` has not the same layout in both
// (checked by `native_code_reads_only_structs_of_fixed_layout`, tests/jit.rs)
const OFF_IRQ_PENDING: i32 = 0;
const OFF_IRQ_HANDLED: i32 = 8;
const OFF_IRQ_KEY: i32 = 16;
// disposition de `JitCtx` vue par le code produit
const _: () = {
    use super::IrqWords;
    use core::mem::offset_of;
    assert!(offset_of!(JitCtx, mem) == OFF_MEM as usize);
    assert!(offset_of!(JitCtx, mem_len) == OFF_LEN as usize);
    assert!(offset_of!(JitCtx, sp) == OFF_SP as usize);
    assert!(offset_of!(JitCtx, fp) == OFF_FP as usize);
    assert!(offset_of!(JitCtx, ip) == OFF_IP as usize);
    assert!(offset_of!(JitCtx, countdown) == OFF_COUNTDOWN as usize);
    assert!(offset_of!(JitCtx, irq_fp) == OFF_IRQ as usize);
    assert!(offset_of!(JitCtx, irq_wanted_fn) == OFF_IRQ_WANTED as usize);
    assert!(offset_of!(JitCtx, table) == OFF_TABLE as usize);
    assert!(offset_of!(JitCtx, table_len) == OFF_TABLE_LEN as usize);
    assert!(offset_of!(JitCtx, depth) == OFF_DEPTH as usize);
    assert!(offset_of!(JitCtx, vm) == 80);
    assert!(offset_of!(JitCtx, irq) == OFF_IRQ_WORDS as usize);
    assert!(offset_of!(IrqWords, pending) == OFF_IRQ_PENDING as usize);
    assert!(offset_of!(IrqWords, handled) == OFF_IRQ_HANDLED as usize);
    assert!(offset_of!(IrqWords, key) == OFF_IRQ_KEY as usize);
    assert!(offset_of!(JitCtx, step_fn) == OFF_STEP as usize);
    assert!(offset_of!(JitCtx, code_len) == OFF_CODE_LEN as usize);
    assert!(core::mem::size_of::<NativeEntry>() == 24);
};

/// Le code natif rend la main : l'interpréteur exécute l'instruction à `ip`.
pub const EXIT_INTERP: u64 = 0;
/// Le code natif rend la main : continuer à `ip` (entrée native ou interpréteur).
pub const EXIT_DISPATCH: u64 = 1;
/// L'instruction exécutée par `jit_step` a arrêté la VM (`Halt` ou erreur : `Vm::jit_stop`).
pub const EXIT_STOP: u64 = 2;
/// L'instruction exécutée par `jit_step` a fini la tranche ou garé la VM (`Vm::run_slice`) :
/// remonte jusqu'à `run_jit`, état exact.
pub const EXIT_YIELD: u64 = 3;

/// Exécute l'instruction à `ctx.ip` par l'interpréteur (`Vm::step`) : compte, livraison des
/// interruptions, erreurs exactement les siens. Rend `EXIT_DISPATCH` (continuer à `ctx.ip`) ou
/// `EXIT_STOP` (résultat dans `Vm::jit_stop`).
///
/// # Safety
/// `ctx.vm` désigne la VM qui exécute ce code natif (`run_jit` ne s'en sert pas pendant l'appel).
/// Fenêtre d'interruption `Sti; Cli` (la boucle de l'interpréteur Smalltalk en ouvre une après
/// chaque gestionnaire lent) : 1 si elle n'aurait aucun effet que le compte des deux instructions
/// (rien à livrer, voir `Vm::sti_cli_quiet`), le code natif ôte alors 2 au compte à rebours et
/// continue après ; 0 sinon (chemin ordinaire, `jit_step`). `countdown` : celui du code natif.
///
/// # Safety
/// Comme `jit_step`.
unsafe extern "C" fn jit_sti_cli(ctx: *mut JitCtx, countdown: u64) -> u64 {
    // SAFETY: voir `jit_step`.
    let ctx = unsafe { &*ctx };
    let vm = unsafe { &*ctx.vm };
    u64::from(vm.sti_cli_quiet(countdown))
}

/// `IrqWanted` depuis le code natif : 1 si une interruption attend (`Vm::irq_wanted`, qui sonde aussi
/// la touche d'interruption), 0 sinon ; ni la pile ni le compte à rebours n'y entrent.
///
/// # Safety
/// Comme `jit_step`.
unsafe extern "C" fn jit_irq_wanted(ctx: *mut JitCtx) -> u64 {
    // SAFETY: voir `jit_step`.
    let ctx = unsafe { &mut *ctx };
    let vm = unsafe { &mut *ctx.vm };
    u64::from(vm.irq_wanted())
}

/// `MemCopy` (`fill` = 0) ou `MemFill` (1) depuis le code natif : 1 si elle est faite sans
/// l'interpréteur (`Vm::bulk_quiet` : courte, valide, pas de chemin lent sur elle ; `ctx.sp` à jour),
/// 0 sinon (rien de changé : chemin ordinaire, `jit_step`, mêmes erreurs). `countdown` : celui du
/// code natif.
///
/// # Safety
/// Comme `jit_step`.
unsafe extern "C" fn jit_bulk(ctx: *mut JitCtx, fill: u64, countdown: u64) -> u64 {
    // SAFETY: voir `jit_step`.
    let ctx = unsafe { &mut *ctx };
    let vm = unsafe { &mut *ctx.vm };
    vm.sp = ctx.sp;
    vm.fp = ctx.fp;
    if vm.bulk_quiet(fill != 0, countdown) {
        ctx.sp = vm.sp;
        1
    } else {
        0
    }
}

unsafe extern "C" fn jit_step(ctx: *mut JitCtx) -> u64 {
    // SAFETY: voir ci-dessus ; `ctx` vient de `run_jit`.
    let ctx = unsafe { &mut *ctx };
    let vm = unsafe { &mut *ctx.vm };
    vm.sp = ctx.sp;
    vm.fp = ctx.fp;
    vm.ip = ctx.ip;
    vm.countdown = ctx.countdown;
    let r = vm.step();
    ctx.sp = vm.sp;
    ctx.fp = vm.fp;
    ctx.ip = vm.ip;
    ctx.countdown = vm.countdown;
    ctx.irq_fp = vm.irq_fps.last().copied().unwrap_or(u64::MAX);
    if let Some(j) = &mut vm.jit {
        j.stats.helper_steps += 1;
    }
    match r {
        Ok(super::Status::Running) => EXIT_DISPATCH,
        Ok(super::Status::Yielded | super::Status::Parked) => EXIT_YIELD,
        Ok(super::Status::Halted) => {
            vm.jit_stop = Some(Ok(()));
            EXIT_STOP
        }
        Err(e) => {
            vm.jit_stop = Some(Err(e));
            EXIT_STOP
        }
    }
}

/// Instructions non compilées exécutées sans quitter le code natif (`jit_step`) : toutes sauf
/// `Sys`, qui peut changer le code (le code natif ne doit pas être libéré pendant qu'il tourne).
fn by_helper(i: &Instr) -> bool {
    !matches!(i, Instr::Sys)
}

/// (contexte, numéro du bloc d'entrée, base de l'unité de code ajouté de la région, 0 sinon).
type NativeFn = unsafe extern "C" fn(*mut JitCtx, u64, u64) -> u64;

/// Statistiques (tests, `--jit-stats`).
#[derive(Debug, Default, Clone)]
pub struct JitStats {
    pub regions: u64,
    pub compiled_instructions: u64,
    pub failed: u64,
    pub native_calls: u64,
    pub flushes: u64,
    /// Temps passé à compiler (µs), plus grande région (instructions).
    pub compile_us: u64,
    pub largest: u64,
    /// Instructions exécutées par l'interpréteur dans la boucle du JIT, et pourquoi (par
    /// instruction rendue : son mnémonique).
    pub interp_steps: u64,
    /// Instructions non compilées exécutées par l'interpréteur depuis le code natif.
    pub helper_steps: u64,
    /// Régions reprises du cache du processus (même code, déjà compilé pour une autre VM).
    pub cached: u64,
    /// Dont régions d'une unité de code ajouté (relogeables : compilées pour une autre adresse).
    pub relocated: u64,
    /// Régions reprises du fichier du code machine (`native_cache_open`), et le temps passé à les
    /// installer (µs, compris dans `compile_us`).
    pub disk: u64,
    pub disk_us: u64,
    pub exits: BTreeMap<String, u64>,
}

/// Service de compilation du processus : quelques fils (`vm-jit-N`, au plus `MAX_WORKERS`) pour
/// toutes les VM, et un cache des régions compilées partagé entre les VM qui exécutent le même code
/// (le code natif ne dépend que des instructions ; instantanés internés : `intern`). Un module
/// Cranelift par région, compté : libéré quand plus aucune VM ne s'en sert et qu'il est sorti des
/// `KEEP_IDLE` derniers modules inutilisés.
struct Shared {
    modules: HashMap<u64, Compiled>,
    /// (hachage du code, racine) -> régions déjà compilées (instantané comparé par adresse).
    cache: HashMap<(u64, u64), Vec<u64>>,
    /// Modules sans utilisateur, du plus ancien au plus récent.
    idle: VecDeque<u64>,
    next_id: u64,
}

struct Compiled {
    module: CodeModule,
    /// Signature de la région (`region_sig`) : vérifiée en entier quand la clé correspond.
    sig: Arc<Vec<u64>>,
    key: (u64, u64),
    f: usize,
    refs: u64,
}

/// Modules inutilisés gardés pour les VM suivantes.
const KEEP_IDLE: usize = 500;
/// Entrées après lesquelles le cache est sondé (une région déjà compilée par une autre VM sert
/// tout de suite ; la compilation elle-même attend le seuil).
const PROBE_AT: u32 = 2;
/// Fils de compilation au plus.
const MAX_WORKERS: usize = 8;

/// Région compilée rendue à une VM : sa génération, racine, module (`id`, à rendre), fonction,
/// débuts de blocs (adresse, numéro, taille).
struct Done {
    gen_id: u64,
    root: u64,
    /// base de la région (début de son unité de code ajouté, 0 : adresses absolues)
    base: u64,
    id: Option<u64>,
    f: Option<usize>,
    blocks: Vec<(u64, u32, u64)>,
    compile_us: u64,
    cached: bool,
    /// Reprise du fichier du code machine.
    from_disk: bool,
    /// Sonde sans région en cache (pas un échec).
    probe_miss: bool,
}

enum Req {
    /// `probe` : seulement si la région est déjà dans le cache (sinon rien, réponse vide).
    Compile {
        gen_id: u64,
        code: CodeView,
        root: u64,
        /// unité de code ajouté qui contient `root` ([début, fin)), (0, 0) sinon
        unit: (u64, u64),
        limit: usize,
        probe: bool,
        reply: mpsc::Sender<Done>,
        /// résultats envoyés et pas encore reçus (augmenté après l'envoi) : voir `Jit::poll`
        ready: Arc<AtomicU64>,
    },
    Release(Vec<u64>),
}

fn shared() -> &'static Mutex<Shared> {
    static S: OnceLock<Mutex<Shared>> = OnceLock::new();
    S.get_or_init(|| {
        Mutex::new(Shared {
            modules: HashMap::new(),
            cache: HashMap::new(),
            idle: VecDeque::new(),
            next_id: 0,
        })
    })
}

#[cfg(feature = "native")]
fn service() -> Option<&'static Mutex<mpsc::Sender<Req>>> {
    static SVC: OnceLock<Option<Mutex<mpsc::Sender<Req>>>> = OnceLock::new();
    SVC.get_or_init(|| {
        new_module()?;
        let (tx, rx) = mpsc::channel::<Req>();
        let rx = Arc::new(Mutex::new(rx));
        let n = std::thread::available_parallelism().map_or(1, |n| n.get()).clamp(1, MAX_WORKERS);
        let mut started = 0;
        for k in 0..n {
            let rx = rx.clone();
            let ok = std::thread::Builder::new()
                .name(format!("vm-jit-{k}"))
                .spawn(move || {
                    let mut fctx = FunctionBuilderContext::new();
                    loop {
                        let r = match rx.lock() {
                            Ok(q) => q.recv(),
                            Err(_) => break,
                        };
                        match r {
                            Ok(Req::Compile {
                                gen_id,
                                code,
                                root,
                                unit,
                                limit,
                                probe,
                                reply,
                                ready,
                            }) => {
                                if reply
                                    .send(compile_region(&mut fctx, gen_id, code, root, unit, limit, probe))
                                    .is_ok()
                                {
                                    ready.fetch_add(1, Ordering::Release);
                                }
                            }
                            Ok(Req::Release(ids)) => release(&ids),
                            Err(_) => break,
                        }
                    }
                })
                .is_ok();
            if ok {
                started += 1;
            }
        }
        (started > 0).then(|| Mutex::new(tx))
    })
    .as_ref()
}

#[cfg(feature = "native")]
fn send(r: Req) -> bool {
    service().is_some_and(|m| m.lock().map(|tx| tx.send(r).is_ok()).unwrap_or(false))
}

/// Without an operating system there is no thread: a request is served at once in the VM's own
/// thread, its result queued for the VM like a worker's (`Jit::poll`).
#[cfg(not(feature = "native"))]
fn service() -> Option<()> {
    exec_memory().map(|_| ())
}
#[cfg(not(feature = "native"))]
fn send(r: Req) -> bool {
    match r {
        Req::Compile {
            gen_id,
            code,
            root,
            unit,
            limit,
            probe,
            reply,
            ready,
        } => {
            let mut fctx = FunctionBuilderContext::new();
            if reply
                .send(compile_region(&mut fctx, gen_id, code, root, unit, limit, probe))
                .is_ok()
            {
                ready.fetch_add(1, Ordering::Release);
            }
        }
        Req::Release(ids) => release(&ids),
    }
    true
}

/// The channels of `std::sync::mpsc` that the JIT uses, for one thread.
#[cfg(not(feature = "native"))]
mod mpsc {
    use super::*;
    pub struct Sender<T>(Arc<Mutex<VecDeque<T>>>);
    pub struct Receiver<T>(Arc<Mutex<VecDeque<T>>>);
    impl<T> Clone for Sender<T> {
        fn clone(&self) -> Self {
            Sender(self.0.clone())
        }
    }
    pub fn channel<T>() -> (Sender<T>, Receiver<T>) {
        let q = Arc::new(Mutex::new(VecDeque::new()));
        (Sender(q.clone()), Receiver(q))
    }
    impl<T> Sender<T> {
        pub fn send(&self, v: T) -> Result<(), T> {
            self.0.lock().unwrap_or_else(|e| e.into_inner()).push_back(v);
            Ok(())
        }
    }
    impl<T> Receiver<T> {
        pub fn recv(&self) -> Result<T, ()> {
            self.try_recv()
        }
        pub fn try_recv(&self) -> Result<T, ()> {
            self.0.lock().unwrap_or_else(|e| e.into_inner()).pop_front().ok_or(())
        }
    }
}

/// Hasher of the process's caches, with fixed keys: `DefaultHasher::new` with an operating system,
/// the SipHash of `core` (deprecated for its speed, which matters little here) without.
#[cfg(feature = "native")]
fn new_hasher() -> std::collections::hash_map::DefaultHasher {
    std::collections::hash_map::DefaultHasher::new()
}
#[cfg(not(feature = "native"))]
#[allow(deprecated)]
fn new_hasher() -> core::hash::SipHasher {
    core::hash::SipHasher::new()
}

/// Taille des morceaux de `CodeView`.
const CHUNK: usize = 4096;

/// Instantané du code vu par les fils de compilation : morceaux partagés (`Arc`) entre les VM d'un
/// même programme et entre deux versions du code d'une VM qui n'a fait qu'ajouter du code (seul le
/// dernier morceau et le nouveau code sont copiés : un instantané complet coûtait O(code) à chaque
/// méthode Smalltalk compilée).
#[derive(Clone)]
pub struct CodeView {
    chunks: Vec<Arc<[Instr]>>,
    len: usize,
}

impl CodeView {
    /// `prev` : instantané d'une version dont le code actuel ne diffère que par un ajout.
    fn build(code: &[Instr], prev: Option<&CodeView>) -> CodeView {
        let keep = prev.map_or(0, |p| (p.len / CHUNK).min(code.len() / CHUNK));
        let mut chunks: Vec<Arc<[Instr]>> = prev.map_or(Vec::new(), |p| p.chunks[..keep].to_vec());
        for c in code[keep * CHUNK..].chunks(CHUNK) {
            chunks.push(if c.len() == CHUNK { intern_chunk(c) } else { Arc::from(c) });
        }
        CodeView { chunks, len: code.len() }
    }
    pub fn len(&self) -> usize {
        self.len
    }
    pub fn is_empty(&self) -> bool {
        self.len == 0
    }
}

impl core::ops::Index<usize> for CodeView {
    type Output = Instr;
    #[inline]
    fn index(&self, i: usize) -> &Instr {
        &self.chunks[i / CHUNK][i % CHUNK]
    }
}

/// Un seul `Arc` par contenu de morceau dans le processus (les VM d'un même programme partagent
/// leur code).
fn intern_chunk(c: &[Instr]) -> Arc<[Instr]> {
    /// hachage d'un morceau → morceaux vivants de ce contenu
    type Interned = Mutex<HashMap<u64, Vec<alloc::sync::Weak<[Instr]>>>>;
    static T: OnceLock<Interned> = OnceLock::new();
    let h = {
        use core::hash::{Hash, Hasher};
        let mut h = new_hasher();
        for i in c {
            i.encode().hash(&mut h);
        }
        h.finish()
    };
    let t = T.get_or_init(|| Mutex::new(HashMap::new()));
    let mut t = t.lock().unwrap_or_else(|e| e.into_inner());
    let v = t.entry(h).or_default();
    v.retain(|w| w.strong_count() > 0);
    for w in v.iter() {
        if let Some(a) = w.upgrade()
            && &*a == c
        {
            return a;
        }
    }
    let a: Arc<[Instr]> = Arc::from(c);
    v.push(Arc::downgrade(&a));
    a
}

/// Ce dont dépend le code natif d'une région : ses blocs (début, taille, suite), leurs instructions
/// (encodées) et, pour chaque cible statique, si elle tombe dans le code (le reste du code n'y
/// entre pas : deux programmes qui ne diffèrent qu'ailleurs partagent la région).
/// Adresses d'une unité de code ajouté : relatives à son début (marquées), les autres telles quelles.
const REL: u64 = 1 << 62;
fn canon(unit: (u64, u64), x: u64) -> u64 {
    if x >= unit.0 && x < unit.1 { (x - unit.0) | REL } else { x }
}

fn region_sig(code: &CodeView, region: &Region, unit: (u64, u64)) -> Vec<u64> {
    let n = code.len() as u64;
    let c = |x: u64| canon(unit, x);
    let mut v = Vec::new();
    for b in &region.blocks {
        v.push(c(b.start));
        v.push(b.len);
        v.push(b.fallthrough.map_or(u64::MAX, c));
        let end = (b.start + b.len + 1).min(n);
        for ip in b.start..end {
            let i = code[ip as usize];
            let t = match i {
                Instr::Jump(t) | Instr::JmpIfTrue(t) | Instr::JmpIfFalse(t) => Some(t),
                Instr::Call { addr, .. } => Some(addr),
                _ => None,
            };
            let mut e = i.encode();
            if t.is_some() {
                e[1] = c(e[1]);
            }
            v.extend_from_slice(&e);
            if let Some(t) = t {
                v.push(u64::from(t < n));
            }
            v.push(u64::from(ip + 1 < n));
        }
    }
    v
}

/// Hash of a region's instructions, part of its key: the same on every target (`core`'s SipHash
/// with fixed keys), so that a cache made on a host serves the bare-metal system (#585).
fn sig_hash(sig: &[u64]) -> u64 {
    use core::hash::{Hash, Hasher};
    #[allow(deprecated)]
    let mut h = core::hash::SipHasher::new();
    sig.hash(&mut h);
    h.finish()
}

fn compile_region(
    fctx: &mut FunctionBuilderContext,
    gen_id: u64,
    code: CodeView,
    root: u64,
    unit: (u64, u64),
    limit: usize,
    probe: bool,
) -> Done {
    let t0 = crate::sys::Instant::now();
    let mut done = Done {
        gen_id,
        root,
        base: unit.0,
        id: None,
        f: None,
        blocks: Vec::new(),
        compile_us: 0,
        cached: false,
        from_disk: false,
        probe_miss: false,
    };
    let Some(region) = Region::discover(&code, root, limit) else {
        return done;
    };
    if region.blocks.is_empty() {
        return done;
    }
    let blocks: Vec<_> = region.blocks.iter().enumerate().map(|(i, b)| (b.start, i as u32, b.len)).collect();
    done.blocks = blocks;
    let sig = region_sig(&code, &region, unit);
    let key = (sig_hash(&sig), canon(unit, root));
    let nocache = crate::sys::env_set("VM_JIT_NOCACHE");
    {
        let mut st = shared().lock().unwrap_or_else(|e| e.into_inner());
        let hit = st
            .cache
            .get(&key)
            .filter(|_| !nocache)
            .and_then(|ids| ids.iter().copied().find(|id| st.modules.get(id).is_some_and(|m| *m.sig == sig)));
        if let Some(id) = hit {
            let m = st.modules.get_mut(&id).unwrap();
            m.refs += 1;
            done.id = Some(id);
            done.f = Some(m.f);
            done.cached = true;
            if m.refs == 1 {
                st.idle.retain(|&x| x != id);
            }
            return done;
        }
    }
    // code machine gardé sur disque par un lancement précédent (même région, instructions comparées) :
    // installé sans compiler, aussi pour une sonde (la région sert dès PROBE_AT entrées)
    if let Some((bytes, align)) = disk_lookup(key, &sig)
        && let Some(mut module) = new_module()
    {
        if CACHE_CHECK.load(Ordering::Relaxed) {
            cache_check(fctx, &code, &region, unit, &bytes, align);
        }
        if let Some(f) = emit_bytes(&mut module, region.root, &bytes, align) {
            let id = install(module, sig, key, f);
            done.id = Some(id);
            done.f = Some(f);
            done.cached = true;
            done.from_disk = true;
            done.compile_us = t0.elapsed().as_micros() as u64;
            return done;
        }
        // SAFETY: module neuf, aucune fonction exécutée
        unsafe { module.free_memory() };
    }
    if probe {
        done.probe_miss = true;
        return done;
    }
    if crate::sys::env_set("VM_JIT_SHOWREGION") {
        for b in &region.blocks {
            jit_log!("bloc {} len {} suite {:?}", b.start, b.len, b.fallthrough);
        }
    }
    if let Some(mut module) = new_module() {
        if let Some((f, machine)) = emit(&mut module, fctx, &code, &region, unit, disk_open()) {
            if let Some((bytes, align)) = machine {
                disk_add(key, &sig, bytes, align);
            }
            let id = install(module, sig, key, f);
            done.id = Some(id);
            done.f = Some(f);
        } else {
            // SAFETY: module neuf, aucune fonction exécutée
            unsafe { module.free_memory() };
        }
    }
    done.compile_us = t0.elapsed().as_micros() as u64;
    done
}

/// `set_cache_check`: each region served from a cache is also compiled, and its bytes compared.
static CACHE_CHECK: core::sync::atomic::AtomicBool = core::sync::atomic::AtomicBool::new(false);
static CACHE_COMPARED: AtomicU64 = AtomicU64::new(0);
static CACHE_DIFFERENT: AtomicU64 = AtomicU64::new(0);

/// Checks a cache against this compiler (#585: the code shipped with the bare-metal system, made
/// on a host, must be the code the kernel would compile): from now on each region served from a
/// cache is also compiled, the two codes compared (`cache_check_stats`); the cached one is used.
pub fn set_cache_check(on: bool) {
    CACHE_CHECK.store(on, Ordering::Relaxed);
}

/// Regions compared by `set_cache_check`, and those whose code differed.
pub fn cache_check_stats() -> (u64, u64) {
    (CACHE_COMPARED.load(Ordering::Relaxed), CACHE_DIFFERENT.load(Ordering::Relaxed))
}

/// Compiles the region in a module of its own (dropped) and compares its code with `bytes`.
fn cache_check(fctx: &mut FunctionBuilderContext, code: &CodeView, region: &Region, unit: (u64, u64), bytes: &[u8], align: u64) {
    let Some(mut module) = new_module() else { return };
    let same = matches!(emit(&mut module, fctx, code, region, unit, true), Some((_, Some((b, a)))) if b == bytes && a == align);
    // SAFETY: a new module, none of its code ran
    unsafe { module.free_memory() };
    CACHE_COMPARED.fetch_add(1, Ordering::Relaxed);
    if !same {
        CACHE_DIFFERENT.fetch_add(1, Ordering::Relaxed);
        if crate::sys::env_set("VM_JIT_SHOWREGION") {
            jit_log!("jit: cached code of region {} differs from its compilation", region.root);
        }
    }
}

/// Module d'une région (compilée ou reprise du disque) mis dans le cache du processus, une
/// utilisation ; rend son numéro.
fn install(module: CodeModule, sig: Vec<u64>, key: (u64, u64), f: usize) -> u64 {
    let mut st = shared().lock().unwrap_or_else(|e| e.into_inner());
    st.next_id += 1;
    let id = st.next_id;
    st.modules.insert(
        id,
        Compiled {
            module,
            sig: Arc::new(sig),
            key,
            f,
            refs: 1,
        },
    );
    st.cache.entry(key).or_default().push(id);
    id
}

fn release(ids: &[u64]) {
    let mut st = shared().lock().unwrap_or_else(|e| e.into_inner());
    for &id in ids {
        if let Some(m) = st.modules.get_mut(&id) {
            m.refs = m.refs.saturating_sub(1);
            if m.refs == 0 {
                st.idle.push_back(id);
            }
        }
    }
    let keep = crate::sys::env_var("VM_JIT_KEEP").and_then(|v| v.parse().ok()).unwrap_or(KEEP_IDLE);
    while st.idle.len() > keep {
        let id = st.idle.pop_front().unwrap();
        if let Some(m) = st.modules.remove(&id) {
            if let Some(v) = st.cache.get_mut(&m.key) {
                v.retain(|&x| x != id);
            }
            // SAFETY: plus aucune VM ne s'en sert (compte nul) : aucune entrée ne désigne ce code
            unsafe { m.module.free_memory() };
        }
    }
}

/// Code machine d'une région à garder sur disque : octets et alignement.
type Machine = Option<(Vec<u8>, u64)>;

/// Signature d'une région : (contexte, numéro du bloc d'entrée, base) -> code de sortie.
fn region_signature(module: &CodeModule, sig: &mut cranelift_codegen::ir::Signature) {
    let ptr = module.pointer_type();
    sig.params.push(AbiParam::new(ptr));
    sig.params.push(AbiParam::new(types::I64));
    sig.params.push(AbiParam::new(types::I64));
    sig.returns.push(AbiParam::new(types::I64));
}

/// Région reprise du disque : son code machine installé tel quel (sans relocation : le code des
/// régions n'en a pas, il n'appelle les aides que par des adresses lues dans `JitCtx` et les autres
/// régions que par la table des entrées) ; le module se charge de la mémoire exécutable et de la
/// cohérence du cache d'instructions.
fn emit_bytes(module: &mut CodeModule, root: u64, bytes: &[u8], align: u64) -> Option<usize> {
    module.define_bytes(root, bytes, align)
}

fn emit(
    module: &mut CodeModule,
    fctx: &mut FunctionBuilderContext,
    code: &CodeView,
    region: &Region,
    unit: (u64, u64),
    want_bytes: bool,
) -> Option<(usize, Machine)> {
    let ptr = module.pointer_type();
    let mut ctx = module.make_context();
    region_signature(module, &mut ctx.func.signature);
    build_ir(&mut ctx.func, fctx, ptr, code, region, unit);
    if crate::sys::env_set("VM_JIT_DUMP") {
        jit_log!("{}", ctx.func.display());
    }
    if crate::sys::env_set("VM_JIT_DUMP") {
        ctx.set_disasm(true);
    }
    let f = match module.define(region.root, &mut ctx) {
        Ok(f) => f,
        Err(e) => {
            if crate::sys::env_set("VM_JIT_DUMP") {
                jit_log!("jit: échec de compilation : {e}");
            }
            return None;
        }
    };
    if crate::sys::env_set("VM_JIT_DUMP")
        && let Some(v) = ctx.compiled_code().and_then(|cc| cc.vcode.as_ref())
    {
        jit_log!("{v}");
    }
    // gardé seulement sans relocation (toujours le cas : voir emit_bytes) et si on le demande
    let machine = if want_bytes {
        ctx.compiled_code()
            .filter(|cc| cc.buffer.relocs().is_empty())
            .map(|cc| (cc.code_buffer().to_vec(), cc.buffer.alignment as u64))
    } else {
        None
    };
    Some((f, machine))
}

/// Where the code of a region goes: a `JITModule` of `cranelift-jit` (the default with an operating
/// system), or [`OwnModule`] (always without one; `VM_JIT_MODULE=own` with one, to test it against
/// the interpreter like the default).
// the default module stays unboxed, as before; the enum lives in the process cache, one per region
#[allow(clippy::large_enum_variant)]
enum CodeModule {
    #[cfg(feature = "native")]
    Jit(JITModule),
    Own(OwnModule),
}

impl CodeModule {
    fn pointer_type(&self) -> Type {
        match self {
            #[cfg(feature = "native")]
            CodeModule::Jit(m) => m.target_config().pointer_type(),
            CodeModule::Own(m) => m.isa.pointer_type(),
        }
    }
    fn make_context(&self) -> cranelift_codegen::Context {
        match self {
            #[cfg(feature = "native")]
            CodeModule::Jit(m) => m.make_context(),
            CodeModule::Own(m) => {
                let mut ctx = cranelift_codegen::Context::new();
                ctx.func.signature.call_conv = m.isa.default_call_conv();
                ctx
            }
        }
    }
    /// Compiles the function of `ctx` and places it in executable memory: its address. The
    /// compiled code stays in `ctx` (`compiled_code`).
    fn define(&mut self, root: u64, ctx: &mut cranelift_codegen::Context) -> Result<usize, String> {
        match self {
            #[cfg(feature = "native")]
            CodeModule::Jit(m) => {
                let id = m
                    .declare_function(&format!("r{root}"), Linkage::Local, &ctx.func.signature)
                    .map_err(|e| format!("{e:?}"))?;
                m.define_function(id, ctx).map_err(|e| format!("{e:?}"))?;
                m.finalize_definitions().map_err(|e| format!("{e:?}"))?;
                Ok(m.get_finalized_function(id) as usize)
            }
            CodeModule::Own(m) => {
                let _ = root;
                m.define(ctx)
            }
        }
    }
    /// Machine code compiled earlier (no relocation), placed in executable memory.
    fn define_bytes(&mut self, root: u64, bytes: &[u8], align: u64) -> Option<usize> {
        match self {
            #[cfg(feature = "native")]
            CodeModule::Jit(m) => {
                let mut sig = m.make_signature();
                let ptr = m.target_config().pointer_type();
                sig.params.push(AbiParam::new(ptr));
                sig.params.push(AbiParam::new(types::I64));
                sig.params.push(AbiParam::new(types::I64));
                sig.returns.push(AbiParam::new(types::I64));
                let id = m.declare_function(&format!("r{root}"), Linkage::Local, &sig).ok()?;
                m.define_function_bytes(id, align, bytes, &[]).ok()?;
                m.finalize_definitions().ok()?;
                Some(m.get_finalized_function(id) as usize)
            }
            CodeModule::Own(m) => {
                let _ = root;
                m.place(bytes, align)
            }
        }
    }
    /// Gives the executable memory back.
    ///
    /// # Safety
    /// No code of this module runs or is designated any more.
    unsafe fn free_memory(self) {
        match self {
            #[cfg(feature = "native")]
            // SAFETY: the caller's
            CodeModule::Jit(m) => unsafe { m.free_memory() },
            CodeModule::Own(m) => m.free(),
        }
    }
}

/// Executable memory for [`OwnModule`]: `alloc(len)` gives `len` bytes (or more) that the caller
/// may write, aligned on a page (4 KiB), or null; `seal(p, len)` makes them executable and no
/// longer writable (W^X), false if it cannot; `free(p, len)` gives them back. Without an operating
/// system the kernel gives them (`set_exec_memory`, os/kernel/src/exec.rs: pages it maps itself);
/// with one, `mmap` and `mprotect`.
#[derive(Clone, Copy)]
pub struct ExecMemory {
    pub alloc: fn(usize) -> *mut u8,
    pub seal: fn(*mut u8, usize) -> bool,
    pub free: fn(*mut u8, usize),
}

static EXEC_MEMORY: OnceLock<ExecMemory> = OnceLock::new();

/// Installs the executable memory of a system without an operating system (once, before the first
/// VM; without it the JIT stays off there).
pub fn set_exec_memory(m: ExecMemory) {
    let _ = EXEC_MEMORY.set(m);
}

fn exec_memory() -> Option<ExecMemory> {
    #[cfg(feature = "native")]
    return Some(EXEC_MEMORY.get().copied().unwrap_or(host_exec::MEMORY));
    #[cfg(not(feature = "native"))]
    EXEC_MEMORY.get().copied()
}

/// `mmap`/`mprotect` executable memory of a host, for [`OwnModule`] (`VM_JIT_MODULE=own`).
#[cfg(feature = "native")]
mod host_exec {
    pub(super) const MEMORY: super::ExecMemory = super::ExecMemory { alloc, seal, free };
    fn alloc(len: usize) -> *mut u8 {
        // SAFETY: a new anonymous private mapping
        let p = unsafe {
            libc::mmap(
                core::ptr::null_mut(),
                len,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_PRIVATE | libc::MAP_ANONYMOUS,
                -1,
                0,
            )
        };
        if p == libc::MAP_FAILED {
            core::ptr::null_mut()
        } else {
            p as *mut u8
        }
    }
    fn seal(p: *mut u8, len: usize) -> bool {
        // SAFETY: a mapping of `alloc`
        unsafe { libc::mprotect(p as *mut libc::c_void, len, libc::PROT_READ | libc::PROT_EXEC) == 0 }
    }
    fn free(p: *mut u8, len: usize) {
        // SAFETY: a mapping of `alloc` that nothing designates any more
        unsafe { libc::munmap(p as *mut libc::c_void, len) };
    }
}

/// A module of its own over `cranelift-codegen` alone (no `cranelift-jit`, no `std`): the code of a
/// region is compiled by `Context::compile`, refused if it has a relocation (it never has: the helpers
/// are called through addresses read in `JitCtx`, other regions through the entry table, constants
/// and jump tables are in the code, addressed relative to it), copied into pages of `ExecMemory`
/// and sealed (written, then executable and no longer writable). On x86_64 nothing else is needed
/// for the processor to run code it has just written (the jump to it serializes).
struct OwnModule {
    isa: cranelift_codegen::isa::OwnedTargetIsa,
    mem: ExecMemory,
    /// Pages of the module: (start, length).
    pages: Vec<(*mut u8, usize)>,
}

// SAFETY: the pages are owned by the module (no aliasing), executable memory of the process.
unsafe impl Send for OwnModule {}

const PAGE: usize = 4096;

impl OwnModule {
    fn new(isa: cranelift_codegen::isa::OwnedTargetIsa) -> Option<OwnModule> {
        Some(OwnModule {
            isa,
            mem: exec_memory()?,
            pages: Vec::new(),
        })
    }
    fn define(&mut self, ctx: &mut cranelift_codegen::Context) -> Result<usize, String> {
        let cc = ctx
            .compile(&*self.isa, &mut Default::default())
            .map_err(|e| format!("{:?}", e.inner))?;
        if !cc.buffer.relocs().is_empty() {
            return Err(format!("{} relocations", cc.buffer.relocs().len()));
        }
        let align = cc.buffer.alignment as u64;
        let bytes = cc.code_buffer().to_vec();
        self.place(&bytes, align).ok_or_else(|| "no executable memory".into())
    }
    fn place(&mut self, bytes: &[u8], align: u64) -> Option<usize> {
        if bytes.is_empty() || align as usize > PAGE {
            return None;
        }
        let len = bytes.len().div_ceil(PAGE) * PAGE;
        let p = (self.mem.alloc)(len);
        if p.is_null() {
            return None;
        }
        // SAFETY: `len >= bytes.len()` writable bytes of `alloc`
        unsafe { core::ptr::copy_nonoverlapping(bytes.as_ptr(), p, bytes.len()) };
        if !(self.mem.seal)(p, len) {
            (self.mem.free)(p, len);
            return None;
        }
        self.pages.push((p, len));
        Some(p as usize)
    }
    fn free(self) {
        for (p, len) in self.pages {
            (self.mem.free)(p, len);
        }
    }
}

/// IR Cranelift d'une région dans `func` (signature déjà posée) : indépendant du module et de l'ISA.
fn build_ir(
    func: &mut cranelift_codegen::ir::Function,
    fctx: &mut FunctionBuilderContext,
    ptr: Type,
    code: &CodeView,
    region: &Region,
    unit: (u64, u64),
) {
    let mut b = FunctionBuilder::new(func, fctx);
    let mut g = Gen::new(&mut b, ptr, code, region, unit);
    g.generate();
    b.seal_all_blocks();
    b.finalize();
}

/// Mise au point et tests de portabilité : chaque région que le JIT formerait depuis les racines
/// données est traduite en IR, vérifiée, puis compilée en code machine pour l'ISA nommée
/// (`"aarch64"`, `"x86_64"`…), sans rien exécuter ni installer. Rend le nombre de régions
/// compilées, ou la première erreur. Une ISA absente de cette compilation de Cranelift (options
/// `arm64`, `x86`…) est une erreur.
pub fn cross_compile(code: &[Instr], roots: &[u64], isa_name: &str) -> Result<usize, String> {
    let mut flags = settings::builder();
    for (k, v) in [("is_pic", "false"), ("opt_level", "speed"), ("enable_verifier", "true")] {
        flags.set(k, v).map_err(|e| format!("{k}: {e}"))?;
    }
    let isa = cranelift_codegen::isa::lookup_by_name(isa_name)
        .map_err(|e| format!("{isa_name}: {e}"))?
        .finish(settings::Flags::new(flags))
        .map_err(|e| format!("{isa_name}: {e}"))?;
    let view = CodeView::build(code, None);
    let mut fctx = FunctionBuilderContext::new();
    let ptr = isa.pointer_type();
    let mut n = 0;
    for &root in roots {
        let Some(region) = Region::discover(&view, root, max_region()) else {
            continue;
        };
        if region.blocks.is_empty() {
            continue;
        }
        let mut sig = cranelift_codegen::ir::Signature::new(isa.default_call_conv());
        sig.params.push(AbiParam::new(ptr));
        sig.params.push(AbiParam::new(types::I64));
        sig.params.push(AbiParam::new(types::I64));
        sig.returns.push(AbiParam::new(types::I64));
        let mut func = cranelift_codegen::ir::Function::with_name_signature(Default::default(), sig);
        build_ir(&mut func, &mut fctx, ptr, &view, &region, (0, 0));
        let mut ctx = cranelift_codegen::Context::for_function(func);
        ctx.compile(&*isa, &mut Default::default())
            .map_err(|e| format!("région {root} ({isa_name}) : {e:?}"))?;
        n += 1;
    }
    Ok(n)
}

pub struct Jit {
    /// Compilation dans le fil du service sans attendre (la VM interprète en attendant), ou en
    /// attendant le résultat (tests : le code natif sert dès le seuil).
    background: bool,
    reply_tx: mpsc::Sender<Done>,
    rx: mpsc::Receiver<Done>,
    /// Résultats envoyés par le service et pas encore reçus : `poll` ne touche au canal que s'il y
    /// en a (sonder le canal coûtait ≈ 155 cycles à chaque sortie du code natif pendant les
    /// compilations : sa ligne de cache passe d'un cœur à l'autre).
    ready: Arc<AtomicU64>,
    /// Génération du code (changée à chaque changement du code de la VM), son instantané et son
    /// hachage ; modules de la génération à rendre au service.
    gen_id: u64,
    snapshot: Option<CodeView>,
    /// L'instantané est celui d'une version plus courte (code ajouté depuis) : à compléter.
    stale: bool,
    held: Vec<u64>,
    /// Entrée native de chaque début de bloc compilé : (fonction, numéro de bloc).
    entries: crate::codebuf::ZeroVec<u64>,
    /// Même chose pour le code natif (appels directs).
    table: crate::codebuf::ZeroVec<NativeEntry>,
    funcs: Vec<usize>,
    hot: crate::codebuf::ZeroVec<u32>,
    tried: BTreeSet<u64>,
    /// Compilations demandées dont le résultat n'est pas encore installé.
    pending: u64,
    /// Unités de code ajouté ([début, fin), croissantes) : leurs régions sont compilées
    /// relogeables (adresses relatives à l'unité) et partagées entre VM qui ont le même code à des
    /// adresses différentes (méthodes Smalltalk traduites).
    units: Vec<(u64, u64)>,
    pub threshold: u32,
    /// Taille des régions (instructions parcourues ; `VM_JIT_REGION`, `Vm::set_jit_region_limit`).
    pub region_limit: usize,
    pub stats: JitStats,
    /// `VM_JIT_STATS` : statistiques détaillées (lu une fois).
    detailed: bool,
}

impl Jit {
    /// `background` : sans attendre la compilation.
    pub fn new(threshold: u32, background: bool) -> Option<Jit> {
        service()?;
        let (reply_tx, rx) = mpsc::channel();
        Some(Jit {
            background,
            reply_tx,
            rx,
            ready: Arc::new(AtomicU64::new(0)),
            gen_id: 0,
            snapshot: None,
            stale: false,
            held: Vec::new(),
            entries: Default::default(),
            table: Default::default(),
            funcs: Vec::new(),
            hot: Default::default(),
            tried: BTreeSet::new(),
            pending: 0,
            units: Vec::new(),
            threshold,
            region_limit: max_region(),
            stats: JitStats::default(),
            detailed: crate::sys::env_set("VM_JIT_STATS"),
        })
    }

    /// JIT d'une VM enfant (`fs::VM_SPAWN`) : mêmes réglages, mêmes unités de code ajouté (code
    /// identique : les régions sont reprises du cache partagé), rien de compilé encore.
    pub fn fork(&self) -> Option<Box<Jit>> {
        let mut j = Jit::new(self.threshold, self.background)?;
        j.region_limit = self.region_limit;
        j.units = self.units.clone();
        Some(Box::new(j))
    }

    /// Jette tout le code natif (le code de la VM a changé).
    pub fn flush(&mut self) {
        self.entries.clear();
        self.table.clear();
        self.funcs.clear();
        self.hot.clear();
        self.tried.clear();
        self.snapshot = None;
        self.stale = false;
        self.pending = 0;
        self.stats.flushes += 1;
        self.gen_id += 1;
        let held = core::mem::take(&mut self.held);
        if !held.is_empty() {
            send(Req::Release(held));
        }
    }

    /// Du code a été ajouté à la fin, sans rien changer à l'existant : le code natif reste valable
    /// (une cible hors du code d'alors y sort vers l'interpréteur ; la borne de `CallIndirect` est
    /// lue dans `JitCtx::code_len`). L'instantané du code sera complété à la prochaine demande.
    pub fn appended(&mut self, start: u64, end: u64) {
        self.stale = true;
        if end > start {
            self.units.push((start, end));
        }
    }

    /// Unité de code ajouté qui contient `ip`, ou (0, 0).
    fn unit_of(&self, ip: u64) -> (u64, u64) {
        let k = self.units.partition_point(|u| u.0 <= ip);
        match k.checked_sub(1).map(|k| self.units[k]) {
            Some(u) if ip < u.1 => u,
            _ => (0, 0),
        }
    }

    #[inline]
    pub fn entry(&self, ip: u64) -> Option<(u32, u32)> {
        self.entries.get(ip as usize).copied().and_then(unpack_entry)
    }

    pub fn native(&self, f: u32) -> NativeFn {
        // SAFETY: adresse rendue par `get_finalized_function` d'une fonction de signature
        // `NativeFn` (pointeur, i64) -> i64, d'un module que cette VM garde (`held`).
        unsafe { core::mem::transmute::<usize, NativeFn>(self.funcs[f as usize]) }
    }
    pub fn table_base(&self, ip: u64) -> u64 {
        self.table.get(ip as usize).map_or(0, |e| e.base)
    }
    pub fn table(&self) -> (*const NativeEntry, u64) {
        (self.table.as_ptr(), self.table.len() as u64)
    }

    /// Une entrée de plus pour `addr` ; vrai s'il faut compiler la région qui part de là.
    #[inline]
    pub fn note_entry(&mut self, addr: u64, code_len: usize) -> bool {
        if self.hot.len() < code_len {
            self.hot.grow_to(code_len);
        }
        let Some(h) = self.hot.get_mut(addr as usize) else { return false };
        *h = h.saturating_add(1);
        *h == self.threshold
    }
    /// L'entrée vient de devenir tiède : le cache peut déjà avoir sa région (autre VM).
    #[inline]
    pub fn probe_due(&self, addr: u64) -> bool {
        self.background
            && self
                .hot
                .get(addr as usize)
                .is_some_and(|&h| h == PROBE_AT && self.threshold > PROBE_AT)
    }

    /// Demande la compilation de la région qui part de `root` (une seule fois par entrée).
    pub fn compile(&mut self, code: &[Instr], root: u64) {
        self.request(code, root, false);
    }
    /// Sonde du cache pour `root` (sans compiler).
    pub fn probe(&mut self, code: &[Instr], root: u64) {
        self.request(code, root, true);
    }
    fn request(&mut self, code: &[Instr], root: u64, probe: bool) {
        if self.entry(root).is_some() || (!probe && !self.tried.insert(root)) {
            return;
        }
        // mise au point : seulement les racines de l'intervalle `VM_JIT_ROOTS=lo-hi`
        if let Some(r) = crate::sys::env_var("VM_JIT_ROOTS")
            && let Some((lo, hi)) = r.split_once('-')
            && let (Ok(lo), Ok(hi)) = (lo.parse::<u64>(), hi.parse::<u64>())
            && (root < lo || root >= hi)
        {
            return;
        }
        if self.stale || self.snapshot.is_none() {
            // code seulement ajouté depuis l'instantané (sinon flush l'a oublié) : complété
            self.snapshot = Some(CodeView::build(code, self.snapshot.as_ref()));
            self.stale = false;
        }
        let snap = self.snapshot.clone().unwrap();
        let unit = self.unit_of(root);
        let req = Req::Compile {
            gen_id: self.gen_id,
            code: snap,
            root,
            unit,
            limit: self.region_limit,
            probe,
            reply: self.reply_tx.clone(),
            ready: self.ready.clone(),
        };
        if !send(req) {
            return;
        }
        if self.background {
            self.pending += 1;
        } else if let Ok(d) = self.rx.recv() {
            self.ready.fetch_sub(1, Ordering::Acquire);
            self.install(d, code.len());
        }
    }

    /// Installe les compilations terminées.
    #[inline]
    pub fn poll(&mut self, code_len: usize) {
        if self.pending == 0 || self.ready.load(Ordering::Relaxed) == 0 {
            return;
        }
        while let Ok(d) = self.rx.try_recv() {
            // augmenté après l'envoi : il peut passer un instant sous zéro (arithmétique enveloppée des
            // atomiques), ce qui ne coûte qu'un sondage de plus ; il revient au compte juste
            self.ready.fetch_sub(1, Ordering::Acquire);
            self.pending = self.pending.saturating_sub(1);
            self.install(d, code_len);
        }
    }

    fn install(&mut self, d: Done, code_len: usize) {
        self.stats.compile_us += d.compile_us;
        if d.gen_id != self.gen_id {
            // génération abandonnée : le module est rendu tout de suite
            if let Some(id) = d.id {
                send(Req::Release(vec![id]));
            }
            return;
        }
        let (Some(fptr), Some(id)) = (d.f, d.id) else {
            if !d.probe_miss {
                self.stats.failed += 1;
            }
            return;
        };
        if self.entry(d.root).is_some() {
            // déjà installée (sonde puis compilation) : le module est rendu
            send(Req::Release(vec![id]));
            return;
        }
        let _ = d.root;
        self.held.push(id);
        if d.from_disk {
            self.stats.disk += 1;
            self.stats.disk_us += d.compile_us;
        }
        if d.cached {
            self.stats.cached += 1;
            if d.base != 0 {
                self.stats.relocated += 1;
            }
        }
        self.funcs.push(fptr);
        let f = self.funcs.len() as u32 - 1;
        if self.entries.len() < code_len {
            self.entries.grow_to(code_len);
            self.table.grow_to(code_len);
        }
        let mut size = 0;
        for (start, i, len) in d.blocks {
            size += len;
            // un bloc vide (instruction rendue à l'interpréteur) n'a pas d'entrée native
            if len > 0 && (start as usize) < code_len && self.entries[start as usize] == 0 {
                self.entries[start as usize] = pack_entry(f, i);
                self.table[start as usize] = NativeEntry {
                    f: fptr,
                    block: i as u64,
                    base: d.base,
                };
            }
        }
        self.stats.regions += 1;
        self.stats.compiled_instructions += size;
        self.stats.largest = self.stats.largest.max(size);
    }
}

impl Drop for Jit {
    fn drop(&mut self) {
        if self.detailed {
            jit_log!("jit: {:?}", self.stats);
        }
        // modules rendus au service (la VM ne s'en sert plus)
        let held = core::mem::take(&mut self.held);
        if !held.is_empty() {
            send(Req::Release(held));
        }
    }
}

/// Effet sur la pile d'une instruction compilée : (valeurs à dépiler, variation, hauteur maximale
/// atteinte au-dessus de la hauteur d'avant).
fn effect(i: &Instr) -> (i64, i64, i64) {
    use Instr::*;
    match *i {
        Nop | Jump(_) => (0, 0, 0),
        Push(_) | Fp | LoadLocal(_) | IrqWanted => (0, 1, 1),
        Pop | StoreLocal(_) | JmpIfTrue(_) | JmpIfFalse(_) | JumpTable(_) => (1, -1, 0),
        Dup => (1, 1, 1),
        Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr | Shru | Eq | Neq | Gt | Gte | Lt | Lte => (2, -1, 0),
        AddOvf | SubOvf | MulOvf => (2, 0, 0),
        Neg | Not | Load | Load8 | Load16 | Load32 | Load8S | Load16S | Load32S => (1, 0, 0),
        FAdd | FSub | FMul | FDiv | FLt | FLte | FEq => (2, -1, 0),
        FNeg | IToF => (1, 0, 0),
        Store | Store8 | Store16 | Store32 => (2, -2, 0),
        Alloc(k) => (0, k as i64, k as i64),
        Free(k) => (k as i64, -(k as i64), 0),
        Call { nargs, .. } => (nargs as i64, 3, 3),
        CallIndirect { nargs } => (nargs as i64 + 1, 2, 2),
        Ret(k) => (k as i64, 0, 0),
        _ => (0, 0, 0),
    }
}

/// Pour un bloc : profondeur de pile nécessaire à l'entrée (`sp - fp`) et place nécessaire
/// (`sp + place <= taille`), pour que chaque instruction ait ce qu'il lui faut.
/// Aussi : les variables locales lues ou écrites (`fp + k < sp`) et le plus grand rang d'argument
/// lu (`LoadLocal`/`StoreLocal` négatifs : il faut un cadre et assez d'arguments).
/// Un local lu ou écrit est aussi sous toute cellule empilée plus tôt dans le bloc (`low`) : ces
/// valeurs restent en registre (voir `Gen::push`) ; toujours vrai pour le code du compilateur Lisp
/// (locaux réservés à l'entrée, sous les opérandes), sinon l'interpréteur fait le bloc.
fn stack_needs(block: &[Instr]) -> (u64, u64, u64) {
    let (mut d, mut need, mut peak, mut neg) = (0i64, 0i64, 0i64, 0u64);
    let mut low: Option<i64> = None;
    for i in block {
        if matches!(i, Instr::Alloc(k) | Instr::Free(k) if *k > (1 << 40)) {
            return (u64::MAX / 4, u64::MAX / 4, 0);
        }
        match *i {
            Instr::LoadLocal(k) if k >= 0 => need = need.max(k + 1 - d.min(low.unwrap_or(d))),
            Instr::StoreLocal(k) if k >= 0 => need = need.max((k + 2 - d).max(low.map_or(0, |l| k + 1 - l))),
            Instr::LoadLocal(k) | Instr::StoreLocal(k) => neg = neg.max(k.unsigned_abs()),
            _ => {}
        }
        let (n, delta, p) = effect(i);
        // cellules empilées par l'instruction : [d - n, d + delta) (Alloc : écrites en mémoire)
        if n + delta > 0 && !matches!(i, Instr::Alloc(_)) {
            low = Some(low.map_or(d - n, |l| l.min(d - n)));
        }
        need = need.max(n - d);
        peak = peak.max(d + p);
        d += delta;
    }
    (need.max(0) as u64, peak.max(0) as u64, neg)
}

/// Cellule (relative à fp) de `LoadLocal(k)` / `StoreLocal(k)` : k >= 0 : fp + k ; k < 0 : argument
/// `fp - 3 - |k|`.
/// Mise au point : `VM_JIT_NOFUSE` coupe les accès fusionnés et les gardes d'adresses constantes
/// par bloc (#427).
fn no_fuse() -> bool {
    static OFF: OnceLock<bool> = OnceLock::new();
    *OFF.get_or_init(|| crate::sys::env_set("VM_JIT_NOFUSE"))
}

/// Instruction qui peut écrire en mémoire, ou après laquelle le code natif peut avoir quitté le
/// bloc (appel, aide, interruption) : les valeurs locales en registre (`Gen::locals`) sont oubliées.
/// Liste blanche : tout ce qui n'y est pas compte comme une écriture.
fn may_write(i: &Instr) -> bool {
    use Instr::*;
    !matches!(
        i,
        Nop | Push(_)
            | Pop
            | Dup
            | Add
            | Sub
            | Mul
            | Div
            | Mod
            | Neg
            | AddOvf
            | SubOvf
            | MulOvf
            | And
            | Or
            | Xor
            | Not
            | Shl
            | Shr
            | Shru
            | Eq
            | Neq
            | Gt
            | Gte
            | Lt
            | Lte
            | Jump(_)
            | JmpIfTrue(_)
            | JmpIfFalse(_)
            | LoadLocal(_)
            | StoreLocal(_)
            | Load
            | Load8
            | Load16
            | Load32
            | Load8S
            | Load16S
            | Load32S
    )
}

/// Largeur d'un accès mémoire et s'il écrit : `Load*` (adresse au sommet), `Store*` (valeur au
/// sommet, adresse dessous).
fn mem_width(i: &Instr) -> Option<(u64, bool)> {
    use Instr::*;
    Some(match i {
        Load => (8, false),
        Load8 | Load8S => (1, false),
        Load16 | Load16S => (2, false),
        Load32 | Load32S => (4, false),
        Store => (8, true),
        Store8 => (1, true),
        Store16 => (2, true),
        Store32 => (4, true),
        _ => return None,
    })
}

fn local_offset(k: i64) -> i64 {
    if k >= 0 { k } else { -3 - k.unsigned_abs() as i64 }
}

fn max_region() -> usize {
    crate::sys::env_var("VM_JIT_REGION")
        .and_then(|v| v.parse().ok())
        .unwrap_or(MAX_REGION)
}

/// Niveaux de processeur nommés (#133) : extensions de Cranelift et noms du processeur (tels que
/// `std::arch` les détecte) qu'ils demandent. Du code compilé pour un niveau tourne sur toute machine
/// qui l'a : un fichier `.native` d'un niveau sert ailleurs que sur la machine qui l'a compilé.
#[cfg(target_arch = "x86_64")]
const CPU_LEVELS: &[(&str, &[&str])] = &[
    ("x86-64", &[]),
    ("x86-64-v2", &["sse3", "ssse3", "sse4.1", "sse4.2", "popcnt", "cmpxchg16b"]),
    (
        "x86-64-v3",
        &[
            "sse3",
            "ssse3",
            "sse4.1",
            "sse4.2",
            "popcnt",
            "cmpxchg16b",
            "avx",
            "avx2",
            "bmi1",
            "bmi2",
            "fma",
            "lzcnt",
        ],
    ),
];
#[cfg(target_arch = "aarch64")]
const CPU_LEVELS: &[(&str, &[&str])] = &[("aarch64", &[])];
#[cfg(not(any(target_arch = "x86_64", target_arch = "aarch64")))]
const CPU_LEVELS: &[(&str, &[&str])] = &[];

/// Le processeur a cette extension (nom de `std::arch`).
#[cfg(feature = "native")]
fn cpu_has(feature: &str) -> bool {
    #[cfg(target_arch = "x86_64")]
    {
        match feature {
            "sse3" => std::is_x86_feature_detected!("sse3"),
            "ssse3" => std::is_x86_feature_detected!("ssse3"),
            "sse4.1" => std::is_x86_feature_detected!("sse4.1"),
            "sse4.2" => std::is_x86_feature_detected!("sse4.2"),
            "popcnt" => std::is_x86_feature_detected!("popcnt"),
            "cmpxchg16b" => std::is_x86_feature_detected!("cmpxchg16b"),
            "avx" => std::is_x86_feature_detected!("avx"),
            "avx2" => std::is_x86_feature_detected!("avx2"),
            "bmi1" => std::is_x86_feature_detected!("bmi1"),
            "bmi2" => std::is_x86_feature_detected!("bmi2"),
            "fma" => std::is_x86_feature_detected!("fma"),
            "lzcnt" => std::is_x86_feature_detected!("lzcnt"),
            _ => false,
        }
    }
    #[cfg(not(target_arch = "x86_64"))]
    {
        let _ = feature;
        false
    }
}

/// The processor has this extension (name of `std::arch`), without an operating system: read by
/// `cpuid`. The extensions of the AVX registers (AVX, AVX2, FMA) are left out: they need the
/// operating system to enable their state (`XSAVE`), which the kernel does not.
#[cfg(all(not(feature = "native"), target_arch = "x86_64"))]
fn cpu_has(feature: &str) -> bool {
    use core::arch::x86_64::{__cpuid, __cpuid_count};
    #[allow(unused_unsafe)]
    // SAFETY: `cpuid` exists on every x86_64 processor
    let (l1, l7, ext) = unsafe {
        let max = __cpuid(0).eax;
        let ext = if __cpuid(0x8000_0000).eax >= 0x8000_0001 {
            __cpuid(0x8000_0001).ecx
        } else {
            0
        };
        (__cpuid(1).ecx, if max >= 7 { __cpuid_count(7, 0).ebx } else { 0 }, ext)
    };
    let bit = |r: u32, b: u32| r & (1 << b) != 0;
    match feature {
        "sse3" => bit(l1, 0),
        "ssse3" => bit(l1, 9),
        "cmpxchg16b" => bit(l1, 13),
        "sse4.1" => bit(l1, 19),
        "sse4.2" => bit(l1, 20),
        "popcnt" => bit(l1, 23),
        "bmi1" => bit(l7, 3),
        "bmi2" => bit(l7, 8),
        "lzcnt" => bit(ext, 5),
        _ => false,
    }
}
#[cfg(all(not(feature = "native"), not(target_arch = "x86_64")))]
fn cpu_has(_feature: &str) -> bool {
    false
}

/// Nom de l'extension pour Cranelift (`has_…`).
fn cranelift_flag(feature: &str) -> String {
    format!("has_{}", feature.replace('.', ""))
}

/// Niveaux de processeur que cette machine peut exécuter, du plus bas au plus haut.
pub fn cpu_levels() -> Vec<&'static str> {
    CPU_LEVELS
        .iter()
        .filter(|(_, need)| need.iter().all(|f| cpu_has(f)))
        .map(|(n, _)| *n)
        .collect()
}

/// Constructeur de l'ISA de ce processus : les extensions détectées du processeur, ou un niveau nommé
/// par `VM_JIT_CPU` (#133 : code portable ; dans la clé du fichier `.native` comme toute variable
/// `VM_JIT_*` et par les options de l'ISA). Un niveau que la machine n'a pas, ou inconnu, est refusé
/// (le JIT est alors coupé : jamais de code qui ne tournerait pas).
#[cfg(feature = "native")]
fn host_isa_builder() -> Result<cranelift_codegen::isa::Builder, String> {
    if bare_metal() {
        return bare_isa_builder();
    }
    let level = crate::sys::env_var("VM_JIT_CPU").unwrap_or_default();
    if level.is_empty() || level == "native" {
        return cranelift_native::builder().map_err(|e| e.to_string());
    }
    let r = match CPU_LEVELS.iter().find(|(n, _)| *n == level) {
        None => Err(format!("VM_JIT_CPU={level}: unknown level ({})", cpu_levels().join(", "))),
        Some((_, need)) if !need.iter().all(|f| cpu_has(f)) => Err(format!(
            "VM_JIT_CPU={level}: not supported by this processor ({})",
            cpu_levels().join(", ")
        )),
        Some((_, need)) => level_isa_builder(need),
    };
    // dit une fois par processus : le JIT est coupé
    static WARNED: std::sync::Once = std::sync::Once::new();
    if let Err(e) = &r {
        WARNED.call_once(|| jit_log!("vm: {e}; JIT disabled"));
    }
    r
}

/// Without an operating system: the ISA of the bare-metal system (`bare_isa_builder`).
#[cfg(not(feature = "native"))]
fn host_isa_builder() -> Result<cranelift_codegen::isa::Builder, String> {
    bare_isa_builder()
}

/// Processor levels the bare-metal system compiles for (#585): those of `CPU_LEVELS` without the
/// AVX registers (AVX, AVX2, FMA: their state needs `XSAVE`, which the kernel does not enable).
const BARE_LEVELS: &[&str] = &["x86-64", "x86-64-v2"];

/// Level of the bare-metal code when nothing names one on a host.
pub const BARE_DEFAULT_LEVEL: &str = "x86-64-v2";

/// Code for the bare-metal system (#585): always without an operating system; on a host, when
/// `set_bare_metal_target` was called first or `VM_JIT_TARGET=bare-metal` (tests: the interpreter
/// oracle on that code; `os/mkimage`: the cache shipped in the ISO). That code is exactly the
/// kernel's: ISA `x86_64` with the extensions of a named level of `BARE_LEVELS` (`bare_level`),
/// the module of its own (`OwnModule`), float operations giving a NaN leaving native code.
pub fn bare_metal() -> bool {
    cfg!(target_os = "none") || *BARE.get_or_init(|| crate::sys::env_var("VM_JIT_TARGET").is_some_and(|v| v == "bare-metal"))
}

static BARE: OnceLock<bool> = OnceLock::new();

/// Compiles the code of the bare-metal system from now on (before any VM of the process: the
/// regions already compiled stay as they are). False if it was decided otherwise before.
pub fn set_bare_metal_target() -> bool {
    *BARE.get_or_init(|| true)
}

/// The named level of the bare-metal code: without an operating system the highest of
/// `BARE_LEVELS` the processor has; on a host `VM_JIT_CPU` if it names one of them (and the
/// processor has it: the code runs here), else `BARE_DEFAULT_LEVEL`. Part of the cache's key, so a
/// cache made for one level never serves another.
pub fn bare_level() -> Result<&'static str, String> {
    let need = |l: &str| CPU_LEVELS.iter().find(|(n, _)| *n == l).map(|(_, need)| *need);
    #[cfg(not(feature = "native"))]
    {
        BARE_LEVELS
            .iter()
            .rev()
            .copied()
            .find(|l| need(l).is_some_and(|n| n.iter().all(|f| cpu_has(f))))
            .ok_or_else(|| "no processor level for the bare-metal code".into())
    }
    #[cfg(feature = "native")]
    {
        let wanted = crate::sys::env_var("VM_JIT_CPU")
            .filter(|l| !l.is_empty() && l != "native")
            .unwrap_or_else(|| BARE_DEFAULT_LEVEL.into());
        let level = BARE_LEVELS.iter().copied().find(|l| *l == wanted).ok_or_else(|| {
            format!(
                "VM_JIT_CPU={wanted}: not a level of the bare-metal code ({})",
                BARE_LEVELS.join(", ")
            )
        })?;
        match need(level) {
            Some(n) if n.iter().all(|f| cpu_has(f)) => Ok(level),
            _ => Err(format!("{level}: not supported by this processor")),
        }
    }
}

/// The ISA of the bare-metal code: `x86_64` (not the host's triple) with the extensions of
/// `bare_level`.
fn bare_isa_builder() -> Result<cranelift_codegen::isa::Builder, String> {
    let level = bare_level()?;
    let mut b = cranelift_codegen::isa::lookup_by_name("x86_64").map_err(|e| e.to_string())?;
    let need = CPU_LEVELS.iter().find(|(n, _)| *n == level).map_or(&[][..], |(_, need)| *need);
    for f in need.iter() {
        b.enable(&cranelift_flag(f)).map_err(|e| format!("{f}: {e}"))?;
    }
    Ok(b)
}

/// Constructeur de l'ISA de la machine pour ces extensions seulement.
#[cfg(feature = "native")]
fn level_isa_builder(need: &[&str]) -> Result<cranelift_codegen::isa::Builder, String> {
    let mut b = cranelift_native::builder_with_options(false)?;
    for f in need.iter() {
        b.enable(&cranelift_flag(f)).map_err(|e| format!("{f}: {e}"))?;
    }
    Ok(b)
}

/// The ISA and options regions are compiled with.
fn module_isa() -> Option<cranelift_codegen::isa::OwnedTargetIsa> {
    let mut flags = settings::builder();
    flags.set("use_colocated_libcalls", "false").ok()?;
    flags.set("is_pic", "false").ok()?;
    flags
        .set("opt_level", crate::sys::env_var("VM_JIT_OPT").as_deref().unwrap_or("speed"))
        .ok()?;
    // le vérificateur de l'IR (actif par défaut) prend près d'un tiers du temps de compilation ;
    // VM_JIT_VERIFY=1 le remet (mise au point)
    flags
        .set(
            "enable_verifier",
            if crate::sys::env_set("VM_JIT_VERIFY") { "true" } else { "false" },
        )
        .ok()?;
    host_isa_builder().ok()?.finish(settings::Flags::new(flags)).ok()
}

/// What the machine code of a region depends on besides its instructions (key of a cache in
/// memory, `native_memory_key`): the ISA, its options and extensions, the target (bare metal: its
/// level and the NaN exits of float operations), and the size of `JitCtx` (a field added to it).
fn code_desc() -> Option<String> {
    let isa = module_isa()?;
    let isa_flags: Vec<String> = isa.isa_flags().iter().map(|f| f.to_string()).collect();
    let target = if bare_metal() {
        format!("bare-metal {} nan-exits", bare_level().ok()?)
    } else {
        "host".into()
    };
    Some(format!(
        "{} | {} | {} | {target} | ctx {}",
        isa.triple(),
        isa.flags(),
        isa_flags.join(" "),
        core::mem::size_of::<JitCtx>()
    ))
}

fn new_module() -> Option<CodeModule> {
    let isa = module_isa()?;
    #[cfg(feature = "native")]
    if !own_module() && !bare_metal() {
        return Some(CodeModule::Jit(JITModule::new(JITBuilder::with_isa(isa, default_libcall_names()))));
    }
    OwnModule::new(isa).map(CodeModule::Own)
}

/// `VM_JIT_MODULE=own`: the module of the system without an operating system, here too (tests).
#[cfg(feature = "native")]
fn own_module() -> bool {
    static OWN: OnceLock<bool> = OnceLock::new();
    *OWN.get_or_init(|| crate::sys::env_var("VM_JIT_MODULE").is_some_and(|v| v == "own"))
}

/// Instructions compilées (les autres rendent la main à l'interpréteur).
fn compiled(i: &Instr) -> bool {
    use Instr::*;
    matches!(
        i,
        Nop | Push(_)
            | IrqWanted
            | Pop
            | Dup
            | Fp
            | Add
            | Sub
            | Mul
            | Div
            | Mod
            | Neg
            | AddOvf
            | SubOvf
            | MulOvf
            | And
            | Or
            | Xor
            | Not
            | Shl
            | Shr
            | Shru
            | Eq
            | Neq
            | Gt
            | Gte
            | Lt
            | Lte
            | Jump(_)
            | JmpIfTrue(_)
            | JmpIfFalse(_)
            | JumpTable(_)
            | Alloc(_)
            | Free(_)
            | LoadLocal(_)
            | StoreLocal(_)
            | Load
            | Load8
            | Load16
            | Load32
            | Load8S
            | Load16S
            | Load32S
            | Store
            | Store8
            | Store16
            | Store32
            | Call { .. }
            | CallIndirect { .. }
            | Ret(_)
            | FAdd
            | FSub
            | FMul
            | FDiv
            | FNeg
            | FLt
            | FLte
            | FEq
            | IToF
    )
}

#[derive(Debug, Clone)]
struct BlockInfo {
    start: u64,
    /// Instructions compilées du bloc.
    len: u64,
    /// Après les `len` instructions : continuer au bloc suivant (`Some(ip)`), ou le bloc se termine
    /// par un saut, un appel, un retour, ou une instruction rendue à l'interpréteur (`None`).
    fallthrough: Option<u64>,
}

struct Region {
    root: u64,
    blocks: Vec<BlockInfo>,
}

/// Débuts de blocs à parcourir, pris dans l'ordre des adresses à partir de la racine (puis ceux
/// d'avant elle) : quand la région atteint sa taille, elle couvre le code qui suit sa racine. Une
/// fonction plus grande qu'une région (méthode traduite par le JIT des méthodes : une boucle qui
/// choisit son bloc par `pc`) ne fait donc pas repartir chaque région de son début ; sans limite
/// atteinte, les mêmes blocs que dans tout autre ordre (#315).
struct Work {
    root: u64,
    heap: alloc::collections::BinaryHeap<core::cmp::Reverse<(bool, u64)>>,
}

impl Work {
    fn new(root: u64) -> Work {
        let mut w = Work {
            root,
            heap: Default::default(),
        };
        w.push(root);
        w
    }
    fn push(&mut self, s: u64) {
        self.heap.push(core::cmp::Reverse((s < self.root, s)));
    }
    fn pop(&mut self) -> Option<u64> {
        self.heap.pop().map(|core::cmp::Reverse((_, s))| s)
    }
}

impl Region {
    /// Débuts de blocs atteints depuis `root` : cibles de sauts, suites des branches, retours
    /// d'appel, instruction qui suit une instruction rendue à l'interpréteur.
    fn discover(code: &CodeView, root: u64, limit: usize) -> Option<Region> {
        let n = code.len() as u64;
        if root >= n {
            return None;
        }
        let mut starts: BTreeSet<u64> = BTreeSet::new();
        let mut work = Work::new(root);
        let mut seen = 0usize;
        while let Some(s) = work.pop() {
            if s >= n || starts.contains(&s) {
                continue;
            }
            if seen > limit {
                continue;
            }
            starts.insert(s);
            let mut ip = s;
            loop {
                seen += 1;
                let i = &code[ip as usize];
                match i {
                    Instr::Jump(t) => {
                        work.push(*t);
                        break;
                    }
                    Instr::JmpIfTrue(t) | Instr::JmpIfFalse(t) => {
                        work.push(*t);
                        work.push(ip + 1);
                        break;
                    }
                    // les n instructions qui suivent (des sauts) et le cas par défaut
                    Instr::JumpTable(k) => {
                        for j in 0..=(*k).min(n) {
                            work.push(ip + 1 + j);
                        }
                        break;
                    }
                    Instr::Call { .. } | Instr::CallIndirect { .. } => {
                        work.push(ip + 1);
                        break;
                    }
                    Instr::Ret(_) => break,
                    _ if !compiled(i) => {
                        work.push(ip + 1);
                        break;
                    }
                    _ => {}
                }
                ip += 1;
                if ip >= n {
                    break;
                }
                if starts.contains(&ip) {
                    break;
                }
            }
        }
        // découpe : un bloc va de son début au prochain début ou au premier terminateur
        let list: Vec<u64> = starts.iter().copied().collect();
        let mut blocks = Vec::new();
        for (k, &s) in list.iter().enumerate() {
            let next = list.get(k + 1).copied().unwrap_or(n);
            let mut ip = s;
            let mut fallthrough = None;
            loop {
                if ip >= n {
                    break;
                }
                let i = &code[ip as usize];
                if !compiled(i) {
                    break;
                }
                ip += 1;
                if matches!(
                    i,
                    Instr::Jump(_)
                        | Instr::JmpIfTrue(_)
                        | Instr::JmpIfFalse(_)
                        | Instr::JumpTable(_)
                        | Instr::Call { .. }
                        | Instr::CallIndirect { .. }
                        | Instr::Ret(_)
                ) {
                    if matches!(i, Instr::JmpIfTrue(_) | Instr::JmpIfFalse(_)) && ip < n {
                        fallthrough = Some(ip);
                    }
                    break;
                }
                if ip == next {
                    fallthrough = Some(ip);
                    break;
                }
            }
            blocks.push(BlockInfo {
                start: s,
                len: ip - s,
                fallthrough,
            });
        }
        Some(Region { root, blocks })
    }
}

/// Checks of a block's entry (#759): countdown above `cd`, `sp - fp >= need`, `sp + peak <= mem_len`.
#[derive(Clone, Copy)]
struct EntryChecks {
    cd: u64,
    need: i64,
    peak: i64,
}

/// Largest countdown and stack needs of a block whose checks its predecessors make: beyond, the block
/// checks at its own entry (a long chain would hand the end of a slice to the interpreter earlier).
const HOIST_MAX_COUNT: u64 = 256;
const HOIST_MAX_CELLS: i64 = 1 << 16;

/// Génération d'une région.
struct Gen<'a, 'b> {
    b: &'a mut FunctionBuilder<'b>,
    ptr: Type,
    code: &'a CodeView,
    region: &'a Region,
    /// unité de code ajouté de la région ([début, fin) dans le code compilé, (0, 0) : aucune) et
    /// base réelle (paramètre) : une adresse de l'unité vaut `base + (adresse - début)`
    unit: (u64, u64),
    basev: Value,
    ctxp: Value,
    mem: Value,
    mem_len: Value,
    sp: Variable,
    fp: Variable,
    countdown: Variable,
    blocks: BTreeMap<u64, Block>,
    /// Body of each block, after the checks of its entry (#759): reached directly by the forward
    /// jumps and fall-throughs of the region whose source block checked the body's needs (`hoisted`)
    bodies: BTreeMap<u64, Block>,
    /// Checks made at each block's entry (countdown, stack depth and room), for the block and for the
    /// blocks reached from it by hoisted edges
    reqs: BTreeMap<u64, EntryChecks>,
    /// Edges (source block, target block) whose target's checks are made by the source's entry
    hoisted: BTreeSet<(u64, u64)>,
    /// Start of the block being generated
    cur_start: u64,
    /// Cibles hors région : sorties générées après les blocs, une fois leurs branches terminées.
    exit_blocks: BTreeMap<u64, Block>,
    /// Sortie commune : paramètres (ip, compte à rebours, code) ; sp et fp par les variables.
    exit: Block,
    /// Bloc en cours vérifié d'un coup (profondeur et place de pile) : pas de garde par instruction.
    prechecked: bool,
    /// Accès à adresse constante (`Push K` juste avant) du bloc en cours dont la borne est vérifiée
    /// une fois à l'entrée du bloc (#427) : ip de l'instruction `Load*` / `Store*`.
    const_ok: BTreeSet<u64>,
    /// Bound of the block's memory accesses (`const_guard`): `8 (sp0 - need)` is at least the
    /// widest access (`w`, or `c + w` fused), so each access bound is one unsigned compare.
    low_ok: bool,
    /// Valeurs des cellules locales (`LoadLocal`/`StoreLocal` k) déjà en registre dans le bloc en
    /// cours (#427) : une relecture les reprend ; oubliées par toute instruction qui peut écrire en
    /// mémoire (`may_write`). L'écriture d'un `StoreLocal` reste faite (les sorties lisent la mémoire).
    locals: BTreeMap<i64, Value>,
    /// Pile du bloc en cours : `sp` = `sp0 + d` (d connu à la compilation) ; bases d'adresses de
    /// `sp0` et de `fp` (constants dans un bloc) ; `sp0 * 8`.
    sp0: Value,
    d: i64,
    spbase: Value,
    fpbase: Value,
    sp0x8: Value,
    /// Accès aux octets (adresses quelconques, sans alignement).
    byte_flags: MemFlags,
    /// Valeurs connues au sommet de la pile dans le bloc en cours ; vrai : pas encore écrite en
    /// mémoire (les cellules sous le cache sont à jour en mémoire).
    cache: Vec<(Value, bool)>,
    /// Fin (compilée) du bloc en cours : pour rendre au compte à rebours les instructions non faites.
    block_end: u64,
    flags: MemFlags,
    /// Code of the bare-metal system (`bare_metal`): a float operation whose result is a NaN
    /// leaves native code before the instruction.
    nan_exit: bool,
}

impl<'a, 'b> Gen<'a, 'b> {
    fn new(b: &'a mut FunctionBuilder<'b>, ptr: Type, code: &'a CodeView, region: &'a Region, unit: (u64, u64)) -> Self {
        let sp = b.declare_var(types::I64);
        let fp = b.declare_var(types::I64);
        let countdown = b.declare_var(types::I64);
        let dummy = Value::from_u32(0);
        Gen {
            b,
            ptr,
            code,
            region,
            unit,
            nan_exit: bare_metal(),
            basev: dummy,
            ctxp: dummy,
            mem: dummy,
            mem_len: dummy,
            sp,
            fp,
            countdown,
            blocks: BTreeMap::new(),
            bodies: BTreeMap::new(),
            reqs: BTreeMap::new(),
            hoisted: BTreeSet::new(),
            cur_start: 0,
            exit_blocks: BTreeMap::new(),
            exit: Block::from_u32(0),
            prechecked: false,
            const_ok: BTreeSet::new(),
            low_ok: false,
            locals: BTreeMap::new(),
            sp0: dummy,
            d: 0,
            spbase: dummy,
            fpbase: dummy,
            sp0x8: dummy,
            cache: Vec::new(),
            block_end: 0,
            flags: MemFlags::trusted(),
            byte_flags: {
                let mut f = MemFlags::new();
                f.set_notrap();
                f
            },
        }
    }

    fn generate(&mut self) {
        let entry = self.b.create_block();
        self.b.append_block_params_for_function_params(entry);
        self.b.switch_to_block(entry);
        let params = self.b.block_params(entry).to_vec();
        self.ctxp = params[0];
        let which = params[1];
        self.basev = params[2];
        let f = self.flags;
        self.mem = self.b.ins().load(self.ptr, f, self.ctxp, OFF_MEM);
        self.mem_len = self.b.ins().load(types::I64, f, self.ctxp, OFF_LEN);
        let sp = self.b.ins().load(types::I64, f, self.ctxp, OFF_SP);
        let fp = self.b.ins().load(types::I64, f, self.ctxp, OFF_FP);
        let cd = self.b.ins().load(types::I64, f, self.ctxp, OFF_COUNTDOWN);
        self.b.def_var(self.sp, sp);
        self.b.def_var(self.fp, fp);
        self.b.def_var(self.countdown, cd);
        for bl in &self.region.blocks {
            let blk = self.b.create_block();
            self.blocks.insert(bl.start, blk);
            let body = self.b.create_block();
            self.bodies.insert(bl.start, body);
        }
        self.plan_checks();
        self.exit = self.b.create_block();
        self.b.append_block_param(self.exit, types::I64);
        self.b.append_block_param(self.exit, types::I64);
        self.b.append_block_param(self.exit, types::I64);
        // table d'entrées : numéro de bloc -> bloc
        let calls: Vec<_> = self
            .region
            .blocks
            .iter()
            .map(|bl| self.b.func.dfg.block_call(self.blocks[&bl.start], &[]))
            .collect();
        // défaut : un appel de bloc à part (le constructeur SSA complète chaque liste d'arguments)
        let first = self.blocks[&self.region.blocks[0].start];
        let def = self.b.func.dfg.block_call(first, &[]);
        let jt = self.b.create_jump_table(JumpTableData::new(def, &calls));
        let idx = self.b.ins().ireduce(types::I32, which);
        self.b.ins().br_table(idx, jt);
        let blocks = self.region.blocks.clone();
        for bl in &blocks {
            self.gen_block(bl);
        }
        for (ip, block) in core::mem::take(&mut self.exit_blocks) {
            self.b.switch_to_block(block);
            let cd = self.b.use_var(self.countdown);
            let ipv = self.ipv(ip);
            let r = self.b.ins().iconst(types::I64, EXIT_DISPATCH as i64);
            // sp et fp viennent des prédécesseurs, pas de l'état statique du dernier bloc généré.
            self.b.ins().jump(self.exit, &[ipv.into(), cd.into(), r.into()]);
        }
        // sortie commune : état écrit, code rendu
        self.b.switch_to_block(self.exit);
        let ps = self.b.block_params(self.exit).to_vec();
        let f = self.flags;
        let sp = self.b.use_var(self.sp);
        let fp = self.fp();
        self.b.ins().store(f, sp, self.ctxp, OFF_SP);
        self.b.ins().store(f, fp, self.ctxp, OFF_FP);
        self.b.ins().store(f, ps[0], self.ctxp, OFF_IP);
        self.b.ins().store(f, ps[1], self.ctxp, OFF_COUNTDOWN);
        self.b.ins().return_(&[ps[2]]);
    }

    // --- accès à la pile (cellules) ---
    fn cell_addr(&mut self, cell: Value) -> Value {
        let off = self.b.ins().ishl_imm(cell, 3);
        let off = if self.ptr == types::I64 {
            off
        } else {
            self.b.ins().ireduce(self.ptr, off)
        };
        self.b.ins().iadd(self.mem, off)
    }
    fn write_cell(&mut self, cell: Value, v: Value) {
        let a = self.cell_addr(cell);
        self.b.ins().store(self.flags, v, a, 0);
    }
    /// `sp` courant (valeur).
    fn sp(&mut self) -> Value {
        if self.d == 0 {
            self.sp0
        } else {
            self.b.ins().iadd_imm(self.sp0, self.d)
        }
    }
    /// La variable `sp` reçoit le `sp` courant (avant une sortie ou un saut).
    fn sync(&mut self) {
        let v = self.sp();
        self.b.def_var(self.sp, v);
    }
    /// Début d'un bloc : `sp`, `fp` et leurs bases relus.
    fn start_state(&mut self) {
        self.sp0 = self.b.use_var(self.sp);
        self.d = 0;
        self.sp0x8 = self.b.ins().ishl_imm(self.sp0, 3);
        let o = self.offset_ptr(self.sp0x8);
        self.spbase = self.b.ins().iadd(self.mem, o);
        let fp = self.b.use_var(self.fp);
        let f8 = self.b.ins().ishl_imm(fp, 3);
        let o = self.offset_ptr(f8);
        self.fpbase = self.b.ins().iadd(self.mem, o);
    }
    fn offset_ptr(&mut self, v: Value) -> Value {
        if self.ptr == types::I64 {
            v
        } else {
            self.b.ins().ireduce(self.ptr, v)
        }
    }
    /// Cellule de pile `sp0 + d + off` (offset immédiat).
    fn stack_load(&mut self, off: i64) -> Value {
        self.b.ins().load(types::I64, self.flags, self.spbase, ((self.d + off) * 8) as i32)
    }
    fn stack_store(&mut self, off: i64, v: Value) {
        self.b.ins().store(self.flags, v, self.spbase, ((self.d + off) * 8) as i32);
    }
    fn fp(&mut self) -> Value {
        self.b.use_var(self.fp)
    }

    /// Adresse de code `ip` (relogée si elle est dans l'unité de la région).
    fn ipv(&mut self, ip: u64) -> Value {
        if ip >= self.unit.0 && ip < self.unit.1 {
            self.b.ins().iadd_imm(self.basev, (ip - self.unit.0) as i64)
        } else {
            self.b.ins().iconst(types::I64, ip as i64)
        }
    }

    /// Rend la main à l'interpréteur avant l'instruction `ip` (état d'avant l'instruction) si
    /// `cond` est vrai.
    fn guard_exit(&mut self, cond: Value, ip: u64) {
        let cont = self.b.create_block();
        if !self.cache.iter().any(|e| e.1) {
            // rien en registre : sortie directe (moins d'IR à compiler)
            let undone = (self.block_end - ip) as i64;
            let cd = self.b.use_var(self.countdown);
            let cd = self.b.ins().iadd_imm(cd, undone);
            let ipv = self.ipv(ip);
            let r = self.b.ins().iconst(types::I64, EXIT_INTERP as i64);
            let exit = self.exit;
            self.sync();
            self.b.ins().brif(cond, exit, &[ipv.into(), cd.into(), r.into()], cont, &[]);
            self.b.switch_to_block(cont);
            return;
        }
        let cold = self.b.create_block();
        self.b.set_cold_block(cold);
        self.sync();
        self.b.ins().brif(cond, cold, &[], cont, &[]);
        // chemin froid : valeurs gardées en registre écrites, puis sortie
        self.b.switch_to_block(cold);
        self.store_dirty();
        // instructions du bloc pas encore faites : rendues au compte à rebours
        let undone = (self.block_end - ip) as i64;
        let cd = self.b.use_var(self.countdown);
        let cd = self.b.ins().iadd_imm(cd, undone);
        let ipv = self.ipv(ip);
        let r = self.b.ins().iconst(types::I64, EXIT_INTERP as i64);
        let exit = self.exit;
        self.b.ins().jump(exit, &[ipv.into(), cd.into(), r.into()]);
        self.b.switch_to_block(cont);
    }

    /// Écrit l'état et rend `code`.
    fn leave(&mut self, ip: u64, countdown: Value, code: u64) {
        let ipv = self.ipv(ip);
        self.leave_to(ipv, countdown, code);
    }
    fn leave_to(&mut self, ip: Value, countdown: Value, code: u64) {
        self.flush();
        self.sync();
        let r = self.b.ins().iconst(types::I64, code as i64);
        let exit = self.exit;
        self.b.ins().jump(exit, &[ip.into(), countdown.into(), r.into()]);
    }

    /// Même chose avec un `ip` calculé (retours).
    fn leave_dyn(&mut self, ip: Value, code: u64) {
        let cd = self.b.use_var(self.countdown);
        self.leave_to(ip, cd, code);
    }

    /// `n` valeurs dépilables (sp - fp >= n), sinon interpréteur.
    fn need(&mut self, n: u64, ip: u64) {
        if n == 0 || self.prechecked {
            return;
        }
        let sp = self.sp();
        let fp = self.fp();
        let depth = self.b.ins().isub(sp, fp);
        let bad = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, depth, n as i64);
        self.guard_exit(bad, ip);
    }
    /// Place pour `n` cellules (sp + n <= mem_len), sinon interpréteur.
    fn room(&mut self, n: u64, ip: u64) {
        if self.prechecked {
            return;
        }
        let sp = self.sp();
        let end = self.b.ins().iadd_imm(sp, n as i64);
        let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThan, end, self.mem_len);
        self.guard_exit(bad, ip);
    }

    /// Dépile (après `need`).
    fn pop(&mut self) -> Value {
        self.d -= 1;
        match self.cache.pop() {
            Some((v, _)) => v,
            None => self.stack_load(0),
        }
    }
    /// Empile (après `room`) : la valeur reste en registre (écrite plus tard par `flush`).
    fn push(&mut self, v: Value) {
        self.d += 1;
        self.cache.push((v, true));
    }
    /// Écrit en mémoire les valeurs du cache qui n'y sont pas encore (sans changer le cache : chemins
    /// froids des sorties).
    fn store_dirty(&mut self) {
        let n = self.cache.len() as i64;
        for i in 0..self.cache.len() {
            let (v, dirty) = self.cache[i];
            if dirty {
                self.stack_store(i as i64 - n, v);
            }
        }
    }
    /// Écrit les valeurs gardées en registre : la mémoire de la pile est à jour.
    fn flush(&mut self) {
        self.store_dirty();
        for e in &mut self.cache {
            e.1 = false;
        }
    }
    /// Valeur à `depth` sous le sommet (0 = sommet), sans dépiler (après `need`).
    fn peek(&mut self, depth: usize) -> Value {
        if depth < self.cache.len() {
            return self.cache[self.cache.len() - 1 - depth].0;
        }
        self.stack_load(-(depth as i64) - 1)
    }

    fn gen_block(&mut self, bl: &BlockInfo) {
        let blk = self.blocks[&bl.start];
        self.b.switch_to_block(blk);
        self.cache.clear();
        self.start_state();
        self.block_end = bl.start + bl.len;
        if bl.len == 0 {
            // bloc vide : l'instruction du début n'est pas compilée
            self.gen_helper(bl.start);
            return;
        }
        // entry checks (#759), for this block and for the blocks its hoisted edges reach: exact count
        // (all of them or the interpreter), stack depth and room (failure: the interpreter resumes at
        // the start of the block and stops at the right instruction)
        self.cur_start = bl.start;
        let req = self.reqs[&bl.start];
        let cd = self.b.use_var(self.countdown);
        let short = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, cd, req.cd as i64);
        let exit = self.b.create_block();
        self.b.set_cold_block(exit);
        let go = self.b.create_block();
        self.b.ins().brif(short, exit, &[], go, &[]);
        self.b.switch_to_block(exit);
        let cd2 = self.b.use_var(self.countdown);
        self.leave(bl.start, cd2, EXIT_INTERP);
        self.b.switch_to_block(go);
        // the countdown is not yet lowered here: a guard exit gives back nothing
        self.prechecked = false;
        self.block_end = bl.start;
        self.need(req.need.max(0) as u64, bl.start);
        self.room(req.peak.max(0) as u64, bl.start);
        let body = self.bodies[&bl.start];
        self.sync();
        self.b.ins().jump(body, &[]);
        // body: also reached by the hoisted edges, whose source made the checks above
        self.b.switch_to_block(body);
        self.start_state();
        let cd3 = self.b.use_var(self.countdown);
        let ncd = self.b.ins().iadd_imm(cd3, -(bl.len as i64));
        self.b.def_var(self.countdown, ncd);
        self.block_end = bl.start + bl.len;
        let instrs: Vec<Instr> = (bl.start..bl.start + bl.len).map(|ip| self.code[ip as usize]).collect();
        let (need, _, neg) = stack_needs(&instrs);
        if neg > 0 {
            // arguments lus (LoadLocal/StoreLocal négatifs) : un cadre (fp >= 3) qui en a assez
            let fp = self.fp();
            let z = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, fp, 3);
            self.guard_exit(z, bl.start);
            let nargs = self.b.ins().load(types::I64, self.flags, self.fpbase, -8);
            let bad = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, nargs, neg as i64);
            self.guard_exit(bad, bl.start);
        }
        self.const_guard(&instrs, bl.start, need);
        self.prechecked = true;

        let mut ip = bl.start;
        let end = bl.start + bl.len;
        self.locals.clear();
        while ip < end {
            if may_write(&self.code[ip as usize]) {
                self.locals.clear();
            }
            if let Some(n) = self.fused_access(ip, end) {
                ip += n;
                continue;
            }
            let i = self.code[ip as usize];
            let terminated = self.gen_instr(i, ip);
            ip += 1;
            if terminated {
                return;
            }
        }
        match bl.fallthrough {
            Some(next) => {
                let t = self.edge_block(next);
                self.flush();
                self.sync();
                self.b.ins().jump(t, &[]);
            }
            None => {
                // le bloc s'arrête avant une instruction non compilée
                self.gen_helper(end);
            }
        }
    }

    /// Instruction non compilée à `ip` : par `jit_step` (sans quitter le code natif) si possible,
    /// sinon sortie vers l'interpréteur. Après `jit_step`, on continue au bloc suivant si
    /// l'exécution y est (pas de livraison d'interruption, pas de saut).
    fn gen_helper(&mut self, ip: u64) {
        let cd = self.b.use_var(self.countdown);
        if (ip as usize) >= self.code.len() || !by_helper(&self.code[ip as usize]) || crate::sys::env_set("VM_JIT_NOHELPER") {
            self.leave(ip, cd, EXIT_INTERP);
            return;
        }
        let f = self.flags;
        self.flush();
        self.sync();
        if self.code[ip as usize] == Instr::Sti
            && (ip as usize + 1) < self.code.len()
            && self.code[ip as usize + 1] == Instr::Cli
            && !crate::sys::env_set("VM_JIT_NOSTICLI")
        {
            // fenêtre sans effet : deux instructions comptées, suite après `Cli`
            let fptr = self.b.ins().load(self.ptr, f, self.ctxp, OFF_STI_CLI);
            let mut sig = cranelift_codegen::ir::Signature::new(self.b.func.signature.call_conv);
            sig.params.push(AbiParam::new(self.ptr));
            sig.params.push(AbiParam::new(types::I64));
            sig.returns.push(AbiParam::new(types::I64));
            let sigref = self.b.import_signature(sig);
            let inst = self.b.ins().call_indirect(sigref, fptr, &[self.ctxp, cd]);
            let quiet = self.b.inst_results(inst)[0];
            let yes = self.b.create_block();
            let no = self.b.create_block();
            self.b.ins().brif(quiet, yes, &[], no, &[]);
            self.b.switch_to_block(yes);
            let ncd = self.b.ins().iadd_imm(cd, -2);
            self.b.def_var(self.countdown, ncd);
            let next = self.target_block(ip + 2);
            self.b.ins().jump(next, &[]);
            self.b.switch_to_block(no);
        }
        let sp = self.sp();
        let fp = self.fp();
        self.b.ins().store(f, sp, self.ctxp, OFF_SP);
        self.b.ins().store(f, fp, self.ctxp, OFF_FP);
        self.b.ins().store(f, cd, self.ctxp, OFF_COUNTDOWN);
        let ipv = self.ipv(ip);
        self.b.ins().store(f, ipv, self.ctxp, OFF_IP);
        let bulk = match self.code[ip as usize] {
            Instr::MemCopy => Some(0),
            Instr::MemFill => Some(1),
            _ => None,
        };
        if let Some(fill) = bulk
            && !crate::sys::env_set("VM_JIT_NOBULK")
        {
            // copie ou remplissage court : sans l'interpréteur (trois opérandes ôtés, une instruction)
            let fptr = self.b.ins().load(self.ptr, f, self.ctxp, OFF_BULK);
            let mut sig = cranelift_codegen::ir::Signature::new(self.b.func.signature.call_conv);
            sig.params.push(AbiParam::new(self.ptr));
            sig.params.push(AbiParam::new(types::I64));
            sig.params.push(AbiParam::new(types::I64));
            sig.returns.push(AbiParam::new(types::I64));
            let sigref = self.b.import_signature(sig);
            let kind = self.b.ins().iconst(types::I64, fill);
            let inst = self.b.ins().call_indirect(sigref, fptr, &[self.ctxp, kind, cd]);
            let done = self.b.inst_results(inst)[0];
            let yes = self.b.create_block();
            let no = self.b.create_block();
            self.b.ins().brif(done, yes, &[], no, &[]);
            self.b.switch_to_block(yes);
            let nsp = self.b.ins().iadd_imm(sp, -3);
            self.b.def_var(self.sp, nsp);
            let ncd = self.b.ins().iadd_imm(cd, -1);
            self.b.def_var(self.countdown, ncd);
            let next = self.target_block(ip + 1);
            self.b.ins().jump(next, &[]);
            self.b.switch_to_block(no);
        }
        let fptr = self.b.ins().load(self.ptr, f, self.ctxp, OFF_STEP);
        let mut sig = cranelift_codegen::ir::Signature::new(self.b.func.signature.call_conv);
        sig.params.push(AbiParam::new(self.ptr));
        sig.returns.push(AbiParam::new(types::I64));
        let sigref = self.b.import_signature(sig);
        let inst = self.b.ins().call_indirect(sigref, fptr, &[self.ctxp]);
        let code = self.b.inst_results(inst)[0];
        let ipnow = self.b.ins().load(types::I64, f, self.ctxp, OFF_IP);
        let after = self.ipv(ip + 1);
        let here = self.b.ins().icmp(IntCC::Equal, ipnow, after);
        let disp = self.b.ins().icmp_imm(IntCC::Equal, code, EXIT_DISPATCH as i64);
        let ok = self.b.ins().band(here, disp);
        let cont = self.b.create_block();
        let up = self.b.create_block();
        self.b.ins().brif(ok, cont, &[], up, &[]);
        self.b.switch_to_block(up);
        self.b.ins().return_(&[code]);
        self.b.switch_to_block(cont);
        let nsp = self.b.ins().load(types::I64, f, self.ctxp, OFF_SP);
        let nfp = self.b.ins().load(types::I64, f, self.ctxp, OFF_FP);
        let ncd = self.b.ins().load(types::I64, f, self.ctxp, OFF_COUNTDOWN);
        self.b.def_var(self.sp, nsp);
        self.b.def_var(self.fp, nfp);
        self.b.def_var(self.countdown, ncd);
        // état statique du bloc : celui relu (sinon une sortie créée ici réécrirait l'ancien sp)
        self.sp0 = nsp;
        self.d = 0;
        self.cache.clear();
        let next = self.target_block(ip + 1);
        self.b.ins().jump(next, &[]);
    }

    /// Target of a jump or fall-through of the current block: the body of a block whose checks the
    /// current block's entry made (`plan_checks`), else its entry.
    fn edge_block(&mut self, ip: u64) -> Block {
        if self.hoisted.contains(&(self.cur_start, ip)) {
            return self.bodies[&ip];
        }
        self.target_block(ip)
    }

    /// Checks of each block's entry (#759). A forward jump or fall-through to a block of the region
    /// (not a helper's continuation, a call's return or a back jump, which reach the target's entry)
    /// is hoisted when the target's own checks are small: the source's entry then checks, on its
    /// entry state, everything the target's body needs (the target's depth and room shifted by the
    /// source's stack effect, the countdown for both blocks), so a loop checks once per iteration,
    /// at its head (the target of its back jump). Computed from the last block back, forward edges
    /// only (no cycle).
    fn plan_checks(&mut self) {
        let n = self.code.len() as u64;
        let blocks = self.region.blocks.clone();
        for bl in blocks.iter().rev() {
            let instrs: Vec<Instr> = (bl.start..bl.start + bl.len).map(|ip| self.code[ip as usize]).collect();
            let (need, peak, _) = stack_needs(&instrs);
            let delta: i64 = instrs.iter().map(|i| effect(i).1).sum();
            let mut req = EntryChecks {
                cd: bl.len,
                need: need as i64,
                peak: peak as i64,
            };
            let last = bl.start + bl.len.max(1) - 1;
            let succs: Vec<u64> = match instrs.last() {
                None => Vec::new(),
                Some(Instr::Jump(t)) if *t < n => vec![*t],
                Some(Instr::JmpIfTrue(t) | Instr::JmpIfFalse(t)) if *t < n => vec![*t, last + 1],
                Some(Instr::JumpTable(k)) if *k < n && last + 1 + k < n => (0..=*k).map(|j| last + 1 + j).collect(),
                _ => bl.fallthrough.into_iter().collect(),
            };
            for t in succs {
                let Some(r) = self.reqs.get(&t).copied() else { continue };
                if t <= bl.start || r.cd > HOIST_MAX_COUNT || r.need > HOIST_MAX_CELLS || r.peak > HOIST_MAX_CELLS {
                    continue;
                }
                self.hoisted.insert((bl.start, t));
                req.cd = req.cd.max(bl.len + r.cd);
                req.need = req.need.max(r.need - delta);
                req.peak = req.peak.max(delta + r.peak);
            }
            if bl.len == 0 {
                // a helper's block: reached only at its entry
                req.cd = u64::MAX / 4;
            }
            self.reqs.insert(bl.start, req);
        }
    }

    fn target_block(&mut self, ip: u64) -> Block {
        match self.blocks.get(&ip) {
            Some(b) => *b,
            None => *self.exit_blocks.entry(ip).or_insert_with(|| self.b.create_block()),
        }
    }

    fn bool64(&mut self, c: Value) -> Value {
        self.b.ins().uextend(types::I64, c)
    }

    /// Code d'une instruction ; vrai si elle termine le bloc (saut, appel, retour).
    fn gen_instr(&mut self, i: Instr, ip: u64) -> bool {
        use Instr::*;
        let n = self.code.len() as u64;
        match i {
            Nop => {}
            Push(v) => {
                self.room(1, ip);
                let c = self.b.ins().iconst(types::I64, v as i64);
                self.push(c);
            }
            Pop => {
                self.need(1, ip);
                self.pop();
            }
            Dup => {
                self.need(1, ip);
                self.room(1, ip);
                let v = self.peek(0);
                self.push(v);
            }
            Fp => {
                self.room(1, ip);
                let fp = self.fp();
                self.push(fp);
            }
            IrqWanted => {
                // poll at a safe point, with no effect on the stack or the countdown (#761): in line,
                // `pending & handled != 0` read from the VM; the helper (`Vm::irq_wanted`, which also
                // polls the interrupt key) only on the rare path where a key is armed
                self.room(1, ip);
                let f = self.flags;
                let irq = self.b.ins().load(self.ptr, f, self.ctxp, OFF_IRQ_WORDS);
                let key = self.b.ins().load(types::I64, f, irq, OFF_IRQ_KEY);
                let cold = self.b.create_block();
                let inline = self.b.create_block();
                let join = self.b.create_block();
                self.b.append_block_param(join, types::I64);
                self.b.set_cold_block(cold);
                self.b.ins().brif(key, cold, &[], inline, &[]);
                self.b.switch_to_block(cold);
                let fptr = self.b.ins().load(self.ptr, f, self.ctxp, OFF_IRQ_WANTED);
                let mut sig = cranelift_codegen::ir::Signature::new(self.b.func.signature.call_conv);
                sig.params.push(AbiParam::new(self.ptr));
                sig.returns.push(AbiParam::new(types::I64));
                let sigref = self.b.import_signature(sig);
                let inst = self.b.ins().call_indirect(sigref, fptr, &[self.ctxp]);
                let w = self.b.inst_results(inst)[0];
                self.b.ins().jump(join, &[w.into()]);
                self.b.switch_to_block(inline);
                let pending = self.b.ins().load(types::I64, f, irq, OFF_IRQ_PENDING);
                let handled = self.b.ins().load(types::I64, f, irq, OFF_IRQ_HANDLED);
                let both = self.b.ins().band(pending, handled);
                let c = self.b.ins().icmp_imm(IntCC::NotEqual, both, 0);
                let w = self.bool64(c);
                self.b.ins().jump(join, &[w.into()]);
                self.b.switch_to_block(join);
                let w = self.b.block_params(join)[0];
                self.push(w);
            }
            Add | Sub | Mul => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let (r, of) = match i {
                    Add => self.b.ins().sadd_overflow(av, bv),
                    Sub => self.b.ins().ssub_overflow(av, bv),
                    _ => self.b.ins().smul_overflow(av, bv),
                };
                self.guard_exit(of, ip);
                self.pop();
                self.pop();
                self.push(r);
            }
            AddOvf | SubOvf | MulOvf => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let (r, of) = match i {
                    AddOvf => self.b.ins().sadd_overflow(av, bv),
                    SubOvf => self.b.ins().ssub_overflow(av, bv),
                    _ => self.b.ins().smul_overflow(av, bv),
                };
                // pas de place à prendre en plus : 2 dépilés, 2 empilés
                self.pop();
                self.pop();
                self.push(r);
                let f = self.bool64(of);
                self.push(f);
            }
            Div | Mod => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let zero = self.b.ins().icmp_imm(IntCC::Equal, bv, 0);
                let m1 = self.b.ins().icmp_imm(IntCC::Equal, bv, -1);
                let min = self.b.ins().icmp_imm(IntCC::Equal, av, i64::MIN);
                let of = self.b.ins().band(m1, min);
                let bad = self.b.ins().bor(zero, of);
                self.guard_exit(bad, ip);
                let r = if i == Div {
                    self.b.ins().sdiv(av, bv)
                } else {
                    self.b.ins().srem(av, bv)
                };
                self.pop();
                self.pop();
                self.push(r);
            }
            Neg => {
                self.need(1, ip);
                let av = self.peek(0);
                let min = self.b.ins().icmp_imm(IntCC::Equal, av, i64::MIN);
                self.guard_exit(min, ip);
                let r = self.b.ins().ineg(av);
                self.pop();
                self.push(r);
            }
            And | Or | Xor | Eq | Neq | Gt | Gte | Lt | Lte => {
                self.need(2, ip);
                let bv = self.pop();
                let av = self.pop();
                let r = match i {
                    And => self.b.ins().band(av, bv),
                    Or => self.b.ins().bor(av, bv),
                    Xor => self.b.ins().bxor(av, bv),
                    _ => {
                        let cc = match i {
                            Eq => IntCC::Equal,
                            Neq => IntCC::NotEqual,
                            Gt => IntCC::SignedGreaterThan,
                            Gte => IntCC::SignedGreaterThanOrEqual,
                            Lt => IntCC::SignedLessThan,
                            _ => IntCC::SignedLessThanOrEqual,
                        };
                        let c = self.b.ins().icmp(cc, av, bv);
                        self.bool64(c)
                    }
                };
                self.push(r);
            }
            Not => {
                self.need(1, ip);
                let av = self.pop();
                let c = self.b.ins().icmp_imm(IntCC::Equal, av, 0);
                let r = self.bool64(c);
                self.push(r);
            }
            // flottants : bits IEEE dans les mots de la pile (bitcast, sans aller-retour mémoire)
            // Without an operating system the interpreter computes floats in software (the kernel
            // is built without SSE): a NaN it makes is 0x7ff8..., the processor's is 0xfff8...,
            // and `x - NaN` flips the sign of the NaN in software. Native code computes, and a
            // NaN result goes back to the interpreter before the instruction: same bits. The host
            // makes the same code in its bare-metal mode (`bare_metal`: the shipped cache, #585).
            FAdd | FSub | FMul | FDiv if self.nan_exit => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let fa = self.b.ins().bitcast(types::F64, MemFlags::new(), av);
                let fb = self.b.ins().bitcast(types::F64, MemFlags::new(), bv);
                let f = match i {
                    FAdd => self.b.ins().fadd(fa, fb),
                    FSub => self.b.ins().fsub(fa, fb),
                    FMul => self.b.ins().fmul(fa, fb),
                    _ => self.b.ins().fdiv(fa, fb),
                };
                let nan = self.b.ins().fcmp(FloatCC::Unordered, f, f);
                self.guard_exit(nan, ip);
                let r = self.b.ins().bitcast(types::I64, MemFlags::new(), f);
                self.pop();
                self.pop();
                self.push(r);
            }
            // (the arithmetic of the bare-metal system is the arm above)
            FAdd | FSub | FMul | FDiv | FLt | FLte | FEq => {
                self.need(2, ip);
                let bv = self.pop();
                let av = self.pop();
                let fa = self.b.ins().bitcast(types::F64, MemFlags::new(), av);
                let fb = self.b.ins().bitcast(types::F64, MemFlags::new(), bv);
                let r = match i {
                    FAdd | FSub | FMul | FDiv => {
                        let f = match i {
                            FAdd => self.b.ins().fadd(fa, fb),
                            FSub => self.b.ins().fsub(fa, fb),
                            FMul => self.b.ins().fmul(fa, fb),
                            _ => self.b.ins().fdiv(fa, fb),
                        };
                        self.b.ins().bitcast(types::I64, MemFlags::new(), f)
                    }
                    _ => {
                        let cc = match i {
                            FLt => FloatCC::LessThan,
                            FLte => FloatCC::LessThanOrEqual,
                            _ => FloatCC::Equal,
                        };
                        let c = self.b.ins().fcmp(cc, fa, fb);
                        self.bool64(c)
                    }
                };
                self.push(r);
            }
            FNeg | IToF => {
                self.need(1, ip);
                let av = self.pop();
                let f = if i == FNeg {
                    let fa = self.b.ins().bitcast(types::F64, MemFlags::new(), av);
                    self.b.ins().fneg(fa)
                } else {
                    self.b.ins().fcvt_from_sint(types::F64, av)
                };
                let r = self.b.ins().bitcast(types::I64, MemFlags::new(), f);
                self.push(r);
            }
            Shl | Shr | Shru => {
                self.need(2, ip);
                let nv = self.peek(0);
                // a constant count below 64 (`Push n; Shl`): no guard (it would be a test of a constant)
                if !self.iconst_of(nv).is_some_and(|n| (0..64).contains(&n)) {
                    let big = self.b.ins().icmp_imm(IntCC::UnsignedGreaterThanOrEqual, nv, 64);
                    self.guard_exit(big, ip);
                }
                let av = self.peek(1);
                let r = match i {
                    Shl => self.b.ins().ishl(av, nv),
                    Shr => self.b.ins().sshr(av, nv),
                    _ => self.b.ins().ushr(av, nv),
                };
                self.pop();
                self.pop();
                self.push(r);
            }
            Jump(t) => {
                if t >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                let tb = self.edge_block(t);
                self.flush();
                self.sync();
                self.b.ins().jump(tb, &[]);
                return true;
            }
            JmpIfTrue(t) | JmpIfFalse(t) => {
                self.need(1, ip);
                if t >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                let c = self.pop();
                let tb = self.edge_block(t);
                let fb = self.edge_block(ip + 1);
                self.flush();
                self.sync();
                if matches!(i, JmpIfTrue(_)) {
                    self.b.ins().brif(c, tb, &[], fb, &[]);
                } else {
                    self.b.ins().brif(c, fb, &[], tb, &[]);
                }
                return true;
            }
            JumpTable(k) => {
                self.need(1, ip);
                // cibles hors du code : l'interpréteur (erreur au même endroit)
                if k >= n || ip + 1 + k >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                let iv = self.pop();
                let calls: Vec<_> = (0..k)
                    .map(|j| {
                        let tb = self.edge_block(ip + 1 + j);
                        self.b.func.dfg.block_call(tb, &[])
                    })
                    .collect();
                let db = self.edge_block(ip + 1 + k);
                let def = self.b.func.dfg.block_call(db, &[]);
                self.flush();
                self.sync();
                // index sur 32 bits : hors de [0, k) (négatif compris), le défaut (k)
                let inside = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, iv, k as i64);
                let lo = self.b.ins().ireduce(types::I32, iv);
                let kv = self.b.ins().iconst(types::I32, k as i64);
                let idx = self.b.ins().select(inside, lo, kv);
                let jt = self.b.create_jump_table(JumpTableData::new(def, &calls));
                self.b.ins().br_table(idx, jt);
                return true;
            }
            Alloc(k) => {
                // sp + k <= mem_len (sans débordement : k petit, sinon interpréteur)
                if k > (1 << 40) {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                self.room(k, ip);
                self.flush();
                let sp = self.sp();
                let z = self.b.ins().iconst(types::I64, 0);
                for j in 0..k.min(16) {
                    self.stack_store(j as i64, z);
                }
                if k > 16 {
                    // boucle de mise à zéro
                    let head = self.b.create_block();
                    let body = self.b.create_block();
                    let done = self.b.create_block();
                    let start = self.b.ins().iadd_imm(sp, 16);
                    let end = self.b.ins().iadd_imm(sp, k as i64);
                    let cur = self.b.append_block_param(head, types::I64);
                    self.b.ins().jump(head, &[start.into()]);
                    self.b.switch_to_block(head);
                    let more = self.b.ins().icmp(IntCC::UnsignedLessThan, cur, end);
                    self.b.ins().brif(more, body, &[], done, &[]);
                    self.b.switch_to_block(body);
                    let z = self.b.ins().iconst(types::I64, 0);
                    self.write_cell(cur, z);
                    let nx = self.b.ins().iadd_imm(cur, 1);
                    self.b.ins().jump(head, &[nx.into()]);
                    self.b.switch_to_block(done);
                }
                self.d += k as i64;
                self.cache.clear();
            }
            Free(k) => {
                self.need(k, ip);
                self.d -= k as i64;
                let keep = self.cache.len().saturating_sub(k as usize);
                self.cache.truncate(keep);
            }
            LoadLocal(k) => {
                // bornes vérifiées pour tout le bloc (`stack_needs`) : cellule fp + k (ou argument)
                let v = match self.locals.get(&k) {
                    Some(&v) => v,
                    None => {
                        let v = self.b.ins().load(types::I64, self.flags, self.fpbase, (local_offset(k) * 8) as i32);
                        self.locals.insert(k, v);
                        v
                    }
                };
                self.push(v);
            }
            StoreLocal(k) => {
                let v = self.pop();
                // jamais une cellule du cache : garde de profondeur du bloc (`stack_needs`)
                self.b.ins().store(self.flags, v, self.fpbase, (local_offset(k) * 8) as i32);
                // deux k peuvent désigner la même cellule (argument et local) : les autres oubliés
                self.locals.clear();
                self.locals.insert(k, v);
            }
            Load | Load8 | Load16 | Load32 | Load8S | Load16S | Load32S => {
                self.need(1, ip);
                let (w, signed) = match i {
                    Load => (8, false),
                    Load8 => (1, false),
                    Load16 => (2, false),
                    Load32 => (4, false),
                    Load8S => (1, true),
                    Load16S => (2, true),
                    _ => (4, true),
                };
                let a = self.peek(0);
                if !self.const_ok.contains(&ip) {
                    self.check_below_sp(a, w, ip);
                }
                let p = self.byte_addr(a);
                let f = self.byte_flags;
                let v = match (w, signed) {
                    (8, _) => self.b.ins().load(types::I64, f, p, 0),
                    (1, false) => self.b.ins().uload8(types::I64, f, p, 0),
                    (2, false) => self.b.ins().uload16(types::I64, f, p, 0),
                    (4, false) => self.b.ins().uload32(f, p, 0),
                    (1, true) => self.b.ins().sload8(types::I64, f, p, 0),
                    (2, true) => self.b.ins().sload16(types::I64, f, p, 0),
                    _ => self.b.ins().sload32(f, p, 0),
                };
                self.pop();
                self.push(v);
            }
            Store | Store8 | Store16 | Store32 => {
                self.need(2, ip);
                let w = match i {
                    Store => 8,
                    Store8 => 1,
                    Store16 => 2,
                    _ => 4,
                };
                let v = self.peek(0);
                let a = self.peek(1);
                // borne : sp d'avant l'instruction (l'interpréteur dépile v et a avant de vérifier)
                if !self.const_ok.contains(&ip) {
                    self.check_below_sp_minus(a, w, 2, ip);
                }
                let p = self.byte_addr(a);
                let f = self.byte_flags;
                match w {
                    8 => {
                        self.b.ins().store(f, v, p, 0);
                    }
                    1 => {
                        self.b.ins().istore8(f, v, p, 0);
                    }
                    2 => {
                        self.b.ins().istore16(f, v, p, 0);
                    }
                    _ => {
                        self.b.ins().istore32(f, v, p, 0);
                    }
                }
                self.pop();
                self.pop();
                // jamais une cellule du cache : `check_below_sp_minus` borne l'adresse sous lui
            }
            Call { addr, nargs } => {
                if addr >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                self.need(nargs, ip);
                self.room(3, ip);
                self.push_frame(ip, nargs);
                let target = self.ipv(addr);
                self.native_call(target, ip);
                return true;
            }
            CallIndirect { nargs } => {
                self.need(nargs + 1, ip);
                // cible dans le code (sinon BadJump : interpréteur), après le dépilement
                let target = self.peek(0);
                let len = self.b.ins().load(types::I64, self.flags, self.ctxp, OFF_CODE_LEN);
                let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThanOrEqual, target, len);
                self.guard_exit(bad, ip);
                self.pop();
                self.room(3, ip);
                self.push_frame(ip, nargs);
                self.native_call(target, ip);
                return true;
            }
            Ret(k) => {
                self.gen_ret(k, ip);
                return true;
            }
            _ => unreachable!("instruction non compilée : {i:?}"),
        }
        false
    }

    /// Cadre d'appel : `[ret_ip][old_fp][nargs]`, fp = sp.
    fn push_frame(&mut self, ip: u64, nargs: u64) {
        let ret = self.ipv(ip + 1);
        let fp = self.fp();
        let nv = self.b.ins().iconst(types::I64, nargs as i64);
        self.push(ret);
        self.push(fp);
        self.push(nv);
        // l'appelé lit sa pile en mémoire
        self.flush();
        let sp = self.sp();
        self.b.def_var(self.fp, sp);
    }

    /// Appel de la cible (cadre déjà construit) : directement si elle a une entrée native et que
    /// la profondeur le permet, sinon par le trampoline. Au retour : si l'appelé est revenu juste
    /// après l'appel, on continue ici ; sinon sa sortie remonte telle quelle (état dans ctx).
    fn native_call(&mut self, target: Value, ip: u64) {
        if crate::sys::env_set("VM_JIT_NOCALL") {
            let cd = self.b.use_var(self.countdown);
            self.leave_to(target, cd, EXIT_DISPATCH);
            return;
        }
        let f = self.flags;
        let cd = self.b.use_var(self.countdown);
        let tlen = self.b.ins().load(types::I64, f, self.ctxp, OFF_TABLE_LEN);
        let inside = self.b.ins().icmp(IntCC::UnsignedLessThan, target, tlen);
        let lookup = self.b.create_block();
        let tramp = self.b.create_block();
        self.b.ins().brif(inside, lookup, &[], tramp, &[]);
        // pas d'entrée native connue : trampoline
        self.b.switch_to_block(tramp);
        let cdt = self.b.use_var(self.countdown);
        self.leave_to(target, cdt, EXIT_DISPATCH);
        self.b.switch_to_block(lookup);
        let table = self.b.ins().load(self.ptr, f, self.ctxp, OFF_TABLE);
        let off = self.b.ins().imul_imm(target, core::mem::size_of::<NativeEntry>() as i64);
        let off = if self.ptr == types::I64 {
            off
        } else {
            self.b.ins().ireduce(self.ptr, off)
        };
        let ent = self.b.ins().iadd(table, off);
        let fptr = self.b.ins().load(self.ptr, f, ent, 0);
        let none = self.b.ins().icmp_imm(IntCC::Equal, fptr, 0);
        let depth = self.b.ins().load(types::I64, f, self.ctxp, OFF_DEPTH);
        let deep = self.b.ins().icmp_imm(IntCC::SignedGreaterThanOrEqual, depth, MAX_DEPTH);
        let no = self.b.ins().bor(none, deep);
        let call = self.b.create_block();
        self.b.ins().brif(no, tramp, &[], call, &[]);
        self.b.switch_to_block(call);
        let sp = self.sp();
        let fp = self.fp();
        self.b.ins().store(f, sp, self.ctxp, OFF_SP);
        self.b.ins().store(f, fp, self.ctxp, OFF_FP);
        self.b.ins().store(f, cd, self.ctxp, OFF_COUNTDOWN);
        self.b.ins().store(f, target, self.ctxp, OFF_IP);
        let d1 = self.b.ins().iadd_imm(depth, 1);
        self.b.ins().store(f, d1, self.ctxp, OFF_DEPTH);
        let blk = self.b.ins().load(types::I64, f, ent, 8);
        let base = self.b.ins().load(types::I64, f, ent, 16);
        let mut sig = cranelift_codegen::ir::Signature::new(self.b.func.signature.call_conv);
        sig.params.push(AbiParam::new(self.ptr));
        sig.params.push(AbiParam::new(types::I64));
        sig.params.push(AbiParam::new(types::I64));
        sig.returns.push(AbiParam::new(types::I64));
        let sigref = self.b.import_signature(sig);
        let inst = self.b.ins().call_indirect(sigref, fptr, &[self.ctxp, blk, base]);
        let code = self.b.inst_results(inst)[0];
        self.b.ins().store(f, depth, self.ctxp, OFF_DEPTH);
        let ipnow = self.b.ins().load(types::I64, f, self.ctxp, OFF_IP);
        let after = self.ipv(ip + 1);
        let back = self.b.ins().icmp(IntCC::Equal, ipnow, after);
        let disp = self.b.ins().icmp_imm(IntCC::Equal, code, EXIT_DISPATCH as i64);
        let ok = self.b.ins().band(back, disp);
        let cont = self.b.create_block();
        let up = self.b.create_block();
        self.b.ins().brif(ok, cont, &[], up, &[]);
        // l'appelé est sorti ailleurs : sa sortie remonte (état déjà dans ctx)
        self.b.switch_to_block(up);
        self.b.ins().return_(&[code]);
        // retour ici : état relu, suite au bloc d'après l'appel
        self.b.switch_to_block(cont);
        let nsp = self.b.ins().load(types::I64, f, self.ctxp, OFF_SP);
        let nfp = self.b.ins().load(types::I64, f, self.ctxp, OFF_FP);
        let ncd = self.b.ins().load(types::I64, f, self.ctxp, OFF_COUNTDOWN);
        self.b.def_var(self.sp, nsp);
        self.b.def_var(self.fp, nfp);
        self.b.def_var(self.countdown, ncd);
        // état statique du bloc : celui relu (sinon une sortie créée ici réécrirait l'ancien sp)
        self.sp0 = nsp;
        self.d = 0;
        self.cache.clear();
        let next = self.target_block(ip + 1);
        self.b.ins().jump(next, &[]);
    }

    fn gen_ret(&mut self, k: u64, ip: u64) {
        let fp = self.fp();
        // fp == 0 (NoFrame), cadre d'interruption, fp < 3 : interpréteur
        let z = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, fp, 3);
        let irq = self.b.ins().load(types::I64, self.flags, self.ctxp, OFF_IRQ);
        let is_irq = self.b.ins().icmp(IntCC::Equal, fp, irq);
        let bad0 = self.b.ins().bor(z, is_irq);
        self.guard_exit(bad0, ip);
        let f = self.flags;
        let nargs = self.b.ins().load(types::I64, f, self.fpbase, -8);
        let old_fp = self.b.ins().load(types::I64, f, self.fpbase, -16);
        let ret_ip = self.b.ins().load(types::I64, f, self.fpbase, -24);
        // nargs <= fp - 3 (sinon cadre abîmé : interpréteur)
        let lim = self.b.ins().iadd_imm(fp, -3);
        let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThan, nargs, lim);
        self.guard_exit(bad, ip);
        let new_sp = self.b.ins().isub(lim, nargs);
        // valeurs rendues : de sp-k..sp vers new_sp.. (vers le bas : copie croissante)
        let mut vals = Vec::new();
        for j in 0..k {
            let off = k - j;
            let v = if (off as usize) <= self.cache.len() {
                self.cache[self.cache.len() - off as usize].0
            } else {
                self.stack_load(-(off as i64))
            };
            vals.push(v);
        }
        let n8 = self.b.ins().ishl_imm(new_sp, 3);
        let o = self.offset_ptr(n8);
        let base = self.b.ins().iadd(self.mem, o);
        for (j, v) in vals.iter().enumerate() {
            self.b.ins().store(f, *v, base, (j * 8) as i32);
        }
        let fsp = self.b.ins().iadd_imm(new_sp, k as i64);
        self.sp0 = fsp;
        self.d = 0;
        self.b.def_var(self.fp, old_fp);
        self.cache.clear();
        self.leave_dyn(ret_ip, EXIT_DISPATCH);
    }

    /// `addr + w <= sp * 8` (sp d'avant l'instruction, moins `pops` valeurs dépilées d'abord), et
    /// sous les cellules du cache (gardées en registre, ou que le cache croit à jour) : sinon
    /// l'interpréteur fait l'accès (après écriture des registres : état exact).
    /// Adresses constantes du bloc (#427) : `Push K` suivi d'un `Load*`, ou de `Push`/`LoadLocal`
    /// puis d'un `Store*`. Une seule garde à l'entrée du bloc, `K + w <= 8 (sp0 - need)` pour le plus
    /// grand `K + w` : les cellules sous la profondeur `-need` ne sont jamais touchées par la pile du
    /// bloc (ni dépilées, ni gardées en registre), la borne vaut donc pour chacun de ces accès, plus
    /// stricte que celle de l'interpréteur (échec : l'interpréteur fait le bloc et rend l'erreur exacte).
    ///
    /// The same guard also covers the widest access of the block, `w` or `c + w` for a fused
    /// `Push c; Add; ...` (`fused_access`): with `8 (sp0 - need) >= w`, the limit of every access of
    /// the block (never below the stack's lowest point, `sp0 - need`) is at least its width, so
    /// `a + w > limit` (with an overflowing `a + w`) is exactly `a > limit - w`, one unsigned compare
    /// (`check_below_sp_minus`).
    fn const_guard(&mut self, instrs: &[Instr], start: u64, need: u64) {
        self.const_ok.clear();
        self.low_ok = false;
        if no_fuse() {
            return;
        }
        let mut max_end: u64 = 0;
        let mut widest: u64 = 0;
        for (j, i) in instrs.iter().enumerate() {
            if let Some((w, st)) = mem_width(i) {
                // the fused shape of `fused_access`: `Push c; Add; Load*` or `Push c; Add; (Push | LoadLocal); Store*`
                let c = match (st, j) {
                    (false, 2..) if instrs[j - 1] == Instr::Add => Some(instrs[j - 2]),
                    (true, 3..) if instrs[j - 2] == Instr::Add && matches!(instrs[j - 1], Instr::Push(_) | Instr::LoadLocal(_)) => {
                        Some(instrs[j - 3])
                    }
                    _ => None,
                };
                let c = match c {
                    Some(Instr::Push(c)) if c < (1 << 30) => c,
                    _ => 0,
                };
                widest = widest.max(c + w);
            }
            let (w, addr_at) = match mem_width(i) {
                Some((w, false)) => (w, j.checked_sub(1)),
                Some((w, true)) => (
                    w,
                    j.checked_sub(2)
                        .filter(|_| matches!(instrs[j - 1], Instr::Push(_) | Instr::LoadLocal(_))),
                ),
                None => continue,
            };
            let Some(k) = addr_at.and_then(|a| match instrs[a] {
                Instr::Push(k) if k < (1 << 40) => Some(k),
                _ => None,
            }) else {
                continue;
            };
            max_end = max_end.max(k + w);
            self.const_ok.insert(start + j as u64);
        }
        let low = need.saturating_mul(8).saturating_add(max_end.max(widest));
        if max_end == 0 && widest == 0 || low > (1 << 62) {
            return;
        }
        let bad = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, self.sp0x8, low as i64);
        self.guard_exit(bad, start);
        self.low_ok = true;
    }

    /// `Push c; Add; Load*` ou `Push c; Add; (Push | LoadLocal); Store*` dans le bloc (#427) : une
    /// seule garde, à l'ip du `Push` (état d'avant), pour le débordement de l'addition et la borne de
    /// l'accès (`a + c + w` non signé, avec la limite que l'accès aurait : un `a + c` qui déborde en
    /// signé passe 2^63 en non signé, au-dessus de toute limite) ; échec : l'interpréteur refait les
    /// trois ou quatre instructions et rend la même erreur. `c` dans le mode d'adressage. Rend le
    /// nombre d'instructions faites.
    fn fused_access(&mut self, ip: u64, end: u64) -> Option<u64> {
        let Instr::Push(c) = self.code[ip as usize] else { return None };
        if no_fuse() {
            return None;
        }
        let c = c as i64;
        if !(0..(1 << 30)).contains(&c) || ip + 2 >= end || !matches!(self.code[ip as usize + 1], Instr::Add) {
            return None;
        }
        let third = self.code[ip as usize + 2];
        let (w, is_store) = mem_width(&third).filter(|&(_, st)| !st).or_else(|| {
            if ip + 3 < end && matches!(third, Instr::Push(_) | Instr::LoadLocal(_)) {
                mem_width(&self.code[ip as usize + 3]).filter(|&(_, st)| st)
            } else {
                None
            }
        })?;
        let a = self.peek(0);
        // limite de l'accès : sp et cache au moment de l'accès sont ceux d'ici (Push/Add : même
        // profondeur ; le Push/LoadLocal d'un Store compte comme sa valeur dépilée)
        self.check_below_sp_minus(a, w + c as u64, 1, ip);
        let p = self.byte_addr(a);
        let f = self.byte_flags;
        if is_store {
            self.gen_instr(third, ip + 2);
            let v = self.pop();
            self.pop();
            match w {
                8 => self.b.ins().store(f, v, p, c as i32),
                1 => self.b.ins().istore8(f, v, p, c as i32),
                2 => self.b.ins().istore16(f, v, p, c as i32),
                _ => self.b.ins().istore32(f, v, p, c as i32),
            };
            self.locals.clear();
            Some(4)
        } else {
            let v = self.load_width(third, p, c as i32);
            self.pop();
            self.push(v);
            Some(3)
        }
    }

    /// Valeur lue par l'instruction `Load*` à `p + off`.
    fn load_width(&mut self, i: Instr, p: Value, off: i32) -> Value {
        let f = self.byte_flags;
        match i {
            Instr::Load => self.b.ins().load(types::I64, f, p, off),
            Instr::Load8 => self.b.ins().uload8(types::I64, f, p, off),
            Instr::Load16 => self.b.ins().uload16(types::I64, f, p, off),
            Instr::Load32 => self.b.ins().uload32(f, p, off),
            Instr::Load8S => self.b.ins().sload8(types::I64, f, p, off),
            Instr::Load16S => self.b.ins().sload16(types::I64, f, p, off),
            _ => self.b.ins().sload32(f, p, off),
        }
    }

    fn check_below_sp(&mut self, a: Value, w: u64, ip: u64) {
        self.check_below_sp_minus(a, w, 1, ip)
    }
    fn check_below_sp_minus(&mut self, a: Value, w: u64, pops: i64, ip: u64) {
        let n = self.cache.len() as i64;
        let below = if n > pops { self.d - n } else { self.d - pops };
        if self.low_ok {
            // `limit >= w` (`const_guard`): one compare
            let lim = self.b.ins().iadd_imm(self.sp0x8, below * 8 - w as i64);
            let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThan, a, lim);
            self.guard_exit(bad, ip);
            return;
        }
        let limit = self.b.ins().iadd_imm(self.sp0x8, below * 8);
        let wv = self.b_iconst(w as i64);
        let (end, of) = self.b.ins().uadd_overflow(a, wv);
        let above = self.b.ins().icmp(IntCC::UnsignedGreaterThan, end, limit);
        let bad = self.b.ins().bor(of, above);
        self.guard_exit(bad, ip);
    }
    /// The constant of `v` if it is an `iconst`.
    fn iconst_of(&self, v: Value) -> Option<i64> {
        use cranelift_codegen::ir::{InstructionData, Opcode, ValueDef};
        let ValueDef::Result(inst, _) = self.b.func.dfg.value_def(v) else {
            return None;
        };
        match self.b.func.dfg.insts[inst] {
            InstructionData::UnaryImm {
                opcode: Opcode::Iconst,
                imm,
            } => Some(imm.bits()),
            _ => None,
        }
    }
    fn b_iconst(&mut self, v: i64) -> Value {
        self.b.ins().iconst(types::I64, v)
    }
    fn byte_addr(&mut self, a: Value) -> Value {
        let a = if self.ptr == types::I64 {
            a
        } else {
            self.b.ins().ireduce(self.ptr, a)
        };
        self.b.ins().iadd(self.mem, a)
    }
}

impl Vm {
    /// Active (ou coupe) le JIT pour `run` ; `threshold` : entrées interprétées avant compilation.
    /// Faux si le JIT n'est pas disponible sur cette machine.
    pub fn set_jit(&mut self, on: bool) -> bool {
        self.set_jit_threshold(on, DEFAULT_THRESHOLD)
    }
    pub fn set_jit_threshold(&mut self, on: bool, threshold: u32) -> bool {
        self.set_jit_options(on, threshold, true)
    }
    /// `background` : compilation dans un fil à part (la VM interprète en attendant) ; sinon dans
    /// ce fil, au moment où l'entrée devient chaude (tests : le code natif sert tout de suite).
    pub fn set_jit_options(&mut self, on: bool, threshold: u32, background: bool) -> bool {
        if !on {
            self.jit = None;
            return true;
        }
        self.jit = Jit::new(threshold.max(1), background).map(Box::new);
        self.jit.is_some()
    }
    /// JIT par défaut des programmes compilés (`Compiled::vm`) : actif, compilation en arrière-plan
    /// au seuil `DEFAULT_THRESHOLD` ; `VM_JIT=0` le coupe, `VM_JIT_THRESHOLD` = seuil,
    /// `VM_JIT_SYNC=1` = compilation dans le fil de la VM.
    pub fn apply_jit_env(&mut self) {
        let v = crate::sys::env_var("VM_JIT").unwrap_or_else(|| "1".into());
        {
            let t = crate::sys::env_var("VM_JIT_THRESHOLD")
                .and_then(|t| t.parse().ok())
                .unwrap_or(DEFAULT_THRESHOLD);
            let background = !crate::sys::env_set("VM_JIT_SYNC");
            self.set_jit_options(v != "0", t, background);
        }
    }
    /// Taille des régions compilées (instructions parcourues depuis la racine ; 2 000 par défaut) :
    /// petite, elle multiplie les sorties de région (tests).
    pub fn set_jit_region_limit(&mut self, n: usize) {
        if let Some(j) = &mut self.jit {
            j.region_limit = n.max(1);
        }
    }
    pub fn jit_enabled(&self) -> bool {
        self.jit.is_some()
    }
    pub fn jit_stats(&self) -> Option<JitStats> {
        self.jit.as_ref().map(|j| j.stats.clone())
    }
    /// Le code a changé : le code natif est jeté.
    pub(crate) fn jit_flush(&mut self) {
        if let Some(j) = &mut self.jit {
            j.flush();
        }
    }
    /// Du code a été ajouté à la fin (`[start, fin du code)`, rien de changé) : le code natif est
    /// gardé ; le nouveau code forme une unité (relogeable).
    pub(crate) fn jit_appended(&mut self, start: u64) {
        let end = self.code.len() as u64;
        if let Some(j) = &mut self.jit {
            j.appended(start, end);
        }
    }
    /// `fs::JIT_HINT` : vrai si `addr` a son code natif ou s'il n'y a pas de JIT ; sinon la
    /// compilation de la région qui part de `addr` est demandée (une fois).
    pub(crate) fn jit_hint(&mut self, addr: u64) -> bool {
        let Some(j) = &mut self.jit else { return true };
        if addr >= self.code.len() as u64 {
            return true;
        }
        if j.entry(addr).is_some() {
            return true;
        }
        j.compile(&self.code, addr);
        j.entry(addr).is_some()
    }

    /// Boucle du JIT : code natif aux entrées compilées, interpréteur ailleurs.
    pub(crate) fn run_jit(&mut self) -> Result<super::Status, VmError> {
        let mut ctx = JitCtx {
            mem: self.mem.base_ptr(),
            mem_len: self.mem.len() as u64,
            sp: 0,
            fp: 0,
            ip: 0,
            countdown: 0,
            irq_fp: u64::MAX,
            table: core::ptr::null(),
            table_len: 0,
            depth: 0,
            vm: core::ptr::null_mut(),
            step_fn: jit_step as *const () as usize,
            sti_cli_fn: jit_sti_cli as *const () as usize,
            bulk_fn: jit_bulk as *const () as usize,
            irq_wanted_fn: jit_irq_wanted as *const () as usize,
            irq: core::ptr::null(),
            code_len: 0,
        };
        loop {
            let entry = match &mut self.jit {
                Some(j) => {
                    j.poll(self.code.len());
                    j.entry(self.ip)
                }
                None => return self.run_interp(),
            };
            if let Some((f, block)) = entry {
                let native = self.jit.as_ref().unwrap().native(f);
                ctx.mem = self.mem.base_ptr();
                ctx.sp = self.sp;
                ctx.fp = self.fp;
                ctx.ip = self.ip;
                ctx.countdown = self.countdown;
                ctx.irq_fp = self.irq_fps.last().copied().unwrap_or(u64::MAX);
                let (t, tl) = self.jit.as_ref().unwrap().table();
                ctx.table = t;
                ctx.table_len = tl;
                ctx.depth = 0;
                ctx.vm = self as *mut Vm;
                // SAFETY: only the address of the field, through the pointer the helpers use
                ctx.irq = unsafe { core::ptr::addr_of!((*ctx.vm).irq) };
                ctx.code_len = self.code.len() as u64;
                // SAFETY: code produit par `Jit::emit` pour ce code et cette mémoire ; il ne lit et
                // n'écrit qu'après les vérifications de bornes de la VM (mmap stable).
                let base = self.jit.as_ref().unwrap().table_base(self.ip);
                let code = unsafe { native(&mut ctx, block as u64, base) };
                self.sp = ctx.sp;
                self.fp = ctx.fp;
                self.ip = ctx.ip;
                self.countdown = ctx.countdown;
                if let Some(j) = &mut self.jit {
                    j.stats.native_calls += 1;
                }
                if code == EXIT_STOP {
                    return self.jit_stop.take().unwrap_or(Ok(())).map(|_| super::Status::Halted);
                }
                if code == EXIT_YIELD {
                    return Ok(if self.park.is_some() {
                        super::Status::Parked
                    } else {
                        super::Status::Yielded
                    });
                }
                if code == EXIT_DISPATCH {
                    self.jit_note(self.ip);
                    continue;
                }
            }
            // une instruction interprétée (celle que le code natif a rendue, ou hors du code natif) ;
            // entrées chaudes : cibles d'appels, points de retour, cibles des sauts arrière
            let before = self.ip;
            let instr = self.code.get(before as usize).copied();
            if let Some(j) = &mut self.jit {
                j.stats.interp_steps += 1;
                if j.detailed {
                    let k = instr
                        .map(|i| format!("{i:?}").split(['(', ' ', '{']).next().unwrap_or("").to_string())
                        .unwrap_or_default();
                    *j.stats.exits.entry(k).or_default() += 1;
                }
            }
            match self.step()? {
                super::Status::Running => {}
                s => return Ok(s),
            }
            match instr {
                Some(Instr::Call { .. } | Instr::CallIndirect { .. } | Instr::Ret(_)) => self.jit_note(self.ip),
                Some(Instr::Jump(_) | Instr::JmpIfTrue(_) | Instr::JmpIfFalse(_)) if self.ip <= before => self.jit_note(self.ip),
                _ => {}
            }
        }
    }

    /// Une entrée de plus à `ip` (appel, retour, saut arrière) : compilation au seuil.
    fn jit_note(&mut self, ip: u64) {
        let Some(j) = &mut self.jit else { return };
        if j.entry(ip).is_some() {
            return;
        }
        if j.note_entry(ip, self.code.len()) {
            j.compile(&self.code, ip);
        } else if j.probe_due(ip) {
            j.probe(&self.code, ip);
        }
    }
}

use crate::error::VmError;

#[cfg(test)]
mod region_tests {
    use super::*;

    /// Une boucle qui choisit son bloc par des tests en chaîne (forme d'une méthode traduite par le
    /// JIT des méthodes), plus grande qu'une région : la région d'une racine prise au milieu couvre le
    /// code qui la suit, pas le début de la boucle déjà couvert par une autre (#315).
    #[test]
    fn a_region_covers_the_code_after_its_root() {
        let mut code = Vec::new();
        for k in 0..50u64 {
            let next = 10 * (k + 1);
            code.extend([
                Instr::Push(1),
                Instr::JmpIfFalse(next),
                Instr::Push(2),
                Instr::Pop,
                Instr::Push(3),
                Instr::Pop,
                Instr::Push(4),
                Instr::Pop,
                Instr::Pop,
                Instr::Jump(0),
            ]);
        }
        code.push(Instr::Halt);
        let view = CodeView::build(&code, None);
        let root = 300;
        let region = Region::discover(&view, root, 100).unwrap();
        assert!(region.blocks.iter().all(|b| b.start >= root), "{:?}", region.blocks);
        assert!(region.blocks.iter().any(|b| b.start >= root + 90));
        // sans limite atteinte, tout le code atteint, début de la boucle compris
        let all = Region::discover(&view, root, 10_000).unwrap();
        assert!(all.blocks.iter().any(|b| b.start == 0));
        assert_eq!(all.blocks.len(), Region::discover(&view, 0, 10_000).unwrap().blocks.len());
    }
}
