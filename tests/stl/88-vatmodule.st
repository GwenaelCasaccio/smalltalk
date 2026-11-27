"Vats légers, étape 6 : modules instanciés dans un vat — vraies classes neuves, sans globale,
 compilées contre la vue et la table de symboles du vat ; variables de classe par instanciation ;
 link tout ou rien ; classes privées non persistantes."
Eval [
  | r try geo counter vat v2 inst cls p db |
  r := [:pr | [pr wait] on: Error do: [:e | e class name , ' : ' , e messageText]].
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  geo := VatModule named: 'Geometry' source: 'Object subclass: Point [
  | x y |
  Point class >> x: ax y: ay [ ^self new setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay ]
  x [ ^x ]
  y [ ^y ]
  + p [ ^Point x: x + p x y: y + p y ]
  printOn: s [ s print: x; nextPut: $@; print: y ]
]
Point subclass: Point3 [
  | z |
  z [ ^z ]
  z: v [ z := v ]
]'.
  counter := VatModule named: 'Counter' source: 'Object subclass: Counter [
  Count := 10.
  Counter class >> bump [ Count := Count + 1. ^Count ]
]'.
  '--- instancier' displayNl.
  vat := Vat light: 'geo'.
  inst := vat instantiate: geo.
  {inst printString. inst classNames. vat modules size} printNl.
  (r value: (vat evaluate: '((Point x: 1 y: 2) + (Point x: 3 y: 4)) printString')) printNl.
  (r value: (vat evaluate: '| q | q := Point3 new. q setX: 1 y: 2. q z: 3. {q x. q y. q z. q isKindOf: Point}')) printNl.
  {vat view modeOf: #Point. Smalltalk includesKey: #Point. Smalltalk includesKey: #Point3} printNl.
  '--- l''hôte tient la classe, mais pas ses sélecteurs privés' displayNl.
  cls := r value: (vat evaluate: 'Point').
  {cls name. cls isPrivateToVat. Object isPrivateToVat. cls class isPrivateToVat} printNl.
  (try value: [cls x: 1 y: 2]) displayNl.
  p := cls new.
  p printString printNl.
  '--- non persistantes' displayNl.
  (try value: [DbSchema new infoFor: cls]) displayNl.
  (try value: [DataRegistry new register: cls fields: #()]) displayNl.
  (try value: [Wire encode: p]) displayNl.
  '--- variables de classe propres à chaque instanciation' displayNl.
  vat instantiate: counter.
  v2 := Vat light: 'deux'.
  v2 instantiate: counter.
  (r value: (vat evaluate: 'Counter bump. Counter bump')) printNl.
  (r value: (v2 evaluate: 'Counter bump')) printNl.
  ((r value: (vat evaluate: 'Counter')) == (r value: (v2 evaluate: 'Counter'))) printNl.
  '--- link tout ou rien' displayNl.
  {(try value: [vat instantiate: (VatModule named: 'Bad1' source: 'Missing subclass: Bad1 [ ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad2' source: 'Object subclass: Bad2 [ foo [ ^Smalltalk ] ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad3' source: 'Object subclass: Bad3 [ foo [ <primitive: 1> ^0 ] ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad4' source: 'Object subclass: Array [ ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad5' source: 'Eval [ 3 ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad6' source: 'Object extend [ printString [ ^1 ] ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad7' source: 'Object subclass: Bad7 [ foo [ ^( ] ]')]).
   (try value: [vat instantiate: (VatModule named: 'Bad8' source: 'Object subclass: Bad8 [ K := 1 / 0. ]')]).
   (try value: [vat instantiate: geo])} do: [:x | x displayNl].
  {vat view modeOf: #Bad2. vat view modeOf: #Bad8. vat modules size} printNl.
  '--- seulement depuis l''hôte ; Vat local = instanciation canonique' displayNl.
  (r value: (vat run: [[vat instantiate: counter. #fait] on: VatError do: [:e | e messageText]])) displayNl.
  (try value: [(Vat local instantiate: counter) isCanonical]) displayNl.
  {Smalltalk includesKey: #Counter. (Smalltalk at: #Counter) bump. (Smalltalk at: #Counter) isPrivateToVat} printNl.
  vat stop. v2 stop
]
