"Base objet, étape 5 : barrière d'écriture (bit de surveillance, liste des objets écrits)"
Object subclass: DbCell [
  | v w |
  v [ ^v ]
  "setter rapide (quick) : écriture sans contexte"
  v: x [ v := x ]
  "setter ordinaire : STORE_IVAR"
  setBoth: x [ v := x. w := x ]
]

Eval [
  | c a s d db cells big old r |
  ObjectDB primDirtyCapacity < 16 ifTrue: [ObjectDB primDirtyCapacity: 64].
  ObjectDB primTakeDirty.
  "--- chaque chemin d'écriture"
  c := DbCell new.
  {c dbIsWatched. c primDbWatch: true. c dbIsWatched. c primDbWatch: true} printNl.
  c v: 1.
  {c dbIsWatched. (ObjectDB primTakeDirty collect: [:x | x == c]) asArray} printNl.
  "une seule note par écriture surveillée"
  c v: 2.
  ObjectDB primTakeDirty size printNl.
  c primDbWatch: true. c setBoth: 3.
  ((ObjectDB primTakeDirty) includes: c) printNl.
  c primDbWatch: true. c instVarAt: 2 put: 4.
  ((ObjectDB primTakeDirty) includes: c) printNl.
  a := Array new: 3.
  a primDbWatch: true. a at: 1 put: 5.
  ((ObjectDB primTakeDirty) includes: a) printNl.
  a primDbWatch: true. a from: 1 to: 3 put: 0.
  ((ObjectDB primTakeDirty) includes: a) printNl.
  s := 'abc' copy.
  s primDbWatch: true. s at: 1 put: $x.
  ((ObjectDB primTakeDirty) includes: s) printNl.
  s primDbWatch: true. s primReplaceFrom: 1 to: 2 with: 'zz' startingAt: 1.
  {s. (ObjectDB primTakeDirty) includes: s} printNl.
  "lecture : pas de note ; objet non surveillé : pas de note"
  c primDbWatch: true. c v. c primDbWatch: false. c v: 9.
  ObjectDB primTakeDirty size printNl.
  "la surveillance survit à une collecte"
  c primDbWatch: true. Smalltalk gc. c v: 10.
  ((ObjectDB primTakeDirty) includes: c) printNl.
  "SmallInteger : jamais surveillé"
  (3 primDbWatch: true) printNl.
  "débordement : -1, puis la liste repart"
  old := ObjectDB primDirtyCapacity: 2.
  (1 to: 3) do: [:i | | x | x := DbCell new. x primDbWatch: true. x v: i].
  ObjectDB primTakeDirty printNl.
  ObjectDB primTakeDirty printNl.
  ObjectDB primDirtyCapacity: old.

  "--- la base n'examine que les objets écrits"
  db := ObjectDB open: '/bar'.
  cells := (1 to: 200) collect: [:i | DbCell new v: i; yourself].
  db at: #cells put: cells asArray.
  db commit printNl.
  db encodedCount printNl.
  db := ObjectDB open: '/bar'.
  cells := db at: #cells.
  db changedObjects size printNl.
  db commit printNl.
  (cells at: 50) v: 500.
  db changedObjects size printNl.
  db commit printNl.
  db encodedCount printNl.
  ((ObjectDB open: '/bar') at: #cells) asArray size printNl.
  (((ObjectDB open: '/bar') at: #cells) at: 50) v printNl.
  "une écriture qui remet la même valeur : examinée, rien d'écrit"
  (cells at: 51) v: 51.
  {db commit. db encodedCount} printNl.
  "un nouvel objet atteint depuis un objet écrit"
  (cells at: 1) v: (DbCell new v: #neuf; yourself).
  {db commit. db encodedCount} printNl.
  ((((ObjectDB open: '/bar') at: #cells) at: 1) v) v printNl.
  "abort : seuls les objets écrits sont repris"
  (cells at: 2) v: #faux.
  (cells at: 3) setBoth: #faux.
  db abort.
  {db encodedCount. (cells at: 2) v. (cells at: 3) v} printNl.
  "après abort, les objets sont de nouveau surveillés"
  (cells at: 2) v: 22.
  {db commit. db encodedCount} printNl.

  "--- deux bases ouvertes : chacune ne voit que ses objets"
  d := ObjectDB open: '/bar2'.
  d at: #x put: (DbCell new v: 1; yourself).
  d commit.
  (d at: #x) v: 2.
  (cells at: 4) v: 44.
  {db commit. db encodedCount. d commit. d encodedCount} printNl.

  "--- liste débordée : la base compare tout"
  old := ObjectDB dirtyCapacity.
  ObjectDB dirtyCapacity: 2.
  5 to: 8 do: [:i | (cells at: i) v: i * 100].
  "(tous les objets chargés : le reste est encore en stubs)"
  {db commit. db encodedCount = db loadedCount} printNl.
  ObjectDB dirtyCapacity: old.
  ((((ObjectDB open: '/bar') at: #cells) asArray copyFrom: 4 to: 8) collect: [:x | x v]) printNl.
  db close. d close.
  db isClosed printNl
]
