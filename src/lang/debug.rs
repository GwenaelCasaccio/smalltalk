//! Métadonnées de débogage d'un programme compilé : sources, fonctions (paramètres, locaux,
//! position, dépendances d'inlining et de pliage), table des lignes, globales, structures.
//! Elles ne changent rien au code produit. `encode`/`decode` donnent un format binaire simple
//! (entiers LEB128, chaînes préfixées par leur longueur) destiné à être relu par le programme
//! lui-même (Lisp, puis Smalltalk par des miroirs).

use crate::sys::prelude::*;

use super::types::{FieldTy, Loc, StructDef, Ty};
use crate::Vm;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceFile {
    pub name: String,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FunctionInfo {
    pub name: String,
    /// Première adresse du code et fin (exclue).
    pub entry: u64,
    pub end: u64,
    pub params: Vec<String>,
    /// Nom de chaque local, case `fp + k`.
    pub locals: Vec<String>,
    /// Position du `define` (ligne 0 pour `main`) et ligne de sa parenthèse fermante.
    pub loc: Loc,
    pub end_line: u32,
    /// Fonctions inlinées dans celle-ci (rangs dans `DebugInfo::functions`), transitif.
    pub inlined: Vec<usize>,
    /// Globales pliées en constantes dans ce code (cellules).
    pub folded: Vec<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GlobalInfo {
    pub name: String,
    /// Adresse en octets.
    pub addr: u64,
    /// Liaison d'un `let` du niveau principal.
    pub hidden: bool,
    /// Lue comme une constante par une partie du code (`FunctionInfo::folded`).
    pub folded: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct DebugInfo {
    pub files: Vec<SourceFile>,
    /// `main` en 0, puis les fonctions dans l'ordre des symboles.
    pub functions: Vec<FunctionInfo>,
    /// `(adresse, position)` par adresse croissante : début de chaque instruction d'une suite.
    pub lines: Vec<(u64, Loc)>,
    /// Index = cellule.
    pub globals: Vec<GlobalInfo>,
    pub structs: Vec<StructDef>,
}

/// Un cadre de la pile d'une VM, décrit par les métadonnées.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub ip: u64,
    pub fp: u64,
    /// Rang dans `DebugInfo::functions`.
    pub function: Option<usize>,
    pub loc: Option<Loc>,
    /// (nom, valeur) des paramètres puis des locaux ; valeur absente si la case n'est pas encore
    /// réservée (erreur avant l'`alloc` des locaux) ou illisible.
    pub vars: Vec<(String, Option<i64>)>,
}

impl DebugInfo {
    /// Fonction qui contient l'adresse `ip`.
    pub fn function_at(&self, ip: u64) -> Option<usize> {
        let i = self.functions.partition_point(|f| f.entry <= ip);
        let f = i.checked_sub(1)?;
        (ip < self.functions[f].end).then_some(f)
    }

    /// Couverture par ligne (`Vm::coverage`) : pour chaque source, ses lignes qui ont du code
    /// (table des lignes), triées, et si l'une de leurs instructions a été exécutée. Une entrée
    /// de la table couvre les adresses jusqu'à la suivante.
    pub fn line_coverage(&self, hits: &[bool]) -> Vec<Vec<(u32, bool)>> {
        let mut files: Vec<alloc::collections::BTreeMap<u32, bool>> = vec![Default::default(); self.files.len()];
        for (k, (a, loc)) in self.lines.iter().enumerate() {
            let end = self.lines.get(k + 1).map_or(hits.len() as u64, |(b, _)| *b);
            let run = (*a..end).any(|ip| usize::try_from(ip).ok().and_then(|i| hits.get(i)).is_some_and(|h| *h));
            if let Some(f) = files.get_mut(loc.file as usize) {
                *f.entry(loc.line).or_insert(false) |= run;
            }
        }
        files.into_iter().map(|m| m.into_iter().collect()).collect()
    }

    /// Position de l'instruction en cours à l'adresse `ip` (la dernière commencée avant elle
    /// dans la même fonction).
    pub fn loc_at(&self, ip: u64) -> Option<Loc> {
        let f = &self.functions[self.function_at(ip)?];
        let i = self.lines.partition_point(|(a, _)| *a <= ip).checked_sub(1)?;
        let (a, at) = self.lines[i];
        (a >= f.entry).then_some(at)
    }

    /// `fichier:ligne` d'une position.
    pub fn describe(&self, at: Loc) -> String {
        match self.files.get(at.file as usize) {
            Some(f) => format!("{}:{}", f.name, at.line),
            None => format!("?:{}", at.line),
        }
    }

    /// Texte source d'une fonction (lignes du `define` à sa parenthèse fermante).
    pub fn source_of(&self, f: usize) -> Option<String> {
        let f = &self.functions[f];
        let file = self.files.get(f.loc.file as usize)?;
        if f.loc.line == 0 {
            return None;
        }
        let lines: Vec<&str> = file
            .text
            .lines()
            .skip(f.loc.line as usize - 1)
            // métadonnées forgées (image) : fin avant le début → une ligne
            .take((f.end_line.saturating_sub(f.loc.line) + 1) as usize)
            .collect();
        Some(lines.join("\n"))
    }

    /// Cadres de la pile de `vm`, du plus interne au plus externe, avec les valeurs des
    /// paramètres et des locaux.
    pub fn frames(&self, vm: &Vm) -> Vec<Frame> {
        self.frames_at(vm, None)
    }

    /// Comme `frames`, le cadre le plus interne décrit à l'adresse `ip0` (prochaine instruction
    /// d'un programme arrêté, par exemple à l'entrée d'une fonction, au lieu de la dernière
    /// exécutée).
    pub fn frames_at(&self, vm: &Vm, ip0: Option<u64>) -> Vec<Frame> {
        let mut raw = vm.frames();
        if let (Some(ip), Some(first)) = (ip0, raw.first_mut()) {
            first.0 = ip;
        }
        // limite (exclue) des cases du cadre i : sp pour le plus interne, sinon le début des
        // arguments du cadre appelé
        let mut limit = vm.sp();
        let mut out = Vec::with_capacity(raw.len());
        for &(ip, fp) in &raw {
            let function = self.function_at(ip);
            let mut vars = Vec::new();
            if let Some(fi) = function
                && fi != 0
                && fp != u64::MAX
            {
                let f = &self.functions[fi];
                let np = f.params.len() as u64;
                for (i, p) in f.params.iter().enumerate() {
                    let cell = (fp - 3).checked_sub(np - i as u64);
                    vars.push((p.clone(), cell.and_then(|c| vm.cell(c).ok()).map(|v| v as i64)));
                }
                for (i, l) in f.locals.iter().enumerate() {
                    let cell = fp + i as u64;
                    let v = (cell < limit).then(|| vm.cell(cell).ok()).flatten().map(|v| v as i64);
                    vars.push((l.clone(), v));
                }
            }
            // le cadre suivant (appelant) s'arrête avant les arguments de celui-ci
            if fp != u64::MAX && fp >= 3 {
                let nargs = vm.cell(fp - 1).unwrap_or(0);
                limit = (fp - 3).saturating_sub(nargs);
            }
            out.push(Frame {
                ip,
                fp,
                function,
                loc: self.loc_at(ip),
                vars,
            });
        }
        out
    }

    /// Ligne d'une pile d'appels : `nom+décalage (fichier:ligne) x=1 y=?` (au plus
    /// `FRAME_VARS` variables, puis `…(+n)`).
    pub fn frame_line(&self, fr: &Frame) -> String {
        let mut s = match fr.function {
            Some(f) => format!("{}+{}", self.functions[f].name, fr.ip - self.functions[f].entry),
            None => format!("{}", fr.ip),
        };
        if let Some(at) = fr.loc {
            s.push_str(&format!(" ({})", self.describe(at)));
        }
        for (n, v) in fr.vars.iter().take(FRAME_VARS) {
            match v {
                Some(v) => s.push_str(&format!(" {n}={v}")),
                None => s.push_str(&format!(" {n}=?")),
            }
        }
        if fr.vars.len() > FRAME_VARS {
            s.push_str(&format!(" …(+{})", fr.vars.len() - FRAME_VARS));
        }
        s
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut w = Writer(b"LDBG1\n".to_vec());
        w.uint(self.files.len() as u64);
        for f in &self.files {
            w.str(&f.name);
            w.str(&f.text);
        }
        w.uint(self.functions.len() as u64);
        for f in &self.functions {
            w.str(&f.name);
            w.uint(f.entry);
            w.uint(f.end);
            w.strs(&f.params);
            w.strs(&f.locals);
            w.loc(f.loc);
            w.uint(f.end_line as u64);
            w.uints(f.inlined.iter().map(|&i| i as u64));
            w.uints(f.folded.iter().copied());
        }
        w.uint(self.lines.len() as u64);
        for (ip, at) in &self.lines {
            w.uint(*ip);
            w.loc(*at);
        }
        w.uint(self.globals.len() as u64);
        for g in &self.globals {
            w.str(&g.name);
            w.uint(g.addr);
            w.uint(g.hidden as u64 | (g.folded as u64) << 1);
        }
        w.uint(self.structs.len() as u64);
        for s in &self.structs {
            w.str(&s.name);
            w.uint(s.size);
            w.uint(s.align);
            w.loc(s.loc);
            w.uint(s.fields.len() as u64);
            for (name, off, ty) in &s.fields {
                w.str(name);
                w.uint(*off);
                match ty {
                    FieldTy::Prim(t) => w.uint(TYS.iter().position(|x| x == t).unwrap() as u64),
                    FieldTy::Struct(n) => {
                        w.uint(TYS.len() as u64);
                        w.str(n);
                    }
                }
            }
        }
        w.0
    }

    pub fn decode(data: &[u8]) -> Result<DebugInfo, String> {
        let mut r = Reader { data, pos: 0 };
        if r.bytes(6)? != b"LDBG1\n" {
            return Err("not debug info".into());
        }
        let mut d = DebugInfo::default();
        for _ in 0..r.count()? {
            let name = r.str()?;
            let text = r.str()?;
            d.files.push(SourceFile { name, text });
        }
        for _ in 0..r.count()? {
            d.functions.push(FunctionInfo {
                name: r.str()?,
                entry: r.uint()?,
                end: r.uint()?,
                params: r.strs()?,
                locals: r.strs()?,
                loc: r.loc()?,
                end_line: r.u32()?,
                inlined: r.uints()?.into_iter().map(|i| i as usize).collect(),
                folded: r.uints()?,
            });
        }
        for _ in 0..r.count()? {
            let ip = r.uint()?;
            d.lines.push((ip, r.loc()?));
        }
        for _ in 0..r.count()? {
            let name = r.str()?;
            let addr = r.uint()?;
            let flags = r.uint()?;
            d.globals.push(GlobalInfo {
                name,
                addr,
                hidden: flags & 1 != 0,
                folded: flags & 2 != 0,
            });
        }
        for _ in 0..r.count()? {
            let name = r.str()?;
            let size = r.uint()?;
            let align = r.uint()?;
            let loc = r.loc()?;
            let mut fields = Vec::new();
            for _ in 0..r.count()? {
                let fname = r.str()?;
                let off = r.uint()?;
                let k = r.uint()? as usize;
                let ty = match TYS.get(k) {
                    Some(t) => FieldTy::Prim(*t),
                    None if k == TYS.len() => FieldTy::Struct(r.str()?),
                    None => return Err("bad field type".into()),
                };
                fields.push((fname, off, ty));
            }
            d.structs.push(StructDef {
                name,
                fields,
                size,
                align,
                loc,
            });
        }
        if r.pos != data.len() {
            return Err("trailing bytes".into());
        }
        Ok(d)
    }
}

/// Variables affichées par cadre dans `frame_line`.
pub const FRAME_VARS: usize = 16;

/// Codes des types primitifs des champs (le suivant = structure, suivie de son nom).
const TYS: [Ty; 7] = [Ty::I8, Ty::U8, Ty::I16, Ty::U16, Ty::I32, Ty::U32, Ty::Word];

pub(crate) struct Writer(pub(crate) Vec<u8>);

impl Writer {
    pub(crate) fn uint(&mut self, mut v: u64) {
        loop {
            let b = (v & 0x7f) as u8;
            v >>= 7;
            if v == 0 {
                self.0.push(b);
                return;
            }
            self.0.push(b | 0x80);
        }
    }
    pub(crate) fn str(&mut self, s: &str) {
        self.uint(s.len() as u64);
        self.0.extend_from_slice(s.as_bytes());
    }
    fn strs(&mut self, xs: &[String]) {
        self.uint(xs.len() as u64);
        xs.iter().for_each(|s| self.str(s));
    }
    fn uints(&mut self, xs: impl ExactSizeIterator<Item = u64>) {
        self.uint(xs.len() as u64);
        xs.for_each(|v| self.uint(v));
    }
    fn loc(&mut self, at: Loc) {
        self.uint(at.file as u64);
        self.uint(at.line as u64);
    }
}

pub(crate) struct Reader<'a> {
    pub(crate) data: &'a [u8],
    pub(crate) pos: usize,
}

impl Reader<'_> {
    pub(crate) fn bytes(&mut self, n: usize) -> Result<&[u8], String> {
        let end = self
            .pos
            .checked_add(n)
            .filter(|&e| e <= self.data.len())
            .ok_or("truncated debug info")?;
        let b = &self.data[self.pos..end];
        self.pos = end;
        Ok(b)
    }
    pub(crate) fn uint(&mut self) -> Result<u64, String> {
        let mut v = 0u64;
        for shift in (0..64).step_by(7) {
            let b = self.bytes(1)?[0];
            v |= ((b & 0x7f) as u64).checked_shl(shift).ok_or("bad integer")?;
            if b & 0x80 == 0 {
                return Ok(v);
            }
        }
        Err("bad integer".into())
    }
    fn u32(&mut self) -> Result<u32, String> {
        u32::try_from(self.uint()?).map_err(|_| "bad integer".into())
    }
    /// Nombre d'éléments (borné par les octets restants : une donnée invalide n'alloue pas tout).
    pub(crate) fn count(&mut self) -> Result<usize, String> {
        let n = self.uint()?;
        if n > (self.data.len() - self.pos) as u64 {
            return Err("bad count".into());
        }
        Ok(n as usize)
    }
    pub(crate) fn str(&mut self) -> Result<String, String> {
        let n = self.count()?;
        String::from_utf8(self.bytes(n)?.to_vec()).map_err(|_| "bad string".into())
    }
    fn strs(&mut self) -> Result<Vec<String>, String> {
        (0..self.count()?).map(|_| self.str()).collect()
    }
    fn uints(&mut self) -> Result<Vec<u64>, String> {
        (0..self.count()?).map(|_| self.uint()).collect()
    }
    fn loc(&mut self) -> Result<Loc, String> {
        Ok(Loc {
            file: self.u32()?,
            line: self.u32()?,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::{CompileOptions, Compiled, bootobj, link};

    /// Programme `tests/vm/frames.st` : leaf (a b, local q) appelée par node (n, local m), trap 7.
    fn frames() -> Compiled {
        link::program(include_str!("../../tests/vm/frames.sysobj"), &CompileOptions::default()).unwrap()
    }

    fn runtime() -> Compiled {
        link::link(
            bootobj::runtime_object(),
            &("(pilote)", "(st-cli-main!)"),
            &CompileOptions::default(),
        )
        .unwrap()
    }

    fn func<'a>(d: &'a DebugInfo, name: &str) -> &'a FunctionInfo {
        d.functions.iter().find(|f| f.name == name).unwrap()
    }

    #[test]
    fn functions_lines_and_sources() {
        for c in [frames(), runtime()] {
            let d = &c.debug;
            assert_eq!(d.functions.len(), c.symbols.len());
            for (f, (name, entry)) in d.functions.iter().zip(&c.symbols) {
                assert_eq!((&f.name, f.entry), (name, *entry));
                assert!(f.entry < f.end, "{}", f.name);
            }
            // fonctions contiguës, la dernière va jusqu'au bout du code
            for w in d.functions.windows(2) {
                assert_eq!(w[0].end, w[1].entry);
            }
            assert_eq!(d.functions.last().unwrap().end, c.code.len() as u64);
            assert_eq!(d.function_at(c.code.len() as u64), None);
        }
        let c = frames();
        let d = &c.debug;
        let f = func(d, "leaf");
        assert_eq!(f.params, ["a", "b"]);
        assert_eq!(f.locals, ["q"]);
        assert_eq!(d.function_at(f.entry), d.functions.iter().position(|g| g.name == "leaf"));
        // la source de leaf : sa méthode dans le module (fichier de l'objet)
        let src = d.source_of(d.function_at(f.entry).unwrap()).unwrap();
        assert!(src.starts_with("  VmFrames class >> leaf: a with: b ["), "{src}");
        assert!(src.trim_end().ends_with(']'), "{src}");
        // chaque instruction notée de leaf est à une ligne de sa méthode
        let (first, last) = (f.loc.line, f.end_line);
        for ip in f.entry..f.end {
            if let Some(l) = d.loc_at(ip) {
                assert!((first..=last).contains(&l.line), "{ip} : {l:?}");
            }
        }
    }

    #[test]
    fn frames_show_parameters_and_locals() {
        let c = frames();
        let mut vm = c.vm(4096).unwrap();
        assert_eq!(vm.run(), Err(crate::VmError::Trap(7)));
        let fr = c.debug.frames(&vm);
        // leaf, node, main!, puis le niveau principal du lieur
        let d = &c.debug;
        let names: Vec<&str> = fr
            .iter()
            .map(|f| f.function.map_or("?", |i| d.functions[i].name.as_str()))
            .collect();
        assert_eq!(&names[..3], ["leaf", "node", "main!"]);
        assert_eq!(d.functions[fr[0].function.unwrap()].name, "leaf");
        assert_eq!(fr[0].vars, [("a".into(), Some(5)), ("b".into(), Some(15)), ("q".into(), Some(20))]);
        assert_eq!(d.functions[fr[1].function.unwrap()].name, "node");
        assert_eq!(fr[1].vars, [("n".into(), Some(5)), ("m".into(), Some(15))]);
        assert!(d.frame_line(&fr[0]).starts_with("leaf+"), "{}", d.frame_line(&fr[0]));
        assert!(d.frame_line(&fr[0]).ends_with("a=5 b=15 q=20"), "{}", d.frame_line(&fr[0]));
        assert_eq!(c.detailed_backtrace(&vm).len(), fr.len());
    }

    #[test]
    fn encoding_round_trips_and_rejects_bad_data() {
        for c in [frames(), runtime()] {
            let bytes = c.debug.encode();
            assert_eq!(DebugInfo::decode(&bytes).unwrap(), c.debug);
            assert!(DebugInfo::decode(b"nope").is_err());
            for cut in [7, bytes.len() / 2, bytes.len() - 1] {
                assert!(DebugInfo::decode(&bytes[..cut]).is_err(), "{cut}");
            }
            let mut longer = bytes.clone();
            longer.push(0);
            assert_eq!(DebugInfo::decode(&longer), Err("trailing bytes".into()));
        }
        // un compte énorme est refusé sans allouer
        let mut huge = b"LDBG1\n".to_vec();
        huge.extend([0xff, 0xff, 0xff, 0xff, 0x0f]);
        assert_eq!(DebugInfo::decode(&huge), Err("bad count".into()));
    }
}
