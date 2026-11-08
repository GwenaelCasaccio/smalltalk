//! Tests golden : chaque `tests/lang/NAME.lisp` est exécuté avec le binaire `lisp`.
//! - `NAME.out` (optionnel) : stdout attendu exact ;
//! - `NAME.err` (optionnel) : le programme doit échouer et stderr doit contenir ce texte ;
//! - sans `.err`, le programme doit réussir.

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
                assert!(
                    stderr.contains(e.trim()),
                    "{name}: stderr = {stderr:?}, attendu {e:?}"
                );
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
    for args in [&["--heap"][..], &["--heap", "abc", "fib.lisp"], &["--bogus", "fib.lisp"], &["a.lisp", "b.lisp"]] {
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
