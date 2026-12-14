//! Écriture canonique d'un programme analysé (oracle de l'analyseur écrit en Lisp, `lc/`) :
//! chaînes, globales, structures, fonctions (métadonnées et corps), niveau principal. Une
//! expression s'écrit en notation préfixée, `(at fichier:ligne e)` pour les positions.

use super::ast::*;
use super::reader;
use super::{CompileOptions, LangError};

fn bytes(out: &mut String, s: &str) {
    out.push_str(&format!("{}:{s}", s.len()));
}

fn ty(t: Ty) -> &'static str {
    match t {
        Ty::I8 => "I8",
        Ty::U8 => "U8",
        Ty::I16 => "I16",
        Ty::U16 => "U16",
        Ty::I32 => "I32",
        Ty::U32 => "U32",
        Ty::Word => "Word",
    }
}

fn var(v: VarRef) -> String {
    match v {
        VarRef::Local(k) => format!("l{k}"),
        VarRef::Global(c) => format!("g{c}"),
    }
}

pub fn expr(e: &Expr, out: &mut String) {
    use Expr::*;
    let list = |name: &str, xs: &[Expr], out: &mut String| {
        out.push('(');
        out.push_str(name);
        for x in xs {
            out.push(' ');
            expr(x, out);
        }
        out.push(')');
    };
    match e {
        At(l, x) => {
            out.push_str(&format!("(at {}:{} ", l.file, l.line));
            expr(x, out);
            out.push(')');
        }
        Int(n) => out.push_str(&n.to_string()),
        Str(i) => out.push_str(&format!("s{i}")),
        HeapBase => out.push_str("heap-base"),
        GlobalsEnd => out.push_str("globals-end"),
        SpareBase => out.push_str("spare-base"),
        SpareEnd => out.push_str("spare-end"),
        HeapEnd => out.push_str("heap-end"),
        Var(v) => out.push_str(&var(*v)),
        FuncAddr(i) => out.push_str(&format!("f{i}")),
        Set(v, x) => {
            out.push_str(&format!("(set {} ", var(*v)));
            expr(x, out);
            out.push(')');
        }
        If(c, t, f) => {
            out.push_str("(if ");
            expr(c, out);
            out.push(' ');
            expr(t, out);
            match f {
                Some(f) => {
                    out.push(' ');
                    expr(f, out);
                }
                None => out.push_str(" -"),
            }
            out.push(')');
        }
        While(c, body) => {
            out.push_str("(while ");
            expr(c, out);
            for x in body {
                out.push(' ');
                expr(x, out);
            }
            out.push(')');
        }
        Case(x, slots, arms, d) => {
            out.push_str("(case ");
            expr(x, out);
            out.push_str(" (slots");
            for v in slots {
                out.push_str(&format!(" {v}"));
            }
            out.push(')');
            for a in arms {
                out.push(' ');
                expr(a, out);
            }
            match d {
                Some(d) => {
                    out.push(' ');
                    expr(d, out);
                }
                None => out.push_str(" -"),
            }
            out.push(')');
        }
        Begin(xs) => list("begin", xs, out),
        And(xs) => list("and", xs, out),
        Or(xs) => list("or", xs, out),
        Not(x) => list("not", std::slice::from_ref(x), out),
        Neg(x) => list("neg", std::slice::from_ref(x), out),
        Bin(op, a, b) => {
            out.push_str(&format!("({op:?} "));
            expr(a, out);
            out.push(' ');
            expr(b, out);
            out.push(')');
        }
        OvfOr(op, a, b, alt) => {
            out.push_str(&format!("(ovf {op:?} "));
            expr(a, out);
            out.push(' ');
            expr(b, out);
            out.push(' ');
            expr(alt, out);
            out.push(')');
        }
        Load(t, a) => {
            out.push_str(&format!("(load {} ", ty(*t)));
            expr(a, out);
            out.push(')');
        }
        Store(t, a, v) => {
            out.push_str(&format!("(store {} ", ty(*t)));
            expr(a, out);
            out.push(' ');
            expr(v, out);
            out.push(')');
        }
        Print(x) => list("print", std::slice::from_ref(x), out),
        Trap(n) => out.push_str(&format!("(trap {n})")),
        PutChar(x) => list("putchar", std::slice::from_ref(x), out),
        ReadKey => out.push_str("readkey"),
        FramePointer => out.push_str("frame-pointer"),
        Flush => out.push_str("flush"),
        TermSize => out.push_str("termsize"),
        Sti => out.push_str("sti"),
        Cli => out.push_str("cli"),
        Raise(x) => list("raise", std::slice::from_ref(x), out),
        SetIrqKey(x) => list("set-irq-key", std::slice::from_ref(x), out),
        SetQuantum(x) => list("set-quantum", std::slice::from_ref(x), out),
        Clock => out.push_str("clock"),
        Idle(x) => list("idle", std::slice::from_ref(x), out),
        IdleQuiet(x) => list("idle-quiet", std::slice::from_ref(x), out),
        InputReady => out.push_str("input-ready"),
        SetHandler(a, b) => {
            out.push_str("(set-handler ");
            expr(a, out);
            out.push(' ');
            expr(b, out);
            out.push(')');
        }
        Sys(xs) => list("sys", xs, out),
        Mem(op, xs) => list(&format!("mem {op:?}"), xs, out),
        Call(i, xs) => list(&format!("call f{i}"), xs, out),
        CallIndirect(f, xs) => {
            out.push_str("(call-indirect ");
            expr(f, out);
            for x in xs {
                out.push(' ');
                expr(x, out);
            }
            out.push(')');
        }
        Return(x) => match x {
            Some(x) => list("return", std::slice::from_ref(x), out),
            None => out.push_str("(return)"),
        },
    }
}

fn names(out: &mut String, label: &str, xs: &[String]) {
    out.push_str(&format!("  {label} {}", xs.len()));
    for x in xs {
        out.push(' ');
        bytes(out, x);
    }
    out.push('\n');
}

fn nums<T: std::fmt::Display>(out: &mut String, label: &str, xs: &[T]) {
    out.push_str(&format!("  {label} {}", xs.len()));
    for x in xs {
        out.push_str(&format!(" {x}"));
    }
    out.push('\n');
}

pub fn program(p: &Program) -> String {
    let mut out = String::new();
    out.push_str(&format!("strings {}\n", p.strings.len()));
    for s in &p.strings {
        out.push_str("  ");
        bytes(&mut out, s);
        out.push('\n');
    }
    out.push_str(&format!("globals {} base {}\n", p.globals, p.global_base));
    for (i, g) in p.global_names.iter().enumerate() {
        out.push_str(&format!("  g{} {} ", p.global_base + i as u64, g.hidden as u8));
        bytes(&mut out, &g.name);
        out.push('\n');
    }
    out.push_str(&format!("structs {}\n", p.structs.len()));
    for s in &p.structs {
        out.push_str(&format!(
            "  struct {} {} {} {}:{}\n",
            s.name, s.size, s.align, s.loc.file, s.loc.line
        ));
        for (n, off, t) in &s.fields {
            let t = match t {
                FieldTy::Prim(t) => ty(*t).to_string(),
                FieldTy::Struct(n) => format!("struct:{n}"),
            };
            out.push_str(&format!("    {n} {off} {t}\n"));
        }
    }
    out.push_str(&format!("functions {}\n", p.functions.len()));
    for (i, f) in p.functions.iter().enumerate() {
        out.push_str(&format!(
            "fn f{i} {} {} {} {}:{} {} {}\n",
            f.name,
            f.nparams,
            f.nlocals,
            f.loc.file,
            f.loc.line,
            f.end_line,
            f.ext.map_or("-".to_string(), |e| e.to_string())
        ));
        names(&mut out, "params", &f.params);
        names(&mut out, "locals", &f.local_names);
        nums(&mut out, "inlined", &f.inlined);
        nums(&mut out, "folded", &f.folded);
        for e in &f.body {
            out.push_str("  ");
            expr(e, &mut out);
            out.push('\n');
        }
    }
    nums(&mut out, "main-folded", &p.main_folded);
    out.push_str(&format!("main {}\n", p.main.len()));
    for e in &p.main {
        out.push_str("  ");
        expr(e, &mut out);
        out.push('\n');
    }
    out
}

/// Erreur : `error fichier:ligne:colonne: message` (`-` sans position).
pub fn error(e: &LangError) -> String {
    match e.span {
        Some(s) => format!("error {}:{}:{}: {}\n", s.file, s.line, s.col, e.msg),
        None => format!("error -: {}\n", e.msg),
    }
}

/// Lecture et analyse de sources (prélude compris si `opts.prelude`), écriture canonique ;
/// `optimize` : après l'optimiseur.
pub fn analyze_sources(srcs: &[(&str, &str)], opts: &CompileOptions, optimize: bool) -> String {
    let mut forms = Vec::new();
    let mut all: Vec<(&str, &str)> = Vec::new();
    if opts.prelude {
        all.extend(super::prelude_sources());
    }
    all.extend(srcs.iter().copied());
    for (k, (_, src)) in all.iter().enumerate() {
        match reader::read_in(src, k as u32) {
            Ok(f) => forms.extend(f),
            Err(e) => return error(&e),
        }
    }
    match super::analyze::analyze(&forms) {
        Ok(mut p) => {
            if optimize {
                super::opt::optimize(&mut p);
            }
            program(&p)
        }
        Err(e) => error(&e),
    }
}
