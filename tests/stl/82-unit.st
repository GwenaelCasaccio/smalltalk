"Unités et lieur génériques (plan des domaines, étape 2) : une unité liée dans l'hôte (canonique),
 sans vat — fournit/requiert, lien à blanc, requis manquants énumérés, tout ou rien, rechargement
 avec migration, retrait"
Eval [
  | try u u2 bad inst p old |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- description' displayNl.
  u := Unit named: 'geo' source: 'Object subclass: UtPoint [
  | x y |
  UtPoint class >> x: ax y: ay [ ^self new setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay ]
  sum [ ^x + y ]
]
UtPoint subclass: UtPoint3 [ ]
Integer extend [ utDouble [ ^self * 2 ] ]'.
  u provides printNl.
  u requires printNl.
  u declaredRequires printNl.
  '--- à blanc' displayNl.
  u dryLink printNl.
  {Smalltalk includesKey: #UtPoint. 3 respondsTo: #utDouble} printNl.
  bad := Unit named: 'manque' source: 'Object subclass: UtBad [ m [ ^UtAbsent1 ] ]
"requires: Object UtAbsent1 UtAbsent2"'.
  bad declaredRequires printNl.
  bad dryLink printNl.
  (try value: [bad link]) displayNl.
  (Smalltalk includesKey: #UtBad) printNl.
  (Unit named: 'syntaxe' source: 'Object subclass: UtSyn [ m [ ^ ] ]') dryLink size printNl.
  (try value: [(Unit named: 'eval' source: 'Eval [ 3 ]') link]) displayNl.
  '--- lien' displayNl.
  inst := u link.
  inst printNl.
  inst classNames printNl.
  inst extensionNames printNl.
  p := (Smalltalk at: #UtPoint) x: 3 y: 4.
  {p sum. 21 utDouble. (Smalltalk at: #UtPoint3) superclass == (Smalltalk at: #UtPoint)} printNl.
  "déjà là : le même nom ne se lie pas deux fois"
  (try value: [u link]) displayNl.
  '--- rechargement : une variable de plus, une méthode retirée, une extension changée' displayNl.
  u2 := Unit named: 'geo' source: 'Object subclass: UtPoint [
  | x y z |
  UtPoint class >> x: ax y: ay [ ^self new setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay. z := 0 ]
  z [ ^z ]
  norm1 [ ^x abs + y abs ]
]
UtPoint subclass: UtPoint3 [ ]
Integer extend [ utDouble [ ^self * 20 ] ]'.
  old := Smalltalk at: #UtPoint.
  (inst reload: u2) == inst.
  {(Smalltalk at: #UtPoint) == old. p norm1. p z. p respondsTo: #sum. 21 utDouble} printNl.
  '--- un rechargement qui échoue ne change rien' displayNl.
  (try value: [inst reload: (Unit named: 'geo' source: 'Object subclass: UtPoint [ | x y z | norm1 [ ^x + ] ]')]) displayNl.
  {p norm1. 21 utDouble. p respondsTo: #z} printNl.
  '--- retrait' displayNl.
  inst unlink.
  {Smalltalk includesKey: #UtPoint. Smalltalk includesKey: #UtPoint3. 3 respondsTo: #utDouble. p norm1} printNl.
  inst classNames printNl
]
