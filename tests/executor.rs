//! Tranches rendues et exécuteur « green » (plan des conteneurs en VM, étape 1) : une exécution
//! découpée en tranches (`Vm::run_slice`), interprétée ou sous le JIT, est exactement celle de
//! `Vm::run` (sorties, erreur, compte d'instructions, `sp`, `ip`) ; une attente gare la VM sans
//! bloquer le fil ; plusieurs VM partagent un fil (`executor::run_green`). Programmes : ceux de la
//! VM en Smalltalk système (`tests/vm`, épique #299, étape 10i-3b).

mod vmprog;

use std::time::{Duration, Instant};
use vm::executor::run_green;
use vm::{Status, Vm};

#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn machine(name: &str, jit: bool) -> Vm {
    machine_with(name, jit, Vec::new())
}

/// `items` : éléments de démarrage.
fn machine_with(name: &str, jit: bool, items: Vec<Vec<u8>>) -> Vm {
    let mut m = vmprog::program(name).vm(1 << 16).unwrap();
    m.set_boot_items(items);
    // compilation dans ce fil, seuil 1 : presque tout tourne en natif (couverture déterministe)
    m.set_jit_options(jit, 1, false);
    m
}

fn observe(m: &Vm, result: Result<(), vm::VmError>) -> Run {
    Run {
        log: m.log().to_vec(),
        result: result.map_err(|e| format!("{e:?} at {}", m.ip())),
        instructions: m.instructions(),
        sp: m.sp(),
        ip: m.ip(),
    }
}

/// `None` : `run` ; sinon tranches de `budget` instructions jusqu'à la fin.
fn exec(name: &str, jit: bool, budget: Option<u64>) -> Run {
    exec_with(name, jit, budget, Vec::new())
}

fn exec_with(name: &str, jit: bool, budget: Option<u64>, items: Vec<Vec<u8>>) -> Run {
    let mut m = machine_with(name, jit, items);
    let r = match budget {
        None => m.run(),
        Some(b) => loop {
            match m.run_slice(b) {
                Ok(Status::Halted) => break Ok(()),
                Ok(_) => {}
                Err(e) => break Err(e),
            }
        },
    };
    observe(&m, r)
}

#[test]
fn a_run_cut_into_slices_is_the_same_run() {
    let mut checked = 0;
    for name in vmprog::alone() {
        let reference = exec(&name, false, None);
        for budget in [3, 997] {
            assert_eq!(
                reference,
                exec(&name, false, Some(budget)),
                "{name} (interprété, tranches de {budget})"
            );
            assert_eq!(reference, exec(&name, true, Some(budget)), "{name} (JIT, tranches de {budget})");
        }
        checked += 1;
    }
    assert!(checked >= 20, "{checked} programmes");
}

#[test]
fn slices_keep_time_slices_and_interrupts_exact() {
    // le handler du vecteur TICK compte les tranches de la VM : une tranche de l'exécuteur
    // (autre chose) ne doit ni en ajouter, ni en perdre, ni les décaler
    let reference = exec("exec_ticks", false, None);
    for budget in [1, 2, 5, 13, 999, 1000, 1001] {
        assert_eq!(
            reference,
            exec("exec_ticks", false, Some(budget)),
            "interprété, tranches de {budget}"
        );
        assert_eq!(reference, exec("exec_ticks", true, Some(budget)), "JIT, tranches de {budget}");
    }
}

#[test]
fn a_waiting_vm_is_parked_instead_of_blocking_the_thread() {
    for jit in [false, true] {
        let mut m = machine("exec_wait", jit);
        let t = Instant::now();
        assert_eq!(m.run_slice(1_000_000), Ok(Status::Parked));
        assert!(t.elapsed() < Duration::from_millis(25), "la tranche a attendu : {:?}", t.elapsed());
        assert!(m.is_parked());
        assert!(m.park_timeout().is_some_and(|d| d <= Duration::from_millis(30)));
        let r = loop {
            match m.run_slice(1_000_000) {
                Ok(Status::Halted) => break Ok(()),
                Ok(Status::Parked) => m.wait_parked(m.park_timeout()),
                Ok(_) => {}
                Err(e) => break Err(e),
            }
        };
        assert_eq!(r, Ok(()));
        assert!(t.elapsed() >= Duration::from_millis(30));
        assert_eq!(m.output(), &[1, 0, 7]);
    }
}

#[test]
fn a_parked_wait_can_be_finished_by_run() {
    let mut m = machine("exec_wait", false);
    assert_eq!(m.run_slice(1_000), Ok(Status::Parked));
    assert_eq!(m.run(), Ok(()));
    assert_eq!(m.output(), &[1, 0, 7]);
}

#[test]
fn green_vms_share_a_thread_without_blocking_each_other() {
    // A attend 40 ms, B calcule peu : B finit pendant l'attente de A (horloges réelles des deux
    // VM, créées ensemble : la fin de B est avant celle de A)
    let mut a = machine("exec_sleeper", true);
    let mut b = machine("exec_summer", true);
    let r = run_green(&mut [&mut a, &mut b], 1000);
    assert_eq!(r, vec![Ok(()), Ok(())]);
    assert_eq!(b.output()[0], 199_990_000);
    let (a_end, b_end) = (a.output()[0], b.output()[1]);
    assert!(a_end >= 40_000, "{a_end}");
    assert!(b_end < a_end, "B a attendu A : fin de B {b_end} µs, de A {a_end} µs");
}

#[test]
fn green_vms_interleave_deterministically() {
    // deux calculs par tranches : mêmes résultats et mêmes comptes que chacun seul
    let k = |v: &str| vec![v.as_bytes().to_vec()];
    let ra = exec_with("exec_scaled", false, None, k("3"));
    let rb = exec_with("exec_scaled", false, None, k("5"));
    assert_eq!(ra.log, vec![vm::vm::Out::Int(37492500)]);
    for jit in [false, true] {
        let mut a = machine_with("exec_scaled", jit, k("3"));
        let mut b = machine_with("exec_scaled", jit, k("5"));
        let r = run_green(&mut [&mut a, &mut b], 777);
        assert_eq!(observe(&a, r[0].clone()), ra);
        assert_eq!(observe(&b, r[1].clone()), rb);
    }
}

#[cfg(feature = "native")]
#[test]
fn the_jit_really_yields_from_native_code() {
    let mut m = machine("exec_loop", true);
    let mut yields = 0;
    loop {
        match m.run_slice(10_000) {
            Ok(Status::Halted) => break,
            Ok(Status::Yielded) => yields += 1,
            r => panic!("{r:?}"),
        }
    }
    let stats = m.jit_stats().unwrap();
    assert!(stats.regions > 0 && stats.native_calls > 0, "{stats:?}");
    assert!(yields >= 100, "{yields} tranches");
    assert_eq!(m.output(), &[200000]);
    assert_eq!(observe(&m, Ok(())), exec("exec_loop", false, None));
}
