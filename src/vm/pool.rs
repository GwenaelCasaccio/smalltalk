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
//! États d'une tâche (sous le verrou du groupe) : garée (ni en file ni en cours), en file, en
//! cours, en cours et réveillée (elle repart au lieu de se garer), morte. Invariant : garée ou en
//! file ⇒ la VM est dans `Task::vm`.

use super::children::{ChildState, LIMIT_MESSAGE, Link, consume, set_state};
use super::{DEFAULT_SLICE, Status, Vm};
use crate::fs;
use std::cell::RefCell;
use std::cmp::Reverse;
use std::collections::{BTreeMap, BinaryHeap};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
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
    /// Temps virtuel pondéré (instructions × 16 / 2^(priorité-1), voir `enqueue`).
    vrt: AtomicU64,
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
    /// VM prêtes, par temps virtuel pondéré puis ordre d'arrivée : la plus en retard d'abord.
    queue: BTreeMap<(u64, u64), Arc<Task>>,
    /// Plus grand temps virtuel déjà servi (plancher des VM qui reviennent dans la file).
    vmin: u64,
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

struct Pool {
    inner: Mutex<Inner>,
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
                queue: BTreeMap::new(),
                vmin: 0,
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
            work: Condvar::new(),
            mon: Condvar::new(),
            t0: Instant::now(),
        };
        let _ = std::thread::Builder::new().name("vm-pool-mon".into()).spawn(monitor);
        p
    })
}

impl Pool {
    fn lock(&self) -> MutexGuard<'_, Inner> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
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

pub fn stats() -> PoolStats {
    let p = pool();
    let g = p.lock();
    PoolStats {
        target: g.target,
        threads: g.workers,
        stuck: g.stuck,
        queued: g.queue.len() + g.running,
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
fn grow(p: &'static Pool, g: &mut Inner) {
    while !g.queue.is_empty() && g.idle == 0 && g.workers - g.stuck < g.target && g.workers < g.target + MAX_RELIEF {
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

/// Met la tâche dans la file (verrou tenu). **Partage pondéré** (comme l'ordonnanceur équitable
/// de Linux) : un fil prend la VM prête de plus petit temps virtuel ; chaque tranche lui ajoute
/// ses instructions × 16 / poids de sa priorité (`children::weighted`) ; une VM qui revient d'une
/// attente est remontée à `vmin` − une tranche : un dormeur n'accumule pas d'avance.
fn enqueue(p: &'static Pool, g: &mut Inner, t: Arc<Task>) {
    t.state.store(QUEUED, Ordering::SeqCst);
    let vrt = t.vrt.load(Ordering::SeqCst).max(g.vmin.saturating_sub(DEFAULT_SLICE));
    t.vrt.store(vrt, Ordering::SeqCst);
    g.seq += 1;
    let seq = g.seq;
    g.queue.insert((vrt, seq), t);
    grow(p, g);
    p.work.notify_one();
}

/// Réveil d'une tâche : garée → en file ; en cours → elle repartira au lieu de se garer.
fn wake(t: &Arc<Task>) {
    let p = pool();
    let mut g = p.lock();
    match t.state.load(Ordering::SeqCst) {
        PARKED => enqueue(p, &mut g, t.clone()),
        RUNNING => t.state.store(NOTIFIED, Ordering::SeqCst),
        _ => {}
    }
}

/// Nouvelle VM du groupe (elle part tout de suite).
pub(crate) fn submit(vm: Box<Vm>, link: Arc<Link>, limit: Option<u64>) -> Arc<Task> {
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
            vrt: AtomicU64::new(0),
        }
    });
    let p = pool();
    let mut g = p.lock();
    // une nouvelle VM part du temps virtuel déjà servi
    task.vrt.store(g.vmin, Ordering::SeqCst);
    g.tasks += 1;
    enqueue(p, &mut g, task.clone());
    task
}

/// Destruction (`VM_KILL`, fin du parent ; `link.kill` déjà posé) : une tâche garée ou en file est
/// détruite ici ; une tâche en cours l'est par son fil à la fin de sa tranche (sans l'attendre : la
/// tranche d'un enfant coincé dans un appel bloquant peut être longue, le parent ne l'est pas).
pub(crate) fn kill(t: &Arc<Task>) {
    let p = pool();
    let mut g = p.lock();
    if matches!(t.state.load(Ordering::SeqCst), PARKED | QUEUED) {
        g.queue.retain(|_, q| !Arc::ptr_eq(q, t));
        t.state.store(DEAD, Ordering::SeqCst);
        drop(g);
        // hors du verrou : la VM détruit ses propres enfants
        let vm = t.vm.lock().unwrap_or_else(|e| e.into_inner()).take();
        drop(vm);
    }
}

/// Fil du groupe : prend une VM, lui fait faire une tranche, recommence ; s'en va s'il est en trop.
fn worker(p: &'static Pool, slot: Arc<Slot>) {
    SLOT.with(|s| *s.borrow_mut() = Some(slot.clone()));
    let mut g = p.lock();
    g.idle -= 1;
    loop {
        if g.workers - g.stuck > g.target {
            g.workers -= 1;
            g.slots.retain(|s| !Arc::ptr_eq(s, &slot));
            return;
        }
        let Some(((vrt, _), t)) = g.queue.pop_first() else {
            g.idle += 1;
            g = p.work.wait_timeout(g, IDLE_CHECK).unwrap_or_else(|e| e.into_inner()).0;
            g.idle -= 1;
            continue;
        };
        g.vmin = g.vmin.max(vrt);
        t.state.store(RUNNING, Ordering::SeqCst);
        g.running += 1;
        if g.running == 1 {
            p.mon.notify_one();
        }
        slot.since.store(p.now_us(), Ordering::SeqCst);
        drop(g);
        run(p, &t);
        slot.since.store(0, Ordering::SeqCst);
        g = p.lock();
        g.running -= 1;
        if slot.stuck.swap(false, Ordering::SeqCst) {
            g.stuck -= 1;
            // revenu : un fil de relève est peut-être en trop
            p.work.notify_all();
        }
    }
}

enum After {
    /// Morte (état à publier, `None` : détruite par son parent).
    End(Option<ChildState>),
    Requeue,
    /// Garée, jusqu'à une échéance éventuelle.
    Park(Option<Instant>),
}

/// Une tranche de la tâche (état `RUNNING`, verrou du groupe libre).
fn run(p: &'static Pool, t: &Arc<Task>) {
    let mut vm = t.vm.lock().unwrap_or_else(|e| e.into_inner()).take().expect("VM du groupe absente");
    if let Some((since, r)) = t.vwait.lock().unwrap_or_else(|e| e.into_inner()).take() {
        vm.advance_virtual((since.elapsed().as_micros() as u64).min(r));
    }
    let (kill, allow) = {
        let mut mb = t.link.lock();
        mb.parked = false;
        (mb.kill, mb.allow)
    };
    let mut after = if kill {
        After::End(None)
    } else if allow == Some(0) {
        // en pause : un nouveau budget (`VM_BUDGET` réveille) ou l'arrêt
        After::Park(None)
    } else if t.limit.is_some_and(|l| vm.instructions() > l) {
        After::End(Some(ChildState::Failed(LIMIT_MESSAGE.into())))
    } else {
        let before = vm.instructions();
        let r = vm.run_slice_counted(allow.map_or(DEFAULT_SLICE, |a| a.min(DEFAULT_SLICE)));
        if consume(&t.link, vm.instructions() - before) {
            t.link.to_parent.notify(fs::JOBS_VECTOR);
        }
        // ses enfants green comptent pour elle
        let executed = r.as_ref().map_or(vm.instructions() - before, |x| x.1);
        let priority = t.link.lock().priority;
        t.vrt.fetch_add(super::children::weighted(executed, priority), Ordering::SeqCst);
        match r.map(|x| x.0) {
            Ok(Status::Halted) => After::End(Some(ChildState::Halted)),
            Err(e) => After::End(Some(ChildState::Failed(super::children::failure_message(&vm, &e)))),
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
    };
    if !matches!(after, After::End(_)) && t.link.lock().kill {
        after = After::End(None);
    }
    match after {
        After::End(state) => {
            if let Some(s) = state {
                set_state(&t.link, s);
                t.link.to_parent.notify(fs::JOBS_VECTOR);
            }
            drop(vm);
            t.state.store(DEAD, Ordering::SeqCst);
        }
        After::Requeue => {
            *t.vm.lock().unwrap_or_else(|e| e.into_inner()) = Some(vm);
            let mut g = p.lock();
            enqueue(p, &mut g, t.clone());
        }
        After::Park(deadline) => {
            *t.vm.lock().unwrap_or_else(|e| e.into_inner()) = Some(vm);
            // jamais le verrou du lien sous celui du groupe (le réveil prend celui du groupe)
            t.link.lock().parked = true;
            let mut g = p.lock();
            if t.state.load(Ordering::SeqCst) == NOTIFIED {
                // réveillée pendant la tranche : pas d'attente
                enqueue(p, &mut g, t.clone());
                drop(g);
                t.link.lock().parked = false;
                return;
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
        }
    }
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
