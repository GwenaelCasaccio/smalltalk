"Stubs et espions sur de vrais objets (plan des tests, étape 5) : une méthode d'une classe (ou d'un
 seul objet) remplacée le temps d'un test, puis rétablie (TestCase>>addCleanup:, même après un
 échec ou un délai dépassé) ; globales remplacées. La méthode installée est une copie d'une méthode
 modèle (une par nombre d'arguments, 0 à 6) : rien n'est compilé ni noté dans le journal des
 modifications ; elle retrouve son stub par son propre objet méthode. La méthode d'origine reste
 appelable sous un alias (espion, autres instances).
 Limites : les envois compilés en ligne (ifTrue:, whileTrue:, and:, ==…) et le chemin rapide des
 opérations arithmétiques sur les SmallIntegers (+ - < > <= >= = ~= *) ne passent pas par les
 méthodes ; ne pas remplacer ce dont le framework se sert (perform:withArguments:, primContext,
 Transcript…)."

"méthodes modèles : copiées et installées sous le sélecteur remplacé"
Object subclass: MethodStubTemplates [
  xunitStub0 [ ^MethodStub dispatch: self primContext method receiver: self arguments: #() ]
  xunitStub1: a [ ^MethodStub dispatch: self primContext method receiver: self arguments: {a} ]
  xunitStub2: a with: b [ ^MethodStub dispatch: self primContext method receiver: self arguments: {a. b} ]
  xunitStub3: a with: b with: c [ ^MethodStub dispatch: self primContext method receiver: self arguments: {a. b. c} ]
  xunitStub4: a with: b with: c with: d [ ^MethodStub dispatch: self primContext method receiver: self arguments: {a. b. c. d} ]
  xunitStub5: a with: b with: c with: d with: e [ ^MethodStub dispatch: self primContext method receiver: self arguments: {a. b. c. d. e} ]
  xunitStub6: a with: b with: c with: d with: e with: f [ ^MethodStub dispatch: self primContext method receiver: self arguments: {a. b. c. d. e. f} ]
]

"une méthode remplacée : classe, sélecteur, objet visé (nil : toutes les instances), action (nil :
 espion, la méthode d'origine répond), appels reçus (receveur, arguments)"
Object subclass: MethodStub [
  | target selector instance action original hadOwn alias installed calls |
  Active := nil.
  Counter := 0.
  MethodStub class >> isTestFramework [ ^true ]
  "appelé par la méthode installée"
  MethodStub class >> dispatch: aMethod receiver: anObject arguments: anArray [
    | s |
    s := Active isNil ifTrue: [nil] ifFalse: [Active at: aMethod ifAbsent: [nil]].
    s isNil ifTrue: [^anObject error: 'méthode remplacée par un test qui n''est plus actif'].
    ^s call: anObject arguments: anArray
  ]
  MethodStub class >> on: aClass selector: aSymbol instance: anObject action: aBlock [
    ^self new setTarget: aClass selector: aSymbol instance: anObject action: aBlock
  ]
  MethodStub class >> lookup: aSymbol in: aClass [
    | c |
    c := aClass.
    [c notNil] whileTrue: [(c ownMethodAt: aSymbol) ifNotNil: [:m | ^m]. c := c superclass].
    ^nil
  ]
  MethodStub class >> templateFor: n [
    ^MethodStubTemplates ownMethodAt: (#(#xunitStub0 #xunitStub1: #xunitStub2:with: #xunitStub3:with:with: #xunitStub4:with:with:with:
      #xunitStub5:with:with:with:with: #xunitStub6:with:with:with:with:with:) at: n + 1)
  ]
  "sélecteur de l'alias de la méthode d'origine (même nombre d'arguments)"
  MethodStub class >> aliasFor: aSymbol [
    | n s |
    n := aSymbol numArgs.
    Counter := Counter + 1.
    s := 'xunitOriginal' , Counter printString.
    n > 0 ifTrue: [s := s , ':'. 2 to: n do: [:i | s := s , 'with:']].
    ^s asSymbol
  ]

  setTarget: aClass selector: aSymbol instance: anObject action: aBlock [
    target := aClass. selector := aSymbol. instance := anObject. action := aBlock.
    calls := OrderedCollection new
  ]
  target [ ^target ]
  selector [ ^selector ]
  isInstalled [ ^installed notNil ]
  "--- appels reçus : Array {receveur. arguments}"
  calls [ ^calls ]
  callCount [ ^calls size ]
  wasCalled [ ^calls notEmpty ]
  lastArguments [ ^calls isEmpty ifTrue: [nil] ifFalse: [calls last at: 2] ]
  argumentsOfCall: i [ ^(calls at: i) at: 2 ]
  "--- pose et retrait"
  install [
    | n m |
    n := selector numArgs.
    n > 6 ifTrue: [^self error: 'au plus 6 arguments pour un stub'].
    original := MethodStub lookup: selector in: target.
    hadOwn := (target ownMethodAt: selector) notNil.
    original isNil ifFalse: [
      alias := MethodStub aliasFor: selector.
      target primInstall: original selector: alias].
    m := (MethodStub templateFor: n) shallowCopy.
    "sélecteur, classe, et pas de code du JIT des méthodes partagé avec le modèle"
    m instVarAt: 6 put: selector.
    m instVarAt: 7 put: target.
    m instVarAt: 12 put: nil.
    Active isNil ifTrue: [Active := IdentityDictionary new].
    Active at: m put: self.
    target primInstall: m selector: selector.
    installed := m
  ]
  uninstall [
    installed isNil ifTrue: [^self].
    hadOwn ifTrue: [target primInstall: (target ownMethodAt: alias) selector: selector] ifFalse: [target primRemoveSelector: selector].
    alias isNil ifFalse: [target primRemoveSelector: alias].
    Active removeKey: installed ifAbsent: [nil].
    installed := nil
  ]
  "--- appel"
  call: anObject arguments: anArray [
    (instance notNil and: [(instance == anObject) not]) ifTrue: [^self callOriginal: anObject arguments: anArray].
    calls add: (Array with: anObject with: anArray).
    action isNil ifTrue: [^self callOriginal: anObject arguments: anArray].
    action numArgs = 0 ifTrue: [^action value].
    action numArgs = anArray size ifTrue: [^action valueWithArguments: anArray].
    ^action valueWithArguments: (Array with: anObject) , anArray
  ]
  callOriginal: anObject arguments: anArray [
    alias isNil ifTrue: [^anObject error: 'pas de méthode d''origine pour ' , selector printString].
    ^anObject perform: alias withArguments: anArray
  ]
  printOn: aStream [ aStream nextPutAll: 'a MethodStub('; print: target; nextPutAll: '>>'; nextPutAll: selector; nextPutAll: ')' ]
]

TestCase extend [
  "--- méthodes remplacées le temps du test. Cible : une classe (toutes ses instances ; `Date
   class` pour une méthode de classe) ou un objet (lui seul). Action : bloc sans argument, avec
   les arguments du message, ou avec le receveur puis les arguments"
  stub: aTarget selector: aSymbol answer: aValue [ ^self stub: aTarget selector: aSymbol do: [aValue] ]
  stub: aTarget selector: aSymbol do: aBlock [
    | n |
    n := aSymbol numArgs.
    (aBlock numArgs = 0 or: [aBlock numArgs = n or: [aBlock numArgs = (n + 1)]]) ifFalse: [
      ^self fail: 'le bloc de stub: doit avoir 0, ' , n printString , ' ou ' , (n + 1) printString , ' arguments'].
    ^self installStub: aTarget selector: aSymbol action: aBlock
  ]
  stub: aTarget selector: aSymbol raise: anException [ ^self stub: aTarget selector: aSymbol do: [anException signal] ]
  "espion : la méthode d'origine répond, les appels sont notés"
  spy: aTarget selector: aSymbol [ ^self installStub: aTarget selector: aSymbol action: nil ]
  installStub: aTarget selector: aSymbol action: aBlock [
    | s isClass |
    isClass := aTarget isKindOf: Behavior.
    s := MethodStub on: (isClass ifTrue: [aTarget] ifFalse: [aTarget class]) selector: aSymbol
      instance: (isClass ifTrue: [nil] ifFalse: [aTarget]) action: aBlock.
    s install.
    self addCleanup: [s uninstall].
    ^s
  ]
  "--- globales remplacées le temps du test (rétablies, ou retirées si elles n'existaient pas)"
  replaceGlobal: aName with: aValue [
    | key had old |
    key := aName asSymbol.
    had := Smalltalk includesKey: key.
    old := Smalltalk at: key ifAbsent: [nil].
    Smalltalk at: key put: aValue.
    self addCleanup: [had ifTrue: [Smalltalk at: key put: old] ifFalse: [Smalltalk removeKey: key]].
    ^aValue
  ]
  "jour courant (Date today) le temps du test"
  stubToday: aDate [ ^self stub: Date class selector: #today answer: aDate ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Date IdentityDictionary Object OrderedCollection Smalltalk TestCase"
