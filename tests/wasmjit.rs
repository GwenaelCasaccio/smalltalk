//! JIT qui produit du WASM (src/vm/wasmjit.rs, plan WASM étape 3) : l'interpréteur est l'oracle.
//! Chaque programme de `tests/lang` tourne sans JIT puis avec (seuils 1 et 3 : presque tout est
//! compilé) ; sorties, erreur, compte d'instructions, `sp` et `ip` doivent être identiques.
//! Seulement sous wasm32 (Node : `wasm/wasi-run.mjs` fournit l'import `vmjit`).
#![cfg(all(target_family = "wasm", not(feature = "native")))]

use std::fs;
use std::path::Path;
use vm::lang::{CompileOptions, compile_named};

#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn run(name: &str, src: &str, jit: Option<u32>) -> (Run, Option<vm::vm::jit::JitStats>) {
    let compiled = compile_named(&[(name, src)], &CompileOptions::default()).unwrap_or_else(|e| panic!("{name}: {e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    match jit {
        Some(t) => {
            m.set_jit_options(true, t, false);
        }
        None => {
            m.set_jit(false);
        }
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
fn the_wasm_jit_runs_every_lisp_program_exactly_like_the_interpreter() {
    let (mut regions, mut instrs, mut calls) = (0, 0, 0);
    for (name, src) in lang_programs() {
        if compile_named(&[(&name, &src)], &CompileOptions::default()).is_err() {
            continue;
        }
        let (interp, _) = run(&name, &src, None);
        for t in [1, 3] {
            let (jit, stats) = run(&name, &src, Some(t));
            assert_eq!(interp, jit, "{name} (seuil {t})");
            let s = stats.unwrap();
            assert_eq!(s.failed, 0, "{name} : région refusée par l'hôte");
            regions += s.regions;
            instrs += s.compiled_instructions;
            calls += s.native_calls;
        }
    }
    eprintln!("régions {regions}, instructions compilées {instrs}, appels du code produit {calls}");
    assert!(
        regions > 50 && calls > 1000,
        "le code produit a peu servi : {regions} régions, {calls} appels"
    );
}
