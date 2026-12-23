//! JIT qui produit du WASM (src/vm/wasmjit.rs, plan WASM étape 3) : l'interpréteur est l'oracle.
//! Chaque programme de la VM (`tests/vm`, en Smalltalk système) tourne sans JIT puis avec (seuils 1 et 3 : presque tout est
//! compilé) ; sorties, erreur, compte d'instructions, `sp` et `ip` doivent être identiques.
//! Seulement sous wasm32 (Node : `wasm/wasi-run.mjs` fournit l'import `vmjit`).
#![cfg(all(target_family = "wasm", not(feature = "native")))]

mod vmprog;

use vm::lang::Compiled;

#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn run(compiled: &Compiled, jit: Option<u32>) -> (Run, Option<vm::vm::jit::JitStats>) {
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

#[test]
fn the_wasm_jit_runs_every_vm_program_exactly_like_the_interpreter() {
    let (mut regions, mut instrs, mut calls) = (0, 0, 0);
    for name in vmprog::names().into_iter().filter(|n| !vmprog::WITH_ITEMS.contains(&n.as_str())) {
        let c = vmprog::program(&name);
        let (interp, _) = run(&c, None);
        for t in [1, 3] {
            let (jit, stats) = run(&c, Some(t));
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
