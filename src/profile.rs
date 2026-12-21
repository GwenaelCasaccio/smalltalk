//! Profileur : exécute la VM pas à pas et attribue chaque instruction à la fonction (symbole) qui
//! la contient. Le comptage commence au premier appel de la fonction `start` si elle est donnée
//! et existe (la CLI `st` appelle `profile-start!` après le chargement du noyau), sinon dès le
//! début.

use std::fmt;

use crate::{Instr, Status, Vm, VmError};

/// Résultat d'un profil.
#[derive(Debug, Default, Clone)]
pub struct Profile {
    /// Instructions comptées.
    pub total: u64,
    /// Par fonction : (nom, instructions propres, appels reçus), triées par instructions.
    pub functions: Vec<(String, u64, u64)>,
    /// Par mnémonique : (nom, nombre), triées.
    pub instructions: Vec<(String, u64)>,
}

fn mnemonic(i: &Instr) -> String {
    i.to_string().split_whitespace().next().unwrap_or("?").to_string()
}

/// Exécute `vm` jusqu'à l'arrêt (ou l'erreur) en profilant ; `symbols` = (nom, adresse d'entrée).
pub fn run_profiled(vm: &mut Vm, symbols: &[(String, u64)], start: Option<&str>) -> (Result<(), VmError>, Profile) {
    run_profiled_window(vm, symbols, start, None)
}

/// Idem, en ne comptant (après `start`) qu'entre les appels de deux fonctions `window` = (entrée,
/// sortie), imbriqués : `st --profile-evals`, l'exécution des do-it seulement, sans la compilation
/// des fichiers chargés (`profile-run-enter!` / `profile-run-leave!` autour de `st-run-method`).
pub fn run_profiled_window(
    vm: &mut Vm,
    symbols: &[(String, u64)],
    start: Option<&str>,
    window: Option<(&str, &str)>,
) -> (Result<(), VmError>, Profile) {
    let mut syms: Vec<(String, u64)> = symbols.to_vec();
    syms.sort_by_key(|s| s.1);
    let n = vm.code().len();
    // fonction et mnémonique de chaque adresse, calculées une fois
    let mut owner = vec![0usize; n];
    let mut j = 0;
    for (addr, o) in owner.iter_mut().enumerate() {
        while j + 1 < syms.len() && syms[j + 1].1 <= addr as u64 {
            j += 1;
        }
        *o = j;
    }
    let mut names: Vec<String> = Vec::new();
    let kind: Vec<usize> = vm
        .code()
        .iter()
        .map(|i| {
            let m = mnemonic(i);
            names.iter().position(|x| *x == m).unwrap_or_else(|| {
                names.push(m);
                names.len() - 1
            })
        })
        .collect();
    let start_addr = start.and_then(|s| syms.iter().find(|x| x.0 == s)).map(|x| x.1);
    let mut counting = start_addr.is_none();
    let addr_of = |name: &str| syms.iter().find(|x| x.0 == name).map(|x| x.1);
    let enter_addr = window.and_then(|w| addr_of(w.0));
    let leave_addr = window.and_then(|w| addr_of(w.1));
    // profondeur des fenêtres ouvertes (sans fenêtre : toujours ouverte)
    let mut depth: u64 = if window.is_some() { 0 } else { 1 };
    let mut own = vec![0u64; syms.len().max(1)];
    let mut calls = vec![0u64; syms.len().max(1)];
    let mut kinds = vec![0u64; names.len()];
    let mut total = 0u64;
    let mut added = 0u64;
    let result = loop {
        let ip = vm.ip();
        if !counting && Some(ip) == start_addr {
            counting = true;
        }
        if counting && window.is_some() {
            if Some(ip) == enter_addr {
                depth += 1;
            } else if Some(ip) == leave_addr {
                depth = depth.saturating_sub(1);
            }
        }
        let counting = counting && depth > 0;
        if counting && (ip as usize) < n {
            let f = owner[ip as usize];
            own[f] += 1;
            kinds[kind[ip as usize]] += 1;
            total += 1;
            if let Instr::Call { addr, .. } = vm.code()[ip as usize]
                && (addr as usize) < n
            {
                calls[owner[addr as usize]] += 1;
            }
        } else if counting && let Some(&i) = vm.code().get(ip as usize) {
            // code ajouté à l'exécution (unités compilées, méthodes Smalltalk traduites)
            added += 1;
            total += 1;
            let m = mnemonic(&i);
            match names.iter().position(|x| *x == m) {
                Some(k) => kinds[k] += 1,
                None => {
                    names.push(m);
                    kinds.push(1);
                }
            }
        }
        match vm.step() {
            Ok(Status::Halted) => break Ok(()),
            Ok(Status::Running | Status::Yielded | Status::Parked) => {}
            Err(e) => break Err(e),
        }
    };
    let mut functions: Vec<(String, u64, u64)> = syms
        .iter()
        .enumerate()
        .filter(|(i, _)| own[*i] > 0 || calls[*i] > 0)
        .map(|(i, s)| (s.0.clone(), own[i], calls[i]))
        .collect();
    if added > 0 {
        functions.push(("(code ajouté)".to_string(), added, 0));
    }
    functions.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let mut instructions: Vec<(String, u64)> = names.into_iter().zip(kinds).filter(|x| x.1 > 0).collect();
    instructions.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    (
        result,
        Profile {
            total,
            functions,
            instructions,
        },
    )
}

/// Profil d'un programme Lisp au format callgrind (KCachegrind, `callgrind_annotate`) : fonctions
/// et lignes des sources d'après les métadonnées de débogage, coût propre par ligne, appels (nombre,
/// coût cumulé ; un appel récursif n'ajoute son coût qu'à l'appel le plus externe). Exécution pas à
/// pas comme `run_profiled`, comptage à partir du premier passage en `start` s'il est donné.
pub fn run_callgrind(vm: &mut Vm, debug: &crate::lang::debug::DebugInfo, start: Option<u64>, cmd: &str) -> (Result<(), VmError>, String) {
    run_callgrind_with(vm, debug, start, cmd, &std::collections::HashMap::new())
}

/// Noms Smalltalk des fonctions du runtime écrit en Smalltalk système (épique #299, étape 9) :
/// pour chaque fichier `boot/Module` (module de l'objet de l'amorçage, dont le texte est le source du
/// module), nom Lisp -> `Module>>sélecteur`, lus dans le source (`Module class >> sélecteur [` puis
/// `<lisp: 'nom'>`).
pub fn system_names(debug: &crate::lang::debug::DebugInfo) -> std::collections::HashMap<String, String> {
    let mut names = std::collections::HashMap::new();
    for f in debug.files.iter().filter(|f| f.name.starts_with("boot/")) {
        let module = &f.name[5..];
        let header = format!("{module} class >> ");
        let mut selector: Option<String> = None;
        for line in f.text.lines() {
            let t = line.trim_start();
            if let Some(rest) = t.strip_prefix(&header) {
                let head = rest.split('[').next().unwrap_or("");
                let words: Vec<&str> = head.split_whitespace().collect();
                let keywords: String = words.iter().filter(|w| w.ends_with(':')).copied().collect();
                selector = Some(if keywords.is_empty() {
                    words.first().unwrap_or(&"").to_string()
                } else {
                    keywords
                });
            } else if let (Some(sel), Some(rest)) = (&selector, t.strip_prefix("<lisp: '")) {
                if let Some(end) = rest.find("'>") {
                    names.insert(rest[..end].to_string(), format!("{module}>>{sel}"));
                }
                selector = None;
            }
        }
    }
    names
}

/// `run_callgrind`, les fichiers renommés par `paths` (nom des métadonnées -> chemin écrit dans le
/// profil : la CLI y met les sources des modules du runtime, écrits à côté du profil) ; une fonction
/// d'un module du runtime est nommée `Module>>sélecteur (nom-lisp)`.
pub fn run_callgrind_with(
    vm: &mut Vm,
    debug: &crate::lang::debug::DebugInfo,
    start: Option<u64>,
    cmd: &str,
    paths: &std::collections::HashMap<String, String>,
) -> (Result<(), VmError>, String) {
    use std::collections::HashMap;
    let system = system_names(debug);
    let n = vm.code().len();
    let nf = debug.functions.len();
    // fonction (nf = code sans métadonnées) et ligne de chaque adresse
    let owner: Vec<usize> = (0..n as u64).map(|ip| debug.function_at(ip).unwrap_or(nf)).collect();
    let line: Vec<u32> = (0..n as u64).map(|ip| debug.loc_at(ip).map_or(0, |l| l.line)).collect();
    let mut counting = start.is_none();
    let mut own: HashMap<(usize, u32), u64> = HashMap::new();
    // (appelant, ligne, appelé) -> (nombre, coût cumulé)
    let mut calls: HashMap<(usize, u32, usize), (u64, u64)> = HashMap::new();
    let mut order: Vec<usize> = Vec::new();
    let mut seen = vec![false; nf + 1];
    // cadres suivis : (appelé, appelant, ligne de l'appel, fp de l'appelé, total à l'entrée)
    let mut stack: Vec<(usize, usize, u32, u64, u64)> = Vec::new();
    let mut active = vec![0u32; nf + 1];
    let mut total = 0u64;
    let fn_of = |ip: u64| if (ip as usize) < n { owner[ip as usize] } else { nf };
    let result = loop {
        let ip = vm.ip();
        if !counting && Some(ip) == start {
            counting = true;
        }
        let (f, l) = (fn_of(ip), if (ip as usize) < n { line[ip as usize] } else { 0 });
        let is_call = matches!(vm.code().get(ip as usize), Some(Instr::Call { .. } | Instr::CallIndirect { .. }));
        let fp0 = vm.fp();
        if counting {
            total += 1;
            *own.entry((f, l)).or_insert(0) += 1;
            if !seen[f] {
                seen[f] = true;
                order.push(f);
            }
        }
        let r = vm.step();
        if counting {
            let fp = vm.fp();
            if is_call && fp > fp0 {
                let g = fn_of(vm.ip());
                if !seen[g] {
                    seen[g] = true;
                    order.push(g);
                }
                active[g] += 1;
                stack.push((g, f, l, fp, total));
            }
            while stack.last().is_some_and(|t| t.3 > fp) {
                let (g, c, cl, _, t0) = stack.pop().unwrap();
                active[g] -= 1;
                let e = calls.entry((c, cl, g)).or_insert((0, 0));
                e.0 += 1;
                if active[g] == 0 {
                    e.1 += total - t0;
                }
            }
        }
        match r {
            Ok(Status::Halted) => break Ok(()),
            Ok(Status::Running | Status::Yielded | Status::Parked) => {}
            Err(e) => break Err(e),
        }
    };
    while let Some((g, c, cl, _, t0)) = stack.pop() {
        active[g] -= 1;
        let e = calls.entry((c, cl, g)).or_insert((0, 0));
        e.0 += 1;
        if active[g] == 0 {
            e.1 += total - t0;
        }
    }
    // écriture
    let name = |f: usize| {
        debug
            .functions
            .get(f)
            .map_or("(code ajouté)".to_string(), |x| match system.get(&x.name) {
                Some(st) => format!("{st} ({})", x.name),
                None => x.name.clone(),
            })
    };
    let file = |f: usize| {
        debug
            .functions
            .get(f)
            .and_then(|x| debug.files.get(x.loc.file as usize))
            .map_or("???".to_string(), |x| paths.get(&x.name).cloned().unwrap_or_else(|| x.name.clone()))
    };
    let first = |f: usize| debug.functions.get(f).map_or(0, |x| x.loc.line);
    let mut fl_ids: HashMap<String, usize> = HashMap::new();
    let mut fn_ids: HashMap<usize, usize> = HashMap::new();
    let mut out = String::new();
    let mut fl = |s: &str, out: &mut String| {
        let k = fl_ids.len() + 1;
        match fl_ids.get(s) {
            Some(i) => out.push_str(&format!("({i})")),
            None => {
                fl_ids.insert(s.to_string(), k);
                out.push_str(&format!("({k}) {s}"));
            }
        }
    };
    out.push_str(&format!(
        "# callgrind format\nversion: 1\ncreator: lisp-profiler\ncmd: {cmd}\npositions: line\nevents: Instr\nsummary: {total}\n"
    ));
    // appelant -> ((ligne, appelé), (nombre, coût cumulé))
    type Calls = Vec<((u32, usize), (u64, u64))>;
    let mut by_caller: HashMap<usize, Calls> = HashMap::new();
    for (&(c, l, g), &v) in &calls {
        by_caller.entry(c).or_default().push(((l, g), v));
    }
    for &f in &order {
        out.push_str("\nfl=");
        fl(&file(f), &mut out);
        let k = fn_ids.len() + 1;
        match fn_ids.get(&f) {
            Some(i) => out.push_str(&format!("\nfn=({i})\n")),
            None => {
                fn_ids.insert(f, k);
                out.push_str(&format!("\nfn=({k}) {}\n", name(f)));
            }
        }
        let mut lines: Vec<(u32, u64)> = own.iter().filter(|(k, _)| k.0 == f).map(|(k, v)| (k.1, *v)).collect();
        lines.sort();
        for (l, v) in lines {
            out.push_str(&format!("{l} {v}\n"));
        }
        let mut cs = by_caller.remove(&f).unwrap_or_default();
        cs.sort();
        for ((l, g), (count, cost)) in cs {
            out.push_str("cfl=");
            fl(&file(g), &mut out);
            let k = fn_ids.len() + 1;
            match fn_ids.get(&g) {
                Some(i) => out.push_str(&format!("\ncfn=({i})\n")),
                None => {
                    fn_ids.insert(g, k);
                    out.push_str(&format!("\ncfn=({k}) {}\n", name(g)));
                }
            }
            out.push_str(&format!("calls={count} {}\n{l} {cost}\n", first(g)));
        }
    }
    out.push_str(&format!("\ntotals: {total}\n"));
    (result, out)
}

impl fmt::Display for Profile {
    /// Rapport : total, 30 premières fonctions, 12 premières instructions.
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let pct = |k: u64| {
            if self.total == 0 {
                0.0
            } else {
                100.0 * k as f64 / self.total as f64
            }
        };
        writeln!(f, "profil : {} instructions", self.total)?;
        writeln!(f, "  %       instructions      appels  fonction")?;
        for (name, own, calls) in self.functions.iter().take(30) {
            writeln!(f, "{:>5.1}  {:>16}  {:>10}  {name}", pct(*own), own, calls)?;
        }
        writeln!(f, "  %       instructions  mnémonique")?;
        for (name, k) in self.instructions.iter().take(12) {
            writeln!(f, "{:>5.1}  {:>16}  {name}", pct(*k), k)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::{CompileOptions, compile_many};

    #[test]
    fn system_names_come_from_the_lisp_pragmas_of_the_module_sources() {
        let debug = crate::lang::debug::DebugInfo {
            files: vec![
                crate::lang::debug::SourceFile {
                    name: "st/10-object.lisp".into(),
                    text: "(define (f) 0)".into(),
                },
                crate::lang::debug::SourceFile {
                    name: "boot/SysRtGc".into(),
                    text: "SysModule subclass: SysRtGc [\n  SysRtGc class >> flLargest [\n    <lisp: 'fl-largest'>\n    ^0\n  ]\n  \
                           SysRtGc class >> oopAt: o i: i [\n    <inline>\n    ^0\n  ]\n  SysRtGc class >> flTake: n [\n    \
                           <lisp: 'fl-take!'>\n    ^n\n  ]\n]\n"
                        .into(),
                },
            ],
            functions: vec![],
            lines: vec![],
            globals: vec![],
            structs: vec![],
        };
        let names = system_names(&debug);
        assert_eq!(names.get("fl-largest").map(String::as_str), Some("SysRtGc>>flLargest"));
        assert_eq!(names.get("fl-take!").map(String::as_str), Some("SysRtGc>>flTake:"));
        assert_eq!(names.len(), 2);
    }

    #[test]
    fn counts_own_instructions_and_calls_from_the_start_marker() {
        let src = "(define (f x) (+ x 1))
                   (define (profile-start!) 0)
                   (f 1)
                   (profile-start!)
                   (f 2) (f 3)";
        let c = compile_many(
            &[src],
            &CompileOptions {
                heap_cells: 64,
                prelude: false,
                spare_globals: 0,
            },
        )
        .unwrap();
        let mut vm = c.vm(256).unwrap();
        let (r, p) = run_profiled(&mut vm, &c.symbols, Some("profile-start!"));
        r.unwrap();
        let f = p.functions.iter().find(|x| x.0 == "f").unwrap();
        // f : 2 appels comptés (le premier précède le repère)
        assert_eq!(f.2, 2);
        assert!(f.1 > 0 && f.1 % 2 == 0, "{p}");
        assert_eq!(p.functions.iter().map(|x| x.1).sum::<u64>(), p.total);
        assert_eq!(p.instructions.iter().map(|x| x.1).sum::<u64>(), p.total);
        assert!(p.instructions.iter().any(|x| x.0 == "call"), "{p}");
        assert!(p.to_string().starts_with("profil : "));
        // sans repère : tout est compté
        let mut vm = c.vm(256).unwrap();
        let (_, all) = run_profiled(&mut vm, &c.symbols, None);
        assert!(all.total > p.total);
        assert_eq!(all.functions.iter().find(|x| x.0 == "f").unwrap().2, 3);
    }

    #[test]
    fn window_counts_only_between_enter_and_leave_nested() {
        // f compte dans la fenêtre (imbriquée deux fois), g dehors ; l'entrée et la sortie sont des
        // fonctions vides repérées à leur adresse (un return les garde d'être inlinées)
        let src = "(define (f x) (+ x 1))
                   (define (g x) (* x 2))
                   (define (enter!) (return 0))
                   (define (leave!) (return 0))
                   (define (profile-start!) (return 0))
                   (profile-start!)
                   (g 1)
                   (enter!) (f 1) (enter!) (f 2) (leave!) (f 3) (leave!)
                   (g 2) (f 4)";
        let c = compile_many(
            &[src],
            &CompileOptions {
                heap_cells: 64,
                prelude: false,
                spare_globals: 0,
            },
        )
        .unwrap();
        let mut vm = c.vm(256).unwrap();
        let (r, p) = run_profiled_window(&mut vm, &c.symbols, Some("profile-start!"), Some(("enter!", "leave!")));
        r.unwrap();
        let calls = |name: &str| p.functions.iter().find(|x| x.0 == name).map_or(0, |x| x.2);
        assert_eq!(calls("f"), 3, "{p}");
        assert_eq!(calls("g"), 0, "{p}");
        let mut vm = c.vm(256).unwrap();
        let (_, all) = run_profiled(&mut vm, &c.symbols, Some("profile-start!"));
        assert!(all.total > p.total);
    }

    #[test]
    fn callgrind_output_has_lines_calls_and_inclusive_costs() {
        let src = "(define (leaf x) (* x 2))
(define (g x)
  (+ (leaf x) (leaf (+ x 1))))
(define (rec n) (if (> n 0) (+ 1 (rec (- n 1))) 0))
(define (profile-start!) (return 0))
(profile-start!)
(print (g 1))
(print (rec 5))";
        let c = crate::lang::compile_named(
            &[("p.lisp", src)],
            &CompileOptions {
                heap_cells: 64,
                prelude: false,
                spare_globals: 0,
            },
        )
        .unwrap();
        let start = c.symbols.iter().find(|s| s.0 == "profile-start!").map(|s| s.1);
        let mut vm = c.vm(256).unwrap();
        let (r, text) = run_callgrind(&mut vm, &c.debug, start, "p.lisp");
        r.unwrap();
        assert!(text.starts_with("# callgrind format\n"), "{text}");
        assert!(text.contains("events: Instr\n"), "{text}");
        // g n'est pas inlinée seulement si elle est appelée : rec est récursive, donc appelée
        assert!(text.contains(") rec\n"), "{text}");
        assert!(text.contains("calls=5 4\n"), "{text}");
        let summary: u64 = text.lines().find_map(|l| l.strip_prefix("summary: ")).unwrap().parse().unwrap();
        let own: u64 = text
            .lines()
            .filter(|l| l.split(' ').count() == 2 && l.chars().next().is_some_and(|c| c.is_ascii_digit()))
            .map(|l| l.split(' ').nth(1).unwrap().parse::<u64>().unwrap())
            .sum::<u64>();
        // coûts propres + coûts cumulés des appels : les propres seuls font le total
        assert!(own >= summary, "{text}");
    }
}
