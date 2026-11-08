use vm::asm::Asm;
use vm::{Vm, VmError};

fn run(asm: Asm) -> Vm {
    let mut vm = Vm::with_memory(asm.build().unwrap(), 4096).unwrap();
    vm.run().unwrap();
    vm
}

fn run_err(asm: Asm) -> VmError {
    Vm::with_memory(asm.build().unwrap(), 4096)
        .unwrap()
        .run()
        .unwrap_err()
}

fn factorial_program(n: i64) -> Asm {
    Asm::new()
        .push(n)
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
}

#[test]
fn factorial() {
    for (n, expected) in [(0, 1), (1, 1), (5, 120), (10, 3_628_800), (20, 2_432_902_008_176_640_000)] {
        let vm = run(factorial_program(n));
        assert_eq!(vm.output(), &[expected], "{n}!");
        assert_eq!(vm.sp(), 0);
    }
}

#[test]
fn factorial_21_overflows() {
    assert_eq!(run_err(factorial_program(21)), VmError::Overflow);
}

#[test]
fn recursive_fibonacci() {
    let prog = |n| {
        Asm::new()
            .push(n)
            .call("fib", 1)
            .print()
            .halt()
            .label("fib")
            .load_local(-1)
            .push(2)
            .lt()
            .jmp_if_false("rec")
            .load_local(-1)
            .ret(1)
            .label("rec")
            .load_local(-1)
            .push(1)
            .sub()
            .call("fib", 1)
            .load_local(-1)
            .push(2)
            .sub()
            .call("fib", 1)
            .add()
            .ret(1)
    };
    let expected = [0, 1, 1, 2, 3, 5, 8, 13, 21, 55];
    for (n, e) in [0, 1, 2, 3, 4, 5, 6, 7, 8, 10].into_iter().zip(expected) {
        assert_eq!(run(prog(n)).output(), &[e], "fib({n})");
    }
}

#[test]
fn iterative_sum_with_locals() {
    let vm = run(
        Asm::new()
            .alloc(2) // i, sum
            .push(100)
            .store_local(0)
            .label("loop")
            .load_local(0)
            .jmp_if_false("done")
            .load_local(1)
            .load_local(0)
            .add()
            .store_local(1)
            .load_local(0)
            .push(1)
            .sub()
            .store_local(0)
            .jump("loop")
            .label("done")
            .load_local(1)
            .print()
            .free(2)
            .halt(),
    );
    assert_eq!(vm.output(), &[5050]);
    assert_eq!(vm.sp(), 0);
}

#[test]
fn overflow_detection_with_special_instructions() {
    // multiplie i64::MAX par 2 et affiche le flag puis le résultat wrapping
    let vm = run(
        Asm::new()
            .push(i64::MAX)
            .push(2)
            .mul_ovf()
            .print() // flag
            .print() // résultat
            .halt(),
    );
    assert_eq!(vm.output(), &[1, -2]);
}

#[test]
fn checked_addition_with_carry_branching() {
    // si add_ovf signale un overflow, affiche -1, sinon le résultat
    let prog = |a, b| {
        Asm::new()
            .push(a)
            .push(b)
            .add_ovf()
            .jmp_if_true("ovf")
            .print()
            .halt()
            .label("ovf")
            .pop()
            .push(-1)
            .print()
            .halt()
    };
    assert_eq!(run(prog(1, 2)).output(), &[3]);
    assert_eq!(run(prog(i64::MAX, 1)).output(), &[-1]);
}

#[test]
fn heap_like_array_through_indirect_access() {
    // remplit 5 cellules avec i*i puis affiche la somme via load
    let vm = run(
        Asm::new()
            .alloc(5)
            .alloc(1) // i en local 5
            .label("fill")
            .load_local(5)
            .push(5)
            .lt()
            .jmp_if_false("sum")
            .load_local(5) // adresse en octets
            .push(8)
            .mul()
            .load_local(5)
            .load_local(5)
            .mul() // valeur
            .store()
            .load_local(5)
            .push(1)
            .add()
            .store_local(5)
            .jump("fill")
            .label("sum")
            .push(0)
            .store_local(5)
            .alloc(1) // acc en local 6
            .label("acc")
            .load_local(5)
            .push(5)
            .lt()
            .jmp_if_false("end")
            .load_local(6)
            .load_local(5)
            .push(8)
            .mul()
            .load()
            .add()
            .store_local(6)
            .load_local(5)
            .push(1)
            .add()
            .store_local(5)
            .jump("acc")
            .label("end")
            .load_local(6)
            .print()
            .halt(),
    );
    assert_eq!(vm.output(), &[1 + 4 + 9 + 16]);
}

#[test]
fn division_by_zero_in_program() {
    assert_eq!(run_err(Asm::new().push(1).push(0).div().halt()), VmError::DivByZero);
}

#[test]
fn missing_halt_is_reported() {
    assert_eq!(run_err(Asm::new().push(1)), VmError::IpOutOfRange(1));
}

#[test]
fn deep_recursion_hits_stack_overflow() {
    let asm = Asm::new().call("f", 0).label("f").call("f", 0);
    assert_eq!(run_err(asm), VmError::StackOverflow);
}

#[test]
fn runs_with_default_gigabyte_memory() {
    let code = Asm::new().push(1).push(2).add().print().halt().build().unwrap();
    let mut vm = Vm::new(code).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.output(), &[3]);
}
