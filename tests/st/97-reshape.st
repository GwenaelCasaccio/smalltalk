"avec rt"
"Changement de forme et becomeForward au niveau du runtime : le tas reste cohérent (heap-verify),
 les références (tableaux, cycles, racines) suivent, les valeurs sont gardées par la carte"
SysModule subclass: RtReshape [
  "racine du tableau [p p q tableau] ; identifiant de p"
  Root := 0.
  HashP := 0.
  RtReshape class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  RtReshape class >> cls: name [
    <returns: 'Oop'>
    ^Lisp call: 'find-class' with: name
  ]
  RtReshape class >> get: r [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: r
  ]
  RtReshape class >> vecLen: v [ ^Memory at: v + 8 ]
  "tableau des symboles des chaînes du vecteur v ; rend le numéro de sa racine"
  RtReshape class >> namesArray: v [
    | r i s |
    r := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: (self vecLen: v)).
    i := 0.
    [i < (self vecLen: v)] whileTrue: [
      s := self sym: (Lisp call: 'vec-get' with: v with: i).
      Lisp call: 'oop-at-put!' with: (self get: r) with: i with: s.
      i := i + 1].
    ^r
  ]
  "tableau des entiers du vecteur v ; rend le numéro de sa racine"
  RtReshape class >> intsArray: v [
    | a i |
    a := Lisp call: 'array-new' with: (self vecLen: v).
    i := 0.
    [i < (self vecLen: v)] whileTrue: [
      Lisp call: 'oop-at-put!' with: a with: i with: (Lisp call: 'st-int' with: (Lisp call: 'vec-get' with: v with: i)).
      i := i + 1].
    ^Lisp call: 'root-add!' with: a
  ]
  "spécification [classe noms carte nil] de la classe nommée name"
  RtReshape class >> spec: name names: rn map: rm [
    <returns: 'Oop'>
    | s |
    s := Lisp call: 'array-new' with: 4.
    Lisp call: 'oop-at-put!' with: s with: 0 with: (self cls: name).
    Lisp call: 'oop-at-put!' with: s with: 1 with: (self get: rn).
    Lisp call: 'oop-at-put!' with: s with: 2 with: (self get: rm).
    Lisp call: 'oop-at-put!' with: s with: 3 with: (Lisp at: 'st-nil').
    ^s
  ]
  RtReshape class >> vec: a [
    | v |
    v := Lisp call: 'vec-new'.
    Lisp call: 'vec-push!' with: v with: a.
    ^v
  ]
  RtReshape class >> vec: v push: a [
    Lisp call: 'vec-push!' with: v with: a.
    ^v
  ]
  "préparation : classe Pt (x y) et sous-classe Pt3 (z) ; instances p (1, p) et q (10, 20, 30) ;
   tableau [p p q tableau], enraciné"
  RtReshape class >> setUp [
    | rp rq a p |
    Lisp call: 'om-init!' with: 262144.
    Lisp call: 'class-define!' with: 'Pt' with: (Lisp at: 'cls-object').
    Lisp call: 'class-add-ivars-new!' with: (self cls: 'Pt') with: (self vec: (self vec: 'x') push: 'y').
    Lisp call: 'class-define!' with: 'Pt3' with: (self cls: 'Pt').
    Lisp call: 'class-add-ivars-new!' with: (self cls: 'Pt3') with: (self vec: 'z').
    rp := Lisp call: 'root-add!' with: (Lisp call: 'new-instance' with: (self cls: 'Pt')).
    p := self get: rp.
    Lisp call: 'oop-at-put!' with: p with: 0 with: (Lisp call: 'st-int' with: 1).
    Lisp call: 'oop-at-put!' with: p with: 1 with: p.
    rq := Lisp call: 'root-add!' with: (Lisp call: 'new-instance' with: (self cls: 'Pt3')).
    Lisp call: 'oop-at-put!' with: (self get: rq) with: 0 with: (Lisp call: 'st-int' with: 10).
    Lisp call: 'oop-at-put!' with: (self get: rq) with: 1 with: (Lisp call: 'st-int' with: 20).
    Lisp call: 'oop-at-put!' with: (self get: rq) with: 2 with: (Lisp call: 'st-int' with: 30).
    a := Lisp call: 'array-new' with: 4.
    Lisp call: 'oop-at-put!' with: a with: 0 with: (self get: rp).
    Lisp call: 'oop-at-put!' with: a with: 1 with: (self get: rp).
    Lisp call: 'oop-at-put!' with: a with: 2 with: (self get: rq).
    Lisp call: 'oop-at-put!' with: a with: 3 with: a.
    Root := Lisp call: 'root-add!' with: a.
    HashP := Lisp call: 'oop-oid' with: (self get: rp).
    ^0
  ]
  RtReshape class >> testClasses [
    Rt eq: (Lisp call: 'class-fixed' with: (self cls: 'Pt')) to: 2.
    Rt eq: (Lisp call: 'class-fixed' with: (self cls: 'Pt3')) to: 3.
    ^0
  ]
  "nouvelle forme : Pt (w x y), Pt3 (w x y z) ; puis transfert paresseux (une référence peut encore
   désigner une ancienne instance, suivie), spécification invalide, deux collectes"
  RtReshape class >> testReshape [
    | rs s a2 p2 q2 rb |
    rs := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 2).
    s := self spec: 'Pt'
      names: (self namesArray: (self vec: (self vec: (self vec: 'w') push: 'x') push: 'y'))
      map: (self intsArray: (self vec: (self vec: (self vec: -1) push: 0) push: 1)).
    Lisp call: 'oop-at-put!' with: (self get: rs) with: 0 with: s.
    s := self spec: 'Pt3'
      names: (self namesArray: (self vec: (self vec: (self vec: (self vec: 'w') push: 'x') push: 'y') push: 'z'))
      map: (self intsArray: (self vec: (self vec: (self vec: (self vec: -1) push: 0) push: 1) push: 2)).
    Lisp call: 'oop-at-put!' with: (self get: rs) with: 1 with: s.
    Rt eq: (Lisp call: 'reshape-specs-ok?' with: (self get: rs)) to: 1.
    Rt eq: (Lisp call: 'reshape!' with: (self get: rs)) to: 2.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    a2 := self get: Root.
    p2 := Lisp call: 'fwd-chase' with: (Lisp call: 'oop-at' with: a2 with: 0).
    q2 := Lisp call: 'fwd-chase' with: (Lisp call: 'oop-at' with: a2 with: 2).
    Rt same: (Lisp call: 'fwd-chase' with: (Lisp call: 'oop-at' with: a2 with: 1)) as: p2.
    Rt same: (Lisp call: 'oop-at' with: a2 with: 3) as: a2.
    Rt same: (Lisp call: 'oop-class' with: p2) as: (self cls: 'Pt').
    Rt eq: (Lisp call: 'oop-size' with: p2) to: 3.
    Rt same: (Lisp call: 'oop-at' with: p2 with: 0) as: (Lisp at: 'st-nil').
    Rt eq: (Lisp call: 'int-val' with: (Lisp call: 'oop-at' with: p2 with: 1)) to: 1.
    "le cycle p.y = p suit le remplaçant"
    Rt same: (Lisp call: 'fwd-chase' with: (Lisp call: 'oop-at' with: p2 with: 2)) as: p2.
    Rt eq: (Lisp call: 'oop-oid' with: p2) to: HashP.
    Rt eq: (Lisp call: 'oop-size' with: q2) to: 4.
    Rt eq: (Lisp call: 'int-val' with: (Lisp call: 'oop-at' with: q2 with: 3)) to: 30.
    Rt eq: (Lisp call: 'int-val' with: (Lisp call: 'oop-at' with: q2 with: 2)) to: 20.
    Rt eq: (Lisp call: 'class-fixed' with: (self cls: 'Pt')) to: 3.
    Rt eq: (Lisp call: 'class-fixed' with: (self cls: 'Pt3')) to: 4.
    Rt eq: (Lisp call: 'oop-size' with: (Lisp call: 'oop-at' with: (self cls: 'Pt3') with: (Lisp at: 'cls-ivars'))) to: 4.
    "spécification invalide : carte hors de l'ancienne forme"
    rb := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    s := self spec: 'Pt' names: (self namesArray: (self vec: 'a')) map: (self intsArray: (self vec: 9)).
    Lisp call: 'oop-at-put!' with: (self get: rb) with: 0 with: s.
    Rt eq: (Lisp call: 'reshape-specs-ok?' with: (self get: rb)) to: 0.
    "deux collectes ensuite : tout reste cohérent"
    Lisp call: 'gc!'.
    Lisp call: 'gc!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt same: (Lisp call: 'oop-at' with: (self get: Root) with: 3) as: (self get: Root).
    ^0
  ]
  "becomeForward : toutes les références au premier objet visent le second"
  RtReshape class >> testBecomeForward [
    | rx ry hr ro rn h2 |
    rx := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'ancien').
    ry := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'nouveau').
    hr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 3).
    Lisp call: 'oop-at-put!' with: (self get: hr) with: 0 with: (self get: rx).
    Lisp call: 'oop-at-put!' with: (self get: hr) with: 1 with: (self get: rx).
    Lisp call: 'oop-at-put!' with: (self get: hr) with: 2 with: (self get: ry).
    ro := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    rn := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    Lisp call: 'oop-at-put!' with: (self get: ro) with: 0 with: (self get: rx).
    Lisp call: 'oop-at-put!' with: (self get: rn) with: 0 with: (self get: ry).
    Lisp call: 'become-forward!' with: (self get: ro) with: (self get: rn).
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    h2 := self get: hr.
    Rt same: (Lisp call: 'oop-at' with: h2 with: 0) as: (Lisp call: 'oop-at' with: h2 with: 2).
    Rt same: (Lisp call: 'oop-at' with: h2 with: 1) as: (Lisp call: 'oop-at' with: h2 with: 2).
    Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'oop-at' with: h2 with: 0) with: 'nouveau') to: 1.
    Rt eq: (Lisp call: 'replaceable?' with: (Lisp at: 'st-nil')) to: 0.
    Rt eq: (Lisp call: 'replaceable?' with: (Lisp call: 'st-int' with: 3)) to: 0.
    Rt eq: (Lisp call: 'replaceable?' with: (Lisp at: 'cls-object')) to: 0.
    Rt eq: (Lisp call: 'replaceable?' with: h2) to: 1.
    Lisp call: 'gc!'.
    Lisp call: 'gc!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtReshape class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 3. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testClasses].
      [1] -> [self testReshape].
      [2] -> [self testBecomeForward]} otherwise: [Sys trap: 7].
    ^0
  ]
]
