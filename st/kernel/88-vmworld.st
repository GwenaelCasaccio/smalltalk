"Conteneurs en VM (plan des conteneurs en VM, étapes 4 et 6) : un VmWorld est une VM enfant, copie
 exacte du système au moment de sa création (fork de la VM, st/58-vmworld.lisp, prims 272-282), qui
 tourne à part, par tranches : dans le groupe de fils du processus (temps réel, en parallèle,
 quelques fils système pour tous les conteneurs), ou sous horloge virtuelle (harnais) dans la file
 déterministe de l'arbre, servie par la VM racine. Rien n'est partagé : ils échangent des messages
 (Wire).
 Le parent ne bloque jamais sur lui : seul le processus qui attend une réponse attend.

   w := VmWorld new.                        (ou VmWorld spawn: 'limit=… priority=… maxvms=…')
   w evaluate: '3 + 4'.                     → 7 (valeur copiée, ou son printString)
   w evaluate: '…' budget: n.               → nil si les n instructions ne suffisent pas :
                                              isSuspended, resume: n (reprend là où il en était)
   w evaluate: '…' timeoutMs: 500.          → WorldError si la réponse n'est pas arrivée (tué)
   r := w evaluateLater: '…'.  r value      (VmReply : isReady, value)
   w output                                 (sortie du Transcript depuis le dernier appel)
   w load: 'Object subclass: …'             (classes, extend, Eval : comme un fichier)
   w at: 'Nom'   w at: 'Nom' put: valeur    (globales de l'enfant, copiées)
   w kill.  w isAlive.  w state

 Limites : timeLimit: ms (par évaluation : dépassé, l'enfant est mis en pause, raison #time),
 outputLimit:, resultLimit:, sourceLimit: (octets), lispQuota: (mémoire Lisp prise par
 l'enfant : vérifiée après chaque demande, dépassée il meurt), sealed: true (pour toujours :
 classes, méthodes et globales non modifiables dans l'enfant). Une évaluation par budget laisse
 l'enfant en pause ensuite (rien n'y tourne entre deux demandes, comme un ancien monde).

 Dans l'enfant, seul le processus qui l'a créé continue (les autres sont oubliés) : il sert les
 demandes du parent (VmWorld class>>serveParent) jusqu'à sa destruction. Options de création :
 pool (groupe de fils ; anciens noms native, VmWorld native / pooled), det (file déterministe ;
 ancien nom green), limit=N (instructions au plus ; au-delà l'enfant meurt), nospawn, nonative
 (capacités retirées à l'enfant et à ses descendants ; nonative : pas de groupe de fils, ses
 enfants vont dans la file déterministe), priority=N, maxvms=N. Imbrication : un VmWorld peut
 créer ses VmWorld.
 Priorité (1 à 9, 5 par défaut) : partage pondéré du processeur entre conteneurs frères (poids
 2^(p-1) : 9 ≈ 16 fois plus que 5), jamais de famine ; priority / priority: (WorldError hors de
 1-9), gardée par reset et les copies ; un conteneur ne change pas la sienne.
 Modèle : VmWorld makeTemplate (enfant en pause, avant toute donnée de la session), puis
 VmWorld fromTemplate : copie du modèle (VM_SPAWN from=), sans repasser par l'hôte."

DomainError subclass: WorldError [ ]

Object subclass: VmWorld [
  | id sem lock lastOutput placement pending suspended reason timeLimit outputLimit resultLimit sourceLimit lispQuota sealed truncated options source raw bootSources heapSize priority maxVms fileServer |
  "dans un enfant : le lien vers le parent, la marque de mémoire Lisp et le quota"
  ParentLink := nil.
  LispMark := 0.
  LispQuotaInChild := 0.
  Template := nil.
  "variables partagées par tous les domaines (étape 6) : le lien avec le conteneur parent et le modèle des conteneurs"
  VmWorld class >> sharedVariables [ ^#(#Template #ParentLink #LispMark #LispQuotaInChild) ]

  VmWorld class >> new [ ^self spawn: '' ]
  VmWorld class >> native [ ^self spawn: 'native' ]
  "dans le groupe de fils de la VM (quelques fils système pour tous ces conteneurs ; un conteneur
   qui attend n'occupe aucun fil)"
  VmWorld class >> pooled [ ^self spawn: 'pool' ]
  VmWorld class >> spawn: options [
    | r w |
    w := self basicNew.
    r := self primSpawn: options.
    r isNil ifTrue: [^WorldError signal: 'conteneur impossible (options, capacité retirée, ou quota de VM atteint)'].
    r = 0 ifTrue: [self serveParent].
    ^w setId: r options: options source: nil
  ]
  "copie d'un VmWorld qui attend (modèle) : il reprend son attente"
  VmWorld class >> cloneOf: aVmWorld [
    | r |
    r := self cloneIdOf: aVmWorld.
    r isNil ifTrue: [^WorldError signal: 'copie impossible : conteneur absent, natif, ou occupé'].
    ^(self basicNew setId: r options: '' source: aVmWorld) inheritKindFrom: aVmWorld
  ]
  "copie qui part avec des options en plus de VM_SPAWN from= (clock=T : une réplique, 89-replica.st)"
  VmWorld class >> cloneOf: aVmWorld options: aString [
    | r |
    r := self cloneIdOf: aVmWorld options: aString.
    r isNil ifTrue: [^WorldError signal: 'copie impossible : conteneur absent, natif, occupé, ou options refusées'].
    ^(self basicNew setId: r options: '' source: aVmWorld) inheritKindFrom: aVmWorld
  ]
  VmWorld class >> cloneIdOf: aVmWorld [ ^self cloneIdOf: aVmWorld options: '' ]
  VmWorld class >> cloneIdOf: aVmWorld options: aString [
    | r ch args |
    aVmWorld pause.
    ch := aVmWorld channel.
    args := 'from=' , aVmWorld id printString , ' ' , aString.
    "la pause peut arriver pendant une tranche : attendre que la VM source soit rendue"
    [[Job addWaiter: ch.
      r := Fs sys: 76 a: args b: nil.
      r = -11] whileTrue: [ch waitMs: nil]]
      ensure: [Job removeWaiter: ch].
    ^r < 0 ifTrue: [nil] ifFalse: [r]
  ]
  "modèle : clone du système fait maintenant (fin du noyau : avant toute donnée de la session),
   gardé en pause"
  VmWorld class >> makeTemplate [
    | t |
    "shared : son ancien tas devient le segment commun de ses copies (multicœur, étape 1 : #226)"
    t := self spawn: Platform current templatePlacement , ' shared'.
    t evaluate: 'nil'.
    t pause.
    Template := t.
    ^t
  ]
  VmWorld class >> template [ ^Template ]
  VmWorld class >> fromTemplate [
    Template isNil ifTrue: [^WorldError signal: 'pas de modèle de conteneur (VmWorld makeTemplate)'].
    ^self cloneOf: Template
  ]
  VmWorld class >> isChild [ ^ParentLink notNil ]
  "dans un enfant : le canal vers le parent (nil chez l'hôte)"
  VmWorld class >> parentLink [ ^ParentLink ]
  "système refait à vide dans l'enfant (tas de heapBytes octets), puis chaque fichier chargé dans
   l'ordre : un nom de fichier du noyau prend la source gardée au démarrage, sinon le chemin est lu
   (Fs) ; l'enfant sert ensuite les demandes par une boucle écrite en Lisp (noyau réduit : ni Wire
   ni Job) ; WorldError si un fichier manque ou échoue"
  VmWorld class >> bootFrom: fileNames size: heapBytes [ ^self bootFrom: fileNames size: heapBytes options: '' ]
  VmWorld class >> bootFrom: fileNames size: heapBytes options: options [
    | srcs |
    "fichier du noyau : son nom en symbole (source prise par le runtime, sans copie dans le tas)"
    srcs := fileNames asArray collect: [:f |
      (World kernelFileNames includes: f)
        ifTrue: [f asSymbol]
        ifFalse: [[Fs read: (Fs absolute: f)] on: FileError do: [:e | ^WorldError signal: f , ' : ' , e messageText]]].
    ^self bootFromSources: srcs size: heapBytes options: options names: fileNames asArray
  ]
  VmWorld class >> bootFromSources: sources size: heapBytes options: options [
    ^self bootFromSources: sources size: heapBytes options: options names: nil
  ]
  "names : nom de chaque source (message d'erreur « fichier : chargement en erreur : … »)"
  VmWorld class >> bootFromSources: sources size: heapBytes options: options names: names [
    | r w |
    r := self primBoot: options sources: sources asArray size: heapBytes.
    r isNil ifTrue: [^WorldError signal: 'démarrage impossible (options, sources, ou depuis un monde)'].
    w := self basicNew setId: r options: options source: nil.
    [w setBoot: sources asArray size: heapBytes] on: WorldError do: [:e | | t i k |
      t := e messageText.
      (t notEmpty and: [t first = $@]) ifFalse: [e pass].
      i := t indexOf: $ .
      k := (t copyFrom: 2 to: i - 1) asNumber.
      ^WorldError signal: ((names notNil and: [k notNil and: [k between: 1 and: names size]])
          ifTrue: [(names at: k) , ' : ']
          ifFalse: ['']) , 'chargement en erreur : ' , (t copyFrom: i + 1 to: t size) trimSeparators].
    ^w
  ]
  VmWorld class >> primBoot: options sources: anArray size: n [ <primitive: #vmWorldBootSourcesSize> ^nil ]

  "--- primitives (st/58-vmworld.lisp)"
  VmWorld class >> primSpawn: options [ <primitive: #vmWorldSpawn> ^nil ]
  VmWorld class >> primSend: n bytes: aString [ <primitive: #vmWorldSendBytes> ^-22 ]
  VmWorld class >> primReceive: n [ <primitive: #vmWorldReceive> ^-22 ]
  VmWorld class >> primState: n [ <primitive: #vmWorldState> ^-3 ]
  "aussi le placement : bit 64 = file déterministe de l'arbre"
  VmWorld class >> primState: n detail: aBoolean [ <primitive: #vmWorldState> ^-3 ]
  VmWorld class >> primKill: n [ <primitive: #vmWorldKill> ^-3 ]
  VmWorld class >> primFailure: n [ <primitive: #vmWorldFailure> ^nil ]
  VmWorld class >> primBudget: n n: k [ <primitive: #vmWorldBudget> ^-22 ]
  VmWorld class >> primSeal [ <primitive: #vmWorldSeal> ^false ]
  "runtime memory in use: heap-ptr less the free blocks of malloc (they are joined and reused)"
  VmWorld class >> primLispUsed [ <primitive: #vmWorldLispUsed> ^0 ]
  VmWorld class >> primDie: code [ <primitive: #vmWorldDie> ^nil ]
  "lien direct entre deux enfants (vats, étape 9) : 'pa pb' (numéro du canal vers l'autre dans
   chacun), ou nil"
  VmWorld class >> primLink: a with: b [ <primitive: #vmWorldLinkWith> ^nil ]
  "op des VM enfants à argument texte (86 VM_PRIORITY, 87 VM_MAXVMS) : son statut"
  VmWorld class >> primVmOp: op args: aString [ ^self primVmOp: op args: aString data: nil ]
  "bytes : octets de l'op (VM_SNAPSHOT append), nil sinon"
  VmWorld class >> primVmOp: op args: aString data: bytes [ <primitive: #vmWorldVmOpArgs> ^-22 ]
  "empreinte de la mémoire de cette VM (62 bits ; op MEM_DIGEST) : deux répliques qui ont reçu les
   mêmes entrées ont la même (plan Croquet, docs/journal/croquet.md)"
  VmWorld class >> memoryDigest [ ^self primVmOp: 91 args: '' ]
  "réplique : l'heure de l'entrée en cours (µs ; op REPLICA_CLOCK), qui ne recule jamais"
  VmWorld class >> replicaClock: us [ ^self primVmOp: 92 args: us printString ]
  "empreinte de la mémoire de l'enfant, calculée par lui"
  digest [ ^self evaluate: 'VmWorld memoryDigest' ]
  "priorité d'un enfant (VM_PRIORITY) : p nil = lecture, sinon l'ancienne et p posée ; statut
   négatif (-22 hors de 1-9, -3 inconnu, -1 pour soi-même)"
  VmWorld class >> primPriority: n set: p [
    ((n isKindOf: Integer) and: [p isNil or: [p isKindOf: Integer]]) ifFalse: [^-22].
    ^self primVmOp: 86 args: n printString , (p isNil ifTrue: [''] ifFalse: [' ' , p printString])
  ]
  "quota de VM d'un enfant (VM_MAXVMS) : k nil = ses descendants vivants, sinon sa nouvelle
   limite (-1 = aucune) → l'ancienne (-1 = aucune)"
  VmWorld class >> primMaxVms: n set: k [
    ((n isKindOf: Integer) and: [k isNil or: [k isKindOf: Integer]]) ifFalse: [^-22].
    ^self primVmOp: 87 args: n printString , (k isNil ifTrue: [''] ifFalse: [' ' , (k < 0 ifTrue: ['-'] ifFalse: [k printString])])
  ]
  "priorité de ce conteneur, vue de l'intérieur (5 pour l'hôte)"
  VmWorld class >> ownPriority [ ^self primPriority: 0 set: nil ]

  "--- côté enfant : boucle de service (ne rend jamais la main)"
  VmWorld class >> serveParent [
    | req |
    Delay resetAfterCopy.
    Vat resetAfterCopy.
    VmChannel resetAfterCopy.
    WeakRegistry resetAfterCopy.
    LowSpaceWatcher resetAfterCopy.
    VatConnection resetAfterCopy.
    ParentLink := VmChannel id: 0.
    self serveRequests
  ]
  VmWorld class >> serveRequests [
    | req |
    [true] whileTrue: [
      req := [Wire decode: ParentLink receive] on: Error do: [:e | nil].
      ((req isKindOf: Array) and: [req notEmpty and: [req first = #eval]])
        ifTrue: [self serveEval: req]
        ifFalse: [
          (req = #(#confine) and: [(Primitive currentPort isKindOf: RemotePort) not]) ifTrue: [self confine].
          "une réplique (89-replica.st) : la boucle de service devient la sienne"
          req = #(#replica) ifTrue: [self reply: {#ok. true. 'true'. ''}. ^ReplicaWorld serve].
          self reply: (self handle: req)]]
  ]
  "confiné (pour toujours) : un RemotePort vers le parent, imposé à un processus neuf qui reprend le
   service ; tout ce qui tourne ensuite dans l'enfant (évaluations, chargements, leurs processus, le
   lecteur du canal) en hérite et ne peut pas le retirer ; celui-ci n'a plus rien à faire"
  VmWorld class >> confine [
    | port p |
    port := RemotePort new.
    port confine.
    p := [port connect: RpcVmTransport toParent.
          self reply: {#ok. true. 'true'. ''}.
          self serveRequests] newProcess.
    p imposePrimitivePort: port.
    p resume.
    Semaphore new wait
  ]
  VmWorld class >> reply: anArray [
    (LispQuotaInChild > 0 and: [self primLispUsed - LispMark > LispQuotaInChild]) ifTrue: [self primDie: 4].
    ParentLink send: (self encodeReply: anArray)
  ]
  "évaluation dans un processus à part : un message du parent pendant qu'elle tourne (#abort) la
   termine (ses ensure: s'exécutent) ; le monde garde son état"
  VmWorld class >> serveEval: req [
    | result finished proc next |
    finished := false.
    proc := [result := self handle: req. finished := true. ParentLink wake] fork.
    [Job addWaiter: ParentLink. finished or: [(next := ParentLink tryReceive) notNil]]
      whileFalse: [ParentLink waitMs: nil].
    Job removeWaiter: ParentLink.
    finished ifTrue: [^self reply: result].
    proc terminate.
    self reply: {#error. 'évaluation abandonnée'. ''}
  ]
  VmWorld class >> handle: req [
    | out value err kind m |
    ((req isKindOf: Array) and: [req notEmpty]) ifFalse: [^{#error. 'demande invalide'. ''}].
    kind := req first.
    kind = #seal ifTrue: [self primSeal. ^{#ok. true. 'true'. ''}].
    "déjà confiné (une copie d'un conteneur confiné l'est)"
    kind = #confine ifTrue: [^{#ok. true. 'true'. ''}].
    kind = #quota ifTrue: [LispMark := self primLispUsed. LispQuotaInChild := req at: 2. ^{#ok. true. 'true'. ''}].
    kind = #at ifTrue: [value := Smalltalk at: (req at: 2) asSymbol ifAbsent: [nil].
      ^{#ok. value. ([value printString] on: Error do: [:e | 'an object']). ''}].
    kind = #atPut ifTrue: [
      ^[Smalltalk at: (req at: 2) asSymbol put: (req at: 3). {#ok. true. 'true'. ''}]
        on: Error do: [:e | {#error. 'globales non modifiables (scellé)'. ''}]].
    err := nil.
    out := Transcript capture: [
      kind = #load
        ifTrue: [err := [Smalltalk loadSource: (req at: 2)] on: Error do: [:e | e messageText]]
        ifFalse: [
          m := StCompiler compileRequest: (req at: 2).
          (m isKindOf: Array)
            ifTrue: [err := 'erreur de compilation : ' , (m at: 2)]
            ifFalse: [value := [m valueWithReceiver: nil] on: Error do: [:e | err := e messageText. nil]]]].
    err notNil ifTrue: [^{#error. err. out}].
    ^{#ok. value. ([value printString] on: Error do: [:e | 'an object']). out}
  ]
  "une seule fois : une valeur que Wire ne sait pas copier devient nil (le parent garde son printString)"
  VmWorld class >> encodeReply: reply [
    ^[Wire encode: reply] on: Error do: [:e |
      [Wire encode: (reply copy at: 2 put: nil; yourself)] on: Error do: [:e2 | Wire encode: {#error. e2 messageText. ''}]]
  ]

  "--- côté parent"
  setId: n options: o source: src [
    id := n. options := o. source := src.
    placement := ((o substrings includes: 'det') or: [o substrings includes: 'green']) ifTrue: [#det] ifFalse: [#pool].
    lock := Semaphore forMutualExclusion. lastOutput := ''. pending := ''.
    suspended := false. reason := #budget. truncated := false. sealed := false.
    timeLimit := 0. outputLimit := 0. resultLimit := 0. sourceLimit := 0. lispQuota := 0
  ]
  "enfant démarré depuis des sources : premier message = le résultat du démarrage"
  setBoot: sources size: n [
    raw := true. bootSources := sources. heapSize := n.
    ^lock critical: [self await: nil]
  ]
  isRaw [ ^raw == true ]
  "cadres et lignes que l'enfant ajoute autour du code évalué (pile d'une erreur) : un enfant
   démarré depuis des fichiers l'enveloppe comme World>>wrap: (2 lignes, un bloc dans on:do:)"
  envelopeFrames [ ^self isRaw ifTrue: [4] ifFalse: [0] ]
  envelopeLines [ ^self isRaw ifTrue: [2] ifFalse: [0] ]
  bootSourcesOrNil [ ^bootSources ]
  heapSizeOrNil [ ^heapSize ]
  "copie d'un monde : même genre (démarré depuis des sources ou copie du système)"
  inheritKindFrom: aVmWorld [
    raw := aVmWorld isRaw. bootSources := aVmWorld bootSourcesOrNil. heapSize := aVmWorld heapSizeOrNil.
    source := aVmWorld.
    "copie d'un conteneur confiné : confinée aussi, ses fichiers servis ici sous la même politique"
    aVmWorld isConfined ifTrue: [self serveFiles: aVmWorld fileServer policy]
  ]
  id [ ^id ]
  "#pool (groupe de fils du processus, temps réel) ou #det (file déterministe de l'arbre, servie
   par la VM racine : placement par défaut sous horloge virtuelle)"
  placement [
    | b |
    b := VmWorld primState: id detail: true.
    ^(b >= 0 and: [(b bitAnd: 64) ~= 0]) ifTrue: [#det] ifFalse: [placement]
  ]
  channel [ ^VmChannel id: id ]
  state [
    | b |
    b := VmWorld primState: id.
    b < 0 ifTrue: [^#gone].
    (b bitAnd: 8) ~= 0 ifTrue: [^#dead].
    (b bitAnd: 4) ~= 0 ifTrue: [^#done].
    suspended ifTrue: [^#suspended].
    (b bitAnd: 32) ~= 0 ifTrue: [^#paused].
    (b bitAnd: 2) ~= 0 ifTrue: [^#waiting].
    ^#running
  ]
  isAlive [ | b | b := VmWorld primState: id. ^b >= 0 and: [(b bitAnd: 1) ~= 0] ]
  isDead [ ^self isAlive not ]
  isSuspended [ ^suspended and: [self isAlive] ]
  suspendReason [ ^reason ]
  "texte que l'enfant a écrit avant de mourir d'une erreur (message et pile du runtime), ou nil"
  deathDetail [
    | f i |
    f := VmWorld primFailure: id.
    f isNil ifTrue: [^nil].
    i := f indexOf: (Character value: 10).
    ^i = 0 ifTrue: [nil] ifFalse: [f copyFrom: i + 1 to: f size]
  ]
  deathReason [
    | f i |
    f := VmWorld primFailure: id.
    f isNil ifTrue: [^(VmWorld primState: id) < 0 ifTrue: ['détruit'] ifFalse: [nil]].
    "première ligne : l'erreur de la VM (la suite : deathDetail)"
    i := f indexOf: (Character value: 10).
    i > 0 ifTrue: [f := f copyFrom: 1 to: i - 1].
    f = 'trap 2' ifTrue: [^'tas plein'].
    f = 'trap 3' ifTrue: [^'message non compris (erreur du runtime)'].
    f = 'trap 4' ifTrue: [^'mémoire Lisp épuisée (quota)'].
    f = 'trap 5' ifTrue: [^'temps dépassé'].
    f = 'trap 9' ifTrue: [^'erreur fatale'].
    ^f
  ]
  kill [
    | c |
    VmWorld primKill: id.
    c := self channel connectionOrNil.
    c isNil ifFalse: [c breakAll].
    "un canal RPC sur ce lien apprend la fin (88-rpc.st)"
    self channel rpcArrived
  ]
  "--- priorité (1 à 9) : part du processeur parmi les conteneurs frères"
  priority [
    | p |
    p := VmWorld primPriority: id set: nil.
    ^p > 0 ifTrue: [p] ifFalse: [priority ifNil: [5]]
  ]
  priority: p [
    | r |
    ((p isKindOf: Integer) and: [p between: 1 and: 9]) ifFalse: [^WorldError signal: 'priorité de 1 à 9 attendue'].
    r := VmWorld primPriority: id set: p.
    r < 0 ifTrue: [^WorldError signal: 'conteneur mort'].
    priority := p
  ]
  "poids de la priorité : 16 à 5 (part relative du processeur, ×2 par cran)"
  weight [ ^1 bitShift: self priority - 1 ]
  "--- quota de VM : au plus n VM dans la descendance de ce conteneur (nil = aucune limite) ; au-delà
   une création y échoue (VmWorld spawn: → WorldError)"
  maxVms [ ^maxVms ]
  maxVms: n [
    | r |
    (n isNil or: [(n isKindOf: Integer) and: [n >= 0]]) ifFalse: [^WorldError signal: 'nombre de VM attendu'].
    r := VmWorld primMaxVms: id set: (n ifNil: [-1]).
    r < -1 ifTrue: [^WorldError signal: 'conteneur mort'].
    maxVms := n
  ]
  "VM vivantes dans la descendance de ce conteneur"
  vmCount [ | r | r := VmWorld primMaxVms: id set: nil. ^r max: 0 ]
  "après une remise à neuf (nouvel enfant) : la priorité et le quota choisis sont reposés"
  restorePriority [
    priority isNil ifFalse: [VmWorld primPriority: id set: priority].
    maxVms isNil ifFalse: [VmWorld primMaxVms: id set: maxVms]
  ]
  pause [ VmWorld primBudget: id n: 0 ]
  unpause [ VmWorld primBudget: id n: nil ]
  "sortie de la dernière évaluation (output : depuis le dernier appel)"
  lastOutput [ ^lastOutput ]
  output [ | o | o := pending. pending := ''. ^o ]
  outputTruncated [ ^truncated ]
  printOn: aStream [ aStream nextPutAll: 'a VmWorld '; print: id; nextPutAll: ' ('; nextPutAll: self placement; nextPutAll: ', '; nextPutAll: self state; nextPutAll: ')' ]

  "--- limites (0 = aucune)"
  timeLimit: ms [ timeLimit := ms ]
  timeLimit [ ^timeLimit ]
  outputLimit: bytes [ outputLimit := bytes ]
  outputLimit [ ^outputLimit ]
  resultLimit: bytes [ resultLimit := bytes ]
  resultLimit [ ^resultLimit ]
  sourceLimit: bytes [ sourceLimit := bytes ]
  sourceLimit [ ^sourceLimit ]
  lispQuota: bytes [ lispQuota := bytes. self setting: {#quota. bytes} ]
  lispQuota [ ^lispQuota ]
  "scellé pour toujours (on ne descelle pas un enfant)"
  sealed: aBoolean [
    aBoolean ifTrue: [self setting: #(#seal). sealed := true]
      ifFalse: [sealed ifTrue: [^WorldError signal: 'un conteneur scellé le reste']]
  ]
  isSealed [ ^sealed ]
  "confiné pour toujours : les appels système de l'enfant (fichiers, environnement, sortie,
   terminal) sont servis par ce VmWorld sous la politique aPort (un port : FilterPort,
   RecordingPort, FileAccessPort…), les autres refusés sauf ceux propres à la VM ; l'enfant ne crée
   pas de conteneur (88-rpcprims.st, RemotePort>>confine)"
  confineFiles: aPort [
    raw == true ifTrue: [^WorldError signal: 'un conteneur démarré depuis des sources ne se confine pas'].
    fileServer isNil ifFalse: [^WorldError signal: 'conteneur déjà confiné'].
    self serveFiles: aPort.
    self setting: #(#confine)
  ]
  serveFiles: aPort [ fileServer := PrimitiveServer on: (RpcVmTransport toWorld: self) policy: aPort ]
  isConfined [ ^fileServer notNil ]
  fileServer [ ^fileServer ]
  "remis à neuf depuis sa source, sans scellé (le seul moyen de desceller : l'état est perdu)"
  resetUnsealed [ sealed := false. ^self reset ]
  "même conteneur, remis à neuf depuis sa source (l'hôte, ou le modèle dont il est copié) ; ses
   limites et son scellé sont repris"
  reset [ ^lock critical: [self rebuild] ]
  "remise à neuf, le verrou déjà pris (aussi par abandon, depuis une demande)"
  rebuild [
    VmWorld primKill: id.
    raw == true
      ifTrue: [
        id := VmWorld primBoot: options sources: bootSources size: heapSize.
        id isNil ifTrue: [^WorldError signal: 'remise à zéro impossible'].
        suspended := false. pending := ''. truncated := false.
        self await: nil]
      ifFalse: [
        id := source isNil
          ifTrue: [VmWorld primSpawn: options]
          ifFalse: [self class cloneIdOf: source].
        (id isNil or: [id = 0]) ifTrue: [id = 0 ifTrue: [VmWorld serveParent]. ^WorldError signal: 'remise à zéro impossible'].
        suspended := false. pending := ''. truncated := false].
    self restorePriority.
    lispQuota > 0 ifTrue: [self direct: {#quota. lispQuota}].
    sealed ifTrue: [self direct: #(#seal)].
    fileServer isNil ifFalse: [
      fileServer close.
      self serveFiles: fileServer policy.
      self direct: #(#confine)].
    ^self
  ]
  "demande, le verrou déjà pris"
  direct: anArray [
    self channel send: (self encodeRequest: anArray).
    ^self awaitUntimed
  ]
  "réglage (quota, scellé) : une demande du système, pas une évaluation ; la limite de temps ne
   s'y applique pas (un conteneur dans un Web Worker peut mettre un moment à démarrer : la réponse
   arriverait après, et serait prise pour celle de la demande suivante)"
  setting: anArray [
    ^lock critical: [
      suspended ifTrue: [self abandon].
      self channel send: (self encodeRequest: anArray).
      self awaitUntimed]
  ]
  awaitUntimed [
    | t |
    t := timeLimit.
    timeLimit := 0.
    ^[self await: nil] ensure: [timeLimit := t]
  ]

  "--- évaluation : une à la fois par conteneur (les autres processus attendent leur tour)"
  evaluate: aString [ ^self evaluate: aString timeoutMs: nil ]
  evaluate: aString timeoutMs: ms [
    | r |
    self checkSource: aString.
    r := lock critical: [
      suspended ifTrue: [self abandon].
      self unpause.
      self channel send: (self encodeRequest: {#eval. aString}).
      self channel receiveTimeoutMs: ms].
    r isNil ifTrue: [
      "mort pendant l'attente (tas plein…) : sa raison, pas un délai dépassé"
      (ms isNil or: [self isAlive not]) ifTrue: [^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['détruit'])].
      self kill. ^WorldError signal: 'temps dépassé (' , ms printString , ' ms) : conteneur détruit'].
    ^self finish: r
  ]
  "au plus n instructions de la VM (nil : sans limite) : nil si elles ne suffisent pas ou si le
   temps est dépassé (isSuspended, suspendReason, resume:) ; l'enfant est en pause ensuite"
  evaluate: aString budget: n [
    self checkSource: aString.
    ^self request: {#eval. aString} budget: n
  ]
  resume: n [
    suspended ifFalse: [^WorldError signal: 'aucune évaluation suspendue'].
    ^lock critical: [self await: n]
  ]
  load: aString [
    | r |
    sealed ifTrue: [^WorldError signal: 'conteneur scellé : chargement refusé'].
    self checkSource: aString.
    [self request: {#load. aString} budget: nil]
      on: WorldError do: [:e |
        self isAlive ifFalse: [^WorldError signal: e messageText].
        ^WorldError signal: 'chargement en erreur : ' , e messageText trimSeparators].
    "temps dépassé pendant un chargement : il ne se reprend pas, le monde est détruit"
    suspended ifTrue: [suspended := false. self kill. ^WorldError signal: 'conteneur mort : temps dépassé'].
    ^self
  ]
  at: aName [
    self isAlive ifFalse: [^WorldError signal: 'conteneur mort'].
    ^self request: {#at. aName asString} budget: nil
  ]
  "valeur copiée (un objet que Wire ne sait pas copier devient nil)"
  at: aName put: aValue [
    | v |
    self isAlive ifFalse: [^WorldError signal: 'conteneur mort'].
    v := [Wire encode: aValue. aValue] on: Error do: [:e | nil].
    self request: {#atPut. aName asString. v} budget: nil.
    ^aValue
  ]
  checkSource: aString [
    self isAlive ifFalse: [^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['détruit'])].
    (sourceLimit > 0 and: [aString size > sourceLimit]) ifTrue: [^WorldError signal: 'source trop grande (' , aString size printString , ' octets)']
  ]
  request: anArray budget: n [
    ^lock critical: [
      suspended ifTrue: [self abandon].
      self channel send: (self encodeRequest: anArray).
      self await: n]
  ]
  "une nouvelle demande abandonne l'évaluation suspendue : son processus est terminé dans l'enfant
   (l'état du monde est gardé) ; un enfant démarré depuis des fichiers est remis à neuf"
  abandon [
    raw == true ifTrue: [suspended := false. ^self rebuild].
    self channel send: (Wire encode: #(#abort)).
    suspended := false.
    [self awaitUntimed] on: WorldError do: [:e | nil]
  ]
  "évaluation pour un enfant démarré depuis des sources : o, le do-it enveloppé compilé ici au format
   de l'objet du noyau (KernelObject, étape 7b de #299 : l'enfant n'a pas besoin de compilateur), ou
   ! et l'erreur de compilation, puis un octet nul et le texte (repli d'un runtime qui ne lit pas
   l'objet)"
  "l'enfant a-t-il un compilateur (84-stcompiler.st dans ses fichiers) ? sinon ses évaluations
   sont compilées ici (objectRequest:)"
  childCompiles [ ^bootSources notNil and: [bootSources includes: #'84-stcompiler.st'] ]
  objectRequest: aString [
    | src r |
    src := '| worldValue worldError |' , (String with: Character lf) , 'worldValue := [[' , (String with: Character lf) ,
      aString , (String with: Character lf) ,
      '] value] on: Error do: [:e | worldError := e messageText. nil].' , (String with: Character lf) ,
      '{worldValue. [worldValue printString] on: Error do: [:e | ''an object'']. worldError}'.
    r := KernelObject doItObjectOf: src.
    ^'o' , ((r isKindOf: StCompileError) ifTrue: ['!' , r messageText] ifFalse: [r]) , (String with: (Character value: 0)) , aString
  ]
  "demande : Wire, ou pour un enfant démarré depuis des sources, un octet (e l s q) et le texte"
  encodeRequest: anArray [
    | k |
    raw == true ifFalse: [^Wire encode: anArray].
    k := anArray first.
    k = #eval ifTrue: [^self childCompiles ifTrue: ['e' , (anArray at: 2)] ifFalse: [self objectRequest: (anArray at: 2)]].
    k = #load ifTrue: [^'l' , (anArray at: 2)].
    k = #seal ifTrue: [^'s'].
    k = #quota ifTrue: [^'q' , (anArray at: 2) printString].
    ^WorldError signal: 'demande non comprise par un conteneur démarré depuis des sources : ' , k
  ]
  "budget accordé, puis attente : réponse, pause (budget épuisé), temps dépassé, ou mort"
  await: n [
    | ch m b end |
    VmWorld primBudget: id n: n.
    ch := self channel.
    end := timeLimit > 0 ifTrue: [Delay millisecondClock + timeLimit] ifFalse: [nil].
    [Job addWaiter: ch.
     (m := ch tryReceive) notNil
       or: [(b := VmWorld primState: id) < 0
       or: [(b bitAnd: 1) = 0
       or: [(n notNil and: [(b bitAnd: 32) ~= 0])
       or: [end notNil and: [Delay millisecondClock >= end]]]]]]
      whileFalse: [ch waitMs: (end isNil ifTrue: [nil] ifFalse: [end - Delay millisecondClock max: 1])].
    Job removeWaiter: ch.
    m notNil ifTrue: [
      suspended := false.
      n notNil ifTrue: [self pause].
      (resultLimit > 0 and: [m size > resultLimit]) ifTrue: [^WorldError signal: 'réponse trop grande'].
      ^self finish: m].
    self isAlive ifFalse: [suspended := false. ^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['détruit'])].
    "en pause (budget épuisé) ou temps dépassé : l'évaluation reprendra par resume:"
    self pause.
    suspended := true.
    reason := (end notNil and: [Delay millisecondClock >= end]) ifTrue: [#time] ifFalse: [#budget].
    ^nil
  ]
  finish: aString [
    | reply |
    reply := Wire decode: aString.
    reply first = #error ifTrue: [self noteOutput: (reply at: 3). ^WorldError signal: (reply at: 2)].
    self noteOutput: (reply at: 4).
    "valeur non copiable (nil) : son printString"
    ((reply at: 2) isNil and: [(reply at: 3) ~= 'nil']) ifTrue: [^reply at: 3].
    ^reply at: 2
  ]
  noteOutput: aString [
    lastOutput := aString.
    pending := pending , aString.
    (outputLimit > 0 and: [pending size > outputLimit]) ifTrue: [pending := pending copyFrom: 1 to: outputLimit. truncated := true]
  ]
  "évaluation dans un processus à part : la réponse arrive dans un VmReply"
  evaluateLater: aString [
    | r |
    r := VmReply new.
    [r resolve: [self evaluate: aString]] fork.
    ^r
  ]

  "--- synchronisation du code (hash des classes, étape 5)"
  "{nom. classHash. localHash} de chaque classe nommée, calculés dans le conteneur (nil, nil :
   absente) ; un seul aller-retour"
  codeHashesOf: names [
    | s |
    s := WriteStream on: (String new: 256).
    s nextPutAll: '{'.
    names doWithIndex: [:n :i | i > 1 ifTrue: [s nextPutAll: '. ']. s nextPutAll: n asString quotedLiteral].
    s nextPutAll: '} collect: [:n | | c | c := Smalltalk at: n asSymbol ifAbsent: [nil]. (c isKindOf: Behavior) ifTrue: [{n. c classHash. c localHash}] ifFalse: [{n. nil. nil}]]'.
    ^self evaluate: s contents
  ]
  "la classe du conteneur est-elle exactement aClass (forme et code, ancêtres compris) ?"
  hasSameClass: aClass [ ^((self codeHashesOf: {aClass name asString}) first at: 2) = aClass classHash ]
  "rend les classes de aCollection identiques dans le conteneur, en n'envoyant que les classes
   absentes ou dont la définition propre diffère (localHash) : superclasses d'abord, texte complet
   (fileOutString) chargé, puis méthodes en trop retirées, puis vérification. Rend un
   CodeSyncReport : #same (même classHash), #sameCode (définition propre identique, ancêtres
   différents : pas envoyée), #sent (envoyée, vérifiée), #failed (chargement refusé, ou encore
   différente : variable retirée ou réordonnée, format, superclasse que le chargeur ne change pas)"
  syncClasses: aCollection [
    | classes hashes report toSend after states |
    classes := (aCollection collect: [:c | c instanceClass]) asArray.
    classes := classes asArray sort: [:a :b | | da db |
      da := a allSuperclasses size. db := b allSuperclasses size.
      da < db or: [da = db and: [a name <= b name]]]; yourself.
    report := CodeSyncReport new.
    classes isEmpty ifTrue: [^report].
    hashes := self codeHashesOf: (classes collect: [:c | c name asString]).
    "état de chaque classe : {état. message}"
    states := IdentityDictionary new.
    toSend := OrderedCollection new.
    classes with: hashes do: [:c :h |
      (h at: 2) = c classHash
        ifTrue: [states at: c put: {#same. nil}]
        ifFalse: [(h at: 3) = c localHash
          ifTrue: [states at: c put: {#sameCode. nil}]
          ifFalse: [toSend add: c]]].
    toSend do: [:c |
      [self load: c fileOutString. self removeSelectorsNotIn: c]
        on: WorldError do: [:e | states at: c put: {#failed. e messageText}]].
    toSend := toSend reject: [:c | states includesKey: c].
    toSend isEmpty ifFalse: [
      after := self codeHashesOf: (toSend collect: [:c | c name asString]).
      toSend with: after do: [:c :h |
        states at: c put: ((h at: 3) = c localHash ifTrue: [{#sent. nil}] ifFalse: [{#failed. 'encore différente après envoi'}])]].
    classes do: [:c | | st | st := states at: c. report note: c name asString status: (st at: 1) message: (st at: 2)].
    ^report
  ]
  "retire de la classe du conteneur les méthodes (des deux côtés) que aClass n'a pas"
  removeSelectorsNotIn: aClass [
    | name sels code |
    name := aClass name asString.
    sels := self evaluate: '{' , name , ' selectors. ' , name , ' class selectors}'.
    code := WriteStream on: (String new: 128).
    ((sels at: 1) reject: [:x | aClass includesSelector: x asSymbol]) do: [:x |
      code nextPutAll: name; nextPutAll: ' removeSelector: '; nextPutAll: x asSymbol printString; nextPutAll: '. '].
    ((sels at: 2) reject: [:x | aClass class includesSelector: x asSymbol]) do: [:x |
      code nextPutAll: name; nextPutAll: ' class removeSelector: '; nextPutAll: x asSymbol printString; nextPutAll: '. '].
    code contents isEmpty ifFalse: [self evaluate: code contents , 'nil']
  ]
]

"compte rendu d'une synchronisation du code (VmWorld>>syncClasses:) : nom de classe → état"
Object subclass: CodeSyncReport [
  | entries |
  init [ entries := OrderedCollection new ]
  CodeSyncReport class >> new [ ^self basicNew init ]
  note: aName status: aSymbol [ ^self note: aName status: aSymbol message: nil ]
  note: aName status: aSymbol message: aString [ entries add: {aName. aSymbol. aString} ]
  includes: aName [ ^entries anySatisfy: [:e | (e at: 1) = aName] ]
  statusOf: aName [ ^(entries detect: [:e | (e at: 1) = aName] ifNone: [^nil]) at: 2 ]
  messageOf: aName [ ^(entries detect: [:e | (e at: 1) = aName] ifNone: [^nil]) at: 3 ]
  "{nom. état} de chaque classe, dans l'ordre"
  statuses [ ^(entries collect: [:e | {e at: 1. e at: 2}]) asArray ]
  namesWith: aSymbol [ ^((entries select: [:e | (e at: 2) == aSymbol]) collect: [:e | e at: 1]) asArray ]
  isOk [ ^(entries anySatisfy: [:e | (e at: 2) == #failed]) not ]
  printOn: aStream [
    aStream nextPutAll: 'a CodeSyncReport('.
    entries do: [:e | aStream nextPutAll: (e at: 1); nextPutAll: ' '; nextPutAll: (e at: 2)] separatedBy: [aStream nextPutAll: ', '].
    aStream nextPut: $)
  ]
]

"un sens de communication avec une VM enfant (id ≥ 1) ou avec le parent (id = 0) : le
 processus qui attend est réveillé par le vecteur 19 (Job handleEvents → wake). Un seul canal par
 lien (VmChannel id:). Les messages des vats (premier octet $V, 89-vatlink.st) passent sur le même
 lien : tryReceive les remet à la connexion des vats (vatMessage:) et ne rend que les autres ; un
 autre lecteur (la pompe des vats) range ceux-ci dans inbox."
Object subclass: VmChannel [
  | id sem inbox connection vatQueue vatLock vatOwner rpcQueue rpcWaiter replica |
  Channels := nil.
  "The table is read and written without preemption: several processes look up channels at once
   (evaluateLater: forks one per evaluation), and a Dictionary preempted inside at:put: or grow
   answers nil, or a stale index, to the others. Interrupts off rather than a lock: a copy of the VM
   keeps only the process that made it, and would never see a lock held by another released"
  VmChannel class >> atomically: aBlock [ ^Smalltalk withoutInterrupts: aBlock ]
  VmChannel class >> id: n [
    ^self atomically: [
      Channels isNil ifTrue: [Channels := Dictionary new].
      Channels at: n ifAbsent: [Channels at: n put: (self new setId: n)]]
  ]
  "copie de la VM : les canaux de l'hôte ne sont pas ceux de la copie"
  VmChannel class >> resetAfterCopy [ Channels := nil ]
  VmChannel class >> forget: n [ self atomically: [Channels isNil ifFalse: [Channels removeKey: n ifAbsent: [nil]]] ]
  "the channels known now (a copy)"
  VmChannel class >> all [ ^self atomically: [Channels isNil ifTrue: [#()] ifFalse: [Channels values asArray]] ]
  setId: n [ id := n. sem := Semaphore new. inbox := OrderedCollection new.
    vatQueue := OrderedCollection new. vatLock := Semaphore forMutualExclusion ]
  id [ ^id ]
  send: aString [
    | r |
    r := VmWorld primSend: id bytes: aString.
    r < 0 ifTrue: [^WorldError signal: 'envoi impossible : conteneur fini ou inconnu'].
    ^aString
  ]
  "message reçu (hors vats), ou nil s'il n'y en a pas (ou plus : conteneur fini)"
  tryReceive [
    | r |
    r := Smalltalk withoutInterrupts: [inbox isEmpty ifTrue: [nil] ifFalse: [inbox removeFirst]].
    r isNil ifTrue: [[(r := self receiveOne) == #vat or: [r == #rpc]] whileTrue: [r == #vat ifTrue: [self vatArrived] ifFalse: [self rpcArrived]]].
    "les messages des vats arrivés avant la réponse sont remis avant qu'elle soit rendue (ordre E :
     la réponse d'une évaluation ne devance pas ce que le conteneur a envoyé avant elle)"
    r isNil ifFalse: [self runVatQueue].
    ^r
  ]
  "un message lu : celui des vats est mis, sans préemption entre la lecture et l'ajout, dans la file
   des vats (#vat), que seule la pompe vide : deux lecteurs du canal (un processus qui attend une
   réponse, la pompe) ne peuvent plus remettre deux messages dans le désordre ; nil : rien"
  receiveOne [
    ^Smalltalk withoutInterrupts: [| r |
      r := VmWorld primReceive: id.
      (r isString and: [r notEmpty and: [(r at: 1) == $V]])
        ifTrue: [self vatQueue add: r. #vat]
        ifFalse: [
          (r isString and: [r notEmpty and: [(r at: 1) == $R]])
            ifTrue: [self rpcQueue add: r. #rpc]
            ifFalse: [r isString ifTrue: [r] ifFalse: [nil]]]]
  ]
  "lit tout ce qui est arrivé : les autres messages gardés (et le lecteur réveillé), puis ceux des
   vats remis dans l'ordre d'arrivée (par la pompe seulement)"
  drain [
    | r m |
    [(r := self receiveOne) notNil] whileTrue: [
      r == #rpc ifTrue: [self rpcArrived].
      (r == #vat or: [r == #rpc]) ifFalse: [Smalltalk withoutInterrupts: [inbox add: r]. self wake]].
    self runVatQueue
  ]
  "remet les messages des vats en attente, dans l'ordre d'arrivée : un seul processus à la fois les
   retire et les traite (la pompe ou un lecteur qui va rendre une réponse) ; sans effet pour celui
   qui les traite déjà (un traitement qui lit le canal)"
  runVatQueue [
    | m |
    vatOwner == Processor activeProcess ifTrue: [^self].
    vatLock isNil ifTrue: [Smalltalk withoutInterrupts: [vatLock isNil ifTrue: [vatLock := Semaphore forMutualExclusion]]].
    vatLock critical: [
      vatOwner := Processor activeProcess.
      [[(m := Smalltalk withoutInterrupts: [self vatQueue isEmpty ifTrue: [nil] ifFalse: [vatQueue removeFirst]]) notNil]
        whileTrue: [self vatMessage: m]]
        ensure: [vatOwner := nil]]
  ]
  "file créée au besoin (canal d'avant un rechargement de ce fichier)"
  vatQueue [ ^vatQueue ifNil: [vatQueue := OrderedCollection new] ]
  "messages des canaux RPC (premier octet $R, 88-rpc.st : RpcVmTransport), dans l'ordre d'arrivée"
  rpcQueue [ ^rpcQueue ifNil: [rpcQueue := OrderedCollection new] ]
  takeRpc [ ^Smalltalk withoutInterrupts: [self rpcQueue isEmpty ifTrue: [nil] ifFalse: [rpcQueue removeFirst]] ]
  rpcWaiter: anObject [ rpcWaiter := anObject ]
  "the waiter is read once: the transport's reader can close it (rpcWaiter: nil) in another process
   between the test and the send, as VmWorld>>kill races the end of its reader (#690); waking a
   closed transport is harmless"
  rpcArrived [ | w | w := rpcWaiter. w isNil ifFalse: [w wake] ]
  "le conteneur de ce canal est-il fini (toujours faux pour le parent) ?"
  isGone [ ^id > 0 and: [| b | b := VmWorld primState: id. b < 0 or: [(b bitAnd: 1) = 0]] ]
  "un message des vats attend dans la file (89-vatlink.st réveille la pompe de la connexion)"
  vatArrived [ ]
  "message des vats (89-vatlink.st le remet à sa connexion)"
  vatMessage: aString [ ]
  connectionOrNil [ ^connection ]
  "dans une réplique (89-replica.st), sur le canal du parent : son état (ReplicaState)"
  replica [ ^replica ]
  replica: aReplicaState [ replica := aReplicaState ]
  receive [ ^self receiveTimeoutMs: nil ]
  "nil si le temps est dépassé ou si le conteneur n'est plus vivant (sans message en attente)"
  receiveTimeoutMs: ms [
    | m end |
    end := ms isNil ifTrue: [nil] ifFalse: [Delay millisecondClock + ms].
    [Job addWaiter: self.
     (m := self tryReceive) notNil
       or: [(id > 0 and: [| b | b := VmWorld primState: id. b < 0 or: [(b bitAnd: 1) = 0]])
       or: [end notNil and: [Delay millisecondClock >= end]]]]
      whileFalse: [self waitMs: (end isNil ifTrue: [nil] ifFalse: [end - Delay millisecondClock max: 1])].
    Job removeWaiter: self.
    ^m
  ]
  waitMs: ms [ ms isNil ifTrue: [sem wait] ifFalse: [sem waitTimeoutMs: ms] ]
  wake [ sem signal ]
]

"réponse à venir d'une évaluation (evaluateLater:)"
Object subclass: VmReply [
  | done value error sem |
  init [ sem := Semaphore new. done := false ]
  VmReply class >> new [ ^self basicNew init ]
  resolve: aBlock [
    [value := aBlock value] on: Error do: [:e | error := e messageText].
    done := true.
    sem signal
  ]
  isReady [ ^done ]
  value [
    done ifFalse: [sem wait. sem signal].
    error notNil ifTrue: [^WorldError signal: error].
    ^value
  ]
]

Delay class extend [
  "copie de la VM (VmWorld) : les échéances des processus oubliés ne servent plus"
  resetAfterCopy [ DelayQueue := OrderedCollection new. self primSchedule: nil ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay DelayQueue Dictionary DomainError Error FileError Fs IdentityDictionary
  Integer Job KernelObject LowSpaceWatcher Object OrderedCollection Platform Primitive PrimitiveServer
  Processor RemotePort ReplicaWorld RpcVmTransport Semaphore Smalltalk StCompileError StCompiler String Transcript Vat
  VatConnection WeakRegistry Wire World WriteStream"
