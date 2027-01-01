"Compilateur Smalltalk écrit en Smalltalk, étape 6 : chargeur et branchement.
 StLoader exécute un texte source comme le chargeur du runtime (st/80-loader.lisp) : instructions,
 Eval [ ], classes GNU (subclass:, extend, class extend, variables d'instance, de classe,
 méthodes) ; mêmes messages (« error line N: … », par la prim 240 : en rouge en session
 interactive), chaque instruction exécutée dans un contexte de base neuf (prim 242, comme le
 runtime : mêmes piles d'appels). load: continue après une erreur ; evaluate: (REPL) s'arrête à
 la première et journalise les classes tapées (ChangeLog).
 Branchement : après l'amorçage (st-compiler à 1, posé par l'hôte), les primitives de
 compilation du runtime (140 143 181-183 200 205) échouent : leur code de repli appelle ce
 compilateur ; st-load! et st-eval! du runtime passent par StLoader class>>load: / evaluate:.
 Le runtime n'a plus d'étage 0 compilé par son compilateur Lisp (épique #299, étape 10h-7).
 StSourceItems : les structures que rendaient ces primitives (modèles, changesets), calculées
 depuis l'arbre de StParser."
Object subclass: StLoader [
  | ok result errors record item source fallback programText keep |
  ReloadedShapes := nil.
  "texte chargé ; vrai si tout s'est bien passé (erreurs affichées) ; par le cache compilé (StCache)
   si le texte y est"
  StLoader class >> load: aString [ ^self new loadUsingCache: aString ]
  "fichier du noyau changé depuis l'objet du noyau compilé (épique #299, étape 7b : st/55-world.lisp,
   st-load-kernel-items!), rechargé par-dessus le noyau que l'objet a donné : une variable de classe
   qui existe déjà garde sa valeur, comme à une recompilation (la racine des miroirs de structure,
   prise une seule fois ; les registres) ; vrai si tout s'est bien passé"
  StLoader class >> reloadKernelFile: aString [ ^self new keepClassVariables loadUsingCache: aString ]
  "variables d'instance propres que déclare la source rechargée d'une classe du noyau (define d'un
   fichier changé, reloadKernelFile:) ; nil si elle n'a pas été rechargée. Le rechargement ajoute
   des variables, n'en retire pas : une variable retirée de la source reste dans la classe vivante,
   et l'objet du noyau compilé (KernelObject) compile alors ses méthodes contre cette déclaration,
   celle qu'il écrit"
  StLoader class >> reloadedShapeOf: aName [
    ReloadedShapes isNil ifTrue: [^nil].
    ^ReloadedShapes at: aName asSymbol ifAbsent: [nil]
  ]
  StLoader class >> noteReloaded: aName ivars: names [
    ReloadedShapes isNil ifTrue: [ReloadedShapes := Dictionary new].
    ReloadedShapes at: aName asSymbol put: names asArray
  ]
  "variable partagée par tous les domaines : ce que les rechargements du démarrage ont déclaré"
  StLoader class >> sharedVariables [ ^#(#ReloadedShapes) ]
  keepClassVariables [ keep := true ]
  "texte chargé ; nil si tout s'est bien passé, sinon le texte des erreurs (rien n'est affiché)"
  StLoader class >> loadCapturing: aString [
    | l |
    l := self new.
    l captureErrors.
    (l loadUsingCache: aString) ifTrue: [^nil].
    ^l errorText
  ]
  "chargement par le cache compilé : relecture de ce qui a été compilé (vérifié avant usage), ou
   chargement normal enregistré puis écrit dans le cache"
  loadUsingCache: aString [
    | key data r |
    "sans le cache compilé (noyau réduit des conteneurs, OutlineSandbox kernelFiles) : chargement normal"
    (self findClass: #StCache) isNil ifTrue: [^self load: aString interactive: false].
    (StCache enabledFor: aString) ifFalse: [^self load: aString interactive: false].
    key := StCache keyFor: aString.
    data := StCache read: key.
    data isNil ifFalse: [^self replay: data source: aString].
    record := OrderedCollection new.
    r := self load: aString interactive: false.
    record isNil ifFalse: [StCache write: key record: record].
    record := nil.
    ^r
  ]
  "REPL : #(réussi valeur de la dernière instruction)"
  StLoader class >> evaluate: aString [ | l ok | l := self new. ok := l load: aString interactive: true. ^{ok. l result} ]
  "vrai après SystemExit : le chargement s'arrête (prim 243)"
  StLoader class >> primQuitting [ <primitive: #stLoaderQuitting> ^false ]
  StLoader class >> primLoadError: line message: aString [ <primitive: #stLoaderLoadErrorMessage> Transcript showCr: 'error line ' , line printString , ': ' , aString ]

  result [ ^result ]
  captureErrors [ errors := WriteStream on: (String new: 64) ]
  errorText [ ^errors contents ]
  error: line message: aString [
    errors isNil
      ifTrue: [StLoader primLoadError: line message: aString]
      ifFalse: [errors nextPutAll: 'error line '; print: line; nextPutAll: ': '; nextPutAll: aString; nextPut: (Character value: 10)].
    ok := false
  ]

  "la touche d'interruption (Ctrl-C) est désarmée pendant l'analyse et la compilation, réarmée pour
   l'exécution : une touche déjà tapée arrive dans le code exécuté (on: UserInterrupt do:), pas
   dans le compilateur"
  compiling: aBlock [
    | key |
    "sans les interruptions (noyau réduit des conteneurs, sans 81-interrupt.st) : rien à désarmer"
    (Smalltalk respondsTo: #interruptKey:) ifFalse: [^aBlock value].
    key := Smalltalk interruptKey: nil.
    ^aBlock ensure: [Smalltalk interruptKey: key]
  ]
  load: aString interactive: interactive [
    | tree items i it |
    ok := true. result := nil.
    programText := aString.
    "a parse error is not cached (record dropped): it can depend on the runtime, not only on the
     text and the compiler, e.g. a primitive name that the runtime in place does not declare yet"
    tree := self compiling: [[StParser parseProgram: aString] on: StParseError do: [:e |
      self error: e line message: e messageText. nil]].
    tree isNil ifTrue: [record := nil. ^false].
    items := tree items.
    i := 1.
    [i <= items size and: [(ok or: [interactive not]) and: [StLoader primQuitting not]]] whileTrue: [
      it := items at: i.
      self loadItem: it.
      (interactive and: [ok and: [it isKindOf: StClassNode]]) ifTrue: [self logClassItem: it].
      i := i + 1].
    ^ok
  ]
  loadItem: it [
    "enregistrement (cache) : un élément par élément du texte"
    "définition d'un composite : Composite class>>defineFrom: (83-composite.st) ; le cache la relit
     toujours depuis le texte"
    ((it isKindOf: StClassNode) and: [it isDefinition and: [it superclassName == #Composite and: [(self findClass: #Composite) notNil]]]) ifTrue: [
      record isNil ifFalse: [record add: {#doit. {#error}}].
      ^(Composite defineFrom: it) ifNotNil: [:msg | self error: it line message: msg]].
    record isNil ifFalse: [
      item := (it isKindOf: StClassNode)
        ifTrue: [{#class. it kind. it name. it superclassName. it line. OrderedCollection new. OrderedCollection new. it categoryPragma}]
        ifFalse: [{#doit. nil}].
      record add: item].
    (it isKindOf: StDoItNode) ifTrue: [^self runTemporaries: #() statements: {it expression} source: (self textOf: it expression)].
    (it isKindOf: StEvalNode) ifTrue: [^self runTemporaries: it temporaries statements: it statements source: (self bodyTextOf: it)].
    (it isKindOf: StClassNode) ifTrue: [^self loadClass: it]
  ]
  "instructions exécutées ; result = valeur de la dernière"
  runTemporaries: temps statements: stmts [ ^self runTemporaries: temps statements: stmts source: nil ]
  "texte d'un nœud dans le programme chargé (nil sans positions)"
  textOf: aNode [ ^(programText isNil or: [aNode isNil]) ifTrue: [nil] ifFalse: [aNode sourceIn: programText] ]
  "texte entre les crochets d'un Eval (sa séquence n'a pas de positions)"
  bodyTextOf: anEvalNode [
    | t i |
    t := self textOf: anEvalNode.
    t isNil ifTrue: [^nil].
    i := t indexOf: $[.
    (i = 0 or: [t last ~= $]]) ifTrue: [^nil].
    ^t copyFrom: i + 1 to: t size - 1
  ]
  "le texte gardé en source de la méthode #doit, comme StCompiler class>>compileDoIt:in: (le texte
   d'un bloc s'y retrouve : BlockSource, parallélisme des collections)"
  runTemporaries: temps statements: stmts source: aString [
    | c m |
    c := StCompiler new.
    m := self compiling: [c compileDoItTemporaries: temps statements: stmts in: UndefinedObject].
    self noteDoIt: m.
    m isNil ifTrue: [^self error: c errorLine message: c errorMessage].
    aString isNil ifFalse: [m instVarAt: 9 put: aString].
    self run: m
  ]
  run: m [ result := m primRunWithReceiver: nil ]
  "enregistrement : la méthode d'un do-it (ou nil : erreur) ; dans une classe, valeur initiale de
   la dernière variable de classe notée"
  noteDoIt: m [
    | rec |
    record isNil ifTrue: [^self].
    rec := m isNil ifTrue: [{#error}] ifFalse: [{#ok. m. nil}].
    item first == #doit
      ifTrue: [item at: 2 put: rec]
      ifFalse: [(item at: 7) last at: 3 put: rec]
  ]
  "la classe de ce nom, ou nil"
  findClass: aName [
    | a v |
    a := StCompiler primGlobalAt: aName create: false.
    a isNil ifTrue: [^nil].
    v := a value.
    ^v class class == Metaclass ifTrue: [v] ifFalse: [nil]
  ]
  loadClass: n [
    | name c sup |
    name := n name.
    n kind == #define
      ifTrue: [
        sup := self findClass: n superclassName.
        sup isNil ifTrue: [^self error: n line message: 'unknown superclass'].
        c := sup primSubclass: name asString]
      ifFalse: [
        c := self findClass: name.
        c isNil ifTrue: [^self error: n line message: 'unknown class']].
    n kind == #define ifTrue: [self classify: name under: n categoryPragma].
    "variables d'instance d'abord, puis le reste dans l'ordre"
    n items do: [:it |
      (it isKindOf: StInstanceVariablesNode) ifTrue: [
        record isNil ifFalse: [(item at: 6) add: {it names. it line}].
        n kind == #classExtend
          ifTrue: [self error: it line message: 'class-side instance variables are not supported']
          ifFalse: [(self findClass: name) primAddInstVarNames: (self namesString: it names)]]].
    (keep == true and: [n kind == #define]) ifTrue: [
      StLoader noteReloaded: name ivars: (n items inject: OrderedCollection new into: [:a :it |
        (it isKindOf: StInstanceVariablesNode) ifTrue: [a addAll: it names]. a])].
    n items do: [:it |
      it isMethod ifTrue: [self loadMethod: it in: name classSide: (n kind == #classExtend or: [it classSide])].
      (it isKindOf: StClassVariableNode) ifTrue: [self loadClassVariable: it in: name]]
  ]
  "--- relecture du cache : mêmes effets que load:interactive:, avec les méthodes déjà compilées ;
   une méthode dont les hypothèses ne tiennent plus (ou en erreur) est compilée depuis le texte"
  replay: data source: aString [
    | i |
    ok := true. result := nil. source := aString. fallback := nil.
    i := 1.
    [i <= data size and: [StLoader primQuitting not]] whileTrue: [
      self replayItem: (data at: i) index: i.
      i := i + 1].
    ^ok
  ]
  "élément i du texte analysé (seulement si le cache ne suffit pas)"
  fallbackItem: i [
    fallback isNil ifTrue: [fallback := (self compiling: [StParser parseProgram: source]) items].
    ^fallback at: i
  ]
  fallbackEntry: j of: i [ ^((self fallbackItem: i) items select: [:x | x isMethod or: [x isKindOf: StClassVariableNode]]) at: j ]
  cachedMethod: rec in: target doIt: aBoolean [ ^StCache note: (self compiling: [StCache method: rec target: target doIt: aBoolean]) ]
  replayItem: rec index: i [
    | m |
    rec first == #doit ifTrue: [
      m := self cachedMethod: (rec at: 2) in: UndefinedObject doIt: true.
      ^m isNil ifTrue: [self loadItem: (self fallbackItem: i)] ifFalse: [self run: m]].
    self replayClass: rec index: i
  ]
  replayClass: rec index: i [
    | kind name c sup entries |
    kind := rec at: 2. name := rec at: 3.
    kind == #define
      ifTrue: [
        sup := self findClass: (rec at: 4).
        sup isNil ifTrue: [^self error: (rec at: 5) message: 'unknown superclass'].
        c := sup primSubclass: name asString]
      ifFalse: [
        c := self findClass: name.
        c isNil ifTrue: [^self error: (rec at: 5) message: 'unknown class']].
    (kind == #define and: [rec size >= 8]) ifTrue: [self classify: name under: (rec at: 8)].
    (rec at: 6) do: [:iv |
      kind == #classExtend
        ifTrue: [self error: (iv at: 2) message: 'class-side instance variables are not supported']
        ifFalse: [(self findClass: name) primAddInstVarNames: (self namesString: (iv at: 1))]].
    (keep == true and: [kind == #define]) ifTrue: [
      StLoader noteReloaded: name ivars: ((rec at: 6) inject: OrderedCollection new into: [:a :iv | a addAll: (iv at: 1). a])].
    entries := rec at: 7.
    1 to: entries size do: [:j | | e target m |
      e := entries at: j.
      e first == #m
        ifTrue: [
          target := (e at: 2) ifTrue: [(self findClass: name) class] ifFalse: [self findClass: name].
          m := self cachedMethod: (e at: 3) in: target doIt: false.
          m isNil
            ifTrue: [self loadMethod: (self fallbackEntry: j of: i) in: name classSide: (e at: 2)]
            ifFalse: [target primInstall: m selector: m selector]]
        ifFalse: [(keep == true and: [(self classVariable: (e at: 2) of: (self findClass: name)) notNil]) ifFalse: [
          self classOf: (self findClass: name) addClassVariable: (e at: 2).
          m := self cachedMethod: (e at: 3) in: UndefinedObject doIt: true.
          m isNil
            ifTrue: [self runTemporaries: #() statements: {(self fallbackEntry: j of: i) value}]
            ifFalse: [self run: m].
          (self classVariable: (e at: 2) of: (self findClass: name)) value: result]]]
  ]
  "catégorie d'une classe définie avec <category: '…'> (82-categories.st ; sans pragma : rien)"
  classify: aName under: aString [
    | org |
    aString isNil ifTrue: [^self].
    org := StCompiler primGlobalAt: #SystemOrganization create: false.
    (org isNil or: [org value isNil]) ifTrue: [^self].
    org value classify: aName asString under: aString
  ]
  namesString: names [ | s | s := WriteStream on: (String new: 32). names do: [:x | s nextPutAll: x; space]. ^s contents ]
  loadMethod: m in: className classSide: classSide [
    | c target comp cm |
    c := self findClass: className.
    target := classSide ifTrue: [c class] ifFalse: [c].
    comp := StCompiler new.
    cm := self compiling: [comp compileMethod: m in: target install: true].
    record isNil ifFalse: [
      (item at: 7) add: {#m. classSide. cm isNil
        ifTrue: [{#error}]
        ifFalse: [{#ok. cm. target class == Metaclass ifTrue: [nil] ifFalse: [(target instVarAt: 7) copy]}]}].
    cm isNil ifTrue: [self error: comp errorLine message: comp errorMessage]
  ]
  "variable de classe ajoutée (valeur nil), puis sa valeur initiale calculée et posée"
  loadClassVariable: cv in: className [
    record isNil ifFalse: [(item at: 7) add: {#v. cv name. {#error}}].
    (keep == true and: [(self classVariable: cv name of: (self findClass: className)) notNil]) ifTrue: [^self].
    self classOf: (self findClass: className) addClassVariable: cv name.
    self runTemporaries: #() statements: {cv value}.
    (self classVariable: cv name of: (self findClass: className)) value: result
  ]
  classVariable: aName of: aClass [
    | d |
    d := aClass instVarAt: 8.
    d isNil ifTrue: [^nil].
    d size to: 1 by: -1 do: [:i | ((d at: i) key asString = aName asString) ifTrue: [^d at: i]].
    ^nil
  ]
  classOf: aClass addClassVariable: aName [
    | old new |
    (self classVariable: aName of: aClass) isNil ifFalse: [^self].
    old := aClass instVarAt: 8.
    old isNil ifTrue: [old := #()].
    new := Array new: old size + 1.
    1 to: old size do: [:i | new at: i put: (old at: i)].
    new at: new size put: (Association key: aName asSymbol value: nil).
    aClass primClassVariables: new
  ]
  "classe tapée en session interactive : journalisée (ChangeLog, si actif) — définition pour
   subclass:, puis chacune de ses méthodes"
  logClassItem: n [
    | c log |
    c := self findClass: n name.
    c isNil ifTrue: [^self].
    log := StCompiler primGlobalAt: #ChangeLog create: false.
    (log isNil or: [log value isNil]) ifTrue: [^self].
    n kind == #define ifTrue: [log value logDefinition: c].
    n items do: [:m |
      (m isMethod and: [m source notNil]) ifTrue: [
        log value logSource: m source in: ((n kind == #classExtend or: [m classSide]) ifTrue: [(self findClass: n name) class] ifFalse: [self findClass: n name])]]
  ]
]

"structures des primitives de modèles et de changesets, depuis l'arbre de StParser"
Object subclass: StSourceItems [
  StSourceItems class >> errorLine: line message: aString [ ^{#error. line. aString isNil ifTrue: ['syntax error'] ifFalse: [aString]} ]
  "ModelEnvironment class>>primParse: (prim 181) : #(#eval texte), #(#doit texte),
   #(#class genre superclasse nom ivars cvars méthodes catégorie), ou #(#error ligne message)"
  StSourceItems class >> modelItemsOf: aString [
    | tree err |
    tree := [(StParser new keepSource: true) parseProgram: aString] on: StParseError do: [:e | err := self errorLine: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    ^(tree items collect: [:it |
      (it isKindOf: StClassNode)
        ifTrue: [self modelClassItem: it]
        ifFalse: [{(it isKindOf: StEvalNode) ifTrue: [#eval] ifFalse: [#doit]. it source isNil ifTrue: [''] ifFalse: [it source]}]]) asArray
  ]
  StSourceItems class >> modelClassItem: n [
    | kind |
    kind := n kind == #define ifTrue: [0] ifFalse: [n kind == #extend ifTrue: [1] ifFalse: [2]].
    ^{#class. kind. n superclassName isNil ifTrue: [nil] ifFalse: [n superclassName asString]. n name asString.
      (n instanceVariableNames collect: [:x | x asString]) asArray.
      (n classVariables collect: [:c | {c name asString. c source}]) asArray.
      (n methods collect: [:m | {kind = 2 or: [m classSide]. m selector. m source}]) asArray.
      n categoryPragma}
  ]
  "ModelEnvironment class>>primParseMethod: (prim 182) : #(sélecteur source) ou #(#error ligne message)"
  StSourceItems class >> methodOf: aString [
    | m err |
    m := [StParser parseMethod: aString] on: StParseError do: [:e | err := self errorLine: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    ^{m selector. m source}
  ]
  "ModelClassMirror class>>primCheck:… (prim 183) : #(#ok sélecteur source avertissements) ou
   #(#error ligne message)"
  StSourceItems class >> check: aString ivars: ivars classVars: cvars globals: globals [
    | m err c |
    m := [StParser parseMethod: aString] on: StParseError do: [:e | err := self errorLine: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    c := StCompiler new.
    (c checkMethod: m ivars: ivars classVars: cvars globals: globals) ifFalse: [^self errorLine: c errorLine message: c errorMessage].
    ^{#ok. m selector. m source. c warnings asArray}
  ]
  "Changes class>>primParseCommands: (prim 200) : Array de #(sélecteur arguments…), ou
   #(#error ligne message) si le texte n'est pas fait que de commandes Eval [ Changes … ]"
  StSourceItems class >> commandsOf: aString [
    | tree err bad |
    tree := [StParser parseProgram: aString] on: StParseError do: [:e | err := self errorLine: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    bad := tree items detect: [:it | (self isCommandItem: it) not] ifNone: [nil].
    bad isNil ifFalse: [^self errorLine: bad line message: 'not a Changes command (Eval [ Changes ... ] with literal arguments)'].
    ^(tree items collect: [:it | | e |
      e := it statements first.
      {e selector} , (e arguments collect: [:a | self commandArgument: a])]) asArray
  ]
  StSourceItems class >> isCommandItem: it [
    | e |
    (it isKindOf: StEvalNode) ifFalse: [^false].
    (it temporaries isEmpty and: [it statements size = 1]) ifFalse: [^false].
    e := it statements first.
    (e isMessage and: [e receiver notNil and: [e receiver isVariable and: [e receiver name == #Changes]]]) ifFalse: [^false].
    ^e arguments allSatisfy: [:a | self isCommandArgument: a]
  ]
  StSourceItems class >> isCommandArgument: n [
    n isLiteral ifTrue: [^true].
    n isVariable ifTrue: [^#(#nil #true #false) includes: n name].
    n isBrace ifTrue: [^n elements allSatisfy: [:e |
      (self isCommandArgument: e) or: [e isMessage and: [e selector == #-> and: [e receiver notNil
        and: [(self isCommandArgument: e receiver) and: [self isCommandArgument: e arguments first]]]]]]].
    ^false
  ]
  StSourceItems class >> commandArgument: n [
    n isBrace ifTrue: [^(n elements collect: [:e |
      e isMessage
        ifTrue: [Association key: (self commandArgument: e receiver) value: (self commandArgument: e arguments first)]
        ifFalse: [self commandArgument: e]]) asArray].
    n isVariable ifTrue: [n name == #true ifTrue: [^true]. n name == #false ifTrue: [^false]. ^nil].
    ^StCompiler new literalOf: n
  ]
]

CompiledMethod extend [
  "valeur de la méthode (sans argument) pour rcv, dans un contexte de base neuf (prim 242)"
  primRunWithReceiver: rcv [ <primitive: #compiledMethodRunWithReceiver> ^self valueWithReceiver: rcv ]
]

Behavior extend [
  "sous-classe de ce nom (retrouvée si elle existe avec cette superclasse, sinon créée) et
   variables d'instance ajoutées, sans journal (prims 74 et 77)"
  primSubclass: aString [ ^self primSubclass: aString mirror: StructureMirror system ]
  primAddInstVarNames: aString [ ^self primAddInstVarNames: aString mirror: StructureMirror system ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior Character CompiledMethod Composite Dictionary Metaclass Object
  OrderedCollection Smalltalk StCache StClassNode StClassVariableNode StCompiler StDoItNode
  StEvalNode StInstanceVariablesNode StParseError StParser String StructureMirror Transcript UndefinedObject
  WriteStream"
