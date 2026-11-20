"Vats, étape 10 : outils — champs d'une promesse, d'une référence lointaine et d'un mandataire de
 membrane pour l'inspecteur (sans rien leur transmettre) ; état des vats d'un conteneur dans
 l'outil des conteneurs ; détail de la mort d'un conteneur"
Eval [
  | i w r f p s slice |
  slice := Processor timeSlice: 0.
  i := Inspector new.
  ((i fieldsOf: (Promise fulfilled: 3)) collect: [:a | a key -> a value]) asArray printNl.
  ((i fieldsOf: (Promise broken: 'non')) collect: [:a | a key]) asArray printNl.
  w := VmWorld new.
  r := w root.
  f := (r evaluate: 'OrderedCollection new') wait.
  ((i fieldsOf: f) collect: [:a | a key]) asArray printNl.
  ((i fieldsOf: f) detect: [:a | a key = 'numéro']) value printNl.
  p := r evaluate: '3'.
  ((i fieldsOf: p) detect: [:a | a key = 'question lointaine']) value isInteger printNl.
  p wait printNl.
  ((i fieldsOf: (Membrane on: Object new) proxy) collect: [:a | a key -> a value]) asArray printNl.
  w kill.
  "outil des conteneurs"
  s := WorldSession create: 'clone' size: 16777216.
  (s world root ping) wait printNl.
  ((s infoText indexOfSubstring: 'vats : 0 exporté(s) · 1 importé(s) · 0 question(s) en attente') > 0) printNl.
  s forget.
  "mort d'un conteneur : détail lisible (un ifTrue: sur un entier est fatal dans le runtime)"
  w := VmWorld new.
  ([(w root evaluate: '1 ifTrue: [2]') wait] on: BrokenPromise do: [:e | e reason class name]) printNl.
  w deathReason printNl.
  ((w deathDetail ifNil: ['']) indexOfSubstring: 'non-boolean') > 0.
  (((w deathDetail ifNil: ['']) indexOfSubstring: 'non-boolean') > 0) printNl.
  Processor timeSlice: slice
]
