use crate::sys::prelude::*;
use core::fmt;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum VmError {
    /// Impossible de créer la mémoire.
    Memory(String),
    StackUnderflow,
    StackOverflow,
    /// Adresse mémoire invalide.
    BadAddress(u64),
    /// Cible de saut ou d'appel hors du code.
    BadJump(u64),
    /// `ip` hors du code (fin de programme sans `halt`).
    IpOutOfRange(u64),
    DivByZero,
    Overflow,
    /// Décalage >= 64.
    InvalidShift(u64),
    /// `ret` hors d'un appel.
    NoFrame,
    /// Instruction `Trap` exécutée.
    Trap(u64),
    /// Numéro de vecteur d'interruption >= `vm::VECTORS`.
    BadVector(u64),
    /// Adresse d'une opération atomique non alignée sur 8 octets.
    Misaligned(u64),
}

impl fmt::Display for VmError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            VmError::Memory(m) => write!(f, "memory error: {m}"),
            VmError::StackUnderflow => write!(f, "stack underflow"),
            VmError::StackOverflow => write!(f, "stack overflow"),
            VmError::BadAddress(a) => write!(f, "bad address {a}"),
            VmError::BadJump(a) => write!(f, "bad jump target {a}"),
            VmError::IpOutOfRange(a) => write!(f, "ip out of range: {a}"),
            VmError::DivByZero => write!(f, "division by zero"),
            VmError::Overflow => write!(f, "arithmetic overflow"),
            VmError::InvalidShift(n) => write!(f, "invalid shift amount {n}"),
            VmError::NoFrame => write!(f, "ret outside of a call"),
            VmError::Trap(c) => write!(f, "trap {c}"),
            VmError::BadVector(n) => write!(f, "bad interrupt vector {n}"),
            VmError::Misaligned(a) => write!(f, "misaligned atomic access at {a}"),
        }
    }
}

impl core::error::Error for VmError {}
