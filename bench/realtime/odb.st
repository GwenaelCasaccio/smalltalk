"Base objet : mesures en temps réel et en instructions de la VM (premier jeu de bancs pour
 chercher les goulots d'étranglement). Lancer :
   ./target/release/st --compiler lisp bench/realtime/odb.st
 Écrit dans $ST_BENCH_DIR (par défaut /tmp/st-bench-odb, retiré à la fin). $ODB_SCALE (1 par
 défaut) multiplie les tailles ; $ODB_ONLY (ex. 'load dictionary') ne lance que ces sections
 (create update load refresh dictionary list maintenance reference) ; $ODB_PROFILE=1 ajoute le
 profil (Profiler spyOn:) de chaque mesure, coûts propres les plus lourds. Chaque ligne : temps réel (ms), instructions de la VM, et le coût
 par unité (µs et instructions). Les objets : OdbItem (4 champs : nom, nombre, étiquettes, suivant)."

Object subclass: OdbItem [
  | name n tags next |
  name [ ^name ] name: s [ name := s ]
  n [ ^n ] n: i [ n := i ]
  tags [ ^tags ] tags: a [ tags := a ]
  next [ ^next ] next: o [ next := o ]
]

Object subclass: OdbBench [
  | dir scale db only profile |
  OdbBench class >> run [ ^self new run ]

  instructions [ ^Fs primSys: 74 a: '' b: '' ]
  "mesure d'un bloc : affiche temps, instructions, et par unité ; rend la valeur du bloc"
  measure: label units: k do: aBlock [
    | t0 i0 t i v |
    Smalltalk gc.
    t0 := Delay clock. i0 := self instructions.
    profile
      ifTrue: [| r | r := Profiler spyOn: aBlock. v := r value. i := self instructions - i0. t := Delay clock - t0.
        Transcript showCr: (r reportTop: 12 threshold: 1000)]
      ifFalse: [v := aBlock value. i := self instructions - i0. t := Delay clock - t0].
    Transcript showCr: (label , (String new: (46 - label size max: 1) withAll: $ )) ,
      (t // 1000) printString , ' ms ' ,
      (i // 1000000) printString , ' M instr  — ' ,
      (t // (k max: 1)) printString , ' µs, ' ,
      (i // (k max: 1)) printString , ' instr / unité (' , k printString , ')'.
    ^v
  ]
  section: s [ Transcript cr; showCr: '== ' , s ]

  setUp [
    dir := (Fs getenv: 'ST_BENCH_DIR') ifNil: ['/tmp/st-bench-odb'].
    scale := ((Fs getenv: 'ODB_SCALE') ifNil: ['1']) asNumber.
    only := (Fs getenv: 'ODB_ONLY') ifNotNil: [:o | o substrings collect: [:w | w asSymbol]].
    profile := (Fs getenv: 'ODB_PROFILE') = '1'.
    (Fs exists: dir) ifTrue: [rm tree: dir].
    Fs mkdir: dir
  ]
  path: name [ ^dir , '/' , name ]
  "nouvelle base (une par scénario)"
  fresh: name [ ^ObjectDB open: (self path: name) ]
  "fermée puis rouverte : session neuve, rien de chargé"
  reopen: name [ db close. ^db := ObjectDB open: (self path: name) ]
  item: i [ ^OdbItem new name: 'item ' , i printString; n: i; tags: #(#a #b); yourself ]
  chain: k [
    | head x |
    head := x := self item: 1.
    2 to: k do: [:i | | y | y := self item: i. x next: y. x := y].
    ^head
  ]
  walk: head [ | x s | s := 0. x := head. [x == nil] whileFalse: [s := s + x n. x := x next]. ^s ]

  run [
    self setUp.
    #(#reference #create #update #load #refresh #dictionary #list #maintenance) do: [:sel |
      (only isNil or: [only includes: sel]) ifTrue: [self perform: sel]].
    (db notNil and: [db isClosed not]) ifTrue: [db close].
    rm tree: dir.
    Transcript cr; showCr: 'fini'
  ]

  "--- référence : le coût des tables de hachage (la session en tient plusieurs par objet chargé)"
  reference [
    | d os |
    self section: 'référence (Smalltalk seul)'.
    os := (1 to: 4000) collect: [:i | Object new].
    self measure: 'Dictionary at:put: (clés entières)' units: 4000 do: [d := Dictionary new. 1 to: 4000 do: [:i | d at: i put: i]].
    self measure: 'Dictionary at:' units: 4000 do: [1 to: 4000 do: [:i | d at: i]].
    self measure: 'IdentityDictionary at:put:' units: 4000 do: [d := IdentityDictionary new. os do: [:o | d at: o put: o]].
    self measure: 'IdentityDictionary at:' units: 4000 do: [os do: [:o | d at: o]].
    self measure: 'boucle do: vide' units: 4000 do: [os do: [:o | o]]
  ]

  "--- écriture d'objets neufs"
  create [
    | k |
    self section: 'création'.
    k := 1000 * scale.
    db := self fresh: 'create'.
    self measure: 'commit de ' , k printString , ' objets neufs (1 tx)' units: k do: [
      db transaction: [db at: #chain put: (self chain: k)]].
    self measure: '100 tx de 10 objets neufs' units: 1000 do: [
      1 to: 100 do: [:t | db transaction: [db at: t put: (self chain: 10)]]].
    self measure: '100 tx d''un objet neuf' units: 100 do: [
      1 to: 100 do: [:t | db transaction: [db at: t put: (self item: t)]]].
    self measure: '100 tx vides (begin + commit)' units: 100 do: [
      1 to: 100 do: [:t | db transaction: []]]
  ]

  "--- modification d'objets déjà rangés"
  update [
    | k head |
    self section: 'modification'.
    k := 1000 * scale.
    db := self fresh: 'update'.
    db transaction: [db at: #chain put: (self chain: k)].
    head := db at: #chain.
    self walk: head.
    self measure: '100 tx : 1 champ (' , k printString , ' chargés)' units: 100 do: [
      1 to: 100 do: [:t | db transaction: [head n: t]]].
    self measure: '10 tx : 100 champs' units: 1000 do: [
      1 to: 10 do: [:t | db transaction: [| x | x := head. 1 to: 100 do: [:j | x n: j + t. x := x next]]]].
    self measure: '1 tx : tous les champs (' , k printString , ')' units: k do: [
      db transaction: [| x | x := head. [x == nil] whileFalse: [x n: x n + 1. x := x next]]].
    self measure: 'commit sans changement (' , k printString , ' chargés)' units: 100 do: [
      1 to: 100 do: [:t | db transaction: [head n]]]
  ]

  "--- ouverture et chargement paresseux"
  load [
    | k |
    self section: 'ouverture et chargement'.
    k := 1000 * scale.
    db := self fresh: 'load'.
    db transaction: [db at: #chain put: (self chain: k)].
    1 to: 200 do: [:t | db transaction: [db at: t put: (self item: t)]].
    db close.
    self measure: 'ouverture (201 commits, sans point de reprise)' units: 201 do: [
      db := ObjectDB open: (self path: 'load')].
    db checkpoint.
    db close.
    self measure: 'ouverture (avec point de reprise)' units: 1 do: [
      db := ObjectDB open: (self path: 'load')].
    self measure: 'parcours à froid de ' , k printString , ' objets' units: k do: [
      self walk: (db at: #chain)].
    self measure: 'parcours à chaud' units: k do: [self walk: (db at: #chain)].
    self measure: 'éviction de tout' units: k do: [db evict].
    self measure: 'parcours après éviction' units: k do: [self walk: (db at: #chain)].
    db close.
    db := ObjectDB open: (self path: 'load').
    self measure: '200 lectures de clés à froid (1 objet chacune)' units: 200 do: [
      1 to: 200 do: [:t | (db at: t) n]]
  ]

  "--- coût du begin (refresh) et de l'abort selon ce qui est chargé"
  refresh [
    | k head other |
    self section: 'refresh, abort, autres sessions'.
    k := 1000 * scale.
    db := self fresh: 'refresh'.
    db transaction: [db at: #chain put: (self chain: k)].
    head := db at: #chain.
    self walk: head.
    self measure: '100 begin + abort (' , k printString , ' chargés, sans écrit)' units: 100 do: [
      1 to: 100 do: [:t | db begin. db abort]].
    self measure: '100 begin + 10 écritures + abort' units: 100 do: [
      1 to: 100 do: [:t | | x | db begin. x := head. 1 to: 10 do: [:j | x n: 0. x := x next]. db abort]].
    other := ObjectDB openUnshared: (self path: 'refresh').
    other at: #chain.
    self walk: (other at: #chain).
    self measure: '50 commits d''ici puis refresh de l''autre' units: 50 do: [
      1 to: 50 do: [:t | db transaction: [head n: t]. other refresh]].
    other close
  ]

  "--- B+arbre"
  dictionary [
    | k d s |
    self section: 'PersistentDictionary'.
    k := 10000 * scale.
    db := self fresh: 'dict'.
    db transaction: [db at: #d put: PersistentDictionary new].
    self measure: k printString , ' insertions (tx de 100)' units: k do: [
      1 to: k // 100 do: [:b | db transaction: [| d0 | d0 := db at: #d.
        (b - 1) * 100 + 1 to: b * 100 do: [:i | d0 at: i put: 'valeur ' , i printString]]]].
    self measure: k printString , ' insertions en mémoire (sans base)' units: k do: [
      d := PersistentDictionary new. 1 to: k do: [:i | d at: i put: 'valeur ' , i printString]].
    self reopen: 'dict'.
    s := 0.
    self measure: '1000 recherches à froid' units: 1000 do: [
      1 to: 1000 do: [:j | s := s + ((db at: #d) at: j * 7919 \\ k + 1) size]].
    self measure: '1000 recherches à chaud' units: 1000 do: [
      1 to: 1000 do: [:j | s := s + ((db at: #d) at: j * 7919 \\ k + 1) size]].
    self measure: '100 tx : 1 mise à jour' units: 100 do: [
      1 to: 100 do: [:j | db transaction: [(db at: #d) at: j * 31 \\ k + 1 put: 'neuf']]].
    self reopen: 'dict'.
    self measure: 'parcours complet à froid' units: k do: [
      (db at: #d) keysAndValuesDo: [:key :v | s := s + 1]]
  ]

  "--- liste comptée"
  list [
    | k s |
    self section: 'PersistentList'.
    k := 5000 * scale.
    db := self fresh: 'list'.
    db transaction: [db at: #l put: PersistentList new].
    self measure: k printString , ' ajouts (tx de 100)' units: k do: [
      1 to: k // 100 do: [:b | db transaction: [| l | l := db at: #l. 1 to: 100 do: [:i | l add: (self item: i)]]]].
    self reopen: 'list'.
    s := 0.
    self measure: '500 at: à froid' units: 500 do: [
      1 to: 500 do: [:j | s := s + ((db at: #l) at: j * 7919 \\ k + 1) n]].
    self measure: '500 at: à chaud' units: 500 do: [
      1 to: 500 do: [:j | s := s + ((db at: #l) at: j * 7919 \\ k + 1) n]]
  ]

  "--- entretien"
  maintenance [
    | p |
    self section: 'entretien'.
    db close.
    p := self path: 'dict'.
    self measure: 'stats: (dict)' units: 1 do: [ObjectDB stats: p].
    self measure: 'verify: (dict)' units: 1 do: [ObjectDB verify: p].
    self measure: 'compact: (dict)' units: 1 do: [ObjectDB compact: p].
    self measure: 'backup: (dict)' units: 1 do: [ObjectDB backup: p to: (self path: 'dict-copie')].
    db := ObjectDB open: p.
    self measure: 'checkpoint (dict)' units: 1 do: [db checkpoint]
  ]
]

Eval [ OdbBench run ]
