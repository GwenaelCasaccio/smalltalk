//! Vérifications statiques d'un programme Lisp, sans effet sur le code produit (`lisp --lint`).
//! Avertissements de l'analyse (`analyze`) : local jamais lu (un nom qui commence par `_` est
//! exempté), local qui en masque un autre de la même fonction, code après un `return` ou un
//! `trap` dans une suite, condition qui vaut toujours 0 (`set!`, `store`, `while`…).
//! Seul le compilateur Rust vérifie : les deux compilateurs produisent le même code, les
//! avertissements n'en font pas partie.

use std::fmt;

mod safepoints;
pub use safepoints::GcFacts;

use super::{CompileOptions, LangError, Span, analyze, read_sources, source_name};

/// Un avertissement : source, ligne, colonne, message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Warning {
    pub file: String,
    pub line: usize,
    pub col: usize,
    pub msg: String,
}

impl fmt::Display for Warning {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self.col {
            0 => write!(f, "{}:{}: warning: {}", self.file, self.line, self.msg),
            c => write!(f, "{}:{}:{c}: warning: {}", self.file, self.line, self.msg),
        }
    }
}

/// Avertissements du programme formé du prélude (selon `opts`) et des sources, dans l'ordre des
/// sources puis des positions ; une erreur de compilation est rendue telle quelle.
/// Faits de l'analyse des points sûrs (`safepoints::GcFacts`) pour ces sources.
pub fn gc_facts_named(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<safepoints::GcFacts, LangError> {
    let (forms, _) = read_sources(srcs, opts)?;
    let program = analyze::analyze(&forms)?;
    Ok(safepoints::facts(&program))
}

pub fn lint_named(srcs: &[(&str, &str)], opts: &CompileOptions) -> Result<Vec<Warning>, LangError> {
    let (forms, _) = read_sources(srcs, opts)?;
    let program = analyze::analyze(&forms)?;
    let mut out: Vec<(Span, Warning)> = program
        .warnings
        .iter()
        .chain(&safepoints::check(&program))
        .map(|w| {
            let s = w.span.unwrap_or(Span { line: 0, col: 0, file: 0 });
            let warning = Warning {
                file: source_name(srcs, opts, s.file).to_string(),
                line: s.line,
                col: s.col,
                msg: w.msg.clone(),
            };
            (s, warning)
        })
        .collect();
    out.sort_by_key(|(s, _)| (s.file, s.line, s.col));
    out.dedup_by(|a, b| a.1 == b.1);
    Ok(out.into_iter().map(|(_, w)| w).collect())
}
