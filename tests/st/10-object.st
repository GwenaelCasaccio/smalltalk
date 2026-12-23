"avec rt"
"Modèle objet : entiers tagués, nil/true/false, hiérarchie et métaclasses, symboles et chaînes,
 tableaux, classes utilisateur, méthodes et lookup"
SysModule subclass: RtObject [
  <global: #Point type: 'Oop'>
  <global: #M1 type: 'Oop'>
  <global: #M2 type: 'Oop'>
  <global: #M3 type: 'Oop'>
  <transients: #(#Point #M1 #M2 #M3)>
  Point := 0.
  M1 := 0.
  M2 := 0.
  M3 := 0.
  RtObject class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    "classe utilisateur à champs fixes, pour les tests suivants"
    Point := Lisp call: 'make-class' with: 'Point' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 2.
    M1 := Lisp call: 'array-new' with: 1.
    M2 := Lisp call: 'array-new' with: 2.
    M3 := Lisp call: 'array-new' with: 3.
    Lisp call: 'class-add-method!' with: (Lisp at: 'cls-object') with: (self sym: 'printOn:') with: M1.
    Lisp call: 'class-add-method!' with: Point with: (self sym: 'x') with: M2.
    ^0
  ]
  RtObject class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  RtObject class >> int: v [
    ^Lisp call: 'st-int' with: v
  ]
  RtObject class >> super: c [
    <args: #('Oop') returns: 'Oop'>
    ^Lisp call: 'class-super' with: c
  ]
  RtObject class >> testTaggedIntegers [
    Rt eq: (Lisp call: 'int?' with: (self int: 5)) to: 1.
    Rt eq: (Lisp call: 'int-val' with: (self int: -7)) to: -7.
    Rt eq: (Lisp call: 'int?' with: (Lisp at: 'st-nil')) to: 0.
    Rt same: (Lisp call: 'oop-class' with: (self int: 3)) as: (Lisp at: 'cls-smallint').
    ^0
  ]
  RtObject class >> testNilTrueFalse [
    Rt same: (Lisp call: 'oop-class' with: (Lisp at: 'st-nil')) as: (Lisp at: 'cls-undefined').
    Rt same: (Lisp call: 'oop-class' with: (Lisp at: 'st-true')) as: (Lisp at: 'cls-true').
    Rt same: (Lisp call: 'oop-class' with: (Lisp at: 'st-false')) as: (Lisp at: 'cls-false').
    Rt differ: (Lisp at: 'st-true') from: (Lisp at: 'st-false').
    ^0
  ]
  RtObject class >> testHierarchyAndMetaclasses [
    | si obj cl mc |
    si := Lisp at: 'cls-smallint'.
    obj := Lisp at: 'cls-object'.
    cl := Lisp at: 'cls-class'.
    mc := Lisp at: 'cls-metaclass'.
    Rt same: (self super: (self super: (self super: (self super: si)))) as: obj.
    Rt same: (self super: (Lisp at: 'cls-symbol')) as: (Lisp at: 'cls-string').
    Rt same: (self super: obj) as: (Lisp at: 'st-nil').
    Rt same: (self super: (Lisp at: 'cls-true')) as: (Lisp at: 'cls-boolean').
    Rt same: (self super: (Lisp call: 'oop-class' with: obj)) as: cl.
    Rt same: (self super: (Lisp call: 'oop-class' with: si)) as: (Lisp call: 'oop-class' with: (self super: si)).
    Rt same: (Lisp call: 'oop-class' with: (Lisp call: 'oop-class' with: si)) as: mc.
    Rt same: (Lisp call: 'oop-class' with: (Lisp call: 'oop-class' with: mc)) as: mc.
    Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'class-name' with: (self super: cl)) with: 'Behavior') to: 1.
    Rt same: (self super: mc) as: (self super: cl).
    Rt same: (self super: (self super: cl)) as: obj.
    Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'class-name' with: (Lisp at: 'cls-symbol')) with: 'Symbol') to: 1.
    Rt eq: (Lisp call: 'kind-of?' with: (Lisp at: 'st-true') with: (Lisp at: 'cls-boolean')) to: 1.
    Rt eq: (Lisp call: 'kind-of?' with: (Lisp at: 'st-true') with: obj) to: 1.
    Rt eq: (Lisp call: 'kind-of?' with: (Lisp at: 'st-true') with: (Lisp at: 'cls-false')) to: 0.
    Rt eq: (Lisp call: 'kind-of?' with: (self int: 1) with: obj) to: 1.
    ^0
  ]
  RtObject class >> testSymbolsAndStrings [
    Rt same: (self sym: 'foo') as: (self sym: 'foo').
    Rt differ: (self sym: 'foo') from: (self sym: 'bar').
    Rt same: (Lisp call: 'oop-class' with: (self sym: 'x')) as: (Lisp at: 'cls-symbol').
    Rt differ: (Lisp call: 'st-string' with: 'foo') from: (Lisp call: 'st-string' with: 'foo').
    Rt eq: (Lisp call: 'oop-size' with: (Lisp call: 'st-string' with: 'hello')) to: 5.
    Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'st-string' with: 'hello') with: 'hello') to: 1.
    Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'st-string' with: 'hello') with: 'help') to: 0.
    Rt eq: (Lisp call: 'oop-fmt' with: (Lisp call: 'st-string' with: 'abc')) to: (Lisp at: 'fmt-bytes').
    ^0
  ]
  RtObject class >> testArraysAndInstances [
    | a s ba |
    a := Lisp call: 'array-new' with: 3.
    Rt eq: (Lisp call: 'oop-size' with: a) to: 3.
    Rt same: (Lisp call: 'oop-at' with: a with: 2) as: (Lisp at: 'st-nil').
    Lisp call: 'oop-at-put!' with: a with: 1 with: (self int: 42).
    Rt eq: (Lisp call: 'int-val' with: (Lisp call: 'oop-at' with: a with: 1)) to: 42.
    s := Lisp call: 'new-sized' with: (Lisp at: 'cls-string') with: 10.
    Rt eq: (Lisp call: 'oop-size' with: s) to: 10.
    Rt eq: (Lisp call: 'oop-byte-at' with: s with: 9) to: 0.
    ba := Lisp call: 'new-sized' with: (Lisp at: 'cls-bytearray') with: 3.
    Lisp call: 'oop-byte-at-put!' with: ba with: 2 with: 200.
    Rt eq: (Lisp call: 'oop-byte-at' with: ba with: 2) to: 200.
    ^0
  ]
  RtObject class >> testUserClasses [
    | p |
    p := Lisp call: 'new-instance' with: Point.
    Rt eq: (Lisp call: 'oop-size' with: p) to: 2.
    Rt same: (Lisp call: 'oop-class' with: p) as: Point.
    Rt same: (Lisp call: 'oop-at' with: p with: 0) as: (Lisp at: 'st-nil').
    ^0
  ]
  RtObject class >> lookup: c sel: s [
    <args: #('Oop' 'Word') returns: 'Oop'>
    ^Lisp call: 'lookup' with: c with: (self sym: s)
  ]
  RtObject class >> testMethodsAndLookup [
    Rt same: (self lookup: Point sel: 'x') as: M2.
    Rt same: (self lookup: Point sel: 'printOn:') as: M1.
    Rt eq: ((self lookup: (Lisp call: 'oop-class' with: Point) sel: 'x') as: 'Word') to: 0.
    Rt eq: ((self lookup: Point sel: 'zork') as: 'Word') to: 0.
    Lisp call: 'class-add-method!' with: Point with: (self sym: 'printOn:') with: M3.
    Rt same: (self lookup: Point sel: 'printOn:') as: M3.
    Rt same: (self lookup: (Lisp at: 'cls-object') sel: 'printOn:') as: M1.
    ^0
  ]
  RtObject class >> testTheMethodDictionaryGrows [
    | i b |
    i := 0.
    [i < 40] whileTrue: [
      b := Lisp call: 'sb-int!' with: (Lisp call: 'sb-puts!' with: (Lisp call: 'sb-new') with: 'm') with: i.
      Lisp call: 'class-add-method!' with: Point with: (self sym: (Lisp call: 'sb-str' with: b)) with: (self int: i).
      i := i + 1].
    Rt eq: (Lisp call: 'int-val' with: (self lookup: Point sel: 'm39')) to: 39.
    Rt eq: (Lisp call: 'int-val' with: (self lookup: Point sel: 'm0')) to: 0.
    Rt same: (self lookup: Point sel: 'x') as: M2.
    ^0
  ]
  RtObject class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 8. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testTaggedIntegers].
      [1] -> [self testNilTrueFalse].
      [2] -> [self testHierarchyAndMetaclasses].
      [3] -> [self testSymbolsAndStrings].
      [4] -> [self testArraysAndInstances].
      [5] -> [self testUserClasses].
      [6] -> [self testMethodsAndLookup].
      [7] -> [self testTheMethodDictionaryGrows]} otherwise: [Sys trap: 7].
    ^0
  ]
]
