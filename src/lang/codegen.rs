use crate::asm::{Asm, AsmError};
use crate::instr::Instr;

use super::ast::*;

/// Disposition mémoire : `[globales][réserve][chaînes][tas]`. Toutes les adresses sont en octets ;
/// la réserve fait partie de la zone des globales (`globals_end` est après elle).
pub struct Layout {
    pub spare_base: u64,
    pub globals_end: u64,
    pub string_addrs: Vec<u64>,
    pub heap_base: u64,
    pub heap_end: u64,
}

impl Layout {
    pub fn new(p: &Program, heap_cells: u64, spare_cells: u64) -> Option<Layout> {
        let spare_base = p.globals.checked_mul(8)?;
        let globals_end = spare_base.checked_add(spare_cells.checked_mul(8)?)?;
        let mut next = globals_end;
        let mut string_addrs = Vec::with_capacity(p.strings.len());
        for s in &p.strings {
            string_addrs.push(next);
            // chaque chaîne (terminateur compris) occupe un nombre entier de cellules
            next = next.checked_add((s.len() as u64 + 1).div_ceil(8).checked_mul(8)?)?;
        }
        Some(Layout {
            spare_base,
            globals_end,
            string_addrs,
            heap_base: next,
            heap_end: next.checked_add(heap_cells.checked_mul(8)?)?,
        })
    }

    /// Nombre total de cellules réservées au démarrage.
    pub fn total(&self) -> u64 {
        self.heap_end / 8
    }
}

struct Gen<'a> {
    asm: Asm,
    labels: u64,
    layout: &'a Layout,
    strings: &'a [String],
    /// Positions des instructions (`Expr::At`) : étiquette posée à leur début.
    lines: Vec<(String, Loc)>,
}

fn fn_label(ix: usize) -> String {
    format!("fn_{ix}")
}

/// Symboles : `main` en 0, puis chaque fonction avec son adresse d'entrée.
pub type Symbols = Vec<(String, u64)>;

/// Code produit, symboles, et table des lignes : `(adresse, position)` par adresse croissante
/// (à une même adresse, la dernière instruction commencée l'emporte).
pub struct Generated {
    pub code: Vec<Instr>,
    pub symbols: Symbols,
    pub lines: Vec<(u64, Loc)>,
}

pub fn generate(p: &Program, layout: &Layout) -> Result<Generated, AsmError> {
    let mut g = Gen {
        asm: Asm::new(),
        labels: 0,
        layout,
        strings: &p.strings,
        lines: Vec::new(),
    };
    g.startup();
    for e in &p.main {
        g.expr(e);
        g.emit(Asm::pop);
    }
    g.emit(Asm::halt);
    for (i, f) in p.functions.iter().enumerate() {
        match f.pre {
            Some(k) => g.pre_function(i, f, &p.pre[k]),
            None => g.function(i, f),
        }
    }
    let (code, labels) = g.asm.build_with_labels()?;
    let mut symbols = vec![("main".to_string(), 0)];
    symbols.extend(p.functions.iter().enumerate().map(|(i, f)| (f.name.clone(), labels[&fn_label(i)])));
    let mut lines: Vec<(u64, Loc)> = Vec::with_capacity(g.lines.len());
    for (label, at) in &g.lines {
        let ip = labels[label];
        match lines.last_mut() {
            Some(last) if last.0 == ip => last.1 = *at,
            _ => lines.push((ip, *at)),
        }
    }
    Ok(Generated { code, symbols, lines })
}

/// Nom de la fonction d'initialisation d'une unité dans ses symboles.
pub const UNIT_INIT: &str = "(init)";

/// Unité compilée à l'exécution, placée à l'adresse `origin` : d'abord la fonction
/// d'initialisation (niveau principal de l'unité, sans argument, rend la valeur de la dernière
/// forme), puis les fonctions de l'unité ; les fonctions déjà présentes (`ext`) ne sont pas
/// produites, leurs appels vont à leur adresse. Les chaînes sont aux adresses de `layout`
/// (écrites en mémoire par l'appelant). Symboles : `UNIT_INIT` puis les fonctions de l'unité.
pub fn generate_unit(p: &Program, layout: &Layout, origin: u64) -> Result<Generated, AsmError> {
    let mut g = Gen {
        asm: Asm::new(),
        labels: 0,
        layout,
        strings: &p.strings,
        lines: Vec::new(),
    };
    g.emit(|a| a.label("unit_init"));
    g.seq(&p.main);
    g.emit(|a| a.ret(1));
    let mut externs = std::collections::HashMap::new();
    for (i, f) in p.functions.iter().enumerate() {
        match f.ext {
            Some(entry) => {
                externs.insert(fn_label(i), entry);
            }
            None => g.function(i, f),
        }
    }
    let (code, labels) = g.asm.build_at(origin, &externs)?;
    let mut symbols = vec![(UNIT_INIT.to_string(), labels["unit_init"])];
    symbols.extend(
        p.functions
            .iter()
            .enumerate()
            .filter(|(_, f)| f.ext.is_none())
            .map(|(i, f)| (f.name.clone(), labels[&fn_label(i)])),
    );
    let mut lines: Vec<(u64, Loc)> = Vec::with_capacity(g.lines.len());
    for (label, at) in &g.lines {
        let ip = labels[label];
        match lines.last_mut() {
            Some(last) if last.0 == ip => last.1 = *at,
            _ => lines.push((ip, *at)),
        }
    }
    lines.sort_by_key(|l| l.0);
    Ok(Generated { code, symbols, lines })
}

impl Gen<'_> {
    fn emit(&mut self, f: impl FnOnce(Asm) -> Asm) {
        self.asm = f(std::mem::take(&mut self.asm));
    }

    fn fresh(&mut self) -> String {
        self.labels += 1;
        format!("L{}", self.labels)
    }

    /// Début d'une instruction : étiquette pour la table des lignes (aucun code produit).
    fn mark(&mut self, at: Loc) {
        self.labels += 1;
        let l = format!("P{}", self.labels);
        self.emit(|a| a.label(&l));
        self.lines.push((l, at));
    }

    fn startup(&mut self) {
        let total = self.layout.total();
        if total > 0 {
            self.emit(|a| a.alloc(total));
        }
        // la mémoire est mise à zéro par `alloc` : seuls les mots non nuls sont écrits
        for (s, &addr) in self.strings.iter().zip(&self.layout.string_addrs) {
            for (i, chunk) in s.as_bytes().chunks(8).enumerate() {
                let mut word = [0u8; 8];
                word[..chunk.len()].copy_from_slice(chunk);
                let word = u64::from_le_bytes(word);
                if word != 0 {
                    self.asm = std::mem::take(&mut self.asm).push_u64(addr + 8 * i as u64).push_u64(word).store();
                }
            }
        }
    }

    /// Fonction de l'objet de l'amorçage : son code tel quel, étiquettes propres à la fonction.
    fn pre_function(&mut self, ix: usize, f: &Function, code: &PreCode) {
        self.emit(|a| a.label(&fn_label(ix)));
        let label = |l: i64| format!("pre{ix}_{l}");
        for i in &code.code {
            match i {
                PreInstr::Op(instr) => {
                    let instr = *instr;
                    self.emit(|a| a.emit(instr));
                }
                PreInstr::Label(l) => {
                    let l = label(*l);
                    self.emit(|a| a.label(&l));
                }
                PreInstr::Line(n) => self.mark(Loc {
                    file: f.loc.file,
                    line: *n,
                }),
                PreInstr::Jump(l) => {
                    let l = label(*l);
                    self.emit(|a| a.jump(&l));
                }
                PreInstr::JumpIfTrue(l) => {
                    let l = label(*l);
                    self.emit(|a| a.jmp_if_true(&l));
                }
                PreInstr::JumpIfFalse(l) => {
                    let l = label(*l);
                    self.emit(|a| a.jmp_if_false(&l));
                }
                PreInstr::PushStr(s) => {
                    let addr = self.layout.string_addrs[*s];
                    self.emit(|a| a.push_u64(addr));
                }
                PreInstr::PushFn(j) => self.emit(|a| a.push_label(&fn_label(*j))),
                PreInstr::PushCell(c) => self.emit(|a| a.push_u64(*c * 8)),
                PreInstr::PushHeap(w) => {
                    let v = match w {
                        HeapWord::Base => self.layout.heap_base,
                        HeapWord::End => self.layout.heap_end,
                        HeapWord::SpareBase => self.layout.spare_base,
                        HeapWord::SpareEnd => self.layout.globals_end,
                    };
                    self.emit(|a| a.push_u64(v));
                }
                PreInstr::Call(j, n) => self.emit(|a| a.call(&fn_label(*j), *n)),
            }
        }
    }

    fn function(&mut self, ix: usize, f: &Function) {
        self.emit(|a| a.label(&fn_label(ix)));
        // entrée (réservation des locaux) : ligne du `define`
        self.mark(f.loc);
        if f.nlocals > 0 {
            self.emit(|a| a.alloc(f.nlocals as u64));
        }
        self.seq(&f.body);
        self.emit(|a| a.ret(1));
    }

    /// Évalue la suite et ne garde que la dernière valeur (0 si vide).
    fn seq(&mut self, xs: &[Expr]) {
        let Some((last, init)) = xs.split_last() else {
            self.emit(|a| a.push(0));
            return;
        };
        for x in init {
            self.effect(x);
        }
        self.expr(last);
    }

    /// `case` : la valeur, une table de sauts (`JumpTable`, un `jump` par clé), le défaut (hors de la
    /// table : l'instruction qui suit), puis les clauses ; `value` : laisse la valeur de la clause.
    fn case(&mut self, x: &Expr, slots: &[u32], arms: &[Expr], d: Option<&Expr>, value: bool) {
        let end_l = self.fresh();
        let def_l = self.fresh();
        let arm_l: Vec<String> = arms.iter().map(|_| self.fresh()).collect();
        self.expr(x);
        let n = slots.len() as u64;
        self.emit(|a| a.jump_table(n));
        for &s in slots {
            let l = arm_l.get(s as usize).unwrap_or(&def_l).clone();
            self.emit(|a| a.jump(&l));
        }
        self.emit(|a| a.label(&def_l));
        match (d, value) {
            (Some(d), true) => self.expr(d),
            (Some(d), false) => self.effect(d),
            (None, true) => self.emit(|a| a.push(0)),
            (None, false) => {}
        }
        for (k, arm) in arms.iter().enumerate() {
            self.emit(|a| a.jump(&end_l).label(&arm_l[k]));
            if value {
                self.expr(arm);
            } else {
                self.effect(arm);
            }
        }
        self.emit(|a| a.label(&end_l));
    }

    /// Évalue `e` pour son seul effet : rien ne reste sur la pile (évite les `push 0 ; pop` des
    /// `set!`, `store`, `print`… dont la valeur est ignorée).
    fn effect(&mut self, e: &Expr) {
        match e {
            Expr::At(at, x) => {
                self.mark(*at);
                self.effect(x);
            }
            Expr::Int(_) => {}
            Expr::Set(VarRef::Local(k), v) => {
                self.expr(v);
                self.emit(|a| a.store_local(*k));
            }
            Expr::Set(VarRef::Global(addr), v) => {
                self.emit(|a| a.push_u64(*addr * 8));
                self.expr(v);
                self.emit(Asm::store);
            }
            Expr::If(c, t, f) => {
                let end_l = self.fresh();
                match f {
                    Some(f) => {
                        let else_l = self.fresh();
                        self.jump_if_false(c, &else_l);
                        self.effect(t);
                        self.emit(|a| a.jump(&end_l).label(&else_l));
                        self.effect(f);
                    }
                    None => {
                        self.jump_if_false(c, &end_l);
                        self.effect(t);
                    }
                }
                self.emit(|a| a.label(&end_l));
            }
            Expr::Case(x, slots, arms, d) => self.case(x, slots, arms, d.as_deref(), false),
            Expr::Begin(xs) => xs.iter().for_each(|x| self.effect(x)),
            Expr::While(c, body) => {
                let (start, end) = (self.fresh(), self.fresh());
                self.emit(|a| a.label(&start));
                self.jump_if_false(c, &end);
                body.iter().for_each(|x| self.effect(x));
                self.emit(|a| a.jump(&start).label(&end));
            }
            Expr::Store(..)
            | Expr::PutChar(_)
            | Expr::Flush
            | Expr::Sti
            | Expr::Cli
            | Expr::Raise(_)
            | Expr::SetIrqKey(_)
            | Expr::SetQuantum(_)
            | Expr::SetHandler(..)
            | Expr::Trap(_)
            | Expr::Print(_) => self.void(e),
            Expr::Mem(op, _) if op.is_void() => self.void(e),
            _ => {
                self.expr(e);
                self.emit(Asm::pop);
            }
        }
    }

    /// Instructions sans résultat (la forme Lisp vaut 0 : `expr` empile ce 0).
    fn void(&mut self, e: &Expr) {
        match e {
            Expr::Store(ty, addr, v) => {
                self.expr(addr);
                self.expr(v);
                self.emit(match ty {
                    Ty::I8 | Ty::U8 => Asm::store8,
                    Ty::I16 | Ty::U16 => Asm::store16,
                    Ty::I32 | Ty::U32 => Asm::store32,
                    Ty::Word => Asm::store,
                });
            }
            Expr::PutChar(x) => {
                self.expr(x);
                self.emit(Asm::putchar);
            }
            Expr::Mem(op, v) => {
                v.iter().for_each(|x| self.expr(x));
                self.emit(if *op == MemOp::Copy { Asm::mem_copy } else { Asm::mem_fill });
            }
            Expr::Flush => self.emit(Asm::flush),
            Expr::Sti => self.emit(Asm::sti),
            Expr::Cli => self.emit(Asm::cli),
            Expr::Raise(n) => {
                self.expr(n);
                self.emit(Asm::raise);
            }
            Expr::SetIrqKey(k) => {
                self.expr(k);
                self.emit(Asm::set_irq_key);
            }
            Expr::SetQuantum(n) => {
                self.expr(n);
                self.emit(Asm::set_quantum);
            }
            Expr::SetHandler(n, f) => {
                self.expr(n);
                self.expr(f);
                self.emit(Asm::set_handler);
            }
            Expr::Trap(code) => self.emit(|a| a.trap(*code)),
            Expr::Print(x) => {
                self.expr(x);
                self.emit(Asm::print);
            }
            _ => unreachable!("pas une instruction sans résultat"),
        }
    }

    fn expr(&mut self, e: &Expr) {
        match e {
            Expr::At(at, x) => {
                self.mark(*at);
                self.expr(x);
            }
            Expr::Int(n) => self.emit(|a| a.push(*n)),
            Expr::Str(i) => {
                let addr = self.layout.string_addrs[*i];
                self.emit(|a| a.push_u64(addr));
            }
            Expr::HeapBase => {
                let v = self.layout.heap_base;
                self.emit(|a| a.push_u64(v));
            }
            Expr::HeapEnd => {
                let v = self.layout.heap_end;
                self.emit(|a| a.push_u64(v));
            }
            Expr::GlobalsEnd | Expr::SpareEnd => {
                let v = self.layout.globals_end;
                self.emit(|a| a.push_u64(v));
            }
            Expr::SpareBase => {
                let v = self.layout.spare_base;
                self.emit(|a| a.push_u64(v));
            }
            Expr::Var(VarRef::Local(k)) => self.emit(|a| a.load_local(*k)),
            Expr::Var(VarRef::Global(addr)) => self.emit(|a| a.push_u64(*addr * 8).load()),
            Expr::FuncAddr(i) => self.emit(|a| a.push_label(&fn_label(*i))),
            Expr::Set(..) | Expr::While(..) => {
                self.effect(e);
                self.emit(|a| a.push(0));
            }
            Expr::If(c, t, f) => {
                let (else_l, end_l) = (self.fresh(), self.fresh());
                self.jump_if_false(c, &else_l);
                self.expr(t);
                self.emit(|a| a.jump(&end_l).label(&else_l));
                match f {
                    Some(f) => self.expr(f),
                    None => self.emit(|a| a.push(0)),
                }
                self.emit(|a| a.label(&end_l));
            }
            Expr::Case(x, slots, arms, d) => self.case(x, slots, arms, d.as_deref(), true),
            Expr::Begin(xs) => self.seq(xs),
            Expr::And(xs) => self.short_circuit(xs, true),
            Expr::Or(xs) => self.short_circuit(xs, false),
            Expr::Not(x) => {
                self.expr(x);
                self.emit(Asm::not);
            }
            Expr::Neg(x) => {
                self.expr(x);
                self.emit(Asm::neg);
            }
            // a b op_ovf → résultat drapeau ; drapeau faux : le résultat reste, sinon il est
            // remplacé par le repli
            Expr::OvfOr(op, x, y, alt) => {
                self.expr(x);
                self.expr(y);
                self.emit(match op {
                    BinOp::Add => Asm::add_ovf,
                    BinOp::Sub => Asm::sub_ovf,
                    _ => Asm::mul_ovf,
                });
                let end = self.fresh();
                self.emit(|a| a.jmp_if_false(&end));
                self.emit(Asm::pop);
                self.expr(alt);
                self.emit(|a| a.label(&end));
            }
            Expr::Bin(op, x, y) => {
                self.expr(x);
                self.expr(y);
                self.emit(match op {
                    BinOp::Add => Asm::add,
                    BinOp::Sub => Asm::sub,
                    BinOp::Mul => Asm::mul,
                    BinOp::Div => Asm::div,
                    BinOp::Mod => Asm::rem,
                    BinOp::And => Asm::and,
                    BinOp::Or => Asm::or,
                    BinOp::Xor => Asm::xor,
                    BinOp::Shl => Asm::shl,
                    BinOp::Shr => Asm::shr,
                    BinOp::Shru => Asm::shru,
                    BinOp::Eq => Asm::eq,
                    BinOp::Neq => Asm::neq,
                    BinOp::Gt => Asm::gt,
                    BinOp::Gte => Asm::gte,
                    BinOp::Lt => Asm::lt,
                    BinOp::Lte => Asm::lte,
                });
            }
            Expr::Load(ty, x) => {
                self.expr(x);
                self.emit(match ty {
                    Ty::I8 => Asm::load8s,
                    Ty::U8 => Asm::load8,
                    Ty::I16 => Asm::load16s,
                    Ty::U16 => Asm::load16,
                    Ty::I32 => Asm::load32s,
                    Ty::U32 => Asm::load32,
                    Ty::Word => Asm::load,
                });
            }
            Expr::Store(..)
            | Expr::PutChar(_)
            | Expr::Flush
            | Expr::Sti
            | Expr::Cli
            | Expr::Raise(_)
            | Expr::SetIrqKey(_)
            | Expr::SetQuantum(_)
            | Expr::SetHandler(..)
            | Expr::Trap(_)
            | Expr::Print(_) => {
                self.void(e);
                self.emit(|a| a.push(0));
            }
            Expr::Mem(op, _) if op.is_void() => {
                self.void(e);
                self.emit(|a| a.push(0));
            }
            Expr::Mem(op, v) => {
                v.iter().for_each(|x| self.expr(x));
                self.emit(match op {
                    MemOp::Cmp => Asm::mem_cmp,
                    MemOp::StrLen => Asm::str_len,
                    MemOp::Find => Asm::mem_find,
                    MemOp::Hash => Asm::mem_hash,
                    MemOp::Cas => Asm::cas,
                    MemOp::Swap => Asm::xchg,
                    MemOp::FetchAdd => Asm::fetch_add,
                    MemOp::FetchAnd => Asm::fetch_and,
                    MemOp::FetchOr => Asm::fetch_or,
                    MemOp::FetchXor => Asm::fetch_xor,
                    MemOp::FAdd => Asm::fadd,
                    MemOp::FSub => Asm::fsub,
                    MemOp::FMul => Asm::fmul,
                    MemOp::FDiv => Asm::fdiv,
                    MemOp::FNeg => Asm::fneg,
                    MemOp::FLt => Asm::flt,
                    MemOp::FLte => Asm::flte,
                    MemOp::FEq => Asm::feq,
                    MemOp::IToF => Asm::itof,
                    MemOp::FToI => Asm::ftoi,
                    MemOp::FMath => Asm::fmath,
                    MemOp::FBin => Asm::fbin,
                    MemOp::FToText => Asm::ftotext,
                    MemOp::TextToF => Asm::texttof,
                    MemOp::IrqWanted => Asm::irq_wanted,
                    MemOp::Copy | MemOp::Fill => unreachable!("instruction sans résultat"),
                });
            }
            Expr::ReadKey => self.emit(|a| a.readkey()),
            Expr::FramePointer => self.emit(|a| a.fp()),
            Expr::Clock => self.emit(Asm::clock),
            Expr::Idle(t) => {
                self.expr(t);
                self.emit(Asm::idle);
            }
            Expr::IdleQuiet(t) => {
                self.expr(t);
                self.emit(Asm::idle_quiet);
            }
            Expr::InputReady => self.emit(Asm::input_ready),
            Expr::Sys(v) => {
                for x in &v[1..] {
                    self.expr(x);
                }
                self.expr(&v[0]);
                self.emit(|a| a.sys());
            }
            Expr::TermSize => self.emit(|a| a.termsize()),
            Expr::Call(ix, args) => {
                for x in args {
                    self.expr(x);
                }
                self.emit(|a| a.call(&fn_label(*ix), args.len() as u64));
            }
            Expr::CallIndirect(f, args) => {
                for x in args {
                    self.expr(x);
                }
                self.expr(f);
                self.emit(|a| a.call_indirect(args.len() as u64));
            }
            Expr::Return(x) => {
                match x {
                    Some(x) => self.expr(x),
                    None => self.emit(|a| a.push(0)),
                }
                self.emit(|a| a.ret(1));
            }
        }
    }

    /// Condition : saute à `target` si `c` est fausse (0), continue sinon. `and`, `or`, `not` et
    /// les littéraux deviennent des sauts (même ordre d'évaluation, même court-circuit), sans
    /// calculer leur valeur.
    fn jump_if_false(&mut self, c: &Expr, target: &str) {
        match c {
            Expr::Int(0) => self.emit(|a| a.jump(target)),
            Expr::Int(_) => {}
            Expr::Not(x) => self.jump_if_true(x, target),
            Expr::And(xs) => xs.iter().for_each(|x| self.jump_if_false(x, target)),
            Expr::Or(xs) => match xs.split_last() {
                None => self.emit(|a| a.jump(target)),
                Some((last, init)) => {
                    let ok = self.fresh();
                    init.iter().for_each(|x| self.jump_if_true(x, &ok));
                    self.jump_if_false(last, target);
                    self.emit(|a| a.label(&ok));
                }
            },
            _ => {
                self.expr(c);
                self.emit(|a| a.jmp_if_false(target));
            }
        }
    }

    /// Saute à `target` si `c` est vraie (non nulle).
    fn jump_if_true(&mut self, c: &Expr, target: &str) {
        match c {
            Expr::Int(0) => {}
            Expr::Int(_) => self.emit(|a| a.jump(target)),
            Expr::Not(x) => self.jump_if_false(x, target),
            Expr::Or(xs) => xs.iter().for_each(|x| self.jump_if_true(x, target)),
            Expr::And(xs) => match xs.split_last() {
                None => self.emit(|a| a.jump(target)),
                Some((last, init)) => {
                    let fail = self.fresh();
                    init.iter().for_each(|x| self.jump_if_false(x, &fail));
                    self.jump_if_true(last, target);
                    self.emit(|a| a.label(&fail));
                }
            },
            _ => {
                self.expr(c);
                self.emit(|a| a.jmp_if_true(target));
            }
        }
    }

    /// `and` (is_and) : première valeur nulle, sinon la dernière (1 si vide).
    /// `or` : première valeur non nulle, sinon 0 (0 si vide).
    fn short_circuit(&mut self, xs: &[Expr], is_and: bool) {
        let Some((last, init)) = xs.split_last() else {
            self.emit(|a| a.push(is_and as i64));
            return;
        };
        let end = self.fresh();
        for x in init {
            self.expr(x);
            self.emit(Asm::dup);
            if is_and {
                self.emit(|a| a.jmp_if_false(&end).pop());
            } else {
                self.emit(|a| a.jmp_if_true(&end).pop());
            }
        }
        self.expr(last);
        self.emit(|a| a.label(&end));
    }
}
