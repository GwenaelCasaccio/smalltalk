//! Macros par motifs : `(define-syntax (nom motif…) modèle)`, au niveau principal, en début de
//! ligne. Un motif est fait de noms (une expression chacun), de listes (motifs imbriqués) et, en
//! dernier d'une liste, de `nom ...` (zéro ou plus d'expressions). Le modèle est recopié, chaque nom
//! du motif remplacé par ce qu'il a reçu (`nom ...` : les expressions à la suite) ; le reste du
//! modèle prend la position de l'appel (piles d'appels, lignes). Pas d'hygiène : un nom introduit par
//! le modèle peut en masquer un de l'appelant. Le résultat est développé à son tour (profondeur
//! bornée). Les unités compilées ensuite retrouvent les macros dans les sources du programme
//! (`definitions_in`). Même comportement, mêmes erreurs, dans le compilateur Lisp (`lc/20-analyze.lisp`).

use std::collections::HashMap;

use super::reader::{Kind, Sexp, read_at};
use super::{LangError, Span};

const ELLIPSIS: &str = "...";
/// Profondeur maximale d'un développement (macro qui se développe en elle-même).
pub const MAX_DEPTH: usize = 64;

#[derive(Debug, Clone)]
pub struct Macro {
    pub name: String,
    pattern: Vec<Sexp>,
    template: Sexp,
}

enum Bound {
    One(Sexp),
    Many(Vec<Sexp>),
}

fn is_sym(s: &Sexp, name: &str) -> bool {
    s.sym() == Some(name)
}

/// Variables d'un motif (nom → suivi de `...`), dans l'ordre ; erreurs de forme.
fn pattern_vars(pat: &[Sexp], vars: &mut Vec<(String, bool)>) -> Result<(), LangError> {
    for (i, p) in pat.iter().enumerate() {
        match &p.kind {
            Kind::Sym(s) if s == ELLIPSIS => {
                let after_name = i > 0 && pat[i - 1].sym().is_some_and(|x| x != ELLIPSIS);
                if !after_name || i + 1 != pat.len() {
                    return Err(LangError::new("misplaced `...` in macro pattern", p.span));
                }
                vars.last_mut().unwrap().1 = true;
            }
            Kind::Sym(s) => {
                if vars.iter().any(|(v, _)| v == s) {
                    return Err(LangError::new(format!("duplicate pattern variable `{s}`"), p.span));
                }
                vars.push((s.clone(), false));
            }
            Kind::List(items) => pattern_vars(items, vars)?,
            _ => return Err(LangError::new("macro patterns contain only names and lists", p.span)),
        }
    }
    Ok(())
}

/// `nom ...` seulement pour une variable répétée, toujours ainsi.
fn check_template(t: &Sexp, vars: &[(String, bool)]) -> Result<(), LangError> {
    let Some(items) = t.list() else {
        if let Some(s) = t.sym() {
            if s == ELLIPSIS {
                return Err(LangError::new("misplaced `...` in macro template", t.span));
            }
            if vars.iter().any(|(v, many)| v == s && *many) {
                return Err(LangError::new(format!("`{s}` must be followed by `...`"), t.span));
            }
        }
        return Ok(());
    };
    let mut i = 0;
    while i < items.len() {
        let x = &items[i];
        let many = x.sym().is_some_and(|s| vars.iter().any(|(v, m)| v == s && *m));
        if many && items.get(i + 1).is_some_and(|n| is_sym(n, ELLIPSIS)) {
            i += 2;
            continue;
        }
        check_template(x, vars)?;
        i += 1;
    }
    Ok(())
}

/// `(define-syntax (nom motif…) modèle)` → macro.
pub fn parse(form: &Sexp) -> Result<Macro, LangError> {
    let l = form.list().unwrap();
    let shape = || LangError::new("`define-syntax` expects (name pattern...) and a template", form.span);
    if l.len() != 3 {
        return Err(shape());
    }
    let sig = l[1].list().filter(|s| !s.is_empty()).ok_or_else(shape)?;
    let name = sig[0].sym().ok_or_else(shape)?;
    if form.span.col != 1 {
        return Err(LangError::new("`define-syntax` must start a line", form.span));
    }
    let mut vars = Vec::new();
    pattern_vars(&sig[1..], &mut vars)?;
    check_template(&l[2], &vars)?;
    Ok(Macro {
        name: name.to_string(),
        pattern: sig[1..].to_vec(),
        template: l[2].clone(),
    })
}

fn bind(pat: &[Sexp], args: &[Sexp], b: &mut HashMap<String, Bound>) -> bool {
    for (i, p) in pat.iter().enumerate() {
        if pat.get(i + 1).is_some_and(|n| is_sym(n, ELLIPSIS)) {
            b.insert(p.sym().unwrap().to_string(), Bound::Many(args.get(i..).unwrap_or(&[]).to_vec()));
            return args.len() >= i;
        }
        let Some(a) = args.get(i) else {
            return false;
        };
        match &p.kind {
            Kind::Sym(s) => {
                b.insert(s.clone(), Bound::One(a.clone()));
            }
            Kind::List(sub) => match a.list() {
                Some(xs) if bind(sub, xs, b) => {}
                _ => return false,
            },
            _ => return false,
        }
    }
    args.len() == pat.len()
}

fn subst(t: &Sexp, b: &HashMap<String, Bound>, at: Span) -> Sexp {
    match &t.kind {
        Kind::Sym(s) => match b.get(s) {
            Some(Bound::One(x)) => x.clone(),
            _ => Sexp {
                kind: t.kind.clone(),
                span: at,
                end: at,
            },
        },
        Kind::List(items) => {
            let mut out = Vec::new();
            let mut i = 0;
            while i < items.len() {
                if let Some(Bound::Many(xs)) = items[i].sym().and_then(|s| b.get(s))
                    && items.get(i + 1).is_some_and(|n| is_sym(n, ELLIPSIS))
                {
                    out.extend(xs.iter().cloned());
                    i += 2;
                    continue;
                }
                out.push(subst(&items[i], b, at));
                i += 1;
            }
            Sexp {
                kind: Kind::List(out),
                span: at,
                end: at,
            }
        }
        _ => Sexp {
            kind: t.kind.clone(),
            span: at,
            end: at,
        },
    }
}

/// Développement de l'appel `(nom arguments…)` (position `span`).
pub fn expand(m: &Macro, args: &[Sexp], span: Span) -> Result<Sexp, LangError> {
    let mut b = HashMap::new();
    if !bind(&m.pattern, args, &mut b) {
        return Err(LangError::new(format!("`{}` does not match its pattern", m.name), span));
    }
    Ok(subst(&m.template, &b, span))
}

/// Fin (exclue, en octets) de la forme qui commence à `start` (parenthèse ouvrante) : chaînes,
/// commentaires et caractères (`#\(`) sautés.
fn form_end(t: &[u8], start: usize) -> Option<usize> {
    let mut depth = 0usize;
    let mut i = start;
    while i < t.len() {
        match t[i] {
            b'(' => depth += 1,
            b')' => {
                depth -= 1;
                if depth == 0 {
                    return Some(i + 1);
                }
            }
            b'"' => {
                i += 1;
                while i < t.len() && t[i] != b'"' {
                    if t[i] == b'\\' {
                        i += 1;
                    }
                    i += 1;
                }
            }
            b';' => {
                while i < t.len() && t[i] != b'\n' {
                    i += 1;
                }
            }
            b'#' if t.get(i + 1) == Some(&b'\\') => i += 2,
            _ => {}
        }
        i += 1;
    }
    None
}

/// Formes `define-syntax` d'un texte (rang de source `file`) : celles qui commencent une ligne, lues
/// à leur position ; une forme illisible est ignorée.
pub fn definitions_in(text: &str, file: u32) -> Vec<Sexp> {
    const HEAD: &[u8] = b"(define-syntax";
    let t = text.as_bytes();
    let mut out = Vec::new();
    let mut line = 1;
    let mut at = 0;
    while at < t.len() {
        if t[at..].starts_with(HEAD)
            && t.get(at + HEAD.len()).is_some_and(|c| c.is_ascii_whitespace())
            && let Some(end) = form_end(t, at)
            && let Ok(mut forms) = read_at(&text[at..end], file, line)
            && forms.len() == 1
        {
            out.push(forms.pop().unwrap());
        }
        // ligne suivante
        while at < t.len() && t[at] != b'\n' {
            at += 1;
        }
        at += 1;
        line += 1;
    }
    out
}
