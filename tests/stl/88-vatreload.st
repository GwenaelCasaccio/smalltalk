"Vats légers, étape 6 (suite) : instanciation canonique, extensions privées d'une classe partagée,
 rechargement d'un module (nouveau link, forme changée sur place, instances migrées par nom)."
Eval [
  | r try v1 v2 m1 m2 m3 inst p q cls ext canon ci |
  r := [:pr | [pr wait] on: Error do: [:e | e class name , ' : ' , e messageText]].
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- extensions privées d''une classe partagée' displayNl.
  ext := VatModule named: 'Ext' source: 'Object extend [ twice [ ^{self. self} ] ]
Integer extend [ double [ ^self * 2 ] ]'.
  v1 := Vat light: 'un'.
  v2 := Vat light: 'deux'.
  inst := v1 instantiate: ext.
  inst extensionNames printNl.
  (r value: (v1 evaluate: '{3 double. #a twice}')) printNl.
  (r value: (v2 evaluate: '3 double')) displayNl.
  (try value: [3 double]) displayNl.
  (3 respondsTo: #double) printNl.
  (try value: [v1 instantiate: (VatModule named: 'Bad' source: 'Object extend [ printString [ ^''x'' ] ]')]) displayNl.
  (try value: [v1 instantiate: (VatModule named: 'Bad' source: 'Integer extend [ triple [ ^self * 3 ] zork [ ^( ] ]')]) displayNl.
  (r value: (v1 evaluate: '3 respondsTo: #triple')) printNl.
  3 printString printNl.
  '--- arrêt du vat : extensions retirées' displayNl.
  v1 stop.
  Vat local waitIdle.
  (Integer includesSelector: (v1 symbols intern: 'double')) printNl.
  inst extensionNames printNl.
  '--- rechargement' displayNl.
  m1 := VatModule named: 'Shapes' source: 'Object subclass: Shape [
  | x |
  Count := 0.
  All := OrderedCollection new.
  Shape class >> at: ax [ Count := Count + 1. ^All add: (self new setX: ax) ]
  Shape class >> count [ ^Count ]
  Shape class >> all [ ^All ]
  setX: ax [ x := ax ]
  describe [ ^''shape '' , x printString ]
  old [ ^#old ]
]
Shape subclass: Circle [
  | r |
  r: v [ r := v ]
  describe [ ^''circle '' , x printString , '' '' , r printString ]
]'.
  v1 := Vat light: 'formes'.
  inst := v1 instantiate: m1.
  (LightRef isLightRef: (r value: (v1 evaluate: 'Shape at: 1. Shape at: 2'))) printNl.
  p := r value: (v1 evaluate: '(Circle at: 5) r: 7; yourself').
  q := r value: (v1 evaluate: 'Shape at: 9').
  cls := r value: (v1 evaluate: 'Shape').
  (r value: (v1 evaluate: '{Shape count. (Circle at: 0) describe}')) printNl.
  m2 := VatModule named: 'Shapes' source: 'Object subclass: Shape [
  | y x |
  Count := 0.
  All := nil.
  Scale := 10.
  Shape class >> at: ax [ Count := Count + 1. ^All add: (self new setX: ax) ]
  Shape class >> count [ ^Count ]
  Shape class >> all [ ^All ]
  setX: ax [ x := ax. y := ax * Scale ]
  describe [ ^''shape '' , x printString , '','' , y printString ]
]
Shape subclass: Circle [
  | r |
  r: v [ r := v ]
  describe [ ^''circle '' , x printString , '','' , y printString , '' '' , r printString ]
]
Shape subclass: Square [
  side [ ^x ]
]'.
  ((inst reload: m2) == inst) printNl.
  (r value: (v1 evaluate: '{Shape count. (Shape at: 3) describe. (Circle at: 4) describe. (Square at: 6) side}')) printNl.
  "même classe, instances migrées par nom (y nouveau : nil), variable de classe gardée"
  ((r value: (v1 evaluate: 'Shape')) == cls) printNl.
  "les instances d'avant, vues par le vat : migrées (y nouveau : nil), méthode retirée"
  (r value: (v1 evaluate: '((Shape all first: 4) collect: [:s | s describe]) asArray')) printNl.
  (r value: (v1 evaluate: '[Shape all first old] on: Error do: [:e | e messageText]')) printNl.
  inst classNames printNl.
  '--- rechargement refusé : rien ne change' displayNl.
  m3 := VatModule named: 'Shapes' source: 'Object subclass: Shape [
  | x |
  describe [ ^( ]
]'.
  (try value: [inst reload: m3]) displayNl.
  (r value: (v1 evaluate: 'Shape all first describe')) printNl.
  (try value: [inst reload: (VatModule named: 'Shapes' source: 'Base subclass: Shape [ ]
Object subclass: Base [ ]')]) displayNl.
  (try value: [inst reload: (VatModule named: 'Shapes' source: 'Object subclass: Base [ ]
Base subclass: Shape [ ]')]) displayNl.
  (r value: (v1 evaluate: 'Shape all first describe')) printNl.
  (try value: [inst reload: (VatModule named: 'Shapes' source: 'Object subclass: Shape [ | x | ]
Object subclass: Circle [ ]')]) displayNl.
  (try value: [v2 reload: inst with: m2]) displayNl.
  '--- canonique' displayNl.
  canon := VatModule named: 'Canon' source: 'Object subclass: VrPoint [
  | a |
  Made := 0.
  VrPoint class >> a: v [ Made := Made + 1. ^self new setA: v ]
  VrPoint class >> made [ ^Made ]
  setA: v [ a := v ]
  a [ ^a ]
]
VrPoint extend [ twiceA [ ^a * 2 ] ]'.
  ci := Vat local instantiate: canon.
  {ci isCanonical. Smalltalk includesKey: #VrPoint. (Smalltalk at: #VrPoint) isPrivateToVat} printNl.
  p := (Smalltalk at: #VrPoint) a: 21.
  {p a. p twiceA. (Smalltalk at: #VrPoint) made} printNl.
  (try value: [Vat local instantiate: canon]) displayNl.
  (try value: [Vat local instantiate: (VatModule named: 'C2' source: 'Object subclass: VrBad [ foo [ ^( ] ]')]) displayNl.
  (Smalltalk includesKey: #VrBad) printNl.
  ci reload: (VatModule named: 'Canon' source: 'Object subclass: VrPoint [
  | b a |
  Made := 0.
  VrPoint class >> a: v [ Made := Made + 1. ^self new setA: v ]
  VrPoint class >> made [ ^Made ]
  setA: v [ a := v. b := v + 1 ]
  a [ ^a ]
  b [ ^b ]
]').
  {p a. p b. ((Smalltalk at: #VrPoint) a: 1) b. (Smalltalk at: #VrPoint) made. p respondsTo: #twiceA} printNl.
  v1 stop. v2 stop
]
