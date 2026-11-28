//! Tests golden : chaque `tests/lang/NAME.lisp` est exécuté avec le binaire `lisp`.
//! - `NAME.out` (optionnel) : stdout attendu exact ;
//! - `NAME.err` (optionnel) : le programme doit échouer et stderr doit contenir ce texte ;
//! - sans `.err`, le programme doit réussir.
//!
//! Natif seulement (le binaire) ; les mêmes programmes passent par la bibliothèque dans
//! `lang_golden.rs`, qui tourne aussi sous wasm32 (plan WASM).
#![cfg(feature = "native")]

use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

fn lisp(args: &[&str], dir: &Path) -> std::process::Output {
    Command::new(env!("CARGO_BIN_EXE_lisp"))
        .args(args)
        .current_dir(dir)
        .output()
        .unwrap()
}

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

#[test]
fn golden_programs() {
    let progs = programs();
    assert!(progs.len() >= 10, "programmes golden introuvables");
    for path in progs {
        let name = path.file_name().unwrap().to_str().unwrap();
        let out = lisp(&[name], path.parent().unwrap());
        let stdout = String::from_utf8_lossy(&out.stdout);
        let stderr = String::from_utf8_lossy(&out.stderr);

        let expected_out = fs::read_to_string(path.with_extension("out")).ok();
        let expected_err = fs::read_to_string(path.with_extension("err")).ok();

        match &expected_err {
            Some(e) => {
                assert!(!out.status.success(), "{name}: devait échouer");
                assert!(stderr.contains(e.trim()), "{name}: stderr = {stderr:?}, attendu {e:?}");
            }
            None => assert!(out.status.success(), "{name}: échec inattendu : {stderr}"),
        }
        if let Some(expected) = expected_out {
            assert_eq!(stdout, expected, "{name}: sortie différente");
        } else if expected_err.is_none() {
            panic!("{name}: ni .out ni .err");
        }
    }
}

// ---- CLI ----

fn run_ok(args: &[&str]) -> (String, String) {
    let out = lisp(args, &here());
    assert!(out.status.success(), "{args:?}");
    (
        String::from_utf8_lossy(&out.stdout).into_owned(),
        String::from_utf8_lossy(&out.stderr).into_owned(),
    )
}

#[test]
fn disasm_option_lists_code_without_running() {
    let (stdout, _) = run_ok(&["--disasm", "--no-prelude", "fib.lisp"]);
    assert!(stdout.starts_with("main:\n"), "{stdout}");
    assert!(stdout.contains("\nfib:\n") && stdout.contains("call fib 1"), "{stdout}");
    assert!(!stdout.contains("\n0\n1\n1\n"), "ne doit rien exécuter");
}

#[test]
fn trace_option_writes_each_instruction_to_stderr() {
    let (stdout, stderr) = run_ok(&["--trace", "--no-prelude", "gcd.lisp"]);
    assert_eq!(stdout, "6\n1\n9\n");
    assert!(stderr.contains("alloc"));
    assert!(
        stderr.contains("gcd") && stderr.contains("sp=") && stderr.contains("halt"),
        "{stderr}"
    );
}

#[test]
fn runtime_errors_print_a_backtrace() {
    let out = lisp(&["err_assert.lisp"], &here());
    assert_eq!(out.status.code(), Some(2));
    let stderr = String::from_utf8_lossy(&out.stderr);
    assert!(stderr.contains("runtime error: trap 2"), "{stderr}");
    assert!(stderr.contains("#0 check+") && stderr.contains("#1 main+"), "{stderr}");
    // fichier, ligne et valeurs des paramètres de chaque cadre
    assert!(stderr.contains("(err_assert.lisp:2) x=0"), "{stderr}");
    assert!(stderr.contains("(err_assert.lisp:5)"), "{stderr}");
}

fn here() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/lang")
}

#[test]
fn exit_codes() {
    let d = here();
    assert_eq!(lisp(&["fib.lisp"], &d).status.code(), Some(0));
    assert_eq!(lisp(&["err_unknown_var.lisp"], &d).status.code(), Some(1));
    assert_eq!(lisp(&["err_div_zero.lisp"], &d).status.code(), Some(2));
    assert_eq!(lisp(&["missing.lisp"], &d).status.code(), Some(1));
    assert_eq!(lisp(&[], &d).status.code(), Some(1));
    assert_eq!(lisp(&["--help"], &d).status.code(), Some(0));
}

#[test]
fn bad_options() {
    let d = here();
    for args in [&["--heap"][..], &["--heap", "abc", "fib.lisp"], &["--bogus", "fib.lisp"]] {
        let out = lisp(args, &d);
        assert_eq!(out.status.code(), Some(1), "{args:?}");
        assert!(String::from_utf8_lossy(&out.stderr).contains("usage"), "{args:?}");
    }
}

#[test]
fn heap_option_is_honoured() {
    let d = here();
    let out = lisp(&["--heap", "1024", "heap_size.lisp"], &d);
    assert_eq!(String::from_utf8_lossy(&out.stdout), "8192\n");
}

#[test]
fn stack_option_limits_recursion() {
    let d = here();
    let out = lisp(&["--stack", "64", "factorial.lisp"], &d);
    assert_eq!(out.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&out.stderr).contains("stack overflow"));
}

#[test]
fn several_files_form_one_program() {
    let d = here().join("multi");
    let out = lisp(&["lib.lisp", "main.lisp"], &d);
    assert_eq!(String::from_utf8_lossy(&out.stdout), "42\n");
    let out = lisp(&["lib.lisp", "bad.lisp"], &d);
    assert_eq!(out.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&out.stderr).starts_with("bad.lisp:"));
    // erreur d'analyse : attribuée au fichier qui la contient
    let out = lisp(&["lib.lisp", "badref.lisp"], &d);
    assert_eq!(out.status.code(), Some(1));
    let stderr = String::from_utf8_lossy(&out.stderr);
    assert!(stderr.starts_with("badref.lisp:2:"), "{stderr}");
    assert!(stderr.contains("unknown variable `missing-name`"), "{stderr}");
}
