//! VM enfants (plan des conteneurs en VM, plan des conteneurs unifiés) : une VM se copie
//! (`fs::VM_SPAWN`, comme `fork`) ; l'enfant est une VM complète à part (mémoire, pile,
//! registres, code, processus du programme). **Un enfant est une tâche d'une file**
//! (`pool::Task`) : celle du groupe de fils du processus (temps réel, quelques fils système pour
//! toutes les VM), ou la file déterministe de son arbre (`det`, servie par le fil de la VM racine,
//! temps virtuel de l'arbre : par défaut sous horloge virtuelle). Partage pondéré hiérarchique
//! (priorités, voir `pool`). Le parent ne bloque jamais sur un enfant. Ils échangent des messages
//! (octets) par un lien partagé (`Link` : deux boîtes et l'état), et chaque message lève le
//! vecteur `fs::JOBS_VECTOR` chez son destinataire. Un enfant peut avoir ses propres enfants.

use crate::sys::prelude::*;

use super::{Status, Vm};
use crate::error::VmError;
use crate::fs::{self, Notifier};
use crate::sys::Instant;
use crate::sys::{Mutex, MutexGuard};
use alloc::collections::VecDeque;
use alloc::sync::Arc;

/// État d'un enfant vu par son parent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum ChildState {
    Alive,
    Halted,
    Failed(String),
}

/// Ce que parent et enfant partagent.
pub(crate) struct Mailbox {
    /// Du parent vers l'enfant, et de l'enfant vers le parent.
    pub(crate) inbox: VecDeque<Vec<u8>>,
    pub(crate) outbox: VecDeque<Vec<u8>>,
    pub(crate) state: ChildState,
    /// Enfant natif garé (`VM_STATE`), et demande d'arrêt.
    pub(crate) parked: bool,
    pub(crate) kill: bool,
    /// Un clonage attend le retour de la VM à la fin de sa tranche.
    pub(crate) copy_waiting: bool,
    /// Instructions encore permises (`VM_BUDGET`) ; `Some(0)` = en pause ; `None` = sans limite.
    pub(crate) allow: Option<u64>,
    /// Liens directs posés par le parent (`VM_LINK`), pas encore pris par l'enfant ; prochain
    /// numéro de canal ; réveils des frères liés (leur VM voit la fin de celle-ci).
    pub(crate) new_peers: Vec<(u64, Arc<Peer>, usize)>,
    pub(crate) next_peer: u64,
    pub(crate) watchers: Vec<Notifier>,
    /// Priorité parmi ses frères (`priority=N`, `VM_PRIORITY`) : 1 à 9, `DEFAULT_PRIORITY` par défaut.
    pub(crate) priority: u8,
    /// Charge (`fs::POOL_STATS`) : instructions faites (temps virtuel) et tranches, depuis sa
    /// création (groupe de fils et file déterministe ; pas dans un Web Worker).
    pub(crate) used: u64,
    pub(crate) slices: u64,
}

/// Lien direct entre deux enfants d'une même VM : une boîte par côté (messages pour lui) et le
/// lien de chacun avec le parent (son état ; son réveil).
pub(crate) struct Peer {
    boxes: Mutex<[VecDeque<Vec<u8>>; 2]>,
    sides: [Arc<Link>; 2],
}

impl Peer {
    fn other_alive(&self, side: usize) -> bool {
        let mb = self.sides[1 - side].lock();
        mb.state == ChildState::Alive && !mb.kill
    }
}

impl Mailbox {
    /// Fin, pause ou destruction : les frères liés sont réveillés (le vecteur levé sous le verrou).
    fn wake_watchers(&self) {
        for w in &self.watchers {
            w.raise(fs::JOBS_VECTOR);
            w.wake();
        }
    }
}

pub(crate) struct Link {
    mb: Mutex<Mailbox>,
    /// Réveil de l'enfant et du parent (leurs `Notifier`).
    pub(crate) to_child: Notifier,
    pub(crate) to_parent: Notifier,
}

/// Boîte neuve d'un enfant vivant (réveils de l'enfant et du parent).
fn new_link_with(to_child: Notifier, to_parent: Notifier, priority: u8) -> Arc<Link> {
    Arc::new(Link {
        mb: Mutex::new(Mailbox {
            inbox: VecDeque::new(),
            outbox: VecDeque::new(),
            state: ChildState::Alive,
            parked: false,
            kill: false,
            copy_waiting: false,
            allow: None,
            new_peers: Vec::new(),
            next_peer: crate::vm::PEER_BASE,
            watchers: Vec::new(),
            priority,
            used: 0,
            slices: 0,
        }),
        to_child,
        to_parent,
    })
}

/// Boîte d'une VM qui est elle-même un enfant dans un Web Worker (`remote::child_link`).
pub(crate) fn new_link(to_child: Notifier, to_parent: Notifier) -> Arc<Link> {
    new_link_with(to_child, to_parent, DEFAULT_PRIORITY)
}

impl Link {
    pub(crate) fn lock(&self) -> MutexGuard<'_, Mailbox> {
        self.mb.lock().unwrap_or_else(|e| e.into_inner())
    }
    pub(crate) fn has_inbox(&self) -> bool {
        !self.lock().inbox.is_empty()
    }
}

/// Placement demandé (`VM_SPAWN`).
#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    /// Tâche du groupe de fils du processus (`pool`, aussi `native`).
    Pool,
    /// Tâche de la file déterministe de l'arbre, servie par la racine (`det`, aussi `green`).
    Det,
    /// Autre module wasm, dans son Web Worker (`worker` ; la page : `remote.rs`).
    Worker,
}

/// Quota de VM d'un sous-arbre (`maxvms=N`, `fs::VM_MAXVMS`) : chaque VM a son nœud, chaîné à
/// celui de son parent ; `used` = ses descendants vivants (toute la descendance, pas seulement
/// ses enfants), `limit` = au plus combien (`u64::MAX` : pas de limite). Une création est
/// refusée si un ancêtre (ou la VM elle-même) a atteint sa limite ; le compte est rendu à la
/// destruction de la VM (`QuotaGuard`). Opérations rares : un seul verrou pour tout le processus.
pub(crate) struct QuotaNode {
    parent: Option<Arc<QuotaNode>>,
    limit: core::sync::atomic::AtomicU64,
    used: core::sync::atomic::AtomicU64,
}

static QUOTA_LOCK: Mutex<()> = Mutex::new(());

impl QuotaNode {
    pub(crate) fn new(parent: Option<Arc<QuotaNode>>, limit: Option<u64>) -> Arc<QuotaNode> {
        Arc::new(QuotaNode {
            parent,
            limit: core::sync::atomic::AtomicU64::new(limit.unwrap_or(u64::MAX)),
            used: core::sync::atomic::AtomicU64::new(0),
        })
    }
    fn ancestors_and_self(self: &Arc<Self>) -> Vec<Arc<QuotaNode>> {
        let mut v = vec![self.clone()];
        while let Some(p) = v.last().and_then(|n| n.parent.clone()) {
            v.push(p);
        }
        v
    }
    /// Une VM de plus sous ce nœud (et ses ancêtres), si aucun n'est à sa limite.
    fn reserve(self: &Arc<Self>) -> bool {
        use core::sync::atomic::Ordering::SeqCst;
        let _g = QUOTA_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let chain = self.ancestors_and_self();
        if chain.iter().any(|n| n.used.load(SeqCst) >= n.limit.load(SeqCst)) {
            return false;
        }
        for n in &chain {
            n.used.fetch_add(1, SeqCst);
        }
        true
    }
    fn release(self: &Arc<Self>) {
        use core::sync::atomic::Ordering::SeqCst;
        let _g = QUOTA_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        for n in self.ancestors_and_self() {
            let u = n.used.load(SeqCst);
            n.used.store(u.saturating_sub(1), SeqCst);
        }
    }
}

/// Tenu par une VM enfant : sa destruction rend une place à ses ancêtres.
pub(crate) struct QuotaGuard(pub(crate) Arc<QuotaNode>);

impl Drop for QuotaGuard {
    fn drop(&mut self) {
        if let Some(p) = &self.0.parent {
            p.release();
        }
    }
}

/// `maxvms=N` parmi les mots de `VM_SPAWN`.
fn maxvms_word(words: &[&str]) -> Result<Option<u64>, i64> {
    match words.iter().find_map(|w| w.strip_prefix("maxvms=")) {
        None => Ok(None),
        Some(w) => w.parse::<u64>().map(Some).map_err(|_| -fs::EINVAL),
    }
}

/// Priorité d'un enfant qui n'en demande pas, et bornes (`priority=N`, `fs::VM_PRIORITY`).
pub(crate) const DEFAULT_PRIORITY: u8 = 5;
pub(crate) const MIN_PRIORITY: u8 = 1;
pub(crate) const MAX_PRIORITY: u8 = 9;

/// Poids d'une priorité : 2^(p-1) (×2 par cran ; 5 → 16 = `WEIGHT_UNIT`, 9 → 256, 1 → 1).
pub(crate) fn weight(priority: u8) -> u64 {
    1 << (priority.clamp(MIN_PRIORITY, MAX_PRIORITY) - 1)
}

/// Poids de la priorité par défaut : `n` instructions faites à cette priorité comptent pour `n`.
pub(crate) const WEIGHT_UNIT: u64 = 16;

/// Temps virtuel pondéré de `n` instructions faites à la priorité `p`.
pub(crate) fn weighted(n: u64, priority: u8) -> u64 {
    (u128::from(n) * u128::from(WEIGHT_UNIT) / u128::from(weight(priority))) as u64
}

fn parse_priority(w: &str) -> Option<u8> {
    w.parse::<u8>().ok().filter(|p| (MIN_PRIORITY..=MAX_PRIORITY).contains(p))
}

/// `priority=N` parmi les mots de `VM_SPAWN` : `Ok(None)` s'il n'y en a pas, `-EINVAL` hors de 1-9.
fn priority_word(words: &[&str]) -> Result<Option<u8>, i64> {
    match words.iter().find_map(|w| w.strip_prefix("priority=")) {
        None => Ok(None),
        Some(w) => parse_priority(w).map(Some).ok_or(-fs::EINVAL),
    }
}

/// Placement des mots de `VM_SPAWN` : `pool` (ou son ancien nom `native`), `det` (ou `green`) ;
/// sans mot : la file déterministe si l'horloge est virtuelle (harnais, rejeu) ou si la VM n'a
/// pas droit aux fils (`nonative`), sinon le groupe de fils ; deux placements : `-EINVAL` ;
/// `nonative` refuse le groupe de fils demandé (`-EPERM`).
fn placement(vm: &Vm, words: &[&str]) -> Result<Kind, i64> {
    let pool = words.contains(&"pool") || words.contains(&"native") || words.contains(&"worker");
    let det = words.contains(&"det") || words.contains(&"green");
    let kind = match (pool, det) {
        (true, true) => return Err(-fs::EINVAL),
        (true, false) => Kind::Pool,
        (false, true) => Kind::Det,
        (false, false) if vm.virtual_clock || vm.deny_native => Kind::Det,
        (false, false) => Kind::Pool,
    };
    if vm.deny_spawn || (kind == Kind::Pool && vm.deny_native) {
        return Err(-fs::EPERM);
    }
    // without the `native` feature: on wasm32 the thread pool becomes a Web Worker if the host
    // starts them (the page); on bare metal it stays the pool when the kernel gave threads (its
    // other processors); otherwise the deterministic queue of the tree
    #[cfg(not(feature = "native"))]
    let kind = if kind != Kind::Pool {
        kind
    } else if super::remote::enabled() {
        Kind::Worker
    } else if cfg!(target_os = "none") && crate::sys::threads_available() {
        Kind::Pool
    } else {
        Kind::Det
    };
    Ok(kind)
}

pub(crate) struct Child {
    pub(crate) link: Arc<Link>,
    /// Sa tâche (groupe de fils ou file déterministe de l'arbre) ; aucune pour un enfant dans un
    /// Web Worker (`remote` : son numéro chez l'hôte).
    pub(crate) task: Option<Arc<super::pool::Task>>,
    pub(crate) remote: Option<i32>,
    /// Sa place dans le quota des VM, rendue à sa destruction : tenue ici pour un enfant dans un
    /// Web Worker (sa VM, qui la tient sinon, est ailleurs).
    _guard: Option<QuotaGuard>,
    /// Nœud de quota de l'enfant (`VM_MAXVMS`).
    pub(crate) quota: Option<Arc<QuotaNode>>,
    /// Ses tampons partagés (`fs::SHARED_BUFFER give`) ; aucun pour un enfant dans un Web Worker.
    pub(crate) shared: Option<super::shared::SharedTable>,
}

/// Message de mort d'un enfant qui a dépassé son budget d'instructions.
pub(crate) const LIMIT_MESSAGE: &str = "instruction limit exceeded";

impl Child {
    /// Vivant avec un budget, ou un clonage qui attend la fin de sa dernière tranche.
    fn active(&self) -> bool {
        let mb = self.link.lock();
        mb.state == ChildState::Alive && (mb.allow != Some(0) || mb.copy_waiting)
    }
    fn active_or_paused(&self) -> bool {
        let mb = self.link.lock();
        mb.state == ChildState::Alive && !mb.kill
    }
}

impl Drop for Child {
    /// Enfant détruit (`VM_KILL`, ou fin du parent) : détruit tout de suite s'il attend, sinon à
    /// la fin de sa tranche (par le fil qui la fait).
    fn drop(&mut self) {
        {
            let mut mb = self.link.lock();
            mb.kill = true;
            mb.wake_watchers();
        }
        if let Some(t) = &self.task {
            super::pool::kill(t);
        }
        if let Some(h) = self.remote {
            super::remote::kill(h);
        }
    }
}

/// Une tranche d'une VM (et, pour la racine d'une file déterministe, un tour de sa file) : état de
/// la VM elle-même, et « quelque chose a avancé » (une tâche a travaillé, s'est arrêtée, a envoyé
/// un message).
pub(crate) struct Tick {
    pub(crate) status: Status,
    pub(crate) active: bool,
    /// Instructions faites pendant ce tick (la VM, et sa file déterministe si elle la sert), sans
    /// celles que `fs::CLOCK_HIDE` retire (contrôles de mise au point) : c'est ce qu'on impute.
    pub(crate) executed: u64,
}

/// Morceaux recopiés d'un coup : une page ; une page toute à zéro n'est pas écrite (elle reste
/// la page zéro du noyau chez l'enfant, sans être résidente). Des morceaux plus gros écrivaient
/// toutes les pages à zéro d'un morceau qui avait un seul octet non nul.
const COPY_CHUNK: usize = 4096;

/// Message de mort d'un enfant : l'erreur de la VM, sa pile d'appels Lisp (lignes `  #n …`, si
/// le programme a ses métadonnées de débogage : celles de la CLI `lisp`), puis la fin de son texte
/// (sans terminal, ce qu'il a écrit est gardé : le runtime y met le message et la pile d'une
/// erreur fatale), lisible par le parent (`VM_STATE` puis `FETCH`). La première ligne reste
/// l'erreur seule (`VmWorld>>deathReason`).
pub(crate) fn failure_message(vm: &Vm, e: &crate::error::VmError) -> String {
    let mut s = e.to_string();
    for line in backtrace_lines(vm, false) {
        s.push('\n');
        s.push_str(&line);
    }
    let text = vm.text();
    let tail = &text[text.len().saturating_sub(2000)..];
    let tail = String::from_utf8_lossy(tail);
    let tail = tail.trim();
    if !tail.is_empty() {
        s.push('\n');
        s.push_str(tail);
    }
    s
}

/// Message de mort d'un enfant tué par sa limite d'instructions (`limit=N`) : `LIMIT_MESSAGE`
/// puis, comme pour une erreur, sa pile d'appels Lisp (où il en était).
pub(crate) fn limit_message(vm: &Vm) -> String {
    let mut s = LIMIT_MESSAGE.to_string();
    for line in backtrace_lines(vm, true) {
        s.push('\n');
        s.push_str(&line);
    }
    s
}

/// Cadres montrés au plus dans un message de mort : les plus internes, puis les derniers (une
/// récursion sans fin en a des milliers).
const FAILURE_FRAMES_HEAD: usize = 20;
const FAILURE_FRAMES_TAIL: usize = 3;

/// Pile d'appels Lisp d'une VM arrêtée, d'après ses métadonnées de débogage (aucune ligne sans
/// elles). `between` : arrêtée entre deux instructions (limite d'instructions) : le cadre le plus
/// interne est décrit à la prochaine instruction (`ip`), pas à celle qui la précède dans le code
/// (`ip - 1`, juste après une erreur), qui peut être d'une autre fonction (saut en arrière d'une
/// boucle au début d'une fonction).
fn backtrace_lines(vm: &Vm, between: bool) -> Vec<String> {
    let data = vm.current_debug_info();
    if data.is_empty() {
        return Vec::new();
    }
    let Ok(info) = crate::lang::debug::DebugInfo::decode(&data) else {
        return Vec::new();
    };
    let frames = info.frames_at(vm, between.then(|| vm.ip()));
    let n = frames.len();
    let mut out = Vec::new();
    for (depth, f) in frames.iter().enumerate() {
        if depth == FAILURE_FRAMES_HEAD && n > FAILURE_FRAMES_HEAD + FAILURE_FRAMES_TAIL {
            out.push(format!("  … {} cadres", n - FAILURE_FRAMES_HEAD - FAILURE_FRAMES_TAIL));
        }
        if depth < FAILURE_FRAMES_HEAD || depth >= n.saturating_sub(FAILURE_FRAMES_TAIL) {
            out.push(format!("  #{depth} {}", info.frame_line(f)));
        }
    }
    out
}

/// Budget de l'enfant diminué de `n` : vrai s'il vient de s'épuiser (pause ; le vecteur est
/// alors déjà levé chez le parent, réveil à faire par `notify`).
///
/// Un changement qui rend l'enfant inactif (pause, fin) lève le vecteur chez le parent **sous le
/// verrou du lien** : le parent qui voit l'enfant inactif (`can_receive`, sous ce verrou) voit
/// aussi le vecteur (`deliverable`, lu après) ; sinon il pouvait conclure « rien ne peut arriver »
/// entre les deux et rendre 3 (interblocage annoncé à tort).
pub(crate) fn consume(link: &Link, n: u64) -> bool {
    let mut mb = link.lock();
    mb.used = mb.used.saturating_add(n);
    mb.slices += 1;
    match mb.allow {
        Some(a) if a > 0 => {
            mb.allow = Some(a.saturating_sub(n));
            let paused = mb.allow == Some(0);
            if paused {
                link.to_parent.raise(fs::JOBS_VECTOR);
            }
            paused
        }
        _ => false,
    }
}

/// Fin d'un enfant : état et vecteur du parent ensemble (voir `consume`).
pub(crate) fn set_state(link: &Link, state: ChildState) {
    let mut mb = link.lock();
    mb.state = state;
    link.to_parent.raise(fs::JOBS_VECTOR);
    mb.wake_watchers();
}

/// Copie de `src` dans une nouvelle VM : zones de mémoire, registres, interruptions, horloge,
/// code ; `at_sys` : la copie revient du `Sys` en cours avec 0 (fork), sinon elle reprend
/// exactement là où `src` attend (copie d'un enfant garé) ; `mem` : sa mémoire déjà faite (copie à
/// l'écriture, `Memory::cow_copy`), sinon les zones sont copiées.
/// `code` : celui de `src`, déjà copié (`CodeBuf::fork`, en copie à l'écriture).
fn clone_vm(
    src: &Vm,
    code: crate::codebuf::CodeBuf,
    zones: &[(u64, u64)],
    at_sys: bool,
    mem: Option<crate::memory::Memory>,
) -> Option<Box<Vm>> {
    let mut child = Box::new(Vm::with_memory(code, 1).ok()?);
    let copied = mem.is_some();
    child.mem = match mem {
        Some(m) => m,
        None => crate::memory::Memory::new(src.mem.len()).ok()?,
    };
    for &(s, e) in zones.iter().filter(|_| !copied) {
        let mut p = s;
        while p < e {
            // jusqu'à la fin de la page (une zone ne commence pas forcément au début d'une page)
            let n = (e - p).min(COPY_CHUNK as u64 - p % COPY_CHUNK as u64);
            let bytes = src.mem.bytes(p, n).ok()?;
            if bytes.iter().any(|&b| b != 0) {
                child.mem.write_bytes(p, bytes).ok()?;
            }
            p += n;
        }
    }
    child.sp = src.sp;
    child.fp = src.fp;
    child.ip = src.ip;
    child.irq.handled = src.irq.handled;
    child.handlers = src.handlers;
    child.irq_fps = src.irq_fps.clone();
    child.irq.pending = src.irq.pending;
    child.quantum = src.quantum;
    child.rhythm = src.child_rhythm(src.instructions());
    child.quantum_left = src.quantum_left - (src.armed - src.countdown);
    child.retired = src.instructions();
    child.armed = 0;
    child.countdown = 0;
    // horloge : celle de la source continue
    child.start = src.start;
    child.virtual_clock = src.virtual_clock;
    child.vclock = src.vclock;
    child.vbase = src.vbase;
    child.hidden = src.hidden;
    child.hide_from = src.hide_from;
    child.billed = src.billed;
    child.foreign = src.foreign;
    child.replica = src.replica;
    child.replica_raised = src.replica_raised;
    child.replica_rng = src.replica_rng;
    child.term_size = src.term_size;
    // code : celui de la source (code ajouté et remplacements compris), même service de
    // compilation, même JIT (cache partagé : même code, mêmes régions)
    child.code_base = src.code_base;
    child.patched = src.patched.clone();
    child.set_originals(src.originals());
    child.debug_info = src.debug_info.clone();
    child.kernel_object = src.kernel_object.clone();
    child.code_service = src.code_service.as_ref().and_then(|s| s.fork());
    child.jit = src.jit.as_ref().and_then(|j| j.fork());
    child.coverage = src.coverage.clone();
    child.deny_spawn = src.deny_spawn;
    child.deny_native = src.deny_native;
    if !at_sys {
        // attente en cours (son argument déjà dépilé) : reprise telle quelle
        child.park = src.park;
        child.park_until = src.park_until;
        child.park_virtual = src.park_virtual;
        child.park_vremaining = src.park_vremaining;
    }
    child.set_if(src.if_flag);
    if at_sys {
        child.push(0).ok()?;
    }
    Some(child)
}

impl Vm {
    /// Peut recevoir un message (d'un parent ou d'un enfant) : une attente sans échéance n'est
    /// alors pas « rien ne peut arriver ».
    pub(crate) fn can_receive(&self) -> bool {
        self.link.is_some() || self.children.values().any(|c| c.active())
    }

    /// A un enfant vivant dans le groupe de fils : son temps est réel, l'arbre ne fait pas sauter
    /// le sien.
    fn has_native_child(&self) -> bool {
        self.children
            .values()
            .any(|c| c.task.as_ref().is_none_or(|t| !t.is_det()) && c.active())
    }

    /// `VM_SPAWN` : copie de cette VM (`args` = `[native] fin début-de-pile [début fin]…`, octets).
    pub(crate) fn spawn(&mut self, args: &str) -> i64 {
        let words: Vec<&str> = args.split_whitespace().collect();
        if let Some(k) = words.iter().find_map(|w| w.strip_prefix("snap=")) {
            return match k.parse::<u64>() {
                Ok(k) => self.spawn_snapshot(k, &words),
                Err(_) => -fs::EINVAL,
            };
        }
        if let Some(src) = words.iter().find_map(|w| w.strip_prefix("from=")) {
            return match src.parse::<u64>() {
                Ok(id) => self.spawn_from(id, &words),
                Err(_) => -fs::EINVAL,
            };
        }
        let kind = match placement(self, &words) {
            Ok(k) => k,
            Err(e) => return e,
        };
        let budget = words.iter().find_map(|w| w.strip_prefix("limit=")).map(|n| n.parse::<u64>());
        let budget = match budget {
            Some(Ok(n)) => Some(n),
            Some(Err(_)) => return -fs::EINVAL,
            None => None,
        };
        let priority = match priority_word(&words) {
            Ok(p) => p.unwrap_or(DEFAULT_PRIORITY),
            Err(e) => return e,
        };
        let Some(zones) = self.parse_zones(args) else {
            return -fs::EINVAL;
        };
        let code = self.code.fork();
        // `cow` (research track #96, opt-in): the memory in copy-on-write (`Memory::cow_copy_with`,
        // base refreshed in place between copies) instead of the live zones copied: the cost no
        // longer depends on the reserved heap, only on the address range scanned and on the pages
        // written since the previous copy. Always without an operating system (epic #81): the
        // kernel's copy on write shares the pages, where copying the zones took the whole live
        // heap (about 50 MiB) per child VM
        let mem = if words.contains(&"cow") || cfg!(target_os = "none") {
            let top = self.sp * 8;
            let stamp = [self.instructions(), self.sp, self.ip];
            usize::try_from(top).ok().and_then(|n| self.mem.cow_copy_with(n, stamp, true))
        } else {
            None
        };
        let Some(child) = clone_vm(self, code, &zones, true, mem) else {
            return -fs::EINVAL;
        };
        self.adopt(child, &words, kind, budget, priority)
    }

    /// `VM_SPAWN from=ID` : copie de l'enfant ID qui attend (garé ou en pause).
    fn spawn_from(&mut self, src: u64, words: &[&str]) -> i64 {
        let kind = match placement(self, words) {
            Ok(k) => k,
            Err(e) => return e,
        };
        let asked = match priority_word(words) {
            Ok(p) => p,
            Err(e) => return e,
        };
        // `clock=T` : la copie est une réplique (heure T µs)
        let clock = match words.iter().find_map(|w| w.strip_prefix("clock=")).map(|t| t.parse::<u64>()) {
            Some(Ok(t)) => Some(t),
            Some(Err(_)) => return -fs::EINVAL,
            None => None,
        };
        // une copie garde la priorité de sa source, sauf `priority=N` ; toute la mémoire écrite
        // jusqu'au sommet de sa pile, en copie à l'écriture (multicœur, étape 1 : la source et ses
        // copies partagent les pages que personne n'écrit ; sinon pages nulles sautées) ; la source
        // doit attendre (garée, ou en pause) : sa copie reprend là où elle attend
        let copy = |vm: &mut Vm, link: &Link| -> Result<(Box<Vm>, u8), i64> {
            let waiting = vm.park.is_some() || link.lock().allow == Some(0);
            if !waiting {
                return Err(-fs::EINVAL);
            }
            let priority = asked.unwrap_or(link.lock().priority);
            let top = vm.sp * 8;
            let stamp = [vm.instructions(), vm.sp, vm.ip];
            let mem = usize::try_from(top).ok().and_then(|n| vm.mem.cow_copy(n, stamp));
            let code = vm.code.fork();
            clone_vm(vm, code, &[(0, top)], false, mem)
                .map(|c| (c, priority))
                .ok_or(-fs::EINVAL)
        };
        let r = match self.children.get(&src) {
            // sa VM, si elle n'est pas en pleine tranche
            Some(Child {
                task: Some(task), link, ..
            }) if link.lock().state == ChildState::Alive => task.with_vm(|vm| copy(vm, link)),
            // dans un Web Worker : copiée par son Worker, dans un autre Worker
            Some(Child { remote: Some(h), link, .. }) if link.lock().state == ChildState::Alive => {
                if clock.is_some() {
                    return -fs::EINVAL;
                }
                let (h, waiting, p) = {
                    let mb = link.lock();
                    (*h, mb.allow == Some(0) || mb.parked, mb.priority)
                };
                if !waiting {
                    return -fs::EINVAL;
                }
                return self.adopt_remote_copy(h, words, asked.unwrap_or(p));
            }
            _ => Err(-fs::ESRCH),
        };
        let (child, priority) = match r {
            Ok(x) => x,
            Err(e) => return e,
        };
        let mut child = child;
        if let Some(t) = clock {
            child.enter_replica(t);
        }
        self.adopt(child, words, kind, None, priority)
    }

    /// `VM_SPAWN snap=K` : reprise de l'instantané reçu K (d'un autre participant : non fiable)
    /// dans une VM du même programme ; seulement une réplique, toujours scellée et sans enfants ;
    /// pas de JIT (son cache est celui de notre code, pas du code ajouté de l'instantané).
    fn spawn_snapshot(&mut self, k: u64, words: &[&str]) -> i64 {
        let kind = match placement(self, words) {
            Ok(k) => k,
            Err(e) => return e,
        };
        let priority = match priority_word(words) {
            Ok(p) => p.unwrap_or(DEFAULT_PRIORITY),
            Err(e) => return e,
        };
        if kind == Kind::Worker {
            return -fs::EINVAL;
        }
        let Some(packed) = self.snapshots_in.remove(&k) else {
            return -fs::ENOENT;
        };
        let Some(data) = crate::lz::decompress(&packed, self.mem.len() * 8 + (64 << 20)) else {
            return -fs::EINVAL;
        };
        self.bill(data.len() as u64, super::BULK_BYTES_PER_INSTR);
        // en delta : sur une copie de la base `base=T`, d'empreinte celle de l'instantané
        let mut child = if let Some(announced) = Vm::delta_base(&data) {
            let Some(t) = words
                .iter()
                .find_map(|w| w.strip_prefix("base="))
                .and_then(|t| t.parse::<u64>().ok())
            else {
                return -fs::EINVAL;
            };
            match self.child_base_fingerprint(t) {
                Ok(fp) if fp == announced => {}
                _ => return -fs::EINVAL,
            }
            let copy = match self.children.get(&t) {
                Some(Child { task: Some(task), .. }) => task.with_vm(|b| {
                    let top = b.sp * 8;
                    let stamp = [b.instructions(), b.sp, b.ip];
                    let mem = usize::try_from(top).ok().and_then(|n| b.mem.cow_copy(n, stamp));
                    let code = b.code.fork();
                    clone_vm(b, code, &[(0, top)], false, mem).ok_or(-fs::EINVAL)
                }),
                _ => Err(-fs::ESRCH),
            };
            let Ok(mut child) = copy else { return -fs::EINVAL };
            if child.apply_delta(&data, &announced).is_err() || child.replica.is_none() {
                return -fs::EINVAL;
            }
            child
        } else {
            let Ok(mut child) = Vm::with_memory(self.pristine_code(), self.mem.len()) else {
                return -fs::EINVAL;
            };
            child.code_base = self.code_base;
            child.code_service = self.code_service.as_ref().and_then(|s| s.fork());
            child.coverage = self.coverage.clone();
            if child.restore_snapshot(&data).is_err() || child.replica.is_none() {
                return -fs::EINVAL;
            }
            Box::new(child)
        };
        child.deny_spawn = true;
        child.deny_native = true;
        self.adopt(child, words, kind, None, priority)
    }

    /// Empreinte de l'enfant T comme base d'instantanés en delta, gardée tant que son état
    /// (instructions, pile, instruction) ne change pas ; il doit attendre (garé ou en pause), sinon
    /// `-EAGAIN` ; pas un enfant d'ici : `-ESRCH`.
    fn child_base_fingerprint(&mut self, t: u64) -> Result<[u8; 32], i64> {
        let cached = self.base_fps.get(&t).copied();
        let r = match self.children.get(&t) {
            Some(Child {
                task: Some(task), link, ..
            }) if link.lock().state == ChildState::Alive => task.with_vm(|b| {
                let waiting = b.park.is_some() || link.lock().allow == Some(0);
                if !waiting {
                    return Err(-fs::EAGAIN);
                }
                let stamp = [b.instructions(), b.sp, b.ip];
                match cached {
                    Some((s, fp)) if s == stamp => Ok((stamp, fp, 0)),
                    _ => b.base_fingerprint().map(|fp| (stamp, fp, b.sp * 8)).map_err(|_| -fs::EIO),
                }
            }),
            _ => Err(-fs::ESRCH),
        };
        let (stamp, fp, hashed) = r?;
        if hashed > 0 {
            // travail facturé : la mémoire écrite du modèle relue une fois par état
            self.bill(hashed, super::BULK_BYTES_PER_INSTR);
        }
        self.base_fps.insert(t, (stamp, fp));
        Ok(fp)
    }

    /// `VM_SNAPSHOT` (voir `fs::VM_SNAPSHOT`).
    fn snapshot_op(&mut self, args: &str, data: &[u8]) -> i64 {
        let w: Vec<&str> = args.split_whitespace().collect();
        let num = |i: usize| w.get(i).and_then(|x| x.parse::<u64>().ok());
        match (w.first().copied(), w.len()) {
            (Some("take"), 2 | 3) => {
                let Some(id) = num(1) else { return -fs::EINVAL };
                // `base=T` : en delta par rapport à l'enfant T, si son empreinte s'obtient
                let base = match w.get(2) {
                    None => None,
                    Some(x) => match x.strip_prefix("base=").and_then(|t| t.parse::<u64>().ok()) {
                        Some(t) if t != id => self.child_base_fingerprint(t).ok().map(|fp| (t, fp)),
                        _ => return -fs::EINVAL,
                    },
                };
                let children = &self.children;
                let snap = match children.get(&id) {
                    Some(Child {
                        task: Some(task), link, ..
                    }) if link.lock().state == ChildState::Alive => task
                        .with_vm(|vm| {
                            // au repos : garée (rien à faire), tout message reçu déjà lu ; l'instantané
                            // est alors l'état après le dernier message envoyé, sans rien y changer
                            let idle = vm.park.is_some() && !link.has_inbox() && !vm.replica_raised;
                            if !idle {
                                return Err(-fs::EAGAIN);
                            }
                            let delta = base.and_then(|(t, fp)| match children.get(&t) {
                                Some(Child { task: Some(bt), .. }) => {
                                    bt.with_vm(|b| vm.snapshot_delta(b, &fp).map_err(|_| -fs::EIO)).ok().flatten()
                                }
                                _ => None,
                            });
                            match delta {
                                Some(d) => Ok(d),
                                None => vm.snapshot().map_err(|_| -fs::EIO),
                            }
                        })
                        // en pleine tranche dans le groupe de fils : à redemander
                        .map_err(|e| if e == -fs::EINVAL { -fs::EAGAIN } else { e }),
                    Some(Child { remote: Some(_), .. }) => Err(-fs::ENOSYS),
                    _ => Err(-fs::ESRCH),
                };
                match snap {
                    Ok(raw) => {
                        // compressé (≈ 2,8× sur la mémoire d'une copie du système : 26 → 9 Mo)
                        let b = crate::lz::compress(&raw);
                        self.bill(raw.len() as u64 * 2, super::BULK_BYTES_PER_INSTR);
                        let n = b.len() as i64;
                        self.snapshots_out.insert(id, b);
                        n
                    }
                    Err(e) => e,
                }
            }
            (Some("read"), 4) => {
                let (Some(id), Some(off), Some(n)) = (num(1), num(2), num(3)) else {
                    return -fs::EINVAL;
                };
                if n > 1 << 20 {
                    return -fs::EINVAL;
                }
                let Some(b) = self.snapshots_out.get(&id) else { return -fs::ENOENT };
                let off = (off as usize).min(b.len());
                let end = off.saturating_add(n as usize).min(b.len());
                self.sys_result = b[off..end].to_vec();
                (end - off) as i64
            }
            (Some("fp"), 2) => {
                let Some(t) = num(1) else { return -fs::EINVAL };
                match self.child_base_fingerprint(t) {
                    Ok(fp) => {
                        self.sys_result = fp.to_vec();
                        32
                    }
                    Err(e) => e,
                }
            }
            (Some("drop"), 2) => match num(1).and_then(|id| self.snapshots_out.remove(&id)) {
                Some(_) => 0,
                None => -fs::ENOENT,
            },
            (Some("new"), 1) => {
                self.next_snapshot_in += 1;
                self.snapshots_in.insert(self.next_snapshot_in, Vec::new());
                self.next_snapshot_in as i64
            }
            (Some("append"), 2) => {
                let Some(k) = num(1) else { return -fs::EINVAL };
                let limit = self.mem.len() * 8 + (64 << 20);
                let Some(b) = self.snapshots_in.get_mut(&k) else {
                    return -fs::ENOENT;
                };
                if b.len() + data.len() > limit {
                    self.snapshots_in.remove(&k);
                    return -fs::EFBIG;
                }
                b.extend_from_slice(data);
                let n = b.len() as i64;
                self.bill(data.len() as u64, super::BULK_BYTES_PER_INSTR);
                n
            }
            (Some("forget"), 2) => match num(1).and_then(|k| self.snapshots_in.remove(&k)) {
                Some(_) => 0,
                None => -fs::ENOENT,
            },
            _ => -fs::EINVAL,
        }
    }

    /// `VM_SPAWN fresh` : VM neuve, même code (ajouts et remplacements compris), mémoire vide,
    /// au début du programme ; éléments de démarrage = `items` coupé aux octets nuls.
    fn spawn_fresh(&mut self, args: &str, items: &[u8]) -> i64 {
        let words: Vec<&str> = args.split_whitespace().collect();
        let kind = match placement(self, &words) {
            Ok(k) => k,
            Err(e) => return e,
        };
        let priority = match priority_word(&words) {
            Ok(p) => p.unwrap_or(DEFAULT_PRIORITY),
            Err(e) => return e,
        };
        let Ok(mut child) = Vm::with_memory(self.code.fork(), self.mem.len()) else {
            return -fs::EINVAL;
        };
        let mut child = Box::new({
            child.fresh = true;
            child.boot = items.split(|&b| b == 0).map(|x| x.to_vec()).collect();
            child.start = self.start;
            child.virtual_clock = self.virtual_clock;
            child.rhythm = self.child_rhythm(self.instructions());
            child.vclock = self.clock_us();
            child.vbase = 0;
            child.term_size = self.term_size;
            child.code_base = self.code_base;
            child.patched = self.patched.clone();
            child.set_originals(self.originals());
            child.debug_info = self.debug_info.clone();
            child.kernel_object = self.kernel_object.clone();
            child.code_service = self.code_service.as_ref().and_then(|s| s.fork());
            child.jit = self.jit.as_ref().and_then(|j| j.fork());
            child.coverage = self.coverage.clone();
            child.deny_spawn = self.deny_spawn;
            child.deny_native = self.deny_native;
            child
        });
        child.set_if(false);
        self.adopt(child, &words, kind, None, priority)
    }

    /// Nouvel enfant : lien, capacités, placement.
    fn adopt(&mut self, mut child: Box<Vm>, words: &[&str], kind: Kind, budget: Option<u64>, priority: u8) -> i64 {
        if let (Some(c), Some(p)) = (&mut child.code_stats, &self.code_stats) {
            c.parent = p.id;
        }
        // quota de VM : une place de plus sous nous et nos ancêtres ; le nœud de l'enfant porte sa
        // propre limite éventuelle
        let maxvms = match maxvms_word(words) {
            Ok(m) => m,
            Err(e) => return e,
        };
        let mine = self.own_quota();
        if !mine.reserve() {
            return -fs::EAGAIN;
        }
        let child_quota = QuotaNode::new(Some(mine), maxvms);
        // un enfant dans un Web Worker : sa place est tenue par le parent (sa VM part ailleurs)
        let mut child_guard = None;
        if kind == Kind::Worker {
            child_guard = Some(QuotaGuard(child_quota.clone()));
        } else {
            child.quota = Some(QuotaGuard(child_quota.clone()));
        }
        // enfant dans un Web Worker : réveillé par l'hôte (son propre notificateur, branché sur le
        // pont), pas de limite d'instructions
        let to_child = if kind == Kind::Worker {
            fs::Notifier::default()
        } else {
            child.notifier.clone()
        };
        let link = new_link_with(to_child, self.notifier.clone(), priority);
        child.link = Some(link.clone());
        child.deny_spawn = self.deny_spawn || words.contains(&"nospawn");
        child.deny_native = self.deny_native || words.contains(&"nonative");
        // limite d'instructions : comptée comme le temps virtuel, sans celles de CLOCK_HIDE
        let limit = budget.map(|b| child.timed().saturating_add(b));
        let id = self.next_child;
        let shared = (kind != Kind::Worker).then(|| child.shared.clone());
        // son réveil (message, budget, arrêt) le remet dans sa file
        let (task, remote) = match kind {
            Kind::Pool => {
                let parent = self.own_pool_group();
                (Some(super::pool::submit(child, link.clone(), limit, parent, priority, None)), None)
            }
            Kind::Det => {
                let (dp, parent) = self.own_det_group();
                (
                    Some(super::pool::submit(child, link.clone(), limit, parent, priority, Some(dp))),
                    None,
                )
            }
            Kind::Worker => match super::remote::spawn(&child, &link, budget) {
                Some(h) => (None, Some(h)),
                None => return -fs::EAGAIN,
            },
        };
        let guard = if remote.is_some() { child_guard.take() } else { None };
        self.next_child += 1;
        self.children.insert(
            id,
            Child {
                link,
                task,
                remote,
                _guard: guard,
                quota: Some(child_quota),
                shared,
            },
        );
        // fin de la tranche tout de suite : l'enfant doit tourner (`run` passe aux tranches)
        self.slice_limit = self.instructions();
        self.resync();
        id as i64
    }

    /// `VM_SPAWN from=ID` d'un enfant dans un Web Worker : la copie va dans un autre Worker (quota
    /// compté comme pour `adopt`).
    fn adopt_remote_copy(&mut self, src: i32, words: &[&str], priority: u8) -> i64 {
        let maxvms = match maxvms_word(words) {
            Ok(m) => m,
            Err(e) => return e,
        };
        let mine = self.own_quota();
        if !mine.reserve() {
            return -fs::EAGAIN;
        }
        let child_quota = QuotaNode::new(Some(mine), maxvms);
        let guard = QuotaGuard(child_quota.clone());
        let link = new_link_with(Notifier::default(), self.notifier.clone(), priority);
        let Some(h) = super::remote::spawn_copy(src, &link) else {
            return -fs::EAGAIN;
        };
        let id = self.next_child;
        self.next_child += 1;
        self.children.insert(
            id,
            Child {
                link,
                task: None,
                remote: Some(h),
                _guard: Some(guard),
                quota: Some(child_quota),
                shared: None,
            },
        );
        self.slice_limit = self.instructions();
        self.resync();
        id as i64
    }

    /// Zones vivantes décrites par `fin début-de-pile [début fin]…` (comme `VM_SPAWN`), validées.
    pub(crate) fn parse_zones(&self, args: &str) -> Option<Vec<(u64, u64)>> {
        let nums: Vec<u64> = args.split_whitespace().filter_map(|w| w.parse().ok()).collect();
        let (Some(&end), Some(&stack_start)) = (nums.first(), nums.get(1)) else {
            return None;
        };
        let skips: Vec<(u64, u64)> = nums[2..].chunks(2).filter(|c| c.len() == 2).map(|c| (c[0], c[1])).collect();
        let top = self.sp * 8;
        let size = self.mem.len() as u64 * 8;
        if end > size || stack_start > top || end > stack_start || skips.iter().any(|&(a, b)| a > b || b > end) {
            return None;
        }
        Some(live_zones(end, stack_start, skips.as_slice(), top))
    }

    /// `MEM_DIGEST` : empreinte des zones vivantes de cette mémoire (62 bits), travail facturé.
    pub(crate) fn memory_digest(&mut self, args: &str) -> i64 {
        let Some(zones) = self.parse_zones(args) else {
            return -fs::EINVAL;
        };
        let mut h = Digest::new();
        let mut total = 0;
        for &(a, b) in &zones {
            let (a, b) = (a & !7, b & !7);
            if b <= a {
                continue;
            }
            match self.mem.bytes(a, b - a) {
                Ok(bytes) => h.words(bytes),
                Err(_) => return -fs::EINVAL,
            }
            total += b - a;
        }
        self.bill(total, 64);
        h.finish()
    }

    /// Table des tampons partagés de l'enfant `id` (`fs::SHARED_BUFFER give`).
    pub(crate) fn child_shared(&self, id: u64) -> Option<super::shared::SharedTable> {
        self.children.get(&id).and_then(|c| c.shared.clone())
    }

    fn child_id(&mut self, p1: u64, l1: u64) -> Result<u64, VmError> {
        let t = self.mem.read_bytes(p1, l1)?;
        Ok(String::from_utf8_lossy(&t).trim().parse::<u64>().unwrap_or(u64::MAX))
    }

    /// Opérations des VM enfants (`fs::VM_SPAWN`…), ou `None` si `op` n'en est pas une.
    pub(crate) fn children_sys(&mut self, op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Option<Result<i64, VmError>> {
        let r = match op {
            fs::VM_SPAWN => (|| {
                let a = self.mem.read_bytes(p1, l1)?;
                let a = String::from_utf8_lossy(&a).into_owned();
                if a.split_whitespace().any(|w| w == "fresh") {
                    let items = self.mem.read_bytes(p2, l2)?;
                    return Ok(self.spawn_fresh(&a, &items));
                }
                Ok(self.spawn(&a))
            })(),
            fs::VM_FRESH => Ok(i64::from(self.fresh)),
            fs::VM_SNAPSHOT => (|| {
                let a = String::from_utf8_lossy(&self.mem.read_bytes(p1, l1)?).into_owned();
                let b = self.mem.read_bytes(p2, l2)?;
                Ok(self.snapshot_op(&a, &b))
            })(),
            fs::NET_EVENTS => {
                self.sys_result = self.notifier.take_ready();
                // réplique : pas de socket ; les marques du parent dépendent du rythme réel
                if self.replica.is_some() {
                    self.sys_result = b"*".to_vec();
                }
                Ok(self.sys_result.len() as i64)
            }
            fs::VM_SEND => (|| {
                let id = self.child_id(p1, l1)?;
                let msg = self.mem.read_bytes(p2, l2)?;
                Ok(self.send(id, msg))
            })(),
            fs::VM_RECV => self.child_id(p1, l1).map(|id| self.recv(id)),
            fs::VM_STATE => self.child_id(p1, l1).map(|id| {
                let bits = self.child_state(id);
                // `p2`/`l2` non vide : aussi le placement (`VMS_DET`)
                if bits >= 0 && l2 > 0 && self.child_is_det(id) {
                    bits | fs::VMS_DET
                } else {
                    bits
                }
            }),
            fs::VM_KILL => self.child_id(p1, l1).map(|id| {
                if id >= crate::vm::PEER_BASE {
                    return self.peer_op(fs::VM_KILL, id, Vec::new());
                }
                if self.children.remove(&id).is_some() { 0 } else { -fs::ESRCH }
            }),
            fs::VM_WATCH => {
                self.watch_inbox = true;
                Ok(0)
            }
            fs::VM_BUDGET => self.mem.read_bytes(p1, l1).map(|a| self.set_budget(&String::from_utf8_lossy(&a))),
            fs::VM_LINK => self
                .mem
                .read_bytes(p1, l1)
                .map(|a| self.link_children(&String::from_utf8_lossy(&a))),
            fs::VM_PRIORITY => self.mem.read_bytes(p1, l1).map(|a| self.priority_op(&String::from_utf8_lossy(&a))),
            fs::VM_MAXVMS => self.mem.read_bytes(p1, l1).map(|a| self.maxvms_op(&String::from_utf8_lossy(&a))),
            _ => return None,
        };
        Some(r)
    }

    /// `VM_BUDGET` : `numéro N` ou `numéro -`.
    fn set_budget(&mut self, args: &str) -> i64 {
        let mut w = args.split_whitespace();
        let (Some(Ok(id)), Some(n)) = (w.next().map(|x| x.parse::<u64>()), w.next()) else {
            return -fs::EINVAL;
        };
        let allow = if n == "-" {
            None
        } else {
            match n.parse::<u64>() {
                Ok(v) => Some(v),
                Err(_) => return -fs::EINVAL,
            }
        };
        match self.children.get(&id) {
            Some(c) => {
                c.link.lock().allow = allow;
                if let Some(h) = c.remote {
                    super::remote::post_budget(h, allow);
                }
                c.link.to_child.wake();
                0
            }
            None => -fs::ESRCH,
        }
    }

    /// Groupe d'ordonnancement de nos enfants du groupe de fils (créé au premier besoin).
    fn own_pool_group(&mut self) -> Arc<super::pool::Group> {
        if self.pool_group.is_none() {
            self.pool_group = Some(super::pool::Group::new(None, DEFAULT_PRIORITY));
        }
        self.pool_group.clone().expect("groupe posé")
    }

    /// Nœud de quota de cette VM (créé au premier besoin pour une racine).
    fn own_quota(&mut self) -> Arc<QuotaNode> {
        if self.quota.is_none() {
            self.quota = Some(QuotaGuard(QuotaNode::new(None, None)));
        }
        self.quota.as_ref().expect("quota posé").0.clone()
    }

    /// `VM_MAXVMS numéro [N|-]` : descendants vivants de l'enfant ; avec `N`, sa nouvelle limite
    /// (`-` : aucune) → l'ancienne (-1 = aucune).
    fn maxvms_op(&mut self, args: &str) -> i64 {
        use core::sync::atomic::Ordering::SeqCst;
        let mut w = args.split_whitespace();
        let Some(Ok(id)) = w.next().map(|x| x.parse::<u64>()) else {
            return -fs::EINVAL;
        };
        let new = match w.next() {
            None => None,
            Some("-") => Some(u64::MAX),
            Some(x) => match x.parse::<u64>() {
                Ok(n) => Some(n),
                Err(_) => return -fs::EINVAL,
            },
        };
        if w.next().is_some() || id >= crate::vm::PEER_BASE {
            return -fs::EINVAL;
        }
        let node = if id == 0 {
            if new.is_some() {
                // une VM ne change pas sa propre limite : c'est son parent qui la donne
                return -fs::EPERM;
            }
            self.own_quota()
        } else {
            match self.children.get(&id).and_then(|c| c.quota.clone()) {
                Some(n) => n,
                None => return -fs::ESRCH,
            }
        };
        match new {
            None => node.used.load(SeqCst) as i64,
            Some(n) => {
                let old = node.limit.swap(n, SeqCst);
                if old == u64::MAX { -1 } else { old as i64 }
            }
        }
    }

    /// File déterministe de notre arbre (créée au premier besoin : nous la servons alors) et groupe
    /// de nos enfants dans cette file.
    fn own_det_group(&mut self) -> (Arc<super::pool::Pool>, Arc<super::pool::Group>) {
        if self.det_pool.is_none() {
            self.det_pool = Some(super::pool::new_det(self.notifier.clone()));
            self.det_root = true;
        }
        if self.det_group.is_none() {
            self.det_group = Some(super::pool::Group::new(None, DEFAULT_PRIORITY));
        }
        (
            self.det_pool.clone().expect("file posée"),
            self.det_group.clone().expect("groupe posé"),
        )
    }

    /// `VM_PRIORITY numéro [p]` : priorité de l'enfant (0 = la sienne, en lecture seulement) ;
    /// avec `p`, la nouvelle priorité (1 à 9) → l'ancienne.
    fn priority_op(&mut self, args: &str) -> i64 {
        let mut w = args.split_whitespace();
        let Some(Ok(id)) = w.next().map(|x| x.parse::<u64>()) else {
            return -fs::EINVAL;
        };
        let new = match w.next() {
            None => None,
            Some(x) => match parse_priority(x) {
                Some(p) => Some(p),
                None => return -fs::EINVAL,
            },
        };
        if w.next().is_some() || id >= crate::vm::PEER_BASE {
            return -fs::EINVAL;
        }
        if let (Some(p), Some(c)) = (new, self.children.get(&id))
            && let Some(t) = &c.task
        {
            t.set_priority(p);
        }
        let link = if id == 0 {
            if new.is_some() {
                // un enfant ne change pas sa propre priorité : c'est son parent qui la donne
                return -fs::EPERM;
            }
            match &self.link {
                Some(l) => l.clone(),
                None => return i64::from(DEFAULT_PRIORITY),
            }
        } else {
            match self.children.get(&id) {
                Some(c) => c.link.clone(),
                None => return -fs::ESRCH,
            }
        };
        let mut mb = link.lock();
        let old = mb.priority;
        if let Some(p) = new {
            mb.priority = p;
        }
        i64::from(old)
    }

    /// `VM_LINK a b` : lien direct entre deux enfants vivants.
    fn link_children(&mut self, args: &str) -> i64 {
        let ids: Vec<u64> = args.split_whitespace().filter_map(|w| w.parse().ok()).collect();
        let [a, b] = ids[..] else { return -fs::EINVAL };
        if a == b {
            return -fs::EINVAL;
        }
        let (Some(ca), Some(cb)) = (self.children.get(&a), self.children.get(&b)) else {
            return -fs::ESRCH;
        };
        if !ca.active_or_paused() || !cb.active_or_paused() {
            return -fs::ESRCH;
        }
        // pas de mémoire commune avec un enfant dans un Web Worker : pas de lien direct
        if ca.remote.is_some() || cb.remote.is_some() {
            return -fs::EPERM;
        }
        let (la, lb) = (ca.link.clone(), cb.link.clone());
        let peer = Arc::new(Peer {
            boxes: Mutex::new([VecDeque::new(), VecDeque::new()]),
            sides: [la.clone(), lb.clone()],
        });
        let mut ids = [0u64; 2];
        for (side, (me, other)) in [(&la, &lb), (&lb, &la)].into_iter().enumerate() {
            let mut mb = me.lock();
            ids[side] = mb.next_peer;
            mb.next_peer += 1;
            mb.new_peers.push((ids[side], peer.clone(), side));
            mb.watchers.push(other.to_child.clone());
        }
        la.to_child.wake();
        lb.to_child.wake();
        self.sys_result = format!("{} {}", ids[0], ids[1]).into_bytes();
        0
    }

    /// Liens directs posés par le parent depuis la dernière fois.
    fn adopt_peers(&mut self) {
        let Some(l) = &self.link else { return };
        let new = core::mem::take(&mut l.lock().new_peers);
        for (id, p, side) in new {
            self.peers.insert(id, (p, side));
        }
    }

    fn peer_op(&mut self, op: u64, id: u64, msg: Vec<u8>) -> i64 {
        self.adopt_peers();
        let Some((p, side)) = self.peers.get(&id).cloned() else {
            return -fs::ESRCH;
        };
        match op {
            fs::VM_SEND => {
                if !p.other_alive(side) {
                    return -fs::ESRCH;
                }
                p.boxes.lock().unwrap_or_else(|e| e.into_inner())[1 - side].push_back(msg);
                p.sides[1 - side].to_child.notify(fs::JOBS_VECTOR);
                0
            }
            fs::VM_RECV => match p.boxes.lock().unwrap_or_else(|e| e.into_inner())[side].pop_front() {
                Some(m) => {
                    let n = m.len() as i64;
                    self.sys_result = m;
                    n
                }
                None => -fs::EAGAIN,
            },
            fs::VM_STATE => {
                let mut bits = if p.other_alive(side) { fs::VMS_ALIVE } else { fs::VMS_HALTED };
                if !p.boxes.lock().unwrap_or_else(|e| e.into_inner())[side].is_empty() {
                    bits |= fs::VMS_MESSAGES;
                }
                self.sys_result = Vec::new();
                bits
            }
            _ => {
                self.peers.remove(&id);
                0
            }
        }
    }

    fn send(&mut self, id: u64, msg: Vec<u8>) -> i64 {
        if id >= crate::vm::PEER_BASE {
            return self.peer_op(fs::VM_SEND, id, msg);
        }
        let link = if id == 0 {
            match &self.link {
                Some(l) => {
                    l.lock().outbox.push_back(msg);
                    l.to_parent.notify(fs::JOBS_VECTOR);
                    return 0;
                }
                None => return -fs::ESRCH,
            }
        } else {
            match self.children.get(&id) {
                Some(c) => c.link.clone(),
                None => return -fs::ESRCH,
            }
        };
        let mut mb = link.lock();
        if mb.state != ChildState::Alive {
            return -fs::ESRCH;
        }
        mb.inbox.push_back(msg);
        drop(mb);
        link.to_child.notify(fs::JOBS_VECTOR);
        0
    }

    fn recv(&mut self, id: u64) -> i64 {
        if id >= crate::vm::PEER_BASE {
            return self.peer_op(fs::VM_RECV, id, Vec::new());
        }
        let msg = if id == 0 {
            // réplique : un message n'est rendu qu'après sa levée à l'`Idle` (un réveil en trop du
            // lecteur ne le lit pas plus tôt sur une réplique que sur une autre)
            if self.replica.is_some() && !core::mem::take(&mut self.replica_raised) {
                return -fs::EAGAIN;
            }
            match &self.link {
                Some(l) => l.lock().inbox.pop_front(),
                None => return -fs::ESRCH,
            }
        } else {
            match self.children.get(&id) {
                Some(c) => c.link.lock().outbox.pop_front(),
                None => return -fs::ESRCH,
            }
        };
        match msg {
            Some(m) => {
                let n = m.len() as i64;
                self.sys_result = m;
                n
            }
            None => -fs::EAGAIN,
        }
    }

    /// `fs::POOL_STATS` : le groupe de fils du processus, puis une ligne par enfant.
    pub(crate) fn pool_stats_text(&self) -> String {
        let mut out = super::pool::stats_text();
        for (id, c) in &self.children {
            let (used, slices, alive, parked, priority) = {
                let mb = c.link.lock();
                (mb.used, mb.slices, mb.state == ChildState::Alive, mb.parked, mb.priority)
            };
            let place = match (&c.task, c.remote) {
                (Some(t), _) if t.is_det() => "det",
                (Some(_), _) => "pool",
                _ => "worker",
            };
            let state = if !alive {
                "ended"
            } else if parked {
                "parked"
            } else {
                "ready"
            };
            out.push_str(&format!(
                "vm {id} placement {place} state {state} priority {priority} instructions {used} slices {slices}\n"
            ));
        }
        out
    }

    fn child_is_det(&self, id: u64) -> bool {
        self.children.get(&id).is_some_and(|c| c.task.as_ref().is_some_and(|t| t.is_det()))
    }

    fn child_state(&mut self, id: u64) -> i64 {
        if id >= crate::vm::PEER_BASE {
            return self.peer_op(fs::VM_STATE, id, Vec::new());
        }
        let Some(c) = self.children.get(&id) else { return -fs::ESRCH };
        let mb = c.link.lock();
        let mut bits = 0;
        let mut err = Vec::new();
        match &mb.state {
            ChildState::Alive => {
                bits |= fs::VMS_ALIVE;
                if mb.parked {
                    bits |= fs::VMS_PARKED;
                }
            }
            ChildState::Halted => bits |= fs::VMS_HALTED,
            ChildState::Failed(e) => {
                bits |= fs::VMS_FAILED;
                err = e.clone().into_bytes();
            }
        }
        if !mb.outbox.is_empty() {
            bits |= fs::VMS_MESSAGES;
        }
        if mb.allow == Some(0) {
            bits |= fs::VMS_PAUSED;
        }

        drop(mb);
        self.sys_result = err;
        bits
    }

    /// Une tranche de cette VM ; si elle sert la file déterministe de son arbre (`det_root`), un
    /// tour de la file ensuite (`pool::det_round` : partage pondéré hiérarchique, temps virtuel
    /// de l'arbre). Les enfants du groupe de fils tournent dans ses fils.
    pub(crate) fn tick(&mut self, budget: u64) -> Result<Tick, VmError> {
        let before_t = self.timed();
        let status = self.own_slice(budget)?;
        // garée en fin de tranche : elle attend, quoi qu'elle ait fait avant
        let mut active = status != Status::Parked;
        // ce qui est imputé (partage pondéré) : sans les instructions retirées par CLOCK_HIDE
        let mut total = self.timed().saturating_sub(before_t);
        if status != Status::Halted
            && self.det_root
            && let Some(dp) = self.det_pool.clone()
        {
            // temps de l'arbre : sans les instructions retirées du temps virtuel (CLOCK_HIDE)
            super::pool::det_add(&dp, self.timed().saturating_sub(before_t));
            let (_, nt, a) = super::pool::det_round(&dp, budget);
            active |= a;
            total += nt;
            if self.virtual_clock {
                // son horloge compte ce que l'arbre a fait
                self.foreign += nt;
            }
        }
        Ok(Tick {
            status,
            active,
            executed: total,
        })
    }

    /// Instructions faites ailleurs dans l'arbre : le temps virtuel de ce sous-arbre avance d'autant.
    pub(crate) fn add_foreign_tree(&mut self, n: u64) {
        self.add_foreign(n);
    }

    fn add_foreign(&mut self, n: u64) {
        self.foreign += n;
    }

    /// Toutes les VM vivantes de l'arbre (celle-ci et sa file déterministe) sont garées en
    /// horloge virtuelle, sans rien de réel à attendre (pas de terminal, de job, de signal,
    /// d'enfant du groupe de fils).
    pub(crate) fn tree_virtually_parked(&self) -> bool {
        self.park.is_some()
            && self.park_virtual
            && !self.has_native_child()
            && self.det_all(|vm, counts, parked| !counts || (parked && vm.tree_virtually_parked()))
    }

    /// Racine d'une file déterministe : `f` vrai pour chaque tâche (VM, compte pour l'attente,
    /// garée) ; vrai sinon.
    fn det_all(&self, mut f: impl FnMut(&mut Vm, bool, bool) -> bool) -> bool {
        let Some(dp) = self.det_pool.as_ref().filter(|_| self.det_root) else {
            return true;
        };
        let mut all = true;
        super::pool::det_each(dp, |vm, counts, parked| all &= f(vm, counts, parked));
        all
    }

    /// Plus petite échéance virtuelle (µs) des VM garées de l'arbre (celle-ci et sa file
    /// déterministe).
    pub(crate) fn tree_virtual_remaining(&self) -> Option<u64> {
        let mut m = if self.park.is_some() { self.park_vremaining } else { None };
        self.det_all(|vm, counts, parked| {
            if counts
                && parked
                && let Some(r) = vm.tree_virtual_remaining()
            {
                m = Some(m.map_or(r, |x| x.min(r)));
            }
            true
        });
        m
    }

    /// Le temps virtuel de toutes les VM de l'arbre avance de `us`.
    pub(crate) fn advance_virtual(&mut self, us: u64) {
        self.vclock += us;
        self.det_all(|vm, _, _| {
            vm.advance_virtual(us);
            true
        });
    }

    /// Plus proche réveil réel prévu dans l'arbre.
    pub(crate) fn tree_timeout(&self) -> Option<Instant> {
        let mut m = if self.park.is_some() { self.park_until } else { None };
        self.det_all(|vm, counts, parked| {
            if counts
                && parked
                && let Some(r) = vm.tree_timeout()
            {
                m = Some(m.map_or(r, |x| x.min(r)));
            }
            true
        });
        m
    }

    /// L'arbre attend sans échéance ni source réelle : plus rien ne peut arriver (pas de parent
    /// non plus : un parent peut toujours envoyer un message).
    pub(crate) fn tree_can_be_stuck(&self) -> bool {
        self.link.is_none() && !self.has_native_child()
    }

    /// Nombre d'enfants (vivants ou non) de cette VM.
    pub fn child_count(&self) -> usize {
        self.children.len()
    }
}

/// Une VM doit pouvoir passer dans un autre fil (groupe de fils).
#[allow(dead_code)]
fn assert_send() {
    fn f<T: Send>() {}
    f::<Vm>();
}

/// Zones `[0, fin)` sans les `skips`, puis la pile `[début-de-pile, top)`.
fn live_zones(end: u64, stack_start: u64, skips: &[(u64, u64)], top: u64) -> Vec<(u64, u64)> {
    let mut zones = Vec::new();
    let mut a = 0;
    let mut sorted = skips.to_vec();
    sorted.sort_unstable();
    for (s, e) in sorted {
        if s > a {
            zones.push((a, s));
        }
        a = a.max(e);
    }
    if end > a {
        zones.push((a, end));
    }
    zones.push((stack_start, top));
    zones
}

/// Empreinte rapide de mots de 64 bits (deux voies multiplier-tourner, mélange final) : détecte
/// qu'une mémoire diffère d'une autre ; pas une empreinte cryptographique.
pub(crate) struct Digest {
    a: u64,
    b: u64,
    n: u64,
}

impl Digest {
    const K1: u64 = 0x9E37_79B9_7F4A_7C15;
    const K2: u64 = 0xC2B2_AE3D_27D4_EB4F;

    pub(crate) fn new() -> Self {
        Digest {
            a: 0x243F_6A88_85A3_08D3,
            b: 0x1319_8A2E_0370_7344,
            n: 0,
        }
    }

    pub(crate) fn words(&mut self, bytes: &[u8]) {
        for w in bytes.as_chunks::<8>().0 {
            let v = u64::from_le_bytes(*w);
            self.a = (self.a ^ v).wrapping_mul(Self::K1).rotate_left(31);
            self.b = (self.b.wrapping_add(v)).wrapping_mul(Self::K2).rotate_left(27);
        }
        self.n = self.n.wrapping_add(bytes.len() as u64);
    }

    /// 62 bits (un SmallInteger positif).
    pub(crate) fn finish(&self) -> i64 {
        let mut x = self.a ^ self.b.rotate_left(17) ^ self.n.wrapping_mul(Self::K1);
        x ^= x >> 33;
        x = x.wrapping_mul(0xFF51_AFD7_ED55_8CCD);
        x ^= x >> 33;
        (x >> 2) as i64
    }
}
