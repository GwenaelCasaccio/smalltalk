"avec rt"
"Interpréteur : méthodes assemblées (retour de littéral, self, variables d'instance, arguments et
 temporaires, envois imbriqués, polymorphisme, super, sauts, globales par association, blocs,
 capture, receveur d'un bloc, récursion) envoyées par st-send ; les objets gardés d'un test à
 l'autre le sont par des racines (root-add!), relus par root-get"
SysModule subclass: RtInterp [
  "racines : les classes A et B, leurs instances, l'association G"
  ClsA := 0.
  ClsB := 0.
  InstA := 0.
  InstB := 0.
  Glob := 0.
  RtInterp class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  RtInterp class >> root: r [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: r
  ]
  RtInterp class >> emit: a op: op [ ^Lisp call: 'asm-op!' with: a with: op with: 0 with: 0 ]
  RtInterp class >> emit: a op: op x: x [ ^Lisp call: 'asm-op!' with: a with: op with: x with: 0 ]
  RtInterp class >> emit: a op: op x: x y: y [ ^Lisp call: 'asm-op!' with: a with: op with: x with: y ]
  RtInterp class >> lit: a int: v [ ^Lisp call: 'asm-lit!' with: a with: (Lisp call: 'st-int' with: v) ]
  RtInterp class >> lit: a sym: s [ ^Lisp call: 'asm-lit!' with: a with: (self sym: s) ]
  "fait pointer le saut dont l'opérande est en pos vers la position courante (asm-patch!)"
  RtInterp class >> patch: a at: pos [
    | here d |
    here := Lisp call: 'asm-pc' with: a.
    d := Memory at: (Memory at: a + 16).
    Memory u8At: d + pos put: (here bitAnd: 255).
    Memory u8At: d + pos + 1 put: here >> 8.
    ^here
  ]
  "méthode de l'assembleur a, de sélecteur s, installée dans la classe de la racine owner"
  RtInterp class >> install: a in: owner sel: s [
    | m sel |
    m := Lisp call: 'root-add!' with: (Lisp call: 'asm-finish!' with: a with: (self sym: s) with: (self root: owner)).
    sel := self sym: s.
    ^Lisp call: 'method-install!' with: (self root: owner) with: sel with: (self root: m)
  ]
  "bloc de l'assembleur a (méthode sans sélecteur de la classe owner), littéral de l'assembleur into"
  RtInterp class >> block: a in: owner into: into [ ^Lisp call: 'asm-lit!' with: into with: (Lisp call: 'asm-finish!' with: a with: (Lisp at: 'st-nil') with: (self root: owner)) ]
  "méthode ^lit"
  RtInterp class >> retLit: v nargs: n in: owner sel: s [
    | a |
    a := Lisp call: 'asm-new' with: n with: 0.
    self emit: a op: (Lisp at: 'op-push-lit') x: (self lit: a int: v).
    self emit: a op: (Lisp at: 'op-return-top').
    ^self install: a in: owner sel: s
  ]
  RtInterp class >> setUp [
    | a j else end bb |
    Lisp call: 'om-init!' with: 262144.
    ClsA := Lisp call: 'root-add!' with: (Lisp call: 'make-class' with: 'A' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 2).
    ClsB := Lisp call: 'root-add!' with: (Lisp call: 'make-class' with: 'B' with: (self root: ClsA) with: (Lisp at: 'fmt-ptr') with: 0).
    "A>>answer ^42"
    self retLit: 42 nargs: 0 in: ClsA sel: 'answer'.
    InstA := Lisp call: 'root-add!' with: (Lisp call: 'new-instance' with: (self root: ClsA)).
    "A>>self ^self ; A>>me (RETURN_SELF)"
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-self').
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'self'.
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-return-self').
    self install: a in: ClsA sel: 'me'.
    "variables d'instance : A>>y ^y ; A>>y: v y := v. ^self"
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-ivar') x: 1.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'y'.
    a := Lisp call: 'asm-new' with: 1 with: 0.
    self emit: a op: (Lisp at: 'op-push-temp') x: 0.
    self emit: a op: (Lisp at: 'op-store-ivar') x: 1.
    self emit: a op: (Lisp at: 'op-pop').
    self emit: a op: (Lisp at: 'op-return-self').
    self install: a in: ClsA sel: 'y:'.
    "arguments et temporaires : A>>second: a with: b ^b ; A>>tmp: v | t | t := v. ^t"
    a := Lisp call: 'asm-new' with: 2 with: 0.
    self emit: a op: (Lisp at: 'op-push-temp') x: 1.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'second:with:'.
    a := Lisp call: 'asm-new' with: 1 with: 1.
    self emit: a op: (Lisp at: 'op-push-temp') x: 0.
    self emit: a op: (Lisp at: 'op-store-temp') x: 1.
    self emit: a op: (Lisp at: 'op-pop').
    self emit: a op: (Lisp at: 'op-push-temp') x: 1.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'tmp:'.
    "A>>foo ^self bar ; A>>bar ^7 ; B>>bar ^8 ; B>>baz ^super bar"
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-self').
    self emit: a op: (Lisp at: 'op-send') x: (self lit: a sym: 'bar') y: 0.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'foo'.
    self retLit: 7 nargs: 0 in: ClsA sel: 'bar'.
    self retLit: 8 nargs: 0 in: ClsB sel: 'bar'.
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-self').
    self emit: a op: (Lisp at: 'op-super-send') x: (self lit: a sym: 'bar') y: 0.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsB sel: 'baz'.
    InstB := Lisp call: 'root-add!' with: (Lisp call: 'new-instance' with: (self root: ClsB)).
    "sauts : A>>pick: c ^c ifTrue: [1] ifFalse: [2]"
    j := Lisp call: 'asm-new' with: 1 with: 0.
    self emit: j op: (Lisp at: 'op-push-temp') x: 0.
    else := self emit: j op: (Lisp at: 'op-jump-false').
    self emit: j op: (Lisp at: 'op-push-lit') x: (self lit: j int: 1).
    end := self emit: j op: (Lisp at: 'op-jump').
    self patch: j at: else.
    self emit: j op: (Lisp at: 'op-push-lit') x: (self lit: j int: 2).
    self patch: j at: end.
    self emit: j op: (Lisp at: 'op-return-top').
    self install: j in: ClsA sel: 'pick:'.
    "variables globales par association : A>>glob"
    Glob := Lisp call: 'root-add!' with: (Lisp call: 'st-assoc' with: (self sym: 'G') with: (Lisp call: 'st-int' with: 11)).
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-global') x: (Lisp call: 'asm-lit!' with: a with: (self root: Glob)).
    self emit: a op: (Lisp at: 'op-pop').
    self emit: a op: (Lisp at: 'op-push-lit') x: (self lit: a int: 99).
    self emit: a op: (Lisp at: 'op-store-global') x: (Lisp call: 'asm-lit!' with: a with: (self root: Glob)).
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'glob'.
    "blocs : A>>blk ^[:x | x] value: 9"
    bb := Lisp call: 'asm-new' with: 1 with: 0.
    self emit: bb op: (Lisp at: 'op-push-temp') x: 0.
    self emit: bb op: (Lisp at: 'op-block-return').
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-block') x: (self block: bb in: ClsA into: a).
    self emit: a op: (Lisp at: 'op-push-lit') x: (self lit: a int: 9).
    self emit: a op: (Lisp at: 'op-send') x: (self lit: a sym: 'value:') y: 1.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'blk'.
    "capture : A>>cap: v | t | t := v. [t := 7. self] value. ^t (le bloc voit et modifie t)"
    bb := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: bb op: (Lisp at: 'op-push-lit') x: (self lit: bb int: 7).
    self emit: bb op: (Lisp at: 'op-store-outer') x: 1 y: 1.
    self emit: bb op: (Lisp at: 'op-pop').
    self emit: bb op: (Lisp at: 'op-push-outer') x: 1.
    self emit: bb op: (Lisp at: 'op-block-return').
    a := Lisp call: 'asm-new' with: 1 with: 1.
    self emit: a op: (Lisp at: 'op-push-block') x: (self block: bb in: ClsA into: a).
    self emit: a op: (Lisp at: 'op-send') x: (self lit: a sym: 'value') y: 0.
    self emit: a op: (Lisp at: 'op-pop').
    self emit: a op: (Lisp at: 'op-push-temp') x: 1.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'cap:'.
    "le receveur d'un bloc est celui de la méthode : A>>me2 ^[self] value"
    bb := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: bb op: (Lisp at: 'op-push-self').
    self emit: bb op: (Lisp at: 'op-block-return').
    a := Lisp call: 'asm-new' with: 0 with: 0.
    self emit: a op: (Lisp at: 'op-push-block') x: (self block: bb in: ClsA into: a).
    self emit: a op: (Lisp at: 'op-send') x: (self lit: a sym: 'value') y: 0.
    self emit: a op: (Lisp at: 'op-return-top').
    self install: a in: ClsA sel: 'me2'.
    "récursion : A>>down: n  n ifTrue: [^self down: false] ... ^5"
    j := Lisp call: 'asm-new' with: 1 with: 0.
    self emit: j op: (Lisp at: 'op-push-temp') x: 0.
    else := self emit: j op: (Lisp at: 'op-jump-false').
    self emit: j op: (Lisp at: 'op-push-self').
    self emit: j op: (Lisp at: 'op-push-false').
    self emit: j op: (Lisp at: 'op-send') x: (self lit: j sym: 'down:') y: 1.
    self emit: j op: (Lisp at: 'op-return-top').
    self patch: j at: else.
    self emit: j op: (Lisp at: 'op-push-lit') x: (self lit: j int: 5).
    self emit: j op: (Lisp at: 'op-return-top').
    self install: j in: ClsA sel: 'down:'.
    ^0
  ]
  RtInterp class >> send: r sel: s [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send0' with: (self root: r) with: sel
  ]
  "x : un entier étiqueté, ou true / false (créés par om-init! dans l'ancien tas : ils ne bougent pas)"
  RtInterp class >> send: r sel: s with: x [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send1' with: (self root: r) with: sel with: x
  ]
  RtInterp class >> int: o [
    <args: #('Oop')>
    ^Lisp call: 'int-val' with: o
  ]
  RtInterp class >> testAAnswer42 [
    Rt eq: (self int: (self send: InstA sel: 'answer')) to: 42.
    ^0
  ]
  RtInterp class >> testASelfSelfANothingReturn [
    Rt same: (self send: InstA sel: 'self') as: (self root: InstA).
    ^0
  ]
  RtInterp class >> testASelfSelfANothingReturn2 [
    Rt same: (self send: InstA sel: 'me') as: (self root: InstA).
    ^0
  ]
  RtInterp class >> testVariablesDInstanceAXX [
    Rt same: (self send: InstA sel: 'y') as: (Lisp at: 'st-nil').
    Rt same: (self send: InstA sel: 'y:' with: (Lisp call: 'st-int' with: 5)) as: (self root: InstA).
    Rt eq: (self int: (self send: InstA sel: 'y')) to: 5.
    ^0
  ]
  RtInterp class >> testArgumentsEtTemporairesASecondWith [
    | sel |
    sel := self sym: 'second:with:'.
    Rt eq: (self int: (Lisp call: 'st-send2' with: (self root: InstA) with: sel with: (Lisp call: 'st-int' with: 1) with: (Lisp call: 'st-int' with: 2))) to: 2.
    ^0
  ]
  RtInterp class >> testArgumentsEtTemporairesASecondWith2 [
    Rt eq: (self int: (self send: InstA sel: 'tmp:' with: (Lisp call: 'st-int' with: 9))) to: 9.
    ^0
  ]
  RtInterp class >> testEnvoisImbriquesPolymorphismeSuperAFoo [
    Rt eq: (self int: (self send: InstA sel: 'foo')) to: 7.
    Rt eq: (self int: (self send: InstB sel: 'foo')) to: 8.
    Rt eq: (self int: (self send: InstB sel: 'baz')) to: 7.
    Rt same: (Lisp call: 'oop-class' with: (self send: InstB sel: 'self')) as: (self root: ClsB).
    ^0
  ]
  RtInterp class >> testSautsAPickCCIftrue [
    Rt eq: (self int: (self send: InstA sel: 'pick:' with: ((Lisp at: 'st-true') as: 'Word'))) to: 1.
    Rt eq: (self int: (self send: InstA sel: 'pick:' with: ((Lisp at: 'st-false') as: 'Word'))) to: 2.
    ^0
  ]
  RtInterp class >> testVariablesGlobalesViaAssociation [
    Rt eq: (self int: (self send: InstA sel: 'glob')) to: 99.
    Rt eq: (self int: (Lisp call: 'oop-at' with: (self root: Glob) with: 1)) to: 99.
    ^0
  ]
  RtInterp class >> testBlocsABlkXXValue [
    Rt eq: (self int: (self send: InstA sel: 'blk')) to: 9.
    ^0
  ]
  RtInterp class >> testCaptureACapVTT [
    Rt eq: (self int: (self send: InstA sel: 'cap:' with: (Lisp call: 'st-int' with: 1))) to: 7.
    ^0
  ]
  RtInterp class >> testLeReceveurDUnBlocEst [
    Rt same: (self send: InstB sel: 'me2') as: (self root: InstB).
    ^0
  ]
  RtInterp class >> testRecursionProfondeADownNN [
    Rt eq: (self int: (self send: InstA sel: 'down:' with: ((Lisp at: 'st-true') as: 'Word'))) to: 5.
    ^0
  ]
  RtInterp class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 13. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testAAnswer42].
      [1] -> [self testASelfSelfANothingReturn].
      [2] -> [self testASelfSelfANothingReturn2].
      [3] -> [self testVariablesDInstanceAXX].
      [4] -> [self testArgumentsEtTemporairesASecondWith].
      [5] -> [self testArgumentsEtTemporairesASecondWith2].
      [6] -> [self testEnvoisImbriquesPolymorphismeSuperAFoo].
      [7] -> [self testSautsAPickCCIftrue].
      [8] -> [self testVariablesGlobalesViaAssociation].
      [9] -> [self testBlocsABlkXXValue].
      [10] -> [self testCaptureACapVTT].
      [11] -> [self testLeReceveurDUnBlocEst].
      [12] -> [self testRecursionProfondeADownNN]} otherwise: [Sys trap: 7].
    ^0
  ]
]
