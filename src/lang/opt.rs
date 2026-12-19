//! Optimisations de l'AST, entre l'analyse et la génération de code. Elles ne changent pas le
//! résultat d'un programme (erreurs d'exécution comprises) :
//! - globales constantes : une globale affectée une seule fois, par un `define` du niveau
//!   principal dont la valeur se plie en entier, et qu'aucun code exécuté avant ce `define` ne
//!   peut lire (directement ou par les fonctions qu'il atteint), est remplacée par sa valeur ;
//! - pliage des constantes : opérations sur des entiers littéraux (seulement si elles réussissent :
//!   un dépassement ou une division par zéro reste une erreur d'exécution), éléments neutres
//!   (`x + 0`, `x * 1`…), `if` à condition constante, regroupement de `(x + a) + b` ;
//! - inlining : un appel à une petite fonction (sans `return`, au plus `INLINE_PARAMS` paramètres
//!   et `INLINE_LIMIT` nœuds) est remplacé par son corps ; les arguments sont évalués dans l'ordre
//!   dans des locaux de l'appelant, sauf les littéraux et les variables qui ne peuvent pas changer
//!   avant leur lecture (substitués directement). Le code inliné compte pour l'appelant dans les
//!   piles d'appels.

use std::collections::HashSet;

use super::ast::*;

pub const INLINE_LIMIT: usize = 40;
pub const INLINE_PARAMS: usize = 6;

pub fn optimize(p: &mut Program) {
    constant_globals(p);
    fold_and_inline(p);
}

/// Unité compilée à l'exécution : les globales `constants` (cellule, valeur : pliées au
/// démarrage, jamais écrites depuis) sont pliées et les fonctions déjà présentes dont le corps
/// est fourni (`ext` avec un corps) s'inlinent comme au démarrage ; dépendances notées dans
/// `folded` et `inlined` (une redéfinition ou une écriture suivante recompile la fonction).
pub fn optimize_unit(p: &mut Program, constants: &[(u64, i64)]) {
    if !constants.is_empty() {
        let mut consts: Vec<Option<i64>> = vec![None; p.globals as usize];
        for &(c, v) in constants {
            if let Some(x) = consts.get_mut(c as usize) {
                *x = Some(v);
            }
        }
        subst_constants(p, &consts);
    }
    fold_and_inline(p);
}

/// Programme débogué : globales constantes et pliage, sans inlining.
pub fn optimize_without_inlining(p: &mut Program) {
    constant_globals(p);
    for f in &mut p.functions {
        f.body.iter_mut().for_each(fold);
    }
    p.main.iter_mut().for_each(fold);
}

fn fold_and_inline(p: &mut Program) {
    for f in &mut p.functions {
        f.body.iter_mut().for_each(fold);
    }
    p.main.iter_mut().for_each(fold);
    inline_functions(p);
    for f in &mut p.functions {
        f.body.iter_mut().for_each(fold);
    }
}

// --- parcours

pub(crate) fn children(e: &Expr) -> Vec<&Expr> {
    use Expr::*;
    match e {
        Int(_) | Str(_) | HeapBase | HeapEnd | GlobalsEnd | SpareBase | SpareEnd | Var(_) | FuncAddr(_) | Trap(_) | ReadKey
        | FramePointer | Flush | TermSize | Sti | Cli | Clock | InputReady => vec![],
        At(_, a)
        | Set(_, a)
        | Not(a)
        | Neg(a)
        | Load(_, a)
        | Print(a)
        | PutChar(a)
        | Raise(a)
        | SetIrqKey(a)
        | SetQuantum(a)
        | Idle(a)
        | IdleQuiet(a) => vec![a],
        If(c, t, f) => {
            let mut v = vec![&**c, &**t];
            if let Some(f) = f {
                v.push(f);
            }
            v
        }
        While(c, body) => std::iter::once(&**c).chain(body.iter()).collect(),
        Case(e, _, arms, d) => std::iter::once(&**e).chain(arms.iter()).chain(d.iter().map(|b| &**b)).collect(),
        Begin(xs) | And(xs) | Or(xs) | Sys(xs) | Mem(_, xs) | Call(_, xs) => xs.iter().collect(),
        Bin(_, a, b) | Store(_, a, b) | SetHandler(a, b) => vec![a, b],
        OvfOr(_, a, b, alt) => vec![a, b, alt],
        CallIndirect(f, xs) => xs.iter().chain(std::iter::once(&**f)).collect(),
        Return(x) => x.iter().map(|b| &**b).collect(),
    }
}

fn children_mut(e: &mut Expr) -> Vec<&mut Expr> {
    use Expr::*;
    match e {
        Int(_) | Str(_) | HeapBase | HeapEnd | GlobalsEnd | SpareBase | SpareEnd | Var(_) | FuncAddr(_) | Trap(_) | ReadKey
        | FramePointer | Flush | TermSize | Sti | Cli | Clock | InputReady => vec![],
        At(_, a)
        | Set(_, a)
        | Not(a)
        | Neg(a)
        | Load(_, a)
        | Print(a)
        | PutChar(a)
        | Raise(a)
        | SetIrqKey(a)
        | SetQuantum(a)
        | Idle(a)
        | IdleQuiet(a) => vec![&mut **a],
        If(c, t, f) => {
            let mut v = vec![&mut **c, &mut **t];
            if let Some(f) = f {
                v.push(&mut **f);
            }
            v
        }
        While(c, body) => std::iter::once(&mut **c).chain(body.iter_mut()).collect(),
        Case(e, _, arms, d) => std::iter::once(&mut **e)
            .chain(arms.iter_mut())
            .chain(d.iter_mut().map(|b| &mut **b))
            .collect(),
        Begin(xs) | And(xs) | Or(xs) | Sys(xs) | Mem(_, xs) | Call(_, xs) => xs.iter_mut().collect(),
        Bin(_, a, b) | Store(_, a, b) | SetHandler(a, b) => vec![&mut **a, &mut **b],
        OvfOr(_, a, b, alt) => vec![&mut **a, &mut **b, &mut **alt],
        CallIndirect(f, xs) => xs.iter_mut().chain(std::iter::once(&mut **f)).collect(),
        Return(x) => x.iter_mut().map(|b| &mut **b).collect(),
    }
}

fn walk(e: &Expr, f: &mut impl FnMut(&Expr)) {
    f(e);
    for c in children(e) {
        walk(c, f);
    }
}

pub(crate) fn any(e: &Expr, p: &impl Fn(&Expr) -> bool) -> bool {
    p(e) || children(e).into_iter().any(|c| any(c, p))
}

/// Nombre de nœuds (les positions `At` ne comptent pas : elles ne produisent pas de code).
fn size(xs: &[Expr]) -> usize {
    let mut n = 0;
    xs.iter().for_each(|e| walk(e, &mut |x| n += !matches!(x, Expr::At(..)) as usize));
    n
}

/// Retire les positions de tout le programme (tests de la forme de l'arbre).
#[cfg(test)]
pub(crate) fn strip_positions(p: &mut Program) {
    p.functions.iter_mut().flat_map(|f| &mut f.body).for_each(strip_at);
    p.main.iter_mut().for_each(strip_at);
}

/// Retire les positions (code recopié par l'inlining : il compte pour l'instruction de l'appelant).
fn strip_at(e: &mut Expr) {
    while let Expr::At(_, inner) = e {
        *e = std::mem::replace(&mut **inner, Expr::Int(0));
    }
    for c in children_mut(e) {
        strip_at(c);
    }
}

fn add_sorted<T: Ord + Copy>(v: &mut Vec<T>, xs: impl IntoIterator<Item = T>) {
    v.extend(xs);
    v.sort_unstable();
    v.dedup();
}

// --- globales constantes

fn constant_globals(p: &mut Program) {
    let ng = p.globals as usize;
    let mut sets = vec![0u32; ng];
    let mut count = |e: &Expr| {
        if let Expr::Set(VarRef::Global(g), _) = e {
            sets[*g as usize] += 1;
        }
    };
    p.functions.iter().flat_map(|f| &f.body).for_each(|e| walk(e, &mut count));
    p.main.iter().for_each(|e| walk(e, &mut count));
    // globales écrites par le code de l'objet de l'amorçage : jamais constantes
    for c in p.pre.iter().flat_map(|c| &c.written) {
        sets[*c as usize] += 2;
    }

    // globales lues et fonctions référencées (appel ou adresse) par chaque fonction
    let refs = |xs: &[Expr]| {
        let (mut reads, mut fns) = (HashSet::new(), Vec::new());
        xs.iter().for_each(|e| {
            walk(e, &mut |x| match x {
                Expr::Var(VarRef::Global(g)) => {
                    reads.insert(*g);
                }
                Expr::Call(ix, _) | Expr::FuncAddr(ix) => fns.push(*ix),
                _ => {}
            })
        });
        (reads, fns)
    };
    let per_fn: Vec<(HashSet<u64>, Vec<usize>)> = p
        .functions
        .iter()
        .map(|f| match f.pre {
            Some(k) => (p.pre[k].cells.iter().copied().collect(), p.pre[k].calls.clone()),
            None => refs(&f.body),
        })
        .collect();

    // parcours du niveau principal dans l'ordre : `maybe_read` = globales qu'un code déjà exécuté
    // a pu lire (une interruption ne peut lancer qu'une fonction dont l'adresse a été vue)
    let mut maybe_read: HashSet<u64> = HashSet::new();
    let mut visited = vec![false; p.functions.len()];
    let mut consts: Vec<Option<i64>> = vec![None; ng];
    for item in &p.main {
        let mut stmt = item;
        while let Expr::At(_, inner) = stmt {
            stmt = inner;
        }
        if let Expr::Set(VarRef::Global(g), v) = stmt {
            let mut v = (**v).clone();
            fold(&mut v);
            if let Expr::Int(n) = v
                && sets[*g as usize] == 1
                && !maybe_read.contains(g)
            {
                consts[*g as usize] = Some(n);
            }
        }
        let (reads, fns) = refs(std::slice::from_ref(item));
        maybe_read.extend(reads);
        let mut stack = fns;
        while let Some(ix) = stack.pop() {
            if !std::mem::replace(&mut visited[ix], true) {
                maybe_read.extend(per_fn[ix].0.iter().copied());
                stack.extend(per_fn[ix].1.iter().copied());
            }
        }
    }
    if consts.iter().all(Option::is_none) {
        return;
    }
    subst_constants(p, &consts);
}

/// Remplace la lecture de chaque globale constante par sa valeur ; notée dans `folded`.
fn subst_constants(p: &mut Program, consts: &[Option<i64>]) {
    fn subst(e: &mut Expr, consts: &[Option<i64>], used: &mut Vec<u64>) {
        if let Expr::Var(VarRef::Global(g)) = e
            && let Some(n) = consts[*g as usize]
        {
            used.push(*g);
            *e = Expr::Int(n);
            return;
        }
        for c in children_mut(e) {
            subst(c, consts, used);
        }
    }
    for f in &mut p.functions {
        let mut used = Vec::new();
        f.body.iter_mut().for_each(|e| subst(e, consts, &mut used));
        add_sorted(&mut f.folded, used);
    }
    let mut used = Vec::new();
    p.main.iter_mut().for_each(|e| subst(e, consts, &mut used));
    add_sorted(&mut p.main_folded, used);
}

// --- pliage

fn eval(op: BinOp, a: i64, b: i64) -> Option<i64> {
    use BinOp::*;
    Some(match op {
        Add => a.checked_add(b)?,
        Sub => a.checked_sub(b)?,
        Mul => a.checked_mul(b)?,
        Div if b != 0 => a.checked_div(b)?,
        Mod if b != 0 => a.checked_rem(b)?,
        Div | Mod => return None,
        And => a & b,
        Or => a | b,
        Xor => a ^ b,
        Shl | Shr | Shru if (b as u64) >= 64 => return None,
        Shl => ((a as u64) << b) as i64,
        Shr => a >> b,
        Shru => ((a as u64) >> b) as i64,
        Eq => (a == b) as i64,
        Neq => (a != b) as i64,
        Gt => (a > b) as i64,
        Gte => (a >= b) as i64,
        Lt => (a < b) as i64,
        Lte => (a <= b) as i64,
    })
}

/// Plie les constantes de `e` (de bas en haut).
pub fn fold(e: &mut Expr) {
    use Expr::*;
    for c in children_mut(e) {
        fold(c);
    }
    let new = match e {
        Bin(op, a, b) => match (&**a, &**b, *op) {
            (Int(x), Int(y), _) => eval(*op, *x, *y).map(Int),
            // éléments neutres (l'autre opérande est évalué une fois, comme avant)
            (x, Int(0), BinOp::Add | BinOp::Sub | BinOp::Or | BinOp::Xor | BinOp::Shl | BinOp::Shr | BinOp::Shru)
            | (x, Int(1), BinOp::Mul | BinOp::Div)
            | (Int(0), x, BinOp::Add | BinOp::Or | BinOp::Xor)
            | (Int(1), x, BinOp::Mul) => Some(x.clone()),
            // constante à droite (un littéral n'a pas d'effet : l'ordre d'évaluation est sans importance)
            (Int(x), y, BinOp::Add) => Some(Bin(BinOp::Add, Box::new(y.clone()), Box::new(Int(*x)))),
            // x - a = x + (-a)
            (x, Int(y), BinOp::Sub) => y.checked_neg().map(|n| Bin(BinOp::Add, Box::new(x.clone()), Box::new(Int(n)))),
            // (x + a) + b = x + (a + b) si a et b sont de même signe (mêmes dépassements)
            (Bin(BinOp::Add, x, ia), Int(b), BinOp::Add) => match **ia {
                Int(a) if (a >= 0) == (*b >= 0) => a.checked_add(*b).map(|s| Bin(BinOp::Add, x.clone(), Box::new(Int(s)))),
                _ => None,
            },
            _ => None,
        },
        // deux littéraux : le résultat, ou le repli en cas de dépassement
        OvfOr(op, a, b, alt) => match (&**a, &**b) {
            (Int(x), Int(y)) => Some(eval(*op, *x, *y).map_or_else(|| (**alt).clone(), Int)),
            _ => None,
        },
        Neg(a) => match **a {
            Int(x) => x.checked_neg().map(Int),
            _ => None,
        },
        Not(a) => match **a {
            Int(x) => Some(Int((x == 0) as i64)),
            _ => None,
        },
        If(c, t, f) => match **c {
            Int(0) => Some(f.as_ref().map_or(Int(0), |f| (**f).clone())),
            Int(_) => Some((**t).clone()),
            _ => None,
        },
        While(c, _) if **c == Int(0) => Some(Int(0)),
        _ => None,
    };
    if let Some(n) = new {
        *e = n;
        // la nouvelle forme peut encore se plier (ex. regroupement après la mise à droite)
        fold(e);
    }
}

// --- inlining

struct Callee {
    name: String,
    nparams: usize,
    nlocals: i64,
    body: Vec<Expr>,
    params: Vec<String>,
    local_names: Vec<String>,
}

/// Ce que l'inlining ajoute à la fonction en cours : noms des nouveaux locaux, dépendances.
struct Grown {
    names: Vec<String>,
    inlined: Vec<usize>,
    folded: Vec<u64>,
}

fn is_pure_const(e: &Expr) -> bool {
    matches!(
        e,
        Expr::Int(_)
            | Expr::Str(_)
            | Expr::FuncAddr(_)
            | Expr::HeapBase
            | Expr::HeapEnd
            | Expr::GlobalsEnd
            | Expr::SpareBase
            | Expr::SpareEnd
    )
}

/// Peut exécuter du code inconnu (appel, interruption) qui modifierait une globale.
fn may_run_code(e: &Expr) -> bool {
    any(e, &|x| {
        matches!(x, Expr::Call(..) | Expr::CallIndirect(..) | Expr::Sti | Expr::SetHandler(..))
    })
}

fn writes(e: &Expr, v: VarRef) -> bool {
    any(e, &|x| matches!(x, Expr::Set(w, _) if *w == v))
}

fn inline_functions(p: &mut Program) {
    let n = p.functions.len();
    // ordre : les appelés avant les appelants (parcours en profondeur, cycles coupés)
    let calls: Vec<Vec<usize>> = p
        .functions
        .iter()
        .map(|f| {
            let mut v = Vec::new();
            f.body.iter().for_each(|e| {
                walk(e, &mut |x| {
                    if let Expr::Call(ix, _) = x {
                        v.push(*ix);
                    }
                })
            });
            v
        })
        .collect();
    let mut order = Vec::with_capacity(n);
    let mut state = vec![0u8; n]; // 0 non vu, 1 en cours, 2 fini
    for root in 0..n {
        if state[root] != 0 {
            continue;
        }
        let mut stack = vec![(root, 0usize)];
        state[root] = 1;
        while let Some((f, i)) = stack.pop() {
            if i < calls[f].len() {
                stack.push((f, i + 1));
                let g = calls[f][i];
                if state[g] == 0 {
                    state[g] = 1;
                    stack.push((g, 0));
                }
            } else {
                state[f] = 2;
                order.push(f);
            }
        }
    }
    for f in order {
        let mut body = std::mem::take(&mut p.functions[f].body);
        let mut next = p.functions[f].nlocals;
        let mut grown = Grown {
            names: Vec::new(),
            inlined: Vec::new(),
            folded: Vec::new(),
        };
        for e in &mut body {
            inline_expr(e, f, &p.functions, &mut next, &mut grown, 0);
        }
        let func = &mut p.functions[f];
        func.body = body;
        func.nlocals = next;
        func.local_names.extend(grown.names);
        add_sorted(&mut func.inlined, grown.inlined);
        add_sorted(&mut func.folded, grown.folded);
    }
}

pub(crate) fn inlinable(f: &Function) -> bool {
    (f.ext.is_none() || !f.body.is_empty())
        && f.pre.is_none()
        && f.nparams <= INLINE_PARAMS
        && size(&f.body) <= INLINE_LIMIT
        && !f.body.iter().any(|e| any(e, &|x| matches!(x, Expr::Return(_))))
}

/// Profondeur maximale d'inlining dans un corps déjà déplié (appelés d'un cycle d'appels pas
/// encore traités).
const INLINE_DEPTH: usize = 4;

fn inline_expr(e: &mut Expr, me: usize, funcs: &[Function], next: &mut i64, grown: &mut Grown, depth: usize) {
    for c in children_mut(e) {
        inline_expr(c, me, funcs, next, grown, depth);
    }
    let Expr::Call(ix, args) = e else { return };
    let ix = *ix;
    if ix == me || !inlinable(&funcs[ix]) {
        return;
    }
    let f = &funcs[ix];
    let callee = Callee {
        name: f.name.clone(),
        nparams: f.nparams,
        nlocals: f.nlocals,
        body: f.body.clone(),
        params: f.params.clone(),
        local_names: f.local_names.clone(),
    };
    grown.inlined.push(ix);
    grown.inlined.extend(&f.inlined);
    grown.folded.extend(&f.folded);
    let args = std::mem::take(args);
    *e = expand(callee, args, next, &mut grown.names);
    // le corps d'un appelé pas encore traité (cycle) peut encore contenir des appels à inliner
    if depth < INLINE_DEPTH {
        inline_expr(e, me, funcs, next, grown, depth + 1);
    }
}

/// Expression qui ne fait que lire : constantes, variables, opérations, `load` (aucun effet, aucun
/// appel). Évaluée plus tard, elle rend la même valeur si rien de ce qu'elle lit n'a été écrit entre.
fn pure_reader(e: &Expr) -> bool {
    use Expr::*;
    match e {
        _ if is_pure_const(e) => true,
        Var(_) => true,
        Bin(_, a, b) => pure_reader(a) && pure_reader(b),
        Not(a) | Neg(a) | Load(_, a) => pure_reader(a),
        _ => false,
    }
}

/// Lectures du paramètre `v` dans `e` : nombre, et 1 si l'une est dans une boucle.
fn param_reads(e: &Expr, v: VarRef, in_loop: bool, n: &mut usize, looped: &mut bool) {
    if let Expr::Var(w) = e
        && *w == v
    {
        *n += 1;
        *looped |= in_loop;
    }
    let inner = in_loop || matches!(e, Expr::While(..));
    for c in children(e) {
        param_reads(c, v, inner, n, looped);
    }
}

/// Argument substitué tel quel dans le corps (au lieu d'un local temporaire) : il ne fait que lire,
/// les arguments suivants aussi (rien n'est écrit entre son évaluation d'origine et sa lecture), le
/// paramètre est lu une seule fois, hors d'une boucle ; s'il lit la mémoire ou une globale, le corps
/// n'exécute aucun code et n'écrit ni la mémoire ni ces globales.
fn substitutable(a: &Expr, later: &[Expr], param: VarRef, body: &[Expr], body_runs_code: bool) -> bool {
    if !pure_reader(a) || !later.iter().all(pure_reader) {
        return false;
    }
    let (mut n, mut looped) = (0, false);
    body.iter().for_each(|e| param_reads(e, param, false, &mut n, &mut looped));
    if n != 1 || looped {
        return false;
    }
    let reads_mem = any(a, &|x| matches!(x, Expr::Load(..)));
    let mut globals = Vec::new();
    walk(a, &mut |x| {
        if let Expr::Var(g @ VarRef::Global(_)) = x {
            globals.push(*g)
        }
    });
    if !reads_mem && globals.is_empty() {
        return true;
    }
    !body_runs_code
        && !(reads_mem && body.iter().any(|e| any(e, &|x| matches!(x, Expr::Store(..)))))
        && !globals.iter().any(|g| body.iter().any(|e| writes(e, *g)))
}

fn expand(c: Callee, args: Vec<Expr>, next: &mut i64, names: &mut Vec<String>) -> Expr {
    let np = c.nparams as i64;
    let base = *next;
    *next += c.nlocals;
    names.extend(c.local_names.iter().map(|n| format!("{}/{n}", c.name)));
    let body_runs_code = c.body.iter().any(may_run_code);
    let mut pre = Vec::new();
    let mut subst: Vec<Expr> = Vec::with_capacity(args.len());
    for (i, a) in args.iter().enumerate() {
        let param = VarRef::Local(i as i64 - np);
        let assigned = c.body.iter().any(|e| writes(e, param));
        let later = &args[i + 1..];
        let direct = !assigned
            && match a {
                _ if is_pure_const(a) => true,
                Expr::Var(v @ VarRef::Local(_)) => !later.iter().any(|x| writes(x, *v)),
                Expr::Var(v @ VarRef::Global(_)) => {
                    !body_runs_code && !c.body.iter().any(|x| writes(x, *v)) && !later.iter().any(|x| may_run_code(x) || writes(x, *v))
                }
                _ => false,
            }
            || (!assigned && substitutable(a, later, param, &c.body, body_runs_code));
        if direct {
            subst.push(a.clone());
        } else {
            let t = *next;
            *next += 1;
            names.push(format!("{}/arg:{}", c.name, c.params[i]));
            pre.push(Expr::Set(VarRef::Local(t), Box::new(a.clone())));
            subst.push(Expr::Var(VarRef::Local(t)));
        }
    }
    fn rename(e: &mut Expr, base: i64, np: i64, subst: &[Expr]) {
        let map = |k: i64| -> Result<i64, usize> { if k >= 0 { Ok(base + k) } else { Err((k + np) as usize) } };
        match e {
            Expr::Var(VarRef::Local(k)) => match map(*k) {
                Ok(k2) => *k = k2,
                Err(i) => *e = subst[i].clone(),
            },
            Expr::Set(VarRef::Local(k), v) => {
                rename(v, base, np, subst);
                match map(*k) {
                    Ok(k2) => *k = k2,
                    // un paramètre affecté a toujours son local temporaire
                    Err(i) => match subst[i] {
                        Expr::Var(VarRef::Local(t)) => *k = t,
                        _ => unreachable!("paramètre affecté sans temporaire"),
                    },
                }
            }
            _ => {
                for ch in children_mut(e) {
                    rename(ch, base, np, subst);
                }
            }
        }
    }
    let mut body = c.body;
    for e in &mut body {
        strip_at(e);
        rename(e, base, np, &subst);
    }
    pre.extend(body);
    match pre.len() {
        0 => Expr::Int(0),
        1 => pre.pop().unwrap(),
        _ => Expr::Begin(pre),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::{CompileOptions, analyze::analyze, compile_with, reader::read};
    use Expr::*;

    fn optimized(src: &str) -> Program {
        let mut p = analyze(&read(src).unwrap()).unwrap();
        optimize(&mut p);
        strip_positions(&mut p);
        p
    }

    fn run(src: &str) -> Result<Vec<i64>, crate::VmError> {
        let c = compile_with(
            src,
            &CompileOptions {
                heap_cells: 256,
                prelude: false,
                spare_globals: 0,
            },
        )
        .unwrap();
        let mut vm = c.vm(4096).unwrap();
        vm.run()?;
        Ok(vm.output().to_vec())
    }

    #[test]
    fn folds_literal_arithmetic_only_when_it_succeeds() {
        let p = optimized("(+ 1 (* 2 3)) (/ 7 0) (+ 9223372036854775807 1) (<< 1 64) (- 3) (not 0) (< 1 2)");
        assert_eq!(p.main[0], Int(7));
        assert!(matches!(p.main[1], Bin(BinOp::Div, ..)));
        assert!(matches!(p.main[2], Bin(BinOp::Add, ..)));
        assert!(matches!(p.main[3], Bin(BinOp::Shl, ..)));
        assert_eq!(&p.main[4..], &[Int(-3), Int(1), Int(1)]);
        assert_eq!(run("(print (/ 7 0))"), Err(crate::VmError::DivByZero));
        assert_eq!(run("(print (+ 9223372036854775807 1))"), Err(crate::VmError::Overflow));
    }

    #[test]
    fn neutral_elements_and_regrouping() {
        let p = optimized("(define (f x) (+ (+ 3 x) 4)) (define (g x) (* (+ x 0) 1)) (define (h x) (- (+ x 1) 1))");
        assert_eq!(
            p.functions[0].body,
            vec![Bin(BinOp::Add, Box::new(Var(VarRef::Local(-1))), Box::new(Int(7)))]
        );
        assert_eq!(p.functions[1].body, vec![Var(VarRef::Local(-1))]);
        // signes opposés : pas de regroupement (le dépassement intermédiaire reste)
        assert!(matches!(&p.functions[2].body[0], Bin(BinOp::Add, a, _) if matches!(**a, Bin(..))));
        assert_eq!(
            run("(define (h x) (- (+ x 1) 1)) (print (h 9223372036854775807))"),
            Err(crate::VmError::Overflow)
        );
    }

    #[test]
    fn constant_globals_are_substituted_unless_read_before_definition() {
        let p = optimized("(define a 3) (define b 4) (set! b 5) (define (get-c) c) (print (get-c)) (define c 6) (define (f) (+ a b c))");
        // a : constante ; b : modifiée ; c : lue (par get-c) avant son define
        let f = p.functions.iter().find(|f| f.name == "f").unwrap();
        assert!(!format!("{:?}", f.body).contains("Global(0)"), "{:?}", f.body);
        assert!(format!("{:?}", f.body).contains("Global(1)"));
        assert!(format!("{:?}", f.body).contains("Global(2)"));
        assert_eq!(
            run("(define a 3) (define b 4) (set! b 5) (define (get-c) c) (print (get-c)) (define c 6) (define (f) (+ a b c)) (print (f))"),
            Ok(vec![0, 14])
        );
        // une fonction dont l'adresse est prise (handler, appel indirect) compte aussi
        assert_eq!(
            run("(define (k) d) (define p k) (print (call p)) (define d 2) (print (call p))"),
            Ok(vec![0, 2])
        );
    }

    #[test]
    fn small_functions_are_inlined_and_keep_their_semantics() {
        let p = optimized("(define (sq x) (* x x)) (define (f y) (sq (+ y 1)))");
        let f = p.functions.iter().find(|f| f.name == "f").unwrap();
        assert!(!format!("{:?}", f.body).contains("Call"), "{:?}", f.body);
        // l'argument est évalué une fois, dans un local de l'appelant
        assert_eq!(f.nlocals, 1);
        assert_eq!(
            run("(define (sq x) (* x x)) (define (f y) (sq (+ y 1))) (print (f 4))"),
            Ok(vec![25])
        );
        // ordre d'évaluation et effets des arguments
        assert_eq!(
            run("(define n 0) (define (tick) (set! n (+ n 1)) n) (define (sub a b) (- a b))
                 (define (f) (sub (tick) (tick))) (print (f)) (print n)"),
            Ok(vec![-1, 2])
        );
        // un argument variable modifié par un argument suivant n'est pas substitué
        assert_eq!(
            run("(define (pair a b) (+ (* a 10) b)) (define (f x) (pair x (begin (set! x 5) x))) (print (f 1))"),
            Ok(vec![15])
        );
        // une globale lue par le corps après un appel qui la modifie
        assert_eq!(
            run("(define g 1) (define (bump) (set! g 7) 0) (define (h a) (+ (bump) a)) (define (f) (h g)) (print (f))"),
            Ok(vec![1])
        );
        // paramètre affecté, locaux de l'appelé, appel dans une boucle
        assert_eq!(
            run("(define (acc a) (let ((t (* a 2))) (set! a (+ a t)) a))
                 (define (f) (let ((s 0) (i 0)) (while (< i 4) (set! s (+ s (acc i))) (set! i (+ i 1))) s))
                 (print (f))"),
            Ok(vec![18])
        );
        // récursion et return : pas d'inlining
        let p = optimized("(define (r n) (if (= n 0) 0 (r (- n 1)))) (define (q n) (return n)) (define (f) (+ (r 3) (q 1)))");
        let f = p.functions.iter().find(|f| f.name == "f").unwrap();
        assert_eq!(format!("{:?}", f.body).matches("Call").count(), 2);
    }

    fn nlocals_of(src: &str, name: &str) -> i64 {
        optimized(src).functions.iter().find(|f| f.name == name).unwrap().nlocals
    }

    #[test]
    fn a_pure_argument_read_once_is_substituted_without_a_local() {
        // lu une fois : substitué (aucun local) ; lu deux fois ou dans une boucle : un local
        assert_eq!(nlocals_of("(define (inc x) (+ x 1)) (define (f y) (inc (* y 2)))", "f"), 0);
        assert_eq!(nlocals_of("(define (sq x) (* x x)) (define (f y) (sq (+ y 1)))", "f"), 1);
        assert_eq!(
            nlocals_of(
                "(define (w x) (let ((i 0)) (while (< i x) (set! i (+ i 1))) i)) (define (f y) (w (+ y 1)))",
                "f"
            ),
            2
        );
        // un argument suivant qui écrit : l'argument garde son local (ordre d'évaluation)
        assert_eq!(
            run("(define (pair a b) (+ (* a 10) b)) (define (f x) (pair (+ x 1) (begin (set! x 5) x))) (print (f 1))"),
            Ok(vec![25])
        );
        // lecture de la mémoire, corps qui écrit la mémoire avant de lire le paramètre : un local
        assert_eq!(
            run("(define (put p v) (store p 9) v) (define (f) (store (heap-base) 3) (put (heap-base) (load (heap-base)))) (print (f))"),
            Ok(vec![3])
        );
        assert_eq!(
            nlocals_of(
                "(define (put p v) (store p 9) v) (define (f) (put (heap-base) (load (heap-base))))",
                "f"
            ),
            1
        );
        // lecture d'une globale que le corps écrit : un local
        assert_eq!(
            run("(define g 1) (define (h a) (set! g 7) a) (define (f) (h (+ g 1))) (print (f))"),
            Ok(vec![2])
        );
        // substitué : même résultat
        assert_eq!(
            run("(define (inc x) (+ x 1)) (define (f y) (inc (* y 2))) (print (f 20))"),
            Ok(vec![41])
        );
    }
}
