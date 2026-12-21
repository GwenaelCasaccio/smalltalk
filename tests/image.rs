//! Image sur disque de la CLI `st` (src/image.rs, st/90-boot.lisp) : le premier démarrage charge le
//! noyau et écrit l'image, les suivants la relisent ; le système relu se comporte comme le système
//! compilé (classes, processus, tranches de temps, Delay, conteneurs, interruptions) ; une image
//! corrompue, tronquée ou d'un autre programme est ignorée et refaite ; --no-image,
//! --rebuild-image ; une image par réglage (--heap, --no-world-template). Vrai binaire,
//! répertoire d'images temporaire (ST_IMAGE_DIR). Aussi le runtime compilé (`.code`) et le code
//! machine des régions du JIT de la VM (`.native`), gardés à côté des images.

use std::path::{Path, PathBuf};
use std::process::Command;

fn temp_dir(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-image-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// Programme qui touche à ce que l'image doit rétablir.
const PROGRAM: &str = "Object subclass: ImgPoint [ | x | x [ ^x ] x: v [ x := v ] ]
Eval [ | a b p q sem w |
  (ImgPoint new x: 3; x) printNl.
  \"tranches de temps : deux processus qui ne cèdent jamais la main\"
  a := 0. b := 0.
  p := [[true] whileTrue: [a := a + 1]] fork.
  q := [[true] whileTrue: [b := b + 1]] fork.
  [a < 1000 or: [b < 1000]] whileTrue: [].
  p terminate. q terminate.
  'tranches' printNl.
  \"Delay et horloge\"
  (Delay forMilliseconds: 5) wait.
  'delay' printNl.
  \"interruptions logicielles\"
  sem := 0.
  Smalltalk onSignal: 0 do: [sem := sem + 1].
  Smalltalk raiseSignal: 0.
  1 to: 3 do: [:i | ].
  sem printNl.
  \"conteneurs : modèle cloné à la fin du noyau\"
  World template isNil printNl.
  w := World fromTemplate: 8388608.
  (w evaluate: '6 * 7') printNl.
  (Compiler evaluate: '3 + 4') printNl ]
";

const EXPECTED: &str = "3\n'tranches'\n'delay'\n1\nfalse\n42\n7\n";

fn run(dir: &Path, args: &[&str]) -> (String, String) {
    run_program(dir, args, PROGRAM)
}

fn run_program(dir: &Path, args: &[&str], program: &str) -> (String, String) {
    let prog = dir.join("prog.st");
    std::fs::write(&prog, program).unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .args(args)
        .arg(&prog)
        .env("ST_IMAGE_DIR", dir.join("images"))
        .env("ST_IMAGE_VERBOSE", "1")
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&out.stdout).into_owned();
    let stderr = String::from_utf8_lossy(&out.stderr).into_owned();
    assert!(out.status.success(), "{stdout}{stderr}");
    (stdout, stderr)
}

fn images(dir: &Path) -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = std::fs::read_dir(dir.join("images"))
        .map(|d| {
            d.map(|e| e.unwrap().path())
                .filter(|p| p.extension().is_some_and(|e| e == "img"))
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}

#[test]
fn the_image_is_written_then_reused() {
    let dir = temp_dir("reuse");
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("image written"), "{err}");
    let imgs = images(&dir);
    assert_eq!(imgs.len(), 1);
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("image loaded"), "{err}");
    // encore une fois : l'image n'est pas réécrite
    let before = std::fs::metadata(&imgs[0]).unwrap().modified().unwrap();
    let (out, _) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert_eq!(std::fs::metadata(&imgs[0]).unwrap().modified().unwrap(), before);
}

#[test]
fn bad_images_are_ignored_and_rebuilt() {
    let dir = temp_dir("bad");
    run(&dir, &[]);
    let img = images(&dir).pop().unwrap();
    let good = std::fs::read(&img).unwrap();
    // octet modifié au milieu
    let mut bad = good.clone();
    let mid = bad.len() / 2;
    bad[mid] ^= 0x55;
    std::fs::write(&img, &bad).unwrap();
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("image ignored") && err.contains("checksum"), "{err}");
    assert!(err.contains("image written"), "{err}");
    // une image entière, pas une copie partielle : la taille au même octet près dépend du moment où
    // le tas grandit (le modèle des conteneurs se fait dans des VM enfants, en temps réel)
    let rebuilt = std::fs::read(&img).unwrap().len();
    assert!(rebuilt.abs_diff(good.len()) * 10 <= good.len(), "{rebuilt} contre {}", good.len());
    // tronquée
    std::fs::write(&img, &good[..good.len() / 3]).unwrap();
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("image ignored"), "{err}");
    // pas une image
    std::fs::write(&img, b"hello").unwrap();
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("not an image"), "{err}");
    // image d'un autre programme sous ce nom : empreinte différente
    let mut other = good.clone();
    other[8] ^= 1;
    std::fs::write(&img, &other).unwrap();
    let (_, err) = run(&dir, &[]);
    assert!(err.contains("image ignored"), "{err}");
    let (_, err) = run(&dir, &[]);
    assert!(err.contains("image loaded"), "{err}");
}

#[test]
fn image_options() {
    let dir = temp_dir("opts");
    // --no-image : rien n'est écrit ni lu
    let (out, err) = run(&dir, &["--no-image"]);
    assert_eq!(out, EXPECTED);
    assert!(!err.contains("image"), "{err}");
    assert!(images(&dir).is_empty());
    run(&dir, &[]);
    let img = images(&dir).pop().unwrap();
    // --rebuild-image : le noyau est rechargé, l'image réécrite
    let (out, err) = run(&dir, &["--rebuild-image"]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("image written") && !err.contains("image loaded"), "{err}");
    // une image par réglage (16 Mo : le noyau vivant remplit presque un tas de 8 Mo)
    let (_, err) = run(&dir, &["--heap", "16777216"]);
    assert!(err.contains("image written"), "{err}");
    let (out, err) = run_program(&dir, &["--no-world-template"], "Eval [ World template isNil printNl ]");
    assert_eq!(out, "true\n");
    assert!(err.contains("image written"), "{err}");
    assert_eq!(images(&dir).len(), 3);
    assert!(images(&dir).contains(&img));
    let (_, err) = run(&dir, &["--heap", "16777216"]);
    assert!(err.contains("image loaded"), "{err}");
}

fn code_files(dir: &Path) -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = std::fs::read_dir(dir.join("images"))
        .map(|d| {
            d.map(|e| e.unwrap().path())
                .filter(|p| p.extension().is_some_and(|e| e == "code"))
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}

/// Runtime Lisp compilé gardé à côté des images (`<empreinte>.code`) : écrit au premier lancement,
/// relu aux suivants (même sortie) ; un fichier corrompu, tronqué ou étranger est ignoré et refait ;
/// rien avec --no-image.
#[test]
fn the_compiled_runtime_is_cached_and_bad_files_are_ignored() {
    let dir = temp_dir("code");
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("code saved"), "{err}");
    let files = code_files(&dir);
    assert_eq!(files.len(), 1);
    let good = std::fs::read(&files[0]).unwrap();
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("code loaded"), "{err}");
    let mid = good.len() / 2;
    let mut flipped = good.clone();
    flipped[mid] ^= 0x55;
    for bad in [good[..good.len() / 3].to_vec(), b"hello".to_vec(), flipped] {
        std::fs::write(&files[0], &bad).unwrap();
        let (out, err) = run(&dir, &[]);
        assert_eq!(out, EXPECTED);
        assert!(err.contains("code ignored") && err.contains("code saved"), "{err}");
        assert_eq!(std::fs::read(&files[0]).unwrap(), good);
    }
    let other = temp_dir("code-noimage");
    let (out, err) = run(&other, &["--no-image"]);
    assert_eq!(out, EXPECTED);
    assert!(!err.contains("code"), "{err}");
    assert!(code_files(&other).is_empty());
}

fn native_files(dir: &Path) -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = std::fs::read_dir(dir.join("images"))
        .map(|d| {
            d.map(|e| e.unwrap().path())
                .filter(|p| p.extension().is_some_and(|e| e == "native"))
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}

/// Code machine des régions du JIT de la VM gardé d'un lancement à l'autre (`<empreinte>.native`) :
/// écrit au premier, repris par les suivants (autre processus, autres adresses : même sortie) ; un
/// fichier à l'en-tête abîmé, étranger ou que d'autres peuvent écrire est ignoré, une région abîmée
/// refusée (les régions sont recompilées), puis le fichier est réécrit ;
/// ST_NO_NATIVE_CACHE=1 : ni lu ni écrit.
#[test]
fn the_native_code_of_regions_is_cached_across_launches() {
    let dir = temp_dir("native");
    let (out, err) = run(&dir, &[]);
    assert_eq!(out, EXPECTED);
    assert!(err.contains("native code saved"), "{err}");
    let files = native_files(&dir);
    assert_eq!(files.len(), 1);
    for _ in 0..2 {
        let (out, err) = run(&dir, &[]);
        assert_eq!(out, EXPECTED);
        assert!(err.contains("native code loaded"), "{err}");
    }
    let good = std::fs::read(&files[0]).unwrap();
    let write = |data: &[u8], mode: u32| {
        std::fs::write(&files[0], data).unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(&files[0], std::fs::Permissions::from_mode(mode)).unwrap();
        }
        #[cfg(not(unix))]
        let _ = mode;
    };
    // en-tête abîmé (coupé, étranger, octet de l'index changé) : fichier ignoré en entier ; données
    // d'une région abîmées : fichier lu, la région refusée au moment de servir (recompilée)
    let mut index_flipped = good.clone();
    index_flipped[60] ^= 0x55;
    let mut data_flipped = good.clone();
    *data_flipped.last_mut().unwrap() ^= 0x55;
    for (bad, whole) in [
        (good[..good.len() / 3].to_vec(), true),
        (b"hello".to_vec(), true),
        (index_flipped, true),
        (data_flipped, false),
    ] {
        write(&bad, 0o600);
        let (out, err) = run(&dir, &[]);
        assert_eq!(out, EXPECTED);
        let note = if whole { "native code ignored" } else { "native code loaded" };
        assert!(err.contains(note) && err.contains("native code saved"), "{err}");
        let (out, err) = run(&dir, &[]);
        assert_eq!(out, EXPECTED);
        assert!(err.contains("native code loaded"), "{err}");
    }
    // modifiable par le groupe : jamais lu (puis réécrit en 0600)
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        write(&good, 0o664);
        let (out, err) = run(&dir, &[]);
        assert_eq!(out, EXPECTED);
        assert!(
            err.contains("not private to the user") && err.contains("native code saved"),
            "{err}"
        );
        assert_eq!(std::fs::metadata(&files[0]).unwrap().permissions().mode() & 0o777, 0o600);
    }
    let before = std::fs::read(&files[0]).unwrap();
    let prog = dir.join("prog.st");
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(&prog)
        .env("ST_IMAGE_DIR", dir.join("images"))
        .env("ST_IMAGE_VERBOSE", "1")
        .env("ST_NO_NATIVE_CACHE", "1")
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&out.stdout), EXPECTED);
    assert!(!String::from_utf8_lossy(&out.stderr).contains("native code"));
    assert_eq!(std::fs::read(&files[0]).unwrap(), before);
}

/// `st --warm` (épique #137, #132) : remplit d'avance le code machine des régions par des programmes
/// embarqués, sur un système de fichiers en mémoire ; le premier lancement d'un autre programme reprend
/// déjà des régions de ce fichier.
#[test]
fn warm_fills_the_native_code_ahead_of_time() {
    let dir = temp_dir("warm");
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg("--warm")
        .env("ST_IMAGE_DIR", dir.join("images"))
        .env("ST_WARM_ONLY", "stcompile")
        .output()
        .unwrap();
    let err = String::from_utf8_lossy(&out.stderr);
    assert!(out.status.success(), "{err}");
    assert!(err.contains("st --warm: stcompile") && err.contains("native code saved"), "{err}");
    assert!(!err.contains("st --warm: grammar"), "{err}");
    assert_eq!(native_files(&dir).len(), 1);
    // rien d'autre que les caches et l'image dans le répertoire ; rien chez l'utilisateur
    for e in std::fs::read_dir(dir.join("images")).unwrap() {
        let p = e.unwrap().path();
        assert!(
            p.extension().is_some_and(|x| x == "native" || x == "code" || x == "img"),
            "{}",
            p.display()
        );
    }
    let prog = dir.join("prog.st");
    std::fs::write(&prog, PROGRAM).unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg(&prog)
        .env("ST_IMAGE_DIR", dir.join("images"))
        .env("VM_JIT_STATS", "1")
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&out.stdout), EXPECTED);
    let err = String::from_utf8_lossy(&out.stderr);
    assert!(some_nonzero(&err, "disk: "), "{err}");
}

/// Une des statistiques `champ` (`regions: `, `disk: `) des processus du lancement n'est pas nulle.
fn some_nonzero(err: &str, field: &str) -> bool {
    err.split(field).skip(1).any(|t| !t.starts_with("0,"))
}

/// Niveaux de processeur nommés (épique #137, #133) : `VM_JIT_CPU` fait compiler les régions pour un
/// niveau de base (code portable) ; même sortie que le code de la machine, un fichier `.native` à part
/// par niveau (la clé porte les extensions) ; un niveau inconnu ou que la machine n'a pas coupe le JIT
/// (dit une fois) sans changer la sortie.
#[test]
fn regions_compile_for_a_named_processor_level() {
    let base = if cfg!(target_arch = "x86_64") {
        "x86-64"
    } else if cfg!(target_arch = "aarch64") {
        "aarch64"
    } else {
        return;
    };
    let dir = temp_dir("cpu");
    let launch = |level: &str| {
        let prog = dir.join("prog.st");
        std::fs::write(&prog, PROGRAM).unwrap();
        let out = Command::new(env!("CARGO_BIN_EXE_st"))
            .arg(&prog)
            .env("ST_IMAGE_DIR", dir.join("images"))
            .env("VM_JIT_CPU", level)
            .env("VM_JIT_STATS", "1")
            .output()
            .unwrap();
        assert!(out.status.success());
        (
            String::from_utf8_lossy(&out.stdout).into_owned(),
            String::from_utf8_lossy(&out.stderr).into_owned(),
        )
    };
    let (out, err) = launch("native");
    assert_eq!(out, EXPECTED);
    assert!(!err.contains("JIT disabled"), "{err}");
    let (out, err) = launch(base);
    assert_eq!(out, EXPECTED);
    // (plusieurs processus disent leurs statistiques : un au moins compile des régions)
    assert!(!err.contains("JIT disabled") && some_nonzero(&err, "regions: "), "{err}");
    assert_eq!(native_files(&dir).len(), 2);
    // repris par le lancement suivant du même niveau
    let (out, err) = launch(base);
    assert_eq!(out, EXPECTED);
    assert!(some_nonzero(&err, "disk: "), "{err}");
    let (out, err) = launch("x86-64-v9");
    assert_eq!(out, EXPECTED);
    assert_eq!(err.matches("unknown level").count(), 1, "{err}");
    assert!(err.contains("JIT disabled") && err.contains(base), "{err}");
}

/// Code machine livré (épique #137, #135) : un fichier `.native` d'un niveau de base (#133), prérempli
/// par `st --warm` (#132), placé dans `native/` à côté du programme, sert en lecture seule à un
/// premier lancement dont le cache de l'utilisateur est vide ; il n'est jamais réécrit (les régions
/// compilées sur place vont dans le cache de l'utilisateur) ; modifiable par d'autres, il est ignoré.
#[test]
fn shipped_native_code_serves_a_fresh_install() {
    let base = if cfg!(target_arch = "x86_64") {
        "x86-64"
    } else if cfg!(target_arch = "aarch64") {
        "aarch64"
    } else {
        return;
    };
    let dir = temp_dir("shipped");
    let out = Command::new(env!("CARGO_BIN_EXE_st"))
        .arg("--warm")
        .env("ST_IMAGE_DIR", dir.join("gen"))
        .env("ST_WARM_ONLY", "stcompile")
        .env("VM_JIT_CPU", base)
        .output()
        .unwrap();
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    // installation : le programme (mêmes octets : même clé) et native/
    let inst = dir.join("inst");
    std::fs::create_dir_all(inst.join("native")).unwrap();
    std::fs::copy(env!("CARGO_BIN_EXE_st"), inst.join("st")).unwrap();
    let mut copied = Vec::new();
    for e in std::fs::read_dir(dir.join("gen")).unwrap() {
        let p = e.unwrap().path();
        if p.extension().is_some_and(|x| x == "native") {
            let to = inst.join("native").join(p.file_name().unwrap());
            std::fs::copy(&p, &to).unwrap();
            copied.push(to);
        }
    }
    assert_eq!(copied.len(), 1);
    let before = std::fs::read(&copied[0]).unwrap();
    let prog = dir.join("prog.st");
    std::fs::write(&prog, PROGRAM).unwrap();
    let launch = |user: &str| {
        let out = Command::new(inst.join("st"))
            .arg(&prog)
            .env("ST_IMAGE_DIR", dir.join(user))
            .env("ST_IMAGE_VERBOSE", "1")
            .env("VM_JIT_STATS", "1")
            .env_remove("VM_JIT_CPU")
            .output()
            .unwrap();
        assert_eq!(String::from_utf8_lossy(&out.stdout), EXPECTED);
        String::from_utf8_lossy(&out.stderr).into_owned()
    };
    let err = launch("user");
    assert!(
        err.contains("shipped native code loaded") && err.contains(&format!("[{base}]")),
        "{err}"
    );
    // (plusieurs processus disent leurs statistiques : celui du programme reprend des régions)
    assert!(some_nonzero(&err, "disk: "), "{err}");
    assert_eq!(std::fs::read(&copied[0]).unwrap(), before);
    // les régions compilées sur place vont dans le cache de l'utilisateur
    assert!(
        std::fs::read_dir(dir.join("user"))
            .unwrap()
            .any(|e| e.unwrap().path().extension().is_some_and(|x| x == "native"))
    );
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&copied[0], std::fs::Permissions::from_mode(0o666)).unwrap();
        let err = launch("user2");
        assert!(err.contains("shipped native code ignored") && err.contains("not trusted"), "{err}");
    }
}
