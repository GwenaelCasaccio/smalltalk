//! Types partagés par le lieur, l'objet de l'amorçage et les métadonnées de débogage (repris de
//! l'arbre du compilateur Lisp, retiré à l'étape 10i-3d de l'épique #299).

use crate::sys::prelude::*;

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

/// Position d'une instruction : rang de la source et ligne.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Loc {
    pub file: u32,
    pub line: u32,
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
