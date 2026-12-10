"Appels à distance sur Wire (plan des primitives distantes, étape 3) : un canal RPC entre deux bouts
 (deux VM, une VM et un programme, une VM et l'assistant du FFI), sur un transport qui porte des
 messages entiers (octets).

 Messages (codés par Wire, forme du msgpack-RPC de Neovim) :
   {0. id. méthode. arguments}       requête (id : SmallInteger, méthode : String, arguments : Array)
   {1. id. erreur. résultat}         réponse (erreur : nil, ou le texte de l'erreur)
   {2. méthode. arguments}           notification (pas de réponse)
 Les valeurs sont celles du « Wire de base » : nil, booléens, entiers, flottants, fractions,
 chaînes, symboles, ByteArray, Array — ce qu'un autre langage sait lire.

   ch := RpcChannel on: aTransport handler: anObject.
   ch call: 'méthode' arguments: #(…)            attend la réponse ; RpcError si l'autre bout lève
   ch call: 'méthode' arguments: #(…) timeoutMs: 500
   ch notify: 'méthode' arguments: #(…)          sans réponse, sans attendre
   ch close.

 Le gestionnaire (handler) reçoit rpcRequest: méthode arguments: args (sa réponse est le résultat)
 et rpcNotification: méthode arguments: args. Chaque message reçu est traité dans un processus à
 lui : un gestionnaire peut appeler l'autre bout pendant qu'il répond (appels emboîtés dans les
 deux sens, rappels). Un message invalide (octets illisibles, forme inconnue) ferme le canal ;
 l'autre bout fermé ou mort : les appels en attente lèvent RpcDied.

 Transport : tout objet qui répond à send: aString (un message), receive (le message suivant, nil à
 la fin ; ne bloque que le processus qui lit) et close. RpcMemoryTransport pair : deux bouts dans
 la même VM (tests, déterministe)."
Error subclass: RpcError [ ]
RpcError subclass: RpcDied [ ]
RpcError subclass: RpcTimeout [ ]

"un appel en attente de sa réponse"
Object subclass: RpcPending [
  | sem done value error died |
  RpcPending class >> new [ ^self basicNew init ]
  init [ sem := Semaphore new. done := false. died := false ]
  resolve: aValue error: anError [ done ifTrue: [^self]. value := aValue. error := anError. done := true. sem signal ]
  die [ done ifTrue: [^self]. died := true. done := true. sem signal ]
  "attend la réponse au plus ms millisecondes (nil : sans limite) ; vrai si elle est arrivée"
  waitMs: ms [
    ms isNil ifTrue: [sem wait. ^true].
    ^(sem waitTimeoutMs: ms) or: [done]
  ]
  isDied [ ^died ]
  value [ ^value ]
  error [ ^error ]
]

Object subclass: RpcChannel [
  | transport handler pending nextId lock reader closed |
  RpcChannel class >> on: aTransport handler: anObject [ ^self basicNew setTransport: aTransport handler: anObject ]
  setTransport: aTransport handler: anObject [
    transport := aTransport.
    handler := anObject.
    pending := Dictionary new.
    nextId := 0.
    lock := Semaphore forMutualExclusion.
    closed := false.
    reader := [self readLoop] newProcess.
    reader name: 'rpc reader'.
    reader resume
  ]
  transport [ ^transport ]
  isClosed [ ^closed ]
  "--- appels"
  call: aMethod arguments: anArray [ ^self call: aMethod arguments: anArray timeoutMs: nil ]
  call: aMethod arguments: anArray timeoutMs: ms [
    | id p |
    p := RpcPending new.
    lock critical: [
      closed ifTrue: [^RpcDied new signal: 'rpc: channel closed'].
      nextId := nextId + 1 \\ 1073741824.
      id := nextId.
      pending at: id put: p].
    [self send: {0. id. aMethod asString. anArray asArray}]
      on: Error do: [:e | lock critical: [pending removeKey: id ifAbsent: [nil]]. ^e pass].
    (p waitMs: ms) ifFalse: [
      lock critical: [pending removeKey: id ifAbsent: [nil]].
      ^RpcTimeout new signal: 'rpc: no answer to ' , aMethod asString , ' after ' , ms printString , ' ms'].
    p isDied ifTrue: [^RpcDied new signal: 'rpc: the other end is gone (' , aMethod asString , ')'].
    p error isNil ifFalse: [^RpcError new signal: p error].
    ^p value
  ]
  notify: aMethod arguments: anArray [
    closed ifTrue: [^RpcDied new signal: 'rpc: channel closed'].
    self send: {2. aMethod asString. anArray asArray}
  ]
  send: anArray [ transport send: (Wire encode: anArray) ]
  "--- fermeture : les appels en attente lèvent RpcDied"
  close [
    | waiting |
    lock critical: [
      closed ifTrue: [^self].
      closed := true.
      waiting := pending values.
      pending := Dictionary new].
    waiting do: [:p | p die].
    "le lecteur reçoit la fin (nil) et s'arrête"
    [transport close] on: Error do: [:e | nil]
  ]
  "--- réception"
  readLoop [
    | bytes msg |
    [closed] whileFalse: [
      bytes := [transport receive] on: Error do: [:e | nil].
      bytes isNil ifTrue: [^self close].
      msg := [Wire decode: bytes] on: WireError do: [:e | nil].
      (self isValid: msg) ifFalse: [^self close].
      self dispatch: msg]
  ]
  "forme d'un message reçu (octets non fiables)"
  isValid: msg [
    | k |
    ((msg isKindOf: Array) and: [msg notEmpty]) ifFalse: [^false].
    k := msg first.
    k = 0 ifTrue: [^msg size = 4 and: [(msg at: 2) isInteger and: [(msg at: 3) isString and: [(msg at: 4) isKindOf: Array]]]].
    k = 1 ifTrue: [^msg size = 4 and: [(msg at: 2) isInteger and: [(msg at: 3) isNil or: [(msg at: 3) isString]]]].
    k = 2 ifTrue: [^msg size = 3 and: [(msg at: 2) isString and: [(msg at: 3) isKindOf: Array]]].
    ^false
  ]
  dispatch: msg [
    | k p |
    k := msg first.
    k = 1 ifTrue: [
      p := lock critical: [pending removeKey: (msg at: 2) ifAbsent: [nil]].
      ^p isNil ifFalse: [p resolve: (msg at: 4) error: (msg at: 3)]].
    k = 0 ifTrue: [^[self serve: msg] fork].
    [handler rpcNotification: (msg at: 2) arguments: (msg at: 3)] fork
  ]
  "une requête : la réponse du gestionnaire, ou le texte de son erreur ; une réponse qui ne se code
   pas par Wire devient une erreur"
  serve: msg [
    | result err reply |
    err := nil.
    result := [handler rpcRequest: (msg at: 3) arguments: (msg at: 4)]
      on: Error do: [:e | err := e messageText ifNil: [e class name]. nil].
    reply := [Wire encode: {1. msg at: 2. err. result}]
      on: Error do: [:e | Wire encode: {1. msg at: 2. 'rpc: result cannot be sent: ' , e messageText. nil}].
    closed ifFalse: [[transport send: reply] on: Error do: [:e | nil]]
  ]
  printOn: aStream [ aStream nextPutAll: 'a RpcChannel'; nextPutAll: (closed ifTrue: [' (closed)'] ifFalse: ['']) ]
]

"deux bouts d'un transport dans la même VM : ce que l'un envoie, l'autre le reçoit"
Object subclass: RpcMemoryTransport [
  | inbox peer closed |
  RpcMemoryTransport class >> pair [
    | a b |
    a := self basicNew init.
    b := self basicNew init.
    a peer: b. b peer: a.
    ^{a. b}
  ]
  init [ inbox := SharedQueue new. closed := false ]
  peer: aTransport [ peer := aTransport ]
  inbox [ ^inbox ]
  send: aString [
    closed ifTrue: [^RpcDied new signal: 'rpc: transport closed'].
    peer inbox nextPut: aString
  ]
  receive [ closed ifTrue: [^nil]. ^inbox next ]
  "fermé : l'autre bout reçoit la fin (nil)"
  close [
    closed ifTrue: [^self].
    closed := true.
    inbox nextPut: nil.
    peer inbox nextPut: nil
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary Error Object Semaphore SharedQueue Wire WireError"
