"SEND_SPECIAL (st/30-interp.lisp, op-h-send-special) : envoi des sélecteurs courants (at: at:put:
 size basicAt: basicAt:put: basicSize class \\ // bitAnd: bitOr: bitXor: bitShift:) avec un chemin
 rapide : la primitive que la recherche atteint pour la classe exacte du receveur (méthode à
 primitive, ou renvoi `^self autre args`), appelée sans contexte ; si elle échoue ou s'il n'y en a
 pas, envoi normal. Les redéfinitions sont respectées (ajout, retrait, sous-classe, renvoi
 redéfini), dans l'interpréteur comme dans le code compilé (JIT des méthodes)."
Array subclass: Arr2 [ ]
Array subclass: Arr3 [
  at: i [ ^i * 1000 ]
]
Object subclass: Box [
  | x |
  size [ ^self basicSize ]
]
Object subclass: Hot [
  "assez d'entrées pour être compilée (seuil du JIT des méthodes : 10000)"
  Hot class >> sum: a [ | s | s := 0. 1 to: 12000 do: [:i | s := s + (a at: i \\ a size + 1)]. ^s ]
  Hot class >> fill: a [ 1 to: 12000 do: [:i | a at: i \\ a size + 1 put: i]. ^a ]  "chaque cas écrit en ligne par le JIT, et ses replis (receveur, index, valeur, résultat)"
  Hot class >> mix: x with: y [
    | r |
    r := OrderedCollection new.
    r add: ([x at: y] on: Error do: [:e | #errAt]).
    r add: ([x at: y put: y] on: Error do: [:e | #errPut]).
    r add: x size; add: x class.
    r add: ([y bitAnd: 255] on: Error do: [:e | #errAnd]); add: ([y bitOr: 1] on: Error do: [:e | #errOr]).
    r add: ([y bitXor: 3] on: Error do: [:e | #errXor]); add: ([y bitShift: 62] on: Error do: [:e | #errShift]).
    r add: ([y \\ 7] on: Error do: [:e | #errMod]); add: ([y // 0] on: Error do: [:e | (e isKindOf: ZeroDivide) ifTrue: [#zero] ifFalse: [#errDiv]]).
    ^r asArray
  ]
  Hot class >> mixAll [
    | cases out |
    cases := {{Array new: 3. 2}. {ByteArray new: 3. 2}. {ByteArray new: 3. 300}. {'abc' copy. 2}. {#(1 2) . 5}.
      {Array new: 3. 0}. {Array new: 3. SmallInteger maxVal}. {Array new: 3. SmallInteger minVal}. {3. 2}. {nil. 1}.
      {Array new: 3. 1 bitShift: 70}. {Array new: 3. -5}. {Array new: 3. nil}}.
    out := nil.
    "13 cas x 800 : au-delà du seuil (10000), les derniers tours par le code compilé"
    1 to: 800 do: [:k | out := cases collect: [:c | self mix: c first copy with: c last]].
    ^out
  ]
]
Eval [
  | a b s r big |
  "nominal"
  a := Array new: 3.
  (a at: 1 put: 42) printNl.
  (a at: 1) printNl.
  a size printNl. a basicSize printNl. (a basicAt: 1) printNl.
  (a basicAt: 2 put: 7) printNl.
  a printNl.
  b := ByteArray new: 2. b at: 2 put: 255. b printNl. b size printNl.
  'abcd' size printNl. ('abcd' at: 2) printNl. #abc size printNl.
  s := String new: 2. s at: 1 put: $x; at: 2 put: $y. s printNl.
  3 class printNl. a class printNl. nil class printNl.
  (17 \\ 5) printNl. (-17 \\ 5) printNl. (17 // 5) printNl. (-17 // 5) printNl.
  (12 bitAnd: 10) printNl. (12 bitOr: 3) printNl. (12 bitXor: 5) printNl.
  (1 bitShift: 10) printNl. (1024 bitShift: -3) printNl. (-1 bitShift: -100) printNl.
  "bornes et replis : l'envoi normal donne le résultat ou l'erreur"
  (1 bitShift: 70) printNl.
  ((1 bitShift: 61) bitShift: 1) printNl.
  big := SmallInteger maxVal + 1.
  (big \\ 7) printNl. (big // 2) printNl. (big bitAnd: 255) printNl.
  (SmallInteger maxVal bitAnd: SmallInteger minVal) printNl.
  (SmallInteger minVal // -1) printNl.
  r := [5 \\ 0] on: ZeroDivide do: [:e | 'division par zéro']. r printNl.
  r := [5 // 0] on: ZeroDivide do: [:e | 'division par zéro //']. r printNl.
  r := [a at: 4] on: Error do: [:e | e messageText]. r printNl.
  r := [a at: 0 put: 1] on: Error do: [:e | e messageText]. r printNl.
  r := [a at: nil] on: Error do: [:e | e class name]. r printNl.
  r := [b at: 1 put: 256] on: Error do: [:e | e class name]. r printNl.
  "objet gelé (bytecodes d'une méthode installée) : la primitive refuse, le repli signale"
  r := [((Object compiledMethodAt: #size) instVarAt: 5) at: 1 put: 0] on: Error do: [:e | e class name]. r printNl.
  r := [nil bitAnd: 3] on: MessageNotUnderstood do: [:e | e messageText]. r printNl.
  3 size printNl. nil size printNl. 2.5 size printNl. Object new size printNl.
  "sous-classes : héritée, redéfinie"
  a := Arr2 new: 2. a at: 2 put: 9. (a at: 2) printNl. a size printNl.
  a := Arr3 new: 2. a at: 2 put: 9. (a at: 2) printNl. (a basicAt: 2) printNl.
  "renvoi : size → basicSize ; la cible redéfinie après un premier envoi"
  b := Box new. b size printNl.
  Box compile: 'basicSize [ ^99 ]'. b size printNl. b basicSize printNl.
  Box compile: 'size [ ^7 ]'. b size printNl.
  Box removeSelector: #size. b size printNl.
  Box removeSelector: #basicSize. b size printNl.
  "méthode ajoutée puis retirée dans une sous-classe déjà servie"
  a := Arr2 new: 2. a at: 1 put: 5. (a at: 1) printNl.
  Arr2 compile: 'at: i [ ^(self basicAt: i) * 100 ]'. (a at: 1) printNl.
  Arr2 compile: 'basicAt: i [ ^1000 ]'. (a at: 1) printNl.
  Arr2 removeSelector: #basicAt:. (a at: 1) printNl.
  Arr2 removeSelector: #at:. (a at: 1) printNl.
  Arr2 compile: 'class [ ^#fake ]'. a class printNl.
  Arr2 removeSelector: #class. a class printNl.
  "code compilé (JIT des méthodes)"
  a := Hot fill: (Array new: 10).
  a printNl.
  (Hot sum: a) printNl.
  (Hot sum: (Arr3 new: 10)) printNl.
  Arr2 compile: 'size [ ^1 ]'.
  (Hot sum: ((Arr2 new: 10) atAllPut: 3; yourself)) printNl.
  Arr2 removeSelector: #size.
  (Hot sum: ((Arr2 new: 10) atAllPut: 3; yourself)) printNl.
  r := [Hot sum: (Array new: 3)] on: Error do: [:e | e messageText]. r printNl.
  Hot mixAll do: [:row | row printNl]
]
