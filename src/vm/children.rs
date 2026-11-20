//! VM enfants (plan des conteneurs en VM, étape 2) : une VM se copie (`fs::VM_SPAWN`, comme
//! `fork`) ; l'enfant, une VM complète à part (mémoire, pile, registres, code, processus du
//! programme), tourne par tranches dans `run` / `run_slice` de son parent, qui ne bloque jamais
//! sur lui ; ils échangent des messages (octets) par deux boîtes, et chaque message lève le
//! vecteur `fs::JOBS_VECTOR` chez son destinataire. Un enfant peut avoir ses propres enfants.

use super::{Status, Vm};
use crate::error::VmError;
use crate::fs;
use std::collections::VecDeque;

/// État d'un enfant vu par son parent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum ChildState {
    Alive,
    Halted,
    Failed(String),
}

pub(crate) struct Child {
    pub(crate) vm: Box<Vm>,
    pub(crate) state: ChildState,
}

/// Une tranche d'une VM et de ses enfants : état de la VM elle-même, et « quelque chose a
/// avancé » (une instruction faite quelque part, un enfant fini, un message arrivé).
pub(crate) struct Tick {
    pub(crate) status: Status,
    pub(crate) active: bool,
}

/// Morceaux recopiés d'un coup ; un morceau tout à zéro n'est pas écrit (pages jamais touchées).
const COPY_CHUNK: usize = 1 << 16;

impl Vm {
    /// Peut recevoir un message (d'un parent ou d'un enfant) : une attente sans échéance n'est
    /// alors pas « rien ne peut arriver ».
    pub(crate) fn can_receive(&self) -> bool {
        self.is_child || self.children.values().any(|c| c.state == ChildState::Alive)
    }

    /// Lève le vecteur `n` (VM arrêtée entre deux tranches : compte à rebours réarmé).
    pub(crate) fn raise_internal(&mut self, n: u64) {
        self.pending |= 1 << n;
        self.resync();
    }

    /// `VM_SPAWN` : copie de cette VM (`args` = `fin début-de-pile [début fin]…`, octets).
    pub(crate) fn spawn(&mut self, args: &str) -> i64 {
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
        let Ok(mut child) = Vm::with_memory(self.code.clone(), self.mem.len()) else {
            return -fs::EINVAL;
        };
        // mémoire : [0, fin) sans les zones sautées, puis la pile
        let mut zones = Vec::new();
        let mut a = 0;
        let mut sorted = skips.clone();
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
        for (s, e) in zones {
            let mut p = s;
            while p < e {
                let n = (e - p).min(COPY_CHUNK as u64);
                let Ok(bytes) = self.mem.bytes(p, n) else { return -fs::EINVAL };
                if bytes.iter().any(|&b| b != 0) && child.mem.write_bytes(p, bytes).is_err() {
                    return -fs::EINVAL;
                }
                p += n;
            }
        }
        // registres (les arguments de `Sys` sont déjà dépilés, ip est après lui), interruptions
        child.sp = self.sp;
        child.fp = self.fp;
        child.ip = self.ip;
        child.handled = self.handled;
        child.handlers = self.handlers;
        child.irq_fps = self.irq_fps.clone();
        child.pending = self.pending;
        child.quantum = self.quantum;
        child.quantum_left = self.quantum_left - (self.armed - self.countdown);
        child.retired = self.instructions();
        child.armed = 0;
        child.countdown = 0;
        // horloge : celle du parent continue
        child.start = self.start;
        child.virtual_clock = self.virtual_clock;
        child.vclock = self.vclock;
        child.vbase = self.vbase;
        child.term_size = self.term_size;
        // code : celui du parent (code ajouté et remplacements compris), même service de
        // compilation, même JIT (cache partagé : même code, mêmes régions)
        child.code_base = self.code_base;
        child.patched = self.patched.clone();
        child.debug_info = self.debug_info.clone();
        child.code_service = self.code_service.as_ref().and_then(|s| s.fork());
        child.jit = self.jit.as_ref().and_then(|j| j.fork());
        child.is_child = true;
        child.set_if(self.if_flag);
        if child.push(0).is_err() {
            return -fs::EINVAL;
        }
        let id = self.next_child;
        self.next_child += 1;
        self.children.insert(
            id,
            Child {
                vm: Box::new(child),
                state: ChildState::Alive,
            },
        );
        // fin de la tranche tout de suite : l'enfant doit tourner (`run` passe aux tranches)
        self.slice_limit = self.instructions();
        self.resync();
        id as i64
    }

    fn child_id(&mut self, p1: u64, l1: u64) -> Result<u64, VmError> {
        let t = self.mem.read_bytes(p1, l1)?;
        Ok(String::from_utf8_lossy(&t).trim().parse::<u64>().unwrap_or(u64::MAX))
    }

    /// Opérations des VM enfants (`fs::VM_SPAWN`…), ou `None` si `op` n'en est pas une.
    pub(crate) fn children_sys(&mut self, op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Option<Result<i64, VmError>> {
        let r = match op {
            fs::VM_SPAWN => self.mem.read_bytes(p1, l1).map(|a| self.spawn(&String::from_utf8_lossy(&a))),
            fs::VM_SEND => (|| {
                let id = self.child_id(p1, l1)?;
                let msg = self.mem.read_bytes(p2, l2)?;
                Ok(self.send(id, msg))
            })(),
            fs::VM_RECV => self.child_id(p1, l1).map(|id| self.recv(id)),
            fs::VM_STATE => self.child_id(p1, l1).map(|id| self.child_state(id)),
            fs::VM_KILL => self
                .child_id(p1, l1)
                .map(|id| if self.children.remove(&id).is_some() { 0 } else { -fs::ESRCH }),
            _ => return None,
        };
        Some(r)
    }

    fn send(&mut self, id: u64, msg: Vec<u8>) -> i64 {
        if id == 0 {
            if !self.is_child {
                return -fs::ESRCH;
            }
            // le parent le verra (et son vecteur sera levé) à la fin de la tranche
            self.outbox.push_back(msg);
            return 0;
        }
        match self.children.get_mut(&id) {
            Some(c) if c.state == ChildState::Alive => {
                c.vm.inbox.push_back(msg);
                c.vm.raise_internal(fs::JOBS_VECTOR);
                0
            }
            _ => -fs::ESRCH,
        }
    }

    fn recv(&mut self, id: u64) -> i64 {
        let q: &mut VecDeque<Vec<u8>> = if id == 0 {
            if !self.is_child {
                return -fs::ESRCH;
            }
            &mut self.inbox
        } else {
            match self.children.get_mut(&id) {
                Some(c) => &mut c.vm.outbox,
                None => return -fs::ESRCH,
            }
        };
        match q.pop_front() {
            Some(m) => {
                let n = m.len() as i64;
                self.sys_result = m;
                n
            }
            None => -fs::EAGAIN,
        }
    }

    fn child_state(&mut self, id: u64) -> i64 {
        let Some(c) = self.children.get(&id) else { return -fs::ESRCH };
        let mut bits = 0;
        match &c.state {
            ChildState::Alive => {
                bits |= fs::VMS_ALIVE;
                if c.vm.park.is_some() {
                    bits |= fs::VMS_PARKED;
                }
                self.sys_result.clear();
            }
            ChildState::Halted => {
                bits |= fs::VMS_HALTED;
                self.sys_result.clear();
            }
            ChildState::Failed(e) => {
                bits |= fs::VMS_FAILED;
                self.sys_result = e.clone().into_bytes();
            }
        }
        if !c.vm.outbox.is_empty() {
            bits |= fs::VMS_MESSAGES;
        }
        bits
    }

    /// Une tranche de cette VM puis une de chacun de ses enfants vivants (et ainsi de suite) ;
    /// le vecteur `JOBS_VECTOR` est levé chez le parent quand un enfant a envoyé un message ou
    /// s'est arrêté.
    pub(crate) fn tick(&mut self, budget: u64) -> Result<Tick, VmError> {
        let status = self.own_slice(budget)?;
        // garée en fin de tranche : elle attend, quoi qu'elle ait fait avant
        let mut active = status != Status::Parked;
        if status == Status::Halted || self.children.is_empty() {
            return Ok(Tick { status, active });
        }
        let mut notify = false;
        for c in self.children.values_mut() {
            if c.state != ChildState::Alive {
                continue;
            }
            let sent = c.vm.outbox.len();
            match c.vm.tick(budget) {
                Ok(t) => {
                    active |= t.active;
                    if t.status == Status::Halted {
                        c.state = ChildState::Halted;
                        notify = true;
                    }
                }
                Err(e) => {
                    c.state = ChildState::Failed(e.to_string());
                    notify = true;
                }
            }
            notify |= c.vm.outbox.len() > sent;
        }
        if notify {
            self.raise_internal(fs::JOBS_VECTOR);
            active = true;
        }
        Ok(Tick { status, active })
    }

    /// Toutes les VM vivantes de l'arbre (celle-ci comprise) sont garées en horloge virtuelle,
    /// sans rien de réel à attendre (pas de terminal, de job, de signal).
    pub(crate) fn tree_virtually_parked(&self) -> bool {
        self.park.is_some()
            && self.park_virtual
            && self
                .children
                .values()
                .all(|c| c.state != ChildState::Alive || c.vm.tree_virtually_parked())
    }

    /// Plus petite échéance virtuelle (µs) des VM garées de l'arbre.
    pub(crate) fn tree_virtual_remaining(&self) -> Option<u64> {
        let own = if self.park.is_some() { self.park_vremaining } else { None };
        self.children
            .values()
            .filter(|c| c.state == ChildState::Alive)
            .filter_map(|c| c.vm.tree_virtual_remaining())
            .chain(own)
            .min()
    }

    /// Le temps virtuel de toutes les VM de l'arbre avance de `us`.
    pub(crate) fn advance_virtual(&mut self, us: u64) {
        self.vclock += us;
        for c in self.children.values_mut() {
            if c.state == ChildState::Alive {
                c.vm.advance_virtual(us);
            }
        }
    }

    /// Plus proche réveil réel prévu dans l'arbre.
    pub(crate) fn tree_timeout(&self) -> Option<std::time::Instant> {
        let own = if self.park.is_some() { self.park_until } else { None };
        self.children
            .values()
            .filter(|c| c.state == ChildState::Alive)
            .filter_map(|c| c.vm.tree_timeout())
            .chain(own)
            .min()
    }

    /// Nombre d'enfants (vivants ou non) de cette VM.
    pub fn child_count(&self) -> usize {
        self.children.len()
    }
}
