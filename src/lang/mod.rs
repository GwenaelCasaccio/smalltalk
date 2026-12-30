//! Programmes de la VM liés depuis un objet du Smalltalk système (épique #299) : le runtime
//! (`bootobj::runtime_object`, `link::link`) et les programmes de test (`link::program`). Le
//! compilateur Lisp qui les produisait est retiré à l'étape 10i-3d ; restent le lieur, l'objet,
//! les métadonnées de débogage (`debug`) et le service des métadonnées de la VM (`metadata`).

use crate::sys::prelude::*;
use core::fmt;

pub mod bootobj;
pub mod debug;
pub mod link;
pub mod metadata;
pub mod types;

use crate::{Instr, Vm, VmError};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LangError {
    pub msg: String,
}

impl LangError {
    pub fn new(msg: impl Into<String>) -> Self {
        LangError { msg: msg.into() }
    }
}

impl fmt::Display for LangError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.msg)
    }
}

impl core::error::Error for LangError {}

#[derive(Debug, Clone)]
pub struct CompileOptions {
    /// Taille du tas en cellules.
    pub heap_cells: u64,
    /// Cellules de réserve à la fin de la zone des globales (`[spare-base, spare-end)`, dans
    /// `[0, globals-end)` : propres à chaque monde), pour des globales créées à l'exécution
    /// (code ajouté, `fs::CODE_APPEND`).
    pub spare_globals: u64,
}

impl Default for CompileOptions {
    fn default() -> Self {
        CompileOptions {
            heap_cells: 1 << 16,
            spare_globals: 0,
        }
    }
}

#[derive(Debug, Clone)]
pub struct Compiled {
    pub code: Vec<Instr>,
    /// Cellules réservées au démarrage (globales + chaînes + tas) ; la pile vient en plus.
    pub memory_cells: u64,
    /// Noms et adresses d'entrée : `main` puis les fonctions.
    pub symbols: Vec<(String, u64)>,
    /// Métadonnées de débogage (sans effet sur le code).
    pub debug: debug::DebugInfo,
    /// Disposition mémoire (en octets) : réserve de globales, fin des globales, tas.
    pub spare_base: u64,
    pub globals_end: u64,
    pub heap_base: u64,
    pub heap_end: u64,
}

impl Compiled {
    /// Crée une VM dont la mémoire laisse `stack_cells` cellules de pile. Les métadonnées de
    /// débogage sont transmises au programme (`fs::DEBUG_INFO`) et tenues à jour par le service
    /// de la VM (`metadata::Service` : code ajouté à l'exécution ; il ne compile rien).
    pub fn vm(&self, stack_cells: usize) -> Result<Vm, VmError> {
        let mut vm = Vm::with_memory(self.code.clone(), self.memory_cells as usize + stack_cells)?;
        vm.set_debug_info(self.debug.encode());
        vm.set_code_service(Box::new(metadata::Service::new(self)));
        vm.apply_jit_env();
        Ok(vm)
    }

    /// Programme compilé en octets (cache du runtime compilé de la CLI `st` : voir `decode`) :
    /// code (encodage stable des instructions), disposition, symboles, métadonnées de débogage.
    pub fn encode(&self) -> Vec<u8> {
        let mut w = debug::Writer(b"LCMP1\n".to_vec());
        for v in [self.memory_cells, self.spare_base, self.globals_end, self.heap_base, self.heap_end] {
            w.uint(v);
        }
        w.uint(self.code.len() as u64);
        for i in &self.code {
            i.encode().iter().for_each(|&v| w.uint(v));
        }
        w.uint(self.symbols.len() as u64);
        for (name, addr) in &self.symbols {
            w.str(name);
            w.uint(*addr);
        }
        let dbg = self.debug.encode();
        w.uint(dbg.len() as u64);
        w.0.extend_from_slice(&dbg);
        w.0
    }

    /// Inverse d'`encode` ; une erreur pour des octets qui n'en viennent pas (tailles bornées par ce
    /// qui reste à lire, instructions inconnues refusées).
    pub fn decode(data: &[u8]) -> Result<Compiled, String> {
        let mut r = debug::Reader { data, pos: 0 };
        if r.bytes(6)? != b"LCMP1\n" {
            return Err("not a compiled program".into());
        }
        let memory_cells = r.uint()?;
        let spare_base = r.uint()?;
        let globals_end = r.uint()?;
        let heap_base = r.uint()?;
        let heap_end = r.uint()?;
        let n = r.count()?;
        let mut code = Vec::with_capacity(n);
        for _ in 0..n {
            let w = [r.uint()?, r.uint()?, r.uint()?];
            code.push(Instr::decode(w).ok_or("bad instruction")?);
        }
        let mut symbols = Vec::new();
        for _ in 0..r.count()? {
            let name = r.str()?;
            symbols.push((name, r.uint()?));
        }
        let n = r.count()?;
        let debug = debug::DebugInfo::decode(r.bytes(n)?)?;
        if r.pos != data.len() {
            return Err("trailing bytes".into());
        }
        Ok(Compiled {
            code,
            memory_cells,
            symbols,
            debug,
            spare_base,
            globals_end,
            heap_base,
            heap_end,
        })
    }

    /// Listing du code avec les noms de fonctions.
    pub fn disasm(&self) -> String {
        crate::disasm::disasm(&self.code, &self.symbols)
    }

    /// `nom+décalage` d'une adresse de code.
    pub fn locate(&self, addr: u64) -> String {
        crate::disasm::locate(&self.symbols, addr)
    }

    /// Pile d'appels lisible (`fonction+décalage`), de la plus interne à la plus externe.
    pub fn backtrace(&self, vm: &Vm) -> Vec<String> {
        vm.backtrace().into_iter().map(|a| self.locate(a)).collect()
    }

    /// Pile d'appels détaillée : `fonction+décalage (fichier:ligne) param=valeur local=valeur`
    /// (métadonnées à jour de la VM : code compilé à l'exécution compris).
    pub fn detailed_backtrace(&self, vm: &Vm) -> Vec<String> {
        let info = if vm.code().len() == self.code.len() {
            None
        } else {
            debug::DebugInfo::decode(&vm.current_debug_info()).ok()
        };
        let info = info.as_ref().unwrap_or(&self.debug);
        info.frames(vm).iter().map(|f| info.frame_line(f)).collect()
    }
}

/// Le runtime Smalltalk, lié depuis son objet de l'amorçage (`bootobj::runtime_object`) avec le
/// pilote `driver` (nom, texte : un appel sans argument, `(st-cli-main!)`).
pub fn compile_runtime(driver: &(&str, &str), opts: &CompileOptions) -> Result<Compiled, LangError> {
    link::link(bootobj::runtime_object(), driver, opts)
}

#[cfg(test)]
mod compiled_tests {
    use super::*;

    #[test]
    fn a_compiled_program_survives_its_encoding() {
        let c = link::program(include_str!("../../tests/vm/strings.sysobj"), &CompileOptions::default()).unwrap();
        let bytes = c.encode();
        let d = Compiled::decode(&bytes).unwrap();
        assert_eq!(d.code, c.code);
        assert_eq!(d.symbols, c.symbols);
        assert_eq!(d.encode(), bytes);
        let out = |c: &Compiled| {
            let mut vm = c.vm(1024).unwrap();
            vm.run().unwrap();
            vm.log().to_vec()
        };
        assert_eq!(out(&d), out(&c));
        // octets tronqués ou altérés : une erreur, jamais une panique
        for n in [0, 3, 6, bytes.len() / 2, bytes.len() - 1] {
            assert!(Compiled::decode(&bytes[..n]).is_err(), "tronqué à {n}");
        }
        let mut bad = bytes.clone();
        bad.push(0);
        assert!(Compiled::decode(&bad).is_err());
    }
}
