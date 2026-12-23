"Noyau : réflexion (sélecteurs, variables d'instance, source des méthodes), compilation et
 évaluation depuis Smalltalk (Compiler), redirection du Transcript. Base des outils graphiques."

Error subclass: CompileError [
  | line |
  line [ ^line ]
  line: n [ line := n ]
  description [ ^'compile error' ]
  messageText [ ^'line ', line printString, ': ', super messageText ]
]

"nom libre absent de la vue d'un vat, ou liaison partagée affectée (vats légers, étape 4)"
CompileError subclass: LinkError [ description [ ^'link error' ] ]
"nom inconnu refusé hors d'un domaine interactif (Behavior>>compile:, étape 7 du plan « sans globales »)"
CompileError subclass: UndeclaredNameError [ description [ ^'undeclared variable' ] ]

"instVarAt:, instVarAt:put:, instSize, allInstVarNames : voir 81-objectmirror.st"

"Une classe : [super][méthodes][format][champs fixes][nom][classe désignée][ivars][cvars][nb méthodes] ;
 la table des méthodes est un Array de paires (sélecteur méthode), nil = case libre."
"index des sous-classes directes (superclasse -> sous-classes) des classes du système vu par le
 domaine (Smalltalk primAllClasses) ; refait quand la structure des classes a changé (Smalltalk
 classGeneration : classe créée, retirée, superclasse changée, globale de classe posée), gardé pour
 l'hôte seulement : un vat léger (qui ne voit que ses classes) recalcule à chaque appel, sans rien
 garder (pas de DomainLocal : 82-reflect.st est aussi dans le noyau réduit des sessions de
 conteneur, WorldSession class >> sandboxFiles, qui n'a pas 82-domainlocal.st). Avant, chaque Behavior>>subclasses balayait
 toutes les classes (≈ 3,3 millions d'instructions, dont la primitive) : l'optimiseur le payait à
 chaque version (OptProof : self d'une classe sans sous-classe)."
Object subclass: SubclassIndex [
  Cache := nil.
  SubclassIndex class >> sharedVariables [ ^#(#Cache) ]
  "{génération. classes. superclasses} du domaine (deux tableaux parallèles : un dictionnaire coûtait
   plus cher à remplir que les balayages qu'il évitait)"
  SubclassIndex class >> current [
    | g e cs ss |
    g := Processor activeProcess vat isNil ifTrue: [Smalltalk classGeneration] ifFalse: [nil].
    e := Cache.
    (g notNil and: [e notNil and: [(e at: 1) = g]]) ifTrue: [^e].
    cs := Smalltalk primAllClasses.
    ss := Array new: cs size.
    1 to: cs size do: [:i | ss at: i put: (cs at: i) superclass].
    e := {g. cs. ss}.
    g isNil ifFalse: [Cache := e].
    ^e
  ]
  "sous-classes directes de aClass (tableau neuf, non trié)"
  SubclassIndex class >> subclassesOf: aClass [
    | e cs ss r |
    e := self current.
    cs := e at: 2. ss := e at: 3.
    r := OrderedCollection new.
    1 to: ss size do: [:i | (ss at: i) == aClass ifTrue: [r add: (cs at: i)]].
    ^r asArray
  ]
]

Behavior extend [
  methodTable [ ^self instVarAt: 2 ]
  selectorsAndMethodsDo: aBlock [
    | t |
    t := self methodTable.
    t isNil ifFalse: [
      1 to: t size by: 2 do: [:i |
        (t at: i) isNil ifFalse: [aBlock value: (t at: i) value: (t at: i + 1)]]]
  ]
  "sélecteurs définis par la classe elle-même, triés"
  selectors [
    | r |
    r := OrderedCollection new.
    self selectorsAndMethodsDo: [:s :m | r add: s].
    ^r asArray sort; yourself
  ]
  "par la recherche hachée (ownMethodAt:, prim 184) ; avant : parcours de toute la table"
  includesSelector: aSymbol [ ^(self ownMethodAt: aSymbol) notNil ]
  compiledMethodAt: aSymbol ifAbsent: aBlock [
    | m |
    m := self ownMethodAt: aSymbol.
    ^m isNil ifTrue: [aBlock value] ifFalse: [m]
  ]
  "parcours de la table (repli de la prim 184)"
  scanMethodAt: aSymbol [
    self selectorsAndMethodsDo: [:s :m | s == aSymbol ifTrue: [^m]].
    ^nil
  ]
  compiledMethodAt: aSymbol [
    ^self compiledMethodAt: aSymbol ifAbsent: [self error: 'no method ', aSymbol]
  ]
  "Point >> #x : la méthode compilée de ce sélecteur dans cette classe"
  >> aSymbol [ ^self compiledMethodAt: aSymbol ]
  sourceCodeAt: aSymbol [ ^(self compiledMethodAt: aSymbol) sourceString ]
  "méthode aSymbol définie par la classe elle-même, nil sinon (recherche hachée, prim 184)"
  ownMethodAt: aSymbol [ <primitive: #behaviorOwnMethodAt> ^self scanMethodAt: aSymbol ]
  primRemoveSelector: aSymbol [ ^self primRemoveSelector: aSymbol mirror: StructureMirror system ]
  primRemoveSelector: aSymbol mirror: aMirror [
    <primitive: #behaviorRemoveSelectorMirror>
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    ^false
  ]
  removeSelector: aSymbol [
    (self primRemoveSelector: aSymbol) ifFalse: [^self error: 'no method ', aSymbol].
    ^aSymbol
  ]
  "compile et installe ; rend la CompiledMethod ou #(ligne message) (prim 143 ; compilateur
   Smalltalk : repli)"
  "une classe d'un module lié (82-units.st) se compile dans la vue et la table de symboles du module"
  primCompile: aString [ ^self primCompile: aString module: self linkedModule ]
  primCompile: aString module: aModuleOrNil [
    aModuleOrNil isNil ifFalse: [^aModuleOrNil primCompile: aString in: self].
    ^self primCompile: aString mirror: StructureMirror system
  ]
  primCompile: aString mirror: aMirror [
    <primitive: #behaviorCompileMirror>
    | r |
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    (Compiler useSmalltalkFor: aString) ifFalse: [^self error: 'cannot compile'].
    r := StCompiler compile: aString in: self install: false.
    r isCompileError ifTrue: [^{r line. r messageText}].
    "installée sous ce miroir, comme la primitive (une primitive d'autorité demande la racine)"
    ^[self primInstall: r selector: r selector mirror: aMirror. r] on: InvalidMethod do: [:e |
      {1. (e messageText startsWith: 'invalid method: ') ifTrue: [e messageText copyFrom: 17 to: e messageText size] ifFalse: [e messageText]}]
  ]
  "idem, contre la vue (Array d'Associations) et la table de symboles d'un vat : méthode d'une classe
   d'un module instancié dans ce vat (vats légers, étape 6) ; pas de <primitive:>"
  primCompile: aString view: aView symbols: aVatSymbols mirror: aMirror [
    <primitive: #behaviorCompileMirror>
    | r |
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    (aString isString and: [(Compiler isView: aView) and: [aVatSymbols class == VatSymbols]])
      ifFalse: [^self error: 'primCompile:view:symbols:mirror: needs a String, an Array of Associations and a VatSymbols'].
    (Compiler useSmalltalkFor: aString) ifFalse: [^self error: 'cannot compile'].
    r := StCompiler compile: aString in: self view: aView symbols: aVatSymbols.
    ^r isCompileError ifTrue: [{r line. r messageText}] ifFalse: [r]
  ]
  "idem, avec la portée d'un composant (classes par composition, 83-composite.st) : #(champs refs
   sélecteur sansSuper), voir StCompiler class>>compile:in:scope:"
  primCompile: aString scope: aScope mirror: aMirror [
    <primitive: #behaviorCompileMirror>
    | r |
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    (aString isString and: [Compiler isScope: aScope for: self])
      ifFalse: [^self error: 'primCompile:scope:mirror: needs a String and a component scope'].
    (Compiler useSmalltalkFor: aString) ifFalse: [^self error: 'cannot compile'].
    r := StCompiler compile: aString in: self scope: aScope.
    ^r isCompileError ifTrue: [{r line. r messageText}] ifFalse: [r]
  ]
  "sous-classe sans globale (classe d'un module instancié dans un vat : seule la vue du vat la nomme ;
   prim 314)"
  primPrivateSubclass: aName mirror: aMirror [
    <primitive: #behaviorPrivateSubclassMirror>
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    ^self error: 'cannot create a private subclass of ' , self name
  ]
  "compile et installe une méthode (`sel args [ corps ]`) ; renvoie la CompiledMethod ou signale CompileError"
  compile: aString [
    | r |
    r := self primCompile: aString.
    (r isKindOf: CompiledMethod) ifTrue: [^r].
    ^CompileError new line: (r at: 1); signal: (r at: 2)
  ]
  compile: aString ifFail: aBlock [
    | r |
    r := self primCompile: aString.
    (r isKindOf: CompiledMethod) ifTrue: [^r].
    ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: (CompileError new line: (r at: 1); messageText: (r at: 2); yourself)]
  ]
  "variables d'instance ajoutées par la classe elle-même"
  instVarNames [
    | all n |
    all := self allInstVarNames.
    n := self superclass isNil ifTrue: [0] ifFalse: [self superclass allInstVarNames size].
    ^all copyFrom: n + 1 to: all size
  ]
  classVarNames [
    | a |
    a := self instVarAt: 8.
    ^a isNil ifTrue: [#()] ifFalse: [a collect: [:assoc | assoc key asString]]
  ]
  isMeta [ ^false ]
  "sous-classes directes (balayage des globales ; seul le résultat est trié : trier toutes les
   classes à chaque appel coûtait ≈ 450 log 450 comparaisons de noms)"
  subclasses [
    | r |
    r := SubclassIndex subclassesOf: self.
    ^r sort: [:a :b | a name <= b name]; yourself
  ]
  allSubclasses [
    | r |
    r := OrderedCollection new.
    self subclasses do: [:c | r add: c. r addAll: c allSubclasses].
    ^r
  ]
  "les implémentations de aSymbol dans cette classe ou ses superclasses"
  whichClassIncludesSelector: aSymbol [
    | c |
    c := self.
    [c isNil] whileFalse: [
      (c includesSelector: aSymbol) ifTrue: [^c].
      c := c superclass].
    ^nil
  ]
  instanceClass [ ^self ]
  classSide [ ^self class ]
]

Metaclass extend [
  isMeta [ ^true ]
  instanceClass [ ^self soleInstance ]
  classSide [ ^self ]
  allInstVarNames [ ^#() ]
  instVarNames [ ^#() ]
  classVarNames [ ^#() ]
  subclasses [ ^(self soleInstance subclasses collect: [:c | c class]) ]
]

CompiledMethod extend [
  numArgs [ ^numArgs ]
  numTemps [ ^numTemps ]
  literals [ ^literals ]
  selector [ ^selector ]
  methodClass [ ^methodClass ]
  "texte de la méthode tel qu'il a été chargé (nil pour les méthodes sans source : primitives d'amorçage, blocs)"
  source [ ^source ]
  sourceString [
    source isNil ifFalse: [^source].
    ^selector isNil ifTrue: ['"no source"'] ifFalse: [selector, ' [ "no source" ]']
  ]
  "les littéraux, y compris ceux des blocs imbriqués"
  allLiteralsDo: aBlock [
    literals isNil ifFalse: [
      literals do: [:l |
        aBlock value: l.
        (l isKindOf: CompiledMethod) ifTrue: [l allLiteralsDo: aBlock]]]
  ]
  "la méthode envoie-t-elle aSymbol ? (approximation par les littéraux)"
  sendsSelector: aSymbol [
    self allLiteralsDo: [:l | l == aSymbol ifTrue: [^true]].
    ^false
  ]
  valueWithReceiver: anObject [
    <primitive: #compiledMethodValueWithReceiver>
    (self primVerifyIn: self methodClass) ifNotNil: [:why | ^InvalidMethod new signal: 'invalid method: ' , why].
    ^self error: 'cannot run this method with this receiver'
  ]
  "exécute la méthode sur anObject avec les éléments de anArray pour arguments, sans la chercher
   (mandataires de méthodes, MethodProxy)"
  valueWithReceiver: anObject arguments: anArray [
    <primitive: #compiledMethodValueWithReceiver>
    (anArray class == Array and: [anArray size = numArgs])
      ifFalse: [^self error: 'valueWithReceiver:arguments: needs an Array of ' , numArgs printString , ' arguments'].
    (self primVerifyIn: self methodClass) ifNotNil: [:why | ^InvalidMethod new signal: 'invalid method: ' , why].
    ^self error: 'cannot run this method with this receiver'
  ]
  "nil si la méthode est correcte pour des receveurs de aClass (elle est alors gelée), sinon la
   raison du refus (vérificateur du runtime, 22-verify.lisp)"
  primVerifyIn: aClass [ <primitive: #compiledMethodVerifyIn> ^'not a method' ]
  printOn: aStream [
    aStream nextPutAll: (methodClass isNil ifTrue: ['?'] ifFalse: [methodClass name]); nextPutAll: '>>'.
    aStream nextPutAll: (selector isNil ifTrue: ['?'] ifFalse: [selector])
  ]
]

SystemDictionary extend [
  "toutes les classes globales (sans les métaclasses), triées par nom"
  primAllClasses [ <primitive: #systemDictionaryAllClasses> ^#() ]
  allClasses [ ^self primAllClasses sort: [:a :b | a name <= b name]; yourself ]
  "méthodes (de classe ou d'instance) qui définissent aSymbol"
  implementorsOf: aSymbol [
    | r |
    r := OrderedCollection new.
    self allClasses do: [:c |
      (c includesSelector: aSymbol) ifTrue: [r add: (c compiledMethodAt: aSymbol)].
      (c class includesSelector: aSymbol) ifTrue: [r add: (c class compiledMethodAt: aSymbol)]].
    ^r
  ]
  "méthodes qui envoient aSymbol"
  sendersOf: aSymbol [
    | r |
    r := OrderedCollection new.
    self allClasses do: [:c |
      c selectorsAndMethodsDo: [:s :m | (m sendsSelector: aSymbol) ifTrue: [r add: m]].
      c class selectorsAndMethodsDo: [:s :m | (m sendsSelector: aSymbol) ifTrue: [r add: m]]].
    ^r
  ]
]

Object subclass: Compiler [
  "do-it compilé dans la classe de anObject : CompiledMethod ou #(ligne message) (prim 140 ;
   compilateur Smalltalk : repli)"
  Compiler class >> primCompile: aString for: anObject [
    <primitive: #compilerCompileFor>
    | r |
    (self useSmalltalkFor: aString) ifFalse: [^self error: 'cannot compile'].
    r := StCompiler compileDoIt: aString in: anObject class.
    ^r isCompileError ifTrue: [{r line. r messageText}] ifFalse: [r]
  ]
  "compile des instructions (`| t | a. b`) comme méthode de la classe de anObject (accès à ses
   variables d'instance) ; renvoie la CompiledMethod ou signale CompileError"
  Compiler class >> compile: aString for: anObject [
    | r |
    r := self primCompile: aString for: anObject.
    (r isKindOf: CompiledMethod) ifTrue: [^r].
    ^CompileError new line: (r at: 1); signal: (r at: 2)
  ]
  Compiler class >> evaluate: aString for: anObject [
    | m |
    m := self compile: aString for: anObject.
    ^self interactive: true during: [m valueWithReceiver: anObject]
  ]
  "domaine interactif (étape 7) : un do-it (REPL, Workspace, shell, Eval) et ce qu'il fait ; un nom
   inconnu y devient une globale (nil) comme avant. Ailleurs (processus d'une application, d'un vat :
   clé #interactive à false), Behavior>>compile: le refuse. Par défaut : interactif"
  Compiler class >> isInteractive [ ^Processor activeProcess environment at: #interactive ifAbsent: [true] ]
  Compiler class >> interactive: aBoolean during: aBlock [
    | env had old |
    env := Processor activeProcess environment.
    had := env includesKey: #interactive.
    old := env at: #interactive ifAbsent: [nil].
    env at: #interactive put: aBoolean.
    ^aBlock ensure: [had ifTrue: [env at: #interactive put: old] ifFalse: [env removeKey: #interactive ifAbsent: [nil]]]
  ]
  "refus d'un nom inconnu hors d'un domaine interactif : nil, ou #(ligne message)"
  Compiler class >> undeclaredNameIn: aString for: aClass [
    self isInteractive ifTrue: [^nil].
    ^StCompiler undeclaredNameIn: aString for: aClass
  ]
  "do-it dont les noms libres se résolvent dans aView (Array d'Associations à clé Symbol : la vue d'un
   vat léger) au lieu des globales : un nom absent est une erreur de link, une liaison partagée
   (l'Association même de la globale) ne s'affecte pas ; CompiledMethod ou #(ligne message)"
  Compiler class >> primCompile: aString for: anObject view: aView [
    <primitive: #compilerCompileFor>
    | r |
    (aString isString and: [self isView: aView]) ifFalse: [^self error: 'primCompile:for:view: needs a String and an Array of Associations'].
    (self useSmalltalkFor: aString) ifFalse: [^self error: 'cannot compile'].
    r := StCompiler compileDoIt: aString in: anObject class view: aView.
    ^r isCompileError ifTrue: [{r line. r messageText}] ifFalse: [r]
  ]
  "idem, sélecteurs et littéraux symboles pris dans la table de symboles du vat (VatSymbols) : un
   sélecteur qu'il n'a pas reçu y devient un symbole privé (le message ne trouvera aucune méthode du
   système)"
  Compiler class >> primCompile: aString for: anObject view: aView symbols: aVatSymbols [
    <primitive: #compilerCompileFor>
    | r |
    (aString isString and: [(self isView: aView) and: [aVatSymbols class == VatSymbols]])
      ifFalse: [^self error: 'primCompile:for:view:symbols: needs a String, an Array of Associations and a VatSymbols'].
    (Processor activeProcess vat isNil
      ifTrue: [self useSmalltalkFor: aString]
      ifFalse: [self usesSmalltalk and: [aVatSymbols isSubsetOf: Processor activeProcess vat symbols]])
        ifFalse: [^self error: 'cannot compile'].
    r := StCompiler compileDoIt: aString in: anObject class view: aView symbols: aVatSymbols.
    ^r isCompileError ifTrue: [{r line. r messageText}] ifFalse: [r]
  ]
  Compiler class >> compile: aString for: anObject view: aView symbols: aVatSymbols [
    ^self check: (self primCompile: aString for: anObject view: aView symbols: aVatSymbols)
  ]
  Compiler class >> check: r [
    (r isKindOf: CompiledMethod) ifTrue: [^r].
    ^((r at: 2) startsWith: 'link error: ')
      ifTrue: [LinkError new line: (r at: 1); signal: (r at: 2)]
      ifFalse: [CompileError new line: (r at: 1); signal: (r at: 2)]
  ]
  "portée de composant valide pour aClass (mêmes règles que scope-ok? de la prim 143) : Array
   #(champs refs sélecteur sansSuper) ; champs nil ou Array de la taille des variables d'instance
   (nil ou chaîne à chaque rang) ; refs nil ou Array plat nom/suffixe (nom : chaîne non vide,
   suffixe : nil ou chaîne) ; sélecteur nil ou Symbol ; sansSuper booléen ou nil"
  Compiler class >> isScope: aScope for: aClass [
    | f r |
    (aScope class == Array and: [aScope size = 4]) ifFalse: [^false].
    f := aScope at: 1.
    f isNil ifFalse: [
      aClass class == Metaclass ifTrue: [^false].
      (f class == Array and: [f size = (aClass instVarAt: 7) size]) ifFalse: [^false].
      (f allSatisfy: [:n | n isNil or: [n isString]]) ifFalse: [^false]].
    r := aScope at: 2.
    r isNil ifFalse: [
      (r class == Array and: [r size even]) ifFalse: [^false].
      1 to: r size by: 2 do: [:i |
        (((r at: i) isString and: [(r at: i) notEmpty]) and: [(r at: i + 1) isNil or: [(r at: i + 1) isString]]) ifFalse: [^false]]].
    ((aScope at: 3) isNil or: [(aScope at: 3) class == Symbol]) ifFalse: [^false].
    ^(aScope at: 4) isNil or: [(aScope at: 4) == true or: [(aScope at: 4) == false]]
  ]
  Compiler class >> isView: aView [
    aView class == Array ifFalse: [^false].
    ^aView allSatisfy: [:a | a class == Association and: [a key class == Symbol]]
  ]
  "CompiledMethod, ou signale LinkError (nom absent de la vue, liaison partagée affectée) ou
   CompileError"
  Compiler class >> compile: aString for: anObject view: aView [
    ^self check: (self primCompile: aString for: anObject view: aView)
  ]
  Compiler class >> evaluate: aString [ ^self evaluate: aString for: nil ]
]

TextCollector extend [
  "la sortie va dans aStream (un WriteStream, ou tout objet qui comprend nextPutAll:) pendant aBlock"
  redirectTo: aStream during: aBlock [
    | env old |
    env := Processor activeProcess environment.
    old := env at: #transcript ifAbsent: [nil].
    env at: #transcript put: aStream.
    ^aBlock ensure: [env at: #transcript put: old]
  ]
  "capture la sortie de aBlock et la renvoie. Un processus créé pendant la capture en hérite : il
   y écrit tant qu'elle est ouverte (son créateur l'attend dedans), puis, une fois close, là où
   l'on écrivait avant elle (personne ne la lit plus : Workspace, [ … ] fork)"
  capture: aBlock [
    | c |
    c := TranscriptCapture outer: self redirect.
    [self redirectTo: c during: aBlock] ensure: [c close].
    ^c contents
  ]
  isRedirected [ ^self redirect notNil ]
]

"flux d'une capture du Transcript (TextCollector>>capture:) : la sortie va dans le tampon tant que
 la capture est ouverte, ensuite dans la sortie d'avant elle (outer : un flux, ou nil pour le
 terminal), pour les processus créés pendant la capture qui écrivent encore"
Object subclass: TranscriptCapture [
  | buffer outer open |
  TranscriptCapture class >> outer: aStream [ ^self new setOuter: aStream ]
  setOuter: aStream [ buffer := WriteStream on: (String new: 64). outer := aStream. open := true ]
  contents [ ^buffer contents ]
  close [ open := false ]
  isOpen [ ^open ]
  nextPutAll: aString [
    open ifTrue: [^buffer nextPutAll: aString].
    outer isNil ifTrue: [^Transcript primPutString: aString].
    ^outer nextPutAll: aString
  ]
  nextPut: aCharacter [ ^self nextPutAll: (String with: aCharacter) ]
]

Compiler class extend [
  "(ici plutôt que dans 84-stloader.st : le chargeur se charge sans cette classe, noyau réduit des
   conteneurs, OutlineSandbox kernelFiles)
   vrai si le compilateur Smalltalk sert ici (prim 241 en lecture) : faux avant la fin de l'amorçage
   et dans un monde scellé, où la primitive est refusée (aucune compilation : le repli n'appelle
   pas ce compilateur) ; à remplacer par une question sur le scellé à l'étape 10 de l'épique #299"
  usesSmalltalk [ ^self primUseSmalltalk: nil ]
  primUseSmalltalk: aNil [ <primitive: #compilerUseSmalltalk> ^false ]
  "repli Smalltalk d'une primitive de compilation : seulement avec ce compilateur, et pour un
   source que la primitive aurait accepté (limite des sources d'un monde)"
  compileGrantedHere [ ^StructureMirror mirror: StructureMirror system allows: nil ]
  useSmalltalkFor: aString [
    | l |
    "dans un processus d'un vat léger, aucun repli (comme les primitives refusées), sauf pour le code
     de l'hôte sous un grant: qui permet #compile (la question allows: au miroir racine, prim 306, est
     du genre #compile : refusée sinon) ; la compilation contre sa vue a sa propre règle
     (Compiler class>>primCompile:for:view:symbols:)"
    Processor activeProcess vat isNil ifFalse: [self compileGrantedHere ifFalse: [^false]].
    self usesSmalltalk ifFalse: [^false]. l := self primSourceLimit. ^l = 0 or: [aString size <= l]
  ]
  primSourceLimit [ <primitive: #compilerSourceLimit> ^0 ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior CompiledMethod Error InvalidMethod Metaclass Object OrderedCollection
  Processor Smalltalk StCompiler String StructureMirror Symbol SystemDictionary TextCollector Transcript
  VatSymbols WriteStream"
