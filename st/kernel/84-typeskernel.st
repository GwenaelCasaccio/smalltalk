"Typage structurel graduel, étape 4 : déclarations de types du noyau, séparées de son code (comme
 les fichiers .d.ts de TypeScript). Une déclaration est une sous-classe de TypeDeclarations dont
 declareIn: applique des signatures écrites à un environnement :
   env class: 'Array<T>' super: 'ArrayedCollection<T>' sigs: #('at: Integer -> T' …)
   env class: 'String' sigs: #(…)          (superclasse : celle du système vivant)
   env classSide: 'Date' sigs: #('today -> Date')
   env protocol: 'Comparable<T>' sigs: #('< T -> Boolean')
 TypeEnvironment standard = environnement vivant + toutes les déclarations (sous-classes de
 TypeDeclarations, par ordre de nom), gardé jusqu'à TypeEnvironment resetStandard. Une
 déclaration ne dit rien de l'exécution : un message déclaré doit exister (tests/stl/38-typeskernel.st
 le vérifie pour le noyau). Paramètres de type d'une méthode : `<R> collect: [:T | R] -> Array<R>`
 (étape 6 : liés à l'appel d'après les arguments et le résultat des blocs)."

Object subclass: TypeDeclarations [
  declareIn: anEnvironment [ ^self subclassResponsibility ]
  "rétablit les signatures déclarées pour une classe (après l'oubli de ses annotations) : les
   déclarations sont rejouées dans un environnement neuf, celles de cette classe recopiées"
  redeclare: aName in: anEnvironment [
    | fresh info |
    fresh := TypeEnvironment new.
    self declareIn: fresh.
    info := fresh classInfo: aName.
    info isNil ifTrue: [^self].
    #(false true) do: [:m | (info sigs: m) keysAndValuesDo: [:k :sig |
      ((anEnvironment ensureClass: aName) declaredSigFor: k meta: m) isNil ifTrue: [anEnvironment declareSig: sig in: aName meta: m]]]
  ]
  "toutes les déclarations du système, dans l'ordre de leur nom"
  TypeDeclarations class >> all [
    ^(self allSubclasses asArray sort: [:a :b | a name <= b name]; yourself) collect: [:c | c new]
  ]
]

TypeEnvironment extend [
  "nom écrit avec ses paramètres : 'Dictionary<K, V>' → #('Dictionary' #('K' 'V'))"
  splitName: aString [
    | t |
    t := TypeParser parse: aString.
    (t isRef and: [t args allSatisfy: [:a | a isRef and: [a args isEmpty]]]) ifFalse: [^TypeSyntaxError new signal: 'class name expected: ' , aString].
    ^{t name. t args collect: [:a | a name]}
  ]
  class: aName super: superString sigs: sigStrings [
    | p |
    p := self splitName: aName.
    self declareClass: (p at: 1) superclass: superString params: (p at: 2).
    sigStrings do: [:s | self declare: s in: (p at: 1)]
  ]
  class: aName sigs: sigStrings [
    | p info |
    p := self splitName: aName.
    info := self ensureClass: (p at: 1).
    (p at: 2) isEmpty ifFalse: [info params: (p at: 2)].
    sigStrings do: [:s | self declare: s in: (p at: 1)]
  ]
  "types des variables d'instance : #('nom' 'type' …)"
  class: aName ivars: pairs [ 1 to: pairs size by: 2 do: [:i | self declareIvar: (pairs at: i) type: (pairs at: i + 1) in: aName] ]
  classSide: aName sigs: sigStrings [ sigStrings do: [:s | self declare: s in: aName meta: true] ]
  protocol: aName sigs: sigStrings [
    | p |
    p := self splitName: aName.
    ^self declareProtocol: (p at: 1) params: (p at: 2) type: '{ ' , (sigStrings inject: '' into: [:a :s | a isEmpty ifTrue: [s] ifFalse: [a , '; ' , s]]) , ' }'
  ]
  "applique des déclarations (TypeDeclarations)"
  load: someDeclarations [ someDeclarations do: [:d | d declareIn: self] ]
]

TypeEnvironment class extend [
  standard [ ^Standard ifNil: [Standard := self live load: TypeDeclarations all; yourself] ]
  resetStandard [ Standard := nil ]
  "l'environnement standard s'il est déjà construit, sinon nil (sans le construire : outils)"
  standardIfBuilt [ ^Standard ]
]

TypeDeclarations subclass: KernelTypes [
  declareIn: env [
    self objects: env.
    self booleans: env.
    self numbers: env.
    self strings: env.
    self collections: env.
    self blocks: env.
    self streams: env.
    self exceptions: env
  ]
  objects: env [
    env class: 'Object' sigs: #(
      '= any -> Boolean' '~= any -> Boolean' '<R> -> R -> Association<self, R>' '== any -> Boolean' '~~ any -> Boolean' 'hash -> Integer' 'identityHash -> Integer'
      'class -> any' 'isNil -> Boolean' 'notNil -> Boolean' 'isKindOf: any -> Boolean' 'isMemberOf: any -> Boolean'
      'respondsTo: Symbol -> Boolean' 'isString -> Boolean' 'isSymbol -> Boolean' 'isNumber -> Boolean' 'isInteger -> Boolean'
      'isCharacter -> Boolean' 'isArray -> Boolean' 'isClass -> Boolean'
      'printString -> String' 'displayString -> String' 'printOn: Stream -> self' 'printNl -> self' 'displayNl -> self'
      'copy -> self' 'shallowCopy -> self' 'yourself -> self' 'error: String -> never' 'subclassResponsibility -> never' 'shouldNotImplement -> never'
      'halt -> self' 'perform: Symbol -> any' 'perform: Symbol with: any -> any' 'instVarAt: Integer -> any'
      'instVarAt: Integer put: any -> any' 'basicSize -> Integer' 'basicAt: Integer -> any' 'basicAt: Integer put: any -> any'
      'ifNil: [any] -> any' 'ifNotNil: [:self | any] -> any' 'ifNil: [any] ifNotNil: [:self | any] -> any' 'assert: Boolean -> self').
    env classSide: 'Object' sigs: #('new -> instance' 'new: Integer -> instance' 'basicNew -> instance' 'basicNew: Integer -> instance'
      'name -> String' 'superclass -> any' 'selectors -> any' 'canUnderstand: Symbol -> Boolean' 'inheritsFrom: any -> Boolean'
      'instanceVariableNames: String -> self' 'compile: String -> any').
    env class: 'Behavior' sigs: #('name -> String' 'superclass -> any' 'selectors -> any' 'instanceClass -> any'
      'includesSelector: Symbol -> Boolean' 'sourceCodeAt: Symbol -> String | nil' 'compile: String -> any'
      'canUnderstand: Symbol -> Boolean' 'inheritsFrom: any -> Boolean' 'isMeta -> Boolean').
    env class: 'UndefinedObject' sigs: #('isNil -> Boolean' 'notNil -> Boolean' 'printOn: Stream -> self')
  ]
  booleans: env [
    env class: 'Boolean' sigs: #('& Boolean -> Boolean' '| Boolean -> Boolean' 'not -> Boolean' 'and: [Boolean] -> Boolean'
      'or: [Boolean] -> Boolean' 'xor: Boolean -> Boolean' 'ifTrue: [any] -> any' 'ifFalse: [any] -> any'
      '<R, S> ifTrue: [R] ifFalse: [S] -> R | S' '<R, S> ifFalse: [R] ifTrue: [S] -> R | S' 'displayString -> String')
  ]
  numbers: env [
    env protocol: 'Comparable<T>' sigs: #('< T -> Boolean' '<= T -> Boolean' '> T -> Boolean' '>= T -> Boolean').
    env class: 'Magnitude' sigs: #('< self -> Boolean' '<= self -> Boolean' '> self -> Boolean' '>= self -> Boolean'
      'between: self and: self -> Boolean' 'max: self -> self' 'min: self -> self').
    env class: 'Number' sigs: #('< Number -> Boolean' '<= Number -> Boolean' '> Number -> Boolean' '>= Number -> Boolean'
      'max: Number -> Number' 'min: Number -> Number' 'between: Number and: Number -> Boolean'
      'abs -> Number' 'negated -> Number' 'squared -> Number' 'sign -> Integer' 'isZero -> Boolean' 'negative -> Boolean'
      'positive -> Boolean' 'strictlyPositive -> Boolean' 'to: Number -> Interval' 'to: Number by: Number -> Interval'
      'to: Number do: [:Number | any] -> self' 'to: Number by: Number do: [:Number | any] -> self').
    "arguments : tout nombre (le résultat est du genre le plus général ; Integer comprend les grands
     entiers)"
    env class: 'Integer' sigs: #('<N: Number> + N -> N' '<N: Number> - N -> N' '<N: Number> * N -> N' '/ Number -> Number'
      '// Number -> Integer' '<N: Number> \\ N -> N' '<N: Number> rem: N -> N' 'quo: Number -> Integer'
      '< Number -> Boolean' '<= Number -> Boolean' '> Number -> Boolean' '>= Number -> Boolean'
      'max: Integer -> Integer' 'min: Integer -> Integer' 'between: Integer and: Integer -> Boolean'
      'abs -> Integer' 'negated -> Integer' 'squared -> Integer' 'gcd: Integer -> Integer' 'lcm: Integer -> Integer'
      'factorial -> Integer' '<N: Number> raisedTo: N -> N' 'even -> Boolean' 'odd -> Boolean' 'isPrime -> Boolean'
      'bitAnd: Integer -> Integer' 'bitOr: Integer -> Integer' 'bitXor: Integer -> Integer' 'bitShift: Integer -> Integer'
      'asCharacter -> Character' 'asInteger -> Integer' 'timesRepeat: [any] -> self' 'printString: Integer -> String'
      'printString -> String' 'printPaddedWith: Character to: Integer -> String' 'radix: Integer -> String').
    env classSide: 'SmallInteger' sigs: #('maxVal -> Integer' 'minVal -> Integer').
    env class: 'LargePositiveInteger' sigs: #('negative -> Boolean' 'digitLength -> Integer' 'digitAt: Integer -> Integer').
    env class: 'Integer' sigs: #('quoRem: Integer -> Array<Integer>' 'digitLength -> Integer' 'digitAt: Integer -> Integer'
      'isLarge -> Boolean' 'to: Number do: [:Integer | any] -> self' 'to: Number by: Integer do: [:Integer | any] -> self').
    env classSide: 'Integer' sigs: #('fromBytes: ByteArray negative: Boolean -> Integer').
    env class: 'Fraction' sigs: #('numerator -> Integer' 'denominator -> Integer' '+ Number -> Number' '- Number -> Number'
      '* Number -> Number' '/ Number -> Number' '// Number -> Integer' 'truncated -> Integer' 'floor -> Integer'
      'ceiling -> Integer' 'rounded -> Integer' 'asFloat -> Float' 'reciprocal -> Number').
    env class: 'Float' sigs: #('floor -> Integer' 'ceiling -> Integer' 'rounded -> Integer' 'asFloat -> Float'
      'sqrt -> Float' 'ln -> Float' 'exp -> Float' 'isNaN -> Boolean').
    env classSide: 'Integer' sigs: #('readFrom: String radix: Integer -> Integer | nil').
    env class: 'Character' sigs: #('< Character -> Boolean' 'value -> Integer' 'asInteger -> Integer' 'asCharacter -> Character'
      'asUppercase -> Character' 'asLowercase -> Character' 'isDigit -> Boolean' 'isLetter -> Boolean' 'isUppercase -> Boolean'
      'isLowercase -> Boolean' 'isSeparator -> Boolean' 'isVowel -> Boolean' 'digitValue -> Integer').
    env classSide: 'Character' sigs: #('value: Integer -> Character' 'cr -> Character' 'nl -> Character' 'space -> Character' 'tab -> Character')
  ]
  strings: env [
    env class: 'String' super: 'ArrayedCollection<Character>' sigs: #(', String -> String' '= any -> Boolean'
      '< String -> Boolean' '<= String -> Boolean' '> String -> Boolean' '>= String -> Boolean'
      'size -> Integer' 'at: Integer -> Character' 'at: Integer put: Character -> Character' 'isEmpty -> Boolean'
      'includes: Character -> Boolean' 'includesSubstring: String -> Boolean' 'startsWith: String -> Boolean'
      'endsWith: String -> Boolean' 'indexOfSubstring: String -> Integer' 'indexOfSubstring: String startingAt: Integer -> Integer'
      'occurrencesOfString: String -> Integer' 'asSymbol -> Symbol' 'asString -> String' 'asNumber -> Integer | nil'
      'asInteger -> Integer | nil' 'asUppercase -> String' 'asLowercase -> String' 'trimSeparators -> String'
      'splitOn: Character -> OrderedCollection<String>' 'splitLines -> OrderedCollection<String>' 'substrings -> OrderedCollection<String>'
      'padLeft: Integer -> String' 'padRight: Integer -> String' 'quotedLiteral -> String' 'withoutAnsi -> String'
      'copyFrom: Integer to: Integer -> String' 'reversed -> String' 'displayString -> String' 'printString -> String').
    env classSide: 'String' sigs: #('new: Integer withAll: Character -> instance').
    env class: 'Symbol' sigs: #('numArgs -> Integer' 'asString -> String' 'asSymbol -> Symbol' 'symbolLiteral -> String')
  ]
  collections: env [
    env class: 'Collection<T>' super: 'Object' sigs: #('size -> Integer' 'isEmpty -> Boolean' 'notEmpty -> Boolean'
      'do: [:T | any] -> self' 'select: [:T | Boolean] -> OrderedCollection<T>' 'reject: [:T | Boolean] -> OrderedCollection<T>'
      '<R> collect: [:T | R] -> Collection<R>' 'detect: [:T | Boolean] -> T' '<R> detect: [:T | Boolean] ifNone: [R] -> T | R'
      'includes: any -> Boolean' '<A> inject: A into: [:A :T | A] -> A' 'allSatisfy: [:T | Boolean] -> Boolean'
      'anySatisfy: [:T | Boolean] -> Boolean' 'count: [:T | Boolean] -> Integer' 'anyOne -> T'
      'asArray -> Array<T>' 'asOrderedCollection -> OrderedCollection<T>' 'do: [:T | any] separatedBy: [any] -> self'
      'max -> T' 'min -> T' 'asSet -> Set<T>' 'asSortedCollection -> SortedCollection<T>'
      'asSortedCollection: [:T :T | Boolean] -> SortedCollection<T>').
    env class: 'SequenceableCollection<T>' super: 'Collection<T>' sigs: #('first -> T' 'last -> T' '<R> at: Integer ifAbsent: [R] -> T | R' ', SequenceableCollection<T> -> SequenceableCollection<T>'
      'at: Integer -> T' 'at: Integer put: T -> T' 'indexOf: any -> Integer' 'copyFrom: Integer to: Integer -> SequenceableCollection<T>'
      'reversed -> SequenceableCollection<T>' 'reverse -> SequenceableCollection<T>'
      'doWithIndex: [:T :Integer | any] -> self' 'keysAndValuesDo: [:Integer :T | any] -> self' 'reverseDo: [:T | any] -> self'
      '<E> with: SequenceableCollection<E> do: [:T :E | any] -> self' 'sort -> self' 'sort: [:T :T | Boolean] -> self'
      'findFirstIndex: [:T | Boolean] -> Integer' '<R> collect: [:T | R] -> Array<R>').
    env class: 'ArrayedCollection<T>' super: 'SequenceableCollection<T>' sigs: #('size -> Integer' 'at: Integer -> T' 'at: Integer put: T -> T'
      ', SequenceableCollection<T> -> self' 'copyFrom: Integer to: Integer -> self' 'reversed -> self' 'reverse -> self').
    env classSide: 'ArrayedCollection' sigs: #('new: Integer -> instance' 'with: any -> instance' 'with: any with: any -> instance'
      'with: any with: any with: any -> instance' 'new: Integer withAll: any -> instance').
    env class: 'Array<T>' super: 'ArrayedCollection<T>' sigs: #('<R> at: Integer ifAbsent: [R] -> T | R' 'atAllPut: T -> self').
    env class: 'OrderedCollection<T>' super: 'SequenceableCollection<T>' sigs: #('add: T -> T' 'addFirst: T -> T' 'addLast: T -> T'
      'addAll: Collection<T> -> Collection<T>' 'add: T beforeIndex: Integer -> T' 'at: Integer -> T' 'at: Integer put: T -> T'
      'remove: any -> T' '<R> remove: any ifAbsent: [R] -> T | R' 'removeFirst -> T' 'removeLast -> T' 'removeIndex: Integer -> T'
      'removeAll -> self' 'size -> Integer' '<R> collect: [:T | R] -> OrderedCollection<R>'
      ', Collection<T> -> OrderedCollection<T>' 'copyFrom: Integer to: Integer -> OrderedCollection<T>'
      'reverse -> OrderedCollection<T>').
    env class: 'SortedCollection<T>' super: 'OrderedCollection<T>' sigs: #('sortBlock -> [:T :T | Boolean]'
      'sortBlock: [:T :T | Boolean] -> self' 'median -> T' 'copy -> self').
    env classSide: 'SortedCollection' sigs: #('sortBlock: [:any :any | Boolean] -> instance').
    env class: 'Interval' super: 'SequenceableCollection<Integer>' sigs: #('at: Integer -> Integer' 'size -> Integer').
    env classSide: 'Interval' sigs: #('from: Number to: Number by: Number -> Interval').
    env class: 'Dictionary<K, V>' super: 'Collection<V>' sigs: #('at: K -> V' 'at: K put: V -> V' '<R> at: K ifAbsent: [R] -> V | R'
      'at: K ifAbsentPut: [V] -> V' 'includesKey: K -> Boolean' 'removeKey: K -> V' '<R> removeKey: K ifAbsent: [R] -> V | R'
      'keys -> OrderedCollection<K>' 'values -> OrderedCollection<V>' 'keysAndValuesDo: [:K :V | any] -> self' 'keysDo: [:K | any] -> self'
      'associationsDo: [:Association<K, V> | any] -> self' 'size -> Integer').
    env class: 'Set<T>' super: 'Collection<T>' sigs: #('add: T -> T' 'addAll: Collection<T> -> Collection<T>' 'remove: T -> T'
      '<R> remove: T ifAbsent: [R] -> T | R' 'includes: any -> Boolean' 'size -> Integer').
    env class: 'Association<K, V>' super: 'Object' sigs: #('key -> K' 'value -> V' 'value: V -> self').
    env classSide: 'Association' sigs: #('<K, V> key: K value: V -> Association<K, V>')
  ]
  blocks: env [
    env class: 'BlockClosure' sigs: #('numArgs -> Integer' 'value -> any' 'value: any -> any' 'value: any value: any -> any'
      'value: any value: any value: any -> any' 'valueWithArguments: Array<any> -> any' 'whileTrue: [any] -> nil'
      'whileFalse: [any] -> nil' 'whileTrue -> nil' 'whileFalse -> nil' 'repeat -> any' 'ensure: [any] -> any'
      'ifCurtailed: [any] -> any' '<E: Exception> on: E class | ExceptionSet do: [:E | any] -> any' 'fork -> any' 'newProcess -> any')
  ]
  streams: env [
    env class: 'Stream' sigs: #('nextPut: any -> any' 'nextPutAll: any -> any' 'print: any -> self' 'display: any -> self'
      'cr -> self' 'nl -> self' 'space -> self' 'tab -> self' '<< any -> self').
    env class: 'WriteStream' sigs: #('contents -> any' 'reset -> self' 'isEmpty -> Boolean' 'size -> Integer').
    env classSide: 'WriteStream' sigs: #('on: any -> WriteStream' 'with: any -> WriteStream').
    env class: 'ReadStream' sigs: #('next -> any' 'peek -> any' 'atEnd -> Boolean' 'skip: Integer -> self' 'upToEnd -> any').
    env classSide: 'ReadStream' sigs: #('on: any -> ReadStream').
    env class: 'TextCollector' sigs: #('show: String -> self' 'showCr: String -> self' 'display: any -> self' 'print: any -> self'
      'nextPutAll: String -> self' 'flush -> self')
  ]
  exceptions: env [
    env class: 'Exception' sigs: #('messageText -> String' 'messageText: String -> self' 'description -> String' 'signal -> any'
      'signal: String -> any' 'return: any -> any' 'retry -> any' 'resume: any -> any' 'pass -> any' 'isResumable -> Boolean').
    env classSide: 'Exception' sigs: #('signal -> any' 'signal: String -> any' 'new -> instance')
  ]

]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Object TypeEnvironment TypeParser TypeSyntaxError"
