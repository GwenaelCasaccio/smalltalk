//! Programmes golden (`tests/lang/NAME.lisp` + `NAME.out` / `NAME.err`) exécutés par la
//! bibliothèque, comme le fait la CLI `lisp` (mêmes options, mêmes textes d'erreur) : la même
//! vérification que `golden.rs`, sans binaire, donc aussi sous wasm32-wasip1 (plan WASM, oracle
//! sous Node).

use std::fs;
use std::path::{Path, PathBuf};
use vm::Out;
use vm::lang::{CompileOptions, compile_named, source_name};

fn programs() -> Vec<PathBuf> {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/lang");
    let mut v: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .collect();
    v.sort();
    v
}

/// (réussi, sortie, erreurs) comme `lisp NAME.lisp` : options de la CLI (réserve de 256 globales,
/// pile de 2^22 cellules).
fn run(name: &str, src: &str) -> (bool, String, String) {
    let opts = CompileOptions {
        spare_globals: 256,
        ..CompileOptions::default()
    };
    let named = [(name, src)];
    let compiled = match compile_named(&named, &opts) {
        Ok(c) => c,
        Err(e) => {
            let msg = match e.span {
                Some(s) => format!("{}:{e}\n", source_name(&named, &opts, s.file)),
                None => format!("{name}: {e}\n"),
            };
            return (false, String::new(), msg);
        }
    };
    let mut machine = compiled.vm(1 << 22).expect("mémoire");
    let result = vm::executor::run_green(&mut [&mut machine], vm::executor::DEFAULT_SLICE).remove(0);
    let mut out = Vec::new();
    for o in machine.log() {
        match o {
            Out::Int(v) => out.extend_from_slice(format!("{v}\n").as_bytes()),
            Out::Char(c) => out.push(*c),
        }
    }
    let stdout = String::from_utf8_lossy(&out).into_owned();
    match result {
        Ok(()) => (true, stdout, String::new()),
        Err(e) => {
            let mut err = format!("runtime error: {e}\n");
            for (depth, frame) in compiled.detailed_backtrace(&machine).iter().enumerate() {
                err.push_str(&format!("  #{depth} {frame}\n"));
            }
            (false, stdout, err)
        }
    }
}

#[test]
fn golden_programs_by_the_library() {
    let progs = programs();
    assert!(progs.len() >= 10, "programmes golden introuvables");
    for path in progs {
        let name = path.file_name().unwrap().to_str().unwrap();
        let src = fs::read_to_string(&path).unwrap();
        let (ok, stdout, stderr) = run(name, &src);
        let expected_out = fs::read_to_string(path.with_extension("out")).ok();
        let expected_err = fs::read_to_string(path.with_extension("err")).ok();
        match &expected_err {
            Some(e) => {
                assert!(!ok, "{name}: devait échouer");
                assert!(stderr.contains(e.trim()), "{name}: erreurs = {stderr:?}, attendu {e:?}");
            }
            None => assert!(ok, "{name}: échec inattendu : {stderr}"),
        }
        if let Some(expected) = expected_out {
            assert_eq!(stdout, expected, "{name}: sortie différente");
        } else if expected_err.is_none() {
            panic!("{name}: ni .out ni .err");
        }
    }
}
