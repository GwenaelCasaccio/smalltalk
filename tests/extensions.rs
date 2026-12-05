//! Extensions de l'utilisateur ($HOME/.st/extensions/*.st) chargées par la CLI `st` après le noyau :
//! dans l'hôte, puis dans le modèle des conteneurs du bac à sable des plans ; `--no-extensions`,
//! `--no-world-template`. Vrai binaire, vrai système de fichiers dans un répertoire temporaire.

use std::path::PathBuf;
use std::process::Command;

fn temp_home(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-ext-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(d.join(".st/extensions")).unwrap();
    d
}

const MEETING: &str = "OutlineNode subclass: Meeting [
  | title who |
  Meeting class >> title: t who: people [ ^self new setTitle: t who: people ]
  setTitle: t who: people [ title := t. who := people asArray ]
  title [ ^title ]
  who [ ^who ]
  kind [ ^#meeting ]
  dslCreation [ ^{'meeting:'. title. 'who:'. who} ]
]
OutlineNode extend [ meeting: t who: people [ ^self build: (Meeting title: t who: people) do: nil ] ]
Eval [ OutlineSandbox registerNode: Meeting fields: {#title -> DataType string. #who -> (DataType arrayOf: DataType string)} ]
";

const CHECK: &str = "Eval [ | o |
  (Smalltalk at: #ExtensionFiles) size printNl.
  (Smalltalk includesKey: #Meeting) printNl.
  o := [Outline fromString: 'Outline title: ''x'' do: [:n | n meeting: ''Point'' who: {''Ana''}]']
    on: OutlineError do: [:e | e messageText].
  (o isString ifTrue: [o] ifFalse: [o children first who]) printNl.
  World template isNil printNl ]
";

fn run_st(home: &PathBuf, args: &[&str]) -> String {
    let script = home.join("check.st");
    std::fs::write(&script, CHECK).unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(args)
        .arg(&script)
        .env("HOME", home)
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

#[test]
fn extensions_are_loaded_in_the_host_and_in_the_sandbox() {
    let home = temp_home("loaded");
    std::fs::write(home.join(".st/extensions/meeting.st"), MEETING).unwrap();
    let out = run_st(&home, &[]);
    assert_eq!(out, "1\ntrue\n('Ana' )\nfalse\n");
    // sans le modèle cloné du démarrage : le bac à sable (noyau réduit) fonctionne toujours
    let out = run_st(&home, &["--no-world-template"]);
    assert_eq!(out, "1\ntrue\n('Ana' )\ntrue\n");
    // sans les extensions : le genre est inconnu
    let out = run_st(&home, &["--no-extensions"]);
    assert_eq!(out, "0\nfalse\n'outline not loaded: doesNotUnderstand: meeting:who:'\nfalse\n");
    let _ = std::fs::remove_dir_all(&home);
}

#[test]
fn a_broken_extension_stops_the_startup_with_an_error() {
    let home = temp_home("broken");
    std::fs::write(home.join(".st/extensions/casse.st"), "Object subclass: Casse [ m [ ^ ] ]\n").unwrap();
    std::fs::write(home.join("x.st"), "Eval [ 1 printNl ]\n").unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(home.join("x.st"))
        .env("HOME", &home)
        .output()
        .unwrap();
    assert!(!out.status.success());
    assert!(String::from_utf8_lossy(&out.stdout).contains("error line 1"), "{:?}", out);
    let _ = std::fs::remove_dir_all(&home);
}

#[test]
fn lisp_extensions_are_compiled_into_the_runtime_in_name_order() {
    let home = temp_home("lisp");
    // 10-… (Lisp) avant 20-… (Smalltalk, qui s'en sert) ; une fonction du runtime redéfinie
    std::fs::write(
        home.join(".st/extensions/10-outils.lisp"),
        "(define (ext-cube x) (* x x x))\n(define ext-loaded 1)\n",
    )
    .unwrap();
    std::fs::write(
        home.join(".st/extensions/20-usage.st"),
        "Eval [ Smalltalk at: #ExtCube put: (Lisp evaluate: '(ext-cube 3)') ]\n",
    )
    .unwrap();
    std::fs::write(
        home.join("x.st"),
        "Eval [ ExtCube printNl. (Lisp evaluate: '(+ ext-loaded (ext-cube 2))') printNl.
  (Smalltalk at: #LispExtensionFiles) size printNl. (Smalltalk at: #ExtensionFiles) size printNl.
  (Lisp functionNamed: 'ext-cube') fileName printNl ]\n",
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(home.join("x.st"))
        .env("HOME", &home)
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{stdout}{}", String::from_utf8_lossy(&out.stderr));
    let path = home.join(".st/extensions/10-outils.lisp").display().to_string();
    assert_eq!(stdout, format!("27\n9\n1\n1\n'{path}'\n"));
    // même chose par le compilateur Lisp écrit en Lisp (--lisp-compiler lisp, choisi avant les
    // extensions)
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(["--lisp-compiler", "lisp"])
        .arg(home.join("x.st"))
        .env("HOME", &home)
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{stdout}{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(stdout, format!("27\n9\n1\n1\n'{path}'\n"));
    // une extension Lisp en erreur arrête le démarrage, le message nomme le fichier et la ligne
    // (même message par les deux compilateurs)
    std::fs::write(home.join(".st/extensions/10-outils.lisp"), "(define (ext-cube x)\n  (* x nope))\n").unwrap();
    for args in [&[][..], &["--lisp-compiler", "lisp"][..]] {
        let out = Command::new(env!("CARGO_BIN_EXE_st"))
            .args(args)
            .arg(home.join("x.st"))
            .env("HOME", &home)
            .output()
            .unwrap();
        assert!(!out.status.success());
        let stdout = String::from_utf8_lossy(&out.stdout);
        assert!(
            stdout.contains(&format!("{path}:2:8: unknown variable `nope`")),
            "{args:?} {stdout}"
        );
    }
    let _ = std::fs::remove_dir_all(&home);
}

#[test]
fn vat_extensions_are_modules_loaded_in_a_light_vat() {
    // $HOME/.st/extensions/vat/*.st : un module par fichier, instancié dans le vat des extensions ;
    // ses classes ne sont pas dans l'hôte ; un fichier qui nomme ce que la vue ne donne pas arrête
    // le démarrage avec une erreur
    let home = temp_home("vat");
    std::fs::create_dir_all(home.join(".st/extensions/vat")).unwrap();
    std::fs::write(
        home.join(".st/extensions/vat/salut.st"),
        "Object subclass: Salut [ Salut class >> startExtension [ Bureau message: 'salut' ] Salut class >> double: n [ ^n * 2 ] ]\n",
    )
    .unwrap();
    std::fs::write(
        home.join("x.st"),
        "Eval [ VatExtensions loaded printNl. (Smalltalk includesKey: #Salut) printNl.
  ((VatExtensions vat evaluate: 'Salut double: 21') wait) printNl.
  (Delay forMilliseconds: 20) wait. VatExtensions facet recent printNl ]\n",
    )
    .unwrap();
    let run = |args: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_st"))
            .args(args)
            .arg(home.join("x.st"))
            .env("HOME", &home)
            .output()
            .unwrap()
    };
    let out = run(&[]);
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{stdout}{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(stdout, "('salut' )\nfalse\n42\n('salut' )\n");
    let out = run(&["--no-extensions"]);
    assert_eq!(String::from_utf8_lossy(&out.stdout).lines().next(), Some("()"));
    std::fs::write(
        home.join(".st/extensions/vat/dehors.st"),
        "Object subclass: Dehors [ Dehors class >> x [ ^Fs cwd ] ]\n",
    )
    .unwrap();
    let out = run(&[]);
    let all = format!("{}{}", String::from_utf8_lossy(&out.stdout), String::from_utf8_lossy(&out.stderr));
    assert!(!out.status.success() && all.contains("Fs is not in the view"), "{all}");
    let _ = std::fs::remove_dir_all(&home);
}
