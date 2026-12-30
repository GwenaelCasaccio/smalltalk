//! Sans JIT (cible sans la feature `native` : wasm32, plan WASM). Mêmes méthodes de `Vm` que
//! `jit.rs`, le JIT est toujours coupé : `run` passe par l'interpréteur. Le JIT qui produit du
//! WASM viendra à l'étape 3 du plan.

use crate::sys::prelude::*;

use super::Vm;
use crate::error::VmError;
use crate::instr::Instr;

/// Seuil par défaut (sans effet ici).
pub const DEFAULT_THRESHOLD: u32 = 1000;

/// Statistiques (toujours absentes : pas de JIT).
#[derive(Debug, Default, Clone)]
pub struct JitStats {
    pub regions: u64,
    pub compiled_instructions: u64,
    pub failed: u64,
}

/// Jamais construit : le champ `Vm::jit` reste `None`.
pub struct Jit;

impl Jit {
    pub fn fork(&self) -> Option<Box<Jit>> {
        None
    }
}

/// Compilation croisée : pas de Cranelift sans la feature `native`.
pub fn cross_compile(_code: &[Instr], _roots: &[u64], _isa_name: &str) -> Result<usize, String> {
    Err("JIT absent (feature native)".into())
}

impl Vm {
    pub fn set_jit(&mut self, on: bool) -> bool {
        !on
    }
    pub fn set_jit_threshold(&mut self, on: bool, _threshold: u32) -> bool {
        !on
    }
    pub fn set_jit_options(&mut self, on: bool, _threshold: u32, _background: bool) -> bool {
        !on
    }
    pub fn apply_jit_env(&mut self) {}
    pub fn set_jit_region_limit(&mut self, _n: usize) {}
    pub fn jit_enabled(&self) -> bool {
        false
    }
    pub fn jit_stats(&self) -> Option<JitStats> {
        None
    }
    pub(crate) fn jit_flush(&mut self) {}
    pub(crate) fn jit_appended(&mut self, _start: u64) {}
    pub(crate) fn jit_hint(&mut self, _addr: u64) -> bool {
        true
    }
    pub(crate) fn run_jit(&mut self) -> Result<super::Status, VmError> {
        self.run_interp()
    }
}
