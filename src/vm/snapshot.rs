//! Instantané complet d'une VM, à reprendre dans un autre module wasm (plan WASM, étape 4 : un
//! conteneur dans un Web Worker). Contenu : l'image (`image::encode` : mémoire non nulle, vecteurs,
//! tranche, horloge, code ajouté et remplacé, service de compilation), puis ce qu'une image ne
//! garde pas parce que le programme repart d'un point fixe — les registres (`sp`, `fp`, `ip`,
//! drapeau des interruptions, interruptions en attente, cadres d'interruption, compte
//! d'instructions, reste de la tranche, horloge virtuelle), les capacités retirées, la taille du
//! terminal — et les métadonnées de débogage à jour. La VM qui reprend doit avoir le même code de
//! départ et la même taille de mémoire (le même programme compilé).
//!
//! Instantané en delta (`VMSNAPD1`) : seulement ce qui diffère d'une VM de base (le modèle
//! des conteneurs, dont une réplique est la copie) — pages de mémoire différentes (pages devenues
//! nulles comprises), instructions ajoutées après le code de la base et instructions remplacées,
//! service de compilation et métadonnées de débogage s'ils ont changé — précédé de l'empreinte de
//! la base (`base_fingerprint`). Il se reprend sur une copie d'une base de même empreinte
//! (`apply_delta`) : une réplique d'un système ne fait que quelques centaines de pages de plus que
//! son modèle, au lieu des 55 Mo (18 Mo compressés) de l'instantané complet.

use crate::sys::prelude::*;

use super::Vm;
use crate::sys::Instant;
use core::time::Duration;

const MAGIC: &[u8; 8] = b"VMSNAP1\0";
const MAGIC_DELTA: &[u8; 8] = b"VMSNAPD1";
const PAGE: usize = 4096;

fn put_u64(out: &mut Vec<u8>, v: u64) {
    out.extend_from_slice(&v.to_le_bytes());
}

fn put_bytes(out: &mut Vec<u8>, b: &[u8]) {
    put_u64(out, b.len() as u64);
    out.extend_from_slice(b);
}

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn u64(&mut self) -> Result<u64, String> {
        if self.0.len() < 8 {
            return Err("instantané tronqué".into());
        }
        let (a, b) = self.0.split_at(8);
        self.0 = b;
        Ok(u64::from_le_bytes(a.try_into().unwrap()))
    }
    fn fixed<const N: usize>(&mut self) -> Result<[u8; N], String> {
        if self.0.len() < N {
            return Err("instantané tronqué".into());
        }
        let (a, b) = self.0.split_at(N);
        self.0 = b;
        Ok(a.try_into().unwrap())
    }
    fn bytes(&mut self) -> Result<&'a [u8], String> {
        let n = usize::try_from(self.u64()?).map_err(|_| "instantané invalide")?;
        if self.0.len() < n {
            return Err("instantané tronqué".into());
        }
        let (a, b) = self.0.split_at(n);
        self.0 = b;
        Ok(a)
    }
}

/// Registres et état hors de la mémoire lus dans un instantané (complet ou delta).
struct Regs {
    w: [u64; 13],
    irq: Vec<u64>,
    flags: u64,
    boot: Vec<Vec<u8>>,
    park: Option<super::Park>,
    replica: Option<(u64, bool)>,
    rng: u64,
    billed: u64,
    hidden: u64,
}

fn read_head(r: &mut Reader) -> Result<([u64; 13], Vec<u64>), String> {
    let mut w = [0u64; 13];
    for x in &mut w {
        *x = r.u64()?;
    }
    let nirq = usize::try_from(r.u64()?).map_err(|_| "instantané invalide")?;
    let mut irq = Vec::new();
    for _ in 0..nirq.min(1 << 16) {
        irq.push(r.u64()?);
    }
    Ok((w, irq))
}

fn read_tail(r: &mut Reader, w: [u64; 13], irq: Vec<u64>) -> Result<Regs, String> {
    let flags = r.u64()?;
    let nboot = usize::try_from(r.u64()?).map_err(|_| "instantané invalide")?;
    let mut boot = Vec::new();
    for _ in 0..nboot.min(1 << 20) {
        boot.push(r.bytes()?.to_vec());
    }
    let park = match (r.u64()?, r.u64()?, r.u64()?) {
        (0, _, _) => None,
        (1, d, w) => Some(super::Park::Idle {
            deadline: d.checked_sub(1),
            watch_input: w != 0,
        }),
        (2, _, _) => Some(super::Park::ReadKey),
        _ => return Err("instantané invalide".into()),
    };
    let replica = match (r.u64()?, r.u64()?) {
        (0, _) => None,
        (k @ (1 | 2), t) => Some((t, k == 2)),
        _ => return Err("instantané invalide".into()),
    };
    let rng = r.u64()?;
    let (billed, hidden) = (r.u64()?, r.u64()?);
    // cadre courant cohérent (non fiable : un instantané d'un autre participant) : `fp` nul ou au
    let (sp, fp) = (w[0], w[1]);
    // moins ses trois cellules d'appel, sous `sp` ; reste de la tranche jamais nul (`arm`)
    // ; compteurs (instructions, travail facturé, heure) loin de déborder quand ils s'ajoutent
    const BIG: u64 = 1 << 60;
    if fp > sp || (fp != 0 && fp < 3) || w[5] == 0 || hidden > w[6] || w[6] >= BIG || billed >= BIG || w[12] >= BIG {
        return Err("instantané invalide".into());
    }
    Ok(Regs {
        w,
        irq,
        flags,
        boot,
        park,
        replica,
        rng,
        billed,
        hidden,
    })
}

/// Pages `[0, max(end, base_end))` où `mine` (nulle au-delà de `end`) diffère de `base` (nulle
/// au-delà de `base_end`) : nombre de segments puis chaque segment (adresse, longueur, octets),
/// pages consécutives regroupées.
fn put_page_diff(out: &mut Vec<u8>, mine: &[u8], base: &[u8]) {
    let top = mine.len().max(base.len());
    let page = |b: &[u8], p: usize| -> Option<core::ops::Range<usize>> { (p < b.len()).then(|| p..(p + PAGE).min(b.len())) };
    let same = |p: usize| -> bool {
        let n = (p + PAGE).min(top) - p;
        let a = page(mine, p).map(|r| &mine[r]);
        let b = page(base, p).map(|r| &base[r]);
        let zero = |x: &[u8]| x.iter().all(|&c| c == 0);
        match (a, b) {
            (Some(a), Some(b)) if a.len() == n && b.len() == n => a == b,
            (a, b) => {
                // une des deux finit dans la page : comparée à des zéros au-delà de sa fin
                let get = |x: Option<&[u8]>, k: usize| x.and_then(|x| x.get(k)).copied().unwrap_or(0);
                if a.is_none() && b.is_some_and(zero) || b.is_none() && a.is_some_and(zero) {
                    return true;
                }
                (0..n).all(|k| get(a, k) == get(b, k))
            }
        }
    };
    let count_at = out.len();
    put_u64(out, 0);
    let mut count = 0u64;
    let mut p = 0usize;
    while p < top {
        if same(p) {
            p += PAGE;
            continue;
        }
        let start = p;
        p += PAGE;
        while p < top && !same(p) {
            p += PAGE;
        }
        let stop = p.min(top);
        put_u64(out, start as u64);
        put_u64(out, (stop - start) as u64);
        for q in start..stop {
            out.push(mine.get(q).copied().unwrap_or(0));
        }
        count += 1;
    }
    out[count_at..count_at + 8].copy_from_slice(&count.to_le_bytes());
}

impl Vm {
    fn put_head(&self, out: &mut Vec<u8>) {
        for v in [
            self.sp,
            self.fp,
            self.ip,
            u64::from(self.if_flag),
            self.irq.pending,
            self.quantum_left - (self.armed - self.countdown),
            self.instructions(),
            u64::from(self.deny_spawn),
            u64::from(self.deny_native),
            u64::from(self.term_size.0),
            u64::from(self.term_size.1),
            u64::from(self.virtual_clock),
            self.clock_us(),
        ] {
            put_u64(out, v);
        }
        put_u64(out, self.irq_fps.len() as u64);
        for &f in &self.irq_fps {
            put_u64(out, f);
        }
    }

    fn put_tail(&self, out: &mut Vec<u8>) {
        // VM neuve (`VM_SPAWN fresh`) : ses éléments de démarrage ; attente des messages du parent
        put_u64(out, u64::from(self.fresh) | u64::from(self.watch_inbox) << 1);
        put_u64(out, self.boot.len() as u64);
        for item in &self.boot {
            put_bytes(out, item);
        }
        // attente en cours (son argument déjà dépilé) : 0 aucune, 1 `Idle` (échéance + 1 ou 0,
        // entrée surveillée), 2 `ReadKey`
        let (kind, deadline, watch) = match self.park {
            None => (0, 0, false),
            Some(super::Park::Idle { deadline, watch_input }) => (1, deadline.map_or(0, |d| d + 1), watch_input),
            Some(super::Park::ReadKey) => (2, 0, false),
        };
        for v in [kind, deadline, u64::from(watch)] {
            put_u64(out, v);
        }
        // mode réplique : son heure, et le message du parent déjà levé
        let (on, t) = match self.replica {
            Some(t) => (1 + u64::from(self.replica_raised), t),
            None => (0, 0),
        };
        // temps virtuel (`timed`) : travail facturé et instructions cachées, sinon la VM reprise
        // aurait un autre temps que l'originale (le GC règle son rythme dessus : une réplique reprise
        // divergeait de l'originale à la première étape du marquage)
        let n = self.instructions();
        let hidden = self.hidden + self.hide_from.map_or(0, |m| n - m);
        for v in [on, t, self.replica_rng, self.billed, hidden] {
            put_u64(out, v);
        }
    }

    /// Instantané de cette VM, entre deux tranches (une attente en cours est gardée : la copie
    /// reprend là où elle attend).
    pub fn snapshot(&self) -> Result<Vec<u8>, String> {
        // mémoire écrite : sous le sommet de la pile (comme une copie, `VM_SPAWN from=`) ; pas de
        // somme : l'instantané passe d'un module à l'autre en mémoire
        let image = crate::image::encode_with(&self.mem, self.sp * 8, &[], &[0; 32], &self.image_state(), false)?;
        let mut out = MAGIC.to_vec();
        self.put_head(&mut out);
        put_bytes(&mut out, &image);
        put_bytes(&mut out, &self.current_debug_info());
        self.put_tail(&mut out);
        Ok(out)
    }

    /// Empreinte d'une VM de base d'instantanés en delta : sa mémoire écrite (sous le sommet de sa
    /// pile, pages non nulles avec leur adresse), son code (base, instructions), son service de
    /// compilation et ses métadonnées de débogage. Deux bases de même empreinte donnent la même
    /// VM une fois un delta appliqué.
    pub fn base_fingerprint(&self) -> Result<[u8; 32], String> {
        let end = (self.sp * 8).min(self.mem.len() as u64 * 8);
        let all = self.mem.bytes(0, end).map_err(|e| e.to_string())?;
        let mut h = crate::sha256::Hasher::default();
        h.update(b"vm-snapshot-base-1");
        h.update(&(self.mem.len() as u64).to_le_bytes());
        h.update(&end.to_le_bytes());
        for (k, c) in all.chunks(PAGE).enumerate() {
            if c.iter().any(|&b| b != 0) {
                h.update(&((k * PAGE) as u64).to_le_bytes());
                h.update(c);
            }
        }
        h.update(&self.code_base.to_le_bytes());
        h.update(&(self.code.len() as u64).to_le_bytes());
        for k in 0..self.code.len() {
            for w in self.code[k].encode() {
                h.update(&w.to_le_bytes());
            }
        }
        let service = self.code_service.as_ref().map_or_else(Vec::new, |s| s.save());
        h.update(&(service.len() as u64).to_le_bytes());
        h.update(&service);
        let debug = self.current_debug_info();
        h.update(&(debug.len() as u64).to_le_bytes());
        h.update(&debug);
        Ok(h.finish())
    }

    /// Instantané en delta de cette VM par rapport à `base` (d'empreinte `base_fp`) : None si elle
    /// n'en dérive pas (autre taille de mémoire, autre code de départ, code plus court que celui de
    /// la base) — l'appelant prend alors un instantané complet.
    pub fn snapshot_delta(&self, base: &Vm, base_fp: &[u8; 32]) -> Result<Option<Vec<u8>>, String> {
        let base_len = base.code.len();
        if self.mem.len() != base.mem.len() || self.code_base != base.code_base || self.code.len() < base_len {
            return Ok(None);
        }
        let mut out = MAGIC_DELTA.to_vec();
        out.extend_from_slice(base_fp);
        self.put_head(&mut out);
        // état hors de la mémoire que garde une image : vecteurs, tranche, touche d'interruption
        for v in [self.irq.handled, self.quantum, self.irq.key] {
            put_u64(&mut out, v);
        }
        for &h in &self.handlers {
            put_u64(&mut out, h);
        }
        // code : longueur de celui de la base, instructions ajoutées depuis, instructions
        // remplacées dans celui de la base
        put_u64(&mut out, base_len as u64);
        put_u64(&mut out, (self.code.len() - base_len) as u64);
        for k in base_len..self.code.len() {
            for w in self.code[k].encode() {
                put_u64(&mut out, w);
            }
        }
        let changed: Vec<usize> = (0..base_len).filter(|&k| self.code[k] != base.code[k]).collect();
        put_u64(&mut out, changed.len() as u64);
        for k in changed {
            put_u64(&mut out, k as u64);
            for w in self.code[k].encode() {
                put_u64(&mut out, w);
            }
        }
        // service de compilation et débogage : 0 s'ils sont ceux de la base, sinon 1 et les octets
        let service = self.code_service.as_ref().map_or_else(Vec::new, |s| s.save());
        let base_service = base.code_service.as_ref().map_or_else(Vec::new, |s| s.save());
        let debug = self.current_debug_info();
        for (mine, theirs) in [(service, base_service), (debug, base.current_debug_info())] {
            if mine == theirs {
                put_u64(&mut out, 0);
            } else {
                put_u64(&mut out, 1);
                put_bytes(&mut out, &mine);
            }
        }
        // mémoire : pages qui diffèrent de celles de la base
        let end = (self.sp * 8).min(self.mem.len() as u64 * 8);
        let base_end = (base.sp * 8).min(base.mem.len() as u64 * 8);
        let mine = self.mem.bytes(0, end).map_err(|e| e.to_string())?;
        let theirs = base.mem.bytes(0, base_end).map_err(|e| e.to_string())?;
        put_page_diff(&mut out, mine, theirs);
        self.put_tail(&mut out);
        Ok(Some(out))
    }

    /// Un instantané en delta ? (son empreinte de base)
    pub fn delta_base(data: &[u8]) -> Option<[u8; 32]> {
        let rest = data.strip_prefix(MAGIC_DELTA)?;
        rest.get(..32).map(|b| b.try_into().unwrap())
    }

    /// Applique un instantané en delta (`snapshot_delta`) à cette VM, copie d'une base de même
    /// empreinte (`base_fp`, vérifiée ici contre celle annoncée) qui n'a encore rien exécuté :
    /// elle continue exactement là où était la VM d'origine. Données non fiables (un autre
    /// participant) : chaque nombre est borné par ce qui reste, chaque adresse par la mémoire.
    pub fn apply_delta(&mut self, data: &[u8], base_fp: &[u8; 32]) -> Result<(), String> {
        let Some(rest) = data.strip_prefix(MAGIC_DELTA) else {
            return Err("pas un instantané en delta".into());
        };
        let mut r = Reader(rest);
        if &r.fixed::<32>()? != base_fp {
            return Err("instantané d'une autre base".into());
        }
        let (w, irq) = read_head(&mut r)?;
        let (handled, quantum, irq_key) = (r.u64()?, r.u64()?, r.u64()?);
        let mut handlers = [0u64; crate::image::VECTOR_COUNT];
        for h in &mut handlers {
            *h = r.u64()?;
        }
        let base_len = r.u64()?;
        if base_len != self.code.len() as u64 {
            return Err("instantané d'une base au code d'une autre longueur".into());
        }
        let n = usize::try_from(r.u64()?).map_err(|_| "instantané invalide")?;
        if n > r.0.len() / 24 {
            return Err("instantané tronqué".into());
        }
        let mut appended = Vec::with_capacity(n);
        for _ in 0..n {
            let i = crate::instr::Instr::decode([r.u64()?, r.u64()?, r.u64()?]).ok_or("instruction invalide")?;
            appended.push(i);
        }
        let np = usize::try_from(r.u64()?).map_err(|_| "instantané invalide")?;
        if np > r.0.len() / 32 {
            return Err("instantané tronqué".into());
        }
        let mut patches = Vec::with_capacity(np);
        for _ in 0..np {
            let a = r.u64()?;
            if a >= base_len {
                return Err("remplacement hors du code de la base".into());
            }
            let i = crate::instr::Instr::decode([r.u64()?, r.u64()?, r.u64()?]).ok_or("instruction invalide")?;
            patches.push((a, i));
        }
        let len = base_len + appended.len() as u64;
        if !Self::code_fits(&appended, len) || !Self::code_fits(&patches.iter().map(|p| p.1).collect::<Vec<_>>(), len) {
            return Err("cible de saut invalide".into());
        }
        let mut changed = [None, None];
        for c in &mut changed {
            *c = match r.u64()? {
                0 => None,
                1 => Some(r.bytes()?),
                _ => return Err("instantané invalide".into()),
            };
        }
        let [service, debug] = changed;
        let nseg = r.u64()?;
        let limit = self.mem.len() as u64 * 8;
        let mut segs = Vec::new();
        for _ in 0..nseg {
            if r.0.len() < 16 {
                return Err("instantané tronqué".into());
            }
            let (at, n) = (r.u64()?, r.u64()?);
            if at.checked_add(n).is_none_or(|e| e > limit) {
                return Err("segment hors de la mémoire".into());
            }
            let n = usize::try_from(n).map_err(|_| "instantané invalide")?;
            if n > r.0.len() {
                return Err("instantané tronqué".into());
            }
            let (b, rest) = r.0.split_at(n);
            r.0 = rest;
            segs.push((at, b));
        }
        let regs = read_tail(&mut r, w, irq)?;
        if regs.w[0] > self.mem.len() as u64 {
            return Err("instantané d'une pile hors de la mémoire".into());
        }
        // tout est lu et vérifié : rien n'a encore changé dans la VM
        if let (Some(s), Some(b)) = (&mut self.code_service, service) {
            s.load(b)?;
        }
        let start = self.code.len() as u64;
        self.code.extend(appended);
        self.jit_flush();
        self.jit_appended(start);
        for (a, i) in patches {
            self.patch_at(a, i);
        }
        for (at, b) in segs {
            self.mem.write_bytes(at, b).map_err(|e| e.to_string())?;
        }
        self.irq.handled = handled;
        self.quantum = quantum;
        self.irq.key = irq_key;
        self.handlers = handlers;
        if let Some(d) = debug {
            self.debug_info = alloc::sync::Arc::new(d.to_vec());
            self.jit_flush();
            self.code_note(super::codestats::CodeEvent::Restore);
        }
        self.apply_regs(regs);
        Ok(())
    }

    /// Reprend un instantané (`snapshot`) dans cette VM, neuve et du même programme : elle
    /// continue exactement là où était la VM d'origine.
    pub fn restore_snapshot(&mut self, data: &[u8]) -> Result<(), String> {
        let Some(rest) = data.strip_prefix(MAGIC) else {
            return Err("pas un instantané de VM".into());
        };
        let mut r = Reader(rest);
        let (w, irq) = read_head(&mut r)?;
        let image = r.bytes()?;
        let debug = r.bytes()?;
        let regs = read_tail(&mut r, w, irq)?;
        let (end, state, segs) = crate::image::decode_with(image, &[0; 32], false)?;
        if end > self.mem.len() as u64 * 8 || regs.w[0] > self.mem.len() as u64 {
            return Err("instantané d'une mémoire plus grande".into());
        }
        self.restore_code(&state)?;
        crate::image::restore(&mut self.mem, 0, &segs)?;
        self.handlers = state.handlers;
        self.irq.handled = state.handled;
        self.irq.key = state.irq_key;
        self.quantum = state.quantum;
        if !debug.is_empty() {
            self.debug_info = alloc::sync::Arc::new(debug.to_vec());
            self.jit_flush();
            self.code_note(super::codestats::CodeEvent::Restore);
        }
        self.apply_regs(regs);
        Ok(())
    }

    fn apply_regs(&mut self, regs: Regs) {
        let [
            sp,
            fp,
            ip,
            if_flag,
            pending,
            qleft,
            retired,
            deny_spawn,
            deny_native,
            cols,
            rows,
            virt,
            clock,
        ] = regs.w;
        self.sp = sp;
        self.fp = fp;
        self.ip = ip;
        self.irq.pending = pending;
        self.quantum_left = qleft;
        self.retired = retired;
        self.armed = 0;
        self.countdown = 0;
        self.billed = regs.billed;
        self.hidden = regs.hidden;
        self.hide_from = None;
        self.irq_fps = regs.irq;
        self.deny_spawn = deny_spawn != 0;
        self.deny_native = deny_native != 0;
        self.term_size = (cols as u16, rows as u16);
        self.virtual_clock = virt != 0;
        if self.virtual_clock {
            self.vclock = clock;
            self.vbase = self.timed();
        } else {
            self.start = Instant::now()
                .checked_sub(Duration::from_micros(clock))
                .unwrap_or_else(Instant::now);
        }
        self.fresh = regs.flags & 1 != 0;
        self.watch_inbox = regs.flags & 2 != 0;
        self.boot = regs.boot;
        self.park = regs.park;
        self.replica = regs.replica.map(|(t, _)| t);
        self.replica_raised = regs.replica.is_some_and(|(_, raised)| raised);
        self.replica_rng = regs.rng;
        self.set_if(if_flag != 0);
    }
}

#[cfg(test)]
mod tests {
    use crate::lang::{CompileOptions, Compiled, link};

    /// Programme de `tests/vm` (Smalltalk système).
    fn program(obj: &str) -> Compiled {
        link::program(obj, &CompileOptions::default()).unwrap()
    }

    /// Une VM arrêtée au milieu d'un programme (pile, cadres, tas, sorties en cours) puis reprise
    /// ailleurs finit exactement comme celle qui a continué.
    #[test]
    fn a_snapshot_resumes_exactly_where_the_vm_was() {
        let c = program(include_str!("../../tests/vm/snap_fib.sysobj"));
        let mut whole = c.vm(1 << 12).unwrap();
        whole.set_jit(false);
        whole.run().unwrap();
        for cut in [1u64, 5_000, 40_000, 60_000] {
            let mut a = c.vm(1 << 12).unwrap();
            a.set_jit(false);
            let _ = a.run_slice(cut).unwrap();
            let snap = a.snapshot().unwrap();
            let printed_before = a.log().len();
            let mut b = c.vm(1 << 12).unwrap();
            b.set_jit(false);
            b.restore_snapshot(&snap).unwrap();
            b.run().unwrap();
            assert_eq!(b.instructions(), whole.instructions(), "coupure à {cut}");
            assert_eq!(b.log(), &whole.log()[printed_before..], "coupure à {cut}");
        }
        assert!(c.vm(1 << 12).unwrap().restore_snapshot(b"autre chose").is_err());
        // garée dans une attente (argument dépilé) : la copie reprend l'attente puis la suite
        let c = program(include_str!("../../tests/vm/exec_wait.sysobj"));
        let mut a = c.vm(1 << 12).unwrap();
        assert_eq!(a.run_slice(1_000_000).unwrap(), crate::vm::Status::Parked);
        let snap = a.snapshot().unwrap();
        let mut b = c.vm(1 << 12).unwrap();
        b.restore_snapshot(&snap).unwrap();
        b.run().unwrap();
        assert_eq!(b.log(), &[crate::vm::Out::Int(0), crate::vm::Out::Int(7)]);
    }

    /// En delta : la VM d'arrivée, une copie de la base, finit exactement comme celle qui a
    /// continué ; le delta est plus petit que l'instantané complet ; une autre base, un delta
    /// tronqué ou un instantané complet sont refusés sans rien changer (bornes des segments : cible
    /// de fuzz snapshot).
    #[test]
    fn a_delta_snapshot_resumes_on_a_copy_of_its_base() {
        let c = program(include_str!("../../tests/vm/snap_fib.sysobj"));
        let mut whole = c.vm(1 << 12).unwrap();
        whole.set_jit(false);
        whole.run().unwrap();
        for (at, cut) in [(0u64, 5_000u64), (5_000, 40_000), (40_000, 60_000)] {
            let mut base = c.vm(1 << 12).unwrap();
            base.set_jit(false);
            if at > 0 {
                let _ = base.run_slice(at).unwrap();
            }
            let fp = base.base_fingerprint().unwrap();
            let mut a = c.vm(1 << 12).unwrap();
            a.set_jit(false);
            let _ = a.run_slice(cut).unwrap();
            let printed_before = a.log().len();
            let delta = a.snapshot_delta(&base, &fp).unwrap().unwrap();
            assert!(delta.len() < a.snapshot().unwrap().len(), "coupure à {cut}");
            assert_eq!(super::Vm::delta_base(&delta), Some(fp));
            // la copie de la base : reprise de son instantané complet, de même empreinte
            let copy = || {
                let mut b = c.vm(1 << 12).unwrap();
                b.set_jit(false);
                b.restore_snapshot(&base.snapshot().unwrap()).unwrap();
                b
            };
            let mut b = copy();
            assert_eq!(b.base_fingerprint().unwrap(), fp);
            // refusés : autre base, tronqué, pas un delta
            let mut other = fp;
            other[0] ^= 1;
            assert!(b.apply_delta(&delta, &other).is_err());
            assert!(b.apply_delta(&delta[..delta.len() - 9], &fp).is_err());
            assert!(b.apply_delta(&a.snapshot().unwrap(), &fp).is_err());
            assert_eq!(b.base_fingerprint().unwrap(), fp, "un refus ne change rien");
            b.apply_delta(&delta, &fp).unwrap();
            b.run().unwrap();
            assert_eq!(b.instructions(), whole.instructions(), "coupure à {cut}");
            assert_eq!(b.log(), &whole.log()[printed_before..], "coupure à {cut}");
        }
        // un delta réduit à sa marque et à l'empreinte : refusé
        let mut cut_short = super::MAGIC_DELTA.to_vec();
        let base = c.vm(1 << 12).unwrap();
        let fp = base.base_fingerprint().unwrap();
        cut_short.extend_from_slice(&fp);
        assert!(c.vm(1 << 12).unwrap().apply_delta(&cut_short, &fp).is_err());
    }
}
