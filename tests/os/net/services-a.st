"The system's network services over the TCP/IP stack in Smalltalk (the default since 2026-12-31)
 between two machines on one wire: A (10.0.0.1) serves the chat (TLS, port 7443), an object
 database coordinator as the service of a node over TLS (port 7000, the chat's certificate), an
 HTTP application of that database served by a gem (DbWebServer, port 8080) and an RPC channel
 (port 8001); B (services-b.st) uses each in turn and ends with the RPC call 'done'."
Object subclass: WireNotes [
  WireNotes class >> respond: db method: m path: p body: b [
    p = '/notes' ifFalse: [^{404. 'text/plain'. 'not found: ' , p}].
    m = 'POST' ifTrue: [(db at: #notes) add: b. ^{201. 'text/plain'. (db at: #notes) size printString}].
    ^{200. 'text/plain'. (db at: #notes) inject: '' into: [:a :n | a , n , ';']}
  ]
]

Object subclass: WireRpc [
  | done |
  done [ ^done ifNil: [done := Semaphore new] ]
  rpcRequest: aMethod arguments: args [
    aMethod = 'add' ifTrue: [^(args at: 1) + (args at: 2)].
    aMethod = 'done' ifTrue: [self done signal. ^true].
    ^self error: 'unknown method ' , aMethod
  ]
  rpcNotification: aMethod arguments: args [ ]
]

Eval [
  | chat stone db node pool web srv handler rpc |
  Transcript showCr: 'backend: ' , Socket backend class name.
  VmWorld makeTemplate.
  chat := ChatServer new directory: '/chat'; host: '0.0.0.0'; port: 7443; iterations: 2; yourself.
  chat addAccount: 'alice' password: 'secret1'.
  chat startInBackground.
  stone := DbStone on: '/stone'.
  db := ObjectDB connect: stone access.
  db transaction: [db at: #notes put: (OrderedCollection with: 'first')].
  db deploy: WireNotes.
  node := Node named: 'beta'.
  node secret: 'sesame'.
  node service: [:peer | stone serviceFor: peer].
  node listenOn: 7000 host: '0.0.0.0' options: 'tls cert=/chat/cert.pem key=/chat/key.pem'.
  pool := DbGemPool on: stone size: 1.
  web := DbWebServer on: pool app: 'WireNotes'.
  web listenOn: 8080 host: '0.0.0.0'.
  srv := ServerSocket listenOn: 8001.
  Transcript showCr: 'ready'.
  handler := WireRpc new.
  rpc := RpcChannel on: (RpcStreamTransport on: srv accept) handler: handler.
  handler done wait.
  Transcript showCr: 'web: ' , web served printString , ' served, ' , web errors printString , ' errors'.
  db begin.
  Transcript showCr: 'notes: ' , ((db at: #notes) inject: '' into: [:a :n | a , n , ' ']).
  db abort.
  (Delay forMilliseconds: 200) wait.
  rpc close. srv close. web close. node close. chat stop
]
