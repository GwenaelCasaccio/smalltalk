use std::collections::HashMap;
use std::fmt;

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

impl std::error::Error for AsmError {}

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

    pub fn load_abs(self, addr: u64) -> Self {
        self.emit(Instr::LoadAbs(addr))
    }

    pub fn store_abs(self, addr: u64) -> Self {
        self.emit(Instr::StoreAbs(addr))
    }

    pub fn add_imm(self, k: i64) -> Self {
        self.emit(Instr::AddImm(k))
    }

    /// Fusionne des paires d'instructions voisines en une instruction de même effet (même
    /// résultat, mêmes erreurs) : `Push(a) Load` → `LoadAbs(a)`, `Push(k) Add` → `AddImm(k)`,
    /// `Push(k) Sub` → `AddImm(-k)` (k ≠ i64::MIN). Jamais à travers un label (la seconde
    /// instruction d'une paire ne doit pas être une cible).
    pub fn peephole(mut self) -> Self {
        let targets: std::collections::HashSet<u64> = self.labels.values().copied().collect();
        let mut out: Vec<Item> = Vec::with_capacity(self.items.len());
        // ancien indice → nouvel indice (labels)
        let mut remap: Vec<u64> = Vec::with_capacity(self.items.len() + 1);
        let mut items = std::mem::take(&mut self.items).into_iter().peekable();
        let mut i = 0u64;
        while let Some(item) = items.next() {
            remap.push(out.len() as u64);
            let fused = match (&item, items.peek()) {
                (Item::Raw(Instr::Push(k)), Some(Item::Raw(next))) if !targets.contains(&(i + 1)) => match next {
                    Instr::Load => Some(Instr::LoadAbs(*k)),
                    Instr::Add => Some(Instr::AddImm(*k as i64)),
                    Instr::Sub if *k as i64 != i64::MIN => Some(Instr::AddImm((*k as i64).wrapping_neg())),
                    _ => None,
                },
                _ => None,
            };
            match fused {
                Some(f) => {
                    items.next();
                    remap.push(out.len() as u64);
                    out.push(Item::Raw(f));
                    i += 2;
                }
                None => {
                    out.push(item);
                    i += 1;
                }
            }
        }
        remap.push(out.len() as u64);
        for v in self.labels.values_mut() {
            *v = remap[*v as usize];
        }
        self.items = out;
        self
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
        nop => Nop, halt => Halt, pop => Pop, dup => Dup, print => Print, putchar => PutChar, readkey => ReadKey, flush => Flush, termsize => TermSize, sys => Sys,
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
    }

    pub fn build(self) -> Result<Vec<Instr>, AsmError> {
        self.build_with_labels().map(|(code, _)| code)
    }

    /// Comme `build`, en renvoyant aussi l'adresse de chaque label.
    pub fn build_with_labels(self) -> Result<(Vec<Instr>, HashMap<String, u64>), AsmError> {
        if let Some(l) = self.duplicate {
            return Err(AsmError::DuplicateLabel(l));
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
    fn peephole_fuses_pushes_but_not_across_labels() {
        use Instr::*;
        let (code, labels) = Asm::new()
            .push(16)
            .load()
            .push(3)
            .add()
            .push(2)
            .sub()
            .push(i64::MIN)
            .sub()
            .push(8)
            .label("cible")
            .load()
            .jump("cible")
            .label("fin")
            .halt()
            .peephole()
            .build_with_labels()
            .unwrap();
        assert_eq!(
            code,
            vec![
                LoadAbs(16),
                AddImm(3),
                AddImm(-2),
                Push(i64::MIN as u64),
                Sub,
                Push(8),
                Load,
                Jump(6),
                Halt
            ]
        );
        assert_eq!((labels["cible"], labels["fin"]), (6, 8));
    }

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
