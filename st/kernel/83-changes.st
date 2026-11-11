"Persistance du code écrit dans l'environnement.
 - fileOut : le texte complet d'une classe en syntaxe GNU (relu par le chargeur : `st Foo.st`,
   `:load Foo.st`) ; `Foo fileOut` l'écrit dans Foo.st (répertoire courant du processus).
 - Journal des changements ($HOME/.st_changes, ChangeLog) : en session interactive (REPL, bureau),
   chaque compilation (compile:, Browser), suppression de méthode, création de classe (subclass:,
   instanceVariableNames:, classe tapée au REPL) y est ajoutée sous forme de commande
   `Eval [ Changes … ]` (93-modeltext.st) ; le journal est rejoué au démarrage suivant (un ancien
   journal en code GNU direct reste lisible). Les valeurs des variables de classe ne sont pas
   conservées."

Object subclass: ChangeLog [
  Enabled := false.
  Path := nil.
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
  ChangeLog class >> logMethod: aCompiledMethod [
    aCompiledMethod source isNil ifTrue: [^self].
    self append: (Changes compileCommand: aCompiledMethod source in: aCompiledMethod methodClass changeName)
  ]
  ChangeLog class >> logSource: aString in: aBehavior [
    self append: (Changes compileCommand: aString in: aBehavior changeName)
  ]
  ChangeLog class >> logRemove: aSymbol in: aBehavior [
    self append: (Changes removeSelectorCommand: aSymbol from: aBehavior changeName)
  ]
  ChangeLog class >> logDefinition: aClass [ self append: (Changes defineCommandFor: aClass) ]
  "texte à rejouer au démarrage, journalisation coupée pendant la relecture (nil s'il est vide)"
  ChangeLog class >> startupText [
    | t |
    t := [self contents] on: Error do: [:e | ''].
    ^t isEmpty ifTrue: [nil] ifFalse: [t]
  ]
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
  extendHeader [ ^self changeName , ' extend [' ]
  "définition seule (superclasse, variables d'instance et de classe) en syntaxe GNU"
  definitionString [
    | c s |
    c := self instanceClass.
    s := WriteStream on: (String new: 128).
    s nextPutAll: (c superclass isNil ifTrue: ['nil'] ifFalse: [c superclass name asString]);
      nextPutAll: ' subclass: '; nextPutAll: c name asString; nextPutAll: ' ['; nl.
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
    s := WriteStream on: (String new: 1024).
    s nextPutAll: (c superclass isNil ifTrue: ['nil'] ifFalse: [c superclass name asString]);
      nextPutAll: ' subclass: '; nextPutAll: c name asString; nextPutAll: ' ['; nl.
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
  compile: aString [
    | r |
    r := self primCompile: aString.
    (r isKindOf: CompiledMethod) ifTrue: [ChangeLog logMethod: r. ^r].
    ^CompileError new line: (r at: 1); signal: (r at: 2)
  ]
  compile: aString ifFail: aBlock [
    | r |
    r := self primCompile: aString.
    (r isKindOf: CompiledMethod) ifTrue: [ChangeLog logMethod: r. ^r].
    ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: (CompileError new line: (r at: 1); messageText: (r at: 2); yourself)]
  ]
  removeSelector: aSymbol [
    (self primRemoveSelector: aSymbol) ifFalse: [^self error: 'no method ', aSymbol].
    ChangeLog logRemove: aSymbol in: self.
    ^aSymbol
  ]
]

String extend [
  "sans les deux blancs ajoutés en tête de la première ligne par indentedBy: '  '"
  allButFirstIndent [ ^(self size >= 2 and: [(self copyFrom: 1 to: 2) = '  ']) ifTrue: [self copyFrom: 3 to: self size] ifFalse: [self] ]
]

Class extend [
  subclass: aSymbol [ | c | c := self primSubclass: aSymbol. ChangeLog logDefinition: c. ^c ]
  primSubclass: aSymbol [ <primitive: 74> ^self error: 'cannot create subclass' ]
  instanceVariableNames: aString [ self primInstanceVariableNames: aString. ChangeLog logDefinition: self ]
  primInstanceVariableNames: aString [ <primitive: 77> ^self error: 'bad instance variable names' ]
]
