"Modèle statique (étape 2 du plan miroirs / modèle). Un ModelEnvironment décrit des classes
 (définition, variables, sources des méthodes) sans toucher au système qui tourne ; il donne les
 mêmes miroirs que le système vivant (ModelClassMirror, ModelMethodMirror) : le Browser s'ouvre
 dessus (Browser openIn: d on: unModèle) et toute modification reste dans le modèle.
 Sources d'un modèle :
 - ModelEnvironment fromLive : copie du système vivant (définitions et sources des méthodes ; les
   valeurs des variables de classe ne sont pas copiées) ;
 - load: texte unit: nom / loadFile: chemin / fromFiles: chemins : textes en syntaxe GNU, analysés
   sans rien exécuter (prim 181). Un `extend` d'une classe absente du modèle l'importe depuis
   l'environnement de base (base:, le système vivant par défaut pour fromFiles:) avec ses
   superclasses (définition seule, sans méthodes : imported).
 Chaque définition, méthode, Eval [ ] et instruction isolée garde son unité (fichier) d'origine :
 `units` donne, dans l'ordre, les éléments de chaque unité (pour réécrire les fichiers, étape 5).
 Compiler une méthode dans un modèle la vérifie contre le modèle (étape 3, prim 183) : variables
 d'instance (héritées comprises), variables de classe visibles, globales connues (classes du modèle
 et globales de la base qui ne sont pas des classes) ; une erreur refuse la méthode, un nom en
 majuscule inconnu est un avertissement (warnings). verify vérifie tout le modèle."

Error subclass: ModelError [ ]

"une méthode du modèle : sélecteur, source, côté classe, unité d'origine"
Object subclass: ModelMethod [
  | selector source classSide unit warnings order |
  ModelMethod class >> selector: aSymbol source: aString classSide: aBoolean unit: aName [
    ^self new setSelector: aSymbol source: aString classSide: aBoolean unit: aName
  ]
  setSelector: aSymbol source: aString classSide: aBoolean unit: aName [
    selector := aSymbol. source := aString. classSide := aBoolean. unit := aName
  ]
  selector [ ^selector ]
  source [ ^source ]
  isClassSide [ ^classSide ]
  unit [ ^unit ]
  "rang de chargement (ordre des méthodes quand une unité est réécrite)"
  order [ ^order ifNil: [0] ]
  order: anInteger [ order := anInteger ]
  "noms en majuscule inconnus du modèle à la dernière compilation"
  warnings [ ^warnings ifNil: [#()] ]
  warnings: anArray [ warnings := anArray ]
]

"une classe du modèle"
Object subclass: ModelClass [
  | name superclassName instVarNames classVars methods classMethods unit imported pending |
  ModelClass class >> named: aString [ ^self new setName: aString ]
  setName: aString [
    name := aString.
    instVarNames := OrderedCollection new.
    classVars := OrderedCollection new.
    methods := Dictionary new.
    classMethods := Dictionary new.
    imported := false
  ]
  name [ ^name ]
  superclassName [ ^superclassName ]
  superclassName: aString [ superclassName := aString ]
  "variables d'instance propres (String), dans l'ordre"
  instVarNames [ ^instVarNames asArray ]
  instVarNames: aCollection [ instVarNames := OrderedCollection new. aCollection do: [:n | self addInstVarName: n] ]
  addInstVarName: aString [ (instVarNames includes: aString asString) ifFalse: [instVarNames add: aString asString] ]
  "variables de classe : Associations nom -> texte de la valeur initiale (nil = nil)"
  classVars [ ^classVars ]
  classVarNames [ ^(classVars collect: [:a | a key]) asArray ]
  "ajoute ou met à jour une variable de classe ; initSource nil garde l'initialisation existante"
  addClassVar: aString init: initSource [
    | a |
    a := classVars detect: [:x | x key = aString asString] ifNone: [nil].
    a isNil
      ifTrue: [classVars add: aString asString -> initSource]
      ifFalse: [initSource isNil ifFalse: [a value: initSource]]
  ]
  "garde exactement ces variables de classe (les initialisations existantes sont conservées)"
  classVarNames: aCollection [
    | old |
    old := classVars.
    classVars := OrderedCollection new.
    aCollection do: [:n | | a |
      a := old detect: [:x | x key = n asString] ifNone: [nil].
      classVars add: n asString -> (a isNil ifTrue: [nil] ifFalse: [a value])]
  ]
  "Dictionary sélecteur -> ModelMethod du côté instance ou classe"
  methodsFor: classSide [
    pending isNil ifFalse: [self materialize].
    ^classSide ifTrue: [classMethods] ifFalse: [methods]
  ]
  "copie paresseuse (ModelEnvironment fromLive) : tables de méthodes (paires sélecteur, méthode)
   copiées à l'instantané, ModelMethod créées au premier accès"
  pendingTables: instanceTable class: classTable [ pending := Array with: instanceTable with: classTable ]
  materialize [
    | p |
    p := pending.
    pending := nil.
    1 to: 2 do: [:k | | t d |
      t := p at: k.
      d := k = 2 ifTrue: [classMethods] ifFalse: [methods].
      t isNil ifFalse: [
        1 to: t size by: 2 do: [:i |
          (t at: i) isNil ifFalse: [
            d at: (t at: i) put: (ModelMethod selector: (t at: i) source: (t at: i + 1) source classSide: k = 2 unit: unit)]]]]
  ]
  unit [ ^unit ]
  unit: aName [ unit := aName ]
  "importée de l'environnement de base (définition seule) plutôt que définie par les sources du modèle"
  isImported [ ^imported ]
  imported: aBoolean [ imported := aBoolean ]
  printOn: aStream [ aStream nextPutAll: 'ModelClass('; nextPutAll: name; nextPutAll: ')' ]
]

Environment subclass: ModelEnvironment [
  | name classes units unitIndex base baseGlobals complete unitTexts dirtyUnits loading counter organization |
  ModelEnvironment class >> named: aString [ ^self new setName: aString ]
  "copie du système vivant"
  ModelEnvironment class >> fromLive [
    | env |
    env := self named: 'copie du système'.
    env base: LiveEnvironment default.
    env complete: true.
    Smalltalk allClasses do: [:c | env snapshotClass: c].
    ^env
  ]
  "modèle des fichiers (dans l'ordre), les classes étendues mais non définies venant du système vivant"
  ModelEnvironment class >> fromFiles: aCollection [
    | env |
    env := self named: 'fichiers'.
    env base: LiveEnvironment default.
    aCollection do: [:p | env loadFile: p].
    ^env
  ]
  "modèle des fichiers *.st d'un répertoire, dans l'ordre alphabétique (comme le chargement du noyau)"
  ModelEnvironment class >> fromDirectory: aPath [
    | dir names env |
    dir := Fs absolute: aPath.
    names := ((Fs names: dir) select: [:n | n endsWith: '.st']) asArray sort; yourself.
    env := self fromFiles: (names collect: [:n | dir , '/' , n]).
    env name: dir.
    ^env
  ]
  "modèle du noyau en cours (répertoire KernelDirectory, défini par la CLI st)"
  ModelEnvironment class >> kernel [
    | d |
    d := Smalltalk at: #KernelDirectory ifAbsent: [nil].
    d isNil ifTrue: [^ModelError signal: 'KernelDirectory inconnu (lancer st)'].
    ^(self fromDirectory: d) name: 'noyau'; yourself
  ]
  ModelEnvironment class >> primParse: aString [
    <primitive: #modelEnvironmentParse>
    (Compiler useSmalltalkFor: aString) ifFalse: [^self error: 'cannot parse'].
    ^StSourceItems modelItemsOf: aString
  ]
  ModelEnvironment class >> primParseMethod: aString [
    <primitive: #modelEnvironmentParseMethod>
    (Compiler useSmalltalkFor: aString) ifFalse: [^self error: 'cannot parse'].
    ^StSourceItems methodOf: aString
  ]
  setName: aString [
    name := aString.
    classes := Dictionary new.
    units := OrderedCollection new.
    unitIndex := Dictionary new.
    unitTexts := Dictionary new.
    dirtyUnits := Set new.
    organization := SystemOrganizer new environment: self; yourself
  ]
  "--- catégories : organisateur propre au modèle (journal du modèle ; l'unité de la classe est à
   réécrire)"
  organization [ ^organization ]
  canOrganize [ ^true ]
  classify: aName under: aCategoryName [
    | c old cat |
    c := self modelClassNamed: aName.
    c isNil ifTrue: [^CategoryError signal: 'classe inconnue : ' , aName asString].
    old := (organization categoryOfClassNamed: c name) ifNotNil: [:k | k name].
    cat := organization classify: c name under: aCategoryName.
    old = cat name ifTrue: [^cat].
    self touchUnit: c unit.
    self isLoading ifFalse: [
      self journal noteClassify: c name old: old new: cat name command: (Changes classifyCommand: c name under: cat name)].
    ^cat
  ]
  addCategory: aName [
    | c |
    (organization includesCategory: aName) ifTrue: [^organization categoryNamed: aName].
    c := organization addCategory: aName.
    self journal noteCategory: c name label: '+ catégorie ' , c name command: (Changes addCategoryCommand: c name).
    ^c
  ]
  removeCategory: aName [
    | c |
    c := organization removeCategory: aName.
    self journal noteCategory: c name label: '- catégorie ' , c name command: (Changes removeCategoryCommand: c name).
    ^c
  ]
  renameCategory: oldName to: newName [
    | old c |
    old := oldName asString.
    c := organization renameCategory: oldName to: newName.
    old = c name ifFalse: [
      (organization classNamesIn: c) do: [:n | (self modelClassNamed: n) ifNotNil: [:mc | self touchUnit: mc unit]].
      self journal noteCategory: c name label: '~ catégorie ' , old , ' → ' , c name
        command: (Changes renameCategoryCommand: old to: c name)].
    ^c
  ]
  "nom de la catégorie d'une classe du modèle, nil si elle n'est pas rangée"
  categoryOfModelClass: aModelClass [ ^(organization categoryOfClassNamed: aModelClass name) ifNotNil: [:k | k name] ]
  "catégorie que le chargement donne d'office aux classes de l'unité (fichier du noyau), ou nil"
  defaultCategoryForUnit: aName [
    aName isNil ifTrue: [^nil].
    ^(SystemOrganizer isKernelUnit: aName) ifTrue: [SystemOrganizer categoryForUnit: aName] ifFalse: [nil]
  ]
  "catégorie qu'a la classe dans la base (nil s'il n'y en a pas)"
  baseCategoryOf: aName [
    | m |
    base isNil ifTrue: [^nil].
    m := base classNamed: aName.
    ^m isNil ifTrue: [nil] ifFalse: [m category]
  ]
  "pendant le chargement : pragma, sinon catégorie de la base, sinon celle du fichier du noyau"
  noteCategoryOf: aModelClass pragma: aString unit: aName [
    | cat |
    cat := aString.
    (cat isNil and: [(organization categoryOfClassNamed: aModelClass name) notNil]) ifTrue: [^self].
    cat isNil ifTrue: [cat := self baseCategoryOf: aModelClass name].
    cat isNil ifTrue: [cat := self defaultCategoryForUnit: aName].
    cat isNil ifFalse: [organization classify: aModelClass name under: cat]
  ]
  name [ ^name ]
  name: aString [ name := aString ]
  isLive [ ^false ]
  "copie complète (fromLive) : une classe ou méthode absente a été supprimée ; sinon modèle
   partiel (fichiers) : seuls les ajouts et modifications comptent"
  isComplete [ ^complete == true ]
  complete: aBoolean [ complete := aBoolean ]
  "environnement d'où viennent les classes étendues mais pas définies (nil : erreur)"
  base [ ^base ]
  base: anEnvironment [ base := anEnvironment. baseGlobals := nil ]
  "globales connues pour la compilation : classes du modèle et globales de la base qui ne sont
   pas des classes (calculées une fois)"
  globalNames [
    baseGlobals isNil ifTrue: [
      baseGlobals := (base notNil and: [base respondsTo: #nonClassGlobalNames]) ifTrue: [base nonClassGlobalNames asArray] ifFalse: [#()]].
    ^classes keys asArray , baseGlobals
  ]
  "unités dans l'ordre : Associations nom -> éléments #(#define nom) #(#extend nom côtéClasse)
   #(#eval texte) #(#doit texte)"
  units [ ^units ]
  "éléments de l'unité aName (créée vide à la fin si elle n'existe pas)"
  unitNamed: aName [
    ^(unitIndex at: aName ifAbsent: [| u | u := aName -> OrderedCollection new. units add: u. unitIndex at: aName put: u]) value
  ]

  "--- classes"
  modelClasses [ ^(classes values asArray) sort: [:a :b | a name <= b name]; yourself ]
  modelClassNamed: aString [ ^classes at: aString asString ifAbsent: [nil] ]
  classes [ ^self modelClasses collect: [:c | self mirrorOnModel: c meta: false] ]
  classNamed: aString [
    | c |
    c := self modelClassNamed: aString.
    ^c isNil ifTrue: [nil] ifFalse: [self mirrorOnModel: c meta: false]
  ]
  mirrorOnModel: aModelClass meta: aBoolean [ ^ModelClassMirror on: aModelClass meta: aBoolean in: self ]
  "classe nommée aString : celle du modèle, ou importée de la base (avec ses superclasses)"
  ensureClass: aString [
    | c m |
    c := self modelClassNamed: aString.
    c isNil ifFalse: [^c].
    m := base isNil ifTrue: [nil] ifFalse: [base classNamed: aString].
    m isNil ifTrue: [^ModelError signal: 'unknown class ' , aString].
    m superclass isNil ifFalse: [self ensureClass: m superclass name].
    c := ModelClass named: aString.
    c superclassName: (m superclass isNil ifTrue: [nil] ifFalse: [m superclass name]).
    c instVarNames: m instVarNames.
    m classVarNames do: [:n | c addClassVar: n init: nil].
    c imported: true.
    classes at: aString put: c.
    m category isNil ifFalse: [organization classify: aString under: m category].
    ^c
  ]
  "définit (ou redéfinit) une classe ; renvoie la ModelClass ; ModelError si la superclasse est
   inconnue ou si la hiérarchie bouclerait"
  defineClass: aString superclass: superName instVarNames: ivars classVarNames: cvars unit: aName [
    | c s old |
    superName = aString ifTrue: [^ModelError signal: aString , ' cannot be its own superclass'].
    superName isNil ifFalse: [
      self ensureClass: superName.
      s := superName.
      [s isNil] whileFalse: [
        s = aString ifTrue: [^ModelError signal: superName , ' is a subclass of ' , aString].
        s := (self modelClassNamed: s) superclassName]].
    c := classes at: aString ifAbsent: [nil].
    old := c isNil ifTrue: [nil] ifFalse: [self definitionTextOf: c].
    c isNil ifTrue: [c := ModelClass named: aString. classes at: aString put: c].
    c superclassName: superName.
    c instVarNames: ivars.
    c classVarNames: cvars.
    (c isImported or: [c unit isNil]) ifTrue: [c unit: aName].
    c imported: false.
    self touchUnit: c unit.
    self isLoading ifFalse: [
      self journal noteClass: aString old: old new: (self definitionTextOf: c)
        command: (Changes defineCommand: aString superclass: superName instVarNames: c instVarNames classVars: c classVars asArray)].
    ^c
  ]
  removeClassNamed: aString [
    | c |
    c := classes at: aString ifAbsent: [nil].
    self unitsMentioning: aString do: [:u | self touchUnit: u].
    classes removeKey: aString.
    organization forgetClassNamed: aString.
    (c notNil and: [self isLoading not]) ifTrue: [self journal noteRemoveClass: aString old: (self definitionTextOf: c)]
  ]
  isLoading [ ^loading == true ]
  "définition d'une classe du modèle (même forme que Behavior>>definitionString)"
  definitionTextOf: aModelClass [
    | s |
    s := WriteStream on: (String new: 128).
    s nextPutAll: (aModelClass superclassName ifNil: ['nil']);
      nextPutAll: ' subclass: '; nextPutAll: aModelClass name; nextPutAll: ' ['; nl.
    (self categoryOfModelClass: aModelClass) ifNotNil: [:k |
      s nextPutAll: '  <category: '; nextPutAll: k quotedLiteral; nextPutAll: '>'; nl].
    aModelClass instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      aModelClass instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    aModelClass classVarNames do: [:n | s nextPutAll: '  '; nextPutAll: n; nextPutAll: ' := nil.'; nl].
    s nextPut: $]; nl.
    ^s contents
  ]

  "--- unités modifiées (réécrites depuis le modèle par writeTo:) ; les autres sont recopiées"
  nextOrder [ counter := (counter ifNil: [0]) + 1. ^counter ]
  touchUnit: aName [ (aName isNil or: [loading == true]) ifFalse: [dirtyUnits add: aName] ]
  isUnitDirty: aName [ ^(dirtyUnits includes: aName) or: [(unitTexts includesKey: aName) not] ]
  unitsMentioning: aClassName do: aBlock [
    units do: [:u |
      (u value anySatisfy: [:it | ((it at: 1) == #define or: [(it at: 1) == #extend]) and: [(it at: 2) = aClassName]])
        ifTrue: [aBlock value: u key]]
  ]

  "--- chargement de sources"
  load: aString unit: aName [
    | items u |
    items := self class primParse: aString.
    (items size = 3 and: [(items at: 1) == #error])
      ifTrue: [^ModelError signal: aName , ':' , (items at: 2) printString , ': ' , (items at: 3)].
    u := self unitNamed: aName.
    "texte d'origine : une unité qui n'est pas modifiée est réécrite telle quelle (commentaires gardés)"
    (unitTexts includesKey: aName) ifTrue: [dirtyUnits add: aName].
    unitTexts at: aName put: aString.
    "le chargement ne marque pas les unités comme modifiées"
    loading := true.
    [items do: [:it | self loadItem: it into: u unit: aName]] ensure: [loading := false]
  ]
  loadFile: aPath [
    | p i |
    p := Fs absolute: aPath.
    i := p size.
    [i > 0 and: [(p at: i) ~= $/]] whileTrue: [i := i - 1].
    self load: (Fs read: p) unit: (p copyFrom: i + 1 to: p size)
  ]
  loadItem: it into: u unit: aName [
    | kind c |
    ((it at: 1) == #eval or: [(it at: 1) == #doit]) ifTrue: [^u add: it].
    kind := it at: 2.
    kind = 0
      ifTrue: [
        c := self modelClassNamed: (it at: 4).
        (c isNil or: [c isImported])
          ifTrue: [c := self defineClass: (it at: 4) superclass: (it at: 3) instVarNames: #() classVarNames: #() unit: aName]
          ifFalse: [c superclassName: (it at: 3)].
        self noteCategoryOf: c pragma: (it size >= 8 ifTrue: [it at: 8] ifFalse: [nil]) unit: aName.
        u add: (Array with: #define with: c name)]
      ifFalse: [
        c := self ensureClass: (it at: 4).
        self noteCategoryOf: c pragma: nil unit: aName.
        u add: (Array with: #extend with: c name with: kind = 2)].
    (kind = 2 and: [(it at: 5) notEmpty]) ifTrue: [^ModelError signal: 'class-side instance variables are not supported'].
    (it at: 5) do: [:n | c addInstVarName: n].
    (it at: 6) do: [:p | c addClassVar: (p at: 1) init: (p at: 2)].
    (it at: 7) do: [:m |
      (c methodsFor: (m at: 1)) at: (m at: 2)
        put: ((ModelMethod selector: (m at: 2) source: (m at: 3) classSide: (m at: 1) unit: aName) order: self nextOrder; yourself)]
  ]
  "copie d'une classe du système vivant (unité = Nom.st)"
  snapshotClass: aClass [
    | c |
    c := ModelClass named: aClass name asString.
    c superclassName: (aClass superclass isNil ifTrue: [nil] ifFalse: [aClass superclass name asString]).
    c instVarNames: aClass instVarNames.
    aClass classVarNames do: [:n | c addClassVar: n init: nil].
    c unit: c name , '.st'.
    aClass category isNil ifFalse: [organization classify: c name under: aClass category].
    c pendingTables: (aClass methodTable ifNotNil: [:t | t shallowCopy]) class: (aClass class methodTable ifNotNil: [:t | t shallowCopy]).
    classes at: c name put: c.
    (self unitNamed: c unit) add: (Array with: #define with: c name).
    ^c
  ]

  "--- vérification : vérifie toutes les méthodes des classes définies par le modèle (pas les
   importées) ; renvoie une OrderedCollection d'Associations miroir de méthode -> texte
   ('erreur ligne N : …' ou 'attention : Foo inconnu') ; met à jour les avertissements"
  verify [
    | r g |
    r := OrderedCollection new.
    g := self globalNames.
    self modelClasses do: [:mc |
      mc isImported ifFalse: [
        #(false true) do: [:side | | cm iv cv |
          cm := self mirrorOnModel: mc meta: side.
          iv := cm allInstVarNames asArray.
          cv := cm visibleClassVarNames.
          (mc methodsFor: side) keysAndValuesDo: [:sel :m | | res |
            m source isNil ifFalse: [
              res := cm check: m source ivars: iv classVars: cv globals: g.
              (res at: 1) == #error
                ifTrue: [r add: (ModelMethodMirror on: m class: cm) -> ('erreur ligne ' , (res at: 2) printString , ' : ' , (res at: 3))]
                ifFalse: [
                  m warnings: (res at: 4).
                  (res at: 4) do: [:w | r add: (ModelMethodMirror on: m class: cm) -> ('attention : ' , w , ' inconnu')]]]]]]].
    ^(r asArray sort: [:x :y | x key printString <= y key printString]; yourself) asOrderedCollection
  ]

  "--- recherche"
  methodMirrorsDo: aBlock [
    self classes do: [:cm |
      cm selectors do: [:s | aBlock value: (cm methodAt: s)].
      cm classSide selectors do: [:s | aBlock value: (cm classSide methodAt: s)]]
  ]
  implementorsOf: aSymbol [
    | r |
    r := OrderedCollection new.
    self classes do: [:cm |
      (cm includesSelector: aSymbol) ifTrue: [r add: (cm methodAt: aSymbol)].
      (cm classSide includesSelector: aSymbol) ifTrue: [r add: (cm classSide methodAt: aSymbol)]].
    ^r
  ]
  sendersOf: aSymbol [
    | r |
    r := OrderedCollection new.
    self methodMirrorsDo: [:m | (m sendsSelector: aSymbol) ifTrue: [r add: m]].
    ^r
  ]
]

ClassMirror subclass: ModelClassMirror [
  | model meta |
  ModelClassMirror class >> on: aModelClass meta: aBoolean in: anEnvironment [
    ^self new setModel: aModelClass meta: aBoolean environment: anEnvironment
  ]
  setModel: aModelClass meta: aBoolean environment: anEnvironment [
    model := aModelClass. meta := aBoolean. environment := anEnvironment
  ]
  modelClass [ ^model ]
  name [ ^meta ifTrue: [model name , ' class'] ifFalse: [model name] ]
  isMeta [ ^meta ]
  instanceSide [ ^environment mirrorOnModel: model meta: false ]
  classSide [ ^environment mirrorOnModel: model meta: true ]
  superclass [
    | s |
    model superclassName isNil ifTrue: [^meta ifTrue: [environment classNamed: 'Class'] ifFalse: [nil]].
    s := environment modelClassNamed: model superclassName.
    ^s isNil ifTrue: [nil] ifFalse: [environment mirrorOnModel: s meta: meta]
  ]
  subclasses [
    ^(environment modelClasses select: [:c | c superclassName = model name])
      collect: [:c | environment mirrorOnModel: c meta: meta]
  ]
  instVarNames [ ^meta ifTrue: [#()] ifFalse: [model instVarNames] ]
  category [ ^environment categoryOfModelClass: model ]
  allInstVarNames [
    | s |
    meta ifTrue: [^#()].
    s := self superclass.
    ^(s isNil ifTrue: [#()] ifFalse: [s allInstVarNames]) , self instVarNames
  ]
  classVarNames [ ^meta ifTrue: [#()] ifFalse: [model classVarNames] ]
  methods [ ^model methodsFor: meta ]
  selectors [ ^self methods keys asArray sort; yourself ]
  includesSelector: aSymbol [ ^self methods includesKey: aSymbol ]
  methodAt: aSymbol [
    | m |
    m := self methods at: aSymbol ifAbsent: [nil].
    ^m isNil ifTrue: [nil] ifFalse: [ModelMethodMirror on: m class: self]
  ]
  sourceAt: aSymbol [ | m | m := self methodAt: aSymbol. ^m isNil ifTrue: [nil] ifFalse: [m sourceString] ]
  methodSourcesDo: aBlock [ self methods keysAndValuesDo: [:s :m | aBlock value: s value: m source] ]
  sourceOf: aSymbol ifAbsent: aBlock [
    | m |
    m := self methods at: aSymbol ifAbsent: [nil].
    ^m isNil ifTrue: [aBlock value] ifFalse: [m source]
  ]
  "définition avec les valeurs initiales du modèle"
  classVarInits [ ^model classVars ]
  ModelClassMirror class >> primCheck: aString ivars: ivars classVars: cvars globals: globals [
    <primitive: #modelClassMirrorCheckIvarsClassVars>
    (Compiler useSmalltalkFor: aString) ifFalse: [^self error: 'cannot check'].
    ^StSourceItems check: aString ivars: ivars classVars: cvars globals: globals
  ]
  "variables de classe visibles : celles de la classe et de ses superclasses (les deux côtés)"
  visibleClassVarNames [
    | r c |
    r := OrderedCollection new.
    c := self instanceSide.
    [c isNil] whileFalse: [r addAll: c classVarNames. c := c superclass].
    ^r asArray
  ]
  "vérifie aString contre le modèle : #(#ok sélecteur source avertissements) ou #(#error ligne message)"
  check: aString globals: globals [
    ^self class primCheck: aString ivars: self allInstVarNames asArray classVars: self visibleClassVarNames globals: globals
  ]
  "variante sans recalcul des noms visibles (vérification de toutes les méthodes d'une classe)"
  check: aString ivars: ivars classVars: cvars globals: globals [
    ^self class primCheck: aString ivars: ivars classVars: cvars globals: globals
  ]
  check: aString [ ^self check: aString globals: environment globalNames ]
  "dans le modèle : la méthode est vérifiée contre le modèle (erreur → failBlock, avertissements
   gardés : warnings), puis remplace celle du même sélecteur (même unité)"
  compile: aString ifFail: failBlock [
    | r sel old m |
    r := self check: aString.
    (r at: 1) == #error ifTrue: [
      ^failBlock numArgs = 0
        ifTrue: [failBlock value]
        ifFalse: [failBlock value: (CompileError new line: (r at: 2); messageText: (r at: 3); yourself)]].
    sel := r at: 2.
    old := self methods at: sel ifAbsent: [nil].
    m := ModelMethod selector: sel source: ((r at: 3) ifNil: [aString]) classSide: meta
      unit: (old isNil ifTrue: [model unit] ifFalse: [old unit]).
    m warnings: (r at: 4).
    m order: (old isNil ifTrue: [environment nextOrder] ifFalse: [old order]).
    self methods at: sel put: m.
    environment touchUnit: m unit.
    environment isLoading ifFalse: [
      environment journal noteMethod: model name side: meta selector: sel
        old: (old isNil ifTrue: [nil] ifFalse: [old source]) new: m source existed: old notNil].
    ^self methodAt: sel
  ]
  removeSelector: aSymbol [
    (self methods includesKey: aSymbol) ifFalse: [^ModelError signal: 'no method ' , aSymbol].
    environment touchUnit: (self methods at: aSymbol) unit.
    environment isLoading ifFalse: [
      environment journal noteRemove: model name side: meta selector: aSymbol old: (self methods at: aSymbol) source].
    self methods removeKey: aSymbol.
    ^aSymbol
  ]
  "texte complet de la classe en syntaxe GNU (même forme que Behavior>>fileOutString)"
  fileOutString [
    | s c |
    c := model.
    s := WriteStream on: (String new: 1024).
    s nextPutAll: (c superclassName isNil ifTrue: ['nil'] ifFalse: [c superclassName]);
      nextPutAll: ' subclass: '; nextPutAll: c name; nextPutAll: ' ['; nl.
    self category isNil ifFalse: [s nextPutAll: '  <category: '; nextPutAll: self category quotedLiteral; nextPutAll: '>'; nl].
    c instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      c instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    c classVars do: [:a |
      s nextPutAll: '  '; nextPutAll: a key; nextPutAll: ' := '; nextPutAll: (a value isNil ifTrue: ['nil'] ifFalse: [a value]); nextPutAll: '.'; nl].
    self classSide selectors do: [:sel |
      s nl; nextPutAll: '  '; nextPutAll: c name; nextPutAll: ' class >> ';
        nextPutAll: ((self classSide sourceAt: sel) indentedBy: '  ') allButFirstIndent; nl].
    self instanceSide selectors do: [:sel |
      s nl; nextPutAll: ((self instanceSide sourceAt: sel) indentedBy: '  '); nl].
    s nextPut: $]; nl.
    ^s contents
  ]
  fileOut [ | p | p := model name , '.st'. Fs write: p with: self fileOutString. ^p ]
  = other [
    ^(other isKindOf: ModelClassMirror)
      and: [model == other modelClass and: [meta == other isMeta and: [environment == other environment]]]
  ]
  hash [ ^model identityHash ]
]

MethodMirror subclass: ModelMethodMirror [
  | method mclass |
  ModelMethodMirror class >> on: aModelMethod class: aClassMirror [ ^self new setMethod: aModelMethod class: aClassMirror ]
  setMethod: aModelMethod class: aClassMirror [ method := aModelMethod. mclass := aClassMirror. environment := aClassMirror environment ]
  modelMethod [ ^method ]
  selector [ ^method selector ]
  methodClass [ ^mclass ]
  source [ ^method source ]
  unit [ ^method unit ]
  warnings [ ^method warnings ]
  numArgs [ ^method selector numArgs ]
  "approximation sur le texte : chaque mot-clé du sélecteur apparaît dans la source (après l'en-tête)"
  sendsSelector: aSymbol [
    | src body parts i ok |
    src := method source.
    src isNil ifTrue: [^false].
    i := src indexOfSubstring: '['.
    body := i = 0 ifTrue: [src] ifFalse: [src copyFrom: i to: src size].
    parts := OrderedCollection new.
    i := 1.
    1 to: aSymbol size do: [:k | (aSymbol at: k) = $: ifTrue: [parts add: (aSymbol copyFrom: i to: k). i := k + 1]].
    parts isEmpty ifTrue: [parts add: aSymbol asString].
    ok := true.
    parts do: [:p | (body includesSubstring: p) ifFalse: [ok := false]].
    ^ok
  ]
  = other [ ^(other isKindOf: ModelMethodMirror) and: [method == other modelMethod and: [environment == other environment]] ]
  hash [ ^method identityHash ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array CategoryError Changes ClassMirror CompileError Compiler Dictionary Environment Error Fs
  LiveEnvironment MethodMirror Object OrderedCollection Set Smalltalk StSourceItems String SystemOrganizer
  WriteStream"
