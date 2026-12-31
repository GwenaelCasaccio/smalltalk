"Distribution (plan des nœuds, docs/distribution.md) : les vats d'une VM parlent à ceux d'une autre
 VM par le réseau, comme les nœuds d'Erlang, avec la même connexion CapTP (VatConnection,
 89-vatlink.st) que sur le lien d'un conteneur.

 Étape 1 : canal des vats sur un transport de messages entiers (88-rpc.st : send:, receive qui ne
 bloque que le lecteur et rend nil à la fin, close) — une socket (RpcStreamTransport on: aSocket,
 trames de Framing), ou RpcMemoryTransport pair (tests).

   ch := VatTransportChannel on: aTransport.
   ch offer: anObject.                     l'objet que l'autre bout obtient par son remoteRoot
   r := ch remoteRoot.                     FarRef vers l'objet offert par l'autre bout
   (r foo: 3) then: [:v | …]               envoi lointain : une Promise
   ch close.                               promesses en attente et références rompues (VatGone)

 Messages : premier octet $V puis Wire (ceux de VatConnection) ; les autres premiers octets sont
 réservés au canal lui-même (nœuds). Un message illisible est ignoré (VatConnection>>lastError) ;
 une trame invalide, trop grande ou la fin du transport ferment le canal."

Object subclass: VatTransportChannel [
  | id transport connection reader closed lock controlHandler endHandler lastHeard sent sentBytes received receivedBytes |
  VatTransportChannel class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  "une socket connectée : trames de Framing"
  VatTransportChannel class >> onSocket: aSocket [ ^self on: (RpcStreamTransport on: aSocket) ]
  setTransport: aTransport [
    transport := aTransport.
    closed := false.
    lock := Semaphore forMutualExclusion.
    lastHeard := Delay millisecondClock.
    sent := 0. sentBytes := 0. received := 0. receivedBytes := 0.
    "négatif : ni le parent (0), ni un enfant de cette VM (VatConnection>>isChildLink)"
    id := 0 - self identityHash - 1
  ]
  id [ ^id ]
  transport [ ^transport ]
  isGone [ ^closed ]
  "la connexion CapTP de ce canal (créée au premier besoin, avec le processus qui lit le transport)"
  vatConnection [
    | c new |
    new := false.
    c := lock critical: [
      connection isNil ifTrue: [connection := VatConnection on: self. new := true].
      connection].
    new ifTrue: [self startReader].
    ^c
  ]
  connectionOrNil [ ^connection ]
  "l'objet que l'autre bout obtient (son remoteRoot) ; rien par défaut : aucune autorité donnée"
  offer: anObject [ self vatConnection bootstrap: anObject ]
  "interface décrite par un type : l'objet offert est une facette (84-typesvaluesfacet.st), chaque
   message reçu vérifié à l'arrivée"
  offer: anObject as: aType [ ^self offer: (anObject restrictedTo: aType) ]
  remoteRoot [ ^self vatConnection importAt: 0 ]
  "messages du canal lui-même (premier octet autre que $V) : aBlock value: message"
  controlHandler: aBlock [ controlHandler := aBlock ]
  "aBlock value une fois, à la fin du transport (dans le processus lecteur)"
  endHandler: aBlock [ endHandler := aBlock ]
  "horloge (Delay millisecondClock) du dernier message reçu : battements de cœur des nœuds"
  lastHeard [ ^lastHeard ]
  "compteurs (outils réseau, #140) : messages et octets envoyés et reçus par ce canal (contrôle
   compris : battements, poignée de main exclue)"
  sentCount [ ^sent ]
  sentBytes [ ^sentBytes ]
  receivedCount [ ^received ]
  receivedBytes [ ^receivedBytes ]
  "--- envoi (VatConnection>>send: : WorldError = lien mort)"
  send: aString [
    closed ifTrue: [^WorldError signal: 'transport fermé'].
    aString size > (Framing limit - 4) ifTrue: [^VatError signal: 'message trop grand pour le transport'].
    [lock critical: [transport send: aString. sent := sent + 1. sentBytes := sentBytes + aString size]] on: Error do: [:e |
      self closeQuietly.
      ^WorldError signal: 'transport fermé'].
    ^aString
  ]
  "la pompe de VatConnection n'est pas lancée : le lecteur remet les messages dans l'ordre"
  drain [ ]
  "--- lecture : un seul processus lit le transport et remet chaque message dans l'ordre d'arrivée"
  startReader [
    reader := [self readLoop] newProcess.
    reader name: 'vat transport ' , id printString.
    reader resume
  ]
  readLoop [
    | m |
    [[closed not and: [(m := [transport receive] on: Error do: [:e | nil]) notNil]] whileTrue: [
      lastHeard := Delay millisecondClock.
      received := received + 1. receivedBytes := receivedBytes + m size.
      (m notEmpty and: [(m at: 1) == $V])
        ifTrue: [connection handleRaw: m]
        ifFalse: [self handleControl: m]]]
      ensure: [self ended]
  ]
  handleControl: aString [
    controlHandler isNil ifTrue: [^self].
    [controlHandler value: aString] on: Error do: [:e | nil]
  ]
  "fin du transport (l'autre bout fermé, trame invalide, close) : références rompues"
  ended [
    | h |
    closed := true.
    connection isNil ifFalse: [connection breakAll].
    h := endHandler.
    endHandler := nil.
    h isNil ifFalse: [[h value] on: Error do: [:e | nil]]
  ]
  closeQuietly [
    closed ifTrue: [^self].
    closed := true.
    [transport close] on: Error do: [:e | nil]
  ]
  close [
    self closeQuietly.
    self ended
  ]
  printOn: aStream [
    aStream nextPutAll: 'a VatTransportChannel'.
    closed ifTrue: [aStream nextPutAll: ' (fermé)']
  ]
]

"--- Étape 2 : nœuds.

   n := Node named: 'alpha'.
   n service: anObject.                    offert à chaque pair (ou un bloc [:peer | objet])
   n secret: 'cookie'.                     authentification mutuelle (facultative)
   srv := n listenOn: 7000.                (listenOn:host:options: — 'tls cert=… key=…')
   p := n connect: 'hôte:7000'.            (connect:options: — 'tls pin=EMPREINTE') : un NodePeer
   srv := n listenOn: 7000 host: h config: (TlsConfig server: id) requireClientCertificate: t
   p := n connect: 'hôte:7000' config: (TlsConfig client: 'hôte' trust: t) identity: id2
                                           TLS in the image, st-captp/1, mutual: p peerSpki
   p := n rendezvous: 'salle'.             (page web) deux nœuds se rejoignent par le relais
   p root                                  FarRef vers le service du pair
   p remoteName   p isAlive   p downReason   p whenDown: [:raison | …]   p close
   n peers   n peerNamed: 'beta'   n close

 Poignée de main (messages du canal, premier octet $H puis Wire) : chacun envoie {#hello. 1. nom.
 aléa. secret?} ; avec un secret (les deux côtés doivent en avoir un), chacun prouve qu'il le
 connaît par {#auth. preuve} (HMAC-SHA256 du secret sur les deux aléas et son nom : Crypto
 pbkdf2:…iterations: 1), puis {#ready}. Aucun message des vats n'est lu avant. Ensuite, {#ping}
 toutes les heartbeatMs ; rien reçu depuis timeoutMs : le pair est tenu pour mort (#timeout).
 Raisons de la fin : #closed (le pair a fermé, ou {#bye}), #timeout, #local (close de ce côté).
 Un pair n'obtient que le service offert : pas d'accès au nœud au-delà (capacités)."
Error subclass: NodeError [ ]

Object subclass: Node [
  | name secret service servers peers lock heartbeatMs timeoutMs handshakeMs registry |
  Node class >> named: aString [ ^NetWatch register: (self basicNew setName: aString) ]
  setName: aString [
    name := aString.
    servers := OrderedCollection new.
    peers := OrderedCollection new.
    lock := Semaphore forMutualExclusion.
    heartbeatMs := 1000.
    timeoutMs := 5000.
    handshakeMs := 10000
  ]
  name [ ^name ]
  secret: aStringOrNil [ secret := aStringOrNil ]
  hasSecret [ ^secret notNil ]
  "preuve de la connaissance du secret (le secret ne sort pas du nœud)"
  proofFor: aPeer first: n1 second: n2 name: aName [ ^aPeer proofOf: secret first: n1 second: n2 name: aName ]
  "l'objet offert à chaque pair, ou un bloc [:peer | objet] (nil : rien d'offert)"
  service: anObjectOrBlock [ service := anObjectOrBlock ]
  serviceFor: aPeer [ ^(service isKindOf: BlockClosure) ifTrue: [service value: aPeer] ifFalse: [service] ]
  heartbeatMs [ ^heartbeatMs ]
  heartbeatMs: n [ heartbeatMs := n ]
  timeoutMs [ ^timeoutMs ]
  timeoutMs: n [ timeoutMs := n ]
  handshakeMs [ ^handshakeMs ]
  handshakeMs: n [ handshakeMs := n ]
  peers [ ^lock critical: [peers asArray] ]
  peerNamed: aString [ ^self peers detect: [:p | p remoteName = aString] ifNone: [nil] ]
  addPeer: aPeer [ lock critical: [peers add: aPeer] ]
  removePeer: aPeer [ lock critical: [peers remove: aPeer ifAbsent: [nil]] ]
  "--- écoute"
  listenOn: port [ ^self listenOn: port host: '0.0.0.0' options: '' ]
  listenOn: port host: host options: opts [ ^self listenAddress: host , ':' , port printString options: opts ]
  listenAddress: anAddress options: opts [
    | srv |
    srv := NodeServer node: self socket: (ServerSocket listenAddress: anAddress options: opts).
    lock critical: [servers add: srv].
    srv start.
    ^srv
  ]
  "TLS in the image (epic #587, step 8): the server presents aTlsConfig's identity and agrees on
   the protocol st-captp/1 (ALPN); with requireClientCertificate: both ends are authenticated
   (mutual TLS), and each peer answers the other's key (NodePeer>>peerSpki)"
  listenOn: port host: host config: aTlsConfig [
    | srv |
    aTlsConfig alpn: #('st-captp/1').
    srv := NodeServer node: self socket: (TlsServer on: (ServerSocket listenOn: port host: host options: '') config: aTlsConfig).
    lock critical: [servers add: srv].
    srv start.
    ^srv
  ]
  servers [ ^lock critical: [servers asArray] ]
  "--- connexion (attend la poignée de main ; NodeError si elle échoue)"
  connect: anAddress [ ^self connect: anAddress options: '' ]
  connect: anAddress options: opts [ ^self connect: anAddress options: opts timeoutMs: 30000 ]
  connect: anAddress options: opts timeoutMs: ms [
    | t |
    t := [RpcStreamTransport connectAddress: anAddress options: opts timeoutMs: ms]
      on: NetError do: [:e | ^NodeError signal: 'connexion à ' , anAddress , ' : ' , e messageText].
    ^self handshakeOn: t address: anAddress
  ]
  "over TLS in the image (aTlsConfig: TlsConfig client: NAME trust: …, with identity: for mutual
   TLS); NodeError if the connection, the TLS handshake (its reason in the text) or the node's
   handshake fails"
  connect: anAddress config: aTlsConfig [ ^self connect: anAddress config: aTlsConfig timeoutMs: 30000 ]
  connect: anAddress config: aTlsConfig timeoutMs: ms [
    | s |
    aTlsConfig alpn: #('st-captp/1').
    aTlsConfig hostKey isNil ifTrue: [aTlsConfig hostKey: anAddress].
    s := [(TlsStream on: ((Socket connectAddress: anAddress options: '') waitConnectedMs: ms) config: aTlsConfig) waitConnectedMs: ms]
      on: NetError do: [:e | ^NodeError signal: 'connexion à ' , anAddress , ' : ' , e messageText].
    ^self handshakeOn: (RpcStreamTransport on: s) address: anAddress
  ]
  "étape 8 : rendez-vous dans une salle (page web : par le relais, wasm/relay.mjs ; tests : réseau
   simulé) : le premier nœud entré attend le deuxième, au plus ms millisecondes ; la poignée de
   main est symétrique. Une salle se devine : y mettre un secret (secret:)"
  rendezvous: aRoom [ ^self rendezvous: aRoom timeoutMs: 60000 ]
  rendezvous: aRoom timeoutMs: ms [ ^self connect: 'rendezvous:' , aRoom options: '' timeoutMs: ms ]
  "un transport déjà ouvert (RpcMemoryTransport pair dans les tests) : poignée de main puis pair"
  handshakeOn: aTransport address: anAddress [
    | p |
    p := NodePeer node: self transport: aTransport address: anAddress.
    p handshake.
    self addPeer: p.
    p start.
    ^p
  ]
  close [
    self servers do: [:s | s close].
    self peers do: [:p | p close]
  ]
  "--- noms (étape 6)"
  registry [ ^registry ifNil: [registry := NodeRegistry new] ]
  register: anObject as: aName [ ^self registry register: anObject as: aName ]
  unregister: aName [ ^self registry unregister: aName ]
  whereis: aName [ ^self registry whereis: aName ]
  "promesse : l'objet nommé ici, sinon chez le premier pair qui le connaît (dans l'ordre des
   pairs ; un pair dont le service ne répond pas à whereis: est passé), sinon nil"
  globalWhereis: aName [
    | r local |
    local := self whereis: aName.
    local isNil ifFalse: [^Promise fulfilled: local].
    r := PromiseResolver new.
    self ask: self peers asOrderedCollection for: aName resolver: r.
    ^r promise
  ]
  ask: somePeers for: aName resolver: r [
    | p |
    somePeers isEmpty ifTrue: [^r resolve: nil].
    p := somePeers removeFirst.
    (p root whereis: aName)
      then: [:x | x isNil ifTrue: [self ask: somePeers for: aName resolver: r] ifFalse: [r resolve: x]. nil]
      catch: [:e | self ask: somePeers for: aName resolver: r. nil]
  ]
  printOn: aStream [ aStream nextPutAll: 'Node('; nextPutAll: name printString; nextPut: $) ]
]

"noms d'un nœud (Erlang register / whereis) : un objet par nom ; une VM nommée (ou une FarRef,
 un superviseur) perd son nom à sa mort, ou quand le lien avec son nœud est perdu. Les noms sont
 publiés aux pairs à qui le nœud offre un NodeService (whereis:, names)."
Object subclass: NodeRegistry [
  | names lock |
  NodeRegistry class >> new [ ^self basicNew init ]
  init [ names := Dictionary new. lock := Semaphore forMutualExclusion ]
  register: anObject as: aName [
    | k |
    k := aName asString.
    lock critical: [
      (names includesKey: k) ifTrue: [^NodeError signal: 'nom déjà pris : ' , k].
      names at: k put: anObject].
    ((FarRef isFarRef: anObject) or: [(anObject respondsTo: #isAlive) and: [anObject respondsTo: #kill]])
      ifTrue: [VmMonitor on: anObject do: [:r | self unregister: k ifSame: anObject]].
    ^anObject
  ]
  unregister: aName [ ^lock critical: [names removeKey: aName asString ifAbsent: [nil]] ]
  unregister: k ifSame: anObject [
    lock critical: [((names at: k ifAbsent: [nil]) == anObject) ifTrue: [names removeKey: k]]
  ]
  whereis: aName [ ^lock critical: [names at: aName asString ifAbsent: [nil]] ]
  names [ ^lock critical: [names keys asSortedCollection asArray] ]
]

"serveur d'un nœud : chaque connexion acceptée fait sa poignée de main dans un processus à elle"
Object subclass: NodeServer [
  | node socket process refused |
  NodeServer class >> node: aNode socket: aServerSocket [ ^self basicNew setNode: aNode socket: aServerSocket ]
  setNode: aNode socket: aServerSocket [ node := aNode. socket := aServerSocket. refused := 0 ]
  socket [ ^socket ]
  port [ ^socket port ]
  "connexions dont la poignée de main a échoué (secret faux, version, délai)"
  refusedCount [ ^refused ]
  start [
    process := [| s | [(s := socket accept) notNil] whileTrue: [self serve: s]] newProcess.
    process name: 'node server ' , node name.
    process resume
  ]
  serve: aSocket [
    [[(aSocket isKindOf: TlsStream) ifTrue: [
        [aSocket waitConnectedMs: node handshakeMs] on: TlsError do: [:e | NodeError signal: e messageText]].
      node handshakeOn: (RpcStreamTransport on: aSocket) address: aSocket peer]
      on: NodeError do: [:e | refused := refused + 1. aSocket close]] fork
  ]
  close [ socket close ]
  printOn: aStream [ aStream nextPutAll: 'NodeServer('; print: node name; nextPutAll: ' '; nextPutAll: (socket localAddress ifNil: ['fermé']); nextPut: $) ]
]

"connexion d'un nœud à un autre (les deux côtés en ont une)"
Object subclass: NodePeer [
  | node transport address channel remoteName nonce remoteNonce downReason downBlocks heart plock |
  NodePeer class >> node: aNode transport: aTransport address: anAddress [ ^self basicNew setNode: aNode transport: aTransport address: anAddress ]
  setNode: aNode transport: aTransport address: anAddress [
    node := aNode. transport := aTransport. address := anAddress.
    downBlocks := OrderedCollection new.
    plock := Semaphore forMutualExclusion
  ]
  node [ ^node ]
  address [ ^address ]
  remoteName [ ^remoteName ]
  channel [ ^channel ]
  "the TLS connection under the peer (nil without TLS in the image)"
  tlsStream [
    | s |
    (transport respondsTo: #stream) ifFalse: [^nil].
    s := transport stream.
    ^(s isKindOf: TlsStream) ifTrue: [s] ifFalse: [nil]
  ]
  "the peer's public key (SHA-256 of its SPKI) when TLS authenticated it: the server's for a
   client, the client's certificate for a server (nil without one)"
  peerSpki [ | s | s := self tlsStream. ^s isNil ifTrue: [nil] ifFalse: [s peerSpki] ]
  "--- poignée de main (sur le transport, avant tout message des vats)"
  sendControl: anArray [ transport send: 'H' , (Wire encode: anArray) ]
  "message de contrôle suivant ; NodeError à la fin du transport ou si ce n'est pas le message attendu"
  receiveControl: aSymbol [
    | m |
    m := [transport receive] on: Error do: [:e | nil].
    m isNil ifTrue: [^NodeError signal: 'poignée de main : connexion fermée'].
    (m notEmpty and: [(m at: 1) == $H]) ifFalse: [^NodeError signal: 'poignée de main : message inattendu'].
    m := [Wire decode: (m copyFrom: 2 to: m size)] on: Error do: [:e | ^NodeError signal: 'poignée de main : message illisible'].
    ((m isKindOf: Array) and: [m notEmpty and: [m first == aSymbol]]) ifFalse: [
      ((m isKindOf: Array) and: [m notEmpty and: [m first == #refused]]) ifTrue: [^NodeError signal: 'refusé par le pair'].
      ^NodeError signal: 'poignée de main : ' , aSymbol printString , ' attendu'].
    ^m
  ]
  proofOf: aSecret first: n1 second: n2 name: aName [
    ^Crypto pbkdf2: aSecret salt: n1 , n2 , (Crypto sha256: aName) iterations: 1
  ]
  handshake [
    | done timer m ok |
    done := false.
    timer := [(Delay forMilliseconds: node handshakeMs) wait. done ifFalse: [[transport close] on: Error do: [:e | nil]]] fork.
    ok := false.
    [nonce := Crypto randomHex: 16.
     self sendControl: {#hello. 1. node name. nonce. node hasSecret}.
     m := self receiveControl: #hello.
     (m size >= 5 and: [(m at: 2) = 1 and: [(m at: 3) isString and: [(m at: 4) isString and: [(m at: 4) size = 32]]]])
       ifFalse: [self refuse. ^NodeError signal: 'poignée de main : version ou forme inconnue'].
     remoteName := m at: 3. remoteNonce := m at: 4.
     (m at: 5) == node hasSecret ifFalse: [self refuse. ^NodeError signal: 'poignée de main : secret d''un seul côté'].
     node hasSecret ifTrue: [
       self sendControl: {#auth. node proofFor: self first: remoteNonce second: nonce name: node name}.
       m := self receiveControl: #auth.
       (m size = 2 and: [(m at: 2) isString and: [Crypto constantTimeEquals: (m at: 2)
           with: (node proofFor: self first: nonce second: remoteNonce name: remoteName)]])
         ifFalse: [self refuse. ^NodeError signal: 'poignée de main : secret faux']].
     self sendControl: #(#ready).
     self receiveControl: #ready.
     ok := true]
      ensure: [done := true. timer terminate. ok ifFalse: [[transport close] on: Error do: [:e | nil]]]
  ]
  refuse [ [self sendControl: #(#refused)] on: Error do: [:e | nil] ]
  "--- après la poignée de main : canal des vats, service offert, battements de cœur"
  start [
    channel := VatTransportChannel on: transport.
    channel controlHandler: [:m | self handleControl: m].
    channel endHandler: [self down: #closed].
    channel offer: (node serviceFor: self).
    heart := [self heartLoop] newProcess.
    heart name: 'node heart ' , remoteName printString.
    heart resume.
    NetWatch notify: #peerUp source: self detail: remoteName
  ]
  handleControl: aString [
    | m |
    m := [Wire decode: aString from: 2] on: Error do: [:e | ^self].
    ((m isKindOf: Array) and: [m notEmpty]) ifFalse: [^self].
    m first == #bye ifTrue: [^self down: #closed]
  ]
  heartLoop [
    [downReason isNil] whileTrue: [
      (Delay forMilliseconds: node heartbeatMs) wait.
      downReason isNil ifTrue: [
        Delay millisecondClock - channel lastHeard > node timeoutMs
          ifTrue: [self closeWith: #timeout]
          ifFalse: [[channel send: 'H' , (Wire encode: #(#ping))] on: Error do: [:e | self down: #closed]]]]
  ]
  "FarRef vers le service offert par le pair"
  root [ ^channel remoteRoot ]
  "promesse d'une VM lancée chez le pair (son service : NodeService) avec ces classes"
  spawnWith: classes [ ^self root spawnWithCode: (NodePeer codeOf: classes) ]
  "{nom. classHash. localHash. source} de chaque classe, superclasses d'abord"
  NodePeer class >> codeOf: classes [
    | cs |
    cs := (classes collect: [:c | c instanceClass]) asArray.
    cs := cs sort: [:a :b | | da db |
      da := a allSuperclasses size. db := b allSuperclasses size.
      da < db or: [da = db and: [a name <= b name]]]; yourself.
    ^(cs collect: [:c | {c name asString. c classHash. c localHash. c fileOutString}]) asArray
  ]
  isAlive [ ^downReason isNil ]
  downReason [ ^downReason ]
  "aBlock value: raison quand le pair est perdu (dans un tour du vat ; tout de suite s'il l'est déjà)"
  whenDown: aBlock [
    | now |
    now := plock critical: [downReason isNil ifTrue: [downBlocks add: aBlock. false] ifFalse: [true]].
    now ifTrue: [Vat local enqueue: [aBlock value: downReason]]
  ]
  down: aReason [
    | bs |
    bs := plock critical: [
      downReason isNil
        ifTrue: [downReason := aReason. downBlocks]
        ifFalse: [nil]].
    bs isNil ifTrue: [^self].
    node removePeer: self.
    channel isNil ifFalse: [channel close].
    bs do: [:b | Vat local enqueue: [b value: aReason]].
    NetWatch notify: #peerDown source: self detail: aReason
  ]
  "compteurs du pair (outils réseau, #140) : messages et octets envoyés et reçus, questions CapTP
   en attente d'une réponse (promesses des envois lointains), horloge du dernier message reçu"
  stats [
    | c q |
    channel isNil ifTrue: [^{0. 0. 0. 0. 0. nil}].
    c := channel connectionOrNil.
    q := c isNil ifTrue: [0] ifFalse: [c pendingQuestions].
    ^{channel sentCount. channel sentBytes. channel receivedCount. channel receivedBytes. q. channel lastHeard}
  ]
  closeWith: aReason [
    downReason isNil ifFalse: [^self].
    aReason == #local ifTrue: [[channel send: 'H' , (Wire encode: #(#bye))] on: Error do: [:e | nil]].
    self down: aReason
  ]
  close [ self closeWith: #local ]
  printOn: aStream [
    aStream nextPutAll: 'NodePeer('; print: node name; nextPutAll: ' -> '; print: remoteName.
    downReason isNil ifFalse: [aStream nextPutAll: ' down: '; print: downReason].
    aStream nextPut: $)
  ]
]
"--- Étape 3 : VM lancées à distance.

   n service: [:peer | NodeService forPeer: peer].     un service par pair (ses VM meurent avec lui)
   vm := (p root spawn) wait.                          (chez le pair) FarRef vers un RemoteVm
   (vm evaluate: '3 + 4') wait                         → 7
   vm root                                             FarRef vers l'objet d'amorce de la VM
   vm kill   vm state   vm isAlive   vm deathReason   vm output
   vm := (p spawnWith: {MaClasse}) wait.               le code part en sources, n'est chargé que
                                                       s'il diffère (localHash), puis vérifié

 Chaque VM est une copie du modèle des conteneurs (VmWorld makeTemplate, à faire au démarrage du
 nœud, avant toute donnée de la session : une copie de l'hôte emporterait ses secrets), scellée
 (ni fichiers, ni réseau, ni conteneurs) et bornée (temps par évaluation, mémoire Lisp, nombre de
 VM). Tout ce qui attend (copie, évaluation) se fait dans un processus à part : le service rend
 une promesse, un tour du vat ne bloque jamais."
Object subclass: NodeService [
  | peer factory worlds maxVms timeLimitMs lispQuota sealed lock node |
  NodeService class >> new [ ^self basicNew init ]
  "service d'un pair : ses VM sont tuées quand il est perdu"
  NodeService class >> forPeer: aPeer [ | s | s := self new. s setPeer: aPeer. ^s ]
  init [
    factory := [VmWorld fromTemplate].
    worlds := OrderedCollection new.
    maxVms := 4. timeLimitMs := 10000. lispQuota := 64 * 1024 * 1024. sealed := true.
    lock := Semaphore forMutualExclusion
  ]
  setPeer: aPeer [ peer := aPeer. node := aPeer node. aPeer whenDown: [:r | self killAll] ]
  "le nœud dont les noms sont publiés (whereis:, names) ; posé par forPeer:"
  node: aNode [ node := aNode ]
  whereis: aName [ node isNil ifTrue: [^nil]. ^node whereis: aName ]
  names [ node isNil ifTrue: [^#()]. ^node registry names ]
  "bloc qui crée le VmWorld (par défaut : copie du modèle)"
  factory: aBlock [ factory := aBlock ]
  maxVms: n [ maxVms := n ]
  timeLimitMs: n [ timeLimitMs := n ]
  lispQuota: n [ lispQuota := n ]
  sealed: aBoolean [ sealed := aBoolean ]
  "VM vivantes lancées par ce service"
  liveWorlds [ ^lock critical: [(worlds select: [:w | w isAlive]) asArray] ]
  killAll [ self liveWorlds do: [:w | w kill] ]
  "promesse résolue par aBlock value, calculé dans un processus à part"
  later: aBlock [
    | r |
    r := PromiseResolver new.
    [r resolveBy: aBlock] fork.
    ^r promise
  ]
  spawn [ ^self spawnWithCode: #() ]
  "code : {{nom. classHash. localHash. source}…}, superclasses d'abord (NodePeer>>codeOf:)"
  spawnWithCode: anArray [ ^self later: [| r | r := self newWorldWithCode: anArray. RemoteVm on: (r at: 1) service: self report: (r at: 2)] ]
  newWorldWithCode: anArray [
    | w report |
    (anArray isKindOf: Array) ifFalse: [^NodeError signal: 'code : un tableau attendu'].
    lock critical: [
      worlds := worlds select: [:x | x isAlive].
      worlds size >= maxVms ifTrue: [^NodeError signal: 'trop de VM pour ce pair'].
      w := factory value.
      worlds add: w].
    [report := self load: anArray in: w.
     "pas de conteneur à l'intérieur (le scellé ne le retire pas)"
     w maxVms: 0.
     timeLimitMs > 0 ifTrue: [w timeLimit: timeLimitMs].
     lispQuota > 0 ifTrue: [w lispQuota: lispQuota].
     sealed ifTrue: [w sealed: true]]
      on: Error do: [:e | w kill. ^NodeError signal: e messageText].
    ^{w. report}
  ]
  "charge les classes absentes ou dont la définition propre diffère, puis vérifie : {nom. état}"
  load: anArray in: w [
    | hashes states |
    anArray isEmpty ifTrue: [^#()].
    (anArray allSatisfy: [:e | (e isKindOf: Array) and: [e size = 4 and: [e allSatisfy: [:x | x isString]]]])
      ifFalse: [^NodeError signal: 'code : {nom. classHash. localHash. source} attendus'].
    hashes := w codeHashesOf: (anArray collect: [:e | e at: 1]).
    states := OrderedCollection new.
    anArray with: hashes do: [:e :h |
      (h at: 2) = (e at: 2)
        ifTrue: [states add: {e at: 1. #same}]
        ifFalse: [(h at: 3) = (e at: 3)
          ifTrue: [states add: {e at: 1. #sameCode}]
          ifFalse: [
            [w load: (e at: 4). states add: {e at: 1. #sent}]
              on: WorldError do: [:x | states add: {e at: 1. #failed}]]]].
    hashes := w codeHashesOf: (anArray collect: [:e | e at: 1]).
    "vérification : une classe envoyée doit avoir maintenant la définition propre attendue"
    ^(1 to: states size) collect: [:i | | st |
      st := states at: i.
      ((st at: 2) == #sent and: [((hashes at: i) at: 3) ~= ((anArray at: i) at: 3)])
        ifTrue: [{st at: 1. #failed}] ifFalse: [st]]
  ]
]

"une VM lancée pour un pair (exportée vers lui : il n'en a qu'une FarRef) ; chaque opération qui
 attend rend une promesse"
Object subclass: RemoteVm [
  | world service report |
  RemoteVm class >> on: aVmWorld service: aService report: anArray [ ^self basicNew setWorld: aVmWorld service: aService report: anArray ]
  setWorld: w service: s report: anArray [ world := w. service := s. report := anArray ]
  evaluate: aString [
    aString isString ifFalse: [^Promise broken: (NodeError new messageText: 'source : une chaîne attendue')].
    ^service later: [world evaluate: aString]
  ]
  "FarRef vers l'objet d'amorce de la VM (ses messages passent par ce nœud)"
  root [ ^world root ]
  kill [ world kill. ^true ]
  state [ ^world state ]
  isAlive [ ^world isAlive ]
  deathReason [ ^world deathReason ]
  output [ ^world output ]
  "{nom. état} des classes envoyées au lancement (#same, #sameCode, #sent, #failed)"
  codeReport [ ^report ]
  "étape 4 : aCallback vmDown: raison (envoi lointain) quand la VM meurt"
  monitor: aCallback [ VmMonitor whenDead: world do: [:r | aCallback vmDown: r]. ^true ]
  printOn: aStream [ aStream nextPutAll: 'a RemoteVm('; print: world; nextPut: $) ]
]

"--- Étape 4 : moniteurs et liens, pour une VM locale (VmWorld) ou lancée chez un pair (FarRef
 vers un RemoteVm), comme monitor et link d'Erlang ; aussi tout objet local qui répond à whenDead:
 et kill (un Supervisor : arbres de supervision).

   m := VmMonitor on: vm do: [:raison | …].      une fois, dans un tour du vat ; m cancel
   l := VmLink link: a with: b.                  la mort de l'un tue l'autre ; l unlink
   l := VmLink link: a with: b trapExit: [:mort :raison | …]
                                                 au lieu de tuer, prévient (trap_exit)

 Raisons : celle de la VM (deathReason : 'tas plein', 'temps dépassé'…, 'détruit' si elle a été
 tuée), ou #nodedown quand le lien avec le nœud qui la porte est perdu (on ne sait plus rien
 d'elle : ce nœud la tue de son côté, NodeService>>forPeer:). Une VM déjà morte : tout de suite."
Object subclass: VmMonitor [
  | target block fired lock |
  VmMonitor class >> on: aVm do: aBlock [ ^self basicNew setTarget: aVm block: aBlock ]
  "aBlock value: raison quand la VM locale aVmWorld meurt (dans un tour du vat)"
  VmMonitor class >> whenDead: aVmWorld do: aBlock [
    aVmWorld isAlive ifFalse: [^Vat local enqueue: [aBlock value: (self reasonOf: aVmWorld)]].
    aVmWorld root whenBroken: [:ref | aBlock value: (self reasonOf: aVmWorld)]
  ]
  VmMonitor class >> reasonOf: aVmWorld [ ^aVmWorld deathReason ifNil: ['détruit'] ]
  "tue une VM locale ou lointaine (envoi lointain : sans attendre)"
  VmMonitor class >> kill: aVm [ aVm kill ]
  setTarget: aVm block: aBlock [
    target := aVm. block := aBlock. fired := false.
    lock := Semaphore forMutualExclusion.
    (FarRef isFarRef: aVm)
      ifTrue: [
        aVm whenBroken: [:ref | self fire: #nodedown].
        aVm monitor: (VmDownCallback on: self)]
      ifFalse: [
        (aVm respondsTo: #whenDead:)
          ifTrue: [aVm whenDead: [:r | self fire: r]]
          ifFalse: [VmMonitor whenDead: aVm do: [:r | self fire: r]]]
  ]
  target [ ^target ]
  hasFired [ ^fired ]
  fire: aReason [
    | go |
    go := lock critical: [fired ifTrue: [false] ifFalse: [fired := true. true]].
    go ifTrue: [block value: aReason]
  ]
  cancel [ lock critical: [fired := true] ]
]

"rappel exporté vers le nœud qui porte une VM surveillée (RemoteVm>>monitor:)"
Object subclass: VmDownCallback [
  | monitor |
  VmDownCallback class >> on: aMonitor [ ^self basicNew setMonitor: aMonitor ]
  setMonitor: aMonitor [ monitor := aMonitor ]
  vmDown: aReason [ monitor fire: aReason. ^true ]
]

Object subclass: VmLink [
  | a b trap ma mb |
  VmLink class >> link: a with: b [ ^self link: a with: b trapExit: nil ]
  VmLink class >> link: a with: b trapExit: aBlockOrNil [ ^self basicNew setA: a b: b trap: aBlockOrNil ]
  setA: x b: y trap: aBlock [
    a := x. b := y. trap := aBlock.
    ma := VmMonitor on: a do: [:r | self died: a reason: r other: b].
    mb := VmMonitor on: b do: [:r | self died: b reason: r other: a]
  ]
  died: dead reason: r other: other [
    ma cancel. mb cancel.
    trap isNil
      ifTrue: [[VmMonitor kill: other] on: Error do: [:e | nil]]
      ifFalse: [trap value: dead value: r]
  ]
  unlink [ ma cancel. mb cancel ]
]

"--- Étape 5 : superviseurs (OTP). Chaque enfant est lancé par un bloc qui rend une VM (VmWorld,
 FarRef vers un RemoteVm, Supervisor) ou une promesse d'une VM (p root spawn) ; sa mort est vue par
 un VmMonitor.

   sup := Supervisor strategy: #oneForOne maxRestarts: 3 inMs: 5000.
   sup child: #a start: [p root spawn].                          #permanent : toujours relancé
   sup child: #b start: [VmWorld fromTemplate] restart: #transient.   sauf fin #normal
   sup child: #c start: [...] restart: #temporary.               jamais relancé
   sup start.   sup childAt: #a   sup restartCount   sup whenDead: [:raison | …]   sup stop

 Stratégies : #oneForOne (seul l'enfant mort est relancé), #oneForAll (tous, dans l'ordre),
 #restForOne (lui et ceux d'après). Plus de maxRestarts relances en inMs millisecondes : le
 superviseur arrête ses enfants (ordre inverse) et meurt (#shutdown), ce que voit son propre
 superviseur. stop : enfants arrêtés, fin #normal. Tout se passe dans des tours du vat."
Object subclass: SupervisorChild [
  | id startBlock restart vm monitor generation lastReason starts |
  SupervisorChild class >> id: anId start: aBlock restart: aSymbol [ ^self basicNew setId: anId start: aBlock restart: aSymbol ]
  setId: anId start: aBlock restart: aSymbol [ id := anId. startBlock := aBlock. restart := aSymbol. generation := 0. starts := 0 ]
  id [ ^id ]
  startBlock [ ^startBlock ]
  restart [ ^restart ]
  vm [ ^vm ]
  vm: x [ vm := x ]
  monitor [ ^monitor ]
  monitor: m [ monitor := m ]
  generation [ ^generation ]
  bump [ generation := generation + 1. ^generation ]
  "lancements (le premier compris : relancé starts - 1 fois ; outils réseau)"
  starts [ ^starts ]
  noteStart [ starts := starts + 1 ]
  lastReason [ ^lastReason ]
  lastReason: r [ lastReason := r ]
]

Object subclass: Supervisor [
  | strategy maxRestarts periodMs specs restarts restartCount state deathReason deadBlocks history |
  Supervisor class >> strategy: aSymbol maxRestarts: n inMs: ms [ ^NetWatch register: (self basicNew setStrategy: aSymbol maxRestarts: n inMs: ms) ]
  setStrategy: aSymbol maxRestarts: n inMs: ms [
    (#(#oneForOne #oneForAll #restForOne) includes: aSymbol) ifFalse: [^NodeError signal: 'stratégie inconnue : ' , aSymbol printString].
    strategy := aSymbol. maxRestarts := n. periodMs := ms.
    specs := OrderedCollection new. restarts := OrderedCollection new. restartCount := 0.
    state := #new. deadBlocks := OrderedCollection new. history := OrderedCollection new
  ]
  child: anId start: aBlock [ ^self child: anId start: aBlock restart: #permanent ]
  child: anId start: aBlock restart: aSymbol [
    (#(#permanent #transient #temporary) includes: aSymbol) ifFalse: [^NodeError signal: 'relance inconnue : ' , aSymbol printString].
    specs add: (SupervisorChild id: anId start: aBlock restart: aSymbol)
  ]
  start [
    state == #new ifFalse: [^NodeError signal: 'superviseur déjà lancé'].
    state := #running.
    specs do: [:c | self startChild: c]
  ]
  isAlive [ ^state == #running ]
  state [ ^state ]
  deathReason [ ^deathReason ]
  restartCount [ ^restartCount ]
  children [ ^(specs collect: [:c | c id]) asArray ]
  childAt: anId [ ^(specs detect: [:c | c id = anId] ifNone: [^nil]) vm ]
  "--- pour les outils (outils réseau, #140, #141)"
  strategy [ ^strategy ]
  maxRestarts [ ^maxRestarts ]
  periodMs [ ^periodMs ]
  "les enfants (SupervisorChild : id, relance, VM, génération, dernière raison)"
  childSpecs [ ^specs asArray ]
  childSpecAt: anId [ ^specs detect: [:c | c id = anId] ifNone: [nil] ]
  "les derniers événements, du plus ancien au plus récent : {horloge en ms. id. raison. #restarted,
   #notRestarted, #stopped, #started ou #shutdown} (au plus MaxHistory)"
  history [ ^history asArray ]
  note: anId reason: aReason action: aSymbol [
    history addLast: {Delay millisecondClock. anId. aReason. aSymbol}.
    history size > Supervisor maxHistory ifTrue: [history removeFirst]
  ]
  Supervisor class >> maxHistory [ ^32 ]
  "relancer un enfant (sa VM arrêtée, puis relancée tout de suite, sans compter dans l'intensité)"
  restartChild: anId [
    | c |
    state == #running ifFalse: [^NodeError signal: 'superviseur arrêté'].
    c := self childSpecAt: anId.
    c isNil ifTrue: [^NodeError signal: 'pas d''enfant ' , anId printString].
    self stopChild: c.
    self note: anId reason: #manual action: #restarted.
    self startChild: c
  ]
  "arrêter un enfant sans le relancer (restartChild: le relance)"
  terminateChild: anId [
    | c |
    c := self childSpecAt: anId.
    c isNil ifTrue: [^NodeError signal: 'pas d''enfant ' , anId printString].
    self stopChild: c.
    self note: anId reason: #manual action: #stopped
  ]
  "ajouter un enfant ; lancé tout de suite si le superviseur tourne"
  addChild: anId start: aBlock restart: aSymbol [
    (self childSpecAt: anId) isNil ifFalse: [^NodeError signal: 'enfant déjà là : ' , anId printString].
    self child: anId start: aBlock restart: aSymbol.
    state == #running ifTrue: [self note: anId reason: #manual action: #started. self startChild: specs last]
  ]
  "--- enfants"
  startChild: c [
    | g v |
    g := c bump.
    c noteStart.
    c vm: nil. c monitor: nil.
    v := [c startBlock value] on: Error do: [:e | ^Vat local enqueue: [self child: c died: e messageText generation: g]].
    (Promise isPromise: v)
      ifTrue: [v then: [:x | self child: c started: x generation: g. nil]
        catch: [:e | self child: c died: ((e isKindOf: Exception) ifTrue: [e messageText] ifFalse: [e]) generation: g. nil]]
      ifFalse: [self child: c started: v generation: g]
  ]
  child: c started: aVm generation: g [
    (state ~~ #running or: [g ~= c generation]) ifTrue: [^[VmMonitor kill: aVm] on: Error do: [:e | nil]].
    c vm: aVm.
    c monitor: (VmMonitor on: aVm do: [:r | self child: c died: r generation: g])
  ]
  stopChild: c [
    | v |
    c bump.
    c monitor isNil ifFalse: [c monitor cancel].
    v := c vm.
    c vm: nil. c monitor: nil.
    v isNil ifFalse: [[VmMonitor kill: v] on: Error do: [:e | nil]]
  ]
  child: c died: aReason generation: g [
    | affected |
    (state ~~ #running or: [g ~= c generation]) ifTrue: [^self].
    c vm: nil. c monitor: nil. c lastReason: aReason.
    (c restart == #temporary or: [c restart == #transient and: [aReason == #normal]]) ifTrue: [
      self note: c id reason: aReason action: #notRestarted.
      ^NetWatch notify: #childDied source: self detail: {c id. aReason}].
    self noteRestart ifFalse: [self note: c id reason: aReason action: #shutdown. ^self die: #shutdown].
    self note: c id reason: aReason action: #restarted.
    NetWatch notify: #childRestarted source: self detail: {c id. aReason}.
    strategy == #oneForOne ifTrue: [^self startChild: c].
    affected := strategy == #oneForAll
      ifTrue: [specs asArray]
      ifFalse: [(specs copyFrom: (specs indexOf: c) to: specs size) asArray].
    affected reverse do: [:x | x == c ifFalse: [self stopChild: x]].
    affected do: [:x | self startChild: x]
  ]
  "intensité : faux si la relance dépasse maxRestarts dans la fenêtre"
  noteRestart [
    | now |
    now := Delay millisecondClock.
    restarts := restarts select: [:t | now - t < periodMs].
    restarts add: now.
    restartCount := restartCount + 1.
    ^restarts size <= maxRestarts
  ]
  "--- fin"
  die: aReason [
    | bs |
    state == #running ifFalse: [^self].
    state := #stopped.
    deathReason := aReason.
    specs reverse do: [:c | self stopChild: c].
    bs := deadBlocks. deadBlocks := OrderedCollection new.
    bs do: [:b | Vat local enqueue: [b value: aReason]].
    NetWatch notify: #supervisorDied source: self detail: aReason
  ]
  stop [ self die: #normal ]
  kill [ self die: 'détruit' ]
  "aBlock value: raison à la mort du superviseur (dans un tour ; tout de suite s'il est mort)"
  whenDead: aBlock [
    state == #stopped ifTrue: [^Vat local enqueue: [aBlock value: deathReason]].
    deadBlocks add: aBlock
  ]
  printOn: aStream [ aStream nextPutAll: 'a Supervisor('; print: strategy; nextPutAll: ' '; print: state; nextPut: $) ]
]

"--- Étape 7 : réseau simulé (tests des pannes, déterministe sous l'horloge virtuelle des
 harnais). Il reproduit ce qu'un flux TCP peut subir : retard, coupure (les messages attendent,
 comme des retransmissions, et passent à la réparation ; assez longue, les battements de cœur
 tiennent le pair pour mort), réinitialisation (fin des deux côtés). Ni perte ni désordre : TCP
 les masque, et CapTP compte sur un flux ordonné et fiable.

   net := SimNetwork new.
   p := net connect: alpha to: beta.          poignée de main faite des deux côtés : le NodePeer d'alpha
   net delay: 200 between: alpha and: beta.   (ms, chaque sens)
   net partition: alpha from: beta.   net heal: alpha with: beta.
   net reset: alpha with: beta.
   net log                                    {#send. de. vers. sorte} … dans l'ordre (#hello, #d…)"
Object subclass: SimLink [
  | delayMs held queues log |
  SimLink class >> log: aCollection [ ^self basicNew setLog: aCollection ]
  setLog: aCollection [ delayMs := 0. held := false. log := aCollection ]
  delayMs [ ^delayMs ]
  delayMs: n [ delayMs := n ]
  isHeld [ ^held ]
  held: aBoolean [ held := aBoolean ]
  log [ ^log ]
]

"un bout d'une liaison simulée : send: met le message dans la file de l'autre sens, qu'un seul
 processus livre dans l'ordre, à l'heure (retard) et quand la liaison n'est pas coupée ; la fin
 (close) suit le même chemin, comme un FIN de TCP ; reset coupe tout de suite (RST)"
Object subclass: SimTransport [
  | inbox peer link name outbox courier closed dead |
  SimTransport class >> pairOn: aSimLink names: a and: b [
    | x y |
    x := self basicNew setLink: aSimLink name: a.
    y := self basicNew setLink: aSimLink name: b.
    x peer: y. y peer: x.
    x startCourier. y startCourier.
    ^{x. y}
  ]
  setLink: aSimLink name: aName [
    link := aSimLink. name := aName.
    inbox := SharedQueue new. outbox := SharedQueue new. closed := false. dead := false
  ]
  peer: aTransport [ peer := aTransport ]
  inbox [ ^inbox ]
  name [ ^name ]
  send: aString [
    closed ifTrue: [^NodeError signal: 'liaison simulée fermée'].
    link log add: {#send. name. peer name. self kindOf: aString}.
    outbox nextPut: {Delay millisecondClock + link delayMs. aString}
  ]
  receive [ ^dead ifTrue: [nil] ifFalse: [inbox next] ]
  "sorte d'un message pour le journal : #hello, #ping… (canal), #d, #r, #f, #rel… (CapTP)"
  kindOf: aString [
    | m |
    aString isEmpty ifTrue: [^#vide].
    m := [Wire decode: aString from: 2] on: Error do: [:e | ^#illisible].
    ^((m isKindOf: Array) and: [m notEmpty and: [m first isSymbol]]) ifTrue: [m first] ifFalse: [m]
  ]
  "le facteur de ce sens : à l'heure, et pas tant que la liaison est coupée"
  startCourier [
    courier := [| e go wait |
      go := true.
      [go and: [(e := outbox next) notNil]] whileTrue: [
        [(wait := (e at: 1) - Delay millisecondClock) > 0] whileTrue: [(Delay forMilliseconds: wait) wait].
        [link isHeld and: [dead not]] whileTrue: [(Delay forMilliseconds: 10) wait].
        dead
          ifTrue: [go := false]
          ifFalse: [(e at: 2) == #end
            ifTrue: [peer endFromPeer. go := false]
            ifFalse: [peer inbox nextPut: (e at: 2)]]]] newProcess.
    courier name: 'sim courier ' , name.
    courier resume
  ]
  "fermé de ce côté : la fin part vers l'autre côté par la file (elle attend une coupure)"
  close [
    closed ifTrue: [^self].
    closed := true.
    link log add: {#close. name. peer name}.
    outbox nextPut: {Delay millisecondClock + link delayMs. #end}.
    inbox nextPut: nil
  ]
  endFromPeer [ closed := true. inbox nextPut: nil ]
  "réinitialisation : les deux côtés finissent tout de suite, ce qui était en route est perdu"
  reset [ self hardEnd. peer hardEnd ]
  hardEnd [
    dead ifTrue: [^self].
    dead := true. closed := true.
    outbox nextPut: nil.
    inbox nextPut: nil
  ]
]

Object subclass: SimNetwork [
  | links log faults |
  SimNetwork class >> new [ ^NetWatch register: self basicNew init ]
  init [ links := Dictionary new. log := OrderedCollection new. faults := OrderedCollection new ]
  log [ ^log ]
  "pannes injectées (outils réseau, #142), de la plus ancienne à la plus récente : {horloge en ms.
   #partition, #heal, #delay ou #reset. nom. nom. retard ou nil} (au plus 64)"
  faults [ ^faults asArray ]
  fault: aSymbol between: a and: b detail: x [
    | f |
    f := {Delay millisecondClock. aSymbol. a name. b name. x}.
    faults addLast: f.
    faults size > 64 ifTrue: [faults removeFirst].
    NetWatch notify: #fault source: self detail: f
  ]
  "les liaisons : {nom. nom} -> SimLink (outils réseau)"
  links [ ^links copy ]
  linkBetween: a and: b ifAbsent: aBlock [ ^links at: (self keyOf: a and: b) ifAbsent: aBlock ]
  keyOf: a and: b [ ^a name <= b name ifTrue: [{a name. b name}] ifFalse: [{b name. a name}] ]
  linkBetween: a and: b [ ^links at: (self keyOf: a and: b) ifAbsent: [links at: (self keyOf: a and: b) put: (SimLink log: log)] ]
  "connexion d'alpha à beta (le service de beta est offert à alpha et inversement) : le NodePeer d'alpha"
  connect: a to: b [
    | pair done failure peer |
    pair := SimTransport pairOn: (self linkBetween: a and: b) names: a name and: b name.
    done := Semaphore new.
    [[b handshakeOn: (pair at: 2) address: 'sim:' , a name] on: NodeError do: [:e | failure := e messageText].
     done signal] fork.
    peer := [a handshakeOn: (pair at: 1) address: 'sim:' , b name] on: NodeError do: [:e | done wait. ^NodeError signal: e messageText].
    done wait.
    failure isNil ifFalse: [^NodeError signal: failure].
    ^peer
  ]
  delay: ms between: a and: b [ (self linkBetween: a and: b) delayMs: ms. self fault: #delay between: a and: b detail: ms ]
  partition: a from: b [ log add: {#partition. a name. b name}. (self linkBetween: a and: b) held: true. self fault: #partition between: a and: b detail: nil ]
  heal: a with: b [ log add: {#heal. a name. b name}. (self linkBetween: a and: b) held: false. self fault: #heal between: a and: b detail: nil ]
  "réinitialisation (RST) : les deux côtés voient la fin"
  reset: a with: b [
    log add: {#reset. a name. b name}.
    self fault: #reset between: a and: b detail: nil.
    (a peers select: [:p | p remoteName = b name]) do: [:p | p channel transport reset]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Crypto Delay Dictionary Error Exception FarRef Framing NetError NetWatch Object
  OrderedCollection Promise PromiseResolver RpcStreamTransport Semaphore ServerSocket SharedQueue
  Socket TlsError TlsServer TlsStream Vat VatConnection VatError VmWorld Wire WorldError"
