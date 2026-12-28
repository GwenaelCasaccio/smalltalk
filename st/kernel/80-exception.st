"Noyau : exceptions. `on:do:` est un cadre repéré par la primitive 120,
 `ensure:`/`ifCurtailed:` par 123/124 ; le déroulement (return:, retry, resume:) est fait par
 `unwindTo:value:` qui exécute les blocs ensure: puis rend la valeur au cadre cible (primitive 122)."

Object extend [
  primContext [ <primitive: #objectContext> ^nil ]
]

Context extend [
  "exécute les blocs ensure:/ifCurtailed: en attente, de self jusqu'à target exclu (nil = toute la pile)"
  runUnwindBlocksTo: target [
    | c |
    c := self.
    [c == target or: [c isNil]] whileFalse: [
      ((c method primitive = 123 or: [c method primitive = 124]) and: [(c basicAt: 3) ~~ true])
        ifTrue: [c basicAt: 3 put: true. (c basicAt: 1) value].
      c := c sender]
  ]
  sender [ ^sender ]
  method [ ^method ]
  receiver [ ^receiver ]
  primUnwindValue: v [ <primitive: #contextUnwindValue> ^self error: 'cannot unwind' ]
  "retour non local (opcode RETURN_HOME) quand des blocs ensure:/ifCurtailed: séparent le bloc de
   sa méthode (self) : ils sont exécutés, puis self rend aValue"
  nonLocalReturn: aValue [
    self primContext sender runUnwindBlocksTo: self.
    self primReturnValue: aValue
  ]
  primReturnValue: v [ <primitive: #contextReturnValue> ^self error: 'cannot return' ]
  "retour non local d'un bloc (self) dont la méthode a déjà rendu sa valeur (ou tourne dans un autre
   processus) : erreur ; reprise, sa valeur est rendue par le bloc"
  cannotReturn: aValue [ ^BlockCannotReturn new result: aValue; context: self; signal ]
]

CompiledMethod extend [
  primitive [ ^primitive ]
]

Eval [ RetryToken := Object new ]

Object subclass: Exception [
  | messageText handler signalCtx |
  Exception class >> new [ ^self basicNew ]
  Exception class >> signal [ ^self new signal ]
  Exception class >> signal: aString [ ^self new signal: aString ]
  Exception class >> handles: anException [ ^anException isKindOf: self ]
  Exception class >> , other [ ^ExceptionSet new add: self; add: other; yourself ]

  messageText [ ^messageText ifNil: [self description] ]
  messageText: aString [ messageText := aString ]
  description [ ^'An exception has occurred' ]
  isResumable [ ^true ]
  signal: aString [ messageText := aString. ^self signal ]
  signal [ ^self signalFrom: self primContext sender ]

  signalFrom: startCtx [
    | h |
    signalCtx := self primContext.
    h := self findHandlerFrom: startCtx.
    h isNil ifTrue: [^self noHandler].
    handler := h.
    h basicAt: 3 put: true.
    ^self return: (self runHandler: (h basicAt: 2))
  ]
  runHandler: aBlock [ ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: self] ]
  findHandlerFrom: startCtx [
    | c |
    c := startCtx.
    [c isNil] whileFalse: [
      (c method primitive = 120 and: [(c basicAt: 3) ~~ true and: [(c basicAt: 1) handles: self]])
        ifTrue: [^c].
      c := c sender].
    ^nil
  ]
  "sans gestionnaire : l'action par défaut ; une Error dans un processus d'un vat léger (créé par son
   code, hors de ses tours) ne doit pas arrêter toute la VM : elle va au gestionnaire d'erreurs du
   vat (Vat>>onError:) et seul ce processus se termine. De même pour tout autre processus que le
   principal ([ … ] fork) : débogueur si le bureau tourne, sinon message et pile au Transcript, et
   seul ce processus se termine ; une erreur du processus principal reste fatale (code de sortie
   d'un script), et toute erreur non rattrapée d'un conteneur aussi (son hôte en lit la cause :
   deathReason, deathDetail)"
  noHandler [
    | p |
    p := Processor activeProcess.
    ((self isKindOf: Error) and: [p vat notNil and: [p vat isLight]]) ifTrue: [
      p vat noteError: self.
      ^p terminate].
    ((self isKindOf: Error) and: [p isMain not and: [p vat isNil and: [self inContainer not]]]) ifTrue: [
      self reportUnhandledIn: p.
      ^p terminate].
    ^self defaultAction
  ]
  inContainer [ | w | w := Smalltalk at: #VmWorld ifAbsent: [nil]. ^w notNil and: [w isChild] ]
  "erreur non rattrapée d'un processus qui n'est pas le principal : le débogueur (il ne revient que
   pour abandonner) ou, sans bureau, le message et la pile au Transcript du processus"
  reportUnhandledIn: aProcess [
    | d |
    d := Smalltalk at: #Debugger ifAbsent: [nil].
    (d notNil and: [d canDebug]) ifTrue: [d handle: self. ^self].
    [| t |
      t := [self messageText] on: Error do: [:x | nil].
      (t isNil or: [t isEmpty]) ifTrue: [t := self class name asString].
      Transcript showCr: 'Erreur non rattrapée dans '
        , (aProcess name isNil ifTrue: [aProcess printString] ifFalse: ['le processus ' , aProcess name]) , ' : ' , t.
      (self respondsTo: #debugFrames) ifTrue: [
        self debugFrames do: [:f | Transcript showCr: '  ' , f label , ' ligne ' , f currentLine printString]].
      Transcript showCr: '  (processus terminé)']
      on: Error do: [:x | nil]
  ]
  defaultAction [ ^self primError: self messageText ]

  return: aValue [
    handler isNil ifTrue: [^self error: 'exception was not signaled'].
    self unwindTo: handler value: aValue
  ]
  return [ ^self return: nil ]
  retry [ ^self return: RetryToken ]
  "reprise d'une exception non reprenable : IllegalResumeAttempt, une erreur ordinaire signalée
   depuis le gestionnaire (un gestionnaire englobant la rattrape ; sans gestionnaire : comme toute
   erreur, fatale seulement dans le processus principal)"
  resume: aValue [
    self isResumable ifFalse: [^IllegalResumeAttempt new exception: self; signal: 'Exception was not resumable'].
    handler basicAt: 3 put: false.
    self unwindTo: signalCtx value: aValue
  ]
  resume [ ^self resume: nil ]
  outer [
    | h s v |
    h := handler. s := signalCtx.
    v := self signalFrom: h sender.
    handler := h. signalCtx := s.
    ^v
  ]
  pass [ ^self return: self outer ]
  signalerContext [ ^signalCtx ]

  unwindTo: target value: aValue [
    | c found |
    c := self primContext.
    found := false.
    [c isNil or: [found]] whileFalse: [
      c == target ifTrue: [found := true] ifFalse: [c := c sender]].
    found ifFalse: [^self primError: 'cannot unwind: the context is no longer active'].
    self primContext runUnwindBlocksTo: target.
    target primUnwindValue: aValue
  ]
]

Exception subclass: Error [
  isResumable [ ^false ]
]

Exception subclass: Warning [
  defaultAction [
    Transcript showCr: 'Warning: ' , self messageText.
    ^nil
  ]
]

Error subclass: ArithmeticError [ description [ ^'Arithmetic error' ] ]
ArithmeticError subclass: ZeroDivide [ description [ ^'division by zero' ] ]
Error subclass: IndexOutOfRange [ description [ ^'Index out of range' ] ]
"écriture dans un objet gelé (méthode installée, ses bytecodes, ses littéraux : 22-verify.lisp)"
Error subclass: StructureError [ ]
"refus d'une capacité (10-object.st : Capability)"
Error subclass: CapabilityError [ ]
Error subclass: ModificationForbidden [ description [ ^'cannot modify a read-only object' ] ]
"méthode refusée par le vérificateur à l'installation ou à l'exécution (22-verify.lisp)"
Error subclass: InvalidMethod [ description [ ^'invalid method' ] ]
"saut conditionnel compilé en ligne (ifTrue:, ifFalse:, and:, or:, whileTrue:…) sur une valeur qui
 n'est pas un booléen (Object>>mustBeBoolean, envoyé par le runtime) : erreur ordinaire, reprenable ;
 resume: true ou resume: false continue le calcul ; object = la valeur"
Error subclass: NonBooleanReceiver [
  | object |
  NonBooleanReceiver class >> signalOn: anObject named: aString [
    ^(self new object: anObject) signal: 'non-boolean receiver: ' , aString
  ]
  object [ ^object ]
  object: anObject [ object := anObject ]
  description [ ^'non-boolean receiver' ]
  isResumable [ ^true ]
]
Object extend [
  mustBeBoolean [ ^NonBooleanReceiver signalOn: self named: self class name ]
]

Error subclass: BlockCannotReturn [
  | result context |
  result [ ^result ]
  result: anObject [ result := anObject ]
  context [ ^context ]
  context: aContext [ context := aContext ]
  description [ ^'non-local return from a dead method context' ]
  isResumable [ ^true ]
]
Error subclass: NotFound [ description [ ^'Object not found' ] ]
"resume: sur une exception qui n'est pas reprenable ; exception = celle qu'on voulait reprendre"
Error subclass: IllegalResumeAttempt [
  | exception |
  exception [ ^exception ]
  exception: anException [ exception := anException ]
  description [ ^'Exception was not resumable' ]
]

Error subclass: MessageNotUnderstood [
  | message receiver |
  message [ ^message ]
  receiver [ ^receiver ]
  message: m receiver: r [ message := m. receiver := r ]
  isResumable [ ^true ]
  description [ ^'doesNotUnderstand: ' , message selector ]
  defaultAction [ ^receiver primDnu: message ]
  return: aValue [ ^super return: aValue ]
]

Process extend [
  "termine le processus après avoir exécuté ses blocs ensure:/ifCurtailed:. Pour un autre
   processus, ils s'exécutent dans son propre contexte : il est réveillé (au moins à la priorité
   de l'appelant), déroule sa pile puis se termine ; terminate rend la main ensuite."
  terminate [
    | sem |
    self isTerminated ifTrue: [^self].
    self isMain ifTrue: [^self error: 'cannot terminate the main process'].
    self == Processor activeProcess ifTrue: [^self terminateActive].
    "attend la fin du déroulement (même si une tranche de temps rend la main entre-temps) ; le test
     et la préparation sans interruption : fini entre les deux (un minuteur de waitTimeoutMs:),
     il n'y a plus rien à faire"
    sem := Semaphore new.
    (Smalltalk withoutInterrupts: [
      self isTerminated
        ifTrue: [false]
        ifFalse: [onTerminated := sem. self primPrepareTermination. true]]) ifFalse: [^self].
    sem wait
  ]
  "lève anException dans le processus, au point où il en est (immédiatement s'il est actif) ;
   s'il attendait un sémaphore, son wait se termine sans signal ; suspendu, il la lèvera à sa
   reprise. Si l'exception est reprise (resume), le processus continue là où il était."
  signal: anException [
    self isTerminated ifTrue: [^self].
    self == Processor activeProcess ifTrue: [^anException signal].
    self primInject: [anException signal]
  ]
  primInject: aBlock [ <primitive: #processInject> ^self error: 'cannot inject into this process' ]
  "exécuté par le processus lui-même"
  terminateActive [
    self primContext sender runUnwindBlocksTo: nil.
    onTerminated isNil ifFalse: [onTerminated signal].
    self primTerminate
  ]
]

Object subclass: ExceptionSet [
  | items |
  "le nil (épique #280) : items est créée par le constructeur, pas au premier add: (sans quoi
   ExceptionSet new handles: e envoyait anySatisfy: à nil)"
  ExceptionSet class >> new [ ^super new init ]
  init [ items := OrderedCollection new ]
  add: c [ items add: c ]
  , other [ self add: other. ^self ]
  handles: anException [ ^items anySatisfy: [:c | c handles: anException] ]
]

Object extend [
  error: aString [ ^Error new signal: aString ]
  doesNotUnderstand: aMessage [
    ^MessageNotUnderstood new message: aMessage receiver: self; signal
  ]
]

Integer extend [
  divError: other [
    other = 0 ifTrue: [^ZeroDivide new signal: 'division by zero'].
    ^self arithError: other
  ]
]

Object extend [
  checkIndex: index [
    ^IndexOutOfRange new signal: 'Index value ' , index printString , ' out of range: only ' , self basicSize printString , ' elements'
  ]
]

OrderedCollection extend [
  checkIndex: index [
    ^IndexOutOfRange new signal: 'Index value ' , index printString , ' out of range: only ' , self size printString , ' elements'
  ]
]

BlockClosure extend [
  on: exceptionClass do: handlerBlock [
    | r |
    r := RetryToken.
    [r == RetryToken] whileTrue: [r := self onDo: exceptionClass handler: handlerBlock].
    ^r
  ]
  onDo: exceptionClass handler: handlerBlock [
    <primitive: #blockClosureOnDoHandler>
    | active |
    ^self value
  ]
  ensure: aBlock [
    <primitive: #blockClosureEnsure>
    | result done |
    done := false.
    result := self value.
    done := true.
    aBlock value.
    ^result
  ]
  ifCurtailed: aBlock [
    <primitive: #blockClosureIfCurtailed>
    | result done |
    done := false.
    result := self value.
    done := true.
    ^result
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: BlockClosure CompiledMethod Context Integer Object OrderedCollection Process Processor RetryToken
  Semaphore Smalltalk Transcript"
