use vm::Vm;
use vm::asm::Asm;

fn main() {
    // Démo : factorielle récursive de 10.
    let code = Asm::new()
        .push(10)
        .call("fact", 1)
        .print()
        .halt()
        .label("fact")
        .load_local(-1)
        .push(1)
        .lte()
        .jmp_if_false("rec")
        .push(1)
        .ret(1)
        .label("rec")
        .load_local(-1)
        .load_local(-1)
        .push(1)
        .sub()
        .call("fact", 1)
        .mul()
        .ret(1)
        .build()
        .expect("assembly failed");

    let mut vm = Vm::new(code).expect("memory allocation failed");
    if let Err(e) = vm.run() {
        eprintln!("vm error: {e}");
        std::process::exit(1);
    }
    for v in vm.output() {
        println!("{v}");
    }
}
