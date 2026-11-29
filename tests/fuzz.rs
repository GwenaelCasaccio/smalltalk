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

const DBCODEC: Target = Target {
    name: "dbcodec",
    // décodage d'un enregistrement de la base objet : primitives 219-222 face au code Smalltalk de
    // référence (slowOnly:) — même objet (même réécriture), mêmes oids référencés, ou une DbError
    // des deux côtés (même message) ; aucune autre erreur
    driver: r#"
Object subclass: FzMix [
  | a b c cache |
  FzMix class >> dbTransientFieldNames [ ^#('cache') ]
  a: x b: y c: z [ a := x. b := y. c := z ]
]
Eval [
  | schema fast slow objs oids refs res samples dict n one fail fresh |
  schema := DbSchema new.
  fast := DbCodec on: schema.
  slow := (DbCodec on: schema) slowOnly: true; yourself.
  objs := OrderedCollection new. oids := IdentityDictionary new.
  refs := [:o | oids at: o ifAbsent: [objs add: o. oids at: o put: objs size]].
  res := [:oid | (oid isInteger and: [oid between: 1 and: objs size]) ifTrue: [objs at: oid] ifFalse: [nil]].
  dict := Dictionary new. dict at: #k put: 1; at: 'clé' put: #v; at: 3 put: nil.
  n := FzMix new a: nil b: nil c: nil. n a: n b: n c: n.
  samples := {{nil. true. false. 0. 239. 240. -1. SmallInteger maxVal. SmallInteger minVal. $a. $€. #sym. #+. FzMix. FzMix class. 'chaîne'. #[1 2 3]. 1.5. 100 factorial. 7 / 3}.
    FzMix new a: 1 b: 'x' c: #y. 'texte'. #[0 255 7]. dict. (OrderedCollection new add: 1; add: 'deux'; yourself). (1 to: 40) asArray. n}.
  Fuzz seeds: (samples collect: [:o | slow encode: o refs: refs]).
  fail := Object new.
  "table de numéros neuve : les objets déjà numérotés gardent le leur, les autres sont numérotés dans
   l'ordre où l'écriture les rencontre"
  fresh := [| d k | d := IdentityDictionary new. k := objs size.
    objs doWithIndex: [:o :i | d at: o put: i].
    [:o | d at: o ifAbsent: [k := k + 1. d at: o put: k]]].
  one := [:codec :in | [codec decode: in resolve: res] on: DbError do: [:e | {fail. e messageText}]].
  Fuzz run: [:in | | d1 d2 f1 f2 e1 e2 |
    d1 := one value: fast value: in.
    d2 := one value: slow value: in.
    f1 := d1 class == Array and: [d1 size = 2 and: [d1 first == fail]].
    f2 := d2 class == Array and: [d2 size = 2 and: [d2 first == fail]].
    (f1 or: [f2])
      ifTrue: [(f1 and: [f2])
        ifTrue: [(d1 at: 2) = (d2 at: 2) ifTrue: [nil] ifFalse: ['erreurs différentes : ' , (d1 at: 2) , ' / ' , (d2 at: 2)]]
        ifFalse: [f1 ifTrue: ['la primitive refuse, le code Smalltalk décode : ' , (d1 at: 2)] ifFalse: ['le code Smalltalk refuse, la primitive décode : ' , (d2 at: 2)]]]
      ifFalse: [
        "réécrits avec la même table de numéros neuve (indépendante des entrées précédentes)"
        e1 := slow encode: d1 refs: fresh value.
        e2 := slow encode: d2 refs: fresh value.
        e1 = e2
          ifFalse: [| diff |
            diff := 'objets différents'.
            d1 class == d2 class ifFalse: [diff := diff , ' : classes ' , d1 class name , ' / ' , d2 class name].
            (d1 class == d2 class and: [d1 basicSize = d2 basicSize]) ifTrue: [
              (1 to: d1 class allInstVarNames size) do: [:k | (diff size < 30 and: [((d1 instVarAt: k) = (d2 instVarAt: k)) not]) ifTrue: [
                diff := diff , ' : champ ' , k printString , ' ' , (ToolEval print: (d1 instVarAt: k) max: 60) , ' / ' , (ToolEval print: (d2 instVarAt: k) max: 60)]].
              (1 to: d1 basicSize) do: [:k | (diff size < 30 and: [((d1 basicAt: k) = (d2 basicAt: k)) not]) ifTrue: [
                diff := diff , ' : case ' , k printString , ' ' , (ToolEval print: (d1 basicAt: k) max: 60) , ' / ' , (ToolEval print: (d2 basicAt: k) max: 60)]]].
            diff]
          ifTrue: [(fast refsIn: in) asArray = (slow refsIn: in) asArray
            ifTrue: [nil]
            ifFalse: ['références différentes']]]]
]
"#,
    lisp: &["db-"],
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
        &[16],
        &[255],
        &[0x80, 0x80, 0x80, 0x80],
        &[0xff; 9],
    ],
    max_len: 512,
    budget: 50_000_000,
};

const DBLOG: Target = Target {
    name: "dblog",
    // journal de la base objet (segment log-000001, sur MemFs) : la reprise et la relecture des
    // trames, puis l'ouverture de la base, ne rendent que des données validées ou une DbError
    driver: r#"
Eval [
  | seed log mk db |
  mk := [:tag | | fr |
    fr := DbFrame new.
    fr infos: {DbClassInfo id: 1 className: 'Foo' fieldNames: #('a' 'b') format: 0}.
    fr addOid: 1 prev: 0 bytes: 'premier ' , tag.
    fr addOid: 2 prev: 0 bytes: 'second ' , tag.
    fr meta: 'meta ' , tag.
    fr].
  log := DbLog open: '/seed1'.
  log append: (mk value: 'A'); append: (mk value: 'B').
  db := ObjectDB openUnshared: '/seed2'.
  db transaction: [db at: #a put: 3. db at: #b put: (OrderedCollection new add: 'x'; add: #y; yourself)].
  db transaction: [db at: #a put: 4].
  db close.
  Fuzz seeds: {Fs read: '/seed1/log-000001'. Fs read: '/seed2/log-000001'. 'ODBLOG1' , (String with: Character lf)}.
  Fuzz run: [:in |
    (Fs exists: '/fz') ifTrue: [rm forever: '/fz'].
    Fs mkdir: '/fz'.
    Fs write: '/fz/log-000001' with: in.
    [| l r |
     l := DbLog open: '/fz'.
     l framesDo: [:f | f records do: [:x | l bytesOf: x]].
     r := ObjectDB read: '/fz'.
     [r root] on: DbError do: [:e | nil].
     r close] on: DbError do: [:e | nil].
    nil]
]
"#,
    lisp: &["db-"],
    dictionary: &[
        b"ODBLOG1\n",
        b"ODBC",
        &[0, 0, 0, 0],
        &[0xff, 0xff, 0xff, 0xff],
        &[0, 0, 0, 32],
        &[1],
        &[0x80, 0x80, 0x80],
    ],
    max_len: 2048,
    budget: 200_000_000,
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

/// Nature d'un constat : son genre et le début de son message, sans les données (avant le premier
/// « : » qui suit le début, une ligne au plus) ; deux constats de même nature sont un même défaut.
fn key(kind: &str, message: &str) -> String {
    let line = message.lines().next().unwrap_or("");
    let head = match line.char_indices().skip(8).find(|&(i, _)| line[i..].starts_with(" : ")) {
        Some((i, _)) => &line[..i],
        None => line,
    };
    format!("{kind} {}", head.chars().take(60).collect::<String>())
}

/// Minimisation pas à pas, dans une seule VM (refaite seulement après une chute) : retraits de blocs
/// de plus en plus petits, puis octets mis à 0 ; un candidat est retenu s'il garde la même nature
/// de constat ; au plus `budget` candidats.
struct Minimizer {
    target: String,
    cur: Vec<u8>,
    chunk: usize,
    zeroing: bool,
    pos: usize,
    cand: Vec<u8>,
    budget: usize,
    finished: bool,
}

impl Minimizer {
    fn new(f: &Finding) -> Minimizer {
        let chunk = f.input.len().max(1).next_power_of_two() / 2;
        Minimizer {
            target: key(&f.kind, &f.message),
            cur: f.input.clone(),
            chunk: chunk.max(1),
            zeroing: false,
            pos: 0,
            cand: Vec::new(),
            budget: 3000,
            finished: false,
        }
    }
    /// candidat suivant à partir de cur (pos, chunk), ou None
    fn propose(&mut self) -> Option<Vec<u8>> {
        loop {
            if self.finished || self.budget == 0 {
                return None;
            }
            if !self.zeroing {
                if self.pos >= self.cur.len() {
                    if self.chunk <= 1 {
                        self.zeroing = true;
                    } else {
                        self.chunk /= 2;
                    }
                    self.pos = 0;
                    continue;
                }
                let mut c = self.cur[..self.pos].to_vec();
                c.extend_from_slice(&self.cur[(self.pos + self.chunk).min(self.cur.len())..]);
                self.cand = c;
            } else {
                while self.pos < self.cur.len() && self.cur[self.pos] == 0 {
                    self.pos += 1;
                }
                if self.pos >= self.cur.len() {
                    self.finished = true;
                    return None;
                }
                let mut c = self.cur.clone();
                c[self.pos] = 0;
                self.cand = c;
            }
            self.budget -= 1;
            return Some(self.cand.clone());
        }
    }
    fn result(&mut self, r: Option<(String, String)>) {
        let kept = matches!(&r, Some((k, m)) if key(k, m) == self.target);
        if kept {
            // retenu : on repart du même endroit sur l'entrée raccourcie (ou mise à 0)
            self.cur = std::mem::take(&mut self.cand);
            if self.zeroing {
                self.pos += 1;
            }
        } else {
            self.pos += if self.zeroing { 1 } else { self.chunk };
        }
    }
}

impl Feed for Minimizer {
    fn seed(&mut self, _s: &[u8]) {}
    fn first(&mut self) -> Option<Vec<u8>> {
        self.propose()
    }
    fn done(&mut self, verdict: &[u8], _map: &[u8]) -> Option<Vec<u8>> {
        let r = if verdict.is_empty() {
            None
        } else {
            Some(("oracle".to_string(), String::from_utf8_lossy(verdict).into_owned()))
        };
        self.result(r);
        self.propose()
    }
    fn crash(&mut self, kind: &str, message: &str) {
        self.result(Some((kind.to_string(), message.to_string())));
    }
}

fn minimize(t: &Target, f: &Finding) -> Vec<u8> {
    drive(t, Minimizer::new(f)).cur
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
        if !seen.insert(key(&f.kind, &f.message)) {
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
        "dbcodec" => &DBCODEC,
        "dblog" => &DBLOG,
        _ => panic!("cible inconnue : {n} (wire dbcodec dblog)"),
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

#[test]
fn dbcodec_smoke() {
    let (e, found) = campaign(&DBCODEC, 1, 1000, 600);
    let r = report(&DBCODEC, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn dblog_smoke() {
    let (e, found) = campaign(&DBLOG, 1, 300, 600);
    let r = report(&DBLOG, &e, &found);
    eprintln!("{r}");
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

/// Longue campagne (`FUZZ_TARGET=wire FUZZ_SECS=300`, `./fuzz/run.sh`) ; ou rejeu d'une entrée
/// (`FUZZ_REPLAY` = octets en hexadécimal, ou chemin d'un `.bin`).
#[test]
fn campaign_from_env() {
    let Ok(name) = std::env::var("FUZZ_TARGET") else { return };
    let t = target_named(&name);
    if let Ok(r) = std::env::var("FUZZ_REPLAY") {
        let input = std::fs::read(&r).unwrap_or_else(|_| {
            (0..r.len() / 2)
                .map(|i| u8::from_str_radix(&r[2 * i..2 * i + 2], 16).unwrap())
                .collect()
        });
        println!("{:?} → {:?}", input, replay(t, vec![input.clone()]));
        return;
    }
    let secs = std::env::var("FUZZ_SECS").ok().and_then(|s| s.parse().ok()).unwrap_or(60);
    let seed = std::env::var("FUZZ_SEED").ok().and_then(|s| s.parse().ok()).unwrap_or(1);
    let execs = std::env::var("FUZZ_EXECS").ok().and_then(|s| s.parse().ok()).unwrap_or(u64::MAX);
    let (e, found) = campaign(t, seed, execs, secs);
    let r = report(t, &e, &found);
    println!("{r}constats dans {}", out_dir(t).display());
    assert!(found.is_empty(), "{r}");
}
