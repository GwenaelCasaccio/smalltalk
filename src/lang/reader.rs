use super::lexer::{Tok, lex_at};
use super::{LangError, Span};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Kind {
    Int(i64),
    Char(i64),
    Str(String),
    Sym(String),
    List(Vec<Sexp>),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Sexp {
    pub kind: Kind,
    pub span: Span,
    /// Fin : la parenthèse fermante d'une liste, le début d'un atome.
    pub end: Span,
}

impl Sexp {
    pub fn sym(&self) -> Option<&str> {
        match &self.kind {
            Kind::Sym(s) => Some(s),
            _ => None,
        }
    }

    pub fn list(&self) -> Option<&[Sexp]> {
        match &self.kind {
            Kind::List(l) => Some(l),
            _ => None,
        }
    }
}

impl Kind {
    fn at(self, span: Span) -> Sexp {
        Sexp {
            kind: self,
            span,
            end: span,
        }
    }
}

/// Lit une suite de S-expressions de premier niveau (itératif : pas de limite de profondeur).
pub fn read(src: &str) -> Result<Vec<Sexp>, LangError> {
    read_in(src, 0)
}

/// Comme `read`, les positions portant le rang `file` de la source.
pub fn read_in(src: &str, file: u32) -> Result<Vec<Sexp>, LangError> {
    read_at(src, file, 1)
}

/// Comme `read_in`, le texte commençant à la ligne `first_line` de sa source (fonction relue
/// depuis sa source pour être recompilée).
pub fn read_at(src: &str, file: u32, first_line: usize) -> Result<Vec<Sexp>, LangError> {
    let mut top: Vec<Sexp> = Vec::new();
    let mut stack: Vec<(Vec<Sexp>, Span)> = Vec::new();

    for t in lex_at(src, file, first_line)? {
        let sexp = match t.tok {
            Tok::LParen => {
                stack.push((Vec::new(), t.span));
                continue;
            }
            Tok::RParen => {
                let (items, span) = stack.pop().ok_or_else(|| LangError::new("unexpected `)`", t.span))?;
                Sexp {
                    kind: Kind::List(items),
                    span,
                    end: t.span,
                }
            }
            Tok::Int(n) => Kind::Int(n).at(t.span),
            Tok::Char(n) => Kind::Char(n).at(t.span),
            Tok::Str(s) => Kind::Str(s).at(t.span),
            Tok::Sym(s) => Kind::Sym(s).at(t.span),
        };
        match stack.last_mut() {
            Some((items, _)) => items.push(sexp),
            None => top.push(sexp),
        }
    }
    if let Some((_, span)) = stack.pop() {
        return Err(LangError::new("unclosed `(`", span));
    }
    Ok(top)
}

/// Écriture canonique des S-expressions (oracle du reader écrit en Lisp, `lc/`) : une forme de
/// premier niveau par ligne ; `i`/`c` entier/caractère, `s` chaîne (longueur en octets puis
/// octets), `y` symbole (idem), `(` liste puis ses éléments et `)` avec la position de sa
/// parenthèse fermante ; chaque élément précédé de `ligne:colonne:`.
pub fn dump(forms: &[Sexp]) -> String {
    fn one(s: &Sexp, out: &mut String) {
        let at = format!("{}:{}:", s.span.line, s.span.col);
        match &s.kind {
            Kind::Int(n) => out.push_str(&format!("i{at}{n}")),
            Kind::Char(n) => out.push_str(&format!("c{at}{n}")),
            Kind::Str(t) => out.push_str(&format!("s{at}{}:{t}", t.len())),
            Kind::Sym(t) => out.push_str(&format!("y{at}{}:{t}", t.len())),
            Kind::List(items) => {
                out.push_str(&format!("({at}"));
                for x in items {
                    out.push(' ');
                    one(x, out);
                }
                out.push_str(&format!(" ){}:{}:", s.end.line, s.end.col));
            }
        }
    }
    let mut out = String::new();
    for f in forms {
        one(f, &mut out);
        out.push('\n');
    }
    out
}

/// Comme `dump` pour un texte entier ; une erreur : `error ligne:colonne: message`.
pub fn dump_source(src: &str) -> String {
    match read(src) {
        Ok(forms) => dump(&forms),
        Err(e) => format!("error {e}\n"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn show(s: &Sexp) -> String {
        match &s.kind {
            Kind::Int(n) => n.to_string(),
            Kind::Char(n) => format!("#{n}"),
            Kind::Str(t) => format!("{t:?}"),
            Kind::Sym(t) => t.clone(),
            Kind::List(l) => format!("({})", l.iter().map(show).collect::<Vec<_>>().join(" ")),
        }
    }

    fn shown(src: &str) -> Vec<String> {
        read(src).unwrap().iter().map(show).collect()
    }

    #[test]
    fn atoms_and_lists() {
        assert_eq!(shown("1 foo \"s\" #\\a"), ["1", "foo", "\"s\"", "#97"]);
        assert_eq!(shown("(+ 1 (* 2 3))"), ["(+ 1 (* 2 3))"]);
        assert_eq!(shown("() (())"), ["()", "(())"]);
    }

    #[test]
    fn several_toplevel_forms() {
        assert_eq!(shown("(a) (b)\n(c)"), ["(a)", "(b)", "(c)"]);
    }

    #[test]
    fn spans_point_to_opening_paren() {
        let r = read("  (a (b))").unwrap();
        assert_eq!(r[0].span, Span { line: 1, col: 3, file: 0 });
        let inner = &r[0].list().unwrap()[1];
        assert_eq!(inner.span, Span { line: 1, col: 6, file: 0 });
    }

    #[test]
    fn unbalanced_parens() {
        assert_eq!(read("(a").unwrap_err().to_string(), "1:1: unclosed `(`");
        assert_eq!(read("(a (b)").unwrap_err().to_string(), "1:1: unclosed `(`");
        assert_eq!(read("a)").unwrap_err().to_string(), "1:2: unexpected `)`");
    }

    #[test]
    fn lexer_errors_propagate() {
        assert!(read("(\"x").is_err());
    }

    #[test]
    fn deep_nesting_does_not_overflow_the_stack() {
        let n = 100_000;
        let src = format!("{}{}", "(".repeat(n), ")".repeat(n));
        let r = read(&src).unwrap();
        assert_eq!(r.len(), 1);
        // le Drop récursif d'un arbre aussi profond déborderait de la pile de test
        std::mem::forget(r);
    }

    #[test]
    fn empty() {
        assert!(read("").unwrap().is_empty());
        assert!(read("; rien\n").unwrap().is_empty());
    }
}
