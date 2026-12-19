//! Métadonnées de débogage d'un programme compilé : sources, fonctions (paramètres, locaux,
//! position, dépendances d'inlining et de pliage), table des lignes, globales, structures.
//! Elles ne changent rien au code produit. `encode`/`decode` donnent un format binaire simple
//! (entiers LEB128, chaînes préfixées par leur longueur) destiné à être relu par le programme
//! lui-même (Lisp, puis Smalltalk par des miroirs).

use super::ast::{FieldTy, Loc, StructDef, Ty};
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
        let mut files: Vec<std::collections::BTreeMap<u32, bool>> = vec![Default::default(); self.files.len()];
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
    use crate::lang::{CompileOptions, Compiled, compile_named};

    fn opts() -> CompileOptions {
        CompileOptions {
            heap_cells: 256,
            prelude: false,
            spare_globals: 0,
        }
    }

    fn compiled(src: &str) -> Compiled {
        compile_named(&[("prog.lisp", src)], &opts()).unwrap()
    }

    fn func<'a>(d: &'a DebugInfo, name: &str) -> &'a FunctionInfo {
        d.functions.iter().find(|f| f.name == name).unwrap()
    }

    #[test]
    fn positions_do_not_change_the_code() {
        let a = compiled("(define (f x) (let ((y (* x 2))) (while (< y 9) (set! y (+ y 1))) y)) (print (f 2))");
        let b = compiled(
            "; commentaire\n\n(define (f x)\n  (let ((y (* x 2)))\n    (while (< y 9)\n      (set! y (+ y 1)))\n    y))\n\n(print (f 2))\n",
        );
        assert_eq!(a.code, b.code);
        assert_ne!(a.debug.lines, b.debug.lines);
        // même code avec le prélude, plusieurs sources : compile_many et compile_named
        let src = "(define (g) (strlen \"abc\")) (print (g))";
        let many = crate::lang::compile_many(&[src], &CompileOptions::default()).unwrap();
        let named = compile_named(&[("x.lisp", src)], &CompileOptions::default()).unwrap();
        assert_eq!(many.code, named.code);
        assert_eq!(named.debug.files[0].name, crate::lang::PRELUDE_NAME);
        assert_eq!(named.debug.files[1].name, crate::lang::DEBUGLIB_NAME);
        assert_eq!(named.debug.files[2].name, "x.lisp");
    }

    #[test]
    fn functions_lines_and_sources() {
        let src = "(define (add a b)\n  (return (+ a b)))\n(define (f x)\n  (let ((t (add x 1)))\n    (print t)\n    t))\n(f 4)\n";
        let c = compiled(src);
        let d = &c.debug;
        assert_eq!(d.functions.len(), c.symbols.len());
        for (f, (name, entry)) in d.functions.iter().zip(&c.symbols) {
            assert_eq!((&f.name, f.entry), (name, *entry));
            assert!(f.entry < f.end);
        }
        // fonctions contiguës, la dernière va jusqu'au bout du code
        for w in d.functions.windows(2) {
            assert_eq!(w[0].end, w[1].entry);
        }
        assert_eq!(d.functions.last().unwrap().end, c.code.len() as u64);
        let f = func(d, "f");
        assert_eq!(f.params, ["x"]);
        assert_eq!(f.locals, ["t"]);
        assert_eq!((f.loc.line, f.end_line), (3, 6));
        assert_eq!(
            d.source_of(d.function_at(f.entry).unwrap()).unwrap(),
            "(define (f x)\n  (let ((t (add x 1)))\n    (print t)\n    t))"
        );
        assert_eq!(func(d, "add").params, ["a", "b"]);
        // chaque instruction de f est à une ligne de f (l'entrée : celle du define) ; l'appel à
        // add est à la ligne 4
        let lines: Vec<u32> = (f.entry..f.end).map(|ip| d.loc_at(ip).unwrap().line).collect();
        assert!(lines.iter().all(|l| (3..=6).contains(l)), "{lines:?}");
        assert_eq!(lines[0], 3);
        let call = (f.entry..f.end)
            .find(|&ip| matches!(c.code[ip as usize], crate::Instr::Call { .. }))
            .unwrap();
        assert_eq!(d.loc_at(call).map(|l| l.line), Some(4));
        assert_eq!(d.describe(d.loc_at(call).unwrap()), "prog.lisp:4");
        // le niveau principal : ligne 7 ; hors du code : rien
        let main_call = (0..d.functions[0].end)
            .rev()
            .find(|&ip| matches!(c.code[ip as usize], crate::Instr::Call { .. }))
            .unwrap();
        assert_eq!(d.loc_at(main_call).map(|l| l.line), Some(7));
        assert_eq!(d.function_at(c.code.len() as u64), None);
    }

    #[test]
    fn globals_structs_and_dependencies() {
        let src = "(struct pt x (y i32)) (struct seg (a pt) (b pt) (tag u8))
                   (define k 10) (define v 1) (set! v 2)
                   (let ((h 5)) (print h))
                   (define (base n) (+ n k))
                   (define (mid n) (* (base n) n))
                   (define (top n) (mid (+ n 1)))
                   (print (top 1))";
        let c = compiled(src);
        let d = &c.debug;
        let names: Vec<(&str, bool, bool)> = d.globals.iter().map(|g| (g.name.as_str(), g.hidden, g.folded)).collect();
        assert_eq!(names, [("k", false, true), ("v", false, false), ("h", true, false)]);
        assert_eq!(d.globals.iter().map(|g| g.addr).collect::<Vec<_>>(), [0, 8, 16]);
        let seg = d.structs.iter().find(|s| s.name == "seg").unwrap();
        assert_eq!((seg.size, seg.align), (40, 8));
        assert_eq!(
            seg.fields,
            [
                ("a".into(), 0, FieldTy::Struct("pt".into())),
                ("b".into(), 16, FieldTy::Struct("pt".into())),
                ("tag".into(), 32, FieldTy::Prim(Ty::U8))
            ]
        );
        assert_eq!(d.structs[0].fields[1], ("y".into(), 8, FieldTy::Prim(Ty::I32)));
        // inlining transitif : top a recopié mid, qui avait recopié base (qui avait plié k)
        let ix = |n: &str| d.functions.iter().position(|f| f.name == n).unwrap();
        assert_eq!(func(d, "mid").inlined, [ix("base")]);
        let mut top = func(d, "top").inlined.clone();
        top.sort();
        let mut want = vec![ix("base"), ix("mid")];
        want.sort();
        assert_eq!(top, want);
        for f in ["base", "mid", "top"] {
            assert_eq!(func(d, f).folded, [0], "{f}");
        }
        // locaux ajoutés par l'inlining : nommés d'après l'appelé (n lu deux fois par mid : un local)
        assert!(
            func(d, "top").locals.iter().any(|l| l == "mid/arg:n"),
            "{:?}",
            func(d, "top").locals
        );
    }

    #[test]
    fn frames_show_parameters_and_locals() {
        let src = "(define (leaf a b)\n  (let ((q (+ a b)))\n    (trap 7)\n    (return q)))\n(define (node n)\n  (let ((m (* n 3)))\n    (return (leaf n m))))\n(node 5)\n";
        let c = compiled(src);
        let mut vm = c.vm(4096).unwrap();
        assert_eq!(vm.run(), Err(crate::VmError::Trap(7)));
        let fr = c.debug.frames(&vm);
        assert_eq!(fr.len(), 3);
        let d = &c.debug;
        assert_eq!(d.functions[fr[0].function.unwrap()].name, "leaf");
        assert_eq!(fr[0].vars, [("a".into(), Some(5)), ("b".into(), Some(15)), ("q".into(), Some(20))]);
        assert_eq!(fr[0].loc.map(|l| l.line), Some(3));
        assert_eq!(fr[1].vars, [("n".into(), Some(5)), ("m".into(), Some(15))]);
        assert_eq!(fr[1].loc.map(|l| l.line), Some(7));
        assert_eq!(fr[2].function, Some(0));
        assert!(d.frame_line(&fr[0]).starts_with("leaf+"), "{}", d.frame_line(&fr[0]));
        assert!(
            d.frame_line(&fr[0]).ends_with("(prog.lisp:3) a=5 b=15 q=20"),
            "{}",
            d.frame_line(&fr[0])
        );
        assert_eq!(c.detailed_backtrace(&vm).len(), 3);
    }

    #[test]
    fn locals_not_yet_reserved_have_no_value() {
        // erreur dans un argument, avant l'appel : le cadre appelé n'existe pas encore ; erreur
        // pendant le calcul d'un local : les cases réservées sont lisibles
        let c = compiled("(define (f x)\n  (let ((a (/ x 0)) (b 2))\n    (return (+ a b))))\n(f 1)\n");
        let mut vm = c.vm(4096).unwrap();
        assert_eq!(vm.run(), Err(crate::VmError::DivByZero));
        let fr = c.debug.frames(&vm);
        assert_eq!(fr[0].vars[0], ("x".into(), Some(1)));
        assert_eq!(fr[0].vars.len(), 3);
        // au plus FRAME_VARS variables affichées
        let many: Vec<String> = (0..20).map(|i| format!("(v{i} {i})")).collect();
        let c = compiled(&format!(
            "(define (g)\n  (let ({})\n    (trap 1)\n    (return 0)))\n(g)\n",
            many.join(" ")
        ));
        let mut vm = c.vm(4096).unwrap();
        assert!(vm.run().is_err());
        let line = c.debug.frame_line(&c.debug.frames(&vm)[0]);
        assert!(line.ends_with("v15=15 …(+4)"), "{line}");
    }

    #[test]
    fn encoding_round_trips_and_rejects_bad_data() {
        let c = compile_named(
            &[
                ("a.lisp", "(struct s (x u16) (y i8)) (define (f p) (s-x p)) (print 1)"),
                ("b.lisp", "(let ((z 1)) (print z))"),
            ],
            &CompileOptions::default(),
        )
        .unwrap();
        let bytes = c.debug.encode();
        assert_eq!(DebugInfo::decode(&bytes).unwrap(), c.debug);
        assert!(DebugInfo::decode(b"nope").is_err());
        for cut in [7, bytes.len() / 2, bytes.len() - 1] {
            assert!(DebugInfo::decode(&bytes[..cut]).is_err(), "{cut}");
        }
        let mut longer = bytes.clone();
        longer.push(0);
        assert_eq!(DebugInfo::decode(&longer), Err("trailing bytes".into()));
        // un compte énorme est refusé sans allouer
        let mut huge = b"LDBG1\n".to_vec();
        huge.extend([0xff, 0xff, 0xff, 0xff, 0x0f]);
        assert_eq!(DebugInfo::decode(&huge), Err("bad count".into()));
    }
}
