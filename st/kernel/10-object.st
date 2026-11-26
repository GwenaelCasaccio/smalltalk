"Noyau : Object, Class, Boolean, UndefinedObject, Message, Association"

Object subclass: Message [
  | selector args |
  selector [ ^selector ]
  arguments [ ^args ]
  printOn: aStream [ aStream nextPutAll: selector ]
]

Object extend [
  == other [ <primitive: 20> ]
  = other [ ^self == other ]
  ~= other [ ^(self = other) == false ]
  ~~ other [ ^(self == other) == false ]
  hash [ ^self identityHash ]
  identityHash [ <primitive: 97> ^0 ]
  class [ <primitive: 21> ]
  yourself [ ^self ]
  isNil [ ^false ]
  notNil [ ^true ]
  isString [ ^false ]
  isSymbol [ ^false ]
  isNumber [ ^false ]
  isInteger [ ^false ]
  isCharacter [ ^false ]
  isArray [ ^false ]
  isClass [ ^false ]
  ifNil: aBlock [ ^self ]
  ifNotNil: aBlock [ ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: self] ]
  ifNil: nilBlock ifNotNil: notNilBlock [ ^self ifNotNil: notNilBlock ]
  ifNotNil: notNilBlock ifNil: nilBlock [ ^self ifNotNil: notNilBlock ]
  isKindOf: aClass [ ^self class == aClass or: [self class inheritsFrom: aClass] ]
  isMemberOf: aClass [ ^self class == aClass ]
  respondsTo: aSymbol [ ^self class canUnderstand: aSymbol ]
  -> anObject [ ^Association key: self value: anObject ]
  shallowCopy [ <primitive: 95> ^self ]
  postCopy [ ^self ]
  copy [ ^self shallowCopy postCopy ]
  basicSize [ <primitive: 22> ^0 ]
  size [ ^self basicSize ]
  basicAt: index [ <primitive: 23> ^self checkIndex: index ]
  basicAt: index put: value [
    <primitive: 24>
    self isReadOnlyObject ifTrue: [^ModificationForbidden new signal].
    ^self checkIndex: index
  ]
  "gelé : une méthode vérifiée et installée, ses bytecodes, ses littéraux (22-verify.lisp) ; les
   primitives d'écriture le refusent (ModificationForbidden)"
  isReadOnlyObject [ <primitive: 302> ^false ]
  "opérations atomiques sur une case : variable d'instance (instVarAt:…) ou case indexée
   (basicAt:…) ; jamais coupées par un changement de processus ni une interruption. Comparaison par
   identité (==). Prims 226-231 ; repli (octets, index invalide, valeur refusée) : le même calcul,
   interruptions masquées (atomically:)"
  instVarAt: i compareAndSwap: old with: new [
    <primitive: 226>
    ^self atomically: [(self instVarAt: i) == old and: [self instVarAt: i put: new. true]]
  ]
  basicAt: i compareAndSwap: old with: new [
    <primitive: 227>
    ^self atomically: [(self basicAt: i) == old and: [self basicAt: i put: new. true]]
  ]
  "rend l'ancienne valeur"
  instVarAt: i swap: new [
    <primitive: 228>
    ^self atomically: [| o | o := self instVarAt: i. self instVarAt: i put: new. o]
  ]
  basicAt: i swap: new [
    <primitive: 229>
    ^self atomically: [| o | o := self basicAt: i. self basicAt: i put: new. o]
  ]
  "ajoute delta (SmallIntegers ; débordement : erreur, case inchangée), rend l'ancienne valeur"
  instVarAt: i fetchAdd: delta [
    <primitive: 230>
    ^self atomically: [| o | o := self instVarAt: i. self instVarAt: i put: o + delta. o]
  ]
  basicAt: i fetchAdd: delta [
    <primitive: 231>
    ^self atomically: [| o | o := self basicAt: i. self basicAt: i put: o + delta. o]
  ]
  "aBlock interruptions masquées (pas de changement de processus pendant son exécution)"
  atomically: aBlock [
    | old |
    old := self primAtomicMask: true.
    ^aBlock ensure: [self primAtomicMask: old]
  ]
  primAtomicMask: aBoolean [ <primitive: 159> ^false ]
  checkIndex: index [
    ^self error: 'Index value ' , index printString , ' out of range: only ' , self basicSize printString , ' elements'
  ]
  perform: aSymbol [ <primitive: 27> ^self error: 'perform: failed' ]
  perform: aSymbol with: a [ <primitive: 28> ^self error: 'perform:with: failed' ]
  perform: aSymbol with: a with: b [ <primitive: 29> ^self error: 'perform:with:with: failed' ]
  "la primitive 29 retire le sélecteur et envoie avec tous les arguments qui suivent"
  perform: aSymbol with: a with: b with: c [ <primitive: 29> ^self error: 'perform: failed' ]
  perform: aSymbol with: a with: b with: c with: d [ <primitive: 29> ^self error: 'perform: failed' ]
  perform: aSymbol with: a with: b with: c with: d with: e [ <primitive: 29> ^self error: 'perform: failed' ]
  perform: aSymbol with: a with: b with: c with: d with: e with: f [ <primitive: 29> ^self error: 'perform: failed' ]
  perform: aSymbol withArguments: anArray [
    | n |
    n := anArray size.
    n = 0 ifTrue: [^self perform: aSymbol].
    n = 1 ifTrue: [^self perform: aSymbol with: (anArray at: 1)].
    n = 2 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2)].
    n = 3 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3)].
    n = 4 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3) with: (anArray at: 4)].
    n = 5 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3) with: (anArray at: 4) with: (anArray at: 5)].
    n = 6 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3) with: (anArray at: 4) with: (anArray at: 5) with: (anArray at: 6)].
    ^self error: 'too many arguments'
  ]
  primPutChar: anInteger [ <primitive: 50> ^self ]
  primPrintInt: anInteger [ <primitive: 51> ^self ]
  primPutString: aString [ <primitive: 52> ^self ]
  primError: aString [ <primitive: 90> ]
  primDnu: aMessage [ <primitive: 91> ]
  primBacktrace [ <primitive: 92> ]

  printOn: aStream [
    aStream nextPutAll: self class article; space; nextPutAll: self class name
  ]
  printString [
    | s |
    s := WriteStream on: (String new: 16).
    self printOn: s.
    ^s contents
  ]
  displayString [ ^self printString ]
  displayNl [ Transcript showCr: self displayString ]
  printNl [ Transcript showCr: self printString ]
  display [ Transcript show: self displayString ]
  print [ Transcript show: self printString ]

  error: aString [ ^self primError: aString ]
  halt [ ^self error: 'halt called' ]
  subclassResponsibility [ ^self error: 'This method is a subclass responsibility' ]
  "message que la classe refuse (collection immuable…)"
  shouldNotImplement [ ^self error: 'This method should not be called for instances of this class' ]
  doesNotUnderstand: aMessage [ ^self primDnu: aMessage ]
  assert: aBoolean [ aBoolean ifFalse: [^self error: 'Assertion failed'] ]
]

Class extend [
  superclass [ <primitive: 71> ]
  name [ <primitive: 72> ]
  isClass [ ^true ]
  printOn: aStream [ aStream nextPutAll: self name ]
  article [ ^(self name at: 1) isVowel ifTrue: ['an'] ifFalse: ['a'] ]
  new [ ^self basicNew ]
  new: size [ ^self basicNew: size ]
  basicNew [ <primitive: 40> ^self error: 'cannot instantiate' ]
  basicNew: size [ <primitive: 41> ^self error: 'cannot instantiate with this size' ]
  subclass: aSymbol [ <primitive: 74> ^self error: 'cannot create subclass' ]
  subclass: aSymbol instanceVariableNames: iv classVariableNames: cv package: p [
    ^(self subclass: aSymbol) instanceVariableNames: iv
  ]
  subclass: aSymbol instanceVariableNames: iv classVariableNames: cv poolDictionaries: pd category: c [
    | k |
    k := self subclass: aSymbol.
    k instanceVariableNames: iv.
    "catégorie (82-categories.st, 83-changes.st) si elle est connue"
    ((c notNil and: [c isEmpty not]) and: [k respondsTo: #category:]) ifTrue: [k category: c].
    ^k
  ]
  instanceVariableNames: aString [ <primitive: 77> ^self error: 'bad instance variable names' ]
  canUnderstand: aSymbol [ <primitive: 75> ^false ]
  inheritsFrom: aClass [
    | c |
    c := self superclass.
    [c == nil] whileFalse: [
      c == aClass ifTrue: [^true].
      c := c superclass].
    ^false
  ]
  allSuperclasses [
    | r c |
    r := OrderedCollection new.
    c := self superclass.
    [c == nil] whileFalse: [r add: c. c := c superclass].
    ^r
  ]
]

Metaclass extend [
  superclass [ <primitive: 71> ]
  soleInstance [ <primitive: 73> ]
  name [ ^self soleInstance name , ' class' ]
  printOn: aStream [ aStream nextPutAll: self name ]
  article [ ^'a' ]
  inheritsFrom: aClass [
    | c |
    c := self superclass.
    [c == nil] whileFalse: [
      c == aClass ifTrue: [^true].
      c := c superclass].
    ^false
  ]
  canUnderstand: aSymbol [ <primitive: 75> ^false ]
]

Boolean extend [
  isBoolean [ ^true ]
  displayString [ ^self printString ]
]

True extend [
  ifTrue: aBlock [ ^aBlock value ]
  ifFalse: aBlock [ ^nil ]
  ifTrue: tb ifFalse: fb [ ^tb value ]
  ifFalse: fb ifTrue: tb [ ^tb value ]
  and: aBlock [ ^aBlock value ]
  or: aBlock [ ^true ]
  & other [ ^other ]
  not [ ^false ]
  xor: other [ ^other not ]
  printOn: aStream [ aStream nextPutAll: 'true' ]
]

False extend [
  ifTrue: aBlock [ ^nil ]
  ifFalse: aBlock [ ^aBlock value ]
  ifTrue: tb ifFalse: fb [ ^fb value ]
  ifFalse: fb ifTrue: tb [ ^fb value ]
  and: aBlock [ ^false ]
  or: aBlock [ ^aBlock value ]
  & other [ ^false ]
  not [ ^true ]
  xor: other [ ^other ]
  printOn: aStream [ aStream nextPutAll: 'false' ]
]

UndefinedObject extend [
  isNil [ ^true ]
  notNil [ ^false ]
  ifNil: aBlock [ ^aBlock value ]
  ifNotNil: aBlock [ ^nil ]
  ifNil: nilBlock ifNotNil: notNilBlock [ ^nilBlock value ]
  ifNotNil: notNilBlock ifNil: nilBlock [ ^nilBlock value ]
  printOn: aStream [ aStream nextPutAll: 'nil' ]
]

Association extend [
  Association class >> key: k value: v [ ^self basicNew setKey: k value: v ]
  setKey: k value: v [ key := k. value := v ]
  key [ ^key ]
  value [ ^value ]
  value: v [ value := v ]
  = other [ ^(other isKindOf: Association) and: [key = other key and: [value = other value]] ]
  hash [ ^key hash ]
  printOn: aStream [ aStream print: key; nextPutAll: '->'; print: value ]
]

BlockClosure extend [
  numArgs [ ^method numArgs ]
  value [ <primitive: 100> ^self error: 'wrong argument count' ]
  value: a [ <primitive: 101> ^self error: 'wrong argument count' ]
  value: a value: b [ <primitive: 102> ^self error: 'wrong argument count' ]
  value: a value: b value: c [ <primitive: 103> ^self error: 'wrong argument count' ]
  value: a value: b value: c value: d [ <primitive: 104> ^self error: 'wrong argument count' ]
  valueWithArguments: anArray [
    anArray size = 0 ifTrue: [^self value].
    anArray size = 1 ifTrue: [^self value: (anArray at: 1)].
    anArray size = 2 ifTrue: [^self value: (anArray at: 1) value: (anArray at: 2)].
    anArray size = 3 ifTrue: [^self value: (anArray at: 1) value: (anArray at: 2) value: (anArray at: 3)].
    ^self value: (anArray at: 1) value: (anArray at: 2) value: (anArray at: 3) value: (anArray at: 4)
  ]
  whileTrue: aBlock [
    [self value] whileTrue: [aBlock value].
    ^nil
  ]
  whileFalse: aBlock [
    [self value] whileFalse: [aBlock value].
    ^nil
  ]
  whileTrue [ [self value] whileTrue. ^nil ]
  whileFalse [ [self value] whileFalse. ^nil ]
  repeat [ [self value] repeat ]
  "message auquel la closure répond (nil : seulement value…)"
  selector [ ^selector ]
  setSelector: aSymbol [ selector := aSymbol ]
  "copie qui répond aussi au message aSymbol (mêmes arguments que value…) : erreur si le nombre
   d'arguments diffère, ou si BlockClosure comprend déjà ce message (il ne serait jamais atteint)"
  withSelector: aSymbol [
    aSymbol isNil ifTrue: [^self shallowCopy setSelector: nil].
    (aSymbol isKindOf: Symbol) ifFalse: [^self error: 'withSelector: expects a Symbol'].
    aSymbol numArgs = self numArgs ifFalse: [
      ^self error: 'selector ' , aSymbol printString , ' expects ' , aSymbol numArgs printString ,
        ' argument(s), block has ' , self numArgs printString].
    (BlockClosure canUnderstand: aSymbol) ifTrue: [
      ^self error: 'BlockClosure already understands ' , aSymbol printString].
    ^self shallowCopy setSelector: aSymbol
  ]
  respondsTo: aSymbol [ ^(selector notNil and: [selector == aSymbol]) or: [super respondsTo: aSymbol] ]
  printOn: aStream [
    aStream nextPutAll: 'a BlockClosure'.
    selector isNil ifFalse: [aStream space; print: selector]
  ]
]

CompiledMethod extend [
  numArgs [ ^numArgs ]
  selector [ ^selector ]
  methodClass [ ^methodClass ]
  printOn: aStream [ aStream print: methodClass; nextPutAll: '>>'; print: selector ]
]
