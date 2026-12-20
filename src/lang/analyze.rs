use std::collections::HashMap;

use super::ast::*;
use super::bootobj::{self, BootFunction, BootObject, SymInstr};
use super::macros::{self, Macro};
use super::reader::{Kind, Sexp};
use super::{LangError, Span, opt};

const RESERVED: &[&str] = &[
    "define",
    "set!",
    "if",
    "cond",
    "case",
    "else",
    "while",
    "begin",
    "let",
    "and",
    "or",
    "not",
    "return",
    "load",
    "store",
    "aref",
    "aset!",
    "print",
    "putchar",
    "readkey",
    "frame-pointer",
    "flush",
    "termsize",
    "sti",
    "cli",
    "raise",
    "set-handler",
    "set-irq-key",
    "set-quantum",
    "clock",
    "idle",
    "idle-quiet",
    "input-ready",
    "sys",
    "mem-copy!",
    "mem-fill!",
    "mem-cmp",
    "str-len",
    "mem-find",
    "mem-hash",
    "+?",
    "-?",
    "*?",
    "atomic-cas",
    "atomic-cas!",
    "atomic-swap!",
    "atomic-add!",
    "atomic-and!",
    "atomic-or!",
    "atomic-xor!",
    "f+",
    "f-",
    "f*",
    "f/",
    "fneg",
    "f<",
    "f<=",
    "f=",
    "int->float",
    "float->int",
    "fmath",
    "fbin",
    "float->text",
    "text->float",
    "irq-wanted",
    "assert",
    "trap",
    "call",
    "sizeof",
    "offset",
    "heap-base",
    "heap-end",
    "globals-end",
    "spare-base",
    "spare-end",
    "struct",
    "declare",
    "define-syntax",
    "+",
    "-",
    "*",
    "/",
    "mod",
    "=",
    "!=",
    "<",
    "<=",
    ">",
    ">=",
    "&",
    "|",
    "^",
    "<<",
    ">>",
    ">>>",
];

#[derive(Clone, Copy)]
enum Accessor {
    Get(u64, Ty),
    Set(u64, Ty),
    /// Champ structure imbriqué par valeur : l'accesseur renvoie son adresse.
    Addr(u64),
}

struct StructInfo {
    /// (nom, décalage en octets)
    fields: Vec<(String, u64)>,
    /// Taille en octets, arrondie à l'alignement.
    size: u64,
    align: u64,
}

enum Item<'a> {
    Func(usize, &'a Sexp),
    /// fonction de l'objet de l'amorçage (rang dans `Analyzer::boot`), et la définition Lisp de même
    /// nom qu'elle remplace s'il y en a une
    Pre(usize, usize, Option<&'a Sexp>),
    Global(u64, &'a Sexp),
    Expr(&'a Sexp),
}

struct Analyzer {
    func_names: Vec<String>,
    func_arity: Vec<usize>,
    func_ix: HashMap<String, usize>,
    globals: HashMap<String, u64>,
    next_global: u64,
    structs: HashMap<String, StructInfo>,
    accessors: HashMap<String, Accessor>,
    strings: Vec<String>,
    string_ix: HashMap<String, usize>,
    scopes: Vec<HashMap<String, VarRef>>,
    /// Nombre de locaux de la fonction en cours (None au niveau principal).
    nlocals: Option<i64>,
    /// Débogage : noms des locaux de la fonction en cours, des globales, structures déclarées.
    local_names: Vec<String>,
    global_names: Vec<GlobalName>,
    struct_defs: Vec<StructDef>,
    /// Unité compilée à l'exécution : entrée de chaque fonction déjà présente (None : définie
    /// ici), première cellule des nouvelles globales et limite (exclue).
    func_ext: Vec<Option<u64>>,
    global_base: u64,
    cell_limit: u64,
    /// Avertissements (`lint`) ; sans effet sur le code. Pour chaque local de la fonction en
    /// cours : position de sa liaison et nombre de lectures.
    warnings: Vec<LangError>,
    local_spans: Vec<Span>,
    local_reads: Vec<u32>,
    /// Liaison d'un `let` dont la valeur lit la variable masquée (`(let ((n (f n))) …)`) :
    /// voulue, pas d'avertissement.
    rebinding: bool,
    declarations: Vec<Declaration>,
    /// Macros (`define-syntax`), celles de l'environnement d'une unité (redéfinissables), profondeur
    /// du développement en cours.
    macros: HashMap<String, Macro>,
    extern_macros: Vec<String>,
    expanding: usize,
    /// Objet de l'amorçage (`bootobj`) : ses fonctions (fichier de leur module, fonction) et leur
    /// rang par nom.
    boot: Vec<(u32, BootFunction)>,
    boot_ix: HashMap<String, usize>,
    replaced: Vec<(String, Vec<String>, Loc, u32)>,
}

/// Environnement d'une unité compilée à l'exécution (voir `incremental`) : ce qui est déjà
/// présent dans le programme. Une unité peut redéfinir une fonction ou réaffecter une globale ;
/// ses nouvelles globales prennent les cellules `[first_cell, cell_limit)`.
pub struct UnitEnv {
    /// (nom, arité, entrée)
    pub functions: Vec<(String, usize, u64)>,
    /// (nom, cellule)
    pub globals: Vec<(String, u64)>,
    pub structs: Vec<StructDef>,
    /// Formes `define` de fonctions déjà présentes, analysées pour l'inlining seulement (corps
    /// d'une fonction `ext` ; une forme qui ne s'analyse pas est ignorée).
    pub bodies: Vec<(String, Sexp)>,
    pub first_cell: u64,
    pub cell_limit: u64,
    /// Formes `define-syntax` du programme (`macros::definitions_in` sur ses sources).
    pub macros: Vec<Sexp>,
}

fn loc(span: Span) -> Loc {
    Loc {
        file: span.file,
        line: span.line as u32,
    }
}

pub fn analyze(forms: &[Sexp]) -> Result<Program, LangError> {
    analyze_in(forms, None, None)
}

/// Analyse d'un programme avec l'objet de l'amorçage : ses fonctions remplacent les définitions
/// Lisp de même nom (ni analysées ni inlinées), les autres s'ajoutent, ses globales prennent une
/// cellule et leur valeur en tête du niveau principal. Le source du module `k` est le fichier
/// `first_file + k` des métadonnées.
pub fn analyze_with_boot(forms: &[Sexp], boot: &BootObject, first_file: u32) -> Result<Program, LangError> {
    analyze_in(forms, None, Some((boot, first_file)))
}

/// Analyse d'une unité contre l'environnement `env` (programme déjà présent).
pub fn analyze_unit(forms: &[Sexp], env: &UnitEnv) -> Result<Program, LangError> {
    analyze_in(forms, Some(env), None)
}

fn analyze_in(forms: &[Sexp], env: Option<&UnitEnv>, boot: Option<(&BootObject, u32)>) -> Result<Program, LangError> {
    let mut a = Analyzer {
        func_names: Vec::new(),
        func_arity: Vec::new(),
        func_ix: HashMap::new(),
        globals: HashMap::new(),
        next_global: 0,
        structs: HashMap::new(),
        accessors: HashMap::new(),
        strings: Vec::new(),
        string_ix: HashMap::new(),
        scopes: Vec::new(),
        nlocals: None,
        local_names: Vec::new(),
        global_names: Vec::new(),
        struct_defs: Vec::new(),
        func_ext: Vec::new(),
        global_base: 0,
        cell_limit: u64::MAX,
        warnings: Vec::new(),
        local_spans: Vec::new(),
        local_reads: Vec::new(),
        rebinding: false,
        declarations: Vec::new(),
        macros: HashMap::new(),
        extern_macros: Vec::new(),
        expanding: 0,
        boot: Vec::new(),
        boot_ix: HashMap::new(),
        replaced: Vec::new(),
    };
    if let Some((obj, first_file)) = boot {
        for (m, f) in obj.functions() {
            if a.boot_ix.insert(f.name.clone(), a.boot.len()).is_some() {
                return Err(LangError {
                    msg: format!("boot object: `{}` defined twice", f.name),
                    span: None,
                });
            }
            a.boot.push((first_file + m as u32, f.clone()));
        }
    }
    if let Some(env) = env {
        for s in &env.structs {
            a.install_struct(s);
        }
        for (name, arity, entry) in &env.functions {
            a.func_ix.insert(name.clone(), a.func_names.len());
            a.func_names.push(name.clone());
            a.func_arity.push(*arity);
            a.func_ext.push(Some(*entry));
        }
        for (name, cell) in &env.globals {
            a.globals.insert(name.clone(), *cell);
        }
        for form in &env.macros {
            if let Ok(m) = macros::parse(form) {
                a.extern_macros.push(m.name.clone());
                a.macros.insert(m.name.clone(), m);
            }
        }
        a.next_global = env.first_cell;
        a.global_base = env.first_cell;
        a.cell_limit = env.cell_limit;
    }
    let mut items = a.declare(forms)?;
    // fonctions de l'objet sans définition Lisp (Module>>sélecteur), globales des modules
    let mut pre_init = Vec::new();
    if let Some((obj, _)) = boot {
        for k in 0..a.boot.len() {
            let name = a.boot[k].1.name.clone();
            if a.func_ix.contains_key(&name) {
                continue;
            }
            let at = Span {
                line: a.boot[k].1.line as usize,
                col: 1,
                file: a.boot[k].0,
            };
            a.claim(&name, at)?;
            let ix = a.func_names.len();
            a.func_names.push(name.clone());
            a.func_arity.push(a.boot[k].1.nparams);
            a.func_ext.push(None);
            a.func_ix.insert(name, ix);
            items.push(Item::Pre(ix, k, None));
        }
        for (k, m) in obj.modules.iter().enumerate() {
            for (name, v) in &m.globals {
                a.claim(
                    name,
                    Span {
                        line: 1,
                        col: 1,
                        file: boot.unwrap().1 + k as u32,
                    },
                )?;
                let cell = a.new_global(name, false);
                a.globals.insert(name.clone(), cell);
                pre_init.push(Expr::Set(VarRef::Global(cell), Box::new(Expr::Int(*v))));
            }
        }
    }
    let mut pre = Vec::new();
    let mut functions: Vec<Option<Function>> = (0..a.func_names.len())
        .map(|i| {
            a.func_ext[i].map(|entry| Function {
                name: a.func_names[i].clone(),
                nparams: a.func_arity[i],
                nlocals: 0,
                body: Vec::new(),
                params: Vec::new(),
                local_names: Vec::new(),
                loc: Loc::default(),
                end_line: 0,
                inlined: Vec::new(),
                folded: Vec::new(),
                ext: Some(entry),
                pre: None,
            })
        })
        .collect();
    let mut main = pre_init;
    for item in items {
        match item {
            Item::Func(ix, form) => functions[ix] = Some(a.function(ix, form)?),
            Item::Pre(ix, k, lisp) => {
                // une petite fonction que le Lisp inline reste en Lisp : un appel coûterait ce que
                // l'inlining épargnait (prédicats, accesseurs) ; le code de l'objet l'appelle par son nom
                if let Some(form) = lisp {
                    let f = a.function(ix, form)?;
                    if opt::inlinable(&f) {
                        functions[ix] = Some(f);
                        continue;
                    }
                    a.replaced.push((f.name.clone(), f.params.clone(), f.loc, f.end_line));
                }
                let mut code = a.pre_code(k)?;
                if let Some((obj, first_file)) = boot {
                    // globales que le module écrit (pas pliées en constantes)
                    let m = (a.boot[k].0 - first_file) as usize;
                    for g in &obj.modules[m].written {
                        if let Some(&cell) = a.globals.get(g) {
                            code.written.push(cell);
                        }
                    }
                }
                let (file, f) = &a.boot[k];
                functions[ix] = Some(Function {
                    name: f.name.clone(),
                    nparams: f.nparams,
                    nlocals: f.locals.len() as i64,
                    body: Vec::new(),
                    params: f.params.clone(),
                    local_names: f.locals.clone(),
                    loc: Loc { file: *file, line: f.line },
                    end_line: f.end_line,
                    inlined: Vec::new(),
                    folded: Vec::new(),
                    ext: None,
                    pre: Some(pre.len()),
                });
                pre.push(code);
            }
            Item::Global(addr, form) => {
                let init = match &form.list().unwrap()[2..] {
                    [] => Expr::Int(0),
                    [e] => a.expr(e)?,
                    _ => return Err(LangError::new("`define` takes at most one value", form.span)),
                };
                main.push(Expr::At(loc(form.span), Box::new(Expr::Set(VarRef::Global(addr), Box::new(init)))));
            }
            Item::Expr(form) => main.push(Expr::At(loc(form.span), Box::new(a.expr(form)?))),
        }
    }
    if let Some(env) = env {
        for (name, form) in &env.bodies {
            let Some(&ix) = a.func_ix.get(name) else { continue };
            let Some(entry) = a.func_ext[ix] else { continue };
            // même arité que la version présente (sinon : ignorée)
            let params = form
                .list()
                .and_then(|l| l.get(1))
                .and_then(|s| s.list())
                .map(|s| s.len().saturating_sub(1));
            if params != Some(a.func_arity[ix]) {
                continue;
            }
            let warnings = a.warnings.len();
            if let Ok(mut f) = a.function(ix, form) {
                f.ext = Some(entry);
                functions[ix] = Some(f);
            }
            a.warnings.truncate(warnings);
        }
    }
    if a.next_global > a.cell_limit {
        return Err(LangError {
            msg: format!(
                "no room for {} more globals (spare globals exhausted)",
                a.next_global - a.cell_limit
            ),
            span: None,
        });
    }
    Ok(Program {
        strings: a.strings,
        globals: a.next_global,
        functions: functions.into_iter().map(|f| f.unwrap()).collect(),
        main,
        global_names: a.global_names,
        structs: a.struct_defs,
        main_folded: Vec::new(),
        global_base: a.global_base,
        warnings: a.warnings,
        declarations: a.declarations,
        pre,
        replaced: a.replaced,
    })
}

impl Analyzer {
    fn claim(&self, name: &str, span: Span) -> Result<(), LangError> {
        if RESERVED.contains(&name) {
            return Err(LangError::new(format!("`{name}` is reserved"), span));
        }
        if self.func_ix.contains_key(name)
            || self.globals.contains_key(name)
            || self.accessors.contains_key(name)
            || self.macros.contains_key(name)
        {
            return Err(LangError::new(format!("`{name}` is already defined"), span));
        }
        Ok(())
    }

    fn is_extern_fn(&self, name: &str) -> bool {
        self.func_ix.get(name).is_some_and(|&ix| self.func_ext[ix].is_some())
    }

    /// Structure déjà présente (unité) : accesseurs comme `declare_struct`.
    fn install_struct(&mut self, s: &StructDef) {
        for (f, off, ty) in &s.fields {
            let get = format!("{}-{f}", s.name);
            match ty {
                FieldTy::Struct(_) => {
                    self.accessors.insert(get, Accessor::Addr(*off));
                }
                FieldTy::Prim(t) => {
                    self.accessors.insert(get, Accessor::Get(*off, *t));
                    self.accessors.insert(format!("set-{}-{f}!", s.name), Accessor::Set(*off, *t));
                }
            }
        }
        self.structs.insert(
            s.name.clone(),
            StructInfo {
                fields: s.fields.iter().map(|(n, o, _)| (n.clone(), *o)).collect(),
                size: s.size,
                align: s.align,
            },
        );
    }

    /// Nouvelle cellule globale (débogage : son nom).
    fn new_global(&mut self, name: &str, hidden: bool) -> u64 {
        self.next_global += 1;
        self.global_names.push(GlobalName {
            name: name.to_string(),
            hidden,
        });
        self.next_global - 1
    }

    fn name_of<'a>(&self, s: &'a Sexp, what: &str) -> Result<&'a str, LangError> {
        s.sym().ok_or_else(|| LangError::new(format!("expected {what} name"), s.span))
    }

    /// Passe 1 : enregistre fonctions, globales et structures (permet les références en avant).
    fn declare<'a>(&mut self, forms: &'a [Sexp]) -> Result<Vec<Item<'a>>, LangError> {
        let mut items = Vec::new();
        for form in forms {
            let head = form.list().and_then(|l| l.first()).and_then(|h| h.sym());
            match head {
                Some("define") => {
                    let l = form.list().unwrap();
                    let target = l.get(1).ok_or_else(|| LangError::new("`define` needs a name", form.span))?;
                    if let Some(sig) = target.list() {
                        let name = self.name_of(
                            sig.first().ok_or_else(|| LangError::new("empty function signature", target.span))?,
                            "function",
                        )?;
                        // une unité peut redéfinir une fonction déjà présente (une seule fois)
                        if !self.is_extern_fn(name) {
                            self.claim(name, sig[0].span)?;
                        }
                        let ix = self.func_names.len();
                        self.func_names.push(name.to_string());
                        self.func_arity.push(sig.len() - 1);
                        self.func_ext.push(None);
                        self.func_ix.insert(name.to_string(), ix);
                        // remplacée par la fonction de même nom de l'objet de l'amorçage
                        match self.boot_ix.get(name) {
                            // transition (st/boot/regen.sh) : la source a changé d'arité, elle reste en Lisp
                            Some(&k) if self.boot[k].1.nparams != sig.len() - 1 && super::bootobj::relink() => {
                                items.push(Item::Func(ix, form))
                            }
                            Some(&k) if self.boot[k].1.nparams != sig.len() - 1 => {
                                return Err(LangError::new(
                                    format!(
                                        "boot object: `{name}` takes {} arguments, not {}",
                                        self.boot[k].1.nparams,
                                        sig.len() - 1
                                    ),
                                    sig[0].span,
                                ));
                            }
                            Some(&k) => items.push(Item::Pre(ix, k, Some(form))),
                            None => items.push(Item::Func(ix, form)),
                        }
                    } else {
                        let name = self.name_of(target, "variable")?;
                        // une unité qui redéfinit une globale déjà présente lui donne une valeur
                        let addr = match self.globals.get(name) {
                            Some(&cell) if cell < self.global_base && !self.func_ix.contains_key(name) => cell,
                            _ => {
                                self.claim(name, target.span)?;
                                self.new_global(name, false)
                            }
                        };
                        self.globals.insert(name.to_string(), addr);
                        items.push(Item::Global(addr, form));
                    }
                }
                Some("struct") => self.declare_struct(form)?,
                Some("declare") => self.declaration(form)?,
                Some("define-syntax") => {
                    let m = macros::parse(form)?;
                    // une unité peut redéfinir une macro du programme
                    if !self.extern_macros.contains(&m.name) {
                        self.claim(&m.name, form.list().unwrap()[1].list().unwrap()[0].span)?;
                    }
                    self.macros.insert(m.name.clone(), m);
                }
                _ => items.push(Item::Expr(form)),
            }
        }
        Ok(items)
    }

    /// `(declare (genre nom…)…)` : déclarations pour les vérifications (`lint`), sans code.
    fn declaration(&mut self, form: &Sexp) -> Result<(), LangError> {
        for d in &form.list().unwrap()[1..] {
            let names: Option<Vec<String>> = d
                .list()
                .filter(|l| !l.is_empty())
                .and_then(|l| l.iter().map(|x| x.sym().map(str::to_string)).collect());
            let Some(mut names) = names else {
                return Err(LangError::new("`declare` expects (kind name...) lists", d.span));
            };
            let kind = names.remove(0);
            self.declarations.push(Declaration { kind, names, span: d.span });
        }
        Ok(())
    }

    fn declare_struct(&mut self, form: &Sexp) -> Result<(), LangError> {
        let l = form.list().unwrap();
        let name = self.name_of(
            l.get(1).ok_or_else(|| LangError::new("`struct` needs a name", form.span))?,
            "struct",
        )?;
        if self.structs.contains_key(name) {
            return Err(LangError::new(format!("struct `{name}` is already defined"), l[1].span));
        }
        if Ty::parse(name).is_some() {
            return Err(LangError::new(format!("`{name}` is a primitive type"), l[1].span));
        }
        enum Kind {
            Prim(Ty),
            Nested(String),
        }
        let mut fields: Vec<(String, u64)> = Vec::new();
        let mut kinds: Vec<Kind> = Vec::new();
        let (mut size, mut align) = (0u64, 1u64);
        for f in &l[2..] {
            // `nom` (mot de 64 bits), `(nom type-primitif)` ou `(nom struct)` (incluse par valeur)
            let (fname, kind, width, falign) = match f.list() {
                Some([n, t]) => {
                    let fname = self.name_of(n, "field")?;
                    let tname = self.name_of(t, "type")?;
                    if let Some(ty) = Ty::parse(tname) {
                        (fname, Kind::Prim(ty), ty.size(), ty.size())
                    } else {
                        let info = self
                            .structs
                            .get(tname)
                            .ok_or_else(|| LangError::new(format!("unknown type `{tname}`"), t.span))?;
                        (fname, Kind::Nested(tname.to_string()), info.size, info.align)
                    }
                }
                Some(_) => return Err(LangError::new("expected `(field type)`", f.span)),
                None => (self.name_of(f, "field")?, Kind::Prim(Ty::Word), 8, 8),
            };
            if fields.iter().any(|(x, _)| x == fname) {
                return Err(LangError::new(format!("duplicate field `{fname}`"), f.span));
            }
            let off = size.next_multiple_of(falign);
            fields.push((fname.to_string(), off));
            kinds.push(kind);
            size = off + width;
            align = align.max(falign);
        }
        for ((f, off), kind) in fields.iter().zip(&kinds) {
            let get = format!("{name}-{f}");
            self.claim(&get, form.span)?;
            match kind {
                Kind::Nested(_) => {
                    self.accessors.insert(get, Accessor::Addr(*off));
                }
                Kind::Prim(ty) => {
                    self.accessors.insert(get, Accessor::Get(*off, *ty));
                    let set = format!("set-{name}-{f}!");
                    self.claim(&set, form.span)?;
                    self.accessors.insert(set, Accessor::Set(*off, *ty));
                }
            }
        }
        let size = size.next_multiple_of(align);
        self.struct_defs.push(StructDef {
            name: name.to_string(),
            fields: fields
                .iter()
                .zip(kinds)
                .map(|((f, off), k)| {
                    let ty = match k {
                        Kind::Prim(ty) => FieldTy::Prim(ty),
                        Kind::Nested(s) => FieldTy::Struct(s),
                    };
                    (f.clone(), *off, ty)
                })
                .collect(),
            size,
            align,
            loc: loc(form.span),
        });
        self.structs.insert(name.to_string(), StructInfo { fields, size, align });
        Ok(())
    }

    fn function(&mut self, ix: usize, form: &Sexp) -> Result<Function, LangError> {
        let l = form.list().unwrap();
        let sig = l[1].list().unwrap();
        let n = sig.len() - 1;
        let mut params = HashMap::new();
        for (i, p) in sig[1..].iter().enumerate() {
            let pname = self.name_of(p, "parameter")?;
            if RESERVED.contains(&pname) {
                return Err(LangError::new(format!("`{pname}` is reserved"), p.span));
            }
            let slot = VarRef::Local(i as i64 - n as i64);
            if params.insert(pname.to_string(), slot).is_some() {
                return Err(LangError::new(format!("duplicate parameter `{pname}`"), p.span));
            }
        }
        self.scopes = vec![params, HashMap::new()];
        self.nlocals = Some(0);
        self.local_names.clear();
        self.local_spans.clear();
        self.local_reads.clear();
        let body = self.stmts(&l[2..])?;
        self.scopes.clear();
        let nlocals = self.nlocals.take().unwrap();
        for (k, name) in self.local_names.iter().enumerate() {
            if self.local_reads[k] == 0 && !name.starts_with(['_', ' ']) {
                self.warnings
                    .push(LangError::new(format!("local `{name}` is never read"), self.local_spans[k]));
            }
        }
        Ok(Function {
            name: self.func_names[ix].clone(),
            nparams: n,
            nlocals,
            body,
            params: sig[1..].iter().map(|p| p.sym().unwrap().to_string()).collect(),
            local_names: std::mem::take(&mut self.local_names),
            loc: loc(form.span),
            end_line: form.end.line as u32,
            inlined: Vec::new(),
            folded: Vec::new(),
            ext: None,
            pre: None,
        })
    }

    /// Code de la fonction `k` de l'objet de l'amorçage, ses noms résolus.
    fn pre_code(&mut self, k: usize) -> Result<PreCode, LangError> {
        let f = self.boot[k].1.clone();
        let err = |m: String| LangError {
            msg: format!("boot object, `{}`: {m}", f.name),
            span: None,
        };
        let mut out = PreCode {
            code: Vec::with_capacity(f.code.len()),
            cells: Vec::new(),
            written: Vec::new(),
            calls: Vec::new(),
        };
        for i in &f.code {
            out.code.push(match i {
                SymInstr::Op(op, a) => PreInstr::Op(bootobj::instr_of(*op, *a).ok_or_else(|| err(format!("bad opcode {op}")))?),
                SymInstr::Label(l) => PreInstr::Label(*l),
                SymInstr::Line(l) => PreInstr::Line(*l),
                SymInstr::Jump(l) => PreInstr::Jump(*l),
                SymInstr::JumpIfTrue(l) => PreInstr::JumpIfTrue(*l),
                SymInstr::JumpIfFalse(l) => PreInstr::JumpIfFalse(*l),
                SymInstr::PushStr(s) => PreInstr::PushStr(self.intern(s)),
                SymInstr::PushHeap(b) => PreInstr::PushHeap(*b),
                SymInstr::PushFn(n) | SymInstr::Call(n, _) => {
                    let ix = *self.func_ix.get(n).ok_or_else(|| err(format!("unknown function `{n}`")))?;
                    out.calls.push(ix);
                    match i {
                        SymInstr::Call(_, nargs) => {
                            if self.func_arity[ix] as u64 != *nargs {
                                return Err(err(format!("`{n}` takes {} arguments", self.func_arity[ix])));
                            }
                            PreInstr::Call(ix, *nargs)
                        }
                        _ => PreInstr::PushFn(ix),
                    }
                }
                SymInstr::PushCell(n) | SymInstr::PushGlobal(n) => {
                    let cell = *self.globals.get(n).ok_or_else(|| err(format!("unknown global `{n}`")))?;
                    out.cells.push(cell);
                    PreInstr::PushCell(cell)
                }
            });
        }
        Ok(out)
    }

    fn intern(&mut self, s: &str) -> usize {
        if let Some(&i) = self.string_ix.get(s) {
            return i;
        }
        self.strings.push(s.to_string());
        self.string_ix.insert(s.to_string(), self.strings.len() - 1);
        self.strings.len() - 1
    }

    fn lookup(&self, name: &str) -> Option<VarRef> {
        self.scopes
            .iter()
            .rev()
            .find_map(|s| s.get(name).copied())
            .or_else(|| self.globals.get(name).map(|&a| VarRef::Global(a)))
    }

    /// Crée (ou réutilise, dans la même portée) la liaison `name`.
    /// Hors fonction, les liaisons locales deviennent des globales cachées.
    fn bind(&mut self, name: &str, span: Span) -> VarRef {
        if self.scopes.is_empty() {
            let addr = match self.globals.get(name) {
                Some(&a) => a,
                None => {
                    let a = self.new_global(name, false);
                    self.globals.insert(name.to_string(), a);
                    a
                }
            };
            return VarRef::Global(addr);
        }
        if let Some(&v) = self.scopes.last().unwrap().get(name) {
            return v;
        }
        let v = match &mut self.nlocals {
            Some(n) => {
                *n += 1;
                let k = *n - 1;
                self.local_names.push(name.to_string());
                self.local_spans.push(span);
                self.local_reads.push(0);
                let outer = self.scopes[..self.scopes.len() - 1].iter().rev().find_map(|s| s.get(name));
                if matches!(outer, Some(VarRef::Local(_))) && !self.rebinding {
                    self.warnings
                        .push(LangError::new(format!("`{name}` shadows an enclosing local"), span));
                }
                VarRef::Local(k)
            }
            None => VarRef::Global(self.new_global(name, true)),
        };
        self.scopes.last_mut().unwrap().insert(name.to_string(), v);
        v
    }

    fn exprs(&mut self, xs: &[Sexp]) -> Result<Vec<Expr>, LangError> {
        xs.iter().map(|x| self.expr(x)).collect()
    }

    /// Suite d'instructions : chacune porte sa position (`Expr::At`).
    fn stmts(&mut self, xs: &[Sexp]) -> Result<Vec<Expr>, LangError> {
        let out: Vec<Expr> = xs
            .iter()
            .map(|x| Ok(Expr::At(loc(x.span), Box::new(self.expr(x)?))))
            .collect::<Result<_, _>>()?;
        if let Some(i) = out[..out.len().saturating_sub(1)]
            .iter()
            .position(|e| matches!(e, Expr::At(_, e) if matches!(**e, Expr::Return(_) | Expr::Trap(_))))
        {
            self.warnings.push(LangError::new("unreachable code", xs[i + 1].span));
        }
        Ok(out)
    }

    fn boxed(&mut self, x: &Sexp) -> Result<Box<Expr>, LangError> {
        Ok(Box::new(self.expr(x)?))
    }

    fn expr(&mut self, s: &Sexp) -> Result<Expr, LangError> {
        match &s.kind {
            Kind::Int(n) | Kind::Char(n) => Ok(Expr::Int(*n)),
            Kind::Str(t) => Ok(Expr::Str(self.intern(t))),
            Kind::Sym(name) => {
                if let Some(v) = self.lookup(name) {
                    if let VarRef::Local(k) = v
                        && k >= 0
                    {
                        self.local_reads[k as usize] += 1;
                    }
                    Ok(Expr::Var(v))
                } else if let Some(&ix) = self.func_ix.get(name.as_str()) {
                    Ok(Expr::FuncAddr(ix))
                } else if RESERVED.contains(&name.as_str()) {
                    Err(LangError::new(format!("`{name}` cannot be used as a value"), s.span))
                } else {
                    Err(LangError::new(format!("unknown variable `{name}`"), s.span))
                }
            }
            Kind::List(items) => self.form(items, s.span),
        }
    }

    fn var_target(&self, s: &Sexp) -> Result<VarRef, LangError> {
        let name = self.name_of(s, "variable")?;
        self.lookup(name).ok_or_else(|| {
            let what = if self.func_ix.contains_key(name) {
                "cannot assign to function"
            } else {
                "unknown variable"
            };
            LangError::new(format!("{what} `{name}`"), s.span)
        })
    }

    fn form(&mut self, items: &[Sexp], span: Span) -> Result<Expr, LangError> {
        let Some(head) = items.first() else {
            return Err(LangError::new("empty list", span));
        };
        let Some(name) = head.sym() else {
            return Err(LangError::new(
                "expected a function name (use `call` for computed calls)",
                head.span,
            ));
        };
        let args = &items[1..];
        match name {
            "define" => self.define(args, span),
            "set!" => {
                expect(args, 2, name, span)?;
                let var = self.var_target(&args[0])?;
                Ok(Expr::Set(var, self.boxed(&args[1])?))
            }
            "if" => {
                if !(2..=3).contains(&args.len()) {
                    return Err(LangError::new("`if` expects 2 or 3 arguments", span));
                }
                let c = self.boxed(&args[0])?;
                self.check_test(&c, &args[0]);
                let t = self.boxed(&args[1])?;
                let e = args.get(2).map(|e| self.boxed(e)).transpose()?;
                Ok(Expr::If(c, t, e))
            }
            "cond" => self.cond(args, span),
            "case" => self.case(args, span),
            "while" => {
                if args.is_empty() {
                    return Err(LangError::new("`while` needs a condition", span));
                }
                let c = self.boxed(&args[0])?;
                self.check_test(&c, &args[0]);
                Ok(Expr::While(c, self.stmts(&args[1..])?))
            }
            "begin" => Ok(Expr::Begin(self.stmts(args)?)),
            "let" => self.let_form(args, span),
            "and" => Ok(Expr::And(self.exprs(args)?)),
            "or" => Ok(Expr::Or(self.exprs(args)?)),
            "not" => {
                expect(args, 1, name, span)?;
                Ok(Expr::Not(self.boxed(&args[0])?))
            }
            "return" => {
                if self.nlocals.is_none() {
                    return Err(LangError::new("`return` outside of a function", span));
                }
                match args {
                    [] => Ok(Expr::Return(None)),
                    [e] => Ok(Expr::Return(Some(self.boxed(e)?))),
                    _ => Err(LangError::new("`return` expects 0 or 1 argument", span)),
                }
            }
            // forme courte = mot de 64 bits ; forme longue : le premier argument est un type
            "load" => {
                let (ty, args) = self.typed(args, 1, name, span)?;
                Ok(Expr::Load(ty, self.boxed(&args[0])?))
            }
            "store" => {
                let (ty, args) = self.typed(args, 2, name, span)?;
                Ok(Expr::Store(ty, self.boxed(&args[0])?, self.boxed(&args[1])?))
            }
            "aref" => {
                let (ty, args) = self.typed(args, 2, name, span)?;
                let addr = self.element_addr(&args[0], &args[1], ty)?;
                Ok(Expr::Load(ty, Box::new(addr)))
            }
            "aset!" => {
                let (ty, args) = self.typed(args, 3, name, span)?;
                let addr = self.element_addr(&args[0], &args[1], ty)?;
                Ok(Expr::Store(ty, Box::new(addr), self.boxed(&args[2])?))
            }
            // (assert e) : trap avec le numéro de ligne si `e` est nul
            "assert" => {
                expect(args, 1, name, span)?;
                Ok(Expr::If(
                    self.boxed(&args[0])?,
                    Box::new(Expr::Int(0)),
                    Some(Box::new(Expr::Trap(span.line as u64))),
                ))
            }
            "trap" => {
                expect(args, 1, name, span)?;
                match args[0].kind {
                    Kind::Int(n) if n >= 0 => Ok(Expr::Trap(n as u64)),
                    _ => Err(LangError::new("`trap` expects a non-negative integer literal", args[0].span)),
                }
            }
            "putchar" => {
                expect(args, 1, name, span)?;
                Ok(Expr::PutChar(self.boxed(&args[0])?))
            }
            "readkey" => {
                expect(args, 0, name, span)?;
                Ok(Expr::ReadKey)
            }
            "frame-pointer" => {
                expect(args, 0, name, span)?;
                Ok(Expr::FramePointer)
            }
            "flush" => {
                expect(args, 0, name, span)?;
                Ok(Expr::Flush)
            }
            // (atomic-cas! p attendu nouveau) → 1 si le mot valait `attendu` (et vaut maintenant
            // `nouveau`), sinon 0 : `attendu` est gardé dans une liaison cachée pour la comparaison,
            // les arguments restant évalués dans l'ordre
            "atomic-cas!" => {
                expect(args, 3, name, span)?;
                let p = self.expr(&args[0])?;
                let a = self.expr(&args[1])?;
                let n = self.expr(&args[2])?;
                self.scopes.push(HashMap::new());
                let t = self.bind(" atomic-cas-expected", span);
                self.scopes.pop();
                let saved = Expr::Begin(vec![Expr::Set(t, Box::new(a)), Expr::Var(t)]);
                let cas = Expr::Mem(MemOp::Cas, vec![p, saved, n]);
                Ok(Expr::Bin(BinOp::Eq, Box::new(cas), Box::new(Expr::Var(t))))
            }
            _ if MemOp::from_name(name).is_some() => {
                let (op, n) = MemOp::from_name(name).unwrap();
                expect(args, n, name, span)?;
                let mut v = Vec::new();
                for a in args {
                    v.push(self.expr(a)?);
                }
                Ok(Expr::Mem(op, v))
            }
            "sys" => {
                expect(args, 5, name, span)?;
                let mut v = Vec::new();
                for a in args {
                    v.push(self.expr(a)?);
                }
                Ok(Expr::Sys(v))
            }
            "termsize" => {
                expect(args, 0, name, span)?;
                Ok(Expr::TermSize)
            }
            "sti" | "cli" => {
                expect(args, 0, name, span)?;
                Ok(if name == "sti" { Expr::Sti } else { Expr::Cli })
            }
            "raise" => {
                expect(args, 1, name, span)?;
                Ok(Expr::Raise(self.boxed(&args[0])?))
            }
            "set-quantum" => {
                expect(args, 1, name, span)?;
                Ok(Expr::SetQuantum(self.boxed(&args[0])?))
            }
            "clock" => {
                expect(args, 0, name, span)?;
                Ok(Expr::Clock)
            }
            "idle" => {
                expect(args, 1, name, span)?;
                Ok(Expr::Idle(self.boxed(&args[0])?))
            }
            "idle-quiet" => {
                expect(args, 1, name, span)?;
                Ok(Expr::IdleQuiet(self.boxed(&args[0])?))
            }
            "input-ready" => {
                expect(args, 0, name, span)?;
                Ok(Expr::InputReady)
            }
            "set-irq-key" => {
                expect(args, 1, name, span)?;
                Ok(Expr::SetIrqKey(self.boxed(&args[0])?))
            }
            // (set-handler n f) : f = fonction à 1 paramètre (le vecteur), -1 = retirer
            "set-handler" => {
                expect(args, 2, name, span)?;
                Ok(Expr::SetHandler(self.boxed(&args[0])?, self.boxed(&args[1])?))
            }
            "print" => {
                expect(args, 1, name, span)?;
                Ok(Expr::Print(self.boxed(&args[0])?))
            }
            "call" => {
                if args.is_empty() {
                    return Err(LangError::new("`call` needs a function value", span));
                }
                Ok(Expr::CallIndirect(self.boxed(&args[0])?, self.exprs(&args[1..])?))
            }
            "sizeof" => {
                expect(args, 1, name, span)?;
                if let Some(ty) = args[0].sym().and_then(Ty::parse) {
                    return Ok(Expr::Int(ty.size() as i64));
                }
                let info = self.struct_info(&args[0])?;
                Ok(Expr::Int(info.size as i64))
            }
            "offset" => {
                expect(args, 2, name, span)?;
                let info = self.struct_info(&args[0])?;
                let f = self.name_of(&args[1], "field")?;
                match info.fields.iter().find(|(x, _)| x == f) {
                    Some((_, off)) => Ok(Expr::Int(*off as i64)),
                    None => Err(LangError::new(format!("unknown field `{f}`"), args[1].span)),
                }
            }
            "heap-base" => {
                expect(args, 0, name, span)?;
                Ok(Expr::HeapBase)
            }
            "heap-end" => {
                expect(args, 0, name, span)?;
                Ok(Expr::HeapEnd)
            }
            "globals-end" => {
                expect(args, 0, name, span)?;
                Ok(Expr::GlobalsEnd)
            }
            "spare-base" => {
                expect(args, 0, name, span)?;
                Ok(Expr::SpareBase)
            }
            "spare-end" => {
                expect(args, 0, name, span)?;
                Ok(Expr::SpareEnd)
            }
            "struct" => Err(LangError::new("`struct` is only allowed at top level", span)),
            "declare" => Err(LangError::new("`declare` is only allowed at top level", span)),
            "define-syntax" => Err(LangError::new("`define-syntax` is only allowed at top level", span)),
            "else" => Err(LangError::new("`else` outside of `cond`", span)),
            "+" | "*" | "&" | "|" | "^" | "-" => {
                let op = binop(name).unwrap();
                let mut xs = self.exprs(args)?;
                match xs.len() {
                    0 => match name {
                        "+" | "|" | "^" => Ok(Expr::Int(0)),
                        "*" => Ok(Expr::Int(1)),
                        "&" => Ok(Expr::Int(-1)),
                        _ => Err(LangError::new("`-` expects at least 1 argument", span)),
                    },
                    1 => {
                        let x = xs.pop().unwrap();
                        Ok(if name == "-" { Expr::Neg(Box::new(x)) } else { x })
                    }
                    _ => {
                        let mut it = xs.into_iter();
                        let first = it.next().unwrap();
                        Ok(it.fold(first, |acc, x| Expr::Bin(op, Box::new(acc), Box::new(x))))
                    }
                }
            }
            "+?" | "-?" | "*?" => {
                expect(args, 3, name, span)?;
                let op = binop(&name[..1]).unwrap();
                Ok(Expr::OvfOr(op, self.boxed(&args[0])?, self.boxed(&args[1])?, self.boxed(&args[2])?))
            }
            _ if binop(name).is_some() => {
                expect(args, 2, name, span)?;
                Ok(Expr::Bin(binop(name).unwrap(), self.boxed(&args[0])?, self.boxed(&args[1])?))
            }
            _ if self.macros.contains_key(name) => {
                if self.expanding >= macros::MAX_DEPTH {
                    return Err(LangError::new(format!("expansion of `{name}` is too deep"), span));
                }
                let x = macros::expand(&self.macros[name], args, span)?;
                self.expanding += 1;
                let e = self.expr(&x);
                self.expanding -= 1;
                e
            }
            _ => self.call_by_name(name, args, span),
        }
    }

    fn call_by_name(&mut self, name: &str, args: &[Sexp], span: Span) -> Result<Expr, LangError> {
        if let Some(&ix) = self.func_ix.get(name) {
            let n = self.func_arity[ix];
            if args.len() != n {
                return Err(LangError::new(
                    format!("function `{name}` expects {n} argument(s), got {}", args.len()),
                    span,
                ));
            }
            return Ok(Expr::Call(ix, self.exprs(args)?));
        }
        let field_addr = |p: Expr, i: u64| {
            if i == 0 {
                p
            } else {
                Expr::Bin(BinOp::Add, Box::new(p), Box::new(Expr::Int(i as i64)))
            }
        };
        match self.accessors.get(name).copied() {
            Some(Accessor::Get(i, ty)) => {
                expect(args, 1, name, span)?;
                let p = self.expr(&args[0])?;
                Ok(Expr::Load(ty, Box::new(field_addr(p, i))))
            }
            Some(Accessor::Addr(i)) => {
                expect(args, 1, name, span)?;
                let p = self.expr(&args[0])?;
                Ok(field_addr(p, i))
            }
            Some(Accessor::Set(i, ty)) => {
                expect(args, 2, name, span)?;
                let p = self.expr(&args[0])?;
                Ok(Expr::Store(ty, Box::new(field_addr(p, i)), self.boxed(&args[1])?))
            }
            None => Err(LangError::new(
                format!("unknown function `{name}` (use `call` for function values)"),
                span,
            )),
        }
    }

    /// Sépare le type optionnel des arguments : `n` arguments = mot, `n + 1` = type puis arguments.
    fn typed<'a>(&self, args: &'a [Sexp], n: usize, name: &str, span: Span) -> Result<(Ty, &'a [Sexp]), LangError> {
        if args.len() == n {
            return Ok((Ty::Word, args));
        }
        if args.len() != n + 1 {
            return Err(LangError::new(
                format!("`{name}` expects {n} arguments, or a type and {n} arguments"),
                span,
            ));
        }
        let t = &args[0];
        let ty = t
            .sym()
            .and_then(Ty::parse)
            .ok_or_else(|| LangError::new("expected a type (u8 i8 u16 i16 u32 i32 u64 i64)", t.span))?;
        Ok((ty, &args[1..]))
    }

    /// Adresse de l'élément `i` d'un tableau d'éléments de type `ty` : `base + i * taille`.
    fn element_addr(&mut self, base: &Sexp, i: &Sexp, ty: Ty) -> Result<Expr, LangError> {
        let base = self.boxed(base)?;
        let i = self.boxed(i)?;
        let i = match ty.size() {
            1 => i,
            n => Box::new(Expr::Bin(BinOp::Mul, i, Box::new(Expr::Int(n as i64)))),
        };
        Ok(Expr::Bin(BinOp::Add, base, i))
    }

    /// Avertit d'une condition qui vaut toujours 0 (instruction : `set!`, `store`, `while`…).
    fn check_test(&mut self, e: &Expr, s: &Sexp) {
        let void = match e {
            Expr::Set(..) | Expr::While(..) | Expr::Store(..) | Expr::Print(_) | Expr::PutChar(_) | Expr::Flush => true,
            Expr::Sti | Expr::Cli | Expr::SetQuantum(_) | Expr::SetHandler(..) | Expr::SetIrqKey(_) => true,
            Expr::Mem(op, _) => op.is_void(),
            _ => false,
        };
        if void {
            self.warnings.push(LangError::new("this condition is always false", s.span));
        }
    }

    fn struct_info(&self, s: &Sexp) -> Result<&StructInfo, LangError> {
        let name = self.name_of(s, "struct")?;
        self.structs
            .get(name)
            .ok_or_else(|| LangError::new(format!("unknown struct `{name}`"), s.span))
    }

    fn define(&mut self, args: &[Sexp], span: Span) -> Result<Expr, LangError> {
        let Some(target) = args.first() else {
            return Err(LangError::new("`define` needs a name", span));
        };
        if target.list().is_some() {
            return Err(LangError::new("function definitions are only allowed at top level", target.span));
        }
        let name = self.name_of(target, "variable")?;
        if RESERVED.contains(&name) {
            return Err(LangError::new(format!("`{name}` is reserved"), target.span));
        }
        let init = match &args[1..] {
            [] => Expr::Int(0),
            [e] => self.expr(e)?,
            _ => return Err(LangError::new("`define` takes at most one value", span)),
        };
        // l'initialisation est analysée avant la liaison : `(define x (+ x 1))` voit l'ancien x
        let var = self.bind(name, target.span);
        Ok(Expr::Set(var, Box::new(init)))
    }

    fn let_form(&mut self, args: &[Sexp], span: Span) -> Result<Expr, LangError> {
        let Some(bindings) = args.first().and_then(|b| b.list()) else {
            return Err(LangError::new("`let` needs a list of bindings", span));
        };
        let mut inits = Vec::new();
        for b in bindings {
            let pair = b
                .list()
                .filter(|p| p.len() == 2)
                .ok_or_else(|| LangError::new("binding must be `(name value)`", b.span))?;
            let name = self.name_of(&pair[0], "variable")?;
            if RESERVED.contains(&name) {
                return Err(LangError::new(format!("`{name}` is reserved"), pair[0].span));
            }
            inits.push((name, self.expr(&pair[1])?, loc(b.span), pair[0].span));
        }
        self.scopes.push(HashMap::new());
        let mut out = Vec::new();
        for (name, init, at, span) in inits {
            let outer = self.lookup(name);
            self.rebinding =
                matches!(outer, Some(VarRef::Local(_))) && opt::any(&init, &|e| matches!(e, Expr::Var(v) if Some(*v) == outer));
            let v = self.bind(name, span);
            self.rebinding = false;
            out.push(Expr::At(at, Box::new(Expr::Set(v, Box::new(init)))));
        }
        out.extend(self.stmts(&args[1..])?);
        self.scopes.pop();
        Ok(Expr::Begin(out))
    }

    fn cond(&mut self, clauses: &[Sexp], span: Span) -> Result<Expr, LangError> {
        let mut parsed: Vec<(Option<Expr>, Expr)> = Vec::new();
        for (i, c) in clauses.iter().enumerate() {
            let l = c
                .list()
                .filter(|l| l.len() >= 2)
                .ok_or_else(|| LangError::new("clause must be `(test expr...)`", c.span))?;
            if l[0].sym() == Some("else") {
                if i != clauses.len() - 1 {
                    return Err(LangError::new("`else` must be the last clause", c.span));
                }
                parsed.push((None, Expr::Begin(self.stmts(&l[1..])?)));
            } else {
                let test = self.expr(&l[0])?;
                self.check_test(&test, &l[0]);
                parsed.push((Some(test), Expr::Begin(self.stmts(&l[1..])?)));
            }
        }
        let mut acc: Option<Expr> = None;
        for (test, body) in parsed.into_iter().rev() {
            acc = Some(match test {
                None => body,
                Some(t) => Expr::If(Box::new(t), Box::new(body), acc.map(Box::new)),
            });
        }
        acc.ok_or_else(|| LangError::new("`cond` needs at least one clause", span))
    }
}

impl Analyzer {
    /// `(case e ((k…) corps…) … (else corps…))` : clés entières de `[0, CASE_KEYS)`, chacune une fois.
    fn case(&mut self, args: &[Sexp], span: Span) -> Result<Expr, LangError> {
        if args.len() < 2 {
            return Err(LangError::new("`case` needs a value and at least one clause", span));
        }
        let e = self.boxed(&args[0])?;
        let clauses = &args[1..];
        let mut keys: Vec<(i64, u32)> = Vec::new();
        let mut arms = Vec::new();
        let mut default = None;
        for (i, c) in clauses.iter().enumerate() {
            let l = c
                .list()
                .filter(|l| l.len() >= 2)
                .ok_or_else(|| LangError::new("clause must be `((key...) expr...)`", c.span))?;
            if l[0].sym() == Some("else") {
                if i != clauses.len() - 1 {
                    return Err(LangError::new("`else` must be the last clause", c.span));
                }
                default = Some(Box::new(Expr::Begin(self.stmts(&l[1..])?)));
                continue;
            }
            let ks = l[0]
                .list()
                .filter(|k| !k.is_empty())
                .ok_or_else(|| LangError::new("clause must be `((key...) expr...)`", l[0].span))?;
            for k in ks {
                let v = match k.kind {
                    Kind::Int(v) | Kind::Char(v) if (0..CASE_KEYS).contains(&v) => v,
                    _ => return Err(LangError::new(format!("`case` key must be an integer in [0, {CASE_KEYS})"), k.span)),
                };
                if keys.iter().any(|(w, _)| *w == v) {
                    return Err(LangError::new("duplicate `case` key", k.span));
                }
                keys.push((v, arms.len() as u32));
            }
            arms.push(Expr::Begin(self.stmts(&l[1..])?));
        }
        let len = keys.iter().map(|(v, _)| v + 1).max().unwrap_or(0) as usize;
        let mut slots = vec![arms.len() as u32; len];
        for (v, a) in keys {
            slots[v as usize] = a;
        }
        Ok(Expr::Case(e, slots, arms, default))
    }
}

fn expect(args: &[Sexp], n: usize, name: &str, span: Span) -> Result<(), LangError> {
    if args.len() == n {
        Ok(())
    } else {
        Err(LangError::new(
            format!("`{name}` expects {n} argument(s), got {}", args.len()),
            span,
        ))
    }
}

fn binop(name: &str) -> Option<BinOp> {
    Some(match name {
        "+" => BinOp::Add,
        "-" => BinOp::Sub,
        "*" => BinOp::Mul,
        "/" => BinOp::Div,
        "mod" => BinOp::Mod,
        "&" => BinOp::And,
        "|" => BinOp::Or,
        "^" => BinOp::Xor,
        "<<" => BinOp::Shl,
        ">>" => BinOp::Shr,
        ">>>" => BinOp::Shru,
        "=" => BinOp::Eq,
        "!=" => BinOp::Neq,
        ">" => BinOp::Gt,
        ">=" => BinOp::Gte,
        "<" => BinOp::Lt,
        "<=" => BinOp::Lte,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::reader::read;
    use BinOp::*;
    use Expr::*;
    use Ty::*;

    /// Programme analysé, sans les positions (`Expr::At`, testées à part).
    fn prog(src: &str) -> Program {
        let mut p = analyze(&read(src).unwrap()).unwrap();
        crate::lang::opt::strip_positions(&mut p);
        p
    }

    fn err(src: &str) -> String {
        analyze(&read(src).unwrap()).unwrap_err().to_string()
    }

    fn bx(e: Expr) -> Box<Expr> {
        Box::new(e)
    }

    #[test]
    fn literals_and_toplevel_expressions() {
        let p = prog("1 #\\a \"s\"");
        assert_eq!(p.main, vec![Int(1), Int(97), Str(0)]);
        assert_eq!(p.strings, vec!["s"]);
    }

    #[test]
    fn strings_are_interned() {
        let p = prog("\"a\" \"b\" \"a\"");
        assert_eq!(p.main, vec![Str(0), Str(1), Str(0)]);
        assert_eq!(p.strings, vec!["a", "b"]);
    }

    #[test]
    fn globals_get_consecutive_addresses() {
        let p = prog("(define x 1) (define y) (set! y x)");
        assert_eq!(p.globals, 2);
        assert_eq!(
            p.main,
            vec![
                Set(VarRef::Global(0), bx(Int(1))),
                Set(VarRef::Global(1), bx(Int(0))),
                Set(VarRef::Global(1), bx(Var(VarRef::Global(0)))),
            ]
        );
    }

    #[test]
    fn forward_references_to_globals_and_functions() {
        let p = prog("(define (f) (+ g (h))) (define (h) 1) (define g 2)");
        assert_eq!(p.functions[0].body, vec![Bin(Add, bx(Var(VarRef::Global(0))), bx(Call(1, vec![])))]);
    }

    #[test]
    fn parameters_and_locals() {
        let p = prog("(define (f a b c) (define x a) (set! x b) c)");
        let f = &p.functions[0];
        assert_eq!((f.nparams, f.nlocals), (3, 1));
        assert_eq!(
            f.body,
            vec![
                Set(VarRef::Local(0), bx(Var(VarRef::Local(-3)))),
                Set(VarRef::Local(0), bx(Var(VarRef::Local(-2)))),
                Var(VarRef::Local(-1)),
            ]
        );
    }

    #[test]
    fn let_binds_in_parallel_with_fresh_slots() {
        let p = prog("(define (f x) (let ((x 1) (y x)) (+ x y)))");
        let f = &p.functions[0];
        assert_eq!(f.nlocals, 2);
        assert_eq!(
            f.body,
            vec![Begin(vec![
                Set(VarRef::Local(0), bx(Int(1))),
                Set(VarRef::Local(1), bx(Var(VarRef::Local(-1)))),
                Bin(Add, bx(Var(VarRef::Local(0))), bx(Var(VarRef::Local(1)))),
            ])]
        );
    }

    #[test]
    fn let_scope_ends_with_the_let() {
        assert!(err("(define (f) (let ((x 1)) x) x)").contains("unknown variable `x`"));
    }

    #[test]
    fn define_initializer_sees_the_previous_binding() {
        let p = prog("(define (f x) (define x (+ x 1)) x)");
        assert_eq!(
            p.functions[0].body[0],
            Set(VarRef::Local(0), bx(Bin(Add, bx(Var(VarRef::Local(-1))), bx(Int(1)))))
        );
    }

    #[test]
    fn toplevel_let_uses_hidden_globals() {
        let p = prog("(define g 5) (let ((x 1)) (set! x 2))");
        assert_eq!(p.globals, 2);
        assert_eq!(
            p.main[1],
            Begin(vec![Set(VarRef::Global(1), bx(Int(1))), Set(VarRef::Global(1), bx(Int(2))),])
        );
    }

    #[test]
    fn variadic_operators_fold_left() {
        assert_eq!(
            prog("(+ 1 2 3)").main,
            vec![Bin(Add, bx(Bin(Add, bx(Int(1)), bx(Int(2)))), bx(Int(3)))]
        );
        assert_eq!(prog("(- 5)").main, vec![Neg(bx(Int(5)))]);
        assert_eq!(
            prog("(- 5 1 1)").main,
            vec![Bin(Sub, bx(Bin(Sub, bx(Int(5)), bx(Int(1)))), bx(Int(1)))]
        );
        assert_eq!(
            prog("(+) (*) (&) (|) (^) (+ 7)").main,
            vec![Int(0), Int(1), Int(-1), Int(0), Int(0), Int(7)]
        );
        assert!(err("(-)").contains("at least 1"));
    }

    #[test]
    fn binary_operators_have_fixed_arity() {
        assert_eq!(prog("(< 1 2)").main, vec![Bin(Lt, bx(Int(1)), bx(Int(2)))]);
        assert_eq!(prog("(>>> 8 1)").main, vec![Bin(Shru, bx(Int(8)), bx(Int(1)))]);
        assert!(err("(< 1 2 3)").contains("expects 2"));
        assert!(err("(mod 1)").contains("expects 2"));
    }

    #[test]
    fn if_cond_while_begin() {
        assert_eq!(prog("(if 1 2)").main, vec![If(bx(Int(1)), bx(Int(2)), None)]);
        assert_eq!(
            prog("(cond (1 2) (3 4 5) (else 6))").main,
            vec![If(
                bx(Int(1)),
                bx(Begin(vec![Int(2)])),
                Some(bx(If(bx(Int(3)), bx(Begin(vec![Int(4), Int(5)])), Some(bx(Begin(vec![Int(6)]))))))
            )]
        );
        assert_eq!(prog("(while 1 2 3)").main, vec![While(bx(Int(1)), vec![Int(2), Int(3)])]);
        assert_eq!(prog("(begin 1 2)").main, vec![Begin(vec![Int(1), Int(2)])]);
        assert!(err("(cond (else 1) (2 3))").contains("last clause"));
        assert!(err("(cond)").contains("at least one"));
        assert!(err("(if 1)").contains("2 or 3"));
    }

    #[test]
    fn memory_forms() {
        let at = |i| Bin(Add, bx(Int(1)), bx(i));
        assert_eq!(prog("(load 1)").main, vec![Load(Word, bx(Int(1)))]);
        assert_eq!(prog("(store 1 2)").main, vec![Store(Word, bx(Int(1)), bx(Int(2)))]);
        assert_eq!(prog("(aref 1 2)").main, vec![Load(Word, bx(at(Bin(Mul, bx(Int(2)), bx(Int(8))))))]);
        assert_eq!(
            prog("(aset! 1 2 3)").main,
            vec![Store(Word, bx(at(Bin(Mul, bx(Int(2)), bx(Int(8))))), bx(Int(3)))]
        );
        assert_eq!(prog("(heap-base) (heap-end)").main, vec![HeapBase, HeapEnd]);
        assert_eq!(
            prog("(sys 1 2 3 4 5)").main,
            vec![Sys(vec![Int(1), Int(2), Int(3), Int(4), Int(5)])]
        );
        assert_eq!(prog("(readkey) (flush) (termsize)").main, vec![ReadKey, Flush, TermSize]);
        assert_eq!(
            prog("(sti) (cli) (raise 3) (set-irq-key 4) (set-quantum 5) (clock) (idle 6)").main,
            vec![
                Sti,
                Cli,
                Raise(bx(Int(3))),
                SetIrqKey(bx(Int(4))),
                SetQuantum(bx(Int(5))),
                Clock,
                Idle(bx(Int(6)))
            ]
        );
        assert_eq!(
            prog("(define (h n) n) (set-handler 2 h)").main,
            vec![SetHandler(bx(Int(2)), bx(FuncAddr(0)))]
        );
    }

    #[test]
    fn assert_and_trap() {
        assert_eq!(
            prog("(print 0)\n  (assert 5)").main[1],
            If(bx(Int(5)), bx(Int(0)), Some(bx(Trap(2))))
        );
        assert_eq!(prog("(trap 7)").main, vec![Trap(7)]);
        assert!(err("(assert)").contains("expects 1"));
        assert!(err("(trap)").contains("expects 1"));
        assert!(err("(trap x)").contains("integer literal"));
        assert!(err("(trap -1)").contains("integer literal"));
    }

    #[test]
    fn typed_memory_forms() {
        assert_eq!(prog("(load u8 1)").main, vec![Load(U8, bx(Int(1)))]);
        assert_eq!(prog("(load i32 1)").main, vec![Load(I32, bx(Int(1)))]);
        assert_eq!(prog("(load u64 1)").main, vec![Load(Word, bx(Int(1)))]);
        assert_eq!(prog("(store i16 1 2)").main, vec![Store(I16, bx(Int(1)), bx(Int(2)))]);
        // les éléments d'octets ne sont pas mis à l'échelle
        assert_eq!(prog("(aref u8 1 2)").main, vec![Load(U8, bx(Bin(Add, bx(Int(1)), bx(Int(2)))))]);
        assert_eq!(
            prog("(aset! u32 1 2 3)").main,
            vec![Store(
                U32,
                bx(Bin(Add, bx(Int(1)), bx(Bin(Mul, bx(Int(2)), bx(Int(4)))))),
                bx(Int(3))
            )]
        );
        assert_eq!(
            prog("(sizeof u8) (sizeof i16) (sizeof u32) (sizeof i64)").main,
            vec![Int(1), Int(2), Int(4), Int(8)]
        );
        assert!(err("(load f64 1)").contains("expected a type"));
        assert!(err("(load 1 2 3)").contains("expects 1 arguments, or a type"));
        assert!(err("(aset! 1 2)").contains("expects 3 arguments, or a type"));
    }

    #[test]
    fn structs_expand_to_loads_and_stores() {
        let p = prog("(struct pt x y z) (pt-x 1) (pt-z 1) (set-pt-y! 1 2) (sizeof pt) (offset pt z)");
        assert_eq!(
            p.main,
            vec![
                Load(Word, bx(Int(1))),
                Load(Word, bx(Bin(Add, bx(Int(1)), bx(Int(16))))),
                Store(Word, bx(Bin(Add, bx(Int(1)), bx(Int(8)))), bx(Int(2))),
                Int(24),
                Int(16),
            ]
        );
        assert!(err("(struct pt x) (offset pt q)").contains("unknown field"));
        assert!(err("(sizeof nope)").contains("unknown struct"));
        assert!(err("(struct pt x x)").contains("duplicate field"));
        assert!(err("(struct pt x) (struct pt y)").contains("already defined"));
        assert!(err("(struct pt x) (pt-x)").contains("expects 1"));
        assert!(err("(struct u8 x)").contains("primitive type"));
    }

    #[test]
    fn typed_fields_are_aligned() {
        let p = prog(
            "(struct rec (tag u8) (id i32) (len u16) w) (sizeof rec) (offset rec id) (offset rec len) (offset rec w)
             (struct pair (a u8) (b u8)) (sizeof pair) (rec-tag 1) (rec-id 1) (set-rec-len! 1 2)",
        );
        assert_eq!(
            p.main,
            vec![
                Int(24),
                Int(4),
                Int(8),
                Int(16),
                Int(2),
                Load(U8, bx(Int(1))),
                Load(I32, bx(Bin(Add, bx(Int(1)), bx(Int(4))))),
                Store(U16, bx(Bin(Add, bx(Int(1)), bx(Int(8)))), bx(Int(2))),
            ]
        );
    }

    #[test]
    fn nested_structs_are_inlined() {
        let p = prog(
            "(struct pt x y) (struct seg (a pt) (b pt) w) (sizeof seg) (offset seg b) (offset seg w) (seg-b 1) (seg-a 1) (seg-w 1)
             (struct hdr (n u8) (p pt)) (sizeof hdr) (offset hdr p) (struct tiny (a u8) (b u16)) (struct outer (t tiny) (c u8)) (sizeof outer) (offset outer c)",
        );
        assert_eq!(
            p.main,
            vec![
                Int(40),
                Int(16),
                Int(32),
                Bin(Add, bx(Int(1)), bx(Int(16))),
                Int(1),
                Load(Word, bx(Bin(Add, bx(Int(1)), bx(Int(32))))),
                Int(24),
                Int(8),
                Int(6),
                Int(4),
            ]
        );
        assert!(err("(struct pt x) (struct s (a pt)) (set-s-a! 1 2)").contains("unknown function"));
        assert!(err("(struct s (a nope))").contains("unknown type"));
        assert!(err("(struct s (a s))").contains("unknown type"));
        assert!(err("(struct s (a b c))").contains("expected `(field type)`"));
    }

    #[test]
    fn struct_accessor_names_are_claimed() {
        assert!(err("(define (pt-x p) 1) (struct pt x)").contains("already defined"));
        assert!(err("(struct pt x) (define pt-x 1)").contains("already defined"));
    }

    #[test]
    fn calls_and_function_values() {
        let p = prog("(define (f a) a) (f 1) f (call f 1) (call (+ 1 2))");
        assert_eq!(
            p.main,
            vec![
                Call(0, vec![Int(1)]),
                FuncAddr(0),
                CallIndirect(bx(FuncAddr(0)), vec![Int(1)]),
                CallIndirect(bx(Bin(Add, bx(Int(1)), bx(Int(2)))), vec![]),
            ]
        );
    }

    #[test]
    fn call_errors() {
        assert!(err("(define (f a) a) (f)").contains("`f` expects 1 argument(s), got 0"));
        assert!(err("(g 1)").contains("unknown function `g`"));
        assert!(err("(define x 1) (x 1)").contains("use `call`"));
        assert!(err("((f) 1)").contains("use `call`"));
        assert!(err("()").contains("empty list"));
    }

    #[test]
    fn return_only_inside_functions() {
        let p = prog("(define (f) (return 1) (return))");
        assert_eq!(p.functions[0].body, vec![Return(Some(bx(Int(1)))), Return(None)]);
        assert!(err("(return 1)").contains("outside of a function"));
    }

    #[test]
    fn name_errors() {
        assert!(err("x").contains("unknown variable `x`"));
        assert!(err("(set! x 1)").contains("unknown variable `x`"));
        assert!(err("(define (f) 1) (set! f 2)").contains("cannot assign to function"));
        assert!(err("(define if 1)").contains("reserved"));
        assert!(err("(define (while) 1)").contains("reserved"));
        assert!(err("(define (f if) 1)").contains("reserved"));
        assert!(err("(define x 1) (define x 2)").contains("already defined"));
        assert!(err("(define (f) 1) (define (f) 2)").contains("already defined"));
        assert!(err("(define (f a a) 1)").contains("duplicate parameter"));
        assert!(err("(define (f) (define (g) 1))").contains("only allowed at top level"));
        assert!(err("(let ((if 1)) 1)").contains("reserved"));
        assert!(err("(let (x) 1)").contains("binding must be"));
        assert!(err("(struct)").contains("needs a name"));
        assert!(err("(begin (struct p x))").contains("only allowed at top level"));
        assert!(err("+").contains("cannot be used as a value"));
        assert!(err("else").contains("cannot be used as a value"));
        assert!(err("(else 1)").contains("outside of `cond`"));
    }

    #[test]
    fn errors_carry_positions() {
        assert_eq!(err("\n  (set! nope 1)"), "2:9: unknown variable `nope`");
    }

    #[test]
    fn function_locals_do_not_leak_between_functions() {
        let p = prog("(define (f) (define x 1) x) (define (g) (define y 2) y)");
        assert_eq!(p.functions[0].nlocals, 1);
        assert_eq!(p.functions[1].nlocals, 1);
        assert_eq!(p.functions[1].body[1], Var(VarRef::Local(0)));
    }

    #[test]
    fn nested_define_at_toplevel_becomes_named_global() {
        let p = prog("(begin (define x 1)) x");
        assert_eq!(p.globals, 1);
        assert_eq!(p.main[1], Var(VarRef::Global(0)));
    }
}
