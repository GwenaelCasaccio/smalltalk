"Vats légers (plan des vats légers, étape 3) : vats dans la même VM et le même tas, chacun avec sa
 file de tours et son processus ; mêmes promesses et même E strict que les vats lointains ; envoi =
 dépôt dans la file de l'autre, sans Wire (immuables tels quels, chaînes et tableaux copiés comme
 entre VM, le reste en référence : LightRef)"
Object subclass: LvCounter [
  | n log |
  n [ ^n ifNil: [0] ]
  incr [ n := self n + 1. ^n ]
  add: x [ n := self n + x. ^n ]
  log [ ^log ifNil: [log := OrderedCollection new] ]
  note: x [ self log add: x. ^x ]
  vatName [ ^Vat current name ]
  slow: x [ (Delay forMilliseconds: 5) wait. ^x ]
  waitInside: p [ ^p wait ]
  fail [ ^1 / 0 ]
  echo: x [ ^x ]
  apply: aRef [ ^aRef incr ]
  forkName [ | s r | s := Semaphore new. [r := Vat current name. s signal] fork. s wait. ^r ]
]
Eval [
  | v w c c2 p o e k ref q order vs |
  Processor timeSlice: 0.
  v := Vat light: 'b'.
  '--- création et envois' displayNl.
  c := (v run: [LvCounter new]) wait.
  {LightRef isLightRef: c. c isBroken. c printString} printNl.
  (c incr; incr; incr) wait printNl.
  c vatName wait printNl.
  Vat current name printNl.
  (c add: 10) wait printNl.
  "ordre : messages d'une même référence remis dans l'ordre d'envoi"
  order := (1 to: 20) collect: [:i | c note: i].
  (Promise all: order) wait printNl.
  c log asArray wait printNl.
  '--- pipelining : messages à une promesse pas encore résolue' displayNl.
  p := v run: [LvCounter new].
  (p add: 5; add: 6; incr) wait printNl.
  ((v run: [LvCounter new]) add: 2) wait printNl.
  '--- ce qui passe la frontière' displayNl.
  (c echo: {1. $a. 'b'. #c. nil. true. #[1 2]. {2. {3}}}) wait printNl.
  o := OrderedCollection new.
  ref := (c echo: o) wait.
  (ref == o) printNl.
  k := (v run: [OrderedCollection new]) wait.
  (LightRef isLightRef: k) printNl.
  ((c echo: k) wait == k) printNl.
  (v run: [ | x | x := OrderedCollection new. x add: 1. x]) wait size wait printNl.
  "un objet de ce vat passé à l'autre : une référence chez lui, les messages reviennent ici"
  c2 := LvCounter new.
  (c apply: c2) wait printNl.
  c2 n printNl.
  "une promesse en argument : l'autre en reçoit une à lui, résolue avec la valeur"
  q := PromiseResolver new.
  p := c echo: q promise.
  q resolve: 41.
  p wait printNl.
  '--- erreurs' displayNl.
  e := [c fail wait] on: BrokenPromise do: [:x | x reason].
  {e class name. e messageText} printNl.
  e := [c frobnicate wait] on: BrokenPromise do: [:x | x reason class name].
  e printNl.
  (c fail catch: [:x | #rattrape]) wait printNl.
  '--- E strict dans un vat léger' displayNl.
  q := PromiseResolver new.
  e := [(c waitInside: q promise) wait] on: BrokenPromise do: [:x | x reason messageText].
  e printNl.
  '--- rappels dans le vat qui les inscrit, processus créés dans un vat' displayNl.
  vs := (v run: [ | r |
    r := PromiseResolver new.
    r resolve: 1.
    (r promise then: [:x | Vat current name]) ]) wait.
  vs printNl.
  c forkName wait printNl.
  '--- vats légers entre eux' displayNl.
  w := Vat light: 'c'.
  k := (w run: [LvCounter new]) wait.
  "c (dans b) reçoit k (dans c) : il l'utilise par sa référence"
  (c apply: k) wait printNl.
  k n wait printNl.
  "un tableau de références : chacune garde son propriétaire"
  ((c echo: {k. c}) wait collect: [:x | x == k or: [x == c]]) printNl.
  '--- arrêt' displayNl.
  ref := nil.
  c whenBroken: [:r | ref := #rompue].
  v stop.
  v waitIdle.
  Vat current waitIdle.
  ref printNl.
  c isBroken printNl.
  ([(c add: 1) wait] on: BrokenPromise do: [:x | x reason class name]) printNl.
  ([(v run: [1]) wait] on: BrokenPromise do: [:x | x reason class name]) printNl.
  (k incr) wait printNl.
  '--- avec un conteneur (vats lointains)' displayNl.
  w := VmWorld new.
  k := (Vat light: 'd') run: [LvCounter new].
  k := k wait.
  "une référence légère offerte à l'enfant : ses messages passent par l'hôte, puis par le vat léger"
  w offer: k.
  (w root evaluate: '(Vat parent add: 5) then: [:x | x + 1]') wait printNl.
  k n wait printNl.
  "une FarRef passée à un vat léger : utilisable telle quelle"
  ((Vat light: 'e') run: [ (w root evaluate: '6 * 7') ]) wait printNl.
  w kill.
  '--- objet d''amorce (comme VmWorld>>root)' displayNl.
  v := Vat light: 'f'.
  (v rootRef ping) wait printNl.
  (v rootRef evaluate: '#(1 2 3) inject: 0 into: [:a :x | a + x]') wait printNl.
  "contre la vue du vat (VatView standard) : Vat n'y est pas"
  ([(v rootRef evaluate: 'Vat current name') wait] on: BrokenPromise do: [:x | x reason class name]) printNl.
  (v rootRef at: 'Array') wait printNl.
  (v rootRef at: 'Smalltalk') wait printNl
]
