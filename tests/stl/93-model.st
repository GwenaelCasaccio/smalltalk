"Modèle statique : ModelEnvironment (sources GNU analysées sans rien exécuter, copie du système
 vivant), miroirs du modèle, isolation du système vivant, Browser sur un modèle"
Object subclass: Live1 [
  | a |
  a [ ^a ]
  live [ ^#vivant ]
]
Eval [
  | src items env m mm r d br nl lv |
  nl := String with: (Character value: 10).
  src := 'Object subclass: Animal [
  | name |
  Count := 0.
  name [ ^name ]
  name: aString [ name := aString ]
  Animal class >> named: s [ ^self new name: s ]
]
Animal subclass: Dog [
  | tricks |
  speak [ ^''Wouf'' ]
]
Object extend [ isAnimal [ ^false ] ]
Animal extend [ isAnimal [ ^true ] ]
Animal class extend [ kingdom [ ^#animalia ] ]
Eval [ Transcript showCr: ''chargé'' ]
Smalltalk at: #Zoo put: 3.
'.
  "--- analyse brute (prim 181) : rien n'est exécuté"
  items := ModelEnvironment primParse: src.
  items size printNl.
  (items collect: [:it | it at: 1]) printNl.
  (items at: 1) printNl.
  (items at: 6) printNl.
  (items at: 7) printNl.
  (Smalltalk includesKey: #Animal) printNl.
  (Smalltalk includesKey: #Zoo) printNl.
  (ModelEnvironment primParse: 'Object subclass: X [ foo [ ^ ] ]') printNl.
  (ModelEnvironment primParseMethod: 'at: i put: v [ ^v ]') printNl.
  (ModelEnvironment primParseMethod: 'foo ^1') printNl.
  (ModelEnvironment primParseMethod: 'foo [ ^ ]') printNl.

  "--- chargement dans un modèle (classes étendues mais absentes : importées du système vivant)"
  env := ModelEnvironment named: 'zoo'.
  env base: LiveEnvironment default.
  env load: src unit: 'zoo.st'.
  env printNl.
  env isLive printNl.
  (env classes collect: [:c | c name]) printNl.
  m := env classNamed: 'Dog'.
  m printNl.
  m class printNl.
  m superclass printNl.
  m superclass superclass printNl.
  m superclass superclass superclass printNl.
  (env modelClassNamed: 'Object') isImported printNl.
  (env modelClassNamed: 'Animal') isImported printNl.
  m allInstVarNames printNl.
  m instVarNames printNl.
  m superclass classVarNames printNl.
  ((env modelClassNamed: 'Animal') classVars first) printNl.
  m superclass subclasses printNl.
  m superclass selectors printNl.
  m superclass classSide selectors printNl.
  m superclass classSide printNl.
  m superclass classSide isMeta printNl.
  ((env classNamed: 'Object') selectors) printNl.
  (m superclass sourceAt: #name:) printNl.
  mm := m superclass classSide methodAt: #named:.
  mm printNl.
  mm unit printNl.
  mm numArgs printNl.
  (mm sendsSelector: #name:) printNl.
  (mm sendsSelector: #speak) printNl.
  ((env implementorsOf: #isAnimal) collect: [:x | x printString]) asArray printNl.
  ((env sendersOf: #name:) collect: [:x | x printString]) asArray printNl.
  "unités : éléments dans l'ordre"
  env units size printNl.
  (env units first value collect: [:it | it at: 1]) asArray printNl.
  ((env units first value at: 6) at: 2) printNl.
  ((env units first value at: 7) at: 2) printNl.
  "égalité des miroirs du modèle"
  ((env classNamed: 'Dog') = m) printNl.
  (m = m classSide) printNl.
  ((env classNamed: 'Dog') hash = m hash) printNl.

  "--- modifications : confinées au modèle"
  r := m compile: 'speak [ ^''Ouaf'' ]' ifFail: [:e | e messageText].
  r printNl.
  r class printNl.
  (m sourceAt: #speak) printNl.
  r := m compile: 'fetch: x [ ^x ]' ifFail: [:e | e messageText].
  r unit printNl.
  r := m compile: 'casse [ ^ ]' ifFail: [:e | 'Erreur : ' , e messageText].
  r printNl.
  m selectors printNl.
  m removeSelector: #fetch:.
  m selectors printNl.
  r := [m removeSelector: #absente] on: ModelError do: [:e | e messageText].
  r printNl.
  (env classNamed: 'Object') compile: 'modele [ ^1 ]' ifFail: [nil].
  ((env classNamed: 'Object') includesSelector: #modele) printNl.
  (Object includesSelector: #modele) printNl.
  (Object includesSelector: #isAnimal) printNl.
  m fileOutString printNl.
  (env classNamed: 'Animal') fileOutString printNl.

  "définitions"
  env defineClass: 'Cat' superclass: 'Animal' instVarNames: #('lives') classVarNames: #('Total') unit: 'cat.st'.
  (env classNamed: 'Cat') allInstVarNames printNl.
  (env classNamed: 'Cat') classVarNames printNl.
  env defineClass: 'Cat' superclass: 'Object' instVarNames: #('lives' 'color') classVarNames: #() unit: 'autre.st'.
  (env classNamed: 'Cat') allInstVarNames printNl.
  (env modelClassNamed: 'Cat') unit printNl.
  r := [env defineClass: 'Animal' superclass: 'Dog' instVarNames: #() classVarNames: #() unit: 'x'] on: ModelError do: [:e | e messageText].
  r printNl.
  r := [env defineClass: 'Bad' superclass: 'Bad' instVarNames: #() classVarNames: #() unit: 'x'] on: ModelError do: [:e | e messageText].
  r printNl.
  r := [env defineClass: 'Bad' superclass: 'Inconnue' instVarNames: #() classVarNames: #() unit: 'x'] on: ModelError do: [:e | e messageText].
  r printNl.
  r := [env load: 'Object subclass: [' unit: 'cassé.st'] on: ModelError do: [:e | e messageText].
  r printNl.
  r := [(ModelEnvironment named: 'seul') load: 'Inconnue extend [ x [ ] ]' unit: 'u.st'] on: ModelError do: [:e | e messageText].
  r printNl.

  "--- fichiers (MemFs) et copie du système vivant"
  Fs mkdir: '/m'.
  Fs write: '/m/a.st' with: 'Object subclass: FileA [ a [ ^1 ] ]'.
  Fs write: '/m/b.st' with: 'FileA subclass: FileB [ ]' , nl , 'FileA extend [ b [ ^2 ] ]'.
  env := ModelEnvironment fromFiles: #('/m/a.st' '/m/b.st').
  (env units collect: [:u | u key]) asArray printNl.
  ((env classNamed: 'FileA') selectors) printNl.
  ((env classNamed: 'FileA') methodAt: #b) unit printNl.
  (env classNamed: 'FileB') superclass printNl.
  (Smalltalk includesKey: #FileA) printNl.
  lv := ModelEnvironment fromLive.
  lv printNl.
  (lv classes size = Smalltalk allClasses size) printNl.
  m := lv classNamed: 'Live1'.
  m selectors printNl.
  ((m sourceAt: #live) = (Live1 sourceCodeAt: #live)) printNl.
  (lv modelClassNamed: 'Live1') unit printNl.
  (m fileOutString = Live1 fileOutString) printNl.
  m compile: 'live [ ^#copie ]' ifFail: [nil].
  (m sourceAt: #live) printNl.
  Live1 new live printNl.
  (m fileOutString = Live1 fileOutString) printNl.
  ((lv classNamed: 'OrderedCollection') superclass) printNl.

  "--- Browser sur un modèle"
  d := Desktop on: (Screen width: 80 height: 24).
  br := Browser openIn: d on: lv.
  br window title printNl.
  ((br menuEntries collect: [:e | e key]) includes: 'Nouvelle classe') printNl.
  ((br menuEntries collect: [:e | e key]) includes: 'Copie du système (modèle)') printNl.
  br selectClass: Live1.
  br current printNl.
  br current class printNl.
  br selList items printNl.
  "nouvelle classe : modèle de définition puis Ctrl-S"
  br newClass.
  br source text printNl.
  br source text: 'Live1 subclass: Live2 [
  | b |
  Seen := 0.
]'.
  br accept printNl.
  d message printNl.
  br current printNl.
  br source text printNl.
  ((lv classNamed: 'Live2') allInstVarNames) printNl.
  ((lv modelClassNamed: 'Live2') classVars first) printNl.
  (Smalltalk includesKey: #Live2) printNl.
  "modifier la définition (ajout d'une variable, l'initialisation existante est gardée)"
  br source text: 'Live1 subclass: Live2 [
  | b c |
  Seen := nil.
  Other := 5.
]'.
  br accept.
  d message printNl.
  ((lv classNamed: 'Live2') instVarNames) printNl.
  ((lv modelClassNamed: 'Live2') classVars collect: [:a | a value]) asArray printNl.
  "nouvelle méthode"
  br newMethod.
  br source text printNl.
  br source text: 'deux [ ^2 ]'.
  br accept printNl.
  br selList items printNl.
  (Live1 respondsTo: #deux) printNl.
  "erreurs de définition"
  br source text: 'Live2 subclass: Live1 [
]'.
  br accept printNl.
  d message printNl.
  br source text: 'Live1 subclass: Live3 [ m [ ] ]'.
  br accept printNl.
  d message printNl.
  "sur le système vivant, une définition crée la classe (Deployer, étape 6)"
  br := Browser openIn: d.
  ((br menuEntries collect: [:e | e key]) includes: 'Copie du système (modèle)') printNl.
  ((br menuEntries collect: [:e | e key]) includes: 'Nouvelle classe') printNl.
  br selectClass: Live1.
  br source text: 'Object subclass: Live9 [
]'.
  br accept printNl.
  d message printNl.
  (Smalltalk includesKey: #Live9) printNl.
  br openModelCopy window title printNl
]
