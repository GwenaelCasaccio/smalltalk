//! Compilation à l'exécution (plan du Lisp vivant, étape 5) : le compilateur Rust appelé comme un
//! service par le programme en cours (`fs::LISP_COMPILE`, `vm::CodeService`). Une unité (formes
//! Lisp : fonctions, globales, structures, expressions) est compilée contre ce qui est déjà
//! présent (métadonnées de débogage) puis ajoutée à la fin du code.
//!
//! - Une fonction redéfinie reçoit un nouveau code ; chacune de ses anciennes entrées est
//!   remplacée par un saut vers lui (appels déjà compilés, adresses prises, handlers).
//! - Les dépendants sont recompilés depuis leur source dans la même unité : fonctions qui
//!   avaient inliné une fonction redéfinie, qui avaient plié une globale que l'unité écrit, et
//!   appelants d'une fonction dont l'arité change (une erreur dans l'un d'eux refuse l'unité).
//! - Une unité n'inline pas les fonctions déjà présentes et ne plie pas les globales : les
//!   dépendances d'une redéfinition suivante sont donc toutes connues (`inlined` des fonctions
//!   de l'unité, entre elles).
//! - Nouvelles globales : cellules de la réserve (`spare-base`), dans l'ordre ; chaînes : dans
//!   le tampon fourni par le programme.
//! - Une structure déjà déclarée ne peut pas être redéfinie.

use std::collections::{HashMap, HashSet};

use super::analyze::{UnitEnv, analyze_unit};
use super::ast::Loc;
use super::codegen::{Generated, Layout, UNIT_INIT, generate_unit};
use super::debug::{DebugInfo, FunctionInfo, GlobalInfo, Reader, SourceFile, Writer};
use super::reader::{Kind, Sexp, read_at};
use super::{Compiled, LangError, opt};
use crate::instr::Instr;
use crate::vm::{CodeChange, CodeService, Debuggee};

#[derive(Clone)]
struct State {
    info: DebugInfo,
    /// Prochaine cellule libre de la réserve, et sa fin (exclue).
    next_cell: u64,
    cell_limit: u64,
    /// Entrées successives de chaque fonction (la dernière est l'actuelle).
    entries: HashMap<String, Vec<u64>>,
}

/// Ce qu'il faut défaire pour revenir à l'état d'avant une compilation (l'état est changé sur
/// place : le cloner coûtait O(programme) par unité).
#[derive(Clone)]
struct Undo {
    files: usize,
    functions: usize,
    lines: usize,
    globals: usize,
    structs: usize,
    next_cell: u64,
    /// fonctions dont une entrée a été ajoutée (dans l'ordre)
    entries: Vec<String>,
    /// globales qui n'étaient plus pliées
    unfolded: Vec<usize>,
}

pub struct Service {
    /// Partagé avec les services des VM copiées (`fork`) jusqu'à la première compilation de l'un
    /// d'eux (multicœur, étape 1 : #226 ; ≈ 3 Mo de métadonnées du runtime par VM sinon).
    st: std::sync::Arc<State>,
    /// Dernière compilation, pas encore acceptée (refusée par la VM si une autre arrive avant).
    pending: Option<Undo>,
    spare_base: u64,
    globals_end: u64,
    heap_base: u64,
    heap_end: u64,
}

/// Nom de la fonction d'initialisation d'une unité dans les métadonnées.
pub fn init_name(unit: &str) -> String {
    format!("{UNIT_INIT} {unit}")
}

impl Service {
    pub fn new(c: &Compiled) -> Service {
        let mut entries: HashMap<String, Vec<u64>> = HashMap::new();
        for f in c.debug.functions.iter().skip(1) {
            entries.entry(f.name.clone()).or_default().push(f.entry);
        }
        Service {
            st: std::sync::Arc::new(State {
                info: c.debug.clone(),
                next_cell: c.spare_base / 8,
                cell_limit: c.globals_end / 8,
                entries,
            }),
            pending: None,
            spare_base: c.spare_base,
            globals_end: c.globals_end,
            heap_base: c.heap_base,
            heap_end: c.heap_end,
        }
    }
}

/// Rang de la dernière fonction de chaque nom (hors `main` et initialisations d'unités).
fn latest(info: &DebugInfo) -> HashMap<String, usize> {
    let mut m = HashMap::new();
    for (i, f) in info.functions.iter().enumerate().skip(1) {
        if !f.name.starts_with(UNIT_INIT) {
            m.insert(f.name.clone(), i);
        }
    }
    m
}

/// Fonctions définies par l'unité (nom, arité), globales définies ou affectées (`set!`).
fn scan_unit(forms: &[Sexp]) -> (Vec<(String, usize)>, HashSet<String>) {
    fn walk(s: &Sexp, written: &mut HashSet<String>) {
        if let Kind::List(items) = &s.kind {
            if items.first().and_then(|h| h.sym()) == Some("set!")
                && let Some(n) = items.get(1).and_then(|n| n.sym())
            {
                written.insert(n.to_string());
            }
            items.iter().for_each(|x| walk(x, written));
        }
    }
    let (mut fns, mut written) = (Vec::new(), HashSet::new());
    for form in forms {
        let l = form.list().unwrap_or(&[]);
        if l.first().and_then(|h| h.sym()) == Some("define") {
            match l.get(1) {
                Some(t) if t.list().is_some() => {
                    let sig = t.list().unwrap();
                    if let Some(n) = sig.first().and_then(|n| n.sym()) {
                        fns.push((n.to_string(), sig.len() - 1));
                    }
                }
                Some(t) => {
                    if let Some(n) = t.sym() {
                        written.insert(n.to_string());
                    }
                }
                None => {}
            }
        }
        walk(form, &mut written);
    }
    (fns, written)
}

impl State {
    fn mark(&self) -> Undo {
        Undo {
            files: self.info.files.len(),
            functions: self.info.functions.len(),
            lines: self.info.lines.len(),
            globals: self.info.globals.len(),
            structs: self.info.structs.len(),
            next_cell: self.next_cell,
            entries: Vec::new(),
            unfolded: Vec::new(),
        }
    }

    fn rollback(&mut self, u: Undo) {
        self.info.files.truncate(u.files);
        self.info.functions.truncate(u.functions);
        self.info.lines.truncate(u.lines);
        self.info.globals.truncate(u.globals);
        self.info.structs.truncate(u.structs);
        self.next_cell = u.next_cell;
        for n in u.entries.iter().rev() {
            if let Some(h) = self.entries.get_mut(n) {
                h.pop();
                if h.is_empty() {
                    self.entries.remove(n);
                }
            }
        }
        for c in u.unfolded {
            self.info.globals[c].folded = true;
        }
    }

    /// Message d'une erreur : `source:ligne:colonne: message`, ou `unité: message` sans position.
    fn message(&self, e: &LangError) -> String {
        match e.span {
            Some(s) => {
                let name = self.info.files.get(s.file as usize).map_or("?", |f| f.name.as_str());
                format!("{name}:{e}")
            }
            None => format!("{}: {}", self.info.files.last().map_or("?", |f| f.name.as_str()), e.msg),
        }
    }

    /// La forme `define` de la fonction `i`, lue dans sa source (ses lignes peuvent contenir
    /// d'autres formes).
    fn own_define(&self, i: usize) -> Result<Sexp, String> {
        let f = &self.info.functions[i];
        let text = self
            .info
            .source_of(i)
            .ok_or_else(|| format!("cannot recompile `{}`: no source", f.name))?;
        let fs = read_at(&text, f.loc.file, f.loc.line as usize).map_err(|e| format!("recompiling `{}`: {}", f.name, self.message(&e)))?;
        let own = fs.into_iter().find(|form| define_of(form) == Some(f.name.as_str()));
        own.ok_or_else(|| format!("cannot recompile `{}`: definition not found in its source", f.name))
    }

    /// Corps des fonctions déjà présentes appelées par `forms`, puis par ces corps (jusqu'à
    /// `BODY_DEPTH` niveaux) : (nom, forme `define`). Seulement les petites (`BODY_ATOMS` atomes au
    /// plus, l'inlining n'en prend pas de plus grandes), sans chaîne littérale (elle prendrait de
    /// la place dans le tampon de l'unité sans servir si la fonction n'est pas inlinée), et pas
    /// celles que l'unité définit ou recompile. Dans l'ordre de leur première rencontre.
    fn inline_bodies(&self, forms: &[Sexp], now: &HashMap<String, usize>) -> Vec<(String, Sexp)> {
        let defined: HashSet<&str> = forms.iter().filter_map(define_of).collect();
        let mut seen: HashSet<String> = HashSet::new();
        let mut out: Vec<(String, Sexp)> = Vec::new();
        let mut level: Vec<String> = Vec::new();
        forms.iter().for_each(|f| called_names(f, &mut level));
        for _ in 0..BODY_DEPTH {
            let mut next = Vec::new();
            for name in level {
                if defined.contains(name.as_str()) || !seen.insert(name.clone()) {
                    continue;
                }
                let Some(&i) = now.get(&name) else { continue };
                let Ok(form) = self.own_define(i) else { continue };
                if atoms(&form) > BODY_ATOMS || has_string(&form) {
                    continue;
                }
                called_names(&form, &mut next);
                out.push((name, form));
            }
            level = next;
        }
        out
    }

    /// Globales pliées au démarrage et jamais écrites depuis (ni par l'unité) : (cellule, valeur).
    fn constants(&self, written: &HashSet<u64>, mem: &dyn Fn(u64) -> Option<i64>) -> Vec<(u64, i64)> {
        self.info
            .globals
            .iter()
            .enumerate()
            .filter(|(c, g)| g.folded && !written.contains(&(*c as u64)))
            .filter_map(|(c, _)| mem(c as u64 * 8).map(|v| (c as u64, v)))
            .collect()
    }

    /// Compile l'unité `src` (nom `unit`, texte commençant à la ligne `line` de cette source)
    /// placée à la fin du code, chaînes dans `[buf, buf + cap)`.
    #[allow(clippy::too_many_arguments)]
    fn compile(
        &mut self,
        l: &Service,
        unit: &str,
        line: usize,
        src: &str,
        buf: u64,
        cap: u64,
        code: &[Instr],
        mem: &dyn Fn(u64) -> Option<i64>,
        undo: &mut Undo,
        keep: bool,
    ) -> Result<CodeChange, String> {
        let file = self.info.files.len() as u32;
        // texte gardé précédé de lignes vides : les lignes des fonctions sont celles de la source
        // d'origine (fonction recompilée depuis son fichier) et leur texte se retrouve
        self.info.files.push(SourceFile {
            name: unit.to_string(),
            text: "\n".repeat(line.saturating_sub(1)) + src,
        });
        let forms_u = read_at(src, file, line).map_err(|e| self.message(&e))?;
        let (defined, written) = scan_unit(&forms_u);
        let now = latest(&self.info);
        let redefined: HashSet<&str> = defined
            .iter()
            .filter(|(n, _)| now.contains_key(n))
            .map(|(n, _)| n.as_str())
            .collect();
        let arity_changed: Vec<&str> = defined
            .iter()
            .filter(|(n, a)| now.get(n).is_some_and(|&i| self.info.functions[i].params.len() != *a))
            .map(|(n, _)| n.as_str())
            .collect();
        // cellules des globales que l'unité écrit (celles qui existent déjà)
        let mut cells: HashMap<&str, u64> = HashMap::new();
        for (i, g) in self.info.globals.iter().enumerate() {
            cells.insert(g.name.as_str(), i as u64);
        }
        let written_cells: HashSet<u64> = written.iter().filter_map(|n| cells.get(n.as_str()).copied()).collect();
        // entrées des fonctions dont l'arité change : leurs appelants sont recompilés
        let changed_entries: HashSet<u64> = arity_changed.iter().flat_map(|n| self.entries[*n].iter().copied()).collect();
        // fonctions dont une version, actuelle ou ancienne, a inliné une fonction redéfinie : la
        // version actuelle peut l'appeler sans l'inliner (une sonde posée puis retirée : le point
        // redevient vide), elle est recompilée et l'inline de nouveau
        let once_inlined: HashSet<&str> = self
            .info
            .functions
            .iter()
            .filter(|f| f.inlined.iter().any(|&j| redefined.contains(self.info.functions[j].name.as_str())))
            .map(|f| f.name.as_str())
            .collect();
        // (rien à chercher si l'unité ne redéfinit rien et n'écrit aucune globale existante)
        let none = redefined.is_empty() && written_cells.is_empty();
        let mut dependents: Vec<usize> = now
            .iter()
            .filter(|_| !none)
            .filter(|(name, _)| !redefined.contains(name.as_str()))
            .filter(|&(_, &i)| {
                let f = &self.info.functions[i];
                once_inlined.contains(f.name.as_str())
                    || f.folded.iter().any(|c| written_cells.contains(c))
                    || (!changed_entries.is_empty()
                        && code
                            .get(f.entry as usize..f.end as usize)
                            .unwrap_or(&[])
                            .iter()
                            .any(|ins| matches!(ins, Instr::Call { addr, .. } if changed_entries.contains(addr))))
            })
            .map(|(_, &i)| i)
            .collect();
        dependents.sort_unstable();
        let mut forms = forms_u;
        for &i in &dependents {
            forms.push(self.own_define(i)?);
        }
        // qualité du code du démarrage (unité gardée seulement : ses dépendances sont notées) :
        // corps des fonctions déjà présentes qu'elle appelle, pour l'inlining, et globales
        // constantes (pliées au démarrage, jamais écrites depuis), pliées à leur valeur
        let (bodies, constants) = if keep {
            (self.inline_bodies(&forms, &now), self.constants(&written_cells, mem))
        } else {
            (Vec::new(), Vec::new())
        };
        let env = UnitEnv {
            functions: now
                .iter()
                .map(|(n, &i)| {
                    let f = &self.info.functions[i];
                    (n.clone(), f.params.len(), *self.entries[n].last().unwrap())
                })
                .collect(),
            globals: self
                .info
                .globals
                .iter()
                .enumerate()
                .map(|(i, g)| (g.name.clone(), i as u64))
                .collect(),
            structs: self.info.structs.clone(),
            bodies,
            first_cell: self.next_cell,
            cell_limit: self.cell_limit,
            // macros des sources déjà là (pas l'unité elle-même)
            macros: self.info.files[..file as usize]
                .iter()
                .enumerate()
                .flat_map(|(i, f)| super::macros::definitions_in(&f.text, i as u32))
                .collect(),
        };
        let mut program = analyze_unit(&forms, &env).map_err(|e| self.message(&e))?;
        opt::optimize_unit(&mut program, &constants);
        // chaînes de l'unité : dans le tampon, chacune sur un nombre entier de cellules
        let mut writes = Vec::new();
        let mut string_addrs = Vec::new();
        let mut at = buf;
        for s in &program.strings {
            let mut bytes = s.as_bytes().to_vec();
            bytes.push(0);
            bytes.resize(bytes.len().div_ceil(8) * 8, 0);
            string_addrs.push(at);
            at += bytes.len() as u64;
            writes.push((string_addrs[string_addrs.len() - 1], bytes));
        }
        if at - buf > cap {
            return Err(format!("{unit}: strings need {} bytes, buffer has {cap}", at - buf));
        }
        let layout = Layout {
            spare_base: l.spare_base,
            globals_end: l.globals_end,
            string_addrs,
            heap_base: l.heap_base,
            heap_end: l.heap_end,
        };
        let origin = code.len() as u64;
        let g: Generated = generate_unit(&program, &layout, origin).map_err(|e| format!("internal error: {e}"))?;
        let end = origin + g.code.len() as u64;
        // métadonnées ajoutées : la source, l'initialisation et les fonctions de l'unité
        let first = self.info.functions.len();
        let unit_fns: Vec<usize> = program
            .functions
            .iter()
            .enumerate()
            .filter(|(_, f)| f.ext.is_none())
            .map(|(i, _)| i)
            .collect();
        let index_of: HashMap<usize, usize> = unit_fns.iter().enumerate().map(|(k, &i)| (i, first + 1 + k)).collect();
        let ends: Vec<u64> = g.symbols[1..].iter().map(|s| s.1).chain(std::iter::once(end)).collect();
        let mut delta = DebugInfo {
            files: vec![self.info.files[file as usize].clone()],
            ..DebugInfo::default()
        };
        delta.functions.push(FunctionInfo {
            name: init_name(unit),
            entry: g.symbols[0].1,
            end: ends[0],
            params: Vec::new(),
            locals: Vec::new(),
            loc: Loc { file, line: 0 },
            end_line: 0,
            inlined: Vec::new(),
            folded: Vec::new(),
        });
        for (k, &i) in unit_fns.iter().enumerate() {
            let f = &program.functions[i];
            delta.functions.push(FunctionInfo {
                name: f.name.clone(),
                entry: g.symbols[k + 1].1,
                end: ends[k + 1],
                params: f.params.clone(),
                locals: f.local_names.clone(),
                loc: f.loc,
                end_line: f.end_line,
                inlined: {
                    // fonctions de l'unité, ou déjà présentes (version actuelle) ; triées
                    let mut v: Vec<usize> = f
                        .inlined
                        .iter()
                        .filter_map(|j| match program.functions[*j].ext {
                            None => index_of.get(j).copied(),
                            Some(_) => now.get(&program.functions[*j].name).copied(),
                        })
                        .collect();
                    v.sort_unstable();
                    v.dedup();
                    v
                },
                folded: f.folded.clone(),
            });
        }
        delta.lines = g.lines.clone();
        for (k, n) in program.global_names.iter().enumerate() {
            let cell = program.global_base + k as u64;
            debug_assert_eq!(cell as usize, self.info.globals.len() + k);
            delta.globals.push(GlobalInfo {
                name: n.name.clone(),
                addr: cell * 8,
                hidden: n.hidden,
                folded: false,
            });
        }
        delta.structs = program.structs.clone();
        // anciennes entrées des fonctions redéfinies (et des dépendants recompilés) → nouveau code
        let mut patches = Vec::new();
        for (k, &i) in unit_fns.iter().enumerate() {
            let name = &program.functions[i].name;
            let entry = g.symbols[k + 1].1;
            if !keep {
                continue;
            }
            let hist = self.entries.entry(name.clone()).or_default();
            for &old in hist.iter() {
                patches.push((old, Instr::Jump(entry)));
            }
            hist.push(entry);
            undo.entries.push(name.clone());
        }
        // les globales écrites ne sont plus des constantes
        for &c in &written_cells {
            if self.info.globals[c as usize].folded {
                undo.unfolded.push(c as usize);
            }
            self.info.globals[c as usize].folded = false;
        }
        self.next_cell = program.globals;
        self.info.files.pop();
        if !keep {
            return Ok(CodeChange {
                appended: g.code,
                patches,
                writes,
                entry: g.symbols[0].1,
                result: DebugInfo::default().encode(),
            });
        }
        self.info.files.extend(delta.files.iter().cloned());
        self.info.functions.extend(delta.functions.iter().cloned());
        self.info.lines.extend(delta.lines.iter().copied());
        self.info.globals.extend(delta.globals.iter().cloned());
        self.info.structs.extend(delta.structs.iter().cloned());
        Ok(CodeChange {
            appended: g.code,
            patches,
            writes,
            entry: g.symbols[0].1,
            result: delta.encode(),
        })
    }
}

/// Profondeur et taille des corps recopiés pour l'inlining dans une unité.
const BODY_DEPTH: usize = 6;
const BODY_ATOMS: usize = 120;

/// Nom de la fonction que `form` définit (`(define (nom …) …)`).
fn define_of(form: &Sexp) -> Option<&str> {
    let l = form.list()?;
    if l.first()?.sym()? != "define" {
        return None;
    }
    l.get(1)?.list()?.first()?.sym()
}

/// Noms en tête de liste dans `form` (appels possibles), dans l'ordre du texte.
fn called_names(form: &Sexp, out: &mut Vec<String>) {
    if let Some(l) = form.list() {
        if let Some(h) = l.first().and_then(|h| h.sym()) {
            out.push(h.to_string());
        }
        l.iter().for_each(|x| called_names(x, out));
    }
}

fn atoms(form: &Sexp) -> usize {
    match form.list() {
        Some(l) => l.iter().map(atoms).sum(),
        None => 1,
    }
}

fn has_string(form: &Sexp) -> bool {
    match &form.kind {
        Kind::Str(_) => true,
        Kind::List(l) => l.iter().any(has_string),
        _ => false,
    }
}

impl Service {
    /// État sans la compilation qui attend son `accept` (clone seulement dans ce cas).
    fn settled(&self) -> std::borrow::Cow<'_, State> {
        match &self.pending {
            None => std::borrow::Cow::Borrowed(&*self.st),
            Some(u) => {
                let mut st = (*self.st).clone();
                st.rollback(u.clone());
                std::borrow::Cow::Owned(st)
            }
        }
    }

    /// Une compilation non acceptée (refusée par la VM) est défaite.
    fn settle(&mut self) {
        if let Some(u) = self.pending.take() {
            std::sync::Arc::make_mut(&mut self.st).rollback(u);
        }
    }
}

impl State {
    fn empty() -> State {
        State {
            info: DebugInfo::default(),
            next_cell: 0,
            cell_limit: 0,
            entries: HashMap::new(),
        }
    }
}

impl CodeService for Service {
    /// `args` = `tampon capacité ligne nom`.
    fn compile(&mut self, src: &str, args: &str, code: &[Instr], mem: &dyn Fn(u64) -> Option<i64>) -> Result<CodeChange, String> {
        let mut it = args.splitn(4, ' ');
        let num = |x: Option<&str>| x.and_then(|v| v.parse::<u64>().ok());
        let (Some(buf), Some(cap), Some(line)) = (num(it.next()), num(it.next()), num(it.next())) else {
            return Err("bad arguments (expected `buffer capacity line name`)".into());
        };
        let unit = it.next().unwrap_or("unit").to_string();
        self.settle();
        let mut undo = self.st.mark();
        let mut st = std::sync::Arc::unwrap_or_clone(std::mem::replace(&mut self.st, std::sync::Arc::new(State::empty())));
        // ligne 0 : unité produite par un programme (méthode Smalltalk traduite, st/31-stjit.lisp) :
        // seulement du code, rien dans les métadonnées (ni source, ni fonctions, ni lignes)
        let keep = line > 0;
        let r = st.compile(self, &unit, line.max(1) as usize, src, buf, cap, code, mem, &mut undo, keep);
        let r = match r {
            Ok(ch) => {
                self.pending = Some(undo);
                Ok(ch)
            }
            Err(e) => {
                st.rollback(undo);
                Err(e)
            }
        };
        self.st = std::sync::Arc::new(st);
        r
    }

    fn accept(&mut self) {
        self.pending = None;
    }

    fn reject(&mut self) {
        self.settle();
    }

    fn debug_info(&self) -> Vec<u8> {
        self.settled().info.encode()
    }

    fn save(&self) -> Vec<u8> {
        let settled = self.settled();
        let st = &*settled;
        let mut w = Writer(b"LSVC1\n".to_vec());
        w.uint(st.next_cell);
        w.uint(st.cell_limit);
        let info = st.info.encode();
        w.uint(info.len() as u64);
        w.0.extend_from_slice(&info);
        let mut names: Vec<&String> = st.entries.keys().collect();
        names.sort();
        w.uint(names.len() as u64);
        for n in names {
            w.str(n);
            let e = &st.entries[n];
            w.uint(e.len() as u64);
            e.iter().for_each(|&a| w.uint(a));
        }
        w.0
    }

    fn merge(&mut self, delta: &[u8], written: &[u64]) -> Result<(), String> {
        self.settle();
        let d = DebugInfo::decode(delta)?;
        let st = std::sync::Arc::make_mut(&mut self.st);
        if written.iter().any(|&c| c as usize >= st.info.globals.len()) {
            return Err("bad written cell".into());
        }
        if d.globals
            .iter()
            .enumerate()
            .any(|(k, g)| g.addr / 8 != (st.info.globals.len() + k) as u64)
        {
            return Err("globals not in order".into());
        }
        for f in &d.functions {
            if !f.name.starts_with(UNIT_INIT) {
                st.entries.entry(f.name.clone()).or_default().push(f.entry);
            }
        }
        for &c in written {
            st.info.globals[c as usize].folded = false;
        }
        if let Some(g) = d.globals.last() {
            st.next_cell = g.addr / 8 + 1;
        }
        st.info.files.extend(d.files);
        st.info.functions.extend(d.functions);
        st.info.lines.extend(d.lines);
        st.info.globals.extend(d.globals);
        st.info.structs.extend(d.structs);
        self.pending = None;
        Ok(())
    }

    fn fork(&self) -> Option<Box<dyn CodeService>> {
        Some(Box::new(Service {
            st: self.st.clone(),
            pending: None,
            spare_base: self.spare_base,
            globals_end: self.globals_end,
            heap_base: self.heap_base,
            heap_end: self.heap_end,
        }))
    }

    fn open_debuggee(&self, srcs: &[(&str, &str)], heap_cells: u64, stack_cells: usize) -> Result<Box<dyn Debuggee>, String> {
        let s = super::debugger::Session::open(srcs, heap_cells, stack_cells)?;
        Ok(Box::new(s))
    }

    fn load(&mut self, data: &[u8]) -> Result<(), String> {
        let mut r = Reader { data, pos: 0 };
        if r.bytes(6)? != b"LSVC1\n" {
            return Err("not a code service state".into());
        }
        let next_cell = r.uint()?;
        let cell_limit = r.uint()?;
        let n = r.count()?;
        let info = DebugInfo::decode(r.bytes(n)?)?;
        let mut entries = HashMap::new();
        for _ in 0..r.count()? {
            let name = r.str()?;
            let k = r.count()?;
            let e: Result<Vec<u64>, String> = (0..k).map(|_| r.uint()).collect();
            entries.insert(name, e?);
        }
        if r.pos != data.len() || cell_limit != self.st.cell_limit {
            return Err("bad code service state".into());
        }
        self.st = std::sync::Arc::new(State {
            info,
            next_cell,
            cell_limit,
            entries,
        });
        self.pending = None;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::{CompileOptions, compile_named};

    fn compiled() -> Compiled {
        let opts = CompileOptions {
            heap_cells: 1 << 12,
            prelude: false,
            spare_globals: 8,
        };
        compile_named(&[("p.lisp", "(define (f x) (* x 2)) (define (g y) (f y)) (define k 3)")], &opts).unwrap()
    }

    #[test]
    fn compile_does_not_change_the_service_until_accepted() {
        let c = compiled();
        let mut s = Service::new(&c);
        let before = s.debug_info();
        let mut code = c.code.clone();
        let ch = s
            .compile("(define (f x) (+ x 1)) (define n 4) (f n)", "1000 64 1 u", &code, &|_| None)
            .unwrap();
        assert_eq!(s.debug_info(), before);
        // f (déjà présente) redéfinie : un saut à son ancienne entrée ; g l'avait inlinée : recompilée
        let f_entry = c.debug.functions.iter().find(|f| f.name == "f").unwrap().entry;
        assert!(ch.patches.iter().any(|(a, i)| *a == f_entry && matches!(i, Instr::Jump(_))));
        assert_eq!(ch.patches.len(), 2, "{:?}", ch.patches);
        assert_eq!(ch.entry, c.code.len() as u64);
        code.extend(ch.appended);
        s.accept();
        let info = DebugInfo::decode(&s.debug_info()).unwrap();
        assert_eq!(info.files.last().unwrap().name, "u");
        assert_eq!(info.globals.last().unwrap().name, "n");
        assert_eq!(info.globals.last().unwrap().addr, c.spare_base);
        // l'erreur ne change rien
        let after = s.debug_info();
        assert!(
            s.compile("(+ 1 nope)", "1000 64 1 v", &code, &|_| None)
                .unwrap_err()
                .starts_with("v:1:6:")
        );
        s.accept();
        assert_eq!(s.debug_info(), after);
        assert!(s.compile("1", "x", &code, &|_| None).is_err());
    }

    #[test]
    fn state_round_trips_through_save_and_load() {
        let c = compiled();
        let mut s = Service::new(&c);
        let mut code = c.code.clone();
        let ch = s
            .compile("(define (h z) (+ z k)) (define m 1)", "1000 64 1 u", &code, &|_| None)
            .unwrap();
        code.extend(ch.appended);
        s.accept();
        let saved = s.save();
        let mut t = Service::new(&c);
        t.load(&saved).unwrap();
        assert_eq!(t.debug_info(), s.debug_info());
        // la suite continue au même point (cellules, entrées)
        let a = s.compile("(define (h z) z) (define q 2)", "1000 64 1 w", &code, &|_| None).unwrap();
        let b = t.compile("(define (h z) z) (define q 2)", "1000 64 1 w", &code, &|_| None).unwrap();
        assert_eq!(a.appended, b.appended);
        assert_eq!(a.patches, b.patches);
        assert!(t.load(b"nope").is_err());
        let mut cut = saved.clone();
        cut.truncate(saved.len() - 1);
        assert!(t.load(&cut).is_err());
    }

    /// Code d'une fonction de l'unité (dans `appended`, depuis `origin`).
    fn unit_fn(ch: &CodeChange, origin: u64, name: &str) -> (FunctionInfo, Vec<Instr>) {
        let d = DebugInfo::decode(&ch.result).unwrap();
        let f = d.functions.iter().find(|f| f.name == name).unwrap().clone();
        let code = ch.appended[(f.entry - origin) as usize..(f.end - origin) as usize].to_vec();
        (f, code)
    }

    fn base() -> Compiled {
        let opts = CompileOptions {
            heap_cells: 1 << 12,
            prelude: false,
            spare_globals: 8,
        };
        let src = "(define k 3) (define (f x) (* x k)) (define (g y) (f y))\n(define (big x) (return x)) (define (user y) (big y))";
        compile_named(&[("p.lisp", src)], &opts).unwrap()
    }

    #[test]
    fn a_unit_inlines_existing_functions_and_folds_constants_like_the_boot() {
        let c = base();
        let mut s = Service::new(&c);
        let mut code = c.code.clone();
        let k = c.debug.globals.iter().find(|g| g.name == "k").unwrap().addr;
        assert!(c.debug.globals.iter().find(|g| g.name == "k").unwrap().folded);
        let mem = move |a: u64| (a == k).then_some(3);
        let origin = code.len() as u64;
        let ch = s.compile("(define (h z) (+ (f z) k))", "1000 64 1 u", &code, &mem).unwrap();
        let (h, body) = unit_fn(&ch, origin, "h");
        // f inlinée (aucun appel), k pliée (aucune lecture de sa cellule)
        assert!(!body.iter().any(|i| matches!(i, Instr::Call { .. })), "{body:?}");
        assert!(!body.iter().any(|i| matches!(i, Instr::Push(a) if *a == k)), "{body:?}");
        let f_ix = c.debug.functions.iter().position(|f| f.name == "f").unwrap();
        assert_eq!(h.inlined, vec![f_ix]);
        assert_eq!(h.folded, vec![k / 8]);
        code.extend(ch.appended);
        s.accept();
        // f redéfinie : h, qui l'avait inlinée, est recompilée (comme g)
        let h_entry = h.entry;
        let ch = s.compile("(define (f x) (+ x k))", "1000 64 1 v", &code, &mem).unwrap();
        assert!(ch.patches.iter().any(|(a, _)| *a == h_entry), "{:?}", ch.patches);
        code.extend(ch.appended);
        s.accept();
        // k écrite : h (et ce qui l'a pliée) recompilée, k plus pliée ensuite
        let info = DebugInfo::decode(&s.debug_info()).unwrap();
        let h_now = info.functions.iter().rfind(|f| f.name == "h").unwrap().entry;
        let origin = code.len() as u64;
        let ch = s.compile("(set! k 4)", "1000 64 1 w", &code, &mem).unwrap();
        assert!(ch.patches.iter().any(|(a, _)| *a == h_now), "{:?}", ch.patches);
        let (h, _) = unit_fn(&ch, origin, "h");
        assert!(h.folded.is_empty(), "{:?}", h.folded);
    }

    #[test]
    fn a_caller_that_once_inlined_a_function_inlines_it_again_when_it_shrinks() {
        let c = base();
        let mut s = Service::new(&c);
        let mut code = c.code.clone();
        // f grossit (un `return` : plus inlinable) : g, qui l'avait inlinée, l'appelle
        let origin = code.len() as u64;
        let ch = s
            .compile("(define (f x) (return (* x k)))", "1000 64 1 u", &code, &|_| None)
            .unwrap();
        let (_, body) = unit_fn(&ch, origin, "g");
        assert!(body.iter().any(|i| matches!(i, Instr::Call { .. })), "{body:?}");
        code.extend(ch.appended);
        s.accept();
        // f redevient petite : g est recompilée et l'inline de nouveau
        let origin = code.len() as u64;
        let ch = s.compile("(define (f x) (* x 2))", "1000 64 1 v", &code, &|_| None).unwrap();
        let (_, body) = unit_fn(&ch, origin, "g");
        assert!(!body.iter().any(|i| matches!(i, Instr::Call { .. })), "{body:?}");
        code.extend(ch.appended);
        s.accept();
        // user n'a jamais inliné big (un `return`) : pas recompilée
        let user = c.debug.functions.iter().find(|f| f.name == "user").unwrap().entry;
        let ch = s.compile("(define (big x) x)", "1000 64 1 w", &code, &|_| None).unwrap();
        assert!(!ch.patches.iter().any(|(a, _)| *a == user), "{:?}", ch.patches);
    }

    #[test]
    fn a_unit_without_metadata_neither_inlines_existing_functions_nor_folds() {
        // ligne 0 (méthode Smalltalk traduite) : rien n'est noté, donc rien n'est inliné ni plié
        let c = base();
        let mut s = Service::new(&c);
        let code = c.code.clone();
        let ch = s
            .compile("(define (h0 z) (+ (f z) k))", "1000 64 0 u", &code, &|_| Some(3))
            .unwrap();
        assert!(ch.appended.iter().any(|i| matches!(i, Instr::Call { .. })));
    }
}
