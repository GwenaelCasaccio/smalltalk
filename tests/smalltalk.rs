//! Tests du runtime Smalltalk écrit en Lisp : chaque `tests/st/*.lisp` est compilé avec les
//! fichiers de `st/` (par ordre alphabétique) puis exécuté ; la sortie doit égaler `.out`.
//! Si un `.txt` existe, le texte écrit par `putchar` doit lui être égal.
//! Si un `.err` existe, l'exécution doit échouer et son texte contenir le contenu du `.err`.
//! `smalltalk_suites` : chaque `tests/sunit/*.st` définit des tests du framework de tests
//! (sous-classes de `TestCase`) ; ils doivent tous passer.
mod common;

use std::fs;
use std::path::Path;

use common::{Step, compile_runtime_from_lisp, root};
use vm::lang::CompileOptions;

fn sorted(dir: &Path) -> Vec<std::path::PathBuf> {
    let mut v: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .collect();
    v.sort();
    v
}

#[test]
fn runtime_programs() {
    let runtime: Vec<String> = sorted(&root().join("st")).iter().map(|p| fs::read_to_string(p).unwrap()).collect();
    let tests = sorted(&root().join("tests/st"));
    assert!(!tests.is_empty());
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let workers = common::workers(tests.len());
    common::run_workers(workers, || {
        loop {
            let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let Some(t) = tests.get(i) else { break };
            if let Err(msg) = run_runtime_test(t, &runtime) {
                failures.lock().unwrap().push(msg);
            }
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
}

fn run_runtime_test(t: &Path, runtime: &[String]) -> Result<(), String> {
    let name = t.file_name().unwrap().to_string_lossy().into_owned();
    let source = fs::read_to_string(t).unwrap();
    if source.contains("(define (test-") {
        return run_runtime_suite(t, &name, runtime, &source);
    }
    let mut srcs: Vec<String> = runtime.to_vec();
    srcs.push(source);
    let refs: Vec<&str> = srcs.iter().map(String::as_str).collect();
    let opts = CompileOptions {
        heap_cells: 1 << 22,
        prelude: true,
        // réserve de globales du runtime (code ajouté à l'exécution), comme la CLI st
        spare_globals: 1024,
    };
    let compiled = compile_runtime_from_lisp(&refs, &name, &opts).map_err(|e| format!("{name}: {e}"))?;
    let mut vm = compiled.vm(1 << 16).unwrap();
    let failure = t.with_extension("err");
    if failure.exists() {
        let expected = fs::read_to_string(failure).unwrap();
        if vm.run().is_ok() {
            return Err(format!("{name}: une erreur était attendue"));
        }
        let text = String::from_utf8_lossy(&vm.text()).into_owned();
        if !text.contains(expected.trim()) {
            return Err(format!("{name}: texte = {text:?}"));
        }
        return Ok(());
    }
    if let Err(e) = vm.run() {
        return Err(format!(
            "{name}: {e}\noutput {:?}\ntext {}\n{}",
            vm.output(),
            String::from_utf8_lossy(&vm.text()),
            compiled.backtrace(&vm).join("\n")
        ));
    }
    let expected = fs::read_to_string(t.with_extension("out")).unwrap_or_default();
    let mut got = String::new();
    for o in vm.output() {
        got.push_str(&format!("{o}\n"));
    }
    if got.trim() != expected.trim() {
        return Err(format!("{name}: sortie {got:?}, attendu {expected:?}"));
    }
    if let Ok(text) = fs::read_to_string(t.with_extension("txt"))
        && String::from_utf8_lossy(&vm.text()) != text
    {
        return Err(format!("{name}: texte"));
    }
    Ok(())
}

/// Suite de tests Lisp dans le runtime (`tests/st/*.lisp` qui définit des `test-…`) : le runtime,
/// le compilateur Lisp, le lanceur (`lang::TESTLIB`), le fichier, puis `(test-run!)` ; chaque test
/// tourne dans une copie de la VM (état du programme après ses formes du niveau principal) ; le
/// bilan (dernière ligne du texte) doit être `… expectations: ok`. Compilé avec l'inlining (le
/// runtime tel qu'il tourne) : une doublure n'atteint pas ce que le test lui-même a inliné.
fn run_runtime_suite(t: &Path, name: &str, runtime: &[String], source: &str) -> Result<(), String> {
    let names = common::source_names(runtime.len(), name);
    let mut named: Vec<(&str, &str)> = names.iter().map(String::as_str).zip(runtime.iter().map(String::as_str)).collect();
    named.extend(vm::lang::LISP_COMPILER);
    named.push(vm::lang::TESTLIB);
    let shown = format!("tests/st/{name}");
    named.push((&shown, source));
    named.push(("<lisp-test-run>", "(test-run!)\n"));
    let opts = CompileOptions {
        heap_cells: 1 << 22,
        prelude: true,
        spare_globals: 1024,
    };
    let compiled = vm::lang::compile_named(&named, &opts).map_err(|e| format!("{name}: {e}"))?;
    let mut vm = compiled.vm(1 << 16).unwrap();
    let r = vm.run();
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    if let Err(e) = r {
        return Err(format!("{name}: {e}\ntext {text}\n{}", compiled.backtrace(&vm).join("\n")));
    }
    let last = text.lines().last().unwrap_or("");
    let ok = last.ends_with("expectations: ok") || last.contains("expectations: ok, ");
    if !ok || last.starts_with("0 tests") {
        return Err(format!("{name}:\n{text}"));
    }
    // ce que les formes du niveau principal écrivent (avant le lanceur)
    if let Ok(before) = fs::read_to_string(t.with_extension("txt"))
        && !text.starts_with(&before)
    {
        return Err(format!("{name}: texte {text:?}, attendu au début {before:?}"));
    }
    Ok(())
}

/// Chaque `tests/stl/*.st` est chargé par le chargeur Smalltalk après le noyau (`st/kernel/*.st`).
/// `.txt` = texte écrit exactement ; `.err` = l'exécution doit échouer et son texte contenir ce contenu.
/// Durées de `tests/shard-times.txt` (« secondes genre/nom », mesurées sous `ST_GC_VERIFY=1
/// ST_GC_YOUNG=65536`, par `ST_SHARD_TIMES`) ; une clé `sunit/f.st#k/m` coupe la suite `f.st` en
/// m parts (ses tests en tourniquet, `suite_part_eval`).
fn shard_table() -> &'static std::collections::HashMap<String, f64> {
    static TABLE: std::sync::OnceLock<std::collections::HashMap<String, f64>> = std::sync::OnceLock::new();
    TABLE.get_or_init(|| {
        fs::read_to_string(root().join("tests/shard-times.txt"))
            .unwrap_or_default()
            .lines()
            .filter_map(|l| l.split_once(' ').and_then(|(t, n)| Some((n.to_string(), t.parse().ok()?))))
            .collect()
    })
}

/// Unité de travail du harnais : un fichier entier, ou la part `k` de `m` d'une suite coupée.
struct Unit {
    path: std::path::PathBuf,
    key: String,
    part: Option<(usize, usize)>,
}

/// Les unités d'un genre (`stl`, `sunit`, `features`), dans l'ordre des fichiers.
fn units(kind: &str) -> Vec<Unit> {
    let (dir, ext) = match kind {
        "stl" => ("tests/stl", "st"),
        "sunit" => ("tests/sunit", "st"),
        _ => ("tests/features", "feature"),
    };
    let mut out = Vec::new();
    for path in common::files(dir, ext) {
        let key = format!("{kind}/{}", path.file_name().unwrap().to_string_lossy());
        let split = shard_table()
            .keys()
            .filter_map(|k| k.strip_prefix(&format!("{key}#"))?.split_once('/')?.1.parse::<usize>().ok())
            .max()
            .filter(|&m| m > 1);
        match split {
            Some(m) => out.extend((0..m).map(|k| Unit {
                path: path.clone(),
                key: format!("{key}#{k}/{m}"),
                part: Some((k, m)),
            })),
            None => out.push(Unit { path, key, part: None }),
        }
    }
    out
}

/// Un fichier entier (programmes, scénarios : jamais coupés).
fn whole(kind: &str, path: &Path) -> Unit {
    Unit {
        path: path.to_path_buf(),
        key: format!("{kind}/{}", path.file_name().unwrap().to_string_lossy()),
        part: None,
    }
}

/// `ST_SHARD=k/n` : seulement la k-ième part (0 <= k < n) des programmes, des suites et des
/// scénarios pris ensemble (`smalltalk_programs`, `smalltalk_suites`, `smalltalk_features`), pour
/// les variantes lentes de la CI (`variantes.yml`). Les parts sont équilibrées par les durées de
/// `shard_table` : la plus longue unité d'abord, chacune dans la part la moins chargée ; une unité
/// absente de la table compte pour la durée moyenne. Toutes les parts font le même calcul, chacune
/// garde les siennes.
fn in_shard(u: &Unit) -> bool {
    static PARTS: std::sync::OnceLock<Option<(usize, std::collections::HashMap<String, usize>)>> = std::sync::OnceLock::new();
    let parts = PARTS.get_or_init(|| {
        let v = std::env::var("ST_SHARD").ok()?;
        let (k, n) = v.split_once('/')?;
        let (k, n) = (k.parse::<usize>().ok()?, n.parse::<usize>().ok()?.max(1));
        let known = shard_table();
        let mean = if known.is_empty() {
            1.0
        } else {
            known.values().sum::<f64>() / known.len() as f64
        };
        let mut items: Vec<(f64, String)> = ["stl", "sunit", "features"]
            .iter()
            .flat_map(|kind| units(kind))
            .map(|u| (known.get(&u.key).copied().unwrap_or(mean), u.key))
            .collect();
        items.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        let mut load = vec![0.0f64; n];
        let mut of = std::collections::HashMap::new();
        for (t, key) in items {
            let j = (0..n).min_by(|&a, &b| load[a].total_cmp(&load[b])).unwrap();
            load[j] += t;
            of.insert(key, j);
        }
        Some((k, of))
    });
    match parts {
        None => true,
        Some((k, of)) => of.get(&u.key) == Some(k),
    }
}

/// `ST_SHARD_TIMES=fichier` : la durée de chaque unité y est ajoutée (« secondes clé », le format
/// de `tests/shard-times.txt`).
fn note_shard_time(u: &Unit, secs: f64) {
    if let Some(f) = std::env::var_os("ST_SHARD_TIMES") {
        use std::io::Write as _;
        if let Ok(mut out) = fs::OpenOptions::new().create(true).append(true).open(f) {
            let _ = writeln!(out, "{secs:.1} {}", u.key);
        }
    }
}

/// Lance les tests chargés depuis `TestRunner noteExisting` : tous (`harnessRun`), ou la part `k`
/// de `m` (un test sur m, en tourniquet dans l'ordre de la suite), avec le même rapport.
fn suite_part_eval(part: Option<(usize, usize)>) -> String {
    match part {
        None => "Eval [ TestRunner harnessRun ]".into(),
        Some((k, m)) => format!(
            "Eval [ | i s r |
  i := 0.
  s := (TestRunner newSuiteMatching: nil) select: [:t | i := i + 1. (i - 1) \\\\ {m} = {k}].
  s isEmpty
    ifTrue: [TestRunner exitStatus: 0. Transcript showCr: 'SUNIT 0 0']
    ifFalse: [
      r := TestRunner run: s.
      Transcript showCr: r report.
      TestRunner exitStatus: (r isSuccess ifTrue: [0] ifFalse: [1]).
      Transcript showCr: 'SUNIT ' , r runCount printString , ' ' , r problems size printString] ]"
        ),
    }
}

#[test]
fn smalltalk_programs() {
    let mut tests: Vec<_> = fs::read_dir(root().join("tests/stl"))
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "st"))
        .collect();
    tests.sort();
    assert!(!tests.is_empty());
    // STL_ONLY=nom : ne lance que les programmes dont le nom contient `nom` (mise au point)
    if let Ok(only) = std::env::var("STL_ONLY") {
        tests.retain(|t| t.to_string_lossy().contains(&only));
    }
    tests.retain(|t| in_shard(&whole("stl", t)));
    // noyau chargé une seule fois (image, voir tests/common) ; 256 Mo de mémoire Lisp (allouée
    // paresseusement) : tas Smalltalk de 2 × 16 Mo, noyau, et quelques conteneurs (tests des mondes ;
    // la mémoire Lisp n'est jamais rendue)
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    // les plus longs d'abord (durées du lancement précédent, un nouveau programme en tête) : la fin
    // de la suite n'attend pas un long programme parti en dernier
    let times_file = Path::new(env!("CARGO_TARGET_TMPDIR")).join("stl-times.txt");
    let previous: std::collections::HashMap<String, f64> = fs::read_to_string(&times_file)
        .unwrap_or_default()
        .lines()
        .filter_map(|l| l.split_once(' ').and_then(|(t, n)| Some((n.to_string(), t.parse().ok()?))))
        .collect();
    let name_of = |t: &Path| t.file_name().unwrap().to_string_lossy().into_owned();
    tests.sort_by(|a, b| {
        let ta = previous.get(&name_of(a)).copied().unwrap_or(f64::MAX);
        let tb = previous.get(&name_of(b)).copied().unwrap_or(f64::MAX);
        tb.total_cmp(&ta)
    });
    // STL_SHARD=k/n : seulement la k-ième part (0 <= k < n) des programmes, en tourniquet après
    // le tri par durée (parts équilibrées) ; n processus à la fois (sous wasm, sans fils :
    // wasm/test-st.sh)
    if let Some((k, n)) = std::env::var("STL_SHARD").ok().and_then(|v| {
        let (k, n) = v.split_once('/')?;
        Some((k.parse::<usize>().ok()?, n.parse::<usize>().ok()?))
    }) {
        tests = tests
            .into_iter()
            .enumerate()
            .filter(|(i, _)| i % n.max(1) == k)
            .map(|(_, t)| t)
            .collect();
    }
    let times = std::sync::Mutex::new(Vec::new());
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let workers = common::workers(tests.len());
    common::run_workers(workers, || {
        loop {
            let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let Some(t) = tests.get(i) else { break };
            let mut vm = img.vm(&[Step::Load(fs::read_to_string(t).unwrap())]);
            vm.set_fs(Box::new(stl_fs()));
            // Delay : horloge virtuelle déterministe (pas d'attente réelle)
            vm.set_virtual_clock();
            let start = std::time::Instant::now();
            if let Err(msg) = run_stl(t, vm, &img.compiled) {
                // STL_TIMES=1 : chaque échec aussi tout de suite (sous wasm, une panique arrête tout)
                if std::env::var_os("STL_TIMES").is_some() {
                    eprintln!("ÉCHEC {}", msg.lines().next().unwrap_or(""));
                }
                failures.lock().unwrap().push(msg);
            }
            let secs = start.elapsed().as_secs_f64();
            // STL_TIMES=1 : durée de chaque programme (sur stderr)
            if std::env::var_os("STL_TIMES").is_some() {
                eprintln!("{secs:8.2} s  {}", name_of(t));
            }
            note_shard_time(&whole("stl", t), secs);
            times.lock().unwrap().push((name_of(t), secs));
        }
    });
    // durées gardées pour le prochain lancement (seulement si toute la suite a tourné)
    if std::env::var_os("STL_ONLY").is_none() && std::env::var_os("STL_SHARD").is_none() {
        let mut merged = previous;
        merged.extend(times.into_inner().unwrap());
        let text: String = merged.iter().map(|(n, t)| format!("{t:.2} {n}\n")).collect();
        let _ = fs::write(&times_file, text);
    }
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
}

/// Tests écrits avec le framework de tests (`tests/sunit/*.st`) : chaque fichier est chargé après
/// le noyau, puis ses tests sont lancés (`TestRunner harnessRun`) ; un test qui ne passe pas fait
/// échouer le fichier avec le rapport du framework. `SUNIT_ONLY=nom` : seulement ces fichiers ;
/// `SUNIT_VERBOSE=1` : rapport de chaque fichier.
#[test]
fn smalltalk_suites() {
    // une suite coupée en parts (shard_table) : une unité par part
    let mut files = units("sunit");
    assert!(!files.is_empty());
    if let Ok(only) = std::env::var("SUNIT_ONLY") {
        files.retain(|u| u.path.to_string_lossy().contains(&only));
    }
    files.retain(in_shard);
    if files.is_empty() {
        return;
    }
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let workers = common::workers(files.len());
    common::run_workers(workers, || {
        loop {
            let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let Some(u) = files.get(i) else { break };
            let name = u.key.strip_prefix("sunit/").unwrap_or(&u.key).to_string();
            let mut vm = img.vm(&[
                Step::Load("Eval [ TestRunner noteExisting ]".into()),
                Step::Load(fs::read_to_string(&u.path).unwrap()),
                Step::Load(suite_part_eval(u.part)),
            ]);
            vm.set_fs(Box::new(stl_fs()));
            vm.set_virtual_clock();
            let start = std::time::Instant::now();
            let result = vm.run();
            note_shard_time(u, start.elapsed().as_secs_f64());
            let text = String::from_utf8_lossy(&vm.text()).into_owned();
            let problem = match result {
                Err(e) => Some(format!("{e}\n{text}\n{}", img.compiled.backtrace(&vm).join("\n"))),
                Ok(_) if vm.exit_status() != Some(0) || !text.contains("SUNIT ") => Some(text.clone()),
                Ok(_) => None,
            };
            // SUNIT_VERBOSE=1 : rapport de chaque fichier (sur stderr)
            if std::env::var_os("SUNIT_VERBOSE").is_some() {
                eprintln!("{name}: {}", text.trim_end());
            }
            if let Some(p) = problem {
                failures.lock().unwrap().push(format!("{name}:\n{p}"));
            }
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
}

/// Scénarios Gherkin (`tests/features/*.feature`) : tous les `tests/features/*.st` (définitions
/// d'étapes) sont chargés, puis chaque fonctionnalité est lancée (`TestRunner harnessRunFeatures:`) ;
/// un scénario qui ne passe pas fait échouer le fichier. `FEATURE_ONLY=nom`, `SUNIT_VERBOSE=1`.
#[test]
fn smalltalk_features() {
    let dir = root().join("tests/features");
    let mut features: Vec<_> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "feature"))
        .collect();
    features.sort();
    assert!(!features.is_empty());
    if let Ok(only) = std::env::var("FEATURE_ONLY") {
        features.retain(|t| t.to_string_lossy().contains(&only));
    }
    features.retain(|t| in_shard(&whole("features", t)));
    if features.is_empty() {
        return;
    }
    let steps: Vec<String> = common::files("tests/features", "st")
        .iter()
        .map(|p| fs::read_to_string(p).unwrap())
        .collect();
    let quote = |s: &str| format!("'{}'", s.replace('\'', "''"));
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let workers = common::workers(features.len());
    common::run_workers(workers, || {
        loop {
            let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let Some(t) = features.get(i) else { break };
            let name = t.file_name().unwrap().to_string_lossy().into_owned();
            let mut items: Vec<Step> = steps.iter().map(|s| Step::Load(s.clone())).collect();
            items.push(Step::Load(format!(
                "Eval [ TestRunner harnessRunFeatures: {{{{{}. {}}}}} ]",
                quote(&name),
                quote(&fs::read_to_string(t).unwrap())
            )));
            let mut vm = img.vm(&items);
            vm.set_fs(Box::new(stl_fs()));
            vm.set_virtual_clock();
            let start = std::time::Instant::now();
            let result = vm.run();
            note_shard_time(&whole("features", t), start.elapsed().as_secs_f64());
            let text = String::from_utf8_lossy(&vm.text()).into_owned();
            if std::env::var_os("SUNIT_VERBOSE").is_some() {
                eprintln!("{name}: {}", text.trim_end());
            }
            let problem = match result {
                Err(e) => Some(format!("{e}\n{text}\n{}", img.compiled.backtrace(&vm).join("\n"))),
                Ok(_) if vm.exit_status() != Some(0) || !text.contains("SUNIT ") => Some(text.clone()),
                Ok(_) => None,
            };
            if let Some(p) = problem {
                failures.lock().unwrap().push(format!("{name}:\n{p}"));
            }
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
}

fn stl_fs() -> vm::fs::MemFs {
    vm::fs::MemFs::new().with_env("HOME", "/home")
}

/// Exécute le programme `t` (noyau relu depuis l'image) ; compare le texte produit au `.txt` / `.err`.
fn run_stl(t: &Path, mut vm: vm::vm::Vm, compiled: &vm::lang::Compiled) -> Result<(), String> {
    let name = t.file_name().unwrap().to_string_lossy().into_owned();
    let result = vm.run();
    if !common::from_image(&vm) {
        return Err(format!("{name}: image du noyau non relue : {:?}", vm.image_notes()));
    }
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let failure = t.with_extension("err");
    if failure.exists() {
        let expected = fs::read_to_string(failure).unwrap();
        if result.is_ok() {
            return Err(format!("{name}: une erreur était attendue, texte = {text:?}"));
        }
        if !text.contains(expected.trim()) {
            return Err(format!("{name}: texte = {text:?}"));
        }
        return Ok(());
    }
    if let Err(e) = result {
        return Err(format!("{name}: {e}\ntext {text}\n{}", compiled.backtrace(&vm).join("\n")));
    }
    // STL_BLESS=1 : enregistre le texte obtenu comme attendu (avec STL_ONLY de préférence)
    if std::env::var("STL_BLESS").is_ok() {
        fs::write(t.with_extension("txt"), &text).unwrap();
    }
    let expected = fs::read_to_string(t.with_extension("txt")).unwrap_or_default();
    if text != expected {
        return Err(format!("{name}: texte\n--- obtenu\n{text}\n--- attendu\n{expected}"));
    }
    Ok(())
}

/// Contrat runtime ↔ image (migration des images, épique #70 ; st/88-image.lisp,
/// st/kernel/88-image.st) : la description que donne le runtime doit être celle de sa version,
/// gardée dans le dépôt (`st/contract/N.txt`). Un changement de la disposition des objets, des
/// champs lus à place fixe, des racines, des opcodes ou des primitives sans nouvelle version du
/// contrat échoue ici ; le texte obtenu est écrit à côté (`N.txt.new`) pour la version suivante.
#[test]
fn image_contract_matches_its_version() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let mut vm = img.vm(&[Step::Load("Eval [ Transcript show: ImageContract current text ]".into())]);
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let version: u32 = text
        .lines()
        .next()
        .and_then(|l| l.strip_prefix("contract "))
        .and_then(|v| v.parse().ok())
        .unwrap_or_else(|| panic!("pas une description du contrat : {text:?}"));
    let file = root().join(format!("st/contract/{version}.txt"));
    let expected = fs::read_to_string(&file).unwrap_or_default();
    if text != expected {
        let new = file.with_extension("txt.new");
        fs::write(&new, &text).unwrap();
        panic!(
            "le contrat du runtime ne correspond plus à {} : incrémenter image-contract-version (st/88-image.lisp) \
             et ajouter la description suivante (texte obtenu : {})",
            file.display(),
            new.display()
        );
    }
    // les racines décrites sont celles du GC, dans l'ordre de roots-map! (st/15-gc.lisp)
    let gc = fs::read_to_string(root().join("st/15-gc.lisp")).unwrap();
    let body = gc.split("(define (roots-map! f)").nth(1).unwrap().split("\n\n").next().unwrap();
    let roots: Vec<&str> = body.split("(call f ").skip(1).map(|r| r.split(')').next().unwrap()).collect();
    let described: Vec<&str> = text
        .lines()
        .filter_map(|l| l.strip_prefix("root "))
        .map(|l| l.split(' ').nth(1).unwrap())
        .collect();
    assert_eq!(roots, described, "racines de roots-map! et image-root-names (st/88-image.lisp)");
}

/// Étape 10h-6 : le runtime lié depuis l'objet seul (le défaut) a les fonctions et les globales du
/// lien depuis le Lisp (comparaison le temps de la transition, jusqu'au retrait du Lisp, 10i) ; seules
/// en plus, les fonctions de l'objet et du pilote, toutes présentes aussi dans le lien depuis le Lisp.
#[test]
fn object_link_matches_lisp_link() {
    let runtime: Vec<String> = common::files("st", "lisp").iter().map(|p| fs::read_to_string(p).unwrap()).collect();
    let mut named: Vec<(&str, &str)> = runtime.iter().map(|s| ("(runtime)", s.as_str())).collect();
    named.extend(vm::lang::LISP_COMPILER);
    named.push(("(pilote)", "(define (essai!) (st-cli-main!))\n(essai!)\n"));
    let opts = CompileOptions {
        heap_cells: 1 << 22,
        prelude: true,
        spare_globals: 1024,
    };
    let obj = vm::lang::bootobj::runtime_object();
    let o = vm::lang::link_object(obj, named.last().unwrap(), &opts).expect("lien depuis l'objet");
    let l = vm::lang::compile_runtime_from_lisp(&named, &opts).expect("lien depuis le Lisp");
    let lisp_fns: std::collections::HashSet<&str> = l.symbols.iter().map(|(n, _)| n.as_str()).collect();
    let missing: Vec<&str> = o
        .symbols
        .iter()
        .map(|(n, _)| n.as_str())
        .filter(|n| !lisp_fns.contains(n))
        .collect();
    assert!(
        missing.is_empty(),
        "fonctions du lien depuis l'objet absentes du lien depuis le Lisp : {missing:?}"
    );
    let obj_fns: std::collections::HashSet<&str> = o.symbols.iter().map(|(n, _)| n.as_str()).collect();
    for m in &obj.modules {
        for f in &m.functions {
            assert!(obj_fns.contains(f.name.as_str()), "fonction de l'objet non liée : {}", f.name);
        }
    }
    let lisp_globals: std::collections::HashSet<&str> = l.debug.globals.iter().filter(|g| !g.hidden).map(|g| g.name.as_str()).collect();
    let extra: Vec<&str> = o
        .debug
        .globals
        .iter()
        .filter(|g| !g.hidden && !lisp_globals.contains(g.name.as_str()))
        .map(|g| g.name.as_str())
        .collect();
    assert!(
        extra.is_empty(),
        "globales du lien depuis l'objet inconnues du lien depuis le Lisp : {extra:?}"
    );
    for (g, _) in &obj.runtime_globals {
        assert!(o.debug.globals.iter().any(|x| &x.name == g), "globale déclarée non liée : {g}");
    }
    // le lien depuis l'objet ne garde aucune source Lisp du runtime
    assert!(o.debug.files.iter().all(|f| !f.name.ends_with(".lisp")));
}

/// Amorçage du runtime (épique #299, étape 6 ; `docs/smalltalk-systeme.md`) : le runtime construit
/// avec l'objet de l'amorçage (`st/boot/runtime.sysobj`) compile les modules du runtime écrits en
/// Smalltalk système et doit reproduire l'objet octet pour octet (point fixe). Un module changé
/// sans objet refait échoue ici ; l'objet obtenu est écrit à côté (`runtime.sysobj.new`). Il n'y a
/// plus d'étage 0 (étape 10h-7) : `st/boot/regen.sh` refait les objets par le système lui-même.
#[test]
fn boot_object_is_a_fixed_point() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let mut vm = img.vm(&[Step::Load("Eval [ Transcript show: SysRuntime objectText ]".into())]);
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let file = root().join("st/boot/runtime.sysobj");
    if text != vm::lang::bootobj::RUNTIME_OBJECT {
        let new = file.with_extension("sysobj.new");
        fs::write(&new, &text).unwrap();
        panic!(
            "l'objet de l'amorçage n'est plus celui des modules du runtime : le remplacer par l'objet obtenu ({}), \
             reconstruire, puis relancer ce test (point fixe), ou refaire les objets par st/boot/regen.sh",
            new.display()
        );
    }
    // l'objet se relit, et chacune de ses fonctions Lisp existe dans le runtime
    let obj = vm::lang::bootobj::BootObject::parse(&text).unwrap();
    assert!(obj.functions().count() > 300, "{} fonctions", obj.functions().count());
}

/// Point fixe de l'objet du noyau compilé (épique #299, étape 7 : `st/boot/kernel.stobj`) : le
/// noyau chargé depuis lui (les fichiers changés recompilés au démarrage par le chargeur) et recompilé par
/// le compilateur Smalltalk redonne le même objet. Un fichier du noyau changé fait réécrire l'objet à
/// côté (`kernel.stobj.new`, à mettre à la place).
#[test]
fn kernel_object_is_a_fixed_point() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let mut vm = img.vm(&[Step::Load(
        "Eval [ Transcript show: (KernelObject textOfFiles: World kernelFileNames) ]".into(),
    )]);
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = vm.text();
    let file = root().join("st/boot/kernel.stobj");
    if text[..] != vm::lang::bootobj::KERNEL_OBJECT[..] {
        let new = file.with_extension("stobj.new");
        fs::write(&new, &text).unwrap();
        panic!(
            "l'objet du noyau n'est plus celui de ses sources : le remplacer par l'objet obtenu ({}), \
             reconstruire, puis relancer ce test (point fixe)",
            new.display()
        );
    }
    assert!(text.starts_with(b"stobj 1\n"));
}

/// Texte écrit par un do-it du Smalltalk système (`SysCompiler evaluate:`) lancé dans le runtime du
/// harnais, entre deux marques (le reste de la sortie est ignoré).
fn system_text(body: &str) -> String {
    system_run(body).0
}

/// Comme `system_text`, avec les entiers écrits par `Sys print:` pendant tout le lancement.
fn system_run(body: &str) -> (String, Vec<i64>) {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let src = format!(
        "Eval [ Transcript show: '<<<'. SysCompiler evaluate: '{}'. Transcript show: '>>>' ]",
        body.replace('\'', "''")
    );
    let mut vm = img.vm(&[Step::Load(src)]);
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let start = text.find("<<<").unwrap_or_else(|| panic!("{text}")) + 3;
    let end = text.rfind(">>>").unwrap_or_else(|| panic!("{text}"));
    (text[start..end].to_string(), vm.output().to_vec())
}

/// Introspection du code de la VM par le runtime (`SysRtDebug`, ex-`debug.lisp` ; étape 10i-3b) :
/// le désassembleur du runtime donne, sur le code du démarrage, le texte du désassembleur de Rust.
#[test]
fn the_runtime_disassembler_matches_the_vm_disassembler() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let n = img.compiled.code.len();
    let text = system_text(&format!(
        "| b | b := Lisp call: 'sb-new'. Lisp call: 'dbg-disasm-range-into!' with: b with: 0 with: {n}. SysRtBase putStr: (Lisp call: 'sb-str' with: b). ^0"
    ));
    let want = img.compiled.disasm();
    if text != want {
        let k = text.lines().zip(want.lines()).position(|(a, b)| a != b).unwrap_or(0);
        panic!(
            "ligne {k} : « {:?} » au lieu de « {:?} » ({} et {} lignes)",
            text.lines().nth(k),
            want.lines().nth(k),
            text.lines().count(),
            want.lines().count()
        );
    }
}

/// Chaque opcode : la mnémonique et les opérandes du runtime sont ceux de `Display` de `Instr`.
#[test]
fn every_opcode_has_the_vm_mnemonic_and_operands_in_the_runtime() {
    use vm::instr::{Instr, OPCODES};
    let text = system_text(&format!(
        "| b op | b := Lisp call: 'sb-new'. op := 0. [op < {OPCODES}] whileTrue: [Lisp call: 'dbg-instr-into!' with: b with: op with: 5 with: 2 with: 0. Lisp call: 'sb-putc!' with: b with: 10. op := op + 1]. SysRtBase putStr: (Lisp call: 'sb-str' with: b). ^0"
    ));
    let want: String = (0..OPCODES)
        .map(|op| {
            let i = [[op, 5, 2], [op, 5, 0], [op, 0, 0]].into_iter().find_map(Instr::decode).unwrap();
            format!("{i}\n")
        })
        .collect();
    assert_eq!(text, want);
}

/// Métadonnées lues par le runtime (fonction, ligne et source d'une adresse, structure, valeur d'une
/// globale) : celles que Rust a du programme.
#[test]
fn metadata_queries_from_the_runtime() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let info = &img.compiled.debug;
    let k = info.functions.iter().position(|f| f.name == "send!").unwrap();
    let f = &info.functions[k];
    // première ligne notée dans la fonction
    let (lip, lat) = info
        .lines
        .iter()
        .find(|l| l.0 >= f.entry && l.0 < f.end)
        .map(|l| (l.0, l.1.line))
        .unwrap();
    let (_, ints) = system_run(&format!(
        "| f | f := Lisp call: 'dbg-function-at' with: {e}. Sys print: f = (Lisp call: 'dbg-function-at' with: {last}). Sys print: (Lisp call: 'dbg-line-at' with: {lip}). Sys print: (Lisp call: 'dbg-function-at' with: 1000000000). Sys print: (Lisp call: 'dbg-struct-named' with: 'absente'). Sys print: (Lisp call: 'dbg-struct-named' with: 'vec') ~= 0. ^0",
        e = f.entry,
        last = f.end - 1
    ));
    assert_eq!(ints[ints.len() - 5..], [1, lat as i64, 0, 0, 1]);
}

/// Programmes de test de la VM (`tests/vm`, étape 10i-3a) : chaque objet `NOM.sysobj` est celui
/// que `SysCompiler class >> programObjectOf:named:` donne de `NOM.st` ; sinon l'objet obtenu est
/// écrit à côté (`NOM.sysobj.new`), à mettre à la place (ou `tests/vm/regen.sh`).
#[test]
fn vm_programs_are_fixed_points() {
    let dir = root().join("tests/vm");
    let mut names: Vec<String> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "st"))
        .map(|p| p.file_stem().unwrap().to_string_lossy().into_owned())
        .collect();
    names.sort();
    assert!(names.len() >= 14, "{names:?}");
    let mut eval = String::from("Eval [\n");
    for n in &names {
        let mut src = fs::read_to_string(dir.join(format!("{n}.st"))).unwrap();
        // première ligne "avec NOM" : la bibliothèque tests/vm/lib/NOM.st devant (regen.sh)
        if let Some(lib) = src
            .lines()
            .next()
            .and_then(|l| l.strip_prefix("\"avec "))
            .and_then(|l| l.strip_suffix('"'))
        {
            src = fs::read_to_string(dir.join(format!("lib/{lib}.st"))).unwrap() + &src;
        }
        eval.push_str(&format!(
            "  Transcript show: '=== {n}'; cr; show: (SysCompiler programObjectOf: '{}' named: '{n}').\n",
            src.replace('\'', "''")
        ));
    }
    eval.push_str("]\n");
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let mut vm = img.vm(&[Step::Load(eval)]);
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let mut stale = Vec::new();
    for n in &names {
        let start = text.find(&format!("=== {n}\n")).unwrap_or_else(|| panic!("{n} absent : {text}")) + n.len() + 5;
        let end = text[start..].find("\n=== ").map_or(text.len(), |k| start + k + 1);
        let got = &text[start..end];
        let file = dir.join(format!("{n}.sysobj"));
        if fs::read_to_string(&file).ok().as_deref() != Some(got) {
            fs::write(file.with_extension("sysobj.new"), got).unwrap();
            stale.push(n.clone());
        }
    }
    assert!(
        stale.is_empty(),
        "objets à refaire (tests/vm/regen.sh, ou NOM.sysobj.new à mettre à la place) : {stale:?}"
    );
}

/// Régénération auto-hébergée de l'objet du noyau (étape 10h-1, `st/boot/regen.sh`) : un fichier du
/// compilateur changé depuis l'objet est recompilé au démarrage par le compilateur Smalltalk, puis le
/// système le recompile pour l'objet ; sa section porte la nouvelle source (taille, hachage) et la
/// méthode ajoutée, et celles des autres fichiers ne changent pas
#[test]
fn kernel_object_is_remade_by_the_system_on_its_objects() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let mut vm = img.kernel_vm_with(
        &[("84-stcompiler.st", "\nStCompiler class extend [ selfHostedProbe [ ^#(1 2 3) inject: 0 into: [:a :b | a + b] ] ]\n")],
        "Eval [ | t | t := KernelObject textOfFiles: #('84-stcompiler.st' '10-object.st').\n\
         Transcript showCr: 'probe ' , StCompiler selfHostedProbe printString;\n\
         showCr: 'section ' , (t includesSubstring: 'selfHostedProbe') printString;\n\
         showCr: 'size ' , (t includesSubstring: 'file 84-stcompiler.st ' , (World kernelSource: '84-stcompiler.st') size printString , ' ') printString ]\n",
    );
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    assert!(text.contains("probe 6"), "{text}");
    assert!(text.contains("section true"), "{text}");
    assert!(text.contains("size true"), "{text}");
    let object = String::from_utf8_lossy(vm::lang::bootobj::KERNEL_OBJECT);
    let start = object.find("file 10-object.st ").unwrap();
    let end = object[start + 1..].find("\nfile ").map_or(object.len(), |i| start + 1 + i);
    let vm2 = {
        let mut v = img.vm(&[Step::Load(
            "Eval [ Transcript show: (KernelObject textOfFiles: #('10-object.st')) ]".into(),
        )]);
        v.set_fs(Box::new(stl_fs()));
        v.set_virtual_clock();
        v.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&v.text())));
        String::from_utf8_lossy(&v.text()).into_owned()
    };
    assert!(vm2.contains(&object[start..end]), "section de 10-object.st changée");
}

/// Un fichier du noyau changé depuis l'objet (étape 7b) : l'objet est chargé, puis la nouvelle source
/// recompilée par le compilateur Smalltalk ; les redéfinitions des fichiers suivants restent
/// (`Object>>error:` de 80-exception.st), les variables de classe existantes gardent leur valeur (la
/// racine des miroirs de structure)
#[test]
fn kernel_object_with_a_changed_file() {
    let img = common::st_image(1 << 25, || Some(Box::new(stl_fs())));
    let mut vm = img.kernel_vm_with(
        &[("10-object.st", "\nObject extend [ kernelObjectProbe [ ^42 ] ]\n")],
        "Eval [ Transcript showCr: 'probe ' , 7 kernelObjectProbe printString; showCr: (Object >> #error:) source;\n\
         showCr: 'root ' , StructureMirror system notNil printString ]\n",
    );
    vm.set_fs(Box::new(stl_fs()));
    vm.set_virtual_clock();
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    assert!(text.contains("probe 42"), "{text}");
    assert!(text.contains("error: aString [ ^Error new signal: aString ]"), "{text}");
    assert!(text.contains("root true"), "{text}");
}
