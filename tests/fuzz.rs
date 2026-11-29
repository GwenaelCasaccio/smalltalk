//! Notre fuzzer (plan du fuzz, partie A ; moteur : `src/fuzz.rs`, feature `fuzz`) sur les formats
//! lus par du code exécuté dans la VM. La VM repart de l'image du noyau, JIT coupé, et une cible
//! Smalltalk (`Fuzz run: [:in | …]`, `st/kernel/99-zfuzz.st`) reçoit chaque entrée par l'op
//! `FUZZ_NEXT` ; la couverture est celle des fonctions Lisp de la cible (plages d'`ip`, d'après les
//! métadonnées) et des bytecodes Smalltalk exécutés (`st/59-fuzz.lisp`).
//!
//! Constats : texte rendu par la cible (oracle), Error non rattrapée, erreur fatale de la VM (trap),
//! panique Rust, boucle sans fin (budget d'instructions par entrée) ; chacun est minimisé et écrit
//! dans `target/…/fuzz/<cible>/`. Les tests `*_smoke` font une courte campagne déterministe (CI) ;
//! `campaign` fait une longue campagne si `FUZZ_TARGET` est posé (`./fuzz/run.sh cible secondes`) :
//! `FUZZ_SECS` (60), `FUZZ_SEED` (1), `FUZZ_EXECS` (sans limite).
mod common;

use std::collections::HashSet;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use common::{Step, st_image};
use vm::fuzz::{Config, Coverage, Engine, Event, Finding};
use vm::vm::Status;

/// Une cible : le texte Smalltalk chargé (définit les entrées de départ par `Fuzz seeds:` et lance
/// `Fuzz run:`), les préfixes des fonctions Lisp dont la couverture compte, le dictionnaire.
struct Target {
    name: &'static str,
    driver: &'static str,
    lisp: &'static [&'static str],
    dictionary: &'static [&'static [u8]],
    max_len: usize,
    /// budget d'instructions de la VM par entrée (au-delà : boucle sans fin)
    budget: u64,
}

const WIRE: Target = Target {
    name: "wire",
    // prim 285 (wd-scan, wd-build) face au code Smalltalk de référence (WireReader) : même valeur
    // (comparée par son écriture) ou même erreur ; une valeur rendue se réécrit à l'identique par
    // la prim 284 et par le code Smalltalk, et se relit en elle-même
    driver: r#"
Eval [
  | fail one |
  fail := Object new.
  one := [:blk | [blk value] on: WireError do: [:e | {fail. e messageText}]].
  Fuzz seeds: ({nil. true. false. 0. -1. 42. SmallInteger maxVal. SmallInteger minVal. 'abc'. ''. #sym. $a. $€.
    #(1 2 3). {#(1 #(2 #(3))). 'x'. #y}. #[1 2 255]. 1.5. -0.0. 1.0e300. 100 factorial. 100 factorial negated. 7 / 3.
    (1 to: 50) asArray. ((String new: 300) atAllPut: $z; yourself)} , {#(1 2). 'é'}
    collect: [:v | Wire slowEncode: v]).
  Fuzz run: [:in | | a b ea |
    a := one value: [Wire decode: in].
    b := one value: [Wire slowDecode: in].
    ((a isArray and: [a notEmpty and: [a first == fail]]) or: [(b isArray and: [b notEmpty and: [b first == fail]])])
      ifTrue: [
        ((a isArray and: [a notEmpty and: [a first == fail]]) and: [b isArray and: [b notEmpty and: [b first == fail]]])
          ifTrue: [(a at: 2) = (b at: 2) ifTrue: [nil] ifFalse: ['erreurs différentes : ' , (a at: 2) printString , ' / ' , (b at: 2) printString]]
          ifFalse: ['l''un décode, l''autre refuse : prim ' , (one value: [Wire slowEncode: a]) printString , ' / Smalltalk ' , (one value: [Wire slowEncode: b]) printString]]
      ifFalse: [
        ea := Wire slowEncode: a.
        ea = (Wire slowEncode: b)
          ifFalse: ['valeurs différentes : ' , ea printString , ' / ' , (Wire slowEncode: b) printString]
          ifTrue: [
            (Wire encode: a) = ea
              ifFalse: ['prim 284 : autre écriture : ' , (Wire encode: a) printString , ' / ' , ea printString]
              ifTrue: [(Wire slowEncode: (Wire decode: ea)) = ea
                ifFalse: ['la réécriture ne se relit pas à l''identique : ' , ea printString]
                ifTrue: [nil]]]]]
]
"#,
    lisp: &["wd-", "vmw-wire"],
    dictionary: &[
        &[0],
        &[1],
        &[2],
        &[3],
        &[4],
        &[5],
        &[6],
        &[7],
        &[8],
        &[9],
        &[10],
        &[11],
        &[0x80, 0x80, 0x80],
        &[0xff; 9],
    ],
    max_len: 512,
    budget: 50_000_000,
};

fn image() -> &'static common::StImage {
    st_image(1 << 25, || Some(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home"))))
}

/// Plages d'`ip` des fonctions Lisp dont le nom commence par un des préfixes.
fn lisp_ranges(prefixes: &[&str]) -> Vec<(u64, u64)> {
    image()
        .compiled
        .debug
        .functions
        .iter()
        .filter(|f| prefixes.iter().any(|p| f.name.starts_with(p)))
        .map(|f| (f.entry, f.end))
        .collect()
}

/// Ce qui nourrit la VM : une campagne (moteur) ou une liste d'entrées (minimisation, rejeu).
trait Feed: Send {
    /// une entrée de départ fournie par la cible
    fn seed(&mut self, s: &[u8]);
    /// l'entrée en cours est finie (constat, couverture) ; rend la suivante, ou None (fin)
    fn done(&mut self, verdict: &[u8], map: &[u8]) -> Option<Vec<u8>>;
    /// première entrée (pas de résultat à noter)
    fn first(&mut self) -> Option<Vec<u8>>;
    /// l'entrée en cours a fait tomber la VM (ou bouclé)
    fn crash(&mut self, kind: &str, message: &str);
}

struct Shared<F> {
    feed: F,
    current: Option<Vec<u8>>,
}

/// Fait tourner des VM jusqu'à ce que `feed` n'ait plus d'entrées ; une VM tombée est refaite.
fn drive<F: Feed + 'static>(t: &Target, feed: F) -> F {
    let shared = Arc::new(Mutex::new(Shared { feed, current: None }));
    let ranges = lisp_ranges(t.lisp);
    loop {
        let mut vm = image().vm(&[Step::Load(t.driver.to_string())]);
        vm.set_fs(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home")));
        vm.set_virtual_clock();
        vm.set_jit(false);
        let sh = shared.clone();
        let mut started = false;
        vm.set_fuzz(
            Coverage::new(ranges.clone()),
            Box::new(move |ev| {
                let mut s = sh.lock().unwrap();
                match ev {
                    Event::Seed(d) => {
                        s.feed.seed(d);
                        None
                    }
                    Event::Done { verdict, map } => {
                        let next = if started {
                            s.feed.done(verdict, map)
                        } else {
                            started = true;
                            s.feed.first()
                        };
                        s.current = next.clone();
                        next
                    }
                }
            }),
        );
        let crashed = loop {
            match catch_unwind(AssertUnwindSafe(|| vm.run_slice(1_000_000))) {
                Ok(Ok(Status::Halted)) => break None,
                Ok(Ok(_)) => {
                    if vm.fuzz_instructions() > t.budget {
                        break Some(("boucle", format!("plus de {} instructions", t.budget)));
                    }
                }
                Ok(Err(e)) => {
                    let text = String::from_utf8_lossy(&vm.text()).into_owned();
                    let tail: String = text
                        .lines()
                        .rev()
                        .take(12)
                        .collect::<Vec<_>>()
                        .into_iter()
                        .rev()
                        .collect::<Vec<_>>()
                        .join("\n");
                    break Some(("vm", format!("{e}\n{tail}")));
                }
                Err(p) => {
                    let msg = p
                        .downcast_ref::<String>()
                        .cloned()
                        .or_else(|| p.downcast_ref::<&str>().map(|s| s.to_string()))
                        .unwrap_or_default();
                    break Some(("panique", msg));
                }
            }
        };
        let mut s = shared.lock().unwrap();
        match crashed {
            None => break,
            Some((kind, msg)) => {
                if s.current.is_none() {
                    panic!("{}: la cible tombe avant la première entrée : {msg}", t.name);
                }
                s.feed.crash(kind, &msg);
                s.current = None;
            }
        }
    }
    let Ok(m) = Arc::try_unwrap(shared) else {
        panic!("VM encore vivante")
    };
    m.into_inner().unwrap().feed
}

/// Campagne : moteur, arrêt après `execs` exécutions ou `until`.
struct Campaign {
    engine: Engine,
    current: Vec<u8>,
    execs: u64,
    until: Instant,
}

impl Feed for Campaign {
    fn seed(&mut self, s: &[u8]) {
        self.engine.add_seed(s);
    }
    fn first(&mut self) -> Option<Vec<u8>> {
        self.pick()
    }
    fn done(&mut self, verdict: &[u8], map: &[u8]) -> Option<Vec<u8>> {
        let cur = std::mem::take(&mut self.current);
        if !verdict.is_empty() {
            self.engine.note("oracle", &String::from_utf8_lossy(verdict), &cur);
        }
        self.engine.observe(&cur, map);
        self.pick()
    }
    fn crash(&mut self, kind: &str, message: &str) {
        let cur = std::mem::take(&mut self.current);
        self.engine.note(kind, message, &cur);
        self.engine.execs += 1;
    }
}

impl Campaign {
    fn pick(&mut self) -> Option<Vec<u8>> {
        if self.engine.execs >= self.execs || Instant::now() >= self.until {
            return None;
        }
        self.current = self.engine.next_input();
        Some(self.current.clone())
    }
}

/// Rejeu d'une liste d'entrées : constat de chacune (vide = rien).
struct Batch {
    inputs: Vec<Vec<u8>>,
    next: usize,
    results: Vec<Option<(String, String)>>,
}

impl Feed for Batch {
    fn seed(&mut self, _s: &[u8]) {}
    fn first(&mut self) -> Option<Vec<u8>> {
        self.give()
    }
    fn done(&mut self, verdict: &[u8], _map: &[u8]) -> Option<Vec<u8>> {
        self.results.push(if verdict.is_empty() {
            None
        } else {
            Some(("oracle".into(), String::from_utf8_lossy(verdict).into_owned()))
        });
        self.give()
    }
    fn crash(&mut self, kind: &str, message: &str) {
        self.results.push(Some((kind.into(), message.into())));
    }
}

impl Batch {
    fn give(&mut self) -> Option<Vec<u8>> {
        let d = self.inputs.get(self.next).cloned();
        self.next += 1;
        d
    }
}

/// Constat de chaque entrée (rejeu).
fn replay(t: &Target, inputs: Vec<Vec<u8>>) -> Vec<Option<(String, String)>> {
    let n = inputs.len();
    let mut r = drive(
        t,
        Batch {
            inputs,
            next: 0,
            results: Vec::new(),
        },
    )
    .results;
    r.resize(n, None);
    r
}

/// Même genre de constat (et même début de message : un autre défaut ne compte pas).
fn same(f: &Finding, r: &Option<(String, String)>) -> bool {
    let key = |m: &str| m.chars().take(24).collect::<String>();
    matches!(r, Some((k, m)) if *k == f.kind && key(m) == key(&f.message))
}

/// Minimisation par lots : à chaque tour, tous les retraits d'un bloc de la taille courante sont
/// rejoués ; le premier qui garde le constat est retenu ; puis les octets sont mis à 0.
fn minimize(t: &Target, f: &Finding) -> Vec<u8> {
    let mut cur = f.input.clone();
    let mut chunk = cur.len().max(1).next_power_of_two() / 2;
    let mut rounds = 0;
    while chunk >= 1 && rounds < 40 {
        rounds += 1;
        let cands: Vec<Vec<u8>> = (0..cur.len())
            .step_by(chunk)
            .map(|i| {
                let mut c = cur[..i].to_vec();
                c.extend_from_slice(&cur[(i + chunk).min(cur.len())..]);
                c
            })
            .collect();
        if cands.is_empty() {
            break;
        }
        let res = replay(t, cands.clone());
        match cands.into_iter().zip(res).find(|(_, r)| same(f, r)) {
            Some((c, _)) => cur = c,
            None => chunk /= 2,
        }
    }
    // octets mis à 0, un à la fois (chaque tour repart de l'entrée retenue)
    for _ in 0..16 {
        let cands: Vec<Vec<u8>> = (0..cur.len())
            .filter(|&i| cur[i] != 0)
            .map(|i| {
                let mut c = cur.clone();
                c[i] = 0;
                c
            })
            .collect();
        if cands.is_empty() {
            break;
        }
        let res = replay(t, cands.clone());
        match cands.into_iter().zip(res).find(|(_, r)| same(f, r)) {
            Some((c, _)) => cur = c,
            None => break,
        }
    }
    cur
}

fn out_dir(t: &Target) -> PathBuf {
    let d = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join("fuzz").join(t.name);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// Campagne ; constats dédoublonnés par message, minimisés, écrits.
fn campaign(t: &Target, seed: u64, execs: u64, secs: u64) -> (Engine, Vec<(Finding, Vec<u8>)>) {
    let cfg = Config {
        seed,
        max_len: t.max_len,
        dictionary: t.dictionary.iter().map(|w| w.to_vec()).collect(),
    };
    let feed = Campaign {
        engine: Engine::new(cfg, Vec::new()),
        current: Vec::new(),
        execs,
        until: Instant::now() + Duration::from_secs(secs),
    };
    let engine = drive(t, feed).engine;
    let dir = out_dir(t);
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for f in &engine.findings {
        let key = format!("{} {}", f.kind, f.message.chars().take(24).collect::<String>());
        if !seen.insert(key) {
            continue;
        }
        let small = minimize(t, f);
        let k = out.len();
        std::fs::write(dir.join(format!("constat-{k}.bin")), &small).unwrap();
        std::fs::write(
            dir.join(format!("constat-{k}.txt")),
            format!("{}\n{}\n{:?}\n", f.kind, f.message, small),
        )
        .unwrap();
        out.push((f.clone(), small));
    }
    (engine, out)
}

fn report(t: &Target, e: &Engine, found: &[(Finding, Vec<u8>)]) -> String {
    let mut s = format!(
        "{} : {} exécutions, {} transitions, {} entrées dans la file, {} constat(s)\n",
        t.name,
        e.execs,
        e.coverage(),
        e.corpus.len(),
        found.len()
    );
    for (f, small) in found {
        s.push_str(&format!(
            "  [{}] {}\n    entrée minimisée : {:?}\n",
            f.kind,
            f.message.lines().next().unwrap_or(""),
            small
        ));
    }
    s
}

fn target_named(n: &str) -> &'static Target {
    match n {
        "wire" => &WIRE,
        _ => panic!("cible inconnue : {n} (wire)"),
    }
}

/// Courte campagne déterministe : aucun constat attendu.
#[test]
fn wire_smoke() {
    let (e, found) = campaign(&WIRE, 1, 1500, 600);
    let r = report(&WIRE, &e, &found);
    eprintln!("{r}");
    assert!(e.corpus.len() > 10, "{r}");
    assert!(found.is_empty(), "{r}");
}

/// Le moteur voit bien un constat : une cible qui refuse une entrée précise.
#[test]
fn a_planted_bug_is_found_and_minimized() {
    let t = Target {
        name: "planted",
        driver: r#"Eval [ Fuzz seeds: #('hello' 'world'). Fuzz run: [:in | (in indexOfSubstring: 'ld') > 0 ifTrue: ['trouvé'] ifFalse: [nil]] ]"#,
        lisp: &[],
        dictionary: &[],
        max_len: 64,
        budget: 50_000_000,
    };
    let (e, found) = campaign(&t, 3, 300, 600);
    assert!(!found.is_empty(), "{}", report(&t, &e, &found));
    assert_eq!(found[0].1, b"ld".to_vec(), "{}", report(&t, &e, &found));
}

/// Longue campagne (`FUZZ_TARGET=wire FUZZ_SECS=300`, `./fuzz/run.sh`).
#[test]
fn campaign_from_env() {
    let Ok(name) = std::env::var("FUZZ_TARGET") else { return };
    let t = target_named(&name);
    let secs = std::env::var("FUZZ_SECS").ok().and_then(|s| s.parse().ok()).unwrap_or(60);
    let seed = std::env::var("FUZZ_SEED").ok().and_then(|s| s.parse().ok()).unwrap_or(1);
    let execs = std::env::var("FUZZ_EXECS").ok().and_then(|s| s.parse().ok()).unwrap_or(u64::MAX);
    let (e, found) = campaign(t, seed, execs, secs);
    let r = report(t, &e, &found);
    println!("{r}constats dans {}", out_dir(t).display());
    assert!(found.is_empty(), "{r}");
}
