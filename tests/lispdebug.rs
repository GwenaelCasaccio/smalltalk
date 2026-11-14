//! Débogueur Lisp, vrais binaires : `lisp --debug-server` / `--debug` pilotés par leur entrée, et un
//! programme débogué dans un autre processus depuis Smalltalk (`st`, LispRemoteDebuggee).

use std::io::Write;
use std::path::PathBuf;
use std::process::{Command, Stdio};

const PROG: &str = "(define (add a b)
  (let ((s (+ a b)))
    (print s)
    s))
(print (add 2 3))
(print 7)
";

fn quoted(p: &std::path::Path) -> String {
    format!("'{}'", p.display())
}

fn temp_dir(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-lispdebug-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

fn lisp(args: &[&str], dir: &PathBuf, input: &str) -> (String, String, Option<i32>) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_lisp"))
        .args(args)
        .current_dir(dir)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(input.as_bytes()).unwrap();
    let out = child.wait_with_output().unwrap();
    (
        String::from_utf8_lossy(&out.stdout).into_owned(),
        String::from_utf8_lossy(&out.stderr).into_owned(),
        out.status.code(),
    )
}

#[test]
fn the_debug_server_answers_each_command_with_an_end_marker() {
    let dir = temp_dir("server");
    std::fs::write(dir.join("p.lisp"), PROG).unwrap();
    let (out, err, code) = lisp(
        &["--debug-server", "p.lisp"],
        &dir,
        "break add\ncontinue\nlocals\nnext\nnext\nprint s\ncontinue\nquit\n",
    );
    assert_eq!(code, Some(0), "{err}");
    let replies: Vec<&str> = out.split("@end\n").collect();
    assert!(
        replies[0].starts_with("state ready\nat ") && replies[0].ends_with("\tmain\tp.lisp\t5\n"),
        "{}",
        replies[0]
    );
    assert!(replies[1].starts_with("breakpoint add\t"), "{}", replies[1]);
    assert!(
        replies[2].starts_with("state break\nat ") && replies[2].ends_with("\tadd\tp.lisp\t1\n"),
        "{}",
        replies[2]
    );
    assert_eq!(replies[3], "var a\t2\nvar b\t3\nvar s\t?\nok\n");
    assert_eq!(replies[6], "value 5\n");
    assert_eq!(replies[7], "state halt\n> 5\n> 5\n> 7\n");
    // une erreur de compilation : code 1, message sur stderr
    std::fs::write(dir.join("e.lisp"), "(+ 1 nope)\n").unwrap();
    let (_, err, code) = lisp(&["--debug-server", "e.lisp"], &dir, "");
    assert_eq!(code, Some(1));
    assert!(err.contains("e.lisp:1:6: unknown variable `nope`"), "{err}");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn the_interactive_debugger_prompts() {
    let dir = temp_dir("prompt");
    std::fs::write(dir.join("p.lisp"), PROG).unwrap();
    let (out, _, code) = lisp(&["--debug", "p.lisp"], &dir, "step\nbt\nq\n");
    assert_eq!(code, Some(0));
    assert!(out.starts_with("state ready\n"), "{out}");
    assert_eq!(out.matches("(lisp) ").count(), 3, "{out}");
    assert!(out.contains("frame 0\tadd+0 (p.lisp:1) a=2 b=3 s=?"), "{out}");
    assert!(!out.contains("@end"));
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn smalltalk_debugs_a_lisp_program_in_another_process() {
    let dir = temp_dir("remote");
    let prog = dir.join("p.lisp");
    std::fs::write(&prog, PROG).unwrap();
    let script = dir.join("d.st");
    std::fs::write(
        &script,
        format!(
            "Eval [ | r |
  r := Lisp debugRemote: {path}.
  {{r reason. r functionName. r line}} printNl.
  r break: 'add'.
  r continue.
  {{r reason. r functionName}} printNl.
  r backtrace size printNl.
  (r locals: 0) printNl.
  r next. r next.
  (r print: 's') printNl.
  ((r listing collect: [:l | l at: 2]) includes: '=>') printNl.
  r continue.
  r reason printNl.
  r output printNl.
  r close.
  r isClosed printNl.
  ([Lisp debugRemote: {bad}] on: LispError do: [:e | (e messageText indexOfSubstring: 'unknown variable') > 0]) printNl ]\n",
            path = quoted(&prog),
            bad = quoted(&dir.join("e.lisp"))
        ),
    )
    .unwrap();
    std::fs::write(dir.join("e.lisp"), "(+ 1 nope)\n").unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(&script)
        .env("HOME", &dir)
        .env("ST_IMAGE_DIR", dir.join("img"))
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{stdout}{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(
        stdout,
        "('ready' 'main' 5 )\n('break' 'add' )\n2\n('a'->'2' 'b'->'3' 's'->'?' )\n'5'\ntrue\n'halt'\nOrderedCollection ('5' '5' '7' )\ntrue\ntrue\n"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn the_lisp_sessions_tool_debugs_a_program_in_another_process() {
    let dir = temp_dir("sessions");
    let prog = dir.join("p.lisp");
    std::fs::write(&prog, PROG).unwrap();
    let script = dir.join("d.st");
    std::fs::write(
        &script,
        format!(
            "Eval [ | d t s w |
  d := Desktop on: (Screen width: 120 height: 40).
  t := LispSessionsTool openIn: d.
  s := t open: {path} remote: true.
  s kindLabel printNl.
  s stateLabel printNl.
  w := d windows last.
  w title printNl.
  d handleEvent: $c value.
  s stateLabel printNl.
  s debuggee output printNl.
  d close: w.
  s isClosed printNl.
  s close.
  s isClosed printNl.
  s restart.
  s isClosed printNl.
  s stateLabel printNl.
  s forget.
  s isClosed printNl.
  LispSession all size printNl ]\n",
            path = quoted(&prog)
        ),
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(&script)
        .env("HOME", &dir)
        .env("ST_IMAGE_DIR", dir.join("img"))
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{stdout}{}", String::from_utf8_lossy(&out.stderr));
    let name = prog.display().to_string();
    assert_eq!(
        stdout,
        format!(
            "'processus'\n'ready · main:5'\n'Débogueur Lisp : {name}'\n'halt'\nOrderedCollection ('5' '5' '7' )\nfalse\ntrue\nfalse\n'ready · main:5'\ntrue\n0\n"
        )
    );
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn the_lisp_cli_compiles_live_code_with_either_compiler() {
    // `lisp --lisp-compiler` : le code compilé à l'exécution passe par le compilateur Lisp écrit en
    // Lisp ; mêmes résultats et mêmes messages d'erreur que par le service de la VM, erreurs du
    // programme toujours attribuées à son fichier
    let dir = temp_dir("lc-cli");
    std::fs::write(
        dir.join("live.lisp"),
        "(define (sq x) (* x x))
(define (twice x) (+ (sq x) (sq x)))
(print (twice 3))
(print (dbg-eval \"u1\" \"(define (sq x) (+ x 100)) (twice 3)\"))
(print (twice 3))
(print (dbg-compile! \"u2\" \"(define (bad) nope)\"))
(put-str dbg-compile-message) (putchar 10)
(print (if (= dbg-compiler 0) 0 1))
",
    )
    .unwrap();
    std::fs::write(dir.join("bad.lisp"), "(print 1)\n(print nope)\n").unwrap();
    let (service, err, code) = lisp(&["live.lisp"], &dir, "");
    assert_eq!(code, Some(0), "{err}");
    let (lc, err, code) = lisp(&["--lisp-compiler", "live.lisp"], &dir, "");
    assert_eq!(code, Some(0), "{err}");
    assert_eq!(service, "18\n206\n206\n-1\nu2:1:15: unknown variable `nope`\n0\n");
    assert_eq!(lc, "18\n206\n206\n-1\nu2:1:15: unknown variable `nope`\n1\n");
    let (_, err, code) = lisp(&["--lisp-compiler", "bad.lisp"], &dir, "");
    assert_eq!(code, Some(1));
    assert!(err.starts_with("bad.lisp:2:8: unknown variable `nope`"), "{err}");
    let (_, err, code) = lisp(&["--lisp-compiler", "--no-prelude", "bad.lisp"], &dir, "");
    assert_eq!(code, Some(1));
    assert!(err.contains("needs the prelude"), "{err}");
    let _ = std::fs::remove_dir_all(&dir);
}
