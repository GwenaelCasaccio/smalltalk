"Base objet serveur, étape 1 (#285) : index des versions sur disque (DbPageStore), points de
 reprise incrémentaux, ouverture sans relire l'index, mémoire du delta, ancien format"
Object subclass: IdxBox [ | v | v [ ^v ] v: x [ v := x ] ]

Eval [
  | ps ps2 mk big ks raw db v b0 ready go out p w infos body old r i0 cp swap |
  "--- magasin de pages seul"
  Fs mkdir: '/ps'.
  ps := DbPageStore on: '/ps'.
  {ps isEmpty. ps size. ps recordAt: 0. ps recordAt: 5. ps height} printNl.
  mk := [:oid :c | DbLogRecord oid: oid prev: c - 1 segment: 1 offset: oid \\ 1000 size: 7 commit: c].
  (ps write: ({0. 1. 255. 256. 1000} collect: [:o | mk value: o value: 3])) printNl.
  {ps size. ps height. (ps recordAt: 255) offset. (ps recordAt: 256) commit. (ps recordAt: 1) prev. ps recordAt: 2. ps recordAt: 257} printNl.
  "oids sur 64 bits : l'arbre grandit d'un niveau à chaque dépassement, sans falaise"
  big := {16777215. 16777216. 1099511627776. (2 raisedTo: 62) - 1}.
  ps write: (big collect: [:o | mk value: o value: 4]).
  {ps size. ps height. big collect: [:o | (ps recordAt: o) commit]. (ps recordAt: 255) commit. ps recordAt: 16777217} printNl.
  "une version réécrite remplace l'ancienne"
  ps write: {mk value: 256 value: 9}.
  {ps size. (ps recordAt: 256) commit} printNl.
  "parcours par oid croissant"
  ks := OrderedCollection new.
  ps keysAndValuesDo: [:k :x | ks add: k].
  ks asArray printNl.
  "oid démesuré, négatif, valeur trop large : DbError, rien n'est changé"
  ([ps write: {mk value: (2 raisedTo: 64) value: 1}] on: DbError do: [:e | e messageText]) printNl.
  ([ps write: {mk value: -1 value: 1}] on: DbError do: [:e | e messageText]) printNl.
  ([ps write: {mk value: 3 value: 1. DbLogRecord oid: 4 prev: 0 segment: (2 raisedTo: 40) offset: 0 size: 1 commit: 1}]
    on: DbError do: [:e | e messageText]) printNl.
  {ps size. ps height. ps recordAt: 3. (ps recordAt: 256) commit} printNl.
  "chaque page relue, sommes vérifiées : {nœuds. oids}"
  ps verify printNl.
  "cache borné"
  ps2 := DbPageStore on: '/ps'.
  ps2 root: ps root height: ps height count: ps size.
  ps2 cacheLimit: 4.
  ps2 keysAndValuesDo: [:k :x | x].
  {ps2 cachedPages. (ps2 recordAt: 1000) offset} printNl.
  "page abîmée (feuille des oids 0 à 255, écrite la première) : DbError, jamais une version fausse"
  raw := Fs read: '/ps/pages-000001'.
  raw at: 30 put: (Character value: ((raw at: 30) value bitXor: 1)).
  Fs write: '/ps/pages-000001' with: raw.
  ps2 := DbPageStore on: '/ps'.
  ps2 root: ps root height: ps height count: ps size.
  ([ps2 recordAt: 1] on: DbError do: [:e | e messageText]) printNl.
  (ps2 recordAt: 16777216) commit printNl.
  ([ps2 verify] on: DbError do: [:e | e messageText]) printNl.

  "--- base : point de reprise incrémental, ouverture sans relire l'index"
  old := ObjectDB checkpointEvery.
  ObjectDB checkpointEvery: nil.
  db := ObjectDB open: '/idx'.
  db transaction: [1 to: 600 do: [:i | db at: i put: (IdxBox new v: i; yourself)]].
  {db oidCount. db deltaSize. db pageStore size} printNl.
  db checkpoint.
  {db deltaSize. db pageStore size = db oidCount. db commitsInMemory} printNl.
  "un objet changé : une feuille et le chemin jusqu'à la racine, pas tout l'index"
  b0 := db pageStore bytesOnDisk.
  db transaction: [(db at: 300) v: -300].
  {db deltaSize. (db latestRecord: (db oidOf: (db at: 300))) commit} printNl.
  db checkpoint.
  {db pageStore bytesOnDisk - b0. DbPageStore leafBytes + (db pageStore height * DbPageStore innerBytes)} printNl.
  db close.
  v := ObjectDB read: '/idx'.
  {v deltaSize. v oidCount. v log usedStart notNil. (v at: 300) v. (v at: 7) v} printNl.
  v close.

  "--- une session d'avant le point de reprise lit encore son instantané"
  db := ObjectDB open: '/idx'.
  ready := Semaphore new. go := Semaphore new. out := OrderedCollection new.
  p := [out add: (db at: 300) v. ready signal. go wait.
    out add: (db at: 400) v.
    db transaction: [out add: (db at: 400) v].
    ready signal] fork.
  ready wait.
  db transaction: [(db at: 400) v: 4000].
  db checkpoint.
  "la version 400 reste en mémoire pour la session du processus (instantané d'avant)"
  {db deltaSize > 0. db commitsInMemory > 0} printNl.
  go signal. ready wait.
  [p isTerminated] whileFalse: [Processor yield].
  out asArray printNl.
  "plus aucune session ne la lit : oubliée au point de reprise suivant"
  db transaction: [(db at: 401) v: 1].
  db checkpoint.
  {db deltaSize. db commitsInMemory. (db at: 400) v} printNl.
  (ObjectDB verify: '/idx') isOk printNl.
  db close.

  "--- ancien format ODBIDX1 : lu (versions dans le delta), réécrit en ODBIDX2 au point de reprise suivant"
  db := ObjectDB open: '/old'.
  db transaction: [db at: #a put: (IdxBox new v: 'ancien'; yourself). db at: #b put: 2].
  w := DbWriter new.
  w raw: 'ODBIDX1' , (String with: (Character value: 10)).
  w varint: db lastCommit; varint: db log segments last; varint: db log endSize; varint: db nextOid.
  infos := db schema infos.
  w varint: infos size.
  infos do: [:i |
    w varint: i id; string: i className; varint: i fieldNames size.
    i fieldNames do: [:f | w string: f].
    w varint: i format].
  w varint: db oidCount.
  db latestRecordsDo: [:oid :x | w varint: oid; varint: x commit; varint: x prev; varint: x segment; varint: x offset; varint: x size].
  body := w contents.
  Fs write: db generationDirectory , '/index-' , (ObjectDB pad: db lastCommit width: 10) with: body , (DbLog sha256: body).
  db close.
  db := ObjectDB open: '/old'.
  {db log usedStart notNil. db deltaSize = db oidCount. db pageStore size. (db at: #a) v} printNl.
  db checkpoint.
  r := Fs read: db generationDirectory , '/' , db checkpointNames first.
  {db deltaSize. db pageStore size = db oidCount. r copyFrom: 1 to: 7} printNl.
  db close.
  db := ObjectDB open: '/old'.
  {db deltaSize. (db at: #a) v. db at: #b} printNl.
  db close.

  "--- verify : page de l'index abîmée signalée, la base s'ouvre (index lu à la demande)"
  raw := Fs read: '/idx/pages-000001'.
  raw at: raw size put: (Character value: ((raw at: raw size) value bitXor: 1)).
  Fs write: '/idx/pages-000001' with: raw.
  ((ObjectDB verify: '/idx') problems select: [:x | x startsWith: 'index']) asArray printNl.
  v := ObjectDB read: '/idx'.
  ([(v at: 5) v] on: DbError do: [:e | e messageText]) printNl.
  v close.

  "--- défauts trouvés par le fuzz (cible dbindex) : formes forgées dans un point de reprise.
   Tenue de la racine d'une classe inconnue : DbError (c'était doesNotUnderstand: #value) ; objets
   d'une classe disparue : la recherche de la classe n'est pas refaite pour chacun (elle triait toutes
   les classes du système à chaque objet)"
  db := ObjectDB open: '/forge'.
  db transaction: [db at: #l put: ((1 to: 50) collect: [:k | IdxBox new v: k; yourself]) asArray].
  db checkpoint.
  db close.
  "remplace un nom par un autre de même longueur, partout"
  swap := [:t :a :b | | i c |
    c := t copy.
    [(i := c indexOfSubstring: a) > 0] whileTrue: [c primReplaceFrom: i to: i + a size - 1 with: b startingAt: 1].
    c].
  cp := '/forge/' , db checkpointNames first.
  raw := Fs read: cp.
  body := raw copyFrom: 1 to: raw size - 32.
  body := swap value: body value: 'IdxBox' value: 'IdxBoZ'.
  Fs write: cp with: body , (DbLog sha256: body).
  v := ObjectDB read: '/forge'.
  "temps virtuel (l1 = 2) : sans les contrôles de ST_GC_VERIFY (CLOCK_HIDE)"
  i0 := Fs primSys: 74 a: 'tv' b: ''.
  r := (v at: #l) collect: [:x | x class name].
  {r size. r first. (Fs primSys: 74 a: 'tv' b: '') - i0 < 300000000} printNl.
  v close.
  body := swap value: body value: 'DbRoot' value: 'DbRooZ'.
  Fs write: cp with: body , (DbLog sha256: body).
  v := ObjectDB read: '/forge'.
  ([v root] on: DbError do: [:e | e messageText]) printNl.
  ([v at: #l] on: DbError do: [:e | e messageText]) printNl.
  v close.
  "numéro de forme démesuré (point de reprise forgé) : DbError, pas de tableau démesuré"
  ([DbSchema new add: (DbClassInfo id: 241172479 className: 'X' fieldNames: #() format: 0)] on: DbError do: [:e | e messageText]) printNl.
  ([DbSchema new add: (DbClassInfo id: 4000 className: 'X' fieldNames: #() format: 0); size] on: DbError do: [:e | e messageText]) printNl.
  ObjectDB checkpointEvery: old
]
