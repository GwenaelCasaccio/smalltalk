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

/// Noyau réduit (épique #203, étape 1b) : les unités d'un paquet et de ses requis, d'après le
/// manifeste (KernelPackages, interrogé dans le système), copiées dans un répertoire ; `st --kernel`
/// n'en charge que celles-là depuis l'objet du noyau, et le programme tourne.
#[test]
fn a_reduced_kernel_from_a_package_boots() {
    let dir = temp_dir("reduced");
    let kernel = dir.join("kernel");
    std::fs::create_dir_all(&kernel).unwrap();
    let list = dir.join("units.st");
    std::fs::write(
        &list,
        "Eval [ | ps | ps := KernelPackages current.
  (ps closureOf: (ps named: 'Compilateur')) do: [:n | (ps named: n) unitNames do: [:u | u displayNl]] ]\n",
    )
    .unwrap();
    let st = |args: &[&std::ffi::OsStr]| {
        Command::new(env!("CARGO_BIN_EXE_st"))
            .args(["--no-extensions", "--no-world-template"])
            .args(args)
            .current_dir(&dir)
            .env("HOME", &dir)
            .output()
            .unwrap()
    };
    let out = st(&[list.as_os_str()]);
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    let units = String::from_utf8_lossy(&out.stdout).into_owned();
    let all = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("st/kernel");
    for u in units.lines() {
        std::fs::copy(all.join(format!("{u}.st")), kernel.join(format!("{u}.st"))).unwrap();
    }
    let total = std::fs::read_dir(&all)
        .unwrap()
        .filter(|e| e.as_ref().unwrap().path().extension().is_some_and(|x| x == "st"))
        .count();
    assert!(
        units.lines().count() < total / 2,
        "noyau réduit : {} unités sur {total}",
        units.lines().count()
    );
    let prog = dir.join("p.st");
    std::fs::write(
        &prog,
        "Eval [ (3 + 4) printNl. #(3 1 2) asSortedCollection asArray printNl. (Smalltalk at: #Desktop ifAbsent: [nil]) notNil printNl ]\n",
    )
    .unwrap();
    let out = st(&["--kernel".as_ref(), kernel.as_os_str(), prog.as_os_str()]);
    let text = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{text}\n{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(text, "7\n(1 2 3 )\nfalse\n");
    std::fs::remove_dir_all(&dir).unwrap();
}

/// Recettes d'image (épique #203, étape 2) : chaque recette livrée démarre son image (une par
/// recette, gardée dans `ST_IMAGE_DIR`) et la garde (`ImageRecipe current`) ; bureau est l'image
/// d'aujourd'hui (même fichier que sans recette) ; une recette refusée est une erreur d'usage.
#[test]
fn shipped_recipes_boot_their_images() {
    let dir = temp_dir("recipes");
    let images = dir.join("images");
    let prog = dir.join("p.st");
    std::fs::write(
        &prog,
        "Eval [ (3 + 4) printNl. ImageRecipe current name displayNl.
  ((Smalltalk at: #Desktop ifAbsent: [nil]) notNil) printNl.
  ((Smalltalk at: #ObjectDB ifAbsent: [nil]) notNil) printNl.
  ((Smalltalk at: #NodeRegistry ifAbsent: [nil]) notNil) printNl ]\n",
    )
    .unwrap();
    let st = |args: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_st"))
            .arg("--no-extensions")
            .args(args)
            .arg(&prog)
            .current_dir(&dir)
            .env("HOME", &dir)
            .env("ST_IMAGE_DIR", &images)
            .output()
            .unwrap()
    };
    let imgs = || {
        std::fs::read_dir(&images)
            .unwrap()
            .filter(|e| e.as_ref().unwrap().path().extension().is_some_and(|x| x == "img"))
            .count()
    };
    for (args, expected) in [
        (&[][..], "7\nbureau\ntrue\ntrue\ntrue\n"),
        (&["--recipe", "bureau"][..], "7\nbureau\ntrue\ntrue\ntrue\n"),
    ] {
        let out = st(args);
        let text = String::from_utf8_lossy(&out.stdout);
        assert!(out.status.success(), "{args:?} {text}\n{}", String::from_utf8_lossy(&out.stderr));
        assert_eq!(text, expected, "{args:?}");
    }
    assert_eq!(imgs(), 1, "bureau : l'image d'aujourd'hui");
    for (name, expected) in [
        ("minimale", "7\nminimale\nfalse\nfalse\nfalse\n"),
        ("serveur", "7\nserveur\nfalse\ntrue\ntrue\n"),
    ] {
        for _ in 0..2 {
            let out = st(&["--recipe", name]);
            let text = String::from_utf8_lossy(&out.stdout);
            assert!(out.status.success(), "{name} {text}\n{}", String::from_utf8_lossy(&out.stderr));
            assert_eq!(text, expected, "{name}");
        }
    }
    assert_eq!(imgs(), 3, "une image par recette");
    // recette d'un fichier, avec un fichier chargé après le noyau
    std::fs::write(
        dir.join("extra.st"),
        "Object subclass: RecipeExtra [ RecipeExtra class >> answer [ ^42 ] ]\n",
    )
    .unwrap();
    std::fs::write(
        dir.join("essai.st"),
        "#(#name 'essai' #packages #('Compilateur') #files #('extra.st') #heap 16777216 #heapMax 268435456 #entry #script)\n",
    )
    .unwrap();
    std::fs::write(
        dir.join("q.st"),
        "Eval [ RecipeExtra answer printNl. ImageRecipe current name displayNl ]\n",
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(["--no-extensions", "--recipe"])
        .arg(dir.join("essai.st"))
        .arg(dir.join("q.st"))
        .current_dir(&dir)
        .env("HOME", &dir)
        .env("ST_IMAGE_DIR", &images)
        .output()
        .unwrap();
    let text = String::from_utf8_lossy(&out.stdout);
    assert!(out.status.success(), "{text}\n{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(text, "42\nessai\n");
    // recette refusée : erreur, rien de démarré
    std::fs::write(dir.join("bad.st"), "Smalltalk at: #X put: 1\n").unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(["--no-extensions", "--recipe"])
        .arg(dir.join("bad.st"))
        .arg(&prog)
        .current_dir(&dir)
        .env("HOME", &dir)
        .env("ST_IMAGE_DIR", &images)
        .output()
        .unwrap();
    assert!(!out.status.success());
    assert!(
        String::from_utf8_lossy(&out.stderr).contains("recipe: un tableau littéral attendu"),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    std::fs::remove_dir_all(&dir).unwrap();
}

/// Épique #203, étapes 3 et 6 : une recette réduite qui ajoute une variable à une classe se construit
/// dans une VM enfant (`st image build`), et l'image démarre dans le binaire complet (`st image start` :
/// contrat accepté malgré les classes absentes) ; une extension d'une classe du contrat est refusée
/// avant la construction.
#[test]
fn an_extended_recipe_image_is_built_and_starts() {
    let dir = temp_dir("extended");
    let st = |args: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_st"))
            .arg("--no-extensions")
            .args(args)
            .current_dir(&dir)
            .env("HOME", &dir)
            .env("ST_IMAGE_DIR", dir.join("images"))
            .output()
            .unwrap()
    };
    std::fs::write(
        dir.join("r.st"),
        "#(#name 'etendue' #packages #('Compilateur') #entry #script #extensions #(#(#Interval 'label')))\n",
    )
    .unwrap();
    let o = st(&["image", "build", "r.st", "-o", "e.stimage", "--heap", "33554432"]);
    assert!(o.status.success(), "build : {}", String::from_utf8_lossy(&o.stdout));
    let o = st(&[
        "image",
        "start",
        "e.stimage",
        "--eval",
        "(Interval allInstVarNames includes: 'label') printNl. ImageRecipe current name displayNl. (Smalltalk at: #Desktop ifAbsent: [nil]) printNl. true",
    ]);
    assert_eq!(
        String::from_utf8_lossy(&o.stdout),
        "true\netendue\nnil\n",
        "{}",
        String::from_utf8_lossy(&o.stderr)
    );
    std::fs::write(
        dir.join("c.st"),
        "#(#name 'refusee' #packages #('Compilateur') #entry #script #extensions #(#(#Context 'x')))\n",
    )
    .unwrap();
    let o = st(&["image", "build", "c.st", "-o", "c.stimage"]);
    assert!(!o.status.success());
    assert!(String::from_utf8_lossy(&o.stdout).contains("refusée par le contrat"));
    assert!(!dir.join("c.stimage").exists());
    let _ = std::fs::remove_dir_all(&dir);
}
