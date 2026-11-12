use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use vm::fs::RealFs;
use vm::lang::{CompileOptions, compile_many};
use vm::term::StdIo;

// runtime (st/*.lisp) et noyau (st/kernel/*.st) embarqués à la compilation (build.rs)
include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

const USAGE: &str = "usage: st [OPTIONS] FILE.st...

Charge le noyau Smalltalk (st/kernel/*.st) puis les FILE dans l'ordre, et exécute leurs instructions.
  --heap BYTES   taille de chacun des deux demi-espaces du tas Smalltalk, en octets (défaut :
                 16777216 ; le noyau vivant occupe environ 1,4 Mo ; un tas plus petit multiplie les GC)
  -i             shell interactif (touches spéciales, couleurs) après le chargement des FILE
  --gui          bureau plein écran (fenêtres, souris) après le chargement des FILE
  --no-kitty     n'active pas le protocole clavier kitty (⌘ non détecté)
  --profile      compte les instructions de la VM par fonction Lisp à partir de la fin du
                 chargement du noyau (rapport sur stderr)
  --kernel DIR   charge le noyau Smalltalk depuis DIR/*.st au lieu du noyau embarqué dans le
                 programme (bootstrap d'un noyau écrit par un modèle : ModelEnvironment writeTo:,
                 Bootstrap)
  --no-extensions        ne charge pas les extensions de $HOME/.st/extensions/*.st
  --no-world-template    ne crée pas le modèle cloné des conteneurs à la fin du noyau (World
                         template, WorldSpec clone) ; le bac à sable des plans n'en a pas besoin

Le runtime et le noyau sont embarqués dans le programme (il fonctionne hors du dépôt). Après le
noyau, les globales StExecutable (chemin de ce programme) et KernelDirectory (répertoire du noyau
chargé : --kernel, sinon st/kernel des sources s'il existe, sinon nil) sont définies ; puis les extensions ($HOME/.st/extensions/*.st, triées : code de
confiance, chargé aussi dans le modèle des conteneurs du bac à sable des plans) et la globale
ExtensionFiles (leurs chemins).

Codes de sortie : 0 succès, 1 erreur d'usage/lecture/compilation, 2 erreur d'exécution.";

fn files_in(dir: &Path, ext: &str) -> Vec<PathBuf> {
    let mut v: Vec<_> = fs::read_dir(dir)
        .map(|d| {
            d.map(|e| e.unwrap().path())
                .filter(|p| p.extension().is_some_and(|e| e == ext))
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}

/// Littéral de chaîne Smalltalk (apostrophes doublées).
fn st_string(s: &str) -> String {
    format!("'{}'", s.replace('\'', "''"))
}

fn lisp_string(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn read(p: &Path) -> Result<String, String> {
    fs::read_to_string(p).map_err(|e| format!("{}: {e}", p.display()))
}

fn run() -> Result<ExitCode, String> {
    let mut heap: u64 = 1 << 24;
    let mut files: Vec<String> = Vec::new();
    let mut interactive = false;
    let mut gui = false;
    let mut kitty = true;
    let mut profile = false;
    let mut kernel_dir: Option<PathBuf> = None;
    let mut extensions = true;
    let mut world_template = true;
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        match a.as_str() {
            "-h" | "--help" => {
                println!("{USAGE}");
                return Ok(ExitCode::SUCCESS);
            }
            "-i" | "--interactive" => interactive = true,
            "--gui" => {
                interactive = true;
                gui = true;
            }
            "--no-kitty" => kitty = false,
            "--no-extensions" => extensions = false,
            "--no-world-template" => world_template = false,
            "--profile" => profile = true,
            "--kernel" => kernel_dir = Some(PathBuf::from(args.next().ok_or("--kernel expects a directory")?)),
            "--heap" => {
                heap = args
                    .next()
                    .and_then(|v| v.parse().ok())
                    .ok_or("--heap expects a positive integer")?;
            }
            f if f.starts_with('-') => return Err(format!("unknown option {f}\n{USAGE}")),
            f => files.push(f.to_string()),
        }
    }
    if files.is_empty() && !interactive {
        return Err(USAGE.to_string());
    }
    let runtime: Vec<String> = RUNTIME.iter().map(|(_, s)| s.to_string()).collect();
    // noyau : --kernel DIR (fichiers), sinon embarqué ; KernelDirectory = son répertoire s'il en a un
    let (kernel, kdir): (Vec<(String, String)>, Option<PathBuf>) = match kernel_dir {
        Some(d) => {
            let d = fs::canonicalize(&d).map_err(|e| format!("{}: {e}", d.display()))?;
            let files = files_in(&d, "st");
            if files.is_empty() {
                return Err(format!("{}: no kernel files (*.st)", d.display()));
            }
            let k = files
                .iter()
                .map(|p| Ok((p.file_name().unwrap().to_string_lossy().into_owned(), read(p)?)))
                .collect::<Result<Vec<_>, String>>()?;
            (k, Some(d))
        }
        None => {
            let src = Path::new(env!("CARGO_MANIFEST_DIR")).join("st/kernel");
            (
                KERNEL.iter().map(|(n, s)| (n.to_string(), s.to_string())).collect(),
                fs::canonicalize(src).ok(),
            )
        }
    };
    let mut sources: Vec<String> = kernel.iter().map(|(_, s)| s.clone()).collect();
    // globales du système : programme et noyau (bootstrap d'un autre noyau, Bootstrap)
    let exe = std::env::current_exe().map(|p| p.display().to_string()).unwrap_or_default();
    sources.push(format!(
        "Smalltalk at: #StExecutable put: {}.\nSmalltalk at: #KernelDirectory put: {}.\n",
        st_string(&exe),
        kdir.map_or_else(|| "nil".to_string(), |d| st_string(&d.display().to_string()))
    ));
    // extensions de l'utilisateur : après le noyau, avant les fichiers
    let ext_files: Vec<PathBuf> = match std::env::var_os("HOME") {
        Some(h) if extensions => {
            let d = Path::new(&h).join(".st/extensions");
            if d.is_dir() { files_in(&d, "st") } else { Vec::new() }
        }
        _ => Vec::new(),
    };
    for p in &ext_files {
        sources.push(read(p)?);
    }
    sources.push(format!(
        "Smalltalk at: #ExtensionFiles put: {{{}}}.\n",
        ext_files
            .iter()
            .map(|p| st_string(&p.display().to_string()))
            .collect::<Vec<_>>()
            .join(". ")
    ));
    let kernel_files = sources.len();
    for f in &files {
        sources.push(read(Path::new(f))?);
    }
    // profile-start! : repère du profileur (--profile), appelé après le chargement du noyau
    let mut driver = format!("(define (profile-start!) 0)\n(om-init! {heap})\n");
    if !world_template {
        driver.push_str("(set! st-boot-template 0)\n");
    }
    for (i, s) in sources.iter().enumerate() {
        if i == kernel_files {
            driver.push_str("(profile-start!)\n");
        }
        if i < kernel.len() {
            // fichier du noyau : source gardée (mondes démarrés depuis les fichiers du noyau)
            let name = &kernel[i].0;
            driver.push_str(&format!(
                "(if (= (st-load-kernel! {} {}) 0) (trap 9))\n",
                lisp_string(name),
                lisp_string(s)
            ));
        } else {
            driver.push_str(&format!("(if (= (st-load! {}) 0) (trap 9))\n", lisp_string(s)));
        }
    }
    if sources.len() == kernel_files {
        driver.push_str("(profile-start!)\n");
    }
    if gui {
        driver.push_str("(st-gui!)\n");
    } else if interactive {
        driver.push_str("(st-repl!)\n");
    }
    let mut srcs: Vec<&str> = runtime.iter().map(String::as_str).collect();
    srcs.push(&driver);
    let cells = (heap + (1 << 20)).max(1 << 23);
    let opts = CompileOptions {
        heap_cells: cells,
        prelude: true,
    };
    let compiled = compile_many(&srcs, &opts).map_err(|e| e.to_string())?;
    let mut vm = compiled.vm(1 << 16).map_err(|e| e.to_string())?;
    vm.set_fs(Box::new(RealFs::default()));
    vm.attach_signals();
    if interactive {
        let io = StdIo::new(kitty);
        if !io.is_tty() {
            eprintln!("st: l'entrée standard n'est pas un terminal (mode brut ignoré)");
        }
        vm.set_io(Box::new(io));
    }
    let result = if profile {
        let (r, p) = vm::profile::run_profiled(&mut vm, &compiled.symbols, Some("profile-start!"));
        eprint!("{p}");
        r
    } else {
        vm.run()
    };
    let mut out = std::io::stdout();
    let _ = out.write_all(&vm.text());
    let _ = out.flush();
    drop(vm);
    match result {
        Ok(_) => Ok(ExitCode::SUCCESS),
        Err(e) => {
            eprintln!("runtime error: {e}");
            Ok(ExitCode::from(2))
        }
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(c) => c,
        Err(m) => {
            eprintln!("{m}");
            ExitCode::from(1)
        }
    }
}
