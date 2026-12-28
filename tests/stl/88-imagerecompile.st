"Migration des images, étape 5 (#76) : les méthodes du système entier écrit, converties sans
 l'exécuter. Des classes du noyau recompilées depuis leurs sources par le compilateur de l'hôte
 redonnent les méthodes de l'image (les deux compilateurs s'accordent) ; tout le code traduit vers un
 contrat plus ancien (sans SEND_SPECIAL, opcodes suivants renumérotés, sans méthodes rapides) puis
 revenu au contrat courant : un vrai changement du code produit (plus aucun SEND_SPECIAL), une classe
 recompilée, une méthode ajoutée ; l'image importée démarre et passe ses tests."
Object subclass: ImgCalc [
  | items |
  Factor := 3.
  init [ items := OrderedCollection new. 1 to: 5 do: [:i | items add: i * Factor] ]
  items [ ^items ]
  total [ ^items inject: 0 into: [:a :b | a + b] ]
  pick: i [ ^items at: i ]
  pair [ ^{items size. (items at: 1) \\ 4} ]
  label [ ^'calc' ]
  ImgCalc class >> fresh [ ^self new init; yourself ]
]
TestCase subclass: ImgCalcTest [
  testTotal [ (self expect: ImgCalc fresh total) to equal: 45 ]
  testPick [ (self expect: (ImgCalc fresh pick: 2)) to equal: 6 ]
  testPair [ (self expect: ImgCalc fresh pair) to equal: #(5 3) ]
  testCollections [
    | d |
    d := Dictionary new.
    #(#a #b #c) doWithIndex: [:k :i | d at: k put: i].
    (self expect: (d at: #b)) to equal: 2.
    (self expect: ((1 to: 10) select: [:i | i odd]) asArray) to equal: #(1 3 5 7 9).
    (self expect: ('abc' , 'def') size) to equal: 6
  ]
]
Eval [
  | e classes diffs n out old sends |
  Fs mkdir: '/rec'.
  ImageWriter snapshot writeTo: '/rec/a.stimage'.
  e := ImageEditor on: (ImageHeap read: '/rec/a.stimage').
  "classes recompilées : mêmes méthodes"
  classes := #('ImgCalc' 'OrderedCollection' 'Dictionary' 'Interval' 'Fraction' 'ImgCalcTest').
  diffs := OrderedCollection new. n := 0.
  classes do: [:cn | | c olds |
    c := e classNamed: cn.
    olds := OrderedCollection new.
    {c. e classOf: c} do: [:x | (e methodPairsOf: x) do: [:p | olds add: {x. e selectorNameOf: (p at: 1). p at: 2}]].
    e recompileClass: cn translator: nil.
    olds do: [:o | | d |
      n := n + 1.
      d := e differenceBetween: (o at: 3) and: (e methodOf: (o at: 1) named: (o at: 2)).
      d isNil ifFalse: [diffs add: (e nameOf: (o at: 1)) , '>>' , (o at: 2) , ': ' , d]]].
  Transcript showCr: 'recompiled: ' , (n > 100) printString , ' differences: ' , diffs asArray printString.
  "contrat d'avant : sans SEND_SPECIAL (28), opcodes suivants renumérotés, sans méthodes rapides"
  out := WriteStream on: (String new: 20000).
  ImageContract current text splitLines do: [:l | | w |
    w := l lines.
    ((w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 3) = 'SEND_SPECIAL']]) or: [w notEmpty and: [(w at: 1) = 'quick']])
      ifFalse: [
        (w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 2) asInteger > 28]])
          ifTrue: [out nextPutAll: 'opcode '; print: (w at: 2) asInteger - 1; nextPutAll: (l copyFrom: 8 + (w at: 2) size to: l size)]
          ifFalse: [out nextPutAll: l].
        out nl]].
  old := ImageContract fromText: out contents.
  Transcript showCr: 'SEND_SPECIAL in OrderedCollection>>removeFirst before: ' , ((e bytesOf: (e methodField: 'bytecodes' of: (e methodDesignated: 'OrderedCollection>>removeFirst') last)) includes: (Character value: 28)) printString.
  Transcript showCr: 'translated: ' , ((e translateCodeTo: old) > 1000) printString.
  sends := (e bytesOf: (e methodField: 'bytecodes' of: (e methodDesignated: 'ImgCalc>>pick:') last)) asArray collect: [:c | c value].
  Transcript showCr: 'pick: in the old form ' , sends printString.
  "(les déchets de la traduction vers l'ancien contrat rendus avant la seconde : l'image du système
   entier, lue et traduite deux fois, est près du maximum du tas des harnais, 64 Mo)"
  Smalltalk gcAtOnce.
  e translateCode.
  e recompileClass: 'ImgCalc' translator: nil.
  e compile: 'label ^''calc '' , self total printString' in: 'ImgCalc'.
  e writeTo: '/rec/b.stimage'.
  "(l'éditeur et l'image qu'il tient rendus avant la vérification et le chargement : même raison)"
  e := nil.
  Smalltalk gcAtOnce.
  Transcript showCr: 'verified: ' , (ImageVerifier on: (ImageHeap read: '/rec/b.stimage')) verify size printString.
  Smalltalk gcAtOnce.
  ImageLoader install: '/rec/b.stimage' thenEvaluate: '
    | r |
    Transcript showCr: ''label: '' , ImgCalc fresh label.
    Transcript showCr: ''pick: '' , (ImgCalc >> #pick:) bytecodes asArray printString.
    Transcript showCr: ''SEND_SPECIAL in OrderedCollection>>removeFirst: '' , ((OrderedCollection >> #removeFirst) bytecodes includes: 28) printString.
    r := ImgCalcTest run.
    Transcript showCr: ''tests: '' , r passed size printString , '' passed, '' , (r outcomes size - r passed size) printString , '' not''.
    Transcript showCr: ''quick: '' , (ImgCalc >> #items) primitive printString.
    true'
]
