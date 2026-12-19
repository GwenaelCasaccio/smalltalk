//! Points sûrs du GC (runtime Smalltalk) : un objet jeune bouge à chaque collecte, un objet
//! ancien au compactage ; une valeur d'objet gardée dans un local, ou sur la pile de la VM, à
//! travers un appel qui peut collecter désigne ensuite l'ancienne place.
//!
//! Déclarations (`(declare (genre nom…)…)`, voir `analyze`) :
//! - `gc-safe-point f…` : un appel de `f` peut collecter (le corps de `f` n'est pas regardé) ;
//!   une fonction qui en appelle une, directement ou non, peut collecter aussi, de même qu'un
//!   appel indirect (`call`) ;
//! - `gc-no-collect f…` : un appel de `f` ne collecte jamais (malgré ses appels) ;
//! - `gc-unchecked f…` : le corps de `f` n'est pas vérifié (le GC lui-même, adresses brutes) ;
//! - `oop-result f…` : `f` rend un objet ;
//! - `gc-roots f…` : les globales affectées dans `f` désignent des objets (`roots-map!`) ;
//! - `gc-stale-ok f…` : `f` peut recevoir une valeur peut-être déplacée sans la suivre (test
//!   d'entier tagué : `int?`, `int-val`…) ;
//! - `gc-indirect-safe f…` : les appels indirects de `f` ne collectent pas (code qui vient d'être
//!   compilé : définitions seulement) ;
//! - `gc-guarded f local…` : dans `f`, ces locaux ne sont relus après un point sûr que sous une
//!   garde (compteur `gc-moves` inchangé) ; l'analyse, qui ne suit pas les chemins, ne les signale pas ;
//! - `gc-barrier f…` : `f` écrit des objets en mémoire sans la barrière d'écriture, à bon droit
//!   (la barrière elle-même, objets qu'on vient d'allouer, contextes).
//!
//! - `gc-transient g…` : les globales `g` ne gardent un objet que le temps d'une opération (registre
//!   recalculé après chaque collecte, état d'un décodage, d'une compilation) : elles ne sont pas des
//!   racines ; dans chaque fonction, une telle globale relue après un point sûr est signalée.
//!
//! Racines et barrière : une globale qui reçoit un objet doit être affectée par une fonction
//! `gc-roots` (`roots-map!`) ou déclarée `gc-transient` ; un objet écrit par `store`/`aset!` hors d'une fonction `gc-barrier`
//! ou `gc-unchecked` est signalé (passer par `oop-at-put!`, `wb!`).
//!
//! Inférence : une fonction rend un objet si l'une de ses valeurs de retour en est un ; un
//! paramètre est un objet si un appel lui en passe un ; un local l'est après une affectation par
//! un objet. Analyse dans l'ordre d'évaluation (celui de `opt::children`), branches réunies, boucles
//! jusqu'au point fixe ; une valeur lue n'est suivie que dans les locaux (pas en mémoire).

use std::collections::{HashMap, HashSet};

use super::super::ast::*;
use super::super::opt::children;
use super::super::{LangError, Span};

const KINDS: [&str; 10] = [
    "gc-safe-point",
    "gc-no-collect",
    "gc-unchecked",
    "oop-result",
    "gc-roots",
    "gc-stale-ok",
    "gc-indirect-safe",
    "gc-guarded",
    "gc-barrier",
    "gc-transient",
];

/// État d'un local : sans objet, objet, objet gardé à travers un point sûr (ligne de ce point).
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
enum V {
    Clean,
    Oop,
    /// ligne du point sûr, fonction appelée (None : appel indirect)
    Stale(u32, Option<usize>),
}

#[derive(Clone, PartialEq, Eq)]
struct State {
    vars: Vec<V>,
    /// Chemin terminé (`return`, `trap`) : sans effet sur une réunion.
    dead: bool,
}

impl State {
    fn join(&mut self, o: &State) {
        if o.dead {
            return;
        }
        if self.dead {
            *self = o.clone();
            return;
        }
        for (a, b) in self.vars.iter_mut().zip(&o.vars) {
            *a = (*a).max(*b);
        }
    }
}

struct Info {
    /// Globales `gc-transient` (cellules) : suivies comme des locaux, après ceux de la fonction.
    transient: Vec<u64>,
    collects: Vec<bool>,
    /// Pourquoi une fonction peut collecter : déclarée (None), appelle `g` (Some(Some(g))), appel
    /// indirect (Some(None)).
    why: Vec<Option<Option<usize>>>,
    ret_oop: Vec<bool>,
    param_oop: Vec<Vec<bool>>,
    unchecked: Vec<bool>,
    stale_ok: Vec<bool>,
    root_globals: HashSet<u64>,
}

struct Walker<'a> {
    info: &'a Info,
    /// Fonction en cours (None : niveau principal) et nombre de ses paramètres.
    nparams: i64,
    loc: Loc,
    /// Inférence : valeur de retour objet, paramètres objets vus aux appels.
    ret: bool,
    params_seen: Vec<(usize, usize)>,
    /// Vérification : avertissements, un par local et par ligne.
    report: bool,
    warnings: Vec<(Loc, String)>,
    names: Vec<String>,
    fnames: &'a [String],
    indirect_safe: bool,
    guarded: &'a [&'a str],
    /// Fonction qui écrit des objets sans barrière (déclarée `gc-barrier`, ou non vérifiée).
    barrier: bool,
    /// Première case des globales transitoires dans l'état.
    tbase: usize,
    p: &'a Program,
}

impl Walker<'_> {
    fn warn(&mut self, msg: String) {
        if self.report && !self.warnings.iter().any(|(l, m)| *l == self.loc && *m == msg) {
            self.warnings.push((self.loc, msg));
        }
    }

    fn slot(&self, k: i64) -> usize {
        (k + self.nparams) as usize
    }

    /// Valeur d'objet, sans réévaluer (variable, appel d'une fonction qui rend un objet).
    fn oop_value(&self, e: &Expr, st: &State) -> bool {
        match e {
            Expr::Var(VarRef::Local(k)) => st.vars[self.slot(*k)] != V::Clean,
            Expr::Var(VarRef::Global(g)) => match self.transient_slot(*g) {
                Some(s) => st.vars[s] != V::Clean,
                None => self.info.root_globals.contains(g),
            },
            Expr::Call(f, _) => self.info.ret_oop[*f],
            Expr::Begin(xs) => xs.last().is_some_and(|x| self.oop_value(x, st)),
            Expr::At(_, x) => self.oop_value(x, st),
            Expr::If(_, t, f) => self.oop_value(t, st) || f.as_ref().is_some_and(|f| self.oop_value(f, st)),
            Expr::Case(_, _, arms, d) => arms.iter().any(|a| self.oop_value(a, st)) || d.as_ref().is_some_and(|d| self.oop_value(d, st)),
            _ => false,
        }
    }

    fn transient_slot(&self, g: u64) -> Option<usize> {
        self.info.transient.iter().position(|&t| t == g).map(|j| self.tbase + j)
    }

    /// Lecture d'une case (local ou globale transitoire) : objet ? (signalée si gardée à travers un
    /// point sûr)
    fn read_slot(&mut self, s: usize, st: &State) -> bool {
        if let V::Stale(line, callee) = st.vars[s]
            && !self.guarded.contains(&self.names[s].as_str())
        {
            let name = self.names[s].clone();
            let chain = self.chain(callee);
            self.warn(format!(
                "`{name}` holds an object across the safe point of line {line} ({chain}): reread it"
            ));
        }
        st.vars[s] != V::Clean
    }

    /// Adresse dans un objet : objet plus un décalage.
    fn oop_address(&self, e: &Expr, st: &State) -> bool {
        match e {
            Expr::Bin(BinOp::Add | BinOp::Sub, a, b) => self.oop_address(a, st) || self.oop_address(b, st),
            _ => self.oop_value(e, st),
        }
    }

    /// Évalue les enfants dans l'ordre, chacun laissant sa valeur sur la pile : une valeur
    /// d'objet déjà là pendant un enfant qui collecte est signalée.
    fn operands(&mut self, xs: &[&Expr], st: &mut State) -> bool {
        let (mut held, mut collects) = (false, false);
        for x in xs {
            let (o, c) = self.walk(x, st);
            if c && held {
                self.warn("an object stays on the VM stack across a safe point".into());
            }
            held |= o;
            collects |= c;
        }
        collects
    }

    fn collect(&mut self, st: &mut State, callee: Option<usize>) {
        for v in st.vars.iter_mut() {
            if *v == V::Oop {
                *v = V::Stale(self.loc.line, callee);
            }
        }
    }

    /// `f → g → … → point sûr` : pourquoi un appel peut collecter.
    fn chain(&self, callee: Option<usize>) -> String {
        let mut out = String::new();
        let mut cur = callee;
        for _ in 0..8 {
            match cur {
                None => {
                    out.push_str("indirect call");
                    return out;
                }
                Some(g) => {
                    out.push_str(&self.fnames[g]);
                    match self.info.why[g] {
                        None => return out,
                        Some(next) => {
                            out.push_str(" → ");
                            cur = next;
                        }
                    }
                }
            }
        }
        out.push('…');
        out
    }

    /// (valeur d'objet, peut collecter)
    fn walk(&mut self, e: &Expr, st: &mut State) -> (bool, bool) {
        if st.dead {
            return (false, false);
        }
        match e {
            Expr::At(l, x) => {
                self.loc = *l;
                self.walk(x, st)
            }
            Expr::Var(VarRef::Local(k)) => {
                let s = self.slot(*k);
                (self.read_slot(s, st), false)
            }
            Expr::Var(VarRef::Global(g)) => match self.transient_slot(*g) {
                Some(s) => (self.read_slot(s, st), false),
                None => (self.info.root_globals.contains(g), false),
            },
            Expr::Set(var, x) => {
                let (o, c) = self.walk(x, st);
                match var {
                    VarRef::Local(k) => {
                        let s = self.slot(*k);
                        st.vars[s] = if o { V::Oop } else { V::Clean };
                    }
                    VarRef::Global(g) => {
                        if let Some(s) = self.transient_slot(*g) {
                            st.vars[s] = if o { V::Oop } else { V::Clean };
                        } else if o && !self.info.root_globals.contains(g) {
                            let name = &self.p.global_names[*g as usize].name;
                            self.warn(format!("global `{name}` receives an object but is not a root (roots function)"));
                        }
                    }
                }
                (false, c)
            }
            Expr::Store(_, a, v) => {
                let c = self.operands(&[a, v], st);
                if !self.barrier && self.oop_value(v, st) && self.oop_address(a, st) {
                    self.warn("an object is stored without the write barrier (oop-at-put!, wb!)".into());
                }
                (false, c)
            }
            Expr::If(c, t, f) => {
                let (_, c0) = self.walk(c, st);
                let mut other = st.clone();
                let (ot, ct) = self.walk(t, st);
                let (of, cf) = match f {
                    Some(f) => self.walk(f, &mut other),
                    None => (false, false),
                };
                st.join(&other);
                (ot || of, c0 || ct || cf)
            }
            // une seule clause (ou le défaut) s'exécute : chacune part de l'état après la valeur
            Expr::Case(x, _, arms, d) => {
                let (_, mut c) = self.walk(x, st);
                let start = st.clone();
                let mut o = false;
                let mut first = true;
                for a in arms.iter().chain(d.iter().map(|b| &**b)) {
                    let mut s2 = start.clone();
                    let (oa, ca) = self.walk(a, &mut s2);
                    o |= oa;
                    c |= ca;
                    if first {
                        *st = s2;
                        first = false;
                    } else {
                        st.join(&s2);
                    }
                }
                // sans défaut : une valeur hors de la table ne fait rien
                if d.is_none() {
                    st.join(&start);
                }
                (o, c)
            }
            Expr::While(c, body) => {
                let mut collects = false;
                loop {
                    let before = st.clone();
                    collects |= self.walk(c, st).1;
                    let after_test = st.clone();
                    for x in body {
                        collects |= self.walk(x, st).1;
                    }
                    st.join(&before);
                    st.join(&after_test);
                    if *st == before {
                        break;
                    }
                }
                (false, collects)
            }
            Expr::Begin(xs) => {
                let (mut o, mut c) = (false, false);
                for x in xs {
                    let r = self.walk(x, st);
                    o = r.0;
                    c |= r.1;
                }
                (o, c)
            }
            Expr::And(xs) | Expr::Or(xs) => {
                let mut c = false;
                let mut skipped = st.clone();
                for (i, x) in xs.iter().enumerate() {
                    c |= self.walk(x, st).1;
                    if i + 1 < xs.len() {
                        skipped.join(st);
                    }
                }
                st.join(&skipped);
                (false, c)
            }
            Expr::OvfOr(_, a, b, alt) => {
                let c = self.operands(&[a, b], st);
                let mut other = st.clone();
                let (_, ca) = self.walk(alt, &mut other);
                st.join(&other);
                (false, c || ca)
            }
            Expr::Call(f, args) => {
                let xs: Vec<&Expr> = args.iter().collect();
                let mut collects = false;
                let mut held = false;
                for (i, x) in xs.iter().enumerate() {
                    let stale_ok = self.info.stale_ok[*f] && matches!(x, Expr::Var(VarRef::Local(_)));
                    let (o, c) = if stale_ok {
                        let s = if let Expr::Var(VarRef::Local(k)) = x { self.slot(*k) } else { 0 };
                        (st.vars[s] != V::Clean, false)
                    } else {
                        self.walk(x, st)
                    };
                    if c && held {
                        self.warn("an object stays on the VM stack across a safe point".into());
                    }
                    held |= o;
                    collects |= c;
                    if o {
                        self.params_seen.push((*f, i));
                    }
                }
                if self.info.collects[*f] {
                    self.collect(st, Some(*f));
                    collects = true;
                }
                (self.info.ret_oop[*f], collects)
            }
            Expr::CallIndirect(f, args) => {
                let mut xs: Vec<&Expr> = args.iter().collect();
                xs.push(f);
                let c = self.operands(&xs, st);
                if self.indirect_safe {
                    return (false, c);
                }
                self.collect(st, None);
                (false, true)
            }
            Expr::Return(x) => {
                if let Some(x) = x {
                    let (o, _) = self.walk(x, st);
                    self.ret |= o;
                }
                st.dead = true;
                (false, false)
            }
            Expr::Trap(_) => {
                st.dead = true;
                (false, false)
            }
            _ => {
                let xs = children(e);
                (false, self.operands(&xs, st))
            }
        }
    }
}

/// Avertissements (position, message) : déclarations inconnues, objets gardés à travers un
/// point sûr. Sans déclaration `gc-safe-point`, rien n'est vérifié.
/// Ce que l'analyse sait des fonctions et des globales du programme, pour le vérificateur du
/// Smalltalk système (épique #299, étape 2) : ses appels au Lisp (`Lisp call:`) en héritent les
/// effets sans les redéclarer.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct GcFacts {
    /// fonctions dont un appel peut collecter (déclarées ou par leurs appels)
    pub collects: Vec<String>,
    /// fonctions qui rendent un objet (déclarées ou inférées)
    pub oop_result: Vec<String>,
    /// fonctions qui acceptent une valeur peut-être déplacée (`gc-stale-ok`)
    pub stale_ok: Vec<String>,
    /// paramètres objets (inférés) : fonction, rangs
    pub oop_params: Vec<(String, Vec<usize>)>,
    /// globales racines (affectées par une fonction `gc-roots`) et transitoires (`gc-transient`)
    pub roots: Vec<String>,
    pub transients: Vec<String>,
}

pub fn check(p: &Program) -> Vec<LangError> {
    analyze_gc(p, None)
}

/// Les faits de l'analyse (vides si le programme ne déclare aucun point sûr).
pub fn facts(p: &Program) -> GcFacts {
    let mut f = GcFacts::default();
    analyze_gc(p, Some(&mut f));
    f
}

fn analyze_gc(p: &Program, facts: Option<&mut GcFacts>) -> Vec<LangError> {
    let mut out = Vec::new();
    let fix: HashMap<&str, usize> = p.functions.iter().enumerate().map(|(i, f)| (f.name.as_str(), i)).collect();
    let n = p.functions.len();
    let mut declared: HashMap<&str, Vec<usize>> = HashMap::new();
    for d in &p.declarations {
        if !KINDS.contains(&d.kind.as_str()) {
            out.push(LangError::new(format!("unknown declaration `{}`", d.kind), d.span));
            continue;
        }
        let names = match d.kind.as_str() {
            "gc-guarded" => &d.names[..d.names.len().min(1)],
            "gc-transient" => &[][..],
            _ => &d.names[..],
        };
        for name in names {
            match fix.get(name.as_str()) {
                Some(&i) => declared.entry(d.kind.as_str()).or_default().push(i),
                None => out.push(LangError::new(
                    format!("`{name}` is not a function (declaration `{}`)", d.kind),
                    d.span,
                )),
            }
        }
    }
    let flags = |kind: &str| {
        let mut v = vec![false; n];
        declared.get(kind).into_iter().flatten().for_each(|&i| v[i] = true);
        v
    };
    let seeds = flags("gc-safe-point");
    if !seeds.contains(&true) {
        return out;
    }
    let no_collect = flags("gc-no-collect");
    let indirect_safe = flags("gc-indirect-safe");
    let barrier = flags("gc-barrier");
    // locaux gardés, par fonction
    let mut guarded: HashMap<usize, Vec<&str>> = HashMap::new();
    for d in p.declarations.iter().filter(|d| d.kind == "gc-guarded") {
        if let Some(&f) = d.names.first().and_then(|n| fix.get(n.as_str())) {
            let func = &p.functions[f];
            for l in &d.names[1..] {
                if func.params.iter().chain(&func.local_names).any(|x| x == l) {
                    guarded.entry(f).or_default().push(l);
                } else {
                    out.push(LangError::new(
                        format!("`{l}` is not a local of `{}` (declaration `gc-guarded`)", func.name),
                        d.span,
                    ));
                }
            }
        }
    }
    // fonctions qui peuvent collecter : point fixe sur les appels
    let mut collects = seeds.clone();
    let mut why: Vec<Option<Option<usize>>> = vec![None; n];
    loop {
        let mut changed = false;
        for (i, f) in p.functions.iter().enumerate() {
            if collects[i] || no_collect[i] || f.ext.is_some() {
                continue;
            }
            let mut found = None;
            for e in &f.body {
                let mut stack = vec![e];
                while let Some(x) = stack.pop() {
                    match x {
                        Expr::Call(g, _) if collects[*g] => found = found.or(Some(Some(*g))),
                        Expr::CallIndirect(..) if !indirect_safe[i] => found = found.or(Some(None)),
                        _ => {}
                    }
                    stack.extend(children(x));
                }
            }
            if found.is_some() {
                collects[i] = true;
                why[i] = found;
                changed = true;
            }
        }
        if !changed {
            break;
        }
    }
    let mut transient: Vec<u64> = Vec::new();
    for d in p.declarations.iter().filter(|d| d.kind == "gc-transient") {
        for g in &d.names {
            match p.global_names.iter().position(|n| &n.name == g && !n.hidden) {
                Some(c) => transient.push(c as u64),
                None => out.push(LangError::new(
                    format!("`{g}` is not a global (declaration `gc-transient`)"),
                    d.span,
                )),
            }
        }
    }
    let mut root_globals = HashSet::new();
    for &i in declared.get("gc-roots").into_iter().flatten() {
        for e in &p.functions[i].body {
            let mut stack = vec![e];
            while let Some(x) = stack.pop() {
                if let Expr::Set(VarRef::Global(g), _) = x {
                    root_globals.insert(*g);
                }
                stack.extend(children(x));
            }
        }
    }
    let fnames: Vec<String> = p.functions.iter().map(|f| f.name.clone()).collect();
    let mut info = Info {
        transient,
        collects,
        why,
        ret_oop: flags("oop-result"),
        param_oop: p.functions.iter().map(|f| vec![false; f.nparams]).collect(),
        unchecked: flags("gc-unchecked"),
        stale_ok: flags("gc-stale-ok"),
        root_globals,
    };
    for &i in declared.get("gc-safe-point").into_iter().flatten() {
        info.unchecked[i] = true;
    }
    // inférence (résultats et paramètres objets), puis vérification
    for report in [false, true] {
        loop {
            let mut changed = false;
            for (i, f) in p
                .functions
                .iter()
                .enumerate()
                .map(|(i, f)| (Some(i), Some(f)))
                .chain([(None, None)])
            {
                if f.is_some_and(|f| f.ext.is_some()) {
                    continue;
                }
                let (body, nparams, nlocals) = match f {
                    Some(f) => (&f.body, f.nparams, f.nlocals as usize),
                    None => (&p.main, 0, 0),
                };
                let mut names: Vec<String> = f.map(|f| f.params.clone()).unwrap_or_default();
                names.extend(f.map(|f| f.local_names.clone()).unwrap_or_default());
                names.extend(info.transient.iter().map(|&g| p.global_names[g as usize].name.clone()));
                // une globale transitoire peut désigner un objet à l'entrée
                let mut vars = vec![V::Clean; nparams + nlocals];
                vars.extend(info.transient.iter().map(|_| V::Oop));
                if let Some(i) = i {
                    for (k, &o) in info.param_oop[i].iter().enumerate() {
                        if o {
                            vars[k] = V::Oop;
                        }
                    }
                }
                let mut w = Walker {
                    info: &info,
                    nparams: nparams as i64,
                    loc: f.map_or(Loc::default(), |f| f.loc),
                    ret: false,
                    params_seen: Vec::new(),
                    report: report && !i.is_some_and(|i| info.unchecked[i]),
                    warnings: Vec::new(),
                    names,
                    fnames: &fnames,
                    indirect_safe: i.is_some_and(|i| indirect_safe[i]),
                    barrier: i.is_some_and(|i| barrier[i] || info.unchecked[i]),
                    tbase: nparams + nlocals,
                    p,
                    guarded: i.and_then(|i| guarded.get(&i)).map_or(&[], |v| v.as_slice()),
                };
                let mut st = State { vars, dead: false };
                let mut last = (false, false);
                for e in body {
                    last = w.walk(e, &mut st);
                }
                let ret = w.ret || (!st.dead && last.0);
                let seen = std::mem::take(&mut w.params_seen);
                let warnings = std::mem::take(&mut w.warnings);
                if let Some(i) = i
                    && ret
                    && !info.ret_oop[i]
                {
                    info.ret_oop[i] = true;
                    changed = true;
                }
                for (g, k) in seen {
                    if !info.param_oop[g][k] {
                        info.param_oop[g][k] = true;
                        changed = true;
                    }
                }
                for (l, m) in warnings {
                    out.push(LangError::new(
                        m,
                        Span {
                            line: l.line as usize,
                            col: 0,
                            file: l.file,
                        },
                    ));
                }
            }
            if report || !changed {
                break;
            }
        }
    }
    if let Some(facts) = facts {
        let names = |v: &[bool]| -> Vec<String> {
            let mut r: Vec<String> = (0..n).filter(|&i| v[i]).map(|i| fnames[i].clone()).collect();
            r.sort();
            r
        };
        facts.collects = names(&info.collects);
        facts.oop_result = names(&info.ret_oop);
        facts.stale_ok = names(&info.stale_ok);
        let mut params: Vec<(String, Vec<usize>)> = (0..n)
            .filter_map(|i| {
                let ks: Vec<usize> = (0..info.param_oop[i].len()).filter(|&k| info.param_oop[i][k]).collect();
                (!ks.is_empty()).then(|| (fnames[i].clone(), ks))
            })
            .collect();
        params.sort();
        facts.oop_params = params;
        let globals = |gs: &mut dyn Iterator<Item = u64>| -> Vec<String> {
            let mut r: Vec<String> = gs.map(|g| p.global_names[g as usize].name.clone()).collect();
            r.sort();
            r.dedup();
            r
        };
        facts.roots = globals(&mut info.root_globals.iter().copied());
        facts.transients = globals(&mut info.transient.iter().copied());
    }
    out
}
