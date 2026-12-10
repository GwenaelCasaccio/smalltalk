//! Tests Lisp (`lisp --test`, `src/lang/test.lisp`) : les suites de `tests/lisptest/*.lisp`
//! passent ; les échecs attendus (`tests/lisptest/failing/`) donnent position, texte et valeurs ;
//! chaque test tourne dans une copie de la VM (une erreur ne fait échouer que lui).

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
            let last = out.lines().last().unwrap_or("");
            assert!(
                (last.ends_with("expectations: ok") || last.contains("expectations: ok, ")) && !out.starts_with("0 tests"),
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
fn a_vm_error_fails_only_its_test() {
    // chaque test dans une copie de la VM : l'erreur, la pile d'appels jusqu'au test, le budget
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "--test-budget", "100000", "tests/lisptest/failing/crashes.lisp"])
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    let f = "tests/lisptest/failing/crashes.lisp";
    assert_eq!(
        text(&o.stdout),
        format!(
            "FAIL test-crash
  {f}:5: (expect-eq 1 2)
    got 1, expected 2
  runtime error: division by zero
    #0 helper+2 ({f}:3) x=0
    #1 test-crash+5 ({f}:6)
FAIL test-endless
  runtime error: instruction limit exceeded
    #0 spin+0 ({f}:8)
    #1 test-endless+0 ({f}:9)
FAIL test-expect-error
  {f}:13: (expect-error \"division\" returns)
    no error, expected an error with \"division\"
  {f}:14: (expect-error \"overflow\" divides))
    error \"division by zero\", expected an error with \"overflow\"
4 tests, 3 expectations: 3 failed
"
        )
    );
}

#[test]
fn without_isolation_a_vm_error_stops_the_run_in_its_test() {
    let dir = std::env::temp_dir().join(format!("lisptest-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let p = dir.join("crash.lisp");
    std::fs::write(
        &p,
        "(define (test-ok) (expect 1))\n(define (test-crash)\n  (expect-eq (/ 1 0) 0))\n(define (test-never) (expect 1))\n",
    )
    .unwrap();
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .args(["--test", "--no-isolate"])
        .arg(&p)
        .output()
        .unwrap();
    let err = text(&o.stderr);
    assert_eq!(o.status.code(), Some(2), "{err}");
    assert!(err.contains("runtime error") && err.contains("test-crash"), "{err}");
    // isolés : le test suivant tourne, la suite échoue seulement
    let o = lisp_test(&[&p]);
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    assert!(
        text(&o.stdout).ends_with("3 tests, 2 expectations: 1 failed\n"),
        "{}",
        text(&o.stdout)
    );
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

#[test]
fn properties_are_shrunk_and_seeded() {
    // contre-exemple réduit, numéro du cas, pas de réduction et graine ; la même graine redonne la
    // même sortie, une autre graine d'autres valeurs (mais le même minimum pour un entier)
    let run = |seed: Option<&str>| {
        let mut c = Command::new(env!("CARGO_BIN_EXE_lisp"));
        c.current_dir(env!("CARGO_MANIFEST_DIR")).arg("--test");
        if let Some(s) = seed {
            c.args(["--seed", s]);
        }
        let o = c.arg("tests/lisptest/failing/properties.lisp").output().unwrap();
        assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
        text(&o.stdout)
    };
    let f = "tests/lisptest/failing/properties.lisp";
    assert_eq!(
        run(None),
        format!(
            "FAIL test-shrinks
  {f}:10: (expect-property (gen-int 0 100000) small)
    falsified by 1000 (case 2 of 100, 9 shrinks, seed 1)
  {f}:11: (expect-property (gen-string 30) no-q)
    falsified by \"q\" (case 25 of 100, 2 shrinks, seed 1)
  {f}:12: (expect-property (gen-vec (gen-int 0 50) 20) sum-small))
    falsified by [43 7 50] (case 17 of 100, 3 shrinks, seed 1)
2 tests, 4 expectations: 1 failed
"
        )
    );
    assert_eq!(run(Some("1")), run(None));
    let other = run(Some("7"));
    assert!(other.contains("falsified by 1000 (case 2 of 100, 12 shrinks, seed 7)"), "{other}");
    assert_ne!(other, run(None));
}

#[test]
fn coverage_counts_the_lines_run_by_the_isolated_tests() {
    // les corps des tests tournent dans des copies de la VM : leurs lignes comptent ; la fonction
    // qui n'est pas un test (un paramètre) n'est jamais exécutée ; LCOV ligne par ligne
    let dir = std::env::temp_dir().join(format!("vm-lisptest-cov-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let lcov = dir.join("t.lcov");
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "--coverage-lcov"])
        .arg(&lcov)
        .arg("tests/lisptest/failing/expectations.lisp")
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    let out = text(&o.stdout);
    let f = "tests/lisptest/failing/expectations.lisp";
    assert!(out.contains(&format!("\n  {f}: 10/11 lines (90.9%), not run: 20\n")), "{out}");
    assert!(out.contains("\n  stdlib.lisp: "), "{out}");
    assert!(!out.contains("<lisp-test>"), "{out}");
    let l = std::fs::read_to_string(&lcov).unwrap();
    let mine = &l[l.find(&format!("SF:{f}")).unwrap()..];
    assert!(mine.starts_with(&format!("SF:{f}\nDA:2,1\n")), "{mine}");
    assert!(
        mine.contains("DA:16,1\n") && mine.contains("DA:20,0\nLF:11\nLH:10\nend_of_record"),
        "{mine}"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn more_expectations_and_skips() {
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "tests/lisptest/failing/more.lisp"])
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    let f = "tests/lisptest/failing/more.lisp";
    assert_eq!(
        text(&o.stdout),
        format!(
            "FAIL test-ne-in
  {f}:4: (expect-ne 3 3)
    got 3, expected something else
  {f}:5: (expect-in 7 0 5)
    got 7, expected between 0 and 5
  {f}:6: (expect-in -1 0 5))
    got -1, expected between 0 and 5
FAIL test-bytes
  {f}:9: (expect-bytes a b 27)
    bytes differ at offset 5: got 66 67 68 69 6a 6b 6c 6d 6e 6f 70 71 72 73 74 75 …, expected 46 67 68 69 6a 6b 6c 6d 6e 6f 70 71 72 73 74 75 …
  {f}:11: (expect-bytes a b 8)))
    bytes differ at offset 5: got 66 67 68, expected 46 67 68
SKIP test-skipped: raison \"citée\"
FAIL test-bad-doubles
  {f}:15: (stub! \"nope\" \"price\")
    no function \"nope\" with a source
  {f}:16: (stub! \"price\" \"no-such-function\")
    double refused: {f}:13:45: unknown function `no-such-function` (use `call` for function values)
4 tests, 7 expectations: 3 failed, 1 skipped
"
        )
    );
}

#[test]
fn only_selects_tests_by_name() {
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "--only", "bytes", "tests/lisptest/failing/more.lisp"])
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4));
    let out = text(&o.stdout);
    assert!(
        out.starts_with("FAIL test-bytes\n") && out.ends_with("1 tests, 3 expectations: 1 failed\n"),
        "{out}"
    );
    // un texte avec guillemets : un littéral Lisp échappé ; aucun test
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "--only", "\"\\x", "tests/lisptest/failing/more.lisp"])
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(0), "{}", text(&o.stderr));
    assert_eq!(text(&o.stdout), "0 tests, 0 expectations: ok\n");
}

#[test]
fn junit_report() {
    let dir = std::env::temp_dir().join(format!("lisptest-junit-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let xml = dir.join("report.xml");
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["--test", "--test-budget", "100000", "--junit"])
        .arg(&xml)
        .args(["tests/lisptest/failing/crashes.lisp", "tests/lisptest/organisation.lisp"])
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    let report = std::fs::read_to_string(&xml).unwrap();
    std::fs::remove_dir_all(&dir).unwrap();
    // durées masquées (temps réel)
    let mut masked = String::new();
    let mut rest = report.as_str();
    while let Some(i) = rest.find("time=\"") {
        masked.push_str(&rest[..i + 6]);
        rest = &rest[i + 6..];
        let j = rest.find('"').unwrap();
        assert!(rest[..j].chars().all(|c| c.is_ascii_digit() || c == '.'), "{report}");
        masked.push('T');
        rest = &rest[j..];
    }
    masked.push_str(rest);
    let c = "tests/lisptest/failing/crashes.lisp";
    let g = "tests/lisptest/organisation.lisp";
    assert_eq!(
        masked,
        format!(
            r#"<?xml version="1.0" encoding="UTF-8"?>
<testsuites tests="8" failures="1" errors="2" skipped="1" time="T">
  <testsuite name="{c}" tests="4" failures="1" errors="2" skipped="0" time="T">
    <testcase classname="{c}" name="test-crash" time="T">
      <error message="runtime error: division by zero">FAIL test-crash
  {c}:5: (expect-eq 1 2)
    got 1, expected 2
  runtime error: division by zero
    #0 helper+2 ({c}:3) x=0
    #1 test-crash+5 ({c}:6)
</error>
    </testcase>
    <testcase classname="{c}" name="test-endless" time="T">
      <error message="runtime error: instruction limit exceeded">FAIL test-endless
  runtime error: instruction limit exceeded
    #0 spin+0 ({c}:8)
    #1 test-endless+0 ({c}:9)
</error>
    </testcase>
    <testcase classname="{c}" name="test-expect-error" time="T">
      <failure message="expectation failed">FAIL test-expect-error
  {c}:13: (expect-error &quot;division&quot; returns)
    no error, expected an error with &quot;division&quot;
  {c}:14: (expect-error &quot;overflow&quot; divides))
    error &quot;division by zero&quot;, expected an error with &quot;overflow&quot;
</failure>
    </testcase>
    <testcase classname="{c}" name="test-after" time="T"/>
  </testsuite>
  <testsuite name="{g}" tests="4" failures="0" errors="0" skipped="1" time="T">
    <testcase classname="{g}" name="test-setup-runs-before-each-test" time="T"/>
    <testcase classname="{g}" name="test-setup-gives-a-fresh-state" time="T"/>
    <testcase classname="{g}" name="test-skipped-in-the-middle" time="T">
      <skipped message="pas ici"/>
    </testcase>
    <testcase classname="{g}" name="test-more-expectations" time="T"/>
  </testsuite>
</testsuites>
"#
        )
    );
}

#[test]
fn doubles_without_isolation_and_with_inlining() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/lisptest/doubles.lisp");
    // sans isolation : le lanceur rend les sources d'origine après chaque test
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .args(["--test", "--no-isolate"])
        .arg(&dir)
        .output()
        .unwrap();
    assert!(o.status.success(), "{}{}", text(&o.stdout), text(&o.stderr));
    // avec l'inlining : les appels déjà inlinés dans le test en cours ne voient pas la doublure
    let o = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .args(["--test", "--inline"])
        .arg(&dir)
        .output()
        .unwrap();
    assert_eq!(o.status.code(), Some(4), "{}", text(&o.stderr));
    assert!(text(&o.stdout).contains("FAIL test-stub-replaces-and-reaches-inlined-callers"));
}
