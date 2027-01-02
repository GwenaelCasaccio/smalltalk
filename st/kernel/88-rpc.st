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
 et rpcNotification: méthode arguments: args ; s'il y répond, rpcChannelClosed: canal une fois le
 canal fermé (après la dernière notification). Chaque requête reçue est traitée dans un processus à
 elle : un gestionnaire peut appeler l'autre bout pendant qu'il répond (appels emboîtés dans les
 deux sens, rappels). Les notifications sont traitées dans l'ordre d'arrivée, par un seul
 processus du canal (une sortie envoyée caractère par caractère reste dans l'ordre). Un message invalide (octets illisibles, forme inconnue) ferme le canal ;
 l'autre bout fermé ou mort : les appels en attente lèvent RpcDied.

 Transport : tout objet qui répond à send: aString (un message), receive (le message suivant, nil à
 la fin ; ne bloque que le processus qui lit) et close. RpcMemoryTransport pair : deux bouts dans
 la même VM (tests, déterministe)."
Error subclass: RpcError [ ]
"the channel is dead: what was being done, then how the channel ended (endReport of the channel: end
 of stream or invalid message, exit status and stderr of a helper program). summary: the first part
 alone, the only one sent to another peer"
RpcError subclass: RpcDied [
  | summary |
  RpcDied class >> text: aString report: aReport [ ^self new setSummary: aString; signal: aString , aReport ]
  setSummary: aString [ summary := aString ]
  summary [ ^summary ifNil: [self messageText] ]
]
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
  | transport handler pending nextId lock reader closed notes signatures typed endReason |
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
  "why the channel closed (the first reason noted stands), nil while it is open"
  endReason [ ^endReason ]
  noteEnd: aString [ endReason isNil ifTrue: [endReason := aString] ]
  "how the channel ended, for the text of RpcDied: the reason, then what the transport knows of the
   other end; empty when this side closed it. A report that fails says so, it never hides RpcDied"
  endReport [
    (endReason isNil or: [endReason isEmpty]) ifTrue: [^''].
    ^' - ' , (RpcChannel printable: endReason last: 200) ,
      ((transport respondsTo: #endReport)
        ifTrue: [[transport endReport] on: Error do: [:e | '; no report: ' , (e messageText ifNil: [e class name])]]
        ifFalse: [''])
  ]
  "untrusted text on one line: at most the last n characters, the others than printable ASCII shown as
   '?', line ends as ' | '"
  RpcChannel class >> printable: aString last: n [
    | out s |
    s := aString size > n ifTrue: [aString copyFrom: aString size - n + 1 to: aString size] ifFalse: [aString].
    out := WriteStream on: (String new: s size + 8).
    aString size > n ifTrue: [out nextPutAll: '...'].
    s doWithIndex: [:c :i | | v |
      v := c value.
      v = 10
        ifTrue: [i < s size ifTrue: [out nextPutAll: ' | ']]
        ifFalse: [out nextPut: ((v between: 32 and: 126) ifTrue: [c] ifFalse: [Character value: 63])]].
    ^out contents
  ]
  "--- appels"
  call: aMethod arguments: anArray [ ^self call: aMethod arguments: anArray timeoutMs: nil ]
  call: aMethod arguments: anArray timeoutMs: ms [
    | id p sig |
    sig := self signatureOf: aMethod.
    sig isNil ifFalse: [typed checkCall: aMethod asString arguments: anArray signature: sig].
    p := RpcPending new.
    lock critical: [
      closed ifTrue: [^RpcDied text: 'rpc: channel closed' report: self endReport].
      nextId := nextId + 1 \\ 1073741824.
      id := nextId.
      pending at: id put: p].
    [self send: {0. id. aMethod asString. anArray asArray}]
      on: Error do: [:e | lock critical: [pending removeKey: id ifAbsent: [nil]]. ^e pass].
    (p waitMs: ms) ifFalse: [
      lock critical: [pending removeKey: id ifAbsent: [nil]].
      ^RpcTimeout new signal: 'rpc: no answer to ' , aMethod asString , ' after ' , ms printString , ' ms'].
    p isDied ifTrue: [^RpcDied text: 'rpc: the other end is gone (' , aMethod asString , ')' report: self endReport].
    p error isNil ifFalse: [^RpcError new signal: p error].
    sig isNil ifFalse: [^typed checkCall: aMethod asString result: p value signature: sig].
    ^p value
  ]
  "types aux frontières (épique #214, étape 6) : une méthode typée a ses arguments vérifiés avant
   l'envoi et à l'arrivée (requête servie : l'erreur revient à l'appelant), son résultat au retour ;
   types en texte ('Integer', 'Array<String>')"
  signature: aMethod args: types result: aType [
    signatures isNil ifTrue: [signatures := Dictionary new. typed := TypedBoundary named: 'rpc'].
    signatures at: aMethod asString put: {(types collect: [:t | TypedBoundary typeOf: t]) asArray. TypedBoundary typeOf: aType}
  ]
  signatureOf: aMethod [ ^signatures isNil ifTrue: [nil] ifFalse: [signatures at: aMethod asString ifAbsent: [nil]] ]
  typedBoundary [ ^typed ]
  notify: aMethod arguments: anArray [
    closed ifTrue: [^RpcDied text: 'rpc: channel closed' report: self endReport].
    self send: {2. aMethod asString. anArray asArray}
  ]
  "codé d'abord (une valeur que Wire ne code pas : WireError), puis envoyé (le transport refuse :
   le canal se ferme, RpcDied)"
  send: anArray [
    | bytes |
    bytes := Wire encode: anArray.
    [transport send: bytes] on: Error do: [:e | | t |
      "(the text of a closed job holds its command line: bounded too)"
      t := RpcChannel printable: (e messageText ifNil: [e class name]) last: 200.
      self noteEnd: 'write failed'.
      self close.
      ^RpcDied text: 'rpc: the other end is gone (' , t , ')' report: self endReport]
  ]
  "--- fermeture : les appels en attente lèvent RpcDied"
  close [
    | waiting |
    lock critical: [
      closed ifTrue: [^self].
      closed := true.
      self noteEnd: ''.
      waiting := pending values.
      pending := Dictionary new].
    waiting do: [:p | p die].
    "la fin passe par la file des notifications (après la dernière) ; sans elle, tout de suite"
    notes isNil ifTrue: [[self noteClosed] fork] ifFalse: [notes nextPut: nil].
    "le lecteur reçoit la fin (nil) et s'arrête"
    [transport close] on: Error do: [:e | nil]
  ]
  "--- réception"
  readLoop [
    | bytes msg |
    [closed] whileFalse: [
      bytes := [transport receive] on: Error do: [:e | self noteEnd: 'read failed: ' , (e messageText ifNil: [e class name]). nil].
      bytes isNil ifTrue: [self noteEnd: self streamEnd. ^self close].
      msg := [Wire decode: bytes] on: WireError do: [:e | self noteEnd: 'invalid message: ' , e messageText. nil].
      (self isValid: msg) ifFalse: [self noteEnd: 'invalid message: unknown form'. ^self close].
      self dispatch: msg]
  ]
  "the transport answered nil: its invalid frame if it noted one, else the end of the stream"
  streamEnd [
    | t |
    t := (transport respondsTo: #invalidFrame) ifTrue: [transport invalidFrame] ifFalse: [nil].
    ^t isNil ifTrue: ['end of stream'] ifFalse: ['invalid frame: ' , t]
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
    notes isNil ifTrue: [
      notes := SharedQueue new.
      [self notifyLoop] fork].
    notes nextPut: msg
  ]
  "les notifications, une à la fois dans l'ordre ; une erreur du gestionnaire n'arrête pas les suivantes"
  "notifications dans l'ordre ; à la fermeture, après la dernière, rpcChannelClosed: au gestionnaire
   qui y répond (l'autre bout est mort, ou le canal fermé ici)"
  notifyLoop [
    | m |
    [(m := notes next) isNil] whileFalse: [
      [handler rpcNotification: (m at: 2) arguments: (m at: 3)] on: Error do: [:e | nil]].
    self noteClosed
  ]
  noteClosed [ (handler respondsTo: #rpcChannelClosed:) ifTrue: [[handler rpcChannelClosed: self] on: Error do: [:e | nil]] ]
  "une requête : la réponse du gestionnaire, ou le texte de son erreur ; une réponse qui ne se code
   pas par Wire devient une erreur"
  serve: msg [
    | result err reply |
    err := nil.
    result := [| sig |
        sig := self signatureOf: (msg at: 3).
        sig isNil
          ifTrue: [handler rpcRequest: (msg at: 3) arguments: (msg at: 4)]
          ifFalse: [
            typed checkCall: (msg at: 3) arguments: (msg at: 4) signature: sig.
            typed checkCall: (msg at: 3) result: (handler rpcRequest: (msg at: 3) arguments: (msg at: 4)) signature: sig]]
      on: Error do: [:e | err := ((e isKindOf: RpcDied) ifTrue: [e summary] ifFalse: [e messageText]) ifNil: [e class name]. nil].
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

"messages entiers sur un flot d'octets (socket, tubes d'un programme) : trames de Framing
 (longueur sur 4 octets puis contenu, au plus Framing limit) ; une trame invalide = la fin"
Object subclass: RpcStreamTransport [
  | stream invalidFrame |
  RpcStreamTransport class >> on: aByteStream [ ^self basicNew setStream: aByteStream ]
  "connexion à une adresse (Socket connectAddress:options:), attendue au plus ms ; NetError sinon"
  RpcStreamTransport class >> connectAddress: anAddress options: opts timeoutMs: ms [
    ^self on: ((Socket connectAddress: anAddress options: opts) waitConnectedMs: ms)
  ]
  setStream: aByteStream [ stream := aByteStream ]
  stream [ ^stream ]
  send: aString [ Framing send: aString on: stream ]
  receive [ ^[Framing receiveFrom: stream] on: WireError do: [:e | invalidFrame := e messageText. nil] ]
  "text of the WireError that ended receive, nil if none"
  invalidFrame [ ^invalidFrame ]
  endReport [ ^(stream respondsTo: #endReport) ifTrue: [stream endReport] ifFalse: [''] ]
  close [ stream close ]
]

"les tubes d'un programme (Job) vus comme un flot d'octets : send: écrit sur son entrée, receive: n
 rend n octets de sa sortie (moins à la fin), close ferme son entrée"
Object subclass: JobByteStream [
  | job buffer |
  JobByteStream class >> on: aJob [ ^self basicNew setJob: aJob ]
  setJob: aJob [ job := aJob. buffer := '' ]
  job [ ^job ]
  fill [ buffer := buffer , job readAvailable ]
  receive: n [
    | r |
    job waitUntil: [self fill. buffer size >= n or: [job isDone]].
    self fill.
    r := buffer copyFrom: 1 to: (n min: buffer size).
    buffer := buffer copyFrom: r size + 1 to: buffer size.
    ^r
  ]
  send: aString [ job write: aString ]
  close [ [job closeInput] on: Error do: [:e | nil] ]
  "the program, for the text of RpcDied: its state now (without waiting) and the end of its stderr"
  endReport [
    | err |
    err := job errorOutput.
    ^'; program ' , job statusString , (err isEmpty ifTrue: [', nothing on stderr'] ifFalse: [', stderr: ' , (RpcChannel printable: err last: 1000)])
  ]
]

"le lien d'une VM enfant (VmChannel id: n, côté parent) ou avec le parent (id: 0, côté enfant) :
 les messages du canal RPC portent le premier octet $R, rangés à part par le canal (rpcQueue) ;
 la fin : le conteneur est fini, ou close"
Object subclass: RpcVmTransport [
  | channel sem closed |
  RpcVmTransport class >> on: aVmChannel [ ^self basicNew setChannel: aVmChannel ]
  "vers la VM enfant d'un VmWorld"
  RpcVmTransport class >> toWorld: aVmWorld [ ^self on: aVmWorld channel ]
  "vers le parent (dans une VM enfant)"
  RpcVmTransport class >> toParent [ ^self on: (VmChannel id: 0) ]
  setChannel: aVmChannel [ channel := aVmChannel. sem := Semaphore new. closed := false. channel rpcWaiter: self ]
  send: aString [
    closed ifTrue: [^RpcDied new signal: 'rpc: transport closed'].
    [channel send: 'R' , aString] on: Error do: [:e | ^RpcDied new signal: 'rpc: ' , e messageText]
  ]
  receive [
    | m |
    [closed ifTrue: [^nil].
     sem setSignals: 0.
     Job addWaiter: self.
     (m := channel takeRpc) isNil ifTrue: [channel drain. m := channel takeRpc].
     m isNil and: [channel isGone not]]
      whileTrue: [sem wait].
    Job removeWaiter: self.
    m isNil ifTrue: [^nil].
    ^m copyFrom: 2 to: m size
  ]
  wake [ sem signal ]
  close [ closed := true. channel rpcWaiter: nil. sem signal ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Dictionary Error Framing Job Object Semaphore SharedQueue Socket String TypedBoundary VmChannel Wire
  WireError WriteStream"
