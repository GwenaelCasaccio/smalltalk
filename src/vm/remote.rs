//! Conteneurs dans des Web Workers (plan WASM, étape 4) : placement `worker` de `VM_SPAWN`. Un
//! tel enfant est un autre module wasm, dans son Worker : il reçoit l'instantané de la copie
//! (`Vm::snapshot`), la reprend et tourne seul (vrai parallélisme, sa propre mémoire). Le parent
//! garde la boîte aux lettres de l'enfant (`children::Link`) comme pour les autres placements :
//! envoi, réception, état, pause et budget passent par elle ; le réveil de l'enfant (`to_child`)
//! transmet ce qui l'attend au Worker (import `vmworker.post`), et ce que le Worker rend
//! (messages, fin, pause, attente) est déposé dans la boîte par `deliver` (appelée par l'hôte),
//! qui réveille le parent. Côté enfant, la VM a une boîte vers son parent (`child_link`) : ses
//! envois partent par `vmworker.to_parent`, ce qui arrive du parent est déposé par
//! `child_deliver`.
//!
//! Ni copie d'un tel enfant (`from=`), ni lien direct avec un frère (`VM_LINK` : `-EPERM`) : pas
//! de mémoire commune.

use crate::sys::prelude::*;
#[cfg(target_os = "none")]
use crate::thread_local;

use super::Vm;
use super::children::{ChildState, Link};
use crate::fs;
use crate::sys::HashMap;
use alloc::sync::{Arc, Weak};
use core::cell::RefCell;
use core::sync::atomic::{AtomicBool, Ordering};

/// Messages du parent vers un Worker (`post`) : un message, un budget (texte : `N` ou `-`).
pub const TO_CHILD_MESSAGE: i32 = 0;
pub const TO_CHILD_BUDGET: i32 = 1;
/// Limite d'instructions (`limit=N`), envoyée une fois après le lancement.
pub const TO_CHILD_LIMIT: i32 = 2;
/// Événements d'un Worker vers son parent (`deliver`) : message, fin, échec (texte), garé
/// (`1`/`0`), budget épuisé (en pause).
pub const EV_MESSAGE: i32 = 0;
pub const EV_HALTED: i32 = 1;
pub const EV_FAILED: i32 = 2;
pub const EV_PARKED: i32 = 3;
pub const EV_PAUSED: i32 = 4;

#[cfg(target_family = "wasm")]
#[link(wasm_import_module = "vmworker")]
unsafe extern "C" {
    /// Lance un Worker sur l'instantané (`ptr`, `len`) : son numéro, ou -1.
    #[link_name = "spawn"]
    fn host_spawn(ptr: *const u8, len: usize) -> i32;
    /// Lance un Worker sur une copie du conteneur `src` (qui attend), demandée à son Worker.
    #[link_name = "spawn_from"]
    fn host_spawn_from(src: i32) -> i32;
    /// Du parent vers le Worker `handle` (`kind` : `TO_CHILD_*`).
    #[link_name = "post"]
    fn host_post(handle: i32, kind: i32, ptr: *const u8, len: usize);
    /// Arrête le Worker.
    #[link_name = "kill"]
    fn host_kill(handle: i32);
    /// De l'enfant vers son parent (`kind` : `EV_*`).
    #[link_name = "to_parent"]
    fn host_to_parent(kind: i32, ptr: *const u8, len: usize);
}

#[cfg(not(target_family = "wasm"))]
unsafe fn host_spawn(_ptr: *const u8, _len: usize) -> i32 {
    -1
}
#[cfg(not(target_family = "wasm"))]
unsafe fn host_spawn_from(_src: i32) -> i32 {
    -1
}
#[cfg(not(target_family = "wasm"))]
unsafe fn host_post(_handle: i32, _kind: i32, _ptr: *const u8, _len: usize) {}
#[cfg(not(target_family = "wasm"))]
unsafe fn host_kill(_handle: i32) {}
#[cfg(not(target_family = "wasm"))]
unsafe fn host_to_parent(_kind: i32, _ptr: *const u8, _len: usize) {}

static ENABLED: AtomicBool = AtomicBool::new(false);

/// L'hôte sait lancer des Workers (la page : `web_boot`) : le placement `worker` devient celui
/// d'un enfant demandé dans le groupe de fils, et celui par défaut hors horloge virtuelle.
pub fn enable(on: bool) {
    ENABLED.store(on, Ordering::SeqCst);
}

// natif : le placement worker n'est jamais choisi (les fils système servent)
#[cfg_attr(feature = "native", allow(dead_code))]
pub(crate) fn enabled() -> bool {
    ENABLED.load(Ordering::SeqCst)
}

thread_local! {
    /// Boîtes des enfants dans des Workers, par numéro de l'hôte, et numéro du dernier budget
    /// envoyé (une pause annoncée pour un budget plus ancien est périmée : le Worker a déjà reçu
    /// le suivant).
    static LINKS: RefCell<HashMap<i32, (Weak<Link>, u64)>> = RefCell::new(HashMap::new());
}

/// Lance l'enfant `child` (déjà prêt : capacités, quota) dans un Worker, relié à `link` ; `limit`
/// = instructions au-delà desquelles il meurt (`limit=N`) ; son numéro chez l'hôte, ou `None`.
pub(crate) fn spawn(child: &Vm, link: &Arc<Link>, limit: Option<u64>) -> Option<i32> {
    let snap = child.snapshot().ok()?;
    // SAFETY: l'hôte lit len octets à ptr pendant l'appel.
    let handle = unsafe { host_spawn(snap.as_ptr(), snap.len()) };
    if handle < 0 {
        return None;
    }
    attach(handle, link);
    if let Some(n) = limit {
        let t = n.to_string();
        // SAFETY: l'hôte copie len octets à ptr pendant l'appel.
        unsafe { host_post(handle, TO_CHILD_LIMIT, t.as_ptr(), t.len()) };
    }
    Some(handle)
}

/// Copie du conteneur `src` (dans un Worker, garé ou en pause) dans un nouveau Worker, relié à
/// `link` : l'instantané est pris par le Worker de `src` ; une source qui ne peut pas être copiée
/// fait mourir la copie (« copie impossible »).
pub(crate) fn spawn_copy(src: i32, link: &Arc<Link>) -> Option<i32> {
    // SAFETY: appel de l'hôte sans pointeur.
    let handle = unsafe { host_spawn_from(src) };
    if handle < 0 {
        return None;
    }
    attach(handle, link);
    Some(handle)
}

/// Le Worker `handle` est relié à `link` : ses événements y arrivent, et ce que le parent lui
/// envoie part vers lui au réveil de l'enfant.
fn attach(handle: i32, link: &Arc<Link>) {
    LINKS.with(|l| l.borrow_mut().insert(handle, (Arc::downgrade(link), 0)));
    // réveil de l'enfant (message) : ce qui l'attend part vers son Worker
    let weak = Arc::downgrade(link);
    link.to_child.set_hook(Box::new(move || {
        let Some(link) = weak.upgrade() else { return };
        let msgs: Vec<Vec<u8>> = link.lock().inbox.drain(..).collect();
        for m in msgs {
            // SAFETY: l'hôte copie len octets à ptr pendant l'appel.
            unsafe { host_post(handle, TO_CHILD_MESSAGE, m.as_ptr(), m.len()) };
        }
    }));
}

/// Côté enfant : instantané pour une copie (`spawn_copy`), seulement s'il attend (garé ou en
/// pause), entre deux tranches.
pub fn child_snapshot(vm: &Vm) -> Option<Vec<u8>> {
    let paused = vm.link.as_ref().is_some_and(|l| l.lock().allow == Some(0));
    if !paused && vm.park.is_none() {
        return None;
    }
    vm.snapshot().ok()
}

/// Nouveau budget de l'enfant `handle` (`VM_BUDGET`) : `None` = sans limite.
pub(crate) fn post_budget(handle: i32, allow: Option<u64>) {
    let generation = LINKS.with(|l| {
        let mut l = l.borrow_mut();
        let e = l.get_mut(&handle).map(|e| &mut e.1);
        e.map_or(0, |g| {
            *g += 1;
            *g
        })
    });
    let b = format!("{generation} {}", allow.map_or_else(|| "-".to_string(), |n| n.to_string()));
    // SAFETY: l'hôte copie len octets à ptr pendant l'appel.
    unsafe { host_post(handle, TO_CHILD_BUDGET, b.as_ptr(), b.len()) };
}

/// L'enfant `handle` est détruit (`VM_KILL`, fin du parent).
pub(crate) fn kill(handle: i32) {
    LINKS.with(|l| l.borrow_mut().remove(&handle));
    // SAFETY: numéro rendu par host_spawn.
    unsafe { host_kill(handle) };
}

/// Ce que rend le Worker `handle` (`kind` : `EV_*`) : déposé dans sa boîte, le parent réveillé.
pub fn deliver(handle: i32, kind: i32, data: &[u8]) {
    let Some((link, generation)) = LINKS.with(|l| l.borrow().get(&handle).and_then(|(w, g)| w.upgrade().map(|k| (k, *g)))) else {
        return;
    };
    let text = || String::from_utf8_lossy(data).into_owned();
    match kind {
        EV_MESSAGE => {
            link.lock().outbox.push_back(data.to_vec());
            link.to_parent.notify(fs::JOBS_VECTOR);
        }
        EV_HALTED => super::children::set_state(&link, ChildState::Halted),
        EV_FAILED => super::children::set_state(&link, ChildState::Failed(text())),
        EV_PARKED => link.lock().parked = data == b"1",
        EV_PAUSED if text().parse::<u64>().ok() == Some(generation) => {
            let mut mb = link.lock();
            mb.allow = Some(0);
            link.to_parent.raise(fs::JOBS_VECTOR);
            drop(mb);
            link.to_parent.wake();
        }
        _ => {}
    }
}

thread_local! {
    /// Côté enfant : limite d'instructions, dernier état « garé » envoyé, numéro du budget reçu.
    static CHILD: RefCell<(Option<u64>, bool, u64)> = const { RefCell::new((None, false, 0)) };
}

/// Côté enfant (dans son Worker) : la VM reprise d'un instantané reçoit sa boîte vers le parent ;
/// ses envois (`VM_SEND 0`) partent tout de suite.
pub fn child_link(vm: &mut Vm) {
    let to_parent = fs::Notifier::default();
    let link = super::children::new_link(vm.notifier.clone(), to_parent.clone());
    let weak = Arc::downgrade(&link);
    to_parent.set_hook(Box::new(move || {
        let Some(link) = weak.upgrade() else { return };
        let msgs: Vec<Vec<u8>> = link.lock().outbox.drain(..).collect();
        for m in msgs {
            // SAFETY: l'hôte copie len octets à ptr pendant l'appel.
            unsafe { host_to_parent(EV_MESSAGE, m.as_ptr(), m.len()) };
        }
    }));
    vm.link = Some(link);
}

/// Côté enfant : ce que le parent envoie (`TO_CHILD_*`), déposé dans la boîte, la VM réveillée.
pub fn child_deliver(vm: &Vm, kind: i32, data: &[u8]) {
    let Some(link) = vm.link.clone() else { return };
    let text = String::from_utf8_lossy(data);
    match kind {
        TO_CHILD_MESSAGE => {
            link.lock().inbox.push_back(data.to_vec());
            link.to_child.notify(fs::JOBS_VECTOR);
        }
        TO_CHILD_BUDGET => {
            let mut w = text.split_whitespace();
            let generation = w.next().and_then(|g| g.parse::<u64>().ok()).unwrap_or(0);
            CHILD.with(|c| c.borrow_mut().2 = generation);
            link.lock().allow = w.next().and_then(|n| n.parse::<u64>().ok());
            link.to_child.wake();
        }
        TO_CHILD_LIMIT => {
            let limit = text.parse::<u64>().ok().map(|n| vm.instructions().saturating_add(n));
            CHILD.with(|c| c.borrow_mut().0 = limit);
        }
        _ => {}
    }
}

/// Côté enfant : une tranche d'au plus `budget` instructions, dans le budget donné par le parent
/// et sous la limite d'instructions ; la fin, la pause et l'attente partent vers le parent. Rend
/// 0 (à rappeler), 1 garée, 2 finie, 3 morte, 4 en pause (attend un budget).
pub fn child_run(vm: &mut Vm, budget: u64) -> i32 {
    let Some(link) = vm.link.clone() else { return 3 };
    let allow = link.lock().allow;
    if allow == Some(0) {
        return 4;
    }
    let limit = CHILD.with(|c| c.borrow().0);
    let mut b = allow.map_or(budget, |a| a.min(budget));
    if let Some(l) = limit {
        b = b.min(l.saturating_sub(vm.instructions()).max(1));
    }
    let before = vm.instructions();
    let r = vm.run_slice(b);
    let n = vm.instructions() - before;
    let finish = |kind: i32, text: &str| {
        // SAFETY: l'hôte copie len octets à ptr pendant l'appel.
        unsafe { host_to_parent(kind, text.as_ptr(), text.len()) };
    };
    let code = match r {
        Ok(super::Status::Halted) => {
            finish(EV_HALTED, "");
            return 2;
        }
        Err(e) => {
            finish(EV_FAILED, &super::children::failure_message(vm, &e));
            return 3;
        }
        Ok(super::Status::Parked) => 1,
        Ok(_) => 0,
    };
    if limit.is_some_and(|l| vm.instructions() >= l) {
        finish(EV_FAILED, &super::children::limit_message(vm));
        return 3;
    }
    if allow.is_some() && super::children::consume(&link, n) {
        finish(EV_PAUSED, &CHILD.with(|c| c.borrow().2).to_string());
        return 4;
    }
    let parked = code == 1;
    if CHILD.with(|c| core::mem::replace(&mut c.borrow_mut().1, parked)) != parked {
        finish(EV_PARKED, if parked { "1" } else { "0" });
    }
    code
}
