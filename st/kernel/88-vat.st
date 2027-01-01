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

DomainError subclass: VatError [ ]
"un quota d'un vat léger dépassé (processus, messages en attente, mémoire)"
VatError subclass: VatQuotaError [ ]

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

"le vat d'une référence n'existe plus (lien fermé, vat léger arrêté)"
DomainError subclass: VatGone [ description [ ^'vat gone (link closed)' ] ]

Object subclass: Vat [
  | symbols queue process turns running errorHandler props name exports dead brokenWatchers view gcWork |
  Local := nil.
  RemoteRefClass := nil.
  "vats dont la mémoire retenue est surveillée (maxMemory:), processus de la garde, période (ms)"
  Watched := nil.
  WatchProcess := nil.
  LastCheckMs := nil.
  MemoryCheckShare := 10.
  MemoryCheckMs := 500.
  "variables partagées par tous les domaines (étape 6) : les vats de l'hôte et leur surveillance"
  Vat class >> sharedVariables [ ^#(#Local #Watched #WatchProcess #LastCheckMs #MemoryCheckMs #MemoryCheckShare #RemoteRefClass) ]
  Vat class >> remoteRefClass: aClass [ RemoteRefClass := aClass ]
  "le vat de cette VM (son processus des tours est lancé tout de suite : il appartient à l'hôte)"
  Vat class >> local [ Local isNil ifTrue: [Local := self new. Local startProcess]. ^Local ]
  "le vat du processus actif : le champ vat du processus (posé pour le processus des tours d'un vat
   léger, hérité par les processus qu'il crée, en lecture seule), sinon le vat de la VM"
  Vat class >> current [ | v | v := Processor activeProcess vat. v == nil ifTrue: [^self local]. ^v ]
  "vat léger : même VM et même tas, sa file de tours et son processus à lui (étape 3 des vats légers)"
  Vat class >> light [ ^self light: nil ]
  "vue par défaut : VatView standard depuis l'hôte ; depuis un vat, tout ce que sa vue exporte (un
   vat enfant n'a jamais plus que son parent)"
  Vat class >> light: aName [
    | p |
    p := Processor activeProcess vat.
    ^self light: aName view: ((p isNil or: [p view isNil]) ifTrue: [VatView standard] ifFalse: [p view childView])
  ]
  "vat léger pour du code de l'hôte (une application du bureau placée dans un vat : plan des
   applications en vats légers, étape 4) : primitives d'autorité refusées, quotas, arrêt, comme un
   autre, mais ni vue ni table de symboles — son code est compilé pour l'hôte, asSymbol y rend les
   symboles de l'hôte (sinon 'meta' asSymbol ~~ #meta : clés des dictionnaires lus par la base objet,
   perform:) ; il n'évalue pas de texte (evaluate: : pas de vue)"
  Vat class >> forHostCode: aName [
    | v |
    v := self new name: aName; yourself.
    v propertyAt: #hostCode put: true.
    v processCapability.
    ^v
  ]
  isForHostCode [ ^(self propertyAt: #hostCode) == true ]
  "vat léger dont le code (evaluate:, objet d'amorce) ne nomme que ce que la vue lui donne (étape 4) ;
   liée tout de suite. Créé par le code d'un vat (vues emboîtées) : la vue ne se lie qu'aux noms de la
   vue du parent et n'importe que des sélecteurs que le parent importe."
  Vat class >> light: aName view: aView [
    | v parent |
    v := self new name: aName; view: aView; yourself.
    "(capacité des miroirs de ses processus, prise ici dans l'hôte : 88-vatprocess.st)"
    v processCapability.
    parent := Processor activeProcess vat.
    parent isNil ifFalse: [parent noteChild: v].
    ^v
  ]
  "vats créés par le code de ce vat (arrêtés avec lui)"
  noteChild: aVat [ (self propertyAt: #children) ifNil: [self propertyAt: #children put: OrderedCollection new]. (self propertyAt: #children) add: aVat ]
  children [ ^(self propertyAt: #children) ifNil: [#()] ]
  "après la copie de la VM (VmWorld) : le processus des tours n'existe plus dans la copie (file
   vidée ; les réglages — racine, registre de copie — sont gardés)"
  Vat class >> resetAfterCopy [ Local isNil ifFalse: [Local resetProcess; startProcess] ]
  resetProcess [ queue := SharedQueue new. process := nil. running := false. turns := 0 ]
  Vat class >> new [ ^self basicNew initVat ]
  initVat [ queue := SharedQueue new. turns := 0. running := false ]
  "un tour à faire (aBlock sans argument), à la fin de la file"
  enqueue: aBlock [
    dead == true ifTrue: [^self].
    process isNil ifTrue: [self startProcess].
    queue nextPut: aBlock
  ]
  startProcess [
    process := [self loop] newProcess.
    process name: (name isNil ifTrue: ['vat'] ifFalse: ['vat ' , name]).
    "posé par l'hôte seulement : un vat créé par le code d'un vat (vats emboîtés) n'est pas encore permis"
    [process primSetVat: (self isLight ifTrue: [self] ifFalse: [nil])] on: Error do: [:e |
      process := nil.
      ^VatError signal: 'a vat can only be started by the host'].
    "la capacité explicite de l'hôte (Fs useCapability:during:) ne suit pas le processus dans le vat"
    process environment removeKey: #capability ifAbsent: [nil].
    process environment at: #interactive put: false.
    process priority: Processor userSchedulingPriority.
    (self propertyAt: #maxTurnBytes) ifNotNil: [:n | [process primAllocBudget: n] on: Error do: [:e | nil]].
    process resume
  ]
  "un seul gestionnaire pour une suite de tours : une erreur termine son tour (noté), la suite
   reprend avec un gestionnaire neuf"
  loop [
    [true] whileTrue: [
      [self runTurns] on: Error do: [:e |
        running := false.
        turns := turns + 1.
        self noteError: e.
        self afterTurn]]
  ]
  "the turn's block is dropped once run: kept in b while the loop waits for the next one, it would
   hold everything the last turn reached (a stopped vat's terminateOwnProcesses block kept its
   whole stack, a 97 MB recursion, alive in the host's vat)"
  runTurns [
    | b |
    [true] whileTrue: [
      b := queue next.
      running := true.
      b value.
      b := nil.
      running := false.
      turns := turns + 1.
      self afterTurn]
  ]
  "--- quotas (vats légers ; posés par l'hôte, nil = sans limite) : processus créés par le code du
   vat et encore vivants, messages en attente dans sa file (une réponse attendue par un autre vat
   n'est jamais refusée)"
  checkHost [ Processor activeProcess vat isNil ifFalse: [^VatError signal: 'quotas are set by the host'] ]
  maxProcesses [ ^self propertyAt: #maxProcesses ]
  maxProcesses: n [ self checkHost. self propertyAt: #maxProcesses put: n ]
  maxPending [ ^self propertyAt: #maxPending ]
  maxPending: n [ self checkHost. self propertyAt: #maxPending put: n ]
  pendingCount [ ^queue size ]
  "octets qu'un tour (ou un processus du vat entre deux attentes) peut allouer ; au-delà, le runtime
   fait signaler une VatQuotaError dans le processus (Vat class>>allocQuotaExceeded) : le tour échoue,
   le vat continue"
  maxTurnBytes [ ^self propertyAt: #maxTurnBytes ]
  maxTurnBytes: n [
    self checkHost.
    self propertyAt: #maxTurnBytes put: n.
    process isNil ifFalse: [process primAllocBudget: n].
    self ownProcesses do: [:p | p primAllocBudget: n]
  ]
  "mémoire retenue en propre : octets que seul ce vat garde vivants (objets atteints depuis lui et ses
   processus, pas depuis l'hôte ni les autres vats mesurés en même temps ; un objet atteint par
   deux vats compte pour le premier) — un marquage à part, à l'arrêt (prim 317, hôte seulement)"
  Vat class >> primRetained: anArray [ <primitive: #vatRetained> ^VatError signal: 'retained memory is measured by the host, for an Array of vats' ]
  "la mesure marque tout ce que l'hôte atteint, d'un bloc ; le cycle du GC en cours (son bit de marque
   sert aussi à la mesure) est d'abord fini par tranches"
  Vat class >> retainedBytesOf: vats [
    Smalltalk finishGcCycle.
    ^self primRetained: (vats asArray collect: [:v | v quotaBoundary])
  ]
  "journal des primitives refusées dans les vats légers (inventaire, mise au point : ce que du code
   de l'hôte demande quand un vat l'exécute) : #(prim compte…) notés depuis la dernière lecture, puis
   journal remis à zéro, ouvert (true) ou fermé (false) ; hôte seulement (prim 318)"
  Vat class >> primDenialLog: aBoolean [ <primitive: #vatDenialLog> ^VatError signal: 'the denial log is read by the host' ]
  "aBlock évalué (depuis l'hôte) avec le journal ouvert : Dictionary numéro de primitive -> nombre de refus"
  Vat class >> denialsDuring: aBlock [
    | d log |
    self primDenialLog: true.
    [aBlock value] ensure: [log := self primDenialLog: false].
    d := Dictionary new.
    1 to: log size by: 2 do: [:i | d at: (log at: i) put: (log at: i + 1)].
    ^d
  ]
  "méthodes du système dont la primitive est n (Classe>>sélecteur, triées) : lire un journal de refus"
  Vat class >> methodsWithPrimitive: n [
    (Primitive primInfo: n) isNil ifTrue: [^#()].
    ^((Primitive number: n) methods collect: [:m | m methodClass name asString , '>>' , m selector]) asArray
  ]
  "le vat et ses objets propres (sa frontière pour la mesure : jamais traversés depuis l'hôte, qui les
   tient parfois un instant — il compile le code du vat contre sa vue —) : file, vue, liaisons
   privées, exportations, propriétés"
  quotaBoundary [
    | r |
    r := OrderedCollection with: self.
    queue isNil ifFalse: [r add: queue].
    props isNil ifFalse: [r add: props].
    exports isNil ifFalse: [r add: exports].
    (view notNil and: [view isLinked]) ifTrue: [
      r add: view; add: view bindings.
      view bindings do: [:a | (view modeOf: a key) == #share ifFalse: [r add: a]]].
    ^r asArray
  ]
  retainedBytes [ ^(Vat retainedBytesOf: {self}) first ]
  "au-delà de maxMemory octets retenus, le vat est arrêté (garde de l'hôte : une mesure de tous les
   vats surveillés toutes les MemoryCheckMs ms) ; stopReason dit pourquoi"
  maxMemory [ ^self propertyAt: #maxMemory ]
  maxMemory: n [
    self checkHost.
    self propertyAt: #maxMemory put: n.
    n isNil ifFalse: [Vat watchMemory: self]
  ]
  "travail du GC payé par les processus du vat (instructions virtuelles : collectes et travail
   incrémental faits à leurs points sûrs et dans leurs allocations, comme Process>>gcInstructions ;
   écrit par le runtime, en lecture seule) : le coût mémoire d'un vat qui alloue beaucoup, facturé
   à lui et non à l'hôte ou aux autres vats"
  gcInstructions [ ^gcWork ifNil: [0] ]
  "au-delà de maxGcInstructions, le vat est arrêté à la fin du tour (stopReason dit pourquoi)"
  maxGcInstructions [ ^self propertyAt: #maxGcInstructions ]
  maxGcInstructions: n [ self checkHost. self propertyAt: #maxGcInstructions put: n ]
  checkGcQuota [
    | n |
    n := self propertyAt: #maxGcInstructions.
    (n notNil and: [self gcInstructions > n]) ifTrue: [
      self stopForQuota: 'GC quota of the vat exceeded (' , self gcInstructions printString , ' > ' , n printString , ' instructions)']
  ]
  stopReason [ ^self propertyAt: #stopReason ]
  stopForQuota: aString [
    dead == true ifTrue: [^self].
    self propertyAt: #stopReason put: aString.
    [self noteError: (VatQuotaError new messageText: aString; yourself)] on: Error do: [:e | nil].
    self stop
  ]
  Vat class >> memoryCheckMs [ ^MemoryCheckMs ]
  Vat class >> memoryCheckMs: n [ MemoryCheckMs := n ]
  Vat class >> watchMemory: aVat [
    Watched isNil ifTrue: [Watched := IdentitySet new].
    Watched add: aVat.
    (WatchProcess isNil or: [WatchProcess isTerminated]) ifTrue: [
      WatchProcess := [self memoryWatchLoop] newProcess.
      WatchProcess name: 'garde mémoire des vats'; priority: 6.
      WatchProcess resume]
  ]
  "une mesure parcourt tout ce que l'hôte atteint, d'un bloc (des centaines de ms pour un gros tas) :
   la garde ne prend pas plus de memoryCheckShare % du temps (10 : elle attend au moins 9 fois la
   durée de la dernière mesure)"
  Vat class >> memoryWatchLoop [
    [Watched notNil and: [Watched notEmpty]] whileTrue: [
      | t0 |
      (Delay forMilliseconds: self memoryCheckDelayMs) wait.
      t0 := Delay millisecondClock.
      [self checkMemory] on: Error do: [:e | nil].
      LastCheckMs := Delay millisecondClock - t0].
    WatchProcess := nil
  ]
  "attente avant la prochaine mesure de la garde (ms)"
  Vat class >> memoryCheckDelayMs [
    ^MemoryCheckMs max: (LastCheckMs ifNil: [0]) * (100 - MemoryCheckShare) // MemoryCheckShare
  ]
  "part du temps (%, 1-100) que la garde mémoire peut prendre ; 100 : une mesure toutes les memoryCheckMs"
  Vat class >> memoryCheckShare [ ^MemoryCheckShare ]
  Vat class >> memoryCheckShare: n [ MemoryCheckShare := (n max: 1) min: 100 ]
  "durée de la dernière mesure de la garde (ms), ou nil"
  Vat class >> lastMemoryCheckMs [ ^LastCheckMs ]
  "une mesure : les vats surveillés au-delà de leur quota sont arrêtés"
  Vat class >> checkMemory [
    | vs sizes |
    vs := (Watched reject: [:v | v isDead or: [v maxMemory isNil]]) asArray.
    Watched := IdentitySet new. Watched addAll: vs.
    vs isEmpty ifTrue: [^self].
    sizes := self retainedBytesOf: vs.
    vs with: sizes do: [:v :n |
      n > v maxMemory ifTrue: [
        v stopForQuota: 'memory quota of the vat exceeded (' , n printString , ' > ' , v maxMemory printString , ' bytes)']]
  ]
  Vat class >> allocQuotaExceeded [
    | p |
    p := Processor activeProcess.
    p vat isNil ifTrue: [^nil].
    ^VatQuotaError signal: 'allocation budget of the vat exceeded (' , p allocBudget printString , ' bytes)'
  ]
  "interrupt 6 (gc-vat-check!, in the process that allocates): a process of this vat allocated while
   the heap was down to the room that light vats leave to the host, after a full collection; the vat
   is stopped. In a turn,
   the turn fails first with the error (its promise is broken), and the vat stops after it; a vat that
   keeps allocating after that, or a process of the vat outside its turns, is stopped at once"
  heapExhausted [
    | text |
    text := 'heap exhausted: the vat was stopped'.
    (self isInTurn and: [(self propertyAt: #stopAfterTurn) isNil]) ifTrue: [
      self propertyAt: #stopAfterTurn put: text.
      ^VatQuotaError signal: text].
    self propertyAt: #stopAfterTurn put: nil.
    self stopForQuota: text.
    ^VatQuotaError signal: text
  ]
  "after a turn (ended or failed): the stops that a turn defers to its end"
  afterTurn [
    | t |
    self checkGcQuota.
    t := self propertyAt: #stopAfterTurn.
    t isNil ifFalse: [self propertyAt: #stopAfterTurn put: nil. self stopForQuota: t]
  ]
  "processus créés par le code du vat, encore vivants (pas le processus des tours)"
  ownProcesses [
    | s |
    s := self propertyAt: #processes.
    s isNil ifTrue: [^#()].
    ^(s select: [:p | p isTerminated not and: [p vat == self]]) asArray
  ]
  processCount [ ^self ownProcesses size ]
  "BlockClosure>>newProcess dans un processus du vat : refusé s'il est arrêté ou au quota"
  admitProcess [
    | m |
    dead == true ifTrue: [^VatQuotaError signal: 'the vat of this process is stopped'].
    m := self maxProcesses.
    (m notNil and: [self processCount >= m]) ifTrue: [^VatQuotaError signal: 'process quota of the vat reached (' , m printString , ')']
  ]
  noteProcess: aProcess [
    | s |
    s := (self propertyAt: #processes) ifNil: [self propertyAt: #processes put: IdentitySet new].
    (s select: [:p | p isTerminated or: [p vat ~~ self]]) do: [:p | s remove: p].
    s add: aProcess
  ]
  "un processus neuf (suspendu) qui appartient à ce vat sans être celui de ses tours : il peut attendre
   (E strict ne vaut que pendant un tour), ses refus et ses quotas sont ceux du vat, stop le termine.
   Hôte seulement (une application du bureau dans un vat : sa boucle de blocs)"
  newProcess: aBlock [
    | p |
    self checkHost.
    dead == true ifTrue: [^VatError signal: 'the vat is stopped'].
    p := aBlock newProcess.
    p primSetVat: self.
    p environment removeKey: #capability ifAbsent: [nil].
    self noteProcess: p.
    (self propertyAt: #maxTurnBytes) ifNotNil: [:n | p primAllocBudget: n].
    ^p
  ]
  "un message de plus dans la file ? sinon la promesse est rompue (VatQuotaError)"
  admitMessage: aResolver [
    | m |
    props == nil ifTrue: [^true].
    m := self maxPending.
    (m isNil or: [queue size < m]) ifTrue: [^true].
    aResolver break: (VatQuotaError new messageText: 'too many pending messages in the vat (' , m printString , ')'; yourself).
    ^false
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
    "référence vers un objet d'un autre vat léger : dépôt dans sa file"
    target class == LightRef ifTrue: [^target lightDeliver: selector arguments: args].
    "référence lointaine (89-vatlink.st) : envoi par sa connexion"
    (RemoteRefClass notNil and: [target class == RemoteRefClass]) ifTrue: [
      ^target farDeliver: selector arguments: args].
    r := PromiseResolver new.
    (Promise isPromise: target) ifTrue: [
      target promiseState pipe: selector arguments: args resolver: r.
      ^r promise].
    (self admitMessage: r) ifFalse: [^r promise].
    self enqueue: [r resolveBy: [props == nil
      ifTrue: [target perform: selector withArguments: args]
      ifFalse: [self typedPerform: selector arguments: args to: target]]].
    ^r promise
  ]
  propertyAt: k [ ^props isNil ifTrue: [nil] ifFalse: [props at: k ifAbsent: [nil]] ]
  "types aux frontières (épique #214, étape 6, 84-typesboundary.st) : les messages reçus par ce
   vat sont vérifiés à l'arrivée d'après les signatures déclarées de la classe du receveur ;
   arguments mal typés : BoundaryTypeError (responsable : l'envoyeur), qui casse la promesse ;
   résultat mal typé : responsable le receveur"
  checkTypes [ self propertyAt: #typedBoundary put: (TypedBoundary named: 'vat ' , (name ifNil: ['sans nom'])) ]
  checkTypes: aBoolean [ aBoolean ifTrue: [self checkTypes] ifFalse: [props isNil ifFalse: [props removeKey: #typedBoundary ifAbsent: [nil]]] ]
  typedBoundary [ ^self propertyAt: #typedBoundary ]
  "un message reçu : vérifié si le vat vérifie les types, sinon envoyé tel quel"
  typedPerform: selector arguments: args to: target [
    | b |
    props == nil ifTrue: [^target perform: selector withArguments: args].
    b := props at: #typedBoundary ifAbsent: [nil].
    b isNil ifTrue: [^target perform: selector withArguments: args].
    b check: selector arguments: args receiver: target.
    ^b checkResult: (target perform: selector withArguments: args) of: selector receiver: target
  ]
  propertyAt: k put: v [ props isNil ifTrue: [props := IdentityDictionary new]. ^props at: k put: v ]
  printOn: aStream [
    aStream nextPutAll: 'a Vat ('.
    name isNil ifFalse: [aStream nextPutAll: name; nextPutAll: ', '].
    self isLight ifTrue: [aStream nextPutAll: 'léger, '].
    dead == true ifTrue: [aStream nextPutAll: 'arrêté, '].
    aStream print: turns; nextPutAll: ' tours)'
  ]

  "--- vats légers"
  name [ ^name ]
  name: aString [ name := aString ]
  isLight [ ^self ~~ Local ]
  isDead [ ^dead == true ]
  "le bloc évalué dans un tour de ce vat : promesse de sa valeur, vue depuis le vat appelant (le
   bloc est du code de l'appelant : ce qu'il capture est partagé tel quel)"
  run: aBlock [
    "seulement depuis l'hôte : le bloc d'un vat, exécuté par le processus d'un autre vat (ou de
     l'hôte), échapperait à sa table de symboles et à ses refus (entre vats, un bloc passe en référence)"
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'run: is for the host'].
    ^self turn: aBlock
  ]
  turn: aBlock [
    | src r |
    src := Vat current.
    r := PromiseResolver new.
    dead == true ifTrue: [r break: VatGone new. ^r promise].
    (self admitMessage: r) ifFalse: [^r promise].
    self enqueue: [| ok v |
      ok := true.
      v := [aBlock value] on: Error do: [:e | ok := false. e return: e].
      ok ifTrue: [r resolve: (Vat wrap: v from: self to: src)] ifFalse: [r break: v]].
    ^r promise
  ]
  "--- vue (vats légers, étape 4 : vue = spécification de link)
   la vue de ce vat : liée au premier besoin (VatView standard si aucune n'a été donnée)"
  view [
    (self isLight not or: [self isForHostCode]) ifTrue: [^nil].
    view isNil ifTrue: [self view: VatView standard].
    ^view
  ]
  "donne sa vue au vat (une seule fois : elle est liée pour lui)"
  view: aView [
    self isLight ifFalse: [^VatError signal: 'the VM vat has no view'].
    view isNil ifFalse: [^VatError signal: 'the vat already has a view'].
    aView linkFor: self.
    view := aView.
    self primSetSymbols: (VatSymbols imports: aView importedSymbols)
  ]
  "la table de symboles du vat (champ 0, lu par le runtime : asSymbol dans un de ses processus,
   compilation contre sa vue) ; posée une fois par le runtime (prim 312), depuis l'hôte"
  symbols [ ^symbols ]
  primSetSymbols: aVatSymbols [ <primitive: #vatSetSymbols> ^VatError signal: 'cannot set the symbols of this vat' ]
  "le texte (do-it) compilé contre la vue du vat, puis évalué dans un de ses tours : promesse de sa
   valeur. Un nom absent de la vue (ou une liaison partagée affectée) signale LinkError tout de
   suite, avant toute exécution."
  evaluate: aString [
    | m |
    self isLight ifFalse: [^VatError signal: 'evaluate: is for light vats'].
    self isForHostCode ifTrue: [^VatError signal: 'a vat for host code evaluates no text'].
    m := Compiler compile: aString for: nil view: self view bindings symbols: symbols.
    ^self turn: [m valueWithReceiver: nil]
  ]
  "le texte compilé contre la vue du vat et évalué tout de suite, dans un processus de ce vat (objet
   d'amorce d'un vat léger)"
  evaluateHere: aString [
    ^(Compiler compile: aString for: nil view: self view bindings symbols: symbols) valueWithReceiver: nil
  ]
  "le symbole de ce nom pour ce vat (dans sa table ; global pour l'hôte ou un vat sans table) :
   traduction par nom d'un symbole qui passe la frontière"
  symbolFor: aSymbol [
    ^symbols isNil ifTrue: [Symbol globalNamed: aSymbol] ifFalse: [symbols intern: aSymbol]
  ]
  "la valeur liée à ce nom dans la vue (nil si absent)"
  bindingAt: aString [
    self view bindings do: [:a | a key asString = aString asString ifTrue: [^a value]].
    ^nil
  ]
  "référence vers anObject, vu depuis un autre vat (anObject appartient à ce vat) ; la même à chaque fois"
  refFor: anObject [
    exports isNil ifTrue: [exports := IdentityDictionary new].
    ^exports at: anObject ifAbsentPut: [LightRef target: anObject owner: self]
  ]
  "arrête le vat : son processus est terminé, ses tours en attente oubliés, ses références rompues"
  stop [
    | ws |
    self isLight ifFalse: [^VatError signal: 'the VM vat cannot be stopped'].
    dead == true ifTrue: [^self].
    dead := true.
    self children do: [:c | c stop].
    ws := brokenWatchers. brokenWatchers := nil. exports := nil.
    (process notNil and: [process ~~ Processor activeProcess]) ifTrue: [process terminate].
    self terminateOwnProcesses.
    queue := SharedQueue new.
    ws isNil ifFalse: [ws do: [:a | a key enqueue: [a value value]]].
    process == Processor activeProcess ifTrue: [process := nil. Processor activeProcess terminate].
    process := nil
  ]
  "les processus qui appartiennent à ce vat (créés par son code) : terminés ; depuis un vat (tous les
   processus ne s'y énumèrent pas), dans un tour de l'hôte. Un processus d'un vat arrêté n'en crée
   plus (BlockClosure>>newProcess) : quelques passes suffisent même pendant qu'ils se reproduisent"
  terminateOwnProcesses [
    | me |
    Processor activeProcess vat isNil ifFalse: [^Vat local enqueue: [self terminateOwnProcesses]].
    me := Processor activeProcess.
    5 timesRepeat: [| mine |
      mine := Process allProcesses select: [:p | p vat == self and: [p ~~ me and: [p isTerminated not]]].
      mine isEmpty ifTrue: [^self].
      mine do: [:p | [p terminate] on: Error do: [:e | nil]]]
  ]
  "aBlock dans un tour du vat appelant quand ce vat s'arrête (tout de suite s'il l'est déjà)"
  whenStopped: aBlock [
    | v |
    v := Vat current.
    dead == true ifTrue: [^v enqueue: aBlock].
    brokenWatchers isNil ifTrue: [brokenWatchers := OrderedCollection new].
    brokenWatchers add: v -> aBlock
  ]
  "ce qui passe de src à dst : immuables (nil, booléens, entiers, caractères, symboles, objets gelés,
   classes) et références lointaines tels quels ; String et ByteArray copiés, Array élément par
   élément (50 niveaux), comme entre VM ; une référence légère qui revient chez son
   propriétaire redevient l'objet ; une promesse devient une promesse de dst ; tout le reste passe en
   référence (LightRef). Seul class est envoyé à une valeur inconnue avant de la classer."
  Vat class >> wrap: x from: src to: dst [ ^self wrap: x from: src to: dst depth: 0 ]
  Vat class >> wrap: x from: src to: dst depth: d [
    | c r |
    src == dst ifTrue: [^x].
    c := x class.
    (c == UndefinedObject or: [c == True or: [c == False or: [c == SmallInteger or: [c == Character]]]]) ifTrue: [^x].
    "un symbole est traduit par son nom dans la table du destinataire (importé, sinon privé)"
    c == Symbol ifTrue: [^dst symbolFor: x].
    "nombres : flottants et grands entiers sont gelés (des valeurs) ; une fraction est recopiée"
    (c == SmallFloat64 or: [c == BoxedFloat64 or: [c == LargePositiveInteger or: [c == LargeNegativeInteger]]]) ifTrue: [^x].
    c == Fraction ifTrue: [^Fraction numerator: x numerator denominator: x denominator].
    c == LightRef ifTrue: [^x lightOwner == dst ifTrue: [x lightTarget] ifFalse: [x]].
    (RemoteRefClass notNil and: [c == RemoteRefClass]) ifTrue: [^x].
    c == Promise ifTrue: [
      r := PromiseResolver new.
      x promiseState whenDone: [:st |
        st state == #fulfilled ifTrue: [r resolve: (self wrap: st value from: src to: dst)] ifFalse: [r break: st value]].
      ^r promise].
    "mandataire (Proxy : EventualRef, MembraneRef, Mock…) : on ne lui demande rien"
    (LiveObjectMirror isProxy: x) ifTrue: [^src refFor: x].
    (x isKindOf: Behavior) ifTrue: [^x].
    x isReadOnlyObject ifTrue: [^x].
    "comme entre VM (89-vatlink) : chaînes et octets copiés, tableaux élément par élément"
    (c == String or: [c == ByteArray]) ifTrue: [^x copy].
    (c == Array and: [d < 50]) ifTrue: [^x collect: [:e | self wrap: e from: src to: dst depth: d + 1]].
    ^src refFor: x
  ]
]

"référence vers un objet d'un autre vat léger de la même VM : tout message (sauf son petit
 protocole) est déposé dans la file du vat propriétaire et rend une promesse ; les arguments et le
 résultat passent la frontière par Vat class>>wrap:from:to:"
ProxyCore subclass: LightRef [
  | target owner |
  LightRef class >> target: anObject owner: aVat [ | core | core := self basicNew. core setTarget: anObject owner: aVat. ^self proxyFor: core ]
  LightRef class >> isLightRef: x [ ^x class == LightRef ]
  setTarget: anObject owner: aVat [ target := anObject. owner := aVat. ^proxy ]
  lightTarget [ ^target ]
  lightOwner [ ^owner ]
  edgeKind [ ^#eventual ]
  mustBeBoolean [ ^NonBooleanReceiver signalOn: proxy named: 'a LightRef (an object of another vat: use then:)' ]
  = x [ ^proxy == x ]
  hash [ ^proxy identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^proxy ]
  eventual [ ^proxy ]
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
  isBroken [ ^owner isDead ]
  "aBlock value: la référence, dans un tour du vat appelant, quand son vat s'arrête"
  whenBroken: aBlock [ owner whenStopped: [aBlock value: proxy]. ^proxy ]
  inspectorFields [ ^{Association key: 'vat' value: owner. Association key: 'objet' value: target} ]
  printOn: aStream [
    aStream nextPutAll: 'a LightRef ('.
    owner isDead ifTrue: [aStream nextPutAll: 'broken, '].
    aStream print: owner; nextPut: $).
    ^proxy
  ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  printNl [ Transcript showCr: self printString. ^proxy ]
  displayNl [ Transcript showCr: self printString. ^proxy ]
  "envoi depuis le vat appelant : dans un tour du vat propriétaire, qui résout aussi la réponse (la
   valeur passe la frontière dans son tour ; les rappels inscrits sur la promesse tournent dans
   le vat qui les a inscrits, l'appelant)"
  lightDeliver: selector arguments: args [
    | src dst r wrapped b |
    src := Vat current.
    dst := owner.
    r := PromiseResolver new.
    dst isDead ifTrue: [r break: VatGone new. ^r promise].
    (dst admitMessage: r) ifFalse: [^r promise].
    "types aux frontières : vérifiés à l'entrée dans le vat, du côté de l'envoyeur (les noms des
     classes ne se résolvent pas dans un vat qui a sa table de symboles), le résultat à son retour"
    b := dst typedBoundary.
    b isNil ifFalse: [[b check: selector arguments: args receiver: target] on: Error do: [:e | r break: e. ^r promise]].
    wrapped := args isEmpty ifTrue: [args] ifFalse: [args collect: [:a | Vat wrap: a from: src to: dst]].
    dst enqueue: [| ok v |
      ok := true.
      v := [target perform: selector withArguments: wrapped] on: Error do: [:e | ok := false. e return: e].
      ok ifTrue: [r resolve: (Vat wrap: v from: dst to: src)] ifFalse: [r break: v]].
    b isNil ifFalse: [^r promise then: [:x | b checkResult: x of: selector receiver: target]].
    ^r promise
  ]
  forward: aSelector arguments: args [ ^Vat current send: aSelector arguments: args to: proxy ]
]

"état d'une promesse : #pending, #fulfilled (value), #broken (reason) ; en attente : rappels et
 messages à remettre (dans l'ordre)"
Object subclass: PromiseState [
  | state value waiting promise waiters remote |
  PromiseState class >> for: aPromise [ ^self new setPromise: aPromise ]
  "waiting et waiters (rappels, sémaphores) : créés au premier inscrit. Les sections changements de
   processus masqués (primAtomicMask:) ne font que des affectations et un add: : sans bloc ni
   ensure:, elles ne peuvent pas échouer"
  setPromise: p [ promise := p. state := #pending ]
  state [ ^state ]
  value [ ^value ]
  isPending [ ^state == #pending ]
  "une action à faire à la résolution : aBlock value: self (dans un tour)"
  whenDone: aBlock [
    | v m pending |
    "le rappel tourne dans le vat qui l'inscrit (la promesse peut être résolue par un autre vat léger)"
    v := Vat current.
    m := self primAtomicMask: true.
    pending := state == #pending.
    pending ifTrue: [waiting == nil ifTrue: [waiting := OrderedCollection new]. waiting add: v -> aBlock].
    self primAtomicMask: m.
    pending ifFalse: [v enqueue: [aBlock value: self]]
  ]
  "rappels et processus qui attendent la résolution (outils réseau, #144)"
  waitingCount [ ^(waiting == nil ifTrue: [0] ifFalse: [waiting size]) + (waiters == nil ifTrue: [0] ifFalse: [waiters size]) ]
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
    | w ws m done |
    m := self primAtomicMask: true.
    (done := state == #pending) ifTrue: [
      state := s. value := v. remote := nil. ws := waiters. waiters := nil. w := waiting. waiting := nil].
    self primAtomicMask: m.
    done ifFalse: [^false].
    w == nil ifFalse: [w do: [:a | a key enqueue: [a value value: self]]].
    ws == nil ifFalse: [ws do: [:sem | sem signal]].
    ^true
  ]
  "sémaphore signalé à la résolution (un par processus qui attend) ; nil si déjà résolue"
  addWaiter [
    | sem m |
    state == #pending ifFalse: [^nil].
    sem := Semaphore new.
    m := self primAtomicMask: true.
    state == #pending
      ifTrue: [waiters == nil ifTrue: [waiters := OrderedCollection new]. waiters add: sem]
      ifFalse: [sem := nil].
    self primAtomicMask: m.
    ^sem
  ]
]

"promesse : un Proxy (81-proxy.st) dont le cœur est une instance de Promise ; son protocole est fait des
 méthodes ci-dessous, tout autre message est un envoi différé à la résolution (forward:arguments:)"
ProxyCore subclass: Promise [
  | promiseState |
  Promise class >> new [ | c p | c := self basicNew. p := self proxyFor: c. c setPromiseState. ^p ]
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
  setPromiseState [ promiseState := PromiseState for: proxy. ^proxy ]
  promiseState [ ^promiseState ]
  mustBeBoolean [ ^NonBooleanReceiver signalOn: proxy named: 'a Promise (use then:, or wait outside a turn)' ]
  = x [ ^proxy == x ]
  hash [ ^proxy identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^proxy ]
  eventual [ ^proxy ]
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
      Association key: 'question lointaine' value: (promiseState remote isNil ifTrue: [nil] ifFalse: [promiseState remote at: 2]).
      Association key: 'pair' value: (promiseState remote isNil ifTrue: [nil] ifFalse: [(promiseState remote at: 1) peerName]).
      Association key: 'en attente dessus' value: promiseState waitingCount}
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
    aStream nextPut: $).
    ^proxy
  ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  printNl [ Transcript showCr: self printString. ^proxy ]
  displayNl [ Transcript showCr: self printString. ^proxy ]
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
    promiseState whenDone: [:st | r resolveBy: [aBlock value: proxy]].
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
  forward: aSelector arguments: args [ ^Vat current send: aSelector arguments: args to: proxy ]
]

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

"envoi différé à un objet proche : obj eventual foo: x. Une EventualRef est un Proxy (81-proxy.st)
 de l'objet, de gestionnaire EventualHandler default : tout message devient un envoi différé, sauf
 identityHash, ~~, class et basicClass (EventualRef), isKindOf:, isNumber, isString, l'impression et
 mustBeBoolean (erreur qui dit quoi faire)."
Object subclass: EventualRef [
  EventualRef class >> on: anObject [ ^Proxy target: anObject handler: EventualHandler default ]
]

ProxyHandler subclass: EventualHandler [
  Default := EventualHandler new.
  EventualHandler class >> default [ ^Default ]
  "l'objet ne passe pas par une primitive : il n'est atteint que par des envois différés"
  allowsUnwrapping [ ^false ]
  proxy: p target: t send: aSelector [ ^self eventual: p to: t send: aSelector arguments: #() ]
  proxy: p target: t send: aSelector with: a [ ^self eventual: p to: t send: aSelector arguments: {a} ]
  proxy: p target: t send: aSelector with: a with: b [ ^self eventual: p to: t send: aSelector arguments: {a. b} ]
  proxy: p target: t send: aSelector with: a with: b with: c [ ^self eventual: p to: t send: aSelector arguments: {a. b. c} ]
  proxy: p target: t send: aSelector withArguments: args [ ^self eventual: p to: t send: aSelector arguments: args ]
  eventual: p to: t send: aSelector arguments: args [
    | s |
    aSelector == #identityHash ifTrue: [^self identityHashOf: p].
    aSelector == #~~ ifTrue: [^(p == args first) not].
    (aSelector == #class or: [aSelector == #basicClass]) ifTrue: [^EventualRef].
    aSelector == #proxyWireForm ifTrue: [^WireError signal: 'wire: a reference does not copy'].
    aSelector == #mustBeBoolean ifTrue: [^NonBooleanReceiver signalOn: p named: 'an EventualRef (eventual send: use then:)'].
    aSelector == #isKindOf: ifTrue: [^EventualRef == args first].
    (aSelector == #isNumber or: [aSelector == #isString]) ifTrue: [^false].
    aSelector == #printOn: ifTrue: [args first nextPutAll: 'eventual '. t printOn: args first. ^p].
    aSelector == #printString
      ifTrue: [| w | w := WriteStream on: (String new: 32). w nextPutAll: 'eventual '. t printOn: w. ^w contents].
    ^Vat current send: aSelector arguments: args to: t
  ]
]

Object extend [ eventual [ ^EventualRef on: self ] ]

"le vat de la VM et son processus des tours naissent dans l'hôte, au chargement du noyau"
Eval [ Vat local ]
"budget d'allocation dépassé (46-sched.lisp : vecteur logiciel 7)"
Eval [ Smalltalk onSignal: 7 do: [Vat allocQuotaExceeded]. Smalltalk onSignal: 6 do: [Processor activeProcess vat ifNotNil: [:v | v heapExhausted]] ]

"Vue d'un vat léger (étape 4 des vats légers) = spécification de link : les seuls noms libres que son
 code (Vat>>evaluate:) peut nommer, et comment chacun se résout.

   v := VatView new.
   v share: #OrderedCollection.      la globale de l'hôte elle-même (même Association : sa valeur
                                     actuelle, à jour) ; le code du vat ne peut pas l'affecter
   v define: #count.                 liaison privée du vat (nil au départ), qu'il peut affecter
   v at: #limit put: 10.             liaison privée avec une valeur, qui passe la frontière comme un
                                     argument (Vat class>>wrap:from:to:, depuis le vat qui la donne)
   v far: logger as: #Logger.        toujours une référence (LightRef) vers l'objet du vat qui la donne
   v hide: #Logger.                  retire un nom (après standard, par exemple)
   vat := Vat light: 'calc' view: v.

 Un nom absent est une erreur de link (LinkError à la compilation, rien n'est exécuté) ; rien n'est
 créé à la volée (pas de globale implicite). Une vue se lie à un seul vat, une seule fois, et ne change
 plus ensuite. VatView standard partage un jeu de classes de base sans autorité (ni Smalltalk, ni
 Transcript, ni fichiers). Limite (étapes suivantes) : les messages ne sont pas encore restreints — une
 classe partagée donne encore sa réflexion (table de symboles par vat : étape 4b)."
BindingTable subclass: VatView [
  | vat selectors selectorSet sharedSelectors |
  "modèle de la vue standard, construit une fois (VatView resetStandard après un changement de
   standardNames ou de standardSelectors)"
  Standard := nil.
  VatView class >> standard [
    Standard isNil ifTrue: [Standard := self new shareAll: self standardNames; allowAll: self standardSelectors; yourself].
    ^Standard copyOpen
  ]
  VatView class >> resetStandard [ Standard := nil ]
  "copie pas encore liée : ses propres noms ; les sélecteurs du modèle, recopiés au premier allow:"
  copyOpen [ ^self class basicNew setEntries: entries copy selectors: selectors set: selectorSet ]
  setEntries: e selectors: s set: set [ entries := e. selectors := s. selectorSet := set. sharedSelectors := s notNil ]
  VatView class >> standardNames [
    ^#(#Object #Boolean #True #False #UndefinedObject #Magnitude #Number #Integer #SmallInteger
       #Character #String #Symbol #Collection #SequenceableCollection #ArrayedCollection #Array
       #OrderedCollection #SortedCollection #Dictionary #IdentityDictionary #Set #IdentitySet
       #Association #Interval #ReadStream #WriteStream #Exception #Error #ZeroDivide
       #MessageNotUnderstood #Promise #PromiseResolver #BlockClosure)
  ]
  "sélecteurs que toute vue importe : ceux que le générateur compile en ligne quand il le peut
   (envoyés vraiment sinon) et ceux du chemin rapide de l'arithmétique"
  VatView class >> baseSelectors [
    ^#(#+ #- #< #> #<= #>= #= #~= #* #== #ifTrue: #ifFalse: #ifTrue:ifFalse: #ifFalse:ifTrue:
       #and: #or: #whileTrue: #whileFalse: #whileTrue #whileFalse #repeat #to:do: #to:by:do:
       #ifNil: #ifNotNil: #ifNil:ifNotNil: #ifNotNil:ifNil: #isNil #notNil #yourself)
  ]
  "protocole courant des classes de VatView standard (sans réflexion ni autorité)"
  VatView class >> standardSelectors [
    ^#(#~~ #hash #printString #printOn: #displayString #class #isString
       #isSymbol #isNumber #isInteger #isCharacter #isArray #isKindOf: #isMemberOf: #respondsTo:
       #copy #-> #error: #value #perform: #perform:with: #perform:with:with:
       #perform:withArguments: #not #& #| #xor: 
       #/ #// #\\ #rem: #quo: #abs #negated #min: #max: #between:and: #squared #even #odd #isZero
       #sign #gcd: #lcm: #factorial #raisedTo: #printString: #printPaddedWith:to: #asString
       #asCharacter #asInteger #to: #to:by: #timesRepeat: #bitAnd: #bitOr: #bitXor: #bitShift:
       #isLetter #isDigit #isVowel #isUppercase #isLowercase #asUppercase #asLowercase #isSeparator
       #asSymbol #size #isEmpty #notEmpty #do: #collect: #select: #reject: #detect: #detect:ifNone:
       #inject:into: #includes: #anySatisfy: #allSatisfy: #count: #doWithIndex: #keysAndValuesDo:
       #with:do: #reverse #reverseDo: #first #last #first: #last: #at: #at:put: #at:ifAbsent: #at:ifAbsentPut: #add: #addAll: #addFirst: #addLast:
       #remove: #remove:ifAbsent: #removeFirst #removeLast #removeKey: #removeKey:ifAbsent:
       #includesKey: #keys #values #keysDo: #associationsDo: #indexOf:
       #copyFrom:to: #, #asArray #asOrderedCollection #asSet #asSortedCollection
       #asSortedCollection: #sort #sort: #key #value: #key:value: #new #new: #with: #with:with:
       #with:with:with: #max #min #asNumber #startsWith: #endsWith:
       #trimSeparators #splitLines #lines #on: #nextPutAll: #nextPut: #print: #contents #next
       #atEnd #upToEnd #skip: #peek #cr #space #tab #value:value: #value:value:value:
       #valueWithArguments: #numArgs #on:do: #ensure: #ifCurtailed: #signal #signal: #messageText
       #return: #retry #resume: #pass #description #then: #catch: #then:catch: #whenResolved:
       #reason #isResolved #isPending #isFulfilled #isBroken #eventual #all:)
  ]
  "--- manifeste (avant le link)
   sélecteurs que le code du vat peut envoyer (en plus de baseSelectors) : un autre sélecteur, ou un
   symbole que le vat fabrique (asSymbol), y est un symbole privé, que rien du système ne comprend"
  allow: aSymbol [
    self checkOpen.
    aSymbol isSymbol ifFalse: [^VatError signal: 'a selector must be a Symbol'].
    selectors isNil ifTrue: [selectors := OrderedCollection new. selectorSet := IdentitySet new].
    "par identité (un symbole privé n'est pas le symbole global de même texte), sans parcours"
    (selectorSet includes: aSymbol) ifTrue: [^self].
    sharedSelectors == true ifTrue: [| set |
      set := IdentitySet new.
      selectors do: [:s | set add: s].
      selectors := selectors copy. selectorSet := set. sharedSelectors := false].
    selectorSet add: aSymbol. selectors add: aSymbol
  ]
  allowAll: aCollection [ aCollection do: [:sel | self allow: sel] ]
  allowedSelectors [ ^selectors isNil ifTrue: [#()] ifFalse: [selectors asArray] ]
  "symboles globaux importés au link : la base, puis ceux permis"
  importedSymbols [ ^self class baseSelectors , self allowedSelectors ]
  "manifeste : share: define: at:put: far:as: wrap:as:allowing: hide: (BindingTable) ; les valeurs
   viennent du vat qui remplit la vue. Un nom de la vue est un nom, pas un sélecteur : le symbole
   global de ce texte (écrit par le code d'un vat, #Nom y est un symbole privé). Les sélecteurs
   (allow:) ne sont pas ramenés : un vat n'importe pour un enfant que ce qu'il a lui-même."
  owner [ ^Vat current ]
  refuse: aString [ ^VatError signal: aString ]
  modeOf: aSymbol [
    | m n |
    m := super modeOf: aSymbol.
    m == #absent ifFalse: [^m].
    "classe d'un module instancié dans le vat (88-vatmodule.st)"
    n := self nameOf: aSymbol.
    (bindings notNil and: [bindings anySatisfy: [:a | a key == n]]) ifTrue: [^#module].
    ^#absent
  ]
  vat [ ^vat ]
  "--- link : la table de liaison (Array d'Associations) pour aVat ; un nom partagé qui n'est pas une
   globale est une erreur de link"
  linkFor: aVat [
    self linkWith: [:b | self bindingOf: b for: aVat].
    vat := aVat
  ]
  bindingOf: e for: aVat [
    | mode n v a p |
    mode := e mode. n := e name. v := e value.
    mode == #share ifTrue: [
      "lié par le code d'un vat (vat enfant) : seulement à un nom de la vue de ce vat"
      p := Processor activeProcess vat.
      p isNil ifFalse: [^self shared: n from: p for: aVat].
      a := StCompiler primGlobalAt: n create: false.
      a isNil ifTrue: [^LinkError new line: 0; signal: 'link error: ' , n , ' is not a global'].
      ^a].
    mode == #private ifTrue: [^Association key: n value: nil].
    mode == #value ifTrue: [^Association key: n value: (Vat wrap: v key from: v value to: aVat)].
    "#wrapped : le mandataire du bord, passé par la frontière (une référence vers lui)"
    mode == #wrapped ifTrue: [^Association key: n value: (Vat wrap: v key proxy from: v value to: aVat)].
    "#far : toujours une référence vers l'objet de celui qui la donne (une référence déjà en main
     passe telle quelle, ou redevient l'objet chez son propriétaire)"
    (LightRef isLightRef: v key) ifTrue: [^Association key: n value: (Vat wrap: v key from: v value to: aVat)].
    ^Association key: n value: (v value == aVat ifTrue: [v key] ifFalse: [v value refFor: v key])
  ]
  "partage d'un nom de la vue du vat parent : une globale de l'hôte reste la même Association (non
   affectable) ; une liaison du parent (privée, valeur, lointaine) devient une liaison de l'enfant,
   valeur passée par la frontière"
  shared: aSymbol from: parentVat for: aVat [
    | a |
    a := parentVat view bindings detect: [:b | b key == aSymbol] ifNone: [nil].
    a isNil ifTrue: [^LinkError new line: 0; signal: 'link error: ' , aSymbol , ' is not in the parent view'].
    a == (StCompiler primGlobalAt: aSymbol create: false) ifTrue: [^a].
    ^Association key: aSymbol value: (Vat wrap: a value from: parentVat to: aVat)
  ]
  "vue d'un vat enfant par défaut : tous les noms de cette vue (liée), et tous les sélecteurs que son
   vat importe"
  childView [
    | v |
    v := VatView new.
    self bindings do: [:a | v share: a key].
    v allowAll: vat symbols imports.
    ^v
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior BindingTable BoxedFloat64 ByteArray Character Compiler Delay
  Dictionary DomainError Error Exception False Fraction IdentityDictionary IdentitySet
  LargeNegativeInteger LargePositiveInteger LinkError LiveObjectMirror NonBooleanReceiver Object
  OrderedCollection Primitive Process Processor Proxy ProxyCore ProxyHandler Semaphore SharedQueue
  SmallFloat64 SmallInteger Smalltalk StCompiler String Symbol Transcript True TypedBoundary
  UndefinedObject VatSymbols WireError WriteStream"
