"Typage, étape 6 : génériques. Paramètres de type des méthodes (`<R> collect: [:T | R] -> Array<R>`,
 <typeParams: 'R'>), bornes (`T: Magnitude`), inférence à l'appel (arguments, puis résultat des
 blocs littéraux), classes génériques écrites (classTypes / corps de classe : <typeParams:>), paramètres
 opaques et bornés dans le corps d'une méthode générique, déclarations génériques du noyau"
Eval [
  | show env b ctx |
  show := [:problems | problems isEmpty ifTrue: ['(aucun)' displayNl] ifFalse: [problems do: [:p | p printString displayNl]]].
  "--- langage"
  (TypeParser parseSignature: '<R> collect: [:T | R] -> Array<R>') printNl.
  (TypeParser parseSignature: '<K, V: Magnitude> at: K put: V -> V') printNl.
  (TypeParser parseSignature: '< T -> Boolean') printNl.
  (TypeParser parseSignature: '<= T -> Boolean') printNl.
  (TypeParser parseSignature: '<R> -> R -> Association<self, R>') printNl.
  (TypeParser parseSignature: '<R> collect: [:T | R] -> Array<R>') paramNames printNl.
  (TypeParser parseParams: 'K V') printNl.
  (TypeParser parseParams: 'T: Magnitude, U') printNl.
  ((TypeParser parseParams: 'T: Comparable<T>') first bound) printNl.
  ([TypeParser parseParams: 'T: '] on: TypeSyntaxError do: [:e | 'erreur']) printNl.
  ([TypeParser parseParams: 't'] on: TypeSyntaxError do: [:e | 'erreur']) printNl.
  "--- inférence (environnement)"
  env := TypeEnvironment standard.
  b := Dictionary new.
  env infer: 'Array<Integer>' asType against: 'Collection<R>' asType params: #('R') into: b.
  (b at: 'R') printNl.
  b := Dictionary new.
  env infer: '[:Integer | String]' asType against: '[:T | R]' asType params: #('R') into: b.
  (b at: 'R') printNl.
  b := Dictionary new.
  env infer: 'Integer | nil' asType against: 'R | nil' asType params: #('R') into: b.
  (b at: 'R') printNl.
  b := Dictionary new.
  env infer: 'Interval' asType against: 'SequenceableCollection<E>' asType params: #('E') into: b.
  (b at: 'E') printNl.
  (env instantiate: (TypeParser parseSignature: '<R> detect: [:T | Boolean] ifNone: [R] -> T | R') with: (Dictionary new at: 'R' put: TyType nilType; yourself)) printNl.
  (env instantiate: (TypeParser parseSignature: '<R> f: R -> R') with: Dictionary new) printNl.
  "bornes : messages et assignation d'un paramètre borné"
  ctx := TyContext selfType: nil params: (TypeParser parseParams: 'T: Magnitude, U').
  (env sigFor: #< on: 'T' asType in: ctx) printNl.
  (env sigFor: #foo on: 'T' asType in: ctx) printNl.
  (env isAssignable: 'T' asType to: 'Magnitude' asType in: ctx) printNl.
  (env isAssignable: 'U' asType to: 'Magnitude' asType in: ctx) printNl.
  (env isAssignable: 'T' asType to: 'Object' asType in: ctx) printNl.
  "--- vérification : déclarations génériques du noyau"
  show value: (TypeChecker checkSource: 'Object subclass: G [
  a [ ^(#(1 2) collect: [:e | e printString]) first foo ]
  b [ ^(#(1 2) collect: [:e | e printString]) first size ]
  c [ ^(#(1 2) detect: [:e | e > 1] ifNone: [nil]) + 1 ]
  d [ | r | r := #(1 2) detect: [:e | e > 1] ifNone: [0]. ^r + 1 ]
  e [ ^(#(1 2) inject: 0 into: [:acc :x | acc + x]) + 1 ]
  f [ ^#(1 2) inject: '''' into: [:acc :x | acc , x] ]
  g [ ^(#(1 2) inject: '''' into: [:acc :x | acc , x printString]) size ]
  h [ | d | <var: #d type: ''Dictionary<Symbol, Integer>''> d := Dictionary new. ^(d at: #a ifAbsent: [''?'']) + 1 ]
  i [ ^(Association key: 3 value: ''x'') value size ]
  j [ ^(Association key: 3 value: ''x'') key size ]
  k [ ^(3 -> ''x'') value , ''!'' ]
  l [ ^(OrderedCollection new collect: [:x | 3]) first + 1 ]
  m [ ^#(1 2) collect: [:x | x] ]
]').
  "--- méthodes génériques écrites, classe générique"
  show value: (TypeChecker checkSource: 'Object subclass: Stack [
  <typeParams: ''T''>
  <ivar: #items type: ''OrderedCollection<T>''>
  | items |
  Stack class >> new [ <returns: ''instance''> ^super new init ]
  init [ items := OrderedCollection new ]
  push: x [ <args: #(''T'') returns: ''T''> ^items add: x ]
  pop [ <returns: ''T''> ^items removeLast ]
  top [ <returns: ''T | nil''> ^items isEmpty ifTrue: [nil] ifFalse: [items last] ]
  peek [ <returns: ''T''> ^items isEmpty ifTrue: [nil] ifFalse: [items last] ]
  wrong: x [ <args: #(''T'')> ^x foo ]
  map: aBlock [ <typeParams: ''R''> <args: #(''[:T | R]'') returns: ''Array<R>''> ^items asArray collect: aBlock ]
]
Object subclass: Util [
  identity: x [ <typeParams: ''T''> <args: #(''T'') returns: ''T''> ^x ]
  max: a and: b [ <typeParams: ''T: Magnitude''> <args: #(''T'' ''T'') returns: ''T''> ^a < b ifTrue: [b] ifFalse: [a] ]
  bad: a [ <typeParams: ''T: Magnitude''> <args: #(''T'')> ^a foo ]
  pair: a with: b [ <typeParams: ''A, B''> <args: #(''A'' ''B'') returns: ''Association<A, B>''> ^a -> b ]
  use [
    | s |
    <var: #s type: ''Stack<Integer>''>
    s := Stack new.
    s push: 3.
    s push: ''x''.
    (s pop + 1) printNl.
    s top + 1.
    ((s map: [:e | e printString]) first , ''!'') printNl.
    (s map: [:e | e printString]) first + 1.
    ((self identity: 3) + 1) printNl.
    (self identity: ''a'') + 1.
    ((self max: 3 and: 4) + 1) printNl.
    (self pair: 1 with: ''b'') value size.
    (self pair: 1 with: ''b'') key size
  ]
]').
  "les déclarations génériques du noyau ne donnent toujours aucun problème dans son code"
  ({Collection. SequenceableCollection. OrderedCollection. Dictionary. Association. Set}
    collect: [:c | c name -> (TypeChecker checkClass: c) size]) printNl
]
