use std::fmt;

pub mod analyze;
pub mod ast;
pub mod codegen;
pub mod lexer;
pub mod reader;

use crate::{Instr, Vm, VmError};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Span {
    pub line: usize,
    pub col: usize,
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

#[derive(Debug, Clone)]
pub struct CompileOptions {
    /// Taille du tas en cellules.
    pub heap_cells: u64,
    /// Inclut la bibliothèque standard (`malloc`, `strlen`, `cons`…).
    pub prelude: bool,
}

impl Default for CompileOptions {
    fn default() -> Self {
        CompileOptions {
            heap_cells: 1 << 16,
            prelude: true,
        }
    }
}

#[derive(Debug, Clone)]
pub struct Compiled {
    pub code: Vec<Instr>,
    /// Cellules réservées au démarrage (globales + chaînes + tas) ; la pile vient en plus.
    pub memory_cells: u64,
}

impl Compiled {
    /// Crée une VM dont la mémoire laisse `stack_cells` cellules de pile.
    pub fn vm(&self, stack_cells: usize) -> Result<Vm, VmError> {
        Vm::with_memory(self.code.clone(), self.memory_cells as usize + stack_cells)
    }
}

pub fn compile(src: &str) -> Result<Compiled, LangError> {
    compile_with(src, &CompileOptions::default())
}

pub fn compile_with(src: &str, opts: &CompileOptions) -> Result<Compiled, LangError> {
    let mut forms = Vec::new();
    if opts.prelude {
        forms.extend(reader::read(STDLIB).expect("stdlib must parse"));
    }
    forms.extend(reader::read(src)?);
    let program = analyze::analyze(&forms)?;
    let too_big = || LangError {
        msg: "memory layout too large".into(),
        span: None,
    };
    let layout = codegen::Layout::new(&program, opts.heap_cells).ok_or_else(too_big)?;
    let code = codegen::generate(&program, &layout).map_err(|e| LangError {
        msg: format!("internal error: {e}"),
        span: None,
    })?;
    Ok(Compiled {
        code,
        memory_cells: layout.total(),
    })
}
