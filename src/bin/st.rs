use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use vm::fs::RealFs;
use vm::lang::{CompileOptions, compile_runtime};
use vm::term::{Io, StdIo};

/// Sortie d'un programme qui ne rend pas la main (`--chat-server`) : écrite sur stdout à chaque fin
/// de ligne, au lieu d'être gardée par la VM jusqu'à la fin (jamais atteinte : le journal du
/// serveur ne s'affichait pas, et le tampon grossissait sans fin). Pas d'entrée.
struct LineOut(Vec<u8>);

impl Io for LineOut {
    fn read_key(&mut self) -> Option<u64> {
        None
    }
    fn put(&mut self, byte: u8) {
        self.0.push(byte);
        if byte == b'\n' || self.0.len() >= 8192 {
            self.flush();
        }
    }
    fn flush(&mut self) {
        if !self.0.is_empty() {
            let mut o = std::io::stdout();
            let _ = o.write_all(&self.0);
            let _ = o.flush();
            self.0.clear();
        }
    }
    fn size(&self) -> (u16, u16) {
        (80, 24)
    }
}

// runtime (st/*.lisp) et noyau (st/kernel/*.st) embarqués à la compilation (build.rs)
include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

/// taille maximale par défaut de l'ancien tas Smalltalk (réservée, prise à l'usage)
const DEFAULT_HEAP_MAX: u64 = 1 << 30;

const USAGE: &str = "usage: st [OPTIONS] FILE.st...

Charge le noyau Smalltalk (st/kernel/*.st) puis les FILE dans l'ordre, et exécute leurs instructions.
  --heap BYTES   taille de départ de l'ancien tas Smalltalk, en octets (défaut : 67108864 ; le
                 noyau vivant occupe environ 1,4 Mo ; un tas plus petit multiplie les GC) ; il
                 grandit ensuite vers quatre fois ce qui y vit, jusqu'à --heap-max
  --heap-max BYTES
                 taille maximale de l'ancien tas (défaut : 1 Gio, ou 4 × --heap si c'est plus ;
                 réservée, la mémoire n'est prise qu'à l'usage)
  -i             shell interactif (touches spéciales, couleurs) après le chargement des FILE
  --gui          bureau plein écran (fenêtres, souris) après le chargement des FILE
  --gui=native   le bureau dans une fenêtre native (IHM native : GTK 4 par l'assistant ffi/st-display, ou
                 ST_DISPLAY) après le chargement des FILE ; réglages dans ~/.st/ui-settings
  wm [--replace] [--display D] [--desktop]
                 the window manager for native X applications (docs/wm.md); --desktop also runs the
                 desktop as the session's panel
  wayland [--width W] [--height H] [--headless | --drm] [--xwayland] [--desktop] [--socket NAME]
          [--layout us|fr] [--timeout S] [--card PATH] [--connector NAME]
                 the Wayland compositor in a window of the Wayland session, on a headless output,
                 or as the session on a Linux text console with --drm (the helper ffi/st-session;
                 Ctrl-Alt-Backspace ends it); its clients connect with WAYLAND_DISPLAY=NAME
                 (docs/wayland.md)
  --gui=x11      the desktop as an X client on $DISPLAY, without st-display: it covers the screen and its
                 menu bar and Dock are the panel of the X session (docs/wm.md)
  --no-kitty     n'active pas le protocole clavier kitty (⌘ non détecté)
  --warm         remplit d'avance le code machine des régions du JIT (<empreinte>.native, à côté des
                 images) : lance quelques programmes représentatifs (compilateur, grammaires,
                 composites, bureau, rendu natif), chacun dans un processus à part, sur un système
                 de fichiers en mémoire (rien n'est lu ni écrit chez vous hors du répertoire des
                 images) ; le premier lancement d'un programme part alors déjà en natif
  --no-jit       sans JIT (interpréteur seul ; aussi VM_JIT=0) : le JIT compile en code natif les
                 fonctions chaudes du runtime, dans un fil à part ; mêmes résultats
  --st-jit N     seuil du JIT des méthodes Smalltalk (entrées d'une méthode avant sa traduction en
                 code de la VM ; défaut 10000, 0 = coupé)
  --st-opt N     optimiseur adaptatif (st/kernel/85-optimizer.st) : une activation de méthode
                 traduite échantillonnée sur N (défaut 10000 ; 0 = coupé ; 1 : tout de suite, mise au
                 point)
  --profile      compte les instructions de la VM par fonction Lisp à partir de la fin du
                 chargement du noyau (rapport sur stderr)
  --profile-evals
                 idem, en ne comptant que l'exécution des do-it (Eval des fichiers chargés), sans
                 leur compilation : les bancs (bench/run.sh)
  --opstats      mesures de l'interpréteur depuis la fin du chargement du noyau (JIT des
                 méthodes coupé ; avec --st-opt 0) : opcodes et paires exécutés, classes par site
                 d'envoi, genres de retours ; rapport sur la sortie standard à la fin des FILE
  --profile-callgrind FICHIER
                 même profil (fonctions Lisp du runtime, lignes de st/*.lisp) au format callgrind ;
                 les fonctions des modules du runtime en Smalltalk système sont nommées
                 Module>>sélecteur (nom-lisp), leur source écrit dans FICHIER.sources/boot/
  --st-profile FICHIER
                 profil du code Smalltalk (Profiler) pendant le chargement des FILE, écrit au
                 format callgrind (KCachegrind, callgrind_annotate) avec les sources des méthodes
                 dans FICHIER.sources/ ; ST_PROFILE_PERIOD = période (instructions, 10000)
  image COMMANDE  après les FILE, commande des images préservées (en Smalltalk : ImageCommand) :
                 info IMAGE, verify IMAGE, migrate IMAGE -o SORTIE [--changelog F], start IMAGE
                 [--eval TEXTE], save SORTIE ; tous les arguments qui suivent sont les siens
                 (docs/migration-image.md)
  typecheck OPTIONS  après les FILE, vérification des types (en Smalltalk : TypecheckCommand) :
                 --all | --class C | --package P, --jobs N (VM enfants, 4 par défaut), --stats,
                 --baseline F (code 1 si des problèmes nouveaux), --update (réécrit F),
                 --facts (base de faits entre les méthodes calculée d'abord), --coverage (part
                 des signatures déclarées par paquet, sans vérifier), --init (recensement de
                 l'initialisation des variables d'instance ; le détail par variable avec --class
                 ou --package), --extract (types extraits par inférence, validés, écrits comme
                 une déclaration à part ; --output F : dans un fichier) (docs/types.md)
  --chat-server  après les FILE, serveur de discussion sans interface (ne rend pas la main) ;
                 réglages par les variables ST_CHAT_DIR, ST_CHAT_HOST, ST_CHAT_PORT, ST_CHAT_OPEN,
                 ST_CHAT_ACCOUNTS, ST_CHAT_PLAIN, ST_CHAT_DB, ST_CHAT_RATE, ST_CHAT_ITER,
                 ST_CHAT_KEEP (voir ChatServer class>>runFromEnvironment) ; avec une interface :
                 l'application « Forum (serveur de discussion) » du bureau
  --test         après les FILE, lance les tests (sous-classes de TestCase) qu'ils définissent
                 et les scénarios des FILE .feature (Gherkin, étapes définies par les FILE .st :
                 sous-classes de StepDefinitions) ; sans FILE : tous les tests du système ;
                 rapport sur la sortie, code de sortie 0 si tout passe, 1 sinon
  --test-filter MOTIF    seulement les tests dont Classe>>sélecteur correspond au motif (* ?)
  --junit FICHIER        rapport des tests au format JUnit XML (CI)
  --kernel DIR   charge le noyau Smalltalk depuis DIR/*.st au lieu du noyau embarqué dans le
                 programme (bootstrap d'un noyau écrit par un modèle : ModelEnvironment writeTo:,
                 Bootstrap)
  --recipe R     image décrite par une recette (épique #203) : NOM d'une recette livrée (bureau,
                 serveur, minimale) ou FICHIER.st ; ses paquets donnent le noyau, ses réglages
                 le tas, les seuils et les étapes, son point d'entrée ce qui démarre sans FILE ;
                 une image par recette, qui la garde (ImageRecipe current, st image info)
  --no-extensions        ne charge pas les extensions de $HOME/.st/extensions/*.st (ni celles
                         de $HOME/.st/extensions/vat/*.st, modules chargés dans un vat léger)
  --no-world-template    pas de modèle des conteneurs (World template, démarré au premier besoin
                         depuis les sources du noyau) ; le bac à sable des plans n'en a pas besoin
  --bootstrap C          compilateur du noyau quand il est chargé depuis ses sources : lisp
                         (défaut) ou smalltalk (méthodes du noyau recompilées par le compilateur
                         Smalltalk, ≈ 4 minutes ; même image, octet pour octet)
  --no-image, --from-sources
                         recharge le noyau depuis ses sources sans lire ni écrire d'image
  --rebuild-image        recharge le noyau depuis ses sources et réécrit l'image

Image : le noyau chargé est gardé dans une image sur disque ($ST_IMAGE_DIR, sinon
$HOME/.st/images ; une par version du programme et de ses réglages) et relu aux démarrages
suivants au lieu d'être recompilé (pas pour un noyau --kernel). Le runtime Lisp compilé y est
gardé aussi (<empreinte>.code, une par programme st : ≈ 0,13 s de moins par démarrage ; pas avec
--no-image), ainsi que le code machine des régions du JIT de la VM (<empreinte>.native : une région
déjà compilée par un lancement précédent sert sans compilation ; ST_NO_NATIVE_CACHE=1 : sans ; ce
fichier est du code exécuté tel quel : le répertoire des images est créé en 0700 et ramené à 0700
s'il est ouvert à d'autres, refusé s'il n'est pas à vous ; un .code ou un .native que d'autres
peuvent écrire n'est jamais lu ; les deux sont écrits en 0600). ST_IMAGE_VERBOSE=1 : dit sur stderr si l'image et le code ont été lus, écrits ou ignorés. L'image emporte les caches de l'écran natif
(glyphes, icônes, décorations) ; ST_NO_WARMUP=1 : une image sans eux, à part (bancs : leurs
méthodes ne sont pas déjà traduites par le JIT).

Le runtime et le noyau sont embarqués dans le programme (il fonctionne hors du dépôt) ; leurs objets
compilés viennent de ST_BOOT_DIR (kernel.stobj, runtime.sysobj) s'il est donné, sans image ni cache
(st/boot/regen.sh). Après le
noyau, les globales StExecutable (chemin de ce programme) et KernelDirectory (répertoire du noyau
chargé : --kernel, sinon st/kernel des sources s'il existe, sinon nil) sont définies ; puis les extensions ($HOME/.st/extensions/*.st, triées : code de
confiance, chargé aussi dans le modèle des conteneurs du bac à sable des plans) et la globale
ExtensionFiles (leurs chemins).

Codes de sortie : 0 succès, 1 erreur d'usage/lecture/compilation (ou un test qui ne passe pas avec
--test), 2 erreur d'exécution.";

fn files_in(dir: &Path, ext: &str) -> Vec<PathBuf> {
    let mut v: Vec<_> = fs::read_dir(dir)
        .map(|d| {
            d.map(|e| e.unwrap().path())
                .filter(|p| p.extension().is_some_and(|e| e == ext))
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}

/// Littéral de chaîne Smalltalk (apostrophes doublées).
fn st_string(s: &str) -> String {
    format!("'{}'", s.replace('\'', "''"))
}

/// Fichier de l'image de ce programme (code compilé, réglages, noyau embarqué) et son empreinte :
/// `$ST_IMAGE_DIR` ou `$HOME/.st/images`, `<empreinte>.img` ; None sans répertoire. Les autres
/// images du répertoire au-delà des 3 plus récentes sont retirées avant d'en écrire une nouvelle.
/// Le seuil du JIT des méthodes (`--st-jit`) fait partie de l'empreinte : les méthodes de l'image
/// gardent le compte de départ du lancement qui l'a écrite (coupé : un compte qui n'arrive jamais à
/// zéro), une image écrite avec `--st-jit 0` couperait le JIT des lancements suivants.
#[allow(clippy::too_many_arguments)]
fn image_file(
    compiled: &vm::lang::Compiled,
    kernel: &[(String, String)],
    recipe: Option<&str>,
    heap: u64,
    heap_max: u64,
    template: bool,
    bootstrap: bool,
    st_jit: Option<u64>,
    warm: bool,
) -> Option<(PathBuf, [u8; 32])> {
    use std::hash::{Hash, Hasher};
    let dir = match std::env::var_os("ST_IMAGE_DIR") {
        Some(d) => PathBuf::from(d),
        None => Path::new(&std::env::var_os("HOME")?).join(".st/images"),
    };
    let mut h = std::collections::hash_map::DefaultHasher::new();
    compiled.code.hash(&mut h);
    let code = h.finish().to_le_bytes();
    let cfg = format!(
        "{} {} {heap} {heap_max} {} {} {} {}",
        env!("CARGO_PKG_VERSION"),
        compiled.memory_cells,
        template as u8,
        bootstrap as u8,
        st_jit.map_or(0, |t| t + 1),
        warm as u8
    );
    let mut parts: Vec<&[u8]> = vec![&code, cfg.as_bytes()];
    for (n, s) in kernel {
        parts.push(n.as_bytes());
        parts.push(s.as_bytes());
    }
    // recette : autre que bureau, une autre image (bureau : celle d'aujourd'hui, même empreinte)
    if let Some(r) = recipe.filter(|r| Some(r.as_bytes()) != vm::resources::get("recipes/bureau.st")) {
        parts.push(r.as_bytes());
    }
    let fp = vm::image::fingerprint(&parts);
    let path = dir.join(format!("{}.img", &vm::image::hex(&fp)[..24]));
    if !path.exists() {
        let mut old: Vec<(std::time::SystemTime, PathBuf)> = fs::read_dir(&dir)
            .map(|d| {
                d.filter_map(|e| e.ok())
                    .map(|e| e.path())
                    .filter(|p| p.extension().is_some_and(|e| e == "img"))
                    .filter_map(|p| Some((fs::metadata(&p).ok()?.modified().ok()?, p)))
                    .collect()
            })
            .unwrap_or_default();
        old.sort_by_key(|a| std::cmp::Reverse(a.0));
        for (_, p) in old.iter().skip(3) {
            let _ = fs::remove_file(p);
        }
    }
    Some((path, fp))
}

/// Runtime compilé : repris du cache (`<répertoire des images>/<empreinte>.code`) s'il y est, sinon
/// compilé puis écrit (fichier temporaire renommé : un lancement concurrent ne lit jamais un fichier à
/// moitié écrit ; au-delà des 3 plus récents, les autres sont retirés). L'empreinte couvre le
/// programme `st` lui-même (il contient les sources du runtime et le compilateur : toute nouvelle
/// compilation du programme change la clé) et les options de compilation. Fichier : somme SHA-256 du
/// reste, puis `Compiled::encode` ; un fichier illisible, abîmé ou invalide est ignoré (compilation).
/// Ouvre aussi le cache du code machine des régions du JIT de la VM (`<empreinte>.native`, même
/// programme : voir `vm::vm::jit::native_cache_open` ; `ST_NO_NATIVE_CACHE=1` : sans), écrit à la fin
/// du lancement. Sans répertoire des images, ou `cache` faux : compilation, sans cache natif.
fn compile_cached(
    driver: &(&str, &str),
    opts: &CompileOptions,
    cache: bool,
    notes: &mut Vec<String>,
) -> Result<vm::lang::Compiled, String> {
    let compile = || compile_runtime(driver, opts).map_err(|e| e.to_string());
    let dir = match std::env::var_os("ST_IMAGE_DIR") {
        Some(d) => Some(PathBuf::from(d)),
        None => std::env::var_os("HOME").map(|h| Path::new(&h).join(".st/images")),
    };
    let exe = std::env::current_exe().ok().and_then(|p| fs::read(p).ok());
    let (Some(dir), Some(exe), true) = (dir, exe, cache) else {
        return compile();
    };
    // ce qu'on lit dans ce répertoire est exécuté : il doit n'être qu'à l'utilisateur
    match vm::vm::jit::cache_dir_prepare(&dir) {
        Ok(note) => notes.extend(note),
        Err(e) => {
            notes.push(format!("caches disabled: {e}"));
            return compile();
        }
    }
    if std::env::var_os("ST_NO_NATIVE_CACHE").is_none()
        && let Some(note) = vm::vm::jit::native_cache_open(&dir, &vm::image::fingerprint(&[&exe]))
    {
        notes.push(note);
        prune(&dir, "native", 3);
        // code machine livré à côté du programme (archives de publication : `native/`), en lecture seule
        if let Some(note) = std::env::current_exe()
            .ok()
            .and_then(|p| p.parent().map(|d| d.join("native")))
            .filter(|d| d.is_dir())
            .and_then(|d| vm::vm::jit::native_shipped_open(&d, &vm::image::fingerprint(&[&exe])))
        {
            notes.push(note);
        }
    }
    // runtime lié depuis l'objet de l'amorçage (embarqué dans le programme, donc couvert par `exe`)
    let cfg = format!("{} {} object", opts.heap_cells, opts.spare_globals);
    let parts: Vec<&[u8]> = vec![b"st-code 2", &exe, cfg.as_bytes(), driver.1.as_bytes()];
    let fp = vm::image::fingerprint(&parts);
    let path = dir.join(format!("{}.code", &vm::image::hex(&fp)[..24]));
    if !path.exists() {
    } else if !vm::vm::jit::cache_file_trusted(&path) {
        notes.push(format!("code ignored ({}): not private to the user", path.display()));
    } else if let Ok(data) = fs::read(&path) {
        // somme SHA-256 en tête : un fichier abîmé est refusé (un octet changé pourrait encore se
        // décoder en un autre programme)
        let body = data.get(32..).unwrap_or_default();
        let decoded = if data.len() >= 32 && vm::image::fingerprint(&[body])[..] == data[..32] {
            vm::lang::Compiled::decode(body)
        } else {
            Err("checksum".to_string())
        };
        match decoded {
            Ok(c) => {
                notes.push(format!("code loaded: {}", path.display()));
                return Ok(c);
            }
            Err(e) => notes.push(format!("code ignored ({}): {e}", path.display())),
        }
    }
    let compiled = compile()?;
    prune(&dir, "code", 2);
    let body = compiled.encode();
    let mut data = vm::image::fingerprint(&[&body]).to_vec();
    data.extend_from_slice(&body);
    if vm::vm::jit::cache_file_write(&path, &data).is_ok() {
        notes.push(format!("code saved: {}", path.display()));
    }
    Ok(compiled)
}

/// Fichiers `*.ext` de `dir` au-delà des `keep` plus récents : retirés.
fn prune(dir: &Path, ext: &str, keep: usize) {
    let mut old: Vec<(std::time::SystemTime, PathBuf)> = fs::read_dir(dir)
        .map(|d| {
            d.filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| p.extension().is_some_and(|e| e == ext))
                .filter_map(|p| Some((fs::metadata(&p).ok()?.modified().ok()?, p)))
                .collect()
        })
        .unwrap_or_default();
    old.sort_by_key(|a| std::cmp::Reverse(a.0));
    for (_, p) in old.iter().skip(keep) {
        let _ = fs::remove_file(p);
    }
}

fn read(p: &Path) -> Result<String, String> {
    fs::read_to_string(p).map_err(|e| format!("{}: {e}", p.display()))
}

/// Programmes du préremplissage (`st --warm`, épique #137, #132) : des bancs, embarqués. Leurs régions
/// couvrent l'essentiel de celles des autres programmes (mesures de #131 : `windowmove` contient 70 à
/// 100 % des régions des autres).
const WARM_PROGRAMS: &[(&str, &str)] = &[
    ("boot", "Eval [ 3 + 4 ]\n"),
    ("stcompile", include_str!("../../bench/stcompile.st")),
    ("grammar", include_str!("../../bench/grammar.st")),
    ("composite", include_str!("../../bench/composite.st")),
    ("desktop", include_str!("../../bench/desktop.st")),
    ("windowmove", include_str!("../../bench/windowmove.st")),
];

/// `st --warm` : après un lancement de préparation (`boot`), chaque programme de `WARM_PROGRAMS` dans un lancement de ce programme (`--warm-program`,
/// système de fichiers en mémoire), l'un après l'autre : chacun reprend le fichier du code machine du
/// précédent et y ajoute ses régions (fusion à l'écriture).
fn warm(extra: &[String]) -> Result<ExitCode, String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let t0 = std::time::Instant::now();
    // préparation : runtime compilé et image écrits sans le cache natif (les régions de la construction
    // du noyau ne servent pas aux lancements qui reprennent l'image : elles prendraient sa place)
    let out = std::process::Command::new(&exe)
        .args(extra)
        .args(["--warm-program", "boot"])
        .env("ST_NO_NATIVE_CACHE", "1")
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .output()
        .map_err(|e| format!("{}: {e}", exe.display()))?;
    if !out.status.success() {
        return Err(format!("st --warm: boot: {}", String::from_utf8_lossy(&out.stderr)));
    }
    // ST_WARM_ONLY=a,b : seulement ces programmes (tests)
    let only = std::env::var("ST_WARM_ONLY").ok();
    let chosen = |n: &str| only.as_deref().is_none_or(|o| o.split(',').any(|x| x == n));
    for (name, _) in WARM_PROGRAMS[1..].iter().filter(|(n, _)| chosen(n)) {
        let t = std::time::Instant::now();
        let out = std::process::Command::new(&exe)
            .args(extra)
            .args(["--warm-program", name])
            .env("ST_IMAGE_VERBOSE", "1")
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .output()
            .map_err(|e| format!("{}: {e}", exe.display()))?;
        let err = String::from_utf8_lossy(&out.stderr);
        let saved = err
            .lines()
            .find(|l| l.contains("native code saved"))
            .unwrap_or("native code not saved");
        eprintln!(
            "st --warm: {name} ({} ms) — {}",
            t.elapsed().as_millis(),
            saved.trim_start_matches("st: ")
        );
        if !out.status.success() {
            return Err(format!("st --warm: {name}: {err}"));
        }
    }
    eprintln!("st --warm: {} ms", t0.elapsed().as_millis());
    Ok(ExitCode::SUCCESS)
}

/// Plan de démarrage d'une recette (`ImageRecipe>>bootPlan`), demandé à ce programme lancé avec
/// l'image d'aujourd'hui : la lecture de la recette et le calcul de ses unités sont en Smalltalk.
fn recipe_plan(text: &str) -> Result<String, String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let dir = std::env::temp_dir().join(format!("st-recipe-{}", std::process::id()));
    fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let prog = dir.join("plan.st");
    fs::write(
        &prog,
        format!(
            "Eval [ [Transcript show: (ImageRecipe fromString: {}) bootPlan] on: ImageRecipeError do: [:e | Transcript show: 'error ' , e messageText; cr] ]\n",
            st_string(text)
        ),
    )
    .map_err(|e| e.to_string())?;
    let out = std::process::Command::new(exe).arg("--no-extensions").arg(&prog).output();
    let _ = fs::remove_dir_all(&dir);
    let out = out.map_err(|e| e.to_string())?;
    let plan = String::from_utf8_lossy(&out.stdout).into_owned();
    if !out.status.success() {
        return Err(format!("recipe: {}{}", plan, String::from_utf8_lossy(&out.stderr)));
    }
    if let Some(e) = plan.lines().find_map(|l| l.strip_prefix("error ")) {
        return Err(format!("recipe: {e}"));
    }
    Ok(plan)
}

fn run() -> Result<ExitCode, String> {
    let mut heap: u64 = 1 << 26;
    let mut heap_max: Option<u64> = None;
    let mut files: Vec<String> = Vec::new();
    let mut interactive = false;
    let mut gui = false;
    let mut kitty = true;
    let mut profile = false;
    let mut profile_evals = false;
    let mut callgrind: Option<String> = None;
    let mut st_profile: Option<String> = None;
    let mut kernel_dir: Option<PathBuf> = None;
    let mut recipe: Option<String> = None;
    let mut extensions = true;
    let mut world_template = true;
    let mut image = true;
    let mut rebuild_image = false;
    let mut bootstrap_smalltalk = false;
    let mut no_jit = false;
    let mut st_jit: Option<u64> = None;
    // seuil par défaut de l'optimiseur : aucun banc ne ralentit de plus de 1,4 % (épique #69, étape 1)
    let mut st_opt: u64 = 10000;
    let mut opstats = false;
    // étape warmUp d'une recette (sans recette : comme bureau)
    let mut recipe_warm = true;
    let mut test = false;
    let mut chat_server = false;
    // `st [FICHIERS] image COMMANDE …` : arguments de la commande des images (ImageCommand)
    let mut image_command: Option<Vec<String>> = None;
    // `st [FICHIERS] typecheck OPTIONS …` : arguments de la vérification des types (TypecheckCommand)
    let mut typecheck_command: Option<Vec<String>> = None;
    // `st [FICHIERS] wm …`: the window manager (WindowManager class >> cliRun:)
    let mut wm_command: Option<Vec<String>> = None;
    // `st [FILES] wayland …`: the Wayland compositor nested in the session (WlServer class >> cliRun:)
    let mut wayland_command: Option<Vec<String>> = None;
    let mut native_gui = false;
    let mut x11_gui = false;
    let mut test_filter: Option<String> = None;
    let mut junit: Option<String> = None;
    // programme du préremplissage (`--warm-program NOM`) : système de fichiers en mémoire
    let mut warm_program: Option<&str> = None;
    // `--warm` : options à repasser à chaque programme du préremplissage (celles qui changent le code)
    let argv: Vec<String> = std::env::args().skip(1).collect();
    let mut warm_extra: Vec<String> = vec!["--no-extensions".to_string()];
    for (i, a) in argv.iter().enumerate() {
        match a.as_str() {
            "--no-jit" => warm_extra.push(a.clone()),
            "--heap" | "--heap-max" => {
                warm_extra.push(a.clone());
                warm_extra.extend(argv.get(i + 1).cloned());
            }
            _ => {}
        }
    }
    let mut warm_all = false;
    let mut args = argv.into_iter();
    while let Some(a) = args.next() {
        match a.as_str() {
            "--warm" => warm_all = true,
            "--warm-program" => {
                let n = args.next().ok_or("--warm-program expects a name")?;
                let (name, text) = WARM_PROGRAMS
                    .iter()
                    .find(|(m, _)| *m == n)
                    .ok_or_else(|| format!("--warm-program: unknown {n}"))?;
                warm_program = Some(name);
                files.push(format!("\0{text}"));
            }
            "-h" | "--help" => {
                println!("{USAGE}");
                return Ok(ExitCode::SUCCESS);
            }
            "-i" | "--interactive" => interactive = true,
            "--gui" => {
                interactive = true;
                gui = true;
            }
            "--no-kitty" => kitty = false,
            "--no-jit" => no_jit = true,
            "--st-jit" => {
                st_jit = Some(
                    args.next()
                        .and_then(|s| s.parse().ok())
                        .ok_or("--st-jit expects an integer (0 = off)")?,
                )
            }
            "--st-opt" => {
                st_opt = args
                    .next()
                    .and_then(|s| s.parse().ok())
                    .ok_or("--st-opt expects an integer (0 = off)")?
            }
            "--opstats" => opstats = true,
            "--no-extensions" => extensions = false,
            "--no-world-template" => world_template = false,
            "--no-image" | "--from-sources" => image = false,
            "--bootstrap" => {
                bootstrap_smalltalk = match args.next().as_deref() {
                    Some("smalltalk") => true,
                    Some("lisp") => false,
                    _ => return Err("--bootstrap expects lisp or smalltalk".into()),
                }
            }
            "--rebuild-image" => rebuild_image = true,
            "--test" => test = true,
            "--chat-server" => chat_server = true,
            "--gui=native" => native_gui = true,
            "--gui=x11" => x11_gui = true,
            "--test-filter" => test_filter = Some(args.next().ok_or("--test-filter expects a pattern")?),
            "--junit" => junit = Some(args.next().ok_or("--junit expects a file")?),
            "--profile" => profile = true,
            "--profile-evals" => {
                profile = true;
                profile_evals = true;
            }
            "--profile-callgrind" => callgrind = Some(args.next().ok_or("--profile-callgrind expects a file")?),
            "--st-profile" => st_profile = Some(args.next().ok_or("--st-profile expects a file")?),
            "--recipe" => recipe = Some(args.next().ok_or("--recipe expects a name or a file")?),
            "--kernel" => kernel_dir = Some(PathBuf::from(args.next().ok_or("--kernel expects a directory")?)),
            "--heap" => {
                heap = args
                    .next()
                    .and_then(|v| v.parse().ok())
                    .ok_or("--heap expects a positive integer")?;
            }
            "--heap-max" => {
                heap_max = Some(
                    args.next()
                        .and_then(|v| v.parse().ok())
                        .ok_or("--heap-max expects a positive integer")?,
                );
            }
            f if f.starts_with('-') => return Err(format!("unknown option {f}\n{USAGE}")),
            "image" => {
                image_command = Some(args.by_ref().collect());
            }
            "typecheck" => {
                typecheck_command = Some(args.by_ref().collect());
            }
            "wm" => {
                wm_command = Some(args.by_ref().collect());
            }
            "wayland" => {
                wayland_command = Some(args.by_ref().collect());
            }
            f => files.push(f.to_string()),
        }
    }
    // objets de l'amorçage lus sur disque (ST_BOOT_DIR, st/boot/regen.sh) : ni image ni cache, dont
    // l'empreinte (le programme) ne dit rien de ces objets
    if vm::lang::bootobj::boot_dir().is_some() {
        image = false;
    }
    if warm_all {
        return warm(&warm_extra);
    }
    // recette : son plan, demandé au système (lecture et paquets en Smalltalk), fixe le noyau, les
    // réglages et le point d'entrée ; son texte est noté dans l'image (dernier élément de démarrage)
    let mut recipe_units: Option<Vec<String>> = None;
    let mut recipe_text: Option<String> = None;
    if let Some(r) = &recipe {
        if kernel_dir.is_some() {
            return Err("--recipe and --kernel exclude each other".into());
        }
        let (text, base) = if r.contains('/') || r.ends_with(".st") {
            let p = Path::new(r);
            (read(p)?, p.parent().map(Path::to_path_buf))
        } else {
            let t = vm::resources::get(&format!("recipes/{r}.st")).ok_or_else(|| format!("unknown recipe {r}"))?;
            (String::from_utf8_lossy(t).into_owned(), None)
        };
        let plan = recipe_plan(&text)?;
        let mut units = Vec::new();
        let mut first_files = 0;
        for line in plan.lines() {
            let (k, v) = line.split_once(' ').unwrap_or((line, ""));
            let num = || v.parse::<u64>().map_err(|_| format!("recipe plan: {line}"));
            match k {
                "heap" => heap = num()?,
                "heap-max" => heap_max = Some(num()?),
                "jit" => st_jit = Some(num()?),
                "opt" => st_opt = num()?,
                "step" => {
                    let (name, on) = v.split_once(' ').unwrap_or((v, "0"));
                    let on = on == "1";
                    match name {
                        "recompileKernel" => bootstrap_smalltalk = on,
                        "worldTemplate" => world_template = on,
                        "warmUp" => recipe_warm = on,
                        _ => return Err(format!("recipe plan: {line}")),
                    }
                }
                "entry" => {
                    if files.is_empty()
                        && !interactive
                        && !test
                        && image_command.is_none()
                        && typecheck_command.is_none()
                        && wm_command.is_none()
                        && wayland_command.is_none()
                    {
                        match v {
                            "repl" => interactive = true,
                            "desktop" => {
                                interactive = true;
                                gui = true;
                            }
                            _ => {}
                        }
                    }
                }
                "file" => {
                    let p = base.as_ref().map_or_else(|| PathBuf::from(v), |b| b.join(v));
                    files.insert(first_files, p.display().to_string());
                    first_files += 1;
                }
                "unit" => units.push(v.to_string()),
                // variables ajoutées aux classes : faites par le constructeur (st image build)
                "extension" => return Err(format!("recipe: extension {v} : seulement par st image build")),
                _ => return Err(format!("recipe plan: {line}")),
            }
        }
        recipe_units = Some(units);
        recipe_text = Some(text);
    } else if kernel_dir.is_none() {
        // sans recette : l'image d'aujourd'hui, celle de la recette bureau (même empreinte)
        recipe_text = vm::resources::get("recipes/bureau.st").map(|t| String::from_utf8_lossy(t).into_owned());
    }
    if files.is_empty()
        && !interactive
        && !test
        && !chat_server
        && !native_gui
        && !x11_gui
        && image_command.is_none()
        && typecheck_command.is_none()
        && wm_command.is_none()
        && wayland_command.is_none()
    {
        return Err(USAGE.to_string());
    }
    // noyau : --kernel DIR (fichiers), sinon embarqué ; KernelDirectory = son répertoire s'il en a un
    let kernel_dir_given = kernel_dir.clone();
    let (kernel, kdir): (Vec<(String, String)>, Option<PathBuf>) = match kernel_dir {
        Some(d) => {
            let d = fs::canonicalize(&d).map_err(|e| format!("{}: {e}", d.display()))?;
            let files = files_in(&d, "st");
            if files.is_empty() {
                return Err(format!("{}: no kernel files (*.st)", d.display()));
            }
            let k = files
                .iter()
                .map(|p| Ok((p.file_name().unwrap().to_string_lossy().into_owned(), read(p)?)))
                .collect::<Result<Vec<_>, String>>()?;
            (k, Some(d))
        }
        None => {
            let src = Path::new(env!("CARGO_MANIFEST_DIR")).join("st/kernel");
            let keep = |n: &str| recipe_units.as_ref().is_none_or(|u| u.iter().any(|x| x == n));
            (
                KERNEL
                    .iter()
                    .filter(|(n, _)| keep(n))
                    .map(|(n, s)| (n.to_string(), s.to_string()))
                    .collect(),
                fs::canonicalize(src).ok(),
            )
        }
    };
    let mut sources: Vec<String> = kernel.iter().map(|(_, s)| s.clone()).collect();
    // globales du système : programme et noyau (bootstrap d'un autre noyau, Bootstrap)
    let exe = std::env::current_exe().map(|p| p.display().to_string()).unwrap_or_default();
    sources.push(format!(
        "Smalltalk at: #StExecutable put: {}.\nSmalltalk at: #KernelDirectory put: {}.\n",
        st_string(&exe),
        kdir.map_or_else(|| "nil".to_string(), |d| st_string(&d.display().to_string()))
    ));
    // extensions de l'utilisateur : après le noyau, avant les fichiers
    let ext_dir = match std::env::var_os("HOME") {
        Some(h) if extensions => Some(Path::new(&h).join(".st/extensions")).filter(|d| d.is_dir()),
        _ => None,
    };
    let ext_files: Vec<PathBuf> = ext_dir.as_ref().map_or_else(Vec::new, |d| files_in(d, "st"));
    for p in &ext_files {
        sources.push(read(p)?);
    }
    // extensions dans un vat léger ($HOME/.st/extensions/vat/*.st) : modules instanciés dans le vat
    // des extensions (VatExtensions, 93-desktopvat.st), après celles de l'hôte
    let vat_ext_files: Vec<PathBuf> = ext_dir.as_ref().map_or_else(Vec::new, |d| {
        let v = d.join("vat");
        if v.is_dir() { files_in(&v, "st") } else { Vec::new() }
    });
    for p in &vat_ext_files {
        let name = p.file_stem().map_or_else(String::new, |n| n.to_string_lossy().into_owned());
        sources.push(format!(
            "Eval [ VatExtensions load: {} named: {} ]\n",
            st_string(&read(p)?),
            st_string(&name)
        ));
    }
    let names = |v: &[PathBuf]| v.iter().map(|p| st_string(&p.display().to_string())).collect::<Vec<_>>().join(". ");
    sources.push(format!("Smalltalk at: #ExtensionFiles put: {{{}}}.\n", names(&ext_files)));
    // pilote toujours identique (image) : réglages et textes par les éléments de démarrage
    // profil Smalltalk : démarré juste avant les fichiers, arrêté et écrit juste après
    let mut file_texts: Vec<String> = Vec::new();
    // scénarios Gherkin : pas chargés comme du Smalltalk, passés au lanceur des tests
    let mut features: Vec<(String, String)> = Vec::new();
    for f in &files {
        if f.ends_with(".feature") {
            if !test {
                return Err(format!("{f}: un fichier .feature se lance avec --test"));
            }
            features.push((f.clone(), read(Path::new(f))?));
        } else if let Some(text) = f.strip_prefix('\0') {
            // programme embarqué du préremplissage
            file_texts.push(text.to_string());
        } else {
            file_texts.push(read(Path::new(f))?);
        }
    }
    if let Some(out) = &st_profile {
        let period: u64 = std::env::var("ST_PROFILE_PERIOD")
            .ok()
            .and_then(|v| v.parse().ok())
            .unwrap_or(10000);
        let path = std::path::absolute(out).map_or_else(|_| out.clone(), |p| p.display().to_string());
        sources.push(format!("Eval [ Profiler start: {period} counts: true ]\n"));
        file_texts.push(format!(
            "Eval [ Profiler isRunning ifTrue: [Profiler stop cmd: {}; writeCallgrind: {}] ]\n",
            st_string(&format!("st {}", files.join(" "))),
            st_string(&path)
        ));
    }
    // tests : repère avant les fichiers (leurs classes de test), lancement après eux
    if test {
        if !files.is_empty() {
            sources.push("Eval [ TestRunner noteExisting ]\n".to_string());
        }
        let opt = |v: &Option<String>, abs: bool| match v {
            None => "nil".to_string(),
            Some(v) if abs => st_string(&std::path::absolute(v).map_or_else(|_| v.clone(), |p| p.display().to_string())),
            Some(v) => st_string(v),
        };
        let features: Vec<String> = features
            .iter()
            .map(|(p, t)| format!("{{{}. {}}}", st_string(p), st_string(t)))
            .collect();
        file_texts.push(format!(
            "Eval [ TestRunner cliRun: {} junit: {} features: {{{}}} ]\n",
            opt(&test_filter, false),
            opt(&junit, true),
            features.join(". ")
        ));
    }
    // serveur de discussion sans interface : après les fichiers (qui peuvent le préparer)
    if chat_server {
        file_texts.push("Eval [ ChatServer runFromEnvironment ]\n".to_string());
    }
    if native_gui {
        file_texts.push("Eval [ Desktop openNative ]\n".to_string());
    }
    if x11_gui {
        file_texts.push("Eval [ Desktop openX11 ]\n".to_string());
    }
    // commande des images préservées : après les fichiers (`save` écrit le système qu'ils ont préparé)
    if let Some(a) = &image_command {
        let list: Vec<String> = a.iter().map(|x| st_string(x)).collect();
        file_texts.push(format!("Eval [ ImageCommand cliRun: {{{}}} ]\n", list.join(". ")));
    }
    // vérification des types : après les fichiers (qui peuvent ajouter des classes)
    if let Some(a) = &typecheck_command {
        let list: Vec<String> = a.iter().map(|x| st_string(x)).collect();
        file_texts.push(format!("Eval [ TypecheckCommand cliRun: {{{}}} ]\n", list.join(". ")));
    }
    // the window manager: after the files, which can prepare it
    if let Some(a) = &wm_command {
        let list: Vec<String> = a.iter().map(|x| st_string(x)).collect();
        file_texts.push(format!("Eval [ WindowManager cliRun: {{{}}} ]\n", list.join(". ")));
    }
    // the Wayland compositor: after the files too
    if let Some(a) = &wayland_command {
        let list: Vec<String> = a.iter().map(|x| st_string(x)).collect();
        file_texts.push(format!("Eval [ WlServer cliRun: {{{}}} ]\n", list.join(". ")));
    }
    let late = sources.len() - kernel.len() + file_texts.len();
    // taille maximale de l'ancien tas : 1 Gio ou quatre fois sa taille de départ, au moins celle-ci.
    // Seulement réservée (le tas grandit vers quatre fois son vivant) : de la marge pour les gros objets
    // d'un seul tenant, comme l'image de l'écran natif en plein écran (≈ 8 Mo en 1920 × 1080, ≈ 59 Mo
    // en 5120 × 2880), qu'un tas de 256 Mo à son maximum et morcelé ne pouvait plus loger
    let heap_max = heap_max.unwrap_or(heap.saturating_mul(4).max(DEFAULT_HEAP_MAX)).max(heap);
    let mode = if gui {
        2
    } else if interactive {
        1
    } else {
        0
    };
    // caches de l'écran natif dans l'image (ST_NO_WARMUP=1 : sans, image à part)
    let warm = !std::env::var("ST_NO_WARMUP").is_ok_and(|v| v == "1");
    let mut boot: Vec<Vec<u8>> = vec![
        format!(
            "{heap} {} {mode} {} {late} {} {} {} {heap_max} {} {st_opt} {} {}",
            world_template as u8,
            kernel.len(),
            1u8,
            bootstrap_smalltalk as u8,
            st_jit.map_or(0, |t| t + 1),
            // image à écrire : ses caches de l'écran natif sont préparés avant (st/90-boot.lisp)
            (image && kernel_dir_given.is_none() && warm && recipe_warm) as u8,
            opstats as u8,
            // noyau --kernel : seules ses unités viennent de l'objet du noyau (noyau réduit, #205)
            (kernel_dir_given.is_some() || kernel.len() < KERNEL.len()) as u8
        )
        .into_bytes(),
    ];
    for (name, src) in &kernel {
        boot.push(name.clone().into_bytes());
        boot.push(src.clone().into_bytes());
    }
    for s in &sources[kernel.len()..] {
        boot.push(s.clone().into_bytes());
    }
    for t in &file_texts {
        boot.push(t.clone().into_bytes());
    }
    // texte de la recette : après les sources tardives (SysRtCli class >> noteRecipe:)
    if let Some(t) = &recipe_text {
        boot.push(t.clone().into_bytes());
    }
    let driver = ("(pilote)", "(st-cli-main!)\n");
    // mémoire Lisp (cellules) : `heap_max` (les deux blocs du tas Smalltalk, réservés à leur taille
    // maximale, en octets, tiennent dans `heap_max` cellules) plus une marge de 24 Mo (runtime, conteneurs, zone des caches en ligne
    // du JIT des méthodes ; 16 Mo ne suffisaient plus pour World fromTemplate: 8388608 sous
    // --heap 8388608 une fois le noyau grossi) ; allouée paresseusement
    let cells = (heap_max + (3 << 20)).max(1 << 23);
    let opts = CompileOptions {
        heap_cells: cells,
        // réserve de globales du runtime (code ajouté à l'exécution), comme la CLI st
        spare_globals: 1024,
    };
    let mut cache_notes = Vec::new();
    let compiled = compile_cached(&driver, &opts, image, &mut cache_notes)?;
    let mut vm = compiled.vm(1 << 16).map_err(|e| e.to_string())?;
    if no_jit {
        vm.set_jit(false);
    }
    vm.set_boot_items(boot);
    // objet du noyau compilé (étape 7 de #299), aussi pour un noyau --kernel (essais de bootstrap) :
    // les fichiers inchangés en viennent, ceux qui diffèrent sont recompilés par le chargeur Smalltalk
    // (depuis l'étape 10h-6, le runtime n'a plus de compilateur écrit en Lisp pour tout compiler)
    vm.set_kernel_object(vm::lang::bootobj::kernel_object());
    // image : seulement pour le noyau embarqué (un noyau --kernel sert aux essais de bootstrap)
    let image_path = if image && kernel_dir_given.is_none() {
        image_file(
            &compiled,
            &kernel,
            recipe_text.as_deref(),
            heap,
            heap_max,
            world_template,
            bootstrap_smalltalk,
            st_jit,
            warm && recipe_warm,
        )
    } else {
        None
    };
    if let Some((path, fingerprint)) = &image_path {
        vm.set_image(vm::vm::ImageConfig {
            path: path.clone(),
            fingerprint: *fingerprint,
            load: !rebuild_image,
            save: true,
        });
    }
    if warm_program.is_some() {
        vm.set_fs(Box::new(vm::fs::MemFs::new()));
    } else {
        vm.set_fs(Box::new(RealFs::default()));
    }
    vm.attach_signals();
    // research track #97 (opt-in): VM_TRACE_INPUTS=FILE writes the journal of the values that enter
    // the VM (`Vm::trace_inputs`); VM_VIRTUAL_CLOCK=1 runs it on the virtual clock of the harnesses
    if let Some(path) = std::env::var_os("VM_TRACE_INPUTS") {
        match fs::File::create(&path) {
            Ok(f) => {
                // one write per line: a killed session (desktop) keeps its journal
                let mut w = f;
                vm.trace_inputs(Box::new(move |line: &str| {
                    let _ = std::io::Write::write_all(&mut w, line.as_bytes());
                }))
            }
            Err(e) => eprintln!("st: {}: {e}", path.to_string_lossy()),
        }
    }
    if std::env::var("VM_VIRTUAL_CLOCK").is_ok_and(|v| v == "1") {
        vm.set_virtual_clock();
    }
    // VM_REPLAY_INPUTS=FILE feeds such a journal back in place of the host (`Vm::replay_inputs`)
    // VM_RESUME_SNAPSHOT=FILE (with it) starts from a snapshot written by VM_SNAPSHOT_AT=N
    // VM_SNAPSHOT_FILE=FILE, and replays the journal's events after its `snapshot` line
    let replay = std::env::var_os("VM_REPLAY_INPUTS");
    let resume = std::env::var_os("VM_RESUME_SNAPSHOT");
    if let Some(path) = &resume {
        let restored = fs::read(path)
            .map_err(|e| e.to_string())
            .and_then(|data| vm.restore_snapshot(&data));
        if let Err(e) = restored {
            return Err(format!("{}: {e}", path.to_string_lossy()));
        }
    }
    if let Some(path) = &replay {
        match fs::read_to_string(path) {
            Ok(text) => {
                let mut lines: Vec<&str> = text.lines().collect();
                if resume.is_some() {
                    let from = lines
                        .iter()
                        .position(|l| l.split(' ').nth(1) == Some("snapshot"))
                        .map_or(0, |i| i + 1);
                    lines.drain(..from);
                }
                vm.replay_inputs(lines.into_iter().filter_map(vm::vm::InputEvent::parse).collect())
            }
            Err(e) => eprintln!("st: {}: {e}", path.to_string_lossy()),
        }
    }
    let snapshot_at: Option<u64> = std::env::var("VM_SNAPSHOT_AT").ok().and_then(|v| v.parse().ok());
    if interactive {
        let io = StdIo::new(kitty);
        if !io.is_tty() {
            eprintln!("st: l'entrée standard n'est pas un terminal (mode brut ignoré)");
        }
        vm.set_io(Box::new(io));
    } else if chat_server {
        vm.set_io(Box::new(LineOut(Vec::new())));
    }
    // ST_FUNCTIONS=FICHIER : « début fin nom » de chaque fonction Lisp (indices d'instructions), pour
    // nommer les régions du JIT dans un profil perf (`r<racine>` de /tmp/perf-<pid>.map : bench/native.sh)
    if let Some(path) = std::env::var_os("ST_FUNCTIONS") {
        let text: String = compiled
            .debug
            .functions
            .iter()
            .map(|f| format!("{} {} {}\n", f.entry, f.end, f.name))
            .collect();
        if let Err(e) = fs::write(&path, text) {
            eprintln!("st: {}: {e}", path.to_string_lossy());
        }
    }
    let result = if let Some(path) = &callgrind {
        let start = compiled.symbols.iter().find(|s| s.0 == "profile-start!").map(|s| s.1);
        // sources des modules du runtime en Smalltalk système (fichiers boot/Module), à côté du profil
        let mut paths = std::collections::HashMap::new();
        for f in compiled.debug.files.iter().filter(|f| f.name.starts_with("boot/")) {
            let target = std::path::PathBuf::from(format!("{path}.sources/{}.st", f.name));
            if target.parent().is_some_and(|d| fs::create_dir_all(d).is_ok()) && fs::write(&target, &f.text).is_ok() {
                let shown = fs::canonicalize(&target).unwrap_or(target);
                paths.insert(f.name.clone(), shown.to_string_lossy().into_owned());
            }
        }
        let (r, text) = vm::profile::run_callgrind_with(&mut vm, &compiled.debug, start, "st", &paths);
        if let Err(e) = fs::write(path, text) {
            eprintln!("st: {path}: {e}");
        }
        r
    } else if profile {
        let window = profile_evals.then_some(("profile-run-enter!", "profile-run-leave!"));
        let (r, p) = vm::profile::run_profiled_window(&mut vm, &compiled.symbols, Some("profile-start!"), window);
        eprint!("{p}");
        r
    } else {
        // research track #97: run in slices up to the snapshot point, write it, then go on
        let mut early = None;
        if let (Some(n), Some(path)) = (snapshot_at, std::env::var_os("VM_SNAPSHOT_FILE")) {
            while vm.instructions() < n {
                match vm.run_slice(vm::executor::DEFAULT_SLICE) {
                    Ok(vm::vm::Status::Parked) => vm.wait_parked(vm.park_timeout()),
                    Ok(vm::vm::Status::Halted) => {
                        early = Some(Ok(()));
                        break;
                    }
                    Ok(_) => {}
                    Err(e) => {
                        early = Some(Err(e));
                        break;
                    }
                }
            }
            if early.is_none() {
                match vm.snapshot() {
                    Ok(data) => {
                        vm.mark_inputs("snapshot");
                        eprintln!("st: snapshot at {} instructions ({} bytes)", vm.instructions(), data.len());
                        if let Err(e) = fs::write(&path, data) {
                            eprintln!("st: {}: {e}", path.to_string_lossy());
                        }
                    }
                    Err(e) => eprintln!("st: snapshot: {e}"),
                }
            }
        }
        // exécuteur green du fil principal (une seule VM pour l'instant : comme `run`)
        early.unwrap_or_else(|| vm::executor::run_green(&mut [&mut vm], vm::executor::DEFAULT_SLICE).remove(0))
    };
    // code machine des régions compilées pendant ce lancement : gardé pour les suivants
    if let Some(note) = vm::vm::jit::native_cache_save() {
        cache_notes.push(note);
    }
    if std::env::var("ST_IMAGE_VERBOSE").is_ok_and(|v| v == "1") {
        for note in cache_notes.iter().chain(vm.image_notes()) {
            eprintln!("st: {note}");
        }
    }
    let mut out = std::io::stdout();
    let _ = out.write_all(&vm.text());
    let _ = out.flush();
    // pile Lisp du runtime (erreur de la VM : trap du runtime, dépassement…)
    let trace = if result.is_err() {
        compiled.detailed_backtrace(&vm)
    } else {
        Vec::new()
    };
    // VM_STATE_DIGEST=1: digest of the whole memory and registers at the end (it reads all of it)
    if std::env::var("VM_STATE_DIGEST").is_ok_and(|v| v == "1") {
        let t = std::time::Instant::now();
        let d = vm.state_digest();
        eprintln!(
            "st: state digest {d:016x} after {} instructions ({:?})",
            vm.instructions(),
            t.elapsed()
        );
    }
    // VM_STATE_CHUNKS=FILE: digest of each MB of memory, one per line, then sp (to find where two
    // final states differ)
    if let Some(path) = std::env::var_os("VM_STATE_CHUNKS") {
        let text: String = vm.memory_chunk_digests(1 << 20).iter().map(|d| format!("{d:016x}\n")).collect();
        if let Err(e) = fs::write(&path, text) {
            eprintln!("st: {}: {e}", path.to_string_lossy());
        }
    }
    if let Some(r) = vm.replay_report() {
        eprintln!("st: replay {r:?}");
    }
    let status = vm.exit_status();
    drop(vm);
    match result {
        Ok(_) => Ok(status.map_or(ExitCode::SUCCESS, ExitCode::from)),
        Err(e) => {
            eprintln!("runtime error: {e}");
            for (depth, frame) in trace.iter().take(40).enumerate() {
                eprintln!("  #{depth} {frame}");
            }
            Ok(ExitCode::from(2))
        }
    }
}

fn main() -> ExitCode {
    let code = match run() {
        Ok(c) => c,
        Err(m) => {
            eprintln!("{m}");
            ExitCode::from(1)
        }
    };
    // multicœur, étape 0 (#225) : compteurs du groupe de fils (bench/multicore.sh)
    if std::env::var("VM_POOL_STATS").is_ok_and(|v| v == "1") {
        let st = vm::vm::pool::stats();
        let (locks, wait_ns, slices, wakeups) = vm::vm::pool::counters();
        eprintln!(
            "groupe de fils : {} fils, {} tranches, {} réveils, {} prises du verrou, {} µs à l'attendre",
            st.threads,
            slices,
            wakeups,
            locks,
            wait_ns / 1000
        );
    }
    code
}
