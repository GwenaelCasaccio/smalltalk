//! Débogueur Lisp (plan du Lisp vivant, étape 7) : une session = un programme Lisp compilé avec
//! ses métadonnées, exécuté dans sa propre `Vm` (mémoire et code à lui) et piloté par des
//! commandes texte. Le même moteur sert à une VM imbriquée dans la VM hôte (`fs::DBG_OPEN`,
//! conteneur : rien de partagé avec l'hôte) et à un autre processus (`lisp --debug-server`, même
//! protocole sur l'entrée et la sortie ; `lisp --debug` pour une personne).
//!
//! Commandes (une par ligne) : `step` (instruction suivante d'une suite, en entrant dans les
//! appels), `next` (sans y entrer), `finish` (jusqu'au retour de la fonction en cours),
//! `continue` (jusqu'à un point d'arrêt ou la fin), `stepi` (une instruction de la VM),
//! `break source:ligne` / `break fonction`, `clear source:ligne` / `clear fonction` / `clear`,
//! `breaks`, `bt`, `locals [n]` (variables du cadre n, 0 = le plus interne), `print nom`
//! (variable du cadre 0, sinon globale), `list [n]` (source de la fonction en cours, ou autour de
//! la ligne n), `state`, `budget n`, `restart` (depuis le début, points d'arrêt gardés), `run [n]`
//! (exécution libre par tranches, VM enfants comprises : tests isolés ; `state budget` tant que ce
//! n'est pas fini). Le
//! programme est compilé sans inlining (`compile_for_debug`).
//!
//! Réponse : lignes `state raison` (`start`, `step`, `break`, `finish`, `halt`, `budget`,
//! `error message`), `at adresse<TAB>fonction<TAB>source<TAB>ligne` (`-` si inconnus),
//! `> texte` (sortie du programme depuis la commande précédente), `frame n<TAB>texte`,
//! `var nom<TAB>valeur` (`?` : case pas encore réservée), `value v`, `line n<TAB>marque<TAB>texte`
//! (marque `=>` ligne en cours, `*` point d'arrêt), `breakpoint spécification<TAB>adresses`,
//! `ok`, `error message`. Chaque commande d'exécution a un budget d'instructions (défaut
//! `DEFAULT_BUDGET`) : une boucle sans fin rend `state budget`, la commande suivante reprend.

use std::collections::{BTreeMap, HashSet};

use super::Compiled;
use super::debug::DebugInfo;
use crate::Out;
use crate::vm::{Status, Vm};

pub const DEFAULT_BUDGET: u64 = 10_000_000;
/// Attente réelle au plus d'une commande `run` dont la VM est garée.
const PARK_WAIT: std::time::Duration = std::time::Duration::from_millis(20);

#[derive(Debug, Clone, PartialEq, Eq)]
enum State {
    Ready,
    Halted,
    Failed(String),
}

pub struct Session {
    vm: Vm,
    /// Programme et taille de pile, pour `restart`.
    compiled: Option<(Compiled, usize)>,
    info: DebugInfo,
    /// Débuts des instructions des suites (table des lignes) : points où `step` s'arrête.
    starts: HashSet<u64>,
    /// Points d'arrêt : spécification → adresses.
    breaks: BTreeMap<String, Vec<u64>>,
    state: State,
    /// Sorties du programme déjà rendues (`Vm::log`).
    shown: usize,
    budget: u64,
}

/// Raison de l'arrêt d'une commande d'exécution.
enum Stop {
    Step,
    Break,
    Finish,
    Halt,
    Budget,
    Error(String),
}

impl Session {
    /// Compile `srcs` (noms et textes) et prépare l'exécution, arrêtée au début.
    pub fn open(srcs: &[(&str, &str)], heap_cells: u64, stack_cells: usize) -> Result<Session, String> {
        let opts = super::CompileOptions {
            heap_cells,
            prelude: true,
            spare_globals: 256,
        };
        let c: Compiled = super::compile_for_debug(srcs, &opts).map_err(|e| match e.span {
            Some(s) => format!("{}:{e}", super::source_name(srcs, &opts, s.file)),
            None => e.to_string(),
        })?;
        Session::new(c, stack_cells)
    }

    /// Session sur un programme déjà compilé (de préférence par `compile_for_debug`).
    pub fn new(c: Compiled, stack_cells: usize) -> Result<Session, String> {
        let mut vm = c.vm(stack_cells).map_err(|e| e.to_string())?;
        // pas à pas : l'interpréteur seul (pas de JIT)
        vm.set_jit(false);
        let mut s = Session::with_vm(vm, c.debug.clone());
        s.compiled = Some((c, stack_cells));
        s.skip_prelude();
        Ok(s)
    }

    /// Avance jusqu'à la première instruction d'une source qui n'est pas le prélude (le
    /// niveau principal du prélude initialise ses globales), sans s'arrêter aux points d'arrêt.
    fn skip_prelude(&mut self) {
        let prelude: HashSet<u32> = self
            .info
            .files
            .iter()
            .enumerate()
            .filter(|(_, f)| f.name == super::PRELUDE_NAME || f.name == super::DEBUGLIB_NAME)
            .map(|(i, _)| i as u32)
            .collect();
        if prelude.is_empty() {
            return;
        }
        let mut n = 0u64;
        while self.state == State::Ready && n < self.budget {
            let ip = self.vm.ip();
            if self.starts.contains(&ip) && self.info.loc_at(ip).is_some_and(|l| !prelude.contains(&l.file)) {
                return;
            }
            match self.vm.step() {
                Ok(Status::Halted) => self.state = State::Halted,
                Err(e) => self.state = State::Failed(e.to_string()),
                Ok(Status::Running | Status::Yielded | Status::Parked) => {}
            }
            n += 1;
        }
    }

    pub fn with_vm(vm: Vm, info: DebugInfo) -> Session {
        let starts = info.lines.iter().map(|(a, _)| *a).collect();
        Session {
            vm,
            compiled: None,
            info,
            starts,
            breaks: BTreeMap::new(),
            state: State::Ready,
            shown: 0,
            budget: DEFAULT_BUDGET,
        }
    }

    pub fn vm(&self) -> &Vm {
        &self.vm
    }

    /// Exécute une commande ; rend les lignes de la réponse.
    pub fn command(&mut self, line: &str) -> Vec<String> {
        let line = line.trim();
        let (cmd, arg) = line.split_once(' ').map_or((line, ""), |(c, a)| (c, a.trim()));
        match cmd {
            "step" | "s" => self.run(|_, _, _, at_start, _| at_start),
            "next" | "n" => self.run(|_, fp, start_fp, at_start, _| at_start && fp <= start_fp),
            "finish" | "f" => self.run(|_, fp, start_fp, _, _| fp < start_fp),
            "continue" | "c" => self.run(|_, _, _, _, _| false),
            "stepi" | "si" => self.run(|_, _, _, _, _| true),
            "run" => self.run_free(arg),
            "break" | "b" => self.set_break(arg),
            "clear" => self.clear_break(arg),
            "breaks" => self.list_breaks(),
            "bt" | "backtrace" => self.backtrace(),
            "locals" => self.locals(arg),
            "print" | "p" => self.print(arg),
            "list" | "l" => self.list(arg),
            "state" => self.status_lines("state"),
            "restart" => match &self.compiled {
                Some((c, cells)) => match c.vm(*cells) {
                    Ok(mut vm) => {
                        vm.set_jit(false);
                        self.vm = vm;
                        self.state = State::Ready;
                        self.shown = 0;
                        self.skip_prelude();
                        self.status_lines("start")
                    }
                    Err(e) => vec![format!("error {e}")],
                },
                None => vec!["error cannot restart".into()],
            },
            "budget" => match arg.parse::<u64>() {
                Ok(n) if n > 0 => {
                    self.budget = n;
                    vec!["ok".into()]
                }
                _ => vec!["error expected a positive number".into()],
            },
            "" => vec!["ok".into()],
            _ => vec![format!("error unknown command `{cmd}`")],
        }
    }

    fn reason(&self) -> String {
        match &self.state {
            State::Ready => "ready".into(),
            State::Halted => "halt".into(),
            State::Failed(m) => format!("error {m}"),
        }
    }

    /// `state …` et `at …` (et la sortie nouvelle).
    fn status_lines(&mut self, reason: &str) -> Vec<String> {
        let mut out = vec![if reason == "state" {
            format!("state {}", self.reason())
        } else {
            format!("state {reason}")
        }];
        out.extend(self.where_line());
        out.extend(self.new_output());
        out
    }

    fn where_line(&self) -> Option<String> {
        if self.state == State::Halted {
            return None;
        }
        // erreur : l'instruction fautive ; sinon la prochaine
        let ip = match self.state {
            State::Failed(_) => self.vm.ip().saturating_sub(1),
            _ => self.vm.ip(),
        };
        let f = self
            .info
            .function_at(ip)
            .map_or("-".to_string(), |i| self.info.functions[i].name.clone());
        let (file, line) = match self.info.loc_at(ip) {
            Some(l) => (
                self.info.files.get(l.file as usize).map_or("-".to_string(), |f| f.name.clone()),
                l.line.to_string(),
            ),
            None => ("-".into(), "-".into()),
        };
        Some(format!("at {ip}\t{f}\t{file}\t{line}"))
    }

    fn new_output(&mut self) -> Vec<String> {
        let log = self.vm.log();
        let mut bytes = Vec::new();
        for o in &log[self.shown.min(log.len())..] {
            match o {
                Out::Int(v) => bytes.extend_from_slice(format!("{v}\n").as_bytes()),
                Out::Char(c) => bytes.push(*c),
            }
        }
        self.shown = log.len();
        let text = String::from_utf8_lossy(&bytes).into_owned();
        let mut lines: Vec<String> = text.split('\n').map(|l| format!("> {l}")).collect();
        if text.ends_with('\n') || text.is_empty() {
            lines.pop();
        }
        lines
    }

    /// Exécute jusqu'à `stop(ip, fp, fp de départ, début d'instruction, nombre)` vrai, un point
    /// d'arrêt, la fin, une erreur ou le budget.
    fn run(&mut self, stop: impl Fn(u64, u64, u64, bool, u64) -> bool) -> Vec<String> {
        match &self.state {
            State::Halted => return self.status_lines("halt"),
            State::Failed(m) => {
                let m = m.clone();
                return self.status_lines(&format!("error {m}"));
            }
            State::Ready => {}
        }
        let start_fp = self.vm.fp();
        let breaks: HashSet<u64> = self.breaks.values().flatten().copied().collect();
        let mut n = 0u64;
        let why = loop {
            match self.vm.step() {
                Ok(Status::Halted) => {
                    self.state = State::Halted;
                    break Stop::Halt;
                }
                Err(e) => {
                    self.state = State::Failed(e.to_string());
                    break Stop::Error(e.to_string());
                }
                Ok(Status::Running | Status::Yielded | Status::Parked) => {}
            }
            n += 1;
            let ip = self.vm.ip();
            if breaks.contains(&ip) {
                break Stop::Break;
            }
            if stop(ip, self.vm.fp(), start_fp, self.starts.contains(&ip), n) {
                break if self.vm.fp() < start_fp { Stop::Finish } else { Stop::Step };
            }
            if n >= self.budget {
                break Stop::Budget;
            }
        };
        let reason = match why {
            Stop::Step => "step".to_string(),
            Stop::Break => "break".to_string(),
            Stop::Finish => "finish".to_string(),
            Stop::Halt => "halt".to_string(),
            Stop::Budget => "budget".to_string(),
            Stop::Error(m) => format!("error {m}"),
        };
        self.status_lines(&reason)
    }

    /// `run [n]` : exécution libre, sans points d'arrêt ni pas à pas, par tranches de la VM et de
    /// ses VM enfants (une copie `fs::VM_SPAWN` y tourne : tests isolés), au plus `n`
    /// instructions (défaut : le budget) ; rend `state budget` s'il reste à faire, aussi quand la
    /// VM attend (attente réelle courte : la commande ne bloque jamais longtemps).
    fn run_free(&mut self, arg: &str) -> Vec<String> {
        match &self.state {
            State::Halted => return self.status_lines("halt"),
            State::Failed(m) => {
                let m = m.clone();
                return self.status_lines(&format!("error {m}"));
            }
            State::Ready => {}
        }
        let limit = arg.parse::<u64>().ok().filter(|&n| n > 0).unwrap_or(self.budget);
        let mut n = 0u64;
        let reason = loop {
            match self.vm.run_slice_counted(crate::vm::DEFAULT_SLICE.min(limit - n)) {
                Ok((Status::Halted, _)) => {
                    self.state = State::Halted;
                    break "halt".to_string();
                }
                Err(e) => {
                    self.state = State::Failed(e.to_string());
                    break format!("error {e}");
                }
                Ok((Status::Parked, _)) => {
                    let t = self.vm.park_timeout().map_or(PARK_WAIT, |t| t.min(PARK_WAIT));
                    self.vm.wait_parked(Some(t));
                    break "budget".to_string();
                }
                Ok((_, k)) => n = n.saturating_add(k.max(1)),
            }
            if n >= limit {
                break "budget".to_string();
            }
        };
        self.status_lines(&reason)
    }

    /// Adresses d'un point d'arrêt : `source:ligne` (source par son nom, ou la fin de son
    /// chemin), sinon le nom d'une fonction (son entrée, dernière définition).
    fn resolve(&self, spec: &str) -> Result<Vec<u64>, String> {
        if let Some((file, line)) = spec.rsplit_once(':')
            && let Ok(line) = line.parse::<u32>()
        {
            let files: Vec<u32> = self
                .info
                .files
                .iter()
                .enumerate()
                .filter(|(_, f)| f.name == file || f.name.ends_with(&format!("/{file}")))
                .map(|(i, _)| i as u32)
                .collect();
            if files.is_empty() {
                return Err(format!("no source `{file}`"));
            }
            let addrs: Vec<u64> = self
                .info
                .lines
                .iter()
                .filter(|(_, l)| files.contains(&l.file) && l.line == line)
                .map(|(a, _)| *a)
                .collect();
            if addrs.is_empty() {
                return Err(format!("no code at {spec}"));
            }
            return Ok(addrs);
        }
        match self.info.functions.iter().rev().find(|f| f.name == spec) {
            Some(f) => Ok(vec![f.entry]),
            None => Err(format!("no function `{spec}`")),
        }
    }

    fn set_break(&mut self, spec: &str) -> Vec<String> {
        match self.resolve(spec) {
            Ok(addrs) => {
                let line = format!(
                    "breakpoint {spec}\t{}",
                    addrs.iter().map(|a| a.to_string()).collect::<Vec<_>>().join(" ")
                );
                self.breaks.insert(spec.to_string(), addrs);
                vec![line]
            }
            Err(m) => vec![format!("error {m}")],
        }
    }

    fn clear_break(&mut self, spec: &str) -> Vec<String> {
        if spec.is_empty() {
            self.breaks.clear();
            return vec!["ok".into()];
        }
        match self.breaks.remove(spec) {
            Some(_) => vec!["ok".into()],
            None => vec![format!("error no breakpoint `{spec}`")],
        }
    }

    fn list_breaks(&self) -> Vec<String> {
        let mut v: Vec<String> = self
            .breaks
            .iter()
            .map(|(s, a)| format!("breakpoint {s}\t{}", a.iter().map(|x| x.to_string()).collect::<Vec<_>>().join(" ")))
            .collect();
        v.push("ok".into());
        v
    }

    fn frames(&self) -> Vec<super::debug::Frame> {
        match self.state {
            State::Halted => Vec::new(),
            // en cours : le cadre le plus interne est à la prochaine instruction ; erreur : à
            // l'instruction fautive (la dernière exécutée)
            State::Ready => self.info.frames_at(&self.vm, Some(self.vm.ip())),
            State::Failed(_) => self.info.frames(&self.vm),
        }
    }

    fn backtrace(&self) -> Vec<String> {
        let mut v: Vec<String> = self
            .frames()
            .iter()
            .enumerate()
            .map(|(i, f)| format!("frame {i}\t{}", self.info.frame_line(f)))
            .collect();
        v.push("ok".into());
        v
    }

    fn locals(&self, arg: &str) -> Vec<String> {
        let n: usize = arg.parse().unwrap_or(0);
        match self.frames().get(n) {
            Some(f) => {
                let mut v: Vec<String> = f
                    .vars
                    .iter()
                    .map(|(name, val)| format!("var {name}\t{}", val.map_or("?".to_string(), |x| x.to_string())))
                    .collect();
                v.push("ok".into());
                v
            }
            None => vec![format!("error no frame {n}")],
        }
    }

    fn print(&self, name: &str) -> Vec<String> {
        if let Some(f) = self.frames().first()
            && let Some((_, v)) = f.vars.iter().rev().find(|(n, _)| n == name)
        {
            return vec![v.map_or("value ?".to_string(), |x| format!("value {x}"))];
        }
        match self.info.globals.iter().rposition(|g| g.name == name) {
            Some(cell) => match self.vm.cell(cell as u64) {
                Ok(v) => vec![format!("value {}", v as i64)],
                Err(e) => vec![format!("error {e}")],
            },
            None => vec![format!("error unknown variable `{name}`")],
        }
    }

    /// Source de la fonction en cours (ou autour de la ligne `n` de sa source).
    fn list(&self, arg: &str) -> Vec<String> {
        let ip = match self.state {
            State::Failed(_) => self.vm.ip().saturating_sub(1),
            _ => self.vm.ip(),
        };
        let Some(at) = self.info.loc_at(ip) else {
            return vec!["error no source here".into()];
        };
        let Some(file) = self.info.files.get(at.file as usize) else {
            return vec!["error no source here".into()];
        };
        let lines: Vec<&str> = file.text.lines().collect();
        let (from, to) = match (arg.parse::<u32>(), self.info.function_at(ip).map(|i| &self.info.functions[i])) {
            (Ok(n), _) => (n.saturating_sub(5).max(1), n + 5),
            (_, Some(f)) if f.loc.line > 0 => (f.loc.line, f.end_line.max(f.loc.line)),
            _ => (at.line.saturating_sub(5).max(1), at.line + 5),
        };
        let bps: HashSet<u32> = self
            .breaks
            .values()
            .flatten()
            .filter_map(|a| self.info.loc_at(*a))
            .filter(|l| l.file == at.file)
            .map(|l| l.line)
            .collect();
        let mut v: Vec<String> = (from..=to.min(lines.len() as u32))
            .map(|n| {
                let mark = if n == at.line && self.state != State::Halted {
                    "=>"
                } else if bps.contains(&n) {
                    "*"
                } else {
                    ""
                };
                format!("line {n}\t{mark}\t{}", lines[n as usize - 1])
            })
            .collect();
        v.push("ok".into());
        v
    }
}

impl crate::vm::Debuggee for Session {
    fn command(&mut self, line: &str) -> Vec<String> {
        Session::command(self, line)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PROG: &str = "(define (add a b)
  (let ((s (+ a b)))
    (print s)
    s))
(define (loop-sum n)
  (let ((t 0) (i 0))
    (while (< i n)
      (set! t (add t i))
      (set! i (+ i 1)))
    (return t)))
(define total 0)
(set! total (loop-sum 3))
(print (/ total 0))
";

    fn session() -> Session {
        Session::open(&[("p.lisp", PROG)], 1 << 14, 1 << 14).unwrap()
    }

    fn first(s: &mut Session, cmd: &str) -> String {
        s.command(cmd).into_iter().next().unwrap()
    }

    /// (raison, fonction, ligne) après une commande.
    fn stop(s: &mut Session, cmd: &str) -> (String, String, String) {
        let r = s.command(cmd);
        let state = r[0].strip_prefix("state ").unwrap().to_string();
        let at = r
            .iter()
            .find(|l| l.starts_with("at "))
            .map_or(vec!["-".to_string(); 4], |l| l[3..].split('\t').map(String::from).collect());
        (state, at[1].clone(), at[3].clone())
    }

    #[test]
    fn starts_at_the_first_user_statement() {
        let mut s = session();
        assert_eq!(stop(&mut s, "state"), ("ready".into(), "main".into(), "11".into()));
    }

    #[test]
    fn step_next_finish_and_breakpoints() {
        let mut s = session();
        // step entre dans loop-sum (son entrée porte la ligne du define)
        assert_eq!(stop(&mut s, "step"), ("step".into(), "main".into(), "12".into()));
        assert_eq!(stop(&mut s, "step").1, "loop-sum");
        // next ne descend pas dans add
        let mut lines = Vec::new();
        for _ in 0..4 {
            let (_, f, l) = stop(&mut s, "next");
            assert_eq!(f, "loop-sum");
            lines.push(l);
        }
        // les deux liaisons du let (ligne 6) sont deux instructions ; l'appel à add (ligne 8) est
        // passé d'un coup
        assert_eq!(lines, ["6", "6", "7", "8"]);
        assert_eq!(stop(&mut s, "next"), ("step".into(), "loop-sum".into(), "9".into()));
        // point d'arrêt sur une fonction, puis sur une ligne
        assert!(first(&mut s, "break add").starts_with("breakpoint add\t"));
        assert_eq!(stop(&mut s, "continue"), ("break".into(), "add".into(), "1".into()));
        assert_eq!(s.command("locals"), ["var a\t0", "var b\t1", "var s\t?", "ok"]);
        // finish : retour dans loop-sum, après l'appel
        assert_eq!(stop(&mut s, "finish").0, "finish");
        assert_eq!(first(&mut s, "print t"), "value 0");
        assert_eq!(first(&mut s, "clear add"), "ok");
        assert!(first(&mut s, "break p.lisp:9").starts_with("breakpoint p.lisp:9\t"));
        assert_eq!(stop(&mut s, "continue"), ("break".into(), "loop-sum".into(), "9".into()));
        assert_eq!(first(&mut s, "print t"), "value 1");
        assert_eq!(s.command("breaks"), [s.command("breaks")[0].clone(), "ok".to_string()]);
        // la sortie du programme arrive avec la réponse (add(1, 2) affiche 3 avant l'arrêt)
        let r = s.command("continue");
        assert_eq!(r, ["state break", &r[1], "> 3"]);
        assert_eq!(first(&mut s, "clear"), "ok");
        // erreur : arrêtée sur l'instruction fautive, inspectable, ne repart pas
        let r = s.command("continue");
        assert_eq!(r[0], "state error division by zero");
        assert!(r[1].starts_with("at ") && r[1].ends_with("\tmain\tp.lisp\t13"), "{}", r[1]);
        assert_eq!(first(&mut s, "print total"), "value 3");
        assert_eq!(first(&mut s, "step"), "state error division by zero");
        // restart : depuis le début, points d'arrêt gardés
        s.command("break add");
        assert_eq!(stop(&mut s, "restart"), ("start".into(), "main".into(), "11".into()));
        assert_eq!(stop(&mut s, "continue").1, "add");
    }

    #[test]
    fn listing_backtrace_and_errors() {
        let mut s = session();
        s.command("break p.lisp:3");
        s.command("continue");
        let l = s.command("list");
        assert_eq!(
            &l[..4],
            [
                "line 1\t\t(define (add a b)",
                "line 2\t\t  (let ((s (+ a b)))",
                "line 3\t=>\t    (print s)",
                "line 4\t\t    s))"
            ]
        );
        let bt = s.command("bt");
        assert!(
            bt[0].starts_with("frame 0\tadd+") && bt[0].ends_with("(p.lisp:3) a=0 b=0 s=0"),
            "{}",
            bt[0]
        );
        assert!(bt[1].starts_with("frame 1\tloop-sum+"), "{}", bt[1]);
        assert!(bt[2].starts_with("frame 2\tmain+"), "{}", bt[2]);
        assert_eq!(s.command("locals 1")[0], "var n\t3");
        assert_eq!(first(&mut s, "locals 9"), "error no frame 9");
        assert_eq!(first(&mut s, "break nope"), "error no function `nope`");
        assert_eq!(first(&mut s, "break p.lisp:99"), "error no code at p.lisp:99");
        assert_eq!(first(&mut s, "break q.lisp:1"), "error no source `q.lisp`");
        assert_eq!(first(&mut s, "clear nope"), "error no breakpoint `nope`");
        assert_eq!(first(&mut s, "print nope"), "error unknown variable `nope`");
        assert_eq!(first(&mut s, "frob"), "error unknown command `frob`");
        assert_eq!(first(&mut s, "budget x"), "error expected a positive number");
        assert!(
            Session::open(&[("e.lisp", "(+ 1 nope)")], 1024, 1024)
                .err()
                .unwrap()
                .starts_with("e.lisp:1:6:")
        );
    }

    #[test]
    fn a_runaway_loop_stops_at_the_budget_and_resumes() {
        let mut s = Session::open(&[("w.lisp", "(define n 0)\n(while 1 (set! n (+ n 1)))\n")], 1024, 1024).unwrap();
        assert_eq!(first(&mut s, "budget 1000"), "ok");
        assert_eq!(first(&mut s, "continue"), "state budget");
        let a: i64 = first(&mut s, "print n")[6..].parse().unwrap();
        s.command("continue");
        let b: i64 = first(&mut s, "print n")[6..].parse().unwrap();
        assert!(a > 0 && b > a, "{a} {b}");
        // stepi : une instruction
        let ip0 = s.vm().ip();
        s.command("stepi");
        assert_ne!(s.vm().ip(), ip0);
    }

    #[test]
    fn a_finished_program_reports_halt() {
        let mut s = Session::open(&[("h.lisp", "(print 1)\n")], 1024, 1024).unwrap();
        assert_eq!(s.command("continue"), ["state halt", "> 1"]);
        assert_eq!(s.command("bt"), ["ok"]);
        assert_eq!(s.command("state"), ["state halt"]);
    }

    #[test]
    fn run_serves_child_vms_so_tests_are_isolated() {
        // `run` : par tranches, copies de la VM comprises ; une erreur ne fait échouer que son test
        let src = "(define (test-a) (expect-eq 1 1))
(define (test-b) (expect-eq (/ 1 0) 2))
(define (f) (/ 1 0))
(define (test-c)
  (expect-error \"division\" f))
";
        let run = (
            "<run>",
            "(set! tr-verbose 1)(test-run!)
",
        );
        let mut s = Session::open(&[("t.lisp", src), crate::lang::TESTLIB, run], 1 << 16, 1 << 16).unwrap();
        let mut out = Vec::new();
        for _ in 0..1000 {
            let r = s.command("run 100000");
            let done = r[0] != "state budget";
            out.extend(r.into_iter().filter(|l| l.starts_with("> ")));
            if done {
                break;
            }
        }
        assert_eq!(
            out,
            [
                "> PASS test-a",
                "> FAIL test-b",
                ">   runtime error: division by zero",
                ">     #0 test-b+2 (t.lisp:2)",
                "> PASS test-c",
                "> 3 tests, 2 expectations: 1 failed"
            ]
        );
        assert_eq!(s.command("run"), ["state halt"]);
    }
}
