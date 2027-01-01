//! Tests du runtime Smalltalk : `runtime_tests` (`tests/st/*.st`, modules du Smalltalk système liés
//! avec le runtime), programmes `tests/stl`, suites `tests/sunit`, scénarios `tests/features`,
//! points fixes des objets de l'amorçage et des programmes de test.
//! `smalltalk_suites` : chaque `tests/sunit/*.st` définit des tests du framework de tests
//! (sous-classes de `TestCase`) ; ils doivent tous passer.
mod common;

use std::fs;
use std::path::Path;

use common::{Step, root};
use vm::lang::CompileOptions;

/// Tests du runtime en Smalltalk système (`tests/st/NOM.st`, épique #299, étape 10i-3d) : l'objet
/// du module de test (`NOM.sysobj`, compilé contre le runtime par `tests/st/regen.sh`) est lié avec
/// l'objet du runtime, pilote `rt-test!` ; sans élément de démarrage il écrit son nombre de tests,
/// avec l'élément k il prépare le tas (`setUp`) puis fait le test k, chacun dans sa propre VM. Un
/// écart arrête la VM (trap 7, `Rt` de `tests/st/lib/rt.st`) : la sortie et la pile sont montrées.
#[test]
fn runtime_tests() {
    let runtime = fs::read_to_string(root().join("st/boot/runtime.sysobj")).unwrap();
    let dir = root().join("tests/st");
    let mut names: Vec<String> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "sysobj"))
        .map(|p| p.file_stem().unwrap().to_string_lossy().into_owned())
        .collect();
    names.sort();
    assert!(!names.is_empty());
    let opts = CompileOptions {
        heap_cells: 1 << 22,
        spare_globals: 1024,
    };
    let next = std::sync::atomic::AtomicUsize::new(0);
    let failures = std::sync::Mutex::new(Vec::new());
    let total = std::sync::atomic::AtomicUsize::new(0);
    common::run_workers(common::workers(names.len()), || {
        loop {
            let i = next.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let Some(name) = names.get(i) else { break };
            let module = fs::read_to_string(dir.join(format!("{name}.sysobj"))).unwrap();
            let obj = vm::lang::bootobj::BootObject::parse(&format!("{runtime}{module}")).unwrap_or_else(|e| panic!("{name}: {e}"));
            let shown = format!("tests/st/{name}");
            let c = vm::lang::link::link(&obj, &(shown.as_str(), "(rt-test!)\n"), &opts).unwrap_or_else(|e| panic!("{name}: {e}"));
            let mut vm = c.vm(1 << 16).unwrap();
            vm.run().unwrap_or_else(|e| panic!("{name} (nombre de tests) : {e}"));
            let count = vm.output().first().copied().unwrap_or(0);
            assert!(count > 0, "{name} : aucun test");
            for k in 0..count {
                let mut vm = c.vm(1 << 16).unwrap();
                vm.set_boot_items(vec![k.to_string().into_bytes()]);
                if let Err(e) = vm.run() {
                    failures.lock().unwrap().push(format!(
                        "{name} test {k} : {e}\nsortie {:?}\ntexte {}\n{}",
                        vm.output(),
                        String::from_utf8_lossy(&vm.text()),
                        c.detailed_backtrace(&vm).join("\n")
                    ));
                }
                total.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            }
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{}", failures.join("\n\n"));
    eprintln!("{} tests du runtime", total.into_inner());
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
    // les plus longs d'abord (durées du lancement précédent, un nouveau programme en tête) : la fin
    // de la suite n'attend pas un long programme parti en dernier
    let times_file = Path::new(env!("CARGO_TARGET_TMPDIR")).join("stl-times.txt");
    let previous: std::collections::HashMap<String, f64> = fs::read_to_string(&times_file)
        .unwrap_or_default()
        .lines()
        .filter_map(|l| l.split_once(' ').and_then(|(t, n)| Some((n.to_string(), t.parse().ok()?))))
        .collect();
    let name_of = |t: &Path| t.file_name().unwrap().to_string_lossy().into_owned();
    // without a previous run (CI), the times of `tests/shard-times.txt`
    let time_of = |t: &Path| {
        previous
            .get(&name_of(t))
            .or_else(|| shard_table().get(&format!("stl/{}", name_of(t))))
            .copied()
            .unwrap_or(f64::MAX)
    };
    tests.sort_by(|a, b| time_of(b).total_cmp(&time_of(a)));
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
    // longest first (times of `tests/shard-times.txt`, an unknown suite at the head): the end of a
    // part does not wait for a long suite that started last
    let time_of = |u: &Unit| shard_table().get(&u.key).copied().unwrap_or(f64::MAX);
    files.sort_by(|a, b| time_of(b).total_cmp(&time_of(a)));
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
            vm.set_fs(Box::new(suite_fs(&name)));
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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

/// File system of a suite: the X11 and window manager suites (`x11*`, `wm*`) also see the recorded
/// X sessions of `tests/x11/*.xrec` in `/x11/` (epic #560), the Wayland suites (`wl*`) the protocol
/// files and the transcripts of `tests/wayland/*.wlrec` under `/wayland/` (epic #616); the others see
/// nothing more.
fn suite_fs(name: &str) -> vm::fs::MemFs {
    let mut mem = stl_fs();
    if name.starts_with("x11") || name.starts_with("wm") {
        assert!(mem.restore_dir("/x11", None, 0));
        let mut recs: Vec<_> = fs::read_dir(root().join("tests/x11"))
            .unwrap()
            .map(|e| e.unwrap().path())
            .filter(|p| p.extension().is_some_and(|e| e == "xrec"))
            .collect();
        recs.sort();
        for p in recs {
            let n = p.file_name().unwrap().to_string_lossy().into_owned();
            assert!(mem.restore_file(&format!("/x11/{n}"), fs::read(&p).unwrap(), None, 0));
        }
    }
    // the Wayland suites (`wl*`, epic #616) see the protocol XML and the tables generated from it
    if name.starts_with("wl") {
        assert!(mem.restore_dir("/wayland", None, 0));
        assert!(mem.restore_dir("/wayland/protocols", None, 0));
        for e in fs::read_dir(root().join("tests/wayland/protocols")).unwrap() {
            let p = e.unwrap().path();
            let n = p.file_name().unwrap().to_string_lossy().into_owned();
            assert!(mem.restore_file(&format!("/wayland/protocols/{n}"), fs::read(&p).unwrap(), None, 0));
        }
        let tables = fs::read(root().join("st/kernel/88-waylandprotocols.st")).unwrap();
        assert!(mem.restore_file("/wayland/88-waylandprotocols.st", tables, None, 0));
        // transcripts recorded against weston (step 3)
        for e in fs::read_dir(root().join("tests/wayland")).unwrap() {
            let p = e.unwrap().path();
            if p.extension().is_some_and(|e| e == "wlrec") {
                let n = p.file_name().unwrap().to_string_lossy().into_owned();
                assert!(mem.restore_file(&format!("/wayland/{n}"), fs::read(&p).unwrap(), None, 0));
            }
        }
    }
    mem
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
            "le contrat du runtime ne correspond plus à {} : incrémenter image-contract-version (SysRtImage) \
             et ajouter la description suivante (texte obtenu : {})",
            file.display(),
            new.display()
        );
    }
    // les racines décrites sont celles du GC, dans l'ordre de roots-map! (SysRtGc class >> rootsMap:,
    // st/kernel/99-xsystemzruntime.st)
    let gc = fs::read_to_string(root().join("st/kernel/99-xsystemzruntime.st")).unwrap();
    let body = gc
        .split("SysRtGc class >> rootsMap: f [")
        .nth(1)
        .unwrap()
        .split("\n  ]\n")
        .next()
        .unwrap();
    // chaque racine : `Lisp at: 'nom' put: (f value: …)` (nom doublé dans la source du module)
    let roots: Vec<&str> = body
        .split("Lisp at: ''")
        .skip(1)
        .filter_map(|r| r.split_once("'' put: (f value:").map(|(n, _)| n))
        .collect();
    let described: Vec<&str> = text
        .lines()
        .filter_map(|l| l.strip_prefix("root "))
        .map(|l| l.split(' ').nth(1).unwrap())
        .collect();
    assert_eq!(roots, described, "racines de roots-map! et image-root-names (SysRtImage)");
}

#[test]
fn boot_object_is_a_fixed_point() {
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
    objects_are_fixed_points("tests/vm", "SysCompiler programObjectOf:", 14);
}

/// Tests du runtime (`tests/st`, étape 10i-3d) : chaque objet de module est celui que
/// `SysCompiler >> objectOf:named:` donne de sa source (`tests/st/regen.sh`).
#[test]
fn runtime_tests_are_fixed_points() {
    objects_are_fixed_points("tests/st", "SysCompiler new objectOf:", 10);
}

/// Les objets `DIR/NOM.sysobj` sont ceux que `compile` (`… '<source>' named: 'NOM'`) donne de
/// `DIR/NOM.st` ; une première ligne `"avec NOM"` met `DIR/lib/NOM.st` devant la source.
fn objects_are_fixed_points(subdir: &str, compile: &str, at_least: usize) {
    let dir = root().join(subdir);
    let mut names: Vec<String> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "st"))
        .map(|p| p.file_stem().unwrap().to_string_lossy().into_owned())
        .collect();
    names.sort();
    assert!(names.len() >= at_least, "{names:?}");
    let mut eval = String::from("Eval [\n");
    for n in &names {
        let mut src = fs::read_to_string(dir.join(format!("{n}.st"))).unwrap();
        // première ligne "avec NOM" : la bibliothèque DIR/lib/NOM.st devant (regen.sh)
        if let Some(lib) = src
            .lines()
            .next()
            .and_then(|l| l.strip_prefix("\"avec "))
            .and_then(|l| l.strip_suffix('"'))
        {
            src = fs::read_to_string(dir.join(format!("lib/{lib}.st"))).unwrap() + &src;
        }
        eval.push_str(&format!(
            "  Transcript show: '=== {n}'; cr; show: ({compile} '{}' named: '{n}').\n",
            src.replace('\'', "''")
        ));
    }
    eval.push_str("]\n");
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
        "objets à refaire ({subdir}/regen.sh, ou NOM.sysobj.new à mettre à la place) : {stale:?}"
    );
}

/// Un fichier du noyau changé depuis l'objet (étape 7b) : l'objet est chargé, puis la nouvelle source
/// recompilée par le compilateur Smalltalk ; les redéfinitions des fichiers suivants restent
/// (`Object>>error:` de 80-exception.st), les variables de classe existantes gardent leur valeur (la
/// racine des miroirs de structure)
#[test]
fn kernel_object_with_a_changed_file() {
    let img = common::st_image(common::ST_HEAP_CELLS, || Some(Box::new(stl_fs())));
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
