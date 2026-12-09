use std::io::Write;
use std::process::ExitCode;

use vm::lang::{CompileOptions, Compiled, compile_named, source_name};
use vm::{Out, Status, Vm, VmError};

const USAGE: &str = "usage: lisp [OPTIONS] FILE...

Compile les FILE comme un seul programme (dans l'ordre) et l'exécute ; chaque `print` écrit une ligne.
  --heap CELLS   taille du tas en cellules de 8 octets (défaut : 65536)
  --stack CELLS  taille de la pile en cellules u64 (défaut : 4194304)
  --spare CELLS  réserve de globales pour le code compilé à l'exécution (dbg-compile!,
                 dbg-eval ; défaut : 256)
  --lisp-compiler
                 le code compilé à l'exécution (dbg-compile!, dbg-eval, dbg-trace!) passe par le
                 compilateur Lisp écrit en Lisp (src/lang/lc, ajouté au programme) au lieu du
                 service de la VM (en Rust, ≈ 5 fois plus rapide) ; même code, octet pour octet.
                 Tas d'au moins 4194304 cellules (le compilateur y garde ses tables)
  --no-jit       sans JIT (interpréteur seul ; aussi VM_JIT=0)
  --no-prelude   ne pas charger la bibliothèque standard
  --disasm       affiche le code généré (avec noms de fonctions) sans l'exécuter
  --test         lance les tests : fonctions sans paramètre `test-…` des FILE, dans l'ordre ;
                 vérifications (expect c), (expect-eq obtenu attendu), (expect-str obtenu attendu) ;
                 un échec donne source:ligne et le texte de la vérification ; code 4 s'il y en a.
                 Chaque test tourne dans une copie de la VM : une erreur (dépassement, division
                 par zéro…) ne fait échouer que lui (erreur et pile d'appels), ce qu'il change ne
                 touche pas les suivants ; (expect-error \"motif\" fonction) attend une erreur
  --no-isolate   avec --test : tous les tests dans la même VM (ce qu'ils écrivent sort ; une
                 erreur de la VM arrête tout)
  --test-budget N
                 avec --test : au plus N instructions par test isolé (défaut : 2000000000 ;
                 0 = sans limite)
  --seed N       avec --test : graine des propriétés (expect-property ; défaut : 1), mêlée au nom
                 de chaque test
  --cases N      avec --test : valeurs essayées par propriété (défaut : 100)
  --coverage     lignes exécutées de chaque source (prélude compris, sans le lanceur), copies des
                 tests comprises : total, puis par source le compte et les lignes jamais
                 exécutées ; sans JIT (l'interpréteur note chaque instruction : plus lent)
  --coverage-lcov FICHIER
                 --coverage, et le détail au format LCOV dans FICHIER (éditeurs, genhtml)
  --only TEXTE   avec --test : seulement les tests dont le nom contient TEXTE
  --inline       avec --test : compiler avec l'inlining, comme sans --test (par défaut, les
                 tests sont compilés sans : une doublure, stub! ou spy!, atteint alors tous les
                 appels de la fonction, même ceux déjà écrits dans le test en cours)
  --junit FICHIER
                 avec --test : rapport JUnit XML (une suite par source ; échecs, erreurs de la
                 VM, tests ignorés par test-skip)
  --lint         vérifie le programme sans l'exécuter : avertissements sur stderr
                 (`fichier:ligne:colonne: warning: …`), prélude compris ; code 3 s'il y en a
  --trace        écrit sur stderr chaque instruction exécutée (ip, instruction, haut de pile)
  --profile      compte les instructions par fonction (rapport sur stderr) ; si le programme
                 définit `profile-start!`, le comptage commence à son premier appel
  --profile-callgrind FICHIER
                 même profil au format callgrind (KCachegrind, callgrind_annotate) : fonctions,
                 lignes des sources, appels et coûts cumulés
  --debug        débogueur : le programme est arrêté au début ; commandes sur l'entrée (step,
                 next, finish, continue, stepi, break source:ligne|fonction, clear, breaks, bt,
                 locals [n], print nom, list [n], state, budget n, quit)
  --debug-server même chose sans invite, chaque réponse terminée par une ligne `@end` (pour
                 un autre programme : débogueur du bureau Smalltalk)

Codes de sortie : 0 succès, 1 erreur d'usage/lecture/compilation, 2 erreur d'exécution,
3 avertissements (--lint), 4 tests en échec (--test).";

fn number(flag: &str, v: Option<String>) -> Result<u64, String> {
    v.ok_or_else(|| format!("{flag} needs a value"))?
        .parse()
        .map_err(|_| format!("{flag} expects a positive integer"))
}

/// Littéral de chaîne Lisp de `s` (guillemets et barres obliques inverses échappés).
fn lisp_string(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            _ => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Chaîne (terminée par 0) désignée par la globale `name` du programme, ou `None` (globale absente
/// ou nulle, adresse hors de la mémoire).
fn global_text(compiled: &Compiled, vm: &Vm, name: &str) -> Option<Vec<u8>> {
    let g = compiled.debug.globals.iter().rev().find(|g| g.name == name)?;
    let addr = vm.cell(g.addr / 8).ok()?;
    if addr == 0 {
        return None;
    }
    let mut out = Vec::new();
    let mut a = addr;
    loop {
        let cell = vm.cell(a / 8).ok()?.to_le_bytes();
        for &b in &cell[(a % 8) as usize..] {
            if b == 0 {
                return Some(out);
            }
            out.push(b);
        }
        a = (a / 8 + 1) * 8;
    }
}

fn run_traced(vm: &mut Vm, compiled: &Compiled) -> Result<(), VmError> {
    loop {
        let ip = vm.ip();
        let instr = vm.code().get(ip as usize).copied();
        let top = vm.top(4);
        match instr {
            Some(i) => eprintln!("{:>6} {:<24} sp={} top={:?}", compiled.locate(ip), i.to_string(), vm.sp(), top),
            None => eprintln!("{:>6} <hors du code>", ip),
        }
        if vm.step()? == Status::Halted {
            return Ok(());
        }
    }
}

/// Couverture des sources du programme, prélude compris (sans le lanceur de tests) : résumé (total,
/// puis par source : lignes exécutées et lignes jamais exécutées) et texte LCOV.
fn coverage_report(info: &vm::lang::debug::DebugInfo, hits: &[bool]) -> (String, String) {
    use std::fmt::Write as _;
    let skip = [vm::lang::TESTLIB.0, "<lisp-test-run>"];
    let per_file = info.line_coverage(hits);
    let (mut summary, mut lcov) = (String::new(), String::new());
    let (mut all, mut all_hit) = (0usize, 0usize);
    let mut lines_out = String::new();
    for (f, lines) in info.files.iter().zip(&per_file) {
        if skip.contains(&f.name.as_str()) || lines.is_empty() {
            continue;
        }
        let hit = lines.iter().filter(|l| l.1).count();
        all += lines.len();
        all_hit += hit;
        let _ = write!(lines_out, "  {}: {}", f.name, percent(hit, lines.len()));
        // lignes jamais exécutées, en plages de lignes de code consécutives
        let mut runs: Vec<(u32, u32)> = Vec::new();
        let mut open = false;
        for &(line, h) in lines {
            match (h, open, runs.last_mut()) {
                (false, true, Some(r)) => r.1 = line,
                (false, _, _) => {
                    runs.push((line, line));
                    open = true;
                }
                (true, _, _) => open = false,
            }
        }
        if !runs.is_empty() {
            lines_out.push_str(", not run:");
            for (a, b) in runs {
                let _ = if a == b {
                    write!(lines_out, " {a}")
                } else {
                    write!(lines_out, " {a}-{b}")
                };
            }
        }
        lines_out.push('\n');
        let _ = writeln!(lcov, "TN:\nSF:{}", f.name);
        for (line, h) in lines {
            let _ = writeln!(lcov, "DA:{line},{}", u8::from(*h));
        }
        let _ = writeln!(lcov, "LF:{}\nLH:{hit}\nend_of_record", lines.len());
    }
    let _ = writeln!(summary, "coverage: {}", percent(all_hit, all));
    summary.push_str(&lines_out);
    (summary, lcov)
}

/// `k/n lines (p %)`, une décimale.
fn percent(k: usize, n: usize) -> String {
    let p = (k * 1000).checked_div(n).unwrap_or(1000);
    format!("{k}/{n} lines ({}.{}%)", p / 10, p % 10)
}

fn main() -> ExitCode {
    let mut opts = CompileOptions {
        spare_globals: 256,
        ..CompileOptions::default()
    };
    let mut stack: u64 = 1 << 22;
    let (mut disasm, mut trace, mut profile, mut lint, mut test) = (false, false, false, false, false);
    let mut isolate = true;
    let mut test_budget: Option<u64> = None;
    let mut seed: Option<u64> = None;
    let mut coverage = false;
    let mut lcov: Option<String> = None;
    let mut cases: Option<u64> = None;
    let mut only: Option<String> = None;
    let mut inline_tests = false;
    let mut junit: Option<String> = None;
    // 0 : exécution ; 1 : débogueur (invite) ; 2 : serveur de débogage
    let mut debug = 0u8;
    let mut lisp_compiler = false;
    let mut no_jit = false;
    let mut callgrind: Option<String> = None;
    let mut files: Vec<String> = Vec::new();
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        let parsed = match a.as_str() {
            "-h" | "--help" => {
                println!("{USAGE}");
                return ExitCode::SUCCESS;
            }
            "--no-prelude" => {
                opts.prelude = false;
                Ok(())
            }
            "--disasm" => {
                disasm = true;
                Ok(())
            }
            "--lint" => {
                lint = true;
                Ok(())
            }
            "--test" => {
                test = true;
                Ok(())
            }
            "--no-isolate" => {
                isolate = false;
                Ok(())
            }
            "--test-budget" => number("--test-budget", args.next()).map(|n| test_budget = Some(n)),
            "--seed" => number("--seed", args.next()).map(|n| seed = Some(n)),
            "--coverage" => {
                coverage = true;
                Ok(())
            }
            "--coverage-lcov" => match args.next() {
                Some(f) => {
                    coverage = true;
                    lcov = Some(f);
                    Ok(())
                }
                None => Err("--coverage-lcov expects a file".to_string()),
            },
            "--cases" => number("--cases", args.next()).map(|n| cases = Some(n.max(1))),
            "--inline" => {
                inline_tests = true;
                Ok(())
            }
            "--only" => match args.next() {
                Some(t) => {
                    only = Some(t);
                    Ok(())
                }
                None => Err("--only expects a text".to_string()),
            },
            "--junit" => match args.next() {
                Some(f) => {
                    junit = Some(f);
                    Ok(())
                }
                None => Err("--junit expects a file".to_string()),
            },
            "--trace" => {
                trace = true;
                Ok(())
            }
            "--profile" => {
                profile = true;
                Ok(())
            }
            "--profile-callgrind" => match args.next() {
                Some(f) => {
                    callgrind = Some(f);
                    Ok(())
                }
                None => Err("--profile-callgrind expects a file".to_string()),
            },
            "--no-jit" => {
                no_jit = true;
                Ok(())
            }
            "--lisp-compiler" => {
                lisp_compiler = true;
                Ok(())
            }
            "--debug" => {
                debug = 1;
                Ok(())
            }
            "--debug-server" => {
                debug = 2;
                Ok(())
            }
            "--heap" => number("--heap", args.next()).map(|n| opts.heap_cells = n),
            "--spare" => number("--spare", args.next()).map(|n| opts.spare_globals = n),
            "--stack" => number("--stack", args.next()).map(|n| stack = n),
            _ if !a.starts_with('-') => {
                files.push(a);
                Ok(())
            }
            _ => Err(format!("unexpected argument `{a}`")),
        };
        if let Err(e) = parsed {
            eprintln!("error: {e}\n\n{USAGE}");
            return ExitCode::from(1);
        }
    }
    if files.is_empty() {
        eprintln!("{USAGE}");
        return ExitCode::from(1);
    }
    let mut sources = Vec::new();
    for file in &files {
        match std::fs::read_to_string(file) {
            Ok(s) => sources.push(s),
            Err(e) => {
                eprintln!("{file}: {e}");
                return ExitCode::from(1);
            }
        }
    }
    // Attribue les erreurs de syntaxe à leur fichier.
    for (file, src) in files.iter().zip(&sources) {
        if let Err(e) = vm::lang::reader::read(src) {
            eprintln!("{file}:{e}");
            return ExitCode::from(1);
        }
    }
    let test_run: String;
    let mut named: Vec<(&str, &str)> = files.iter().map(String::as_str).zip(sources.iter().map(String::as_str)).collect();
    if test {
        if !opts.prelude {
            eprintln!("error: --test needs the prelude");
            return ExitCode::from(1);
        }
        named.insert(0, vm::lang::TESTLIB);
        let mut run = String::new();
        if !isolate {
            run.push_str("(set! tr-isolate 0)\n");
        }
        if let Some(n) = test_budget {
            run.push_str(&format!("(set! tr-budget {n})\n"));
        }
        if let Some(n) = seed {
            run.push_str(&format!("(set! tr-seed {n})\n"));
        }
        if let Some(n) = cases {
            run.push_str(&format!("(set! tr-cases {n})\n"));
        }
        if let Some(t) = &only {
            run.push_str(&format!("(set! tr-only {})\n", lisp_string(t)));
        }
        if junit.is_some() {
            run.push_str("(set! tr-junit 1)\n");
        }
        run.push_str("(test-run!)\n");
        test_run = run;
        named.push(("<lisp-test-run>", test_run.as_str()));
    }
    if lisp_compiler {
        if !opts.prelude {
            eprintln!("error: --lisp-compiler needs the prelude");
            return ExitCode::from(1);
        }
        // le compilateur Lisp et son activation, avant le programme (qui peut compiler dès le début)
        let mut v: Vec<(&str, &str)> = vm::lang::LISP_COMPILER.to_vec();
        v.push(("<lisp-compiler>", "(lc-use!)\n"));
        v.extend(named);
        named = v;
        opts.heap_cells = opts.heap_cells.max(1 << 22);
    }
    if lint {
        return match vm::lang::lint::lint_named(&named, &opts) {
            Ok(ws) if ws.is_empty() => ExitCode::SUCCESS,
            Ok(ws) => {
                ws.iter().for_each(|w| eprintln!("{w}"));
                ExitCode::from(3)
            }
            Err(e) => {
                match e.span {
                    Some(s) => eprintln!("{}:{e}", source_name(&named, &opts, s.file)),
                    None => eprintln!("{}: {e}", files.join(" ")),
                }
                ExitCode::from(1)
            }
        };
    }
    // tests : sans inlining, chaque appel passe par l'entrée de sa fonction (une doublure les
    // atteint tous, même ceux du test en cours ; piles d'appels complètes), sauf --inline
    let compiled = if test && !inline_tests {
        vm::lang::compile_for_debug(&named, &opts)
    } else {
        compile_named(&named, &opts)
    };
    let compiled = match compiled {
        Ok(c) => c,
        Err(e) => {
            match e.span {
                Some(s) => eprintln!("{}:{e}", source_name(&named, &opts, s.file)),
                None => eprintln!("{}: {e}", files.join(" ")),
            }
            return ExitCode::from(1);
        }
    };
    if disasm {
        print!("{}", compiled.disasm());
        return ExitCode::SUCCESS;
    }
    let mut machine = match usize::try_from(stack).ok().and_then(|s| compiled.vm(s).ok()) {
        Some(m) => m,
        None => {
            eprintln!("error: cannot allocate memory");
            return ExitCode::from(1);
        }
    };
    if no_jit {
        machine.set_jit(false);
    }
    if coverage {
        machine.enable_coverage();
    }
    if debug > 0 {
        // sans inlining : chaque fonction a son code, ses points d'arrêt et ses cadres
        let c = match vm::lang::compile_for_debug(&named, &opts) {
            Ok(c) => c,
            Err(e) => {
                eprintln!("{e}");
                return ExitCode::from(1);
            }
        };
        return debug_loop(c, stack as usize, debug == 2);
    }
    machine.attach_signals();
    let result = if trace {
        run_traced(&mut machine, &compiled)
    } else if let Some(path) = &callgrind {
        let start = compiled.symbols.iter().find(|s| s.0 == "profile-start!").map(|s| s.1);
        let (r, text) = vm::profile::run_callgrind(&mut machine, &compiled.debug, start, &files.join(" "));
        if let Err(e) = std::fs::write(path, text) {
            eprintln!("lisp: {path}: {e}");
        }
        r
    } else if profile {
        let (r, p) = vm::profile::run_profiled(&mut machine, &compiled.symbols, Some("profile-start!"));
        eprint!("{p}");
        r
    } else {
        // exécuteur green du fil principal (une seule VM pour l'instant : comme `run`)
        vm::executor::run_green(&mut [&mut machine], vm::executor::DEFAULT_SLICE).remove(0)
    };
    let mut stdout = std::io::stdout().lock();
    for o in machine.log() {
        let _ = match o {
            Out::Int(v) => writeln!(stdout, "{v}"),
            Out::Char(c) => stdout.write_all(&[*c]),
        };
    }
    let _ = stdout.flush();
    drop(stdout);
    let failures = || {
        let g = compiled.debug.globals.iter().rev().find(|g| g.name == "tr-failures")?;
        machine.cell(g.addr / 8).ok()
    };
    if coverage && let Some(hits) = machine.coverage() {
        let (summary, lcov_text) = coverage_report(&compiled.debug, &hits);
        print!("{summary}");
        if let Some(path) = &lcov
            && let Err(e) = std::fs::write(path, lcov_text)
        {
            eprintln!("lisp: {path}: {e}");
            return ExitCode::from(1);
        }
    }
    if let (Ok(()), Some(path)) = (&result, &junit) {
        let text = global_text(&compiled, &machine, "tr-junit-text").unwrap_or_default();
        if let Err(e) = std::fs::write(path, text) {
            eprintln!("lisp: {path}: {e}");
            return ExitCode::from(1);
        }
    }
    match result {
        Ok(()) if test && failures().is_some_and(|n| n > 0) => ExitCode::from(4),
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("runtime error: {e}");
            for (depth, frame) in compiled.detailed_backtrace(&machine).iter().enumerate() {
                eprintln!("  #{depth} {frame}");
            }
            ExitCode::from(2)
        }
    }
}

/// Débogueur : commandes lues sur l'entrée, réponses sur la sortie (serveur : chaque réponse
/// terminée par `@end`, pas d'invite).
fn debug_loop(compiled: Compiled, stack: usize, server: bool) -> ExitCode {
    use std::io::BufRead;
    let mut session = match vm::lang::debugger::Session::new(compiled, stack) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("error: {e}");
            return ExitCode::from(1);
        }
    };
    let mut out = std::io::stdout().lock();
    let reply = |lines: &[String], out: &mut std::io::StdoutLock| {
        for l in lines {
            let _ = writeln!(out, "{l}");
        }
        if server {
            let _ = writeln!(out, "@end");
        } else {
            let _ = write!(out, "(lisp) ");
        }
        let _ = out.flush();
    };
    let first = session.command("state");
    reply(&first, &mut out);
    for line in std::io::stdin().lock().lines() {
        let Ok(line) = line else { break };
        if matches!(line.trim(), "quit" | "q") {
            break;
        }
        let r = session.command(&line);
        reply(&r, &mut out);
    }
    ExitCode::SUCCESS
}
