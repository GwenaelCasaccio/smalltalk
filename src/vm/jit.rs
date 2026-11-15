//! JIT des instructions de la VM (Cranelift). Une **région** = les instructions atteintes depuis une
//! entrée chaude (cible d'appel, tête de boucle) sans suivre les appels ; elle est compilée en une
//! fonction native à plusieurs entrées (une par début de bloc : `block` en argument, table de
//! sauts). Le code natif fait exactement ce que ferait l'interpréteur :
//! - la pile est écrite au fil de l'eau dans la mémoire de la VM (`sp`, `fp` dans des variables) ;
//! - le compte des instructions reste exact : à l'entrée d'un bloc de `n` instructions, si
//!   `countdown <= n` la main revient à l'interpréteur (fin de tranche, interruption à livrer à
//!   l'intérieur du bloc), sinon `countdown -= n` ;
//! - toute garde qui échoue (débordement, division par zéro, adresse, pile, cible invalide) et
//!   toute instruction non compilée (appels système, terminal, interruptions…) rendent la main à
//!   l'interpréteur **avant** l'instruction, état exact : il l'exécute lui-même (même erreur, même
//!   effet) ;
//! - `Call`, `Ret` et `CallIndirect` passent par le trampoline (`Vm::run`) : pas de récursion
//!   native, la profondeur des appels reste celle de la pile de la VM.
//!
//! Seul `Vm::run` utilise le JIT (`Vm::step` reste l'interpréteur : débogueur, trace, profileur).
//! Tout changement du code (`CODE_APPEND`, `CODE_PATCH`, image) jette le code natif.

use super::Vm;
use crate::instr::Instr;
use cranelift_codegen::ir::condcodes::IntCC;
use cranelift_codegen::ir::{AbiParam, Block, InstBuilder, JumpTableData, MemFlags, Type, Value, types};
use cranelift_codegen::settings::{self, Configurable};
use cranelift_frontend::{FunctionBuilder, FunctionBuilderContext, Variable};
use cranelift_jit::{JITBuilder, JITModule};
use cranelift_module::{Linkage, Module, default_libcall_names};
use std::collections::{BTreeMap, BTreeSet};

/// Taille d'une région (instructions parcourues) : au-delà, les cibles non encore vues sont des
/// sorties vers le trampoline (la suite sera compilée à part si elle devient chaude).
const MAX_REGION: usize = 2_000;
/// Entrées (appels, sauts arrière) interprétées avant la compilation d'une région.
pub const DEFAULT_THRESHOLD: u32 = 500;

/// État partagé avec le code natif.
#[repr(C)]
pub struct JitCtx {
    pub mem: *mut u8,
    /// Taille de la mémoire en cellules.
    pub mem_len: u64,
    pub sp: u64,
    pub fp: u64,
    pub ip: u64,
    pub countdown: u64,
    /// `fp` du cadre d'interruption en cours (`u64::MAX` si aucun) : son `Ret` passe par
    /// l'interpréteur (IF rétabli, valeurs jetées).
    pub irq_fp: u64,
}

const OFF_MEM: i32 = 0;
const OFF_LEN: i32 = 8;
const OFF_SP: i32 = 16;
const OFF_FP: i32 = 24;
const OFF_IP: i32 = 32;
const OFF_COUNTDOWN: i32 = 40;
const OFF_IRQ: i32 = 48;

/// Le code natif rend la main : l'interpréteur exécute l'instruction à `ip`.
pub const EXIT_INTERP: u64 = 0;
/// Le code natif rend la main : continuer à `ip` (entrée native ou interpréteur).
pub const EXIT_DISPATCH: u64 = 1;

type NativeFn = unsafe extern "C" fn(*mut JitCtx, u64) -> u64;

/// Statistiques (tests, `--jit-stats`).
#[derive(Debug, Default, Clone)]
pub struct JitStats {
    pub regions: u64,
    pub compiled_instructions: u64,
    pub failed: u64,
    pub native_calls: u64,
    pub flushes: u64,
    /// Temps passé à compiler (µs), plus grande région (instructions).
    pub compile_us: u64,
    pub largest: u64,
}

pub struct Jit {
    module: Option<JITModule>,
    fctx: FunctionBuilderContext,
    /// Entrée native de chaque début de bloc compilé : (fonction, numéro de bloc).
    entries: Vec<Option<(u32, u32)>>,
    funcs: Vec<NativeFn>,
    hot: Vec<u32>,
    tried: BTreeSet<u64>,
    pub threshold: u32,
    pub stats: JitStats,
    next_name: u64,
}

impl Jit {
    pub fn new(threshold: u32) -> Option<Jit> {
        Some(Jit {
            module: Some(new_module()?),
            fctx: FunctionBuilderContext::new(),
            entries: Vec::new(),
            funcs: Vec::new(),
            hot: Vec::new(),
            tried: BTreeSet::new(),
            threshold,
            stats: JitStats::default(),
            next_name: 0,
        })
    }

    /// Jette tout le code natif (le code de la VM a changé).
    pub fn flush(&mut self) {
        self.entries.clear();
        self.funcs.clear();
        self.hot.clear();
        self.tried.clear();
        self.stats.flushes += 1;
        // les fonctions déjà émises restent dans l'ancien module, libéré ici (plus aucune entrée)
        if let Some(m) = self.module.take() {
            // SAFETY: plus aucune entrée ne désigne ce code (tables vidées ci-dessus), et aucun
            // code natif ne tourne pendant un changement de code (il passe par l'interpréteur).
            unsafe { m.free_memory() };
        }
        self.module = new_module();
    }

    #[inline]
    pub fn entry(&self, ip: u64) -> Option<(u32, u32)> {
        self.entries.get(ip as usize).copied().flatten()
    }

    pub fn native(&self, f: u32) -> NativeFn {
        self.funcs[f as usize]
    }

    /// Une entrée de plus pour `addr` ; vrai s'il faut compiler la région qui part de là.
    #[inline]
    pub fn note_entry(&mut self, addr: u64, code_len: usize) -> bool {
        if self.hot.len() < code_len {
            self.hot.resize(code_len, 0);
        }
        let Some(h) = self.hot.get_mut(addr as usize) else { return false };
        *h = h.saturating_add(1);
        *h == self.threshold
    }

    /// Compile la région qui part de `root` (une seule tentative par entrée).
    pub fn compile(&mut self, code: &[Instr], root: u64) {
        if !self.tried.insert(root) || self.entry(root).is_some() {
            return;
        }
        let Some(region) = Region::discover(code, root) else {
            self.stats.failed += 1;
            return;
        };
        if region.blocks.is_empty() {
            return;
        }
        let t0 = std::time::Instant::now();
        let size: u64 = region.blocks.iter().map(|b| b.len).sum();
        let r = self.emit(code, &region);
        self.stats.compile_us += t0.elapsed().as_micros() as u64;
        self.stats.largest = self.stats.largest.max(size);
        match r {
            Some(f) => {
                if self.entries.len() < code.len() {
                    self.entries.resize(code.len(), None);
                }
                for (i, b) in region.blocks.iter().enumerate() {
                    // un bloc vide (instruction rendue à l'interpréteur) n'a pas d'entrée native
                    if b.len > 0 && self.entries[b.start as usize].is_none() {
                        self.entries[b.start as usize] = Some((f, i as u32));
                    }
                }
                self.stats.regions += 1;
                self.stats.compiled_instructions += region.blocks.iter().map(|b| b.len).sum::<u64>();
            }
            None => self.stats.failed += 1,
        }
    }

    fn emit(&mut self, code: &[Instr], region: &Region) -> Option<u32> {
        let module = self.module.as_mut()?;
        let ptr = module.target_config().pointer_type();
        let mut ctx = module.make_context();
        ctx.func.signature.params.push(AbiParam::new(ptr));
        ctx.func.signature.params.push(AbiParam::new(types::I64));
        ctx.func.signature.returns.push(AbiParam::new(types::I64));
        self.next_name += 1;
        let id = module
            .declare_function(&format!("r{}_{}", region.root, self.next_name), Linkage::Local, &ctx.func.signature)
            .ok()?;
        {
            let mut b = FunctionBuilder::new(&mut ctx.func, &mut self.fctx);
            let mut g = Gen::new(&mut b, ptr, code, region);
            g.generate();
            b.seal_all_blocks();
            b.finalize();
        }
        if std::env::var_os("VM_JIT_DUMP").is_some() {
            eprintln!("{}", ctx.func.display());
        }
        if module.define_function(id, &mut ctx).is_err() {
            module.clear_context(&mut ctx);
            return None;
        }
        module.clear_context(&mut ctx);
        module.finalize_definitions().ok()?;
        let p = module.get_finalized_function(id);
        // SAFETY: fonction générée ci-dessus avec la signature `NativeFn` (pointeur, i64) -> i64.
        let f: NativeFn = unsafe { std::mem::transmute::<*const u8, NativeFn>(p) };
        self.funcs.push(f);
        Some(self.funcs.len() as u32 - 1)
    }
}

/// Effet sur la pile d'une instruction compilée : (valeurs à dépiler, variation, hauteur maximale
/// atteinte au-dessus de la hauteur d'avant).
fn effect(i: &Instr) -> (i64, i64, i64) {
    use Instr::*;
    match *i {
        Nop | Jump(_) => (0, 0, 0),
        Push(_) | Fp | LoadLocal(_) => (0, 1, 1),
        Pop | StoreLocal(_) | JmpIfTrue(_) | JmpIfFalse(_) => (1, -1, 0),
        Dup => (1, 1, 1),
        Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr | Shru | Eq | Neq | Gt | Gte | Lt | Lte => (2, -1, 0),
        AddOvf | SubOvf | MulOvf => (2, 0, 0),
        Neg | Not | Load | Load8 | Load16 | Load32 | Load8S | Load16S | Load32S => (1, 0, 0),
        Store | Store8 | Store16 | Store32 => (2, -2, 0),
        Alloc(k) => (0, k as i64, k as i64),
        Free(k) => (k as i64, -(k as i64), 0),
        Call { nargs, .. } => (nargs as i64, 3, 3),
        Ret(k) => (k as i64, 0, 0),
        _ => (0, 0, 0),
    }
}

/// Pour un bloc : profondeur de pile nécessaire à l'entrée (`sp - fp`) et place nécessaire
/// (`sp + place <= taille`), pour que chaque instruction ait ce qu'il lui faut.
fn stack_needs(block: &[Instr]) -> (u64, u64) {
    let (mut d, mut need, mut peak) = (0i64, 0i64, 0i64);
    for i in block {
        if matches!(i, Instr::Alloc(k) | Instr::Free(k) if *k > (1 << 40)) {
            return (u64::MAX / 4, u64::MAX / 4);
        }
        let (n, delta, p) = effect(i);
        need = need.max(n - d);
        peak = peak.max(d + p);
        d += delta;
    }
    (need.max(0) as u64, peak.max(0) as u64)
}

fn new_module() -> Option<JITModule> {
    let mut flags = settings::builder();
    flags.set("use_colocated_libcalls", "false").ok()?;
    flags.set("is_pic", "false").ok()?;
    flags
        .set("opt_level", std::env::var("VM_JIT_OPT").as_deref().unwrap_or("speed"))
        .ok()?;
    let isa = cranelift_native::builder().ok()?.finish(settings::Flags::new(flags)).ok()?;
    Some(JITModule::new(JITBuilder::with_isa(isa, default_libcall_names())))
}

/// Instructions compilées (les autres rendent la main à l'interpréteur).
fn compiled(i: &Instr) -> bool {
    use Instr::*;
    matches!(
        i,
        Nop | Push(_)
            | Pop
            | Dup
            | Fp
            | Add
            | Sub
            | Mul
            | Div
            | Mod
            | Neg
            | AddOvf
            | SubOvf
            | MulOvf
            | And
            | Or
            | Xor
            | Not
            | Shl
            | Shr
            | Shru
            | Eq
            | Neq
            | Gt
            | Gte
            | Lt
            | Lte
            | Jump(_)
            | JmpIfTrue(_)
            | JmpIfFalse(_)
            | Alloc(_)
            | Free(_)
            | LoadLocal(_)
            | StoreLocal(_)
            | Load
            | Load8
            | Load16
            | Load32
            | Load8S
            | Load16S
            | Load32S
            | Store
            | Store8
            | Store16
            | Store32
            | Call { .. }
            | Ret(_)
    )
}

#[derive(Debug, Clone)]
struct BlockInfo {
    start: u64,
    /// Instructions compilées du bloc.
    len: u64,
    /// Après les `len` instructions : continuer au bloc suivant (`Some(ip)`), ou le bloc se termine
    /// par un saut, un appel, un retour, ou une instruction rendue à l'interpréteur (`None`).
    fallthrough: Option<u64>,
}

struct Region {
    root: u64,
    blocks: Vec<BlockInfo>,
}

impl Region {
    /// Débuts de blocs atteints depuis `root` : cibles de sauts, suites des branches, retours
    /// d'appel, instruction qui suit une instruction rendue à l'interpréteur.
    fn discover(code: &[Instr], root: u64) -> Option<Region> {
        let n = code.len() as u64;
        if root >= n {
            return None;
        }
        let mut starts: BTreeSet<u64> = BTreeSet::new();
        let mut work = vec![root];
        let mut seen = 0usize;
        while let Some(s) = work.pop() {
            if s >= n || starts.contains(&s) {
                continue;
            }
            if seen > MAX_REGION {
                continue;
            }
            starts.insert(s);
            let mut ip = s;
            loop {
                seen += 1;
                let i = &code[ip as usize];
                match i {
                    Instr::Jump(t) => {
                        work.push(*t);
                        break;
                    }
                    Instr::JmpIfTrue(t) | Instr::JmpIfFalse(t) => {
                        work.push(*t);
                        work.push(ip + 1);
                        break;
                    }
                    Instr::Call { .. } => {
                        work.push(ip + 1);
                        break;
                    }
                    Instr::Ret(_) => break,
                    _ if !compiled(i) => {
                        work.push(ip + 1);
                        break;
                    }
                    _ => {}
                }
                ip += 1;
                if ip >= n {
                    break;
                }
                if starts.contains(&ip) {
                    break;
                }
            }
        }
        // découpe : un bloc va de son début au prochain début ou au premier terminateur
        let list: Vec<u64> = starts.iter().copied().collect();
        let mut blocks = Vec::new();
        for (k, &s) in list.iter().enumerate() {
            let next = list.get(k + 1).copied().unwrap_or(n);
            let mut ip = s;
            let mut fallthrough = None;
            loop {
                if ip >= n {
                    break;
                }
                let i = &code[ip as usize];
                if !compiled(i) {
                    break;
                }
                ip += 1;
                if matches!(
                    i,
                    Instr::Jump(_) | Instr::JmpIfTrue(_) | Instr::JmpIfFalse(_) | Instr::Call { .. } | Instr::Ret(_)
                ) {
                    if matches!(i, Instr::JmpIfTrue(_) | Instr::JmpIfFalse(_)) && ip < n {
                        fallthrough = Some(ip);
                    }
                    break;
                }
                if ip == next {
                    fallthrough = Some(ip);
                    break;
                }
            }
            blocks.push(BlockInfo {
                start: s,
                len: ip - s,
                fallthrough,
            });
        }
        Some(Region { root, blocks })
    }
}

/// Génération d'une région.
struct Gen<'a, 'b> {
    b: &'a mut FunctionBuilder<'b>,
    ptr: Type,
    code: &'a [Instr],
    region: &'a Region,
    ctxp: Value,
    mem: Value,
    mem_len: Value,
    sp: Variable,
    fp: Variable,
    countdown: Variable,
    blocks: BTreeMap<u64, Block>,
    /// Sortie commune : paramètres (ip, compte à rebours, code) ; sp et fp par les variables.
    exit: Block,
    /// Bloc en cours vérifié d'un coup (profondeur et place de pile) : pas de garde par instruction.
    prechecked: bool,
    /// Accès aux octets (adresses quelconques, sans alignement).
    byte_flags: MemFlags,
    /// Valeurs connues au sommet de la pile dans le bloc en cours (aussi écrites en mémoire).
    cache: Vec<Value>,
    /// Fin (compilée) du bloc en cours : pour rendre au compte à rebours les instructions non faites.
    block_end: u64,
    flags: MemFlags,
}

impl<'a, 'b> Gen<'a, 'b> {
    fn new(b: &'a mut FunctionBuilder<'b>, ptr: Type, code: &'a [Instr], region: &'a Region) -> Self {
        let sp = b.declare_var(types::I64);
        let fp = b.declare_var(types::I64);
        let countdown = b.declare_var(types::I64);
        let dummy = Value::from_u32(0);
        Gen {
            b,
            ptr,
            code,
            region,
            ctxp: dummy,
            mem: dummy,
            mem_len: dummy,
            sp,
            fp,
            countdown,
            blocks: BTreeMap::new(),
            exit: Block::from_u32(0),
            prechecked: false,
            cache: Vec::new(),
            block_end: 0,
            flags: MemFlags::trusted(),
            byte_flags: {
                let mut f = MemFlags::new();
                f.set_notrap();
                f
            },
        }
    }

    fn generate(&mut self) {
        let entry = self.b.create_block();
        self.b.append_block_params_for_function_params(entry);
        self.b.switch_to_block(entry);
        let params = self.b.block_params(entry).to_vec();
        self.ctxp = params[0];
        let which = params[1];
        let f = self.flags;
        self.mem = self.b.ins().load(self.ptr, f, self.ctxp, OFF_MEM);
        self.mem_len = self.b.ins().load(types::I64, f, self.ctxp, OFF_LEN);
        let sp = self.b.ins().load(types::I64, f, self.ctxp, OFF_SP);
        let fp = self.b.ins().load(types::I64, f, self.ctxp, OFF_FP);
        let cd = self.b.ins().load(types::I64, f, self.ctxp, OFF_COUNTDOWN);
        self.b.def_var(self.sp, sp);
        self.b.def_var(self.fp, fp);
        self.b.def_var(self.countdown, cd);
        for bl in &self.region.blocks {
            let blk = self.b.create_block();
            self.blocks.insert(bl.start, blk);
        }
        self.exit = self.b.create_block();
        self.b.append_block_param(self.exit, types::I64);
        self.b.append_block_param(self.exit, types::I64);
        self.b.append_block_param(self.exit, types::I64);
        // table d'entrées : numéro de bloc -> bloc
        let calls: Vec<_> = self
            .region
            .blocks
            .iter()
            .map(|bl| self.b.func.dfg.block_call(self.blocks[&bl.start], &[]))
            .collect();
        // défaut : un appel de bloc à part (le constructeur SSA complète chaque liste d'arguments)
        let first = self.blocks[&self.region.blocks[0].start];
        let def = self.b.func.dfg.block_call(first, &[]);
        let jt = self.b.create_jump_table(JumpTableData::new(def, &calls));
        let idx = self.b.ins().ireduce(types::I32, which);
        self.b.ins().br_table(idx, jt);
        let blocks = self.region.blocks.clone();
        for bl in &blocks {
            self.gen_block(bl);
        }
        // sortie commune : état écrit, code rendu
        self.b.switch_to_block(self.exit);
        let ps = self.b.block_params(self.exit).to_vec();
        let f = self.flags;
        let sp = self.sp();
        let fp = self.fp();
        self.b.ins().store(f, sp, self.ctxp, OFF_SP);
        self.b.ins().store(f, fp, self.ctxp, OFF_FP);
        self.b.ins().store(f, ps[0], self.ctxp, OFF_IP);
        self.b.ins().store(f, ps[1], self.ctxp, OFF_COUNTDOWN);
        self.b.ins().return_(&[ps[2]]);
    }

    // --- accès à la pile (cellules) ---
    fn cell_addr(&mut self, cell: Value) -> Value {
        let off = self.b.ins().ishl_imm(cell, 3);
        let off = if self.ptr == types::I64 {
            off
        } else {
            self.b.ins().ireduce(self.ptr, off)
        };
        self.b.ins().iadd(self.mem, off)
    }
    fn read_cell(&mut self, cell: Value) -> Value {
        let a = self.cell_addr(cell);
        self.b.ins().load(types::I64, self.flags, a, 0)
    }
    fn write_cell(&mut self, cell: Value, v: Value) {
        let a = self.cell_addr(cell);
        self.b.ins().store(self.flags, v, a, 0);
    }
    fn sp(&mut self) -> Value {
        self.b.use_var(self.sp)
    }
    fn fp(&mut self) -> Value {
        self.b.use_var(self.fp)
    }

    /// Rend la main à l'interpréteur avant l'instruction `ip` (état d'avant l'instruction) si
    /// `cond` est vrai.
    fn guard_exit(&mut self, cond: Value, ip: u64) {
        let cont = self.b.create_block();
        // instructions du bloc pas encore faites : rendues au compte à rebours
        let undone = (self.block_end - ip) as i64;
        let cd = self.b.use_var(self.countdown);
        let cd = self.b.ins().iadd_imm(cd, undone);
        let ipv = self.b.ins().iconst(types::I64, ip as i64);
        let r = self.b.ins().iconst(types::I64, EXIT_INTERP as i64);
        let exit = self.exit;
        self.b.ins().brif(cond, exit, &[ipv.into(), cd.into(), r.into()], cont, &[]);
        self.b.switch_to_block(cont);
    }

    /// Écrit l'état et rend `code`.
    fn leave(&mut self, ip: u64, countdown: Value, code: u64) {
        let ipv = self.b.ins().iconst(types::I64, ip as i64);
        self.leave_to(ipv, countdown, code);
    }
    fn leave_to(&mut self, ip: Value, countdown: Value, code: u64) {
        let r = self.b.ins().iconst(types::I64, code as i64);
        let exit = self.exit;
        self.b.ins().jump(exit, &[ip.into(), countdown.into(), r.into()]);
    }

    /// Même chose avec un `ip` calculé (retours).
    fn leave_dyn(&mut self, ip: Value, code: u64) {
        let cd = self.b.use_var(self.countdown);
        self.leave_to(ip, cd, code);
    }

    /// `n` valeurs dépilables (sp - fp >= n), sinon interpréteur.
    fn need(&mut self, n: u64, ip: u64) {
        if n == 0 || self.prechecked {
            return;
        }
        let sp = self.sp();
        let fp = self.fp();
        let depth = self.b.ins().isub(sp, fp);
        let bad = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, depth, n as i64);
        self.guard_exit(bad, ip);
    }
    /// Place pour `n` cellules (sp + n <= mem_len), sinon interpréteur.
    fn room(&mut self, n: u64, ip: u64) {
        if self.prechecked {
            return;
        }
        let sp = self.sp();
        let end = self.b.ins().iadd_imm(sp, n as i64);
        let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThan, end, self.mem_len);
        self.guard_exit(bad, ip);
    }

    /// Dépile (après `need`).
    fn pop(&mut self) -> Value {
        let sp = self.sp();
        let nsp = self.b.ins().iadd_imm(sp, -1);
        self.b.def_var(self.sp, nsp);
        match self.cache.pop() {
            Some(v) => v,
            None => self.read_cell(nsp),
        }
    }
    /// Empile (après `room`).
    fn push(&mut self, v: Value) {
        let sp = self.sp();
        self.write_cell(sp, v);
        let nsp = self.b.ins().iadd_imm(sp, 1);
        self.b.def_var(self.sp, nsp);
        self.cache.push(v);
    }
    /// Valeur à `depth` sous le sommet (0 = sommet), sans dépiler (après `need`).
    fn peek(&mut self, depth: usize) -> Value {
        if depth < self.cache.len() {
            return self.cache[self.cache.len() - 1 - depth];
        }
        let sp = self.sp();
        let c = self.b.ins().iadd_imm(sp, -(depth as i64) - 1);
        self.read_cell(c)
    }

    fn gen_block(&mut self, bl: &BlockInfo) {
        let blk = self.blocks[&bl.start];
        self.b.switch_to_block(blk);
        self.cache.clear();
        self.block_end = bl.start + bl.len;
        if bl.len == 0 {
            // bloc vide : l'instruction du début est rendue à l'interpréteur
            let cd = self.b.use_var(self.countdown);
            self.leave(bl.start, cd, EXIT_INTERP);
            return;
        }
        // compte exact : le bloc entier ou l'interpréteur
        let cd = self.b.use_var(self.countdown);
        let short = self.b.ins().icmp_imm(IntCC::UnsignedLessThanOrEqual, cd, bl.len as i64);
        let exit = self.b.create_block();
        let go = self.b.create_block();
        self.b.ins().brif(short, exit, &[], go, &[]);
        self.b.switch_to_block(exit);
        let cd2 = self.b.use_var(self.countdown);
        self.leave(bl.start, cd2, EXIT_INTERP);
        self.b.switch_to_block(go);
        let cd3 = self.b.use_var(self.countdown);
        let ncd = self.b.ins().iadd_imm(cd3, -(bl.len as i64));
        self.b.def_var(self.countdown, ncd);
        // pile : profondeur et place de tout le bloc vérifiées ici (échec : l'interpréteur reprend
        // au début du bloc et s'arrête à la bonne instruction)
        self.prechecked = false;
        self.block_end = bl.start + bl.len;
        let (need, peak) = stack_needs(&self.code[bl.start as usize..(bl.start + bl.len) as usize]);
        self.need(need, bl.start);
        self.room(peak, bl.start);
        self.prechecked = true;

        let mut ip = bl.start;
        let end = bl.start + bl.len;
        while ip < end {
            let i = self.code[ip as usize];
            let terminated = self.gen_instr(i, ip);
            ip += 1;
            if terminated {
                return;
            }
        }
        match bl.fallthrough {
            Some(next) => {
                let t = self.target_block(next);
                self.b.ins().jump(t, &[]);
            }
            None => {
                // le bloc s'arrête avant une instruction non compilée : l'interpréteur la fait
                let cd = self.b.use_var(self.countdown);
                self.leave(end, cd, EXIT_INTERP);
            }
        }
    }

    fn target_block(&mut self, ip: u64) -> Block {
        match self.blocks.get(&ip) {
            Some(b) => *b,
            None => {
                // hors de la région (fin du code) : bloc de sortie
                let b = self.b.create_block();
                let cur = self.b.current_block();
                self.b.switch_to_block(b);
                let cd = self.b.use_var(self.countdown);
                self.leave(ip, cd, EXIT_DISPATCH);
                if let Some(c) = cur {
                    self.b.switch_to_block(c);
                }
                b
            }
        }
    }

    fn bool64(&mut self, c: Value) -> Value {
        self.b.ins().uextend(types::I64, c)
    }

    /// Code d'une instruction ; vrai si elle termine le bloc (saut, appel, retour).
    fn gen_instr(&mut self, i: Instr, ip: u64) -> bool {
        use Instr::*;
        let n = self.code.len() as u64;
        match i {
            Nop => {}
            Push(v) => {
                self.room(1, ip);
                let c = self.b.ins().iconst(types::I64, v as i64);
                self.push(c);
            }
            Pop => {
                self.need(1, ip);
                self.pop();
            }
            Dup => {
                self.need(1, ip);
                self.room(1, ip);
                let v = self.peek(0);
                self.push(v);
            }
            Fp => {
                self.room(1, ip);
                let fp = self.fp();
                self.push(fp);
            }
            Add | Sub | Mul => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let (r, of) = match i {
                    Add => self.b.ins().sadd_overflow(av, bv),
                    Sub => self.b.ins().ssub_overflow(av, bv),
                    _ => self.b.ins().smul_overflow(av, bv),
                };
                self.guard_exit(of, ip);
                self.pop();
                self.pop();
                self.push(r);
            }
            AddOvf | SubOvf | MulOvf => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let (r, of) = match i {
                    AddOvf => self.b.ins().sadd_overflow(av, bv),
                    SubOvf => self.b.ins().ssub_overflow(av, bv),
                    _ => self.b.ins().smul_overflow(av, bv),
                };
                // pas de place à prendre en plus : 2 dépilés, 2 empilés
                self.pop();
                self.pop();
                self.push(r);
                let f = self.bool64(of);
                self.push(f);
            }
            Div | Mod => {
                self.need(2, ip);
                let bv = self.peek(0);
                let av = self.peek(1);
                let zero = self.b.ins().icmp_imm(IntCC::Equal, bv, 0);
                self.guard_exit(zero, ip);
                let m1 = self.b.ins().icmp_imm(IntCC::Equal, bv, -1);
                let min = self.b.ins().icmp_imm(IntCC::Equal, av, i64::MIN);
                let of = self.b.ins().band(m1, min);
                self.guard_exit(of, ip);
                let r = if i == Div {
                    self.b.ins().sdiv(av, bv)
                } else {
                    self.b.ins().srem(av, bv)
                };
                self.pop();
                self.pop();
                self.push(r);
            }
            Neg => {
                self.need(1, ip);
                let av = self.peek(0);
                let min = self.b.ins().icmp_imm(IntCC::Equal, av, i64::MIN);
                self.guard_exit(min, ip);
                let r = self.b.ins().ineg(av);
                self.pop();
                self.push(r);
            }
            And | Or | Xor | Eq | Neq | Gt | Gte | Lt | Lte => {
                self.need(2, ip);
                let bv = self.pop();
                let av = self.pop();
                let r = match i {
                    And => self.b.ins().band(av, bv),
                    Or => self.b.ins().bor(av, bv),
                    Xor => self.b.ins().bxor(av, bv),
                    _ => {
                        let cc = match i {
                            Eq => IntCC::Equal,
                            Neq => IntCC::NotEqual,
                            Gt => IntCC::SignedGreaterThan,
                            Gte => IntCC::SignedGreaterThanOrEqual,
                            Lt => IntCC::SignedLessThan,
                            _ => IntCC::SignedLessThanOrEqual,
                        };
                        let c = self.b.ins().icmp(cc, av, bv);
                        self.bool64(c)
                    }
                };
                self.push(r);
            }
            Not => {
                self.need(1, ip);
                let av = self.pop();
                let c = self.b.ins().icmp_imm(IntCC::Equal, av, 0);
                let r = self.bool64(c);
                self.push(r);
            }
            Shl | Shr | Shru => {
                self.need(2, ip);
                let nv = self.peek(0);
                let big = self.b.ins().icmp_imm(IntCC::UnsignedGreaterThanOrEqual, nv, 64);
                self.guard_exit(big, ip);
                let av = self.peek(1);
                let r = match i {
                    Shl => self.b.ins().ishl(av, nv),
                    Shr => self.b.ins().sshr(av, nv),
                    _ => self.b.ins().ushr(av, nv),
                };
                self.pop();
                self.pop();
                self.push(r);
            }
            Jump(t) => {
                if t >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                let tb = self.target_block(t);
                self.b.ins().jump(tb, &[]);
                return true;
            }
            JmpIfTrue(t) | JmpIfFalse(t) => {
                self.need(1, ip);
                if t >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                let c = self.pop();
                let tb = self.target_block(t);
                let fb = self.target_block(ip + 1);
                if matches!(i, JmpIfTrue(_)) {
                    self.b.ins().brif(c, tb, &[], fb, &[]);
                } else {
                    self.b.ins().brif(c, fb, &[], tb, &[]);
                }
                return true;
            }
            Alloc(k) => {
                // sp + k <= mem_len (sans débordement : k petit, sinon interpréteur)
                if k > (1 << 40) {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                self.room(k, ip);
                let sp = self.sp();
                for j in 0..k.min(16) {
                    let c = self.b.ins().iadd_imm(sp, j as i64);
                    let z = self.b.ins().iconst(types::I64, 0);
                    self.write_cell(c, z);
                }
                if k > 16 {
                    // boucle de mise à zéro
                    let head = self.b.create_block();
                    let body = self.b.create_block();
                    let done = self.b.create_block();
                    let start = self.b.ins().iadd_imm(sp, 16);
                    let end = self.b.ins().iadd_imm(sp, k as i64);
                    let cur = self.b.append_block_param(head, types::I64);
                    self.b.ins().jump(head, &[start.into()]);
                    self.b.switch_to_block(head);
                    let more = self.b.ins().icmp(IntCC::UnsignedLessThan, cur, end);
                    self.b.ins().brif(more, body, &[], done, &[]);
                    self.b.switch_to_block(body);
                    let z = self.b.ins().iconst(types::I64, 0);
                    self.write_cell(cur, z);
                    let nx = self.b.ins().iadd_imm(cur, 1);
                    self.b.ins().jump(head, &[nx.into()]);
                    self.b.switch_to_block(done);
                }
                let nsp = self.b.ins().iadd_imm(sp, k as i64);
                self.b.def_var(self.sp, nsp);
                self.cache.clear();
            }
            Free(k) => {
                self.need(k, ip);
                let sp = self.sp();
                let nsp = self.b.ins().iadd_imm(sp, -(k as i64));
                self.b.def_var(self.sp, nsp);
                let keep = self.cache.len().saturating_sub(k as usize);
                self.cache.truncate(keep);
            }
            LoadLocal(k) => {
                self.room(1, ip);
                let a = self.local_addr(k, ip);
                let v = self.read_cell(a);
                self.push(v);
            }
            StoreLocal(k) => {
                self.need(1, ip);
                // l'adresse est validée avant de toucher à la pile (l'interpréteur dépile d'abord,
                // mais une erreur arrête tout : l'état d'avant suffit)
                let a = self.local_addr_after_pop(k, ip);
                let v = self.pop();
                self.write_cell(a, v);
                // une valeur du cache peut désigner cette cellule : on l'oublie
                self.cache.clear();
            }
            Load | Load8 | Load16 | Load32 | Load8S | Load16S | Load32S => {
                self.need(1, ip);
                let (w, signed) = match i {
                    Load => (8, false),
                    Load8 => (1, false),
                    Load16 => (2, false),
                    Load32 => (4, false),
                    Load8S => (1, true),
                    Load16S => (2, true),
                    _ => (4, true),
                };
                let a = self.peek(0);
                self.check_below_sp(a, w, ip);
                let p = self.byte_addr(a);
                let f = self.byte_flags;
                let v = match (w, signed) {
                    (8, _) => self.b.ins().load(types::I64, f, p, 0),
                    (1, false) => self.b.ins().uload8(types::I64, f, p, 0),
                    (2, false) => self.b.ins().uload16(types::I64, f, p, 0),
                    (4, false) => self.b.ins().uload32(f, p, 0),
                    (1, true) => self.b.ins().sload8(types::I64, f, p, 0),
                    (2, true) => self.b.ins().sload16(types::I64, f, p, 0),
                    _ => self.b.ins().sload32(f, p, 0),
                };
                self.pop();
                self.push(v);
            }
            Store | Store8 | Store16 | Store32 => {
                self.need(2, ip);
                let w = match i {
                    Store => 8,
                    Store8 => 1,
                    Store16 => 2,
                    _ => 4,
                };
                let v = self.peek(0);
                let a = self.peek(1);
                // borne : sp d'avant l'instruction (l'interpréteur dépile v et a avant de vérifier)
                self.check_below_sp_minus(a, w, 2, ip);
                let p = self.byte_addr(a);
                let f = self.byte_flags;
                match w {
                    8 => {
                        self.b.ins().store(f, v, p, 0);
                    }
                    1 => {
                        self.b.ins().istore8(f, v, p, 0);
                    }
                    2 => {
                        self.b.ins().istore16(f, v, p, 0);
                    }
                    _ => {
                        self.b.ins().istore32(f, v, p, 0);
                    }
                }
                self.pop();
                self.pop();
                // la mémoire écrite peut être une cellule de pile connue du cache
                self.cache.clear();
            }
            Call { addr, nargs } => {
                if addr >= n {
                    let cd = self.b.use_var(self.countdown);
                    let undone = self.b.ins().iadd_imm(cd, (self.block_end - ip) as i64);
                    self.leave(ip, undone, EXIT_INTERP);
                    return true;
                }
                self.need(nargs, ip);
                self.room(3, ip);
                let ret = self.b.ins().iconst(types::I64, (ip + 1) as i64);
                let fp = self.fp();
                let nv = self.b.ins().iconst(types::I64, nargs as i64);
                self.push(ret);
                self.push(fp);
                self.push(nv);
                let sp = self.sp();
                self.b.def_var(self.fp, sp);
                let cd = self.b.use_var(self.countdown);
                self.leave(addr, cd, EXIT_DISPATCH);
                return true;
            }
            Ret(k) => {
                self.gen_ret(k, ip);
                return true;
            }
            _ => unreachable!("instruction non compilée : {i:?}"),
        }
        false
    }

    fn gen_ret(&mut self, k: u64, ip: u64) {
        let fp = self.fp();
        // fp == 0 (NoFrame), cadre d'interruption, fp < 3 : interpréteur
        let z = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, fp, 3);
        self.guard_exit(z, ip);
        let fp = self.fp();
        let irq = self.b.ins().load(types::I64, self.flags, self.ctxp, OFF_IRQ);
        let is_irq = self.b.ins().icmp(IntCC::Equal, fp, irq);
        self.guard_exit(is_irq, ip);
        self.need(k, ip);
        let fp = self.fp();
        let c1 = self.b.ins().iadd_imm(fp, -1);
        let nargs = self.read_cell(c1);
        let c2 = self.b.ins().iadd_imm(fp, -2);
        let old_fp = self.read_cell(c2);
        let c3 = self.b.ins().iadd_imm(fp, -3);
        let ret_ip = self.read_cell(c3);
        // nargs <= fp - 3 (sinon cadre abîmé : interpréteur)
        let lim = self.b.ins().iadd_imm(fp, -3);
        let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThan, nargs, lim);
        self.guard_exit(bad, ip);
        let fp = self.fp();
        let base = self.b.ins().iadd_imm(fp, -3);
        let new_sp = self.b.ins().isub(base, nargs);
        // valeurs rendues : de sp-k..sp vers new_sp.. (vers le bas : copie croissante)
        let sp = self.sp();
        let mut vals = Vec::new();
        for j in 0..k {
            let off = k - j;
            let v = if (off as usize) <= self.cache.len() {
                self.cache[self.cache.len() - off as usize]
            } else {
                let c = self.b.ins().iadd_imm(sp, -(off as i64));
                self.read_cell(c)
            };
            vals.push(v);
        }
        for (j, v) in vals.iter().enumerate() {
            let c = self.b.ins().iadd_imm(new_sp, j as i64);
            self.write_cell(c, *v);
        }
        let fsp = self.b.ins().iadd_imm(new_sp, k as i64);
        self.b.def_var(self.sp, fsp);
        self.b.def_var(self.fp, old_fp);
        self.cache.clear();
        self.leave_dyn(ret_ip, EXIT_DISPATCH);
    }

    /// Cellule de `LoadLocal(k)` (validée : k >= 0 : fp + k < sp ; k < 0 : fp != 0, |k| <= nargs).
    fn local_addr(&mut self, k: i64, ip: u64) -> Value {
        let fp = self.fp();
        if k >= 0 {
            let a = self.b.ins().iadd_imm(fp, k);
            let sp = self.sp();
            let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThanOrEqual, a, sp);
            self.guard_exit(bad, ip);
            a
        } else {
            let z = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, fp, 3);
            self.guard_exit(z, ip);
            let fp = self.fp();
            let c1 = self.b.ins().iadd_imm(fp, -1);
            let nargs = self.read_cell(c1);
            let bad = self.b.ins().icmp_imm(IntCC::UnsignedLessThan, nargs, k.unsigned_abs() as i64);
            self.guard_exit(bad, ip);
            let fp = self.fp();
            self.b.ins().iadd_imm(fp, -3 - k.unsigned_abs() as i64)
        }
    }
    /// Même chose pour `StoreLocal` : l'interpréteur valide après avoir dépilé la valeur (sp - 1).
    fn local_addr_after_pop(&mut self, k: i64, ip: u64) -> Value {
        if k >= 0 {
            let fp = self.fp();
            let a = self.b.ins().iadd_imm(fp, k);
            let sp = self.sp();
            let sp1 = self.b.ins().iadd_imm(sp, -1);
            let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThanOrEqual, a, sp1);
            self.guard_exit(bad, ip);
            a
        } else {
            self.local_addr(k, ip)
        }
    }

    /// `addr + w <= sp * 8` (sp d'avant l'instruction, moins `pops` valeurs dépilées d'abord).
    fn check_below_sp(&mut self, a: Value, w: u64, ip: u64) {
        self.check_below_sp_minus(a, w, 1, ip)
    }
    fn check_below_sp_minus(&mut self, a: Value, w: u64, pops: i64, ip: u64) {
        let sp = self.sp();
        let spp = self.b.ins().iadd_imm(sp, -pops);
        let limit = self.b.ins().ishl_imm(spp, 3);
        let wv = self.b_iconst(w as i64);
        let (end, of) = self.b.ins().uadd_overflow(a, wv);
        self.guard_exit(of, ip);
        let bad = self.b.ins().icmp(IntCC::UnsignedGreaterThan, end, limit);
        self.guard_exit(bad, ip);
    }
    fn b_iconst(&mut self, v: i64) -> Value {
        self.b.ins().iconst(types::I64, v)
    }
    fn byte_addr(&mut self, a: Value) -> Value {
        let a = if self.ptr == types::I64 {
            a
        } else {
            self.b.ins().ireduce(self.ptr, a)
        };
        self.b.ins().iadd(self.mem, a)
    }
}

impl Vm {
    /// Active (ou coupe) le JIT pour `run` ; `threshold` : entrées interprétées avant compilation.
    /// Faux si le JIT n'est pas disponible sur cette machine.
    pub fn set_jit(&mut self, on: bool) -> bool {
        self.set_jit_threshold(on, DEFAULT_THRESHOLD)
    }
    pub fn set_jit_threshold(&mut self, on: bool, threshold: u32) -> bool {
        if !on {
            self.jit = None;
            return true;
        }
        self.jit = Jit::new(threshold.max(1)).map(Box::new);
        self.jit.is_some()
    }
    /// Réglage par l'environnement : `VM_JIT=1` active le JIT (`0` : le coupe), `VM_JIT_THRESHOLD`
    /// = seuil de compilation. Sans `VM_JIT`, rien ne change.
    pub fn apply_jit_env(&mut self) {
        if let Ok(v) = std::env::var("VM_JIT") {
            let t = std::env::var("VM_JIT_THRESHOLD")
                .ok()
                .and_then(|t| t.parse().ok())
                .unwrap_or(DEFAULT_THRESHOLD);
            self.set_jit_threshold(v != "0", t);
        }
    }
    pub fn jit_enabled(&self) -> bool {
        self.jit.is_some()
    }
    pub fn jit_stats(&self) -> Option<JitStats> {
        self.jit.as_ref().map(|j| j.stats.clone())
    }
    /// Le code a changé : le code natif est jeté.
    pub(crate) fn jit_flush(&mut self) {
        if let Some(j) = &mut self.jit {
            j.flush();
        }
    }

    /// Boucle du JIT : code natif aux entrées compilées, interpréteur ailleurs.
    pub(crate) fn run_jit(&mut self) -> Result<(), VmError> {
        let mut ctx = JitCtx {
            mem: self.mem.base_ptr(),
            mem_len: self.mem.len() as u64,
            sp: 0,
            fp: 0,
            ip: 0,
            countdown: 0,
            irq_fp: u64::MAX,
        };
        loop {
            let entry = match &self.jit {
                Some(j) => j.entry(self.ip),
                None => return self.run_interp(),
            };
            if let Some((f, block)) = entry {
                let native = self.jit.as_ref().unwrap().native(f);
                ctx.mem = self.mem.base_ptr();
                ctx.sp = self.sp;
                ctx.fp = self.fp;
                ctx.ip = self.ip;
                ctx.countdown = self.countdown;
                ctx.irq_fp = self.irq_fps.last().copied().unwrap_or(u64::MAX);
                // SAFETY: code produit par `Jit::emit` pour ce code et cette mémoire ; il ne lit et
                // n'écrit qu'après les vérifications de bornes de la VM (mmap stable).
                let code = unsafe { native(&mut ctx, block as u64) };
                self.sp = ctx.sp;
                self.fp = ctx.fp;
                self.ip = ctx.ip;
                self.countdown = ctx.countdown;
                if let Some(j) = &mut self.jit {
                    j.stats.native_calls += 1;
                }
                if code == EXIT_DISPATCH {
                    self.jit_note(self.ip);
                    continue;
                }
            }
            // une instruction interprétée (celle que le code natif a rendue, ou hors du code natif) ;
            // entrées chaudes : cibles d'appels, points de retour, cibles des sauts arrière
            let before = self.ip;
            let instr = self.code.get(before as usize).copied();
            if self.step()? == super::Status::Halted {
                if std::env::var_os("VM_JIT_STATS").is_some() {
                    eprintln!("jit: {:?}", self.jit.as_ref().map(|j| &j.stats));
                }
                return Ok(());
            }
            match instr {
                Some(Instr::Call { .. } | Instr::CallIndirect { .. } | Instr::Ret(_)) => self.jit_note(self.ip),
                Some(Instr::Jump(_) | Instr::JmpIfTrue(_) | Instr::JmpIfFalse(_)) if self.ip <= before => self.jit_note(self.ip),
                _ => {}
            }
        }
    }

    /// Une entrée de plus à `ip` (appel, retour, saut arrière) : compilation au seuil.
    fn jit_note(&mut self, ip: u64) {
        let Some(j) = &mut self.jit else { return };
        if j.entry(ip).is_some() {
            return;
        }
        if j.note_entry(ip, self.code.len()) {
            j.compile(&self.code, ip);
        }
    }
}

use crate::error::VmError;
