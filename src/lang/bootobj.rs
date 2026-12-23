//! Objet de l'amorçage du runtime (épique #299, étape 6 ; `docs/smalltalk-systeme.md`) : les
//! modules du runtime écrits en Smalltalk système, compilés par `SysCompiler` en instructions
//! symboliques (`SysRuntime objectText`, `st/kernel/99-xsystemzruntime.st`). À la construction du
//! runtime, chaque fonction de l'objet qui porte le nom d'une fonction Lisp la remplace : la
//! définition Lisp n'est ni compilée ni inlinée, ses appelants appellent le code de l'objet. Les
//! appels, globales et chaînes y sont désignés par leur nom : l'objet ne dépend pas des adresses du
//! runtime qui l'a produit (point fixe : le runtime construit avec lui le reproduit octet pour octet).
//!
//! Format, texte, une ligne par élément :
//! ```text
//! sysobj 2
//! global GLOBALE-LISP VALEUR (en tête : globales du runtime, 0 si calculée par une initialisation)
//! struct NOM CHAMP…        (structures du runtime)
//! init NOM                 (fonctions d'initialisation des fichiers, dans l'ordre)
//! module NOM
//! source OCTETS            (puis le source du module, et un saut de ligne)
//! global Module.Nom VALEUR
//! written GLOBALE-LISP
//! function NOM ARITÉ LIGNE DERNIÈRE-LIGNE
//! params p…
//! locals l…               (« - » : local sans nom)
//!  OPCODE [ARG [ARG]]      (instructions : opcodes de SysCompiler, étiquettes, lignes, noms)
//! end
//! ```

use std::sync::OnceLock;

use super::ast::HeapWord;
use crate::instr::Instr;

/// L'objet de l'amorçage du runtime Smalltalk, versionné avec les sources (`st/boot/`).
pub static RUNTIME_OBJECT: &str = include_str!("../../st/boot/runtime.sysobj");

/// L'objet du noyau compilé (épique #299, étape 7 : `st/kernel/99-xkernelobject.st`), lu par le
/// chargeur du runtime (`SysRtKernel`) au lieu de compiler les sources du noyau.
pub static KERNEL_OBJECT: &[u8] = include_bytes!("../../st/boot/kernel.stobj");

/// Étage 0 de l'amorçage (`ST_BOOT_LISP=1`) : runtime tout en Lisp et noyau compilé depuis ses sources.
pub fn stage0() -> bool {
    std::env::var_os("ST_BOOT_LISP").is_some_and(|v| v != "0")
}

/// Transition de l'objet (`ST_BOOT_RELINK=1`, posé par `st/boot/regen.sh` seulement) : une fonction de
/// l'objet dont la source Lisp a changé d'arité reste en Lisp au lieu d'arrêter le lien, le temps de
/// refaire l'objet depuis les sources.
pub fn relink() -> bool {
    std::env::var_os("ST_BOOT_RELINK").is_some_and(|v| v != "0")
}

/// Runtime lié depuis l'objet seul (par défaut depuis l'étape 10h-6) : ni prélude ni sources
/// `st/*.lisp`, seulement l'objet et le pilote (`lang::link_object`). `ST_BOOT_LINK=lisp` : lié
/// depuis le Lisp avec les fonctions de l'objet, comme avant (comparaison, jusqu'à l'étape 10i).
pub fn link_from_object() -> bool {
    std::env::var("ST_BOOT_LINK").map_or(true, |v| v != "lisp")
}

/// Fonctions que le code de l'objet appelle encore sans les définir (chemin du compilateur
/// Smalltalk écrit en Lisp, retiré à l'étape 10h-7) : lié depuis l'objet seul, leur appel arrête le
/// programme (trap 9).
pub const OUTSIDE_FUNCTIONS: [(&str, usize); 1] = [("st-eval-lisp!", 1)];

impl BootObject {
    /// Formes de premier niveau qui tiennent lieu du runtime Lisp quand il est lié depuis l'objet
    /// seul : globales et structures de l'en-tête, fonctions hors de l'objet (arrêt), puis appel de
    /// chaque fonction d'initialisation dans l'ordre. Les fonctions viennent de l'objet.
    pub fn runtime_forms(&self) -> String {
        let mut t = String::new();
        for (name, fields) in &self.structs {
            t.push_str(&format!("(struct {name} {})\n", fields.join(" ")));
        }
        for (g, v) in &self.runtime_globals {
            t.push_str(&format!("(define {g} {v})\n"));
        }
        for (f, n) in OUTSIDE_FUNCTIONS {
            let params: Vec<String> = (0..n).map(|i| format!("_a{i}")).collect();
            t.push_str(&format!("(define ({f} {}) (trap 9))\n", params.join(" ")));
        }
        for i in &self.inits {
            t.push_str(&format!("({i})\n"));
        }
        t
    }
}

/// L'objet du noyau à donner à la VM (`Vm::set_kernel_object`), sauf à l'étage 0.
pub fn kernel_object() -> Option<std::sync::Arc<[u8]>> {
    static OBJECT: OnceLock<std::sync::Arc<[u8]>> = OnceLock::new();
    (!stage0()).then(|| OBJECT.get_or_init(|| std::sync::Arc::from(KERNEL_OBJECT)).clone())
}

/// L'objet de l'amorçage du runtime, lu une fois ; None sous `ST_BOOT_LISP=1` (étage 0 : le runtime
/// tout en Lisp, pour reconstruire un objet abîmé ou comparer).
pub fn runtime_object() -> Option<&'static BootObject> {
    static OBJECT: OnceLock<Option<BootObject>> = OnceLock::new();
    OBJECT
        .get_or_init(|| {
            if stage0() {
                return None;
            }
            Some(BootObject::parse(RUNTIME_OBJECT).unwrap_or_else(|e| panic!("st/boot/runtime.sysobj : {e}")))
        })
        .as_ref()
}

/// Une instruction symbolique de l'objet.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SymInstr {
    /// opcode (numéro de la VM) et argument
    Op(u64, i64),
    Label(i64),
    Line(u32),
    Jump(i64),
    JumpIfTrue(i64),
    JumpIfFalse(i64),
    /// chaîne littérale (octets UTF-8)
    PushStr(String),
    /// adresse d'une fonction
    PushFn(String),
    /// adresse d'une globale du module (`Module.Nom`) ou d'une globale Lisp
    PushCell(String),
    PushGlobal(String),
    /// bornes du tas Lisp et de la réserve des globales
    PushHeap(HeapWord),
    Call(String, u64),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BootFunction {
    pub name: String,
    pub nparams: usize,
    pub line: u32,
    pub end_line: u32,
    pub params: Vec<String>,
    pub locals: Vec<String>,
    pub code: Vec<SymInstr>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BootModule {
    pub name: String,
    pub source: String,
    pub globals: Vec<(String, i64)>,
    pub written: Vec<String>,
    pub functions: Vec<BootFunction>,
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct BootObject {
    pub modules: Vec<BootModule>,
    /// globales du runtime et leur valeur initiale (0 : calculée par une fonction d'initialisation),
    /// en tête de l'objet (`sysobj 2`, étape 10h-5b)
    pub runtime_globals: Vec<(String, i64)>,
    /// structures du runtime : nom, champs
    pub structs: Vec<(String, Vec<String>)>,
    /// fonctions d'initialisation des fichiers du runtime, dans l'ordre
    pub inits: Vec<String>,
}

/// Noms des opcodes dans `SysCompiler class >> opcodes` (`st/kernel/99-xsystemcompile.st`), dans
/// l'ordre de déclaration de `Instr` (vérifié par un test contre ce fichier).
pub const OPCODE_NAMES: [&str; crate::instr::OPCODES as usize] = [
    "nop",
    "halt",
    "push",
    "pop",
    "dup",
    "print",
    "putChar",
    "readKey",
    "flush",
    "termSize",
    "sti",
    "cli",
    "setHandler",
    "raise",
    "setIrqKey",
    "setQuantum",
    "clock",
    "idle",
    "idleQuiet",
    "inputReady",
    "sys",
    "trap",
    "add",
    "sub",
    "mul",
    "div",
    "mod",
    "neg",
    "addOvf",
    "subOvf",
    "mulOvf",
    "and",
    "or",
    "xor",
    "not",
    "shl",
    "shr",
    "shru",
    "eq",
    "neq",
    "gt",
    "gte",
    "lt",
    "lte",
    "jump",
    "jt",
    "jf",
    "alloc",
    "free",
    "loadLocal",
    "storeLocal",
    "load",
    "store",
    "load8",
    "load16",
    "load32",
    "load8s",
    "load16s",
    "load32s",
    "store8",
    "store16",
    "store32",
    "memCopy",
    "memFill",
    "memCmp",
    "strLen",
    "memFind",
    "memHash",
    "cas",
    "xchg",
    "fetchAdd",
    "fetchAnd",
    "fetchOr",
    "fetchXor",
    "call",
    "ret",
    "callIndirect",
    "fp",
    "fAdd",
    "fSub",
    "fMul",
    "fDiv",
    "fNeg",
    "fLt",
    "fLte",
    "fEq",
    "iToF",
    "fToI",
    "fMath",
    "fBin",
    "fToText",
    "textToF",
    "jumpTable",
    "irqWanted",
];

/// L'instruction de la VM d'un opcode et de son argument (None : opcode ou argument refusé).
pub fn instr_of(op: u64, a: i64) -> Option<Instr> {
    Instr::decode([op, a as u64, 0])
}

fn hex_bytes(s: &str) -> Option<Vec<u8>> {
    if !s.len().is_multiple_of(2) {
        return None;
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok())
        .collect()
}

impl BootObject {
    /// Lit l'objet ; une erreur dit la ligne.
    pub fn parse(text: &str) -> Result<BootObject, String> {
        let mut obj = BootObject::default();
        let mut rest = text;
        let mut lineno = 0usize;
        let next_line = |rest: &mut &str, lineno: &mut usize| -> Option<String> {
            if rest.is_empty() {
                return None;
            }
            *lineno += 1;
            let (l, r) = rest.split_once('\n').unwrap_or((rest, ""));
            *rest = r;
            Some(l.to_string())
        };
        let err = |n: usize, m: &str| format!("objet de l'amorçage, ligne {n} : {m}");
        match next_line(&mut rest, &mut lineno).as_deref() {
            Some("sysobj 1") | Some("sysobj 2") => {}
            _ => return Err(err(1, "en-tête « sysobj 1 » ou « sysobj 2 » attendu")),
        }
        let mut func: Option<BootFunction> = None;
        while let Some(line) = next_line(&mut rest, &mut lineno) {
            let n = lineno;
            if let Some(f) = func.as_mut() {
                if line == "end" {
                    let f = func.take().unwrap();
                    obj.modules
                        .last_mut()
                        .ok_or_else(|| err(n, "fonction hors d'un module"))?
                        .functions
                        .push(f);
                    continue;
                }
                let words: Vec<&str> = line.split(' ').collect();
                match words.first().copied() {
                    Some("params") => f.params = words[1..].iter().map(|s| s.to_string()).collect(),
                    Some("locals") => {
                        f.locals = words[1..]
                            .iter()
                            .map(|s| if *s == "-" { String::new() } else { s.to_string() })
                            .collect()
                    }
                    Some("") => f
                        .code
                        .push(Self::instr(&words[1..]).ok_or_else(|| err(n, "instruction illisible"))?),
                    _ => return Err(err(n, "élément inconnu dans une fonction")),
                }
                continue;
            }
            let (head, arg) = line.split_once(' ').unwrap_or((line.as_str(), ""));
            match head {
                "module" => obj.modules.push(BootModule {
                    name: arg.to_string(),
                    source: String::new(),
                    globals: Vec::new(),
                    written: Vec::new(),
                    functions: Vec::new(),
                }),
                "source" => {
                    let len: usize = arg.parse().map_err(|_| err(n, "taille du source illisible"))?;
                    let m = obj.modules.last_mut().ok_or_else(|| err(n, "source hors d'un module"))?;
                    let src = rest.get(..len).ok_or_else(|| err(n, "source tronqué"))?;
                    m.source = src.to_string();
                    lineno += src.matches('\n').count() + 1;
                    rest = rest[len..]
                        .strip_prefix('\n')
                        .ok_or_else(|| err(n, "saut de ligne attendu après le source"))?;
                }
                "global" => {
                    let (name, v) = arg.split_once(' ').ok_or_else(|| err(n, "globale sans valeur"))?;
                    let v: i64 = v.parse().map_err(|_| err(n, "valeur illisible"))?;
                    // avant le premier module : globale du runtime (en-tête de sysobj 2)
                    match obj.modules.last_mut() {
                        Some(m) => m.globals.push((name.to_string(), v)),
                        None => obj.runtime_globals.push((name.to_string(), v)),
                    }
                }
                "struct" if obj.modules.is_empty() => {
                    let mut w = arg.split(' ').map(str::to_string);
                    let name = w.next().filter(|s| !s.is_empty()).ok_or_else(|| err(n, "structure sans nom"))?;
                    obj.structs.push((name, w.collect()));
                }
                "init" if obj.modules.is_empty() => obj.inits.push(arg.to_string()),
                "written" => obj
                    .modules
                    .last_mut()
                    .ok_or_else(|| err(n, "écriture hors d'un module"))?
                    .written
                    .push(arg.to_string()),
                "function" => {
                    let w: Vec<&str> = arg.split(' ').collect();
                    let [name, np, l, el] = w[..] else {
                        return Err(err(n, "fonction : quatre champs attendus"));
                    };
                    let num = |s: &str| s.parse::<u32>().map_err(|_| err(n, "nombre illisible"));
                    func = Some(BootFunction {
                        name: name.to_string(),
                        nparams: num(np)? as usize,
                        line: num(l)?,
                        end_line: num(el)?,
                        params: Vec::new(),
                        locals: Vec::new(),
                        code: Vec::new(),
                    });
                }
                _ => return Err(err(n, "élément inconnu")),
            }
        }
        if func.is_some() {
            return Err(err(lineno, "fonction sans « end »"));
        }
        Ok(obj)
    }

    fn instr(w: &[&str]) -> Option<SymInstr> {
        let int = |i: usize| w.get(i).and_then(|s| s.parse::<i64>().ok());
        let name = |i: usize| w.get(i).map(|s| s.to_string());
        Some(match *w.first()? {
            "label" => SymInstr::Label(int(1)?),
            "line" => SymInstr::Line(int(1)? as u32),
            "jump" => SymInstr::Jump(int(1)?),
            "jt" => SymInstr::JumpIfTrue(int(1)?),
            "jf" => SymInstr::JumpIfFalse(int(1)?),
            "pushStr" => SymInstr::PushStr(String::from_utf8(hex_bytes(w.get(1).copied().unwrap_or(""))?).ok()?),
            "pushFn" => SymInstr::PushFn(name(1)?),
            "pushCell" => SymInstr::PushCell(name(1)?),
            "pushGlobal" => SymInstr::PushGlobal(name(1)?),
            "pushHeap" => SymInstr::PushHeap(match *w.get(1)? {
                "base" => HeapWord::Base,
                "end" => HeapWord::End,
                "spareBase" => HeapWord::SpareBase,
                "spareEnd" => HeapWord::SpareEnd,
                _ => return None,
            }),
            "call" => SymInstr::Call(name(1)?, int(2)? as u64),
            op => {
                let k = OPCODE_NAMES.iter().position(|o| *o == op)? as u64;
                let a = if w.len() > 1 { int(1)? } else { 0 };
                instr_of(k, a)?;
                SymInstr::Op(k, a)
            }
        })
    }

    /// Fonctions de l'objet, avec le rang de leur module.
    pub fn functions(&self) -> impl Iterator<Item = (usize, &BootFunction)> {
        self.modules
            .iter()
            .enumerate()
            .flat_map(|(m, md)| md.functions.iter().map(move |f| (m, f)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Objet fermé pour les fonctions (épique #299, étape 10h-5) : toute fonction que le code de l'objet
    /// appelle ou dont il prend l'adresse y est définie, sauf le chemin du compilateur Smalltalk écrit
    /// en Lisp, qui quitte le runtime à l'étape 10h-7.
    #[test]
    fn runtime_object_defines_every_function_it_calls() {
        const LISP_COMPILER_PATH: [&str; 1] = ["st-eval-lisp!"];
        let obj = BootObject::parse(RUNTIME_OBJECT).unwrap();
        let defined: std::collections::HashSet<&str> = obj.functions().map(|(_, f)| f.name.as_str()).collect();
        let mut missing = std::collections::BTreeSet::new();
        for n in &obj.inits {
            if !defined.contains(n.as_str()) {
                missing.insert(format!("{n} (initialisation)"));
            }
        }
        for (_, f) in obj.functions() {
            for i in &f.code {
                if let SymInstr::Call(n, _) | SymInstr::PushFn(n) = i
                    && !defined.contains(n.as_str())
                    && !LISP_COMPILER_PATH.contains(&n.as_str())
                {
                    missing.insert(format!("{n} (appelée par {})", f.name));
                }
            }
        }
        assert!(
            missing.is_empty(),
            "fonctions appelées par l'objet sans y être définies : {missing:?}"
        );
    }

    /// Objet fermé pour les globales (étape 10h-5b) : toute globale Lisp que le code de l'objet lit,
    /// écrit ou dont il prend l'adresse est déclarée en tête de l'objet, une seule fois.
    #[test]
    fn runtime_object_declares_every_global_it_uses() {
        let obj = BootObject::parse(RUNTIME_OBJECT).unwrap();
        let mut declared = std::collections::HashSet::new();
        for (g, _) in &obj.runtime_globals {
            assert!(declared.insert(g.as_str()), "globale {g} déclarée deux fois");
        }
        let module_globals: std::collections::HashSet<&str> =
            obj.modules.iter().flat_map(|m| m.globals.iter().map(|(g, _)| g.as_str())).collect();
        let mut missing = std::collections::BTreeSet::new();
        for (_, f) in obj.functions() {
            for i in &f.code {
                if let SymInstr::PushGlobal(g) | SymInstr::PushCell(g) = i
                    && !declared.contains(g.as_str())
                    && !module_globals.contains(g.as_str())
                {
                    missing.insert(format!("{g} (dans {})", f.name));
                }
            }
        }
        for m in &obj.modules {
            for g in &m.written {
                if !declared.contains(g.as_str()) && !module_globals.contains(g.as_str()) {
                    missing.insert(format!("{g} (écrite par {})", m.name));
                }
            }
        }
        assert!(
            missing.is_empty(),
            "globales employées par l'objet sans y être déclarées : {missing:?}"
        );
        assert!(!obj.inits.is_empty() && !obj.structs.is_empty());
    }

    #[test]
    fn opcode_names_match_the_system_compiler() {
        let src = include_str!("../../st/kernel/99-xsystemcompile.st");
        let start = src.find("SysCompiler class >> opcodes [").unwrap();
        let body = &src[start..];
        let list = &body[body.find("#(").unwrap() + 2..body.find(")\n").unwrap()];
        let names: Vec<&str> = list.split_whitespace().map(|s| s.trim_start_matches('#')).collect();
        assert_eq!(names, OPCODE_NAMES.to_vec());
    }

    #[test]
    fn parses_an_object() {
        let text = "sysobj 1\nmodule M\nsource 5\nab\ncd\nglobal M.G 3\nwritten g\nfunction f 1 2 4\nparams x\nlocals y -\n alloc 2\n line 3\n loadLocal -1\n jf 1\n pushStr 6c27c3a9\n pushHeap end\n call M>>h 1\n label 1\n push -7\n ret 1\nend\n";
        let o = BootObject::parse(text).unwrap();
        let m = &o.modules[0];
        assert_eq!((m.name.as_str(), m.source.as_str()), ("M", "ab\ncd"));
        assert_eq!(m.globals, vec![("M.G".to_string(), 3)]);
        assert_eq!(m.written, vec!["g".to_string()]);
        let f = &m.functions[0];
        assert_eq!((f.name.as_str(), f.nparams, f.line, f.end_line), ("f", 1, 2, 4));
        assert_eq!(f.locals, vec!["y".to_string(), String::new()]);
        assert_eq!(f.code[4], SymInstr::PushStr("l'é".to_string()));
        assert_eq!(f.code[5], SymInstr::PushHeap(HeapWord::End));
        assert_eq!(f.code[6], SymInstr::Call("M>>h".to_string(), 1));
        assert_eq!(f.code[8], SymInstr::Op(2, -7));
    }

    #[test]
    fn refuses_malformed_objects() {
        for bad in [
            "",
            "sysobj 3\n",
            "sysobj 1\nfunction f 1 1 1\nend\n",
            "sysobj 1\nmodule M\nsource 99\nab\n",
            "sysobj 1\nmodule M\nfunction f 1 1 1\n zork\nend\n",
            "sysobj 1\nmodule M\nfunction f 1 1 1\n pushStr 6\nend\n",
            "sysobj 1\nmodule M\nfunction f 1 1\nend\n",
            "sysobj 1\nmodule M\nfunction f 1 1 1\n push\n",
        ] {
            assert!(BootObject::parse(bad).is_err(), "{bad:?}");
        }
    }
}
