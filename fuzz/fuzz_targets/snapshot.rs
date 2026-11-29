//! Instantané d'une VM (`Vm::restore_snapshot`, reçu des Workers dans la page) : sur une VM d'un
//! petit programme Lisp, un instantané accepté laisse une VM qui tourne ou échoue proprement
//! (budget), jamais de panique.
#![no_main]
use libfuzzer_sys::fuzz_target;
use std::sync::OnceLock;
use vm::vm::Status;

/// le programme est compilé une fois (même code que les entrées de départ : tests/fuzz_seeds.rs)
fn program() -> &'static vm::lang::Compiled {
    static P: OnceLock<vm::lang::Compiled> = OnceLock::new();
    P.get_or_init(|| vm::lang::compile("(define (f x) (* x 2)) (define v (malloc 64)) (print (f 21)) (store v 7) (print (load v))").unwrap())
}

fuzz_target!(|data: &[u8]| {
    let Ok(mut vm) = program().vm(1 << 10) else { return };
    if vm.restore_snapshot(data).is_err() {
        return;
    }
    for _ in 0..20 {
        match vm.run_slice(5_000) {
            Ok(Status::Yielded) => {}
            _ => return,
        }
    }
});
