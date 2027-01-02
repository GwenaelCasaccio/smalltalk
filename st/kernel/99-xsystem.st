"Smalltalk système (épique #299, étape 1, #301 ; docs/smalltalk-systeme.md) : le dialecte du runtime,
 sans objets ni envois dynamiques, compilé plus tard en instructions de la VM. Ici l'analyse seulement :
 SysAnalyzer lit le source d'un ou plusieurs modules (StParser), résout les noms, convertit chaque
 fonction en tableaux étiquetés, et la grammaire d'arbres totale SysDialect vérifie qu'on ne sort pas du
 dialecte. Toute construction refusée l'est par une SysDialectError à sa ligne et sa colonne."

Error subclass: SysDialectError [
  | line column |
  SysDialectError class >> signal: aString line: l column: c [ ^self new setLine: l column: c; signal: aString ]
  setLine: l column: c [ line := l. column := c ]
  line [ ^line ]
  column [ ^column ]
  "ligne:colonne : message"
  description [ ^line printString , ':' , column printString , ': ' , self messageText ]
]

"une fonction : sélecteur (côté classe du module), arguments, temporaires (de la fonction et de ses
 blocs inlinés), pragmas (sélecteurs), arbre vérifié"
Object subclass: SysFunction [
  | module selector argumentNames temporaryNames pragmas tree node typePragmas argumentTypes returnType variableTypes lispName invariant |
  SysFunction class >> module: m node: aMethodNode [ ^self new setModule: m node: aMethodNode ]
  setModule: m node: aMethodNode [
    module := m. node := aMethodNode. selector := aMethodNode selector.
    argumentNames := aMethodNode argumentNames asArray collect: [:n | n asSymbol].
    pragmas := ((aMethodNode pragmas reject: [:p | p arguments notEmpty]) collect: [:p | p selector]) asArray.
    "<lisp: 'nom'> : la fonction Lisp que celle-ci remplace (coexistence, étape 4)"
    aMethodNode pragmas do: [:p | p selector == #lisp: ifTrue: [lispName := p arguments first]].
    "<invariant: 'inv-…'> : la valeur pliée d'un invariant du runtime (17-invariants.lisp) tant qu'il
     tient ; ses dépendants (SysCompiler>>invariantsOf:) reprennent leur Lisp d'origine à la rupture"
    aMethodNode pragmas do: [:p | p selector == #invariant: ifTrue: [invariant := p arguments first]].
    typePragmas := (aMethodNode pragmas select: [:p | p arguments notEmpty and: [p selector ~~ #lisp: and: [p selector ~~ #invariant: and: [p selector ~~ #op:]]]]) asArray.
    temporaryNames := #()
  ]
  lispName [ ^lispName ]
  invariant [ ^invariant ]
  "(#704) <op: k>: the bytecodes this function handles, a case of its own in the dispatch function of
   its module (<opDispatch>, SysCompiler>>caseOf:value:)"
  opcodes [ ^((node pragmas select: [:p | p selector == #op:]) collect: [:p | p arguments first]) asArray ]
  typePragmas [ ^typePragmas ]
  "types (SysType) : des arguments dans l'ordre, du résultat, des temporaires déclarés ; Word par défaut"
  argumentTypes [ ^argumentTypes ]
  argumentTypes: anArray [ argumentTypes := anArray ]
  returnType [ ^returnType ]
  returnType: aType [ returnType := aType ]
  variableTypes [ ^variableTypes ]
  variableTypes: aDictionary [ variableTypes := aDictionary ]
  typeOfArgument: aSymbol [ ^argumentTypes at: (argumentNames indexOf: aSymbol) ]
  module [ ^module ]
  selector [ ^selector ]
  node [ ^node ]
  numArgs [ ^argumentNames size ]
  argumentNames [ ^argumentNames ]
  temporaryNames [ ^temporaryNames ]
  temporaryNames: anArray [ temporaryNames := anArray ]
  pragmas [ ^pragmas ]
  hasPragma: aSymbol [ ^pragmas includes: aSymbol ]
  isConstant [ ^self hasPragma: #constant ]
  isExpand [ ^self hasPragma: #expand ]
  tree [ ^tree ]
  tree: anArray [ tree := anArray ]
  printOn: aStream [ aStream nextPutAll: module name; nextPutAll: ' '; nextPutAll: selector ]
]

"un module : ses fonctions, ses globales (variables de classe, valeur initiale constante), ses
 constantes (fonctions <constant>), ses racines et transitoires (pragmas du corps)"
Object subclass: SysModuleInfo [
  | name functions globals constants roots transients globalTypes typePragmas |
  SysModuleInfo class >> named: aSymbol [ ^self new setName: aSymbol ]
  setName: aSymbol [
    name := aSymbol. functions := Dictionary new. globals := Dictionary new. constants := Dictionary new.
    roots := #(). transients := #(). globalTypes := Dictionary new. typePragmas := OrderedCollection new
  ]
  globalTypes [ ^globalTypes ]
  typePragmas [ ^typePragmas ]
  typeOfGlobal: aSymbol [ ^globalTypes at: aSymbol ifAbsent: [SysType word] ]
  name [ ^name ]
  functions [ ^functions ]
  globals [ ^globals ]
  constants [ ^constants ]
  roots [ ^roots ]
  roots: anArray [ roots := anArray ]
  transients [ ^transients ]
  transients: anArray [ transients := anArray ]
  functionAt: aSymbol [ ^functions at: aSymbol ifAbsent: [nil] ]
  defines: aSymbol [ ^functions includesKey: aSymbol ]
  printOn: aStream [ aStream nextPutAll: 'module '; nextPutAll: name ]
]

"une structure : champs d'un mot chacun, dans l'ordre (comme struct en Lisp)"
Object subclass: SysStructInfo [
  | name fields fieldTypes typePragmas |
  SysStructInfo class >> named: aSymbol fields: anArray [ ^self new setName: aSymbol fields: anArray ]
  setName: aSymbol fields: anArray [ name := aSymbol. fields := anArray. fieldTypes := Dictionary new. typePragmas := #() ]
  fieldTypes [ ^fieldTypes ]
  typePragmas [ ^typePragmas ]
  typePragmas: anArray [ typePragmas := anArray ]
  typeOfField: aSymbol [ ^fieldTypes at: aSymbol ifAbsent: [SysType word] ]
  name [ ^name ]
  fields [ ^fields ]
  "octets"
  size [ ^fields size * 8 ]
  offsetOf: aSymbol [ ^((fields indexOf: aSymbol) - 1) * 8 ]
  "Asm new, Asm size, Asm code: p, Asm code: p put: v"
  understands: aSelector [
    | i field |
    (aSelector == #new or: [aSelector == #size]) ifTrue: [^true].
    i := aSelector indexOf: $:.
    i < 2 ifTrue: [^false].
    field := (aSelector copyFrom: 1 to: i - 1) asSymbol.
    (i = aSelector size or: [(aSelector copyFrom: i + 1 to: aSelector size) = 'put:']) ifFalse: [^false].
    ^fields includes: field
  ]
  printOn: aStream [ aStream nextPutAll: 'structure '; nextPutAll: name ]
]

"résultat de l'analyse : modules et structures par nom"
Object subclass: SysProgram [
  | modules structs source lineStarts included includedSources |
  SysProgram class >> source: aString [ ^self new setSource: aString ]
  setSource: aString [ source := aString. modules := Dictionary new. structs := Dictionary new. included := Set new ]
  "modules d'un autre programme, déjà analysé (module de base SysRtBase, étape 10e) : connus pour les
   appels, l'inlining et les types, mais ni réanalysés ni compilés avec ce programme"
  include: aProgram [
    includedSources isNil ifTrue: [includedSources := Dictionary new].
    aProgram modules keysAndValuesDo: [:k :m | modules at: k put: m. included add: k. includedSources at: k put: aProgram source].
    aProgram structs keysAndValuesDo: [:k :st | structs at: k put: st]
  ]
  isIncluded: aModule [ ^included includes: aModule name ]
  "texte d'une fonction : dans le source de son programme (un module inclus a le sien)"
  sourceOfFunction: f [
    ^f node sourceIn: ((included includes: f module name) ifTrue: [includedSources at: f module name] ifFalse: [source])
  ]
  ownModules [ ^modules reject: [:m | included includes: m name] ]
  source [ ^source ]
  modules [ ^modules ]
  structs [ ^structs ]
  moduleNamed: aSymbol [ ^modules at: aSymbol ifAbsent: [nil] ]
  structNamed: aSymbol [ ^structs at: aSymbol ifAbsent: [nil] ]
  functions [ | r | r := OrderedCollection new. modules do: [:m | r addAll: m functions values]. ^r ]
  "position d'un nœud dans le source : {ligne. colonne}"
  positionOf: node [
    | start lo hi mid |
    start := node start.
    start isNil ifTrue: [^{node line ifNil: [1]. 1}].
    start := start min: source size.
    lineStarts isNil ifTrue: [self computeLineStarts].
    lo := 1. hi := lineStarts size.
    [lo < hi] whileTrue: [
      mid := lo + hi + 1 // 2.
      (lineStarts at: mid) <= start ifTrue: [lo := mid] ifFalse: [hi := mid - 1]].
    ^{lo. start - (lineStarts at: lo) + 1}
  ]
  "début (décalage, à partir de 0) de chaque ligne"
  computeLineStarts [
    | r |
    r := OrderedCollection new. r add: 0.
    "octets (les positions des nœuds en sont) ; at: décoderait l'UTF-8 depuis le début à chaque appel"
    1 to: source size do: [:k | (source basicAt: k) = 10 ifTrue: [r add: k]].
    lineStarts := r asArray
  ]
  lineStarts [ lineStarts isNil ifTrue: [self computeLineStarts]. ^lineStarts ]
]

"types machine (étape 2, #302) : entiers de taille fixe (Word = Int64), Bool, SmallInt (étiqueté, ne
 bouge pas), Oop (objet du tas : bouge à une collecte), Fn (adresse d'une fonction), Ptr<T> (adresse
 d'un T hors du tas), une structure (adresse d'une structure) ; Mixed : objet ou mot selon le chemin"
Object subclass: SysType [
  | kind target |
  SysType class >> kind: aSymbol target: t [ ^self new setKind: aSymbol target: t ]
  SysType class >> named: aSymbol [ ^self kind: aSymbol target: nil ]
  SysType class >> word [ ^self named: #Word ]
  SysType class >> bool [ ^self named: #Bool ]
  SysType class >> oop [ ^self named: #Oop ]
  SysType class >> fn [ ^self named: #Fn ]
  SysType class >> mixed [ ^self named: #Mixed ]
  SysType class >> ptr: aType [ ^self kind: #Ptr target: aType ]
  SysType class >> struct: aSymbol [ ^self kind: #Struct target: aSymbol ]
  SysType class >> integerNames [ ^#(#Word #Int8 #UInt8 #Int16 #UInt16 #Int32 #UInt32 #Int64 #UInt64 #Bool #SmallInt) ]
  "'Ptr<UInt8>', 'Oop', un nom de structure… ; aBlock reçoit le message d'erreur"
  SysType class >> parse: aString in: aProgram ifFail: aBlock [
    | t inner |
    t := aString trimSeparators.
    ((t startsWith: 'Ptr<') and: [t last = $>]) ifTrue: [
      inner := self parse: (t copyFrom: 5 to: t size - 1) in: aProgram ifFail: [:m | ^aBlock value: m].
      ^self ptr: inner].
    (self integerNames includes: t asSymbol) ifTrue: [^self named: t asSymbol].
    (#('Oop' 'Fn') includes: t) ifTrue: [^self named: t asSymbol].
    (aProgram notNil and: [(aProgram structNamed: t asSymbol) notNil]) ifTrue: [^self struct: t asSymbol].
    ^aBlock value: 'type inconnu : ' , t
  ]
  setKind: aSymbol target: t [ kind := aSymbol. target := t ]
  kind [ ^kind ]
  target [ ^target ]
  isInteger [ ^self class integerNames includes: kind ]
  isOop [ ^kind == #Oop ]
  isPtr [ ^kind == #Ptr ]
  isStruct [ ^kind == #Struct ]
  isFn [ ^kind == #Fn ]
  isMixed [ ^kind == #Mixed ]
  "adresse hors du tas, utilisable comme un mot"
  isAddress [ ^self isPtr or: [self isStruct or: [self isFn]] ]
  "largeur en octets d'un entier (Word, Int64 : 8 ; Bool, SmallInt : 8)"
  width [
    (#(#Int8 #UInt8) includes: kind) ifTrue: [^1].
    (#(#Int16 #UInt16) includes: kind) ifTrue: [^2].
    (#(#Int32 #UInt32) includes: kind) ifTrue: [^4].
    ^8
  ]
  = other [ ^(other isKindOf: SysType) and: [kind == other kind and: [target = other target]] ]
  hash [ ^kind hash ]
  printOn: aStream [
    kind == #Ptr ifTrue: [aStream nextPutAll: 'Ptr<'; print: target; nextPutAll: '>'. ^self].
    kind == #Struct ifTrue: [aStream nextPutAll: target. ^self].
    aStream nextPutAll: kind
  ]
  "une valeur de type other peut-elle être rangée dans une variable de ce type ?"
  canReceive: other [
    self = other ifTrue: [^true].
    (self isInteger and: [other isInteger]) ifTrue: [^true].
    (kind == #Word and: [other isAddress]) ifTrue: [^true].
    (self isPtr and: [other isPtr]) ifTrue: [^target kind == #Word or: [other target kind == #Word]].
    ^false
  ]
  "réunion de deux branches"
  join: other [
    self = other ifTrue: [^self].
    (self isInteger and: [other isInteger]) ifTrue: [^SysType word].
    ((self isInteger or: [self isAddress]) and: [other isInteger or: [other isAddress]]) ifTrue: [^SysType word].
    ^SysType mixed
  ]
]

"lecture et vérification ; SysAnalyzer analyze: source -> SysProgram, ou SysDialectError"
Object subclass: SysAnalyzer [
  | program module function scopes temps builtins |
  SysAnalyzer class >> analyze: aString [
    ^self new analyze: aString including: ((self includesBase: aString) ifTrue: [self analyzeBase])
  ]
  "module de base (SysRtBase, étape 10e) : inclus dans tout autre programme qui le nomme ; ses fonctions
   y sont inlinées, ou appelées par leur nom Lisp (servies par son propre objet), jamais recompilées"
  SysAnalyzer class >> includesBase: aString [
    ^(aString includesSubstring: 'SysRtBase ') and: [(aString startsWith: 'SysModule subclass: SysRtBase ') not]
  ]
  SysAnalyzer class >> analyzeBase [ ^self new analyze: (SysRuntime sourceOf: #SysRtBase) including: nil ]
  SysAnalyzer class >> analyze: aString including: aProgram [ ^self new analyze: aString including: aProgram ]
  "pragmas permis sur une fonction"
  SysAnalyzer class >> functionPragmas [
    ^#(#inline #noinline #expand #constant #safepoint #noCollect #oopResult #barrier #staleOk #indirectSafe #opDispatch)
  ]
  "opérations de la VM nommées par leurs messages : receveur -> sélecteurs"
  SysAnalyzer class >> builtins [
    | d mem |
    d := Dictionary new.
    mem := Set new.
    #(#at: #at:put:) do: [:s | mem add: s].
    #('u8' 'i8' 'u16' 'i16' 'u32' 'i32' 'u64' 'i64') do: [:w |
      mem add: (w , 'At:') asSymbol; add: (w , 'At:put:') asSymbol].
    #(#copyTo:from:count: #fill:words:with: #compare:with:count: #in:count:find:count: #hash:count: #stringLength:
      #at:compareAndSwap:with: #at:atomicSwap: #at:atomicAdd: #at:atomicAnd: #at:atomicOr: #at:atomicXor: #heapBase #heapEnd #spareBase #spareEnd #framePointer) do: [:s | mem add: s].
    d at: #Memory put: mem.
    d at: #Sys put: (Set withAll: #(#op:p1:l1:p2:l2: #trap: #clock #idle: #idleQuiet: #inputReady #enableInterrupts
      #disableInterrupts #raise: #handler:at: #interruptKey: #quantum: #print: #putChar: #readKey #flush #terminalSize
      #interruptWanted)).
    d at: #Float put: (Set withAll: #(#add:to: #subtract:from: #multiply:by: #divide:by: #negated: #less:than:
      #lessOrEqual:than: #equal:to: #fromInteger: #truncated: #math:of: #binary:of:and: #print:into: #read:count:)).
    d at: #Lisp put: (Set withAll: #(#call: #call:with: #call:with:with: #call:with:with:with: #call:with:with:with:with:
      #call:with:with:with:with:with: #call:with:with:with:with:with:with: #at: #at:put: #addressOf:)).
    ^d
  ]
  isBuiltin: aSymbol [ ^builtins includesKey: aSymbol ]

  analyze: aString [ ^self analyze: aString including: nil ]
  "aProgram (ou nil) : programme déjà analysé dont les modules sont inclus (SysProgram>>include:)"
  analyze: aString including: aProgram [
    | ast |
    program := SysProgram source: aString.
    aProgram notNil ifTrue: [program include: aProgram].
    builtins := self class builtins.
    ast := [StParser parseProgram: aString] on: Error do: [:e |
      ^SysDialectError signal: 'syntaxe : ' , e messageText line: 1 column: 1].
    ast items do: [:item | self declare: item].
    self resolveTypes.
    program ownModules do: [:m | m functions do: [:f | self convert: f]].
    program ownModules do: [:m | m functions do: [:f | self check: f]].
    ^program
  ]

  "--- premier passage : modules, structures, globales, fonctions"
  declare: item [
    (item isKindOf: StClassNode) ifFalse: [^self refuseNode: item because: 'seulement des modules (SysModule subclass: …) et des structures (SysStruct subclass: …)'].
    item isDefinition ifFalse: [^self refuseNode: item because: 'extend hors du dialecte'].
    (self isBuiltin: item name) ifTrue: [^self refuseNode: item because: item name , ' est un nom réservé'].
    ((program moduleNamed: item name) notNil or: [(program structNamed: item name) notNil])
      ifTrue: [^self refuseNode: item because: item name , ' est défini deux fois'].
    item superclassName == #SysStruct ifTrue: [^self declareStruct: item].
    item superclassName == #SysModule ifTrue: [^self declareModule: item].
    self refuseNode: item because: 'superclasse SysModule ou SysStruct attendue'
  ]
  declareStruct: item [
    | s |
    item items do: [:i |
      (i isKindOf: StInstanceVariablesNode) ifFalse: [^self refuseNode: i because: 'une structure ne déclare que ses champs (| a b |)']].
    s := SysStructInfo named: item name fields: (item instanceVariableNames collect: [:n | n asSymbol]).
    item pragmas do: [:p |
      (p selector == #field:type: and: [p arguments first isSymbol and: [s fields includes: p arguments first]])
        ifFalse: [^self refuseNode: p because: 'pragma de structure : <field: #champ type: ''T''>']].
    s typePragmas: item pragmas asArray.
    program structs at: item name put: s
  ]
  declareModule: item [
    | m |
    m := SysModuleInfo named: item name.
    program modules at: item name put: m.
    item pragmas do: [:p | self declarePragma: p in: m].
    item items do: [:i |
      (i isKindOf: StInstanceVariablesNode) ifTrue: [^self refuseNode: i because: 'un module n''a pas de variables d''instance : des globales (Nom := valeur.)'].
      (i isKindOf: StClassVariableNode) ifTrue: [self declareGlobal: i in: m].
      i isMethod ifTrue: [self declareFunction: i in: m]]
  ]
  declarePragma: p in: m [
    | names |
    (p selector == #global:type: and: [p arguments first isSymbol]) ifTrue: [^m typePragmas add: p].
    ((p selector == #roots: or: [p selector == #transients:]) and: [p arguments size = 1
      and: [(names := p arguments first) isArray and: [names allSatisfy: [:n | n isSymbol]]]])
      ifFalse: [^self refuseNode: p because: 'pragma de module : <roots: #(…)>, <transients: #(…)> ou <global: #G type: ''T''>'].
    p selector == #roots: ifTrue: [m roots: names] ifFalse: [m transients: names]
  ]
  declareGlobal: i in: m [
    | v |
    v := i value.
    (v isLiteral and: [v isLiteralArray not and: [self isWordLiteral: v value]]) ifFalse: [^self refuseNode: i because: 'valeur initiale d''une globale : un entier, un caractère, true ou false'].
    (m globals includesKey: i name asSymbol) ifTrue: [^self refuseNode: i because: i name , ' est défini deux fois'].
    m globals at: i name asSymbol put: v value
  ]
  declareFunction: i in: m [
    | f |
    i classSide ifFalse: [^self refuseNode: i because: 'une fonction est une méthode de classe (' , m name , ' class >> …)'].
    i primitive = 0 ifFalse: [^self refuseNode: i because: 'pas de primitive dans le dialecte'].
    i pragmas do: [:p |
      (((self class functionPragmas includes: p selector) and: [p arguments isEmpty]) or: [(self isTypePragma: p) or: [p selector == #op: and: [p arguments first isInteger]]])
        ifFalse: [^self refuseNode: p because: 'pragma inconnu : <' , p selector , '>']].
    (m defines: i selector) ifTrue: [^self refuseNode: i because: m name , ' ' , i selector , ' est défini deux fois'].
    f := SysFunction module: m node: i.
    m functions at: i selector put: f.
    f isConstant ifTrue: [self declareConstant: f]
  ]
  "<constant> : ^littéral, sans argument"
  declareConstant: f [
    | st |
    st := f node statements.
    (f numArgs = 0 and: [st size = 1 and: [st first isReturn and: [st first value isLiteral
      and: [st first value isLiteralArray not and: [self isWordLiteral: st first value value]]]]])
      ifFalse: [^self refuseNode: f node because: 'une constante est ^littéral, sans argument'].
    f module constants at: f selector put: st first value value
  ]

  "<args: #(…) returns: 'T'>, <arg: #x type: 'T'>, <returns: 'T'>, <var: #t type: 'T'>"
  isTypePragma: p [
    | a |
    a := p arguments.
    p selector == #returns: ifTrue: [^a first isString].
    (p selector == #arg:type: or: [p selector == #var:type:]) ifTrue: [^a first isSymbol and: [(a at: 2) isString]].
    p selector == #args:returns: ifTrue: [^a first isArray and: [(a first allSatisfy: [:t | t isString]) and: [(a at: 2) isString]]].
    p selector == #args: ifTrue: [^a first isArray and: [a first allSatisfy: [:t | t isString]]].
    p selector == #lisp: ifTrue: [^a first isString and: [a first isSymbol not]].
    p selector == #invariant: ifTrue: [^a first isString and: [a first isSymbol not and: [a first startsWith: 'inv-']]].
    ^false
  ]
  "--- types : écrits dans les pragmas, lus quand tous les noms sont déclarés"
  type: aString at: aNode [
    ^SysType parse: aString in: program ifFail: [:msg | ^self refuseNode: aNode because: msg]
  ]
  resolveTypes [
    program structs do: [:s |
      s typePragmas do: [:p | s fieldTypes at: p arguments first put: (self type: (p arguments at: 2) at: p)]].
    program ownModules do: [:m |
      (m roots , m transients) do: [:g |
        (m globals includesKey: g) ifFalse: [^SysDialectError signal: m name , ' : racine ou transitoire inconnue : ' , g line: 1 column: 1]].
      m typePragmas do: [:p |
        (m globals includesKey: p arguments first) ifFalse: [^self refuseNode: p because: 'globale inconnue : ' , p arguments first].
        m globalTypes at: p arguments first put: (self type: (p arguments at: 2) at: p)].
      m functions do: [:f | self resolveTypesOf: f]]
  ]
  resolveTypesOf: f [
    | args vars ret |
    args := Array new: f numArgs withAll: SysType word.
    vars := Dictionary new.
    ret := SysType word.
    (f hasPragma: #oopResult) ifTrue: [ret := SysType oop].
    f typePragmas do: [:p | | a |
      a := p arguments.
      p selector == #returns: ifTrue: [ret := self type: a first at: p].
      (p selector == #args:returns: or: [p selector == #args:]) ifTrue: [
        a first size = f numArgs ifFalse: [^self refuseNode: p because: f numArgs printString , ' types d''arguments attendus'].
        a first doWithIndex: [:t :k | args at: k put: (self type: t at: p)].
        p selector == #args:returns: ifTrue: [ret := self type: (a at: 2) at: p]].
      p selector == #arg:type: ifTrue: [
        (f argumentNames includes: a first) ifFalse: [^self refuseNode: p because: 'argument inconnu : ' , a first].
        args at: (f argumentNames indexOf: a first) put: (self type: (a at: 2) at: p)].
      p selector == #var:type: ifTrue: [vars at: a first put: (self type: (a at: 2) at: p)]].
    f argumentTypes: args; returnType: ret; variableTypes: vars
  ]
  isTypeName: aString [ ^aString isString and: [aString isSymbol not and: [(SysType parse: aString in: program ifFail: [:m | nil]) notNil]] ]
  "position d'un nœud dans le source : {ligne. colonne}"
  positionOf: node [ ^program positionOf: node ]

  "--- deuxième passage : arbre étiqueté de chaque fonction (noms résolus)"
  convert: f [
    | body |
    module := f module. function := f.
    scopes := OrderedCollection new. temps := OrderedCollection new.
    self pushScope: f argumentNames.
    self pushScope: f node body temporaryNames.
    body := f node statements collect: [:s | self tree: s].
    f temporaryNames: temps asArray.
    f variableTypes keysDo: [:v | (temps includes: v) ifFalse: [self refuseNode: f node because: 'temporaire inconnu : ' , v]].
    f tree: {#function. body asArray. f node}
  ]
  pushScope: names [
    | syms |
    syms := names asArray collect: [:n | n asSymbol].
    syms do: [:n |
      (scopes anySatisfy: [:s | s includes: n]) ifTrue: [self refuseName: n because: n , ' masque une variable'].
      ((self isBuiltin: n) or: [(program moduleNamed: n) notNil or: [(program structNamed: n) notNil]])
        ifTrue: [self refuseName: n because: n , ' est un nom de module']].
    scopes addLast: syms asSet.
    (scopes size > 1) ifTrue: [temps addAll: syms]
  ]
  popScope [ scopes removeLast ]
  refuseName: n because: aString [ ^self refuseNode: function node because: aString ]
  tree: node [
    node isReturn ifTrue: [^{#return. self tree: node value. node}].
    node isAssignment ifTrue: [^{#assign. self variable: node variable. self tree: node value. node}].
    node isVariable ifTrue: [^self variable: node].
    node isLiteralArray ifTrue: [^{#lit. node literalArrayValue. node}].
    node isLiteral ifTrue: [^{#lit. node value. node}].
    node isBlock ifTrue: [^self block: node].
    node isCascade ifTrue: [^{#cascade. node}].
    node isBrace ifTrue: [^{#brace. (node children collect: [:c | self tree: c]) asArray. node}].
    node isMessage ifTrue: [^self message: node].
    ^{#other. node}
  ]
  block: node [
    | r |
    self pushScope: node argumentNames.
    self pushScope: (node temporaries asArray collect: [:v | v name]).
    r := {#block. node argumentNames asArray. (node statements collect: [:s | self tree: s]) asArray. node}.
    self popScope; popScope.
    ^r
  ]
  variable: node [
    | n |
    n := node name asSymbol.
    (scopes anySatisfy: [:s | s includes: n]) ifTrue: [^{#local. n. node}].
    (module globals includesKey: n) ifTrue: [^{#global. n. node}].
    n == #self ifTrue: [^{#self. node}].
    n == #true ifTrue: [^{#lit. 1. node}].
    n == #false ifTrue: [^{#lit. 0. node}].
    n == #nil ifTrue: [^{#bad. 'nil n''existe pas dans le dialecte (0, ou une constante du module)'. node}].
    (n == #super or: [n == #thisContext]) ifTrue: [^{#bad. n , ' hors du dialecte'. node}].
    (self isBuiltin: n) ifTrue: [^{#builtin. n. node}].
    (program moduleNamed: n) notNil ifTrue: [^{#module. n. node}].
    (program structNamed: n) notNil ifTrue: [^{#struct. n. node}].
    "fonction <expand> : un nom libre est un local de l'appelant (vérifié à l'expansion)"
    function isExpand ifTrue: [^{#local. n. node}].
    ^{#bad. 'nom inconnu : ' , n. node}
  ]
  message: node [
    | rcv args sel |
    sel := node selector.
    rcv := self tree: node receiver.
    args := (node arguments collect: [:a | self tree: a]) asArray.
    (rcv first == #builtin) ifTrue: [^self builtin: rcv first: sel args: args node: node].
    (rcv first == #self and: [(module defines: sel) and: [(module functionAt: sel) isConstant]])
      ifTrue: [^{#lit. module constants at: sel. node}].
    (rcv first == #module and: [| m f | m := program moduleNamed: (rcv at: 2). f := m functionAt: sel. f notNil and: [f isConstant]])
      ifTrue: [^{#lit. (program moduleNamed: (rcv at: 2)) constants at: sel. node}].
    ^{#send. sel. rcv. args. node}
  ]
  "appel d'une opération de la VM : littéraux exigés là où le Lisp les exige"
  builtin: rcv first: sel args: args node: node [
    | b |
    b := (rcv at: 2).
    ((builtins at: b) includes: sel) ifFalse: [^{#bad. b , ' ne connaît pas ' , sel. node}].
    (b == #Sys and: [sel == #trap:]) ifTrue: [
      (args first first == #lit and: [(args first at: 2) isInteger and: [(args first at: 2) >= 0]])
        ifFalse: [^{#bad. 'Sys trap: demande un entier littéral positif'. node}]].
    (b == #Lisp and: [args first first ~~ #lit or: [(args first at: 2) isString not or: [(args first at: 2) isSymbol]]])
      ifTrue: [^{#bad. 'Lisp ' , sel , ' demande le nom littéral (une chaîne)'. node}].
    ^{#send. sel. rcv. args. node}
  ]

  "--- troisième passage : la grammaire"
  check: f [
    module := f module. function := f.
    SysDialect ensureCompiled.
    (SysDialect new setAnalyzer: self) parse: {f tree} rule: #function
  ]

  "--- prédicats de la grammaire"
  isWordLiteral: v [
    v isInteger ifTrue: [^v between: -9223372036854775808 and: 9223372036854775807].
    v isCharacter ifTrue: [^true].
    ^v == true or: [v == false]
  ]
  "valeur d'un littéral : entier sur 64 bits, caractère (son code), chaîne (adresse de ses octets),
   symbole (adresse d'une fonction du module)"
  isValueLiteral: v [
    v isSymbol ifTrue: [^module defines: v].
    v isString ifTrue: [^true].
    ^self isWordLiteral: v
  ]
  isCaseKey: v [
    v isInteger ifTrue: [^v between: 0 and: 4095].
    ^v isArray and: [v notEmpty and: [v allSatisfy: [:k | k isInteger and: [k between: 0 and: 4095]]]]
  ]
  module: aSymbol defines: aSelector [
    | m |
    m := aSymbol isNil ifTrue: [module] ifFalse: [program moduleNamed: aSymbol].
    ^m notNil and: [m defines: aSelector]
  ]
  struct: aSymbol understands: aSelector [ ^(program structNamed: aSymbol) understands: aSelector ]
  isValueSelector: aSelector [ ^#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: aSelector ]
  isBinaryOperator: aSelector [
    ^#(#+ #- #* #quo: #rem: #bitAnd: #bitOr: #bitXor: #<< #>> #>>> #< #<= #> #>= #= #~= #== #~~) includes: aSelector
  ]
  isUnaryOperator: aSelector [ ^#(#negated #not #isZero) includes: aSelector ]
  isOverflowOperator: aSelector [ ^#(#+ #- #*) includes: aSelector ]

  "--- refus"
  refuseNode: node because: aString [
    | pos |
    pos := self positionOf: node.
    ^SysDialectError signal: aString line: pos first column: (pos at: 2)
  ]
  "élément que la grammaire n'a pu lire : la raison selon sa sorte"
  refuse: x [ ^self refuseNode: x last because: (self reasonFor: x) ]
  reasonFor: x [
    | tag sel |
    tag := x first.
    tag == #bad ifTrue: [^(x at: 2)].
    tag == #lit ifTrue: [
      (x at: 2) isFloat ifTrue: [^'pas de flottant littéral dans le dialecte (Float read:, ou ses bits)'].
      (x at: 2) isSymbol ifTrue: [^'fonction inconnue : #' , (x at: 2)].
      (x at: 2) isArray ifTrue: [^'tableau littéral hors du dialecte (seulement une clé de caseOf:)'].
      ^'littéral hors du dialecte : ' , (x at: 2) printString].
    tag == #cascade ifTrue: [^'cascade hors du dialecte'].
    tag == #brace ifTrue: [^'tableau {…} hors du dialecte (seulement dans caseOf:)'].
    tag == #block ifTrue: [^'bloc non inliné : seulement en argument de ifTrue:, and:, whileTrue:, to:do:, caseOf:…'].
    (tag == #module or: [tag == #struct or: [tag == #builtin]]) ifTrue: [^(x at: 2) , ' n''est pas une valeur'].
    tag == #self ifTrue: [^'self n''est pas une valeur (seulement le receveur d''un appel)'].
    (tag == #assign and: [(x at: 2) first == #bad]) ifTrue: [^((x at: 2) at: 2)].
    tag == #assign ifTrue: [^'affectation seulement à un local ou à une globale du module'].
    tag == #return ifTrue: [^'^ seulement en instruction'].
    tag == #send ifFalse: [^'construction hors du dialecte'].
    sel := (x at: 2).
    (#(#ifTrue: #ifFalse: #ifTrue:ifFalse: #ifFalse:ifTrue: #and: #or: #timesRepeat:) includes: sel)
      ifTrue: [^sel , ' demande des blocs littéraux sans argument'].
    (#(#whileTrue: #whileFalse: #whileTrue #whileFalse) includes: sel)
      ifTrue: [^sel , ' demande un bloc littéral sans argument en receveur (et en argument)'].
    (#(#to:do: #to:by:do:) includes: sel) ifTrue: [^sel , ' demande un bloc littéral à un argument (et un pas entier littéral non nul)'].
    (#(#caseOf: #caseOf:otherwise:) includes: sel) ifTrue: [^sel , ' demande {[clé] -> […]. …} : clés entières littérales de 0 à 4095'].
    sel == #as: ifTrue: [^'as: demande un type littéral (''Oop'', ''Ptr<UInt8>''…)'].
    sel == #ifOverflow: ifTrue: [^'ifOverflow: suit une addition, une soustraction ou une multiplication, avec un bloc littéral'].
    (x at: 3) first == #block ifTrue: [^'bloc non inliné : seulement en argument de ifTrue:, and:, whileTrue:, to:do:, caseOf:…'].
    (x at: 3) first == #module ifTrue: [^'fonction inconnue : ' , ((x at: 3) at: 2) , ' ' , sel].
    (x at: 3) first == #self ifTrue: [^'fonction inconnue : ' , module name , ' ' , sel].
    (x at: 3) first == #struct ifTrue: [^((x at: 3) at: 2) , ' n''a pas de champ pour ' , sel].
    (#(#// #\\) includes: sel) ifTrue: [^sel , ' hors du dialecte : quo: et rem: (division tronquée de la VM)'].
    ^'envoi dynamique hors du dialecte : ' , sel , ' (appels à un module, opérateurs, value… sur une fonction)'
  ]
]

"trois fonctions du runtime traduites à la main (étape 1), avec leurs types (étape 2) : une feuille,
 la barrière d'écriture du GC, le cache des méthodes de l'interpréteur ; reprises dans
 docs/smalltalk-systeme.md, analysées et vérifiées par tests/sunit/sysdialect.st et systypes.st"
Object subclass: SysExamples [

  "47-unicode.lisp : u8-decode-raw, u8-size, u8-store!"
  SysExamples class >> unicodeSource [ ^'SysModule subclass: SysUnicode [
  "u8-next : octet qui suit la dernière séquence décodée"
  Next := 0.
  "u8-decode-raw : point de code de la séquence à l''octet i des n octets à l''adresse p ; une séquence
   invalide rend son premier octet"
  SysUnicode class >> decode: p size: n at: i [
    | b k c j ok d |
    b := Memory u8At: p + i.
    k := b < 128 ifTrue: [0] ifFalse: [b < 194 ifTrue: [-1] ifFalse: [b < 224 ifTrue: [1] ifFalse: [
           b < 240 ifTrue: [2] ifFalse: [b < 245 ifTrue: [3] ifFalse: [-1]]]]].
    Next := i + 1.
    (k <= 0 or: [i + k >= n]) ifTrue: [^b].
    c := b bitAnd: (k = 1 ifTrue: [31] ifFalse: [k = 2 ifTrue: [15] ifFalse: [7]]).
    j := 1. ok := true.
    [ok and: [j <= k]] whileTrue: [
      d := Memory u8At: p + i + j.
      (d >= 128 and: [d < 192]) ifTrue: [c := (c << 6) bitOr: (d bitAnd: 63)] ifFalse: [ok := false].
      j := j + 1].
    (ok and: [(k = 2 and: [c < 2048]) or: [(k = 3 and: [c < 65536])
      or: [(c >= 55296 and: [c < 57344]) or: [c > 1114111]]]]) ifTrue: [ok := false].
    ok ifFalse: [^b].
    Next := i + k + 1.
    ^c
  ]
  "u8-size : longueur UTF-8 d''un point de code valide"
  SysUnicode class >> size: c [
    c < 128 ifTrue: [^1].
    c < 2048 ifTrue: [^2].
    c < 65536 ifTrue: [^3].
    ^4
  ]
  "u8-store! : écrit le point de code c à l''adresse p"
  SysUnicode class >> store: c at: p [
    c < 128 ifTrue: [^Memory u8At: p put: c].
    c < 2048 ifTrue: [
      Memory u8At: p put: (192 bitOr: c >> 6).
      ^Memory u8At: p + 1 put: (128 bitOr: (c bitAnd: 63))].
    c < 65536 ifTrue: [
      Memory u8At: p put: (224 bitOr: c >> 12).
      Memory u8At: p + 1 put: (128 bitOr: (c >> 6 bitAnd: 63)).
      ^Memory u8At: p + 2 put: (128 bitOr: (c bitAnd: 63))].
    Memory u8At: p put: (240 bitOr: c >> 18).
    Memory u8At: p + 1 put: (128 bitOr: (c >> 12 bitAnd: 63)).
    Memory u8At: p + 2 put: (128 bitOr: (c >> 6 bitAnd: 63)).
    ^Memory u8At: p + 3 put: (128 bitOr: (c bitAnd: 63))
  ]
]' ]

  "10-object.lisp et 15-gc.lisp : oop-at-put!, wb-at!, remember-at!, gc-shade! ; les globales
   appartiendront au module du GC, les fonctions pas encore traduites sont appelées dans le Lisp"
  SysExamples class >> barrierSource [ ^'SysModule subclass: SysBarrier [
  NurLo := 0. NurHi := 0. SthBase := 0. SthEnd := 0. PermHi := 0. ByN := 0. GcMarking := 0. CtBase := 0.
  "bit 4 de la méta : marqué"
  SysBarrier class >> metaMark [ <constant> ^16 ]
  "oop-at-put! : écrit v dans le champ i de o, avec la barrière"
  SysBarrier class >> store: v in: o at: i [
    <inline> <barrier>
    <args: #(''Oop'' ''Oop'' ''Word'')>
    | p |
    p := o + 24 + (8 * i).
    Memory at: p put: v.
    self barrier: o slot: p value: v
  ]
  "wb-at! : v vient d''être écrit à l''adresse p de o"
  SysBarrier class >> barrier: o slot: p value: v [
    <barrier>
    <args: #(''Oop'' ''Oop'' ''Oop'')>
    (v >= NurLo and: [v < NurHi and: [o < SthEnd and: [o >= SthBase]]]) ifTrue: [self remember: o slot: p].
    (ByN ~= 0 and: [(Lisp call: ''by?'' with: v) ~= 0 and: [o < SthEnd and: [o >= SthBase]]])
      ifTrue: [self remember: o slot: p].
    o < PermHi ifTrue: [Lisp call: ''perm-note!'' with: o with: v].
    GcMarking ~= 0 ifTrue: [Lisp call: ''gc-shade-at!'' with: o with: p with: v]
  ]
  "remember-at! : la carte de la case p, et o dans l''ensemble mémorisé"
  SysBarrier class >> remember: o slot: p [
    <args: #(''Oop'' ''Oop'')>
    Memory u8At: CtBase + (p - SthBase >> 9) put: 1.
    Lisp call: ''rs-add!'' with: o
  ]
  "gc-shade! : grise v pendant le marquage"
  SysBarrier class >> shade: v [
    <arg: #v type: ''Oop''>
    | m |
    ((Lisp call: ''ptr?'' with: v) ~= 0 and: [v >= PermHi and: [v >= SthBase and: [v < SthEnd]]]) ifTrue: [
      m := Memory at: v + 16.
      (m bitAnd: self metaMark) = 0 ifTrue: [
        Memory at: v + 16 put: (m bitOr: self metaMark).
        Lisp call: ''vec-push!'' with: (Lisp at: ''gc-stack'') with: v]]
  ]
]' ]

  "10-object.lisp et 30-interp.lisp : mc-probe, outer-ctx, fwd-fix-stack!"
  SysExamples class >> interpreterSource [ ^'SysModule subclass: SysInterp [
  McData := 0. McEpoch := 0. IpCtx := 0. IpSp := 0.
  "mc-size : cases du cache (globale Lisp jamais écrite, pliée)"
  SysInterp class >> mcSize [ <constant> ^2048 ]
  "champ outer d''un contexte"
  SysInterp class >> cOuter [ <constant> ^5 ]
  "oop-at"
  SysInterp class >> field: i of: o [ <inline> ^Memory at: o + 24 + (8 * i) ]
  "mc-probe : méthode du cache global pour (classe, sélecteur), dans l''une des deux voies, ou 0"
  SysInterp class >> probe: cls selector: sel [
    | i e |
    i := (cls bitXor: sel) >> 4 bitAnd: self mcSize - 1.
    e := McData + (i << 5).
    ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
      ifTrue: [^Memory at: e + 16].
    e := McData + ((i bitXor: 1) << 5).
    ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
      ifTrue: [^Memory at: e + 16].
    ^0
  ]
  "outer-ctx : contexte dont d niveaux englobent le contexte actif"
  SysInterp class >> outerContext: d [
    | c n |
    c := IpCtx. n := d.
    [n > 0] whileTrue: [c := self field: self cOuter of: c. n := n - 1].
    ^c
  ]
  "fwd-fix-stack! : receveur et arguments transférés remplacés par leur remplaçant"
  SysInterp class >> fixStack: n [
    1 to: n do: [:k | | v |
      v := self field: IpSp - k of: IpCtx.
      (Lisp call: ''fwd-replaced?'' with: v) ~= 0
        ifTrue: [Lisp call: ''ctx-at-put!'' with: IpCtx with: IpSp - k with: (Lisp call: ''fwd-chase'' with: v)]]
  ]
]' ]

]

"vérification de la forme : chaque construction permise est une règle ; ce qui reste est refusé avec sa
 raison par l'analyseur (grammaire totale : jamais rejouée)"
Grammar subclass: SysDialect [
  | analyzer |
  setAnalyzer: a [ analyzer := a ]
  SysDialect class >> grammar [ ^'
function   = {#function {stmt*} :n} -> [true]
stmt       = {#return expr :n} | expr
expr       = {#local :x :n}
           | {#global :x :n}
           | {#lit :v :n} ?[analyzer isValueLiteral: v]
           | {#assign assignable expr :n}
           | control
           | {#send :s {#module :m :r} {expr*} :n} ?[analyzer module: m defines: s]
           | {#send :s {#self :r} {expr*} :n} ?[analyzer module: nil defines: s]
           | {#send :s {#struct :t :r} {expr*} :n} ?[analyzer struct: t understands: s]
           | {#send #"as:" expr {{#lit :t :m}} :n} ?[analyzer isTypeName: t]
           | {#send :s {#builtin :b :r} {expr*} :n}
           | {#send :s ?[analyzer isValueSelector: s] {#local :f :r} {expr*} :n}
           | {#send :s ?[analyzer isBinaryOperator: s] expr {expr} :n}
           | {#send :s ?[analyzer isUnaryOperator: s] expr {end} :n}
           | :x -> [analyzer refuse: x]
assignable = {#local :x :n} | {#global :x :n}
control    = {#send #"ifTrue:" expr {block0} :n}
           | {#send #"ifFalse:" expr {block0} :n}
           | {#send #"ifTrue:ifFalse:" expr {block0 block0} :n}
           | {#send #"ifFalse:ifTrue:" expr {block0 block0} :n}
           | {#send #"and:" expr {block0} :n}
           | {#send #"or:" expr {block0} :n}
           | {#send #"whileTrue:" block0 {block0} :n}
           | {#send #"whileFalse:" block0 {block0} :n}
           | {#send #whileTrue block0 {end} :n}
           | {#send #whileFalse block0 {end} :n}
           | {#send #"timesRepeat:" expr {block0} :n}
           | {#send #"to:do:" expr {expr block1} :n}
           | {#send #"to:by:do:" expr {expr step block1} :n}
           | {#send #"caseOf:" expr {{#brace {case+} :b}} :n}
           | {#send #"caseOf:otherwise:" expr {{#brace {case+} :b} block0} :n}
           | {#send #"ifOverflow:" {#send :o ?[analyzer isOverflowOperator: o] expr {expr} :m} {block0} :n}
block0     = {#block {end} {stmt*} :n}
block1     = {#block {:a} {stmt*} :n}
step       = {#lit :v :n} ?[v isInteger and: [v ~= 0]]
case       = {#send #"->" {#block {end} {{#lit :k :m}} :b} {block0} :n} ?[analyzer isCaseKey: k]
' ]
]

Eval [ SysDialect compileGrammar ]

"requires: Array Dictionary Error Grammar Object OrderedCollection Set StClassNode StClassVariableNode StInstanceVariablesNode StParser SysRuntime"
