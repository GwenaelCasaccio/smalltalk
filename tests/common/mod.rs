//! Partagé par les harnais Smalltalk (`smalltalk.rs`, `shell.rs`, `tui.rs`) : le runtime est compilé
//! **une fois** par binaire de test avec un pilote fixe, le noyau chargé une fois puis gardé dans une
//! image (même mécanisme que la CLI `st` : `st/90-boot.lisp`, `src/image.rs`) ; chaque test repart de
//! cette image et reçoit ses étapes (textes à charger, REPL, bureau) par les éléments de démarrage.
//! Le code étant le même pour tous les tests, le cache des régions du JIT sert à tous.
#![allow(dead_code)]

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

use vm::lang::{CompileOptions, Compiled};

pub fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).to_path_buf()
}

/// Fichiers `dir/*.ext`, triés.
pub fn files(dir: &str, ext: &str) -> Vec<PathBuf> {
    let mut v: Vec<_> = fs::read_dir(root().join(dir))
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == ext))
        .collect();
    v.sort();
    v
}

/// Noms des sources pour les métadonnées de débogage : `st/NOM.lisp` pour les fichiers du
/// runtime (en tête, triés), puis `last` pour les suivantes.
pub fn source_names(n: usize, last: &str) -> Vec<String> {
    let mut v: Vec<String> = files("st", "lisp")
        .iter()
        .map(|p| format!("st/{}", p.file_name().unwrap().to_string_lossy()))
        .collect();
    v.resize(n.max(v.len()), last.to_string());
    v.truncate(n);
    v
}

/// Runtime (fichiers de st/, en tête de `srcs`), compilateur Lisp écrit en Lisp, puis le reste,
/// comme la CLI `st`.
pub fn compile_runtime(srcs: &[&str], last: &str, opts: &CompileOptions) -> Result<Compiled, vm::lang::LangError> {
    let nst = files("st", "lisp").len().min(srcs.len());
    let names = source_names(srcs.len(), last);
    let mut named: Vec<(&str, &str)> = names.iter().map(String::as_str).zip(srcs.iter().copied()).take(nst).collect();
    named.extend(vm::lang::LISP_COMPILER);
    named.extend(names.iter().map(String::as_str).zip(srcs.iter().copied()).skip(nst));
    vm::lang::compile_runtime(&named, opts)
}

/// Comme `compile_runtime`, lié depuis les sources Lisp (programmes Lisp ajoutés au runtime : ils
/// emploient le prélude et ses macros, absents du lien depuis l'objet seul).
pub fn compile_runtime_from_lisp(srcs: &[&str], last: &str, opts: &CompileOptions) -> Result<Compiled, vm::lang::LangError> {
    let nst = files("st", "lisp").len().min(srcs.len());
    let names = source_names(srcs.len(), last);
    let mut named: Vec<(&str, &str)> = names.iter().map(String::as_str).zip(srcs.iter().copied()).take(nst).collect();
    named.extend(vm::lang::LISP_COMPILER);
    named.extend(names.iter().map(String::as_str).zip(srcs.iter().copied()).skip(nst));
    vm::lang::compile_runtime_from_lisp(&named, opts)
}

/// Ce que fait un test après le noyau, dans l'ordre.
#[derive(Clone)]
pub enum Step {
    /// texte chargé par `st-load!` (classes GNU, `Eval [ ]`) ; un échec arrête le programme (trap 9)
    Load(String),
    /// `(st-repl!)`
    Repl,
    /// `(st-gui!)`
    Gui,
}

/// Pilote fixe (le même code pour tous les tests). Élément 0 : « nk compilateur n seuil gc… opt voie »
/// (seuil du JIT des méthodes Smalltalk + 1, 0 = défaut : `ST_JIT_THRESHOLD` ; voie de sa traduction :
/// `ST_JIT_EMIT`) ; 1 .. 2nk : nom
/// puis source des fichiers du noyau (seulement pour construire l'image) ; puis n étapes, chacune
/// préfixée par une lettre : L texte, R, G.
const DRIVER: &str = "
(define (stt-main!)
  (let ((cfg (boot-item 0)))
    (let ((nk (boot-int cfg 0)) (after (boot-int cfg 1)) (n (boot-int cfg 2)) (stjit (boot-int cfg 3)))
      (stjit-configure! stjit)
      (if (= (boot-image-load!) 0)
          (begin
            (set! gc-heap-initial 16777216)
            (om-init! 67108864)
            (if (= (st-load-kernel-items! nk) 0) (trap 9))
            (st-kernel-loaded!)
            (boot-image-save!)))
      (set! st-compiler after)
      ; l'image garde le seuil du chargement du noyau : réglage du test
      (stjit-configure! stjit)
      (set! stjit-emit (boot-int cfg 8))
      (gc-configure! (boot-int cfg 4) (boot-int cfg 5) (boot-int cfg 6))
      (opt-start! (boot-int cfg 7))
      (let ((i 0))
        (while (< i n)
          (let ((s (boot-item (+ 1 (* 2 nk) i))))
            (cond ((= (load u8 s) 76) (if (= (st-load! (+ s 1)) 0) (trap 9)))
                  ((= (load u8 s) 82) (st-repl!))
                  ((= (load u8 s) 71) (st-gui!))))
          (set! i (+ i 1)))))))
(stt-main!)
";

pub struct StImage {
    heap_cells: u64,
    pub compiled: Compiled,
    image: PathBuf,
    fingerprint: [u8; 32],
    /// horloge virtuelle (µs) enregistrée dans l'image : une VM qui en repart reprend de là ; le
    /// temps du chargement du noyau grandit avec lui, d'où les instants des touches programmées
    /// comptés depuis cette origine (`at`)
    pub clock_us: u64,
}

/// Les textes chargés après le noyau (programmes, lignes tapées) sont compilés par le compilateur
/// écrit en Smalltalk (st/kernel/84-st*.st), comme dans `st` (épique #299, étape 7 : le compilateur
/// du runtime n'est plus choisi).
fn compiler_after() -> u8 {
    1
}

/// ST_JIT_THRESHOLD=n : seuil du JIT des méthodes Smalltalk (st/31-stjit.lisp ; 0 = coupé, 1 = toute
/// méthode compilée à sa première entrée) ; codé n + 1, 0 = défaut.
fn st_jit() -> u64 {
    std::env::var("ST_JIT_THRESHOLD")
        .ok()
        .and_then(|s| s.parse::<u64>().ok())
        .map_or(0, |t| t + 1)
}

/// ST_JIT_EMIT=n : voie de la traduction des méthodes (st/31-stjit.lisp, `stjit-emit`) : 0 ou 1 (défaut)
/// émetteur direct (SysRtAsm ; un texte refusé laisse la méthode à l'interpréteur), 2 la traduction du
/// service de compilation de la VM faite en plus et comparée, 3 de même avec arrêt au premier écart
/// (job `jit` de la CI, avec `ST_JIT_THRESHOLD=1`).
fn st_emit() -> u64 {
    std::env::var("ST_JIT_EMIT").ok().and_then(|s| s.parse::<u64>().ok()).unwrap_or(1)
}

/// ST_OPT_THRESHOLD=n : optimiseur adaptatif (st/kernel/85-optimizer.st ; une activation de méthode
/// traduite échantillonnée sur n ; 0 ou absent = coupé, le défaut des harnais ; 1 = tout de suite, et
/// l'optimiseur passe avant les processus des tests).
fn st_opt() -> u64 {
    std::env::var("ST_OPT_THRESHOLD")
        .ok()
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(0)
}

/// ST_GC_VERIFY=1 : avant chaque collecte mineure, tout ancien objet qui désigne un jeune doit être
/// mémorisé (barrière d'écriture, st/15-gc.lisp) ; ST_GC_YOUNG=octets : taille de l'eden (0 = défaut) ;
/// ST_GC_STEP=n : petites tranches du cycle incrémental (n objets marqués), cycles enchaînés.
fn st_gc() -> String {
    let verify = u8::from(std::env::var("ST_GC_VERIFY").is_ok_and(|v| v == "1"));
    let young = std::env::var("ST_GC_YOUNG").ok().and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
    let step = std::env::var("ST_GC_STEP").ok().and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
    format!("{verify} {young} {step}")
}

static IMAGE: OnceLock<StImage> = OnceLock::new();

/// Instant `us` compté depuis le départ d'une VM qui repart de l'image (pour `feed_keys_at` : l'image
/// garde l'horloge du chargement du noyau). Après `st_image`.
#[allow(dead_code)]
pub fn at(us: u64) -> u64 {
    IMAGE.get().expect("image du noyau pas encore construite").clock_us + us
}

/// Fichiers du noyau (nom, texte), dans l'ordre du chargement
fn kernel_files() -> Vec<(String, Vec<u8>)> {
    files("st/kernel", "st")
        .iter()
        .map(|p| (p.file_name().unwrap().to_string_lossy().into_owned(), fs::read(p).unwrap()))
        .collect()
}

/// Runtime compilé et image du noyau, construits au premier appel (`heap_cells` : mémoire Lisp, la
/// même pour tous les tests du binaire ; `boot_fs` : système de fichiers pendant le chargement du
/// noyau).
pub fn st_image(heap_cells: u64, boot_fs: impl FnOnce() -> Option<Box<dyn vm::fs::Fs>>) -> &'static StImage {
    let img = IMAGE.get_or_init(|| {
        let runtime: Vec<String> = files("st", "lisp").iter().map(|p| fs::read_to_string(p).unwrap()).collect();
        let mut srcs: Vec<&str> = runtime.iter().map(String::as_str).collect();
        srcs.push(DRIVER);
        let opts = CompileOptions {
            heap_cells,
            prelude: true,
            // réserve de globales du runtime (code ajouté à l'exécution), comme la CLI st
            spare_globals: 1024,
        };
        let compiled = compile_runtime(&srcs, "(pilote)", &opts).unwrap_or_else(|e| panic!("runtime : {e}"));
        let kernel = kernel_files();
        // empreinte : code compilé et noyau (une image d'autres sources est refusée)
        let mut parts: Vec<Vec<u8>> = vec![compiled.code.iter().flat_map(|i| i.encode()).flat_map(u64::to_le_bytes).collect()];
        parts.push(heap_cells.to_le_bytes().to_vec());
        for (n, k) in &kernel {
            parts.push(n.clone().into_bytes());
            parts.push(k.clone());
        }
        let refs: Vec<&[u8]> = parts.iter().map(Vec::as_slice).collect();
        let fingerprint = vm::image::fingerprint(&refs);
        // sous WASI, pas de current_exe : le premier argument (le fichier .wasm)
        let exe = std::env::current_exe()
            .ok()
            .or_else(|| std::env::args().next().map(PathBuf::from))
            .unwrap();
        let name = exe.file_stem().unwrap().to_string_lossy().into_owned();
        // nom fixe par binaire : réécrit à chaque lancement (deux lancements simultanés du même
        // binaire écrivent la même image ; écriture par renommage)
        let image = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("{name}.img"));
        let mut img = StImage {
            heap_cells,
            compiled,
            image,
            fingerprint,
            clock_us: 0,
        };
        let mut items = vec![format!("{} {} 0 {} {} 0 {}", kernel.len(), compiler_after(), st_jit(), st_gc(), st_emit()).into_bytes()];
        for (n, k) in kernel {
            items.push(n.into_bytes());
            items.push(k);
        }
        let mut vm = img.raw_vm(items, true);
        if let Some(fs) = boot_fs() {
            vm.set_fs(fs);
        }
        vm.set_virtual_clock();
        if let Err(e) = vm.run() {
            panic!("noyau : {e}\ntext {}", String::from_utf8_lossy(&vm.text()));
        }
        assert!(
            vm.image_notes().iter().any(|n| n.starts_with("image written")),
            "{:?}",
            vm.image_notes()
        );
        img.clock_us = vm.clock_us();
        img
    });
    assert_eq!(img.heap_cells, heap_cells, "une seule taille de mémoire par binaire");
    img
}

impl StImage {
    /// VM qui charge le noyau sans image, chaque fichier `(nom, texte)` de `appends` allongé du texte
    /// (`""` : le dernier fichier) : il n'est plus celui de l'objet du noyau compilé, qui est chargé
    /// puis complété par les nouvelles sources (épique #299, étape 7b), et `load` chargé après le
    /// noyau ; rien n'est écrit
    pub fn kernel_vm_with(&self, appends: &[(&str, &str)], load: &str) -> vm::Vm {
        let kernel = kernel_files();
        let mut items = vec![
            format!(
                "{} {} 1 {} {} {} {}",
                kernel.len(),
                compiler_after(),
                st_jit(),
                st_gc(),
                st_opt(),
                st_emit()
            )
            .into_bytes(),
        ];
        let last = kernel.last().map(|(n, _)| n.clone()).unwrap_or_default();
        for (n, mut k) in kernel {
            for (name, append) in appends {
                if *name == n || (name.is_empty() && n == last) {
                    k.extend_from_slice(append.as_bytes());
                }
            }
            items.push(n.into_bytes());
            items.push(k);
        }
        items.push(format!("L{load}").into_bytes());
        let mut vm = self.compiled.vm(1 << 16).unwrap();
        vm.set_boot_items(items);
        if let Some(k) = vm::lang::bootobj::kernel_object() {
            vm.set_kernel_object(k);
        }
        vm
    }

    fn raw_vm(&self, items: Vec<Vec<u8>>, save: bool) -> vm::Vm {
        let mut vm = self.compiled.vm(1 << 16).unwrap();
        vm.set_boot_items(items);
        if let Some(k) = vm::lang::bootobj::kernel_object() {
            vm.set_kernel_object(k);
        }
        vm.set_image(vm::vm::ImageConfig {
            path: self.image.clone(),
            fingerprint: self.fingerprint,
            load: !save,
            save,
        });
        vm
    }

    /// VM qui repart de l'image du noyau puis fait ces étapes (sans système de fichiers ni horloge
    /// virtuelle : à poser par l'appelant).
    pub fn vm(&self, steps: &[Step]) -> vm::Vm {
        let mut items = vec![
            format!(
                "0 {} {} {} {} {} {}",
                compiler_after(),
                steps.len(),
                st_jit(),
                st_gc(),
                st_opt(),
                st_emit()
            )
            .into_bytes(),
        ];
        for s in steps {
            items.push(match s {
                Step::Load(t) => [b"L", t.as_bytes()].concat(),
                Step::Repl => b"R".to_vec(),
                Step::Gui => b"G".to_vec(),
            });
        }
        self.raw_vm(items, false)
    }
}

/// Vrai si la VM est bien repartie de l'image (sinon le noyau manque : le test échouerait mal).
pub fn from_image(vm: &vm::Vm) -> bool {
    vm.image_notes().iter().any(|n| n.starts_with("image loaded"))
}

/// Nombre de fils pour `n` éléments (un seul sous wasm : pas de fils système).
#[allow(dead_code)]
pub fn workers(n: usize) -> usize {
    if cfg!(target_family = "wasm") {
        return 1;
    }
    std::thread::available_parallelism().map_or(4, |k| k.get()).min(n)
}

/// `body` (qui prend lui-même les éléments à traiter) dans `workers` fils, ou directement sous
/// wasm.
#[allow(dead_code)]
pub fn run_workers(workers: usize, body: impl Fn() + Sync) {
    if cfg!(target_family = "wasm") {
        body();
        return;
    }
    std::thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(&body);
        }
    });
}
