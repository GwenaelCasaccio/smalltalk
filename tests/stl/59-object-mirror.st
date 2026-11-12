"Miroirs d'objets : champs nommés, partie indexée, instance sans initialisation, erreurs"
Object subclass: Point3 [
  | x y z |
  Point3 class >> new [ ^super new setX: 1 y: 2 z: 3 ]
  setX: a y: b z: c [ x := a. y := b. z := c ]
  sum [ ^x + y + z ]
]
Point3 subclass: Point4 [ | w | ]
Eval [
  | p m n a r cm |
  p := Point3 new.
  m := ObjectMirror on: p.
  m printNl.
  m className printNl.
  m fieldNames printNl.
  (m fieldNamed: #y) printNl.
  (m fieldNamed: 'z') printNl.
  m fieldNamed: #x put: 10.
  p sum printNl.
  (m hasField: #w) printNl.
  r := [m fieldNamed: #w] on: MirrorError do: [:e | e messageText].
  r printNl.
  "héritage : les champs de la superclasse d'abord"
  (ObjectMirror on: Point4 new) fieldNames printNl.
  "instance sans initialisation (basicNew : champs à nil, new n'est pas appelé)"
  n := ObjectMirror newInstanceOf: Point3.
  n fieldNames printNl.
  ((n fieldNamed: #x) isNil) printNl.
  n fieldNamed: #x put: 1; fieldNamed: #y put: 1; fieldNamed: #z put: 1.
  n reflectee sum printNl.
  "partie indexée"
  a := ObjectMirror newInstanceOf: Array size: 3.
  a indexedSize printNl.
  a indexedAt: 2 put: #b.
  a reflectee printNl.
  (ObjectMirror on: 'abc') indexedSize printNl.
  (ObjectMirror on: p) indexedSize printNl.
  "par le miroir de classe du système vivant ; un modèle n'a pas d'instances"
  cm := LiveEnvironment default classNamed: 'Point3'.
  (cm instantiate reflectee isKindOf: Point3) printNl.
  ((cm instantiate fieldNamed: #x) isNil) printNl.
  r := [((ModelEnvironment named: 'm') base: LiveEnvironment default; defineClass: 'Q' superclass: 'Object' instVarNames: #('a') classVarNames: #() unit: 'Q.st'; classNamed: 'Q') instantiate]
    on: MirrorError do: [:e | e messageText].
  r printNl
]
