"Vats (plan des vats, étape 1) : boucle d'événements par tours et promesses, à la E.

 Un vat = une file de tours servie par un seul processus (le processus des tours, créé au premier
 besoin). Un tour s'exécute jusqu'au bout ; pendant un tour, un envoi différé est seulement mis dans
 la file. Une VM a un vat (Vat local, aussi Vat current) ; une VM enfant (VmWorld) a le sien.

   p := obj eventual foo: x.          envoi différé à un objet proche : une Promise tout de suite
   p then: [:v | …] catch: [:e | …]   rappels, chacun dans un nouveau tour (même si p est déjà résolue)
   p bar                              un message à une promesse attend sa résolution, puis va à la
                                      valeur (une promesse aussi) ; à une promesse rompue : rompue
   (obj eventual foo) wait            la valeur (ou BrokenPromise) : **hors d'un tour seulement**
                                      (E strict : un tour ne bloque jamais, VatError sinon)
   r := PromiseResolver new.          promesse à résoudre soi-même : r promise, r resolve: v,
                                      r break: raison (une valeur promesse est suivie : chaînage)

 Une Promise n'a pas de superclasse : elle ne comprend que son protocole (then: catch: wait…, class
 == ~~ = hash identityHash isNil notNil yourself printString printOn: displayString printNl
 displayNl eventual) ; tout le reste est transmis. Pour savoir si un objet est une promesse sans
 lui envoyer de message : Promise isPromise: x. Ordre : les messages envoyés par une même référence
 (objet, EventualRef ou promesse) sont remis dans l'ordre d'envoi."

Error subclass: VatError [ ]

"promesse rompue : wait la signale ; reason = la raison (une exception, ou un objet quelconque)"
Error subclass: BrokenPromise [
  | reason |
  reason [ ^reason ]
  reason: r [ reason := r ]
  description [
    ^'broken promise: ' , ((reason isKindOf: Exception) ifTrue: [reason messageText printString] ifFalse: [reason printString])
  ]
]

Error subclass: PromiseTimeout [ ]

Object subclass: Vat [
  | queue process turns running errorHandler props |
  Local := nil.
  RemoteRefClass := nil.
  Vat class >> remoteRefClass: aClass [ RemoteRefClass := aClass ]
  "le vat de cette VM"
  Vat class >> local [ Local isNil ifTrue: [Local := self new]. ^Local ]
  Vat class >> current [ ^self local ]
  "après la copie de la VM (VmWorld) : le processus des tours n'existe plus dans la copie (file
   vidée ; les réglages — racine, registre de copie — sont gardés)"
  Vat class >> resetAfterCopy [ Local isNil ifFalse: [Local resetProcess] ]
  resetProcess [ queue := SharedQueue new. process := nil. running := false. turns := 0 ]
  Vat class >> new [ ^self basicNew initVat ]
  initVat [ queue := SharedQueue new. turns := 0. running := false ]
  "un tour à faire (aBlock sans argument), à la fin de la file"
  enqueue: aBlock [
    process isNil ifTrue: [self startProcess].
    queue nextPut: aBlock
  ]
  startProcess [
    process := [self loop] newProcess.
    process name: 'vat'.
    process priority: Processor userSchedulingPriority.
    process resume
  ]
  loop [
    | b |
    [true] whileTrue: [
      b := queue next.
      running := true.
      [b value] on: Error do: [:e | self noteError: e].
      running := false.
      turns := turns + 1]
  ]
  "erreur d'un tour qui n'est rattrapée par personne (envoi sans réponse) : au gestionnaire, sinon
   rien (une promesse rompue la porte déjà quand il y en a une)"
  noteError: e [ errorHandler isNil ifFalse: [errorHandler value: e] ]
  onError: aBlock [ errorHandler := aBlock ]
  "le processus actif est-il celui des tours ?"
  isInTurn [ ^process notNil and: [Processor activeProcess == process] ]
  turnCount [ ^turns ]
  process [ ^process ]
  "hors d'un tour : attend que la file soit vide et qu'aucun tour ne tourne (tests)"
  waitIdle [
    self isInTurn ifTrue: [^VatError signal: 'waitIdle inside a turn'].
    [queue isEmpty and: [running not]] whileFalse: [(Delay forMilliseconds: 1) wait]
  ]
  "envoi différé : le message est remis à target dans un tour ; promesse du résultat"
  send: selector arguments: args to: target [
    | r |
    "référence lointaine (89-vatlink.st) : envoi par sa connexion"
    (RemoteRefClass notNil and: [target class == RemoteRefClass]) ifTrue: [
      ^target farDeliver: selector arguments: args].
    r := PromiseResolver new.
    (Promise isPromise: target) ifTrue: [
      target promiseState pipe: selector arguments: args resolver: r.
      ^r promise].
    self enqueue: [r resolveBy: [target perform: selector withArguments: args]].
    ^r promise
  ]
  propertyAt: k [ ^props isNil ifTrue: [nil] ifFalse: [props at: k ifAbsent: [nil]] ]
  propertyAt: k put: v [ props isNil ifTrue: [props := IdentityDictionary new]. ^props at: k put: v ]
  printOn: aStream [ aStream nextPutAll: 'a Vat ('; print: turns; nextPutAll: ' tours)' ]
]

"état d'une promesse : #pending, #fulfilled (value), #broken (reason) ; en attente : rappels et
 messages à remettre (dans l'ordre)"
Object subclass: PromiseState [
  | state value waiting promise waiters remote |
  PromiseState class >> for: aPromise [ ^self new setPromise: aPromise ]
  setPromise: p [ promise := p. state := #pending. waiting := OrderedCollection new ]
  state [ ^state ]
  value [ ^value ]
  isPending [ ^state == #pending ]
  "une action à faire à la résolution : aBlock value: self (dans un tour)"
  whenDone: aBlock [
    (Smalltalk withoutInterrupts: [state == #pending ifTrue: [waiting add: aBlock]. state == #pending])
      ifFalse: [Vat current enqueue: [aBlock value: self]]
  ]
  "réponse d'une question lointaine (89-vatlink.st) : {connexion. numéro} tant qu'elle attend"
  remote [ ^remote ]
  remote: anArray [ remote := anArray ]
  "message à la promesse : vers la réponse lointaine si elle attend encore (pipelining), sinon à la
   résolution"
  pipe: selector arguments: args resolver: r [
    remote notNil ifTrue: [^(remote at: 1) pipelineFrom: self selector: selector arguments: args resolver: r].
    self queue: selector arguments: args resolver: r
  ]
  queue: selector arguments: args resolver: r [
    self whenDone: [:st |
      st state == #fulfilled
        ifTrue: [r resolve: (Vat current send: selector arguments: args to: st value)]
        ifFalse: [r break: st value]]
  ]
  settle: s with: v [
    | w ws |
    w := Smalltalk withoutInterrupts: [
      state == #pending
        ifTrue: [state := s. value := v. remote := nil. ws := waiters. waiters := nil. w := waiting. waiting := nil. w]
        ifFalse: [nil]].
    w isNil ifTrue: [^false].
    w do: [:b | Vat current enqueue: [b value: self]].
    ws isNil ifFalse: [ws do: [:sem | sem signal]].
    ^true
  ]
  "sémaphore signalé à la résolution (un par processus qui attend) ; nil si déjà résolue"
  addWaiter [
    | sem |
    sem := Semaphore new.
    ^Smalltalk withoutInterrupts: [
      state == #pending
        ifTrue: [waiters isNil ifTrue: [waiters := OrderedCollection new]. waiters add: sem. sem]
        ifFalse: [nil]]
  ]
]

"promesse (sans superclasse : voir le commentaire du fichier)"
Object subclass: Promise [
  | promiseState |
  Promise class >> new [ ^self basicNew setPromiseState ]
  Promise class >> isPromise: x [ ^x class == Promise ]
  "promesse déjà tenue / rompue"
  Promise class >> fulfilled: v [ | r | r := PromiseResolver new. r resolve: v. ^r promise ]
  Promise class >> broken: reason [ | r | r := PromiseResolver new. r break: reason. ^r promise ]
  "promesse de tous les résultats (Array dans l'ordre), rompue à la première rompue"
  Promise class >> all: promises [
    | r results left |
    r := PromiseResolver new.
    results := Array new: promises size.
    left := promises size.
    left = 0 ifTrue: [r resolve: results. ^r promise].
    promises doWithIndex: [:p :i |
      (Promise isPromise: p)
        ifTrue: [p then: [:v | results at: i put: v. left := left - 1. left = 0 ifTrue: [r resolve: results]]
                 catch: [:e | r break: e]]
        ifFalse: [results at: i put: p. left := left - 1. left = 0 ifTrue: [r resolve: results]]].
    ^r promise
  ]
  setPromiseState [ promiseState := PromiseState for: self ]
  promiseState [ ^promiseState ]
  class [ <primitive: 21> ]
  identityHash [ <primitive: 97> ]
  ~~ x [ ^(self == x) == false ]
  = x [ ^self == x ]
  hash [ ^self identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^self ]
  eventual [ ^self ]
  "prédicats de type : une promesse (une référence) n'est ni un nombre ni une chaîne (réponse
   locale : sinon le repli de 3 + p recevrait une promesse au lieu d'un booléen)"
  isNumber [ ^false ]
  isInteger [ ^false ]
  isString [ ^false ]
  isSymbol [ ^false ]
  isCharacter [ ^false ]
  isArray [ ^false ]
  isFloat [ ^false ]
  isClass [ ^false ]
  isBlock [ ^false ]
  isKindOf: aClass [ ^self class == aClass ]
  isMemberOf: aClass [ ^self class == aClass ]
  respondsTo: aSymbol [ ^self class canUnderstand: aSymbol ]
  "champs pour l'inspecteur (sans rien transmettre)"
  inspectorFields [
    ^{Association key: 'état' value: promiseState state.
      Association key: (promiseState state == #broken ifTrue: ['raison'] ifFalse: ['valeur']) value: promiseState value.
      Association key: 'question lointaine' value: (promiseState remote isNil ifTrue: [nil] ifFalse: [promiseState remote at: 2])}
  ]
  isPending [ ^promiseState isPending ]
  isResolved [ ^promiseState isPending not ]
  isFulfilled [ ^promiseState state == #fulfilled ]
  isBroken [ ^promiseState state == #broken ]
  "valeur d'une promesse tenue, raison d'une promesse rompue (nil sinon)"
  value [ ^self isFulfilled ifTrue: [promiseState value] ifFalse: [nil] ]
  reason [ ^self isBroken ifTrue: [promiseState value] ifFalse: [nil] ]
  printOn: aStream [
    aStream nextPutAll: 'a Promise ('.
    promiseState state == #pending ifTrue: [aStream nextPutAll: 'pending'].
    promiseState state == #fulfilled ifTrue: [aStream nextPutAll: 'fulfilled: '. promiseState value printOn: aStream].
    promiseState state == #broken ifTrue: [aStream nextPutAll: 'broken: '.
      (promiseState value isKindOf: Exception)
        ifTrue: [aStream print: promiseState value messageText]
        ifFalse: [promiseState value printOn: aStream]].
    aStream nextPut: $)
  ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  printNl [ Transcript showCr: self printString ]
  displayNl [ Transcript showCr: self printString ]
  "rappels (chacun dans un nouveau tour) : promesse de leur résultat"
  then: okBlock catch: errBlock [
    | r |
    r := PromiseResolver new.
    promiseState whenDone: [:st |
      st state == #fulfilled
        ifTrue: [okBlock isNil ifTrue: [r resolve: st value] ifFalse: [r resolveBy: [okBlock value: st value]]]
        ifFalse: [errBlock isNil ifTrue: [r break: st value] ifFalse: [r resolveBy: [errBlock value: st value]]]].
    ^r promise
  ]
  then: okBlock [ ^self then: okBlock catch: nil ]
  catch: errBlock [ ^self then: nil catch: errBlock ]
  "à la résolution (tenue ou rompue) : aBlock value: la promesse ; promesse de son résultat"
  whenResolved: aBlock [
    | r |
    r := PromiseResolver new.
    promiseState whenDone: [:st | r resolveBy: [aBlock value: self]].
    ^r promise
  ]
  "attente (hors d'un tour : E strict) ; la valeur, ou BrokenPromise"
  wait [ ^self waitMs: nil ]
  waitMs: ms [
    | sem t |
    Vat current isInTurn ifTrue: [^VatError signal: 'wait inside a turn (use then:)'].
    sem := promiseState addWaiter.
    sem isNil ifFalse: [
      ms isNil
        ifTrue: [[promiseState isPending] whileTrue: [sem wait]]
        ifFalse: [
          t := Delay millisecondClock + ms.
          [promiseState isPending and: [Delay millisecondClock < t]] whileTrue: [
            sem waitTimeoutMs: (t - Delay millisecondClock max: 1)].
          promiseState isPending ifTrue: [^PromiseTimeout signal: 'promise not resolved after ' , ms printString , ' ms']]].
    promiseState state == #broken ifTrue: [^BrokenPromise new reason: promiseState value; signal].
    ^promiseState value
  ]
  "tout autre message : envoi différé à la résolution"
  doesNotUnderstand: aMessage [ ^Vat current send: aMessage selector arguments: aMessage arguments to: self ]
]
Eval [ Promise instVarAt: 1 put: nil ]

"résolveur d'une promesse (une seule résolution compte)"
Object subclass: PromiseResolver [
  | promise |
  PromiseResolver class >> new [ ^self basicNew setPromise: Promise new ]
  setPromise: p [ promise := p ]
  promise [ ^promise ]
  isDone [ ^promise isResolved ]
  "v peut être une promesse : celle-ci suit sa résolution"
  resolve: v [
    (Promise isPromise: v) ifTrue: [
      v == promise ifTrue: [^self break: (VatError new messageText: 'promise resolved with itself')].
      ^v promiseState whenDone: [:st | promise promiseState settle: st state with: st value]].
    ^promise promiseState settle: #fulfilled with: v
  ]
  break: reason [ ^promise promiseState settle: #broken with: reason ]
  "valeur du bloc, ou rompue par son erreur"
  resolveBy: aBlock [
    | v |
    v := [aBlock value] on: Error do: [:e | ^self break: e].
    ^self resolve: v
  ]
]

"envoi différé à un objet proche : obj eventual foo: x"
Object subclass: EventualRef [
  | target |
  EventualRef class >> on: anObject [ ^self basicNew setTarget: anObject ]
  setTarget: anObject [ target := anObject ]
  class [ <primitive: 21> ]
  identityHash [ <primitive: 97> ]
  isKindOf: aClass [ ^self class == aClass ]
  isNumber [ ^false ]
  isString [ ^false ]
  printOn: aStream [ aStream nextPutAll: 'eventual '. target printOn: aStream ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  doesNotUnderstand: aMessage [ ^Vat current send: aMessage selector arguments: aMessage arguments to: target ]
]
Eval [ EventualRef instVarAt: 1 put: nil ]

Object extend [ eventual [ ^EventualRef on: self ] ]
