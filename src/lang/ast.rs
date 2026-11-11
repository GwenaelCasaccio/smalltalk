/// Variable résolue : slot de cadre (`fp + k`, k < 0 pour les paramètres) ou globale (index de cellule).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VarRef {
    Local(i64),
    Global(u64),
}

/// Type d'un accès mémoire. Les valeurs en registre restent des mots de 64 bits : `I*` étendent
/// le signe au chargement, `U*` étendent par des zéros, `Word` ne convertit rien.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Ty {
    I8,
    U8,
    I16,
    U16,
    I32,
    U32,
    Word,
}

impl Ty {
    pub fn parse(name: &str) -> Option<Ty> {
        Some(match name {
            "i8" => Ty::I8,
            "u8" => Ty::U8,
            "i16" => Ty::I16,
            "u16" => Ty::U16,
            "i32" => Ty::I32,
            "u32" => Ty::U32,
            "i64" | "u64" => Ty::Word,
            _ => return None,
        })
    }

    /// Taille en octets.
    pub fn size(self) -> u64 {
        match self {
            Ty::I8 | Ty::U8 => 1,
            Ty::I16 | Ty::U16 => 2,
            Ty::I32 | Ty::U32 => 4,
            Ty::Word => 8,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BinOp {
    Add,
    Sub,
    Mul,
    Div,
    Mod,
    And,
    Or,
    Xor,
    Shl,
    Shr,
    Shru,
    Eq,
    Neq,
    Gt,
    Gte,
    Lt,
    Lte,
}

/// Toute expression laisse exactement une valeur ; les instructions (`set!`, `while`, `print`…) valent 0.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Expr {
    Int(i64),
    /// Index dans `Program::strings` ; vaut l'adresse (en octets) de la chaîne, stockée en UTF-8 terminée par 0.
    Str(usize),
    HeapBase,
    /// Fin (exclue, en octets) de la zone des globales : `[0, globals-end)`.
    GlobalsEnd,
    HeapEnd,
    Var(VarRef),
    /// Adresse d'entrée de la fonction `functions[i]`.
    FuncAddr(usize),
    Set(VarRef, Box<Expr>),
    If(Box<Expr>, Box<Expr>, Option<Box<Expr>>),
    While(Box<Expr>, Vec<Expr>),
    Begin(Vec<Expr>),
    And(Vec<Expr>),
    Or(Vec<Expr>),
    Not(Box<Expr>),
    Neg(Box<Expr>),
    Bin(BinOp, Box<Expr>, Box<Expr>),
    /// Adresses en octets.
    Load(Ty, Box<Expr>),
    Store(Ty, Box<Expr>, Box<Expr>),
    Print(Box<Expr>),
    /// Arrête la VM avec `VmError::Trap(code)`.
    Trap(u64),
    /// Émet l'octet de poids faible comme caractère.
    PutChar(Box<Expr>),
    ReadKey,
    Flush,
    TermSize,
    /// Interruptions de la VM : `Sti`/`Cli` (valent 0), `(raise n)`, `(set-handler n f)` (valent 0).
    Sti,
    Cli,
    Raise(Box<Expr>),
    SetIrqKey(Box<Expr>),
    /// `(set-quantum n)` (vaut 0), `(clock)`, `(idle µs)` : voir `Instr`.
    SetQuantum(Box<Expr>),
    Clock,
    Idle(Box<Expr>),
    /// `(idle-quiet µs)`, `(input-ready)` : voir `Instr`.
    IdleQuiet(Box<Expr>),
    InputReady,
    SetHandler(Box<Expr>, Box<Expr>),
    /// `(sys op p1 l1 p2 l2)`, voir `Instr::Sys`.
    Sys(Vec<Expr>),
    Call(usize, Vec<Expr>),
    CallIndirect(Box<Expr>, Vec<Expr>),
    Return(Option<Box<Expr>>),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Function {
    pub name: String,
    pub nparams: usize,
    pub nlocals: i64,
    pub body: Vec<Expr>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Program {
    pub strings: Vec<String>,
    /// Nombre de cellules globales (variables nommées et liaisons cachées du niveau principal).
    pub globals: u64,
    pub functions: Vec<Function>,
    pub main: Vec<Expr>,
}
