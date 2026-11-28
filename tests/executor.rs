//! Tranches rendues et exécuteur « green » (plan des conteneurs en VM, étape 1) : une exécution
//! découpée en tranches (`Vm::run_slice`), interprétée ou sous le JIT, est exactement celle de
//! `Vm::run` (sorties, erreur, compte d'instructions, `sp`, `ip`) ; une attente gare la VM sans
//! bloquer le fil ; plusieurs VM partagent un fil (`executor::run_green`).

use std::fs;
use std::path::Path;
use std::time::{Duration, Instant};
use vm::executor::run_green;
use vm::lang::{CompileOptions, compile_named};
use vm::{Status, Vm};

#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn machine(name: &str, src: &str, jit: bool) -> Vm {
    let compiled = compile_named(&[(name, src)], &CompileOptions::default()).unwrap_or_else(|e| panic!("{name}: {e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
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
fn exec(name: &str, src: &str, jit: bool, budget: Option<u64>) -> Run {
    let mut m = machine(name, src, jit);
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

fn lang_programs() -> Vec<(String, String)> {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/lang");
    let mut v: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .collect();
    v.sort();
    v.into_iter()
        .map(|p| {
            (
                p.file_name().unwrap().to_string_lossy().into_owned(),
                fs::read_to_string(&p).unwrap(),
            )
        })
        .filter(|(n, s)| compile_named(&[(n.as_str(), s.as_str())], &CompileOptions::default()).is_ok())
        .collect()
}

#[test]
fn a_run_cut_into_slices_is_the_same_run() {
    let mut checked = 0;
    for (name, src) in lang_programs() {
        let reference = exec(&name, &src, false, None);
        for budget in [3, 997] {
            assert_eq!(
                reference,
                exec(&name, &src, false, Some(budget)),
                "{name} (interprété, tranches de {budget})"
            );
            assert_eq!(
                reference,
                exec(&name, &src, true, Some(budget)),
                "{name} (JIT, tranches de {budget})"
            );
        }
        checked += 1;
    }
    assert!(checked >= 20, "{checked} programmes");
}

#[test]
fn slices_keep_time_slices_and_interrupts_exact() {
    // le handler du vecteur TICK compte les tranches de la VM : une tranche de l'exécuteur
    // (autre chose) ne doit ni en ajouter, ni en perdre, ni les décaler
    let src = "(define ticks 0)
(define (on-tick n) (set! ticks (+ ticks 1)))
(set-handler 30 on-tick)
(set-quantum 1000)
(sti)
(define s 0) (define i 0)
(while (< i 30000) (set! s (+ s (* ticks i))) (set! i (+ i 1)))
(cli)
(print s) (print ticks)";
    let reference = exec("ticks", src, false, None);
    for budget in [1, 2, 5, 13, 999, 1000, 1001] {
        assert_eq!(
            reference,
            exec("ticks", src, false, Some(budget)),
            "interprété, tranches de {budget}"
        );
        assert_eq!(reference, exec("ticks", src, true, Some(budget)), "JIT, tranches de {budget}");
    }
}

#[test]
fn a_waiting_vm_is_parked_instead_of_blocking_the_thread() {
    for jit in [false, true] {
        let mut m = machine("wait", "(print 1) (print (idle 30000)) (print 7)", jit);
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
    let mut m = machine("wait", "(print (idle 20000)) (print 7)", false);
    assert_eq!(m.run_slice(1_000), Ok(Status::Parked));
    assert_eq!(m.run(), Ok(()));
    assert_eq!(m.output(), &[0, 7]);
}

#[test]
fn green_vms_share_a_thread_without_blocking_each_other() {
    // A attend 40 ms, B calcule peu : B finit pendant l'attente de A (horloges réelles des deux
    // VM, créées ensemble : la fin de B est avant celle de A)
    let mut a = machine("a", "(idle 40000) (print (clock))", true);
    let mut b = machine(
        "b",
        "(define s 0) (define i 0) (while (< i 20000) (set! s (+ s i)) (set! i (+ i 1))) (print s) (print (clock))",
        true,
    );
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
    let src = |k: u64| format!("(define s 0) (define i 0) (while (< i 5000) (set! s (+ s (* i {k}))) (set! i (+ i 1))) (print s)");
    let (sa, sb) = (src(3), src(5));
    let ra = exec("a", &sa, false, None);
    let rb = exec("b", &sb, false, None);
    for jit in [false, true] {
        let mut a = machine("a", &sa, jit);
        let mut b = machine("b", &sb, jit);
        let r = run_green(&mut [&mut a, &mut b], 777);
        assert_eq!(observe(&a, r[0].clone()), ra);
        assert_eq!(observe(&b, r[1].clone()), rb);
    }
}

#[cfg(feature = "native")]
#[test]
fn the_jit_really_yields_from_native_code() {
    let src = "(define (f x) (+ x 1)) (define s 0) (define i 0) (while (< i 200000) (set! s (f s)) (set! i (+ i 1))) (print s)";
    let mut m = machine("loop", src, true);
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
    assert_eq!(observe(&m, Ok(())), exec("loop", src, false, None));
}
