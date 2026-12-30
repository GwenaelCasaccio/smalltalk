//! JIT des instructions de la VM qui produit du WASM (plan WASM, étape 3 ; cible wasm32 sans la
//! feature `native`). Même contrat que le JIT Cranelift (`jit.rs`) — **l'interpréteur est
//! l'oracle** : mêmes sorties, mêmes erreurs, même compte d'instructions.
//!
//! Une **région** (les blocs atteints depuis une entrée chaude) devient une fonction WASM
//! `(ctx: i32, bloc: i32) -> i32` : une boucle et un `br_table` sur le numéro de bloc ; chaque
//! début de bloc est une entrée. Le module est compilé et instancié par l'hôte (import
//! `vmjit.compile` : JavaScript, `wasm/wasi-run.mjs` et `web/www/wasi.js`) sur la mémoire du module
//! principal, et sa fonction posée dans la table de fonctions du module principal : son indice est
//! un pointeur de fonction Rust.
//!
//! Exactitude : la pile de la VM reste en mémoire (écrite au fil de l'eau) ; à l'entrée d'un bloc
//! de `n` instructions, si le compte à rebours `<= n` la main revient à l'interpréteur (fin de
//! tranche, interruption à livrer), sinon il est décompté d'un coup ; toute garde qui échoue
//! (pile, débordement, décalage, adresse) et toute instruction non compilée rendent la main à
//! l'interpréteur **avant** l'instruction, état exact (compte à rebours rendu) : il l'exécute
//! lui-même. `Call`, `CallIndirect` et `Ret` sont faits ici (cadre construit ou défait), puis saut
//! au bloc visé s'il est dans la région, sinon retour à la boucle du JIT (`EXIT_DISPATCH`), qui
//! entre dans la région de la cible ; un retour d'interruption passe par l'interpréteur. Les
//! instructions système passent par l'interpréteur.

use super::Vm;
use crate::error::VmError;
use crate::instr::Instr;
use crate::sys::HashMap;
use alloc::collections::{BTreeMap, BTreeSet};

/// Seuil par défaut : entrées (appels, retours, sauts arrière) interprétées avant la compilation
/// d'une région (compiler du WASM coûte peu : plus bas que pour Cranelift).
pub const DEFAULT_THRESHOLD: u32 = 200;
/// Instructions parcourues au plus par région.
const MAX_REGION: usize = 2000;

/// Statistiques (tests).
#[derive(Debug, Default, Clone)]
pub struct JitStats {
    pub regions: u64,
    pub compiled_instructions: u64,
    pub failed: u64,
    pub native_calls: u64,
    pub interp_steps: u64,
    /// Instructions non compilées faites par `jit_step` sans quitter le code produit.
    pub helper_steps: u64,
    /// Instructions faites par l'interpréteur dans la boucle du JIT, par mnémonique
    /// (`VM_JIT_STATS=1` seulement).
    pub exits: BTreeMap<String, u64>,
}

/// État partagé avec le code produit (disposition lue par lui : `OFF_*`).
#[repr(C)]
struct Ctx {
    mem: u64,
    mem_len: u64,
    sp: u64,
    fp: u64,
    ip: u64,
    countdown: u64,
    /// `fp` du cadre d'interruption en cours (`u64::MAX` si aucun) : son `Ret` passe par
    /// l'interpréteur (IF rétabli, valeurs jetées).
    irq_fp: u64,
    /// Taille du code (borne de `CallIndirect`).
    code_len: u64,
    /// La VM et l'indice de table de `jit_step` (instruction non compilée faite par
    /// l'interpréteur sans quitter le code produit).
    vm: u64,
    step_fn: u64,
}
const OFF_MEM: u32 = 0;
const OFF_LEN: u32 = 8;
const OFF_SP: u32 = 16;
const OFF_FP: u32 = 24;
const OFF_IP: u32 = 32;
const OFF_CD: u32 = 40;
const OFF_IRQ: u32 = 48;
const OFF_CODE_LEN: u32 = 56;
const OFF_STEP: u32 = 72;
const _: () = {
    use core::mem::offset_of;
    assert!(offset_of!(Ctx, mem) == OFF_MEM as usize);
    assert!(offset_of!(Ctx, mem_len) == OFF_LEN as usize);
    assert!(offset_of!(Ctx, sp) == OFF_SP as usize);
    assert!(offset_of!(Ctx, fp) == OFF_FP as usize);
    assert!(offset_of!(Ctx, ip) == OFF_IP as usize);
    assert!(offset_of!(Ctx, countdown) == OFF_CD as usize);
    assert!(offset_of!(Ctx, irq_fp) == OFF_IRQ as usize);
    assert!(offset_of!(Ctx, code_len) == OFF_CODE_LEN as usize);
    assert!(offset_of!(Ctx, step_fn) == OFF_STEP as usize);
};
/// Valeurs de retour copiées en ligne au plus (au-delà : `Ret` par l'interpréteur).
const MAX_RET: u64 = 8;
/// `Alloc` compilé jusqu'à cette taille (cellules).
const MAX_ALLOC: u64 = 1 << 20;
/// `JumpTable` compilée jusqu'à cette taille ; au-delà, par `jit_step` (sortie vers la boucle du
/// JIT à chaque passage), et ses cibles ne deviennent pas des blocs : une table compilée est faite de
/// `n + 1` blocs emboîtés, et la boucle d'aiguillage emboîte un bloc par bloc de la région ; V8
/// (Node 24) manquait de mémoire pour compiler une table de 4096 entrées (`tests/lang/case.lisp`).
/// La boucle de l'interpréteur Smalltalk (`run-fast!`) en a 34.
const MAX_TABLE: u64 = 256;
/// Points de retour comparés en ligne au plus après un `Ret` (au-delà : retour à la boucle).
const MAX_RETURN_POINTS: usize = 32;

/// Le code produit rend la main : l'interpréteur exécute l'instruction à `ip`.
const EXIT_INTERP: u32 = 0;
/// Continuer à `ip` (entrée compilée ou interpréteur).
const EXIT_DISPATCH: u32 = 1;
/// L'instruction faite par `jit_step` a arrêté la VM (`Halt` ou erreur : `Vm::jit_stop`).
const EXIT_STOP: u32 = 2;
/// L'instruction faite par `jit_step` a fini la tranche ou garé la VM : état exact.
const EXIT_YIELD: u32 = 3;

/// Instruction non compilée exécutée par l'interpréteur depuis le code produit : l'état du
/// contexte devient celui de la VM, `Vm::step`, puis l'inverse. Rend 0 (continuer, à `ctx.ip`),
/// `EXIT_STOP` ou `EXIT_YIELD`.
extern "C" fn jit_step(ctx: *mut Ctx) -> u32 {
    // SAFETY: appelée par le code produit pendant `run_jit`, qui a posé ctx.vm sur la VM en cours
    // et n'y touche pas pendant l'appel.
    let ctx = unsafe { &mut *ctx };
    let vm = unsafe { &mut *(ctx.vm as usize as *mut Vm) };
    vm.sp = ctx.sp;
    vm.fp = ctx.fp;
    vm.ip = ctx.ip;
    vm.countdown = ctx.countdown;
    let r = vm.step();
    ctx.sp = vm.sp;
    ctx.fp = vm.fp;
    ctx.ip = vm.ip;
    ctx.countdown = vm.countdown;
    if let Some(j) = &mut vm.jit {
        j.stats.helper_steps += 1;
    }
    match r {
        Ok(super::Status::Running) => 0,
        Ok(super::Status::Halted) => {
            vm.jit_stop = Some(Ok(()));
            EXIT_STOP
        }
        Ok(_) => EXIT_YIELD,
        Err(e) => {
            vm.jit_stop = Some(Err(e));
            EXIT_STOP
        }
    }
}

#[link(wasm_import_module = "vmjit")]
unsafe extern "C" {
    /// Compile et instancie le module (`ptr`, `len`) sur la mémoire du module principal, pose sa
    /// fonction `f` dans la table : son indice, ou -1.
    #[link_name = "compile"]
    fn host_compile(ptr: *const u8, len: usize) -> i32;
    /// Libère l'entrée de table d'une région.
    #[link_name = "release"]
    fn host_release(index: i32);
}

type RegionFn = extern "C" fn(*mut Ctx, u32) -> u32;

pub struct Jit {
    threshold: u32,
    /// Entrées compilées : adresse → (indice de la fonction dans la table, numéro de bloc).
    entries: HashMap<u64, (i32, u32)>,
    /// Entrées vues (appels, retours, sauts arrière) pas encore compilées.
    counts: HashMap<u64, u32>,
    /// Racines dont la compilation a échoué (pas de nouvel essai).
    failed: BTreeSet<u64>,
    funcs: Vec<i32>,
    pub(crate) stats: JitStats,
    /// `VM_JIT_STATS=1` : instructions interprétées comptées par mnémonique, statistiques écrites
    /// à la destruction du JIT.
    detailed: bool,
}

impl Jit {
    fn new(threshold: u32) -> Jit {
        Jit {
            threshold: threshold.max(1),
            entries: HashMap::new(),
            counts: HashMap::new(),
            failed: BTreeSet::new(),
            funcs: Vec::new(),
            stats: JitStats::default(),
            detailed: std::env::var("VM_JIT_STATS").is_ok_and(|v| v == "1"),
        }
    }
    /// Une VM enfant compile ses propres régions (même seuil).
    pub fn fork(&self) -> Option<Box<Jit>> {
        Some(Box::new(Jit::new(self.threshold)))
    }
    fn flush(&mut self) {
        for &f in &self.funcs {
            // SAFETY: indice rendu par host_compile, plus utilisé (entrées vidées).
            unsafe { host_release(f) };
        }
        self.funcs.clear();
        self.entries.clear();
        self.counts.clear();
        self.failed.clear();
    }
    fn compile(&mut self, code: &[Instr], root: u64, mem_cells: u64) {
        let Some(region) = Region::discover(code, root) else {
            self.failed.insert(root);
            return;
        };
        let bytes = emit(code, &region, mem_cells);
        // SAFETY: l'hôte lit len octets à ptr (mémoire du module principal).
        let f = unsafe { host_compile(bytes.as_ptr(), bytes.len()) };
        if f < 0 {
            self.stats.failed += 1;
            self.failed.insert(root);
            return;
        }
        self.funcs.push(f);
        self.stats.regions += 1;
        for (k, b) in region.blocks.iter().enumerate() {
            self.stats.compiled_instructions += b.len;
            self.entries.entry(b.start).or_insert((f, k as u32));
        }
    }
}

impl Drop for Jit {
    fn drop(&mut self) {
        if self.detailed {
            let s = &self.stats;
            let mut top: Vec<_> = s.exits.iter().collect();
            top.sort_by(|a, b| b.1.cmp(a.1));
            let top: Vec<String> = top.iter().take(12).map(|(k, v)| format!("{k} {v}")).collect();
            eprintln!(
                "jit wasm : {} régions, {} instructions compilées, {} échecs, {} appels du code produit, {} aides, {} pas interprétés ({})",
                s.regions,
                s.compiled_instructions,
                s.failed,
                s.native_calls,
                s.helper_steps,
                s.interp_steps,
                top.join(", ")
            );
        }
        self.flush();
    }
}

/// Instructions compilées.
fn compiled(i: Instr) -> bool {
    use Instr::*;
    matches!(
        i,
        Nop | Push(_)
            | Pop
            | Dup
            | Add
            | Sub
            | Mul
            | Neg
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
            | CallIndirect { .. }
            | Fp
            | AddOvf
            | SubOvf
            | MulOvf
            | Free(_)
            | FAdd
            | FSub
            | FMul
            | FDiv
            | FNeg
            | FLt
            | FLte
            | FEq
            | IToF
    ) || matches!(i, Ret(n) if n <= MAX_RET)
        || matches!(i, JumpTable(n) if n <= MAX_TABLE)
        || matches!(i, Alloc(n) if n <= MAX_ALLOC)
}

/// Instruction non compilée faite par `jit_step` sans quitter le code produit : toutes sauf `Sys`
/// (qui peut changer le code : le code produit n'est jamais libéré pendant qu'il tourne).
fn helper(i: Instr) -> bool {
    !compiled(i) && !matches!(i, Instr::Sys)
}

/// Fin de bloc sans suite dans le texte : saut, appel, retour.
fn transfers(i: Instr) -> bool {
    matches!(
        i,
        Instr::Jump(_) | Instr::JumpTable(_) | Instr::Call { .. } | Instr::CallIndirect { .. } | Instr::Ret(_)
    )
}

fn is_jump(i: Instr) -> Option<u64> {
    match i {
        Instr::Jump(t) | Instr::JmpIfTrue(t) | Instr::JmpIfFalse(t) => Some(t),
        _ => None,
    }
}

struct Block {
    start: u64,
    /// Instructions compilées du bloc.
    len: u64,
    /// Après elles : le bloc suivant à `Some(ip)` (dans la région ou non), ou rien (le bloc finit
    /// par un saut sans suite, ou par une instruction rendue à l'interpréteur).
    next: Option<u64>,
    /// Le bloc finit par l'instruction à `start + len`, rendue à l'interpréteur.
    to_interp: bool,
}

struct Region {
    blocks: Vec<Block>,
    index: BTreeMap<u64, u32>,
    /// Points de retour des appels de la région qui sont des débuts de blocs.
    returns: Vec<(u64, u32)>,
}

impl Region {
    /// Débuts de blocs atteints depuis `root` : cibles de sauts, suites des sauts conditionnels,
    /// instruction qui suit une instruction rendue à l'interpréteur ; au plus `MAX_REGION`
    /// instructions parcourues (au-delà : les cibles restent hors de la région).
    fn discover(code: &[Instr], root: u64) -> Option<Region> {
        let n = code.len() as u64;
        if root >= n {
            return None;
        }
        let mut starts: BTreeSet<u64> = BTreeSet::new();
        let mut work = vec![root];
        let mut seen = 0usize;
        while let Some(s) = work.pop() {
            if s >= n || !starts.insert(s) {
                continue;
            }
            let mut i = s;
            while i < n && seen < MAX_REGION {
                seen += 1;
                let ins = code[i as usize];
                if !compiled(ins) && !helper(ins) {
                    work.push(i + 1);
                    break;
                }
                // table de sauts compilée : chaque cible (défaut compris) commence un bloc
                if let Instr::JumpTable(k) = ins
                    && k <= MAX_TABLE
                {
                    for j in 0..=k {
                        work.push(i + 1 + j);
                    }
                    break;
                }
                if let Some(t) = is_jump(ins) {
                    if t < n {
                        work.push(t);
                    }
                    if !matches!(ins, Instr::Jump(_)) {
                        work.push(i + 1);
                    }
                    break;
                }
                // appel : le point de retour commence un bloc (l'appelé n'est pas suivi : il a sa
                // région) ; retour : fin
                if matches!(ins, Instr::Call { .. } | Instr::CallIndirect { .. }) {
                    work.push(i + 1);
                    break;
                }
                if matches!(ins, Instr::Ret(_)) {
                    break;
                }
                i += 1;
                if starts.contains(&i) {
                    break;
                }
            }
        }
        let mut blocks = Vec::new();
        let list: Vec<u64> = starts.iter().copied().collect();
        for (k, &s) in list.iter().enumerate() {
            let limit = list.get(k + 1).copied().unwrap_or(n);
            let mut i = s;
            let (mut next, mut to_interp) = (None, false);
            loop {
                if i >= n {
                    break;
                }
                if i >= limit {
                    next = Some(i);
                    break;
                }
                let ins = code[i as usize];
                if !compiled(ins) && !helper(ins) {
                    to_interp = true;
                    break;
                }
                // saut vers une cible hors du code : l'interpréteur lève BadJump
                if let Some(t) = is_jump(ins)
                    && t >= n
                {
                    to_interp = true;
                    break;
                }
                // table dont une cible sort du code : l'interpréteur (BadJump si elle est prise)
                if let Instr::JumpTable(k) = ins
                    && k <= MAX_TABLE
                    && i + 1 + k >= n
                {
                    to_interp = true;
                    break;
                }
                // appel vers une adresse hors du code : l'interpréteur lève BadJump
                if let Instr::Call { addr, .. } = ins
                    && addr >= n
                {
                    to_interp = true;
                    break;
                }
                i += 1;
                if let Some(_t) = is_jump(ins) {
                    if !matches!(ins, Instr::Jump(_)) {
                        next = Some(i);
                    }
                    break;
                }
                if transfers(ins) {
                    break;
                }
            }
            blocks.push(Block {
                start: s,
                len: i - s,
                next,
                to_interp,
            });
        }
        let index: BTreeMap<u64, u32> = blocks.iter().enumerate().map(|(k, b)| (b.start, k as u32)).collect();
        let mut returns: Vec<(u64, u32)> = blocks
            .iter()
            .filter(|b| {
                b.len > 0
                    && matches!(
                        code[(b.start + b.len - 1) as usize],
                        Instr::Call { .. } | Instr::CallIndirect { .. }
                    )
            })
            .filter_map(|b| index.get(&(b.start + b.len)).map(|&j| (b.start + b.len, j)))
            .collect();
        returns.truncate(MAX_RETURN_POINTS);
        Some(Region { blocks, index, returns })
    }
}

// --- encodage WASM (le sous-ensemble utilisé)
fn leb_u(out: &mut Vec<u8>, mut v: u64) {
    loop {
        let b = (v & 0x7f) as u8;
        v >>= 7;
        if v == 0 {
            out.push(b);
            return;
        }
        out.push(b | 0x80);
    }
}
fn leb_s(out: &mut Vec<u8>, mut v: i64) {
    loop {
        let b = (v & 0x7f) as u8;
        v >>= 7;
        let done = (v == 0 && b & 0x40 == 0) || (v == -1 && b & 0x40 != 0);
        out.push(if done { b } else { b | 0x80 });
        if done {
            return;
        }
    }
}
fn section(out: &mut Vec<u8>, id: u8, body: &[u8]) {
    out.push(id);
    leb_u(out, body.len() as u64);
    out.extend_from_slice(body);
}

// locaux de la fonction produite
const L_CTX: u32 = 0;
const L_BLK: u32 = 1;
const L_SP: u32 = 2;
const L_FP: u32 = 3;
const L_CD: u32 = 4;
const L_MEM: u32 = 5;
const L_A: u32 = 6;
const L_B: u32 = 7;
const L_R: u32 = 8;
const L_LEN: u32 = 9;
const L_F: u32 = 10;
const L_BASE: u32 = 11;

/// Corps d'une fonction : instructions WASM. **Pile statique** : dans un bloc, `L_SP` garde le
/// `sp` de l'entrée du bloc et `d` la profondeur depuis lui (connue à la compilation) ; les cases
/// sont lues et écrites à décalage immédiat depuis `L_BASE` (adresse de la case `sp - m`, `m` =
/// profondeur la plus basse atteinte par le bloc : décalages positifs) ; `sync` matérialise `sp`.
struct Code {
    b: Vec<u8>,
    d: i64,
    m: i64,
}

impl Code {
    fn op(&mut self, o: u8) -> &mut Self {
        self.b.push(o);
        self
    }
    fn get(&mut self, l: u32) -> &mut Self {
        self.b.push(0x20);
        leb_u(&mut self.b, l.into());
        self
    }
    fn set(&mut self, l: u32) -> &mut Self {
        self.b.push(0x21);
        leb_u(&mut self.b, l.into());
        self
    }
    fn i64c(&mut self, v: i64) -> &mut Self {
        self.b.push(0x42);
        leb_s(&mut self.b, v);
        self
    }
    fn i32c(&mut self, v: i32) -> &mut Self {
        self.b.push(0x41);
        leb_s(&mut self.b, v.into());
        self
    }
    /// Accès mémoire (`op`, alignement 0, décalage `off`) à l'adresse i32 au sommet.
    fn mem(&mut self, o: u8, off: u32) -> &mut Self {
        self.b.push(o);
        self.b.push(0);
        leb_u(&mut self.b, off.into());
        self
    }
    fn br(&mut self, depth: u32) -> &mut Self {
        self.b.push(0x0c);
        leb_u(&mut self.b, depth.into());
        self
    }
    fn if_(&mut self) -> &mut Self {
        self.b.push(0x04);
        self.b.push(0x40);
        self
    }
    fn end(&mut self) -> &mut Self {
        self.b.push(0x0b);
        self
    }
    /// Adresse (i32) de la cellule dont l'indice (i64) est au sommet.
    fn cell_addr(&mut self) -> &mut Self {
        self.i64c(3).op(0x86).op(0xa7).get(L_MEM).op(0x6a)
    }
    /// Décalage (octets, depuis `L_BASE`) de la case `sp - k`.
    fn off(&self, k: i64) -> u32 {
        let o = 8 * (self.d - k + self.m);
        debug_assert!(o >= 0, "profondeur sous la base du bloc");
        o as u32
    }
    /// Valeur de la cellule `sp - k`.
    fn load_top(&mut self, k: i64) -> &mut Self {
        let o = self.off(k);
        self.get(L_BASE).mem(0x29, o)
    }
    /// Écrit le local `l` dans la cellule `sp - k`.
    fn store_top(&mut self, k: i64, l: u32) -> &mut Self {
        let o = self.off(k);
        self.get(L_BASE).get(l).mem(0x37, o)
    }
    /// `sp` change de `d` (seulement à la compilation).
    fn add_sp(&mut self, d: i64) -> &mut Self {
        self.d += d;
        self
    }
    /// `sp` actuel (i64) au sommet.
    fn sp(&mut self) -> &mut Self {
        let d = self.d;
        self.get(L_SP);
        if d != 0 {
            self.i64c(d).op(0x7c);
        }
        self
    }
    /// `L_SP` = `sp` actuel (avant un transfert, ou avant d'en avoir besoin en registre).
    fn sync(&mut self) -> &mut Self {
        if self.d != 0 {
            self.sp().set(L_SP);
            self.d = 0;
        }
        self
    }
    /// Entrée d'un bloc : `L_SP` = son `sp`, base des cases à décalage immédiat.
    fn enter(&mut self, m: i64) -> &mut Self {
        self.d = 0;
        self.m = m;
        self.get(L_SP).i64c(3).op(0x86).op(0xa7).get(L_MEM).op(0x6a);
        if m > 0 {
            self.i32c((8 * m) as i32).op(0x6b);
        }
        self.set(L_BASE)
    }
    /// Sort de la fonction : état écrit dans le contexte (ip, compte à rebours + `back`), `code`.
    fn exit(&mut self, ip: u64, back: u64, code: u32) -> &mut Self {
        self.get(L_CTX).sp().mem(0x37, OFF_SP);
        self.get(L_CTX).get(L_FP).mem(0x37, OFF_FP);
        self.get(L_CTX).i64c(ip as i64).mem(0x37, OFF_IP);
        self.get(L_CTX).get(L_CD).i64c(back as i64).op(0x7c).mem(0x37, OFF_CD);
        self.i32c(code as i32).op(0x0f)
    }
    /// Si la condition (i32 au sommet) est vraie : sortie vers l'interpréteur avant l'instruction
    /// à `ip` (compte rendu de `back`).
    fn guard(&mut self, ip: u64, back: u64) -> &mut Self {
        self.if_().exit(ip, back, EXIT_INTERP).end()
    }
    /// Au moins `k` valeurs sur la pile du cadre (`sp - k >= fp`).
    fn need(&mut self, k: i64, ip: u64, back: u64) -> &mut Self {
        // sp < fp + k (non signés)
        self.sp().get(L_FP).i64c(k).op(0x7c).op(0x54).guard(ip, back)
    }
    /// Place pour `k` valeurs de plus (`sp + k <= mem_len`).
    fn room(&mut self, k: i64, ip: u64, back: u64) -> &mut Self {
        self.sp().i64c(k).op(0x7c).get(L_LEN).op(0x56).guard(ip, back)
    }
}

/// Module WASM de la région : une fonction `f`, la mémoire importée (`env.memory`).
fn emit(code: &[Instr], region: &Region, mem_cells: u64) -> Vec<u8> {
    let _ = mem_cells;
    let mut c = Code { b: Vec::new(), d: 0, m: 0 };
    // prologue : état de la VM dans les locaux
    c.get(L_CTX).mem(0x29, OFF_SP).set(L_SP);
    c.get(L_CTX).mem(0x29, OFF_FP).set(L_FP);
    c.get(L_CTX).mem(0x29, OFF_CD).set(L_CD);
    c.get(L_CTX).mem(0x29, OFF_LEN).set(L_LEN);
    c.get(L_CTX).mem(0x29, OFF_MEM).op(0xa7).set(L_MEM);
    let k = region.blocks.len() as u32;
    // boucle d'aiguillage : `loop` puis k blocs emboîtés, le br_table au plus profond
    c.op(0x03).op(0x40);
    for _ in 0..k {
        c.op(0x02).op(0x40);
    }
    c.get(L_BLK);
    c.op(0x0e);
    leb_u(&mut c.b, u64::from(k));
    for j in 0..k {
        leb_u(&mut c.b, u64::from(j));
    }
    // défaut : le bloc 0 (jamais pris : l'appelant donne un numéro valide)
    leb_u(&mut c.b, 0);
    for (j, bl) in region.blocks.iter().enumerate() {
        c.end();
        // profondeur de la boucle depuis le code du bloc j : les blocs j+1..k-1 l'entourent encore
        let to_loop = k - 1 - j as u32;
        gen_block(&mut c, code, region, bl, to_loop);
    }
    c.end(); // loop
    c.op(0x00); // unreachable
    c.end(); // fonction

    let mut body = Vec::new();
    // locaux : 3 i64 (sp fp cd), 1 i32 (mem), 5 i64 (a b r len f), 1 i32 (base) — groupés par type
    leb_u(&mut body, 4);
    leb_u(&mut body, 3);
    body.push(0x7e);
    leb_u(&mut body, 1);
    body.push(0x7f);
    leb_u(&mut body, 5);
    body.push(0x7e);
    leb_u(&mut body, 1);
    body.push(0x7f);
    body.extend_from_slice(&c.b);

    let mut m = b"\0asm\x01\0\0\0".to_vec();
    // types : 0 = (i32 i32) -> i32 (la région), 1 = (i32) -> i32 (`jit_step`)
    section(&mut m, 1, &[2, 0x60, 2, 0x7f, 0x7f, 1, 0x7f, 0x60, 1, 0x7f, 1, 0x7f]);
    // imports : env.memory (au moins 0 page), env.table (fonctions du module principal)
    let mut imp = vec![2];
    for s in ["env", "memory"] {
        leb_u(&mut imp, s.len() as u64);
        imp.extend_from_slice(s.as_bytes());
    }
    imp.extend_from_slice(&[0x02, 0x00, 0x00]);
    for s in ["env", "table"] {
        leb_u(&mut imp, s.len() as u64);
        imp.extend_from_slice(s.as_bytes());
    }
    imp.extend_from_slice(&[0x01, 0x70, 0x00, 0x00]);
    section(&mut m, 2, &imp);
    section(&mut m, 3, &[1, 0]);
    section(&mut m, 7, &[1, 1, b'f', 0x00, 0]);
    let mut code_sec = vec![1];
    leb_u(&mut code_sec, body.len() as u64);
    code_sec.extend_from_slice(&body);
    section(&mut m, 10, &code_sec);
    m
}

/// Code d'un bloc (`to_loop` = profondeur de la boucle d'aiguillage) ; finit toujours par une
/// sortie, un saut vers un autre bloc, ou en tombant dans le bloc suivant du texte.
fn gen_block(c: &mut Code, code: &[Instr], region: &Region, bl: &Block, to_loop: u32) {
    let n = bl.len;
    // instructions compilées à partir de chaque position (les aides comptent elles-mêmes les leurs,
    // par l'interpréteur) : compte à rendre à une sortie
    let mut rem = vec![0u64; n as usize + 1];
    for i in (0..n as usize).rev() {
        rem[i] = rem[i + 1] + u64::from(compiled(code[bl.start as usize + i]));
    }
    // pile statique : base sous la profondeur la plus basse du segment (jusqu'à la prochaine aide,
    // après laquelle sp est relu)
    let seg_low = |from: u64| {
        let (mut d, mut low) = (0i64, 0i64);
        for i in from..n {
            let ins = code[(bl.start + i) as usize];
            if !compiled(ins) {
                break;
            }
            let (reads, delta) = stack_effect(ins);
            low = low.min(d - reads).min(d + delta);
            d += delta;
        }
        -low
    };
    c.enter(seg_low(0));
    // compte à rebours : instructions compilées du bloc, ou interpréteur
    let nc = rem[0];
    if nc > 0 {
        c.get(L_CD).i64c(nc as i64).op(0x58).guard(bl.start, 0);
        c.get(L_CD).i64c(nc as i64).op(0x7d).set(L_CD);
    }
    // vers une adresse : bloc de la région (aiguillage), sinon sortie
    let goto = |c: &mut Code, target: u64| match region.index.get(&target) {
        Some(&j) => {
            c.sync();
            c.i32c(j as i32).set(L_BLK).br(to_loop);
        }
        None => {
            c.exit(target, 0, EXIT_DISPATCH);
        }
    };
    for i in 0..n {
        let ip = bl.start + i;
        let back = rem[i as usize];
        let ins = code[ip as usize];
        if !compiled(ins) {
            gen_helper(c, ip, back, rem[i as usize + 1]);
            c.enter(seg_low(i + 1));
            continue;
        }
        use Instr::*;
        match ins {
            Nop => {}
            Push(v) => {
                c.room(1, ip, back);
                c.i64c(v as i64).set(L_A).store_top(0, L_A).add_sp(1);
            }
            Pop => {
                c.need(1, ip, back);
                c.add_sp(-1);
            }
            Dup => {
                c.need(1, ip, back).room(1, ip, back);
                c.load_top(1).set(L_A).store_top(0, L_A).add_sp(1);
            }
            Add | Sub | Mul => {
                c.need(2, ip, back);
                c.load_top(2).set(L_A).load_top(1).set(L_B);
                match ins {
                    Add => {
                        // débordement : (a ^ r) & (b ^ r) < 0
                        c.get(L_A).get(L_B).op(0x7c).set(L_R);
                        c.get(L_A)
                            .get(L_R)
                            .op(0x85)
                            .get(L_B)
                            .get(L_R)
                            .op(0x85)
                            .op(0x83)
                            .i64c(0)
                            .op(0x53)
                            .guard(ip, back);
                    }
                    Sub => {
                        // débordement : (a ^ b) & (a ^ r) < 0
                        c.get(L_A).get(L_B).op(0x7d).set(L_R);
                        c.get(L_A)
                            .get(L_B)
                            .op(0x85)
                            .get(L_A)
                            .get(L_R)
                            .op(0x85)
                            .op(0x83)
                            .i64c(0)
                            .op(0x53)
                            .guard(ip, back);
                    }
                    _ => {
                        c.get(L_A).get(L_B).op(0x7e).set(L_R);
                        // a = -1 : déborde si b = MIN ; a ≠ 0 : déborde si r / a ≠ b
                        c.get(L_A).i64c(-1).op(0x51).if_();
                        c.get(L_B).i64c(i64::MIN).op(0x51).guard(ip, back);
                        c.op(0x05); // else
                        c.get(L_A).op(0x50).op(0x45).if_(); // a != 0
                        c.get(L_R).get(L_A).op(0x7f).get(L_B).op(0x52).guard(ip, back);
                        c.end().end();
                    }
                }
                c.store_top(2, L_R).add_sp(-1);
            }
            Fp => {
                c.room(1, ip, back);
                c.store_top(0, L_FP).add_sp(1);
            }
            Free(k) => {
                // k <= sp - fp
                c.sp().get(L_FP).op(0x7d).i64c(k as i64).op(0x54).guard(ip, back);
                c.add_sp(-(k as i64));
            }
            Alloc(k) => {
                // place (sp + k <= taille), puis k cellules mises à zéro (memory.fill)
                c.room(k as i64, ip, back);
                let o = c.off(0);
                c.get(L_BASE).i32c(o as i32).op(0x6a).i32c(0).i32c((k * 8) as i32);
                c.op(0xfc);
                leb_u(&mut c.b, 11);
                c.op(0x00);
                c.add_sp(k as i64);
            }
            AddOvf | SubOvf | MulOvf => {
                // résultat (arithmétique modulaire) puis indicateur de débordement
                c.need(2, ip, back);
                c.load_top(2).set(L_A).load_top(1).set(L_B);
                match ins {
                    AddOvf => {
                        c.get(L_A).get(L_B).op(0x7c).set(L_R);
                        c.get(L_A)
                            .get(L_R)
                            .op(0x85)
                            .get(L_B)
                            .get(L_R)
                            .op(0x85)
                            .op(0x83)
                            .i64c(0)
                            .op(0x53)
                            .op(0xad)
                            .set(L_F);
                    }
                    SubOvf => {
                        c.get(L_A).get(L_B).op(0x7d).set(L_R);
                        c.get(L_A)
                            .get(L_B)
                            .op(0x85)
                            .get(L_A)
                            .get(L_R)
                            .op(0x85)
                            .op(0x83)
                            .i64c(0)
                            .op(0x53)
                            .op(0xad)
                            .set(L_F);
                    }
                    _ => {
                        c.get(L_A).get(L_B).op(0x7e).set(L_R);
                        c.i64c(0).set(L_F);
                        c.get(L_A).i64c(-1).op(0x51).if_();
                        c.get(L_B).i64c(i64::MIN).op(0x51).op(0xad).set(L_F);
                        c.op(0x05);
                        c.get(L_A).op(0x50).op(0x45).if_();
                        c.get(L_R).get(L_A).op(0x7f).get(L_B).op(0x52).op(0xad).set(L_F);
                        c.end().end();
                    }
                }
                c.store_top(2, L_R).store_top(1, L_F);
            }
            FAdd | FSub | FMul | FDiv | FLt | FLte | FEq => {
                c.need(2, ip, back);
                c.load_top(2).op(0xbf).load_top(1).op(0xbf);
                let (o, cmp) = match ins {
                    FAdd => (0xa0, false),
                    FSub => (0xa1, false),
                    FMul => (0xa2, false),
                    FDiv => (0xa3, false),
                    FLt => (0x63, true),
                    FLte => (0x65, true),
                    _ => (0x61, true),
                };
                c.op(o);
                c.op(if cmp { 0xad } else { 0xbd });
                c.set(L_R).store_top(2, L_R).add_sp(-1);
            }
            FNeg => {
                c.need(1, ip, back);
                c.load_top(1).op(0xbf).op(0x9a).op(0xbd).set(L_R).store_top(1, L_R);
            }
            IToF => {
                c.need(1, ip, back);
                c.load_top(1).op(0xb9).op(0xbd).set(L_R).store_top(1, L_R);
            }
            Neg => {
                c.need(1, ip, back);
                c.load_top(1).set(L_A);
                c.get(L_A).i64c(i64::MIN).op(0x51).guard(ip, back);
                c.i64c(0).get(L_A).op(0x7d).set(L_R).store_top(1, L_R);
            }
            Not => {
                c.need(1, ip, back);
                c.load_top(1).op(0x50).op(0xad).set(L_R).store_top(1, L_R);
            }
            And | Or | Xor | Eq | Neq | Gt | Gte | Lt | Lte => {
                c.need(2, ip, back);
                c.load_top(2).set(L_A).load_top(1).set(L_B);
                c.get(L_A).get(L_B);
                let (o, cmp) = match ins {
                    And => (0x83, false),
                    Or => (0x84, false),
                    Xor => (0x85, false),
                    Eq => (0x51, true),
                    Neq => (0x52, true),
                    Gt => (0x55, true),
                    Gte => (0x59, true),
                    Lt => (0x53, true),
                    _ => (0x57, true),
                };
                c.op(o);
                if cmp {
                    c.op(0xad);
                }
                c.set(L_R).store_top(2, L_R).add_sp(-1);
            }
            Shl | Shr | Shru => {
                c.need(2, ip, back);
                c.load_top(2).set(L_A).load_top(1).set(L_B);
                // décalage >= 64 (non signé) : l'interpréteur lève InvalidShift
                c.get(L_B).i64c(64).op(0x5a).guard(ip, back);
                c.get(L_A).get(L_B).op(match ins {
                    Shl => 0x86,
                    Shr => 0x87,
                    _ => 0x88,
                });
                c.set(L_R).store_top(2, L_R).add_sp(-1);
            }
            LoadLocal(k) | StoreLocal(k) => {
                if matches!(ins, StoreLocal(_)) {
                    c.need(1, ip, back);
                }
                // adresse : k >= 0 → fp + k, doit être < sp (StoreLocal : après le dépilement) ;
                // k < 0 → argument |k| <= nargs (fp - 1), cellule fp - 3 - |k| ; fp = 0 : erreur
                let sp_after = if matches!(ins, StoreLocal(_)) { 1 } else { 0 };
                if k >= 0 {
                    c.get(L_FP).i64c(k).op(0x7c).set(L_R);
                    c.get(L_R).sp().i64c(-sp_after).op(0x7c).op(0x5a).guard(ip, back);
                } else {
                    let a = k.unsigned_abs() as i64;
                    c.get(L_FP).op(0x50).guard(ip, back);
                    c.get(L_FP)
                        .i64c(-1)
                        .op(0x7c)
                        .cell_addr()
                        .mem(0x29, 0)
                        .i64c(a)
                        .op(0x54)
                        .guard(ip, back);
                    c.get(L_FP).i64c(-3 - a).op(0x7c).set(L_R);
                }
                if matches!(ins, LoadLocal(_)) {
                    c.room(1, ip, back);
                    c.get(L_R).cell_addr().mem(0x29, 0).set(L_A).store_top(0, L_A).add_sp(1);
                } else {
                    c.load_top(1).set(L_A);
                    c.get(L_R).cell_addr().get(L_A).mem(0x37, 0);
                    c.add_sp(-1);
                }
            }
            Load | Load8 | Load16 | Load32 | Load8S | Load16S | Load32S => {
                let (w, o) = match ins {
                    Load => (8, 0x29),
                    Load8 => (1, 0x31),
                    Load16 => (2, 0x33),
                    Load32 => (4, 0x35),
                    Load8S => (1, 0x30),
                    Load16S => (2, 0x32),
                    _ => (4, 0x34),
                };
                c.need(1, ip, back);
                c.load_top(1).set(L_A);
                // a + w <= 8 sp (sp après le dépilement), sans débordement : a <= 8 sp - w, 8 sp >= w
                below_sp(c, -1, w, ip, back);
                c.get(L_A).op(0xa7).get(L_MEM).op(0x6a).mem(o, 0).set(L_R).store_top(1, L_R);
            }
            Store | Store8 | Store16 | Store32 => {
                let (w, o) = match ins {
                    Store => (8, 0x37),
                    Store8 => (1, 0x3c),
                    Store16 => (2, 0x3d),
                    _ => (4, 0x3e),
                };
                c.need(2, ip, back);
                c.load_top(2).set(L_A).load_top(1).set(L_B);
                below_sp(c, -2, w, ip, back);
                c.get(L_A).op(0xa7).get(L_MEM).op(0x6a).get(L_B).mem(o, 0);
                c.add_sp(-2);
            }
            Jump(t) => goto(c, t),
            // k + 1 blocs emboîtés (défaut au plus loin) et br_table sur l'indice (hors de
            // [0, k) : le défaut) ; la clause j est après la fin de son bloc, sous k - j blocs
            JumpTable(k) => {
                c.need(1, ip, back);
                c.load_top(1).set(L_A).add_sp(-1);
                c.sync();
                for _ in 0..=k {
                    c.op(0x02).op(0x40);
                }
                c.get(L_A).op(0xa7).i32c(k as i32).get(L_A).i64c(k as i64).op(0x54).op(0x1b);
                c.op(0x0e);
                leb_u(&mut c.b, k);
                for j in 0..=k {
                    leb_u(&mut c.b, j);
                }
                for j in 0..=k {
                    c.end();
                    let t = ip + 1 + j;
                    match region.index.get(&t) {
                        Some(&b) => {
                            c.i32c(b as i32).set(L_BLK).br(to_loop + (k - j) as u32);
                        }
                        None => {
                            c.exit(t, 0, EXIT_DISPATCH);
                        }
                    }
                }
            }
            JmpIfTrue(t) | JmpIfFalse(t) => {
                c.need(1, ip, back);
                c.load_top(1).set(L_A).add_sp(-1);
                c.get(L_A).op(0x50);
                if matches!(ins, JmpIfTrue(_)) {
                    c.op(0x45);
                }
                c.if_();
                // la branche prise est dans un `if` : une profondeur de plus jusqu'à la boucle
                match region.index.get(&t) {
                    Some(&j) => {
                        // sp matérialisé dans la branche seulement (la suite garde sa profondeur)
                        if c.d != 0 {
                            c.sp().set(L_SP);
                        }
                        c.i32c(j as i32).set(L_BLK).br(to_loop + 1);
                    }
                    None => {
                        c.exit(t, 0, EXIT_DISPATCH);
                    }
                }
                c.end();
            }
            Call { nargs, .. } | CallIndirect { nargs } => {
                let indirect = matches!(ins, CallIndirect { .. });
                let addr = if let Call { addr, .. } = ins { addr } else { 0 };
                // CallIndirect : adresse dépilée, < taille du code (sinon BadJump par l'interpréteur)
                let pop = if indirect { 1 } else { 0 };
                if indirect {
                    c.need(1, ip, back);
                    c.load_top(1).set(L_B);
                    c.get(L_B).get(L_CTX).mem(0x29, OFF_CODE_LEN).op(0x5a).guard(ip, back);
                }
                // nargs <= sp - fp (après le dépilement de l'adresse), place pour le cadre
                c.sp()
                    .i64c(-pop)
                    .op(0x7c)
                    .get(L_FP)
                    .op(0x7d)
                    .i64c(nargs as i64)
                    .op(0x54)
                    .guard(ip, back);
                c.room(3 - pop, ip, back);
                c.add_sp(-pop);
                c.i64c((ip + 1) as i64).set(L_A).store_top(0, L_A);
                c.store_top(-1, L_FP);
                c.i64c(nargs as i64).set(L_A).store_top(-2, L_A);
                c.add_sp(3);
                c.sync();
                c.get(L_SP).set(L_FP);
                if indirect {
                    // cible dynamique : la boucle du JIT
                    c.get(L_CTX).get(L_B).mem(0x37, OFF_IP);
                    c.get(L_CTX).get(L_SP).mem(0x37, OFF_SP);
                    c.get(L_CTX).get(L_FP).mem(0x37, OFF_FP);
                    c.get(L_CTX).get(L_CD).mem(0x37, OFF_CD);
                    c.i32c(EXIT_DISPATCH as i32).op(0x0f);
                } else {
                    goto(c, addr);
                }
            }
            Ret(k) => {
                // fp = 0 : NoFrame ; cadre d'interruption : l'interpréteur ; k <= sp - fp
                c.get(L_FP).op(0x50).guard(ip, back);
                c.get(L_FP).get(L_CTX).mem(0x29, OFF_IRQ).op(0x51).guard(ip, back);
                c.sp().get(L_FP).op(0x7d).i64c(k as i64).op(0x54).guard(ip, back);
                // nouveau sp = fp - 3 - nargs ; il doit laisser la place des k valeurs
                c.get(L_FP).i64c(-1).op(0x7c).cell_addr().mem(0x29, 0).set(L_B);
                c.get(L_FP).i64c(-3).op(0x7c).get(L_B).op(0x7d).set(L_R);
                c.get(L_R).i64c(k as i64).op(0x7c).get(L_LEN).op(0x56).guard(ip, back);
                // ancien fp et ip de retour (lus avant d'écraser le cadre)
                c.get(L_FP).i64c(-2).op(0x7c).cell_addr().mem(0x29, 0).set(L_A);
                c.get(L_FP).i64c(-3).op(0x7c).cell_addr().mem(0x29, 0).set(L_B);
                // valeurs de retour recopiées vers le bas (dans l'ordre : r <= sp - k)
                for v in 0..k {
                    c.get(L_R).i64c(v as i64).op(0x7c).cell_addr();
                    c.load_top(k as i64 - v as i64);
                    c.mem(0x37, 0);
                }
                c.get(L_R).i64c(k as i64).op(0x7c).set(L_SP);
                c.d = 0;
                c.get(L_A).set(L_FP);
                // point de retour connu de la région : aiguillage ; sinon la boucle du JIT
                for &(r, j) in &region.returns {
                    c.get(L_B).i64c(r as i64).op(0x51).if_();
                    c.i32c(j as i32).set(L_BLK).br(to_loop + 1);
                    c.end();
                }
                c.get(L_CTX).get(L_B).mem(0x37, OFF_IP);
                c.get(L_CTX).get(L_SP).mem(0x37, OFF_SP);
                c.get(L_CTX).get(L_FP).mem(0x37, OFF_FP);
                c.get(L_CTX).get(L_CD).mem(0x37, OFF_CD);
                c.i32c(EXIT_DISPATCH as i32).op(0x0f);
            }
            _ => unreachable!("instruction non compilée dans un bloc"),
        }
    }
    let after = bl.start + n;
    // bloc suivant du texte (on y tombe) ou sortie : sp matérialisé
    c.sync();
    if bl.to_interp {
        c.exit(after, 0, EXIT_INTERP);
        return;
    }
    match bl.next {
        Some(t) => {
            // bloc suivant du texte : on y tombe ; sinon aiguillage ou sortie
            match region.index.get(&t) {
                Some(&j) if region.blocks.get((j as usize).wrapping_sub(1)).is_some_and(|p| p.start == bl.start) => {}
                _ => goto(c, t),
            }
        }
        None => {
            // le bloc finit par un saut, un appel ou un retour (déjà faits) ; sinon la fin du code
            if n == 0 || !code.get((after - 1) as usize).is_some_and(|&i| transfers(i)) {
                c.exit(after, 0, EXIT_INTERP);
            }
        }
    }
}

/// Instruction faite par `jit_step` : état écrit dans le contexte (compte à rebours exact : celui
/// d'avant l'instruction), appel par la table du module principal ; arrêt ou fin de tranche :
/// rendus tels quels ; ailleurs qu'à l'instruction suivante : la boucle du JIT ; compte à rebours
/// trop bas pour les `after` instructions compilées qui restent : l'interpréteur ; sinon l'état
/// est relu et le code continue.
fn gen_helper(c: &mut Code, ip: u64, back: u64, after: u64) {
    c.sync();
    c.get(L_CTX).get(L_SP).mem(0x37, OFF_SP);
    c.get(L_CTX).get(L_FP).mem(0x37, OFF_FP);
    c.get(L_CTX).i64c(ip as i64).mem(0x37, OFF_IP);
    c.get(L_CTX).get(L_CD).i64c(back as i64).op(0x7c).mem(0x37, OFF_CD);
    c.get(L_CTX).get(L_CTX).mem(0x29, OFF_STEP).op(0xa7);
    c.op(0x11);
    leb_u(&mut c.b, 1);
    leb_u(&mut c.b, 0);
    // L_BASE sert de local i32 (la base est reposée après)
    c.set(L_BASE);
    c.get(L_BASE).if_().get(L_BASE).op(0x0f).end();
    c.get(L_CTX).mem(0x29, OFF_SP).set(L_SP);
    c.get(L_CTX).mem(0x29, OFF_FP).set(L_FP);
    c.get(L_CTX)
        .mem(0x29, OFF_IP)
        .i64c((ip + 1) as i64)
        .op(0x52)
        .if_()
        .i32c(EXIT_DISPATCH as i32)
        .op(0x0f)
        .end();
    c.get(L_CTX)
        .mem(0x29, OFF_CD)
        .i64c(after as i64)
        .op(0x58)
        .if_()
        .i32c(EXIT_INTERP as i32)
        .op(0x0f)
        .end();
    c.get(L_CTX).mem(0x29, OFF_CD).i64c(after as i64).op(0x7d).set(L_CD);
}

/// Effet d'une instruction compilée sur la pile : (cases lues sous le sommet, variation de `sp`).
fn stack_effect(i: Instr) -> (i64, i64) {
    use Instr::*;
    match i {
        Push(_) | LoadLocal(_) | Fp => (0, 1),
        Pop | StoreLocal(_) | JmpIfTrue(_) | JmpIfFalse(_) | JumpTable(_) => (1, -1),
        Dup => (1, 1),
        Neg | Not | Load | Load8 | Load16 | Load32 | Load8S | Load16S | Load32S | FNeg | IToF => (1, 0),
        Store | Store8 | Store16 | Store32 => (2, -2),
        AddOvf | SubOvf | MulOvf => (2, 0),
        Call { .. } => (0, 3),
        CallIndirect { .. } => (1, 2),
        Ret(k) => (k as i64, 0),
        Free(k) => (0, -(k as i64)),
        Alloc(k) => (0, k as i64),
        Nop | Jump(_) => (0, 0),
        // binaires : deux lus, un rendu
        _ => (2, -1),
    }
}

/// Garde : l'accès de `w` octets à l'adresse `L_A` tient sous `sp + d` cellules.
fn below_sp(c: &mut Code, d: i64, w: i64, ip: u64, back: u64) {
    // limite = 8 (sp + d) ; erreur si limite < w ou a > limite - w (non signés)
    c.sp().i64c(d).op(0x7c).i64c(3).op(0x86).set(L_R);
    c.get(L_R).i64c(w).op(0x54).guard(ip, back);
    c.get(L_A).get(L_R).i64c(w).op(0x7d).op(0x56).guard(ip, back);
}

impl Vm {
    pub fn set_jit(&mut self, on: bool) -> bool {
        self.set_jit_threshold(on, DEFAULT_THRESHOLD)
    }
    pub fn set_jit_threshold(&mut self, on: bool, threshold: u32) -> bool {
        self.set_jit_options(on, threshold, false)
    }
    pub fn set_jit_options(&mut self, on: bool, threshold: u32, _background: bool) -> bool {
        self.jit = on.then(|| Box::new(Jit::new(threshold)));
        true
    }
    /// JIT par défaut (`Compiled::vm`) : actif ; `VM_JIT=0` le coupe, `VM_JIT_THRESHOLD` = seuil.
    pub fn apply_jit_env(&mut self) {
        let on = std::env::var("VM_JIT").map_or(true, |v| v != "0");
        let t = std::env::var("VM_JIT_THRESHOLD")
            .ok()
            .and_then(|t| t.parse().ok())
            .unwrap_or(DEFAULT_THRESHOLD);
        self.set_jit_options(on, t, false);
    }
    pub fn set_jit_region_limit(&mut self, _n: usize) {}
    pub fn jit_enabled(&self) -> bool {
        self.jit.is_some()
    }
    pub fn jit_stats(&self) -> Option<JitStats> {
        self.jit.as_ref().map(|j| j.stats.clone())
    }
    pub(crate) fn jit_flush(&mut self) {
        if let Some(j) = &mut self.jit {
            j.flush();
        }
    }
    pub(crate) fn jit_appended(&mut self, _start: u64) {}
    pub(crate) fn jit_hint(&mut self, addr: u64) -> bool {
        let cells = self.mem.len() as u64;
        let Some(j) = &mut self.jit else { return true };
        if addr >= self.code.len() as u64 {
            return true;
        }
        if !j.entries.contains_key(&addr) && !j.failed.contains(&addr) {
            j.compile(&self.code, addr, cells);
        }
        true
    }

    /// Boucle du JIT : code produit aux entrées compilées, interpréteur ailleurs.
    pub(crate) fn run_jit(&mut self) -> Result<super::Status, VmError> {
        let mut ctx = Ctx {
            mem: 0,
            mem_len: 0,
            sp: 0,
            fp: 0,
            ip: 0,
            countdown: 0,
            irq_fp: u64::MAX,
            code_len: 0,
            vm: 0,
            step_fn: jit_step as *const () as usize as u64,
        };
        loop {
            let entry = match &self.jit {
                Some(j) => j.entries.get(&self.ip).copied(),
                None => return self.run_interp(),
            };
            if let Some((f, block)) = entry {
                ctx.mem = self.mem.base_ptr() as usize as u64;
                ctx.mem_len = self.mem.len() as u64;
                ctx.sp = self.sp;
                ctx.fp = self.fp;
                ctx.ip = self.ip;
                ctx.countdown = self.countdown;
                ctx.irq_fp = self.irq_fps.last().copied().unwrap_or(u64::MAX);
                ctx.code_len = self.code.len() as u64;
                ctx.vm = self as *mut Vm as usize as u64;
                // SAFETY: indice de table rendu par host_compile pour une fonction du type
                // (i32, i32) -> i32 produite par `emit` ; elle ne lit et n'écrit la mémoire de la VM
                // qu'après les vérifications de bornes de l'interpréteur.
                let native: RegionFn = unsafe { core::mem::transmute::<usize, RegionFn>(f as usize) };
                let code = native(&mut ctx, block);
                self.sp = ctx.sp;
                self.fp = ctx.fp;
                self.ip = ctx.ip;
                self.countdown = ctx.countdown;
                if let Some(j) = &mut self.jit {
                    j.stats.native_calls += 1;
                }
                if code == EXIT_STOP {
                    return self.jit_stop.take().unwrap_or(Ok(())).map(|_| super::Status::Halted);
                }
                if code == EXIT_YIELD {
                    return Ok(if self.park.is_some() {
                        super::Status::Parked
                    } else {
                        super::Status::Yielded
                    });
                }
                if code == EXIT_DISPATCH {
                    self.jit_note(self.ip);
                    continue;
                }
            }
            // une instruction interprétée ; entrées chaudes : cibles d'appels, points de retour,
            // cibles des sauts arrière
            let before = self.ip;
            let instr = self.code.get(before as usize).copied();
            if let Some(j) = &mut self.jit {
                j.stats.interp_steps += 1;
                if j.detailed {
                    let k = instr
                        .map(|i| format!("{i:?}").split(['(', ' ', '{']).next().unwrap_or("").to_string())
                        .unwrap_or_default();
                    *j.stats.exits.entry(k).or_default() += 1;
                }
            }
            match self.step()? {
                super::Status::Running => {}
                s => return Ok(s),
            }
            match instr {
                Some(Instr::Call { .. } | Instr::CallIndirect { .. } | Instr::Ret(_)) => self.jit_note(self.ip),
                Some(Instr::Jump(_) | Instr::JmpIfTrue(_) | Instr::JmpIfFalse(_)) if self.ip <= before => self.jit_note(self.ip),
                _ => {}
            }
        }
    }

    /// Une entrée de plus à `ip` : compilation au seuil.
    fn jit_note(&mut self, ip: u64) {
        let cells = self.mem.len() as u64;
        let Some(j) = &mut self.jit else { return };
        if j.entries.contains_key(&ip) || j.failed.contains(&ip) {
            return;
        }
        let c = j.counts.entry(ip).or_insert(0);
        *c += 1;
        if *c >= j.threshold {
            j.counts.remove(&ip);
            j.compile(&self.code, ip, cells);
        }
    }
}

/// Compilation croisée : sans objet ici (le code WASM est validé par l'hôte).
pub fn cross_compile(_code: &[Instr], _roots: &[u64], _isa_name: &str) -> Result<usize, String> {
    Err("compilation croisée : JIT Cranelift seulement".into())
}
