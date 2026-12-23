//! Bootstrap réel (étape 5 du plan miroirs / modèle) : le binaire `st` construit le modèle du noyau
//! (ModelEnvironment kernel), le modifie, l'écrit dans un répertoire temporaire et démarre ce noyau
//! dans un processus séparé (`st --kernel`, Bootstrap). Vrai système de fichiers, dans un
//! répertoire temporaire propre au test.

use std::path::PathBuf;
use std::process::Command;

fn temp_dir(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-bootstrap-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

#[test]
fn tutorials_are_embedded_outside_the_checkout() {
    let dir = temp_dir("tutorials");
    let script = dir.join("tutorials.st");
    std::fs::write(
        &script,
        "Eval [ | session |
  (TutorialLibrary page: #modules) title displayNl.
  session := TutorialSession for: (TutorialLibrary page: #welcome) examples first.
  [session check printNl] ensure: [session close].
  (TutorialLibrary page: #collectionPVector) title displayNl.
  session := TutorialSession for: (TutorialLibrary page: #collectionPVector) examples first.
  [(session check at: 2) size printNl] ensure: [session close].
  I18n locale: #en.
  (Workspace actions at: #quitApplication) label displayNl ]",
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(["--no-extensions", "--no-world-template"])
        .arg(&script)
        .current_dir(&dir)
        .env("HOME", &dir)
        .output()
        .unwrap();
    let text = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{text}\n{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(
        text,
        "Modules, private classes and reload\n42\nPVector: persistent indexed sequences\n3\nQuit application\n"
    );
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_modified_kernel_model_boots_in_a_separate_process() {
    let dir = temp_dir("roundtrip");
    let same = dir.join("same");
    let new = dir.join("new");
    let check = dir.join("check.st");
    std::fs::write(
        &check,
        "Eval [ Object new bootMarker printNl. 5 factorial printNl. (Smalltalk at: #KernelDirectory) displayNl ]\n",
    )
    .unwrap();
    let script = dir.join("boot.st");
    std::fs::write(
        &script,
        format!(
            "Eval [ | env b |
  env := ModelEnvironment kernel.
  env writeTo: '{same}'.
  (env classNamed: 'Object') compile: 'bootMarker [ ^42 ]' ifFail: [:e | e messageText displayNl].
  (env classNamed: 'Integer') compile: 'factorial [ self < 2 ifTrue: [^1]. ^self * (self - 1) factorial ]' ifFail: [:e | e messageText displayNl].
  b := (Bootstrap on: env) directory: '{new}'; tests: #('{check}'); yourself.
  b run.
  b report displayNl ]\n",
            same = same.display(),
            new = new.display(),
            check = check.display()
        ),
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(&script)
        .current_dir(&dir)
        .output()
        .unwrap();
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    assert!(out.status.success(), "{text}\n{}", String::from_utf8_lossy(&out.stderr));
    // le nouveau noyau a démarré, avec les deux modifications
    assert!(text.contains(": réussi"), "{text}");
    assert!(text.contains("bootstrap ok : "), "{text}");
    assert!(text.contains("\n42\n") && text.contains("\n120\n"), "{text}");
    assert!(text.contains(&new.display().to_string()), "{text}");
    // le modèle non modifié redonne exactement les fichiers du noyau
    let kernel = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("st/kernel");
    let mut names: Vec<_> = std::fs::read_dir(&kernel).unwrap().map(|e| e.unwrap().file_name()).collect();
    names.sort();
    for n in &names {
        let a = std::fs::read(kernel.join(n)).unwrap();
        let b = std::fs::read(same.join(n)).unwrap_or_default();
        assert!(a == b, "{} diffère", n.to_string_lossy());
    }
    assert!(!same.join("zz-model.st").exists());
    // seule l'unité modifiée et zz-model.st diffèrent dans le nouveau noyau
    let changed: Vec<_> = names
        .iter()
        .filter(|n| std::fs::read(kernel.join(n)).unwrap() != std::fs::read(new.join(n)).unwrap())
        .map(|n| n.to_string_lossy().into_owned())
        .collect();
    assert_eq!(changed, ["30-number.st"]);
    assert!(
        std::fs::read_to_string(new.join("zz-model.st"))
            .unwrap()
            .contains("bootMarker [ ^42 ]")
    );
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_broken_kernel_is_reported_without_touching_the_running_system() {
    let dir = temp_dir("broken");
    let new = dir.join("new");
    let script = dir.join("boot.st");
    // une méthode du noyau qui échoue dans le nouveau système (appelée par son test de fumée : depuis
    // l'étape 10h-6, les fichiers inchangés viennent de l'objet du noyau avant que les fichiers changés
    // soient recompilés, leurs Eval ne voient donc pas encore la méthode changée)
    std::fs::write(
        &script,
        format!(
            "Eval [ | env b |
  env := ModelEnvironment kernel.
  (env classNamed: 'SystemDictionary') compile: 'allClasses [ ^self error: ''cassé'' ]' ifFail: [:e | e messageText displayNl].
  b := (Bootstrap on: env) directory: '{new}'; yourself.
  b run.
  b report displayNl.
  (3 + 4) printNl ]\n",
            new = new.display()
        ),
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(&script)
        .current_dir(&dir)
        .output()
        .unwrap();
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    assert!(out.status.success(), "{text}");
    assert!(text.contains(": échec (code 2)"), "{text}");
    assert!(text.contains("cassé"), "{text}");
    // le système qui a lancé le bootstrap continue normalement
    assert!(text.trim_end().ends_with('7'), "{text}");
    let _ = std::fs::remove_dir_all(&dir);
}
