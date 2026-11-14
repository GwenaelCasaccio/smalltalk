use super::{LangError, Span};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Tok {
    LParen,
    RParen,
    Int(i64),
    Char(i64),
    Str(String),
    Sym(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Token {
    pub tok: Tok,
    pub span: Span,
}

struct Lexer {
    chars: Vec<char>,
    pos: usize,
    line: usize,
    col: usize,
    file: u32,
}

impl Lexer {
    fn span(&self) -> Span {
        Span {
            line: self.line,
            col: self.col,
            file: self.file,
        }
    }

    fn peek(&self) -> Option<char> {
        self.chars.get(self.pos).copied()
    }

    fn bump(&mut self) -> Option<char> {
        let c = self.peek()?;
        self.pos += 1;
        if c == '\n' {
            self.line += 1;
            self.col = 1;
        } else {
            self.col += 1;
        }
        Some(c)
    }

    fn string(&mut self, start: Span) -> Result<Tok, LangError> {
        let mut s = String::new();
        loop {
            match self.bump() {
                None => return Err(LangError::new("unterminated string", start)),
                Some('"') => return Ok(Tok::Str(s)),
                Some('\\') => {
                    let at = self.span();
                    match self.bump() {
                        Some('n') => s.push('\n'),
                        Some('t') => s.push('\t'),
                        Some('r') => s.push('\r'),
                        Some('0') => s.push('\0'),
                        Some('\\') => s.push('\\'),
                        Some('"') => s.push('"'),
                        Some(c) => {
                            return Err(LangError::new(format!("unknown escape `\\{c}`"), at));
                        }
                        None => return Err(LangError::new("unterminated string", start)),
                    }
                }
                Some(c) => s.push(c),
            }
        }
    }

    /// Après `#` : attend `\` puis un caractère ou un nom (`newline`, `space`, ...).
    fn character(&mut self, start: Span) -> Result<Tok, LangError> {
        if self.bump() != Some('\\') {
            return Err(LangError::new("expected `\\` after `#`", start));
        }
        let first = self.bump().ok_or_else(|| LangError::new("unterminated character literal", start))?;
        if !first.is_alphabetic() {
            return Ok(Tok::Char(first as i64));
        }
        let mut name = String::from(first);
        while let Some(c) = self.peek().filter(|c| c.is_alphanumeric()) {
            name.push(c);
            self.bump();
        }
        if name.chars().count() == 1 {
            return Ok(Tok::Char(first as i64));
        }
        let code = match name.as_str() {
            "newline" => 10,
            "space" => 32,
            "tab" => 9,
            "nul" => 0,
            "return" => 13,
            _ => {
                return Err(LangError::new(format!("unknown character name `{name}`"), start));
            }
        };
        Ok(Tok::Char(code))
    }

    fn atom(&mut self, start: Span) -> Result<Tok, LangError> {
        let mut s = String::new();
        while let Some(c) = self.peek() {
            if c.is_whitespace() || matches!(c, '(' | ')' | '"' | ';') {
                break;
            }
            s.push(c);
            self.bump();
        }
        match parse_int(&s) {
            Some(Ok(n)) => Ok(Tok::Int(n)),
            Some(Err(())) => Err(LangError::new(format!("integer `{s}` out of range"), start)),
            None => Ok(Tok::Sym(s)),
        }
    }
}

/// `None` si ce n'est pas un entier, `Some(Err)` s'il est hors de l'intervalle i64.
fn parse_int(s: &str) -> Option<Result<i64, ()>> {
    let (neg, body) = match s.strip_prefix('-') {
        Some(rest) => (true, rest),
        None => (false, s.strip_prefix('+').unwrap_or(s)),
    };
    let (radix, digits) = match body.strip_prefix("0x") {
        Some(rest) => (16, rest),
        None => (10, body),
    };
    if digits.is_empty() || !digits.chars().all(|c| c.is_digit(radix)) {
        return None;
    }
    let signed = if neg { format!("-{digits}") } else { digits.to_string() };
    Some(i64::from_str_radix(&signed, radix).map_err(|_| ()))
}

pub fn lex(src: &str) -> Result<Vec<Token>, LangError> {
    lex_in(src, 0)
}

/// Comme `lex`, les positions portant le rang `file` de la source.
pub fn lex_in(src: &str, file: u32) -> Result<Vec<Token>, LangError> {
    lex_at(src, file, 1)
}

/// Comme `lex_in`, le texte commençant à la ligne `first_line` de sa source.
pub fn lex_at(src: &str, file: u32, first_line: usize) -> Result<Vec<Token>, LangError> {
    let mut lx = Lexer {
        chars: src.chars().collect(),
        pos: 0,
        line: first_line,
        col: 1,
        file,
    };
    let mut out = Vec::new();
    while let Some(c) = lx.peek() {
        let span = lx.span();
        let tok = match c {
            _ if c.is_whitespace() => {
                lx.bump();
                continue;
            }
            ';' => {
                while lx.peek().is_some_and(|c| c != '\n') {
                    lx.bump();
                }
                continue;
            }
            '(' => {
                lx.bump();
                Tok::LParen
            }
            ')' => {
                lx.bump();
                Tok::RParen
            }
            '"' => {
                lx.bump();
                lx.string(span)?
            }
            '#' => {
                lx.bump();
                lx.character(span)?
            }
            _ => lx.atom(span)?,
        };
        out.push(Token { tok, span });
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn toks(src: &str) -> Vec<Tok> {
        lex(src).unwrap().into_iter().map(|t| t.tok).collect()
    }

    fn err(src: &str) -> String {
        lex(src).unwrap_err().to_string()
    }

    #[test]
    fn parens_and_symbols() {
        assert_eq!(
            toks("(foo bar)"),
            vec![Tok::LParen, Tok::Sym("foo".into()), Tok::Sym("bar".into()), Tok::RParen]
        );
    }

    #[test]
    fn integers() {
        assert_eq!(
            toks("0 42 -7 +3 0x1F -0x10"),
            vec![Tok::Int(0), Tok::Int(42), Tok::Int(-7), Tok::Int(3), Tok::Int(31), Tok::Int(-16)]
        );
        assert_eq!(toks("9223372036854775807"), vec![Tok::Int(i64::MAX)]);
        assert_eq!(toks("-9223372036854775808"), vec![Tok::Int(i64::MIN)]);
    }

    #[test]
    fn operator_like_symbols_are_not_integers() {
        assert_eq!(
            toks("+ - 1+ -x 0x set-x! <= >>>"),
            ["+", "-", "1+", "-x", "0x", "set-x!", "<=", ">>>"]
                .map(|s| Tok::Sym(s.into()))
                .to_vec()
        );
    }

    #[test]
    fn integer_out_of_range() {
        assert!(err("9223372036854775808").contains("out of range"));
        assert!(err("0xFFFFFFFFFFFFFFFFF").contains("out of range"));
    }

    #[test]
    fn strings_and_escapes() {
        assert_eq!(toks(r#""a\nb\t\"\\\0""#), vec![Tok::Str("a\nb\t\"\\\0".into())]);
        assert_eq!(toks(r#""""#), vec![Tok::Str(String::new())]);
        assert_eq!(toks("\"é(;)\""), vec![Tok::Str("é(;)".into())]);
    }

    #[test]
    fn string_errors() {
        assert_eq!(err("\"abc"), "1:1: unterminated string");
        assert_eq!(err(r#""a\q""#), "1:4: unknown escape `\\q`");
    }

    #[test]
    fn characters() {
        assert_eq!(
            toks(r"#\a #\Z #\( #\1 #\newline #\space #\tab #\nul #\é"),
            [97, 90, 40, 49, 10, 32, 9, 0, 233].map(Tok::Char).to_vec()
        );
        assert_eq!(toks(r"(#\a)"), vec![Tok::LParen, Tok::Char(97), Tok::RParen]);
    }

    #[test]
    fn character_errors() {
        assert!(err(r"#\foo").contains("unknown character name `foo`"));
        assert!(err("#x").contains("expected `\\`"));
        assert!(err("#\\").contains("unterminated"));
    }

    #[test]
    fn comments_are_skipped() {
        assert_eq!(toks("1 ; commentaire (\n2;3\n"), vec![Tok::Int(1), Tok::Int(2)]);
    }

    #[test]
    fn positions() {
        let t = lex("(a\n  bc)").unwrap();
        assert_eq!(t[0].span, Span { line: 1, col: 1, file: 0 });
        assert_eq!(t[1].span, Span { line: 1, col: 2, file: 0 });
        assert_eq!(t[2].span, Span { line: 2, col: 3, file: 0 });
        assert_eq!(t[3].span, Span { line: 2, col: 5, file: 0 });
    }

    #[test]
    fn empty_input() {
        assert_eq!(toks(""), vec![]);
        assert_eq!(toks("  \n ; rien"), vec![]);
    }
}
