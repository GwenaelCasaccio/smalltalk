//! Tests Lisp (`lisp --test`, `src/lang/test.lisp`) : les suites de `tests/lisptest/*.lisp`
//! passent ; les échecs attendus (`tests/lisptest/failing/`) donnent position, texte et valeurs.

use std::path::Path;
use std::process::{Command, Output};

fn lisp_test(files: &[&Path]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_lisp")).arg("--test").args(files).output().unwrap()
}

fn text(b: &[u8]) -> String {
    String::from_utf8_lossy(b).into_owned()
}

#[test]
fn the_lisp_suites_pass() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/lisptest");
    let mut n = 0;
    for e in std::fs::read_dir(&dir).unwrap() {
        let p = e.unwrap().path();
        if p.extension().is_some_and(|x| x == "lisp") {
            let o = lisp_test(&[&p]);
            let out = text(&o.stdout);
            assert!(o.status.success(), "{}:\n{out}{}", p.display(), text(&o.stderr));
            assert!(
                out.ends_with("expectations: ok\n") && !out.starts_with("0 tests"),
                "{}: {out}",
                p.display()
            );
            n += 1;
        }
    }
    assert!(n > 0);
}

#[test]
fn failures_show_where_and_what() {
    // chemin relatif : c'est celui des messages
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "tests/lisptest/failing/expectations.lisp"])
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    let f = "tests/lisptest/failing/expectations.lisp";
    assert_eq!(
        text(&o.stdout),
        format!(
            "FAIL test-strings
  {f}:10: (expect-str \"abc\" \"abd\")
    got \"abc\", expected \"abd\"
FAIL test-failing
  {f}:16: (expect (> (sq 2) 5))
    condition is false
  {f}:17: (expect-eq (helper 1) 3)
    got 2, expected 3
  {f}:18: (expect-eq -9223372036854775808 9223372036854775807))
    got -9223372036854775808, expected 9223372036854775807
3 tests, 8 expectations: 2 failed
"
        )
    );
}

#[test]
fn a_vm_error_stops_the_run_in_its_test() {
    let dir = std::env::temp_dir().join(format!("lisptest-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let p = dir.join("crash.lisp");
    std::fs::write(
        &p,
        "(define (test-ok) (expect 1))\n(define (test-crash)\n  (expect-eq (/ 1 0) 0))\n",
    )
    .unwrap();
    let o = lisp_test(&[&p]);
    let err = text(&o.stderr);
    assert_eq!(o.status.code(), Some(2), "{err}");
    assert!(err.contains("runtime error") && err.contains("test-crash"), "{err}");
    // les tests ont besoin du prélude (métadonnées, chaînes)
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .arg("--test")
        .arg("--no-prelude")
        .arg(&p)
        .output()
        .unwrap();
    std::fs::remove_dir_all(&dir).unwrap();
    assert_eq!(o.status.code(), Some(1));
    assert!(text(&o.stderr).contains("--test needs the prelude"));
}
