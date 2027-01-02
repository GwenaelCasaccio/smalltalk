//! Cost of the VM's memory-access checks (docs/journal/vm.md, "Memory-access checks"): small VM
//! programs dominated by `Load`/`Store`, locals and stack traffic, run by the interpreter or the
//! Cranelift JIT. Meant for `valgrind --tool=cachegrind` / `perf stat`: the cost of one iteration is
//! the difference of two run lengths. The builds without checks it was first used with (PR #757,
//! commit 298f6f67) were removed; see the journal.
//!
//! `cargo run --release --example memcheck -- WORKLOAD ITERATIONS [jit|interp]`
//! Workloads: `mem` (two array loads and one store per iteration), `stack` (locals, Dup, Pop),
//! `call` (a call and a return per iteration, arguments read by LoadLocal(-k)).
use vm::instr::Instr::{self, *};
use vm::vm::Vm;

const CELLS: usize = 1 << 16;
const MASK: u64 = 1023;
/// Byte address of the array: after the three locals of the main frame.
const ARRAY: u64 = 24;

fn mem(iters: u64) -> Vec<Instr> {
    let l = 2;
    let mut c = vec![Alloc(3), Alloc(MASK + 1)];
    assert_eq!(c.len(), l as usize);
    c.extend([
        // a[i & mask] := a[i & mask] xor sum; sum := that
        LoadLocal(0),
        Push(MASK),
        And,
        Push(3),
        Shl,
        Push(ARRAY),
        Add,
        Dup,
        Load,
        LoadLocal(1),
        Xor,
        Dup,
        StoreLocal(1),
        Store,
        // sum := sum xor a[(7 i) & mask]
        LoadLocal(0),
        Push(7),
        Mul,
        Push(MASK),
        And,
        Push(3),
        Shl,
        Push(ARRAY),
        Add,
        Load,
        LoadLocal(1),
        Xor,
        StoreLocal(1),
        // i := i + 1
        LoadLocal(0),
        Push(1),
        Add,
        Dup,
        StoreLocal(0),
        Push(iters),
        Lt,
        JmpIfTrue(l),
        Halt,
    ]);
    c
}

fn stack(iters: u64) -> Vec<Instr> {
    let l = 1;
    let mut c = vec![Alloc(4)];
    c.extend([
        LoadLocal(1),
        LoadLocal(2),
        Xor,
        Dup,
        Pop,
        StoreLocal(2),
        LoadLocal(3),
        Push(5),
        Add,
        Dup,
        Pop,
        StoreLocal(3),
        LoadLocal(0),
        Dup,
        StoreLocal(1),
        Push(1),
        Add,
        Dup,
        StoreLocal(0),
        Push(iters),
        Lt,
        JmpIfTrue(l),
        Halt,
    ]);
    c
}

fn call(iters: u64) -> Vec<Instr> {
    let l = 1;
    let f = 14;
    let c = vec![
        Alloc(1),
        LoadLocal(0),
        Dup,
        Call { addr: f, nargs: 2 },
        Pop,
        LoadLocal(0),
        Push(1),
        Add,
        Dup,
        StoreLocal(0),
        Push(iters),
        Lt,
        JmpIfTrue(l),
        Halt,
        // f: a b -> a xor b
        LoadLocal(-2),
        LoadLocal(-1),
        Xor,
        Ret(1),
    ];
    assert!(matches!(c[f as usize], LoadLocal(-2)));
    c
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let name = args.get(1).map_or("mem", String::as_str);
    let iters: u64 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1_000_000);
    let jit = args.get(3).is_some_and(|s| s == "jit");
    let code = match name {
        "mem" => mem(iters),
        "stack" => stack(iters),
        "call" => call(iters),
        _ => panic!("unknown workload {name}"),
    };
    let mut m = Vm::with_memory(code, CELLS).unwrap();
    if jit {
        assert!(m.set_jit_options(true, 1, false), "JIT unavailable");
    } else {
        m.set_jit_options(false, 1, false);
    }
    m.run().unwrap();
    println!(
        "{name} {iters} {} vm-instructions={} sp={}",
        if jit { "jit" } else { "interp" },
        m.instructions(),
        m.sp()
    );
}
