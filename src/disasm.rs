//! Désassembleur : `Display` pour `Instr` et listing annoté (symboles, cibles de saut).

use crate::sys::prelude::*;

use alloc::collections::{BTreeMap, BTreeSet};
use core::fmt::{self, Write};

use crate::instr::Instr;

impl fmt::Display for Instr {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        use Instr::*;
        match self {
            Nop => write!(f, "nop"),
            Halt => write!(f, "halt"),
            Push(v) => write!(f, "push {}", *v as i64),
            Pop => write!(f, "pop"),
            Dup => write!(f, "dup"),
            Print => write!(f, "print"),
            PutChar => write!(f, "putchar"),
            ReadKey => write!(f, "readkey"),
            Flush => write!(f, "flush"),
            TermSize => write!(f, "termsize"),
            Sti => write!(f, "sti"),
            Cli => write!(f, "cli"),
            SetHandler => write!(f, "set_handler"),
            Raise => write!(f, "raise"),
            SetIrqKey => write!(f, "set_irq_key"),
            SetQuantum => write!(f, "set_quantum"),
            Clock => write!(f, "clock"),
            Idle => write!(f, "idle"),
            IdleQuiet => write!(f, "idle_quiet"),
            InputReady => write!(f, "input_ready"),
            Sys => write!(f, "sys"),
            Trap(c) => write!(f, "trap {c}"),
            Add => write!(f, "add"),
            Sub => write!(f, "sub"),
            Mul => write!(f, "mul"),
            Div => write!(f, "div"),
            Mod => write!(f, "mod"),
            Neg => write!(f, "neg"),
            AddOvf => write!(f, "add_ovf"),
            SubOvf => write!(f, "sub_ovf"),
            MulOvf => write!(f, "mul_ovf"),
            And => write!(f, "and"),
            Or => write!(f, "or"),
            Xor => write!(f, "xor"),
            Not => write!(f, "not"),
            Shl => write!(f, "shl"),
            Shr => write!(f, "shr"),
            Shru => write!(f, "shru"),
            Eq => write!(f, "eq"),
            Neq => write!(f, "neq"),
            Gt => write!(f, "gt"),
            Gte => write!(f, "gte"),
            Lt => write!(f, "lt"),
            Lte => write!(f, "lte"),
            Jump(a) => write!(f, "jump {a}"),
            JmpIfTrue(a) => write!(f, "jmp_if_true {a}"),
            JmpIfFalse(a) => write!(f, "jmp_if_false {a}"),
            Alloc(n) => write!(f, "alloc {n}"),
            Free(n) => write!(f, "free {n}"),
            LoadLocal(k) => write!(f, "load_local {k}"),
            StoreLocal(k) => write!(f, "store_local {k}"),
            Load => write!(f, "load"),
            Store => write!(f, "store"),
            Load8 => write!(f, "load8"),
            Load16 => write!(f, "load16"),
            Load32 => write!(f, "load32"),
            Load8S => write!(f, "load8s"),
            Load16S => write!(f, "load16s"),
            Load32S => write!(f, "load32s"),
            Store8 => write!(f, "store8"),
            Store16 => write!(f, "store16"),
            Store32 => write!(f, "store32"),
            MemCopy => write!(f, "mem_copy"),
            MemFill => write!(f, "mem_fill"),
            MemCmp => write!(f, "mem_cmp"),
            StrLen => write!(f, "str_len"),
            MemFind => write!(f, "mem_find"),
            MemHash => write!(f, "mem_hash"),
            Cas => write!(f, "cas"),
            Xchg => write!(f, "xchg"),
            FetchAdd => write!(f, "fetch_add"),
            FetchAnd => write!(f, "fetch_and"),
            FetchOr => write!(f, "fetch_or"),
            FetchXor => write!(f, "fetch_xor"),
            Call { addr, nargs } => write!(f, "call {addr} {nargs}"),
            Ret(n) => write!(f, "ret {n}"),
            CallIndirect { nargs } => write!(f, "call_indirect {nargs}"),
            Fp => write!(f, "fp"),
            FAdd => write!(f, "fadd"),
            FSub => write!(f, "fsub"),
            FMul => write!(f, "fmul"),
            FDiv => write!(f, "fdiv"),
            FNeg => write!(f, "fneg"),
            FLt => write!(f, "flt"),
            FLte => write!(f, "flte"),
            FEq => write!(f, "feq"),
            IToF => write!(f, "itof"),
            FToI => write!(f, "ftoi"),
            FMath => write!(f, "fmath"),
            FBin => write!(f, "fbin"),
            FToText => write!(f, "ftotext"),
            TextToF => write!(f, "texttof"),
            JumpTable(n) => write!(f, "jump_table {n}"),
            IrqWanted => write!(f, "irq_wanted"),
        }
    }
}

/// Listing du code. `symbols` associe un nom à une adresse (début de fonction) ; les autres cibles
/// de saut reçoivent un label `L<adresse>`. Les cibles de `jump*` et `call` sont affichées par nom.
pub fn disasm(code: &[Instr], symbols: &[(String, u64)]) -> String {
    let names: BTreeMap<u64, &str> = symbols.iter().map(|(n, a)| (*a, n.as_str())).collect();
    let mut targets = BTreeSet::new();
    for i in code {
        if let Instr::Jump(a) | Instr::JmpIfTrue(a) | Instr::JmpIfFalse(a) = i {
            targets.insert(*a);
        }
    }
    let name = |a: u64| names.get(&a).map_or_else(|| format!("L{a:04}"), |n| n.to_string());

    let mut out = String::new();
    for (pc, i) in code.iter().enumerate() {
        let pc = pc as u64;
        if let Some(n) = names.get(&pc) {
            let _ = writeln!(out, "{n}:");
        } else if targets.contains(&pc) {
            let _ = writeln!(out, "L{pc:04}:");
        }
        let text = match i {
            Instr::Jump(a) => format!("jump {}", name(*a)),
            Instr::JmpIfTrue(a) => format!("jmp_if_true {}", name(*a)),
            Instr::JmpIfFalse(a) => format!("jmp_if_false {}", name(*a)),
            Instr::Call { addr, nargs } => format!("call {} {nargs}", name(*addr)),
            other => other.to_string(),
        };
        let _ = writeln!(out, "  {pc:04}  {text}");
    }
    out
}

/// `nom+décalage` de l'adresse `addr` d'après les symboles (le plus proche en dessous).
pub fn locate(symbols: &[(String, u64)], addr: u64) -> String {
    match symbols.iter().filter(|(_, a)| *a <= addr).max_by_key(|(_, a)| *a) {
        Some((n, a)) if *a == addr => n.clone(),
        Some((n, a)) => format!("{n}+{}", addr - a),
        None => format!("@{addr}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::asm::Asm;

    #[test]
    fn every_instruction_has_a_distinct_mnemonic() {
        use Instr::*;
        let all = [
            Nop,
            Halt,
            Push(1),
            Pop,
            Dup,
            Print,
            PutChar,
            ReadKey,
            Flush,
            TermSize,
            Sti,
            Cli,
            SetHandler,
            Raise,
            SetIrqKey,
            SetQuantum,
            Clock,
            Idle,
            IdleQuiet,
            InputReady,
            Sys,
            Trap(1),
            Add,
            Sub,
            Mul,
            Div,
            Mod,
            Neg,
            AddOvf,
            SubOvf,
            MulOvf,
            And,
            Or,
            Xor,
            Not,
            Shl,
            Shr,
            Shru,
            Eq,
            Neq,
            Gt,
            Gte,
            Lt,
            Lte,
            Jump(1),
            JmpIfTrue(1),
            JmpIfFalse(1),
            Alloc(1),
            Free(1),
            LoadLocal(1),
            StoreLocal(1),
            Load,
            Store,
            Load8,
            Load16,
            Load32,
            Load8S,
            Load16S,
            Load32S,
            Store8,
            Store16,
            Store32,
            MemCopy,
            MemFill,
            MemCmp,
            StrLen,
            MemFind,
            MemHash,
            Cas,
            Xchg,
            FetchAdd,
            FetchAnd,
            FetchOr,
            FetchXor,
            Call { addr: 1, nargs: 1 },
            Ret(1),
            CallIndirect { nargs: 1 },
            Fp,
        ];
        let mnemonics: BTreeSet<_> = all.iter().map(|i| i.to_string().split(' ').next().unwrap().to_string()).collect();
        assert_eq!(mnemonics.len(), all.len());
    }

    #[test]
    fn operands_are_shown() {
        assert_eq!(Instr::Push(u64::MAX).to_string(), "push -1");
        assert_eq!(Instr::LoadLocal(-2).to_string(), "load_local -2");
        assert_eq!(Instr::Call { addr: 7, nargs: 2 }.to_string(), "call 7 2");
        assert_eq!(Instr::Trap(9).to_string(), "trap 9");
    }

    #[test]
    fn listing_names_functions_and_jump_targets() {
        let (code, labels) = Asm::new()
            .push(1)
            .call("f", 1)
            .jmp_if_false("end")
            .label("loop")
            .jump("loop")
            .label("end")
            .halt()
            .label("f")
            .ret(1)
            .build_with_labels()
            .unwrap();
        let symbols = vec![("f".to_string(), labels["f"])];
        assert_eq!(
            disasm(&code, &symbols),
            "  0000  push 1\n  0001  call f 1\n  0002  jmp_if_false L0004\n\
             L0003:\n  0003  jump L0003\nL0004:\n  0004  halt\nf:\n  0005  ret 1\n"
        );
    }

    #[test]
    fn locate_finds_the_enclosing_symbol() {
        let s = vec![("main".to_string(), 0), ("f".to_string(), 10)];
        assert_eq!(locate(&s, 0), "main");
        assert_eq!(locate(&s, 4), "main+4");
        assert_eq!(locate(&s, 10), "f");
        assert_eq!(locate(&s, 15), "f+5");
        assert_eq!(locate(&[], 3), "@3");
    }
}
