"Typage, épique #214, étape 3 : signatures des paquets de base tirées de la base de faits
 (TypecheckCommand>>declarationsOf: 'Noyau-…', TypeFacts class>>declarationsFor:), puis relues :
 arguments vus aux sites d'appel (monde clos ; any quand le sélecteur est ouvert ou que nil y
 est), résultats d'une base aux arguments ouverts (valables pour tout appelant), seulement pour
 les méthodes sans signature (en remontant), sans primitive, dont chaque redéfinition a un
 résultat qui s'y range ; types des variables d'instance de la base (écritures du paquet, toute
 la hiérarchie dedans ; sans le nil initial, comme les déclarations écrites à la main ; nil s'il
 est écrit tel quel). Retiré à la relecture : String>>copyReplacing:with: (rend une autre chaîne
 que self). Pour régénérer : retirer d'abord les déclarations d'ici (sinon elles comptent comme
 déclarées)."

TypeDeclarations subclass: KernelFactTypes [
  declareIn: env [
    self numbers: env.
    self collections: env.
    self texts: env.
    self streams: env.
    self objects: env.
    self dates: env.
    self exceptions: env.
  ]
  "Noyau-Nombres"
  numbers: env [
    env class: 'Character' sigs: #(
      'dbPutOn: any -> self').
    env classSide: 'Character' sigs: #(
      'backspace -> Character'
      'bell -> Character'
      'delete -> Character'
      'escape -> Character'
      'lf -> Character'
      'linefeed -> Character'
      'newPage -> Character'
      'newline -> Character'
      'null -> Character'
      'verticalTab -> Character').
    env class: 'Float' sigs: #(
      '// any -> Integer'
      '\\ any -> Float'
      'arcCos -> Float'
      'arcSin -> Float'
      'arcTan -> Float'
      'arcTan: any -> Float'
      'asInteger -> Integer'
      'cos -> Float'
      'dbPutOn: any -> self'
      'fractionPart -> Float'
      'inspectorFields -> Array<any>'
      'integerPart -> Float'
      'isFinite -> Boolean'
      'isInfinite -> Boolean'
      'log -> Float'
      'log: any -> Float'
      'quo: any -> Integer'
      'raisedTo: any -> Float'
      'rem: any -> Float'
      'sin -> Float'
      'slideLiteral -> String'
      'storeString -> String'
      'tan -> Float').
    env classSide: 'Float' sigs: #(
      'e -> Float | nil'
      'fromString: any -> Float | nil'
      'infinity -> Float | nil'
      'nan -> Float | nil'
      'negativeInfinity -> Float | nil'
      'pi -> Float | nil').
    env class: 'Fraction' sigs: #(
      '\\ any -> Number'
      'coerce: any -> Fraction'
      'rem: any -> Number'
      'setNumerator: any denominator: any -> self'
      'slideLiteral -> String'
      'storeString -> String').
    env classSide: 'Fraction' sigs: #(
      'raw: any -> Fraction').
    env class: 'Integer' sigs: #(
      'bitLogic: any op: Integer -> Integer'
      'byteSize -> Integer'
      'bytesFrom: Integer count: Integer -> Integer'
      'epochStringUncached -> String'
      'highBytes: any -> Integer'
      'humanSize -> String'
      'lowBytes: any -> Integer | self'
      'outlineLiteral -> String'
      'printOn: any base: any -> self'
      'printString: any paddedWith: any to: any -> String'
      'shiftBytes: any -> Integer | self'
      'two -> String').
    env class: 'Interval' ivars: #(
      'first'
      'Number').
    env class: 'Interval' sigs: #(
      'copyEmpty: any -> Array'
      'setFrom: Number to: any by: any -> self').
    env class: 'LargePositiveInteger' sigs: #(
      'byteSize -> Integer'
      'bytesFrom: Integer count: Integer -> Integer'
      'dbPutOn: any -> self'
      'highBytes: any -> Integer'
      'inspectorFields -> Array'
      'lowBytes: any -> Integer'
      'shiftBytes: any -> Integer').
    env class: 'Number' sigs: #(
      'day -> Duration'
      'days -> Duration'
      'hour -> Duration'
      'hours -> Duration'
      'minute -> Duration'
      'minutes -> Duration'
      'second -> Duration'
      'seconds -> Duration'
      'week -> Duration'
      'weeks -> Duration')
  ]
  "Noyau-Collections"
  collections: env [
    env class: 'Array' sigs: #(
      'becomeForward: any -> self'
      'elementsExchangeIdentityWith: any -> self'
      'from: any to: any put: any -> self').
    env classSide: 'ArrayedCollection' sigs: #(
      'with: any with: any with: any with: any -> ArrayedCollection'
      'withAll: any -> ArrayedCollection').
    env class: 'Collection' sigs: #(
      'asPVector -> PVector'
      'asSortedArray -> Array<any>'
      'asSortedArray: any -> Array<any>'
      'barChart -> SheetChart'
      'chart -> SheetChart'
      'isGrepResult -> Boolean'
      'isShellRows -> Boolean'
      'lineChart -> SheetChart'
      'shellPreview: any -> Array'
      'sortedCopyBy: any -> Array<any>').
    env class: 'Dictionary' ivars: #(
      'keys'
      'Array'
      'values'
      'Array'
      'count'
      'Integer').
    env class: 'Dictionary' sigs: #(
      'capacity -> Integer'
      'dbAfterLoad -> Boolean'
      'grow -> self'
      'init: any -> self'
      'rehash -> self').
    env class: 'EmptySlot' sigs: #(
      'dbPutOn: any -> self').
    env class: 'IdentitySet' sigs: #(
      'dictionaryClass -> IdentityDictionary class').
    env class: 'OrderedCollection' sigs: #(
      'doWithIndex: any -> self'
      'grow -> self'
      'growFront -> self'
      'indexOf: any -> Integer'
      'init: any -> self'
      'keysAndValuesDo: any -> self'
      'postCopy -> self'
      'primReplaceFrom: any to: any with: any startingAt: any -> self'
      'reverseDo: any -> self'
      'sort -> self'
      'sort: any -> self'
      'with: any do: any -> self').
    env classSide: 'OrderedCollection' sigs: #(
      'with: any -> OrderedCollection'
      'with: any with: any -> OrderedCollection'
      'with: any with: any with: any -> OrderedCollection').
    env classSide: 'PCollection' sigs: #(
      'array: any first: any -> Array'
      'array: any insert: any at: any -> Array'
      'array: any removeAt: any -> Array').
    env class: 'PList' ivars: #(
      'rest'
      'PList'
      'size'
      'Integer').
    env class: 'PList' sigs: #(
      'copyWith: any -> PList'
      'copyWithFirst: any -> PList'
      'copyWithout: any -> OrderedCollection<any>'
      'setFirst: any rest: any size: Integer -> self').
    env classSide: 'PList' sigs: #(
      'empty -> PList'
      'first: any rest: PList -> PList').
    env class: 'PMap' ivars: #(
      'root'
      'PMapNode'
      'count'
      'Integer').
    env class: 'PMap' sigs: #(
      'asDictionary -> Dictionary'
      'associationsDo: any -> self'
      'copyAt: any put: any -> PMap | self'
      'copyWith: any -> PMap | self'
      'copyWithoutKey: any -> PMap | self'
      'includesKey: any -> Boolean'
      'keys -> Array<any>'
      'keysAndValuesDo: any -> self'
      'keysDo: any -> self'
      'setRoot: PMapNode count: any -> self'
      'values -> Array<any>').
    env classSide: 'PMap' sigs: #(
      'empty -> PMap'
      'keys: any values: any -> PMap').
    env class: 'PMapCollision' ivars: #(
      'items'
      'Array').
    env class: 'PMapCollision' sigs: #(
      'at: any put: any hash: any shift: any added: any -> PMapCollision | self'
      'indexOf: any -> Integer'
      'keysAndValuesDo: any -> self'
      'removeKey: any hash: any shift: any removed: any -> PMapCollision | self'
      'setHash: any items: any -> self').
    env classSide: 'PMapCollision' sigs: #(
      'hash: any items: any -> PMapCollision').
    env class: 'PMapNode' ivars: #(
      'dataMap'
      'Integer'
      'nodeMap'
      'Integer'
      'items'
      'Array').
    env class: 'PMapNode' sigs: #(
      'at: any put: any hash: any shift: any added: any -> PMapNode | self'
      'keysAndValuesDo: any -> self'
      'removeKey: any hash: any shift: any removed: any -> PMapNode | self'
      'setData: any nodes: any items: any -> self').
    env classSide: 'PMapNode' sigs: #(
      'data: any nodes: any items: any -> PMapNode'
      'empty -> PMapNode'
      'merge: any value: any hash: any with: any value: any hash: any shift: any -> PMapCollision | PMapNode').
    env class: 'PSet' ivars: #(
      'map'
      'PMap').
    env class: 'PSet' sigs: #(
      'copyWith: any -> PSet | self'
      'copyWithout: any -> PSet | self'
      'intersection: any -> OrderedCollection<any>').
    env classSide: 'PSet' sigs: #(
      'empty -> PSet').
    env class: 'PSortedMap' ivars: #(
      'count'
      'Integer').
    env class: 'PSortedMap' sigs: #(
      'asDictionary -> Dictionary'
      'associationsDo: any -> self'
      'copyAt: any put: any -> PSortedMap | self'
      'copyWith: any -> PSortedMap | self'
      'copyWithoutKey: any -> PSortedMap | self'
      'from: any to: any do: any -> self'
      'from: any to: any keysAndValuesDo: any -> self'
      'includesKey: any -> Boolean'
      'keys -> Array<any>'
      'keysAndValuesDo: any -> self'
      'keysDo: any -> self'
      'reverseKeysAndValuesDo: any -> self'
      'setRoot: any count: any -> self'
      'values -> Array<any>').
    env classSide: 'PSortedMap' sigs: #(
      'empty -> PSortedMap').
    env class: 'PSortedSet' ivars: #(
      'map'
      'PSortedMap').
    env class: 'PSortedSet' sigs: #(
      'copyWith: any -> PSortedSet | self'
      'copyWithout: any -> PSortedSet | self'
      'from: any to: any do: any -> self'
      'reverseDo: any -> self').
    env classSide: 'PSortedSet' sigs: #(
      'empty -> PSortedSet').
    env class: 'PTreeNode' sigs: #(
      'from: any to: any keysAndValuesDo: any -> self'
      'keysAndValuesDo: any -> self'
      'reverseKeysAndValuesDo: any -> self'
      'setKey: any value: any left: any right: any -> self').
    env classSide: 'PTreeNode' sigs: #(
      'balance: any value: any left: any right: any -> PTreeNode'
      'key: any value: any left: any right: any -> PTreeNode').
    env class: 'PVector' ivars: #(
      'shift'
      'Integer').
    env class: 'PVector' sigs: #(
      'copyAt: any put: any -> PVector'
      'copyFrom: any to: any -> PVector'
      'copyWith: any -> PVector'
      'copyWithout: any -> OrderedCollection<any>'
      'copyWithoutLast -> PVector'
      'doWithIndex: any -> self'
      'keysAndValuesDo: any -> self'
      'leavesDo: BlockClosure -> self'
      'reverse -> PVector'
      'reverseDo: any -> self'
      'setCount: any shift: any root: any tail: any -> self').
    env classSide: 'PVector' sigs: #(
      'empty -> PVector'
      'new: any withAll: any -> PVector'
      'withAll: any -> PVector').
    env class: 'SequenceableCollection' sigs: #(
      'allButLastDo: any -> self'
      'atAllPut: any -> self'
      'copyFrom: any -> SequenceableCollection<any>'
      'parallelCollect: any -> Array'
      'parallelDo: any -> self'
      'parallelInject: any into: any -> any'
      'parallelMap: any reduce: any -> any'
      'readStream -> ReadStream').
    env class: 'Set' ivars: #(
      'dict'
      'Dictionary | IdentityDictionary').
    env class: 'Set' sigs: #(
      'dictionaryClass -> Dictionary class'
      'init -> self').
    env class: 'SymbolTable' ivars: #(
      'tally'
      'SmallInteger'
      'slots'
      'Array').
    "made by the runtime, never by a constructor"
    (env ensureClass: 'SymbolTable') lateInits add: 'tally'; add: 'slots'.
    env class: 'SortedCollection' sigs: #(
      'appendUnsorted: any -> self'
      'indexForInserting: any -> Integer'
      'init: any -> self'
      'reSort -> self'
      'sort -> self'
      'sort: any -> self')
  ]
  "Noyau-Texte"
  texts: env [
    env class: 'String' sigs: #(
      'allButFirstIndent -> String | self'
      'asSlideElement -> SlideText'
      'byteIndexOfCodePoint: any -> Integer'
      'characters -> Array<any>'
      'charactersDo: any -> self'
      'codePoints -> Array<Integer>'
      'codePointsDo: any -> self'
      'copyEmpty: any -> String'
      'displayWidth -> Integer'
      'in3 -> String'
      'lines -> OrderedCollection<String>'
      'linesWithFinal -> OrderedCollection'
      'outlineLiteral -> String'
      'shellPreview: any -> Array'
      'utf8At: any -> Character'
      'utf8CopyFrom: any to: any -> String').
    env classSide: 'String' sigs: #(
      'cr -> String'
      'crlf -> String'
      'lf -> String'
      'newline -> String'
      'space -> String'
      'tab -> String').
    env class: 'Symbol' sigs: #(
      'asSlideElement -> SlideText'
      'copyEmpty: any -> String'
      'outlineLiteral -> String')
  ]
  "Noyau-Flux"
  streams: env [
    env class: 'ReadStream' sigs: #(
      'do: any -> self'
      'peekFor: any -> Boolean'
      'position: any -> self'
      'reset -> self'
      'setColl: any -> self'
      'skipTo: any -> Boolean').
    env class: 'Stream' sigs: #(
      'space: any -> self'
      'tab: any -> self').
    env class: 'SystemDictionary' sigs: #(
      'allClasses -> Array'
      'allocationFallback -> Symbol | nil'
      'defaultSignals -> Array'
      'enableInterrupts -> self'
      'finishGcCycle -> self'
      'gc -> self'
      'gcStats -> Dictionary'
      'implementorsOf: any -> OrderedCollection'
      'loadSource: any -> String | nil'
      'memoryReport -> Dictionary'
      'onSignal: any do: any -> self'
      'optimizer -> OptimizerReport'
      'primLoadSource: any -> String | nil'
      'raiseSignal: any -> self'
      'removeSignalHandler: any -> self'
      'resetGcPauses -> self'
      'shareHeap -> self'
      'sendersOf: any -> OrderedCollection').
    env class: 'TextCollector' sigs: #(
      'blue: any -> self'
      'bold: any -> self'
      'colored: any with: any -> self'
      'cyan: any -> self'
      'displayNl: any -> self'
      'gray: any -> self'
      'green: any -> self'
      'magenta: any -> self'
      'printNl: any -> self'
      'red: any -> self'
      'yellow: any -> self').
    env class: 'WriteStream' sigs: #(
      'setBuffer: any -> self')
  ]
  "Noyau-Objets"
  objects: env [
    env class: 'Association' sigs: #(
      'setKey: any value: any -> self').
    env class: 'Behavior' sigs: #(
      'allSubclasses -> OrderedCollection'
      'computeDeclaredViews -> IdentityDictionary'
      'dbShape -> ClassShape'
      'journalCompiled: any previous: any -> self'
      'primAddInstVarNames: any -> self'
      'primClassVariables: any -> self'
      'primInstall: CompiledMethod selector: Symbol -> CompiledMethod'
      'primRemoveSelector: any -> Boolean'
      'primSubclass: any -> Class'
      'selectorsAndMethodsDo: any -> self'
      'shape -> ClassShape'
      'viewNames -> Array<any>'
      'viewsOfMethod: any -> Array | Array<any>'
      'withAllSuperclassesDo: any -> self').
    env classSide: 'Behavior' sigs: #(
      'primReshape: any -> Integer').
    env class: 'BlockClosure' sigs: #(
      'isClosed -> Boolean'
      'sourceText -> String | nil'
      'withSelector: any -> self').
    env class: 'Boolean' sigs: #(
      'outlineLiteral -> String').
    env class: 'Capability' sigs: #(
      'allows: any -> Boolean'
      'attenuateTo: any -> Capability'
      'isRevoked -> Boolean'
      'isRoot -> Boolean'
      'kinds -> OrderedCollection<any>').
    env classSide: 'Capability' sigs: #(
      'isGranted: any -> Boolean').
    env class: 'Class' sigs: #(
      'allSuperclasses -> OrderedCollection'
      'article -> String'
      'dbPutOn: any -> self'
      'instanceVariableNames: any -> self'
      'primInstanceVariableNames: any -> self'
      'primSubclass: any -> Class'
      'subclass: any -> Class').
    env class: 'CompiledMethod' sigs: #(
      'allLiteralsDo: any -> self'
      'sendsSelector: any -> Boolean').
    env class: 'False' sigs: #(
      'dbPutOn: any -> self').
    env class: 'Metaclass' sigs: #(
      'dbPutOn: any -> self').
    env class: 'Object' sigs: #(
      'become: any -> self'
      'becomeForward: any -> self'
      'match: Array -> any'
      'match: Array otherwise: BlockClosure -> any'
      'print -> self'
      'restrictedTo: String | TyType -> any'
      'shellDefaultActionIn: any -> self'
      'spill -> SheetSpill'
      'wc -> WcCount').
    env class: 'StructureMirror' sigs: #(
      'isRoot -> Boolean').
    "Expectation>>match: (critère du framework de tests) n'est pas le filtrage d'Object (types valeurs 5)"
    env class: 'Expectation' sigs: #(
      'match: any -> any').
    env class: 'True' sigs: #(
      'dbPutOn: any -> self').
    env class: 'UndefinedObject' sigs: #(
      'dbPutOn: any -> self')
  ]
  "Noyau-Dates"
  dates: env [
    env class: 'Date' sigs: #(
      'asDateTime -> DateTime'
      'atTime: any -> DateTime'
      'outlineLiteral -> String').
    env class: 'DateTime' sigs: #(
      '+ any -> DateTime'
      '- any -> DateTime | Duration'
      'asLocal -> DateTime'
      'asUTC -> DateTime'
      'atTime: any -> DateTime'
      'date -> Date'
      'day -> Integer'
      'dayOfWeek -> Integer'
      'isoString -> String'
      'month -> Integer'
      'offset: any -> DateTime'
      'setSeconds: any offset: any -> self'
      'time -> Time'
      'year -> Integer').
    env classSide: 'DateTime' sigs: #(
      'date: any time: any -> DateTime'
      'date: any time: any offset: any -> DateTime'
      'fromString: any -> DateTime | nil'
      'localSeconds: any offset: any -> DateTime'
      'now -> DateTime'
      'offsetString: any -> String'
      'unixSeconds: any offset: any -> DateTime'
      'wallClock -> Array<any>'
      'year: any month: any day: any hour: any minute: any -> DateTime').
    env class: 'Duration' sigs: #(
      '* any -> Duration'
      '- any -> Duration'
      'abs -> Duration'
      'negated -> Duration'
      'setSeconds: any -> self').
    env classSide: 'Duration' sigs: #(
      'days: any -> Duration'
      'fromString: any -> Duration | nil'
      'hours: any -> Duration'
      'minutes: any -> Duration'
      'seconds: any -> Duration'
      'weeks: any -> Duration'
      'zero -> Duration').
    env class: 'Time' sigs: #(
      '+ any -> Time'
      '- any -> Duration | Time').
    env classSide: 'Time' sigs: #(
      'fromSeconds: any -> Time'
      'midnight -> Time'
      'noon -> Time'
      'now -> Time')
  ]
  "Noyau-Exceptions"
  exceptions: env [
    env class: 'Context' sigs: #(
      'canBeRestarted -> Boolean'
      'label -> String'
      'nonLocalReturn: any -> self'
      'primRestart -> self'
      'runUnwindBlocksTo: any -> self'
      'variables -> OrderedCollection').
    env class: 'Exception' sigs: #(
      'debugFrames -> OrderedCollection'
      'reportUnhandledIn: any -> self'
      'unwindTo: any value: any -> self').
    env classSide: 'Exception' sigs: #(
      ', any -> ExceptionSet').
    env class: 'ExceptionSet' ivars: #(
      'items'
      'OrderedCollection<any>').
    env class: 'ExceptionSet' sigs: #(
      ', any -> self'
      'add: any -> self'
      'handles: any -> Boolean').
    env class: 'IllegalResumeAttempt' ivars: #(
      'exception'
      'Exception').
    env class: 'MessageNotUnderstood' sigs: #(
      'message: any receiver: any -> self').
    env class: 'Warning' sigs: #(
      'defaultAction -> nil')
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: TypeDeclarations"
