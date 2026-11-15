//! JIT des instructions de la VM (src/vm/jit.rs) : l'interpréteur est l'oracle. Chaque programme
//! tourne deux fois (interpréteur, puis JIT à seuil 1 : presque tout est compilé) ; sorties, erreur,
//! compte d'instructions, `sp`, `ip` et pile d'appels doivent être identiques.

use std::fs;
use std::path::Path;
use vm::lang::{CompileOptions, compile_named};

/// Résultat observable d'une exécution.
#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn run(name: &str, src: &str, jit: Option<u32>) -> (Run, Option<vm::vm::jit::JitStats>) {
    let opts = CompileOptions::default();
    let compiled = compile_named(&[(name, src)], &opts).unwrap_or_else(|e| panic!("{name}: {e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    if let Some(t) = jit {
        // compilation dans ce fil : le code natif sert dès le seuil (couverture déterministe)
        assert!(m.set_jit_options(true, t, false), "JIT indisponible");
    }
    let result = m.run().map_err(|e| format!("{e:?} at {}", m.ip()));
    let stats = m.jit_stats();
    (
        Run {
            log: m.log().to_vec(),
            result,
            instructions: m.instructions(),
            sp: m.sp(),
            ip: m.ip(),
        },
        stats,
    )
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
        .collect()
}

#[test]
fn the_jit_runs_every_lisp_program_exactly_like_the_interpreter() {
    let mut compiled = 0;
    let mut checked = 0;
    for (name, src) in lang_programs() {
        // programmes qui ne compilent pas (golden en erreur de compilation) : ignorés
        if compile_named(&[(&name, &src)], &CompileOptions::default()).is_err() {
            continue;
        }
        let (interp, _) = run(&name, &src, None);
        for t in [1, 3] {
            let (native, stats) = run(&name, &src, Some(t));
            assert_eq!(interp, native, "{name} (seuil {t})");
            compiled += stats.unwrap().regions;
        }
        checked += 1;
    }
    assert!(checked >= 20, "{checked} programmes");
    assert!(compiled > 50, "{compiled} régions compilées");
}

#[test]
fn the_jit_keeps_errors_and_instruction_counts_exact() {
    let cases = [
        (
            "overflow",
            "(define (f x) (* x x)) (define i 0) (while (< i 100) (print (f (+ 3037000400 i))) (set! i (+ i 1)))",
        ),
        (
            "div0",
            "(define (f x) (/ 100 x)) (define i 5) (while (>= i 0) (print (f i)) (set! i (- i 1)))",
        ),
        ("deep", "(define (f n) (if (= n 0) 0 (+ 1 (f (- n 1))))) (print (f 100000))"),
        (
            "loop",
            "(define s 0) (define i 0) (while (< i 100000) (set! s (+ s (mod i 7))) (set! i (+ i 1))) (print s)",
        ),
        (
            "memory",
            "(define p (malloc 64)) (define i 0) (while (< i 8) (store (+ p (* i 8)) (* i i)) (set! i (+ i 1))) (print (load (+ p 56))) (print (load u8 (+ p 9))) (store u16 (+ p 1) 65535) (print (load (+ p 0)))",
        ),
        (
            "shift",
            "(define (f n) (<< 1 n)) (define i 60) (while (< i 70) (print (f i)) (set! i (+ i 1)))",
        ),
        (
            "trap",
            "(define (f n) (assert (< n 50)) n) (define i 0) (while 1 (f i) (set! i (+ i 1)))",
        ),
        (
            "ovf",
            "(define (f a b) (+? a b -1)) (print (f 9223372036854775807 1)) (print (f 1 2))",
        ),
    ];
    for (name, src) in cases {
        let (interp, _) = run(name, src, None);
        let (native, stats) = run(name, src, Some(1));
        assert_eq!(interp, native, "{name}");
        assert!(stats.unwrap().regions > 0, "{name}: rien de compilé");
    }
}

#[test]
fn the_jit_respects_time_slices_and_interrupts() {
    // tranche de 1000 instructions : le handler compte les ticks ; le compte est le même
    let src = "(define ticks 0)
(define (on-tick n) (set! ticks (+ ticks 1)))
(set-handler 30 on-tick)
(set-quantum 1000)
(sti)
(define s 0) (define i 0)
(while (< i 50000) (set! s (+ s i)) (set! i (+ i 1)))
(cli)
(print s) (print ticks)";
    let (interp, _) = run("ticks", src, None);
    let (native, stats) = run("ticks", src, Some(1));
    assert_eq!(interp, native);
    assert!(stats.unwrap().regions > 0);
}
