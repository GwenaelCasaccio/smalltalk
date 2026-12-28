//! Instantané d'une VM (`Vm::restore_snapshot`, reçu des Workers dans la page ; en delta,
//! `Vm::apply_delta`, reçu d'un autre participant d'une session répliquée, sur une VM neuve du même
//! programme pour base) : sur une VM d'un petit programme, un instantané accepté laisse une VM
//! qui tourne ou échoue proprement (budget), jamais de panique.
#![no_main]
use libfuzzer_sys::fuzz_target;
use std::sync::OnceLock;
use vm::vm::Status;

/// le programme est lié une fois (celui des entrées de départ : `tests/vm/seed_image`, tests/fuzz_seeds.rs)
fn program() -> &'static vm::lang::Compiled {
    static P: OnceLock<vm::lang::Compiled> = OnceLock::new();
    P.get_or_init(|| {
        let obj = include_str!("../../tests/vm/seed_image.sysobj");
        vm::lang::link::program(obj, &vm::lang::CompileOptions::default()).unwrap()
    })
}

fuzz_target!(|data: &[u8]| {
    let Ok(mut vm) = program().vm(1 << 10) else { return };
    let accepted = match vm::vm::Vm::delta_base(data) {
        // la base : une VM neuve du programme (celle des entrées de départ en delta)
        Some(_) => match vm.base_fingerprint() {
            Ok(fp) => vm.apply_delta(data, &fp).is_ok(),
            Err(_) => false,
        },
        None => vm.restore_snapshot(data).is_ok(),
    };
    if !accepted {
        return;
    }
    for _ in 0..20 {
        match vm.run_slice(5_000) {
            Ok(Status::Yielded) => {}
            _ => return,
        }
    }
});
