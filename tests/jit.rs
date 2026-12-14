//! JIT des instructions de la VM (src/vm/jit.rs) : l'interpréteur est l'oracle. Chaque programme
//! tourne deux fois (interpréteur, puis JIT à seuil 1 : presque tout est compilé) ; sorties, erreur,
//! compte d'instructions, `sp`, `ip` et pile d'appels doivent être identiques.
#![cfg(feature = "native")]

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
    run_limit(name, src, jit, 2000)
}

/// `limit` : taille des régions (petite : beaucoup de sorties de région, juste après une
/// instruction faite par l'interpréteur, un appel, un saut…).
fn run_limit(name: &str, src: &str, jit: Option<u32>, limit: usize) -> (Run, Option<vm::vm::jit::JitStats>) {
    let opts = CompileOptions::default();
    let compiled = compile_named(&[(name, src)], &opts).unwrap_or_else(|e| panic!("{name}: {e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    if let Some(t) = jit {
        // compilation dans ce fil : le code natif sert dès le seuil (couverture déterministe)
        assert!(m.set_jit_options(true, t, false), "JIT indisponible");
        m.set_jit_region_limit(limit);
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
        // petites régions : sorties partout (après une instruction faite par l'interpréteur,
        // un appel natif, un saut hors de la région)
        for limit in [1, 2, 5, 13] {
            let (native, _) = run_limit(&name, &src, Some(1), limit);
            assert_eq!(interp, native, "{name} (régions de {limit})");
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
        // plus de 16 locaux : mise à zéro par une boucle (Alloc > 16)
        (
            "locals",
            "(define (f n) (let ((a 1) (b 2) (c 3) (d 4) (e 5) (g 6) (h 7) (i 8) (j 9) (k 10) (l 11) (m 12) (o 13) (p 14) (q 15) (r 16) (s 17) (t 18) (u 19) (v n)) (+ a (+ t (+ u v))))) (define x 0) (define i 0) (while (< i 50) (set! x (+ x (f i))) (set! i (+ i 1))) (print x)",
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
fn the_jit_preserves_state_when_branching_out_of_a_region() {
    use vm::instr::Instr::*;

    let cases = [
        ("saut", vec![Push(42), Jump(3), Halt, Print, Halt]),
        (
            "branche prise",
            vec![Push(42), Push(1), JmpIfTrue(5), Push(7), Jump(6), Push(9), Print, Print, Halt],
        ),
        (
            "branche non prise",
            vec![Push(42), Push(0), JmpIfTrue(5), Push(7), Jump(6), Push(9), Print, Print, Halt],
        ),
        ("branche en fin de code", vec![Push(42), Push(0), JmpIfTrue(0)]),
        ("aide en fin de code", vec![Push(42), Print]),
        // valeurs empilées gardées en registre (écritures de pile différées, #114) : accès mémoire
        // à une cellule pas encore écrite, locaux qui désignent une cellule empilée dans le bloc,
        // sortie par une garde avec des valeurs en registre
        (
            "lecture d'une cellule en registre",
            vec![Push(7), Fp, Push(8), Mul, Load, Print, Print, Halt],
        ),
        (
            "écriture dans une cellule en registre",
            vec![Push(7), Fp, Push(8), Mul, Push(9), Store, Print, Halt],
        ),
        ("local empilé dans le bloc", vec![Push(5), LoadLocal(0), Add, Print, Halt]),
        ("local écrit dans le bloc", vec![Push(5), Push(6), StoreLocal(0), Print, Halt]),
        (
            "garde avec valeurs en registre",
            vec![Push(1), Push(2), Push(i64::MAX as u64), Push(1), Add, Halt],
        ),
        // copies et remplissages courts : faits sans l'interpréteur (jit_bulk) ; longs (facturés) ou
        // invalides : par l'interpréteur, mêmes erreurs
        (
            "copie courte",
            vec![
                Push(10),
                Push(20),
                Push(30),
                Push(40),
                Push(24),
                Push(40),
                Push(16),
                MemCopy,
                Print,
                Print,
                Print,
                Print,
                Halt,
            ],
        ),
        (
            "copie courte hors de la pile",
            vec![Push(10), Push(8), Push(800), Push(8), MemCopy, Halt],
        ),
        (
            "copie longue",
            [vec![Push(5); 16], vec![Push(24), Push(88), Push(64), MemCopy, Print, Halt]].concat(),
        ),
        (
            "remplissage court",
            vec![
                Push(1),
                Push(2),
                Push(3),
                Push(24),
                Push(2),
                Push(9),
                MemFill,
                Print,
                Print,
                Print,
                Halt,
            ],
        ),
        ("remplissage hors de la pile", vec![Push(24), Push(5), Push(9), MemFill, Halt]),
        (
            "remplissage long",
            [vec![Push(5); 9], vec![Push(32), Push(8), Push(9), MemFill, Print, Print, Halt]].concat(),
        ),
    ];
    for (name, code) in cases {
        // L'appel rend l'entrée chaude avant sa première exécution.
        let code: Vec<_> = std::iter::once(Call { addr: 1, nargs: 0 })
            .chain(code.into_iter().map(|i| match i {
                Jump(t) => Jump(t + 1),
                JmpIfTrue(t) => JmpIfTrue(t + 1),
                i => i,
            }))
            .collect();
        let execute = |jit: bool, limit| {
            let mut m = vm::vm::Vm::with_memory(code.clone(), 64).unwrap();
            if jit {
                assert!(m.set_jit_options(true, 1, false), "JIT indisponible");
                m.set_jit_region_limit(limit);
            }
            let result = m.run().map_err(|e| format!("{e:?} at {}", m.ip()));
            let run = Run {
                log: m.log().to_vec(),
                result,
                instructions: m.instructions(),
                sp: m.sp(),
                ip: m.ip(),
            };
            (run, m.stack(), m.jit_stats())
        };
        let (interp, stack, _) = execute(false, 2000);
        for limit in [1, 2000] {
            let (native, native_stack, stats) = execute(true, limit);
            assert_eq!(interp, native, "{name} (régions de {limit})");
            assert_eq!(stack, native_stack, "{name} (régions de {limit})");
            assert!(stats.unwrap().regions > 0, "{name} : rien de compilé");
        }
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

#[test]
fn hot_code_redefined_at_run_time_is_recompiled() {
    // `sq` est chaude (compilée, peut-être inlinée dans `total`), puis redéfinie à chaud
    // (CODE_APPEND, CODE_PATCH : le code natif est jeté) : mêmes résultats que l'interpréteur
    let src = "(define (sq x) (* x x))
(define (total n) (let ((s 0) (i 0)) (while (< i n) (set! s (+ s (sq i))) (set! i (+ i 1))) s))
(print (total 3000))
(print (dbg-eval \"u1\" \"(define (sq x) (+ x 1)) 0\"))
(print (total 3000))
(print (dbg-eval \"u2\" \"(define (sq x) (- x)) (total 10)\"))";
    let opts = CompileOptions {
        spare_globals: 64,
        ..CompileOptions::default()
    };
    let run = |jit: bool| {
        let c = compile_named(&[("redef", src)], &opts).unwrap();
        let mut m = c.vm(1 << 16).unwrap();
        m.set_jit_options(jit, 1, false);
        let r = m.run().map_err(|e| format!("{e:?}"));
        (m.output().to_vec(), r, m.instructions(), m.jit_stats())
    };
    let (out_i, r_i, n_i, _) = run(false);
    let (out_j, r_j, n_j, stats) = run(true);
    assert_eq!((out_i.clone(), r_i, n_i), (out_j, r_j, n_j));
    assert_eq!(out_i, vec![8995500500, 0, 4501500, -45]);
    let stats = stats.unwrap();
    assert!(stats.flushes >= 2 && stats.regions > 0, "{stats:?}");
}

#[test]
fn the_jit_is_on_by_default_for_compiled_programs() {
    let c = compile_named(&[("p", "(print 1)")], &CompileOptions::default()).unwrap();
    let m = c.vm(1 << 10).unwrap();
    // VM_JIT=0 dans l'environnement le coupe (les tests sans JIT)
    assert_eq!(m.jit_enabled(), std::env::var("VM_JIT").map_or(true, |v| v != "0"));
}

#[test]
fn appended_code_is_shared_between_vms_at_different_addresses() {
    // même unité ajoutée à deux adresses (la seconde VM ajoute d'abord une autre unité) : ses
    // régions sont compilées relogeables, la seconde VM les reprend du cache ; résultats identiques
    // à l'interpréteur (journal, instructions)
    let unit =
        "(define (sq x) (* x x)) (define (run n) (let ((s 0) (i 0)) (while (< i n) (set! s (+ s (sq i))) (set! i (+ i 1))) s)) (run 20000)";
    let prog = |pad: bool| {
        format!(
            "{}(print (dbg-eval \"u\" \"{}\"))",
            if pad {
                "(print (dbg-eval \"pad\" \"(define (pad x) (+ x 1)) (pad 41)\"))\n"
            } else {
                ""
            },
            unit
        )
    };
    let run = |src: &str, jit: bool| {
        let c = compile_named(&[("reloc", src)], &CompileOptions::default()).unwrap();
        let mut m = c.vm(1 << 16).unwrap();
        m.set_jit_options(jit, 1, false);
        let r = m.run().map_err(|e| format!("{e:?}"));
        (m.log().to_vec(), r, m.instructions(), m.jit_stats())
    };
    // une région de l'unité nouvelle pour le cache (le cache est commun au processus de test)
    let (l1, r1, n1, _) = run(&prog(false), false);
    let (l2, r2, n2, s2) = run(&prog(false), true);
    assert_eq!((l1, r1, n1), (l2, r2, n2));
    assert!(s2.unwrap().regions > 0);
    let (l3, r3, n3, _) = run(&prog(true), false);
    let (l4, r4, n4, s4) = run(&prog(true), true);
    assert_eq!((l3, r3, n3), (l4, r4, n4));
    assert!(s4.unwrap().relocated > 0, "aucune région de l'unité reprise du cache");
}

/// Racines des régions : l'entrée du programme et celle de chaque fonction (le JIT en forme
/// d'autres, depuis des sauts arrière et des retours d'appel : mêmes instructions, découpées
/// autrement).
fn region_roots(compiled: &vm::lang::Compiled) -> Vec<u64> {
    let mut r: Vec<u64> = compiled.debug.functions.iter().map(|f| f.entry).collect();
    r.push(0);
    r.sort();
    r.dedup();
    r
}

/// Portabilité (étape 6 du JIT) : chaque région de chaque programme de tests/lang est traduite et
/// compilée en code machine aarch64 (macOS arm64, Linux aarch64) et x86_64, sans être exécutée :
/// une instruction d'IR qu'un backend ne sait pas abaisser, ou une IR invalide (vérificateur actif),
/// échoue ici, sur n'importe quelle machine. L'exécution sur aarch64 est vérifiée par la CI.
#[test]
fn every_region_compiles_for_aarch64_and_x86_64() {
    let mut total = 0;
    for (name, src) in lang_programs() {
        // programmes en erreur de compilation (golden .err) : rien à compiler
        let Ok(compiled) = compile_named(&[(&name, &src)], &CompileOptions::default()) else {
            continue;
        };
        let roots = region_roots(&compiled);
        let m = compiled.vm(1 << 16).unwrap();
        let code = m.code().to_vec();
        for isa in ["aarch64", "x86_64"] {
            let n = vm::vm::jit::cross_compile(&code, &roots, isa).unwrap_or_else(|e| panic!("{name} : {e}"));
            assert!(n > 0, "{name} : aucune région pour {isa}");
            total += n;
        }
    }
    assert!(total > 100, "{total}");
    // une ISA que cette compilation de Cranelift ne contient pas est refusée (pas de faux succès)
    assert!(vm::vm::jit::cross_compile(&[vm::instr::Instr::Halt], &[0], "riscv64").is_err());
}

/// Même chose pour le runtime Smalltalk entier (st/*.lisp : interpréteur, GC, primitives, JIT des
/// méthodes) depuis l'entrée de chaque fonction : le code que le JIT compile le plus.
#[test]
fn the_smalltalk_runtime_compiles_for_aarch64() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("st");
    let mut files: Vec<_> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .collect();
    files.sort();
    let srcs: Vec<(String, String)> = files
        .iter()
        .map(|p| {
            (
                format!("st/{}", p.file_name().unwrap().to_string_lossy()),
                fs::read_to_string(p).unwrap(),
            )
        })
        .collect();
    let mut named: Vec<(&str, &str)> = srcs.iter().map(|(a, b)| (a.as_str(), b.as_str())).collect();
    named.extend(vm::lang::LISP_COMPILER);
    named.push(("main", "0"));
    let compiled = compile_named(&named, &CompileOptions::default()).unwrap_or_else(|e| panic!("runtime : {e}"));
    let roots = region_roots(&compiled);
    let m = compiled.vm(1 << 16).unwrap();
    let code = m.code().to_vec();
    let n = vm::vm::jit::cross_compile(&code, &roots, "aarch64").unwrap_or_else(|e| panic!("runtime : {e}"));
    assert!(n > 500, "{n}");
}
