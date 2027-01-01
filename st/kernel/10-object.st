"Noyau : Object, Class, Boolean, UndefinedObject, Message, Association"

Object subclass: Message [
  | selector args |
  selector [ ^selector ]
  arguments [ ^args ]
  printOn: aStream [ aStream nextPutAll: selector ]
]

Object extend [
  == other [ <primitive: #objectIdentical> <sealed> ]
  = other [ ^self == other ]
  ~= other [ ^(self = other) == false ]
  ~~ other [ ^(self == other) == false ]
  hash [ ^self identityHash ]
  identityHash [ <primitive: #objectIdentityHash> ^0 ]
  class [ <primitive: #objectClass> ]
  "vraie classe, même si class est redéfinie (variante cachée d'un composite, mock) : ce que
   lisent les miroirs et les sérialiseurs"
  basicClass [ <primitive: #objectClass> ]
  yourself [ ^self ]
  isNil [ ^false ]
  notNil [ ^true ]
  isString [ ^false ]
  isSymbol [ ^false ]
  isNumber [ ^false ]
  isInteger [ ^false ]
  isFloat [ ^false ]
  isFraction [ ^false ]
  isCharacter [ ^false ]
  isArray [ ^false ]
  isClass [ ^false ]
  ifNil: aBlock [ ^self ]
  ifNotNil: aBlock [ ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: self] ]
  ifNil: nilBlock ifNotNil: notNilBlock [ ^self ifNotNil: notNilBlock ]
  ifNotNil: notNilBlock ifNil: nilBlock [ ^self ifNotNil: notNilBlock ]
  isKindOf: aClass [ ^self class == aClass or: [self class inheritsFrom: aClass] ]
  isMemberOf: aClass [ ^self class == aClass ]
  respondsTo: aSymbol [ ^self class canUnderstand: aSymbol ]
  -> anObject [ ^Association key: self value: anObject ]
  "les primitives d'allocation (basicNew, basicNew:, shallowCopy) ne font que du travail borné du
   GC : sans place, elles échouent et leur repli collecte par tranches préemptibles, puis refait
   l'essai (une seule méthode qui nomme le service Smalltalk) : #retry, #exhausted ou nil"
  allocationFallback [ ^Smalltalk allocationFallback ]
  "repli : plus de place après les essais, erreur (rendre self ferait partager l'objet à qui croit
   avoir une copie) ; objet que le runtime ne copie pas (classe, contexte…), lui-même"
  shallowCopy [
    <primitive: #objectShallowCopy>
    | r |
    r := self allocationFallback.
    r == #retry ifTrue: [^self shallowCopy].
    r == #exhausted ifTrue: [^self error: 'cannot copy: out of memory'].
    ^self
  ]
  postCopy [ ^self ]
  copy [ ^self shallowCopy postCopy ]
  basicSize [ <primitive: #objectBasicSize> ^0 ]
  size [ ^self basicSize ]
  basicAt: index [ <primitive: #objectBasicAt> ^self checkIndex: index ]
  basicAt: index put: value [
    <primitive: #objectBasicAtPut>
    self isReadOnlyObject ifTrue: [^ModificationForbidden new signal].
    ^self checkIndex: index
  ]
  "gelé : une méthode vérifiée et installée, ses bytecodes, ses littéraux (22-verify.lisp) ; les
   primitives d'écriture le refusent (ModificationForbidden)"
  isReadOnlyObject [ <primitive: #objectIsReadOnlyObject> ^false ]
  "écriture d'une variable d'instance (STORE_IVAR) ou d'une globale (STORE_GLOBAL, le receveur est son
   association) dans un objet gelé : le runtime envoie ce message à la place de l'écriture, qui n'a pas
   lieu ; reprise, l'affectation vaut aValue (#337)"
  attemptToAssign: aValue withIndex: index [ ModificationForbidden new signal. ^aValue ]
  "opérations atomiques sur une case : variable d'instance (instVarAt:…) ou case indexée
   (basicAt:…) ; jamais coupées par un changement de processus ni une interruption. Comparaison par
   identité (==). Prims 226-231 ; repli (octets, index invalide, valeur refusée) : le même calcul,
   interruptions masquées (atomically:)"
  instVarAt: i compareAndSwap: old with: new [
    <primitive: #objectInstVarAtCompareAndSwapWith>
    ^self atomically: [(self instVarAt: i) == old and: [self instVarAt: i put: new. true]]
  ]
  basicAt: i compareAndSwap: old with: new [
    <primitive: #objectBasicAtCompareAndSwapWith>
    ^self atomically: [(self basicAt: i) == old and: [self basicAt: i put: new. true]]
  ]
  "rend l'ancienne valeur"
  instVarAt: i swap: new [
    <primitive: #objectInstVarAtSwap>
    ^self atomically: [| o | o := self instVarAt: i. self instVarAt: i put: new. o]
  ]
  basicAt: i swap: new [
    <primitive: #objectBasicAtSwap>
    ^self atomically: [| o | o := self basicAt: i. self basicAt: i put: new. o]
  ]
  "ajoute delta (SmallIntegers ; débordement : erreur, case inchangée), rend l'ancienne valeur"
  instVarAt: i fetchAdd: delta [
    <primitive: #objectInstVarAtFetchAdd>
    ^self atomically: [| o | o := self instVarAt: i. self instVarAt: i put: o + delta. o]
  ]
  basicAt: i fetchAdd: delta [
    <primitive: #objectBasicAtFetchAdd>
    ^self atomically: [| o | o := self basicAt: i. self basicAt: i put: o + delta. o]
  ]
  "aBlock interruptions masquées (pas de changement de processus pendant son exécution)"
  atomically: aBlock [
    | old |
    old := self primAtomicMask: true.
    ^aBlock ensure: [self primAtomicMask: old]
  ]
  primAtomicMask: aBoolean [ <primitive: #objectAtomicMask> ^false ]
  checkIndex: index [
    ^self error: 'Index value ' , index printString , ' out of range: only ' , self basicSize printString , ' elements'
  ]
  perform: aSymbol [ <primitive: #objectPerform> ^self error: 'perform: failed' ]
  perform: aSymbol with: a [ <primitive: #objectPerformWith> ^self error: 'perform:with: failed' ]
  perform: aSymbol with: a with: b [ <primitive: #objectPerformWithWith> ^self error: 'perform:with:with: failed' ]
  "la primitive 29 retire le sélecteur et envoie avec tous les arguments qui suivent"
  perform: aSymbol with: a with: b with: c [ <primitive: #objectPerformWithWith> ^self error: 'perform: failed' ]
  perform: aSymbol with: a with: b with: c with: d [ <primitive: #objectPerformWithWith> ^self error: 'perform: failed' ]
  perform: aSymbol with: a with: b with: c with: d with: e [ <primitive: #objectPerformWithWith> ^self error: 'perform: failed' ]
  perform: aSymbol with: a with: b with: c with: d with: e with: f [ <primitive: #objectPerformWithWith> ^self error: 'perform: failed' ]
  perform: aSymbol withArguments: anArray [
    | n |
    n := anArray size.
    n = 0 ifTrue: [^self perform: aSymbol].
    n = 1 ifTrue: [^self perform: aSymbol with: (anArray at: 1)].
    n = 2 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2)].
    n = 3 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3)].
    n = 4 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3) with: (anArray at: 4)].
    n = 5 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3) with: (anArray at: 4) with: (anArray at: 5)].
    n = 6 ifTrue: [^self perform: aSymbol with: (anArray at: 1) with: (anArray at: 2) with: (anArray at: 3) with: (anArray at: 4) with: (anArray at: 5) with: (anArray at: 6)].
    ^self error: 'too many arguments'
  ]
  primPutChar: anInteger [ <primitive: #objectPutChar> ^self ]
  primPrintInt: anInteger [ <primitive: #objectPrintInt> ^self ]
  primPutString: aString [ <primitive: #objectPutString> ^self ]
  primError: aString [ <primitive: #objectError> ]
  primDnu: aMessage [ <primitive: #objectDnu> ]
  primBacktrace [ <primitive: #objectBacktrace> ]

  printOn: aStream [
    aStream nextPutAll: self class article; space; nextPutAll: self class name
  ]
  printString [
    | s |
    s := WriteStream on: (String new: 16).
    self printOn: s.
    ^s contents
  ]
  displayString [ ^self printString ]
  displayNl [ Transcript showCr: self displayString ]
  printNl [ Transcript showCr: self printString ]
  display [ Transcript show: self displayString ]
  print [ Transcript show: self printString ]

  error: aString [ ^self primError: aString ]
  halt [ ^self error: 'halt called' ]
  subclassResponsibility [ ^self error: 'This method is a subclass responsibility' ]
  "message que la classe refuse (collection immuable…)"
  shouldNotImplement [ ^self error: 'This method should not be called for instances of this class' ]
  doesNotUnderstand: aMessage [ ^self primDnu: aMessage ]
  assert: aBoolean [ aBoolean ifFalse: [^self error: 'Assertion failed'] ]
]

Class extend [
  superclass [ <primitive: #classSuperclass> ]
  name [ <primitive: #className> ]
  isClass [ ^true ]
  printOn: aStream [ aStream nextPutAll: self name ]
  article [ ^(self name at: 1) isVowel ifTrue: ['an'] ifFalse: ['a'] ]
  "new and new: are the allocation primitives themselves (#662: no forwarding activation); when the
   primitive fails (runtime-made class, wrong kind of class or size, no room, quota) the body does
   what they did before: it sends basicNew or basicNew:, whose fallback retries or raises the error.
   A class that redefines basicNew or basicNew: also redefines new or new: if they must use it"
  new [
    <primitive: #classBasicNew>
    ^self basicNew
  ]
  new: size [
    <primitive: #classBasicNewSized>
    ^self basicNew: size
  ]
  "what the adaptive optimizer inlines for a send of new or new: that reaches Class>>new or Class>>new:
   (Optimizer>>calleeFor:selector:)"
  inlinedNew [ ^self basicNew ]
  inlinedNewSized: size [ ^self basicNew: size ]
  basicNew [
    <primitive: #classBasicNew>
    ^self allocationFallback == #retry ifTrue: [self basicNew] ifFalse: [self error: 'cannot instantiate']
  ]
  basicNew: size [
    <primitive: #classBasicNewSized>
    ^self allocationFallback == #retry
      ifTrue: [self basicNew: size]
      ifFalse: [self error: 'cannot instantiate with this size']
  ]
  subclass: aSymbol [ ^self primSubclass: aSymbol mirror: StructureMirror system ]
  subclass: aSymbol instanceVariableNames: iv classVariableNames: cv package: p [
    ^(self subclass: aSymbol) instanceVariableNames: iv
  ]
  subclass: aSymbol instanceVariableNames: iv classVariableNames: cv poolDictionaries: pd category: c [
    | k |
    k := self subclass: aSymbol.
    k instanceVariableNames: iv.
    "catégorie (82-categories.st, 83-changes.st) si elle est connue"
    ((c notNil and: [c isEmpty not]) and: [k respondsTo: #category:]) ifTrue: [k category: c].
    ^k
  ]
  instanceVariableNames: aString [ ^self primAddInstVarNames: aString mirror: StructureMirror system ]
  canUnderstand: aSymbol [ <primitive: #classCanUnderstand> ^false ]
  inheritsFrom: aClass [
    | c |
    c := self superclass.
    [c == nil] whileFalse: [
      c == aClass ifTrue: [^true].
      c := c superclass].
    ^false
  ]
  allSuperclasses [
    | r c |
    r := OrderedCollection new.
    c := self superclass.
    [c == nil] whileFalse: [r add: c. c := c superclass].
    ^r
  ]
]

Metaclass extend [
  superclass [ <primitive: #classSuperclass> ]
  soleInstance [ <primitive: #metaclassSoleInstance> ]
  name [ ^self soleInstance name , ' class' ]
  printOn: aStream [ aStream nextPutAll: self name ]
  article [ ^'a' ]
  inheritsFrom: aClass [
    | c |
    c := self superclass.
    [c == nil] whileFalse: [
      c == aClass ifTrue: [^true].
      c := c superclass].
    ^false
  ]
  canUnderstand: aSymbol [ <primitive: #classCanUnderstand> ^false ]
]

Boolean extend [
  isBoolean [ ^true ]
  "true and false are unique (identity tests, inlined jumps): a copy is the object itself"
  shallowCopy [ ^self ]
  displayString [ ^self printString ]
]

True extend [
  ifTrue: aBlock [ ^aBlock value ]
  ifFalse: aBlock [ ^nil ]
  ifTrue: tb ifFalse: fb [ ^tb value ]
  ifFalse: fb ifTrue: tb [ ^tb value ]
  and: aBlock [ ^aBlock value ]
  or: aBlock [ ^true ]
  & other [ ^other ]
  not [ ^false ]
  xor: other [ ^other not ]
  printOn: aStream [ aStream nextPutAll: 'true' ]
]

False extend [
  ifTrue: aBlock [ ^nil ]
  ifFalse: aBlock [ ^aBlock value ]
  ifTrue: tb ifFalse: fb [ ^fb value ]
  ifFalse: fb ifTrue: tb [ ^fb value ]
  and: aBlock [ ^false ]
  or: aBlock [ ^aBlock value ]
  & other [ ^false ]
  not [ ^true ]
  xor: other [ ^other ]
  printOn: aStream [ aStream nextPutAll: 'false' ]
]

UndefinedObject extend [
  "nil is unique: inlined nil tests (#659) compare with == nil, so a copy is nil itself"
  shallowCopy [ ^self ]
  isNil [ ^true ]
  notNil [ ^false ]
  ifNil: aBlock [ ^aBlock value ]
  ifNotNil: aBlock [ ^nil ]
  ifNil: nilBlock ifNotNil: notNilBlock [ ^nilBlock value ]
  ifNotNil: notNilBlock ifNil: nilBlock [ ^nilBlock value ]
  printOn: aStream [ aStream nextPutAll: 'nil' ]
]

Association extend [
  Association class >> key: k value: v [ ^self basicNew setKey: k value: v ]
  setKey: k value: v [ key := k. value := v ]
  key [ ^key ]
  value [ ^value ]
  value: v [ value := v ]
  = other [ ^(other isKindOf: Association) and: [key = other key and: [value = other value]] ]
  hash [ ^key hash ]
  printOn: aStream [ aStream print: key; nextPutAll: '->'; print: value ]
]

BlockClosure extend [
  numArgs [ ^method numArgs ]
  value [ <primitive: #blockValue0> ^self error: 'wrong argument count' ]
  value: a [ <primitive: #blockValue1> ^self error: 'wrong argument count' ]
  value: a value: b [ <primitive: #blockValue2> ^self error: 'wrong argument count' ]
  value: a value: b value: c [ <primitive: #blockValue3> ^self error: 'wrong argument count' ]
  value: a value: b value: c value: d [ <primitive: #blockValue4> ^self error: 'wrong argument count' ]
  valueWithArguments: anArray [
    anArray size = 0 ifTrue: [^self value].
    anArray size = 1 ifTrue: [^self value: (anArray at: 1)].
    anArray size = 2 ifTrue: [^self value: (anArray at: 1) value: (anArray at: 2)].
    anArray size = 3 ifTrue: [^self value: (anArray at: 1) value: (anArray at: 2) value: (anArray at: 3)].
    ^self value: (anArray at: 1) value: (anArray at: 2) value: (anArray at: 3) value: (anArray at: 4)
  ]
  whileTrue: aBlock [
    [self value] whileTrue: [aBlock value].
    ^nil
  ]
  whileFalse: aBlock [
    [self value] whileFalse: [aBlock value].
    ^nil
  ]
  whileTrue [ [self value] whileTrue. ^nil ]
  whileFalse [ [self value] whileFalse. ^nil ]
  repeat [ [self value] repeat ]
  "message auquel la closure répond (nil : seulement value…)"
  selector [ ^selector ]
  setSelector: aSymbol [ selector := aSymbol ]
  "copie qui répond aussi au message aSymbol (mêmes arguments que value…) : erreur si le nombre
   d'arguments diffère, ou si BlockClosure comprend déjà ce message (il ne serait jamais atteint)"
  withSelector: aSymbol [
    aSymbol isNil ifTrue: [^self shallowCopy setSelector: nil].
    (aSymbol isKindOf: Symbol) ifFalse: [^self error: 'withSelector: expects a Symbol'].
    aSymbol numArgs = self numArgs ifFalse: [
      ^self error: 'selector ' , aSymbol printString , ' expects ' , aSymbol numArgs printString ,
        ' argument(s), block has ' , self numArgs printString].
    (BlockClosure canUnderstand: aSymbol) ifTrue: [
      ^self error: 'BlockClosure already understands ' , aSymbol printString].
    ^self shallowCopy setSelector: aSymbol
  ]
  respondsTo: aSymbol [ ^(selector notNil and: [selector == aSymbol]) or: [super respondsTo: aSymbol] ]
  printOn: aStream [
    aStream nextPutAll: 'a BlockClosure'.
    selector isNil ifFalse: [aStream space; print: selector]
  ]
]

CompiledMethod extend [
  numArgs [ ^numArgs ]
  selector [ ^selector ]
  methodClass [ ^methodClass ]
  printOn: aStream [ aStream print: methodClass; nextPutAll: '>>'; print: selector ]
]

"Miroirs de structure (plan des vats légers, étape 2, st/23-structure.lisp) : écrire la structure
 du système — classes, variables d'instance, méthodes, formes, globales retirées, code chargé, cadre
 redémarré — demande un miroir, passé en dernier argument aux primitives qui le font. Seul le runtime
 en crée (basicNew, copie, écriture de ses champs refusés) : la racine (tous les droits), donnée une
 seule fois et prise ici (StructureMirror system), et des miroirs atténués à certaines classes
 (attenuateTo:, une classe permise et ses sous-classes), révocables (revoke). Les anciens sélecteurs
 (subclass:, compile:, primInstall:selector:…) passent la racine : dans l'hôte, la nommer suffit ; un
 vat léger ne la verra que si on la lui donne."
Object subclass: StructureMirror [
  | parent classes revoked |
  System := nil.
  StructureMirror class >> primSystem [ <primitive: #structureMirrorSystem> ^nil ]
  "la racine (prise au chargement du noyau)"
  StructureMirror class >> system [ ^System ]
  StructureMirror class >> takeSystem [ System isNil ifTrue: [System := self primSystem]. ^System ]
  "refus d'une écriture de la structure faute de droit"
  "aMirror est un miroir qui permet de toucher à x (rien d'autre ne lui est envoyé que class)"
  StructureMirror class >> mirror: aMirror allows: x [ ^aMirror class == self and: [aMirror allows: x] ]
  StructureMirror class >> denied: anObject [ ^StructureError new signal: 'no structure authority for ' , anObject printString ]
  "miroir qui ne permet de toucher qu'à ces classes (et leurs sous-classes) ; nil : les mêmes droits"
  attenuateTo: anArrayOrNil [ <primitive: #structureMirrorAttenuateTo> ^StructureError new signal: 'cannot attenuate a revoked mirror' ]
  "plus aucun droit, pour ce miroir et ceux qui en viennent (pas la racine)"
  revoke [ <primitive: #structureMirrorRevoke> ^StructureError new signal: 'the root mirror cannot be revoked' ]
  "permet de toucher à aClass (nil : opération sans classe, comme charger du code)"
  allows: aClassOrNil [ <primitive: #structureMirrorAllows> ^false ]
  "miroir brut (mise au point du runtime) : écrit la case i (champs nommés puis indexés) de anObject
   sans contrôle de structure (objet gelé, champ du runtime) ; seulement la racine, dans un conteneur
   (une panne y reste contenue) ; rend heap-verify (0 : tas cohérent)"
  unsafeAt: i of: anObject put: aValue [ <primitive: #structureMirrorUnsafeAtOfPut> ^StructureError new signal: 'unsafe write refused (root mirror, inside a container, index in bounds)' ]
  "méthode optimisée (JIT adaptatif, 32-optimized.lisp) : anOptimized remplace aMethod pour les envois
   qui la trouvent par recherche, jusqu'à l'installation ou au retrait d'une méthode d'un des
   sélecteurs de selectors (ou du sien), ou à un changement de forme ; nil défait le lien. Seulement la
   racine ; même sélecteur, même classe, même nombre d'arguments, aucune primitive ; anOptimized est
   vérifiée pour la classe et gelée"
  linkOptimized: anOptimizedOrNil for: aMethod dependencies: selectors [
    <primitive: #structureMirrorLinkOptimized>
    ^StructureError new signal: 'optimized method refused (root mirror; same selector, class and arguments; no primitive; verified)'
  ]
  "désoptimisation (JIT adaptatif, 85-optimizer.st) : les cadres #(méthode pc receveur cases pile),
   du plus extérieur au plus intérieur, remplacent l'activation aContext (le plus extérieur la reprend
   en place) ; above nil : aContext est dans la chaîne active et le cadre le plus intérieur reprend
   (ne revient pas) ; sinon above, dont aContext est l'appelant, appelle désormais le cadre le plus
   intérieur, qui est rendu. Seulement la racine ; chaque cadre est vérifié (méthode vérifiée, pc et
   profondeur de pile que le vérificateur y calcule)"
  deoptimize: aContext above: aboveOrNil frames: anArray [
    <primitive: #structureMirrorDeoptimize>
    ^StructureError new signal: 'deoptimization refused (root mirror; frames checked against the verifier)'
  ]
  "optimiseur (JIT adaptatif, 85-optimizer.st) : x Semaphore = le sémaphore signalé quand une méthode
   chaude entre dans la file, SmallInteger = seuil (une traduction entre dans la file à sa 4 seuil-ième
   activation ; 0 coupe), nil = rien ; rend la prochaine méthode de la file, ou nil ; CompiledMethod =
   traduite seulement après au moins 1 000 activations ; Array d'une CompiledMethod traduite
   sans profil d'envois = retraduite à sa prochaine activation, avec un profil ; {CompiledMethod. 1}
   = translated at its next activation if not yet (#631). Seulement la racine"
  optimizerControl: x [
    <primitive: #structureMirrorOptimizerControl>
    ^StructureError new signal: 'optimizer control refused (root mirror; Semaphore, SmallInteger >= 0, CompiledMethod, {CompiledMethod}, {CompiledMethod. 1} or nil)'
  ]
  StructureMirror class >> unsafeWriteCount [ <primitive: #structureMirrorUnsafeWriteCount> ^0 ]
  isRoot [ ^self == System ]
  isRevoked [ ^revoked == true ]
  classes [ ^classes ]
  parent [ ^parent ]
  printOn: aStream [
    aStream nextPutAll: 'a StructureMirror'.
    self isRoot ifTrue: [^aStream nextPutAll: ' (root)'].
    self isRevoked ifTrue: [aStream nextPutAll: ' (revoked)'].
    classes isNil ifFalse: [aStream nextPutAll: ' on '; print: classes]
  ]
]

Behavior extend [
  "classe d'un module instancié dans un vat léger (88-vatmodule.st : redéfini à vrai) : non
   persistante (base objet, registre de données)"
  isPrivateToVat [ ^false ]
  "créer une sous-classe, lui ajouter des variables d'instance (prims 74 et 77) : miroir exigé"
  primSubclass: aSymbol mirror: aMirror [
    <primitive: #behaviorSubclassMirror>
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    ^self error: 'cannot create subclass'
  ]
  primAddInstVarNames: aString mirror: aMirror [
    <primitive: #behaviorAddInstVarNamesMirror>
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    ^self error: 'cannot add instance variables'
  ]
]

Eval [ StructureMirror takeSystem ]

"Capacités (plan des applications en vats légers, étape 1 ; st/25-capability.lisp) : un processus
 d'un vat léger n'a pas les primitives d'autorité (sortie, globales, compilation, processus, tout le
 tas, appels système, terminal, Lisp du runtime, conteneurs). Une capacité les rend, par genre, au
 code de confiance qui s'exécute sous `cap grant: [ … ]` — jamais au code compilé pour un vat (un
 rappel du vat exécuté pendant le bloc n'en reçoit rien). Seul le runtime en crée : la racine (tous
 les genres), donnée une seule fois et prise ici (Capability system, nil dans un vat), et des
 capacités atténuées (attenuateTo: #(#system …)), révocables (revoke). Les donner, c'est donner le
 droit : une facette (fichiers d'un répertoire…) en garde une et ne la montre pas."
Object subclass: Capability [
  | parent kinds revoked |
  System := nil.
  "variables partagées par tous les domaines (étape 6) : la capacité racine de l'hôte"
  Capability class >> sharedVariables [ ^#(#System) ]
  Capability class >> primSystem [ <primitive: #capabilitySystem> ^nil ]
  Capability class >> takeSystem [ System isNil ifTrue: [System := self primSystem]. ^System ]
  "la racine ; nil dans un processus d'un vat (même pour du code de l'hôte qu'il exécute)"
  Capability class >> system [ Processor activeProcess vat isNil ifFalse: [^nil]. ^System ]
  "une primitive refusée du genre kind serait-elle permise ici (hors d'un vat : oui ; dans un vat :
   sous un grant: qui la permet, au-dessus de tout code d'un vat) ? Une question, pour vérifier avant
   d'agir (prim 348)"
  Capability class >> isGranted: kind [ ^self primGranted: (self kindNames indexOf: kind) ]
  Capability class >> primGranted: k [ <primitive: #capabilityGranted> ^false ]
  "genres, dans l'ordre des bits (1 à 9) : la table vat-deny du runtime"
  Capability class >> kindNames [ ^#(#output #globals #compile #processes #heap #system #terminal #runtime #worlds) ]
  "masque des genres : un symbole ou une collection de symboles"
  Capability class >> maskFor: kindOrKinds [
    | m |
    m := 0.
    (kindOrKinds isSymbol ifTrue: [{kindOrKinds}] ifFalse: [kindOrKinds]) do: [:k | | i |
      i := self kindNames indexOf: k.
      i = 0 ifTrue: [^CapabilityError new signal: 'unknown capability kind: ' , k printString].
      m := m bitOr: (1 bitShift: i)].
    ^m
  ]
  "capacité qui ne permet que ces genres (et seulement ceux que celle-ci permet)"
  attenuateTo: kindOrKinds [ ^self primAttenuate: (Capability maskFor: kindOrKinds) ]
  primAttenuate: anInteger [ <primitive: #capabilityAttenuate> ^CapabilityError new signal: 'cannot attenuate a revoked capability' ]
  "plus aucun droit, pour elle et celles qui en viennent (pas la racine)"
  revoke [ <primitive: #capabilityRevoke> ^CapabilityError new signal: 'the root capability cannot be revoked' ]
  primMask [ <primitive: #capabilityMask> ^0 ]
  allows: kindOrKinds [ | m | m := Capability maskFor: kindOrKinds. ^(self primMask bitAnd: m) = m ]
  kinds [ ^Capability kindNames select: [:k | self allows: k] ]
  "aBlock évalué avec les droits de cette capacité (pour le code de confiance qu'il exécute, pas pour
   le code d'un vat) ; le cadre de cette méthode est le repère que cherche le runtime (prim 345, qui
   échoue toujours)"
  grant: aBlock [ <primitive: #capabilityGrant> ^aBlock value ]
  isRoot [ ^self == System ]
  isRevoked [ ^revoked == true or: [self primMask = 0] ]
  parent [ ^parent ]
  printOn: aStream [
    aStream nextPutAll: 'a Capability'.
    self isRoot ifTrue: [^aStream nextPutAll: ' (root)'].
    self isRevoked ifTrue: [^aStream nextPutAll: ' (revoked)'].
    aStream space; print: self kinds asArray
  ]
]

CompiledMethod extend [
  "code compilé pour un vat (contre sa table de symboles) : un grant: ne lui donne aucun droit"
  isVatCode [ <primitive: #compiledMethodIsVatCode> ^false ]
  primMarkVatCode [ <primitive: #compiledMethodMarkVatCode> ^self ]
  "profil des envois (JIT adaptatif) : nil si la méthode n'est pas traduite par le JIT des méthodes,
   sinon un élément par site d'envoi : #(pcDeReprise classesVues mégamorphe), classes vues par le
   chemin lent du cache en ligne (au plus 4 ; mégamorphe : plus de 4)"
  sendProfile [ <primitive: #compiledMethodSendProfile> ^nil ]
  "méthode optimisée qui remplace celle-ci pour les envois (StructureMirror>>linkOptimized:for:dependencies:), ou nil"
  optimizedVersion [ <primitive: #compiledMethodOptimizedVersion> ^nil ]
]

Eval [ Capability takeSystem ]

"Table de symboles d'un vat léger (vats légers, étape 4b ; st/24-vatsym.lisp) : les symboles globaux
 que le vat a reçus (imports, triés) et ses symboles privés (même texte qu'un symbole global, autre
 objet : un message dont le sélecteur est privé ne trouve aucune méthode du système). Seul le runtime
 la crée et la modifie (ni basicNew, ni copie, champs en lecture seule)."
Object subclass: VatSymbols [
  | imports privates count |
  "nouvelle table qui importe ces symboles globaux (prim 310)"
  VatSymbols class >> imports: anArray [ <primitive: #vatSymbolsImports> ^self error: 'VatSymbols imports: needs an Array of global symbols' ]
  "le symbole de ce texte pour le vat : importé, sinon privé (créé au premier besoin ; prim 311)"
  intern: aString [ <primitive: #vatSymbolsIntern> ^self error: 'VatSymbols intern: needs a String' ]
  imports [ ^imports copy ]
  privates [ ^privates copyFrom: 1 to: count ]
  isImported: aSymbol [ ^imports anySatisfy: [:s | s == aSymbol] ]
  "tout ce que cette table importe, aTable l'importe aussi (vat enfant)"
  isSubsetOf: aTable [ ^self == aTable or: [imports allSatisfy: [:s | aTable isImported: s]] ]
  printOn: aStream [
    aStream nextPutAll: 'a VatSymbols ('; print: imports size; nextPutAll: ' importés, ';
      print: count; nextPutAll: ' privés)'
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior BlockClosure Boolean CapabilityError Class CompiledMethod False
  Metaclass ModificationForbidden Object OrderedCollection Processor Smalltalk String StructureError Symbol
  Transcript True UndefinedObject WriteStream"
