"Inventaire des liaisons et des primitives (plan « sans globales, primitives explicites », étape 0).

 Ce qu'un code nomme sans l'avoir reçu : chaque Association littérale d'une méthode (blocs compris)
 qui est une globale ou une variable de classe. Une globale est rangée par genre :
 - #constant : sa valeur est une classe, ou un objet immuable (nombre, symbole, caractère, booléen) ;
 - #service  : un objet qui donne de l'autorité ou un état commun à tout le système (Smalltalk,
               Processor, Transcript, et les classes qui en distribuent : StructureMirror, Capability,
               Fs…) — voir BindingInventory class>>serviceNames ;
 - #state    : le reste (globale écrite, cache, registre).
 Une variable de classe est #written si une méthode l'affecte (STORE_GLOBAL) hors de sa valeur
 initiale, #constant si sa valeur est immuable et que rien ne l'affecte, #state sinon.

 Les primitives : numéro -> méthodes qui le portent ; une méthode est « numérotée » quand elle écrit
 <primitive: N> (le nom viendra à l'étape 1).

   inv := BindingInventory kernel.       classes du noyau (catégories de SystemOrganizer kernelUnits)
   inv summary.                          Dictionary des comptes (voir summary)
   inv globalsOfKind: #service.          noms triés
   inv referencesTo: 'Smalltalk'.        méthodes qui la nomment

 Les comptes du noyau sont bornés par tests/sunit/inventory.st (cliquet : ils ne peuvent que baisser)."
Object subclass: BindingInventory [
  | classes globalRefs cvars cvarStores prims |
  "noms des globales de service : celles qui donnent de l'autorité ou un état commun"
  BindingInventory class >> serviceNames [
    ^#('Smalltalk' 'Processor' 'Transcript' 'StructureMirror' 'Capability' 'Fs' 'Platform' 'SystemOrganizer'
       'ClassHistoryStore' 'StCompiler' 'Compiler' 'Socket' 'Job' 'VmWorld' 'HeapWalker' 'Lisp')
  ]
  "les classes du noyau : celles qui sont rangées dans une catégorie d'un fichier du noyau, et celles
   qui ne sont rangées nulle part (créées par le runtime)"
  BindingInventory class >> kernelClasses [
    | cats |
    cats := (SystemOrganizer kernelUnits collect: [:p | p at: 2]) asSet.
    ^Smalltalk allClasses select: [:c | | k | k := c category. k isNil or: [cats includes: k]]
  ]
  BindingInventory class >> kernel [ ^self on: self kernelClasses ]
  BindingInventory class >> on: aCollection [ ^self new setClasses: aCollection ]
  setClasses: aCollection [
    classes := aCollection asArray.
    globalRefs := Dictionary new.
    cvars := OrderedCollection new.
    cvarStores := IdentitySet new.
    prims := Dictionary new.
    classes do: [:c | self scanClass: c]
  ]
  classes [ ^classes ]
  scanClass: aClass [
    | pool |
    pool := aClass instVarAt: 8.
    pool isNil ifFalse: [pool do: [:a | cvars add: aClass -> a]].
    aClass selectorsAndMethodsDo: [:s :m | self scanMethod: m].
    aClass class selectorsAndMethodsDo: [:s :m | self scanMethod: m]
  ]
  scanMethod: aMethod [
    | p |
    p := aMethod primitive.
    (p isInteger and: [p > 0]) ifTrue: [(prims at: p ifAbsentPut: [OrderedCollection new]) add: aMethod].
    self scanCode: aMethod in: aMethod
  ]
  "littéraux et affectations de aCode (méthode ou bloc), notés pour la méthode aMethod"
  scanCode: aCode in: aMethod [
    | lits |
    lits := aCode literals.
    lits isNil ifTrue: [^self].
    lits do: [:l |
      (l isKindOf: CompiledMethod)
        ifTrue: [self scanCode: l in: aMethod]
        ifFalse: [(self isGlobal: l) ifTrue: [(globalRefs at: l key asString ifAbsentPut: [IdentitySet new]) add: aMethod]]].
    self storedLiteralsOf: aCode do: [:l | (l isKindOf: Association) ifTrue: [cvarStores add: l]]
  ]
  "Association de la globale, et pas d'une variable de classe ni d'une vue"
  isGlobal: anObject [
    | k |
    (anObject isKindOf: Association) ifFalse: [^false].
    k := anObject key.
    k isString ifFalse: [^false].
    ^(StCompiler primGlobalAt: k asString create: false) == anObject
  ]
  "littéraux affectés par STORE_GLOBAL dans le code (décodage des bytecodes, 20-bytecode.lisp)"
  storedLiteralsOf: aCode do: aBlock [
    | bytes i op lits |
    bytes := aCode instVarAt: 5.
    lits := aCode literals.
    (bytes isNil or: [lits isNil]) ifTrue: [^self].
    i := 1.
    [i <= bytes size] whileTrue: [
      op := bytes at: i.
      (op = 11 and: [i < bytes size]) ifTrue: [| k | k := (bytes at: i + 1) + 1. k <= lits size ifTrue: [aBlock value: (lits at: k)]].
      i := i + (self class sizeOfOpcode: op)]
  ]
  "taille d'une instruction (opcode compris) : genres d'opérandes de 20-bytecode.lisp"
  BindingInventory class >> sizeOfOpcode: op [
    | kinds k |
    kinds := #(0 0 0 0 1 1 1 1 2 1 1 1 2 0 0 2 2 0 0 0 3 3 3 1 0 0 2 0 2).
    k := op + 1 <= kinds size ifTrue: [kinds at: op + 1] ifFalse: [0].
    ^#(1 2 3 3) at: k + 1
  ]
  isImmutableValue: v [
    ^v isNil not and: [(v isKindOf: Behavior) or: [v isNumber or: [v isSymbol or: [v isCharacter or: [v == true or: [v == false]]]]]]
  ]
  "genre d'une globale nommée"
  kindOfGlobal: aName [
    | v |
    (self class serviceNames includes: aName) ifTrue: [^#service].
    v := (StCompiler primGlobalAt: aName create: false) ifNotNil: [:a | a value].
    ^(self isImmutableValue: v) ifTrue: [#constant] ifFalse: [#state]
  ]
  globalNames [ ^globalRefs keys asSortedCollection asArray ]
  "globales nommées par le code et sans valeur : créées en silence par un compilateur pour un nom
   inconnu (faute de frappe, classe d'un autre paquet) ; étape 7 : le noyau n'en a aucune"
  unboundGlobalNames [
    ^(self globalNames select: [:n | (StCompiler primGlobalAt: n create: false) ifNil: [false] ifNotNil: [:a | a value isNil]]) asArray
  ]
  globalsOfKind: aSymbol [ ^self globalNames select: [:n | (self kindOfGlobal: n) == aSymbol] ]
  referencesTo: aName [ ^(globalRefs at: aName ifAbsent: [#()]) asArray ]
  "nombre de méthodes qui nomment au moins une globale du genre"
  methodsNaming: aSymbol [
    | s |
    s := IdentitySet new.
    (self globalsOfKind: aSymbol) do: [:n | s addAll: (globalRefs at: n)].
    ^s size
  ]
  "Associations classe -> variable de classe"
  classVariables [ ^cvars asArray ]
  kindOfClassVariable: anAssoc [
    (cvarStores includes: anAssoc value) ifTrue: [^#written].
    ^(self isImmutableValue: anAssoc value value) ifTrue: [#constant] ifFalse: [#state]
  ]
  classVariablesOfKind: aSymbol [ ^(cvars select: [:a | (self kindOfClassVariable: a) == aSymbol]) asArray ]
  "déclaration d'une variable de classe (étape 6) : #domainLocal (valeur DomainLocal : une case par
   domaine), #shared (déclarée par la classe, sharedVariables), #constant (valeur immuable jamais
   affectée par une méthode), #undeclared (état modifiable commun à tous les domaines sans le dire)"
  declarationOfClassVariable: anAssoc [
    | v |
    v := anAssoc value value.
    (v isKindOf: DomainLocal) ifTrue: [^#domainLocal].
    (anAssoc key sharedVariables includes: anAssoc value key asSymbol) ifTrue: [^#shared].
    ^(self kindOfClassVariable: anAssoc) == #constant ifTrue: [#constant] ifFalse: [#undeclared]
  ]
  classVariablesDeclared: aSymbol [ ^(cvars select: [:a | (self declarationOfClassVariable: a) == aSymbol]) asArray ]
  "noms 'Classe.Var' des variables de classe modifiables non déclarées"
  undeclaredClassVariableNames [
    ^((self classVariablesDeclared: #undeclared) collect: [:a | a key name asString , '.' , a value key asString])
      asSortedCollection asArray
  ]
  primitiveNumbers [ ^prims keys asSortedCollection asArray ]
  methodsWithPrimitive: n [ ^(prims at: n ifAbsent: [#()]) asArray ]
  numberedPrimitiveMethods [ ^prims inject: 0 into: [:acc :c | acc + c size] ]
  "comptes : #classes, #globals (noms), #constant/#service/#state (noms), #serviceMethods et
   #stateMethods (méthodes qui en nomment), #classVariables, #writtenClassVariables,
   #stateClassVariables, #primitiveNumbers, #primitiveMethods"
  summary [
    | d |
    d := Dictionary new.
    d at: #classes put: classes size.
    d at: #globals put: globalRefs size.
    #(#constant #service #state) do: [:k | d at: k put: (self globalsOfKind: k) size].
    d at: #serviceMethods put: (self methodsNaming: #service).
    d at: #stateMethods put: (self methodsNaming: #state).
    d at: #classVariables put: cvars size.
    d at: #writtenClassVariables put: (self classVariablesOfKind: #written) size.
    d at: #stateClassVariables put: (self classVariablesOfKind: #state) size.
    d at: #undeclaredClassVariables put: (self classVariablesDeclared: #undeclared) size.
    d at: #sharedClassVariables put: (self classVariablesDeclared: #shared) size.
    d at: #domainLocalClassVariables put: (self classVariablesDeclared: #domainLocal) size.
    d at: #primitiveNumbers put: prims size.
    d at: #primitiveMethods put: self numberedPrimitiveMethods.
    ^d
  ]
  printOn: aStream [ aStream nextPutAll: 'a BindingInventory ('; print: classes size; nextPutAll: ' classes)' ]
]

"La table des primitives (21-primtable.lisp, plan « sans globales, primitives explicites », étape 1) :
 la seule déclaration d'une primitive (numéro gardé par la méthode, nom écrit dans le source :
 <primitive: #fsSys>, genre d'autorité). Lecture seule.
   Primitive numberOf: #fsSys      -> 134
   Primitive nameOf: 134           -> #fsSys
   Primitive genreOf: 134          -> 6 (appels système ; 0 : sans autorité)
   Primitive all                   -> #(#(1 #smallIntegerAdd 0) …)"
Object subclass: Primitive [
  "#(numéro nom genre chemin-rapide) de la primitive (nom ou numéro), nil si elle n'est pas déclarée"
  Primitive class >> primInfo: aNameOrNumber [ <primitive: #primitiveInfo> ^nil ]
  Primitive class >> numberOf: aName [ ^(self primInfo: aName asString) ifNotNil: [:a | a at: 1] ]
  Primitive class >> nameOf: anInteger [ ^(self primInfo: anInteger) ifNotNil: [:a | (a at: 2) asSymbol] ]
  Primitive class >> genreOf: anInteger [ ^(self primInfo: anInteger) ifNil: [0] ifNotNil: [:a | a at: 3] ]
  "primitive d'un chemin rapide sans recherche (SEND_ARITH) : la méthode qui la porte est scellée"
  Primitive class >> isFastPath: anInteger [ ^(self primInfo: anInteger) ifNil: [false] ifNotNil: [:a | a at: 4] ]
  "noms des genres (indice = genre + 1)"
  Primitive class >> genreNames [
    ^#(#pure #output #globals #structure #processes #heap #system #terminal #lisp #containers #administration)
  ]
  Primitive class >> genreNameOf: anInteger [ ^self genreNames at: (self genreOf: anInteger) + 1 ]
  Primitive class >> all [
    | r |
    r := OrderedCollection new.
    1 to: 511 do: [:n | (self primInfo: n) ifNotNil: [:a | r add: {a at: 1. (a at: 2) asSymbol. a at: 3}]].
    ^r asArray
  ]
]

CompiledMethod extend [
  "nom de la primitive de la méthode (table des primitives), nil sans primitive"
  primitiveName [
    | p |
    p := self primitive.
    ^(p isInteger and: [p > 0]) ifTrue: [Primitive nameOf: p] ifFalse: [nil]
  ]
  "scellée : le chemin rapide SEND_ARITH l'exécute sans la chercher ; la remplacer ou la redéfinir
   dans une sous-classe sans garder sa primitive est refusé (22-verify, sealed-conflict?)"
  isSealed [
    | p |
    p := self primitive.
    ^(p isInteger and: [p > 0]) and: [Primitive isFastPath: p]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior CompiledMethod Dictionary DomainLocal IdentitySet Object
  OrderedCollection Smalltalk StCompiler SystemOrganizer"
