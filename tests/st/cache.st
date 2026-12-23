"avec rt"
"Cache global de méthodes : héritage, échec, polymorphisme, invalidation et vidage"
SysModule subclass: RtCache [
  <global: #Animal type: 'Oop'>
  <global: #Dog type: 'Oop'>
  <global: #MSpeak type: 'Oop'>
  <global: #MEat type: 'Oop'>
  <global: #MBark type: 'Oop'>
  <transients: #(#Animal #Dog #MSpeak #MEat #MBark)>
  Animal := 0.
  Dog := 0.
  MSpeak := 0.
  MEat := 0.
  MBark := 0.
  "préparation : deux classes, quelques méthodes"
  RtCache class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    Animal := Lisp call: 'make-class' with: 'Animal' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 0.
    Dog := Lisp call: 'make-class' with: 'Dog' with: Animal with: (Lisp at: 'fmt-ptr') with: 0.
    MSpeak := Lisp call: 'array-new' with: 1.
    MEat := Lisp call: 'array-new' with: 2.
    MBark := Lisp call: 'array-new' with: 3.
    Lisp call: 'class-add-method!' with: Animal with: (self sym: 'speak') with: MSpeak.
    Lisp call: 'class-add-method!' with: Animal with: (self sym: 'eat') with: MEat.
    Lisp call: 'class-add-method!' with: Dog with: (self sym: 'bark') with: MBark.
    ^0
  ]
  RtCache class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  RtCache class >> lookup: c sel: s [
    <args: #('Oop' 'Word') returns: 'Oop'>
    ^Lisp call: 'lookup' with: c with: (self sym: s)
  ]
  RtCache class >> testLookupInherits [
    Rt same: (self lookup: Dog sel: 'speak') as: MSpeak.
    Rt same: (self lookup: Dog sel: 'eat') as: MEat.
    Rt same: (self lookup: Dog sel: 'bark') as: MBark.
    "deuxième lookup identique (dans le cache)"
    Rt same: (self lookup: Dog sel: 'speak') as: MSpeak.
    Rt same: (self lookup: Dog sel: 'bark') as: MBark.
    ^0
  ]
  "échec : sélecteur inconnu"
  RtCache class >> testMiss [
    Rt eq: ((self lookup: Dog sel: 'fly') as: 'Word') to: 0.
    ^0
  ]
  "polymorphisme : même sélecteur, classes différentes"
  RtCache class >> testPolymorphism [
    | cat mPurr r |
    r := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 4).
    cat := Lisp call: 'make-class' with: 'Cat' with: Animal with: (Lisp at: 'fmt-ptr') with: 0.
    mPurr := Lisp call: 'root-get' with: r.
    Lisp call: 'class-add-method!' with: cat with: (self sym: 'bark') with: mPurr.
    Rt same: (self lookup: cat sel: 'bark') as: mPurr.
    Rt same: (self lookup: Dog sel: 'bark') as: MBark.
    Rt same: (self lookup: cat sel: 'speak') as: MSpeak.
    ^0
  ]
  "invalidation : ajouter une méthode vide le cache ; après un vidage explicite, lookup refonctionne"
  RtCache class >> testInvalidationAndFlush [
    | mSpeak2 |
    mSpeak2 := Lisp call: 'array-new' with: 5.
    Rt same: (self lookup: Dog sel: 'speak') as: MSpeak.
    "Dog hérite speak d'Animal ; on la redéfinit"
    Lisp call: 'class-add-method!' with: Dog with: (self sym: 'speak') with: mSpeak2.
    Rt same: (self lookup: Dog sel: 'speak') as: mSpeak2.
    "Animal garde sa propre version"
    Rt same: (self lookup: Animal sel: 'speak') as: MSpeak.
    Lisp call: 'mc-flush!'.
    Rt same: (self lookup: Dog sel: 'bark') as: MBark.
    Rt same: (self lookup: Dog sel: 'speak') as: mSpeak2.
    ^0
  ]
  RtCache class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 4. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testLookupInherits].
      [1] -> [self testMiss].
      [2] -> [self testPolymorphism].
      [3] -> [self testInvalidationAndFlush]} otherwise: [Sys trap: 7].
    ^0
  ]
]
