//! Le compilateur Lisp sur un source quelconque : jamais de panique ; un programme compilé tourne
//! dans une petite mémoire avec un budget et échoue proprement.
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::vm::Status;

fuzz_target!(|data: &[u8]| {
    let Ok(src) = std::str::from_utf8(data) else { return };
    let Ok(c) = vm::lang::compile_with(src, &vm::lang::CompileOptions { heap_cells: 4096, prelude: false, spare_globals: 0 }) else { return };
    let Ok(mut vm) = c.vm(1 << 10) else { return };
    for _ in 0..20 {
        match vm.run_slice(5_000) {
            Ok(Status::Yielded) => {}
            _ => return,
        }
    }
});
