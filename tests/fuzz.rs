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

const DBINDEX: Target = Target {
    name: "dbindex",
    // index des versions sur disque de la base objet (point de reprise ODBIDX2 et pages, sur
    // MemFs) : le corps du point de reprise vient de l'entrée (sa somme est recalculée, pour que le
    // fuzzer atteigne l'analyse) ; l'ouverture, la lecture des versions et le parcours des pages ne
    // rendent que des données validées ou une DbError
    driver: r#"
Eval [
  | db seed |
  ObjectDB checkpointEvery: nil.
  db := ObjectDB openUnshared: '/seed'.
  db transaction: [1 to: 40 do: [:i | db at: i put: (Array with: i with: 'x')]].
  db transaction: [db at: 7 put: 'sept'].
  db checkpoint.
  db close.
  seed := Fs read: '/seed/' , db checkpointNames first.
  Fuzz seeds: {seed copyFrom: 1 to: seed size - 32. 'ODBIDX2' , (String with: Character lf). 'ODBIDX1' , (String with: Character lf)}.
  Fuzz run: [:in |
    (Fs exists: '/fz') ifTrue: [rm forever: '/fz'].
    Fs mkdir: '/fz'.
    Fs write: '/fz/log-000001' with: (Fs read: '/seed/log-000001').
    Fs write: '/fz/pages-000001' with: (Fs read: '/seed/pages-000001').
    Fs write: '/fz/index-0000000002' with: in , (DbLog sha256: in).
    [| r |
     r := ObjectDB read: '/fz'.
     [r root. r latestRecordsDo: [:o :x | r bytesOf: x]. r pageStore verify. (r at: 7) size] on: DbError do: [:e | nil].
     r close] on: DbError do: [:e | nil].
    nil]
]
"#,
    lisp: &["db-"],
    dictionary: &[
        b"ODBIDX2\n",
        b"ODBIDX1\n",
        &[0],
        &[1],
        &[2],
        &[7],
        &[8],
        &[0x80, 0x80, 0x80],
        &[0xff; 9],
    ],
    max_len: 1024,
    // une entrée coûte déjà ≈ 137 millions d'instructions (pilote : fichiers recopiés, somme, ouverture
    // et parcours de la base), une étape du GC de l'ancien tas tombée pendant elle en ajoute : à 200
    // millions, la campagne courte signalait une « boucle » que l'entrée seule ne refait pas
    budget: 400_000_000,
};

const PARSER: Target = Target {
    name: "parser",
    // parser Smalltalk (StParser) : un arbre ou une StParseError, jamais une autre erreur, pour un
    // programme, une méthode et un do-it (le parser du runtime n'est plus l'oracle : épique #299,
    // étape 7f ; les deux s'accordaient)
    driver: r#"
Eval [
  | nl |
  nl := String with: (Character value: 10).
  Fuzz seeds: {'x := 3 + 4. y foo; bar: 1; + 2'. 'a := b := c foo'. '^ 3 + 4'.
    'Object subclass: Foo [ | a b | foo [ ^a ] + x [ ^x ] Foo class >> new [ ^super new ] X := 3. <comment: ''x''> ]'.
    'Eval [ | t | t := #(1 -1 a: b:c: true #(x) #[1 2] - -2 foo:bar: baz). ^t ]'.
    'x ==> foo: 1 ==> bar; baz'. 'Foo extend [ bar: x baz: y [ <primitive: 12> | q | ^{x. y} ] ]'.
    'a := [:x :y | | z | z := x. y]. [] value. [:x | ] value: 1'.
    'Object subclass: Bar [', nl, '    foo [', nl, '        ^1', nl, '    ]', nl, ']'.
    'foo: a bar: b', nl, '    "commentaire"', nl, '    | t |', nl, '    t := a.', nl, '    ^t'.
    '#(1.5 -2.25e3 16rFF 2r101 $a #sym #+ ''s'' #(()) {}) printNl'. '[:x | ^x] value: 3'. 'x := 1e30 + 100 factorial'.
    '1 + '. '[:x x]'. '#(1 2'. '''abc'. 'Object subclass: #Foo [ ]'}.
  Fuzz run: [:in |
    #(0 1 2) do: [:k | StParser dump: in kind: k flags: 3].
    nil]
]
"#,
    lisp: &[],
    dictionary: &[
        b":=",
        b"^",
        b"[",
        b"]",
        b"(",
        b")",
        b"{",
        b"}",
        b"#(",
        b"#[",
        b"$",
        b"'",
        b"\"",
        b" subclass: ",
        b" extend [",
        b" class >> ",
        b"Eval [",
        b"<primitive: 1>",
        b"==>",
        b";",
        b".",
        b"|",
        b":x ",
        b"16r",
        b"e-",
        b"\n",
        b"!",
    ],
    max_len: 1024,
    budget: 400_000_000,
};

const COMPILER: Target = Target {
    name: "compiler",
    // compilation d'une méthode par StCompiler, dans une sous-classe à variables d'instance et de
    // classe : une CompiledMethod que le vérificateur du runtime accepte, ou une erreur de
    // compilation (le compilateur du runtime n'est plus l'oracle : épique #299, étape 7f)
    driver: r#"
Object subclass: FzCell [
  | a b |
  a [ ^a ]
  a: x [ a := x ]
]
FzCell subclass: FzSub [
  | c |
  X := 10.
]
Object subclass: FzCheck [
  FzCheck class >> check: src in: c [
    | s why |
    s := StCompiler compile: src in: c install: false.
    s isCompileError ifTrue: [^nil].
    why := s primVerifyIn: c.
    ^why isNil ifTrue: [nil] ifFalse: ['méthode refusée par le vérificateur : ' , why]
  ]
]
Eval [
  | nl |
  nl := String with: (Character value: 10).
  Fuzz seeds: {'foo [ ^self ]'. 'foo: x [ a := x ]'. 'foo: x bar: y [ | t u | t := x + y * 2. u := t - 1. ^{t. u. x == y. x ~= y} ]'.
    'foo [ ^#(1 -2 $a #b c: #(d) #[1 2] nil true ''s'') , #(1) ]'. 'foo [ ^X + c + b ]'.
    'foo [ ^[:x | x > 1 ifTrue: [x] ifFalse: [nil]] value: a ]'. 'foo [ 1 to: 10 do: [:i | a := i]. ^a ]'.
    'foo [ ^a isNil and: [b notNil or: [c == 3]] ]'. 'foo [ [a < 3] whileTrue: [a := a + 1]. ^a ]'.
    'foo: x [ <primitive: 60> ^super foo: x ]'. 'foo [ ^thisContext ]'. 'foo [ ^[:x | ^x] value: 3 ]'.
    'foo', nl, '    | t |', nl, '    t := 1.5e3.', nl, '    ^t'. 'foo [ ^a ifNil: [1] ifNotNil: [:v | v] ]'.
    'foo [ zork := 3 ]'. 'foo [ ^1 + ]'. 'foo: x [ x := 3 ]'}.
  Fuzz run: [:in | FzCheck check: in in: FzSub]
]
"#,
    lisp: &["method-verify", "vf-"],
    dictionary: &[
        b":=",
        b"^",
        b"[",
        b"]",
        b"(",
        b")",
        b"{",
        b"}",
        b"#(",
        b"$",
        b"'",
        b" ifTrue: ",
        b" ifFalse: ",
        b" whileTrue: ",
        b" and: ",
        b" or: ",
        b" to: ",
        b" do: ",
        b" ifNil: ",
        b"super ",
        b"thisContext",
        b"<primitive: 1>",
        b"| t |",
        b":x ",
        b"X",
        b" a ",
        b" c ",
        b"\n",
    ],
    max_len: 1024,
    budget: 400_000_000,
};

const GRAMMAR: Target = Target {
    name: "grammar",
    // notation des grammaires (st/kernel/83-grammar*.st) : MetaGrammar (écrite dans sa propre
    // notation) et l'amorce écrite à la main (GrammarBootParser) lisent le même arbre ou refusent
    // toutes deux ; l'écriture canonique d'un arbre se relit en lui-même ; compiler un arbre lu ne
    // lève que GrammarDefinitionError (règle inconnue, récursion gauche indirecte, action invalide…)
    driver: r#"
Grammar subclass: FzGrammar [ ]
Object subclass: FzGrammarCheck [
  FzGrammarCheck class >> tree: aString with: aBlock [
    ^[aBlock value: aString] on: Error do: [:e | e return: 'refusé : ' , e class name]
  ]
  "UTF-8 invalide : MetaGrammar garde les octets du texte, l'amorce réencode les points de code (un
   octet invalide vaut lui-même) ; les deux lectures ne sont comparées que sur un texte valide"
  FzGrammarCheck class >> check: in [
    | a b t |
    a := self tree: in with: [:s | (MetaGrammar parse: s) printString].
    (String fromCodePoints: in codePoints) = in ifTrue: [
      b := self tree: in with: [:s | (GrammarBootParser parse: s) printString].
      ((a startsWith: 'refusé') and: [b startsWith: 'refusé']) ifTrue: [
        (a = 'refusé : GrammarError' and: [b = 'refusé : GrammarDefinitionError']) ifTrue: [^nil].
        ^'refus différents : ' , a , ' / ' , b].
      a = b ifFalse: [^'arbres différents : ' , a , ' / ' , b]].
    (a startsWith: 'refusé') ifTrue: [^nil].
    t := self tree: a with: [:s | (MetaGrammar parse: s) printString].
    t = a ifFalse: [^'écriture canonique relue autrement : ' , t].
    ^[GrammarCompiler compile: (MetaGrammar parse: in) into: FzGrammar. nil] on: GrammarDefinitionError do: [:e | e return: nil]
  ]
]
Eval [
  | nl |
  nl := String with: (Character value: 10).
  Fuzz seeds: {'expr = expr:a sp "+" term:b -> [a + b] | term', nl, 'term = sp <[0-9]+>:s -> [s asNumber]', nl, 'sp = [ \t]*'.
    'a = b* c? ~d &e <f> . $x end', nl, 'b = "x"', nl, 'c = [^a-z]', nl, 'd = #sym 42', nl, 'e = {a b}', nl, 'f = :x ?[x isNil] ![x]'.
    'kw(w) = spaces seq(w) ~letter', nl, 'x = kw("if") kw(#then) foreign(Grammar, #end) ^x'.
    'r = (a | b):v -> [| t | t := v. t]', nl, 'a = "\n" -- commentaire', nl, 'b = token($;)'.
    'a = b', nl, 'b = a "x"'. 'a = a'. 'a = zork'. 'a = "x" -> [1 +]'}.
  Fuzz run: [:in | FzGrammarCheck check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b" = ", b" | ", b"->", b" [", b"]", b"(", b")", b"{", b"}", b"<", b">", b"*", b"+", b"?", b"~", b"&", b":x", b"\"", b"$", b"#",
        b"^", b"--", b"\n", b"[a-z]", b"?[", b"![",
    ],
    max_len: 1024,
    budget: 400_000_000,
};

const SHEET: Target = Target {
    name: "sheet",
    // fichiers du tableur (st/kernel/99-sheetfile.st) : CSV lu par SheetCsv (seule SheetFileError,
    // un texte lu se réécrit et se relit en les mêmes rangées) ; format du tableur (Wire de
    // Sheet>>asData) lu par Sheet class>>fromBytes: (seule SheetFileError ; une feuille lue n'a pas
    // d'autorité ; réécrite puis relue, elle se réécrit octet pour octet)
    driver: r#"
Eval [
  | nl tab |
  nl := String with: (Character value: 10).
  tab := String with: (Character value: 9).
  Fuzz seeds: {'a,b,c', nl, '1,"x,y",3', nl. '"q""q",,"multi', nl, 'ligne"', nl. 'nom', tab, 'prix', nl, 'pomme', tab, '3.5'.
    (Sheet rows: #(#('a' 'b') #(1 '=A2 + 1'))) asBytes.
    ((Sheet rows: #(#(1.5 'x' #sym) #(nil true '=A sum'))) freezeRows: 1 columns: 0; name: 'taux' at: 'A2'; column: 2 width: 14;
      setFormat: (SheetFormat new decimals: 2; bold: true; fill: #red; yourself) row: 1 column: 1; asBytes)}.
  Fuzz run: [:in | | bad rows s t |
    bad := nil.
    rows := [SheetCsv parse: in separator: $,] on: SheetFileError do: [:e | #refused].
    rows == #refused ifFalse: [
      (SheetCsv parse: (SheetCsv write: rows separator: $,) separator: $,) = rows ifFalse: [bad := 'CSV relu autrement']].
    bad isNil ifTrue: [
      s := [Sheet fromBytes: in] on: SheetFileError do: [:e | #refused].
      s == #refused ifFalse: [
        s trusted ifTrue: [bad := 'feuille lue avec autorité'].
        bad isNil ifTrue: [
          t := [Sheet fromBytes: s asBytes] on: SheetFileError do: [:e | bad := 'réécriture refusée : ' , e messageText. nil].
          (t notNil and: [t asBytes ~= s asBytes]) ifTrue: [bad := 'réécriture relue autrement']]]].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b",",
        b"\"",
        b"\"\"",
        b"\n",
        b"\r\n",
        b"\t",
        b";",
        b"=",
        b"sheet",
        b"1.5",
        b"-0",
        b"e9",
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
    ],
    max_len: 1024,
    budget: 400_000_000,
};

const DECK: Target = Target {
    name: "deck",
    // présentations (st/kernel/99-deck.st) : un texte du DSL lu par Deck class>>fromString: (DeckReader,
    // rien n'est exécuté ; seule DeckError) ; une présentation lue n'a pas confiance, ses exports ne
    // lèvent rien, et son écriture se relit en la même écriture
    driver: r#"
Eval [
  Fuzz seeds: {'Deck title: ''x'' do: [:d | d slide: ''y'' do: [:s | s text: ''**z**''. s notes: ''n'']]'.
    (Deck title: 'Démo' do: [:d |
      d titleSlide: 'Démo' subtitle: 'sous-titre'.
      d slide: 'Points' do: [:s | s bullets: #('un' 'deux') reveal: true. s code: '3 + 4' live: true].
      d section: 'Partie'.
      d slide: 'Objets' layout: #twoColumns do: [:s |
        s left: (Sheet rows: #(#(1 2) #('=A1 + B1'))).
        s right: [:c | c object: #(1 2 3) lineChart. c object: {1/3. -2. 1.5. #a. nil. true}]]]) dslString}.
  Fuzz run: [:in | | bad d t e |
    bad := nil.
    d := [Deck fromString: in] on: DeckError do: [:x | #refused].
    d == #refused ifFalse: [
      d isTrusted ifTrue: [bad := 'présentation lue avec confiance'].
      bad isNil ifTrue: [d asMarkdown. d asHtml.
        t := d dslString.
        e := [Deck fromString: t] on: DeckError do: [:x | bad := 'réécriture refusée : ' , x messageText. nil].
        (e notNil and: [e dslString ~= t]) ifTrue: [bad := 'réécriture relue autrement']]].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"Deck title: ",
        b" do: [:d | ",
        b"d slide: ",
        b"d section: ",
        b"d titleSlide: 'a' subtitle: 'b'",
        b" layout: #twoColumns",
        b"s bullets: #('a' 'b') reveal: true",
        b"s code: '1' live: true",
        b"s left: [:c | c text: 'x']",
        b"s object: ",
        b"(Sheet rows: #(#(1)))",
        b"(SheetChart values: #(1 2) kind: #line)",
        b"{1/3. nil}",
        b"'",
        b"]",
        b".",
    ],
    max_len: 1024,
    budget: 400_000_000,
};

const RECIPE: Target = Target {
    name: "recipe",
    // recettes d'image (st/kernel/82-unitsrecipe.st, épique #203) : un texte lu par ImageRecipe
    // class>>fromString: sans rien exécuter ne lève que ImageRecipeError ; une recette lue se réécrit
    // (recipeString) et se relit en une recette égale, et son résumé ne lève rien
    driver: r#"
Eval [
  Fuzz seeds: (ImageRecipe shippedNames collect: [:n | (ImageRecipe named: n) recipeString]) asArray ,
    {'#(#name ''x'' #packages #(''Noyau'') #entry #repl)'}.
  Fuzz run: [:in | | bad r t e |
    bad := nil.
    r := [ImageRecipe fromString: in] on: ImageRecipeError do: [:x | #refused].
    r == #refused ifFalse: [
      r summary.
      t := r recipeString.
      e := [ImageRecipe fromString: t] on: ImageRecipeError do: [:x | bad := 'réécriture refusée : ' , x messageText. nil].
      (e notNil and: [e recipeString ~= t]) ifTrue: [bad := 'réécriture relue autrement']].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"#name ",
        b"#packages ",
        b"#(#all)",
        b"#entry #repl",
        b"#steps #(#recompileKernel #warmUp)",
        b"#heap 16777216",
        b"#heapMax 1073741824",
        b"#steps #(#worldTemplate)",
        b"''",
        b"'",
        b"#(",
        b")",
    ],
    max_len: 512,
    budget: 200_000_000,
};

const PACKAGES: Target = Target {
    name: "packages",
    // manifeste des paquets du noyau (st/packages.st, KernelPackages, épique #203) : un texte lu sans
    // rien exécuter ne lève que KernelPackageError ; d'un manifeste lu, les fermetures des requis, la
    // recherche d'un cycle, le paquet d'une unité et les recettes traduites en unités ne lèvent rien
    driver: r#"
Eval [
  Fuzz seeds: {KernelPackages manifestSource.
    '#(#(''A''  #(B) #(10-object)) #(B  #(''A'') #()))'.
    '#(#(''A'' ''d'' #() #(''40-collection'' ''nulle'')))'}.
  Fuzz run: [:in | | ps |
    ps := [KernelPackages fromSource: in] on: KernelPackageError do: [:x | nil].
    ps isNil ifFalse: [
      ps packages do: [:p | ps closureOf: p].
      ps requiresCycle.
      ps packageOf: '10-object.st'.
      ps packages isEmpty ifFalse: [| r |
        [r := ImageRecipe fromString: '#(#name ''x'' #entry #script #packages #(' , ps packages first name printString , '))'.
          r unitNamesIn: ps] on: ImageRecipeError do: [:x | nil]]].
    nil]
]
"#,
    lisp: &["wd-"],
    dictionary: &[b"#(#(", b"'Noyau'", b"'10-object'", b"#()", b"''", b"'", b"#(", b")"],
    max_len: 1024,
    budget: 400_000_000,
};

const JSON: Target = Target {
    name: "json",
    // JSON (st/kernel/84-typesvaluesdecode.st, épique #236) : Json parse: ne lève que JsonError, sans
    // dépasser ses bornes (profondeur, éléments) ; un texte lu s'écrit (Json print:, canonique) et se
    // relit en la même écriture
    driver: r#"
Eval [
  Fuzz seeds: #('{"name": "Alice", "tags": ["a", "b"], "age": null}' '[1, -2.5e3, 0, true, false, "é😀\n"]'
    '{"a": {"b": [{}]}}' '"x\"y\\z"' '123456789012345678901234567890').
  Fuzz run: [:in | | v t bad |
    bad := nil.
    v := [Json parse: in] on: JsonError do: [:x | #refused].
    v == #refused ifFalse: [
      t := [Json print: v] on: JsonError do: [:x | bad := 'écriture refusée : ' , x messageText. nil].
      (t notNil and: [([Json print: (Json parse: t)] on: JsonError do: [:x | x messageText]) ~= t]) ifTrue: [bad := 'écriture relue autrement']].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"{", b"}", b"[", b"]", b"\"", b":", b",", b"null", b"true", b"false", b"\\u", b"\\ud83d", b"1e9", b"-0.5",
    ],
    max_len: 512,
    budget: 200_000_000,
};

const IR: Target = Target {
    name: "ir",
    // IR SSA des méthodes (st/kernel/85-optimizerssa.st, épique #437) : des octets quelconques avec les
    // littéraux et la table de désoptimisation d'une IR valide sont vérifiés ou refusés par une
    // SsaError, rien d'autre ; une IR acceptée se désassemble sans erreur
    driver: r#"
Object subclass: FzSsa [
  | x |
  sumTo: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  x [ ^x ]
]
Eval [
  | m b recv n nl d0 d1 nn z one head body exit acc i c acc2 i2 ssa bytesOf seed |
  m := FzSsa >> #sumTo:.
  b := SsaBuilder for: m.
  recv := b receiver. n := b arg: 1. nl := b const: nil.
  d0 := b deoptFrames: {{m. 0. recv. {n. nl. nl. nl}. #()}}.
  b guardInt: n deopt: d0.
  nn := b unbox: n. z := b intk: 0. one := b intk: 1.
  head := b block: #(#int #int). body := b block: #(). exit := b block: #().
  b jump: head with: {z. one}.
  b at: head. acc := (b paramsOf: head) at: 1. i := (b paramsOf: head) at: 2.
  c := b ile: i with: nn. b branch: c to: body else: exit.
  b at: body.
  d1 := b deoptFrames: {{m. 15. recv. {n. acc. i. n}. #()}}.
  acc2 := b iadd: acc with: i deopt: d1. i2 := b iadd: i with: one deopt: d1.
  b guard: recv class: FzSsa deopt: d0. b field: 0 of: recv. b toBool: (b send: #even to: (b box: acc2) with: #() deopt: d1) deopt: d1.
  b loopCheck: (b deoptFrames: {{m. 15. recv. {n. acc2. i2. n}. #()}}). b jump: head with: {acc2. i2}.
  b at: exit. b return: (b box: acc).
  ssa := b code.
  bytesOf := [:str | ByteArray withAll: ((1 to: str size) collect: [:k | str basicAt: k])].
  seed := String new: ssa code size.
  ssa code doWithIndex: [:x :k | seed basicAt: k put: x].
  Fuzz seeds: {seed}.
  Fuzz run: [:in | | t |
    t := SsaMethod method: m code: (bytesOf value: in) literals: ssa literals deopts: ssa deopts.
    [t verify. t disassembly] on: SsaError do: [:e | nil].
    nil]
]
"#,
    lisp: &[],
    dictionary: &[b"\x53\x01", b"\x1e", b"\x1f", b"\x20", b"\x21", b"\x0d", b"\x07", b"\x0b"],
    max_len: 512,
    budget: 400_000_000,
};

const LIR: Target = Target {
    name: "lir",
    // IR de bas niveau du JIT (SysRtLir, épique #455) : des octets quelconques, à partir de LIR valides
    // (boucle, appel, opération avec dépassement, registres objets), sont acceptés ou refusés par le
    // vérificateur du runtime (LispEnvironment lir:mode:) avec un message ; une LIR acceptée se
    // désassemble et le générateur en tire toujours du code (étape 2) ; jamais une autre erreur, ni
    // un trap
    driver: r#"
Eval [
  | enc w seeds g f |
  w := [:s :v | | x | x := v < 0 ifTrue: [v + (1 bitShift: 64)] ifFalse: [v]. 0 to: 7 do: [:k | s nextPut: ((x bitShift: -8 * k) bitAnd: 255)]].
  enc := [:types :labels :code | | s |
    s := WriteStream on: (ByteArray new: 64).
    w value: s value: types size. w value: s value: labels. w value: s value: code size.
    types do: [:t | s nextPut: t]. (types size + 7 // 8 * 8 - types size) timesRepeat: [s nextPut: 0].
    code do: [:x | w value: s value: x].
    s contents].
  g := [:n | (LispEnvironment runtime globalNamed: n) address * 4 + 2].
  f := [:n | (LispEnvironment runtime functionNamed: n) entry * 4 + 1].
  seeds := {
    enc value: #(1 1) value: 2 value: {1 + 256. 0. 1. 12 + 256. -1. 3. 31 + 512. 1. 0. 41. 11 + 512. -1. 4. 7. 16 + 512. 0. 0. 5. 9 + 256. -1. 3. 12 + 256. -1. 7. 8 + 256. -1. 0}.
    enc value: #(2 1) value: 1 value: {1 + 256. 0. g value: 'ip-ctx'. 7 + 512. -1. f value: 'ctx-touch!'. 0. 7 + 256. -1. f value: 'gc-check!'. 1 + 256. 0. g value: 'ip-ctx'. 21 + 512. 1. 0. 29. 35 + 768. 1. 4. 5. 3. 8 + 256. -1. 4. 12 + 256. -1. 3. 8 + 256. -1. 1}.
    enc value: #(0 1 2) value: 0 value: {38 + 256. 1. 123456789. 6 + 512. -1. g value: 'ip-pc'. 4. 13. -1. 14. -1. 15. 0. 8 + 256. -1. 5}}.
  Fuzz seeds: (seeds collect: [:b | | t | t := String new: b size. b doWithIndex: [:x :k | t basicAt: k put: x]. t]).
  Fuzz run: [:in | | b r |
    b := ByteArray withAll: ((1 to: in size) collect: [:k | in basicAt: k]).
    r := LispEnvironment runtime lir: b mode: 1.
    (r isNil or: [r isString]) ifFalse: [self error: 'réponse inattendue'].
    r := LispEnvironment runtime lir: b mode: 2.
    r isString ifFalse: [self error: 'réponse inattendue du générateur'].
    r = 'refusée par le générateur' ifTrue: [self error: 'LIR acceptée que le générateur refuse'].
    nil]
]
"#,
    lisp: &["lir-"],
    dictionary: &[
        b"\x01\x01",
        b"\x07\x02",
        b"\x0c\x01",
        b"\x08\x01",
        b"\xff\xff\xff\xff\xff\xff\xff\xff",
        b"\x23\x03",
    ],
    max_len: 512,
    budget: 200_000_000,
};

const IR_LINK: Target = Target {
    name: "irlink",
    // IR SSA, épique #437, étape 7 : ce que le runtime vérifie avant de traduire une SsaMethod
    // (SysRtJit isSsaOk:opt:, l'IR d'une image n'est pas fiable). L'entrée remplace les octets de
    // l'IR d'une version abaissée valide (placement gardé). La liaison (miroir racine) refuse ou
    // traduit, sans trap ni tas incohérent ; refusée, la version garde la traduction ordinaire de ses
    // bytecodes et rend le résultat de l'origine
    driver: r#"
Object subclass: FzSsaLink [
  sumTo: n [ | s | s := 0. 1 to: n do: [:i | s := s + (i max: 2)]. ^s ]
]
Eval [
  | m ssa low expected seed bytesOf |
  m := FzSsaLink >> #sumTo:.
  ssa := SsaTranslator translate: m.
  ssa setDependencies: #().
  ssa verify.
  low := ssa lowered.
  ssa := (Deoptimizer mapOf: low) ssaMethod.
  expected := FzSsaLink new sumTo: 30.
  bytesOf := [:str | ByteArray withAll: ((1 to: str size) collect: [:k | str basicAt: k])].
  seed := String new: ssa code size.
  ssa code doWithIndex: [:x :k | seed basicAt: k put: x].
  Fuzz seeds: {seed}.
  Fuzz run: [:in | | forged map v j r |
    forged := ssa shallowCopy.
    forged instVarAt: 2 put: (bytesOf value: in).
    map := (Deoptimizer mapOf: low) shallowCopy.
    map setSsaMethod: forged.
    "une version neuve par entrée : sans traduction (jitState à nil)"
    v := CompiledMethod basicNew.
    1 to: 11 do: [:k | v instVarAt: k put: (low instVarAt: k)].
    v instVarAt: 4 put: (low literals copyFrom: 1 to: low literals size - 1) , {map}.
    r := nil.
    [Optimizer mirror linkOptimized: v for: m dependencies: #().
     j := v instVarAt: 12.
     (j isInteger and: [j < -1]) ifFalse: [
       (FzSsaLink new sumTo: 30) = expected ifFalse: [r := 'IR refusée, résultat faux']]]
      ensure: [Optimizer mirror linkOptimized: nil for: m dependencies: #()].
    r ifNil: [Fuzz heapCheck]]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x53\x01",
        b"\x1e",
        b"\x1f",
        b"\x20",
        b"\x21",
        b"\x0d",
        b"\x07",
        b"\x0b",
        b"\x00\x00",
        b"\xff\xff",
    ],
    max_len: 512,
    budget: 600_000_000,
};

const TYPEDECODE: Target = Target {
    name: "typedecode",
    // décodage par un type (TypeCodec, épique #236, étape 1) : un texte JSON décodé selon des types
    // variés ne lève que JsonError ou TypeDecodeError ; une valeur décodée appartient au type, et son
    // encodage se décode en une valeur au même encodage (JSON, et Wire sauf sous any : Wire n'a pas de
    // tables, une table sans type relue est un tableau de paires)
    driver: r#"
Object subclass: FuzzDecodeItem [
  | name n tags |
  FuzzDecodeItem class >> classTypes [ <ivar: #name type: 'String'> <ivar: #n type: 'Integer' default: 0> <ivar: #tags type: 'Array<Symbol> | nil'> ]
]
Eval [
  | types |
  types := #('{ name -> String; age -> Integer | nil; tags -> Array<Symbol> }' 'Array<Integer | String | nil>'
    'Dictionary<Symbol, Array<Float>>' '(Integer, String, Boolean)' 'FuzzDecodeItem' 'Array<FuzzDecodeItem>' 'any'
    'Set<Integer>' 'Character | Integer') collect: [:s | s asType].
  Fuzz seeds: #('{"name": "Alice", "tags": ["a", "b"], "age": null}' '[1, "a", null]' '{"x": [1.5, 2]}' '[3, "x", true]'
    '{"name": "B", "n": 3}' '[{"name": "A"}, {"name": "B", "tags": []}]' '"c"').
  Fuzz run: [:in | | data bad |
    bad := nil.
    data := [Json parse: in] on: JsonError do: [:x | #refused].
    data == #refused ifFalse: [
      types do: [:t | | v |
        v := [t decode: data] on: TypeDecodeError do: [:x | #refused].
        (bad isNil and: [v ~~ #refused]) ifTrue: [
          (t includes: v) ifFalse: [bad := t printString , ' : valeur décodée hors du type'].
          bad isNil ifTrue: [| j |
            j := t toJson: v.
            (t toJson: (t fromJson: j)) = j ifFalse: [bad := t printString , ' : encodage relu autrement'].
            "Wire n'a pas de tables : sous any, une table relue est un tableau de paires (limite écrite)"
            (t isAny not and: [(t toJson: (t fromWire: (t toWire: v))) ~= j]) ifTrue: [bad := t printString , ' : Wire relu autrement']]]]].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"{\"name\": ",
        b"\"tags\": [",
        b"\"age\": ",
        b"\"n\": ",
        b"null",
        b"true",
        b"[",
        b"]",
        b"{",
        b"}",
        b"\"",
        b",",
        b"1.5",
    ],
    max_len: 512,
    budget: 400_000_000,
};

const CALENDAR: Target = Target {
    name: "calendar",
    // agenda (st/kernel/99-calendar.st) : un texte du DSL lu par EventCalendar class>>fromString:
    // (CalendarReader, rien n'est exécuté ; seule CalendarError) ; les occurrences d'une année se
    // calculent sans lever, et l'écriture d'un calendrier lu se relit en la même écriture
    driver: r#"
Eval [
  Fuzz seeds: {'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: ''2026-01-01'']'.
    (EventCalendar named: 'Démo' color: #green do: [:c |
      c event: 'Réunion' at: '2026-12-17 10:00' for: 90 minutes.
      c event: 'Congés' from: '2026-12-28' to: '2027-01-01'.
      c event: 'Appel' at: '2026-03-01T08:00-05:00' for: 1 hour do: [:e | e every: #month. e count: 5].
      c event: 'Stand-up' at: '2026-01-05 09:30' for: 15 minutes do: [:e |
        e every: #week. e interval: 2. e onDays: #(1 3 5). e until: '2026-12-31'. e except: '2026-02-02'.
        e location: 'Salle'. e notes: 'n'. e tags: #(#a). e remind: 10 minutes. e object: {1/3. nil}. e uid: 'u']]) dslString}.
  Fuzz run: [:in | | bad c t e |
    bad := nil.
    c := [EventCalendar fromString: in] on: CalendarError do: [:x | #refused].
    c == #refused ifFalse: [
      c occurrencesFrom: (Date fromString: '2026-01-01') to: (Date fromString: '2026-12-31').
      t := c dslString.
      e := [EventCalendar fromString: t] on: CalendarError do: [:x | bad := 'réécriture refusée : ' , x messageText. nil].
      (e notNil and: [e dslString ~= t]) ifTrue: [bad := 'réécriture relue autrement']].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"EventCalendar named: ",
        b" do: [:c | ",
        b"c event: 'a' at: '2026-01-01 10:00' for: 1 hour",
        b"c event: 'a' on: '2026-02-29'",
        b"c event: 'a' from: '2026-01-01' to: '2026-01-03'",
        b" do: [:e | ",
        b"e every: #week. ",
        b"e every: #month. ",
        b"e every: #year. ",
        b"e interval: 3. ",
        b"e onDays: #(1 7). ",
        b"e count: 100000. ",
        b"e until: '9999-12-31'. ",
        b"e except: '2026-01-01'. ",
        b"90 minutes",
        b"-1 day",
        b"T00:00+18:00",
        b"'0001-01-01'",
        b"'",
        b"]",
        b".",
    ],
    max_len: 1024,
    budget: 400_000_000,
};

const ICS: Target = Target {
    name: "ics",
    // iCalendar (st/kernel/99-calendarics.st) : un texte lu par EventCalendar class>>fromICalendar:
    // ne lève que CalendarError ; un calendrier lu s'écrit, se relit, et la réécriture est la même
    driver: r#"
Eval [
  | cr |
  cr := String with: (Character value: 13) with: (Character value: 10).
  Fuzz seeds: {'BEGIN:VCALENDAR' , cr , 'BEGIN:VEVENT' , cr , 'DTSTART:20261217T100000Z' , cr , 'DURATION:PT1H' , cr , 'END:VEVENT' , cr , 'END:VCALENDAR' , cr.
    (EventCalendar named: 'Démo' do: [:c |
      (c event: 'Réunion; a, b' at: '2026-12-17 10:00' for: 90 minutes) location: 'Salle'; notes: 'n
2'; tags: #(#a #b); remind: 10 minutes.
      c event: 'Congés' from: '2026-12-28' to: '2027-01-01'.
      c event: 'Stand-up' at: '2026-01-05 09:30' for: 15 minutes do: [:e |
        e every: #week. e interval: 2. e onDays: #(1 3 5). e until: '2026-12-31'. e except: '2026-02-02'. e uid: 'u@x'].
      (c event: 'Mois' on: '2026-01-31') every: #month; count: 4]) asICalendar}.
  Fuzz run: [:in | | bad c t e |
    bad := nil.
    c := [EventCalendar fromICalendar: in] on: CalendarError do: [:x | #refused].
    c == #refused ifFalse: [
      c occurrencesFrom: (Date fromString: '2026-01-01') to: (Date fromString: '2026-12-31').
      t := c asICalendar.
      e := [EventCalendar fromICalendar: t] on: CalendarError do: [:x | bad := 'réécriture refusée : ' , x messageText. nil].
      (e notNil and: [e asICalendar ~= t]) ifTrue: [bad := 'réécriture relue autrement']].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"BEGIN:VEVENT\r\n",
        b"END:VEVENT\r\n",
        b"BEGIN:VALARM\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\n",
        b"DTSTART;VALUE=DATE:20260229\r\n",
        b"DTSTART:20261217T100000\r\n",
        b"DTEND:20261217T110000Z\r\n",
        b"DURATION:P1W2DT3H4M5S\r\n",
        b"RRULE:FREQ=WEEKLY;INTERVAL=3;BYDAY=MO,SU;COUNT=5\r\n",
        b"RRULE:FREQ=YEARLY;UNTIL=99991231\r\n",
        b"EXDATE:20261224T100000Z,20261231T100000Z\r\n",
        b"SUMMARY:a\\,b\\;c\\n\r\n",
        b"CATEGORIES:x,y\r\n",
        b"X-WR-CALNAME:n\r\n",
        b"\r\n ",
        b";TZID=\"a:b\"",
        b":",
    ],
    max_len: 2048,
    budget: 400_000_000,
};

const TRASHINFO: Target = Target {
    name: "trashinfo",
    // trash descriptions (st/kernel/86-trash.st, epic #573 step 8): a .trashinfo and the macOS index
    // only raise TrashInfoError; an accepted path is absolute, without NUL nor . or .. segments
    driver: r#"
Eval [
  Fuzz seeds: {'[Trash Info]' , (String with: (Character value: 10)) , 'Path=/home/u/a%20b' , (String with: (Character value: 10)) , 'DeletionDate=2026-12-31T10:20:30' , (String with: (Character value: 10)).
    'a' , (String with: (Character value: 9)) , '/x/a' , (String with: (Character value: 9)) , '2026-12-31T10:20:30'}.
  Fuzz run: [:in | | bad r d |
    bad := nil.
    r := [TrashInfo parse: in] on: TrashInfoError do: [:x | nil].
    (r notNil and: [(r first isEmpty or: [r first first ~= $/]) or: [(r first includes: (Character value: 0)) or: [(r first splitOn: $/) anySatisfy: [:s | s = '..']]]])
      ifTrue: [bad := 'accepted a bad path: ' , r first printString].
    d := [TrashInfo parseIndex: in] on: TrashInfoError do: [:x | nil].
    (d notNil and: [d anySatisfy: [:f | (f at: 2) isEmpty or: [(f at: 2) first ~= $/]]]) ifTrue: [bad := 'index accepted a relative path'].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"[Trash Info]\n",
        b"Path=",
        b"DeletionDate=",
        b"2026-12-31T10:20:30",
        b"%2E%2E",
        b"%00",
        b"%",
        b"/../",
        b"\t",
        b"\n",
        b"\r\n",
        b"[",
    ],
    max_len: 2048,
    budget: 400_000_000,
};

const MIMEDATA: Target = Target {
    name: "mimedata",
    // shared-mime-info data (st/kernel/86-filekinds.st, epic #573 step 9): globs2 and magic only raise
    // FileKindError; an accepted magic matches its own input and stays within 64 KiB
    driver: r#"
Eval [
  | nl h |
  nl := String with: (Character value: 10).
  h := 'MIME-Magic' , (String with: (Character value: 0)) , nl.
  Fuzz seeds: {'50:text/plain:*.txt' , nl , '80:text/x-readme:README*:cs' , nl.
    h , '[50:image/png]' , nl , '>0=' , (String with: (Character value: 0) with: (Character value: 4)) , 'PNG!' , nl , '1>4=' , (String with: (Character value: 0) with: (Character value: 1)) , 'x&' , (String with: (Character value: 255)) , '+8' , nl}.
  Fuzz run: [:in | | bad g m |
    bad := nil.
    g := [MimeGlobs parse: in] on: FileKindError do: [:x | nil].
    g isNil ifFalse: [#('a.txt' 'README' 'x.tar.gz' '') do: [:n | | t | t := g typeOf: n. (t isNil or: [MimeGlobs isType: t]) ifFalse: [bad := 'not a type: ' , t printString]]].
    m := [MimeMagic parse: in] on: FileKindError do: [:x | nil].
    m isNil ifFalse: [
      m extent > MimeMagic maxExtent ifTrue: [bad := 'extent beyond 64 KiB'].
      [m typeOfHead: in. m typeOfHead: ''] on: Error do: [:x | bad := 'matching raised ' , x class name]].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"MIME-Magic\x00\n",
        b"[50:",
        b"text/plain",
        b"]\n",
        b">0=",
        b"\x00\x04",
        b"&",
        b"~2",
        b"~4",
        b"+",
        b":cs",
        b"*.",
        b"\n",
    ],
    max_len: 2048,
    budget: 400_000_000,
};

const DESKTOPENTRY: Target = Target {
    name: "desktopentry",
    // desktop entries, mimeapps.list and mimeinfo.cache (st/kernel/86-filekinds.st, step 9): only
    // DesktopEntryError; an accepted entry's argument vectors are non-empty, start with its program
    // and carry the files given
    driver: r#"
Eval [
  Fuzz seeds: {'[Desktop Entry]
Type=Application
Name=Viewer
Exec=view "a b" --name=%c %f
MimeType=image/png;text/plain;
'. '[Default Applications]
text/plain=a.desktop;b\;c.desktop;
[Removed Associations]
text/plain=b.desktop
'}.
  Fuzz run: [:in | | bad e g |
    bad := nil.
    e := [DesktopEntry id: 'f.desktop' text: in path: '/f.desktop'] on: DesktopEntryError do: [:x | nil].
    e isNil ifFalse: [
      [(e argvsFor: #('/p' '/q')) do: [:argv |
          argv isEmpty ifTrue: [bad := 'empty argv'].
          (argv anySatisfy: [:a | a isString not]) ifTrue: [bad := 'not a string']]]
        on: Error do: [:x | bad := 'argvsFor: raised ' , x class name]].
    g := [KeyFile parse: in maxBytes: 65536] on: DesktopEntryError do: [:x | nil].
    g isNil ifFalse: [
      [(MimeApps lists: {g} caches: {g} applicationDirs: #()) idsFor: 'text/plain']
        on: Error do: [:x | bad := 'idsFor: raised ' , x class name]].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"[Desktop Entry]\n",
        b"Type=Application\n",
        b"Name=",
        b"Exec=",
        b"MimeType=",
        b"Hidden=true",
        b"%f",
        b"%F",
        b"%U",
        b"%i",
        b"%%",
        b"\"",
        b"\\",
        b";",
        b"[Default Applications]\n",
        b"\n",
    ],
    max_len: 2048,
    budget: 400_000_000,
};

const ARCHIVE: Target = Target {
    name: "archive",
    // archives (st/kernel/86-archives.st, epic #573 step 10): raw deflate, gzip, tar (inside gzip or
    // not) and zip only raise ArchiveError, never more output than allowed; accepted names made
    // safe stay relative without dot segments; a zip entry's data inflates to at most its size
    driver: r#"
Eval [
  | gz |
  gz := GzipWriter gzip: 'hello hello hello'.
  Fuzz seeds: {gz. Deflater deflate: 'abcabcabcabc'.
    (TarWriter headerFor: 'a/b' type: $0 size: 2 mode: 8r644 mtime: 0 link: nil) , (TarWriter padded: 'hi') , TarWriter end}.
  Fuzz run: [:in | | bad |
    bad := nil.
    [| out | out := Inflater inflate: in maxOutput: 100000. out size > 100000 ifTrue: [bad := 'inflate past its bound']]
      on: ArchiveError do: [:x | nil].
    [GzipSource gunzip: in maxOutput: 100000] on: ArchiveError do: [:x | nil].
    [| t e n |
      t := TarReader on: (ByteSource on: in).
      n := 0.
      [(e := t nextEntry) notNil and: [n < 50]] whileTrue: [| s |
        n := n + 1.
        s := ArchiveFormat safeName: e name.
        (s notNil and: [s first = $/ or: [(s splitOn: $/) anySatisfy: [:x | x = '..' or: [x = '.']]]]) ifTrue: [bad := 'unsafe name accepted: ' , s].
        e isFile ifTrue: [t read: 4096]]]
      on: ArchiveError do: [:x | nil].
    [| z |
      z := ZipReader on: in.
      (z entries copyFrom: 1 to: (z entries size min: 20)) do: [:e | | d |
        d := (z sourceOf: e) next: e size + 1.
        d size > e size ifTrue: [bad := 'zip entry longer than its size']]]
      on: ArchiveError do: [:x | nil].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"\x1f\x8b\x08\x00",
        b"PK\x03\x04",
        b"PK\x01\x02",
        b"PK\x05\x06",
        b"ustar\x0000",
        b"../",
        b"/etc",
        b"\x00\x00\x00\x00",
        b"\xff\xff\xff\xff",
        b"0000644\x00",
        b"00000000012\x00",
    ],
    max_len: 4096,
    budget: 600_000_000,
};

const PLACES: Target = Target {
    name: "places",
    // places files of the file manager (st/kernel/94-filemanager.st, epic #573 step 6): the settings
    // file and GTK bookmarks only raise FilePlacesError; settings read are printed, read again and
    // printed the same
    driver: r#"
Eval [
  Fuzz seeds: {'bookmark file:///home/u/a%20b Projets' , (String with: (Character value: 10)) , 'view icons -size file:///home/u' , (String with: (Character value: 10)).
    'file:///tmp/x%C3%A9 Tmp' , (String with: (Character value: 10)) , 'sftp://host/x' , (String with: (Character value: 10))}.
  Fuzz run: [:in | | bad s t again |
    bad := nil.
    [FilePlacesFile parseBookmarks: in] on: FilePlacesError do: [:x | nil].
    s := [FilePlacesFile parseSettings: in] on: FilePlacesError do: [:x | #refused].
    s == #refused ifFalse: [
      t := FilePlacesFile printBookmarks: s first views: s last.
      again := [FilePlacesFile parseSettings: t] on: FilePlacesError do: [:x | bad := 'printed settings refused: ' , x messageText. nil].
      (again notNil and: [(FilePlacesFile printBookmarks: again first views: again last) ~= t]) ifTrue: [bad := 'printed settings read back differently']].
    bad]
]
"#,
    lisp: &["wd-"],
    dictionary: &[
        b"bookmark ",
        b"view ",
        b"details ",
        b"icons ",
        b"list ",
        b"-name ",
        b"size ",
        b"modified ",
        b"file:///",
        b"%2F",
        b"%00",
        b"%",
        b"\n",
        b"\r\n",
        b"# ",
    ],
    max_len: 2048,
    budget: 400_000_000,
};

const FONT: Target = Target {
    name: "font",
    // polices (st/kernel/91-fonts.st) : une police forgée (TrueType glyf, OpenType CFF) est lue,
    // ses premiers glyphes contournés et rastérisés, un texte mesuré ; seule FontError est permise
    // (jamais une autre Error, ni un trap, ni une boucle sans fin)
    driver: r#"
Object subclass: FzFont [
  FzFont class >> asString: aByteArray [ | s | s := String new: aByteArray size. s primReplaceFrom: 1 to: s size with: aByteArray startingAt: 1. ^s ]
  FzFont class >> check: in [
    ^[ | f font |
      f := FontFace fromBytes: in.
      font := Font face: f size: 11.
      0 to: (f numGlyphs min: 5) - 1 do: [:g | font glyph: g].
      font widthOf: 'AB C'.
      nil] on: FontError do: [:e | e return: nil]
  ]
]
Eval [
  | fb two |
  fb := FontBuilder new.
  fb glyph: #() advance: 500.
  fb map: 65 to: (fb glyph: {FontBuilder boxX: 100 y: 0 width: 500 height: 500} advance: 700).
  fb map: 66 to: (fb composite: #(#(1 0 0) #(1 0 600)) advance: 700).
  fb map: 67 to: (fb glyph: {{{0. 0. true}. {0. 500. false}. {500. 500. true}}} advance: 600).
  two := FontBuilder new.
  two fixedPitch: true; unitsPerEm: 2048; xHeight: 1000.
  two glyph: {FontBuilder boxX: 0 y: 0 width: 10 height: 10} advance: 1229.
  two map: 32 to: (two glyph: #() advance: 1229).
  Fuzz seeds: {FzFont asString: fb bytes. FzFont asString: two bytes}.
  Fuzz run: [:in | FzFont check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x00\x01\x00\x00",
        b"OTTO",
        b"glyf",
        b"loca",
        b"cmap",
        b"head",
        b"hhea",
        b"hmtx",
        b"maxp",
        b"CFF ",
        b"kern",
        b"OS/2",
        b"\xff\xff",
        b"\x80\x00",
        b"\x00\x00\x00\x00",
    ],
    max_len: 2048,
    budget: 400_000_000,
};

const OUTLINE: Target = Target {
    name: "outline",
    // frontière de confiance du bac à sable des plans : les données qu'un conteneur rend à l'hôte
    // (graphe du registre de données, par Wire) sont forgées ; l'hôte les décode par son registre et
    // son crochet (OutlineSandbox build:, fixOutline:) : soit OutlineError, soit un vrai plan — un
    // arbre (chaque enfant a son nœud pour parent, aucun nœud deux fois), identifiants uniques,
    // profondeur bornée, plan non fiable ; aucune autre erreur
    driver: r#"
Eval [
  | plans |
  plans := {'Outline title: ''P'' do: [:o | o section: ''S'' do: [:s | s task: ''T''. s note: ''une note'']. o checklist: ''c'' do: [:c | c item: ''i'' checked: true]]'.
    'Outline title: ''Q'' do: [:o | o task: ''a''. o code: ''3 + 4'' language: #smalltalk. o link: ''l'' to: ''f.st'']'.
    'Outline title: ''R'' do: [:o | o section: ''A'' do: [:a | a section: ''B'' do: [:b | b task: ''profond'']]]'}.
  Fuzz seeds: (plans collect: [:src | Wire slowEncode: (OutlineSandbox encodeOutline: (Outline fromTrustedString: src))]).
  Fuzz run: [:in | | v o bad seen stack |
    bad := nil.
    v := [Wire decode: in] on: WireError do: [:e | #wireRefused].
    v == #wireRefused ifFalse: [
      o := [OutlineSandbox build: v] on: OutlineError do: [:e | #refused].
      o == #refused ifFalse: [
        (o isKindOf: Outline) ifFalse: [bad := 'pas un plan : ' , o class name].
        (bad isNil and: [o isTrusted]) ifTrue: [bad := 'plan non fiable rendu fiable'].
        bad isNil ifTrue: [
          seen := IdentitySet new.
          stack := OrderedCollection with: {o. 0}.
          [bad isNil and: [stack notEmpty]] whileTrue: [| e n |
            e := stack removeLast. n := e first.
            (seen includes: n) ifTrue: [bad := 'un nœud deux fois'].
            seen add: n.
            (e at: 2) > 40 ifTrue: [bad := 'trop profond'].
            (bad isNil and: [n hasChildren]) ifTrue: [
              n children do: [:c | c parent == n ifFalse: [bad := 'parent faux']. stack add: {c. (e at: 2) + 1}]]]]]].
    bad]
]
"#,
    lisp: &["wd-"],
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
        b"graph",
        b"obj",
        b"ref",
        b"arr",
        b"Task",
        b"Section",
        b"children",
        b"id",
    ],
    max_len: 4096,
    budget: 400_000_000,
};

fn image() -> &'static common::StImage {
    st_image(common::ST_HEAP_CELLS, || {
        Some(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home")))
    })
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

/// Budget du chargement du pilote (avant la première entrée), en multiple du budget d'une entrée.
const LOAD_BUDGET_FACTOR: u64 = 20;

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
                Ok(Ok(st)) => {
                    // every process waits (target wm: a simulated server, clients and the manager on
                    // sockets and delays): the virtual clock moves on to the next deadline
                    if st == Status::Parked {
                        vm.wait_parked(vm.park_timeout());
                    }
                    // avant la première entrée, le compte comprend le chargement du pilote (compilé par
                    // le compilateur Smalltalk, épique #299) : un budget à part, plus large
                    let n = vm.fuzz_instructions();
                    let limit = if n > t.budget && shared.lock().unwrap().current.is_none() {
                        t.budget * LOAD_BUDGET_FACTOR
                    } else {
                        t.budget
                    };
                    if n > limit {
                        break Some(("boucle", format!("plus de {limit} instructions")));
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

const SHELL: Target = Target {
    name: "shell",
    // ligne du shell (st/kernel/95-shellcmd.st) : la réécriture ne lève que ShellSyntaxError, et
    // alors la ligne est incomplète ; une ligne sans commande repérée ressort identique, une ligne
    // avec commande change ; réécrire deux fois ne change plus rien ; les positions repérées sont
    // dans la ligne ; les mots d'une commande ne lèvent que ShellSyntaxError (apostrophe)
    driver: r#"
Object subclass: FzShellCheck [
  FzShellCheck class >> check: in [
    | t spans t2 |
    t := [ShellSyntax expand: in] on: ShellSyntaxError do: [:e |
      ^(ShellSyntax isIncomplete: in) ifTrue: [nil] ifFalse: ['erreur sans ligne incomplète : ' , e messageText]].
    spans := ShellSyntax spansOf: in.
    spans do: [:sp |
      ((sp at: 2) >= 1 and: [(sp at: 3) <= in size and: [(sp at: 2) <= ((sp at: 3) + 1)]])
        ifFalse: [^'position hors de la ligne : ' , sp printString]].
    (spans isEmpty and: [t ~= in]) ifTrue: [^'ligne sans commande changée : ' , t].
    ((spans anySatisfy: [:sp | (sp at: 1) == #command]) and: [t = in]) ifTrue: [^'commande non réécrite'].
    t2 := [ShellSyntax expand: t] on: ShellSyntaxError do: [:e | ^'texte réécrit refusé : ' , e messageText].
    t2 = t ifFalse: [^'réécriture non idempotente : ' , t2].
    [(CommandWords wordsOf: {in}) do: [:w | w arguments do: [:a | a isString ifFalse: [^'argument : ' , a printString]]]]
      on: ShellSyntaxError do: [:e | e return: nil].
    ^nil
  ]
]
Eval [
  Fuzz seeds: #('!git status!' 'x := !ls -l @{a , ''b''}! size' '!echo \! \@{x} \\ ''a b''!' '!a @{ {1. "}!" $} ''!''} }! tty'
    '''it''''s !'' , $! printString "!"' '!echo @{x' '!cat! stdin: ''x''; result' '!é @{!b!}!').
  Fuzz run: [:in | FzShellCheck check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"!",
        b"@{",
        b"}",
        b"{",
        b"\\",
        b"'",
        b"\"",
        b"$",
        b" ",
        b"\n",
        b" tty",
        b" stdin: ",
        b" run",
        b"''",
    ],
    max_len: 512,
    budget: 400_000_000,
};

const REFLECTOR: Target = Target {
    name: "reflector",
    // trames du réflecteur des VM répliquées (st/kernel/89-reflector.st, plan Croquet, étape 3) :
    // ReflectorFrame decode: refuse par ReflectorError (aucune autre erreur) ou rend un événement
    // qui se réécrit octet pour octet ; même liste de refus que wasm/reflector.mjs (test sous Node)
    driver: r#"
Eval [
  Fuzz seeds: ({#(#join 'salle'). #(#submit 'x'). #(#submit ''). #(#welcome 7 3 2 2 #(1 2)). #(#direct 3 'abc'). #(#message 1 99 2 'abc').
    #(#arrived 1 2 3). #(#departed 4 5 6). #(#tick 8 1234567). #(#error 'non')} collect: [:e | ReflectorFrame encode: e]).
  Fuzz run: [:in | | e |
    e := [ReflectorFrame decode: in] on: ReflectorError do: [:x | nil].
    e isNil
      ifTrue: [nil]
      ifFalse: [(ReflectorFrame encode: e) = in
        ifTrue: [nil]
        ifFalse: ['réécriture différente : ' , e printString]]]
]
"#,
    lisp: &[],
    dictionary: &[
        b"J",
        b"S",
        b"E",
        b"T",
        b"W",
        b"A",
        b"D",
        b"M",
        b"P",
        &[0; 8],
        &[0xff; 8],
        &[0; 4],
        &[0, 0, 0, 1],
    ],
    max_len: 160,
    budget: 50_000_000,
};

const KNOWNHOSTS: Target = Target {
    name: "knownhosts",
    // known hosts files of TLS (st/kernel/88-tls.st, epic #587 step 9): untrusted text;
    // TlsKnownHosts parse: never raises, keeps only 'host pin' lines with a pin of 64 lowercase
    // hexadecimal digits (or cert: and 64 of them), and what it keeps is written and read back to
    // the same entries
    driver: r#"
Eval [
  | pin |
  pin := String new: 64 withAll: $a.
  Fuzz seeds: {'localhost:443 ' , pin. 'a:1 ' , pin , (String with: (Character value: 10)) , 'b:2 ' , (String new: 64 withAll: $0).
    'bad line'. ''. 'h ' , (String new: 63 withAll: $f). 'h ' , (String new: 64 withAll: $G).
    'c:3 cert:' , pin. 'c:4 cert:' , (String new: 63 withAll: $a)}.
  Fuzz run: [:in | | d t |
    d := TlsKnownHosts parse: in.
    (d values allSatisfy: [:p | TlsKnownHosts isPin: p])
      ifFalse: ['a pin kept that is not one']
      ifTrue: [
        t := TlsKnownHosts textOf: d.
        (TlsKnownHosts textOf: (TlsKnownHosts parse: t)) = t
          ifTrue: [nil]
          ifFalse: ['entries not read back: ' , t printString]]]
]
"#,
    lisp: &[],
    dictionary: &[
        b" ",
        b"\n",
        b"\r",
        b":",
        b"0123456789abcdef",
        b"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    ],
    max_len: 400,
    budget: 50_000_000,
};

const IMAGE: Target = Target {
    name: "image",
    // images préservées (st/kernel/88-image.st, migration des images, étape 1) : en-tête de champs
    // et sections, somme non vérifiée (une image forgée peut l'avoir juste) ; ImageFile fromBytes:
    // refuse par ImageFormatError (aucune autre erreur, aucune allocation démesurée) ou rend une
    // image qui se réécrit octet pour octet ; l'en-tête seul se lit de même
    driver: r#"
Eval [
  Fuzz seeds: {ImageFile magic , (String new: 40).
    (ImageFile basicNew setHeader: (ImageHeader new at: 'k' put: 'v'; yourself) sections: (OrderedCollection with: (Association key: 's' value: 'xy')))
      contentsWithoutDigest , (String new: 32)}.
  Fuzz run: [:in | | f |
    f := [ImageFile fromBytes: in checked: false] on: ImageFormatError do: [:x | nil].
    f isNil
      ifTrue: [nil]
      ifFalse: [f contentsWithoutDigest = (in copyFrom: 1 to: in size - 32)
        ifTrue: [nil]
        ifFalse: ['réécriture différente : ' , f printString]]]
]
"#,
    lisp: &[],
    dictionary: &[
        b"STPRESV1",
        &[0; 4],
        &[0xff; 4],
        &[1, 0, 0, 0],
        &[0; 8],
        &[0xff; 8],
        b"kind",
        b"preserved",
    ],
    max_len: 256,
    budget: 50_000_000,
};

const IMAGE_HEAP: Target = Target {
    name: "imageheap",
    // graphe d'objets d'une image préservée (st/kernel/88-imageheap.st, migration des images, étape 2) :
    // l'entrée est la section 'objects' (base 4096, toutes les racines à 4096) ; index, classes,
    // instances, processus et miroirs de chaque objet ne lèvent que ImageFormatError
    driver: r#"
Object subclass: FzHeap [
  Template := nil.
  Contract := nil.
  Roots := nil.
  FzHeap class >> prepare [
    Template := ImageFile new.
    Contract := Template header contract.
    Roots := (1 to: Contract rootNames size) inject: '' into: [:acc :i | acc , (FzHeap bytes: #(0 16 0 0 0 0 0 0))]
  ]
  FzHeap class >> bytes: anArray [ | s | s := String new: anArray size. 1 to: anArray size do: [:i | s at: i put: (Character value: (anArray at: i))]. ^s ]
  FzHeap class >> check: in [
    | f h |
    f := ImageFile basicNew setHeader: Template header sections: OrderedCollection new.
    f header at: 'base' put: '4096'.
    f section: 'objects' put: in.
    f section: 'roots' put: Roots.
    [h := ImageHeap on: f contract: Contract.
     h objectCount.
     h classes do: [:c | c name. c selectors. c instVarNames. c superclass].
     h processes do: [:p | p printString. p contexts].
     h objectAddressesDo: [:a | (h mirrorAt: a) printString]] on: ImageFormatError do: [:e | ^nil].
    ^nil
  ]
]
Eval [
  FzHeap prepare.
  Fuzz seeds: {FzHeap bytes: #(0 16 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0).
    FzHeap bytes: #(0 16 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 2 0 0 0 0 0 0 0 16 0 0 0 0 0 0 3 0 0 0 0 0 0 0)}.
  Fuzz run: [:in | FzHeap check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        &[0, 16, 0, 0, 0, 0, 0, 0],
        &[24, 16, 0, 0, 0, 0, 0, 0],
        &[0; 8],
        &[1, 0, 0, 0, 0, 0, 0, 0],
        &[0, 1, 0, 0, 0, 0, 0, 0],
    ],
    max_len: 256,
    budget: 600_000_000,
};

const IMAGE_VERIFY: Target = Target {
    name: "imageverify",
    // vérificateur d'intégrité d'une image préservée (st/kernel/88-imageverify.st, migration des images,
    // étape 3) : l'entrée est la section 'objects', avec les racines de la plus petite image saine
    // (ImageBuilder minimal, aussi l'entrée de départ) ; le vérificateur ne rend que des problèmes (ou
    // ImageFormatError), et une image qu'il accepte, les contrôles du runtime (prim 360 sans texte :
    // rien n'est installé) l'acceptent aussi
    driver: r#"
Object subclass: FzVerify [
  Template := nil.
  Roots := nil.
  Seed := nil.
  FzVerify class >> prepare [
    | f |
    f := ImageFile fromBytes: ImageBuilder minimal contents.
    Template := f.
    Roots := f section: 'roots'.
    Seed := f section: 'objects'
  ]
  FzVerify class >> seed [ ^Seed ]
  FzVerify class >> check: in [
    | f ps |
    f := ImageFile basicNew setHeader: Template header sections: OrderedCollection new.
    f section: 'objects' put: in.
    f section: 'roots' put: Roots.
    ps := [(ImageVerifier on: (ImageHeap on: f contract: ImageContract current)) verify] on: ImageFormatError do: [:e | ^nil].
    ps isEmpty ifFalse: [^nil].
    ^(ImageLoader new primInstall: in roots: Roots weak: '' source: nil) == true
      ifTrue: [nil]
      ifFalse: ['acceptée par le vérificateur, refusée par le runtime']
  ]
]
Eval [
  FzVerify prepare.
  Fuzz seeds: {FzVerify seed}.
  Fuzz run: [:in | FzVerify check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        &[0, 16, 0, 0, 0, 0, 0, 0],
        &[1, 0, 0, 0, 0, 0, 0, 0],
        &[2, 0, 0, 0, 0, 0, 0, 0],
        &[0; 8],
        &[0xff; 8],
        &[0, 1, 0, 0, 0, 0, 0, 0],
    ],
    max_len: 32768,
    budget: 600_000_000,
};

const SNAPSHOT: Target = Target {
    name: "snapshot",
    // manifestes et index des snapshots d'images (st/kernel/88-imagezsnapshot.st, migration des images,
    // étape 9) : textes lus dans le magasin (non fiables) ; la lecture ne lève que ImageFormatError, un
    // manifeste accepté se réécrit en lui-même (même texte, même ID), un index accepté a autant de pages
    // que sa longueur en demande
    driver: r#"
Object subclass: FzSnapshot [
  "un manifeste, un index"
  FzSnapshot class >> seeds [
    | s h |
    s := ImageSnapshot new.
    h := String new: 64 withAll: $a.
    s parent: '0123456789abcdef'; name: 'n\o
m'; description: 'd'; date: 12; session: 'x'; digest: h; index: h; classes: h; size: 4128.
    s metaAt: 'image.contract' put: '1'.
    ^{s text. 'stindex 1
piece 5000 ' , h , ' ' , h , '
piece 0
'}
  ]
  FzSnapshot class >> check: in [
    | m r |
    m := [ImageSnapshot fromText: in id: nil] on: ImageFormatError do: [:e | e return: nil].
    m isNil ifFalse: [
      r := ImageSnapshot fromText: m text id: m id.
      r text = m text ifFalse: [^'manifeste qui ne se relit pas en lui-même']].
    r := [ImageSnapshotStore indexFromText: in] on: ImageFormatError do: [:e | e return: nil].
    r isNil ifFalse: [
      (r allSatisfy: [:pc | (pc at: 2) size = ((pc at: 1) + 4095 // 4096)]) ifFalse: [^'index incohérent']].
    ^nil
  ]
]
Eval [
  Fuzz seeds: FzSnapshot seeds.
  Fuzz run: [:in | FzSnapshot check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"stsnapshot 1\n",
        b"stindex 1\n",
        b"piece ",
        b"meta ",
        b"parent ",
        b"\\n",
        b"\\\\",
        b"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    ],
    max_len: 4096,
    budget: 200_000_000,
};

const MIGRATE: Target = Target {
    name: "migrate",
    // migration de bout en bout (st/kernel/88-imagezrecompile.st, 88-imagezcommand.st, migration des
    // images, étape 8) : la section 'objects' d'une petite image avec du code (ImageBuilder minimal et
    // Point, méthodes compilées dans l'image) ; si le vérificateur l'accepte, l'éditeur traduit le code
    // vers un contrat plus ancien, l'écrit, le relit, le ramène au contrat du runtime et recompile Point
    // depuis ses sources : seules ImageFormatError et ImageMigrationError sont permises, et l'image
    // écrite doit être saine
    driver: r#"
Object subclass: FzMigrate [
  Template := nil.
  Roots := nil.
  Seed := nil.
  Old := nil.
  FzMigrate class >> prepare [
    | b e f out |
    b := ImageBuilder minimal.
    b defineClass: 'Point' superclass: (b rootNamed: 'cls-object') ivars: #('x' 'y').
    e := ImageEditor on: (ImageHeap on: (ImageFile fromBytes: b contents)).
    #('x ^x' 'sum ^x + y' 'sel ^#(1 $a ''s'' #(2)) collect: [:v | v]' 'size2 ^x size' 'cond: a ^a > 0 ifTrue: [x] ifFalse: [y]')
      do: [:s | e compile: s in: 'Point'].
    f := ImageFile fromBytes: e imageFile contents.
    Template := f.
    Roots := f section: 'roots'.
    Seed := f section: 'objects'.
    out := WriteStream on: (String new: 20000).
    ImageContract current text splitLines do: [:l | | w |
      w := l lines.
      ((w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 3) = 'SEND_SPECIAL']]) or: [w notEmpty and: [(w at: 1) = 'quick']])
        ifFalse: [
          (w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 2) asInteger > 28]])
            ifTrue: [out nextPutAll: 'opcode '; print: (w at: 2) asInteger - 1; nextPutAll: (l copyFrom: 8 + (w at: 2) size to: l size)]
            ifFalse: [out nextPutAll: l].
          out nl]].
    Old := ImageContract fromText: out contents
  ]
  FzMigrate class >> seed [ ^Seed ]
  FzMigrate class >> allowed: x [ ^(x isKindOf: ImageFormatError) or: [x isKindOf: ImageMigrationError] ]
  FzMigrate class >> check: in [
    | f h ps bytes |
    f := ImageFile basicNew setHeader: Template header sections: OrderedCollection new.
    f section: 'objects' put: in.
    f section: 'roots' put: Roots.
    ^[h := ImageHeap on: f contract: ImageContract current.
      ps := (ImageVerifier on: h) verify.
      ps isEmpty
        ifFalse: [nil]
        ifTrue: [| e |
          e := ImageEditor on: h.
          e translateCodeTo: Old.
          bytes := e imageFile contents.
          e := ImageEditor on: (ImageHeap on: (ImageFile fromBytes: bytes)).
          e translateCode.
          e recompileClass: 'Point' translator: nil.
          bytes := e imageFile contents.
          ps := (ImageVerifier on: (ImageHeap on: (ImageFile fromBytes: bytes))) verify.
          ps isEmpty ifTrue: [nil] ifFalse: ['image migrée invalide : ' , ps first]]]
      on: Error do: [:x | (self allowed: x) ifTrue: [x return: nil] ifFalse: [x pass]]
  ]
]
Eval [
  FzMigrate prepare.
  Fuzz seeds: {FzMigrate seed}.
  Fuzz run: [:in | FzMigrate check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        &[0, 16, 0, 0, 0, 0, 0, 0],
        &[1, 0, 0, 0, 0, 0, 0, 0],
        &[2, 0, 0, 0, 0, 0, 0, 0],
        &[0; 8],
        &[0xff; 8],
        &[15, 0, 1],
        &[28, 0, 1],
        &[23, 0],
        &[20, 0, 0],
    ],
    max_len: 65536,
    budget: 2_000_000_000,
};

const CHANGELOG: Target = Target {
    name: "changelog",
    // texte d'un changelog de migration d'image (st/kernel/88-imagezmigrate.st, migration des images,
    // étapes 4, 5 et 7) : la lecture ne lève que ImageMigrationError, et le texte canonique de chaque étape se
    // relit en lui-même (même texte, même empreinte)
    driver: r#"
Eval [
  Fuzz seeds: {'step 0 1 nom
require class Point ivars x y
rename class Point Pt
add ivar Pt z at 2
replace literal Pt>>x 42 ''it''''s''
set root low-space-sem @Pt'. 'step 1 2
move method A>>b C -- commentaire
replace literal ''A class>>b'' #sym nil'. 'step 2 3 code
translate code
recompile class Pt
recompile method ''Pt class>>new''
add method Pt ''norm ^x * x + (''''a'''' size)'''. 'step 3 4 semantique
rehash collections
simulate instances Pt rebuild
simulate class Pt reset
defer instances Pt step jobs
defer class Pt reset ''remise à zéro'''}.
  Fuzz run: [:in | | log |
    log := [ImageChangelog fromText: in] on: ImageMigrationError do: [:e | nil].
    log isNil
      ifTrue: [nil]
      ifFalse: [(log steps detect: [:s | | again |
          again := ImageMigrationStep fromText: s text.
          again text ~= s text or: [again digest ~= s digest]] ifNone: [nil])
        ifNil: [nil]
        ifNotNil: [:s | 'texte canonique qui ne se relit pas : ' , s text]]]
]
"#,
    lisp: &[],
    dictionary: &[
        b"step ",
        b"require ",
        b"class ",
        b"ivar ",
        b"method ",
        b"literal ",
        b"rename ",
        b"add ",
        b"remove ",
        b"replace ",
        b"move ",
        b"set root ",
        b"absent ",
        b"migrate ",
        b"recompile ",
        b"translate code",
        b"add method ",
        b"rehash collections",
        b"simulate ",
        b"defer ",
        b"instances ",
        b"'",
        b"#",
        b"@",
        b"--",
        b" at ",
        b">>",
        b"\n",
    ],
    max_len: 256,
    budget: 50_000_000,
};

const PROXY: Target = Target {
    name: "proxy",
    // mandataires (épique #259, #266) : une suite d'envois tirée de l'entrée (receveur, sélecteur,
    // arguments, pris dans une réserve qui grandit des résultats) est jouée sur les valeurs, puis
    // sur des mandataires neutres de ces valeurs (receveur et arguments) : à chaque pas, même
    // écriture du résultat ou même classe d'erreur. Différence déclarée : l'identité (==,
    // identityHash, IdentitySet), jamais tirée.
    driver: r#"
Eval [
  | sels pool run show cyclic |
  sels := #(#size #first #last #reverse #isEmpty #notEmpty #printString #asArray #asOrderedCollection
    #negated #abs #isString #isNumber #isNil #class #copy #asString #asUppercase #sum #max
    #+ #- #* #/ #< #= #, #max: #min: #at: #includes: #indexOf: #copyWith: #add: #remove:
    #gcd: #bitAnd: #at:put: #copyFrom:to: #replaceFrom:to:with: #inject:into:).
  pool := [{3. -7. 2.5. 1 / 3. 100 factorial. 'abc'. #sym. $a. #(1 2 3) copy. (OrderedCollection withAll: #(4 5 6)).
    (Set withAll: #(1 2)). 'xyz' copy. nil. true. #(#a 'b' 3) copy}].
  show := [:v | [v printString] on: Error do: [:e | '<affichage : ' , e class name , '>']].
  "une collection qui se contient (oc at: 1 put: oc, ou par une autre) : son affichage, son égalité
   ne finissent pas ; vue sous un mandataire, le cycle se voit un niveau plus bas (le contenu est
   l'objet lui-même)"
  cyclic := nil.
  cyclic := [:v :path | ((v isKindOf: Collection) and: [v isString not])
    and: [(path anySatisfy: [:p | p == v]) or: [| p2 | p2 := path copyWith: v. v anySatisfy: [:e | cyclic value: e value: p2]]]].
  "un monde : wrap fait d'une valeur ce que voit ce monde ; rend les écritures des résultats"
  run := [:in :wrap | | vals out k next |
    vals := OrderedCollection new.
    pool value do: [:v | vals add: (wrap value: v)].
    out := OrderedCollection new.
    k := 0.
    next := [k := k + 1. k <= in size ifTrue: [(in at: k) asInteger] ifFalse: [0]].
    [k < in size and: [out size < 40]] whileTrue: [| r ri s args res |
      ri := next value \\ vals size + 1.
      r := vals at: ri.
      s := sels at: next value \\ sels size + 1.
      args := (1 to: s numArgs) collect: [:i | vals at: next value \\ vals size + 1].
      s == #inject:into: ifTrue: [args at: 2 put: [:a :b | a]].
      "différence déclarée : une égalité par identité (caractère, symbole, nil, booléen) ne voit
       pas la valeur sous son mandataire (classes lues par class, que le mandataire transmet)"
      res := ((#(#= #includes: #indexOf: #remove:) includes: s)
          and: [({r} , args asArray) anySatisfy: [:v | #(#Character #Symbol #UndefinedObject #True #False) includes: v class name]])
        ifTrue: ['<égalité par identité>']
        ifFalse: [[| x | x := r perform: s withArguments: args asArray.
          (cyclic value: r value: #()) ifTrue: [vals at: ri put: (wrap value: 0)].
          (cyclic value: x value: #())
            ifTrue: ['<cyclique>']
            ifFalse: [vals size < 60 ifTrue: [vals add: (wrap value: x)]. show value: x]]
        on: Error do: [:e | 'erreur ' , e class name]].
      out add: s printString , ' -> ' , res].
    out].
  Fuzz seeds: ({#(0 0 0 1 2 3). #(5 20 6 9 28 1 2 30 3 3). #(1 40 0 2 7 1 1 41 2 3). #(8 23 2 9 29 0 11 25 11). #(219 201 0 99)}
    collect: [:a | String withAll: (a collect: [:n | Character value: n])]).
  Fuzz run: [:in | | a b |
    a := run value: in value: [:v | v].
    b := run value: in value: [:v | (LiveObjectMirror isProxy: v) ifTrue: [v] ifFalse: [Proxy on: v]].
    a = b ifTrue: [nil] ifFalse: [| i |
      i := (1 to: (a size min: b size)) detect: [:j | (a at: j) ~= (b at: j)] ifNone: [a size min: b size].
      'divergence au pas ' , i printString , ' : ' , (i <= a size ifTrue: [a at: i] ifFalse: ['-']) , ' / ' , (i <= b size ifTrue: [b at: i] ifFalse: ['-'])]]
]
"#,
    lisp: &["proxy-"],
    dictionary: &[&[0], &[1], &[2], &[3]],
    max_len: 96,
    budget: 50_000_000,
};

const WLCOMPOSITOR: Target = Target {
    name: "wlcompositor",
    // the Wayland compositor against hostile clients (epic #616, step 11): an input is a stream of
    // requests from three test clients on the compositor (st/kernel/95-wl*.st): surfaces, buffers of
    // any size and stride, attach, damage, commit, toplevels with titles of any length, popups with
    // positioners of any values and parents, subsurfaces, regions, frame callbacks, objects
    // destroyed in any order, configure acknowledgements, raw garbage on a connection; with the
    // seat's input (pointer, buttons, keys, wheel), the shell's actions (maximize, fullscreen,
    // minimize, close, tile) and frames composed in between. Afterwards the compositor still runs,
    // no compositor error was noted (an error of the compositor's code: a client error is a protocol
    // error of that client only), every view and window belongs to a connected client, the
    // damage-only composition equals a full one; once the clients are closed, nothing of theirs is
    // left. The server is made once per VM and kept between inputs; a finding makes it again
    driver: r#"
Object subclass: FzWlc [
  | srv out clients objs r |
  World := nil.
  FzWlc class >> check: in [
    | v |
    World isNil ifTrue: [ | o s |
      o := WlHeadlessOutput width: 160 height: 100.
      s := WlServer listenOn: '/tmp/fzwlc' output: o.
      s beManual; background: 16r101010; start.
      World := {s. o}].
    v := [self new check: in world: World] on: Error do: [:e | 'error ' , e class name , ': ' , (e messageText ifNil: [''])].
    v isNil ifFalse: [self reset].
    ^v
  ]
  FzWlc class >> reset [
    World isNil ifTrue: [^self].
    [World first stop] on: Error do: [:e | e return: nil].
    World := nil
  ]
  byte [ ^r atEnd ifTrue: [0] ifFalse: [r next value] ]
  value [
    | b |
    b := self byte.
    b < 240 ifTrue: [^b - 16].
    ^{16r7FFFFFFF. -2147483648. 0. 1. 65535. 8192. 8193. -1. 4096. 100. 200. 16r1000000. 3. 4. 5. 2} at: b - 239
  ]
  text [ | n | n := self byte. n >= 250 ifTrue: [n := 5000]. n := n \\ 64 max: n // 250 * 5000. ^String new: n withAll: ('abc é' at: self byte \\ 5 + 1) ]
  pick [ ^self byte \\ 3 + 1 ]
  "an object of client k made by the input (nil: none), of an interface when given"
  objectOf: k [ | l | l := objs at: k. l isEmpty ifTrue: [^nil]. ^l at: self byte \\ l size + 1 ]
  objectOf: k named: anInterface [ | l | l := (objs at: k) select: [:o | (o at: 2) = anInterface]. l isEmpty ifTrue: [^nil]. ^(l at: self byte \\ l size + 1) first ]
  made: anId as: anInterface by: k [ (anId notNil and: [(objs at: k) size < 64]) ifTrue: [(objs at: k) add: {anId. anInterface}]. ^anId ]
  check: in world: aWorld [
    | v |
    r := ReadStream on: in.
    srv := aWorld first. out := aWorld at: 2.
    srv lock critical: [[srv log isEmpty] whileFalse: [srv log removeFirst]].
    objs := (1 to: 3) collect: [:i | OrderedCollection new].
    clients := (1 to: 3) collect: [:i | | c |
      c := WlTestClient connect: srv path.
      c roundtrip.
      c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat' 'wl_subcompositor' 'wl_data_device_manager').
      c].
    v := [self play] ensure: [clients do: [:c | [c close] on: Error do: [:e | e return: nil]]].
    v isNil ifFalse: [^v].
    ^self cleared
  ]
  play [
    | ops |
    ops := 0.
    [r atEnd or: [ops >= 48]] whileFalse: [ | k |
      ops := ops + 1.
      k := self pick.
      [self step: self byte \\ 16 client: k] on: Error do: [:e | e return: nil]].
    clients do: [:c | [c roundtrip] on: Error do: [:e | e return: nil]].
    ^self verdict
  ]
  step: op client: k [
    | c s b xs |
    c := clients at: k.
    c isClosed ifTrue: [^self].
    op = 0 ifTrue: [^self made: c surface as: 'wl_surface' by: k].
    op = 1 ifTrue: [^self made: (c buffer: self byte \\ 48 + 1 height: self byte \\ 40 + 1 color: self byte * 65793) as: 'wl_buffer' by: k].
    op = 2 ifTrue: [
      s := self objectOf: k named: 'wl_surface'. s isNil ifTrue: [^self].
      b := self objectOf: k named: 'wl_buffer'.
      c send: 'attach' to: s args: {b ifNil: [0]. self value. self value}.
      c damage: s x: self value y: self value width: self value height: self value.
      ^c commit: s].
    op = 3 ifTrue: [
      s := self objectOf: k named: 'wl_surface'. s isNil ifTrue: [^self].
      xs := c toplevel: s title: self text.
      self made: xs first as: 'xdg_surface' by: k.
      self made: (xs at: 2) as: 'xdg_toplevel' by: k.
      ^c commit: s].
    op = 4 ifTrue: [ | p par |
      s := self objectOf: k named: 'wl_surface'. s isNil ifTrue: [^self].
      p := c send: 'create_positioner' to: (c at: 'xdg_wm_base') new: 'xdg_positioner' args: #(#new).
      c send: 'set_size' to: p args: {self value. self value}.
      c send: 'set_anchor_rect' to: p args: {self value. self value. self value. self value}.
      c send: 'set_anchor' to: p args: {self byte \\ 10}.
      c send: 'set_gravity' to: p args: {self byte \\ 10}.
      c send: 'set_constraint_adjustment' to: p args: {self byte \\ 64}.
      c send: 'set_offset' to: p args: {self value. self value}.
      xs := c send: 'get_xdg_surface' to: (c at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. s}.
      par := self objectOf: k named: 'xdg_surface'.
      self made: xs as: 'xdg_surface' by: k.
      self made: (c send: 'get_popup' to: xs new: 'xdg_popup' args: {#new. par ifNil: [0]. p}) as: 'xdg_popup' by: k.
      self byte \\ 2 = 0 ifTrue: [c send: 'grab' to: ((objs at: k) last first) args: {c at: 'wl_seat'. self value}].
      ^c commit: s].
    op = 5 ifTrue: [ | sub par |
      s := self objectOf: k named: 'wl_surface'. par := self objectOf: k named: 'wl_surface'.
      (s isNil or: [par isNil]) ifTrue: [^self].
      sub := c send: 'get_subsurface' to: (c at: 'wl_subcompositor') new: 'wl_subsurface' args: {#new. s. par}.
      self made: sub as: 'wl_subsurface' by: k.
      c send: 'set_position' to: sub args: {self value. self value}.
      self byte \\ 2 = 0 ifTrue: [c send: 'set_desync' to: sub args: #()].
      ^c commit: par].
    op = 6 ifTrue: [ | o |
      o := self objectOf: k. o isNil ifTrue: [^self].
      (objs at: k) remove: o.
      ^c destroy: o first].
    op = 7 ifTrue: [ | g |
      s := self objectOf: k named: 'wl_surface'. s isNil ifTrue: [^self].
      g := c send: 'create_region' to: (c at: 'wl_compositor') new: 'wl_region' args: #(#new).
      self byte \\ 4 timesRepeat: [c send: (self byte \\ 2 = 0 ifTrue: ['add'] ifFalse: ['subtract']) to: g args: {self value. self value. self value. self value}].
      c send: (self byte \\ 2 = 0 ifTrue: ['set_opaque_region'] ifFalse: ['set_input_region']) to: s args: {g}.
      ^c destroy: g].
    op = 8 ifTrue: [s := self objectOf: k named: 'wl_surface'. s isNil ifTrue: [^self]. c frame: s. ^c commit: s].
    op = 9 ifTrue: [^self input].
    op = 10 ifTrue: [^srv lock critical: [srv composeFrame]].
    op = 11 ifTrue: [ | n bytes |
      n := self byte \\ 24.
      bytes := String new: n.
      1 to: n do: [:i | bytes at: i put: (Character value: self byte)].
      ^c connection socket send: bytes].
    op = 12 ifTrue: [xs := self objectOf: k named: 'xdg_surface'. xs isNil ifTrue: [^self]. ^c send: 'ack_configure' to: xs args: {self value}].
    op = 13 ifTrue: [ | t |
      t := self objectOf: k named: 'xdg_toplevel'. t isNil ifTrue: [^self].
      c send: (self byte \\ 2 = 0 ifTrue: ['set_title'] ifFalse: ['set_app_id']) to: t args: {self text}.
      c send: (#('set_maximized' 'unset_maximized' 'set_minimized' 'unset_fullscreen') at: self byte \\ 4 + 1) to: t args: #().
      ^c send: 'set_min_size' to: t args: {self value. self value}].
    op = 14 ifTrue: [^self shell].
    c roundtrip
  ]
  input [
    | b |
    b := self byte \\ 5.
    srv lock critical: [ | seat |
      seat := srv seat.
      b = 0 ifTrue: [seat pointerX: self byte \\ 170 y: self byte \\ 110].
      b = 1 ifTrue: [seat button: 16r110 + (self byte \\ 3) pressed: self byte \\ 2 = 0].
      b = 2 ifTrue: [seat keyName: (#('a' 'Return' 'space' 'Tab' 'Escape' 'eacute' 'F4') at: self byte \\ 7 + 1) codepoint: 97 pressed: self byte \\ 2 = 0].
      b = 3 ifTrue: [seat axisX: self value \\ 5 - 2 y: self value \\ 5 - 2].
      b = 4 ifTrue: [seat keyName: 'Alt_L' codepoint: 0 pressed: self byte \\ 2 = 0]]
  ]
  shell [
    | b |
    b := self byte \\ 6.
    srv lock critical: [ | sh w |
      sh := srv shell.
      w := sh windows isEmpty ifTrue: [nil] ifFalse: [sh windows at: self byte \\ sh windows size + 1].
      w isNil ifFalse: [
        b = 0 ifTrue: [sh maximize: w].
        b = 1 ifTrue: [sh fullscreen: w].
        b = 2 ifTrue: [sh minimize: w].
        b = 3 ifTrue: [sh restore: w].
        b = 4 ifTrue: [w close].
        b = 5 ifTrue: [sh focus: w]]]
  ]
  "nothing of the clients is left once they are closed"
  cleared [
    | tries left |
    tries := 0.
    [(srv lock critical: [srv clients isEmpty]) or: [tries >= 400]] whileFalse: [(Delay forMilliseconds: 5) wait. tries := tries + 1].
    left := srv lock critical: [
      srv clients isEmpty ifFalse: ['clients left after closing: ' , srv clients size printString] ifTrue: [
        srv stack isEmpty ifFalse: ['views left: ' , srv stack printString] ifTrue: [
          srv shell windows isEmpty ifFalse: ['windows left: ' , srv shell windows printString] ifTrue: [
            srv shell popups isEmpty ifFalse: ['popups left'] ifTrue: [nil]]]]].
    ^left ifNil: [self verdict]
  ]
  verdict [
    ^srv lock critical: [ | bad full |
      bad := srv log detect: [:l | l startsWith: 'compositor error'] ifNone: [nil].
      bad notNil ifTrue: [^'note: ' , bad].
      srv isRunning ifFalse: [^'the compositor stopped'].
      srv stack do: [:v | (srv clients includes: v client) ifFalse: [^'a view of a gone client: ' , v printString]].
      srv shell windows do: [:w | (srv clients includes: w client) ifFalse: [^'a window of a gone client: ' , w printString]].
      srv composeFrame.
      full := srv fullComposition.
      full bits = out form bits ifFalse: [^'the damage-only composition differs from a full one'].
      nil]
  ]
]
Eval [
  | seeds |
  seeds := {
    #(0 0 1 1 20 20 9 2 0 0 0 0 0 0 0 0 0 3 0 0 3 10 15).
    #(0 0 0 0 0 1 0 5 5 9 2 0 0 0 0 0 0 0 3 0 0 0 0 5 0 0 0 0 10 2 0 0 0 0 0 0 10 6 0 0 10).
    #(0 0 0 0 0 0 1 0 6 6 0 3 0 0 0 4 0 0 0 30 30 4 4 4 4 1 1 1 0 0 0 10 9 0 50 50 9 1 0 1 10 14 0 0 0 10).
    #(0 11 20 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 0 0 0 10)} collect: [:a | String fromCodePoints: a].
  FzWlc check: seeds first.
  Fuzz seeds: seeds.
  Fuzz run: [:in | FzWlc check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x00", b"\x01", b"\x02", b"\x03", b"\x04", b"\x05", b"\x09", b"\x0a", b"\x0b", b"\x0e", b"\xf0", b"\xf1",
    ],
    max_len: 512,
    budget: 2_000_000_000,
};

const WLSESSION: Target = Target {
    name: "wlsession",
    // the compositor's side of the session helper (issue #672, st/kernel/95-wlzsession.st): an input
    // is a stream of messages from a hostile st-session (helper messages of every kind with arguments
    // of any type, size and range, and raw Wire bytes), handled by a WlDrmOutput on a compositor with
    // frames composed in between. Only WaylandError may be raised; afterwards the pointer is on the
    // output (here and in the seat), the keys held are bounded, the devices are bounded, and no
    // compositor error was noted. The compositor is made once per VM; a finding makes it again
    driver: r#"
Object subclass: FzWlSession [
  | r out srv |
  World := nil.
  FzWlSession class >> check: in [
    | v |
    World isNil ifTrue: [ | o s |
      o := WlDrmOutput detachedWidth: 160 height: 100.
      s := WlServer listenOn: '/tmp/fzwls' output: o.
      s beManual; background: 16r101010; start.
      o server: s.
      World := {s. o}].
    v := [self new check: in world: World] on: Error do: [:e | 'error ' , e class name , ': ' , (e messageText ifNil: [''])].
    v isNil ifFalse: [self reset].
    ^v
  ]
  FzWlSession class >> reset [
    World isNil ifTrue: [^self].
    [World first stop] on: Error do: [:e | e return: nil].
    World := nil
  ]
  byte [ ^r atEnd ifTrue: [0] ifFalse: [r next value] ]
  value [
    | b |
    b := self byte.
    b < 200 ifTrue: [^b - 20].
    ^#(0 1 -1 767 768 16r110 16r111 16r112 1073741824 1073741825 -1073741825 100000000000 100000000001 8192 8193
       1500 -1500 750 4294967295 4294967296 1152921504606846976 30 42 16 66 100 159 160 1000 1000000) at: b - 200 \\ 30 + 1
  ]
  kinds [ ^#(#hello #output #error #flipped #active #checksum #key #button #motion #motionAbsolute #axis #device #later) ]
  argument [
    | b |
    b := self byte \\ 8.
    b = 0 ifTrue: [^self byte \\ 2 = 0].
    b = 1 ifTrue: [^String new: (self byte \\ 4 = 0 ifTrue: [300] ifFalse: [self byte \\ 16]) withAll: $d].
    b = 2 ifTrue: [^#(#added #removed #keyboard #x) at: self byte \\ 4 + 1].
    b = 3 ifTrue: [^self byte \\ 2 = 0 ifTrue: [#(#keyboard #pointer)] ifFalse: [#(1 'x')]].
    ^self value
  ]
  message [
    | op n a |
    op := self byte.
    op >= 240 ifTrue: [
      n := self byte \\ 32.
      a := String new: n.
      1 to: n do: [:i | a at: i put: (Character value: self byte)].
      ^[Wire decode: a] on: WireError do: [:e | e return: #(#garbage)]].
    a := OrderedCollection with: (self kinds at: op \\ self kinds size + 1).
    n := self byte \\ 6.
    n timesRepeat: [a add: self argument].
    ^a asArray
  ]
  check: in world: aWorld [
    | ops |
    srv := aWorld first. out := aWorld at: 2.
    r := ReadStream on: in.
    ops := 0.
    [r atEnd or: [ops >= 64]] whileFalse: [ | m |
      ops := ops + 1.
      m := self message.
      srv lock critical: [[out handle: m] on: WaylandError do: [:e | e return: nil]].
      self byte \\ 4 = 0 ifTrue: [srv lock critical: [srv composeFrame]]].
    ^self verdict
  ]
  verdict [
    ^srv lock critical: [ | bad |
      bad := srv log detect: [:l | l startsWith: 'compositor error'] ifNone: [nil].
      bad notNil ifTrue: [^'note: ' , bad].
      bad := out log detect: [:l | l startsWith: 'compositor error'] ifNone: [nil].
      bad notNil ifTrue: [^'note: ' , bad].
      ((out pointerX between: 0 and: 159) and: [out pointerY between: 0 and: 99]) ifFalse: [^'the pointer left the output'].
      ((srv seat pointerX between: 0 and: 159) and: [srv seat pointerY between: 0 and: 99]) ifFalse: [^'the seat pointer left the output'].
      out pressedKeys size > 768 ifTrue: [^'too many keys held'].
      out devices size > 64 ifTrue: [^'too many devices'].
      nil]
  ]
]
Eval [
  | seeds |
  seeds := {
    #(6 2 4 30 4 1 6 2 4 30 4 0 0).
    #(9 2 4 210 4 25 8 2 4 30 4 205 0 10 3 4 0 4 215 4 1 0).
    #(4 1 0 0 4 1 0 1 0 11 3 2 0 1 5 3 0).
    #(240 6 6 2 5 3 107 101 121 3 0)} collect: [:a | String fromCodePoints: a].
  FzWlSession check: seeds first.
  Fuzz seeds: seeds.
  Fuzz run: [:in | FzWlSession check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x00", b"\x01", b"\x04", b"\x06", b"\x07", b"\x08", b"\x0a", b"\x0b", b"\xc8", b"\xd2", b"\xf0",
    ],
    max_len: 256,
    budget: 1_000_000_000,
};

const WAYLAND: Target = Target {
    name: "wayland",
    // Wayland wire protocol (st/kernel/88-wayland.st, epic #616 step 2): an input is read as protocol
    // XML, as a message header, as a recorded transcript decoded message by message (step 3,
    // 88-waylandsim.st), and as a stream of messages decoded by a server-side and a
    // client-side connection that know a set of objects (every check a compositor makes: object,
    // opcode, version, interface of object arguments, new ids, descriptors); only WaylandError is
    // allowed, and every accepted message encodes again to bytes that decode to the same arguments
    driver: r#"
Object subclass: FzWayland [
  Protocol := nil.
  FzWayland class >> quiet: aBlock [ ^aBlock on: WaylandError do: [:e | e return: nil] ]
  "the tables cost 150 ms to read: once per campaign"
  FzWayland class >> protocol [ Protocol isNil ifTrue: [Protocol := WlProtocol standard]. ^Protocol ]
  FzWayland class >> connection: aSide [
    | c |
    c := WlConnection side: aSide protocol: self protocol.
    #(#(2 'wl_registry' 1) #(3 'wl_compositor' 6) #(4 'wl_shm' 1) #(5 'wl_surface' 6) #(6 'xdg_wm_base' 6)
      #(7 'xdg_surface' 6) #(8 'xdg_toplevel' 6) #(9 'wl_seat' 9) #(10 'wl_pointer' 9) #(11 'wl_keyboard' 9)
      #(12 'wl_output' 4) #(13 'wl_shm_pool' 2) #(14 'wl_buffer' 1) #(15 'wl_callback' 1) #(16 'xdg_positioner' 6)
      #(17 'zxdg_toplevel_decoration_v1' 1) #(18 'xdg_popup' 6) #(19 'wl_region' 1))
      do: [:o | c register: (o at: 1) as: (o at: 2) version: (o at: 3)].
    ^c
  ]
  FzWayland class >> check: in [
    | r |
    self quiet: [WlXmlReader parse: in].
    self quiet: [WlCodec header: in at: 1].
    self quiet: [(WlTranscript fromBytes: in) messagesOf: $C].
    #(#server #client) do: [:side | | c |
      c := self connection: side.
      c feed: in fds: #('fd1' 'fd2' 'fd3').
      r := self drain: c.
      r isNil ifFalse: [^r]].
    ^nil
  ]
  FzWayland class >> drain: c [
    | m n |
    n := 0.
    [n < 64 and: [(m := self quiet: [c nextBuffered]) notNil]] whileTrue: [ | bytes fds again |
      n := n + 1.
      m printString.
      bytes := WlCodec encode: m objectId spec: m spec args: m args.
      fds := ReadStream on: (WlCodec fdsOf: m spec args: m args).
      again := WlCodec decode: bytes at: 1 size: bytes size objectId: m objectId spec: m spec fds: [fds next].
      again args = m args ifFalse: [^'round trip of ' , m printString , ' gave ' , again printString]].
    ^nil
  ]
]
Eval [
  | c s seeds |
  c := FzWayland connection: #client.
  s := FzWayland connection: #server.
  seeds := OrderedCollection new.
  c send: 'get_registry' to: 1 args: #(20).
  c send: 'bind' to: 2 args: {1. 'wl_shm'. 1. 21}.
  c send: 'create_surface' to: 3 args: #(22).
  c send: 'attach' to: 5 args: #(14 0 0).
  c send: 'damage_buffer' to: 5 args: #(0 0 64 48).
  c send: 'commit' to: 5 args: #().
  c send: 'set_title' to: 8 args: #('terminal').
  c send: 'create_pool' to: 4 args: #(23 'fd' 4096).
  seeds add: c takeOutbox.
  s send: 'configure' to: 8 args: {800. 600. (String new: 8 withAll: (Character value: 1))}.
  s send: 'motion' to: 10 args: {7. -3/2. 1000}.
  s send: 'global' to: 2 args: #(1 'wl_compositor' 6).
  s send: 'error' to: 1 args: #(5 2 'bad').
  seeds add: s takeOutbox.
  c := WlConnection side: #client protocol: FzWayland protocol.
  s := WriteStream on: String new.
  s nextPutAll: WlTranscript magic.
  c send: 'get_registry' to: 1 new: 'wl_registry' args: #(#new).
  s nextPutAll: (WlTranscript frame: $C bytes: c takeOutbox fdSizes: #()).
  c send: 'bind' to: 2 new: 'wl_shm' args: {4. 'wl_shm'. 1. #new}.
  s nextPutAll: (WlTranscript frame: $C bytes: c takeOutbox fdSizes: #()).
  c send: 'create_pool' to: 3 new: 'wl_shm_pool' args: {#new. 'fd'. 4096}.
  s nextPutAll: (WlTranscript frame: $C bytes: c takeOutbox fdSizes: #(4096)).
  seeds add: s contents.
  seeds add: '<protocol name="p"><interface name="i" version="1"><request name="r"><arg name="a" type="int"/></request></interface></protocol>'.
  Fuzz seeds: seeds asArray.
  Fuzz run: [:in | FzWayland check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x00\x00\x08\x00",
        b"\x00\x00\x0c\x00",
        b"\x00\x00\x00\xff",
        b"\x01\x00\x00\x00",
        b"\x05\x00\x00\x00",
        b"wl_shm\x00\x00",
        b"<interface",
        b"&amp;",
    ],
    max_len: 1024,
    budget: 200_000_000,
};

const X11: Target = Target {
    name: "x11",
    // X11 protocol (st/kernel/88-x11.st, epic #560): an input is read as a connection setup answer,
    // an Xauthority file, a transcript, a stream of server messages (events and errors decoded with
    // every field read, replies through every reply decoder) and as property values (text, lists,
    // WM_HINTS, WM_NORMAL_HINTS and their size constraints, the window manager's EWMH struts, Motif
    // hints and _NET_WM_ICON); only X11Error is allowed
    driver: r#"
Object subclass: FzX11 [
  FzX11 class >> quiet: aBlock [ ^aBlock on: X11Error do: [:e | e return: nil] ]
  FzX11 class >> check: in [
    | r |
    self quiet: [X11Setup decode: in].
    (X11Auth fromBytes: in) credentialsFor: (X11Address parse: ':0') hostName: 'box'.
    self quiet: [X11Transcript fromBytes: X11Transcript magic , in].
    self quiet: [X11Address parse: in].
    r := X11Reader on: in.
    [r remaining >= 32] whileTrue: [ | h |
      h := r bytes: 32.
      (h at: 1) value = 1
        ifTrue: [ | n rep |
          n := (X11Reader on: h from: 5 to: 8) u32 * 4.
          n := n min: r remaining.
          rep := X11Reply on: h , (r bytes: n).
          #(#decodeProperty: #decodeTree: #decodeGeometry: #decodeWindowAttributes: #decodeAtomName: #decodeKeyboardMapping: #decodeModifierMapping:)
            do: [:sel | self quiet: [X11Connection perform: sel with: rep]]]
        ifFalse: [ | e |
          e := X11Event decode: h.
          e fieldNames do: [:f | e at: f].
          e printString. e data32. e bytes.
          e isError ifTrue: [(X11ProtocolError fromEvent: e) messageText]]].
    #(8 16 32) do: [:f | | p s |
      p := X11Property type: 31 format: f value: in bytesAfter: 0.
      p cardinals. p int32s. p strings. p textWithUtf8: 300.
      (X11WmHints fromProperty: p) ifNotNil: [:x | x input. x initialState. x isUrgent. x windowGroup].
      s := X11SizeHints fromProperty: p.
      s minSize. s maxSize. s isFixedSize.
      #(#(1 1) #(100 50) #(5000 3000) #(0 0)) do: [:wh | | c |
        c := s constrainWidth: wh first height: (wh at: 2).
        (c allSatisfy: [:v | v isInteger and: [v >= 1]]) ifFalse: [^'size hints gave ' , c printString]].
      "EWMH and Motif properties of the window manager (95-wmnet.st)"
      (WmProperties strut: p cardinals partial: p cardinals) ifNotNil: [:st | st size = 4 ifFalse: [^'strut ' , st printString]].
      WmProperties isUndecorated: p cardinals.
      self quiet: [(WmProperties icon: p cardinals side: 7 desk: 16r808080) ifNotNil: [:f |
        (f width = 7 and: [f height = 7]) ifFalse: [^'icon of ' , f width printString]]]].
    ^nil
  ]
]
Eval [
  | w |
  w := X11Writer new.
  1 to: 18 do: [:i | w u32: i * 7].
  Fuzz seeds: {X11Setup replyBase: 16r400000 mask: 16r1FFFFF root: 16r100 width: 64 height: 48 visual: 16r21 vendor: 'fz'.
    (X11Event type: #ConfigureRequest fields: {#window -> 5. #x -> -3. #width -> 9}) bytes ,
      (X11Event type: #ClientMessage fields: {#format -> 32. #window -> 1. #messageType -> 2}) bytes.
    (String with: (Character value: 1)) , (String new: 3 withAll: (Character value: 0)) , (String with: (Character value: 4)) , (String new: 43 withAll: (Character value: 0)).
    w contents}.
  Fuzz run: [:in | FzX11 check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x01\x00",
        b"\x00\x03",
        b"\xff\xff\xff\xff",
        b"\x00\x00\x00\x40",
        b"\x16\x00",
        b"\x21\x20",
        b"MIT-MAGIC-COOKIE-1",
        b"\x01\x00\x00\x00",
    ],
    max_len: 2048,
    budget: 200_000_000,
};

const NETIP: Target = Target {
    name: "netip",
    // The TCP/IP stack in Smalltalk (st/kernel/88-netip.st, 88-nettcp.st, #625-#627): an input is
    // read as an Ethernet frame, an ARP packet, an IPv4 packet, an ICMP message, a UDP datagram, a
    // DHCP and a DNS message, a TCP segment (only NetFormatError), and given to a DHCP client and a
    // resolver; what is read is written again and reads back the same, and the input given as a
    // frame (also addressed to the stack as IPv4 and as ARP) to a stack on a simulated wire never
    // raises and leaves it answering an echo; the input as a TCP segment with a right checksum
    // (to a listener and to a connection, its ports set) never raises, and the connection either
    // was reset, or took the segment in sequence, or still carries data both ways
    driver: r#"
Object subclass: FzNetIp [
  FzNetIp class >> quiet: aBlock [ ^aBlock on: NetFormatError do: [:e | nil] ]
  FzNetIp class >> check: in [
    | f a p m b w e |
    f := self quiet: [EthernetFrame fromBytes: in].
    f isNil ifFalse: [ | g |
      g := EthernetFrame fromBytes: f bytes.
      (g dst = f dst and: [g src = f src and: [g type = f type and: [(g payload copyFrom: 1 to: f payload size) = f payload]]])
        ifFalse: [^'Ethernet frame rewritten differently']].
    a := self quiet: [ArpPacket fromBytes: in].
    a isNil ifFalse: [(ArpPacket fromBytes: a bytes) bytes = a bytes ifFalse: [^'ARP rewritten differently']].
    p := self quiet: [Ipv4Packet fromBytes: in].
    p isNil ifFalse: [ | q |
      q := Ipv4Packet fromBytes: ((Ipv4Packet src: p src dst: p dst protocol: p protocol payload: p payload) ttl: p ttl; yourself) bytes.
      (q src = p src and: [q dst = p dst and: [q protocol = p protocol and: [q payload = p payload and: [q ttl = p ttl]]]])
        ifFalse: [^'IPv4 rewritten differently']].
    m := self quiet: [IcmpPacket fromBytes: in].
    self quiet: [UdpDatagram fromBytes: in src: 1 dst: 2].
    self quiet: [DnsMessage fromBytes: in].
    self quiet: [DnsMessage readName: in at: 1].
    (self quiet: [DhcpMessage fromBytes: in]) ifNotNil: [:d | | e |
      e := DhcpMessage fromBytes: d bytes.
      (e xid = d xid and: [e type = d type and: [e options size = d options size]]) ifFalse: [^'DHCP rewritten differently']].
    m isNil ifFalse: [ | n |
      n := IcmpPacket fromBytes: m bytes.
      (n type = m type and: [n code = m code and: [n ident = m ident and: [n seq = m seq and: [n data = m data]]]])
        ifFalse: [^'ICMP rewritten differently']].
    (self checkTcp: in) ifNotNil: [:problem | ^problem].
    a := IpStack mac: '52:54:00:00:00:0a'.
    a address: '10.0.0.10' prefix: 24 gateway: '10.0.0.1'.
    b := IpStack mac: '52:54:00:00:00:0b'.
    b address: '10.0.0.1' prefix: 24.
    a clock: [0]. b clock: [0].
    w := SimulatedWire new.
    w connect: a to: b.
    a receiveFrame: in.
    "the input as the answer of a DHCP server and of a name server"
    b nameServers: {a ip}.
    (b resolve: 'x.example') isDone ifTrue: [^'resolved without an answer'].
    b unconfigure.
    b startDhcp.
    w flush: 1000.
    {67 -> 68. 53 -> 49152} do: [:ports |
      b receiveFrame: (EthernetFrame dst: b mac src: a mac type: 16r0800
        payload: (Ipv4Packet src: a ip dst: 16rFFFFFFFF protocol: 17 payload: ((UdpDatagram from: ports key to: ports value data: in) bytesFrom: a ip to: 16rFFFFFFFF)) bytes) bytes].
    b address: '10.0.0.1' prefix: 24.
    in size >= 14 ifTrue: [
      #(16r0800 16r0806) do: [:t | | g |
        g := in copy.
        g primReplaceFrom: 1 to: 6 with: a mac startingAt: 1.
        NetBytes put16: g at: 13 value: t.
        a receiveFrame: g.
        a receiveFrame: (g copyFrom: 1 to: 14) , (Ipv4Packet src: b ip dst: a ip protocol: (in basicAt: 1) payload: (g copyFrom: 15 to: g size)) bytes]].
    w flush: 1000.
    a tick.
    e := b ping: '10.0.0.10'.
    w flush: 1000.
    e isAnswered ifFalse: [^'the stack stopped answering'].
    ^nil
  ]
  "the input as a TCP segment: read (and written back the same), then, with its checksum set, given
   to a listener and to an established connection"
  FzNetIp class >> checkTcp: in [
    | s t a b w l ca cb now seg rcv |
    s := self quiet: [TcpSegment fromBytes: in src: 1 dst: 2].
    s isNil ifFalse: [
      t := TcpSegment fromBytes: (s bytesFrom: 1 to: 2) src: 1 dst: 2.
      ({t srcPort. t dstPort. t seq. t ack. t flags. t window. t mss. t wscale. t data} = {s srcPort. s dstPort. s seq. s ack. s flags. s window. s mss. s wscale. s data})
        ifFalse: [^'TCP rewritten differently']].
    in size < 20 ifTrue: [^nil].
    now := 0.
    a := IpStack mac: '52:54:00:00:00:0a'. a address: '10.0.0.10' prefix: 24.
    b := IpStack mac: '52:54:00:00:00:0b'. b address: '10.0.0.1' prefix: 24.
    a clock: [now]. b clock: [now].
    a tcp secret: 1. b tcp secret: 2.
    w := SimulatedWire new. w connect: a to: b.
    l := b tcpListen: 80.
    ca := a tcpConnect: '10.0.0.1' port: 80.
    w flush: 1000.
    cb := l acceptNow.
    cb isNil ifTrue: [^'TCP: not connected'].
    rcv := cb rcvNxt.
    seg := [:bytes :dport :sport | | g |
      g := bytes copy.
      NetBytes put16: g at: 1 value: sport.
      NetBytes put16: g at: 3 value: dport.
      NetBytes put16: g at: 17 value: 0.
      NetBytes put16: g at: 17 value: (NetBytes fold: (NetBytes sum: g from: 1 to: g size initial: (TcpSegment pseudoSum: a ip dst: b ip length: g size))).
      b receiveFrame: (EthernetFrame dst: b mac src: a mac type: 16r0800 payload: (Ipv4Packet src: a ip dst: b ip protocol: 6 payload: g) bytes) bytes].
    seg value: in value: 80 value: 40000.
    seg value: in value: 80 value: ca localPort.
    "the same once more with the connection's own numbers"
    in size >= 12 ifTrue: [ | g |
      g := in copy.
      NetBytes put32: g at: 5 value: cb rcvNxt.
      NetBytes put32: g at: 9 value: cb sndNxt.
      seg value: g value: 80 value: ca localPort].
    w flush: 1000.
    1 to: 12 do: [:i | now := now + 1000. a tick. b tick. w flush: 1000].
    (cb isClosed or: [ca isClosed]) ifTrue: [^nil].
    "a segment taken in sequence (its numbers right: a forged FIN, data) moves the receiver past
     what the sender sent; nothing tells the two apart, so the data cannot be asked for then"
    (cb rcvNxt ~= rcv or: [cb ended]) ifTrue: [^nil].
    ca write: 'ping'. cb write: 'pong'.
    1 to: 12 do: [:i | now := now + 1000. a tick. b tick. w flush: 1000].
    (cb isClosed or: [ca isClosed]) ifTrue: [^nil].
    (cb receiveAvailable endsWith: 'ping') ifFalse: [^'TCP: the connection stopped carrying data'].
    (ca receiveAvailable endsWith: 'pong') ifFalse: [^'TCP: the connection stopped carrying data back'].
    ^nil
  ]
]
Eval [
  | a b ip |
  a := IpStack mac: '52:54:00:00:00:0a'.
  b := IpStack mac: '52:54:00:00:00:0b'.
  ip := Ipv4Packet src: 16r0A00000B dst: 16r0A00000A protocol: 1 payload: (IcmpPacket type: 8 code: 0 ident: 1 seq: 2 data: 'abcd') bytes.
  Fuzz seeds: {(EthernetFrame dst: a mac src: b mac type: 16r0800 payload: ip bytes) bytes.
    (EthernetFrame dst: NetBytes broadcastMac src: b mac type: 16r0806
      payload: (ArpPacket op: 1 senderMac: b mac senderIp: 16r0A00000B targetMac: (String new: 6) targetIp: 16r0A00000A) bytes) bytes.
    ip bytes.
    (IcmpPacket type: 0 code: 0 ident: 16r5354 seq: 1 data: 'xyz') bytes.
    ((DhcpMessage op: 2 xid: 7 chaddr: a mac) type: 2; address: 16r0A000001 option: 54; yourself) bytes.
    (DnsMessage query: 'x.example' id: 9) bytes.
    ((TcpSegment from: 49152 to: 80 seq: 1000 ack: 2000 flags: 16r12 window: 4000 data: 'data') mss: 1460; wscale: 2; yourself) bytesFrom: 1 to: 2.
    (TcpSegment from: 49152 to: 80 seq: 1000 ack: 2000 flags: 16r04 window: 0 data: '') bytesFrom: 1 to: 2.
    (TcpSegment from: 49152 to: 80 seq: 1000 ack: 2000 flags: 16r19 window: 100 data: 'end') bytesFrom: 1 to: 2}.
  Fuzz run: [:in | FzNetIp check: in]
]
"#,
    lisp: &[],
    dictionary: &[
        b"\x08\x00",
        b"\x08\x06",
        b"\x45\x00",
        b"\x00\x01\x08\x00\x06\x04",
        b"\x0a\x00\x00\x0a",
        b"\xff\xff\xff\xff\xff\xff",
        b"\x52\x54\x00\x00\x00\x0a",
        b"\x50\x12",
        b"\x02\x04\x05\xb4",
        b"\x01\x03\x03\x02",
    ],
    max_len: 1600,
    // an input costs about 20 million instructions with TCP (two stacks connected, then 24 timer
    // ticks); at 100 million the short campaign reported a "loop" that the input alone does not
    // redo (17 million), as for the object database's targets above
    budget: 400_000_000,
};

const WM: Target = Target {
    name: "wm",
    // the window manager against hostile clients (epic #560, step 10): an input is a stream of client
    // actions on the simulated X server, played by three connections before and while the manager
    // handles its events: windows created (any size), mapped, unmapped, destroyed; properties of
    // every kind the manager reads with arbitrary values; configure requests; root and client
    // messages about any window (clients, frames, the root, ids that do not exist); a connection
    // closed and opened again; shortcuts, keys held, pointer moves and clicks. Afterwards the
    // manager still runs, every mapped window it created is the frame of one of its clients (or its
    // popup), every client sits in its frame, and its log holds only expected notes (no error other
    // than an X11 one: its guard keeps any error to the event, so a doesNotUnderstand would only show
    // there); once the input's connections are closed, no client is left. The server and the manager
    // are made once per VM (taking the screen costs more than an input) and kept between inputs; a
    // finding makes them again for the next one
    driver: r#"
Object subclass: FzWm [
  | srv wm conns wins r |
  World := nil.
  FzWm class >> check: in [
    | v |
    World isNil ifTrue: [ | srv wm |
      srv := X11ServerSimulator listenOn: '/tmp/fzwm' width: 160 height: 100.
      wm := WindowManager on: (X11Connection openUnix: srv path).
      wm takeScreen: false.
      World := {srv. wm}].
    v := [self new check: in world: World] on: Error do: [:e | 'error ' , e class name , ': ' , (e messageText ifNil: [''])].
    v isNil ifFalse: [self reset].
    ^v
  ]
  FzWm class >> reset [
    World isNil ifTrue: [^self].
    [(World at: 2) connection close. World first close] on: Error do: [:e | e return: nil].
    World := nil
  ]
  FzWm class >> props [
    ^#('WM_NAME' '_NET_WM_NAME' 'WM_NORMAL_HINTS' 'WM_HINTS' 'WM_TRANSIENT_FOR' 'WM_PROTOCOLS' '_NET_WM_STATE'
       '_NET_WM_WINDOW_TYPE' '_NET_WM_STRUT' '_NET_WM_STRUT_PARTIAL' '_MOTIF_WM_HINTS' '_NET_WM_ICON' '_NET_WM_DESKTOP'
       '_NET_WM_USER_TIME' '_NET_WM_PID' 'WM_CLIENT_MACHINE' '_ST_WM_LAYOUT' '_NET_NUMBER_OF_DESKTOPS')
  ]
  FzWm class >> messages [
    ^#('_NET_ACTIVE_WINDOW' '_NET_CLOSE_WINDOW' '_NET_WM_STATE' '_NET_MOVERESIZE_WINDOW' '_NET_WM_MOVERESIZE'
       '_NET_WM_DESKTOP' '_NET_CURRENT_DESKTOP' '_NET_NUMBER_OF_DESKTOPS' '_NET_RESTACK_WINDOW'
       '_NET_REQUEST_FRAME_EXTENTS' 'WM_CHANGE_STATE' 'WM_PROTOCOLS')
  ]
  FzWm class >> atomValues [
    ^#('_NET_WM_WINDOW_TYPE_DOCK' '_NET_WM_WINDOW_TYPE_DIALOG' '_NET_WM_WINDOW_TYPE_DESKTOP' '_NET_WM_WINDOW_TYPE_SPLASH'
       '_NET_WM_STATE_FULLSCREEN' '_NET_WM_STATE_MAXIMIZED_VERT' '_NET_WM_STATE_MAXIMIZED_HORZ' '_NET_WM_STATE_HIDDEN'
       '_NET_WM_STATE_STICKY' '_NET_WM_STATE_ABOVE' 'WM_DELETE_WINDOW' 'WM_TAKE_FOCUS' '_NET_WM_PING')
  ]
  FzWm class >> keys [
    ^#('Alt-Tab' 'Alt-Shift-Tab' 'Alt-F4' 'Alt-F9' 'Alt-F10' 'Alt-F7' 'Alt-F8' 'Alt-Space' 'Ctrl-Alt-Right'
       'Ctrl-Alt-Shift-Left' 'Super-T' 'Super-R' 'Super-Left' 'Super-Down' 'Escape' 'Return' 'Left' 'Down')
  ]
  "the notes the manager may write about hostile clients"
  FzWm class >> expected: aNote [
    ^#('malformed' 'over budget' 'too many' 'pid ' 'X11' 'x11') anySatisfy: [:p | aNote startsWith: p]
  ]
  byte [ ^r atEnd ifTrue: [0] ifFalse: [r next value] ]
  value [
    | b |
    b := self byte.
    b < 240 ifTrue: [^b].
    ^{16rFFFFFFFF. 16r80000000. 16r7FFFFFFF. 0. 1. 16rFFFF. 65535 * 65536. 2. 3. 4. 255. 256. 16r400000. 16r100. 16r200001. 1024}
      at: b - 239
  ]
  "a window: one of the clients' windows, a frame, the root or an id that does not exist"
  target [
    | b live |
    b := self byte.
    live := wins reject: [:w | w first isClosed].
    b < 200 ifTrue: [live isEmpty ifTrue: [^0]. ^(live at: b \\ live size + 1) at: 2].
    b < 220 ifTrue: [ | cs | cs := wm clients asArray. cs isEmpty ifTrue: [^0]. ^(cs at: b \\ cs size + 1) frame].
    ^{0. 16r100. 16rFFFFFFFF. 16r1FFFFF. 16r400000. 16r7FFFFFFF} at: b \\ 6 + 1
  ]
  win [ | live | live := wins reject: [:w | w first isClosed]. live isEmpty ifTrue: [^nil]. ^live at: self byte \\ live size + 1 ]
  text [ | n | n := self byte \\ 24. ^String fromCodePoints: ((1 to: n) collect: [:i | 'aeiou rst.ÉéA' at: self byte \\ 13 + 1]) ]
  check: in world: aWorld [
    | v |
    r := ReadStream on: in.
    srv := aWorld first. wm := aWorld at: 2.
    v := [self play] ensure: [conns isNil ifFalse: [conns do: [:c | c close]]].
    v isNil ifFalse: [^v].
    ^self cleared
  ]
  "the input's clients are gone: none is left, nothing of theirs is shown"
  cleared [
    | tries left |
    tries := 0.
    [wm processEvents. wm clients isEmpty or: [tries >= 40]] whileFalse: [(Delay forMilliseconds: 5) wait. tries := tries + 1].
    wm clients isEmpty ifFalse: [^'clients left after their connections closed: ' , wm clients keys asArray printString].
    ^self verdict
  ]
  "what an earlier input left: keys and buttons held, the log, another workspace"
  play [
    | ops |
    srv keyUp: 16rFFE9 mods: 8.
    1 to: 3 do: [:b | srv release: b].
    wm processEvents.
    [wm log isEmpty] whileFalse: [wm log removeFirst].
    wm setWorkspaceCount: 4. wm switchToDesk: 0. wm processEvents.
    conns := (1 to: 3) collect: [:i | X11Connection openUnix: srv path].
    wins := OrderedCollection new.
    ops := 0.
    [r atEnd or: [ops >= 60]] whileFalse: [ops := ops + 1. self step: self byte \\ 12].
    self settle. self settle.
    ^self verdict
  ]
  settle [
    conns do: [:c | c isClosed ifFalse: [[c sync] on: X11Error do: [:e | e return: nil]]].
    wm processEvents
  ]
  conn [ ^conns at: self byte \\ 3 + 1 ]
  step: op [
    | w c |
    op = 0 ifTrue: [
      wins size < 8 ifTrue: [
        c := self conn.
        w := c createWindowIn: c root x: self byte - 128 y: self byte - 128 width: self byte * 3 + 1 height: self byte * 2 + 1 border: self byte \\ 3
          attributes: {#eventMask -> (X11Values eventMask: #(#structureNotify #propertyChange))}.
        wins add: {c. w}].
      ^self].
    w := self win.
    op = 1 ifTrue: [w isNil ifFalse: [w first mapWindow: (w at: 2)]. ^self].
    op = 2 ifTrue: [w isNil ifFalse: [w first unmapWindow: (w at: 2)]. ^self].
    op = 3 ifTrue: [w isNil ifFalse: [w first destroyWindow: (w at: 2)]. ^self].
    op = 4 ifTrue: [w isNil ifFalse: [self property: w]. ^self].
    op = 5 ifTrue: [w isNil ifFalse: [
      w first configure: (w at: 2) values: {#x -> (self value bitAnd: 16rFFFF). #y -> (self value bitAnd: 16rFFFF).
        #width -> ((self value bitAnd: 16rFFF) max: 1). #height -> ((self value bitAnd: 16rFFF) max: 1). #stackMode -> (self byte \\ 5)}]. ^self].
    op = 6 ifTrue: [^self message].
    op = 7 ifTrue: [ | k | k := self byte \\ 3 + 1.
      (conns at: k) close.
      conns at: k put: (X11Connection openUnix: srv path). ^self].
    op = 8 ifTrue: [^self key].
    op = 9 ifTrue: [
      srv pointerX: self byte \\ 170 y: self byte \\ 110.
      self byte \\ 2 = 0 ifTrue: [srv press: self byte \\ 3 + 1] ifFalse: [srv release: self byte \\ 3 + 1]. ^self].
    op = 10 ifTrue: [^self settle].
    w isNil ifFalse: [w first sendEvent: (X11Event type: #UnmapNotify fields: {#event -> w first root. #window -> (w at: 2). #fromConfigure -> false})
      to: w first root mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)) propagate: false]
  ]
  property: w [
    | c name n f data type |
    c := w first.
    name := self class props at: self byte \\ self class props size + 1.
    f := #(8 32 32 16) at: self byte \\ 4 + 1.
    type := #(31 6 4 33 41 35) at: self byte \\ 6 + 1.
    n := self byte \\ 20.
    data := f = 8
      ifTrue: [self text , (String new: n withAll: (Character value: self byte))]
      ifFalse: [(1 to: n) collect: [:i | self byte < 64
        ifTrue: [c internAtom: (self class atomValues at: self byte \\ self class atomValues size + 1)]
        ifFalse: [f = 16 ifTrue: [self value bitAnd: 16rFFFF] ifFalse: [self value]]]].
    c changeProperty: (w at: 2) atom: (c internAtom: name) type: type format: f data: data
  ]
  message [
    | c t wr |
    c := self conn.
    t := self class messages at: self byte \\ self class messages size + 1.
    wr := X11Writer new.
    5 timesRepeat: [wr u32: (self byte < 64 ifTrue: [c internAtom: (self class atomValues at: self byte \\ self class atomValues size + 1)] ifFalse: [self value])].
    c sendEvent: (X11Event type: #ClientMessage fields: {#format -> 32. #window -> self target. #messageType -> (c internAtom: t). #data -> wr contents})
      to: c root mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)) propagate: false
  ]
  key [
    | b chord |
    b := self byte.
    b >= 250 ifTrue: [^b = 250 ifTrue: [srv keyDown: 16rFFE9 mods: 0] ifFalse: [srv keyUp: 16rFFE9 mods: 8]].
    chord := self keyChord: (self class keys at: b \\ self class keys size + 1).
    chord isNil ifFalse: [srv key: (chord at: 2) mods: chord first]
  ]
  keyChord: aName [
    aName = 'Escape' ifTrue: [^{0. 16rFF1B}].
    aName = 'Return' ifTrue: [^{0. 16rFF0D}].
    aName = 'Left' ifTrue: [^{0. 16rFF51}].
    aName = 'Down' ifTrue: [^{0. 16rFF54}].
    ^WindowManager chordOf: aName
  ]
  verdict [
    | base bad |
    wm isRunning ifFalse: [^'the manager stopped'].
    bad := wm log detect: [:l | (self class expected: l) not] ifNone: [nil].
    bad isNil ifFalse: [^'note: ' , bad].
    base := wm connection setup resourceBase.
    srv root children do: [:x |
      ((wm ownerOf: x id) = base and: [x isMapped]) ifTrue: [
        ((wm clients anySatisfy: [:c | c frame = x id]) or: [wm popup notNil and: [wm popup window = x id]])
          ifFalse: [^'a mapped window of the manager without a client: ' , x id printString]]].
    wm clients do: [:c | | sw |
      sw := srv window: c window.
      sw isNil ifTrue: [^'a client whose window is gone: ' , c window printString].
      sw parent id = c frame ifFalse: [^'a client outside its frame: ' , c window printString]].
    ^nil
  ]
]
Eval [
  | seeds |
  seeds := {
    #(0 0 10 10 30 20 1 1 0 10 0 1 50 50 40 30 1 0 10 8 0 8 2 10).
    #(0 1 0 0 60 40 0 1 0 4 0 7 1 5 10 1 0 10 6 0 0 0 9 9 9 9 9 10 8 6 10).
    #(0 2 0 0 20 20 0 1 0 4 0 2 1 9 65 10 0 2 0 0 40 40 0 1 1 10 3 0 10 9 20 20 0 1 10).
    #(0 0 0 0 9 9 0 1 0 1 0 3 0 0 0 1 0 10 7 0 10 11 0 10)} collect: [:a | String fromCodePoints: a].
  "the server and the manager, fonts and frames painted once, outside the budget of the inputs"
  FzWm check: seeds first.
  Fuzz seeds: seeds.
  Fuzz run: [:in | FzWm check: in]
]
"#,
    lisp: &[],
    dictionary: &[b"\x00", b"\x01", b"\x0a", b"\x06", b"\x04", b"\xf0", b"\xfa", b"\xfb"],
    max_len: 256,
    budget: 400_000_000,
};

fn target_named(n: &str) -> &'static Target {
    match n {
        "wire" => &WIRE,
        "dbcodec" => &DBCODEC,
        "dblog" => &DBLOG,
        "dbindex" => &DBINDEX,
        "parser" => &PARSER,
        "compiler" => &COMPILER,
        "outline" => &OUTLINE,
        "grammar" => &GRAMMAR,
        "sheet" => &SHEET,
        "deck" => &DECK,
        "recipe" => &RECIPE,
        "packages" => &PACKAGES,
        "json" => &JSON,
        "typedecode" => &TYPEDECODE,
        "calendar" => &CALENDAR,
        "ics" => &ICS,
        "places" => &PLACES,
        "trashinfo" => &TRASHINFO,
        "mimedata" => &MIMEDATA,
        "desktopentry" => &DESKTOPENTRY,
        "archive" => &ARCHIVE,
        "shell" => &SHELL,
        "font" => &FONT,
        "reflector" => &REFLECTOR,
        "knownhosts" => &KNOWNHOSTS,
        "image" => &IMAGE,
        "imageheap" => &IMAGE_HEAP,
        "imageverify" => &IMAGE_VERIFY,
        "changelog" => &CHANGELOG,
        "migrate" => &MIGRATE,
        "snapshot" => &SNAPSHOT,
        "proxy" => &PROXY,
        "ir" => &IR,
        "irlink" => &IR_LINK,
        "lir" => &LIR,
        "x11" => &X11,
        "wm" => &WM,
        "netip" => &NETIP,
        "wayland" => &WAYLAND,
        "wlcompositor" => &WLCOMPOSITOR,
        "wlsession" => &WLSESSION,
        _ => panic!(
            "cible inconnue : {n} (wire dbcodec dblog dbindex parser compiler outline grammar sheet deck recipe packages json typedecode calendar ics places shell font reflector knownhosts image imageheap imageverify changelog migrate snapshot proxy ir irlink lir x11 wm netip wayland wlcompositor wlsession trashinfo mimedata desktopentry archive)"
        ),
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
fn proxy_smoke() {
    let (e, found) = campaign(&PROXY, 1, 300, 600);
    let r = report(&PROXY, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn ir_smoke() {
    let (e, found) = campaign(&IR, 1, 1000, 600);
    let r = report(&IR, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn lir_smoke() {
    let (e, found) = campaign(&LIR, 1, 1000, 600);
    let r = report(&LIR, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn irlink_smoke() {
    let (e, found) = campaign(&IR_LINK, 1, 300, 600);
    let r = report(&IR_LINK, &e, &found);
    eprintln!("{r}");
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

#[test]
fn dbindex_smoke() {
    let (e, found) = campaign(&DBINDEX, 1, 300, 600);
    let r = report(&DBINDEX, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn parser_smoke() {
    let (e, found) = campaign(&PARSER, 1, 150, 900);
    let r = report(&PARSER, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn compiler_smoke() {
    let (e, found) = campaign(&COMPILER, 1, 150, 900);
    let r = report(&COMPILER, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn outline_smoke() {
    let (e, found) = campaign(&OUTLINE, 1, 300, 900);
    let r = report(&OUTLINE, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn grammar_smoke() {
    let (e, found) = campaign(&GRAMMAR, 1, 150, 900);
    let r = report(&GRAMMAR, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn sheet_smoke() {
    let (e, found) = campaign(&SHEET, 1, 200, 900);
    let r = report(&SHEET, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn deck_smoke() {
    let (e, found) = campaign(&DECK, 1, 200, 900);
    let r = report(&DECK, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn packages_smoke() {
    let (e, found) = campaign(&PACKAGES, 1, 200, 900);
    let r = report(&PACKAGES, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn json_smoke() {
    let (e, found) = campaign(&JSON, 1, 300, 900);
    let r = report(&JSON, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn typedecode_smoke() {
    let (e, found) = campaign(&TYPEDECODE, 1, 150, 900);
    let r = report(&TYPEDECODE, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn recipe_smoke() {
    let (e, found) = campaign(&RECIPE, 1, 200, 900);
    let r = report(&RECIPE, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn calendar_smoke() {
    let (e, found) = campaign(&CALENDAR, 1, 200, 900);
    let r = report(&CALENDAR, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn ics_smoke() {
    let (e, found) = campaign(&ICS, 1, 200, 900);
    let r = report(&ICS, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn places_smoke() {
    let (e, found) = campaign(&PLACES, 1, 300, 900);
    let r = report(&PLACES, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn archive_smoke() {
    let (e, found) = campaign(&ARCHIVE, 1, 300, 900);
    let r = report(&ARCHIVE, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn mimedata_smoke() {
    let (e, found) = campaign(&MIMEDATA, 1, 300, 900);
    let r = report(&MIMEDATA, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn desktopentry_smoke() {
    let (e, found) = campaign(&DESKTOPENTRY, 1, 300, 900);
    let r = report(&DESKTOPENTRY, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn trashinfo_smoke() {
    let (e, found) = campaign(&TRASHINFO, 1, 300, 900);
    let r = report(&TRASHINFO, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn font_smoke() {
    let (e, found) = campaign(&FONT, 1, 200, 900);
    let r = report(&FONT, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn x11_smoke() {
    let (e, found) = campaign(&X11, 1, 300, 600);
    let r = report(&X11, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn netip_smoke() {
    let (e, found) = campaign(&NETIP, 1, 300, 600);
    let r = report(&NETIP, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn wayland_smoke() {
    let (e, found) = campaign(&WAYLAND, 1, 300, 600);
    let r = report(&WAYLAND, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn wlsession_smoke() {
    let (e, found) = campaign(&WLSESSION, 1, 40, 600);
    let r = report(&WLSESSION, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn wlcompositor_smoke() {
    let (e, found) = campaign(&WLCOMPOSITOR, 1, 4, 600);
    let r = report(&WLCOMPOSITOR, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn wm_smoke() {
    let (e, found) = campaign(&WM, 1, 12, 600);
    let r = report(&WM, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn reflector_smoke() {
    let (e, found) = campaign(&REFLECTOR, 1, 1500, 600);
    let r = report(&REFLECTOR, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn knownhosts_smoke() {
    let (e, found) = campaign(&KNOWNHOSTS, 1, 1500, 600);
    let r = report(&KNOWNHOSTS, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn image_smoke() {
    let (e, found) = campaign(&IMAGE, 1, 1500, 600);
    let r = report(&IMAGE, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn imageheap_smoke() {
    let (e, found) = campaign(&IMAGE_HEAP, 1, 150, 600);
    let r = report(&IMAGE_HEAP, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

/// Courte campagne déterministe : aucun constat attendu.
#[test]
fn changelog_smoke() {
    let (e, found) = campaign(&CHANGELOG, 1, 300, 600);
    let r = report(&CHANGELOG, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

/// Courte campagne déterministe : aucun constat attendu.
#[test]
fn snapshot_smoke() {
    let (e, found) = campaign(&SNAPSHOT, 1, 300, 600);
    let r = report(&SNAPSHOT, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn migrate_smoke() {
    let (e, found) = campaign(&MIGRATE, 1, 30, 600);
    let r = report(&MIGRATE, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn imageverify_smoke() {
    let (e, found) = campaign(&IMAGE_VERIFY, 1, 60, 600);
    let r = report(&IMAGE_VERIFY, &e, &found);
    eprintln!("{r}");
    assert!(found.is_empty(), "{r}");
}

#[test]
fn shell_smoke() {
    let (e, found) = campaign(&SHELL, 1, 300, 900);
    let r = report(&SHELL, &e, &found);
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
