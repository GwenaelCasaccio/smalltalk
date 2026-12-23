"avec rt"
"Mesures de l'interpréteur : opcodes, paires, classes par site, retours"
SysModule subclass: RtOpstats [
  <global: #A type: 'Oop'>
  <global: #B type: 'Oop'>
  <transients: #(#A #B)>
  A := 0.
  B := 0.
  "instances de A et de B : numéros de leurs racines"
  RA := 0.
  RB := 0.
  RtOpstats class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  "assemble une méthode qui rend le littéral lit"
  RtOpstats class >> methodRetLit: nargs lit: lit owner: owner sel: sel [
    <args: #('Word' 'Word' 'Oop' 'Word') returns: 'Oop'>
    | a |
    a := Lisp call: 'asm-new' with: nargs with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: a with: lit) with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-return-top') with: 0 with: 0.
    ^Lisp call: 'asm-finish!' with: a with: (self sym: sel) with: owner
  ]
  RtOpstats class >> setUp [
    | cm |
    Lisp call: 'om-init!' with: 262144.
    A := Lisp call: 'make-class' with: 'A' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 0.
    B := Lisp call: 'make-class' with: 'B' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 0.
    "A>>m ^1 ; B>>m ^2"
    Lisp call: 'method-install!' with: A with: (self sym: 'm') with: (self methodRetLit: 0 lit: (Lisp call: 'st-int' with: 1) owner: A sel: 'm').
    Lisp call: 'method-install!' with: B with: (self sym: 'm') with: (self methodRetLit: 0 lit: (Lisp call: 'st-int' with: 2) owner: B sel: 'm').
    "A>>call: x ^x m : un seul site d'envoi, qui verra deux classes"
    cm := Lisp call: 'asm-new' with: 1 with: 0.
    Lisp call: 'asm-op!' with: cm with: (Lisp at: 'op-push-temp') with: 0 with: 0.
    Lisp call: 'asm-op!' with: cm with: (Lisp at: 'op-send') with: (Lisp call: 'asm-lit!' with: cm with: (self sym: 'm')) with: 0.
    Lisp call: 'asm-op!' with: cm with: (Lisp at: 'op-return-top') with: 0 with: 0.
    Lisp call: 'method-install!' with: A with: (self sym: 'call:') with: (Lisp call: 'asm-finish!' with: cm with: (self sym: 'call:') with: A).
    RA := Lisp call: 'root-add!' with: (Lisp call: 'new-instance' with: A).
    RB := Lisp call: 'root-add!' with: (Lisp call: 'new-instance' with: B).
    ^0
  ]
  "sites qui ont vu n classes"
  RtOpstats class >> sitesWith: n [
    | i k |
    i := 0.
    k := 0.
    [i < (Lisp at: 'opst-nsites')] whileTrue: [
      ((Memory at: (Lisp call: 'opst-cell' with: i with: 0)) ~= 0 and: [(Memory at: (Lisp call: 'opst-cell' with: i with: 6)) = n])
        ifTrue: [k := k + 1].
      i := i + 1].
    ^k
  ]
  RtOpstats class >> a [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: RA
  ]
  RtOpstats class >> b [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: RB
  ]
  RtOpstats class >> handler: op [ ^Memory at: (Lisp at: 'op-table') + (8 * op) ]
  RtOpstats class >> count: op [ ^Memory at: (Lisp at: 'opst-ops') + (8 * op) ]
  RtOpstats class >> pair: a then: b [ ^Memory at: (Lisp at: 'opst-pairs') + (8 * ((256 * a) + b)) ]
  "x call: y, en entier"
  RtOpstats class >> call: x with: y [
    <args: #('Oop' 'Oop')>
    ^Lisp call: 'int-val' with: (Lisp call: 'st-send1' with: x with: (self sym: 'call:') with: y)
  ]
  "aucun coût tant que ce n'est pas posé : la table garde les vrais gestionnaires (le gestionnaire
   de mesure est le même pour tous les opcodes)"
  RtOpstats class >> testCoupeParDefaut [
    Rt eq: (Lisp at: 'opst-on') to: 0.
    Rt ne: (self handler: (Lisp at: 'op-send')) to: (self handler: (Lisp at: 'op-push-lit')).
    Rt eq: (self call: self a with: self a) to: 1.
    ^0
  ]
  RtOpstats class >> testOpcodesPairesSitesRetours [
    Lisp call: 'opst-start!'.
    Rt eq: (self handler: (Lisp at: 'op-send')) to: (self handler: (Lisp at: 'op-push-lit')).
    Rt eq: (self call: self a with: self a) to: 1.
    Rt eq: (self call: self a with: self b) to: 2.
    "par appel depuis le runtime : la méthode d'appel (SEND, RETURN_TOP : receveur et argument
     empilés par st-send), call: (PUSH_TEMP, SEND, RETURN_TOP), m (PUSH_LIT, RETURN_TOP)"
    Rt eq: (self count: (Lisp at: 'op-send')) to: 4.
    Rt eq: (self count: (Lisp at: 'op-push-temp')) to: 2.
    Rt eq: (self count: (Lisp at: 'op-return-top')) to: 6.
    Rt eq: (Lisp at: 'opst-total') to: 14.
    Rt eq: (self pair: (Lisp at: 'op-push-temp') then: (Lisp at: 'op-send')) to: 2.
    Rt eq: (self pair: (Lisp at: 'op-send') then: (Lisp at: 'op-push-lit')) to: 2.
    "le site de call: a vu A et B ; les méthodes d'appel, une par appel, une classe chacune"
    Rt eq: (self sitesWith: 2) to: 1.
    Rt eq: (self sitesWith: 1) to: 2.
    Rt eq: (Lisp at: 'opst-used') to: 3.
    "retours : m vers call:, call: vers la méthode d'appel, celle-ci sans appelant"
    Rt eq: (Lisp at: 'opst-ret') to: 6.
    Rt eq: (Lisp at: 'opst-ret-base') to: 2.
    Rt eq: (Lisp at: 'opst-ret-same') to: 0.
    Rt eq: (Lisp at: 'opst-ret-old') to: 0.
    "une seconde mise en route ne change rien"
    Lisp call: 'opst-start!'.
    Rt eq: (self handler: (Lisp at: 'op-send')) to: (self handler: (Lisp at: 'op-push-lit')).
    Rt eq: (self call: self a with: self a) to: 1.
    Rt eq: (self count: (Lisp at: 'op-send')) to: 6.
    ^0
  ]
  RtOpstats class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 2. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testCoupeParDefaut].
      [1] -> [self testOpcodesPairesSitesRetours]} otherwise: [Sys trap: 7].
    ^0
  ]
]
