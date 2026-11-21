"Miroirs (étape 1 du plan miroirs / modèle statique). Les outils ne parlent pas directement aux
 classes : ils passent par un environnement (Environment) qui donne des miroirs de classes
 (ClassMirror) et de méthodes (MethodMirror). Le protocole est commun ; ce fichier en donne
 l'implémentation sur le système vivant (LiveEnvironment, LiveClassMirror, LiveMethodMirror :
 toute modification est immédiate). Un environnement de modèle (étape 2) donnera les mêmes miroirs
 sur une description de classes, sans toucher au système qui tourne.
 Un miroir s'affiche comme ce qu'il reflète (Foo, Foo class, Foo>>bar) ; deux miroirs du même objet
 dans le même environnement sont égaux."

"--- protocole"
Object subclass: Environment [
  | journal |
  "modifications faites dans l'environnement (CodeChanges, 83-changes.st) ; le système vivant a
   celui de la session"
  journal [ ^journal ifNil: [journal := CodeChanges new] ]
  "nom affiché par les outils"
  name [ ^self subclassResponsibility ]
  "vrai si les modifications s'appliquent au système qui tourne"
  isLive [ ^self subclassResponsibility ]
  "vrai si l'environnement décrit tout un système : une classe ou une méthode absente a été
   supprimée (comparaison, ChangeList) ; faux pour un modèle partiel (fichiers)"
  isComplete [ ^true ]
  "miroirs de toutes les classes (côté instance), triés par nom"
  classes [ ^self subclassResponsibility ]
  "miroir de la classe nommée aString, nil si elle n'existe pas"
  classNamed: aString [ ^self subclassResponsibility ]
  "miroirs des méthodes qui définissent / envoient aSymbol"
  implementorsOf: aSymbol [ ^self subclassResponsibility ]
  sendersOf: aSymbol [ ^self subclassResponsibility ]
  printOn: aStream [ aStream nextPutAll: 'Environment('; nextPutAll: self name; nextPutAll: ')' ]

  "--- catégories (82-categories.st)"
  "organisateur des classes (SystemOrganizer) ; par défaut refait d'après la catégorie de chaque
   miroir (rien ne peut être changé : classify:under: & co refusés)"
  organization [
    | o |
    o := SystemOrganizer new environment: self; yourself.
    self classes do: [:c | c category ifNotNil: [:n | o classify: c name under: n]].
    ^o
  ]
  "catégories (ClassCategory) triées par nom"
  categories [ ^self organization categories ]
  categoryNamed: aString [ ^self organization categoryNamed: aString ]
  "miroirs des classes d'une catégorie (objet ou nom)"
  classesInCategory: aCategoryOrName [
    ^((self organization classNamesIn: aCategoryOrName) collect: [:n | self classNamed: n]) select: [:m | m notNil]
  ]
  "miroirs des classes qui ne sont dans aucune catégorie"
  uncategorizedClasses [
    | o |
    o := self organization.
    ^self classes select: [:c | (o categoryOfClassNamed: c name) isNil]
  ]
  canOrganize [ ^false ]
  noOrganization [ ^CategoryError signal: 'les catégories de ' , self name , ' ne se modifient pas' ]
  "range la classe nommée aName dans la catégorie (créée si besoin)"
  classify: aName under: aCategoryName [ ^self noOrganization ]
  addCategory: aName [ ^self noOrganization ]
  "retire une catégorie vide"
  removeCategory: aName [ ^self noOrganization ]
  renameCategory: oldName to: newName [ ^self noOrganization ]
]

Object subclass: ClassMirror [
  "nouvelle instance (sans initialisation) : seulement pour le système vivant"
  instantiate [ ^MirrorError signal: 'no instances of ' , self name , ' in ' , self environment name ]
  instantiate: n [ ^self instantiate ]
  | environment |
  environment [ ^environment ]
  isClassMirror [ ^true ]
  isLive [ ^environment isLive ]
  "Foo, ou Foo class pour le côté classe"
  name [ ^self subclassResponsibility ]
  isMeta [ ^self subclassResponsibility ]
  "miroir du côté instance / du côté classe"
  instanceSide [ ^self subclassResponsibility ]
  classSide [ ^self subclassResponsibility ]
  "miroir de la superclasse, nil pour une racine"
  superclass [ ^self subclassResponsibility ]
  "miroirs des sous-classes directes, triés par nom"
  subclasses [ ^self subclassResponsibility ]
  "noms (String) des variables d'instance propres, de toutes (héritées comprises), des variables de classe"
  instVarNames [ ^self subclassResponsibility ]
  allInstVarNames [ ^self subclassResponsibility ]
  classVarNames [ ^self subclassResponsibility ]
  "sélecteurs définis par la classe elle-même, triés"
  selectors [ ^self subclassResponsibility ]
  includesSelector: aSymbol [ ^self selectors includes: aSymbol ]
  "miroir de la méthode aSymbol, nil si la classe ne la définit pas"
  methodAt: aSymbol [ ^self subclassResponsibility ]
  sourceAt: aSymbol [ | m | m := self methodAt: aSymbol. ^m isNil ifTrue: [nil] ifFalse: [m source] ]
  "Dictionary sélecteur -> source (nil : méthode sans source), en un seul passage"
  methodSources [ | d | d := Dictionary new. self methodSourcesDo: [:s :src | d at: s put: src]. ^d ]
  "aBlock value: sélecteur value: source (nil : sans source) pour chaque méthode de la classe"
  methodSourcesDo: aBlock [ ^self subclassResponsibility ]
  "source de la méthode aSymbol (nil : sans source), ou la valeur de aBlock si elle n'existe pas"
  sourceOf: aSymbol ifAbsent: aBlock [ ^self subclassResponsibility ]
  "compile la méthode (`sel args [ corps ]`) dans la classe ; renvoie son miroir, ou la valeur de
   failBlock (reçoit la CompileError) si le texte est incorrect"
  compile: aString ifFail: failBlock [ ^self subclassResponsibility ]
  removeSelector: aSymbol [ ^self subclassResponsibility ]
  "nom de la catégorie de la classe (côté classe : celle de sa classe), nil si elle n'est pas rangée"
  category [ ^nil ]
  "la catégorie (ClassCategory), nil si elle n'est pas rangée"
  classCategory [ ^environment organization categoryOf: self instanceSide name ]
  "range la classe dans la catégorie aString (créée si besoin)"
  category: aString [ ^environment classify: self instanceSide name under: aString ]
  "texte complet de la classe en syntaxe GNU"
  fileOutString [ ^self subclassResponsibility ]
  "écrit la classe dans Nom.st (répertoire courant du processus) ; renvoie le chemin"
  fileOut [ ^self subclassResponsibility ]
  printOn: aStream [ aStream nextPutAll: self name ]
]

Object subclass: MethodMirror [
  | environment |
  environment [ ^environment ]
  isMethodMirror [ ^true ]
  asMethodMirror [ ^self ]
  selector [ ^self subclassResponsibility ]
  "miroir de la classe (ou du côté classe) qui définit la méthode"
  methodClass [ ^self subclassResponsibility ]
  "texte source (sourceString : texte de remplacement si la méthode n'en a pas)"
  source [ ^self subclassResponsibility ]
  sourceString [ ^self source ifNil: [self selector , ' [ "no source" ]'] ]
  numArgs [ ^self subclassResponsibility ]
  sendsSelector: aSymbol [ ^self subclassResponsibility ]
  "noms en majuscule inconnus relevés à la compilation (modèle) ; vide pour le système vivant"
  warnings [ ^#() ]
  printOn: aStream [ aStream print: self methodClass; nextPutAll: '>>'; nextPutAll: self selector ]
]

Object extend [
  isClassMirror [ ^false ]
  isMethodMirror [ ^false ]
]

"--- système vivant"
Environment subclass: LiveEnvironment [
  Default := nil.
  "l'environnement du système qui tourne (unique)"
  LiveEnvironment class >> default [ ^Default ifNil: [Default := self new] ]
  name [ ^'système vivant' ]
  isLive [ ^true ]
  journal [ ^CodeChanges live ]
  classes [ ^Smalltalk allClasses collect: [:c | self mirrorOn: c] ]
  classNamed: aString [
    | c |
    c := Smalltalk at: aString asString ifAbsent: [nil].
    ^(c notNil and: [c isKindOf: Behavior]) ifTrue: [self mirrorOn: c] ifFalse: [nil]
  ]
  implementorsOf: aSymbol [ ^(Smalltalk implementorsOf: aSymbol) collect: [:m | self mirrorOnMethod: m] ]
  "noms des globales qui ne sont pas des classes (Transcript, Smalltalk, commandes du shell…)"
  nonClassGlobalNames [
    ^(Smalltalk globalNames select: [:n | ((Smalltalk at: n) isKindOf: Behavior) not]) collect: [:n | n asString]
  ]
  sendersOf: aSymbol [ ^(Smalltalk sendersOf: aSymbol) collect: [:m | self mirrorOnMethod: m] ]
  "catégories : celles du système (SystemOrganization) ; chaque modification est journalisée"
  organization [ ^SystemOrganizer live ]
  classesInCategory: aCategoryOrName [ ^(SystemOrganizer live classesIn: aCategoryOrName) collect: [:c | self mirrorOn: c] ]
  uncategorizedClasses [ ^(Smalltalk allClasses select: [:c | c category isNil]) collect: [:c | self mirrorOn: c] ]
  canOrganize [ ^true ]
  classify: aName under: aCategoryName [
    | c |
    c := Smalltalk at: aName asString ifAbsent: [nil].
    (c isKindOf: Behavior) ifFalse: [^CategoryError signal: 'classe inconnue : ' , aName asString].
    ^c category: aCategoryName
  ]
  addCategory: aName [
    | org c |
    org := SystemOrganizer live.
    (org includesCategory: aName) ifTrue: [^org categoryNamed: aName].
    c := org addCategory: aName.
    ChangeLog logCategoryCommand: (Changes addCategoryCommand: c name) label: '+ catégorie ' , c name category: c name.
    ^c
  ]
  removeCategory: aName [
    | c |
    c := SystemOrganizer live removeCategory: aName.
    ChangeLog logCategoryCommand: (Changes removeCategoryCommand: c name) label: '- catégorie ' , c name category: c name.
    ^c
  ]
  renameCategory: oldName to: newName [
    | old c |
    old := oldName asString.
    c := SystemOrganizer live renameCategory: oldName to: newName.
    old = c name ifFalse: [
      ChangeLog logCategoryCommand: (Changes renameCategoryCommand: old to: c name)
        label: '~ catégorie ' , old , ' → ' , c name category: c name].
    ^c
  ]
  "miroirs d'une classe (ou métaclasse) et d'une CompiledMethod de ce système"
  mirrorOn: aBehavior [ ^LiveClassMirror on: aBehavior in: self ]
  mirrorOnMethod: aCompiledMethod [ ^LiveMethodMirror on: aCompiledMethod in: self ]
]

ClassMirror subclass: LiveClassMirror [
  | reflectee |
  LiveClassMirror class >> on: aBehavior in: anEnvironment [ ^self new setReflectee: aBehavior environment: anEnvironment ]
  setReflectee: aBehavior environment: anEnvironment [ reflectee := aBehavior. environment := anEnvironment ]
  "la classe reflétée (seulement pour le système vivant)"
  reflectee [ ^reflectee ]
  mirror: aBehavior [ ^aBehavior isNil ifTrue: [nil] ifFalse: [environment mirrorOn: aBehavior] ]
  name [ ^reflectee name asString ]
  isMeta [ ^reflectee isMeta ]
  instanceSide [ ^self mirror: reflectee instanceClass ]
  classSide [ ^self mirror: reflectee classSide ]
  superclass [ ^self mirror: reflectee superclass ]
  subclasses [ ^reflectee subclasses collect: [:c | self mirror: c] ]
  instVarNames [ ^reflectee instVarNames ]
  allInstVarNames [ ^reflectee allInstVarNames ]
  category [ ^reflectee instanceClass category ]
  "nouvelle instance (sans initialisation), par son miroir d'objet"
  instantiate [ ^ObjectMirror newInstanceOf: reflectee ]
  instantiate: n [ ^ObjectMirror newInstanceOf: reflectee size: n ]
  classVarNames [ ^reflectee classVarNames ]
  selectors [ ^reflectee selectors ]
  methodAt: aSymbol [
    | m |
    m := reflectee compiledMethodAt: aSymbol ifAbsent: [nil].
    ^m isNil ifTrue: [nil] ifFalse: [environment mirrorOnMethod: m]
  ]
  sourceAt: aSymbol [ ^reflectee sourceCodeAt: aSymbol ]
  methodSourcesDo: aBlock [ reflectee selectorsAndMethodsDo: [:s :m | aBlock value: s value: m source] ]
  sourceOf: aSymbol ifAbsent: aBlock [
    | m |
    m := reflectee ownMethodAt: aSymbol.
    ^m isNil ifTrue: [aBlock value] ifFalse: [m source]
  ]
  includesSelector: aSymbol [ ^(reflectee ownMethodAt: aSymbol) notNil ]
  compile: aString ifFail: failBlock [
    | m failed |
    failed := false.
    m := reflectee compile: aString ifFail: [:e | failed := true. failBlock numArgs = 0 ifTrue: [failBlock value] ifFalse: [failBlock value: e]].
    ^failed ifTrue: [m] ifFalse: [environment mirrorOnMethod: m]
  ]
  removeSelector: aSymbol [ ^reflectee removeSelector: aSymbol ]
  fileOutString [ ^reflectee fileOutString ]
  fileOut [ ^reflectee fileOut ]
  = other [ ^(other isKindOf: LiveClassMirror) and: [reflectee == other reflectee and: [environment == other environment]] ]
  hash [ ^reflectee identityHash ]
]

MethodMirror subclass: LiveMethodMirror [
  | reflectee |
  LiveMethodMirror class >> on: aCompiledMethod in: anEnvironment [ ^self new setReflectee: aCompiledMethod environment: anEnvironment ]
  setReflectee: aCompiledMethod environment: anEnvironment [ reflectee := aCompiledMethod. environment := anEnvironment ]
  reflectee [ ^reflectee ]
  selector [ ^reflectee selector ]
  methodClass [ ^reflectee methodClass isNil ifTrue: [nil] ifFalse: [environment mirrorOn: reflectee methodClass] ]
  source [ ^reflectee source ]
  sourceString [ ^reflectee sourceString ]
  numArgs [ ^reflectee numArgs ]
  sendsSelector: aSymbol [ ^reflectee sendsSelector: aSymbol ]
  = other [ ^(other isKindOf: LiveMethodMirror) and: [reflectee == other reflectee and: [environment == other environment]] ]
  hash [ ^reflectee identityHash ]
]

CompiledMethod extend [
  "miroir de la méthode dans le système vivant"
  asMethodMirror [ ^LiveEnvironment default mirrorOnMethod: self ]
]
