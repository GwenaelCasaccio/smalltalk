"Persistance du code écrit dans l'environnement.
 - fileOut : le texte complet d'une classe en syntaxe GNU (relu par le chargeur : `st Foo.st`,
   `:load Foo.st`) ; `Foo fileOut` l'écrit dans Foo.st (répertoire courant du processus).
 - Journal des changements ($HOME/.st_changes, ChangeLog) : en session interactive (REPL, bureau),
   chaque compilation (compile:, Browser), suppression de méthode, création de classe (subclass:,
   instanceVariableNames:, classe tapée au REPL), changement de catégorie (category:, Browser) y est
   ajoutée sous forme de commande
   `Eval [ Changes … ]` (93-modeltext.st) ; le journal est rejoué au démarrage suivant (un ancien
   journal en code GNU direct reste lisible). Les valeurs des variables de classe ne sont pas
   conservées."

Object subclass: ChangeLog [
  Enabled := false.
  Path := nil.
  "variables partagées par tous les domaines (étape 6) : le journal des changements du système"
  ChangeLog class >> sharedVariables [ ^#(#Enabled #Path) ]
  ChangeLog class >> enabled [ ^Enabled ]
  ChangeLog class >> enabled: aBoolean [ Enabled := aBoolean ]
  ChangeLog class >> path [ ^Path isNil ifTrue: [Fs expand: '~/.st_changes'] ifFalse: [Path] ]
  ChangeLog class >> path: aString [ Path := aString ]
  ChangeLog class >> nl [ ^String with: (Character value: 10) ]
  "texte du journal ('' s'il n'existe pas)"
  ChangeLog class >> contents [
    | p |
    p := self path.
    ^(Fs exists: p) ifTrue: [Fs read: p] ifFalse: ['']
  ]
  ChangeLog class >> clear [ (Fs exists: self path) ifTrue: [Fs unlink: self path] ]
  ChangeLog class >> append: aString [
    Enabled ifFalse: [^self].
    [Fs append: self path with: aString] on: Error do: [:e | Enabled := false]
  ]
  "--- entrées"
  "méthode d'une classe d'un module : notée par le rechargement du module (son texte)"
  ChangeLog class >> logMethod: aCompiledMethod [
    (Enabled not or: [aCompiledMethod source isNil]) ifTrue: [^self].
    aCompiledMethod methodClass linkedModule isNil ifFalse: [^self].
    self append: (Changes compileCommand: aCompiledMethod source in: aCompiledMethod methodClass changeLogName)
  ]
  ChangeLog class >> logSource: aString in: aBehavior [
    self append: (Changes compileCommand: aString in: aBehavior changeLogName).
    "méthode d'une classe tapée au REPL : déjà installée, ancien source inconnu"
    CodeChanges guard: [ | p |
      p := ModelEnvironment primParseMethod: aString.
      p size = 2 ifTrue: [CodeChanges live noteMethod: aBehavior instanceClass persistentName side: aBehavior isMeta
        selector: (p at: 1) old: nil new: aString existed: nil]]
  ]
  ChangeLog class >> logRemove: aSymbol in: aBehavior [
    self append: (Changes removeSelectorCommand: aSymbol from: aBehavior changeLogName)
  ]
  "modules (préréglage module, 89-domain.st) : lien ou rechargement d'une unité dans le domaine de
   ce nom, retrait des unités d'un domaine ; rejoués dans le même ordre"
  ChangeLog class >> logModule: aUnit domain: aName [
    self append: (Changes linkModuleCommand: aUnit source named: aUnit name domain: aName)
  ]
  ChangeLog class >> logUnlinkModules: names [ self append: (Changes unlinkModulesCommand: names) ]
  "catégorie d'une classe changée (Behavior>>category:) ; old = ancienne catégorie (nom ou nil)"
  ChangeLog class >> logCategoryOf: aClass old: oldName [
    | cmd |
    cmd := Changes classifyCommand: aClass instanceClass name asString under: aClass category.
    self append: cmd.
    CodeChanges guard: [CodeChanges live noteClassify: aClass instanceClass name asString old: oldName new: aClass category command: cmd]
  ]
  "opérations sur les catégories elles-mêmes (création, renommage, retrait) : commande et libellé"
  ChangeLog class >> logCategoryCommand: cmd label: aString category: aName [
    self append: cmd.
    CodeChanges guard: [CodeChanges live noteCategory: aName label: aString command: cmd]
  ]
  ChangeLog class >> logDefinition: aClass [ self logDefinition: aClass old: #unknown ]
  "old : définition d'avant (nil : nouvelle classe ; #unknown : on ne sait pas)"
  ChangeLog class >> logDefinition: aClass old: oldDefinition [
    | cmd |
    cmd := Changes defineCommandFor: aClass.
    self append: cmd.
    CodeChanges guard: [CodeChanges live noteClass: aClass name asString old: oldDefinition new: aClass definitionString command: cmd]
  ]
  "texte à rejouer au démarrage, journalisation coupée pendant la relecture (nil s'il est vide)"
  ChangeLog class >> startupText [
    | t |
    t := [self contents] on: Error do: [:e | ''].
    ^t isEmpty ifTrue: [nil] ifFalse: [t]
  ]
]

"Modifications du code de la session (système vivant ; un modèle a son propre journal, voir
 Environment>>journal) : chaque compilation, suppression de méthode, définition ou suppression de
 classe (compile:, removeSelector:, subclass:, Deployer, classes tapées au REPL) y est notée, même
 hors session interactive, sous la forme d'un Change (93-modeldiff.st : libellé, différence, commande
 Changes) avec l'heure locale ; 500 entrées au plus ; version = compteur de modifications."
Object subclass: CodeChanges [
  | entries version |
  Live := nil.
  Limit := 500.
  CodeChanges class >> new [ ^self basicNew init ]
  CodeChanges class >> live [ ^Live ifNil: [Live := self new] ]
  CodeChanges class >> limit [ ^Limit ]
  "secondes locales (nil sans horloge : conteneur…)"
  CodeChanges class >> now [ ^[Fs localSeconds] on: Error do: [:e | nil] ]
  "le journal ne doit jamais faire échouer la modification elle-même"
  CodeChanges class >> guard: aBlock [ ^[aBlock value] on: Error do: [:e | nil] ]
  init [ entries := OrderedCollection new. version := 0 ]
  "entrées (CodeChange), la plus ancienne d'abord"
  entries [ ^entries ]
  size [ ^entries size ]
  isEmpty [ ^entries isEmpty ]
  version [ ^version ]
  clear [ entries := OrderedCollection new. version := version + 1 ]
  add: aChange [
    entries addLast: (CodeChange new setChange: aChange time: self class now).
    entries size > Limit ifTrue: [entries removeFirst].
    version := version + 1.
    ^aChange
  ]
  ownerOf: className side: aBoolean [ ^aBoolean ifTrue: [className , ' class'] ifFalse: [className] ]
  "existed : true (modifiée), false (ajoutée), nil (on ne sait pas)"
  noteMethod: className side: aBoolean selector: aSymbol old: oldSource new: newSource existed: existed [
    | c |
    c := Change kind: (existed isNil ifTrue: [#compile] ifFalse: [existed ifTrue: [#changeMethod] ifFalse: [#addMethod]])
      class: className side: aBoolean selector: aSymbol old: oldSource new: newSource.
    c command: (Changes compileCommand: newSource in: (self ownerOf: className side: aBoolean)).
    ^self add: c
  ]
  noteRemove: className side: aBoolean selector: aSymbol old: oldSource [
    | c |
    c := Change kind: #removeMethod class: className side: aBoolean selector: aSymbol old: oldSource new: nil.
    c command: (Changes removeSelectorCommand: aSymbol from: (self ownerOf: className side: aBoolean)).
    ^self add: c
  ]
  "old : ancienne définition (nil : nouvelle classe ; #unknown : on ne sait pas)"
  noteClass: className old: oldDefinition new: newDefinition command: aString [
    | c |
    c := Change kind: (oldDefinition isNil ifTrue: [#addClass] ifFalse: [#changeDefinition]) class: className side: false
      selector: nil old: (oldDefinition == #unknown ifTrue: [nil] ifFalse: [oldDefinition]) new: newDefinition.
    c command: aString.
    ^self add: c
  ]
  "catégorie d'une classe : ancienne et nouvelle (noms ou nil)"
  noteClassify: className old: oldName new: newName command: aString [
    | c |
    c := Change kind: #classify class: className side: false selector: nil old: oldName new: newName.
    c command: aString.
    ^self add: c
  ]
  "catégorie créée, renommée ou retirée (libellé : « + catégorie X »…)"
  noteCategory: aName label: aString command: cmd [
    | c |
    c := Change kind: #category class: nil side: false selector: nil old: nil new: aString.
    c categoryName: aName.
    c command: cmd.
    ^self add: c
  ]
  noteRemoveClass: className old: oldDefinition [
    | c |
    c := Change kind: #removeClass class: className side: false selector: nil old: oldDefinition new: nil.
    c command: (Changes removeClassCommand: className).
    ^self add: c
  ]
  "changeset : les commandes Changes des entrées, dans l'ordre (relu par ChangeList fromCommands:)"
  commandText [
    | s |
    s := WriteStream on: (String new: 256).
    entries do: [:e | s nextPutAll: e change command].
    ^s contents
  ]
]
Object subclass: CodeChange [
  | change time |
  setChange: aChange time: seconds [ change := aChange. time := seconds ]
  change [ ^change ]
  time [ ^time ]
  "HH:MM (heure locale), ou '--:--'"
  timeString [
    | m two |
    time isNil ifTrue: [^'--:--'].
    two := [:n | n < 10 ifTrue: ['0' , n printString] ifFalse: [n printString]].
    m := time \\ 86400 // 60.
    ^(two value: m // 60) , ':' , (two value: m \\ 60)
  ]
  label [ ^self timeString , ' ' , change label ]
  printOn: aStream [ aStream nextPutAll: self label ]
]

String extend [
  "chaque ligne précédée de prefix"
  indentedBy: prefix [
    | s |
    s := WriteStream on: (String new: self size + 16).
    s nextPutAll: prefix.
    self do: [:c |
      s nextPut: c.
      c value = 10 ifTrue: [s nextPutAll: prefix]].
    ^s contents
  ]
]

Behavior extend [
  "nom à utiliser dans le code (Foo, ou Foo class)"
  changeName [ ^self isMeta ifTrue: [self instanceClass name asString , ' class'] ifFalse: [self name asString] ]
  "nom dans les journaux (relu par Changes) : persistant, unité::Classe pour une classe privée d'un module"
  changeLogName [ ^self isMeta ifTrue: [self instanceClass persistentName , ' class'] ifFalse: [self persistentName] ]
  extendHeader [ ^self changeName , ' extend [' ]
  "définition seule (superclasse, variables d'instance et de classe) en syntaxe GNU"
  definitionString [
    | c s |
    c := self instanceClass.
    "composite (83-composite.st) : sa syntaxe"
    c compositeDefinitionString ifNotNil: [:d | ^d].
    s := WriteStream on: (String new: 128).
    s nextPutAll: (c superclass isNil ifTrue: ['nil'] ifFalse: [c superclass name asString]);
      nextPutAll: ' subclass: '; nextPutAll: c name asString; nextPutAll: ' ['; nl.
    c category isNil ifFalse: [s nextPutAll: '  <category: '; nextPutAll: c category quotedLiteral; nextPutAll: '>'; nl].
    c instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      c instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    c classVarNames do: [:n | s nextPutAll: '  '; nextPutAll: n; nextPutAll: ' := nil.'; nl].
    s nextPut: $]; nl.
    ^s contents
  ]
  "texte complet de la classe (définition, méthodes d'instance puis de classe) en syntaxe GNU"
  fileOutString [
    | c s |
    c := self instanceClass.
    c compositeFileOutString ifNotNil: [:d | ^d].
    s := WriteStream on: (String new: 1024).
    s nextPutAll: (c superclass isNil ifTrue: ['nil'] ifFalse: [c superclass name asString]);
      nextPutAll: ' subclass: '; nextPutAll: c name asString; nextPutAll: ' ['; nl.
    c category isNil ifFalse: [s nextPutAll: '  <category: '; nextPutAll: c category quotedLiteral; nextPutAll: '>'; nl].
    c instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      c instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    c classVarNames do: [:n | s nextPutAll: '  '; nextPutAll: n; nextPutAll: ' := nil.'; nl].
    c class selectors do: [:sel |
      s nl; nextPutAll: '  '; nextPutAll: c name asString; nextPutAll: ' class >> ';
        nextPutAll: ((c class sourceCodeAt: sel) indentedBy: '  ') allButFirstIndent; nl].
    c selectors do: [:sel |
      s nl; nextPutAll: ((c sourceCodeAt: sel) indentedBy: '  '); nl].
    s nextPut: $]; nl.
    ^s contents
  ]
  "écrit fileOutString dans aPath ; renvoie le chemin"
  fileOutOn: aPath [ Fs write: aPath with: self fileOutString. ^aPath ]
  "écrit la classe dans Nom.st (répertoire courant du processus)"
  fileOut [ ^self instanceClass fileOutOn: self instanceClass name asString , '.st' ]

  "--- journalisation (session interactive)"
  "range la classe dans la catégorie (créée si besoin, 82-categories.st) ; journalisé"
  category: aString [
    | old |
    old := self category.
    old = aString asString ifTrue: [^self classCategory].
    self basicCategory: aString.
    ChangeLog logCategoryOf: self old: old.
    ^self classCategory
  ]
  compile: aString [
    | r prev m |
    "classe d'un module : sa vue décide (un nom absent y est une erreur de lien)"
    m := self linkedModule.
    m isNil ifTrue: [
      (Compiler undeclaredNameIn: aString for: self) ifNotNil: [:e | ^UndeclaredNameError new line: (e at: 1); signal: (e at: 2)]].
    prev := self journalPrevious: aString.
    ClassHistoryStore willChange: self.
    "primCompile: (redéfini par les composites), sauf pour une classe de module"
    r := m isNil ifTrue: [self primCompile: aString] ifFalse: [m primCompile: aString in: self].
    (r isKindOf: CompiledMethod) ifTrue: [ChangeLog logMethod: r. self journalCompiled: r previous: prev. ClassHistoryStore changed: self. ^r].
    ^CompileError new line: (r at: 1); signal: (r at: 2)
  ]
  compile: aString ifFail: aBlock [
    | r prev m |
    m := self linkedModule.
    m isNil ifTrue: [
      (Compiler undeclaredNameIn: aString for: self) ifNotNil: [:e |
        ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: (UndeclaredNameError new line: (e at: 1); messageText: (e at: 2); yourself)]]].
    prev := self journalPrevious: aString.
    ClassHistoryStore willChange: self.
    "primCompile: (redéfini par les composites), sauf pour une classe de module"
    r := m isNil ifTrue: [self primCompile: aString] ifFalse: [m primCompile: aString in: self].
    (r isKindOf: CompiledMethod) ifTrue: [ChangeLog logMethod: r. self journalCompiled: r previous: prev. ClassHistoryStore changed: self. ^r].
    ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: (CompileError new line: (r at: 1); messageText: (r at: 2); yourself)]
  ]
  removeSelector: aSymbol [
    | old |
    old := CodeChanges guard: [(self ownMethodAt: aSymbol) ifNotNil: [:m | m source]].
    (self includesSelector: aSymbol) ifTrue: [ClassHistoryStore willChange: self].
    (self primRemoveSelector: aSymbol) ifFalse: [^self error: 'no method ', aSymbol].
    ChangeLog logRemove: aSymbol in: self.
    ClassHistoryStore changed: self.
    CodeChanges guard: [CodeChanges live noteRemove: self instanceClass persistentName side: self isMeta selector: aSymbol old: old].
    ^aSymbol
  ]
  "journal des modifications : (sélecteur, ancien source, existait) avant la compilation, nil si le
   texte ne s'analyse pas"
  journalPrevious: aString [
    ^CodeChanges guard: [ | p m |
      p := ModelEnvironment primParseMethod: aString.
      p size = 2
        ifTrue: [m := self ownMethodAt: (p at: 1).
          Array with: (p at: 1) with: (m isNil ifTrue: [nil] ifFalse: [m source]) with: m notNil]
        ifFalse: [nil]]
  ]
  journalCompiled: aMethod previous: prev [
    CodeChanges guard: [ | old existed |
      old := nil. existed := nil.
      (prev notNil and: [(prev at: 1) == aMethod selector]) ifTrue: [old := prev at: 2. existed := prev at: 3].
      CodeChanges live noteMethod: self instanceClass persistentName side: self isMeta selector: aMethod selector
        old: old new: aMethod source existed: existed]
  ]
]

String extend [
  "sans les deux blancs ajoutés en tête de la première ligne par indentedBy: '  '"
  allButFirstIndent [ ^(self size >= 2 and: [(self copyFrom: 1 to: 2) = '  ']) ifTrue: [self copyFrom: 3 to: self size] ifFalse: [self] ]
]

Class extend [
  subclass: aSymbol [
    | c old |
    old := CodeChanges guard: [(Smalltalk at: aSymbol ifAbsent: [nil]) ifNotNil: [:k | (k isKindOf: Class) ifTrue: [k definitionString] ifFalse: [nil]]].
    old isNil ifFalse: [ClassHistoryStore willChange: (Smalltalk at: aSymbol)].
    c := self primSubclass: aSymbol.
    ChangeLog logDefinition: c old: old.
    ClassHistoryStore changed: c.
    ^c
  ]
  primSubclass: aSymbol [ ^self primSubclass: aSymbol mirror: StructureMirror system ]
  instanceVariableNames: aString [
    | old |
    old := CodeChanges guard: [self definitionString].
    ClassHistoryStore willChange: self.
    self primInstanceVariableNames: aString.
    ChangeLog logDefinition: self old: old.
    ClassHistoryStore changed: self
  ]
  primInstanceVariableNames: aString [ ^self primAddInstVarNames: aString mirror: StructureMirror system ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Change Changes Character Class ClassHistoryStore CompileError CompiledMethod
  Compiler Error Fs ModelEnvironment Object OrderedCollection Smalltalk String StructureMirror
  UndeclaredNameError WriteStream"
