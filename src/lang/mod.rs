use std::fmt;

pub mod analyze;
pub mod ast;
pub mod astdump;
pub mod bootobj;
pub mod codegen;
pub mod debug;
pub mod debugger;
pub mod incremental;
pub mod lexer;
pub mod link;
pub mod lint;
pub mod macros;
pub mod metadata;
pub mod opt;
pub mod reader;

use crate::{Instr, Vm, VmError};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Span {
    pub line: usize,
    pub col: usize,
    /// Rang de la source dans la compilation (0 pour une source seule ; prélude à part, voir
    /// `compile_named`).
    pub file: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LangError {
    pub msg: String,
    pub span: Option<Span>,
}

impl LangError {
    pub fn new(msg: impl Into<String>, span: Span) -> Self {
        LangError {
            msg: msg.into(),
            span: Some(span),
        }
    }
}

impl fmt::Display for LangError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self.span {
            Some(s) => write!(f, "{}:{}: {}", s.line, s.col, self.msg),
            None => write!(f, "{}", self.msg),
        }
    }
}

impl std::error::Error for LangError {}

const STDLIB: &str = include_str!("stdlib.lisp");
const DEBUGLIB: &str = include_str!("debug.lisp");

/// Compilateur Lisp écrit en Lisp (plan du Lisp vivant, étape 8 ; `src/lang/lc/`), dans l'ordre :
/// à ajouter aux sources d'un programme (avec le prélude) qui veut compiler du Lisp lui-même.
/// Bibliothèque des tests Lisp (`lisp --test`) : à placer après le prélude, avant les fichiers de
/// tests, puis `(test-run!)` ; la globale `test-failures` donne le nombre de tests en échec.
pub const TESTLIB: (&str, &str) = ("<lisp-test>", include_str!("test.lisp"));

pub const LISP_COMPILER: [(&str, &str); 5] = [
    ("lc/10-reader.lisp", include_str!("lc/10-reader.lisp")),
    ("lc/20-analyze.lisp", include_str!("lc/20-analyze.lisp")),
    ("lc/30-opt.lisp", include_str!("lc/30-opt.lisp")),
    ("lc/40-codegen.lisp", include_str!("lc/40-codegen.lisp")),
    ("lc/50-unit.lisp", include_str!("lc/50-unit.lisp")),
];

#[derive(Debug, Clone)]
pub struct CompileOptions {
    /// Taille du tas en cellules.
    pub heap_cells: u64,
    /// Inclut la bibliothèque standard (`malloc`, `strlen`, `cons`…).
    pub prelude: bool,
    /// Cellules de réserve à la fin de la zone des globales (`[spare-base, spare-end)`, dans
    /// `[0, globals-end)` : propres à chaque monde), pour des globales créées à l'exécution
    /// (code ajouté, `fs::CODE_APPEND`).
    pub spare_globals: u64,
}

impl Default for CompileOptions {
    fn default() -> Self {
        CompileOptions {
            heap_cells: 1 << 16,
            prelude: true,
            spare_globals: 0,
        }
    }
}

#[derive(Debug, Clone)]
pub struct Compiled {
    pub code: Vec<Instr>,
    /// Cellules réservées au démarrage (globales + chaînes + tas) ; la pile vient en plus.
    pub memory_cells: u64,
    /// Noms et adresses d'entrée : `main` puis les fonctions (prélude compris).
    pub symbols: Vec<(String, u64)>,
    /// Métadonnées de débogage (sans effet sur le code).
    pub debug: debug::DebugInfo,
    /// Disposition mémoire (en octets) : réserve de globales, fin des globales, tas.
    pub spare_base: u64,
    pub globals_end: u64,
    pub heap_base: u64,
    pub heap_end: u64,
}

impl Compiled {
    /// Crée une VM dont la mémoire laisse `stack_cells` cellules de pile.
    /// Les métadonnées de débogage sont transmises au programme (`fs::DEBUG_INFO`), et le
    /// service de compilation à l'exécution est mis en place (`fs::LISP_COMPILE`).
    pub fn vm(&self, stack_cells: usize) -> Result<Vm, VmError> {
        let mut vm = Vm::with_memory(self.code.clone(), self.memory_cells as usize + stack_cells)?;
        vm.set_debug_info(self.debug.encode());
        vm.set_code_service(Box::new(incremental::Service::new(self)));
        vm.apply_jit_env();
        Ok(vm)
    }

    /// Comme `vm`, pour le runtime Smalltalk : lié depuis l'objet, son service ne tient que les
    /// métadonnées (`metadata::Service`, sans compilateur : étape 10i-2) ; sous `ST_BOOT_LINK=lisp`,
    /// le service du compilateur Lisp.
    pub fn runtime_vm(&self, stack_cells: usize) -> Result<Vm, VmError> {
        if !bootobj::link_from_object() {
            return self.vm(stack_cells);
        }
        let mut vm = Vm::with_memory(self.code.clone(), self.memory_cells as usize + stack_cells)?;
        vm.set_debug_info(self.debug.encode());
        vm.set_code_service(Box::new(metadata::Service::new(self)));
        vm.apply_jit_env();
        Ok(vm)
    }

    /// Programme compilé en octets (cache du runtime compilé de la CLI `st` : voir `decode`) :
    /// code (encodage stable des instructions), disposition, symboles, métadonnées de débogage.
    pub fn encode(&self) -> Vec<u8> {
        let mut w = debug::Writer(b"LCMP1\n".to_vec());
        for v in [self.memory_cells, self.spare_base, self.globals_end, self.heap_base, self.heap_end] {
            w.uint(v);
        }
        w.uint(self.code.len() as u64);
        for i in &self.code {
            i.encode().iter().for_each(|&v| w.uint(v));
        }
        w.uint(self.symbols.len() as u64);
        for (name, addr) in &self.symbols {
            w.str(name);
            w.uint(*addr);
        }
        let dbg = self.debug.encode();
        w.uint(dbg.len() as u64);
        w.0.extend_from_slice(&dbg);
        w.0
    }

    /// Inverse d'`encode` ; une erreur pour des octets qui n'en viennent pas (tailles bornées par ce
    /// qui reste à lire, instructions inconnues refusées).
    pub fn decode(data: &[u8]) -> Result<Compiled, String> {
        let mut r = debug::Reader { data, pos: 0 };
        if r.bytes(6)? != b"LCMP1\n" {
            return Err("not a compiled program".into());
        }
        let memory_cells = r.uint()?;
        let spare_base = r.uint()?;
        let globals_end = r.uint()?;
        let heap_base = r.uint()?;
        let heap_end = r.uint()?;
        let n = r.count()?;
        let mut code = Vec::with_capacity(n);
        for _ in 0..n {
            let w = [r.uint()?, r.uint()?, r.uint()?];
            code.push(Instr::decode(w).ok_or("bad instruction")?);
        }
        let mut symbols = Vec::new();
        for _ in 0..r.count()? {
            let name = r.str()?;
            symbols.push((name, r.uint()?));
        }
        let n = r.count()?;
        let debug = debug::DebugInfo::decode(r.bytes(n)?)?;
        if r.pos != data.len() {
            return Err("trailing bytes".into());
        }
        Ok(Compiled {
            code,
            memory_cells,
            symbols,
            debug,
            spare_base,
            globals_end,
            heap_base,
            heap_end,
        })
    }

    /// Listing du code avec les noms de fonctions.
    pub fn disasm(&self) -> String {
        crate::disasm::disasm(&self.code, &self.symbols)
    }

    /// `nom+décalage` d'une adresse de code.
    pub fn locate(&self, addr: u64) -> String {
        crate::disasm::locate(&self.symbols, addr)
    }

    /// Pile d'appels lisible (`fonction+décalage`), de la plus interne à la plus externe.
    pub fn backtrace(&self, vm: &Vm) -> Vec<String> {
        vm.backtrace().into_iter().map(|a| self.locate(a)).collect()
    }

    /// Pile d'appels détaillée : `fonction+décalage (fichier:ligne) param=valeur local=valeur`
    /// (métadonnées à jour de la VM : code compilé à l'exécution compris).
    pub fn detailed_backtrace(&self, vm: &Vm) -> Vec<String> {
        let info = if vm.code().len() == self.code.len() {
            None
        } else {
            debug::DebugInfo::decode(&vm.current_debug_info()).ok()
        };
        let info = info.as_ref().unwrap_or(&self.debug);
        info.frames(vm).iter().map(|f| info.frame_line(f)).collect()
    }
}

/// Sources du prélude (dans cet ordre, en tête des métadonnées) : bibliothèque standard, puis
/// introspection (`dbg-…`).
pub const PRELUDE_NAME: &str = "stdlib.lisp";
pub const DEBUGLIB_NAME: &str = "debug.lisp";
const PRELUDE: [(&str, &str); 2] = [(PRELUDE_NAME, STDLIB), (DEBUGLIB_NAME, DEBUGLIB)];

/// Sources du prélude (nom, texte), dans l'ordre.
pub fn prelude_sources() -> [(&'static str, &'static str); 2] {
    PRELUDE
}

pub fn compile(src: &str) -> Result<Compiled, LangError> {
    compile_with(src, &CompileOptions::default())
}

pub fn compile_with(src: &str, opts: &CompileOptions) -> Result<Compiled, LangError> {
    compile_many(&[src], opts)
}

/// Compile plusieurs sources comme un seul programme, dans l'ordre (prélude d'abord).
/// Les positions d'une erreur de lecture sont relatives à sa source ; celles de l'analyse
/// ne disent pas de quelle source elles viennent.
pub fn compile_many(srcs: &[&str], opts: &CompileOptions) -> Result<Compiled, LangError> {
    let names: Vec<String> = (1..=srcs.len()).map(|i| format!("<source {i}>")).collect();
    let named: Vec<(&str, &str)> = names.iter().map(String::as_str).zip(srcs.iter().copied()).collect();
    compile_named(&named, opts)
}

/// Comme `compile_many`, chaque source avec son nom (métadonnées de débogage). Les positions des
/// erreurs portent le rang de leur source (`Span::file`) : voir `source_name`.
pub fn compile_named(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<Compiled, LangError> {
    compile_full(srcs, opts, true, None)
}

/// Le runtime Smalltalk : lié depuis son objet de l'amorçage (`bootobj::runtime_object`) et le
/// pilote, la dernière des sources, par le lieur (`link::link`, sans le compilateur Lisp : étape
/// 10i-2) ; sous `ST_BOOT_LINK=lisp`, depuis les sources Lisp (`st/*.lisp` et ce qui suit,
/// `compile_runtime_from_lisp`).
pub fn compile_runtime(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<Compiled, LangError> {
    if let (true, Some(driver)) = (bootobj::link_from_object(), srcs.last()) {
        return link::link(bootobj::runtime_object(), driver, opts);
    }
    compile_runtime_from_lisp(srcs, opts)
}

/// Le runtime lié depuis ses sources Lisp, les fonctions de l'objet de l'amorçage remplaçant leurs
/// définitions (lien d'avant l'étape 10h-6 ; programmes Lisp qui s'ajoutent au runtime, comparaison
/// avec le lien depuis l'objet seul, jusqu'à l'étape 10i).
pub fn compile_runtime_from_lisp(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<Compiled, LangError> {
    compile_named_with_boot(srcs, opts, bootobj::runtime_object())
}

/// Runtime lié depuis l'objet seul par le compilateur Lisp (étape 10h-6 ; oracle du lieur
/// `link::link` jusqu'au retrait du compilateur, étape 10i-3) : les formes de son en-tête
/// (`BootObject::runtime_forms`) puis le pilote `driver` (nom, texte), sans prélude ni sources Lisp
/// du runtime ; toutes les fonctions viennent de l'objet.
pub fn link_object(obj: &bootobj::BootObject, driver: &(&str, &str), opts: &CompileOptions) -> Result<Compiled, LangError> {
    let forms = obj.runtime_forms();
    let opts = CompileOptions {
        prelude: false,
        ..opts.clone()
    };
    compile_full(&[("(objet)", &forms), *driver], &opts, true, Some(obj))
}

/// Comme `compile_named`, avec l'objet de l'amorçage (`bootobj`) : ses fonctions remplacent les
/// définitions Lisp de même nom ; le source de chaque module est un fichier de plus des
/// métadonnées (`boot/NOM`), après les sources.
pub fn compile_named_with_boot(srcs: &[(&str, &str)], opts: &CompileOptions, boot: &bootobj::BootObject) -> Result<Compiled, LangError> {
    compile_full(srcs, opts, true, Some(boot))
}

/// Comme `compile_named`, sans inlining (programme débogué : chaque fonction a son code, ses
/// points d'arrêt et ses cadres ; le pliage des constantes reste).
pub fn compile_for_debug(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<Compiled, LangError> {
    compile_full(srcs, opts, false, None)
}

/// Lit le prélude (selon `opts`) puis les sources : formes de premier niveau et fichiers des
/// métadonnées.
fn read_sources(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<(Vec<reader::Sexp>, Vec<debug::SourceFile>), LangError> {
    let mut forms = Vec::new();
    let mut files = Vec::new();
    if opts.prelude {
        for (name, text) in PRELUDE {
            forms.extend(reader::read_in(text, files.len() as u32).expect("prelude must parse"));
            files.push(debug::SourceFile {
                name: name.into(),
                text: text.into(),
            });
        }
    }
    for (name, src) in srcs {
        forms.extend(reader::read_in(src, files.len() as u32)?);
        files.push(debug::SourceFile {
            name: name.to_string(),
            text: src.to_string(),
        });
    }
    Ok((forms, files))
}

fn compile_full(
    srcs: &[(&str, &str)],
    opts: &CompileOptions,
    inline: bool,
    boot: Option<&bootobj::BootObject>,
) -> Result<Compiled, LangError> {
    let (forms, mut files) = read_sources(srcs, opts)?;
    let mut program = match boot {
        Some(obj) => {
            let first = files.len() as u32;
            files.extend(obj.modules.iter().map(|m| debug::SourceFile {
                name: format!("boot/{}", m.name),
                text: m.source.clone(),
            }));
            analyze::analyze_with_boot(&forms, obj, first)?
        }
        None => analyze::analyze(&forms)?,
    };
    if inline {
        opt::optimize(&mut program);
    } else {
        opt::optimize_without_inlining(&mut program);
    }
    let too_big = || LangError {
        msg: "memory layout too large".into(),
        span: None,
    };
    let layout = codegen::Layout::new(&program, opts.heap_cells, opts.spare_globals).ok_or_else(too_big)?;
    let generated = codegen::generate(&program, &layout).map_err(|e| LangError {
        msg: format!("internal error: {e}"),
        span: None,
    })?;
    let debug = debug_info(&program, &generated, files);
    Ok(Compiled {
        code: generated.code,
        memory_cells: layout.total(),
        symbols: generated.symbols,
        debug,
        spare_base: layout.spare_base,
        globals_end: layout.globals_end,
        heap_base: layout.heap_base,
        heap_end: layout.heap_end,
    })
}

/// Nom de la source de rang `file` d'une compilation par `compile_named` (prélude compris).
pub fn source_name<'a>(srcs: &[(&'a str, &str)], opts: &CompileOptions, file: u32) -> &'a str {
    let i = file as usize;
    match opts.prelude {
        true if i < PRELUDE.len() => PRELUDE[i].0,
        true => srcs.get(i - PRELUDE.len()).map_or("?", |s| s.0),
        false => srcs.get(i).map_or("?", |s| s.0),
    }
}

fn debug_info(p: &ast::Program, g: &codegen::Generated, files: Vec<debug::SourceFile>) -> debug::DebugInfo {
    let mut functions = Vec::with_capacity(p.functions.len() + 1);
    let ends: Vec<u64> = g.symbols[1..]
        .iter()
        .map(|s| s.1)
        .chain(std::iter::once(g.code.len() as u64))
        .collect();
    functions.push(debug::FunctionInfo {
        name: "main".into(),
        entry: 0,
        end: ends[0],
        params: Vec::new(),
        locals: Vec::new(),
        loc: ast::Loc::default(),
        end_line: 0,
        inlined: Vec::new(),
        folded: p.main_folded.clone(),
    });
    for (i, f) in p.functions.iter().enumerate() {
        debug_assert_eq!(f.local_names.len() as i64, f.nlocals, "{}", f.name);
        functions.push(debug::FunctionInfo {
            name: f.name.clone(),
            entry: g.symbols[i + 1].1,
            end: ends[i + 1],
            params: f.params.clone(),
            locals: f.local_names.clone(),
            loc: f.loc,
            end_line: f.end_line,
            inlined: f.inlined.iter().map(|&j| j + 1).collect(),
            folded: f.folded.clone(),
        });
    }
    // définitions Lisp remplacées par l'objet de l'amorçage : sans code (intervalle vide à la fin du
    // code, l'ordre des entrées reste croissant), pour leur source
    for (name, params, loc, end_line) in &p.replaced {
        functions.push(debug::FunctionInfo {
            name: format!("(lisp) {name}"),
            entry: g.code.len() as u64,
            end: g.code.len() as u64,
            params: params.clone(),
            locals: Vec::new(),
            loc: *loc,
            end_line: *end_line,
            inlined: Vec::new(),
            folded: Vec::new(),
        });
    }
    let mut folded = vec![false; p.global_names.len()];
    for f in &functions {
        f.folded.iter().for_each(|&c| folded[c as usize] = true);
    }
    let globals = p
        .global_names
        .iter()
        .enumerate()
        .map(|(i, n)| debug::GlobalInfo {
            name: n.name.clone(),
            addr: i as u64 * 8,
            hidden: n.hidden,
            folded: folded[i],
        })
        .collect();
    debug::DebugInfo {
        files,
        functions,
        lines: g.lines.clone(),
        globals,
        structs: p.structs.clone(),
    }
}

#[cfg(test)]
mod compiled_tests {
    use super::*;

    /// L'objet de l'amorçage remplace `sq` et `setg`, ajoute `M>>twice` (privée au module) et la
    /// globale `M.K` ; `g`, écrite par l'objet seulement, n'est pas pliée dans `h`.
    #[test]
    fn a_boot_object_replaces_lisp_functions() {
        // (`return` : des fonctions que le Lisp n'inline pas ; `tiny`, qu'il inline, reste en Lisp)
        let src = "(define g 5)\n(define (sq x) (if (< x 0) (return 0)) (* x 1000))\n(define (setg v) (if v 0 (return 0)) 0)\n\
                   (define (h) (+ (sq 3) g))\n(define (msg) (if g 0 (return 0)) \"lisp\")\n(define (tiny x) x)\n\
                   (print (h))\n(setg 7)\n(print (h))\n(print (tiny 4))\n(print-str (msg))\n";
        let obj = "sysobj 1\nmodule M\nsource 2\nM\n\nglobal M.K 100\nwritten g\n\
                   function sq 1 1 1\nparams x\nlocals\n line 1\n loadLocal -1\n call M>>twice 1\n loadLocal -1\n mul\n ret 1\nend\n\
                   function M>>twice 1 2 2\nparams x\nlocals\n loadLocal -1\n pushCell M.K\n load\n sub\n pushCell M.K\n load\n add\n ret 1\nend\n\
                   function setg 1 3 3\nparams v\nlocals\n pushGlobal g\n loadLocal -1\n store\n push 0\n ret 1\nend\n\
                   function msg 0 3 3\nparams\nlocals\n pushStr 736d616c6c74616c6b\n ret 1\nend\n\
                   function tiny 1 4 4\nparams x\nlocals\n push 99\n ret 1\nend\n";
        let boot = bootobj::BootObject::parse(obj).unwrap();
        let c = compile_named_with_boot(&[("essai.lisp", src)], &CompileOptions::default(), &boot).unwrap();
        let mut vm = c.vm(1024).unwrap();
        vm.run().unwrap();
        let ints: Vec<i64> = vm
            .log()
            .iter()
            .filter_map(|o| if let crate::vm::Out::Int(n) = o { Some(*n) } else { None })
            .collect();
        let mut expected = vec![14, 16, 4];
        expected.extend("smalltalk".bytes().map(i64::from));
        assert_eq!(ints, expected);
        // métadonnées : la fonction de l'objet est dans le fichier de son module
        let f = c.debug.functions.iter().find(|f| f.name == "sq").unwrap();
        assert_eq!(c.debug.files[f.loc.file as usize].name, "boot/M");
        // la définition Lisp remplacée garde sa source, sans code
        let r = c.debug.functions.iter().find(|f| f.name == "(lisp) sq").unwrap();
        assert_eq!(
            (r.entry, r.end, r.loc.line, r.params.clone()),
            (c.code.len() as u64, c.code.len() as u64, 2, vec!["x".to_string()])
        );
        assert!(!c.debug.functions.iter().any(|f| f.name == "(lisp) tiny"));
        // arité différente, nom inconnu : refusés
        let bad = bootobj::BootObject::parse("sysobj 1\nmodule M\nfunction sq 2 1 1\nparams\nlocals\n ret 1\nend\n").unwrap();
        assert!(compile_named_with_boot(&[("essai.lisp", src)], &CompileOptions::default(), &bad).is_err());
        let bad = bootobj::BootObject::parse("sysobj 1\nmodule M\nfunction sq 1 1 1\nparams\nlocals\n call zork 0\nend\n").unwrap();
        assert!(compile_named_with_boot(&[("essai.lisp", src)], &CompileOptions::default(), &bad).is_err());
    }

    #[test]
    fn a_compiled_program_survives_its_encoding() {
        let src = "(define (sq x) (* x x))\n(define msg \"bonjour\")\n(print (sq 7))\n(print-str msg)\n";
        let c = compile_named(&[("essai.lisp", src)], &CompileOptions::default()).unwrap();
        let bytes = c.encode();
        let d = Compiled::decode(&bytes).unwrap();
        assert_eq!(d.code, c.code);
        assert_eq!(d.symbols, c.symbols);
        assert_eq!(d.encode(), bytes);
        let out = |c: &Compiled| {
            let mut vm = c.vm(1024).unwrap();
            vm.run().unwrap();
            vm.text()
        };
        assert_eq!(out(&d), out(&c));
        // octets tronqués ou altérés : une erreur, jamais une panique
        for n in [0, 3, 6, bytes.len() / 2, bytes.len() - 1] {
            assert!(Compiled::decode(&bytes[..n]).is_err(), "tronqué à {n}");
        }
        let mut bad = bytes.clone();
        bad.push(0);
        assert!(Compiled::decode(&bad).is_err());
    }
}
