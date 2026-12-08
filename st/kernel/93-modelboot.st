"Déploiement par bootstrap (étape 5 du plan miroirs / modèle).
 - ModelEnvironment>>writeTo: répertoire : un fichier par unité, dans l'ordre. Une unité non
   modifiée est recopiée telle qu'elle a été chargée (commentaires compris) ; une unité modifiée
   est régénérée depuis le modèle (définitions, méthodes de l'unité, Eval et instructions dans
   l'ordre ; les commentaires hors des méthodes sont perdus). Les nouvelles classes (ordre de la
   hiérarchie) et les méthodes sans place dans une unité existante vont dans zz-model.st.
 - Bootstrap on: unModèle : écrit le modèle dans un répertoire puis lance `st --kernel répertoire`
   (StExecutable) sur un test de démarrage et les fichiers de test donnés, comme programme séparé :
   le système courant n'est pas touché. succeeded / status / output / report."

ModelEnvironment extend [
  extraUnitName [ ^'zz-model.st' ]
  nl [ ^String with: (Character value: 10) ]
  "écrit le modèle dans le répertoire (créé s'il n'existe pas) ; renvoie les chemins écrits"
  writeTo: aDirectory [
    | dir written emitted defined extra |
    dir := Fs absolute: aDirectory.
    (Fs exists: dir) ifFalse: [Fs mkdir: dir].
    written := OrderedCollection new.
    emitted := Set new.
    defined := Set new.
    units do: [:u | | text |
      text := (self isUnitDirty: u key)
        ifTrue: [self generateUnit: u emitted: emitted defined: defined]
        ifFalse: [self noteVerbatimUnit: u emitted: emitted defined: defined. unitTexts at: u key].
      Fs write: dir , '/' , u key with: text.
      written add: dir , '/' , u key].
    extra := self extraTextEmitted: emitted defined: defined.
    extra isEmpty ifFalse: [
      Fs write: dir , '/' , self extraUnitName with: extra.
      written add: dir , '/' , self extraUnitName].
    ^written
  ]
  emittedKey: aName side: aBoolean unit: aUnit [ ^aName , (aBoolean ifTrue: [' class'] ifFalse: ['']) , '@' , aUnit printString ]
  "une unité recopiée contient déjà ses méthodes et ses définitions"
  noteVerbatimUnit: u emitted: emitted defined: defined [
    u value do: [:it |
      (it at: 1) == #define ifTrue: [
        defined add: (it at: 2).
        emitted add: (self emittedKey: (it at: 2) side: false unit: u key); add: (self emittedKey: (it at: 2) side: true unit: u key)].
      (it at: 1) == #extend ifTrue: [
        emitted add: (self emittedKey: (it at: 2) side: (it at: 3) unit: u key).
        "un `Foo extend [ ]` peut contenir des `Foo class >> sel [ ]`"
        (it at: 3) ifFalse: [emitted add: (self emittedKey: (it at: 2) side: true unit: u key)]]]
  ]
  "méthodes (ModelMethod) d'un côté de c ayant l'unité aUnit, dans l'ordre de chargement"
  methodsOf: c side: aBoolean unit: aUnit [
    | r |
    r := OrderedCollection new.
    (c methodsFor: aBoolean) do: [:m | m unit = aUnit ifTrue: [r add: m]].
    ^self inOrder: r
  ]
  inOrder: methods [ ^methods asArray sort: [:a :b | a order < b order or: [a order = b order and: [a selector <= b selector]]]; yourself ]
  methodText: m [ ^m source isNil ifTrue: [m selector , ' [ "no source" ]'] ifFalse: [m source] ]
  "définition complète de c, avec les méthodes données (côté classe : `Nom class >> …`)"
  definitionText: c instanceMethods: ims classMethods: cms [
    | s |
    s := WriteStream on: (String new: 1024).
    s nextPutAll: (c superclassName isNil ifTrue: ['nil'] ifFalse: [c superclassName]);
      nextPutAll: ' subclass: '; nextPutAll: c name; nextPutAll: ' ['; nl.
    "catégorie : écrite si le chargement du fichier ne la donnerait pas d'office"
    (self categoryOfModelClass: c) ifNotNil: [:k |
      k = (self defaultCategoryForUnit: c unit) ifFalse: [
        s nextPutAll: '  <category: '; nextPutAll: k quotedLiteral; nextPutAll: '>'; nl]].
    c instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      c instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    c classVars do: [:a |
      s nextPutAll: '  '; nextPutAll: a key; nextPutAll: ' := '; nextPutAll: (a value ifNil: ['nil']); nextPutAll: '.'; nl].
    cms do: [:m |
      s nl; nextPutAll: '  '; nextPutAll: c name; nextPutAll: ' class >> ';
        nextPutAll: ((self methodText: m) indentedBy: '  ') allButFirstIndent; nl].
    ims do: [:m | s nl; nextPutAll: ((self methodText: m) indentedBy: '  '); nl].
    s nextPut: $]; nl.
    ^s contents
  ]
  extendText: c side: aBoolean methods: ms [ ^self extendText: c side: aBoolean methods: ms classMethods: #() ]
  extendText: c side: aBoolean methods: ms classMethods: cms [
    | s |
    s := WriteStream on: (String new: 256).
    s nextPutAll: c name; nextPutAll: (aBoolean ifTrue: [' class extend ['] ifFalse: [' extend [']); nl.
    cms do: [:m | s nextPutAll: '  '; nextPutAll: c name; nextPutAll: ' class >> ';
      nextPutAll: ((self methodText: m) indentedBy: '  ') allButFirstIndent; nl].
    ms do: [:m | s nextPutAll: ((self methodText: m) indentedBy: '  '); nl].
    s nextPut: $]; nl.
    ^s contents
  ]
  "texte d'une unité modifiée, régénéré depuis le modèle"
  generateUnit: u emitted: emitted defined: defined [
    | s |
    s := WriteStream on: (String new: 4096).
    u value do: [:it | | k c |
      k := it at: 1.
      k == #eval ifTrue: [s nextPutAll: (it at: 2); nl; nl].
      k == #doit ifTrue: [s nextPutAll: (it at: 2); nextPutAll: '.'; nl; nl].
      k == #define ifTrue: [
        c := self modelClassNamed: (it at: 2).
        (c notNil and: [(defined includes: c name) not]) ifTrue: [
          defined add: c name.
          emitted add: (self emittedKey: c name side: false unit: u key); add: (self emittedKey: c name side: true unit: u key).
          s nextPutAll: (self definitionText: c
            instanceMethods: (self methodsOf: c side: false unit: u key)
            classMethods: (self methodsOf: c side: true unit: u key)); nl]].
      k == #extend ifTrue: [| key ms cms |
        c := self modelClassNamed: (it at: 2).
        key := self emittedKey: (it at: 2) side: (it at: 3) unit: u key.
        (c notNil and: [(emitted includes: key) not]) ifTrue: [
          emitted add: key.
          ms := self methodsOf: c side: (it at: 3) unit: u key.
          "un `Foo extend [ ]` peut aussi contenir des `Foo class >> sel [ ]` : ils restent dans ce bloc"
          cms := #().
          ((it at: 3) not and: [(emitted includes: (self emittedKey: c name side: true unit: u key)) not]) ifTrue: [
            emitted add: (self emittedKey: c name side: true unit: u key).
            cms := self methodsOf: c side: true unit: u key].
          (ms isEmpty and: [cms isEmpty]) ifFalse: [s nextPutAll: (self extendText: c side: (it at: 3) methods: ms classMethods: cms); nl]]]].
    ^s contents
  ]
  "nouvelles classes (ordre de la hiérarchie, toutes leurs méthodes) puis méthodes sans place"
  extraTextEmitted: emitted defined: defined [
    | s news depth |
    s := WriteStream on: (String new: 1024).
    depth := [:c | | d x | d := 0. x := c superclassName.
      [x notNil and: [(self modelClassNamed: x) notNil]] whileTrue: [d := d + 1. x := (self modelClassNamed: x) superclassName].
      d].
    news := (self modelClasses reject: [:c | c isImported or: [defined includes: c name]]) asArray.
    news := news collect: [:c | Array with: (depth value: c) with: c name with: c].
    news sort: [:a :b | (a at: 1) < (b at: 1) or: [(a at: 1) = (b at: 1) and: [(a at: 2) <= (b at: 2)]]].
    news do: [:p | | c |
      c := p at: 3.
      defined add: c name.
      s nextPutAll: (self definitionText: c
        instanceMethods: (self inOrder: (c methodsFor: false) values)
        classMethods: (self inOrder: (c methodsFor: true) values)); nl.
      "toutes ses méthodes sont écrites"
      (c methodsFor: false) do: [:m | emitted add: (self emittedKey: c name side: false unit: m unit)].
      (c methodsFor: true) do: [:m | emitted add: (self emittedKey: c name side: true unit: m unit)]].
    self modelClasses do: [:c |
      #(false true) do: [:side | | ms |
        ms := ((c methodsFor: side) values select: [:m | (emitted includes: (self emittedKey: c name side: side unit: m unit)) not]) asArray.
        ms isEmpty ifFalse: [
          ms := self inOrder: ms.
          s nextPutAll: (self extendText: c side: side methods: ms); nl]]].
    ^s contents
  ]
]

Object subclass: Bootstrap [
  | environment directory tests result files |
  Bootstrap class >> on: anEnvironment [ ^self new setEnvironment: anEnvironment ]
  setEnvironment: anEnvironment [ environment := anEnvironment. tests := #() ]
  environment [ ^environment ]
  directory [ ^directory ]
  "répertoire du nouveau noyau (absolu)"
  directory: aPath [ directory := Fs absolute: aPath ]
  "fichiers de test lancés après le test de démarrage (chemins)"
  tests: aCollection [ tests := aCollection asArray collect: [:p | Fs absolute: p] ]
  files [ ^files ]
  result [ ^result ]
  executable [ ^Smalltalk at: #StExecutable ifAbsent: [nil] ]
  "test de démarrage : écrit dans le sous-répertoire tests (pas un fichier du noyau)"
  smokeTestPath [ ^directory , '/tests/bootstrap-smoke.st' ]
  smokeTest [
    ^'Eval [ Transcript showCr: ''bootstrap ok : '' , Smalltalk allClasses size printString , '' classes'' ]'
  ]
  write [
    directory isNil ifTrue: [^ModelError signal: 'Bootstrap : pas de répertoire'].
    files := environment writeTo: directory.
    (Fs exists: directory , '/tests') ifFalse: [Fs mkdir: directory , '/tests'].
    Fs write: self smokeTestPath with: self smokeTest.
    ^files
  ]
  "ligne de commande du nouveau système"
  arguments [ ^(Array with: '--kernel' with: directory with: self smokeTestPath) , tests ]
  "écrit le noyau puis le démarre dans un processus séparé ; renvoie le ProcessResult"
  run [
    | exe |
    exe := self executable.
    exe isNil ifTrue: [^ModelError signal: 'StExecutable inconnu (lancer st)'].
    self write.
    result := run command: exe args: self arguments.
    ^result
  ]
  succeeded [ ^result notNil and: [result status = 0] ]
  status [ ^result isNil ifTrue: [nil] ifFalse: [result status] ]
  output [ ^result isNil ifTrue: [''] ifFalse: [result output] ]
  report [
    | s |
    s := WriteStream on: (String new: 256).
    s nextPutAll: 'Bootstrap de '; nextPutAll: (directory ifNil: ['?']); nextPutAll: ' : '.
    s nextPutAll: (self succeeded ifTrue: ['réussi'] ifFalse: ['échec (code ' , self status printString , ')']).
    s nextPutAll: (String with: (Character value: 10)).
    files isNil ifFalse: [s nextPutAll: files size printString; nextPutAll: ' fichier(s) écrit(s)'; nextPutAll: (String with: (Character value: 10))].
    s nextPutAll: self output.
    ^s contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Fs ModelEnvironment ModelError Object OrderedCollection Set Smalltalk String
  WriteStream run"
