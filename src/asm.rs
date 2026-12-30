use crate::sys::HashMap;
use crate::sys::prelude::*;
use core::fmt;

use crate::instr::Instr;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AsmError {
    UndefinedLabel(String),
    DuplicateLabel(String),
}

impl fmt::Display for AsmError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            AsmError::UndefinedLabel(l) => write!(f, "undefined label `{l}`"),
            AsmError::DuplicateLabel(l) => write!(f, "duplicate label `{l}`"),
        }
    }
}

impl core::error::Error for AsmError {}

enum Item {
    Raw(Instr),
    PushLabel(String),
    Jump(String),
    JmpIfTrue(String),
    JmpIfFalse(String),
    Call(String, u64),
}

/// Assembleur programmatique : les sauts et appels référencent des labels résolus par `build`.
///
/// ```
/// use vm::{asm::Asm, Vm};
/// let code = Asm::new().push(2).push(3).add().print().halt().build().unwrap();
/// let mut vm = Vm::with_memory(code, 16).unwrap();
/// vm.run().unwrap();
/// assert_eq!(vm.output(), &[5]);
/// ```
#[derive(Default)]
pub struct Asm {
    items: Vec<Item>,
    labels: HashMap<String, u64>,
    duplicate: Option<String>,
}

macro_rules! simple {
    ($($name:ident => $variant:ident),* $(,)?) => {
        $(pub fn $name(self) -> Self { self.emit(Instr::$variant) })*
    };
}

#[allow(clippy::should_implement_trait)] // noms de méthodes = mnémoniques (add, neg, not…)
impl Asm {
    pub fn new() -> Self {
        Self::default()
    }

    /// Définit un label sur la prochaine instruction émise.
    pub fn label(mut self, name: &str) -> Self {
        if self.labels.insert(name.to_string(), self.items.len() as u64).is_some() && self.duplicate.is_none() {
            self.duplicate = Some(name.to_string());
        }
        self
    }

    pub fn emit(mut self, instr: Instr) -> Self {
        self.items.push(Item::Raw(instr));
        self
    }

    pub fn push(self, v: i64) -> Self {
        self.emit(Instr::Push(v as u64))
    }

    pub fn push_u64(self, v: u64) -> Self {
        self.emit(Instr::Push(v))
    }

    pub fn trap(self, code: u64) -> Self {
        self.emit(Instr::Trap(code))
    }

    pub fn alloc(self, n: u64) -> Self {
        self.emit(Instr::Alloc(n))
    }

    pub fn free(self, n: u64) -> Self {
        self.emit(Instr::Free(n))
    }

    pub fn load_local(self, k: i64) -> Self {
        self.emit(Instr::LoadLocal(k))
    }

    pub fn store_local(self, k: i64) -> Self {
        self.emit(Instr::StoreLocal(k))
    }

    pub fn ret(self, nret: u64) -> Self {
        self.emit(Instr::Ret(nret))
    }

    /// Table de sauts : suivie de `n` instructions (d'habitude des `jump`), puis du cas par défaut.
    pub fn jump_table(self, n: u64) -> Self {
        self.emit(Instr::JumpTable(n))
    }

    pub fn call_indirect(self, nargs: u64) -> Self {
        self.emit(Instr::CallIndirect { nargs })
    }

    /// Empile l'adresse d'un label (valeur de fonction).
    pub fn push_label(mut self, label: &str) -> Self {
        self.items.push(Item::PushLabel(label.to_string()));
        self
    }

    pub fn jump(mut self, label: &str) -> Self {
        self.items.push(Item::Jump(label.to_string()));
        self
    }

    pub fn jmp_if_true(mut self, label: &str) -> Self {
        self.items.push(Item::JmpIfTrue(label.to_string()));
        self
    }

    pub fn jmp_if_false(mut self, label: &str) -> Self {
        self.items.push(Item::JmpIfFalse(label.to_string()));
        self
    }

    pub fn call(mut self, label: &str, nargs: u64) -> Self {
        self.items.push(Item::Call(label.to_string(), nargs));
        self
    }

    simple! {
        nop => Nop, halt => Halt, pop => Pop, dup => Dup, print => Print, putchar => PutChar, readkey => ReadKey, flush => Flush, termsize => TermSize, sys => Sys, fp => Fp,
        sti => Sti, cli => Cli, set_handler => SetHandler, raise => Raise, set_irq_key => SetIrqKey, set_quantum => SetQuantum, clock => Clock, idle => Idle, idle_quiet => IdleQuiet, input_ready => InputReady,
        add => Add, sub => Sub, mul => Mul, div => Div, rem => Mod, neg => Neg,
        add_ovf => AddOvf, sub_ovf => SubOvf, mul_ovf => MulOvf,
        and => And, or => Or, xor => Xor, not => Not, shl => Shl, shr => Shr, shru => Shru,
        eq => Eq, neq => Neq, gt => Gt, gte => Gte, lt => Lt, lte => Lte,
        load => Load, store => Store,
        load8 => Load8, load16 => Load16, load32 => Load32,
        load8s => Load8S, load16s => Load16S, load32s => Load32S,
        store8 => Store8, store16 => Store16, store32 => Store32,
        mem_copy => MemCopy, mem_fill => MemFill, mem_cmp => MemCmp, str_len => StrLen, mem_find => MemFind, mem_hash => MemHash,
        cas => Cas, xchg => Xchg, fetch_add => FetchAdd, fetch_and => FetchAnd, fetch_or => FetchOr, fetch_xor => FetchXor,
        fadd => FAdd, fsub => FSub, fmul => FMul, fdiv => FDiv, fneg => FNeg, flt => FLt, flte => FLte, feq => FEq,
        itof => IToF, ftoi => FToI, fmath => FMath, fbin => FBin, ftotext => FToText, texttof => TextToF, irq_wanted => IrqWanted,
    }

    pub fn build(self) -> Result<Vec<Instr>, AsmError> {
        self.build_with_labels().map(|(code, _)| code)
    }

    /// Comme `build`, en renvoyant aussi l'adresse de chaque label.
    pub fn build_with_labels(self) -> Result<(Vec<Instr>, HashMap<String, u64>), AsmError> {
        self.build_at(0, &HashMap::new())
    }

    /// Code placé à l'adresse `origin` (labels décalés d'autant) ; `externs` = labels définis
    /// hors de ce code, à des adresses absolues (code déjà présent). Renvoie les adresses
    /// absolues des labels.
    pub fn build_at(mut self, origin: u64, externs: &HashMap<String, u64>) -> Result<(Vec<Instr>, HashMap<String, u64>), AsmError> {
        if let Some(l) = self.duplicate {
            return Err(AsmError::DuplicateLabel(l));
        }
        for v in self.labels.values_mut() {
            *v += origin;
        }
        for (l, a) in externs {
            if self.labels.insert(l.clone(), *a).is_some() {
                return Err(AsmError::DuplicateLabel(l.clone()));
            }
        }
        let resolve = |l: &str| self.labels.get(l).copied().ok_or_else(|| AsmError::UndefinedLabel(l.to_string()));
        let code = self
            .items
            .iter()
            .map(|item| {
                Ok(match item {
                    Item::Raw(i) => *i,
                    Item::PushLabel(l) => Instr::Push(resolve(l)?),
                    Item::Jump(l) => Instr::Jump(resolve(l)?),
                    Item::JmpIfTrue(l) => Instr::JmpIfTrue(resolve(l)?),
                    Item::JmpIfFalse(l) => Instr::JmpIfFalse(resolve(l)?),
                    Item::Call(l, nargs) => Instr::Call {
                        addr: resolve(l)?,
                        nargs: *nargs,
                    },
                })
            })
            .collect::<Result<Vec<_>, AsmError>>()?;
        Ok((code, self.labels))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn emits_plain_instructions() {
        let code = Asm::new().push(-1).dup().add().halt().build().unwrap();
        assert_eq!(code, vec![Instr::Push(u64::MAX), Instr::Dup, Instr::Add, Instr::Halt]);
    }

    #[test]
    fn resolves_forward_and_backward_labels() {
        let code = Asm::new()
            .label("start")
            .jump("end")
            .jmp_if_true("start")
            .jmp_if_false("end")
            .call("end", 2)
            .label("end")
            .halt()
            .build()
            .unwrap();
        assert_eq!(
            code,
            vec![
                Instr::Jump(4),
                Instr::JmpIfTrue(0),
                Instr::JmpIfFalse(4),
                Instr::Call { addr: 4, nargs: 2 },
                Instr::Halt
            ]
        );
    }

    #[test]
    fn label_does_not_emit_code() {
        let code = Asm::new().label("a").label("b").halt().build().unwrap();
        assert_eq!(code.len(), 1);
    }

    #[test]
    fn undefined_label() {
        assert_eq!(Asm::new().jump("nope").build(), Err(AsmError::UndefinedLabel("nope".into())));
        assert_eq!(Asm::new().call("f", 0).build(), Err(AsmError::UndefinedLabel("f".into())));
    }

    #[test]
    fn duplicate_label() {
        assert_eq!(
            Asm::new().label("x").nop().label("x").halt().build(),
            Err(AsmError::DuplicateLabel("x".into()))
        );
    }

    #[test]
    fn push_label_resolves_to_an_address() {
        let code = Asm::new().push_label("f").halt().label("f").ret(0).build().unwrap();
        assert_eq!(code[0], Instr::Push(2));
        assert_eq!(Asm::new().push_label("nope").build(), Err(AsmError::UndefinedLabel("nope".into())));
    }

    #[test]
    fn call_indirect_emits_instruction() {
        let code = Asm::new().call_indirect(2).build().unwrap();
        assert_eq!(code, vec![Instr::CallIndirect { nargs: 2 }]);
    }

    #[test]
    fn empty_program() {
        assert_eq!(Asm::new().build().unwrap(), vec![]);
    }
}
