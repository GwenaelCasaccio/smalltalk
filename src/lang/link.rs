//! Lieur du runtime (épique #299, étape 10i-2) : construit le programme de la VM depuis l'objet de
//! l'amorçage seul (`st/boot/runtime.sysobj`), sans lecteur, analyse, optimiseur ni générateur du
//! Lisp. L'objet est fermé : toute fonction appelée, toute globale lue y est définie.
//!
//! Disposition (la même que celle du compilateur Lisp, `codegen::Layout`) :
//! `[globales][réserve][chaînes][tas]`, adresses en octets. Cellules des globales : celles de
//! l'en-tête de l'objet dans l'ordre, puis celles des modules. Code : le niveau principal (mémoire
//! réservée, chaînes écrites, globales des modules puis de l'en-tête posées, fonctions
//! d'initialisation appelées, puis l'appel du pilote), `halt`, puis chaque fonction de l'objet dans
//! l'ordre, son code tel quel. Métadonnées : sources (formes de l'en-tête, pilote, modules),
//! fonctions, lignes, globales, structures (des mots).

use crate::sys::prelude::*;

use crate::sys::HashMap;

use super::bootobj::{self, BootObject, SymInstr};
use super::debug::{DebugInfo, FunctionInfo, GlobalInfo, SourceFile};
use super::types::{FieldTy, HeapWord, Loc, StructDef, Ty};
use super::{CompileOptions, Compiled, LangError};
use crate::asm::Asm;

fn err(msg: String) -> LangError {
    LangError { msg }
}

/// Lie le runtime depuis `obj` ; le pilote `driver` est `(nom, texte)`, où le texte est un appel sans
/// argument d'une fonction de l'objet (`(st-cli-main!)`).
pub fn link(obj: &BootObject, driver: &(&str, &str), opts: &CompileOptions) -> Result<Compiled, LangError> {
    let entry = driver
        .1
        .trim()
        .strip_prefix('(')
        .and_then(|s| s.strip_suffix(')'))
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.contains(char::is_whitespace))
        .ok_or_else(|| err(format!("{}: the driver must call one function without arguments", driver.0)))?;
    let forms = obj.runtime_forms();
    let nfiles = 2u32;

    // globales : celles de l'en-tête, puis celles des modules
    let mut globals: HashMap<&str, u64> = HashMap::new();
    let mut global_names: Vec<&str> = Vec::new();
    for (g, _) in &obj.runtime_globals {
        if globals.insert(g, global_names.len() as u64).is_some() {
            return Err(err(format!("boot object: global `{g}` defined twice")));
        }
        global_names.push(g);
    }
    for m in &obj.modules {
        for (g, _) in &m.globals {
            if globals.insert(g, global_names.len() as u64).is_some() {
                return Err(err(format!("boot object: global `{g}` defined twice")));
            }
            global_names.push(g);
        }
    }

    // fonctions de l'objet, dans l'ordre
    let funcs: Vec<(usize, &bootobj::BootFunction)> = obj.functions().collect();
    let mut func_ix: HashMap<&str, usize> = HashMap::new();
    for (i, (_, f)) in funcs.iter().enumerate() {
        if func_ix.insert(&f.name, i).is_some() || globals.contains_key(f.name.as_str()) {
            return Err(err(format!("boot object: `{}` defined twice", f.name)));
        }
    }
    for i in &obj.inits {
        if !func_ix.contains_key(i.as_str()) {
            return Err(err(format!("boot object: unknown init function `{i}`")));
        }
    }
    let main_fn = *func_ix
        .get(entry)
        .ok_or_else(|| err(format!("{}: unknown function `{entry}`", driver.0)))?;
    if funcs[main_fn].1.nparams != 0 {
        return Err(err(format!("{}: `{entry}` takes arguments", driver.0)));
    }

    // chaînes, dans l'ordre de leur première apparition
    let mut strings: Vec<&str> = Vec::new();
    let mut string_ix: HashMap<&str, usize> = HashMap::new();
    for (_, f) in &funcs {
        for i in &f.code {
            if let SymInstr::PushStr(s) = i
                && !string_ix.contains_key(s.as_str())
            {
                string_ix.insert(s, strings.len());
                strings.push(s);
            }
        }
    }

    // disposition
    let too_big = || err("memory layout too large".into());
    let spare_base = (global_names.len() as u64).checked_mul(8).ok_or_else(too_big)?;
    let globals_end = spare_base
        .checked_add(opts.spare_globals.checked_mul(8).ok_or_else(too_big)?)
        .ok_or_else(too_big)?;
    let mut next = globals_end;
    let mut string_addrs = Vec::with_capacity(strings.len());
    for s in &strings {
        string_addrs.push(next);
        next = next
            .checked_add((s.len() as u64 + 1).div_ceil(8).checked_mul(8).ok_or_else(too_big)?)
            .ok_or_else(too_big)?;
    }
    let heap_base = next;
    let heap_end = heap_base
        .checked_add(opts.heap_cells.checked_mul(8).ok_or_else(too_big)?)
        .ok_or_else(too_big)?;
    let total = heap_end / 8;

    // niveau principal
    let mut asm = Asm::new();
    let mut nlabels = 0u64;
    let mut marks: Vec<(String, Loc)> = Vec::new();
    let mut mark = |asm: Asm, at: Loc, marks: &mut Vec<(String, Loc)>| {
        nlabels += 1;
        let l = format!("P{nlabels}");
        marks.push((l.clone(), at));
        asm.label(&l)
    };
    if total > 0 {
        asm = asm.alloc(total);
    }
    for (s, &addr) in strings.iter().zip(&string_addrs) {
        for (i, chunk) in s.as_bytes().chunks(8).enumerate() {
            let mut word = [0u8; 8];
            word[..chunk.len()].copy_from_slice(chunk);
            let word = u64::from_le_bytes(word);
            if word != 0 {
                asm = asm.push_u64(addr + 8 * i as u64).push_u64(word).store();
            }
        }
    }
    let fn_label = |i: usize| format!("fn_{i}");
    let set = |asm: Asm, cell: u64, v: i64| asm.push_u64(cell * 8).push(v).store().push(0).pop();
    for m in &obj.modules {
        for (g, v) in &m.globals {
            asm = set(asm, globals[g.as_str()], *v);
        }
    }
    // formes de l'en-tête (`BootObject::runtime_forms`) : une par ligne
    // (une structure ne produit ni code ni ligne)
    let mut line = obj.structs.len() as u32;
    for (g, v) in &obj.runtime_globals {
        line += 1;
        asm = set(mark(asm, Loc { file: 0, line }, &mut marks), globals[g.as_str()], *v);
    }
    for i in &obj.inits {
        line += 1;
        asm = mark(asm, Loc { file: 0, line }, &mut marks)
            .call(&fn_label(func_ix[i.as_str()]), 0)
            .pop();
    }
    asm = mark(asm, Loc { file: 1, line: 1 }, &mut marks)
        .call(&fn_label(main_fn), 0)
        .pop()
        .halt();

    // fonctions
    let module_file = |m: usize| nfiles + m as u32;
    for (ix, (m, f)) in funcs.iter().enumerate() {
        let file = module_file(*m);
        let e = |msg: String| err(format!("boot object, `{}`: {msg}", f.name));
        asm = asm.label(&fn_label(ix));
        let label = |l: i64| format!("pre{ix}_{l}");
        for i in &f.code {
            asm = match i {
                SymInstr::Op(op, a) => asm.emit(bootobj::instr_of(*op, *a).ok_or_else(|| e(format!("bad opcode {op}")))?),
                SymInstr::Label(l) => asm.label(&label(*l)),
                SymInstr::Line(n) => mark(asm, Loc { file, line: *n }, &mut marks),
                SymInstr::Jump(l) => asm.jump(&label(*l)),
                SymInstr::JumpIfTrue(l) => asm.jmp_if_true(&label(*l)),
                SymInstr::JumpIfFalse(l) => asm.jmp_if_false(&label(*l)),
                SymInstr::PushStr(s) => asm.push_u64(string_addrs[string_ix[s.as_str()]]),
                SymInstr::PushHeap(w) => asm.push_u64(match w {
                    HeapWord::Base => heap_base,
                    HeapWord::End => heap_end,
                    HeapWord::SpareBase => spare_base,
                    HeapWord::SpareEnd => globals_end,
                }),
                SymInstr::PushFn(n) => asm.push_label(&fn_label(
                    *func_ix.get(n.as_str()).ok_or_else(|| e(format!("unknown function `{n}`")))?,
                )),
                SymInstr::Call(n, nargs) => {
                    let j = *func_ix.get(n.as_str()).ok_or_else(|| e(format!("unknown function `{n}`")))?;
                    if funcs[j].1.nparams as u64 != *nargs {
                        return Err(e(format!("`{n}` takes {} arguments", funcs[j].1.nparams)));
                    }
                    asm.call(&fn_label(j), *nargs)
                }
                SymInstr::PushCell(n) | SymInstr::PushGlobal(n) => {
                    asm.push_u64(8 * *globals.get(n.as_str()).ok_or_else(|| e(format!("unknown global `{n}`")))?)
                }
            };
        }
    }
    let (code, labels) = asm.build_with_labels().map_err(|e| err(format!("internal error: {e}")))?;

    // métadonnées
    let mut lines: Vec<(u64, Loc)> = Vec::with_capacity(marks.len());
    for (label, at) in &marks {
        let ip = labels[label];
        match lines.last_mut() {
            Some(last) if last.0 == ip => last.1 = *at,
            _ => lines.push((ip, *at)),
        }
    }
    let mut symbols = vec![("main".to_string(), 0)];
    symbols.extend(funcs.iter().enumerate().map(|(i, (_, f))| (f.name.clone(), labels[&fn_label(i)])));
    let ends: Vec<u64> = symbols[1..]
        .iter()
        .map(|s| s.1)
        .chain(core::iter::once(code.len() as u64))
        .collect();
    let mut functions = vec![FunctionInfo {
        name: "main".into(),
        entry: 0,
        end: ends[0],
        params: Vec::new(),
        locals: Vec::new(),
        loc: Loc::default(),
        end_line: 0,
        inlined: Vec::new(),
        folded: Vec::new(),
    }];
    for (i, (m, f)) in funcs.iter().enumerate() {
        functions.push(FunctionInfo {
            name: f.name.clone(),
            entry: symbols[i + 1].1,
            end: ends[i + 1],
            params: f.params.clone(),
            locals: f.locals.clone(),
            loc: Loc {
                file: module_file(*m),
                line: f.line,
            },
            end_line: f.end_line,
            inlined: Vec::new(),
            folded: Vec::new(),
        });
    }
    let mut files = vec![
        SourceFile {
            name: "(objet)".into(),
            text: forms,
        },
        SourceFile {
            name: driver.0.into(),
            text: driver.1.into(),
        },
    ];
    files.extend(obj.modules.iter().map(|m| SourceFile {
        name: format!("boot/{}", m.name),
        text: m.source.clone(),
    }));
    let globals_info = global_names
        .iter()
        .enumerate()
        .map(|(i, n)| GlobalInfo {
            name: n.to_string(),
            addr: i as u64 * 8,
            hidden: false,
            folded: false,
        })
        .collect();
    let structs = obj
        .structs
        .iter()
        .enumerate()
        .map(|(k, (name, fields))| StructDef {
            name: name.clone(),
            fields: fields
                .iter()
                .enumerate()
                .map(|(i, f)| (f.clone(), 8 * i as u64, FieldTy::Prim(Ty::Word)))
                .collect(),
            size: 8 * fields.len() as u64,
            align: 8,
            loc: Loc {
                file: 0,
                line: k as u32 + 1,
            },
        })
        .collect();
    Ok(Compiled {
        code,
        memory_cells: total,
        symbols,
        debug: DebugInfo {
            files,
            functions,
            lines,
            globals: globals_info,
            structs,
        },
        spare_base,
        globals_end,
        heap_base,
        heap_end,
    })
}

/// Programme autonome (programmes de test de la VM, `tests/vm`, étape 10i-3a) : le texte de son
/// objet (`SysCompiler class >> programObjectOf:named:`), lié avec sa fonction d'entrée `main!`.
pub fn program(text: &str, opts: &CompileOptions) -> Result<Compiled, LangError> {
    let obj = BootObject::parse(text).map_err(err)?;
    link(&obj, &("(programme)", "(main!)"), opts)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Lier deux fois donne le même programme (code, disposition, symboles, métadonnées) : la clé du
    /// cache du runtime compilé de la CLI et les instantanés en dépendent.
    #[test]
    fn the_linker_is_deterministic() {
        let obj = bootobj::runtime_object();
        let opts = CompileOptions {
            spare_globals: 100,
            ..Default::default()
        };
        let driver = ("(pilote)", "(st-cli-main!)\n");
        let a = link(obj, &driver, &opts).unwrap();
        let b = link(obj, &driver, &opts).unwrap();
        assert!(a.code == b.code, "code");
        assert_eq!(
            (a.memory_cells, a.spare_base, a.globals_end, a.heap_base, a.heap_end),
            (b.memory_cells, b.spare_base, b.globals_end, b.heap_base, b.heap_end)
        );
        assert!(a.spare_base < a.globals_end && a.globals_end <= a.heap_base && a.heap_base < a.heap_end);
        assert_eq!(a.symbols, b.symbols);
        assert!(a.debug.encode() == b.debug.encode(), "métadonnées");
    }

    #[test]
    fn the_driver_calls_one_known_function() {
        let obj = bootobj::runtime_object();
        let opts = CompileOptions::default();
        for d in ["", "(st-cli-main! 1)", "(inconnue!)", "st-cli-main!"] {
            assert!(link(obj, &("(pilote)", d), &opts).is_err(), "{d}");
        }
    }
}
