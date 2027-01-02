use crate::error::VmError;
use crate::instr::Instr;
use crate::sys::Instant;
use crate::sys::prelude::*;
use alloc::collections::{BTreeSet, VecDeque};
use core::time::Duration;

use crate::fs::{self, Fs};
use crate::memory::{DEFAULT_CELLS, Memory};
use crate::signal;
use crate::term::{self, Io};

mod children;
mod codestats;
#[cfg(feature = "jit")]
pub mod jit;
pub mod nativefile;
pub mod remote;
mod shared;
mod snapshot;
mod tlsops;
// wasm32 sans native : JIT qui produit du WASM (plan WASM, étape 3)
#[cfg(all(not(feature = "jit"), target_family = "wasm"))]
#[path = "vm/wasmjit.rs"]
pub mod jit;
#[cfg(all(not(feature = "jit"), not(target_family = "wasm")))]
#[path = "vm/nojit.rs"]
pub mod jit;
pub mod pool;
mod replay;
pub use replay::{InputEvent, InputKind, ReplayReport};
#[cfg(test)]
mod tests;

/// Nombre de vecteurs d'interruption.
pub const VECTORS: u64 = 32;
/// IF ouvert sans rien à livrer : les signaux asynchrones sont sondés au plus toutes les
/// `SIGNAL_POLL` instructions.
const SIGNAL_POLL: u64 = 1024;
/// Horloge virtuelle : instructions par µs (≈ vitesse réelle de la VM).
pub const VIRTUAL_IPS: u64 = 100;

/// Non-zero state of the rhythm generator from a seed (splitmix64 finaliser), see `Vm::set_rhythm`.
fn rhythm_mix(seed: u64) -> u64 {
    let mut z = seed.wrapping_add(0x9e37_79b9_7f4a_7c15);
    z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    (z ^ (z >> 31)) | 1
}
/// Travail facturé (`Vm::bill`) : octets traités par une instruction par blocs (`MemCopy`,
/// `MemFill`, `MemCmp`, `StrLen`, `MemFind`, `MemHash`) ou une op `Sys` qui déplace des octets
/// (`FETCH`, entrées des ops du système de fichiers et du réseau) pour une instruction de temps.
pub const BULK_BYTES_PER_INSTR: u64 = 64;
/// Ops permises à une réplique (`Vm::replica_sys`) : résultats, canal du parent et des enfants
/// (`nospawn` : pas d'enfant), code et mise au point du code, compte d'instructions, empreinte,
/// heure de la réplique, ressources embarquées ; `TIME` et `CRYPTO` y sont traitées à part.
const REPLICA_OPS: &[u64] = &[
    fs::LEN,
    fs::FETCH,
    fs::DEBUG_INFO,
    fs::CODE_READ,
    fs::CODE_SIZE,
    fs::CODE_APPEND,
    fs::CODE_PATCH,
    fs::LISP_COMPILE,
    fs::DEBUG_APPEND,
    fs::JIT_HINT,
    fs::INSTR_COUNT,
    fs::VM_SPAWN,
    fs::VM_SEND,
    fs::VM_RECV,
    fs::VM_STATE,
    fs::VM_KILL,
    fs::VM_BUDGET,
    fs::VM_WATCH,
    fs::VM_FRESH,
    fs::VM_LINK,
    fs::NET_EVENTS,
    fs::VM_PRIORITY,
    fs::VM_MAXVMS,
    fs::CLOCK_HIDE,
    fs::RESOURCE,
    fs::MEM_DIGEST,
    fs::REPLICA_CLOCK,
    fs::VM_SNAPSHOT,
];

/// Octets chiffrés ou hachés (`fs::CRYPTO`) pour une instruction de temps.
pub const CRYPTO_BYTES_PER_INSTR: u64 = 8;
/// Vecteur des tranches de temps (`SetQuantum`), sans signal POSIX.
pub const TICK: u64 = 30;
/// `SetHandler` avec cette adresse retire le handler.
pub const NO_HANDLER: u64 = u64::MAX;
/// Tranche par défaut (instructions de la VM ; ≈ 1 ms interprété, bien moins sous le JIT) :
/// exécuteurs et VM enfants.
pub const DEFAULT_SLICE: u64 = 100_000;
/// Premier numéro de canal d'un lien direct entre frères (`fs::VM_LINK`).
pub const PEER_BASE: u64 = 1 << 40;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Status {
    Running,
    Halted,
    /// Tranche finie (`run_slice`) : l'instruction suivante n'est pas encore faite.
    Yielded,
    /// La VM attend (`Idle`, `ReadKey` en mode non bloquant, `run_slice`) : l'instruction est
    /// commencée, elle finira à une tranche suivante (`park_timeout`, `wait_parked`).
    Parked,
}

/// Attente en cours d'une VM garée : instruction commencée, résultat pas encore empilé.
#[derive(Debug, Clone, Copy)]
enum Park {
    /// `Idle` / `IdleQuiet` : échéance (µs de `Clock`), entrée surveillée.
    Idle {
        deadline: Option<u64>,
        watch_input: bool,
    },
    ReadKey,
}

/// Une sortie de la VM.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Out {
    Int(i64),
    Char(u8),
}

/// État du mode fuzz (feature `fuzz`).
#[cfg(feature = "fuzz")]
struct FuzzState {
    cov: crate::fuzz::Coverage,
    next: crate::fuzz::Hook,
    /// table de couverture des bytecodes dans la mémoire de la VM : (adresse, taille)
    st_map: Option<(u64, u64)>,
    mark: u64,
}

/// Where [`Vm::trace_inputs`] sends the journal: each line, newline included.
pub type InputSink = Box<dyn FnMut(&str) + Send>;

/// Words read by `IrqWanted` (`Vm::irq_wanted`), in line in the code of the Cranelift JIT through
/// `JitCtx::irq` (#761). `repr(C)`: this code is kept in native caches, and the one shipped with the
/// bare-metal kernel is made by a host build, where `Vm` has another layout.
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub(crate) struct IrqWords {
    /// Pending interrupts (bit n = vector n).
    pub(crate) pending: u64,
    /// Vectors that have a handler (bit n).
    pub(crate) handled: u64,
    /// Key that raises `SIGINT` (0 = none).
    pub(crate) key: u64,
}

pub struct Vm {
    code: crate::codebuf::CodeBuf,
    mem: Memory,
    /// Prochaine cellule libre de la pile.
    sp: u64,
    /// Début du cadre courant (0 pour le cadre principal).
    fp: u64,
    ip: u64,
    output: Vec<i64>,
    log: Vec<Out>,
    /// Terminal réel (sortie en flux, clavier) ; sans lui : sorties dans `log`, touches dans `input`.
    io: Option<Box<dyn Io>>,
    input: VecDeque<u64>,
    /// Touches programmées (`feed_keys_at`) : (instant en µs de `Clock`, événement), triées.
    scheduled: VecDeque<(u64, u64)>,
    term_size: (u16, u16),
    fs: Option<Box<dyn Fs>>,
    code_service: Option<Box<dyn CodeService>>,
    sys_result: Vec<u8>,
    /// Mode fuzz (feature `fuzz`, `src/fuzz.rs`) : couverture des `ip` et pourvoyeur des entrées
    /// (op `FUZZ_NEXT`).
    #[cfg(feature = "fuzz")]
    fuzz: Option<Box<FuzzState>>,
    /// code de sortie demandé par le programme (op `EXIT_STATUS`), lu par les CLI
    exit_status: Option<u8>,
    /// Couverture (`enable_coverage`) : instructions exécutées, par `ip`, partagée avec les VM
    /// enfants (même code) ; notée par le chemin lent, armé à chaque instruction.
    coverage: Option<alloc::sync::Arc<[core::sync::atomic::AtomicBool]>>,
    /// Journal of the values that enter the VM from outside (`trace_inputs`; research track #97):
    /// one line per event, never copied to child VMs.
    input_trace: Option<InputSink>,
    /// Journal fed back in place of the host (`replay_inputs`; research track #97).
    replay: Option<Box<replay::Replay>>,
    poll_count: u32,
    /// Drapeau IF : les interruptions ne sont livrées que s'il est vrai.
    if_flag: bool,
    /// `if_flag` et au moins un handler : seul test fait à chaque instruction.
    watch: bool,
    /// Words of the interrupt poll, also read by native code.
    irq: IrqWords,
    /// Addresses of the handlers of the vectors in `irq.handled`.
    handlers: [u64; VECTORS as usize],
    /// `fp` des cadres d'interruption en cours (le `Ret` qui dépile le sommet rétablit IF).
    irq_fps: Vec<u64>,
    /// Vrais signaux POSIX reçus (`attach_signals`) et actions d'origine des signaux interceptés.
    signals: bool,
    saved_actions: Vec<Option<signal::Saved>>,
    /// Interruptions levées par les jobs du système de fichiers (`fs::JOBS_VECTOR`).
    notifier: fs::Notifier,
    /// Tranche en instructions (0 = aucune) et instructions restantes (`u64::MAX` si aucune).
    quantum: u64,
    quantum_left: u64,
    /// Rhythm perturbation (tests, `set_rhythm`): xorshift state that draws each slice's length in
    /// `[quantum / 2, 3 * quantum / 2]`; 0 = off, every slice is `quantum` long.
    pub(crate) rhythm: u64,
    /// Seul test fait à chaque instruction : le chemin lent (`slow_path` : fin de tranche,
    /// livraison) tourne quand il atteint 0. Armé (`arm`) au reste de la tranche ; à 1 si une
    /// interruption est livrable ; au plus `SIGNAL_POLL` si IF est ouvert avec un handler.
    /// `armed` = valeur d'armement (pour décompter la tranche).
    countdown: u64,
    armed: u64,
    /// Instructions exécutées jusqu'au dernier armement (total = `retired + armed - countdown`).
    retired: u64,
    /// Origine de l'horloge réelle ; horloge virtuelle (µs) si `virtual_clock`.
    start: Instant,
    virtual_clock: bool,
    vclock: u64,
    vbase: u64,
    /// Instructions retirées du temps virtuel (`fs::CLOCK_HIDE` : contrôles de mise au point comme
    /// `ST_GC_VERIFY`) ; le compte d'instructions, lui, les garde. `hide_from` : retrait en cours
    /// depuis ce compte d'instructions (le temps virtuel est arrêté, même d'une tranche à l'autre).
    hidden: u64,
    hide_from: Option<u64>,
    /// Travail facturé : instructions de temps ajoutées au temps virtuel (horloge, budgets et
    /// partage des conteneurs) et retirées de la tranche en cours par les instructions par blocs
    /// et les ops `Sys` qui traitent beaucoup d'octets d'un coup (`bill`) ; le compte
    /// d'instructions, lui, ne change pas (le JIT garde l'interpréteur pour oracle).
    billed: u64,
    /// Éléments de démarrage (`fs::BOOT_ITEM`) et image sur disque (`fs::IMAGE_LOAD`/`IMAGE_SAVE`).
    boot: Vec<Vec<u8>>,
    /// Objet du noyau compilé (`st/boot/kernel.stobj`), élément de démarrage nommé `k` : partagé
    /// avec les VM enfants (épique #299, étape 7)
    kernel_object: Option<alloc::sync::Arc<[u8]>>,
    /// Métadonnées de débogage encodées (`fs::DEBUG_INFO`, `Vm::set_debug_info`).
    /// partagées avec les VM copiées (remplacées d'un bloc, jamais modifiées sur place)
    debug_info: alloc::sync::Arc<Vec<u8>>,
    /// Longueur du code d'origine et adresses du code d'origine remplacées (`fs::CODE_PATCH`) :
    /// avec les instructions ajoutées (`fs::CODE_APPEND`), ce qu'une image garde du code.
    code_base: u64,
    patched: BTreeSet<u64>,
    /// Instruction d'origine de chaque adresse remplacée du code de départ (`pristine_code` :
    /// reprise d'un instantané reçu d'ailleurs, `VM_SPAWN snap=K`).
    originals: alloc::collections::BTreeMap<u64, Instr>,
    /// `VM_SNAPSHOT` : instantanés pris de nos enfants (par n° d'enfant), lus par morceaux ;
    /// instantanés reçus en cours d'écriture (par n° rendu par `new`).
    pub(crate) snapshots_out: alloc::collections::BTreeMap<u64, Vec<u8>>,
    pub(crate) snapshots_in: alloc::collections::BTreeMap<u64, Vec<u8>>,
    pub(crate) next_snapshot_in: u64,
    /// Empreintes d'enfants comme bases d'instantanés en delta (`VM_SNAPSHOT fp`) : par n°
    /// d'enfant, l'état où elle a été calculée (instructions, pile, instruction) et l'empreinte.
    pub(crate) base_fps: alloc::collections::BTreeMap<u64, ([u64; 3], [u8; 32])>,
    image: Option<ImageConfig>,
    /// Image en mémoire (`set_image_memory` : la page web, sans fichiers) : octets à charger, puis
    /// ceux de l'image écrite (`take_saved_image`).
    image_mem: Option<Vec<u8>>,
    image_saved: Option<Vec<u8>>,
    image_notes: Vec<String>,
    /// JIT des instructions (`jit`, `set_jit`) : utilisé par `run` seulement.
    jit: Option<Box<jit::Jit>>,
    /// Arrêt (`Halt` ou erreur) d'une instruction exécutée depuis le code natif (`jit::jit_step`).
    jit_stop: Option<Result<(), VmError>>,
    /// Fin de la tranche en cours (`run_slice`) : nombre d'instructions après lequel `step` rend
    /// `Yielded` (testé seulement dans le chemin lent : le compte à rebours y est borné).
    slice_limit: u64,
    /// Mode non bloquant (`run_slice`) : une attente gare la VM au lieu de bloquer le fil.
    nonblocking: bool,
    park: Option<Park>,
    /// Garée depuis cet instant, et réveil réel prévu (`park_timeout`) ; horloge virtuelle
    /// pendant l'exécution d'un vrai programme : le temps virtuel avance du temps réel attendu.
    park_since: Option<Instant>,
    park_until: Option<Instant>,
    /// Garée en horloge virtuelle sans rien de réel à attendre : l'arbre des VM avance son temps
    /// virtuel quand toutes attendent (`wait_parked`) ; échéance virtuelle restante (µs).
    park_virtual: bool,
    park_vremaining: Option<u64>,
    /// Toutes les VM de l'arbre attendaient sans échéance ni source réelle : l'attente de la
    /// racine rend 3 (rien ne peut arriver).
    tree_stuck: bool,
    /// VM enfants (`fs::VM_SPAWN`, `children`), lien avec le parent (boîtes de messages, état).
    children: alloc::collections::BTreeMap<u64, children::Child>,
    next_child: u64,
    /// Groupe d'ordonnancement de ses enfants du groupe de fils (`pool::Group`) : le sien (VM du
    /// groupe : posé par `pool::submit`), sinon créé au premier besoin au sommet.
    pub(crate) pool_group: Option<alloc::sync::Arc<pool::Group>>,
    /// File déterministe de l'arbre (`pool::new_det`, placement `det`) : celle que sert cette VM
    /// (`det_root`) ou celle de son arbre ; groupe de ses enfants dans cette file ; instructions de
    /// l'arbre déjà reçues dans son horloge virtuelle (`pool::run_det`).
    pub(crate) det_pool: Option<alloc::sync::Arc<pool::Pool>>,
    pub(crate) det_group: Option<alloc::sync::Arc<pool::Group>>,
    pub(crate) det_root: bool,
    pub(crate) det_seen: u64,
    /// Quota de VM de son sous-arbre (`children::QuotaNode`) : créé au premier besoin pour une
    /// racine, posé par le parent pour un enfant ; sa destruction rend la place.
    pub(crate) quota: Option<children::QuotaGuard>,
    link: Option<alloc::sync::Arc<children::Link>>,
    /// Capacités retirées par un parent (`nospawn`, `nonative`), héritées par les descendants.
    deny_spawn: bool,
    deny_native: bool,
    /// Instructions des autres VM du même arbre green (horloge virtuelle : le temps d'un arbre
    /// est celui de toutes ses instructions, comme sur un seul processeur).
    foreign: u64,
    /// Mode réplique (plan Croquet, étape 2 : `VM_SPAWN from=… clock=T`, `REPLICA_CLOCK`) :
    /// l'heure (µs), qui ne vient que des entrées (figée entre deux) ; les messages du parent ne
    /// sont vus qu'à l'`Idle`.
    pub(crate) replica: Option<u64>,
    /// Réplique : vecteur levé à l'`Idle` pour un message du parent, pas encore lu (`VM_RECV`) ;
    /// pas d'autre levée d'ici là (un gestionnaire qui attendrait ne fait pas tourner la VM).
    pub(crate) replica_raised: bool,
    /// Réplique : état du générateur de l'aléa de `CRYPTO` (amorcé par l'heure de départ).
    pub(crate) replica_rng: u64,
    /// Tampons partagés que cette VM peut utiliser (`fs::SHARED_BUFFER`, `vm::shared`).
    pub(crate) shared: shared::SharedTable,
    /// TLS sessions of this VM (`fs::TLS_*`, `vm::tlsops`).
    pub(crate) tls: tlsops::TlsTable,
    /// `fs::VM_WATCH` : un message du parent en attente termine `Idle` (raison 4).
    watch_inbox: bool,
    /// VM enfant neuve (`VM_SPAWN fresh`, `fs::VM_FRESH`).
    fresh: bool,
    /// Liens directs vers des frères (`fs::VM_LINK`) : numéro du canal → lien et côté.
    peers: alloc::collections::BTreeMap<u64, (alloc::sync::Arc<children::Peer>, usize)>,
    /// `VM_CODE_STATS=1` : changements du code comptés (`codestats`, #393).
    pub(crate) code_stats: Option<Box<codestats::CodeStats>>,
}

/// Service du code de la VM (`fs::LISP_COMPILE`, mis en place par `Compiled::vm` : depuis l'étape
/// 10i-3d le seul est `lang::metadata`, qui tient les métadonnées et ne compile rien) : compilerait
/// une unité contre le programme en cours. `compile` ne
/// change pas son état visible : la VM applique le changement (validé en entier d'abord) puis
/// appelle `accept`, ou `reject` s'il est refusé. Son état (métadonnées, globales allouées…) est gardé par l'image.
pub trait CodeService: Send {
    /// `args` : texte des arguments de l'op (voir `fs::LISP_COMPILE`), `code` : code actuel,
    /// `mem` : lecture d'un mot de la mémoire (adresse en octets ; valeur des globales constantes).
    fn compile(&mut self, src: &str, args: &str, code: &[Instr], mem: &dyn Fn(u64) -> Option<i64>) -> Result<CodeChange, String>;
    fn accept(&mut self);
    /// Le changement rendu par la dernière `compile` n'est pas appliqué : le service revient à son
    /// état d'avant.
    fn reject(&mut self) {}
    /// Métadonnées de débogage à jour (`fs::DEBUG_INFO`).
    fn debug_info(&self) -> Vec<u8>;
    fn save(&self) -> Vec<u8>;
    fn load(&mut self, data: &[u8]) -> Result<(), String>;
    /// Unité compilée par le programme lui-même (compilateur Lisp écrit en Lisp) et déjà
    /// appliquée (`fs::DEBUG_APPEND`) : ses métadonnées (`delta`, LDBG1) et les cellules des
    /// globales qu'elle écrit (plus pliées) deviennent l'état du service.
    fn merge(&mut self, delta: &[u8], written: &[u64]) -> Result<(), String>;
    /// Copie indépendante de l'état (VM enfant, `fs::VM_SPAWN`) ; `None` : l'enfant n'a pas de
    /// service de compilation.
    fn fork(&self) -> Option<Box<dyn CodeService>> {
        None
    }
}

/// Changement produit par une compilation : instructions ajoutées à la fin du code, instructions
/// remplacées, octets écrits en mémoire (chaînes), entrée de la fonction d'initialisation,
/// résultat rendu au programme.
#[derive(Debug)]
pub struct CodeChange {
    pub appended: Vec<Instr>,
    pub patches: Vec<(u64, Instr)>,
    pub writes: Vec<(u64, Vec<u8>)>,
    pub entry: u64,
    pub result: Vec<u8>,
}

/// Image sur disque : fichier, empreinte du programme ; `load` : relire l'image si elle est
/// valide, `save` : l'écrire au point prévu par le programme.
#[derive(Debug, Clone)]
pub struct ImageConfig {
    pub path: crate::sys::PathBuf,
    pub fingerprint: [u8; 32],
    pub load: bool,
    pub save: bool,
}

impl Vm {
    pub fn new(code: Vec<Instr>) -> Result<Self, VmError> {
        Self::with_memory(code, DEFAULT_CELLS)
    }

    pub fn with_memory(code: impl Into<crate::codebuf::CodeBuf>, cells: usize) -> Result<Self, VmError> {
        let code: crate::codebuf::CodeBuf = code.into();
        Ok(Vm {
            code_base: code.len() as u64,
            patched: BTreeSet::new(),
            originals: alloc::collections::BTreeMap::new(),
            snapshots_out: alloc::collections::BTreeMap::new(),
            snapshots_in: alloc::collections::BTreeMap::new(),
            next_snapshot_in: 0,
            base_fps: alloc::collections::BTreeMap::new(),
            code,
            mem: Memory::new(cells)?,
            sp: 0,
            fp: 0,
            ip: 0,
            output: Vec::new(),
            log: Vec::new(),
            io: None,
            input: VecDeque::new(),
            scheduled: VecDeque::new(),
            term_size: (80, 24),
            fs: None,
            code_service: None,
            sys_result: Vec::new(),
            #[cfg(feature = "fuzz")]
            fuzz: None,
            exit_status: None,
            coverage: None,
            input_trace: None,
            replay: None,
            poll_count: 0,
            if_flag: false,
            watch: false,
            irq: IrqWords::default(),
            handlers: [0; VECTORS as usize],
            irq_fps: Vec::new(),
            signals: false,
            saved_actions: (0..VECTORS).map(|_| None).collect(),
            notifier: fs::Notifier::default(),
            quantum: 0,
            quantum_left: u64::MAX,
            rhythm: 0,
            countdown: u64::MAX,
            armed: u64::MAX,
            retired: 0,
            start: Instant::now(),
            virtual_clock: false,
            vclock: 0,
            vbase: 0,
            hidden: 0,
            hide_from: None,
            billed: 0,
            boot: Vec::new(),
            kernel_object: None,
            debug_info: Default::default(),
            image: None,
            image_mem: None,
            image_saved: None,
            image_notes: Vec::new(),
            jit: None,
            jit_stop: None,
            slice_limit: u64::MAX,
            nonblocking: false,
            park: None,
            park_since: None,
            park_until: None,
            park_virtual: false,
            park_vremaining: None,
            tree_stuck: false,
            children: alloc::collections::BTreeMap::new(),
            next_child: 1,
            pool_group: None,
            det_pool: None,
            det_group: None,
            det_root: false,
            det_seen: 0,
            quota: None,
            link: None,
            deny_spawn: false,
            deny_native: false,
            foreign: 0,
            replica: None,
            replica_raised: false,
            replica_rng: 0,
            watch_inbox: false,
            shared: shared::new_table(),
            tls: tlsops::TlsTable::default(),
            fresh: false,
            peers: alloc::collections::BTreeMap::new(),
            code_stats: codestats::new(),
        })
    }

    /// Branche un terminal : les octets de `PutChar` lui sont envoyés au lieu d'être gardés dans `log`.
    pub fn set_io(&mut self, io: Box<dyn Io>) {
        self.io = Some(io);
    }

    /// Touches (événements, voir `term`) que `ReadKey` rendra quand aucun terminal n'est branché.
    pub fn feed_keys(&mut self, keys: impl IntoIterator<Item = u64>) {
        self.input.extend(keys);
    }

    /// Oublie les touches programmées (`feed_keys_at`) pas encore arrivées.
    pub fn clear_scheduled_keys(&mut self) {
        self.scheduled.clear();
    }

    /// Touches qui « arrivent » à l'instant `at_us` de `Clock` (sans terminal ; avec l'horloge
    /// virtuelle, déterministe) : simule une saisie pendant un calcul.
    pub fn feed_keys_at(&mut self, at_us: u64, keys: impl IntoIterator<Item = u64>) {
        let i = self.scheduled.partition_point(|&(t, _)| t <= at_us);
        for (k, key) in keys.into_iter().enumerate() {
            self.scheduled.insert(i + k, (at_us, key));
        }
    }

    /// Branche le système d'exploitation vu par `Sys` (sans lui, `Sys` renvoie `-ENOSYS`).
    pub fn set_fs(&mut self, mut fs: Box<dyn Fs>) {
        signal::ensure_pipe();
        fs.set_notifier(self.notifier.clone());
        self.fs = Some(fs);
    }

    pub fn set_term_size(&mut self, cols: u16, rows: u16) {
        self.term_size = (cols, rows);
    }

    /// Met le vecteur `n` en attente ; il sera livré dès que IF = 1 et qu'un handler est enregistré.
    pub fn raise(&mut self, n: u64) -> Result<(), VmError> {
        if n >= VECTORS {
            return Err(VmError::BadVector(n));
        }
        self.irq.pending |= 1 << n;
        self.resync();
        Ok(())
    }

    /// Reçoit les vrais signaux POSIX : chaque vecteur qui a un handler et correspond à un signal
    /// (voir `signal`) intercepte ce signal. Une seule VM à la fois ; faux si une autre l'a déjà.
    /// Les actions d'origine sont rétablies quand le handler est retiré ou la VM détruite.
    pub fn attach_signals(&mut self) -> bool {
        if self.signals {
            return true;
        }
        if !signal::attach() {
            return false;
        }
        self.signals = true;
        for n in 0..VECTORS {
            if self.irq.handled & (1 << n) != 0 {
                self.saved_actions[n as usize] = signal::install(n);
            }
        }
        true
    }

    /// Writes to `w` every value that enters the VM from outside, with the instruction count at which
    /// it enters, the instruction that reads it included (research track #97, inventory of the host's non-determinism): `sys OP STATUS
    /// DIGEST` (the result a `Sys` op leaves for `FETCH`), `clock US`, `idle R`, `key K`, `pending
    /// BITS` (interrupts raised from outside: signals, jobs, children), `irq N` (delivery). Two runs
    /// whose journals agree up to an event executed the same instructions up to it, if these points
    /// are the only inputs.
    /// The sink gets each line, newline included (a closure, so that it needs no `std`).
    pub fn trace_inputs(&mut self, sink: InputSink) {
        self.input_trace = Some(sink);
    }

    fn note_input(&mut self, kind: &str, a: u64, b: u64) {
        let n = self.instructions();
        if let Some(sink) = self.input_trace.as_mut() {
            sink(&format!("{n} {kind} {a} {b}\n"));
        }
    }

    /// Horloge virtuelle (tests, déterministe) : `Clock` part de 0, avance de 1 µs toutes les
    /// `VIRTUAL_IPS` instructions exécutées, et `Idle` saute directement à l'échéance.
    pub fn set_virtual_clock(&mut self) {
        self.virtual_clock = true;
        self.vclock = 0;
        self.vbase = self.timed();
    }

    /// Rhythm perturbation for tests: with a non-zero `seed`, the length of each slice set by
    /// `SetQuantum` is drawn deterministically from `seed` in `[quantum / 2, 3 * quantum / 2]`
    /// instead of being `quantum`, so timer ticks (preemption, `Delay` deadlines) fall at other
    /// instructions; so is the slice with which `run` alternates this VM and its child VMs
    /// (`tree_slice`). The same seed gives the same run; child VMs get a seed derived from it. 0 (the
    /// default) turns it off.
    pub fn set_rhythm(&mut self, seed: u64) {
        self.rhythm = if seed == 0 { 0 } else { rhythm_mix(seed) };
    }

    /// Length of the next slice: `quantum`, or a length drawn around it under `set_rhythm`.
    fn next_slice(&mut self) -> u64 {
        if self.quantum == 0 {
            return u64::MAX;
        }
        if self.rhythm == 0 {
            return self.quantum;
        }
        (self.quantum / 2 + self.next_rhythm() % (self.quantum + 1)).max(1)
    }

    /// Rhythm seed of a child VM made at `salt` (its instruction count): derived from ours
    /// (splitmix64), 0 when the rhythm is off.
    pub(crate) fn child_rhythm(&self, salt: u64) -> u64 {
        if self.rhythm == 0 { 0 } else { rhythm_mix(self.rhythm ^ salt) }
    }

    /// Slice of `run` when this VM has children (its own slice, then a round of its deterministic
    /// queue with that budget): `DEFAULT_SLICE`, or a length drawn around it under `set_rhythm`, so
    /// the interleaving of a VM and its children moves too.
    fn tree_slice(&mut self) -> u64 {
        if self.rhythm == 0 {
            return DEFAULT_SLICE;
        }
        DEFAULT_SLICE / 2 + self.next_rhythm() % (DEFAULT_SLICE + 1)
    }

    /// Next value of the rhythm's xorshift generator (non-zero state stays non-zero).
    fn next_rhythm(&mut self) -> u64 {
        let mut x = self.rhythm;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.rhythm = x;
        x
    }

    /// Instructions qui comptent dans le temps virtuel (toutes sauf celles de `fs::CLOCK_HIDE`).
    pub(crate) fn timed(&self) -> u64 {
        let n = self.instructions();
        n - self.hidden - self.hide_from.map_or(0, |m| n - m) + self.billed
    }

    /// Facture `bytes` octets traités d'un coup, à raison de `per` octets par instruction de temps :
    /// le temps virtuel avance, et la tranche en cours (`SetQuantum`) est entamée d'autant (le
    /// `TICK` arrive à l'instruction suivante si elle est épuisée). Rien pendant `CLOCK_HIDE`.
    /// Déterministe : le coût dépend de la taille, pas de la durée réelle.
    pub(crate) fn bill(&mut self, bytes: u64, per: u64) {
        let cost = bytes / per;
        if cost == 0 || self.hide_from.is_some() {
            return;
        }
        self.billed = self.billed.saturating_add(cost);
        if self.quantum != 0 {
            self.resync();
            self.quantum_left = self.quantum_left.saturating_sub(cost).max(1);
            self.arm();
        }
    }

    /// Instructions de temps facturées depuis la création de la VM (`bill`).
    pub fn billed(&self) -> u64 {
        self.billed
    }

    /// Instructions exécutées depuis la création de la VM.
    /// Code de sortie demandé par le programme (op `EXIT_STATUS`, 0-255), ou `None`.
    pub fn exit_status(&self) -> Option<u8> {
        self.exit_status
    }

    pub fn instructions(&self) -> u64 {
        self.retired + (self.armed - self.countdown)
    }

    /// Mode fuzz : couverture des `ip` comptés (plages de `cov`) à chaque instruction interprétée
    /// (couper le JIT), et `next` qui reçoit, à chaque op `FUZZ_NEXT`, le constat de l'entrée finie
    /// (texte, vide = rien) et sa couverture (celle des `ip` et la table des bytecodes déclarée par
    /// le programme), et rend l'entrée suivante (None : fin, l'op rend -1) ; ou une entrée de
    /// départ fournie par le programme (`Event::Seed`, valeur rendue ignorée).
    #[cfg(feature = "fuzz")]
    pub fn set_fuzz(&mut self, cov: crate::fuzz::Coverage, next: crate::fuzz::Hook) {
        self.fuzz = Some(Box::new(FuzzState {
            cov,
            next,
            st_map: None,
            mark: 0,
        }));
    }

    /// op `FUZZ_NEXT` : sans mode fuzz, -ENOSYS.
    #[cfg(not(feature = "fuzz"))]
    fn fuzz_next(&mut self, _p1: u64, _l1: u64, _p2: u64, _l2: u64) -> Result<i64, VmError> {
        Ok(-fs::ENOSYS)
    }

    #[cfg(feature = "fuzz")]
    fn fuzz_next(&mut self, p1: u64, l1: u64, p2: u64, l2: u64) -> Result<i64, VmError> {
        let verdict = self.mem.read_bytes(p1, l1)?;
        let spec = String::from_utf8_lossy(&self.mem.read_bytes(p2, l2)?).into_owned();
        let Some(mut f) = self.fuzz.take() else {
            return Ok(-fs::ENOSYS);
        };
        // entrée de départ fournie par le programme
        if spec == "seed" {
            (f.next)(crate::fuzz::Event::Seed(&verdict));
            self.fuzz = Some(f);
            return Ok(0);
        }
        let mut w = spec.split_whitespace().filter_map(|x| x.parse::<u64>().ok());
        if let (Some(a), Some(n)) = (w.next(), w.next()) {
            f.st_map = Some((a, n));
        }
        // couverture de l'entrée finie : ip du Lisp, puis bytecodes (relus et remis à zéro)
        let mut map = f.cov.take();
        if let Some((a, n)) = f.st_map {
            let st = self.mem.read_bytes(a, n)?;
            for (i, b) in st.iter().enumerate() {
                let k = (i * 2654435761) & (crate::fuzz::MAP_SIZE - 1);
                map[k] = map[k].saturating_add(*b);
            }
            self.mem.write_bytes(a, &vec![0; n as usize])?;
        }
        let next = (f.next)(crate::fuzz::Event::Done {
            verdict: &verdict,
            map: &map,
        });
        f.mark = self.instructions();
        f.cov.take();
        self.fuzz = Some(f);
        Ok(match next {
            Some(d) => {
                self.sys_result = d;
                self.sys_result.len() as i64
            }
            None => -1,
        })
    }

    /// Instructions exécutées depuis la dernière op `FUZZ_NEXT` (boucle sans fin d'une entrée).
    #[cfg(feature = "fuzz")]
    pub fn fuzz_instructions(&self) -> u64 {
        self.fuzz.as_ref().map_or(0, |f| self.instructions() - f.mark)
    }

    /// Valeur de `Clock` (µs).
    pub fn clock_us(&self) -> u64 {
        if let Some(t) = self.replica {
            t
        } else if self.virtual_clock {
            self.vclock + (self.timed() + self.foreign - self.vbase) / VIRTUAL_IPS
        } else {
            self.start.elapsed().as_micros() as u64
        }
    }

    /// `Clock` sans les instructions faites ailleurs dans l'arbre (horloge virtuelle) ; sinon `Clock`.
    pub fn own_clock_us(&self) -> u64 {
        if self.replica.is_none() && self.virtual_clock {
            self.vclock + self.timed().saturating_sub(self.vbase) / VIRTUAL_IPS
        } else {
            self.clock_us()
        }
    }

    /// Interruptions en attente (bit n = vecteur n).
    pub fn pending_interrupts(&self) -> u64 {
        self.irq.pending
    }

    /// État du drapeau IF.
    pub fn interrupts_enabled(&self) -> bool {
        self.if_flag
    }

    pub fn sp(&self) -> u64 {
        self.sp
    }

    pub fn fp(&self) -> u64 {
        self.fp
    }

    pub fn ip(&self) -> u64 {
        self.ip
    }

    pub fn code(&self) -> &[Instr] {
        &self.code
    }

    /// Les `n` cellules du sommet (bas vers haut), moins si la pile est plus petite.
    pub fn top(&self, n: usize) -> Vec<u64> {
        let from = self.sp.saturating_sub(n as u64);
        (from..self.sp).filter_map(|a| self.mem.read(a).ok()).collect()
    }

    /// Adresse de la dernière instruction exécutée dans chaque cadre, du plus interne au plus externe
    /// (utile après une erreur). Les adresses de retour sont lues dans les cadres d'appel.
    pub fn backtrace(&self) -> Vec<u64> {
        self.frames().into_iter().map(|(ip, _)| ip).collect()
    }

    /// Cadres de la pile, du plus interne au plus externe : `(adresse de l'instruction en cours,
    /// fp du cadre)` ; le dernier est le cadre principal (fp = 0) sauf pile corrompue.
    pub fn frames(&self) -> Vec<(u64, u64)> {
        let mut frames = Vec::new();
        let mut fp = self.fp;
        if self.ip > 0 {
            frames.push((self.ip - 1, fp));
        }
        // chaque cadre occupe au moins 3 cellules : la boucle est bornée par la taille de la pile
        while fp >= 3 && frames.len() <= self.sp as usize {
            let (Ok(ret), Ok(old_fp)) = (self.mem.read(fp - 3), self.mem.read(fp - 2)) else {
                break;
            };
            if old_fp >= fp {
                frames.push((ret.wrapping_sub(1), u64::MAX));
                break;
            }
            fp = old_fp;
            frames.push((ret.wrapping_sub(1), fp));
        }
        frames
    }

    /// Cellule `cell` de la mémoire (lecture seule, sans la borne de `sp`).
    pub fn cell(&self, cell: u64) -> Result<u64, VmError> {
        self.mem.read(cell)
    }

    /// Valeurs émises par `Print`.
    pub fn output(&self) -> &[i64] {
        &self.output
    }

    /// Toutes les sorties (`Print` et `PutChar`) dans l'ordre d'émission.
    pub fn log(&self) -> &[Out] {
        &self.log
    }

    /// Octets émis par `PutChar`.
    pub fn text(&self) -> Vec<u8> {
        self.log
            .iter()
            .filter_map(|o| if let Out::Char(c) = o { Some(*c) } else { None })
            .collect()
    }

    /// Contenu de la pile, du bas vers le haut.
    pub fn stack(&self) -> Vec<u64> {
        (0..self.sp).map(|a| self.mem.read(a).unwrap()).collect()
    }

    /// Exécute jusqu'à `Halt` ou une erreur : avec le JIT s'il est actif (`set_jit`), sinon
    /// l'interpréteur ; mêmes effets, mêmes erreurs, même compte d'instructions.
    pub fn run(&mut self) -> Result<(), VmError> {
        loop {
            if self.children.is_empty() {
                self.nonblocking = false;
                self.slice_limit = u64::MAX;
                self.resync();
                // attente commencée par une tranche non bloquante : finie ici en bloquant
                self.unpark()?;
                // `Yielded` : un enfant vient d'être créé (`fs::VM_SPAWN`) → tranches
                if self.run_any()? == Status::Halted {
                    return Ok(());
                }
            } else {
                // VM enfants : elles tournent par tranches avec celle-ci, sans jamais la bloquer
                let slice = self.tree_slice();
                match self.run_slice(slice)? {
                    Status::Halted => return Ok(()),
                    Status::Parked => self.wait_parked(self.park_timeout()),
                    _ => {}
                }
            }
        }
    }

    /// Exécute au plus `budget` instructions sans jamais bloquer le fil : `Halted`, `Yielded`
    /// (tranche finie) ou `Parked` (la VM attend une échéance, une entrée ou un événement ;
    /// rappeler `run_slice` plus tard, `wait_parked` attend pour elle). Mêmes effets et même
    /// compte d'instructions que `run` : une tranche ne change rien à l'exécution.
    pub fn run_slice(&mut self, budget: u64) -> Result<Status, VmError> {
        self.run_slice_counted(budget).map(|r| r.0)
    }

    /// `run_slice`, et les instructions faites par la VM et ses enfants green pendant la tranche.
    pub(crate) fn run_slice_counted(&mut self, budget: u64) -> Result<(Status, u64), VmError> {
        let t = self.tick(budget)?;
        // garée, mais un enfant a avancé : pas d'attente
        let s = if t.status == Status::Parked && t.active {
            Status::Yielded
        } else {
            t.status
        };
        Ok((s, t.executed))
    }

    /// Une tranche de cette VM seule (ses enfants : `tick`).
    pub(crate) fn own_slice(&mut self, budget: u64) -> Result<Status, VmError> {
        self.nonblocking = true;
        let r = self.run_slice_inner(budget);
        self.nonblocking = false;
        self.slice_limit = u64::MAX;
        self.resync();
        r
    }

    fn run_slice_inner(&mut self, budget: u64) -> Result<Status, VmError> {
        if !self.unpark()? {
            return Ok(Status::Parked);
        }
        self.slice_limit = self.instructions().saturating_add(budget.max(1));
        self.resync();
        self.run_any()
    }

    /// Interpréteur ou JIT jusqu'à une raison d'arrêt (`Halted`, ou en tranche `Yielded`/`Parked`).
    fn run_any(&mut self) -> Result<Status, VmError> {
        if self.jit.is_some() {
            return self.run_jit();
        }
        self.run_interp()
    }

    pub(crate) fn run_interp(&mut self) -> Result<Status, VmError> {
        loop {
            match self.step()? {
                Status::Running => {}
                s => return Ok(s),
            }
        }
    }

    /// Finit l'attente commencée (résultat empilé) : vrai si elle est finie (ou s'il n'y en avait
    /// pas), faux si la VM attend toujours (seulement en mode non bloquant).
    fn unpark(&mut self) -> Result<bool, VmError> {
        let Some(p) = self.park else { return Ok(true) };
        let block = !self.nonblocking;
        let r = match p {
            Park::Idle { deadline, watch_input } => self.idle_at(deadline, watch_input, block),
            Park::ReadKey => self.read_key_at(block).map(|k| k.unwrap_or(u64::MAX)),
        };
        match r {
            Some(v) => {
                if self.input_trace.is_some() {
                    let kind = if matches!(p, Park::Idle { .. }) { "idle" } else { "key" };
                    self.note_input(kind, v, 0);
                }
                self.park = None;
                self.park_since = None;
                self.park_until = None;
                self.park_virtual = false;
                self.park_vremaining = None;
                self.push(v)?;
                Ok(true)
            }
            None => Ok(false),
        }
    }

    /// VM garée (et ses enfants) : attente au plus jusqu'au premier réveil prévu (`None` : pas
    /// d'échéance).
    pub fn park_timeout(&self) -> Option<Duration> {
        self.tree_timeout().map(|u| u.saturating_duration_since(Instant::now()))
    }

    /// Garée en attendant le terminal (entrée) ?
    pub fn parked_on_input(&self) -> bool {
        self.io.is_some() && matches!(self.park, Some(Park::ReadKey | Park::Idle { watch_input: true, .. }))
    }

    pub fn is_parked(&self) -> bool {
        self.park.is_some()
    }

    /// Attend (au plus `timeout`) un réveil possible de cette VM garée : entrée du terminal,
    /// signal, événement d'un job (tube de réveil). Sert à l'exécuteur quand toutes ses VM
    /// attendent ; il relance ensuite `run_slice` (qui revérifie tout).
    pub fn wait_parked(&mut self, timeout: Option<Duration>) {
        let Some((timeout, vremaining)) = self.wait_plan(timeout) else {
            return;
        };
        let started = Instant::now();
        self.wait_real(timeout);
        if let Some(r) = vremaining {
            let waited = started.elapsed().as_micros() as u64;
            self.advance_virtual(waited.min(r));
        }
    }

    /// Ce qu'attend cette VM garée, sans attendre : `None` = elle peut repartir tout de suite
    /// (interruption livrable, temps virtuel avancé jusqu'à l'échéance, ou plus rien ne peut
    /// arriver) ; sinon attente réelle d'au plus le délai rendu, et échéance virtuelle restante
    /// (µs) : le temps virtuel de l'arbre avancera ensuite du temps réel attendu (au plus elle).
    pub(crate) fn wait_plan(&mut self, timeout: Option<Duration>) -> Option<(Option<Duration>, Option<u64>)> {
        if self.deliverable() {
            return None;
        }
        if self.tree_virtually_parked() {
            // horloge virtuelle, rien de réel : le temps de tout l'arbre saute à la première échéance
            match self.tree_virtual_remaining() {
                Some(us) => {
                    self.advance_virtual(us);
                    return None;
                }
                None if self.tree_can_be_stuck() => {
                    // l'état des enfants (lu sous leur verrou) avant les vecteurs, jamais l'inverse
                    // (voir `children::consume`) : un enfant natif qui s'est mis en pause ou a fini
                    // après le premier `deliverable` a levé son vecteur, à livrer
                    if !self.deliverable() {
                        self.tree_stuck = true;
                    }
                    return None;
                }
                // un parent peut encore envoyer un message : attente réelle
                None => {}
            }
        }
        // échéance virtuelle avec un enfant natif (temps réel) : attendue en temps réel
        let vremaining = if self.virtual_clock { self.tree_virtual_remaining() } else { None };
        Some((timeout.or_else(|| vremaining.map(Duration::from_micros)), vremaining))
    }

    fn wait_real(&mut self, timeout: Option<Duration>) {
        let watch = self.parked_on_input();
        match &mut self.io {
            Some(io) if watch => {
                if io.wait_event(timeout) == term::Wake::Signal {
                    signal::drain();
                }
            }
            // signaux POSIX (une seule VM du processus) : le tube de réveil commun
            _ if self.signals => {
                if signal::wait(timeout) {
                    signal::drain();
                }
            }
            // sinon son propre réveil (jobs, messages) : pas de réveil perdu entre fils
            _ => {
                self.notifier.wait(timeout);
            }
        }
    }

    pub fn step(&mut self) -> Result<Status, VmError> {
        self.countdown -= 1;
        if self.countdown == 0 {
            if self.retired + self.armed > self.slice_limit {
                // fin de tranche : l'instruction n'est pas faite (le compte à rebours la recompte)
                self.countdown = 1;
                return Ok(Status::Yielded);
            }
            self.slow_path()?;
        }
        let instr = *usize::try_from(self.ip)
            .ok()
            .and_then(|i| self.code.get(i))
            .ok_or(VmError::IpOutOfRange(self.ip))?;
        #[cfg(feature = "fuzz")]
        if let Some(f) = self.fuzz.as_mut() {
            f.cov.hit(self.ip);
        }
        self.ip += 1;
        match instr {
            Instr::Nop => {}
            Instr::Halt => return Ok(Status::Halted),
            Instr::Push(v) => self.push(v)?,
            Instr::Pop => {
                self.pop()?;
            }
            Instr::Fp => self.push(self.fp)?,
            Instr::FAdd => self.fbin2(|a, b| a + b)?,
            Instr::FSub => self.fbin2(|a, b| a - b)?,
            Instr::FMul => self.fbin2(|a, b| a * b)?,
            Instr::FDiv => self.fbin2(|a, b| a / b)?,
            Instr::FNeg => {
                let a = f64::from_bits(self.pop()?);
                self.push((-a).to_bits())?;
            }
            Instr::FLt => self.fcmp(|a, b| a < b)?,
            Instr::FLte => self.fcmp(|a, b| a <= b)?,
            Instr::FEq => self.fcmp(|a, b| a == b)?,
            Instr::IToF => {
                let n = self.pop()? as i64;
                self.push((n as f64).to_bits())?;
            }
            Instr::FToI => {
                let f = f64::from_bits(self.pop()?);
                // [-2^63, 2^63) : tronqué vers zéro ; NaN et au-delà : dépassement
                if !(-9_223_372_036_854_775_808.0..9_223_372_036_854_775_808.0).contains(&f) {
                    return Err(VmError::Overflow);
                }
                self.push(libm::trunc(f) as i64 as u64)?;
            }
            Instr::FMath => {
                let x = f64::from_bits(self.pop()?);
                let k = self.pop()?;
                self.push(fmath(k, x).ok_or(VmError::Overflow)?.to_bits())?;
            }
            Instr::FBin => {
                let b = f64::from_bits(self.pop()?);
                let a = f64::from_bits(self.pop()?);
                let k = self.pop()?;
                let r = fbin(k, a, b).ok_or(VmError::Overflow)?;
                self.push(r.to_bits())?;
            }
            Instr::FToText => {
                let adr = self.pop()?;
                let f = f64::from_bits(self.pop()?);
                let s = float_text(f);
                self.check_below_sp(adr, s.len() as u64)?;
                self.mem.write_bytes(adr, s.as_bytes())?;
                self.push(s.len() as u64)?;
            }
            Instr::TextToF => {
                let n = self.pop()?;
                let adr = self.pop()?;
                self.check_below_sp(adr, n)?;
                let r = core::str::from_utf8(self.mem.bytes(adr, n)?).ok().and_then(parse_float);
                self.push(r.map_or(u64::MAX, f64::to_bits))?;
            }
            Instr::Dup => {
                let v = self.peek()?;
                self.push(v)?;
            }
            Instr::Trap(code) => return Err(VmError::Trap(code)),
            Instr::PutChar => {
                let v = self.pop()?;
                match &mut self.io {
                    Some(io) => io.put(v as u8),
                    None => self.log.push(Out::Char(v as u8)),
                }
            }
            Instr::Sti => {
                self.set_if(true);
                if self.irq.key != 0 {
                    self.poll_irq_key();
                }
            }
            Instr::SetIrqKey => self.irq.key = self.pop()?,
            Instr::SetQuantum => {
                self.retired += self.armed - self.countdown;
                self.quantum = self.pop()?;
                self.quantum_left = self.next_slice();
                self.arm();
            }
            Instr::Clock => {
                let t = match self.replay_take(InputKind::Clock) {
                    Some(e) => e.a,
                    None => self.clock_us(),
                };
                if self.input_trace.is_some() {
                    self.note_input("clock", t, 0);
                }
                self.push(t)?
            }
            Instr::IrqWanted => {
                let w = self.irq_wanted();
                self.push(u64::from(w))?;
            }
            Instr::Idle | Instr::IdleQuiet => {
                let us = self.pop()?;
                let watch_input = instr == Instr::Idle;
                let deadline = (us != u64::MAX).then(|| self.clock_us().saturating_add(us));
                let replayed = self.replay_take(InputKind::Idle).map(|e| e.a);
                match replayed.or_else(|| self.idle_at(deadline, watch_input, !self.nonblocking)) {
                    Some(r) => {
                        if self.input_trace.is_some() {
                            self.note_input("idle", r, 0);
                        }
                        self.push(r)?
                    }
                    None => {
                        self.park = Some(Park::Idle { deadline, watch_input });
                        return Ok(Status::Parked);
                    }
                }
            }
            Instr::InputReady => {
                let r = match self.replay_take(InputKind::Ready) {
                    Some(e) => e.a != 0,
                    None => self.input_ready(),
                };
                if self.input_trace.is_some() {
                    self.note_input("ready", u64::from(r), 0);
                }
                self.push(u64::from(r))?;
            }
            Instr::Cli => self.set_if(false),
            Instr::SetHandler => {
                let addr = self.pop()?;
                let n = self.pop()?;
                if n >= VECTORS {
                    return Err(VmError::BadVector(n));
                }
                let slot = &mut self.saved_actions[n as usize];
                if addr == NO_HANDLER {
                    self.irq.handled &= !(1 << n);
                    if let Some(saved) = slot.take() {
                        signal::uninstall(n, saved);
                    }
                } else {
                    if addr >= self.code.len() as u64 {
                        return Err(VmError::BadJump(addr));
                    }
                    self.handlers[n as usize] = addr;
                    self.irq.handled |= 1 << n;
                    if self.signals && slot.is_none() {
                        *slot = signal::install(n);
                    }
                }
                self.set_if(self.if_flag);
            }
            Instr::Raise => {
                let n = self.pop()?;
                self.raise(n)?;
            }
            Instr::Sys => {
                let op = self.pop()?;
                let l2 = self.pop()?;
                let p2 = self.pop()?;
                let l1 = self.pop()?;
                let p1 = self.pop()?;
                // the count before the op: loading an image (`IMAGE_LOAD`) sets it
                let at = self.instructions();
                let status = match self.replay_sys(op, p1, l1, p2, l2) {
                    Some(r) => r?,
                    None => self.sys(op, p1, l1, p2, l2)?,
                };
                if self.input_trace.is_some() {
                    let line = replay::sys_line(at, op, status, &self.sys_result);
                    if let Some(sink) = self.input_trace.as_mut() {
                        sink(&line);
                    }
                }
                self.push(status as u64)?;
            }
            Instr::ReadKey => match self
                .replay_take(InputKind::Key)
                .map(|e| Some(e.a))
                .or_else(|| self.read_key_at(!self.nonblocking))
            {
                Some(k) => {
                    if self.input_trace.is_some() {
                        self.note_input("key", k.unwrap_or(u64::MAX), 0);
                    }
                    self.push(k.unwrap_or(u64::MAX))?
                }
                None => {
                    self.park = Some(Park::ReadKey);
                    return Ok(Status::Parked);
                }
            },
            Instr::Flush => {
                if let Some(io) = &mut self.io {
                    io.flush();
                }
            }
            Instr::TermSize => {
                let (c, r) = match &self.io {
                    Some(io) => io.size(),
                    None => self.term_size,
                };
                self.push(u64::from(c) * 65536 + u64::from(r))?;
            }
            Instr::Print => {
                let v = self.pop()? as i64;
                self.output.push(v);
                self.log.push(Out::Int(v));
            }

            Instr::Add => self.checked(i64::checked_add)?,
            Instr::Sub => self.checked(i64::checked_sub)?,
            Instr::Mul => self.checked(i64::checked_mul)?,
            Instr::Div => {
                let (a, b) = self.pop2()?;
                if b == 0 {
                    return Err(VmError::DivByZero);
                }
                self.push(a.checked_div(b).ok_or(VmError::Overflow)? as u64)?;
            }
            Instr::Mod => {
                let (a, b) = self.pop2()?;
                if b == 0 {
                    return Err(VmError::DivByZero);
                }
                self.push(a.checked_rem(b).ok_or(VmError::Overflow)? as u64)?;
            }
            Instr::Neg => {
                let a = self.pop()? as i64;
                self.push(a.checked_neg().ok_or(VmError::Overflow)? as u64)?;
            }

            Instr::AddOvf => self.overflowing(i64::overflowing_add)?,
            Instr::SubOvf => self.overflowing(i64::overflowing_sub)?,
            Instr::MulOvf => self.overflowing(i64::overflowing_mul)?,

            Instr::And => self.binary(|a, b| a & b)?,
            Instr::Or => self.binary(|a, b| a | b)?,
            Instr::Xor => self.binary(|a, b| a ^ b)?,
            Instr::Not => {
                let a = self.pop()?;
                self.push((a == 0) as u64)?;
            }
            Instr::Shl => self.shift(|a, n| ((a as u64) << n) as i64)?,
            Instr::Shr => self.shift(|a, n| a >> n)?,
            Instr::Shru => self.shift(|a, n| ((a as u64) >> n) as i64)?,

            Instr::Eq => self.binary(|a, b| (a == b) as i64)?,
            Instr::Neq => self.binary(|a, b| (a != b) as i64)?,
            Instr::Gt => self.binary(|a, b| (a > b) as i64)?,
            Instr::Gte => self.binary(|a, b| (a >= b) as i64)?,
            Instr::Lt => self.binary(|a, b| (a < b) as i64)?,
            Instr::Lte => self.binary(|a, b| (a <= b) as i64)?,

            Instr::Jump(t) => self.jump(t)?,
            Instr::JmpIfTrue(t) => {
                if self.pop()? != 0 {
                    self.jump(t)?;
                }
            }
            Instr::JmpIfFalse(t) => {
                if self.pop()? == 0 {
                    self.jump(t)?;
                }
            }
            Instr::JumpTable(n) => {
                // ip vaut déjà celle-ci + 1
                let i = self.pop()?;
                let k = if (i as i64) >= 0 && i < n { i } else { n };
                let t = self.ip.checked_add(k).ok_or(VmError::BadJump(u64::MAX))?;
                self.jump(t)?;
            }

            Instr::Alloc(n) => {
                let end = self
                    .sp
                    .checked_add(n)
                    .filter(|&e| e <= self.mem.len() as u64)
                    .ok_or(VmError::StackOverflow)?;
                // pages déjà à zéro non écrites (réservation du tas au démarrage : mémoire neuve)
                self.mem.zero_cells(self.sp as usize, (end - self.sp) as usize)?;
                self.sp = end;
            }
            Instr::Free(n) => {
                if n > self.sp - self.fp {
                    return Err(VmError::StackUnderflow);
                }
                self.sp -= n;
            }
            Instr::LoadLocal(k) => {
                let v = self.read_local(k)?;
                self.push(v)?;
            }
            Instr::StoreLocal(k) => {
                let v = self.pop()?;
                self.write_local(k, v)?;
            }
            Instr::Load => self.load(8, false)?,
            Instr::Load8 => self.load(1, false)?,
            Instr::Load16 => self.load(2, false)?,
            Instr::Load32 => self.load(4, false)?,
            Instr::Load8S => self.load(1, true)?,
            Instr::Load16S => self.load(2, true)?,
            Instr::Load32S => self.load(4, true)?,
            Instr::Store => self.store(8)?,
            Instr::Store8 => self.store(1)?,
            Instr::Store16 => self.store(2)?,
            Instr::Store32 => self.store(4)?,
            Instr::MemCopy => {
                let n = self.pop()?;
                let src = self.pop()?;
                let dst = self.pop()?;
                self.check_below_sp(src, n)?;
                self.check_below_sp(dst, n)?;
                self.mem.copy_within(src, dst, n)?;
                self.bill(n, BULK_BYTES_PER_INSTR);
            }
            Instr::MemFill => {
                let w = self.pop()?;
                let n = self.pop()?;
                let dst = self.pop()?;
                self.check_below_sp(dst, n.checked_mul(8).ok_or(VmError::BadAddress(dst))?)?;
                self.mem.fill_words(dst, n, w)?;
                self.bill(n.saturating_mul(8), BULK_BYTES_PER_INSTR);
            }
            Instr::MemCmp => {
                let n = self.pop()?;
                let b = self.pop()?;
                let a = self.pop()?;
                self.check_below_sp(a, n)?;
                self.check_below_sp(b, n)?;
                let (x, y) = (self.mem.bytes(a, n)?, self.mem.bytes(b, n)?);
                let d = x.iter().zip(y).find(|(p, q)| p != q).map_or(0, |(&p, &q)| p as i64 - q as i64);
                self.push(d as u64)?;
                self.bill(n, BULK_BYTES_PER_INSTR);
            }
            Instr::StrLen => {
                let a = self.pop()?;
                let limit = self.sp.saturating_mul(8);
                if a >= limit {
                    return Err(VmError::BadAddress(a));
                }
                let zone = self.mem.bytes(a, limit - a)?;
                let n = zone.iter().position(|&c| c == 0).ok_or(VmError::BadAddress(a))?;
                self.push(n as u64)?;
                self.bill(n as u64, BULK_BYTES_PER_INSTR);
            }
            Instr::MemFind => {
                let m = self.pop()?;
                let b = self.pop()?;
                let n = self.pop()?;
                let a = self.pop()?;
                self.check_below_sp(a, n)?;
                self.check_below_sp(b, m)?;
                let (hay, needle) = (self.mem.bytes(a, n)?, self.mem.bytes(b, m)?);
                let i = if needle.is_empty() {
                    Some(0)
                } else if needle.len() > hay.len() {
                    None
                } else {
                    let first = needle[0];
                    (0..=hay.len() - needle.len()).find(|&i| hay[i] == first && hay[i..i + needle.len()] == *needle)
                };
                self.push(i.map_or(-1, |i| i as i64) as u64)?;
                // billed by the bytes scanned (like `StrLen`), not by the whole range given: a loop
                // that finds the next separator in the rest of a buffer stays linear
                self.bill(i.map_or(n, |i| i as u64 + m), BULK_BYTES_PER_INSTR);
            }
            Instr::MemHash => {
                let n = self.pop()?;
                let a = self.pop()?;
                self.check_below_sp(a, n)?;
                let h = self
                    .mem
                    .bytes(a, n)?
                    .iter()
                    .fold(5381u32, |h, &c| h.wrapping_mul(33).wrapping_add(c as u32));
                self.push(h as u64)?;
                self.bill(n, BULK_BYTES_PER_INSTR);
            }
            Instr::Cas => {
                let new = self.pop()?;
                let expected = self.pop()?;
                let a = self.pop()?;
                let old = self.atomic_word(a)?;
                if old == expected {
                    self.mem.store(a, 8, new)?;
                }
                self.push(old)?;
            }
            Instr::Xchg => self.atomic(|_, v| Some(v))?,
            Instr::FetchAdd => self.atomic(|old, d| (old as i64).checked_add(d as i64).map(|r| r as u64))?,
            Instr::FetchAnd => self.atomic(|old, m| Some(old & m))?,
            Instr::FetchOr => self.atomic(|old, m| Some(old | m))?,
            Instr::FetchXor => self.atomic(|old, m| Some(old ^ m))?,

            Instr::Call { addr, nargs } => self.call(addr, nargs)?,
            Instr::CallIndirect { nargs } => {
                let addr = self.pop()?;
                self.call(addr, nargs)?;
            }
            Instr::Ret(nret) => {
                if self.fp == 0 {
                    return Err(VmError::NoFrame);
                }
                if nret > self.sp - self.fp {
                    return Err(VmError::StackUnderflow);
                }
                let mut rets = Vec::with_capacity(nret as usize);
                for a in self.sp - nret..self.sp {
                    rets.push(self.mem.read(a)?);
                }
                let nargs = self.mem.read(self.fp - 1)?;
                let old_fp = self.mem.read(self.fp - 2)?;
                let ret_ip = self.mem.read(self.fp - 3)?;
                // retour d'interruption : IF rétabli, valeurs de retour jetées (la pile interrompue est intacte)
                if self.irq_fps.last() == Some(&self.fp) {
                    self.irq_fps.pop();
                    self.set_if(true);
                    rets.clear();
                }
                self.sp = self.fp - 3 - nargs;
                self.fp = old_fp;
                self.ip = ret_ip;
                for v in rets {
                    self.push(v)?;
                }
            }
        }
        Ok(Status::Running)
    }

    /// `Sti` puis `Cli` exécutées maintenant (IF fermé, `countdown` : compte à rebours) n'auraient
    /// aucun effet que leur compte : `arm` ne forcerait pas la livraison (rien de livrable, ni signal
    /// ni notification, voir `arm`), pas de sondage de la touche d'interruption, pas de couverture,
    /// et ni la tranche ni la fin de quantum ne tombent sur elles. Le JIT fait alors la paire sans
    /// l'interpréteur (`jit::jit_sti_cli`) ; le compte à rebours, réarmé à IF fermé, est le même.
    /// `IrqWanted` : un `Sti` maintenant aurait-il un effet autre que son compte (voir `Instr`) ? Le
    /// drapeau IF et le compte à rebours n'y entrent pas : une fin de tranche se voit au test suivant,
    /// quand elle a mis `TICK` en attente.
    /// La touche d'interruption est sondée ici comme par `Sti` (une fois sur 512).
    pub(crate) fn irq_wanted(&mut self) -> bool {
        if self.irq.key != 0 {
            self.poll_irq_key();
        }
        // seulement l'état de la VM : signaux et notifications, venus d'autres fils, sont rassemblés
        // dans `pending` par le chemin lent (`arm` le fait tomber sur l'instruction suivante) ; les
        // regarder ici rendrait le compte d'instructions dépendant de leur rythme
        self.irq.pending & self.irq.handled != 0
    }

    pub(crate) fn sti_cli_quiet(&self, countdown: u64) -> bool {
        !self.if_flag
            && countdown > 2
            && self.irq.key == 0
            && self.coverage.is_none()
            && (self.irq.handled == 0
                || (self.irq.pending & self.irq.handled == 0 && !(self.signals && signal::any()) && !self.notifier.any()))
    }

    /// `MemCopy` (`fill` faux) ou `MemFill` exécutée depuis le code natif (`jit::jit_bulk`) quand
    /// rien d'autre ne se passerait que dans `step` : `countdown > 1` (le chemin lent ne tombe pas
    /// sur elle : ni tranche, ni interruption, ni couverture), moins de `BULK_BYTES_PER_INSTR` octets
    /// (rien à facturer), opérandes valides. Rend vrai si elle est faite ; sinon rien n'est changé et
    /// le code natif passe par `step` (mêmes erreurs).
    pub(crate) fn bulk_quiet(&mut self, fill: bool, countdown: u64) -> bool {
        if countdown <= 1 || cfg!(feature = "fuzz") {
            return false;
        }
        let sp = self.sp;
        if matches!(self.bulk_short(fill), Ok(true)) {
            return true;
        }
        self.sp = sp;
        false
    }

    fn bulk_short(&mut self, fill: bool) -> Result<bool, VmError> {
        if fill {
            let w = self.pop()?;
            let n = self.pop()?;
            let dst = self.pop()?;
            if n >= BULK_BYTES_PER_INSTR / 8 {
                return Ok(false);
            }
            self.check_below_sp(dst, n * 8)?;
            self.mem.fill_words(dst, n, w)?;
        } else {
            let n = self.pop()?;
            let src = self.pop()?;
            let dst = self.pop()?;
            if n >= BULK_BYTES_PER_INSTR {
                return Ok(false);
            }
            self.check_below_sp(src, n)?;
            self.check_below_sp(dst, n)?;
            self.mem.copy_within(src, dst, n)?;
        }
        Ok(true)
    }

    fn set_if(&mut self, on: bool) {
        self.if_flag = on;
        self.watch = on && self.irq.handled != 0;
        self.resync();
    }

    /// Le compte à rebours est arrivé à 0 : décompte de la tranche, fin de tranche, livraison.
    fn slow_path(&mut self) -> Result<(), VmError> {
        self.quantum_left -= self.armed;
        self.retired += self.armed;
        self.armed = 0;
        if self.quantum_left == 0 {
            // fin de tranche : `TICK` en attente, tranche suivante
            self.quantum_left = self.next_slice();
            if self.quantum != 0 {
                self.irq.pending |= 1 << TICK;
            }
        }
        if self.watch {
            self.merge_external();
            if self.irq.pending & self.irq.handled != 0 {
                self.deliver()?;
            }
        }
        self.arm();
        if let Some(c) = &self.coverage
            && let Some(b) = usize::try_from(self.ip).ok().and_then(|i| c.get(i))
        {
            b.store(true, core::sync::atomic::Ordering::Relaxed);
        }
        Ok(())
    }

    fn arm(&mut self) {
        let mut n = self.quantum_left;
        // couverture : le chemin lent à chaque instruction (rien de plus dans la boucle sinon)
        if self.coverage.is_some() {
            n = 1;
        }
        if self.watch && self.replaying() {
            // replay: the slow path stops at the next recorded merge, never on the host's bits
            n = if self.irq.pending & self.irq.handled != 0 {
                1
            } else {
                n.min(SIGNAL_POLL)
            };
            if let Some(at) = self.replay_next_pending()
                && at > self.retired
            {
                n = n.min(at - self.retired);
            }
        } else if self.watch {
            n = if self.irq.pending & self.irq.handled != 0 || (self.signals && signal::any()) || self.notifier.any() {
                1
            } else {
                n.min(SIGNAL_POLL)
            };
        }
        // fin de tranche : le chemin lent tourne juste après la dernière instruction de la tranche
        n = n.min(self.slice_limit.saturating_sub(self.retired).saturating_add(1));
        self.armed = n;
        self.countdown = n;
    }

    /// Décompte les instructions déjà faites de la tranche, puis réarme.
    fn resync(&mut self) {
        self.quantum_left -= self.armed - self.countdown;
        self.retired += self.armed - self.countdown;
        self.arm();
    }

    /// Touches programmées dont l'instant est atteint → touches en attente.
    fn admit_keys(&mut self) {
        let now = self.clock_us();
        while self.scheduled.front().is_some_and(|&(t, _)| t <= now) {
            let (_, k) = self.scheduled.pop_front().unwrap();
            self.input.push_back(k);
        }
    }

    /// `InputReady` : `ReadKey` rendrait-il un événement sans attendre ?
    fn input_ready(&mut self) -> bool {
        match &mut self.io {
            Some(io) => io.wait_event(Some(Duration::ZERO)) == term::Wake::Input,
            None => {
                self.admit_keys();
                // file vide sans touche programmée : `ReadKey` rend tout de suite la fin de l'entrée
                !self.input.is_empty() || self.scheduled.is_empty()
            }
        }
    }

    /// `Idle` (`watch_input`) / `IdleQuiet` jusqu'à `deadline` (µs de `Clock`) : 0 délai écoulé,
    /// 1 entrée, 2 interruption livrable, 3 rien ne peut arriver ; sans `block`, `None` au lieu
    /// d'attendre (VM garée : `park_until` = réveil prévu).
    fn idle_at(&mut self, deadline: Option<u64>, watch_input: bool, block: bool) -> Option<u64> {
        if core::mem::take(&mut self.tree_stuck) {
            return Some(3);
        }
        // un message d'un parent ou d'un enfant peut arriver
        let can_receive = self.can_receive();
        // touche d'interruption armée (REPL pendant une évaluation) : une attente sans lecteur de
        // touches (un processus attend un programme, `tail -f` muet) la guette aussi, sinon Ctrl-C
        // n'était vu qu'au prochain calcul (sondage à `Sti`)
        let watch_irq = !watch_input && self.irq.key != 0;
        loop {
            if watch_irq && self.take_key(self.irq.key) {
                self.raise_external(1 << signal::SIGINT);
            }
            if self.deliverable() {
                return Some(2);
            }
            if self.watch_inbox && self.link.as_ref().is_some_and(|l| l.has_inbox()) {
                return Some(4);
            }
            if watch_input && self.io.is_none() {
                self.admit_keys();
                if !self.input.is_empty() {
                    return Some(1);
                }
            }
            let now = self.clock_us();
            let arrival = if (watch_input || watch_irq) && self.io.is_none() {
                self.scheduled.front().map(|&(t, _)| t)
            } else {
                None
            };
            // prochain événement attendu : échéance ou arrivée d'une touche programmée
            let wake_at = match (deadline, arrival) {
                (Some(d), Some(a)) => Some(d.min(a)),
                (d, a) => d.or(a),
            };
            let mut remaining = wake_at.map(|w| w.saturating_sub(now));
            if remaining == Some(0) {
                if arrival.is_some_and(|a| a <= now) {
                    continue;
                }
                return Some(0);
            }
            if self.replica.is_some() {
                // réplique : un message du parent n'est vu qu'ici, quand rien d'autre ne tourne et
                // après les échéances : au même point sur toutes les répliques, quel que soit le
                // moment où il est arrivé ; une échéance future n'échoit qu'avec l'heure d'une entrée
                if !self.replica_raised
                    && self.link.as_ref().is_some_and(|l| l.has_inbox())
                    && self.irq.handled & (1 << fs::JOBS_VECTOR) != 0
                {
                    self.replica_raised = true;
                    self.notifier.mark_any();
                    self.irq.pending |= 1 << fs::JOBS_VECTOR;
                    return Some(2);
                }
                remaining = None;
            }
            let fs_busy = self.fs.as_ref().is_some_and(|f| f.busy());
            if self.virtual_clock && self.io.is_none() && !fs_busy && !can_receive {
                // rien d'autre ne peut arriver : le temps saute au prochain événement
                match remaining {
                    Some(r) => self.vclock += r,
                    None => return Some(3),
                }
                continue;
            }
            let timeout = remaining.map(Duration::from_micros);
            if !block {
                // pas d'attente ici : l'exécuteur attend pour toutes ses VM
                match &mut self.io {
                    Some(io) if watch_input => match io.wait_event(Some(Duration::ZERO)) {
                        term::Wake::Input => return Some(1),
                        term::Wake::Signal => {
                            signal::drain();
                            continue;
                        }
                        term::Wake::Timeout => {}
                    },
                    _ => {
                        if timeout.is_none() && !self.signals && !fs_busy && !can_receive {
                            return Some(3);
                        }
                    }
                }
                if self.virtual_clock && self.io.is_none() && !fs_busy {
                    // temps virtuel commun à l'arbre des VM : avancé quand toutes attendent
                    self.park_virtual = true;
                    self.park_vremaining = remaining;
                    self.park_until = None;
                    return None;
                }
                let since = *self.park_since.get_or_insert_with(Instant::now);
                if self.virtual_clock
                    && let Some(r) = remaining
                    && since.elapsed() >= Duration::from_micros(r)
                {
                    // attente réelle écoulée : le temps virtuel avance d'autant (comme en bloquant)
                    self.vclock += r;
                    self.park_since = None;
                    continue;
                }
                self.park_until = timeout.map(|t| if self.virtual_clock { since + t } else { Instant::now() + t });
                return None;
            }
            if watch_irq
                && self.signals
                && let Some(w) = self.io.as_mut().and_then(|io| io.wait_raw(timeout))
            {
                // des octets arrivés : `take_key` les décode au tour suivant
                match w {
                    term::Wake::Input => {}
                    term::Wake::Signal => signal::drain(),
                    term::Wake::Timeout => {
                        if self.virtual_clock {
                            self.vclock += remaining.unwrap_or(0);
                        }
                    }
                }
                continue;
            }
            // a wait for real devices (the network, interrupt lines, jobs: `fs_busy`) ended early
            // by an event: the virtual clock also moves by the real time waited, else it would
            // crawl at the pace of the instructions run between events, and a machine woken often
            // (a network card) would leave its timers (retransmissions, a driver's polls) far
            // behind. The test harnesses (`MemFs`, never busy) are not concerned.
            let real_world = self.virtual_clock && fs_busy;
            let waited_from = Instant::now();
            match &mut self.io {
                Some(io) if watch_input => match io.wait_event(timeout) {
                    term::Wake::Input => {
                        self.credit_real_wait(real_world, waited_from, remaining);
                        return Some(1);
                    }
                    term::Wake::Signal => {
                        signal::drain();
                        self.credit_real_wait(real_world, waited_from, remaining);
                    }
                    term::Wake::Timeout => {
                        if self.virtual_clock {
                            self.vclock += remaining.unwrap_or(0);
                        }
                    }
                },
                _ => {
                    if timeout.is_none() && !self.signals && !fs_busy && !can_receive {
                        return Some(3);
                    }
                    let woken = if self.signals {
                        let w = signal::wait(timeout);
                        if w {
                            signal::drain();
                        }
                        w
                    } else {
                        self.notifier.wait(timeout)
                    };
                    if !woken && self.virtual_clock {
                        // attente réelle (un vrai programme tourne) : le temps virtuel avance d'autant
                        self.vclock += remaining.unwrap_or(0);
                    } else if woken {
                        self.credit_real_wait(real_world, waited_from, remaining);
                    }
                }
            }
        }
    }

    /// The virtual clock moved by the real time waited since `from` (at most `remaining`, the time
    /// left to the next deadline), when `real_world`: a wait for real events that ended early.
    fn credit_real_wait(&mut self, real_world: bool, from: Instant, remaining: Option<u64>) {
        if real_world {
            let waited = from.elapsed().as_micros() as u64;
            self.vclock += remaining.map_or(waited, |r| waited.min(r));
        }
    }

    /// Interruptions venues de l'extérieur : signaux POSIX (VM attachée) et événements des jobs.
    fn merge_external(&mut self) {
        if self.replaying() {
            // the recorded merges, at their instruction count; the host's bits are dropped
            if self.signals {
                let _ = signal::take();
            }
            let _ = self.notifier.take();
            self.replay_pending();
            return;
        }
        let before = self.irq.pending;
        if self.signals {
            self.irq.pending |= signal::take();
        }
        let bits = self.notifier.take();
        // réplique : un message du parent ne lève rien ici (le moment dépend du rythme réel) ;
        // il est vu à l'`Idle` (`idle_at`)
        self.irq.pending |= if self.replica.is_some() {
            bits & !(1 << fs::JOBS_VECTOR)
        } else {
            bits
        };
        if self.input_trace.is_some() && self.irq.pending != before {
            self.note_input("pending", self.irq.pending & !before, 0);
        }
    }

    /// The interrupt key seen outside `merge_external` (journaled as a merge).
    fn raise_external(&mut self, bits: u64) {
        let before = self.irq.pending;
        self.irq.pending |= bits;
        if self.input_trace.is_some() && self.irq.pending != before {
            self.note_input("pending", self.irq.pending & !before, 0);
        }
    }

    /// `REPLICA_CLOCK` : l'heure d'une entrée (µs) ; elle ne recule jamais.
    fn replica_clock(&mut self, args: &str) -> i64 {
        let Ok(t) = args.trim().parse::<u64>() else {
            return -fs::EINVAL;
        };
        match self.replica {
            Some(now) => {
                self.replica = Some(t.max(now));
                0
            }
            None => -fs::EPERM,
        }
    }

    /// Mode réplique posé à la création (`clock=T`), heure `t` ; l'aléa est amorcé par elle (la
    /// même pour toutes les répliques d'une session).
    pub(crate) fn enter_replica(&mut self, t: u64) {
        self.replica = Some(t);
        self.replica_rng = t ^ 0x5851_F42D_4C95_7F2D;
    }

    /// Réplique scellée : seules les ops qui ne dépendent pas de l'hôte passent (`REPLICA_OPS`) ;
    /// l'heure murale (`TIME`) est celle de la réplique (décalage du fuseau 0) ; l'aléa de `CRYPTO`
    /// vient de son générateur ; tout le reste (fichiers, environnement, programmes, réseau, images,
    /// débogueur) rend `-EPERM`. `None` : op permise, traitée comme ailleurs.
    fn replica_sys(&mut self, op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Result<Option<i64>, VmError> {
        let Some(t) = self.replica else {
            return Ok(None);
        };
        match op {
            fs::TIME => {
                self.sys_result = format!("{} {} 0", t / 1_000_000, t % 1_000_000).into_bytes();
                Ok(Some(self.sys_result.len() as i64))
            }
            fs::CRYPTO => {
                let a = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                let b = self.mem.read_bytes(p2, l2)?;
                self.bill((a.len() + b.len()) as u64, CRYPTO_BYTES_PER_INSTR);
                let mut state = self.replica_rng;
                let (status, out) = crate::net::crypto(&a, &b, &mut |buf: &mut [u8]| {
                    for x in buf.iter_mut() {
                        // splitmix64
                        state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
                        let mut z = state;
                        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
                        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
                        *x = (z ^ (z >> 31)) as u8;
                    }
                });
                self.replica_rng = state;
                self.sys_result = out;
                Ok(Some(status))
            }
            _ if REPLICA_OPS.contains(&op) => Ok(None),
            _ => Ok(Some(-fs::EPERM)),
        }
    }

    /// Une interruption livrable est-elle en attente (signaux et jobs compris) ?
    fn deliverable(&mut self) -> bool {
        self.merge_external();
        self.irq.pending & self.irq.handled != 0
    }

    /// Prochaine touche (`None` intérieur = fin de l'entrée) ; `KEY_SIGNAL` sans attendre si une
    /// interruption livrable est en attente ; sans `block`, `None` au lieu d'attendre (VM garée).
    fn read_key_at(&mut self, block: bool) -> Option<Option<u64>> {
        loop {
            if self.deliverable() {
                return Some(Some(term::KEY_SIGNAL));
            }
            let k = match &mut self.io {
                Some(io) => {
                    if !block {
                        match io.wait_event(Some(Duration::ZERO)) {
                            term::Wake::Input => {}
                            term::Wake::Signal => {
                                signal::drain();
                                continue;
                            }
                            term::Wake::Timeout => {
                                self.park_until = None;
                                return None;
                            }
                        }
                    }
                    io.read_key()
                }
                None => {
                    self.admit_keys();
                    if self.input.is_empty()
                        && let Some(&(t, _)) = self.scheduled.front()
                    {
                        // touche programmée : attendre son arrivée (saut de l'horloge virtuelle)
                        let now = self.clock_us();
                        let wait = t.saturating_sub(now);
                        if self.virtual_clock {
                            self.vclock += wait;
                        } else if !block {
                            self.park_until = Some(Instant::now() + Duration::from_micros(wait));
                            return None;
                        } else {
                            crate::sys::sleep(Duration::from_micros(wait));
                        }
                        self.admit_keys();
                    }
                    self.input.pop_front()
                }
            };
            if k != Some(term::KEY_SIGNAL) {
                return Some(k);
            }
            // réveil par le tube : vidé ici pour ne pas boucler si le bit a déjà été récupéré
            signal::drain();
        }
    }

    /// `key` est-il dans les touches en attente ? (consommé, sans bloquer)
    fn take_key(&mut self, key: u64) -> bool {
        match &mut self.io {
            Some(io) => io.take_key(key),
            None => {
                self.admit_keys();
                let pos = self.input.iter().position(|&k| k == key);
                pos.is_some_and(|i| self.input.remove(i).is_some())
            }
        }
    }

    /// Sondage espacé de la touche d'interruption (à chaque `Sti`).
    fn poll_irq_key(&mut self) {
        self.poll_count = self.poll_count.wrapping_add(1);
        if self.poll_count.is_multiple_of(512) && !self.replaying() && self.take_key(self.irq.key) {
            self.raise_external(1 << signal::SIGINT);
        }
    }

    /// Livre l'interruption en attente de plus petit numéro : appel implicite de son handler
    /// avec le numéro en argument, IF = 0 jusqu'au retour.
    fn deliver(&mut self) -> Result<(), VmError> {
        let n = (self.irq.pending & self.irq.handled).trailing_zeros() as u64;
        if self.input_trace.is_some() {
            self.note_input("irq", n, 0);
        }
        self.irq.pending &= !(1 << n);
        self.push(n)?;
        self.call(self.handlers[n as usize], 1)?;
        self.set_if(false);
        self.irq_fps.push(self.fp);
        Ok(())
    }

    fn call(&mut self, addr: u64, nargs: u64) -> Result<(), VmError> {
        if addr >= self.code.len() as u64 {
            return Err(VmError::BadJump(addr));
        }
        if nargs > self.sp - self.fp {
            return Err(VmError::StackUnderflow);
        }
        if self.sp + 3 > self.mem.len() as u64 {
            return Err(VmError::StackOverflow);
        }
        self.push(self.ip)?;
        self.push(self.fp)?;
        self.push(nargs)?;
        self.fp = self.sp;
        self.ip = addr;
        Ok(())
    }

    fn jump(&mut self, target: u64) -> Result<(), VmError> {
        if target >= self.code.len() as u64 {
            return Err(VmError::BadJump(target));
        }
        self.ip = target;
        Ok(())
    }

    /// L'accès de `width` octets à `addr` (en octets) doit tenir entièrement sous `sp`.
    fn fbin2(&mut self, f: impl Fn(f64, f64) -> f64) -> Result<(), VmError> {
        let b = f64::from_bits(self.pop()?);
        let a = f64::from_bits(self.pop()?);
        self.push(f(a, b).to_bits())
    }
    fn fcmp(&mut self, f: impl Fn(f64, f64) -> bool) -> Result<(), VmError> {
        let b = f64::from_bits(self.pop()?);
        let a = f64::from_bits(self.pop()?);
        self.push(f(a, b) as u64)
    }

    fn check_below_sp(&self, addr: u64, width: u64) -> Result<(), VmError> {
        if addr.checked_add(width).is_none_or(|end| end > self.sp.saturating_mul(8)) {
            return Err(VmError::BadAddress(addr));
        }
        Ok(())
    }

    /// Éléments de démarrage lus par le programme (`fs::BOOT_ITEM`).
    pub fn set_boot_items(&mut self, items: Vec<Vec<u8>>) {
        self.boot = items;
    }

    /// Objet du noyau compilé, lu par le programme comme l'élément de démarrage `k` (`fs::BOOT_ITEM`) ;
    /// les VM enfants le reprennent.
    pub fn set_kernel_object(&mut self, object: alloc::sync::Arc<[u8]>) {
        self.kernel_object = Some(object);
    }

    /// Métadonnées de débogage lues par le programme (`fs::DEBUG_INFO` ; `Compiled::vm` les pose).
    pub fn set_debug_info(&mut self, bytes: Vec<u8>) {
        self.debug_info = alloc::sync::Arc::new(bytes);
    }

    /// Service de compilation à l'exécution (`fs::LISP_COMPILE`).
    pub fn set_code_service(&mut self, s: Box<dyn CodeService>) {
        self.code_service = Some(s);
    }

    /// Métadonnées de débogage à jour (celles du service s'il y en a un : code ajouté compris).
    pub fn current_debug_info(&self) -> Vec<u8> {
        match &self.code_service {
            Some(s) => s.debug_info(),
            None => self.debug_info.to_vec(),
        }
    }

    /// `LISP_COMPILE` : compile par le service, applique le changement en entier ou rien.
    fn lisp_compile(&mut self, src: &str, args: &str) -> i64 {
        let Some(mut service) = self.code_service.take() else {
            return -fs::ENOSYS;
        };
        let mem = &self.mem;
        let r = match service.compile(src, args, &self.code, &|a| mem.load(a, 8).ok().map(|v| v as i64)) {
            Err(msg) => Err(msg),
            Ok(ch) => {
                let len = self.code.len() as u64 + ch.appended.len() as u64;
                let patches: Vec<Instr> = ch.patches.iter().map(|p| p.1).collect();
                let writes_ok = ch
                    .writes
                    .iter()
                    .all(|(a, b)| a.checked_add(b.len() as u64).is_some_and(|e| e <= self.sp.saturating_mul(8)));
                if !Self::code_fits(&ch.appended, len)
                    || !Self::code_fits(&patches, len)
                    || ch.patches.iter().any(|p| p.0 >= len)
                    || !writes_ok
                    || ch.entry >= len
                {
                    service.reject();
                    Err("internal error: invalid code change".to_string())
                } else {
                    for (a, b) in &ch.writes {
                        self.mem.write_bytes(*a, b).expect("adresse vérifiée");
                    }
                    let start = self.code.len() as u64;
                    self.code_note(codestats::CodeEvent::Change(ch.appended.len() as u64, ch.patches.len() as u64));
                    self.code.extend(ch.appended);
                    // le code ajouté forme une unité (relogeable) ; un remplacement jette le natif
                    if !ch.patches.is_empty() {
                        self.jit_flush();
                    }
                    self.jit_appended(start);
                    for (a, i) in ch.patches {
                        self.patch_at(a, i);
                    }
                    service.accept();
                    Ok((ch.entry, ch.result))
                }
            }
        };
        self.code_service = Some(service);
        match r {
            Ok((entry, result)) => {
                self.sys_result = result;
                entry as i64
            }
            Err(msg) => {
                self.sys_result = msg.into_bytes();
                -fs::EINVAL
            }
        }
    }

    /// Couverture : chaque instruction exécutée est notée (sans JIT : l'interpréteur seul), par
    /// cette VM et les VM enfants créées ensuite. Le code ajouté plus tard n'est pas suivi.
    pub fn enable_coverage(&mut self) {
        self.set_jit(false);
        self.coverage = Some((0..self.code.len()).map(|_| core::sync::atomic::AtomicBool::new(false)).collect());
        self.resync();
    }

    /// Instructions exécutées (par `ip`) depuis `enable_coverage`.
    pub fn coverage(&self) -> Option<Vec<bool>> {
        self.coverage
            .as_ref()
            .map(|c| c.iter().map(|b| b.load(core::sync::atomic::Ordering::Relaxed)).collect())
    }

    /// Image sur disque utilisée par `fs::IMAGE_LOAD` / `fs::IMAGE_SAVE`.
    pub fn set_image(&mut self, cfg: ImageConfig) {
        self.image = Some(cfg);
    }

    /// Image sans fichier : `data` = image à charger (`None` : aucune, le programme démarre depuis
    /// ses sources), et l'image écrite est gardée pour `take_saved_image`. Mêmes vérifications
    /// qu'une image sur disque (empreinte, somme, code).
    pub fn set_image_memory(&mut self, fingerprint: [u8; 32], data: Option<Vec<u8>>) {
        self.image = Some(ImageConfig {
            path: crate::sys::PathBuf::from("(mémoire)"),
            fingerprint,
            load: data.is_some(),
            save: true,
        });
        self.image_mem = Some(data.unwrap_or_default());
    }

    /// Octets de la dernière image écrite en mémoire (`set_image_memory`).
    pub fn take_saved_image(&mut self) -> Option<Vec<u8>> {
        self.image_saved.take()
    }

    /// Ce qui s'est passé pour l'image (chargée, écrite, refusée et pourquoi), dans l'ordre.
    pub fn image_notes(&self) -> &[String] {
        &self.image_notes
    }

    fn image_state(&self) -> crate::image::VmState {
        crate::image::VmState {
            handled: self.irq.handled,
            handlers: self.handlers,
            quantum: self.quantum,
            irq_key: self.irq.key,
            clock_us: self.clock_us(),
            code_base: self.code_base,
            patches: self.patched.iter().map(|&a| (a, self.code[a as usize].encode())).collect(),
            appended: self.code[self.code_base as usize..].iter().map(|i| i.encode()).collect(),
            service: self.code_service.as_ref().map_or_else(Vec::new, |s| s.save()),
        }
    }

    /// Instructions valides pour un code de `len` instructions : cibles des sauts et des appels
    /// dans le code.
    fn code_fits(instrs: &[Instr], len: u64) -> bool {
        instrs.iter().all(|i| match i {
            Instr::Jump(a) | Instr::JmpIfTrue(a) | Instr::JmpIfFalse(a) | Instr::Call { addr: a, .. } => *a < len,
            _ => true,
        })
    }

    fn decode_code(bytes: &[u8]) -> Option<Vec<Instr>> {
        if !bytes.len().is_multiple_of(24) {
            return None;
        }
        bytes
            .chunks(24)
            .map(|c| {
                let w = |k: usize| u64::from_le_bytes(c[8 * k..8 * k + 8].try_into().unwrap());
                Instr::decode([w(0), w(1), w(2)])
            })
            .collect()
    }

    /// `CODE_APPEND` : instructions encodées ajoutées à la fin du code → adresse de la première.
    fn code_append(&mut self, bytes: &[u8]) -> i64 {
        let Some(instrs) = Self::decode_code(bytes) else {
            return -fs::EINVAL;
        };
        let base = self.code.len() as u64;
        if !Self::code_fits(&instrs, base + instrs.len() as u64) {
            return -fs::EINVAL;
        }
        self.code_note(codestats::CodeEvent::Append(instrs.len() as u64));
        self.code.extend(instrs);
        self.jit_appended(base);
        base as i64
    }

    /// `CODE_PATCH` : remplace l'instruction à l'adresse `addr`.
    fn code_patch(&mut self, addr: &str, bytes: &[u8]) -> i64 {
        let len = self.code.len() as u64;
        let (Ok(a), Some(instrs)) = (addr.trim().parse::<u64>(), Self::decode_code(bytes)) else {
            return -fs::EINVAL;
        };
        if a >= len || instrs.len() != 1 || !Self::code_fits(&instrs, len) {
            return -fs::EINVAL;
        }
        self.patch_at(a, instrs[0]);
        self.jit_flush();
        self.code_note(codestats::CodeEvent::Patch);
        0
    }

    /// `VM_CODE_STATS=1` : note un changement du code, et écrit la ligne du rapport quand elle est due.
    pub(crate) fn code_note(&mut self, e: codestats::CodeEvent) {
        if let Some(s) = &mut self.code_stats
            && s.note(e)
        {
            self.code_report("en cours");
        }
    }

    fn code_report(&self, why: &str) {
        if let Some(s) = &self.code_stats {
            let jit = self.jit_stats().map(|j| (j.regions, j.compiled_instructions));
            crate::sys::log(&s.line(why, self.instructions(), jit, self.replica.is_some()));
        }
    }

    /// Remplace l'instruction à `a` ; dans le code de départ, l'adresse est notée et son
    /// instruction d'origine gardée.
    fn patch_at(&mut self, a: u64, i: Instr) {
        if a < self.code_base {
            self.originals.entry(a).or_insert(self.code[a as usize]);
            self.patched.insert(a);
        }
        self.code[a as usize] = i;
    }

    /// Le code de départ tel qu'il a été compilé (sans ajouts, remplacements défaits) : celui
    /// d'une VM du même programme où reprendre un instantané.
    pub(crate) fn pristine_code(&self) -> Vec<Instr> {
        let mut code = self.code[..self.code_base as usize].to_vec();
        for (&a, &i) in &self.originals {
            code[a as usize] = i;
        }
        code
    }

    /// Les instructions d'origine des adresses remplacées (copie d'une VM).
    pub(crate) fn originals(&self) -> alloc::collections::BTreeMap<u64, Instr> {
        self.originals.clone()
    }
    pub(crate) fn set_originals(&mut self, o: alloc::collections::BTreeMap<u64, Instr>) {
        self.originals = o;
    }

    /// Code d'une image : remplacements et ajouts appliqués au code d'origine, s'ils sont valides ;
    /// état du service de compilation.
    fn restore_code(&mut self, state: &crate::image::VmState) -> Result<(), String> {
        let (appended, patches) = self.check_image_code(state)?;
        if let Some(s) = &mut self.code_service
            && !state.service.is_empty()
        {
            s.load(&state.service)?;
        }
        let start = self.code.len() as u64;
        self.code.extend(appended);
        self.jit_flush();
        self.code_note(codestats::CodeEvent::Restore);
        self.jit_appended(start);
        for (a, i) in patches {
            self.patch_at(a, i);
        }
        Ok(())
    }

    #[allow(clippy::type_complexity)]
    fn check_image_code(&self, state: &crate::image::VmState) -> Result<(Vec<Instr>, Vec<(u64, Instr)>), &'static str> {
        if state.code_base != self.code_base || self.code.len() as u64 != self.code_base || !self.patched.is_empty() {
            return Err("code already changed or of another length");
        }
        let appended: Option<Vec<Instr>> = state.appended.iter().map(|w| Instr::decode(*w)).collect();
        let patches: Option<Vec<(u64, Instr)>> = state.patches.iter().map(|(a, w)| Instr::decode(*w).map(|i| (*a, i))).collect();
        let (Some(appended), Some(patches)) = (appended, patches) else {
            return Err("bad instruction");
        };
        let len = self.code_base + appended.len() as u64;
        if !Self::code_fits(&appended, len) || !Self::code_fits(&patches.iter().map(|p| p.1).collect::<Vec<_>>(), len) {
            return Err("bad jump target");
        }
        if patches.iter().any(|(a, _)| *a >= self.code_base) {
            return Err("bad patch address");
        }
        Ok((appended, patches))
    }

    /// `IMAGE_SAVE` : `args` = fin de la mémoire à sauver puis paires de zones sautées.
    fn image_save(&mut self, args: &str) -> i64 {
        let Some(cfg) = self.image.clone() else { return 0 };
        if !cfg.save {
            return 0;
        }
        let nums: Vec<u64> = args.split_whitespace().filter_map(|w| w.parse().ok()).collect();
        let Some((&end, rest)) = nums.split_first() else {
            return -fs::EINVAL;
        };
        let skips: Vec<(u64, u64)> = rest.chunks(2).filter(|c| c.len() == 2).map(|c| (c[0], c[1])).collect();
        let in_memory = self.image_mem.is_some();
        let mut saved = None;
        let r = crate::image::encode(&self.mem, end, &skips, &cfg.fingerprint, &self.image_state()).and_then(|data| {
            let n = data.len();
            if in_memory {
                saved = Some(data);
                Ok(n)
            } else {
                crate::image::save(&cfg.path, &data).map(|_| n)
            }
        });
        if saved.is_some() {
            self.image_saved = saved;
        }
        match r {
            Ok(n) => {
                self.image_notes.push(format!("image written: {} ({n} bytes)", cfg.path.display()));
                0
            }
            Err(e) => {
                self.image_notes.push(format!("image not written: {e}"));
                -fs::EIO
            }
        }
    }

    /// `IMAGE_LOAD` : `args` = limite de la mémoire déjà écrite par le programme.
    fn image_load(&mut self, args: &str) -> i64 {
        // TLS sessions belong to the running system, never to an image
        self.tls.clear();
        let Some(cfg) = self.image.clone() else { return 0 };
        if !cfg.load {
            return 0;
        }
        // en mémoire : les octets sont pris (une seule lecture) ; le mode reste (vecteur vide)
        let data = match self.image_mem.as_mut() {
            Some(d) => core::mem::take(d),
            None => match crate::image::read(&cfg.path) {
                Some(d) => d,
                None => return 0,
            },
        };
        let written: u64 = args.trim().parse().unwrap_or(0);
        let (end, state, segs) = match crate::image::decode(&data, &cfg.fingerprint) {
            Ok(r) => r,
            Err(e) => {
                self.image_notes.push(format!("image ignored ({}): {e}", cfg.path.display()));
                return 0;
            }
        };
        let new_len = state.code_base + state.appended.len() as u64;
        if state.handlers.iter().any(|&a| a >= new_len) || end > self.mem.len() as u64 * 8 {
            self.image_notes.push(format!("image ignored ({}): bad state", cfg.path.display()));
            return 0;
        }
        if let Err(e) = self.restore_code(&state) {
            self.image_notes.push(format!("image ignored ({}): {e}", cfg.path.display()));
            return 0;
        }
        if let Err(e) = crate::image::restore(&mut self.mem, written, &segs) {
            self.image_notes.push(format!("image ignored ({}): {e}", cfg.path.display()));
            return 0;
        }
        // état hors mémoire : vecteurs (signaux POSIX réinstallés), tranche, touche, horloge
        self.handlers = state.handlers;
        self.irq.handled = state.handled;
        for n in 0..VECTORS {
            if self.irq.handled & (1 << n) != 0 && self.signals && self.saved_actions[n as usize].is_none() {
                self.saved_actions[n as usize] = signal::install(n);
            }
        }
        self.irq.key = state.irq_key;
        self.retired += self.armed - self.countdown;
        self.quantum = state.quantum;
        self.quantum_left = if self.quantum == 0 { u64::MAX } else { self.quantum };
        // re-armed before `set_if` resyncs: the instructions of the current arming were just counted
        self.arm();
        if self.virtual_clock {
            self.vclock = state.clock_us;
            self.vbase = self.timed();
        } else {
            self.start = Instant::now()
                .checked_sub(Duration::from_micros(state.clock_us))
                .unwrap_or_else(Instant::now);
        }
        self.set_if(self.if_flag);
        self.image_notes.push(format!("image loaded: {}", cfg.path.display()));
        1
    }

    fn sys(&mut self, op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Result<i64, VmError> {
        if let Some(r) = self.replica_sys(op, p1, l1, p2, l2)? {
            return Ok(r);
        }
        if let Some(r) = self.children_sys(op, p1, l1, p2, l2) {
            return r;
        }
        if let Some(r) = self.tls_sys(op, p1, l1, p2, l2) {
            return r;
        }
        match op {
            fs::FUZZ_NEXT => self.fuzz_next(p1, l1, p2, l2),
            fs::IMAGE_LOAD | fs::IMAGE_SAVE => {
                let a = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                Ok(if op == fs::IMAGE_LOAD {
                    self.image_load(&a)
                } else {
                    self.image_save(&a)
                })
            }
            fs::BOOT_ITEM => {
                let a = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                if a.trim() == "k" {
                    return Ok(match &self.kernel_object {
                        Some(k) => {
                            self.sys_result = k.to_vec();
                            k.len() as i64
                        }
                        None => -fs::ENOENT,
                    });
                }
                match a.trim().parse::<usize>().ok().and_then(|i| self.boot.get(i)) {
                    Some(item) => {
                        self.sys_result = item.clone();
                        Ok(item.len() as i64)
                    }
                    None => Ok(-fs::ENOENT),
                }
            }
            fs::DEBUG_INFO => {
                let info = self.current_debug_info();
                if info.is_empty() {
                    return Ok(-fs::ENOENT);
                }
                self.sys_result = info;
                Ok(self.sys_result.len() as i64)
            }
            // débogueur Lisp dans une VM imbriquée : retiré avec le langage (épique #299, 10i-3d)
            fs::DBG_OPEN | fs::DBG_COMMAND | fs::DBG_CLOSE => Ok(-fs::ENOSYS),
            fs::JIT_HINT => Ok(self.jit_hint(p1) as i64),
            fs::DEBUG_APPEND => {
                let delta = self.mem.read_bytes(p1, l1)?;
                let written: Vec<u64> = String::from_utf8_lossy(&self.mem.read_bytes(p2, l2)?)
                    .split_whitespace()
                    .filter_map(|w| w.parse().ok())
                    .collect();
                Ok(match &mut self.code_service {
                    Some(s) => match s.merge(&delta, &written) {
                        Ok(()) => 0,
                        Err(e) => {
                            self.sys_result = e.into_bytes();
                            -fs::EINVAL
                        }
                    },
                    None => -fs::ENOSYS,
                })
            }
            fs::LISP_COMPILE => {
                let src = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                let args = String::from_utf8_lossy(&self.mem.read_bytes(p2, l2)?).into_owned();
                Ok(pool::blocking(|| self.lisp_compile(&src, &args)))
            }
            fs::CODE_SIZE => Ok(self.code.len() as i64),
            // l1 = 1 : avec le travail facturé (`bill` ; le profileur)
            // 2 : temps virtuel en instructions ; 3 : horloge propre (µs, comme `Clock` mais sans le
            // temps des voisins de l'arbre : les durées notées par le GC d'une VM enfant ne
            // dépendent que d'elle)
            fs::INSTR_COUNT => Ok(match l1 {
                1 => self.instructions() + self.billed,
                2 => self.timed(),
                3 => self.own_clock_us(),
                _ => self.instructions(),
            } as i64),
            fs::REPLICA_CLOCK => {
                let args = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                Ok(self.replica_clock(&args))
            }
            fs::POOL_STATS => {
                self.sys_result = self.pool_stats_text().into_bytes();
                Ok(self.sys_result.len() as i64)
            }
            fs::SHARED_BUFFER => {
                let args = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                let data = if args.trim_start().starts_with("write") {
                    self.mem.read_bytes(p2, l2)?
                } else {
                    Vec::new()
                };
                let r = shared::command(&self.shared, &args, &data, &|id| self.child_shared(id));
                self.bill(r.bytes, BULK_BYTES_PER_INSTR);
                if let Some(out) = r.result {
                    self.sys_result = out;
                }
                Ok(r.status)
            }
            fs::MEM_DIGEST => {
                let args = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                Ok(self.memory_digest(&args))
            }
            fs::RESOURCE => {
                let name = self.mem.read_bytes(p1, l1)?;
                let name = String::from_utf8_lossy(&name);
                Ok(if name.is_empty() {
                    self.sys_result = crate::resources::names().into_bytes();
                    self.sys_result.len() as i64
                } else {
                    match crate::resources::get(&name) {
                        Some(b) => {
                            self.sys_result = b.to_vec();
                            b.len() as i64
                        }
                        None => -fs::ENOENT,
                    }
                })
            }
            fs::CLOCK_HIDE => {
                let n = self.instructions();
                match (l1, self.hide_from) {
                    (1, None) => self.hide_from = Some(n),
                    (0, Some(m)) => {
                        self.hidden += n - m;
                        self.hide_from = None;
                    }
                    (0 | 1, _) => {}
                    _ => return Ok(-fs::EINVAL),
                }
                Ok(0)
            }
            fs::EXIT_STATUS => {
                let t = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                Ok(match t.trim().parse::<u8>() {
                    Ok(n) => {
                        self.exit_status = Some(n);
                        0
                    }
                    Err(_) => -fs::EINVAL,
                })
            }
            fs::CODE_APPEND => {
                let b = self.mem.read_bytes(p1, l1)?;
                Ok(self.code_append(&b))
            }
            fs::CODE_PATCH => {
                let a = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                let b = self.mem.read_bytes(p2, l2)?;
                Ok(self.code_patch(&a, &b))
            }
            fs::CODE_READ => {
                let a = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                let mut it = a.split_whitespace().map(|x| x.parse::<u64>().ok());
                let (Some(Some(start)), Some(Some(count))) = (it.next(), it.next()) else {
                    return Ok(-fs::EINVAL);
                };
                let len = self.code.len() as u64;
                let start = start.min(len);
                let end = start.saturating_add(count).min(len);
                let mut out = Vec::with_capacity(((end - start) * 24) as usize);
                for i in &self.code[start as usize..end as usize] {
                    i.encode().iter().for_each(|w| out.extend_from_slice(&w.to_le_bytes()));
                }
                self.sys_result = out;
                Ok((end - start) as i64)
            }
            fs::LEN => Ok(self.sys_result.len() as i64),
            fs::FETCH => {
                let n = (self.sys_result.len() as u64).min(l1);
                let bytes = &self.sys_result[..n as usize];
                self.mem.write_bytes(p1, bytes)?;
                self.bill(n, BULK_BYTES_PER_INSTR);
                Ok(n as i64)
            }
            _ => {
                let a = self.mem.read_bytes(p1, l1)?;
                let b = self.mem.read_bytes(p2, l2)?;
                // entrées traitées (écritures de fichiers et du réseau, données chiffrées) ; les
                // résultats sont facturés à leur lecture (`FETCH`)
                let input = (a.len() + b.len()) as u64;
                if op == fs::CRYPTO {
                    self.bill(input, CRYPTO_BYTES_PER_INSTR);
                } else {
                    self.bill(input, BULK_BYTES_PER_INSTR);
                }
                let tty = op == fs::EXEC_TTY;
                if let (true, Some(io)) = (tty, &mut self.io) {
                    io.suspend();
                }
                let (status, out) = match &mut self.fs {
                    Some(f) => pool::blocking(|| f.call(op, &a, &b)),
                    None => (-fs::ENOSYS, Vec::new()),
                };
                if tty {
                    match &mut self.io {
                        Some(io) => {
                            io.resume();
                            out.iter().for_each(|&c| io.put(c));
                        }
                        None => self.log.extend(out.iter().map(|&c| Out::Char(c))),
                    }
                }
                self.sys_result = if tty { Vec::new() } else { out };
                Ok(status)
            }
        }
    }

    // inlined: a constant width in each `Load*` of `step` (a fixed-size copy, not a `memcpy` call)
    #[inline(always)]
    fn load(&mut self, width: u64, signed: bool) -> Result<(), VmError> {
        let a = self.pop()?;
        // `check_below_sp` and the memory bound in one compare (same error)
        let mut v = self.mem.load_below(a, width as usize, self.sp)?;
        if signed && width < 8 {
            let shift = 64 - 8 * width;
            v = (((v << shift) as i64) >> shift) as u64;
        }
        self.push(v)
    }

    #[inline(always)]
    fn store(&mut self, width: u64) -> Result<(), VmError> {
        let v = self.pop()?;
        let a = self.pop()?;
        self.mem.store_below(a, width as usize, v, self.sp)
    }

    /// Mot visé par une opération atomique : aligné sur 8, sous `sp`.
    fn atomic_word(&self, a: u64) -> Result<u64, VmError> {
        if !a.is_multiple_of(8) {
            return Err(VmError::Misaligned(a));
        }
        self.check_below_sp(a, 8)?;
        self.mem.load(a, 8)
    }

    /// `adr v -> ancien` : remplace le mot par `f(ancien, v)` (`None` = dépassement, mot inchangé).
    fn atomic(&mut self, f: impl FnOnce(u64, u64) -> Option<u64>) -> Result<(), VmError> {
        let v = self.pop()?;
        let a = self.pop()?;
        let old = self.atomic_word(a)?;
        let new = f(old, v).ok_or(VmError::Overflow)?;
        self.mem.store(a, 8, new)?;
        self.push(old)
    }

    /// `LoadLocal(k)`: a local (`k >= 0`) is bounded by `min(sp, cells)` in one compare, the bound of
    /// `local_addr` and of the memory together (same error, `BadAddress(fp + k)`).
    #[inline(always)]
    fn read_local(&self, k: i64) -> Result<u64, VmError> {
        if k >= 0 {
            let addr = self.fp.wrapping_add_signed(k);
            if addr < self.sp.min(self.mem.len() as u64) {
                // SAFETY: `addr < cells`
                return Ok(unsafe { self.mem.read_checked(addr) });
            }
            return Err(VmError::BadAddress(addr));
        }
        let a = self.local_addr(k)?;
        self.mem.read(a)
    }

    /// `StoreLocal(k)`, as `read_local`.
    #[inline(always)]
    fn write_local(&mut self, k: i64, v: u64) -> Result<(), VmError> {
        if k >= 0 {
            let addr = self.fp.wrapping_add_signed(k);
            if addr < self.sp.min(self.mem.len() as u64) {
                // SAFETY: `addr < cells`
                unsafe { self.mem.write_checked(addr, v) };
                return Ok(());
            }
            return Err(VmError::BadAddress(addr));
        }
        let a = self.local_addr(k)?;
        self.mem.write(a, v)
    }

    fn local_addr(&self, k: i64) -> Result<u64, VmError> {
        let addr = self.fp.wrapping_add_signed(k);
        if k >= 0 {
            if addr < self.sp {
                return Ok(addr);
            }
        } else if self.fp != 0 {
            let nargs = self.mem.read(self.fp - 1)?;
            if k.unsigned_abs() <= nargs {
                return Ok(self.fp - 3 - k.unsigned_abs());
            }
        }
        Err(VmError::BadAddress(addr))
    }

    /// Dépile b puis a (a a été empilé en premier).
    fn pop2(&mut self) -> Result<(i64, i64), VmError> {
        let b = self.pop()? as i64;
        let a = self.pop()? as i64;
        Ok((a, b))
    }

    fn binary(&mut self, f: impl FnOnce(i64, i64) -> i64) -> Result<(), VmError> {
        let (a, b) = self.pop2()?;
        self.push(f(a, b) as u64)
    }

    fn checked(&mut self, f: impl FnOnce(i64, i64) -> Option<i64>) -> Result<(), VmError> {
        let (a, b) = self.pop2()?;
        self.push(f(a, b).ok_or(VmError::Overflow)? as u64)
    }

    fn overflowing(&mut self, f: impl FnOnce(i64, i64) -> (i64, bool)) -> Result<(), VmError> {
        let (a, b) = self.pop2()?;
        let (r, flag) = f(a, b);
        self.push(r as u64)?;
        self.push(flag as u64)
    }

    fn shift(&mut self, f: impl FnOnce(i64, u32) -> i64) -> Result<(), VmError> {
        let n = self.pop()?;
        let a = self.pop()? as i64;
        if n >= 64 {
            return Err(VmError::InvalidShift(n));
        }
        self.push(f(a, n as u32) as u64)
    }

    fn push(&mut self, v: u64) -> Result<(), VmError> {
        if self.sp as usize >= self.mem.len() {
            return Err(VmError::StackOverflow);
        }
        // SAFETY: `sp < cells` (above): the memory bound is the stack's
        unsafe { self.mem.write_checked(self.sp, v) };
        self.sp += 1;
        Ok(())
    }

    /// Dépile en restant dans le cadre courant (on ne touche jamais au cadre sauvegardé).
    fn pop(&mut self) -> Result<u64, VmError> {
        if self.sp <= self.fp {
            return Err(VmError::StackUnderflow);
        }
        self.sp -= 1;
        self.mem.read(self.sp)
    }

    fn peek(&self) -> Result<u64, VmError> {
        if self.sp <= self.fp {
            return Err(VmError::StackUnderflow);
        }
        self.mem.read(self.sp - 1)
    }
}

impl Drop for Vm {
    fn drop(&mut self) {
        self.code_report("à la fin");
        if self.signals {
            for (n, slot) in self.saved_actions.iter_mut().enumerate() {
                if let Some(saved) = slot.take() {
                    signal::uninstall(n as u64, saved);
                }
            }
            signal::detach();
        }
        // la mémoire de Rust d'une VM détruite (code, métadonnées, JIT : plusieurs Mo par conteneur)
        // rendue au système : glibc garde sinon les blocs libérés dans ses arènes (le seuil de mmap
        // grandit après chaque gros bloc rendu)
        // (seulement pour une grosse VM : les petites des tests sont détruites par milliers)
        #[cfg(all(feature = "native", target_os = "linux", target_env = "gnu"))]
        if self.code.len() > 1 << 16 {
            drop(core::mem::take(&mut self.code));
            drop(core::mem::take(&mut self.debug_info));
            drop(self.jit.take());
            drop(self.code_service.take());
            // SAFETY: malloc_trim n'a pas de précondition ; il ne fait que rendre des pages libres
            unsafe {
                libc::malloc_trim(0);
            }
        }
    }
}

/// NaN canonique (`FMath`, `FBin`) : la charge utile d'un NaN dépend de la plateforme
/// (WebAssembly ne la fixe pas) ; les répliques doivent voir les mêmes bits.
pub const CANONICAL_NAN: u64 = 0x7FF8_0000_0000_0000;

fn canonical(x: f64) -> f64 {
    if x.is_nan() { f64::from_bits(CANONICAL_NAN) } else { x }
}

/// Fonctions d'une variable de l'instruction `FMath` (None : numéro inconnu). Par `libm` (Rust pur)
/// et non par celle de la plateforme : mêmes bits partout (x86_64, aarch64, macOS, wasm32) ; NaN
/// canonique.
pub fn fmath(k: u64, x: f64) -> Option<f64> {
    Some(canonical(match k {
        0 => libm::sqrt(x),
        1 => libm::sin(x),
        2 => libm::cos(x),
        3 => libm::tan(x),
        4 => libm::asin(x),
        5 => libm::acos(x),
        6 => libm::atan(x),
        7 => libm::exp(x),
        8 => libm::log(x),
        9 => libm::log10(x),
        10 => libm::floor(x),
        11 => libm::ceil(x),
        12 => libm::round(x),
        13 => libm::trunc(x),
        _ => return None,
    }))
}

/// Fonctions de deux variables de l'instruction `FBin` : 0 puissance, 1 atan2, 2 reste (`fmod`) ;
/// comme `fmath`.
pub fn fbin(k: u64, a: f64, b: f64) -> Option<f64> {
    Some(canonical(match k {
        0 => libm::pow(a, b),
        1 => libm::atan2(a, b),
        2 => libm::fmod(a, b),
        _ => return None,
    }))
}

/// Écriture la plus courte d'un flottant qui se relit à l'identique (`FToText`) : `1.5`, `1e300`,
/// `1e-7`, `NaN`, `inf`, `-inf`, `-0.0` (au plus 32 octets).
pub fn float_text(f: f64) -> String {
    format!("{f:?}")
}

/// Lecture d'un flottant (`TextToF`) : décimal, exposant `e`/`E`, `inf`, `-inf`, `NaN` ; rien d'autre
/// (ni blancs, ni `+inf` écrit autrement, ni texte vide).
pub fn parse_float(s: &str) -> Option<f64> {
    if s.is_empty() || s.len() > 64 || s.contains(char::is_whitespace) {
        return None;
    }
    s.parse::<f64>().ok()
}
