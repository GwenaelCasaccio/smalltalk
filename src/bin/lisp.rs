use std::io::Write;
use std::process::ExitCode;

use vm::Out;
use vm::lang::{CompileOptions, compile_with};

const USAGE: &str = "usage: lisp [--heap CELLS] [--stack CELLS] FILE

Compile et exécute FILE ; chaque `print` écrit une ligne.
  --heap CELLS   taille du tas en cellules de 8 octets (défaut : 65536)
  --stack CELLS  taille de la pile en cellules u64 (défaut : 4194304)

Codes de sortie : 0 succès, 1 erreur d'usage/lecture/compilation, 2 erreur d'exécution.";

fn number(flag: &str, v: Option<String>) -> Result<u64, String> {
    v.ok_or_else(|| format!("{flag} needs a value"))?
        .parse()
        .map_err(|_| format!("{flag} expects a positive integer"))
}

fn main() -> ExitCode {
    let mut opts = CompileOptions::default();
    let mut stack: u64 = 1 << 22;
    let mut file: Option<String> = None;
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        let parsed = match a.as_str() {
            "-h" | "--help" => {
                println!("{USAGE}");
                return ExitCode::SUCCESS;
            }
            "--heap" => number("--heap", args.next()).map(|n| opts.heap_cells = n),
            "--stack" => number("--stack", args.next()).map(|n| stack = n),
            _ if file.is_none() && !a.starts_with('-') => {
                file = Some(a);
                Ok(())
            }
            _ => Err(format!("unexpected argument `{a}`")),
        };
        if let Err(e) = parsed {
            eprintln!("error: {e}\n\n{USAGE}");
            return ExitCode::from(1);
        }
    }
    let Some(file) = file else {
        eprintln!("{USAGE}");
        return ExitCode::from(1);
    };

    let src = match std::fs::read_to_string(&file) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("{file}: {e}");
            return ExitCode::from(1);
        }
    };
    let compiled = match compile_with(&src, &opts) {
        Ok(c) => c,
        Err(e) if e.span.is_some() => {
            eprintln!("{file}:{e}");
            return ExitCode::from(1);
        }
        Err(e) => {
            eprintln!("{file}: {e}");
            return ExitCode::from(1);
        }
    };
    let mut machine = match usize::try_from(stack).ok().and_then(|s| compiled.vm(s).ok()) {
        Some(m) => m,
        None => {
            eprintln!("error: cannot allocate memory");
            return ExitCode::from(1);
        }
    };
    let result = machine.run();
    let mut stdout = std::io::stdout().lock();
    for o in machine.log() {
        let _ = match o {
            Out::Int(v) => writeln!(stdout, "{v}"),
            Out::Char(c) => stdout.write_all(&[*c]),
        };
    }
    let _ = stdout.flush();
    drop(stdout);
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("runtime error: {e}");
            ExitCode::from(2)
        }
    }
}
