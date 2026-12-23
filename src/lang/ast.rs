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
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MemOp {
    Copy,
    Fill,
    Cmp,
    StrLen,
    Find,
    Hash,
    /// Opérations atomiques (une instruction de la VM, mot de 64 bits aligné) : rendent l'ancien mot.
    Cas,
    Swap,
    FetchAdd,
    FetchAnd,
    FetchOr,
    FetchXor,
    /// Flottants (bits IEEE 754 dans un mot) : une instruction de la VM chacune.
    FAdd,
    FSub,
    FMul,
    FDiv,
    FNeg,
    FLt,
    FLte,
    FEq,
    IToF,
    FToI,
    FMath,
    FBin,
    FToText,
    TextToF,
    /// `(irq-wanted)` : `Instr::IrqWanted` (sans opérande).
    IrqWanted,
}

impl MemOp {
    pub fn from_name(name: &str) -> Option<(MemOp, usize)> {
        Some(match name {
            "mem-copy!" => (MemOp::Copy, 3),
            "mem-fill!" => (MemOp::Fill, 3),
            "mem-cmp" => (MemOp::Cmp, 3),
            "str-len" => (MemOp::StrLen, 1),
            "mem-find" => (MemOp::Find, 4),
            "mem-hash" => (MemOp::Hash, 2),
            "atomic-cas" => (MemOp::Cas, 3),
            "atomic-swap!" => (MemOp::Swap, 2),
            "atomic-add!" => (MemOp::FetchAdd, 2),
            "atomic-and!" => (MemOp::FetchAnd, 2),
            "atomic-or!" => (MemOp::FetchOr, 2),
            "atomic-xor!" => (MemOp::FetchXor, 2),
            "f+" => (MemOp::FAdd, 2),
            "f-" => (MemOp::FSub, 2),
            "f*" => (MemOp::FMul, 2),
            "f/" => (MemOp::FDiv, 2),
            "fneg" => (MemOp::FNeg, 1),
            "f<" => (MemOp::FLt, 2),
            "f<=" => (MemOp::FLte, 2),
            "f=" => (MemOp::FEq, 2),
            "int->float" => (MemOp::IToF, 1),
            "float->int" => (MemOp::FToI, 1),
            "fmath" => (MemOp::FMath, 2),
            "fbin" => (MemOp::FBin, 3),
            "float->text" => (MemOp::FToText, 2),
            "text->float" => (MemOp::TextToF, 2),
            "irq-wanted" => (MemOp::IrqWanted, 0),
            _ => return None,
        })
    }

    /// Sans résultat (la forme vaut 0).
    pub fn is_void(self) -> bool {
        matches!(self, MemOp::Copy | MemOp::Fill)
    }
}

/// Position d'une instruction : rang de la source et ligne.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Loc {
    pub file: u32,
    pub line: u32,
}

/// Clés de `case` : entiers de `[0, CASE_KEYS)`.
pub const CASE_KEYS: i64 = 4096;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Expr {
    /// Instruction d'une suite (corps de fonction, `begin`, `let`, `while`, clause de `cond`,
    /// niveau principal) et sa position. Ne produit aucune instruction de la VM : la génération
    /// note seulement l'adresse (table des lignes), le reste du compilateur la traverse.
    At(Loc, Box<Expr>),
    Int(i64),
    /// Index dans `Program::strings` ; vaut l'adresse (en octets) de la chaîne, stockée en UTF-8 terminée par 0.
    Str(usize),
    HeapBase,
    /// Fin (exclue, en octets) de la zone des globales : `[0, globals-end)`.
    GlobalsEnd,
    /// Réserve de globales `[spare-base, spare-end)` (en octets, voir `CompileOptions::spare_globals`).
    SpareBase,
    SpareEnd,
    HeapEnd,
    Var(VarRef),
    /// Adresse d'entrée de la fonction `functions[i]`.
    FuncAddr(usize),
    Set(VarRef, Box<Expr>),
    If(Box<Expr>, Box<Expr>, Option<Box<Expr>>),
    While(Box<Expr>, Vec<Expr>),
    /// `(case e ((k…) corps…) … (else corps…))` : table de sauts (`Instr::JumpTable`). `slots[v]` =
    /// rang dans `arms` de la clause de la clé `v` (clés entières dans `[0, CASE_KEYS)`), `arms.len()`
    /// pour le défaut (`else`, sinon 0) ; une valeur hors de la table va au défaut.
    Case(Box<Expr>, Vec<u32>, Vec<Expr>, Option<Box<Expr>>),
    Begin(Vec<Expr>),
    And(Vec<Expr>),
    Or(Vec<Expr>),
    Not(Box<Expr>),
    Neg(Box<Expr>),
    Bin(BinOp, Box<Expr>, Box<Expr>),
    /// `(+? a b repli)`, `(-? a b repli)`, `(*? a b repli)` (`Add`/`Sub`/`Mul` seulement) : `a op b`,
    /// ou `repli` (évalué seulement dans ce cas) si le calcul dépasse 64 bits.
    OvfOr(BinOp, Box<Expr>, Box<Expr>, Box<Expr>),
    /// Adresses en octets.
    Load(Ty, Box<Expr>),
    Store(Ty, Box<Expr>, Box<Expr>),
    Print(Box<Expr>),
    /// Arrête la VM avec `VmError::Trap(code)`.
    Trap(u64),
    /// Émet l'octet de poids faible comme caractère.
    PutChar(Box<Expr>),
    ReadKey,
    /// `(frame-pointer)` : `fp` de la fonction en cours (en cellules), voir `Instr::Fp`.
    FramePointer,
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
    /// Mémoire par blocs, arguments dans l'ordre de la pile de l'instruction : `(mem-copy! dst src n)`,
    /// `(mem-fill! dst mots v)` (valent 0), `(mem-cmp a b n)`, `(str-len a)`, `(mem-find a n b m)`,
    /// `(mem-hash a n)` ; atomiques `(atomic-cas p attendu nouveau)`, `(atomic-swap! p v)`,
    /// `(atomic-add! p d)`, `(atomic-and! p m)`, `(atomic-or! p m)`, `(atomic-xor! p m)` (ancien mot).
    Mem(MemOp, Vec<Expr>),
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
    /// Débogage : noms des paramètres, nom de chaque local (case `fp + k` ; les locaux ajoutés
    /// par l'inlining s'appellent `appelé/nom`, ou `appelé/arg:param` pour un argument), position
    /// du `define` et ligne de sa parenthèse fermante.
    pub params: Vec<String>,
    pub local_names: Vec<String>,
    pub loc: Loc,
    pub end_line: u32,
    /// Fonctions dont le corps a été recopié ici (inlining, transitif) et globales pliées en
    /// constantes dans ce corps (y compris par les corps recopiés), triées sans doublon.
    pub inlined: Vec<usize>,
    pub folded: Vec<u64>,
    /// Fonction déjà présente dans le code (unité compilée à l'exécution) : son adresse
    /// d'entrée ; pas de corps, ni code produit, ni inlining.
    pub ext: Option<u64>,
    /// Fonction de l'objet de l'amorçage (`bootobj`) : son code, rang dans `Program::pre` ; pas de
    /// corps ni d'inlining.
    pub pre: Option<usize>,
}

/// Instruction d'une fonction de l'objet de l'amorçage, les noms résolus par l'analyse.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PreInstr {
    Op(crate::instr::Instr),
    Label(i64),
    Line(u32),
    Jump(i64),
    JumpIfTrue(i64),
    JumpIfFalse(i64),
    /// rang de la chaîne dans `Program::strings`
    PushStr(usize),
    /// rang de la fonction
    PushFn(usize),
    /// cellule d'une globale
    PushCell(u64),
    /// bornes du tas Lisp et de la réserve des globales
    PushHeap(HeapWord),
    Call(usize, u64),
}

/// Bornes connues seulement de la disposition du programme : tas Lisp (`heap-base`, `heap-end`) et
/// réserve des globales (`spare-base`, `spare-end`), en octets.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HeapWord {
    Base,
    End,
    SpareBase,
    SpareEnd,
}

/// Code d'une fonction de l'objet de l'amorçage et ce qu'elle désigne (pliage des globales).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PreCode {
    pub code: Vec<PreInstr>,
    /// globales désignées, globales écrites, fonctions appelées ou désignées
    pub cells: Vec<u64>,
    pub written: Vec<u64>,
    pub calls: Vec<usize>,
}

/// Nom d'une globale (`hidden` : liaison d'un `let` du niveau principal).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GlobalName {
    pub name: String,
    pub hidden: bool,
}

/// Type d'un champ de structure.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FieldTy {
    Prim(Ty),
    /// Structure incluse par valeur (son nom).
    Struct(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StructDef {
    pub name: String,
    /// (nom, décalage en octets, type)
    pub fields: Vec<(String, u64, FieldTy)>,
    pub size: u64,
    pub align: u64,
    pub loc: Loc,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Program {
    pub strings: Vec<String>,
    /// Nombre de cellules globales (variables nommées et liaisons cachées du niveau principal).
    pub globals: u64,
    pub functions: Vec<Function>,
    pub main: Vec<Expr>,
    /// Débogage : nom de chaque globale (index = cellule), structures dans l'ordre de
    /// déclaration, globales pliées dans le niveau principal.
    pub global_names: Vec<GlobalName>,
    pub structs: Vec<StructDef>,
    pub main_folded: Vec<u64>,
    /// Première cellule nommée par `global_names` (0 ; pour une unité : la première nouvelle).
    pub global_base: u64,
    /// Avertissements de l'analyse (voir `lint`) : sans effet sur le code.
    pub warnings: Vec<super::LangError>,
    /// `(declare (genre nom…)…)` du niveau principal, dans l'ordre (voir `lint`).
    pub declarations: Vec<Declaration>,
    /// Code des fonctions de l'objet de l'amorçage (`Function::pre`).
    pub pre: Vec<PreCode>,
    /// Définitions Lisp remplacées par l'objet : (nom, paramètres, position, dernière ligne) ; dans
    /// les métadonnées sous le nom `(lisp) NOM`, sans code (leur source reste lisible : oracle).
    pub replaced: Vec<(String, Vec<String>, Loc, u32)>,
}

/// Une déclaration pour les vérifications (`lint`) : genre, noms, position. Sans effet sur le code.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Declaration {
    pub kind: String,
    pub names: Vec<String>,
    pub span: super::Span,
}
