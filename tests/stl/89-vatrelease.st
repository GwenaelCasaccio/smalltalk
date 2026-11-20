"Vats, étape 5 : libération explicite (comptes d'envois et de réceptions : l'objet exporté n'est
 oublié que quand tous ses envois ont été rendus), référence libérée inutilisable, whenBroken:,
 lien mort"
Object subclass: VrProbe [ ping [ ^#pong ] ]
Eval [
  | w r o c n b got slice |
  slice := Processor timeSlice: 0.
  w := VmWorld new.
  r := w root.
  o := VrProbe new.
  "l'objet est exporté à chaque envoi ; l'enfant le garde dans une globale"
  (r evaluate: '[:x | Smalltalk at: #VrRef put: x. x ping]' with: o) wait printNl.
  (r evaluate: '[:x | x == VrRef]' with: o) wait printNl.
  w vatConnection exportCount printNl.
  "l'enfant libère sa référence : les deux envois sont rendus, l'hôte oublie l'objet"
  (r evaluate: 'VrRef release. VrRef isReleased') wait printNl.
  (r evaluate: '(VrRef ping) then: [:x | x] catch: [:e | e messageText]') wait printNl.
  (r evaluate: 'VrRef printString') wait printNl.
  w vatConnection exportCount printNl.
  "renvoyé ensuite : nouvelle exportation, nouvelle FarRef chez l'enfant"
  (r evaluate: '[:x | (x == VrRef) printString , '' '' , x isReleased printString]' with: o) wait printNl.
  w vatConnection exportCount printNl.
  "libération côté hôte d'un objet de l'enfant"
  c := (r evaluate: 'Smalltalk at: #VrColl put: OrderedCollection new') wait.
  n := (w evaluate: '(VmChannel id: 0) vatConnection exportCount').
  c release.
  c isReleased printNl.
  ([c size wait] on: BrokenPromise do: [:e | e reason messageText]) printNl.
  c release.
  ((w evaluate: '(VmChannel id: 0) vatConnection exportCount') = (n - 1)) printNl.
  "une référence libérée ne se transmet plus"
  ([(r evaluate: '[:x | x]' with: c) wait] on: BrokenPromise do: [:e | e reason messageText]) printNl.
  "whenBroken: : appelé quand le lien meurt"
  got := OrderedCollection new.
  b := (r evaluate: 'Object new') wait.
  b whenBroken: [:ref | got add: ref == b].
  w kill.
  Vat local waitIdle.
  got asArray printNl.
  b isBroken printNl.
  got := OrderedCollection new.
  b whenBroken: [:ref | got add: #deja].
  Vat local waitIdle.
  got asArray printNl.
  Processor timeSlice: slice
]
