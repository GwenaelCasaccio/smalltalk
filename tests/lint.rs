//! Vérifications statiques du Lisp (`vm::lang::lint`) : le prélude, le runtime Smalltalk et le
//! compilateur Lisp n'ont aucun avertissement ; chaque avertissement sur un exemple.

mod common;

use vm::lang::lint::{Warning, lint_named};
use vm::lang::{CompileOptions, LISP_COMPILER};

/// Prélude, `st/*.lisp` puis le compilateur Lisp, comme la CLI `st`.
fn runtime_warnings() -> Vec<Warning> {
    let files = common::files("st", "lisp");
    let texts: Vec<(String, String)> = files
        .iter()
        .map(|p| {
            let name = format!("st/{}", p.file_name().unwrap().to_string_lossy());
            (name, std::fs::read_to_string(p).unwrap())
        })
        .collect();
    let mut srcs: Vec<(&str, &str)> = texts.iter().map(|(n, t)| (n.as_str(), t.as_str())).collect();
    srcs.extend(LISP_COMPILER);
    lint_named(&srcs, &CompileOptions::default()).unwrap()
}

fn lint(src: &str) -> Vec<String> {
    let opts = CompileOptions {
        prelude: false,
        ..CompileOptions::default()
    };
    lint_named(&[("t.lisp", src)], &opts)
        .unwrap()
        .iter()
        .map(|w| w.to_string())
        .collect()
}

#[test]
fn the_runtime_has_no_warnings() {
    let ws = runtime_warnings();
    let text: Vec<String> = ws.iter().map(|w| w.to_string()).collect();
    assert!(ws.is_empty(), "{} avertissements :\n{}", ws.len(), text.join("\n"));
}

#[test]
fn unread_locals() {
    assert_eq!(
        lint("(define (f a) (let ((x 1) (_y 2) (z 3)) (set! x 4) z))\n(f 1)"),
        ["t.lisp:1:22: warning: local `x` is never read"]
    );
    // un define dans une fonction est un local ; les paramètres ne sont pas vérifiés
    assert_eq!(
        lint("(define (f a) (define k 2) 0)"),
        ["t.lisp:1:23: warning: local `k` is never read"]
    );
    // atomic-cas! garde l'attendu dans une liaison cachée, lue
    assert!(lint("(define c 0)\n(define (f) (atomic-cas! c 0 1))").is_empty());
}

#[test]
fn shadowed_locals() {
    assert_eq!(
        lint("(define (f n) (let ((n 1)) (let ((m n)) (let ((m 2)) (+ n m)))))"),
        [
            "t.lisp:1:22: warning: `n` shadows an enclosing local",
            "t.lisp:1:35: warning: local `m` is never read",
            "t.lisp:1:48: warning: `m` shadows an enclosing local"
        ]
    );
    // une nouvelle liaison dont la valeur lit l'ancienne est voulue : `(let ((n (f n))) …)`
    assert!(lint("(define (f n) (let ((n (+ n 1))) (let ((m n)) (let ((m (* m 2))) m))))").is_empty());
    // une globale du même nom n'est pas signalée
    assert!(lint("(define n 1)\n(define (f) (let ((n 2)) n))").is_empty());
}

#[test]
fn the_lisp_cli_lints_without_running() {
    let dir = std::env::temp_dir().join(format!("vm-lint-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let run = |name: &str, src: &str| {
        let f = dir.join(name);
        std::fs::write(&f, src).unwrap();
        let out = std::process::Command::new(env!("CARGO_BIN_EXE_lisp"))
            .arg("--lint")
            .arg(&f)
            .output()
            .unwrap();
        (
            out.status.code(),
            String::from_utf8(out.stdout).unwrap(),
            String::from_utf8(out.stderr).unwrap(),
        )
    };
    let (code, stdout, stderr) = run("w.lisp", "(define (f a)\n  (let ((x 1)) a))\n(print (f 2))\n");
    assert_eq!((code, stdout.as_str()), (Some(3), ""));
    assert!(stderr.ends_with("w.lisp:2:10: warning: local `x` is never read\n"), "{stderr}");
    assert_eq!(run("ok.lisp", "(print 1)\n").0, Some(0));
    let (code, _, stderr) = run("bad.lisp", "(print y)\n");
    assert_eq!(code, Some(1));
    assert!(stderr.ends_with("bad.lisp:1:8: unknown variable `y`\n"), "{stderr}");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn unreachable_code() {
    assert_eq!(
        lint("(define (f x) (if x (begin (return 1) (print 2))) (trap 3) 0)"),
        ["t.lisp:1:39: warning: unreachable code", "t.lisp:1:60: warning: unreachable code"]
    );
}

#[test]
fn void_conditions() {
    assert_eq!(
        lint("(define x 0)\n(if (set! x 1) 1 2)\n(while (store 8 x) 0)\n(cond ((print 1) 2) (else 3))"),
        [
            "t.lisp:2:5: warning: this condition is always false",
            "t.lisp:3:8: warning: this condition is always false",
            "t.lisp:4:8: warning: this condition is always false"
        ]
    );
}
