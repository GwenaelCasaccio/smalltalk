//! Service de la VM pour le runtime lié depuis l'objet (épique #299, étape 10i-2) : les
//! métadonnées de débogage du code de la VM, sans compilateur. Le runtime n'y compile plus rien
//! (étape 10i-1) ; il y ajoute les métadonnées des unités du Smalltalk système qu'il applique
//! lui-même (`fs::DEBUG_APPEND`), les lit (`fs::DEBUG_INFO` : miroirs, piles d'appels,
//! profileur), les garde dans une image et les copie dans une VM enfant. Même état, et même format
//! d'état dans les images (`LSVC1`), que le service du compilateur Lisp (`incremental::Service`).

use std::collections::HashMap;
use std::sync::Arc;

use super::Compiled;
use super::codegen::UNIT_INIT;
use super::debug::{DebugInfo, Reader, Writer};
use crate::instr::Instr;
use crate::vm::{CodeChange, CodeService, Debuggee};

#[derive(Clone)]
struct State {
    info: DebugInfo,
    /// Prochaine cellule libre de la réserve, et sa fin (exclue).
    next_cell: u64,
    cell_limit: u64,
    /// Entrées successives de chaque fonction (la dernière est l'actuelle).
    entries: HashMap<String, Vec<u64>>,
}

/// Partagé avec les services des VM copiées jusqu'à la première unité ajoutée par l'une d'elles.
pub struct Service {
    st: Arc<State>,
}

impl Service {
    pub fn new(c: &Compiled) -> Service {
        let mut entries: HashMap<String, Vec<u64>> = HashMap::new();
        for f in c.debug.functions.iter().skip(1) {
            entries.entry(f.name.clone()).or_default().push(f.entry);
        }
        Service {
            st: Arc::new(State {
                info: c.debug.clone(),
                next_cell: c.spare_base / 8,
                cell_limit: c.globals_end / 8,
                entries,
            }),
        }
    }
}

const NO_COMPILER: &str = "no Lisp compiler in this runtime (epic #299, step 10i)";

impl CodeService for Service {
    fn compile(&mut self, _src: &str, _args: &str, _code: &[Instr], _mem: &dyn Fn(u64) -> Option<i64>) -> Result<CodeChange, String> {
        Err(NO_COMPILER.into())
    }

    fn accept(&mut self) {}

    fn debug_info(&self) -> Vec<u8> {
        self.st.info.encode()
    }

    fn save(&self) -> Vec<u8> {
        let st = &*self.st;
        let mut w = Writer(b"LSVC1\n".to_vec());
        w.uint(st.next_cell);
        w.uint(st.cell_limit);
        let info = st.info.encode();
        w.uint(info.len() as u64);
        w.0.extend_from_slice(&info);
        let mut names: Vec<&String> = st.entries.keys().collect();
        names.sort();
        w.uint(names.len() as u64);
        for n in names {
            w.str(n);
            let e = &st.entries[n];
            w.uint(e.len() as u64);
            e.iter().for_each(|&a| w.uint(a));
        }
        w.0
    }

    fn load(&mut self, data: &[u8]) -> Result<(), String> {
        let mut r = Reader { data, pos: 0 };
        if r.bytes(6)? != b"LSVC1\n" {
            return Err("not a code service state".into());
        }
        let next_cell = r.uint()?;
        let cell_limit = r.uint()?;
        let n = r.count()?;
        let info = DebugInfo::decode(r.bytes(n)?)?;
        let mut entries = HashMap::new();
        for _ in 0..r.count()? {
            let name = r.str()?;
            let k = r.count()?;
            let e: Result<Vec<u64>, String> = (0..k).map(|_| r.uint()).collect();
            entries.insert(name, e?);
        }
        if r.pos != data.len() || cell_limit != self.st.cell_limit {
            return Err("bad code service state".into());
        }
        self.st = Arc::new(State {
            info,
            next_cell,
            cell_limit,
            entries,
        });
        Ok(())
    }

    fn merge(&mut self, delta: &[u8], written: &[u64]) -> Result<(), String> {
        let d = DebugInfo::decode(delta)?;
        let st = Arc::make_mut(&mut self.st);
        if written.iter().any(|&c| c as usize >= st.info.globals.len()) {
            return Err("bad written cell".into());
        }
        if d.globals
            .iter()
            .enumerate()
            .any(|(k, g)| g.addr / 8 != (st.info.globals.len() + k) as u64)
        {
            return Err("globals not in order".into());
        }
        for f in &d.functions {
            if !f.name.starts_with(UNIT_INIT) {
                st.entries.entry(f.name.clone()).or_default().push(f.entry);
            }
        }
        for &c in written {
            st.info.globals[c as usize].folded = false;
        }
        if let Some(g) = d.globals.last() {
            st.next_cell = g.addr / 8 + 1;
        }
        st.info.files.extend(d.files);
        st.info.functions.extend(d.functions);
        st.info.lines.extend(d.lines);
        st.info.globals.extend(d.globals);
        st.info.structs.extend(d.structs);
        Ok(())
    }

    fn open_debuggee(&self, _srcs: &[(&str, &str)], _heap_cells: u64, _stack_cells: usize) -> Result<Box<dyn Debuggee>, String> {
        Err(NO_COMPILER.into())
    }

    fn fork(&self) -> Option<Box<dyn CodeService>> {
        Some(Box::new(Service { st: self.st.clone() }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::{CompileOptions, bootobj, link};

    fn runtime() -> Compiled {
        link::link(
            bootobj::runtime_object(),
            &("(pilote)", "(st-cli-main!)"),
            &CompileOptions::default(),
        )
        .unwrap()
    }

    /// Même état, même format que le service du compilateur Lisp : une image écrite avec l'un se
    /// relit avec l'autre.
    #[test]
    fn the_state_is_the_one_of_the_lisp_service() {
        let c = runtime();
        let a = Service::new(&c);
        let b = super::super::incremental::Service::new(&c);
        assert!(a.save() == b.save());
        assert!(a.debug_info() == b.debug_info());
        let mut a2 = Service::new(&c);
        a2.load(&b.save()).unwrap();
        assert!(a2.save() == a.save());
    }

    #[test]
    fn nothing_compiles() {
        let c = runtime();
        let mut s = Service::new(&c);
        assert!(s.compile("(define x 1)", "0 0 1 u", &c.code, &|_| None).is_err());
        assert!(s.open_debuggee(&[("p", "(print 1)")], 1024, 1024).is_err());
        assert!(s.load(b"autre chose").is_err());
    }
}
