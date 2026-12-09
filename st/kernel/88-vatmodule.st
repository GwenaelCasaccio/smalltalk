"Modules instanciés (plan des vats légers, étape 6).

 Un module = un texte de définitions et d'extensions de classes (syntaxe GNU : Object subclass:
 Point [ … ], Object extend [ … ]), analysé sans rien exécuter. Depuis l'hôte :

   m := VatModule named: 'Geometry' source: '…'.
   inst := vat instantiate: m.          vat léger : vraies classes neuves, sans globale
   inst := Vat local instantiate: m.    instanciation canonique : classes globales de l'hôte
   inst reload: m2.                     rechargement : nouveau link, puis migration des instances

 - superclasses et noms libres résolus dans la vue du vat (canonique : les globales) ; les classes
   du module se voient entre elles ; sélecteurs et littéraux pris dans la table de symboles du vat :
   une méthode dont le sélecteur n'est pas importé est privée au vat (l'hôte ne peut pas l'envoyer) ;
 - variables de classe propres à chaque instanciation, valeurs initiales évaluées dans un tour du vat ;
 - extension d'une classe partagée (Object extend [ … ]) : seulement sous un sélecteur privé du vat
   (invisible ailleurs, retirée quand le vat s'arrête) ; une classe privée du vat s'étend librement ;
   canonique : comme un extend ordinaire (la méthode remplacée revient si l'extension disparaît) ;
 - pas de <primitive:> dans un vat, ni Eval ;
 - link tout ou rien : à la première erreur (LinkError, CompileError), rien n'est lié ;
 - rechargement (ModuleInstance>>reload:) : tout est d'abord compilé à blanc dans des classes de
   brouillon ; puis les classes existantes changent de forme sur place (prim 186 : même identité,
   instances migrées par nom, refusé si une méthode en cours dépend de l'ancienne forme), leurs
   méthodes sont recompilées et celles que le module n'a plus retirées ; les variables de classe
   gardent leur valeur ; les nouvelles classes sont liées. Refusé : une classe dont la forme change
   et qui a une sous-classe hors du module, une nouvelle superclasse définie par le module lui-même ;
 - classes privées non persistantes : la base objet et le registre de données les refusent
   (isPrivateToVat), Wire ne les copie pas ; entre vats leurs instances passent en référence."
"unité d'un vat (Unit, 82-units.st)"
Unit subclass: VatModule [
  printOn: aStream [ aStream nextPutAll: 'a VatModule ('; nextPutAll: name; nextPut: $) ]
]

"une instanciation d'un module dans un vat (UnitInstance dont le domaine est le vat)"
UnitInstance subclass: ModuleInstance [
  ModuleInstance class >> module: aModule vat: aVat classes: anArray extensions: exts [
    ^self unit: aModule domain: aVat classes: anArray extensions: exts
  ]
  module [ ^unit ]
  vat [ ^domain ]
  isCanonical [ ^domain isLight not ]
  "nouveau link du module (depuis l'hôte) ; rend l'instance, ou signale LinkError"
  reload: aModule [ ^domain reload: self with: aModule ]
  updateModule: aModule classes: anArray extensions: exts [ self updateUnit: aModule classes: anArray extensions: exts ]
  printOn: aStream [
    aStream nextPutAll: 'a ModuleInstance ('; nextPutAll: unit name; nextPutAll: ' dans '; print: domain; nextPut: $)
  ]
]

"le link d'un module dans un vat (ou dans l'hôte, canonique : UnitLinker) ; une instance par link"
UnitLinker subclass: ModuleLinker [
  | syms |
  ModuleLinker class >> vat: aVat module: aModule previous: anInstance [
    ^self new setVat: aVat module: aModule previous: anInstance
  ]
  setVat: aVat module: aModule previous: anInstance [
    self setUnit: aModule domain: aVat previous: anInstance.
    aVat isLight ifTrue: [syms := aVat symbols]
  ]
  isCanonical [ ^syms isNil ]

  "--- points d'accroche : vue et table de symboles du vat"
  bindings [ ^syms isNil ifTrue: [nil] ifFalse: [domain view bindings asOrderedCollection] ]
  outside: n [
    syms isNil ifTrue: [^super outside: n].
    binds do: [:a | a key == n ifTrue: [^a value]].
    ^nil
  ]
  isBound: n [
    syms isNil ifTrue: [^super isBound: n].
    ^domain view bindings anySatisfy: [:a | a key == n]
  ]
  checkFree: n [
    syms isNil ifTrue: [^super checkFree: n].
    (binds anySatisfy: [:a | a key == n]) ifTrue: [^self fail: n , ' is already in the view'].
    added add: n
  ]
  notePrivate: aClass [ syms isNil ifFalse: [aClass class primCompile: 'isPrivateToVat [ ^true ]' mirror: mirror] ]
  noteBinding: n class: aClass [ binds isNil ifFalse: [binds add: (Association key: n value: aClass)] ]
  primCompile: aSource in: aBehavior [
    syms isNil ifTrue: [^super primCompile: aSource in: aBehavior].
    ^aBehavior primCompile: aSource view: bindArray symbols: syms mirror: mirror
  ]
  selectorFor: aString [ ^syms isNil ifTrue: [super selectorFor: aString] ifFalse: [syms intern: aString] ]
  "une classe privée de ce vat (d'un de ses modules) : s'étend librement"
  ownsClass: aClass [
    self isCanonical ifTrue: [^true].
    ^domain modules anySatisfy: [:m | m includesClass: aClass]
  ]
  isSharedSelector: aString [ ^syms isImported: (syms intern: aString) ]
  compileInit: i [
    syms isNil ifTrue: [^super compileInit: i].
    ^UnitLinker compiler compile: (i at: 3) for: (i at: 1) view: bindArray symbols: syms
  ]
  outsideOf: aName [
    | n |
    syms isNil ifTrue: [^super outsideOf: aName].
    n := Symbol globalNamed: aName.
    domain view bindings do: [:a | a key == n ifTrue: [^a value]].
    ^nil
  ]
  registerAdded [ syms isNil ifTrue: [super registerAdded] ]
  "code compilé pour un vat léger : aucun genre de primitive ne lui est jamais accordé (un grant:
   ne lui donne rien) ; qu'on lui donne un objet de sa vue à la place"
  grants: aKind [ ^syms isNil and: [super grants: aKind] ]
  "un module d'un vat léger s'instancie depuis l'hôte (instantiate:) : le lien n'exerce rien de plus"
  linkKinds [ ^syms isNil ifTrue: [super linkKinds] ifFalse: [#()] ]
  "vat léger : dans un de ses tours"
  runInit: aBlock name: aKey [
    syms isNil ifTrue: [^super runInit: aBlock name: aKey].
    [(domain turn: aBlock) wait] on: BrokenPromise do: [:e |
      ^self fail: 'initial value of ' , aKey , ': ' , e messageText]
  ]
  publish [ syms isNil ifFalse: [domain view extendBindings: bindArray] ]
  removeAdded [ syms isNil ifTrue: [super removeAdded] ]
  forgetAdded [ syms isNil ifTrue: [super forgetAdded] ]
  newInstanceClasses: anArray extensions: exts [
    ^(ModuleInstance module: unit vat: domain classes: anArray extensions: exts) grantedKinds: unit declaredCapabilities
  ]
]

Vat extend [
  "les modules instanciés dans ce vat"
  modules [ ^(self propertyAt: #modules) ifNil: [self propertyAt: #modules put: OrderedCollection new] ]
  "instancie aModule dans ce vat (canonique pour Vat local ; voir 88-vatmodule.st) ; rend la
   ModuleInstance ou signale LinkError"
  instantiate: aModule [
    | inst |
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'instantiate: is for the host'].
    inst := (ModuleLinker vat: self module: aModule previous: nil) link.
    self modules add: inst.
    self noteModuleCleanup.
    ^inst
  ]
  "nouveau link d'une instanciation de ce vat avec aModule"
  reload: anInstance with: aModule [
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'reload: is for the host'].
    (self modules anySatisfy: [:m | m == anInstance]) ifFalse: [^VatError signal: 'not a module of this vat'].
    (ModuleLinker vat: self module: aModule previous: anInstance) link.
    ^anInstance
  ]
  "un vat léger qui s'arrête retire les extensions de ses modules"
  noteModuleCleanup [
    (self isLight and: [(self propertyAt: #moduleCleanup) isNil]) ifFalse: [^self].
    self propertyAt: #moduleCleanup put: true.
    self whenStopped: [self modules do: [:m | m removeExtensions]]
  ]
]

VatView extend [
  "les liaisons, complétées par les classes d'un module instancié (Vat>>instantiate:)"
  extendBindings: anArray [ bindings := anArray ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Association BrokenPromise OrderedCollection Processor Symbol Unit UnitInstance UnitLinker Vat
  VatError VatView"
