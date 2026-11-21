//! VM enfants (plan des conteneurs en VM, étapes 2-3) : une VM se copie (`fs::VM_SPAWN`, comme
//! `fork`) ; l'enfant est une VM complète à part (mémoire, pile, registres, code, processus du
//! programme). Placement **green** : il tourne par tranches dans `run` / `run_slice` de son
//! parent, sur le même fil ; placement **natif** (`native` dans les arguments) : il tourne seul
//! dans son propre fil système. Dans les deux cas le parent ne bloque jamais sur lui. Ils
//! échangent des messages (octets) par un lien partagé (`Link` : deux boîtes et l'état), et chaque
//! message lève le vecteur `fs::JOBS_VECTOR` chez son destinataire. Un enfant peut avoir ses
//! propres enfants, dans l'un ou l'autre placement.

use super::{DEFAULT_SLICE, Status, Vm};
use crate::error::VmError;
use crate::fs::{self, Notifier};
use std::collections::VecDeque;
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::JoinHandle;
use std::time::Instant;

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
    /// Instructions encore permises (`VM_BUDGET`) ; `Some(0)` = en pause ; `None` = sans limite.
    pub(crate) allow: Option<u64>,
    /// Liens directs posés par le parent (`VM_LINK`), pas encore pris par l'enfant ; prochain
    /// numéro de canal ; réveils des frères liés (leur VM voit la fin de celle-ci).
    pub(crate) new_peers: Vec<(u64, Arc<Peer>, usize)>,
    pub(crate) next_peer: u64,
    pub(crate) watchers: Vec<Notifier>,
    /// Priorité parmi ses frères (`priority=N`, `VM_PRIORITY`) : 1 à 9, `DEFAULT_PRIORITY` par défaut.
    pub(crate) priority: u8,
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

impl Link {
    pub(crate) fn lock(&self) -> MutexGuard<'_, Mailbox> {
        self.mb.lock().unwrap_or_else(|e| e.into_inner())
    }
    pub(crate) fn has_inbox(&self) -> bool {
        !self.lock().inbox.is_empty()
    }
}

pub(crate) enum Place {
    Green(Box<Vm>),
    Native(Option<JoinHandle<()>>),
    /// Dans le groupe de fils (`vm::pool`).
    Pool(Arc<super::pool::Task>),
}

/// Placement demandé (`VM_SPAWN`).
#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    Green,
    Native,
    Pool,
    /// Tâche de la file déterministe de l'arbre, servie par la racine.
    Det,
}

/// Quota de VM d'un sous-arbre (`maxvms=N`, `fs::VM_MAXVMS`) : chaque VM a son nœud, chaîné à
/// celui de son parent ; `used` = ses descendants vivants (toute la descendance, pas seulement
/// ses enfants), `limit` = au plus combien (`u64::MAX` : pas de limite). Une création est
/// refusée si un ancêtre (ou la VM elle-même) a atteint sa limite ; le compte est rendu à la
/// destruction de la VM (`QuotaGuard`). Opérations rares : un seul verrou pour tout le processus.
pub(crate) struct QuotaNode {
    parent: Option<Arc<QuotaNode>>,
    limit: std::sync::atomic::AtomicU64,
    used: std::sync::atomic::AtomicU64,
}

static QUOTA_LOCK: Mutex<()> = Mutex::new(());

impl QuotaNode {
    pub(crate) fn new(parent: Option<Arc<QuotaNode>>, limit: Option<u64>) -> Arc<QuotaNode> {
        Arc::new(QuotaNode {
            parent,
            limit: std::sync::atomic::AtomicU64::new(limit.unwrap_or(u64::MAX)),
            used: std::sync::atomic::AtomicU64::new(0),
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
        use std::sync::atomic::Ordering::SeqCst;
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
        use std::sync::atomic::Ordering::SeqCst;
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

/// Placement des mots de `VM_SPAWN` (`native` et `pool` ensemble : `-EINVAL`) ; `nonative`
/// refuse les deux placements à fils système (`-EPERM`).
fn placement(vm: &Vm, words: &[&str]) -> Result<Kind, i64> {
    let picked = [
        words.contains(&"native"),
        words.contains(&"pool"),
        words.contains(&"det"),
        words.contains(&"green"),
    ];
    let kind = match picked {
        // sans placement demandé : la file déterministe de l'arbre si l'horloge est virtuelle
        // (harnais, rejeu), sinon green
        [false, false, false, false] if vm.virtual_clock => Kind::Det,
        [false, false, false, false] => Kind::Green,
        [true, false, false, false] => Kind::Native,
        [false, true, false, false] => Kind::Pool,
        [false, false, true, false] => Kind::Det,
        [false, false, false, true] => Kind::Green,
        _ => return Err(-fs::EINVAL),
    };
    if vm.deny_spawn || (matches!(kind, Kind::Native | Kind::Pool) && vm.deny_native) {
        return Err(-fs::EPERM);
    }
    Ok(kind)
}

pub(crate) struct Child {
    pub(crate) link: Arc<Link>,
    pub(crate) place: Place,
    /// Dernière instruction permise (`limit=N`), green ; un enfant natif vérifie la sienne.
    pub(crate) limit: Option<u64>,
    /// Enfant green : temps virtuel pondéré (instructions de son sous-arbre × `WEIGHT_UNIT` /
    /// poids), voir `tick`.
    pub(crate) vrt: u64,
    /// Nœud de quota de l'enfant (`VM_MAXVMS`, quel que soit son placement).
    pub(crate) quota: Option<Arc<QuotaNode>>,
}

/// Message de mort d'un enfant qui a dépassé son budget d'instructions.
pub(crate) const LIMIT_MESSAGE: &str = "instruction limit exceeded";

impl Child {
    /// Vivant et pas en pause : peut avancer, envoyer un message.
    fn active(&self) -> bool {
        let mb = self.link.lock();
        mb.state == ChildState::Alive && mb.allow != Some(0)
    }
    fn active_or_paused(&self) -> bool {
        let mb = self.link.lock();
        mb.state == ChildState::Alive && !mb.kill
    }
}

impl Drop for Child {
    /// Enfant détruit (`VM_KILL`, ou fin du parent) : un enfant natif s'arrête à la fin de sa
    /// tranche (ou de son attente) et son fil est attendu.
    fn drop(&mut self) {
        match &mut self.place {
            Place::Native(h) => {
                {
                    let mut mb = self.link.lock();
                    mb.kill = true;
                    mb.wake_watchers();
                }
                self.link.to_child.notify(fs::JOBS_VECTOR);
                if let Some(h) = h.take() {
                    let _ = h.join();
                }
            }
            Place::Pool(t) => {
                {
                    let mut mb = self.link.lock();
                    mb.kill = true;
                    mb.wake_watchers();
                }
                super::pool::kill(t);
            }
            Place::Green(_) => {
                let mut mb = self.link.lock();
                mb.kill = true;
                mb.wake_watchers();
            }
        }
    }
}

/// Une tranche d'une VM et de ses enfants green : état de la VM elle-même, et « quelque chose a
/// avancé » (un enfant a travaillé, s'est arrêté, a envoyé un message).
pub(crate) struct Tick {
    pub(crate) status: Status,
    pub(crate) active: bool,
    /// Instructions faites par la VM et ses enfants green pendant la tranche.
    pub(crate) executed: u64,
}

/// Morceaux recopiés d'un coup ; un morceau tout à zéro n'est pas écrit (pages jamais touchées).
const COPY_CHUNK: usize = 1 << 16;

/// Fil d'un enfant natif : tranches jusqu'à sa fin ou à la demande d'arrêt ; garé, il attend sur
/// son propre `Notifier` (messages du parent ou de ses enfants, arrêt) ou sa première échéance.
/// Priorité d'un enfant natif = nice de son fil (Linux : `setpriority` sur le tid ne touche que
/// ce fil) : 3 crans de nice par cran de priorité (le poids de Linux est ×1,25 par cran de nice,
/// ×1,95 pour trois, comme le ×2 des enfants green), depuis le nice du processus au départ du
/// fil, borné à 19. Sans privilège, Linux ne permet que de baisser : une priorité au-dessus de 5,
/// ou un retour vers 5 après une baisse, échoue en silence.
struct NativeNice {
    #[cfg(target_os = "linux")]
    base: i32,
    applied: u8,
}

impl NativeNice {
    fn new() -> NativeNice {
        NativeNice {
            #[cfg(target_os = "linux")]
            base: {
                // SAFETY: lecture du nice du processus, sans effet de bord (errno ignoré : -1 est
                // aussi un nice valide)
                unsafe { libc::getpriority(libc::PRIO_PROCESS as _, 0) }
            },
            applied: DEFAULT_PRIORITY,
        }
    }

    fn apply(&mut self, priority: u8) {
        if priority == self.applied {
            return;
        }
        self.applied = priority;
        #[cfg(target_os = "linux")]
        {
            let nice = (self.base + 3 * (i32::from(DEFAULT_PRIORITY) - i32::from(priority))).clamp(-20, 19);
            // SAFETY: change le nice du seul fil appelant (son tid) ; un refus (EACCES) est ignoré
            unsafe {
                let tid = libc::gettid();
                libc::setpriority(libc::PRIO_PROCESS as _, tid as libc::id_t, nice);
            }
        }
    }
}

fn native_loop(mut vm: Box<Vm>, link: Arc<Link>, limit: Option<u64>) {
    let mut nice = NativeNice::new();
    let end = loop {
        let (allow, priority) = {
            let mb = link.lock();
            if mb.kill {
                break None;
            }
            (mb.allow, mb.priority)
        };
        nice.apply(priority);
        if allow == Some(0) {
            // en pause : attend un nouveau budget ou l'arrêt
            vm.notifier.wait(None);
            continue;
        }
        if limit.is_some_and(|l| vm.instructions() > l) {
            break Some(ChildState::Failed(LIMIT_MESSAGE.into()));
        }
        let before = vm.instructions();
        let r = vm.run_slice(allow.map_or(DEFAULT_SLICE, |a| a.min(DEFAULT_SLICE)));
        if consume(&link, vm.instructions() - before) {
            link.to_parent.notify(fs::JOBS_VECTOR);
        }
        match r {
            Ok(Status::Halted) => break Some(ChildState::Halted),
            Err(e) => break Some(ChildState::Failed(failure_message(&vm, &e))),
            Ok(Status::Parked) => {
                link.lock().parked = true;
                let t = vm.park_timeout();
                vm.wait_parked(t);
                link.lock().parked = false;
            }
            Ok(_) => {}
        }
    };
    if let Some(state) = end {
        set_state(&link, state);
        link.to_parent.notify(fs::JOBS_VECTOR);
    }
}

/// Message de mort d'un enfant : l'erreur de la VM, puis la fin de son texte (sans terminal, ce
/// qu'il a écrit est gardé : le runtime y met le message et la pile d'une erreur fatale), lisible
/// par le parent (`VM_STATE` puis `FETCH`).
pub(crate) fn failure_message(vm: &Vm, e: &crate::error::VmError) -> String {
    let text = vm.text();
    let tail = &text[text.len().saturating_sub(2000)..];
    let tail = String::from_utf8_lossy(tail);
    let tail = tail.trim();
    if tail.is_empty() { e.to_string() } else { format!("{e}\n{tail}") }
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

/// Fin d'un enfant natif ou du groupe : état et vecteur du parent ensemble (voir `consume`).
pub(crate) fn set_state(link: &Link, state: ChildState) {
    let mut mb = link.lock();
    mb.state = state;
    link.to_parent.raise(fs::JOBS_VECTOR);
    mb.wake_watchers();
}

/// Copie de `src` dans une nouvelle VM : zones de mémoire, registres, interruptions, horloge,
/// code ; `at_sys` : la copie revient du `Sys` en cours avec 0 (fork), sinon elle reprend
/// exactement là où `src` attend (copie d'un enfant garé).
fn clone_vm(src: &Vm, zones: &[(u64, u64)], at_sys: bool) -> Option<Box<Vm>> {
    let mut child = Box::new(Vm::with_memory(src.code.clone(), src.mem.len()).ok()?);
    for &(s, e) in zones {
        let mut p = s;
        while p < e {
            let n = (e - p).min(COPY_CHUNK as u64);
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
    child.handled = src.handled;
    child.handlers = src.handlers;
    child.irq_fps = src.irq_fps.clone();
    child.pending = src.pending;
    child.quantum = src.quantum;
    child.quantum_left = src.quantum_left - (src.armed - src.countdown);
    child.retired = src.instructions();
    child.armed = 0;
    child.countdown = 0;
    // horloge : celle de la source continue
    child.start = src.start;
    child.virtual_clock = src.virtual_clock;
    child.vclock = src.vclock;
    child.vbase = src.vbase;
    child.foreign = src.foreign;
    child.term_size = src.term_size;
    // code : celui de la source (code ajouté et remplacements compris), même service de
    // compilation, même JIT (cache partagé : même code, mêmes régions)
    child.code_base = src.code_base;
    child.patched = src.patched.clone();
    child.debug_info = src.debug_info.clone();
    child.code_service = src.code_service.as_ref().and_then(|s| s.fork());
    child.jit = src.jit.as_ref().and_then(|j| j.fork());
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

    /// A un enfant natif (ou du groupe de fils) vivant : son temps est réel, l'arbre ne fait pas
    /// sauter le sien.
    fn has_native_child(&self) -> bool {
        self.children.values().any(|c| match &c.place {
            Place::Green(_) => false,
            Place::Pool(t) if t.is_det() => false,
            _ => c.active(),
        })
    }

    /// Lève le vecteur `n` (VM arrêtée entre deux tranches : compte à rebours réarmé).
    pub(crate) fn raise_internal(&mut self, n: u64) {
        if n == fs::JOBS_VECTOR {
            // un enfant a avancé : événement non ciblé (tout réveiller)
            self.notifier.mark_untargeted();
        }
        self.pending |= 1 << n;
        self.resync();
    }

    /// `VM_SPAWN` : copie de cette VM (`args` = `[native] fin début-de-pile [début fin]…`, octets).
    pub(crate) fn spawn(&mut self, args: &str) -> i64 {
        let words: Vec<&str> = args.split_whitespace().collect();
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
        let nums: Vec<u64> = args.split_whitespace().filter_map(|w| w.parse().ok()).collect();
        let (Some(&end), Some(&stack_start)) = (nums.first(), nums.get(1)) else {
            return -fs::EINVAL;
        };
        let skips: Vec<(u64, u64)> = nums[2..].chunks(2).filter(|c| c.len() == 2).map(|c| (c[0], c[1])).collect();
        let top = self.sp * 8;
        let size = self.mem.len() as u64 * 8;
        if end > size || stack_start > top || end > stack_start || skips.iter().any(|&(a, b)| a > b || b > end) {
            return -fs::EINVAL;
        }
        let Some(child) = self.copy_for_child(end, stack_start, &skips) else {
            return -fs::EINVAL;
        };
        self.adopt(child, &words, kind, budget, priority)
    }

    /// `VM_SPAWN from=ID` : copie de l'enfant green ID qui attend (garé ou en pause).
    fn spawn_from(&mut self, src: u64, words: &[&str]) -> i64 {
        let kind = match placement(self, words) {
            Ok(k) => k,
            Err(e) => return e,
        };
        let asked = match priority_word(words) {
            Ok(p) => p,
            Err(e) => return e,
        };
        // une copie garde la priorité de sa source, sauf `priority=N` ; toute la mémoire écrite
        // jusqu'au sommet de sa pile (pages nulles sautées) ; la source doit attendre (garée, ou
        // en pause) : sa copie reprend là où elle attend
        let copy = |vm: &Vm, link: &Link| -> Result<(Box<Vm>, u8), i64> {
            let waiting = vm.park.is_some() || link.lock().allow == Some(0);
            if !waiting {
                return Err(-fs::EINVAL);
            }
            let priority = asked.unwrap_or(link.lock().priority);
            clone_vm(vm, &[(0, vm.sp * 8)], false).map(|c| (c, priority)).ok_or(-fs::EINVAL)
        };
        let r = match self.children.get(&src) {
            Some(Child { place, link, .. }) if link.lock().state == ChildState::Alive => match place {
                Place::Green(vm) => copy(vm, link),
                // tâche d'une file (groupe de fils ou file déterministe) : sa VM, si elle n'est
                // pas en pleine tranche
                Place::Pool(t) => t.with_vm(|vm| copy(vm, link)).unwrap_or(Err(-fs::EINVAL)),
                Place::Native(_) => Err(-fs::EINVAL),
            },
            _ => Err(-fs::ESRCH),
        };
        let (child, priority) = match r {
            Ok(x) => x,
            Err(e) => return e,
        };
        self.adopt(child, words, kind, None, priority)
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
        let Ok(mut child) = Vm::with_memory(self.code.clone(), self.mem.len()) else {
            return -fs::EINVAL;
        };
        let mut child = Box::new({
            child.fresh = true;
            child.boot = items.split(|&b| b == 0).map(|x| x.to_vec()).collect();
            child.start = self.start;
            child.virtual_clock = self.virtual_clock;
            child.vclock = self.clock_us();
            child.vbase = 0;
            child.term_size = self.term_size;
            child.code_base = self.code_base;
            child.patched = self.patched.clone();
            child.debug_info = self.debug_info.clone();
            child.code_service = self.code_service.as_ref().and_then(|s| s.fork());
            child.jit = self.jit.as_ref().and_then(|j| j.fork());
            child.deny_spawn = self.deny_spawn;
            child.deny_native = self.deny_native;
            child
        });
        child.set_if(false);
        self.adopt(child, &words, kind, None, priority)
    }

    /// Nouvel enfant : lien, capacités, placement.
    fn adopt(&mut self, mut child: Box<Vm>, words: &[&str], kind: Kind, budget: Option<u64>, priority: u8) -> i64 {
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
        child.quota = Some(QuotaGuard(child_quota.clone()));
        // enfant green : même fil, même réveil que le parent ; natif : réveil de son fil ; groupe :
        // son réveil le remet dans la file
        if kind == Kind::Green {
            child.notifier = Notifier::sharing(&self.notifier);
            // ses enfants du groupe de fils sont comptés avec les nôtres ; ceux de la file
            // déterministe vont dans celle de notre arbre
            child.pool_parent = Some(self.own_pool_group());
            child.det_pool = self.det_pool.clone();
            child.det_group = None;
        }
        let link = Arc::new(Link {
            mb: Mutex::new(Mailbox {
                inbox: VecDeque::new(),
                outbox: VecDeque::new(),
                state: ChildState::Alive,
                parked: false,
                kill: false,
                allow: None,
                new_peers: Vec::new(),
                next_peer: crate::vm::PEER_BASE,
                watchers: Vec::new(),
                priority,
            }),
            to_child: child.notifier.clone(),
            to_parent: self.notifier.clone(),
        });
        child.link = Some(link.clone());
        child.deny_spawn = self.deny_spawn || words.contains(&"nospawn");
        child.deny_native = self.deny_native || words.contains(&"nonative");
        let limit = budget.map(|b| child.instructions().saturating_add(b));
        let id = self.next_child;
        let place = match kind {
            Kind::Native => {
                let l = link.clone();
                match std::thread::Builder::new()
                    .name(format!("vm-child-{id}"))
                    .spawn(move || native_loop(child, l, limit))
                {
                    Ok(h) => Place::Native(Some(h)),
                    Err(_) => return -fs::EINVAL,
                }
            }
            Kind::Pool => {
                let parent = self.own_pool_group();
                Place::Pool(super::pool::submit(child, link.clone(), limit, parent, priority, None))
            }
            Kind::Det => {
                let (dp, parent) = self.own_det_group();
                Place::Pool(super::pool::submit(child, link.clone(), limit, parent, priority, Some(dp)))
            }
            Kind::Green => Place::Green(child),
        };
        self.next_child += 1;
        let vrt = self.child_vmin;
        self.children.insert(
            id,
            Child {
                link,
                place,
                limit,
                vrt,
                quota: Some(child_quota),
            },
        );
        // fin de la tranche tout de suite : l'enfant doit tourner (`run` passe aux tranches)
        self.slice_limit = self.instructions();
        self.resync();
        id as i64
    }

    /// Copie de cette VM (mémoire `[0, end)` sans `skips`, pile depuis `stack_start`) qui revient
    /// du `Sys` en cours avec 0.
    fn copy_for_child(&self, end: u64, stack_start: u64, skips: &[(u64, u64)]) -> Option<Box<Vm>> {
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
        zones.push((stack_start, self.sp * 8));
        clone_vm(self, &zones, true)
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
            fs::NET_EVENTS => {
                self.sys_result = self.notifier.take_ready();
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
                c.link.to_child.wake();
                0
            }
            None => -fs::ESRCH,
        }
    }

    /// Groupe d'ordonnancement de nos enfants du groupe de fils (créé au premier besoin).
    fn own_pool_group(&mut self) -> Arc<super::pool::Group> {
        if self.pool_group.is_none() {
            self.pool_group = Some(super::pool::Group::new(self.pool_parent.clone(), DEFAULT_PRIORITY));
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
        use std::sync::atomic::Ordering::SeqCst;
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
        if let (Some(p), Some(Child { place: Place::Pool(t), .. })) = (new, self.children.get(&id)) {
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
        let new = std::mem::take(&mut l.lock().new_peers);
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

    fn child_is_det(&self, id: u64) -> bool {
        matches!(self.children.get(&id), Some(Child { place: Place::Pool(t), .. }) if t.is_det())
    }

    fn child_state(&mut self, id: u64) -> i64 {
        if id >= crate::vm::PEER_BASE {
            return self.peer_op(fs::VM_STATE, id, Vec::new());
        }
        let Some(c) = self.children.get(&id) else { return -fs::ESRCH };
        let green_parked = matches!(&c.place, Place::Green(vm) if vm.park.is_some());
        let mb = c.link.lock();
        let mut bits = 0;
        let mut err = Vec::new();
        match &mb.state {
            ChildState::Alive => {
                bits |= fs::VMS_ALIVE;
                if green_parked || mb.parked {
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

    /// Une tranche de cette VM puis une de ses enfants green (et ainsi de suite) ; le vecteur
    /// `JOBS_VECTOR` est levé chez le parent quand un enfant s'est arrêté (ses messages le lèvent
    /// eux-mêmes). Les enfants natifs tournent dans leur fil.
    ///
    /// **Partage pondéré** entre frères (comme l'ordonnanceur équitable de Linux) : chaque enfant
    /// cumule un temps virtuel = instructions de son sous-arbre × 16 / poids de sa priorité ; seul
    /// tourne à ce tour un enfant prêt (ni garé, ni en pause) dont le temps virtuel ne dépasse pas
    /// d'une tranche le plus petit `m` des prêts : à la longue, chacun avance au même rythme en
    /// temps virtuel, donc reçoit une part proportionnelle à son poids ; un enfant seul prêt
    /// tourne à chaque tour. Un enfant garé ou en pause tourne quand même (sa tranche le réveille
    /// s'il y a lieu, sans rien coûter), et son temps virtuel est remonté à `m - tranche` : un
    /// dormeur n'accumule pas d'avance.
    pub(crate) fn tick(&mut self, budget: u64) -> Result<Tick, VmError> {
        let before = self.instructions();
        let status = self.own_slice(budget)?;
        let own = self.instructions() - before;
        // garée en fin de tranche : elle attend, quoi qu'elle ait fait avant
        let mut active = status != Status::Parked;
        if status == Status::Halted || self.children.is_empty() {
            return Ok(Tick {
                status,
                active,
                executed: own,
            });
        }
        // enfants green prêts et plus petit temps virtuel
        let ready = |c: &Child| match &c.place {
            Place::Green(vm) => vm.park.is_none() && c.active(),
            _ => false,
        };
        let vmin = self.children.values().filter(|c| ready(c)).map(|c| c.vrt).min();
        if let Some(m) = vmin {
            self.child_vmin = self.child_vmin.max(m);
            let floor = m.saturating_sub(budget);
            for c in self.children.values_mut() {
                if matches!(c.place, Place::Green(_)) && !ready(c) {
                    c.vrt = c.vrt.max(floor);
                }
            }
        }
        let mut notify = false;
        // instructions de chaque sous-arbre green : le temps virtuel de chacun compte celles des autres
        let mut subtrees: Vec<(u64, u64)> = Vec::new();
        for (&id, c) in self.children.iter_mut() {
            if let Some(m) = vmin
                && c.vrt > m.saturating_add(budget)
                && matches!(&c.place, Place::Green(vm) if vm.park.is_none())
            {
                // en avance : il laisse passer les autres (son horloge virtuelle avance quand même
                // de ce qu'ils font)
                subtrees.push((id, 0));
                continue;
            }
            let Place::Green(vm) = &mut c.place else { continue };
            let (allow, priority) = {
                let mb = c.link.lock();
                if mb.state != ChildState::Alive || mb.allow == Some(0) {
                    continue;
                }
                (mb.allow, mb.priority)
            };
            let sent = c.link.lock().outbox.len();
            let before = vm.instructions();
            let r = vm.tick(allow.map_or(budget, |a| a.min(budget)));
            let done = vm.instructions() - before;
            // son sous-arbre compte pour lui (comme un groupe de processus)
            let subtree = r.as_ref().map_or(done, |t| t.executed);
            c.vrt = c.vrt.saturating_add(weighted(subtree, priority));
            if consume(&c.link, done) {
                notify = true;
            }
            let end = match r {
                Ok(t) => {
                    active |= t.active;
                    subtrees.push((id, t.executed));
                    if t.status == Status::Halted {
                        Some(ChildState::Halted)
                    } else if c.limit.is_some_and(|l| vm.instructions() > l) {
                        Some(ChildState::Failed(LIMIT_MESSAGE.into()))
                    } else {
                        None
                    }
                }
                Err(e) => Some(ChildState::Failed(failure_message(vm, &e))),
            };
            let mut mb = c.link.lock();
            active |= mb.outbox.len() > sent;
            if let Some(s) = end {
                mb.state = s;
                notify = true;
            }
        }
        let mut total = own + subtrees.iter().map(|s| s.1).sum::<u64>();
        // file déterministe de l'arbre : servie ici, après la racine et ses enfants green
        if self.det_root
            && let Some(dp) = self.det_pool.clone()
        {
            super::pool::det_add(&dp, total);
            let (n, a) = super::pool::det_round(&dp, budget);
            active |= a;
            total += n;
        }
        if self.virtual_clock && total > own {
            self.foreign += total - own;
            for (id, n) in subtrees {
                if let Some(Child {
                    place: Place::Green(vm), ..
                }) = self.children.get_mut(&id)
                {
                    vm.add_foreign(total - n);
                }
            }
        }
        if notify {
            self.raise_internal(fs::JOBS_VECTOR);
            active = true;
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
        for c in self.children.values_mut() {
            if let Place::Green(vm) = &mut c.place {
                vm.add_foreign(n);
            }
        }
    }

    /// Toutes les VM vivantes de l'arbre green (celle-ci comprise) sont garées en horloge
    /// virtuelle, sans rien de réel à attendre (pas de terminal, de job, de signal, d'enfant natif).
    pub(crate) fn tree_virtually_parked(&self) -> bool {
        self.park.is_some()
            && self.park_virtual
            && !self.has_native_child()
            && self.children.values().all(|c| match &c.place {
                Place::Green(vm) => !c.active() || vm.tree_virtually_parked(),
                Place::Native(_) | Place::Pool(_) => true,
            })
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

    /// Plus petite échéance virtuelle (µs) des VM garées de l'arbre (green et file déterministe).
    pub(crate) fn tree_virtual_remaining(&self) -> Option<u64> {
        let own = if self.park.is_some() { self.park_vremaining } else { None };
        let mut m = self.green_children().filter_map(|vm| vm.tree_virtual_remaining()).chain(own).min();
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
        for c in self.children.values_mut() {
            if let Place::Green(vm) = &mut c.place
                && c.link.lock().state == ChildState::Alive
            {
                vm.advance_virtual(us);
            }
        }
        self.det_all(|vm, _, _| {
            vm.advance_virtual(us);
            true
        });
    }

    /// Plus proche réveil réel prévu dans l'arbre.
    pub(crate) fn tree_timeout(&self) -> Option<Instant> {
        let own = if self.park.is_some() { self.park_until } else { None };
        let mut m = self.green_children().filter_map(|vm| vm.tree_timeout()).chain(own).min();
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

    fn green_children(&self) -> impl Iterator<Item = &Vm> {
        self.children.values().filter(|c| c.active()).filter_map(|c| match &c.place {
            Place::Green(vm) => Some(vm.as_ref()),
            Place::Native(_) | Place::Pool(_) => None,
        })
    }

    /// Nombre d'enfants (vivants ou non) de cette VM.
    pub fn child_count(&self) -> usize {
        self.children.len()
    }
}

/// Une VM doit pouvoir passer dans un autre fil (placement natif).
#[allow(dead_code)]
fn assert_send() {
    fn f<T: Send>() {}
    f::<Vm>();
}
