//! Groupe de fils des VM enfants (placement `pool` de `fs::VM_SPAWN`) : un petit nombre de fils
//! système (`VM_POOL_THREADS`, sinon le nombre de cœurs) fait tourner par tranches toutes les VM
//! de ce placement, dans une file commune. Une VM garée (attente d'un message, d'une échéance, d'un
//! budget) n'occupe aucun fil : son réveil (`Notifier`, crochet `set_hook`) la remet dans la file,
//! une échéance par le moniteur. Même sémantique que le placement natif (temps réel).
//!
//! **Relève** (comme `sysmon` de Go) : le moniteur (`vm-pool-mon`) repère un fil occupé depuis
//! plus de `STUCK_AFTER` par une même tranche (instruction longue, appel bloquant) ou entré dans un
//! appel bloquant annoncé (`blocking`) ; il ne compte plus parmi les fils du groupe, et un fil de
//! relève est créé si des VM attendent leur tour (au plus `MAX_RELIEF` en plus). Revenu, le fil
//! repris compte de nouveau ; un fil en trop s'en va.
//!
//! **Partage pondéré hiérarchique** (comme les groupes de l'ordonnanceur équitable de Linux) : la
//! file est un arbre de groupes. Chaque VM du groupe a son groupe (`Group`) : sa propre part (« soi »,
//! poids de la priorité 5) et celles des groupes de ses enfants du groupe de fils (poids de leur
//! priorité) ; le groupe d'une VM racine (hors du groupe de fils) est au sommet, poids de la
//! priorité 5. Un fil prend, en descendant depuis le sommet, l'entrée de plus petit temps virtuel
//! de chaque niveau ; une tranche est comptée à la tâche et à chacun de ses groupes ancêtres (×16 /
//! poids). Un conteneur qui crée 100 enfants partage sa part avec eux : il n'en obtient pas 100.
//!
//! **File déterministe** (`new_det`, placement `det` de `fs::VM_SPAWN`) : même tâches, mêmes groupes,
//! mais une file par arbre, sans fil : la VM racine la sert elle-même à chacun de ses tours
//! (`det_round`) — ordre fixe, temps virtuel de l'arbre (`det_seen` : chaque VM reçoit avant sa
//! tranche les instructions faites ailleurs dans l'arbre). Les attentes ne décident rien seules :
//! c'est la racine qui fait sauter le temps de tout l'arbre quand tout attend.
//!
//! États d'une tâche (sous le verrou du groupe) : garée (ni en file ni en cours), en file, en
//! cours, en cours et réveillée (elle repart au lieu de se garer), morte. Invariant : garée ou en
//! file ⇒ la VM est dans `Task::vm`.

use super::children::{ChildState, Link, consume, set_state};
use super::{DEFAULT_SLICE, Status, Vm};
use crate::fs;
use std::cell::RefCell;
use std::cmp::Reverse;
use std::collections::{BTreeMap, BinaryHeap};
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock, Weak};
use std::time::{Duration, Instant};

const PARKED: u8 = 0;
const QUEUED: u8 = 1;
const RUNNING: u8 = 2;
const NOTIFIED: u8 = 3;
const DEAD: u8 = 4;

/// Une tranche plus longue que ceci : le fil est tenu pour bloqué (une tranche ≈ 1 ms).
const STUCK_AFTER: Duration = Duration::from_millis(10);
/// Période du moniteur tant qu'une tranche tourne.
const MONITOR_TICK: Duration = Duration::from_millis(2);
/// Fils de relève au plus, en plus de la taille du groupe.
const MAX_RELIEF: usize = 64;
/// Un fil sans travail revérifie s'il est en trop.
const IDLE_CHECK: Duration = Duration::from_secs(1);

/// Une VM du groupe.
pub(crate) struct Task {
    state: std::sync::atomic::AtomicU8,
    vm: Mutex<Option<Box<Vm>>>,
    link: Arc<Link>,
    limit: Option<u64>,
    /// Numéro de la dernière mise en attente : une échéance d'une attente passée est ignorée.
    epoch: AtomicU64,
    /// Attente réelle d'une échéance virtuelle : début et échéance restante (µs).
    vwait: Mutex<Option<(Instant, u64)>>,
    /// Son groupe : sa propre part et celles de ses enfants du groupe de fils.
    group: Arc<Group>,
    /// File déterministe de son arbre (`None` : le groupe de fils du processus).
    det: Option<Arc<Pool>>,
    /// Tests : la prochaine tranche panique (garde de `slice`).
    #[cfg(test)]
    panic_next: AtomicBool,
}

impl Task {
    fn put_vm(&self, vm: Box<Vm>) {
        *self.vm.lock().unwrap_or_else(|e| e.into_inner()) = Some(vm);
        let notify = {
            let mut mb = self.link.lock();
            let notify = mb.copy_waiting;
            mb.copy_waiting = false;
            if notify {
                // Inactive et réveil publiés ensemble : le parent peut attendre cette copie.
                self.link.to_parent.raise(fs::JOBS_VECTOR);
            }
            notify
        };
        if notify {
            self.link.to_parent.notify(fs::JOBS_VECTOR);
        }
    }

    /// `f` sur sa VM disponible (garée ou en pause : rien ne la fait tourner pendant `f` ; une
    /// copie peut y poser sa base en copie à l'écriture, sans changer son contenu) ; si une pause
    /// attend la fin de tranche, réessayer après le réveil.
    pub(crate) fn with_vm<R>(&self, f: impl FnOnce(&mut Vm) -> Result<R, i64>) -> Result<R, i64> {
        let mut slot = self.vm.lock().unwrap_or_else(|e| e.into_inner());
        match slot.as_mut() {
            Some(vm) => f(vm),
            None => {
                let mut mb = self.link.lock();
                if mb.allow == Some(0) {
                    mb.copy_waiting = true;
                    Err(-fs::EAGAIN)
                } else {
                    Err(-fs::EINVAL)
                }
            }
        }
    }
    fn pool(&self) -> &Pool {
        match &self.det {
            Some(p) => p,
            None => pool(),
        }
    }
    pub(crate) fn is_det(&self) -> bool {
        self.det.is_some()
    }
}

/// Une entrée d'une file : une tâche (la part « soi » de son groupe) ou le groupe d'une VM.
#[derive(Clone)]
enum Entry {
    Task(Arc<Task>),
    Group(Arc<Group>),
}

/// Groupe d'ordonnancement d'une VM (voir l'en-tête). Ses champs ne changent que sous le verrou du
/// groupe de fils (`Pool::inner`) : leur `Mutex` n'est jamais disputé, et jamais deux à la fois.
pub(crate) struct Group {
    parent: Option<Arc<Group>>,
    /// Priorité de la VM (poids de ce groupe dans la file de son parent).
    priority: AtomicU8,
    st: Mutex<GroupState>,
}

#[derive(Default)]
struct GroupState {
    /// Entrées prêtes : (temps virtuel, ordre d'arrivée) → entrée.
    rq: BTreeMap<(u64, u64), Entry>,
    /// Plus grand temps virtuel déjà servi dans cette file (plancher des entrées qui y reviennent).
    vmin: u64,
    /// Temps virtuel de ce groupe dans la file de son parent, et sa place si elle y est.
    vrt: u64,
    key: Option<(u64, u64)>,
    /// Temps virtuel de la part « soi » (la tâche de la VM), et sa place.
    self_vrt: u64,
    self_key: Option<(u64, u64)>,
}

impl Group {
    /// Groupe d'une VM : sous `parent` (`None` : au sommet), de priorité `priority`.
    pub(crate) fn new(parent: Option<Arc<Group>>, priority: u8) -> Arc<Group> {
        Arc::new(Group {
            parent,
            priority: AtomicU8::new(priority),
            st: Mutex::new(GroupState::default()),
        })
    }
    pub(crate) fn set_priority(&self, p: u8) {
        self.priority.store(p, Ordering::SeqCst);
    }
    fn lock(&self) -> MutexGuard<'_, GroupState> {
        self.st.lock().unwrap_or_else(|e| e.into_inner())
    }
}

/// Un fil du groupe, vu par le moniteur.
struct Slot {
    /// Début de la tranche en cours (µs depuis `Pool::t0`, + 1) ; 0 = pas de tranche.
    since: AtomicU64,
    /// Dans un appel bloquant annoncé (`blocking`).
    blocking: AtomicBool,
    /// Tenu pour bloqué par le moniteur (compté dans `Inner::stuck`, sous le verrou).
    stuck: AtomicBool,
}

struct Timer {
    at: Instant,
    seq: u64,
    epoch: u64,
    task: Arc<Task>,
}

impl PartialEq for Timer {
    fn eq(&self, o: &Self) -> bool {
        (self.at, self.seq) == (o.at, o.seq)
    }
}
impl Eq for Timer {}
impl PartialOrd for Timer {
    fn partial_cmp(&self, o: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(o))
    }
}
impl Ord for Timer {
    fn cmp(&self, o: &Self) -> std::cmp::Ordering {
        (self.at, self.seq).cmp(&(o.at, o.seq))
    }
}

struct Inner {
    /// Sommet de l'arbre des files : les groupes des VM racines qui ont des enfants prêts.
    top: GroupState,
    /// Tâches en file.
    queued: usize,
    /// File déterministe (aucun fil) : ses tâches dans l'ordre de création, et les instructions
    /// faites par tout l'arbre.
    det: bool,
    list: Vec<Arc<Task>>,
    total: u64,
    timers: BinaryHeap<Reverse<Timer>>,
    seq: u64,
    slots: Vec<Arc<Slot>>,
    /// Taille voulue du groupe.
    target: usize,
    /// Fils vivants, en attente de travail, tenus pour bloqués, en pleine tranche.
    workers: usize,
    idle: usize,
    stuck: usize,
    running: usize,
    /// Statistiques : tâches créées, fils créés, dont de relève.
    tasks: u64,
    spawned: u64,
    relief: u64,
}

pub(crate) struct Pool {
    inner: Mutex<Inner>,
    /// File déterministe : réveil de la VM racine qui la sert (une tâche réveillée par un autre
    /// fil, par exemple un enfant natif, doit tirer la racine de son attente).
    driver: Option<fs::Notifier>,
    /// Travail dans la file (fils), moniteur.
    work: Condvar,
    mon: Condvar,
    t0: Instant,
}

/// État du groupe (tests, mise au point).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PoolStats {
    /// Taille voulue, fils vivants, fils tenus pour bloqués.
    pub target: usize,
    pub threads: usize,
    pub stuck: usize,
    /// VM en file ou en cours, depuis le démarrage : VM placées, fils créés, fils de relève créés.
    pub queued: usize,
    pub tasks: u64,
    pub spawned: u64,
    pub relief: u64,
}

/// Compteurs du groupe (multicœur, étape 0 : #225) : prises du verrou de la file et temps passé à
/// l'attendre, tranches faites, réveils d'un fil inactif ; relevés par `counters` (`st` les écrit
/// en sortant avec `VM_POOL_STATS=1`). Deux lectures de l'horloge par prise du verrou.
static LOCKS: AtomicU64 = AtomicU64::new(0);
static LOCK_WAIT_NS: AtomicU64 = AtomicU64::new(0);
static SLICES: AtomicU64 = AtomicU64::new(0);
static WAKEUPS: AtomicU64 = AtomicU64::new(0);

/// `(prises du verrou, ns passées à l'attendre, tranches, réveils)` depuis le démarrage.
pub fn counters() -> (u64, u64, u64, u64) {
    (
        LOCKS.load(Ordering::Relaxed),
        LOCK_WAIT_NS.load(Ordering::Relaxed),
        SLICES.load(Ordering::Relaxed),
        WAKEUPS.load(Ordering::Relaxed),
    )
}

thread_local! {
    /// Fil du groupe qui exécute ce code (pour `blocking`).
    static SLOT: RefCell<Option<Arc<Slot>>> = const { RefCell::new(None) };
}

static POOL: OnceLock<Pool> = OnceLock::new();

fn default_target() -> usize {
    std::env::var("VM_POOL_THREADS")
        .ok()
        .and_then(|v| v.trim().parse::<usize>().ok())
        .filter(|&n| n > 0)
        .unwrap_or_else(|| std::thread::available_parallelism().map_or(4, |n| n.get()))
}

fn pool() -> &'static Pool {
    POOL.get_or_init(|| {
        let p = Pool {
            inner: Mutex::new(Inner {
                top: GroupState::default(),
                queued: 0,
                det: false,
                list: Vec::new(),
                total: 0,
                timers: BinaryHeap::new(),
                seq: 0,
                slots: Vec::new(),
                target: default_target(),
                workers: 0,
                idle: 0,
                stuck: 0,
                running: 0,
                tasks: 0,
                spawned: 0,
                relief: 0,
            }),
            driver: None,
            work: Condvar::new(),
            mon: Condvar::new(),
            t0: Instant::now(),
        };
        let _ = std::thread::Builder::new().name("vm-pool-mon".into()).spawn(monitor);
        p
    })
}

/// File déterministe d'un arbre de VM (servie par sa racine, `det_round`).
pub(crate) fn new_det(driver: fs::Notifier) -> Arc<Pool> {
    Arc::new(Pool {
        inner: Mutex::new(Inner {
            top: GroupState::default(),
            queued: 0,
            det: true,
            list: Vec::new(),
            total: 0,
            timers: BinaryHeap::new(),
            seq: 0,
            slots: Vec::new(),
            target: 0,
            workers: 0,
            idle: 0,
            stuck: 0,
            running: 0,
            tasks: 0,
            spawned: 0,
            relief: 0,
        }),
        driver: Some(driver),
        work: Condvar::new(),
        mon: Condvar::new(),
        t0: Instant::now(),
    })
}

impl Pool {
    fn lock(&self) -> MutexGuard<'_, Inner> {
        let t = Instant::now();
        let g = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        LOCKS.fetch_add(1, Ordering::Relaxed);
        LOCK_WAIT_NS.fetch_add(t.elapsed().as_nanos() as u64, Ordering::Relaxed);
        g
    }
    fn now_us(&self) -> u64 {
        self.t0.elapsed().as_micros() as u64 + 1
    }
}

/// Taille du groupe (au moins 1) ; les fils en trop s'en vont, les manquants viennent au besoin.
pub fn set_threads(n: usize) {
    let p = pool();
    let mut g = p.lock();
    g.target = n.max(1);
    grow(p, &mut g);
    drop(g);
    p.work.notify_all();
}

/// Première ligne de `fs::POOL_STATS` : état et compteurs du groupe (tout à 0 s'il n'a pas encore
/// servi : rien n'est créé pour le lire).
pub(crate) fn stats_text() -> String {
    let (target, threads, stuck, queued, running, tasks, spawned, relief) = match POOL.get() {
        Some(p) => {
            let g = p.lock();
            (g.target, g.workers, g.stuck, g.queued, g.running, g.tasks, g.spawned, g.relief)
        }
        None => (default_target(), 0, 0, 0, 0, 0, 0, 0),
    };
    let (locks, wait_ns, slices, wakeups) = counters();
    format!(
        "pool target {target} threads {threads} stuck {stuck} queued {queued} running {running} tasks {tasks} \
         spawned {spawned} relief {relief} locks {locks} lockwait {} slices {slices} wakeups {wakeups}\n",
        wait_ns / 1000
    )
}

pub fn stats() -> PoolStats {
    let p = pool();
    let g = p.lock();
    PoolStats {
        target: g.target,
        threads: g.workers,
        stuck: g.stuck,
        queued: g.queued + g.running,
        tasks: g.tasks,
        spawned: g.spawned,
        relief: g.relief,
    }
}

/// Appel bloquant annoncé (`Sys` vers le système de fichiers, le débogueur, le compilateur) : sur
/// un fil du groupe, le moniteur le tient aussitôt pour bloqué et fait venir un fil de relève.
pub(crate) fn blocking<R>(f: impl FnOnce() -> R) -> R {
    let slot = SLOT.with(|s| s.borrow().clone());
    let Some(slot) = slot else { return f() };
    slot.blocking.store(true, Ordering::SeqCst);
    if let Some(p) = POOL.get() {
        p.mon.notify_one();
    }
    let r = f();
    slot.blocking.store(false, Ordering::SeqCst);
    r
}

/// Fils manquants (des VM attendent, aucun fil libre, moins de fils utiles que la taille voulue).
fn grow(_p: &Pool, g: &mut Inner) {
    if g.det {
        return;
    }
    let p = pool();
    while g.queued > 0 && g.idle == 0 && g.workers - g.stuck < g.target && g.workers < g.target + MAX_RELIEF {
        let slot = Arc::new(Slot {
            since: AtomicU64::new(0),
            blocking: AtomicBool::new(false),
            stuck: AtomicBool::new(false),
        });
        let s = slot.clone();
        let n = g.spawned;
        if std::thread::Builder::new()
            .name(format!("vm-pool-{n}"))
            .spawn(move || worker(p, s))
            .is_err()
        {
            return;
        }
        if g.workers >= g.target {
            g.relief += 1;
        }
        g.spawned += 1;
        g.workers += 1;
        // compté libre jusqu'à ce qu'il prenne du travail : un seul fil par VM en attente
        g.idle += 1;
        g.slots.push(slot);
    }
}

/// Met la tâche dans la file (verrou tenu) : sa part « soi » dans la file de son groupe, puis son
/// groupe et ses ancêtres dans celles de leurs parents s'ils n'y étaient plus. Une entrée qui
/// revient (réveil, nouvelle) est remontée au plus vieux temps virtuel servi de sa file moins une
/// tranche : un dormeur n'accumule pas d'avance.
fn enqueue(p: &Pool, g: &mut Inner, t: Arc<Task>) {
    put_in_queue(g, t);
    grow(p, g);
    p.work.notify_one();
}

/// `enqueue` sans réveiller de fil ni en créer : le fil qui remet sa propre tâche en file la
/// choisit lui-même juste après (ou en réveille un autre s'il en prend une autre : `worker`).
fn put_in_queue(g: &mut Inner, t: Arc<Task>) {
    t.state.store(QUEUED, Ordering::SeqCst);
    g.queued += 1;
    let group = t.group.clone();
    g.seq += 1;
    let seq = g.seq;
    let first = {
        let mut st = group.lock();
        st.self_vrt = st.self_vrt.max(st.vmin.saturating_sub(DEFAULT_SLICE));
        let key = (st.self_vrt, seq);
        st.self_key = Some(key);
        st.rq.insert(key, Entry::Task(t));
        st.rq.len() == 1
    };
    if first {
        activate(g, group);
    }
}

/// Le groupe vient d'avoir une entrée prête : il entre dans la file de son parent (et ainsi de
/// suite tant que le parent était vide).
fn activate(g: &mut Inner, group: Arc<Group>) {
    let mut cur = group;
    loop {
        g.seq += 1;
        let seq = g.seq;
        let parent = cur.parent.clone();
        let floor = match &parent {
            Some(pg) => pg.lock().vmin,
            None => g.top.vmin,
        }
        .saturating_sub(DEFAULT_SLICE);
        let key = {
            let mut st = cur.lock();
            if st.key.is_some() {
                return;
            }
            st.vrt = st.vrt.max(floor);
            let key = (st.vrt, seq);
            st.key = Some(key);
            key
        };
        let first = match &parent {
            Some(pg) => {
                let mut ps = pg.lock();
                ps.rq.insert(key, Entry::Group(cur.clone()));
                ps.rq.len() == 1
            }
            None => {
                g.top.rq.insert(key, Entry::Group(cur.clone()));
                false
            }
        };
        match parent {
            Some(pg) if first => cur = pg,
            _ => return,
        }
    }
}

/// Le groupe n'a plus d'entrée prête : il sort de la file de son parent (et ainsi de suite).
fn deactivate(g: &mut Inner, group: Arc<Group>) {
    let mut cur = group;
    loop {
        let Some(key) = cur.lock().key.take() else { return };
        let empty = match &cur.parent {
            Some(pg) => {
                let mut ps = pg.lock();
                ps.rq.remove(&key);
                ps.vmin = ps.vmin.max(key.0);
                ps.rq.is_empty()
            }
            None => {
                g.top.rq.remove(&key);
                g.top.vmin = g.top.vmin.max(key.0);
                false
            }
        };
        match cur.parent.clone() {
            Some(pg) if empty => cur = pg,
            _ => return,
        }
    }
}

/// Tâche prête de plus petit temps virtuel, en descendant depuis le sommet ; retirée de la file.
fn pick(g: &mut Inner) -> Option<Arc<Task>> {
    let mut entry = g.top.rq.first_key_value().map(|(_, e)| e.clone())?;
    loop {
        match entry {
            Entry::Group(grp) => {
                let next = grp.lock().rq.first_key_value().map(|(_, e)| e.clone());
                match next {
                    Some(e) => entry = e,
                    // ne devrait pas arriver (un groupe vide sort de la file)
                    None => {
                        deactivate(g, grp);
                        entry = g.top.rq.first_key_value().map(|(_, e)| e.clone())?;
                    }
                }
            }
            Entry::Task(t) => {
                dequeue(g, &t);
                return Some(t);
            }
        }
    }
}

/// Retire la tâche de la file de son groupe (verrou tenu ; elle y est).
fn dequeue(g: &mut Inner, t: &Arc<Task>) {
    let empty = {
        let mut st = t.group.lock();
        let Some(key) = st.self_key.take() else { return };
        st.rq.remove(&key);
        st.vmin = st.vmin.max(key.0);
        st.rq.is_empty()
    };
    g.queued -= 1;
    if empty {
        deactivate(g, t.group.clone());
    }
}

/// Compte `n` instructions faites par la tâche : à sa part « soi » (poids de la priorité 5), puis
/// à son groupe et à chacun de ses ancêtres (poids de leur priorité) ; une entrée en file change de
/// place.
fn charge(g: &mut Inner, t: &Arc<Task>, n: u64) {
    use super::children::{DEFAULT_PRIORITY, weighted};
    {
        let mut st = t.group.lock();
        st.self_vrt = st.self_vrt.saturating_add(weighted(n, DEFAULT_PRIORITY));
        if let Some(k) = st.self_key {
            let e = st.rq.remove(&k).expect("part « soi » en file");
            let nk = (st.self_vrt, k.1);
            st.rq.insert(nk, e);
            st.self_key = Some(nk);
        }
    }
    let mut cur = Some(t.group.clone());
    while let Some(grp) = cur {
        let (old, new) = {
            let mut st = grp.lock();
            st.vrt = st.vrt.saturating_add(weighted(n, grp.priority.load(Ordering::SeqCst)));
            let old = st.key;
            let new = old.map(|k| (st.vrt, k.1));
            st.key = new;
            (old, new)
        };
        if let (Some(o), Some(nk)) = (old, new) {
            match &grp.parent {
                Some(pg) => {
                    let mut ps = pg.lock();
                    if let Some(e) = ps.rq.remove(&o) {
                        ps.rq.insert(nk, e);
                    }
                }
                None => {
                    if let Some(e) = g.top.rq.remove(&o) {
                        g.top.rq.insert(nk, e);
                    }
                }
            }
        }
        cur = grp.parent.clone();
    }
}

/// Réveil d'une tâche : garée → en file ; en cours → elle repartira au lieu de se garer.
fn wake(t: &Arc<Task>) {
    let p = t.pool();
    let mut g = p.lock();
    match t.state.load(Ordering::SeqCst) {
        PARKED => enqueue(p, &mut g, t.clone()),
        RUNNING => t.state.store(NOTIFIED, Ordering::SeqCst),
        _ => {}
    }
    drop(g);
    if let Some(d) = &p.driver {
        d.wake();
    }
}

/// Nouvelle VM du groupe (elle part tout de suite).
pub(crate) fn submit(
    mut vm: Box<Vm>,
    link: Arc<Link>,
    limit: Option<u64>,
    parent: Arc<Group>,
    priority: u8,
    det: Option<Arc<Pool>>,
) -> Arc<Task> {
    let group = Group::new(Some(parent), priority);
    // ses propres enfants (de la même file) partagent sa part
    if det.is_some() {
        vm.det_group = Some(group.clone());
        vm.det_pool = det.clone();
    } else {
        vm.pool_group = Some(group.clone());
    }
    let task = Arc::new_cyclic(|w: &Weak<Task>| {
        let w = w.clone();
        vm.notifier.set_hook(Box::new(move || {
            if let Some(t) = w.upgrade() {
                wake(&t);
            }
        }));
        Task {
            state: std::sync::atomic::AtomicU8::new(PARKED),
            vm: Mutex::new(Some(vm)),
            link,
            limit,
            epoch: AtomicU64::new(0),
            vwait: Mutex::new(None),
            group,
            det: det.clone(),
            #[cfg(test)]
            panic_next: AtomicBool::new(false),
        }
    });
    let p = task.pool();
    let mut g = p.lock();
    if g.det {
        g.list.push(task.clone());
        let total = g.total;
        if let Some(vm) = task.vm.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
            vm.det_seen = total;
        }
    }
    // une nouvelle VM part du temps virtuel déjà servi dans la file de son parent
    {
        let base = match &task.group.parent {
            Some(pg) => pg.lock().vmin,
            None => g.top.vmin,
        };
        let mut st = task.group.lock();
        st.vrt = base;
    }
    g.tasks += 1;
    enqueue(p, &mut g, task.clone());
    drop(g);
    task
}

/// Destruction (`VM_KILL`, fin du parent ; `link.kill` déjà posé) : une tâche garée ou en file est
/// détruite ici ; une tâche en cours l'est par son fil à la fin de sa tranche (sans l'attendre : la
/// tranche d'un enfant coincé dans un appel bloquant peut être longue, le parent ne l'est pas).
pub(crate) fn kill(t: &Arc<Task>) {
    let p = t.pool();
    let mut g = p.lock();
    if matches!(t.state.load(Ordering::SeqCst), PARKED | QUEUED) {
        if t.state.load(Ordering::SeqCst) == QUEUED {
            dequeue(&mut g, t);
        }
        t.state.store(DEAD, Ordering::SeqCst);
        g.list.retain(|x| !Arc::ptr_eq(x, t));
        drop(g);
        // hors du verrou : la VM détruit ses propres enfants
        let vm = t.vm.lock().unwrap_or_else(|e| e.into_inner()).take();
        drop(vm);
    }
}

/// Une tranche sous garde : une panique Rust pendant la tranche (un défaut de la VM, jamais du
/// programme qu'elle exécute) ne tue que cette VM, morte avec le message de la panique, au lieu du
/// fil qui la faisait tourner (la tâche restait `RUNNING` : jamais rendue à la file ni morte, son
/// parent l'attendait sans fin) ou de la racine (file déterministe). La VM est jetée : son état
/// n'est plus sûr.
fn slice(t: &Task, vm: &mut Vm, budget: u64) -> Result<Result<(Status, u64), crate::error::VmError>, String> {
    #[cfg(not(test))]
    let _ = t;
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        #[cfg(test)]
        if t.panic_next.swap(false, Ordering::SeqCst) {
            panic!("panique de test");
        }
        vm.run_slice_counted(budget)
    }))
    .map_err(|e| {
        let m = e
            .downcast_ref::<&str>()
            .map(|m| m.to_string())
            .or_else(|| e.downcast_ref::<String>().cloned())
            .unwrap_or_else(|| "?".into());
        format!("{PANIC_MESSAGE} : {m}")
    })
}

/// Raison de la mort d'une VM dont la tranche a paniqué.
pub(crate) const PANIC_MESSAGE: &str = "panique de la VM";

/// VM jetée hors de tout verrou ; une panique en la détruisant (après une panique de sa tranche)
/// ne perd pas le fil non plus.
fn drop_vm(vm: Box<Vm>) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(move || drop(vm)));
}

/// Fil du groupe : prend une VM, lui fait faire une tranche, recommence ; s'en va s'il est en trop.
/// **Une prise du verrou par tranche** (multicœur, étape 4 : #229) : la tranche finie est comptée,
/// la tâche remise en file ou garée et la suivante choisie sous la même prise (il en fallait trois).
/// **Affinité** : la tâche remise en file par son fil y est choisie la première si elle reste la
/// plus en retard du partage pondéré ; elle repart alors sur le même fil (mêmes caches), sans
/// réveiller personne ; un autre fil n'est réveillé que si elle reste en file.
fn worker(p: &'static Pool, slot: Arc<Slot>) {
    SLOT.with(|s| *s.borrow_mut() = Some(slot.clone()));
    let mut g = p.lock();
    g.idle -= 1;
    let mut done: Option<(Arc<Task>, Done)> = None;
    loop {
        let mut requeued = None;
        let mut unpark = None;
        if let Some((t, d)) = done.take() {
            g.running -= 1;
            if slot.stuck.swap(false, Ordering::SeqCst) {
                g.stuck -= 1;
                // revenu : un fil de relève est peut-être en trop
                p.work.notify_all();
            }
            if let Some(n) = d.executed {
                charge(&mut g, &t, n);
            }
            match d.after {
                After::End(_) => {}
                After::Requeue => {
                    put_in_queue(&mut g, t.clone());
                    requeued = Some(t);
                }
                After::Park(deadline) => {
                    if park_locked(p, &mut g, &t, deadline) {
                        // réveillée pendant la tranche : remise en file, `parked` levé hors du verrou
                        requeued = Some(t.clone());
                        unpark = Some(t);
                    }
                }
            }
        }
        if g.workers - g.stuck > g.target {
            g.workers -= 1;
            g.slots.retain(|s| !Arc::ptr_eq(s, &slot));
            if requeued.is_some() {
                grow(p, &mut g);
                p.work.notify_one();
            }
            drop(g);
            if let Some(t) = unpark {
                t.link.lock().parked = false;
            }
            return;
        }
        let Some(t) = pick(&mut g) else {
            if let Some(t) = unpark {
                drop(g);
                t.link.lock().parked = false;
                g = p.lock();
            }
            g.idle += 1;
            g = p.work.wait_timeout(g, IDLE_CHECK).unwrap_or_else(|e| e.into_inner()).0;
            WAKEUPS.fetch_add(1, Ordering::Relaxed);
            g.idle -= 1;
            continue;
        };
        // la tâche remise en file attend toujours : un autre fil pour elle
        if requeued.as_ref().is_some_and(|r| !Arc::ptr_eq(r, &t)) {
            grow(p, &mut g);
            p.work.notify_one();
        }
        t.state.store(RUNNING, Ordering::SeqCst);
        g.running += 1;
        if g.running == 1 {
            p.mon.notify_one();
        }
        slot.since.store(p.now_us(), Ordering::SeqCst);
        drop(g);
        if let Some(u) = unpark {
            u.link.lock().parked = false;
        }
        SLICES.fetch_add(1, Ordering::Relaxed);
        let d = run(p, &t);
        slot.since.store(0, Ordering::SeqCst);
        done = Some((t, d));
        g = p.lock();
    }
}

enum After {
    /// Morte (état à publier, `None` : détruite par son parent).
    End(Option<ChildState>),
    Requeue,
    /// Garée, jusqu'à une échéance éventuelle.
    Park(Option<Instant>),
}

/// Fin d'une tranche du groupe de fils, à reporter sous le verrou : instructions à compter (aucune
/// sans tranche) et suite (VM déjà rendue, ou jetée et état publié).
struct Done {
    executed: Option<u64>,
    after: After,
}

/// Une tranche de la tâche (état `RUNNING`, verrou du groupe libre) ; ce qui se fait sans le verrou
/// est fait (VM rendue ou jetée, état publié, `parked` posé avant de garer) : le reste par `worker`.
fn run(_p: &'static Pool, t: &Arc<Task>) -> Done {
    let mut vm = t.vm.lock().unwrap_or_else(|e| e.into_inner()).take().expect("VM du groupe absente");
    if let Some((since, r)) = t.vwait.lock().unwrap_or_else(|e| e.into_inner()).take() {
        vm.advance_virtual((since.elapsed().as_micros() as u64).min(r));
    }
    let (kill, allow) = {
        let mut mb = t.link.lock();
        mb.parked = false;
        (mb.kill, mb.allow)
    };
    let mut executed = None;
    let mut after = if kill {
        After::End(None)
    } else if allow == Some(0) {
        // en pause : un nouveau budget (`VM_BUDGET` réveille) ou l'arrêt
        After::Park(None)
    } else if t.limit.is_some_and(|l| vm.timed() > l) {
        After::End(Some(ChildState::Failed(super::children::limit_message(&vm))))
    } else {
        // budget, limite et partage comptent comme le temps virtuel : sans les instructions que
        // CLOCK_HIDE retire (contrôles de mise au point, ST_GC_VERIFY)
        let before_t = vm.timed();
        let r = slice(t, &mut vm, allow.map_or(DEFAULT_SLICE, |a| a.min(DEFAULT_SLICE)));
        if consume(&t.link, vm.timed() - before_t) {
            t.link.to_parent.notify(fs::JOBS_VECTOR);
        }
        // ses enfants green comptent pour elle
        executed = Some(match &r {
            Ok(Ok(x)) => x.1,
            _ => vm.timed() - before_t,
        });
        match r {
            Err(m) => After::End(Some(ChildState::Failed(m))),
            Ok(r) => after_slice(t, &mut vm, r),
        }
    };
    if !matches!(after, After::End(_)) && t.link.lock().kill {
        after = After::End(None);
    }
    match &mut after {
        After::End(state) => {
            if let Some(s) = state.take() {
                set_state(&t.link, s);
                t.link.to_parent.notify(fs::JOBS_VECTOR);
            }
            drop_vm(vm);
            t.state.store(DEAD, Ordering::SeqCst);
        }
        After::Requeue => t.put_vm(vm),
        After::Park(_) => {
            t.put_vm(vm);
            // jamais le verrou du lien sous celui du groupe (le réveil prend celui du groupe)
            t.link.lock().parked = true;
        }
    }
    Done { executed, after }
}

/// Suite d'une tranche finie sans panique (groupe de fils).
fn after_slice(t: &Task, vm: &mut Vm, r: Result<(Status, u64), crate::error::VmError>) -> After {
    match r.map(|x| x.0) {
        Ok(Status::Halted) => After::End(Some(ChildState::Halted)),
        Err(e) => After::End(Some(ChildState::Failed(super::children::failure_message(vm, &e)))),
        Ok(Status::Parked) => {
            let timeout = vm.park_timeout();
            match vm.wait_plan(timeout) {
                None => After::Requeue,
                Some((timeout, vremaining)) => {
                    let now = Instant::now();
                    if let Some(r) = vremaining {
                        *t.vwait.lock().unwrap_or_else(|e| e.into_inner()) = Some((now, r));
                    }
                    After::Park(timeout.map(|d| now + d))
                }
            }
        }
        Ok(_) => After::Requeue,
    }
}

/// Tâche garée après sa tranche (VM rendue, `parked` posé ; verrou tenu), jusqu'à une échéance
/// éventuelle ; vrai si elle a été réveillée pendant la tranche : remise en file (sans réveil d'un
/// fil, voir `put_in_queue`), son `parked` à lever hors du verrou.
fn park_locked(p: &Pool, g: &mut Inner, t: &Arc<Task>, deadline: Option<Instant>) -> bool {
    if t.state.load(Ordering::SeqCst) == NOTIFIED {
        put_in_queue(g, t.clone());
        return true;
    }
    t.state.store(PARKED, Ordering::SeqCst);
    let epoch = t.epoch.fetch_add(1, Ordering::SeqCst) + 1;
    if let Some(at) = deadline {
        g.seq += 1;
        let seq = g.seq;
        let first = g.timers.peek().is_none_or(|Reverse(x)| at < x.at);
        g.timers.push(Reverse(Timer {
            at,
            seq,
            epoch,
            task: t.clone(),
        }));
        if first {
            p.mon.notify_one();
        }
    }
    false
}

/// Moniteur : échéances des VM garées, relève des fils bloqués.
fn monitor() {
    let p = pool();
    let mut g = p.lock();
    loop {
        let now = Instant::now();
        while g.timers.peek().is_some_and(|Reverse(x)| x.at <= now) {
            let Reverse(x) = g.timers.pop().unwrap();
            if x.task.epoch.load(Ordering::SeqCst) == x.epoch && x.task.state.load(Ordering::SeqCst) == PARKED {
                enqueue(p, &mut g, x.task);
            }
        }
        let now_us = p.now_us();
        let limit = STUCK_AFTER.as_micros() as u64;
        let mut newly = 0;
        for s in &g.slots {
            let since = s.since.load(Ordering::SeqCst);
            if since != 0 && !s.stuck.load(Ordering::SeqCst) && (s.blocking.load(Ordering::SeqCst) || now_us.saturating_sub(since) > limit)
            {
                s.stuck.store(true, Ordering::SeqCst);
                newly += 1;
            }
        }
        g.stuck += newly;
        grow(p, &mut g);
        let mut wait = g.timers.peek().map(|Reverse(x)| x.at.saturating_duration_since(now));
        if g.running > 0 {
            wait = Some(wait.map_or(MONITOR_TICK, |w| w.min(MONITOR_TICK)));
        }
        g = match wait {
            Some(w) => p.mon.wait_timeout(g, w).unwrap_or_else(|e| e.into_inner()).0,
            None => p.mon.wait(g).unwrap_or_else(|e| e.into_inner()),
        };
    }
}

impl Task {
    /// Nouvelle priorité (`VM_PRIORITY`) : poids de son groupe.
    pub(crate) fn set_priority(&self, p: u8) {
        self.group.set_priority(p);
    }
}

/// Un tour de la file déterministe (fil de la racine) : chaque tâche garée vérifie si elle peut
/// repartir (sa tranche la réveille, gratuite sinon), puis autant de tranches que de tâches prêtes
/// au début du tour, chacune à la tâche choisie par le partage pondéré. Rend les instructions
/// faites, celles qui comptent dans le temps virtuel (`Vm::timed`) et si quelque chose a avancé.
pub(crate) fn det_round(p: &Pool, budget: u64) -> (u64, u64, bool) {
    let parked: Vec<Arc<Task>> = {
        let mut g = p.lock();
        g.list.retain(|t| t.state.load(Ordering::SeqCst) != DEAD);
        g.list
            .iter()
            .filter(|t| t.state.load(Ordering::SeqCst) == PARKED)
            .cloned()
            .collect()
    };
    let mut executed = 0;
    let mut timed = 0;
    let mut active = false;
    for t in parked {
        {
            // sous le verrou : un réveil venu d'un autre fil la mettrait sinon aussi dans la file
            let _g = p.lock();
            if t.state.load(Ordering::SeqCst) != PARKED {
                continue;
            }
            t.state.store(RUNNING, Ordering::SeqCst);
        }
        let (n, nt, a) = run_det(p, &t, budget);
        executed += n;
        timed += nt;
        active |= a;
    }
    let k = p.lock().queued;
    for _ in 0..k {
        let t = {
            let mut g = p.lock();
            let Some(t) = pick(&mut g) else { break };
            t.state.store(RUNNING, Ordering::SeqCst);
            t
        };
        let (n, nt, a) = run_det(p, &t, budget);
        executed += n;
        timed += nt;
        active |= a;
    }
    (executed, timed, active)
}

/// Instructions faites par l'arbre hors de la file (la racine et ses enfants green).
pub(crate) fn det_add(p: &Pool, n: u64) {
    p.lock().total += n;
}

/// Pour chaque tâche vivante de la file déterministe qui n'est pas en cours : sa VM, et si elle
/// compte pour l'attente de l'arbre (vivante, pas en pause), garée ou non.
pub(crate) fn det_each(p: &Pool, mut f: impl FnMut(&mut Vm, bool, bool)) {
    let list: Vec<Arc<Task>> = p.lock().list.clone();
    for t in list {
        let state = t.state.load(Ordering::SeqCst);
        if state == DEAD || state == RUNNING || state == NOTIFIED {
            continue;
        }
        let counts = {
            let mb = t.link.lock();
            mb.state == ChildState::Alive && !mb.kill && mb.allow != Some(0)
        };
        let mut guard = t.vm.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(vm) = guard.as_mut() {
            f(vm, counts, state == PARKED);
        }
    }
}

/// Une tranche d'une tâche de la file déterministe (état `RUNNING`).
fn run_det(p: &Pool, t: &Arc<Task>, budget: u64) -> (u64, u64, bool) {
    let mut vm =
        t.vm.lock()
            .unwrap_or_else(|e| e.into_inner())
            .take()
            .expect("VM de la file absente");
    // temps virtuel : les instructions faites ailleurs dans l'arbre depuis sa dernière tranche
    let total = p.lock().total;
    vm.add_foreign_tree(total - vm.det_seen);
    let (kill, allow) = {
        let mut mb = t.link.lock();
        mb.parked = false;
        (mb.kill, mb.allow)
    };
    let mut executed = 0;
    let mut timed = 0;
    let mut after = if kill {
        After::End(None)
    } else if allow == Some(0) {
        After::Park(None)
    } else if t.limit.is_some_and(|l| vm.timed() > l) {
        After::End(Some(ChildState::Failed(super::children::limit_message(&vm))))
    } else {
        // budget, limite et partage : sans les instructions retirées par CLOCK_HIDE
        let before_t = vm.timed();
        let sent = t.link.lock().outbox.len();
        let r = slice(t, &mut vm, allow.map_or(budget, |a| a.min(budget)));
        if consume(&t.link, vm.timed() - before_t) {
            t.link.to_parent.notify(fs::JOBS_VECTOR);
        }
        executed = match &r {
            Ok(Ok(x)) => x.1,
            _ => vm.timed() - before_t,
        };
        {
            let mut g = p.lock();
            charge(&mut g, t, executed);
            // temps virtuel de l'arbre : sans les instructions retirées (CLOCK_HIDE)
            timed = vm.timed().saturating_sub(before_t);
            g.total += timed;
            vm.det_seen = g.total;
        }
        let progressed = t.link.lock().outbox.len() > sent;
        match r.map(|r| r.map(|x| x.0)) {
            Err(m) => After::End(Some(ChildState::Failed(m))),
            Ok(Ok(Status::Halted)) => After::End(Some(ChildState::Halted)),
            Ok(Err(e)) => After::End(Some(ChildState::Failed(super::children::failure_message(&vm, &e)))),
            Ok(Ok(Status::Parked)) if !progressed => After::Park(None),
            Ok(Ok(_)) => After::Requeue,
        }
    };
    if !matches!(after, After::End(_)) && t.link.lock().kill {
        after = After::End(None);
    }
    let active = !matches!(after, After::Park(_));
    if !matches!(after, After::End(_)) {
        vm.det_seen = p.lock().total;
    }
    match after {
        After::End(state) => {
            if let Some(s) = state {
                set_state(&t.link, s);
                t.link.to_parent.notify(fs::JOBS_VECTOR);
            }
            t.state.store(DEAD, Ordering::SeqCst);
            p.lock().list.retain(|x| !Arc::ptr_eq(x, t));
            // hors du verrou : la VM détruit ses propres enfants
            drop_vm(vm);
        }
        After::Requeue => {
            t.put_vm(vm);
            let mut g = p.lock();
            enqueue(p, &mut g, t.clone());
        }
        After::Park(_) => {
            t.put_vm(vm);
            t.link.lock().parked = true;
            let mut g = p.lock();
            if t.state.load(Ordering::SeqCst) == NOTIFIED {
                enqueue(p, &mut g, t.clone());
                drop(g);
                t.link.lock().parked = false;
            } else {
                t.state.store(PARKED, Ordering::SeqCst);
            }
        }
    }
    (executed, timed, active)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::instr::Instr;

    #[test]
    fn copying_a_paused_child_in_its_last_slice_is_retryable() {
        let mut parent = Vm::with_memory(vec![Instr::Halt], 64).unwrap();
        let id = parent.spawn("det 0 0");
        assert!(id > 0);
        let task = parent.children[&(id as u64)].task.as_ref().unwrap().clone();
        let vm = task.vm.lock().unwrap().take().unwrap();
        assert_eq!(parent.spawn(&format!("det from={id}")), -fs::EINVAL);
        task.link.lock().allow = Some(0);

        assert_eq!(parent.spawn(&format!("det from={id}")), -fs::EAGAIN);
        assert!(parent.can_receive(), "la dernière tranche peut encore signaler sa fin");

        parent.notifier.take();
        task.put_vm(vm);
        assert!(!parent.can_receive());
        assert_ne!(parent.notifier.take() & (1 << fs::JOBS_VECTOR), 0);
        assert!(parent.spawn(&format!("det from={id}")) > 0);
        assert_eq!(parent.spawn("det from=999"), -fs::ESRCH);

        parent.notifier.take();
        let vm = task.vm.lock().unwrap().take().unwrap();
        task.put_vm(vm);
        assert_eq!(parent.notifier.take() & (1 << fs::JOBS_VECTOR), 0);
    }

    /// État publié de l'enfant `id` quand il n'est plus vivant (attente bornée, groupe de fils).
    fn ended(parent: &Vm, id: i64) -> ChildState {
        let link = parent.children[&(id as u64)].link.clone();
        let until = Instant::now() + Duration::from_secs(20);
        loop {
            let s = link.lock().state.clone();
            if s != ChildState::Alive || Instant::now() > until {
                return s;
            }
            std::thread::sleep(Duration::from_millis(1));
        }
    }

    #[test]
    #[cfg(panic = "unwind")]
    fn a_panic_in_a_pool_slice_kills_only_that_vm() {
        // enfant qui boucle (même code, ip copié) ; sa prochaine tranche panique : il meurt avec le
        // message de la panique, sa tâche est morte (pas RUNNING à jamais), le groupe continue
        let mut parent = Vm::with_memory(vec![Instr::Jump(0)], 64).unwrap();
        let id = parent.spawn("pool 0 0");
        assert!(id > 0);
        let task = parent.children[&(id as u64)].task.as_ref().unwrap().clone();
        task.panic_next.store(true, Ordering::SeqCst);
        match ended(&parent, id) {
            ChildState::Failed(m) => assert_eq!(m, format!("{PANIC_MESSAGE} : panique de test")),
            s => panic!("{s:?}"),
        }
        let until = Instant::now() + Duration::from_secs(20);
        while task.state.load(Ordering::SeqCst) != DEAD {
            assert!(Instant::now() < until, "tâche jamais morte");
            std::thread::sleep(Duration::from_millis(1));
        }
        // un autre enfant tourne et s'arrête normalement
        let mut halts = Vm::with_memory(vec![Instr::Halt], 64).unwrap();
        let other = halts.spawn("pool 0 0");
        assert_eq!(ended(&halts, other), ChildState::Halted);
    }

    // catch_unwind ne rattrape rien quand une panique arrête le processus (wasm32-wasip1)
    #[test]
    #[cfg(panic = "unwind")]
    fn a_panic_in_a_deterministic_slice_kills_only_that_vm() {
        // file déterministe : la tranche de l'enfant tourne dans le fil de la racine, qui continue
        let mut parent = Vm::with_memory(vec![Instr::Jump(0)], 64).unwrap();
        let id = parent.spawn("det 0 0");
        let sibling = parent.spawn("det 0 0");
        assert!(id > 0 && sibling > 0);
        let task = parent.children[&(id as u64)].task.as_ref().unwrap().clone();
        task.panic_next.store(true, Ordering::SeqCst);
        for _ in 0..4 {
            parent.tick(1000).unwrap();
        }
        match parent.children[&(id as u64)].link.lock().state.clone() {
            ChildState::Failed(m) => assert_eq!(m, format!("{PANIC_MESSAGE} : panique de test")),
            s => panic!("{s:?}"),
        }
        assert_eq!(task.state.load(Ordering::SeqCst), DEAD);
        assert_eq!(parent.children[&(sibling as u64)].link.lock().state, ChildState::Alive);
    }
}
