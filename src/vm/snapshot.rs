//! Instantané complet d'une VM, à reprendre dans un autre module wasm (plan WASM, étape 4 : un
//! conteneur dans un Web Worker). Contenu : l'image (`image::encode` : mémoire non nulle, vecteurs,
//! tranche, horloge, code ajouté et remplacé, service de compilation), puis ce qu'une image ne
//! garde pas parce que le programme repart d'un point fixe — les registres (`sp`, `fp`, `ip`,
//! drapeau des interruptions, interruptions en attente, cadres d'interruption, compte
//! d'instructions, reste de la tranche, horloge virtuelle), les capacités retirées, la taille du
//! terminal — et les métadonnées de débogage à jour. La VM qui reprend doit avoir le même code de
//! départ et la même taille de mémoire (le même programme compilé).

use super::Vm;
use std::time::{Duration, Instant};

const MAGIC: &[u8; 8] = b"VMSNAP1\0";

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

impl Vm {
    /// Instantané de cette VM, entre deux tranches (une attente en cours est gardée : la copie
    /// reprend là où elle attend).
    pub fn snapshot(&self) -> Result<Vec<u8>, String> {
        // mémoire écrite : sous le sommet de la pile (comme une copie, `VM_SPAWN from=`) ; pas de
        // somme : l'instantané passe d'un module à l'autre en mémoire
        let image = crate::image::encode_with(&self.mem, self.sp * 8, &[], &[0; 32], &self.image_state(), false)?;
        let mut out = MAGIC.to_vec();
        for v in [
            self.sp,
            self.fp,
            self.ip,
            u64::from(self.if_flag),
            self.pending,
            self.quantum_left - (self.armed - self.countdown),
            self.instructions(),
            u64::from(self.deny_spawn),
            u64::from(self.deny_native),
            u64::from(self.term_size.0),
            u64::from(self.term_size.1),
            u64::from(self.virtual_clock),
            self.clock_us(),
        ] {
            put_u64(&mut out, v);
        }
        put_u64(&mut out, self.irq_fps.len() as u64);
        for &f in &self.irq_fps {
            put_u64(&mut out, f);
        }
        put_bytes(&mut out, &image);
        put_bytes(&mut out, &self.current_debug_info());
        // VM neuve (`VM_SPAWN fresh`) : ses éléments de démarrage ; attente des messages du parent
        put_u64(&mut out, u64::from(self.fresh) | u64::from(self.watch_inbox) << 1);
        put_u64(&mut out, self.boot.len() as u64);
        for item in &self.boot {
            put_bytes(&mut out, item);
        }
        // attente en cours (son argument déjà dépilé) : 0 aucune, 1 `Idle` (échéance + 1 ou 0,
        // entrée surveillée), 2 `ReadKey`
        let (kind, deadline, watch) = match self.park {
            None => (0, 0, false),
            Some(super::Park::Idle { deadline, watch_input }) => (1, deadline.map_or(0, |d| d + 1), watch_input),
            Some(super::Park::ReadKey) => (2, 0, false),
        };
        for v in [kind, deadline, u64::from(watch)] {
            put_u64(&mut out, v);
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
            put_u64(&mut out, v);
        }
        Ok(out)
    }

    /// Reprend un instantané (`snapshot`) dans cette VM, neuve et du même programme : elle
    /// continue exactement là où était la VM d'origine.
    pub fn restore_snapshot(&mut self, data: &[u8]) -> Result<(), String> {
        let Some(rest) = data.strip_prefix(MAGIC) else {
            return Err("pas un instantané de VM".into());
        };
        let mut r = Reader(rest);
        let mut w = [0u64; 13];
        for x in &mut w {
            *x = r.u64()?;
        }
        let nirq = usize::try_from(r.u64()?).map_err(|_| "instantané invalide")?;
        let mut irq = Vec::new();
        for _ in 0..nirq.min(1 << 16) {
            irq.push(r.u64()?);
        }
        let image = r.bytes()?;
        let debug = r.bytes()?;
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
        if hidden > w[6] {
            return Err("instantané invalide".into());
        }
        let (end, state, segs) = crate::image::decode_with(image, &[0; 32], false)?;
        if end > self.mem.len() as u64 * 8 {
            return Err("instantané d'une mémoire plus grande".into());
        }
        self.restore_code(&state)?;
        crate::image::restore(&mut self.mem, 0, &segs)?;
        self.handlers = state.handlers;
        self.handled = state.handled;
        self.irq_key = state.irq_key;
        self.quantum = state.quantum;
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
        ] = w;
        self.sp = sp;
        self.fp = fp;
        self.ip = ip;
        self.pending = pending;
        self.quantum_left = qleft;
        self.retired = retired;
        self.armed = 0;
        self.countdown = 0;
        self.billed = billed;
        self.hidden = hidden;
        self.hide_from = None;
        self.irq_fps = irq;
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
        if !debug.is_empty() {
            self.debug_info = std::sync::Arc::new(debug.to_vec());
            self.jit_flush();
        }
        self.fresh = flags & 1 != 0;
        self.watch_inbox = flags & 2 != 0;
        self.boot = boot;
        self.park = park;
        self.replica = replica.map(|(t, _)| t);
        self.replica_raised = replica.is_some_and(|(_, raised)| raised);
        self.replica_rng = rng;
        self.set_if(if_flag != 0);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use crate::lang::{CompileOptions, compile_named};

    /// Une VM arrêtée au milieu d'un programme (pile, cadres, tas, sorties en cours) puis reprise
    /// ailleurs finit exactement comme celle qui a continué.
    #[test]
    fn a_snapshot_resumes_exactly_where_the_vm_was() {
        let src = "(define (fib n) (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))
                   (let ((v (malloc 64)) (i 0))
                     (while (< i 8) (store (+ v (* 8 i)) (fib (+ i 10))) (set! i (+ i 1)))
                     (set! i 0)
                     (while (< i 8) (print (load (+ v (* 8 i)))) (set! i (+ i 1))))";
        let c = compile_named(&[("t", src)], &CompileOptions::default()).unwrap();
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
        let c = compile_named(&[("t", "(print 1) (print (idle 5000)) (print 3)")], &CompileOptions::default()).unwrap();
        let mut a = c.vm(1 << 12).unwrap();
        assert_eq!(a.run_slice(1_000_000).unwrap(), crate::vm::Status::Parked);
        let snap = a.snapshot().unwrap();
        let mut b = c.vm(1 << 12).unwrap();
        b.restore_snapshot(&snap).unwrap();
        b.run().unwrap();
        assert_eq!(b.log(), &[crate::vm::Out::Int(0), crate::vm::Out::Int(3)]);
    }
}
