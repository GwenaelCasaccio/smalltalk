"Typage : déclarations des méthodes à primitive du noyau (séparées du code, comme KernelTypes).
 Le vérificateur et l'inférence ne lisent pas une primitive : sans déclaration, une méthode à
 primitive rend any, et toute méthode qui la rend (^self primXxx) aussi. Chaque type déclaré
 décrit ce que rend la primitive (une primitive qui ne revient pas : never). Quand le résultat
 dépend de l'appel (perform:, valeur d'une globale, réponse d'un autre monde…), il reste any.
 Le type est celui du succès de la primitive : son code de repli (la primitive refuse son receveur
 ou ses arguments) n'est pas vérifié contre lui ; nil n'y figure que si la primitive le rend
 vraiment (ownMethodAt:, primVerifyIn:, primSpawn: refusé…).
 tests/stl/38-typesprims.st vérifie que toute méthode à primitive du système a une signature sur
 sa propre classe (déclarée ici, dans KernelTypes, ou par ses pragmas)."
TypeDeclarations subclass: PrimitiveTypes [
  declareIn: env [
    self objects: env.
    self numbers: env.
    self strings: env.
    self classes: env.
    self processes: env.
    self system: env.
    self vms: env.
    self tools: env
  ]
  objects: env [
    env class: 'Object' sigs: #(
      'basicClass -> any'
      'basicAt: Integer compareAndSwap: any with: any -> Boolean' 'basicAt: Integer fetchAdd: Integer -> Integer'
      'basicAt: Integer swap: any -> any' 'instVarAt: Integer compareAndSwap: any with: any -> Boolean'
      'instVarAt: Integer fetchAdd: Integer -> Integer' 'instVarAt: Integer swap: any -> any'
      'dbIsWatched -> Boolean' 'primDbWatch: Boolean -> Boolean' 'instSize -> Integer' 'isReadOnlyObject -> Boolean'
      'perform: Symbol with: any with: any -> any' 'perform: Symbol with: any with: any with: any -> any'
      'perform: Symbol with: any with: any with: any with: any -> any'
      'perform: Symbol with: any with: any with: any with: any with: any -> any'
      'perform: Symbol with: any with: any with: any with: any with: any with: any -> any'
      'primAtomicMask: Boolean -> Boolean' 'primBacktrace -> self' 'primContext -> Context'
      'primDnu: Message -> never' 'primError: String -> never' 'primFail: any -> any'
      'primPrintInt: Integer -> self' 'primPutChar: Integer -> self' 'primPutString: String -> self').
    env class: 'Array' sigs: #('primAllStringsMax: Integer -> Boolean' 'primBSearch: any count: Integer inner: Boolean -> Integer'
      'primBecome: Array -> self' 'primBecomeForward: Array -> self' 'primFrom: Integer to: Integer put: any -> self').
    env class: 'SequenceableCollection' sigs: #('primReplaceFrom: Integer to: Integer with: any startingAt: Integer -> self').
    env class: 'LargePositiveInteger' sigs: #('primBytesFrom: Integer to: Integer with: Integer startingAt: Integer -> self').
    "mandataires : messages auxquels leur gestionnaire répond lui-même"
    #('MembraneRef' 'Mock') do: [:n |
      env class: n sigs: #('class -> any' 'basicClass -> any' 'identityHash -> Integer')].
    "mandataires typés par ce qu'ils désignent (envois lointains : TypeChecker>>farTargetOf:selector:)"
    #('EventualRef' 'FarRef' 'LightRef' 'Promise') do: [:n |
      env class: n , '<T>' sigs: #('class -> any' 'basicClass -> any' 'identityHash -> Integer')].
    env class: 'Promise<T>' sigs: #('wait -> T').
    env class: 'Object' sigs: #('eventual -> EventualRef<self>').
    env class: 'BlockClosure' sigs: #('onDo: any handler: [:Exception | any] -> any' 'primNewProcess -> Process'
      'value: any value: any value: any value: any -> any').
    env class: 'Context' sigs: #('primRestart: StructureMirror -> self' 'primReturnValue: any -> never' 'primUnwindValue: any -> never').
    env class: 'CompiledMethod' sigs: #('primRunWithReceiver: any -> any' 'primVerifyIn: any -> String | nil'
      'valueWithReceiver: any -> any' 'valueWithReceiver: any arguments: Array -> any' 'isVatCode -> Boolean' 'primMarkVatCode -> self'
      'sendProfile -> Array | nil' 'optimizedVersion -> any').
    env class: 'Semaphore' sigs: #('signal -> self' 'wait -> self').
    env classSide: 'Wire' sigs: #('encode: any -> String' 'encodeValues: any -> String | nil' 'encode: any tag: Character -> String' 'decode: String -> any' 'decode: String from: Integer -> any').
    env classSide: 'WeakRef' sigs: #('clearedCount -> Integer' 'primNew: any -> Integer' 'primGet: Integer -> any'
      'primFree: Integer -> any' 'primFinalizer: Semaphore | nil -> any')
  ]
  numbers: env [
    "généralité : le résultat est du genre de l'argument (Integer + Integer : Integer, + Float :
     Float, + Fraction : Fraction) ; la primitive traite deux SmallIntegers, son repli les autres
     (un résultat hors des SmallIntegers est un grand entier : un entier littéral est typé Integer)"
    env class: 'SmallInteger' sigs: #('<N: Number> + N -> N' '<N: Number> - N -> N' '<N: Number> * N -> N'
      '// Number -> Integer' '<N: Number> \\ N -> N' 'quo: Number -> Integer'
      '< Number -> Boolean' '<= Number -> Boolean' '> Number -> Boolean' '>= Number -> Boolean'
      '= any -> Boolean' '~= any -> Boolean'
      'bitAnd: Integer -> Integer' 'bitOr: Integer -> Integer' 'bitXor: Integer -> Integer' 'bitShift: Integer -> Integer').
    "flottants : un argument SmallInteger est converti ; le résultat est un Float (SmallFloat64 ou
     BoxedFloat64)"
    env class: 'Float' sigs: #('+ Number -> Float' '- Number -> Float' '* Number -> Float' '/ Number -> Float'
      '< Number -> Boolean' '<= Number -> Boolean' '> Number -> Boolean' '>= Number -> Boolean'
      '= any -> Boolean' '~= any -> Boolean' 'hash -> Integer' 'truncated -> Integer'
      'primMath: Integer -> Float' 'primBin: Integer with: Number -> Float' 'primPrintString -> String').
    env classSide: 'Float' sigs: #('readFrom: String -> Float | nil').
    "grands entiers (étape 5) : primitives sur les magnitudes, le signe est donné"
    env class: 'Integer' sigs: #('asFloat -> Float' 'primDigitAdd: Integer negative: Boolean -> Integer'
      'primDigitSubtract: Integer negative: Boolean -> Integer' 'primDigitMultiply: Integer negative: Boolean -> Integer'
      'primDigitDivide: Integer negative: Boolean -> Array<Integer>' 'primDigitCompare: Integer -> Integer').
    env class: 'Character' sigs: #('= any -> Boolean' 'primUnicode: Integer -> any')
  ]
  strings: env [
    env class: 'String' sigs: #('hash -> Integer' 'hexToBytes -> String' 'indexOfSubstringIgnoringCase: String -> Integer'
      'primByteIndexOfCodePoint: Integer -> Integer' 'primByteIndexOfColumn: Integer -> Integer'
      'primCharStep: Integer by: Integer -> Integer' 'primCodePointAt: Integer -> Integer'
      'primCodePoints -> Array<Integer>' 'primColumnsUpTo: Integer -> Integer'
      'primCommonPrefix: String -> Integer' 'primCommonSuffix: String -> Integer' 'primCompare: String -> Integer'
      'primCount: Integer from: Integer to: Integer -> Integer' 'primNewlinesFrom: Integer to: Integer -> Array'
      'primNormalizePath -> String' 'primSpan: any mask: Integer from: Integer to: Integer -> Integer'
      'primSplitNul -> Array<String>' 'primStatFieldsAt: Integer named: any -> Array'
      'primSymbolFrom: Integer to: Integer -> Symbol' 'primUtf8Case: Integer -> String'
      'primUtf8Info: Integer -> any' 'primUtf8Reverse -> String').
    env classSide: 'String' sigs: #('primFromCodePoints: Array -> String').
    "enveloppes d'une primitive dont le résultat dépend de l'argument"
    env class: 'String' sigs: #('utf8Size -> Integer' 'isValidUtf8 -> Boolean' 'isAscii -> Boolean').
    env class: 'Symbol' sigs: #('hash -> Integer').
    env classSide: 'Symbol' sigs: #('globalNamed: String -> Symbol').
    env classSide: 'Highlighter' sigs: #('primScan: String state: any -> Array').
    env class: 'Screen' sigs: #('primBlit: Screen x: Integer y: Integer clip: Rect -> self' 'primFill: Rect value: Integer -> self'
      'primLines: any from: Integer x: Integer y: Integer width: Integer height: Integer attr: Integer mark: any markAttr: any clip: Rect skip: Integer ellipsis: any -> self'
      'primRecolor: any line: String attrs: any x: Integer y: Integer skip: Integer width: Integer clip: Rect -> self'
      'primRender -> any' 'primText: String x: Integer y: Integer attr: Integer clip: Rect max: Integer pad: any -> any')
  ]
  classes: env [
    env class: 'HeapWalker' sigs: #('primWalk: any limit: Integer -> Boolean').
    env class: 'Behavior' sigs: #('ownMethodAt: Symbol -> CompiledMethod | nil'
      'primAddInstVarNames: String mirror: StructureMirror -> self' 'primClassVariables: Array mirror: StructureMirror -> self'
      'primCompile: String mirror: StructureMirror -> CompiledMethod | Array'
      'primCompile: String view: Array symbols: VatSymbols mirror: StructureMirror -> CompiledMethod | Array'
      'primCompile: String scope: Array mirror: StructureMirror -> CompiledMethod | Array'
      'primInstall: CompiledMethod selector: Symbol mirror: StructureMirror -> CompiledMethod'
      'primPrivateSubclass: Symbol mirror: StructureMirror -> Class' 'primSubclass: Symbol mirror: StructureMirror -> Class'
      'primRemoveSelector: Symbol mirror: StructureMirror -> Boolean').
    env classSide: 'Behavior' sigs: #('primReshape: Array mirror: StructureMirror -> Integer').
    env class: 'Class' sigs: #('basicNew -> any' 'basicNew: Integer -> any' 'canUnderstand: Symbol -> Boolean' 'name -> String'
      'superclass -> Behavior | nil').
    env class: 'Metaclass' sigs: #('canUnderstand: Symbol -> Boolean' 'soleInstance -> Class' 'superclass -> Behavior | nil').
    env class: 'StructureMirror' sigs: #('allows: any -> Boolean' 'attenuateTo: Array | nil -> StructureMirror' 'revoke -> self'
      'unsafeAt: Integer of: any put: any -> any' 'linkOptimized: any for: any dependencies: Array -> any'
      'deoptimize: any above: any frames: Array -> any' 'optimizerControl: any -> any').
    env classSide: 'StructureMirror' sigs: #('primSystem -> StructureMirror | nil' 'unsafeWriteCount -> Integer').
    env class: 'Capability' sigs: #('primAttenuate: Integer -> Capability' 'revoke -> self' 'primMask -> Integer' 'grant: [any] -> any').
    env classSide: 'Capability' sigs: #('primSystem -> Capability | nil' 'primGranted: Integer -> Boolean').
    env classSide: 'Primitive' sigs: #('primInfo: any -> Array | nil').
    env class: 'ImageLoader' sigs: #('primInstall: String roots: String weak: String source: String | nil -> any').
    env class: 'PortCell' sigs: #('dispatch: Array -> any').
    env class: 'LiveObjectMirror' sigs: #('primClassOf: any -> any' 'primBasicSizeOf: any -> Integer'
      'primInstSizeOf: any -> Integer' 'primIsReadOnly: any -> Boolean' 'primBasicAt: Integer of: any -> any' 'primInstVarAt: Integer of: any -> any').
    env class: 'ProxyHandler' sigs: #('targetOf: any -> any' 'identityHashOf: any -> Integer').
    env class: 'ProxyCore' sigs: #('basicClass -> any' 'class -> any' 'perform: Symbol -> any' 'perform: Symbol with: any -> any'
      'perform: Symbol with: any with: any -> any' 'perform: Symbol with: any with: any with: any -> any').
    env classSide: 'Proxy' sigs: #('primTarget: any handler: ProxyHandler unwrap: Boolean -> any' 'handlerOf: any -> ProxyHandler | nil' 'field: Integer of: any -> any').
    env classSide: 'PortCell' sigs: #('primPush: any on: Process | nil -> any' 'primPop: any -> any' 'primCurrent -> any').
    env class: 'VatSymbols' sigs: #('intern: String -> Symbol').
    env classSide: 'VatSymbols' sigs: #('imports: Array -> VatSymbols').
    env class: 'Vat' sigs: #('primSetSymbols: VatSymbols -> self').
    env classSide: 'Vat' sigs: #('primRetained: Array -> Array<Integer>' 'primDenialLog: Boolean -> Array<Integer>').
    env classSide: 'Compiler' sigs: #('primCompile: String for: any -> CompiledMethod | Array'
      'primCompile: String for: any view: Array -> CompiledMethod | Array'
      'primCompile: String for: any view: Array symbols: VatSymbols -> CompiledMethod | Array'
      'primSourceLimit -> Integer' 'primUseSmalltalk: Boolean | nil -> Boolean').
    env classSide: 'StCompiler' sigs: #('primGlobalAt: String create: Boolean -> Association | nil'
      'primLispCompile: String in: any -> CompiledMethod | Array').
    env classSide: 'StLoader' sigs: #('primLoadError: Integer message: String -> self' 'primQuitting -> Boolean').
    env classSide: 'StParser' sigs: #('primLispDump: String kind: Integer flags: Integer -> String').
    env classSide: 'StScanner' sigs: #('primLispTokens: String -> Array').
    env classSide: 'ModelEnvironment' sigs: #('primParse: String -> Array' 'primParseMethod: String -> Array').
    env classSide: 'ModelClassMirror' sigs: #('primCheck: String ivars: Array classVars: Array globals: Array -> Array').
    env classSide: 'Changes' sigs: #('primParseCommands: String -> Array').
    env classSide: 'SystemOrganizer' sigs: #('primTakeLoaded -> Array')
  ]
  processes: env [
    env class: 'Process' sigs: #('allocatedBytes -> Integer' 'primAllocBudget: Integer | nil -> self' 'primInject: [any] -> self' 'primPrepareTermination -> self' 'primSetVat: any -> self'
      'primTerminate -> self' 'priority: Integer -> self' 'resume -> self' 'suspend -> self').
    env classSide: 'Process' sigs: #('primAllProcesses -> Array').
    env class: 'ProcessScheduler' sigs: #('activeProcess -> Process' 'mainProcess -> Process' 'primIdle -> self'
      'timeSlice: Integer -> Integer' 'yield -> self').
    env classSide: 'Delay' sigs: #('clock -> Integer' 'primSchedule: Integer | nil -> self').
    env classSide: 'DebugSession' sigs: #('primRunTo: Integer method: CompiledMethod floor: any -> Boolean'
      'primStep: Integer context: any floor: any flags: Integer -> Boolean' 'primStepOff -> any'
      'primStopBlock: any -> any' 'primStopContext -> Context | nil').
    env class: 'UserInterrupt' sigs: #('primInterrupted -> any').
    env class: 'SystemExit' sigs: #('primQuit -> any')
  ]
  system: env [
    env class: 'SystemDictionary' sigs: #('at: any -> any' 'at: any put: any -> any' 'includesKey: any -> Boolean'
      'classGeneration -> Integer | nil' 'compact -> self' 'gcAtOnce -> self' 'globalNames -> Array' 'isInContainer -> Boolean' 'lispMemory -> Array'
      'primAllClasses -> Array' 'primGcStats -> Dictionary' 'primGcStep: any -> any' 'primInterrupt: Integer enable: Boolean -> self'
      'primInterruptKey: Integer | nil -> any' 'primInterruptMask: Boolean -> Boolean'
      'primLoadSource: String mirror: StructureMirror -> String | nil' 'primRaise: Integer -> self'
      'primRemoveKey: String mirror: StructureMirror -> any').
    env classSide: 'Fs' sigs: #('primFetch -> String' 'primSys: Integer a: any b: any -> Integer'
      'primSys: Integer a: any b: any dir: any -> Integer' 'primSys: Integer a: any b: any dir: any env: any -> Integer'
      'capSys: Integer a: any b: any cap: Capability -> Integer' 'capSys: Integer a: any b: any dir: any cap: Capability -> Integer'
      'capSys: Integer a: any b: any dir: any env: any cap: Capability -> Integer'
      'ambientSys: Integer a: any b: any -> Integer' 'ambientSys: Integer a: any b: any dir: any -> Integer'
      'ambientSys: Integer a: any b: any dir: any env: any -> Integer').
    env classSide: 'Terminal' sigs: #('flush -> self' 'primInputReady -> Boolean' 'primReadEvent -> Integer'
      'primWaitInput: Semaphore -> self' 'primWakeInput -> self' 'sizeCode -> Integer').
    env classSide: 'ObjectDB' sigs: #('primDirtyCapacity: Integer -> Integer' 'primDirtyRaise: Boolean -> Boolean'
      'primTakeDirty -> Array | Integer').
    env class: 'DbCodec' sigs: #('primEncode: any id: Integer slots: any format: Integer oids: any empty: any -> String'
      'primFill: any bytes: String at: Integer size: Integer slots: any format: Integer empty: any -> Array'
      'primRefsIn: String at: Integer fields: Integer size: Integer format: Integer -> Array'
      'primRefsOf: any slots: any format: Integer empty: any -> Array').
    env classSide: 'Profiler' sigs: #('isRunning -> Boolean' 'primData -> Array' 'primStart: Integer counts: Boolean -> self'
      'primStop -> self')
  ]
  vms: env [
    env classSide: 'VmWorld' sigs: #('primSpawn: String -> Integer | nil' 'primBoot: String sources: Array size: Integer -> Integer | nil'
      'primSend: Integer bytes: String -> Integer' 'primReceive: Integer -> String | Integer' 'primState: Integer -> Integer'
      'primState: Integer detail: Boolean -> Integer' 'primKill: Integer -> Integer' 'primFailure: Integer -> String | nil'
      'primBudget: Integer n: any -> Integer' 'primSeal -> Boolean' 'primCompileRequest: String -> CompiledMethod | Array'
      'primLispUsed -> Integer' 'primDie: Integer -> nil' 'primLink: Integer with: Integer -> any' 'primVmOp: Integer args: String data: any -> any').
    env classSide: 'World' sigs: #('bootTemplateWanted -> Boolean' 'primKernelNames -> Array' 'primKernelSource: String -> String | nil')
  ]
  tools: env [
    env classSide: 'LispEnvironment' sigs: #('primQuery: Integer with: any -> any' 'primCompile: String name: String line: Integer -> any').
    env classSide: 'LispLocalDebuggee' sigs: #('primOpen: String name: String heap: Integer stack: Integer -> any'
      'primCommand: Integer text: String -> String | nil' 'primClose: Integer -> Boolean')
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: TypeDeclarations"
