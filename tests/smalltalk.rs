//! Tests du runtime Smalltalk écrit en Lisp : chaque `tests/st/*.lisp` est compilé avec les
//! fichiers de `st/` (par ordre alphabétique) puis exécuté ; la sortie doit égaler `.out`.
//! Si un `.txt` existe, le texte écrit par `putchar` doit lui être égal.
//! Si un `.err` existe, l'exécution doit échouer et son texte contenir le contenu du `.err`.
use std::fs;
use std::path::{Path, PathBuf};

use vm::lang::{CompileOptions, compile_many};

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
    for t in tests {
        let name = t.file_name().unwrap().to_string_lossy().into_owned();
        let mut srcs: Vec<String> = runtime.clone();
        srcs.push(fs::read_to_string(&t).unwrap());
        let refs: Vec<&str> = srcs.iter().map(String::as_str).collect();
        let opts = CompileOptions { heap_cells: 1 << 22, prelude: true };
        let compiled = compile_many(&refs, &opts).unwrap_or_else(|e| panic!("{name}: {e}"));
        let mut vm = compiled.vm(1 << 16).unwrap();
        let failure = t.with_extension("err");
        if failure.exists() {
            let expected = fs::read_to_string(failure).unwrap();
            assert!(vm.run().is_err(), "{name}: une erreur était attendue");
            let text = String::from_utf8_lossy(&vm.text()).into_owned();
            assert!(text.contains(expected.trim()), "{name}: texte = {text:?}");
            continue;
        }
        if let Err(e) = vm.run() {
            panic!("{name}: {e}\noutput {:?}\ntext {}\n{}", vm.output(), String::from_utf8_lossy(&vm.text()), compiled.backtrace(&vm).join("\n"));
        }
        let expected = fs::read_to_string(t.with_extension("out")).unwrap_or_default();
        let mut got = String::new();
        for o in vm.output() {
            got.push_str(&format!("{o}\n"));
        }
        assert_eq!(got.trim(), expected.trim(), "{name}");
        if let Ok(text) = fs::read_to_string(t.with_extension("txt")) {
            assert_eq!(String::from_utf8_lossy(&vm.text()), text, "{name}: texte");
        }
    }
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
    let kernel: Vec<String> = {
        let dir = root().join("st/kernel");
        let mut v: Vec<_> = fs::read_dir(&dir)
            .map(|d| d.map(|e| e.unwrap().path()).filter(|p| p.extension().is_some_and(|e| e == "st")).collect())
            .unwrap_or_default();
        v.sort();
        v.iter().map(|p| fs::read_to_string(p).unwrap()).collect()
    };
    let mut tests: Vec<_> = fs::read_dir(root().join("tests/stl"))
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "st"))
        .collect();
    tests.sort();
    assert!(!tests.is_empty());
    for t in tests {
        let name = t.file_name().unwrap().to_string_lossy().into_owned();
        let mut driver = String::from("(om-init! 4194304)\n");
        for k in &kernel {
            driver.push_str(&format!("(if (= (st-load! {}) 0) (trap 9))\n", lisp_string(k)));
        }
        let program = fs::read_to_string(&t).unwrap();
        driver.push_str(&format!("(if (= (st-load! {}) 0) (trap 9))\n", lisp_string(&program)));
        let mut srcs: Vec<&str> = runtime.iter().map(String::as_str).collect();
        srcs.push(&driver);
        let opts = CompileOptions { heap_cells: 1 << 23, prelude: true };
        let compiled = compile_many(&srcs, &opts).unwrap_or_else(|e| panic!("{name}: {e}"));
        let mut vm = compiled.vm(1 << 16).unwrap();
        vm.set_fs(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home")));
        let result = vm.run();
        let text = String::from_utf8_lossy(&vm.text()).into_owned();
        let failure = t.with_extension("err");
        if failure.exists() {
            let expected = fs::read_to_string(failure).unwrap();
            assert!(result.is_err(), "{name}: une erreur était attendue, texte = {text:?}");
            assert!(text.contains(expected.trim()), "{name}: texte = {text:?}");
            continue;
        }
        if let Err(e) = result {
            panic!("{name}: {e}\ntext {text}\n{}", compiled.backtrace(&vm).join("\n"));
        }
        let expected = fs::read_to_string(t.with_extension("txt")).unwrap_or_default();
        assert_eq!(text, expected, "{name}: texte");
    }
}
