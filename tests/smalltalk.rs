//! Tests du runtime Smalltalk écrit en Lisp : chaque `tests/st/*.lisp` est compilé avec les
//! fichiers de `st/` (par ordre alphabétique) puis exécuté ; la sortie doit égaler `.out`.
//! Si un `.txt` existe, le texte écrit par `putchar` doit lui être égal.
//! Si un `.err` existe, l'exécution doit échouer et son texte contenir le contenu du `.err`.
use std::fs;
use std::path::{Path, PathBuf};

use vm::lang::{CompileOptions, compile_named};

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).to_path_buf()
}

fn sorted(dir: &Path) -> Vec<PathBuf> {
    let mut v: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .collect();
    v.sort();
    v
}

#[test]
fn runtime_programs() {
    let runtime: Vec<String> = sorted(&root().join("st")).iter().map(|p| fs::read_to_string(p).unwrap()).collect();
    let tests = sorted(&root().join("tests/st"));
    assert!(!tests.is_empty());
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let workers = std::thread::available_parallelism().map_or(4, |n| n.get()).min(tests.len());
    std::thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(|| {
                loop {
                    let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
                    let Some(t) = tests.get(i) else { break };
                    if let Err(msg) = run_runtime_test(t, &runtime) {
                        failures.lock().unwrap().push(msg);
                    }
                }
            });
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
}

fn run_runtime_test(t: &Path, runtime: &[String]) -> Result<(), String> {
    let name = t.file_name().unwrap().to_string_lossy().into_owned();
    let mut srcs: Vec<String> = runtime.to_vec();
    srcs.push(fs::read_to_string(t).unwrap());
    let refs: Vec<&str> = srcs.iter().map(String::as_str).collect();
    let opts = CompileOptions {
        heap_cells: 1 << 22,
        prelude: true,
        // réserve de globales du runtime (code ajouté à l'exécution), comme la CLI st
        spare_globals: 1024,
    };
    let compiled = compile_runtime(&refs, &name, &opts).map_err(|e| format!("{name}: {e}"))?;
    let mut vm = compiled.vm(1 << 16).unwrap();
    let failure = t.with_extension("err");
    if failure.exists() {
        let expected = fs::read_to_string(failure).unwrap();
        if vm.run().is_ok() {
            return Err(format!("{name}: une erreur était attendue"));
        }
        let text = String::from_utf8_lossy(&vm.text()).into_owned();
        if !text.contains(expected.trim()) {
            return Err(format!("{name}: texte = {text:?}"));
        }
        return Ok(());
    }
    if let Err(e) = vm.run() {
        return Err(format!(
            "{name}: {e}\noutput {:?}\ntext {}\n{}",
            vm.output(),
            String::from_utf8_lossy(&vm.text()),
            compiled.backtrace(&vm).join("\n")
        ));
    }
    let expected = fs::read_to_string(t.with_extension("out")).unwrap_or_default();
    let mut got = String::new();
    for o in vm.output() {
        got.push_str(&format!("{o}\n"));
    }
    if got.trim() != expected.trim() {
        return Err(format!("{name}: sortie {got:?}, attendu {expected:?}"));
    }
    if let Ok(text) = fs::read_to_string(t.with_extension("txt"))
        && String::from_utf8_lossy(&vm.text()) != text
    {
        return Err(format!("{name}: texte"));
    }
    Ok(())
}

/// Échappe un texte pour un littéral de chaîne Lisp.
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

/// Chaque `tests/stl/*.st` est chargé par le chargeur Smalltalk après le noyau (`st/kernel/*.st`).
/// `.txt` = texte écrit exactement ; `.err` = l'exécution doit échouer et son texte contenir ce contenu.
#[test]
fn smalltalk_programs() {
    let runtime: Vec<String> = sorted(&root().join("st")).iter().map(|p| fs::read_to_string(p).unwrap()).collect();
    // (nom, texte) : le noyau est chargé par st-load-kernel!, qui garde les sources (mondes démarrés
    // depuis les fichiers du noyau)
    let kernel: Vec<(String, String)> = {
        let dir = root().join("st/kernel");
        let mut v: Vec<_> = fs::read_dir(&dir)
            .map(|d| {
                d.map(|e| e.unwrap().path())
                    .filter(|p| p.extension().is_some_and(|e| e == "st"))
                    .collect()
            })
            .unwrap_or_default();
        v.sort();
        v.iter()
            .map(|p| {
                (
                    p.file_name().unwrap().to_string_lossy().into_owned(),
                    fs::read_to_string(p).unwrap(),
                )
            })
            .collect()
    };
    let mut tests: Vec<_> = fs::read_dir(root().join("tests/stl"))
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "st"))
        .collect();
    tests.sort();
    assert!(!tests.is_empty());
    // STL_ONLY=nom : ne lance que les programmes dont le nom contient `nom` (mise au point)
    if let Ok(only) = std::env::var("STL_ONLY") {
        tests.retain(|t| t.to_string_lossy().contains(&only));
    }
    // chaque programme recharge tout le noyau (~1 s) : les programmes tournent en parallèle
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let workers = std::thread::available_parallelism().map_or(4, |n| n.get()).min(tests.len());
    std::thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(|| {
                loop {
                    let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
                    let Some(t) = tests.get(i) else { break };
                    if let Err(msg) = run_stl(t, &runtime, &kernel) {
                        failures.lock().unwrap().push(msg);
                    }
                }
            });
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
}

/// Charge le noyau puis le programme `t` ; compare le texte produit au `.txt` / `.err`.
fn run_stl(t: &Path, runtime: &[String], kernel: &[(String, String)]) -> Result<(), String> {
    let name = t.file_name().unwrap().to_string_lossy().into_owned();
    let mut driver = String::from("(om-init! 16777216)\n");
    for (name, k) in kernel {
        driver.push_str(&format!(
            "(if (= (st-load-kernel! {} {}) 0) (trap 9))\n",
            lisp_string(name),
            lisp_string(k)
        ));
    }
    let program = fs::read_to_string(t).unwrap();
    // STL_COMPILER=smalltalk : le programme est chargé et compilé par le compilateur écrit en
    // Smalltalk (st/kernel/84-st*.st) au lieu de celui du runtime (même résultat attendu)
    if std::env::var("STL_COMPILER").is_ok_and(|c| c == "smalltalk") {
        driver.push_str("(set! st-compiler 1)\n");
    }
    driver.push_str(&format!("(if (= (st-load! {}) 0) (trap 9))\n", lisp_string(&program)));
    let mut srcs: Vec<&str> = runtime.iter().map(String::as_str).collect();
    srcs.push(&driver);
    // 256 Mo de mémoire Lisp (allouée paresseusement) : tas Smalltalk de 2 × 16 Mo, noyau, et
    // quelques conteneurs (tests des mondes)
    // (256 Mo : quelques tests de conteneurs étaient à la limite des 128 Mo ; la mémoire Lisp
    // n'est jamais rendue, et l'arbre du parser du runtime y reste)
    let opts = CompileOptions {
        heap_cells: 1 << 25,
        prelude: true,
        // réserve de globales du runtime (code ajouté à l'exécution), comme la CLI st
        spare_globals: 1024,
    };
    let compiled = compile_runtime(&srcs, "(pilote)", &opts).map_err(|e| format!("{name}: {e}"))?;
    let mut vm = compiled.vm(1 << 16).unwrap();
    vm.set_fs(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home")));
    // Delay : horloge virtuelle déterministe (pas d'attente réelle)
    vm.set_virtual_clock();
    let result = vm.run();
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let failure = t.with_extension("err");
    if failure.exists() {
        let expected = fs::read_to_string(failure).unwrap();
        if result.is_ok() {
            return Err(format!("{name}: une erreur était attendue, texte = {text:?}"));
        }
        if !text.contains(expected.trim()) {
            return Err(format!("{name}: texte = {text:?}"));
        }
        return Ok(());
    }
    if let Err(e) = result {
        return Err(format!("{name}: {e}\ntext {text}\n{}", compiled.backtrace(&vm).join("\n")));
    }
    // STL_BLESS=1 : enregistre le texte obtenu comme attendu (avec STL_ONLY de préférence)
    if std::env::var("STL_BLESS").is_ok() {
        fs::write(t.with_extension("txt"), &text).unwrap();
    }
    let expected = fs::read_to_string(t.with_extension("txt")).unwrap_or_default();
    if text != expected {
        return Err(format!("{name}: texte\n--- obtenu\n{text}\n--- attendu\n{expected}"));
    }
    Ok(())
}

/// Noms des sources pour les métadonnées de débogage : `st/NOM.lisp` pour les fichiers du
/// runtime (en tête, triés), puis `last` pour les suivantes.
fn source_names(n: usize, last: &str) -> Vec<String> {
    let mut v: Vec<String> = fs::read_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("st"))
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .map(|p| format!("st/{}", p.file_name().unwrap().to_string_lossy()))
        .collect();
    v.sort();
    v.resize(n.max(v.len()), last.to_string());
    v.truncate(n);
    v
}

/// Runtime (fichiers de st/, en tête de `srcs`), compilateur Lisp écrit en Lisp, puis le reste,
/// comme la CLI `st`.
fn compile_runtime(srcs: &[&str], last: &str, opts: &CompileOptions) -> Result<vm::lang::Compiled, vm::lang::LangError> {
    let nst = fs::read_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("st"))
        .unwrap()
        .filter(|e| e.as_ref().unwrap().path().extension().is_some_and(|x| x == "lisp"))
        .count()
        .min(srcs.len());
    let names = source_names(srcs.len(), last);
    let mut named: Vec<(&str, &str)> = names.iter().map(String::as_str).zip(srcs.iter().copied()).take(nst).collect();
    named.extend(vm::lang::LISP_COMPILER);
    named.extend(names.iter().map(String::as_str).zip(srcs.iter().copied()).skip(nst));
    compile_named(&named, opts)
}
