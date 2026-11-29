//! L'interpréteur sur un programme quelconque : l'entrée est une suite d'instructions encodées
//! (24 octets chacune ; une instruction inconnue devient `Nop`), suivie de `Halt`, exécutée dans une
//! petite mémoire avec un budget ; une erreur de la VM est normale, une panique Rust non (pile,
//! mémoire, sauts, appels, interruptions, ops Sys : code ajouté ou remplacé, introspection…).
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::instr::Instr;
use vm::vm::{Status, Vm};

fuzz_target!(|data: &[u8]| {
    let mut code: Vec<Instr> = data
        .chunks_exact(24)
        .map(|c| {
            let w = |k: usize| u64::from_le_bytes(c[8 * k..8 * k + 8].try_into().unwrap());
            Instr::decode([w(0), w(1), w(2)]).unwrap_or(Instr::Nop)
        })
        .collect();
    code.push(Instr::Halt);
    let Ok(mut vm) = Vm::with_memory(code, 512) else { return };
    vm.set_virtual_clock();
    for _ in 0..20 {
        match vm.run_slice(5_000) {
            Ok(Status::Yielded) => {}
            _ => return,
        }
    }
});
