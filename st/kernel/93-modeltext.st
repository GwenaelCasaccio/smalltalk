"Changesets en commandes : un changeset (ChangeList>>gnuText, journal ChangeLog) n'est fait que de
 commandes `Eval [ Changes … ]` à arguments littéraux, appliquées par la classe Changes :
   Changes defineClass: 'Foo' superclass: 'Object' instVarNames: #('a' 'b') classVars: {'N' -> '0'}
   Changes compile: 'm [ ^1 ]' in: 'Foo'          (côté classe : in: 'Foo class')
   Changes removeSelector: #m from: 'Foo'
   Changes removeClass: 'Foo'
   Changes classify: 'Foo' under: 'Catégorie'   (catégorie de la classe, créée si besoin)
   Changes addCategory: 'C'   Changes removeCategory: 'C'   Changes renameCategory: 'C' to: 'D'
 Les classes sont nommées par des chaînes, résolues à l'application. Sur le système vivant, chaque
 commande passe par le Deployer (vérifications, changement de forme, suppression de classes) ; avec
 Changes target: unModèle (ou on:do:), elle s'applique à un modèle. ChangeList fromCommands: texte
 relit un changeset sans rien exécuter (prim 200 : refuse tout ce qui n'est pas une commande à
 arguments littéraux)."

Object subclass: Changes [
  Target := nil.
  Changes class >> primParseCommands: aString [
    <primitive: #changesParseCommands>
    (Compiler useSmalltalkFor: aString) ifFalse: [^nil].
    ^StSourceItems commandsOf: aString
  ]
  "environnement visé (nil : système vivant)"
  Changes class >> target [ ^Target ]
  Changes class >> target: anEnvironment [ Target := anEnvironment ]
  Changes class >> on: anEnvironment do: aBlock [
    | old |
    old := Target.
    Target := anEnvironment.
    ^aBlock ensure: [Target := old]
  ]
  Changes class >> isLive [ ^Target isNil or: [Target isLive] ]
  Changes class >> nl [ ^String with: (Character value: 10) ]
  Changes class >> fail: aString [ ^DeployError signal: aString ]

  "--- noms : 'Foo' ou 'Foo class'"
  Changes class >> baseName: ownerName [
    ^(ownerName endsWith: ' class')
      ifTrue: [ownerName copyFrom: 1 to: ownerName size - 6]
      ifFalse: [ownerName]
  ]
  Changes class >> isClassSide: ownerName [ ^ownerName endsWith: ' class' ]
  "nom canonique, ou unité::Classe (classe privée d'un module lié)"
  Changes class >> liveBehavior: ownerName [
    | c |
    c := ClassRegistry classNamed: (self baseName: ownerName).
    (c isKindOf: Behavior) ifFalse: [^self fail: 'classe inconnue : ' , (self baseName: ownerName)].
    ^(self isClassSide: ownerName) ifTrue: [c class] ifFalse: [c]
  ]
  Changes class >> modelMirror: ownerName [
    | m |
    m := Target classNamed: (self baseName: ownerName).
    m isNil ifTrue: [^self fail: 'classe inconnue : ' , (self baseName: ownerName)].
    ^(self isClassSide: ownerName) ifTrue: [m classSide] ifFalse: [m]
  ]

  "--- commandes"
  "cvars : Array d'Associations nom -> texte de la valeur initiale (nil = nil ; une variable
   existante garde sa valeur)"
  Changes class >> defineClass: aName superclass: superName instVarNames: ivars classVars: cvars [
    | existing old c |
    self isLive ifTrue: [
      ^Deployer new defineClass: aName superclass: superName instVarNames: ivars classVars: cvars].
    existing := Target modelClassNamed: aName.
    old := existing isNil ifTrue: [#()] ifFalse: [existing classVarNames].
    c := Target defineClass: aName superclass: superName instVarNames: ivars
      classVarNames: (cvars collect: [:a | a key]) unit: aName , '.st'.
    cvars do: [:a | (old includes: a key) ifFalse: [c addClassVar: a key init: a value]].
    ^Target classNamed: aName
  ]
  Changes class >> compile: source in: ownerName [
    | m err |
    self isLive ifTrue: [^Deployer new compile: source in: (self liveBehavior: ownerName)].
    err := nil.
    m := (self modelMirror: ownerName) compile: source ifFail: [:e | err := e messageText. nil].
    err isNil ifFalse: [^self fail: ownerName , ' : ' , err].
    ^m
  ]
  Changes class >> removeSelector: aSymbol from: ownerName [
    self isLive ifTrue: [^(self liveBehavior: ownerName) removeSelector: aSymbol].
    ^(self modelMirror: ownerName) removeSelector: aSymbol
  ]
  Changes class >> removeClass: aName [
    | c |
    self isLive ifTrue: [
      c := Smalltalk at: aName ifAbsent: [nil].
      (c isKindOf: Behavior) ifFalse: [^self fail: 'classe inconnue : ' , aName].
      ^Deployer new removeClass: c].
    (Target modelClassNamed: aName) isNil ifTrue: [^self fail: 'classe inconnue : ' , aName].
    ^Target removeClassNamed: aName
  ]

  "--- catégories (82-categories.st)"
  Changes class >> classify: aName under: aCategory [
    | c |
    self isLive ifTrue: [
      c := Smalltalk at: aName ifAbsent: [nil].
      (c isKindOf: Behavior) ifFalse: [^self fail: 'classe inconnue : ' , aName].
      ^c category: aCategory].
    (Target classNamed: aName) isNil ifTrue: [^self fail: 'classe inconnue : ' , aName].
    ^Target classify: aName under: aCategory
  ]
  Changes class >> categoryEnvironment [ ^Target ifNil: [LiveEnvironment default] ]
  Changes class >> addCategory: aName [ ^self category: [self categoryEnvironment addCategory: aName] ]
  Changes class >> removeCategory: aName [ ^self category: [self categoryEnvironment removeCategory: aName] ]
  Changes class >> renameCategory: oldName to: newName [ ^self category: [self categoryEnvironment renameCategory: oldName to: newName] ]
  Changes class >> category: aBlock [ ^aBlock on: CategoryError do: [:e | self fail: e messageText] ]

  "--- texte des commandes (littéraux : apostrophes doublées)"
  "littéraux : voir String>>quotedLiteral et Symbol>>symbolLiteral (50-string.st)"
  Changes class >> literal: aString [ ^aString quotedLiteral ]
  Changes class >> symbolLiteral: aSymbol [ ^aSymbol symbolLiteral ]
  Changes class >> namesLiteral: names [
    | s |
    s := WriteStream on: (String new: 64).
    s nextPutAll: '#('.
    names do: [:n | s nextPutAll: (self literal: n asString); space].
    s nextPut: $).
    ^s contents
  ]
  Changes class >> classVarsLiteral: cvars [
    | s |
    s := WriteStream on: (String new: 64).
    s nextPut: ${.
    cvars do: [:a | s nextPutAll: (self literal: a key asString); nextPutAll: ' -> ';
      nextPutAll: (a value isNil ifTrue: ['nil'] ifFalse: [self literal: a value]); nextPutAll: '. '].
    s nextPut: $}.
    ^s contents
  ]
  Changes class >> defineCommand: aName superclass: superName instVarNames: ivars classVars: cvars [
    ^'Eval [ Changes defineClass: ' , (self literal: aName asString) ,
      ' superclass: ' , (self literal: superName asString) ,
      ' instVarNames: ' , (self namesLiteral: ivars) ,
      ' classVars: ' , (self classVarsLiteral: cvars) , ' ]' , self nl
  ]
  "--- modules (89-domain.st) : système vivant seulement"
  "lie l'unité dans le domaine module de ce nom (créé au besoin) ; déjà liée : rechargée"
  Changes class >> linkModule: source named: unitName domain: domainName [
    | m d |
    self isLive ifFalse: [^self fail: 'modules are linked in the live system only'].
    m := ClassRegistry moduleNamed: unitName.
    m isNil ifFalse: [^m domain reload: (Unit named: unitName source: source)].
    d := ClassRegistry modules
      detect: [:x | x domain name = domainName and: [x domain isDead not]]
      ifNone: [nil].
    d := d isNil
      ifTrue: [Domain spawn: (DomainSpec module name: domainName; yourself)]
      ifFalse: [d domain].
    ^d link: (Unit named: unitName source: source)
  ]
  "arrête les domaines de ces unités (leurs unités retirées)"
  Changes class >> unlinkModules: names [
    self isLive ifFalse: [^self fail: 'modules are linked in the live system only'].
    names do: [:n | (ClassRegistry moduleNamed: n) ifNotNil: [:m | m domain isDead ifFalse: [m domain stop]]]
  ]
  Changes class >> linkModuleCommand: source named: unitName domain: domainName [
    ^'Eval [ Changes linkModule: ' , (self literal: source) , ' named: ' , (self literal: unitName) ,
      ' domain: ' , (domainName isNil ifTrue: ['nil'] ifFalse: [self literal: domainName]) , ' ]' , self nl
  ]
  Changes class >> unlinkModulesCommand: names [
    ^'Eval [ Changes unlinkModules: ' , (self namesLiteral: names) , ' ]' , self nl
  ]
  Changes class >> compileCommand: source in: ownerName [
    ^'Eval [ Changes compile: ' , (self literal: source) , ' in: ' , (self literal: ownerName asString) , ' ]' , self nl
  ]
  Changes class >> removeSelectorCommand: aSymbol from: ownerName [
    ^'Eval [ Changes removeSelector: ' , (self symbolLiteral: aSymbol) , ' from: ' , (self literal: ownerName asString) , ' ]' , self nl
  ]
  Changes class >> removeClassCommand: aName [
    ^'Eval [ Changes removeClass: ' , (self literal: aName asString) , ' ]' , self nl
  ]
  Changes class >> classifyCommand: aName under: aCategory [
    ^'Eval [ Changes classify: ' , (self literal: aName asString) , ' under: ' , (self literal: aCategory asString) , ' ]' , self nl
  ]
  Changes class >> addCategoryCommand: aName [
    ^'Eval [ Changes addCategory: ' , (self literal: aName asString) , ' ]' , self nl
  ]
  Changes class >> removeCategoryCommand: aName [
    ^'Eval [ Changes removeCategory: ' , (self literal: aName asString) , ' ]' , self nl
  ]
  Changes class >> renameCategoryCommand: oldName to: newName [
    ^'Eval [ Changes renameCategory: ' , (self literal: oldName asString) , ' to: ' , (self literal: newName asString) , ' ]' , self nl
  ]
  "définition d'une classe vivante (variables de classe sans valeur initiale), puis sa catégorie"
  Changes class >> defineCommandFor: aClass [
    | c |
    c := aClass instanceClass.
    ^(self defineCommand: c name asString superclass: (c superclass isNil ifTrue: ['nil'] ifFalse: [c superclass name asString])
      instVarNames: c instVarNames classVars: (c classVarNames collect: [:n | n -> nil])) ,
      (c category isNil ifTrue: [''] ifFalse: [self classifyCommand: c name asString under: c category])
  ]
]

ChangeList class extend [
  "changeset relu depuis le texte de ses commandes (rien n'est exécuté) ; DeployError si le texte
   n'est pas fait que de commandes Changes"
  fromCommands: aString [
    | cmds |
    cmds := Changes primParseCommands: aString.
    cmds isNil ifTrue: [^DeployError signal: 'changeset illisible'].
    (cmds size = 3 and: [(cmds at: 1) == #error])
      ifTrue: [^DeployError signal: 'ligne ' , (cmds at: 2) printString , ' : ' , (cmds at: 3)].
    ^self new setCommands: cmds
  ]
]

ChangeList extend [
  "une liste relue de commandes (fromCommands:) : from et to sont nil"
  isCommandList [ ^from isNil and: [to isNil] ]
  setCommands: cmds [
    changes := OrderedCollection new.
    cmds do: [:c | changes add: (Change fromCommand: c)]
  ]
  "applique les commandes dans l'ordre (cible : Changes target) ; s'arrête à la première qui
   échoue (DeployError, avec ce qui a été fait) ; renvoie le journal"
  applyCommands [
    | log failure |
    log := OrderedCollection new.
    failure := nil.
    changes do: [:c |
      failure isNil ifTrue: [
        [c applyCommand. log add: c label] on: Error do: [:e | failure := c label , ' : ' , e messageText]]].
    failure isNil ifFalse: [
      ^DeployError signal: 'échec à ' , failure , ' (' , log size printString , ' commande(s) appliquée(s) avant)'].
    ^log
  ]
]

Change class extend [
  "changement relu d'une commande #(sélecteur arguments…)"
  fromCommand: cmd [
    | sel ch owner src parsed |
    sel := cmd at: 1.
    sel == #defineClass:superclass:instVarNames:classVars: ifTrue: [
      ch := self kind: #defineClass class: (cmd at: 2) side: false selector: nil old: nil
        new: (Change definitionText: (cmd at: 2) superclass: (cmd at: 3) instVarNames: (cmd at: 4) classVars: (cmd at: 5))].
    sel == #compile:in: ifTrue: [
      owner := cmd at: 3. src := cmd at: 2.
      parsed := ModelEnvironment primParseMethod: src.
      ch := self kind: #compile class: (Changes baseName: owner) side: (Changes isClassSide: owner)
        selector: ((parsed size = 2) ifTrue: [parsed at: 1] ifFalse: [#'?']) old: nil new: src].
    sel == #removeSelector:from: ifTrue: [
      owner := cmd at: 3.
      ch := self kind: #removeMethod class: (Changes baseName: owner) side: (Changes isClassSide: owner)
        selector: (cmd at: 2) old: nil new: nil].
    sel == #removeClass: ifTrue: [
      ch := self kind: #removeClass class: (cmd at: 2) side: false selector: nil old: nil new: nil].
    sel == #classify:under: ifTrue: [
      ch := self kind: #classify class: (cmd at: 2) side: false selector: nil old: nil new: (cmd at: 3)].
    sel == #addCategory: ifTrue: [
      ch := (self kind: #category class: nil side: false selector: nil old: nil new: '+ catégorie ' , (cmd at: 2))
        categoryName: (cmd at: 2); yourself].
    sel == #removeCategory: ifTrue: [
      ch := (self kind: #category class: nil side: false selector: nil old: nil new: '- catégorie ' , (cmd at: 2))
        categoryName: (cmd at: 2); yourself].
    sel == #renameCategory:to: ifTrue: [
      ch := (self kind: #category class: nil side: false selector: nil old: nil new: '~ catégorie ' , (cmd at: 2) , ' → ' , (cmd at: 3))
        categoryName: (cmd at: 3); yourself].
    sel == #linkModule:named:domain: ifTrue: [
      ch := self kind: #module class: nil side: false selector: nil old: nil new: '+ module ' , (cmd at: 3)].
    sel == #unlinkModules: ifTrue: [
      ch := self kind: #module class: nil side: false selector: nil old: nil
        new: ((cmd at: 2) inject: '- modules' into: [:acc :n | acc , ' ' , n])].
    ch isNil ifTrue: [^DeployError signal: 'commande inconnue : ' , sel].
    ^ch commandArray: cmd; yourself
  ]
  definitionText: aName superclass: superName instVarNames: ivars classVars: cvars [
    | s |
    s := WriteStream on: (String new: 128).
    s nextPutAll: superName; nextPutAll: ' subclass: '; nextPutAll: aName; nextPutAll: ' ['; nl.
    ivars isEmpty ifFalse: [
      s nextPutAll: '  |'.
      ivars do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    cvars do: [:a | s nextPutAll: '  '; nextPutAll: a key; nextPutAll: ' := '; nextPutAll: (a value ifNil: ['nil']); nextPutAll: '.'; nl].
    s nextPut: $]; nl.
    ^s contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior CategoryError Change ChangeList Character ClassRegistry Compiler DeployError Deployer
  Domain DomainSpec Error LiveEnvironment ModelEnvironment Object OrderedCollection Smalltalk StSourceItems
  String Unit WriteStream"
