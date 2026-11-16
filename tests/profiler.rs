//! Profileur du code Smalltalk : fichiers au format callgrind produits par le vrai binaire `st`
//! (vrai système de fichiers, répertoire temporaire), relus par `callgrind_annotate` (valgrind)
//! quand il est installé.

use std::path::PathBuf;
use std::process::Command;

fn temp_dir(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-prof-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// Lance `st` sur `script` (HOME = dir) ; rend stdout.
fn run_st(dir: &PathBuf, args: &[&str], script: &str) -> String {
    let path = dir.join("script.st");
    std::fs::write(&path, script).unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(args)
        .arg(&path)
        .env("HOME", dir)
        .env("PROFILE_OUT", dir.join("out.callgrind"))
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}{}",
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
    String::from_utf8_lossy(&out.stdout).into_owned()
}

/// Sortie de `callgrind_annotate fichier`, ou None s'il n'est pas installé.
fn annotate(file: &PathBuf) -> Option<String> {
    let out = Command::new("callgrind_annotate").arg(file).output().ok()?;
    assert!(
        out.status.success(),
        "callgrind_annotate : {}",
        String::from_utf8_lossy(&out.stderr)
    );
    Some(String::from_utf8_lossy(&out.stdout).into_owned())
}

const HANDMADE: &str = "Eval [ | p main fib c |
  p := ProfileData events: #('Instr' 'Alloc').
  main := p function: 'UndefinedObject>>doit' file: 'doit.st' line: 1.
  fib := p function: 'F>>fib:' file: 'F.st' line: 3.
  main addSelf: #(10 0) line: 1.
  fib addSelf: #(500 24) line: 4.
  c := main callTo: fib line: 2.
  c addCount: 1; addCosts: #(1200 24).
  c := fib callTo: fib line: 4.
  c addCount: 8; addCosts: #(700 0).
  p writeCallgrind: (Fs getenv: 'PROFILE_OUT') ]
";

#[test]
fn a_handmade_profile_is_read_by_callgrind_annotate() {
    let dir = temp_dir("handmade");
    run_st(&dir, &["--no-image"], HANDMADE);
    let file = dir.join("out.callgrind");
    let text = std::fs::read_to_string(&file).unwrap();
    assert!(text.contains("summary: 510 24"), "{text}");
    if let Some(a) = annotate(&file) {
        assert!(a.contains("510"), "{a}");
        assert!(a.contains("F>>fib:"), "{a}");
        assert!(a.contains("UndefinedObject>>doit"), "{a}");
    }
    let _ = std::fs::remove_dir_all(&dir);
}

const FIB: &str = "Object subclass: PFib [
  fib: n [
    n < 2 ifTrue: [^n].
    ^(self fib: n - 1) + (self fib: n - 2)
  ]
]
Eval [ | r |
  r := Profiler spyOn: [PFib new fib: 20] period: 5000.
  r value printNl.
  r writeCallgrind: (Fs getenv: 'PROFILE_OUT') ]
";

#[test]
fn a_real_profile_and_its_sources_are_annotated() {
    let dir = temp_dir("fib");
    let out = run_st(&dir, &["--no-image"], FIB);
    assert_eq!(out, "6765\n");
    let file = dir.join("out.callgrind");
    let text = std::fs::read_to_string(&file).unwrap();
    assert!(text.contains(") PFib>>fib:\n"), "{text}");
    let src = std::fs::read_to_string(dir.join("out.callgrind.sources/PFib.st")).unwrap();
    assert!(src.contains("fib: n ["), "{src}");
    if let Some(a) = annotate(&file) {
        assert!(a.contains("PFib>>fib:"), "{a}");
        // sources trouvées par leur chemin absolu : le corps de fib: annoté
        assert!(a.contains("Auto-annotated source"), "{a}");
        assert!(a.contains("^(self fib: n - 1) + (self fib: n - 2)"), "{a}");
    }
    let _ = std::fs::remove_dir_all(&dir);
}
