"Les types comme valeurs, étape 9 (#246) : représentation des données choisie par le type, comme
 les storage strategies de PyPy, écrite en Smalltalk (aucune primitive nouvelle, aucun changement
 de disposition des objets : le contrat de l'image ne change pas).

   a := Array ofType: 'Character' new: 1000.       un octet par élément (String) au lieu de 8
   b := Array ofType: 'Integer' new: 1000.         octets (ByteArray) tant que les valeurs sont dans 0..255
   a at: 1 put: $x.  a storageKind                 #string
   a at: 2 put: 3.   a storageKind                 #general : bascule à la première valeur hors du type
                                                    de la représentation (même comportement qu'un Array)

 Représentations :
   #string   String       éléments Character de code < 256 ; valeur de départ Character value: 0
   #bytes    ByteArray    entiers de 0 à 255 ; valeur de départ 0
   #general  Array        tout ; valeur de départ nil
 Le type choisit la représentation de départ (Character → #string ; Integer, SmallInteger, un type
 raffiné de base entière → #bytes ; tout autre type, ou un type qui admet nil → #general). Un
 SmallInteger et un SmallFloat64 sont déjà des valeurs immédiates dans cette VM : un tableau
 d'entiers ou de flottants n'a rien à gagner d'une représentation en mots, il reste #general au-delà
 des octets. La bascule est à sens unique (jamais de retour vers une représentation étroite).

 Un TypedArray se comporte comme un Array : at:, at:put: (bornes vérifiées comme Array), size, do:,
 collect: (rend un Array), =, hash, copy, asArray. Il garde son type d'éléments (elementType), qui
 n'est pas imposé : la bascule respecte une valeur hors du type comme Array la respecterait."

ArrayedCollection subclass: TypedArray [
  | storage kind elementType |
  TypedArray class >> type: aType new: n [ ^self basicNew setType: (TyType coerce: aType) size: n ]
  TypedArray class >> type: aType withAll: aCollection [
    | a |
    a := self type: aType new: aCollection size.
    aCollection doWithIndex: [:v :i | a at: i put: v].
    ^a
  ]
  TypedArray class >> new: n [ ^self type: TyType any new: n ]
  "représentation de départ d'un type d'éléments"
  TypedArray class >> kindFor: t [
    | b |
    (t isAny or: [t includesNil]) ifTrue: [^#general].
    b := t isRefined ifTrue: [t base] ifFalse: [t].
    (b isRef and: [b typeArguments isEmpty]) ifFalse: [^#general].
    b name = 'Character' ifTrue: [^#string].
    (#('Integer' 'SmallInteger') includes: b name) ifTrue: [^#bytes].
    ^#general
  ]
  setType: t size: n [
    elementType := t.
    kind := TypedArray kindFor: t.
    kind == #string ifTrue: [storage := String new: n withAll: (Character value: 0)].
    kind == #bytes ifTrue: [storage := ByteArray new: n].
    kind == #general ifTrue: [storage := Array new: n]
  ]
  elementType [ ^elementType ]
  storageKind [ ^kind ]
  storage [ ^storage ]
  size [ ^storage size ]
  "bornes vérifiées par la représentation elle-même (même erreur qu'un Array)"
  at: i [ ^storage at: i ]
  at: i put: v [
    kind == #general ifTrue: [^storage at: i put: v].
    (kind == #string
      ifTrue: [v isCharacter and: [v value < 256]]
      ifFalse: [v isInteger and: [v >= 0 and: [v <= 255]]]) ifFalse: [self generalize].
    ^storage at: i put: v
  ]
  "v tient-il dans la représentation actuelle ?"
  fits: v [
    kind == #general ifTrue: [^true].
    kind == #string ifTrue: [^v isCharacter and: [v value < 256]].
    ^v isInteger and: [v between: 0 and: 255]
  ]
  "passe à la représentation générale (Array), contenu recopié"
  generalize [
    | a |
    kind == #general ifTrue: [^self].
    a := Array new: storage size.
    1 to: storage size do: [:k | a at: k put: (storage at: k)].
    storage := a.
    kind := #general
  ]
  do: aBlock [ storage do: aBlock ]
  collect: aBlock [ | r | r := Array new: storage size. 1 to: storage size do: [:k | r at: k put: (aBlock value: (storage at: k))]. ^r ]
  asArray [ | r | r := Array new: storage size. 1 to: storage size do: [:k | r at: k put: (storage at: k)]. ^r ]
  species [ ^Array ]
  = other [
    other == self ifTrue: [^true].
    (other isKindOf: TypedArray) ifFalse: [^false].
    other size = self size ifFalse: [^false].
    1 to: self size do: [:k | (self at: k) = (other at: k) ifFalse: [^false]].
    ^true
  ]
  hash [ | h | h := self size. 1 to: (self size min: 8) do: [:k | h := (h * 31 + (self at: k) hash) bitAnd: 16r3FFFFFFF]. ^h ]
  postCopy [ storage := storage copy ]
  printOn: aStream [
    aStream nextPutAll: 'TypedArray<' , elementType printString , '>('.
    self do: [:x | x printOn: aStream] separatedBy: [aStream space].
    aStream nextPut: $)
  ]
]

Array class extend [
  "tableau dont la représentation est choisie par le type des éléments (TypedArray)"
  ofType: aType new: n [ ^TypedArray type: aType new: n ]
  ofType: aType withAll: aCollection [ ^TypedArray type: aType withAll: aCollection ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection ByteArray Character String TyType"
