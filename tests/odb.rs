//! Base objet (étape 8) avec de vrais processus `st` sur un même répertoire : verrous `flock` et
//! `fsync` réels, rattrapage du journal, conflits entre processus, oids sans collision, et un
//! processus tué en plein travail (`kill -9`) sans casser la base.

use std::path::{Path, PathBuf};
use std::process::{Child, Command, Output, Stdio};
use std::time::{Duration, Instant};

fn st() -> &'static str {
    env!("CARGO_BIN_EXE_st")
}

fn tempdir(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-odb-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// Script commun : la base est `ODB_DIR`, l'étiquette `ODB_TAG`, le nombre d'incréments `ODB_N`.
const WORKER: &str = r#"Eval [
  | db tag n |
  db := ObjectDB open: (Fs getenv: 'ODB_DIR').
  tag := Fs getenv: 'ODB_TAG'.
  n := (Fs getenv: 'ODB_N') asInteger.
  ObjectDB retries: 100000.
  1 to: n do: [:i |
    db transactionRetrying: [
      "le compteur et la liste changent ensemble : un commit est tout ou rien"
      db at: #count put: (db at: #count) + 1.
      (db at: #items) add: tag copy]].
  Transcript showCr: 'fini ' , tag
]
"#;

const INIT: &str = r#"Eval [
  | db |
  db := ObjectDB open: (Fs getenv: 'ODB_DIR').
  db transaction: [db at: #count put: 0. db at: #items put: OrderedCollection new].
  Transcript showCr: 'init'
]
"#;

const CHECK: &str = r#"Eval [
  | db items tags |
  db := ObjectDB read: (Fs getenv: 'ODB_DIR').
  items := db at: #items.
  tags := Dictionary new.
  items do: [:t | tags at: t put: (tags at: t ifAbsent: [0]) + 1].
  "chaque élément est un objet à lui (oids attribués sans collision entre processus)"
  Transcript showCr: 'count ' , (db at: #count) printString.
  Transcript showCr: 'items ' , items size printString.
  Transcript showCr: 'distinct ' , (Set new addAll: (items asArray collect: [:x | db oidOf: x]); yourself) size printString.
  (tags keys asArray sort: [:a :b | a <= b]; yourself) do: [:k |
    Transcript showCr: k , ' ' , (tags at: k) printString]
]
"#;

fn write_scripts(d: &Path) {
    std::fs::write(d.join("worker.st"), WORKER).unwrap();
    std::fs::write(d.join("init.st"), INIT).unwrap();
    std::fs::write(d.join("check.st"), CHECK).unwrap();
}

fn command(d: &Path, script: &str, tag: &str, n: u32) -> Command {
    let mut c = Command::new(st());
    c.args(["--no-extensions", "--no-world-template"])
        .arg(d.join(script))
        .env("HOME", d)
        .env("ODB_DIR", d.join("base.odb"))
        .env("ODB_TAG", tag)
        .env("ODB_N", n.to_string())
        .stdin(Stdio::null());
    c
}

fn run(d: &Path, script: &str) -> String {
    let out: Output = command(d, script, "-", 0).output().unwrap();
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    assert!(out.status.success(), "{script} : {text}{}", String::from_utf8_lossy(&out.stderr));
    text
}

fn spawn(d: &Path, tag: &str, n: u32) -> Child {
    command(d, "worker.st", tag, n)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap()
}

fn finish(c: Child) -> String {
    let out = c.wait_with_output().unwrap();
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    assert!(out.status.success(), "travailleur : {text}{}", String::from_utf8_lossy(&out.stderr));
    text
}

fn line<'a>(text: &'a str, key: &str) -> &'a str {
    text.lines()
        .find_map(|l| l.strip_prefix(key))
        .unwrap_or_else(|| panic!("{key} absent de :\n{text}"))
        .trim()
}

#[test]
fn concurrent_st_processes_share_one_database() {
    let d = tempdir("concurrent");
    write_scripts(&d);
    assert!(run(&d, "init.st").contains("init"));
    // trois processus incrémentent en même temps le même compteur
    let workers: Vec<Child> = ["a", "b", "c"].iter().map(|t| spawn(&d, t, 15)).collect();
    for w in workers {
        assert!(finish(w).contains("fini"));
    }
    let check = run(&d, "check.st");
    assert_eq!(line(&check, "count "), "45", "{check}");
    assert_eq!(line(&check, "items "), "45");
    assert_eq!(line(&check, "distinct "), "45");
    for t in ["a", "b", "c"] {
        assert_eq!(line(&check, &format!("{t} ")), "15", "{check}");
    }

    // un processus tué en plein travail : chaque commit reste tout ou rien, les autres continuent
    let mut victim = spawn(&d, "k", 100_000);
    let log = d.join("base.odb").join("log-000001");
    let start_len = std::fs::metadata(&log).unwrap().len();
    let deadline = Instant::now() + Duration::from_secs(60);
    while std::fs::metadata(&log).unwrap().len() < start_len + 2000 {
        assert!(Instant::now() < deadline, "le processus n'écrit rien");
        std::thread::sleep(Duration::from_millis(20));
    }
    victim.kill().unwrap();
    victim.wait().unwrap();
    let check = run(&d, "check.st");
    let count: u32 = line(&check, "count ").parse().unwrap();
    assert!(count > 45, "{check}");
    assert_eq!(line(&check, "items ").parse::<u32>().unwrap(), count, "{check}");
    assert!(finish(spawn(&d, "z", 3)).contains("fini"));
    let check = run(&d, "check.st");
    assert_eq!(line(&check, "count ").parse::<u32>().unwrap(), count + 3, "{check}");
    assert_eq!(line(&check, "items ").parse::<u32>().unwrap(), count + 3);
    assert_eq!(line(&check, "distinct ").parse::<u32>().unwrap(), count + 3);
    assert_eq!(line(&check, "z "), "3");
    std::fs::remove_dir_all(&d).unwrap();
}
