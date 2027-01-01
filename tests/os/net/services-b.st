"The system's network services over the TCP/IP stack in Smalltalk: B (10.0.0.2) uses those of A
 (services-a.st): the chat over TLS (the server's fingerprint taken, not pinned), the object
 database through a node over TLS, HTTP to the database's application, and RPC."
Eval [
  | s c upTo m alpha p q crlf http rpc |
  Transcript showCr: 'backend: ' , Socket backend class name.
  "the chat: login, a post to #general, its broadcast back"
  s := (Socket connectTo: '10.0.0.1' port: 7443 options: 'tls') waitConnected; yourself.
  Transcript showCr: 'chat: ' , s class name , ' over ' , s stream class name.
  c := ChatProtocol channel: s.
  upTo := [:ch :cls | | x | [(x := ch receive) isNil or: [x isKindOf: cls]] whileFalse. x].
  c send: (CLogin new nick: 'alice'; password: 'secret1'; create: false; yourself).
  Transcript showCr: 'chat: welcome ' , (upTo value: c value: SWelcome) nick.
  c send: (CPost new target: '#general'; text: 'hello from B'; yourself).
  m := upTo value: c value: SMessage.
  Transcript showCr: 'chat: ' , m author , ' in ' , m target , ': ' , m text.
  c close.
  "the object database: a commit through the node, read back"
  alpha := (Node named: 'alpha') secret: 'sesame'; yourself.
  p := alpha connect: '10.0.0.1:7000' options: 'tls'.
  Transcript showCr: 'node: ' , p remoteName printString.
  q := ObjectDB connect: p root.
  q transaction: [(q at: #notes) add: 'by the node'].
  q begin.
  Transcript showCr: 'odb: ' , (q at: #notes) size printString , ' notes'.
  q abort.
  p close.
  alpha close.
  "HTTP: one request per connection"
  crlf := String with: (Character value: 13) with: (Character value: 10).
  http := [:text | | t r chunk |
    t := (Socket connectTo: '10.0.0.1' port: 8080) waitConnected; yourself.
    t send: text.
    r := ''.
    [(chunk := t receive) isEmpty] whileFalse: [r := r , chunk].
    t close.
    (r copyFrom: 1 to: (r indexOf: (Character value: 13)) - 1) , ' / ' , (r copyFrom: (r indexOfSubstring: crlf , crlf) + 4 to: r size)].
  Transcript showCr: 'http: ' , (http value: 'POST /notes HTTP/1.1' , crlf , 'Content-Length: 7' , crlf , crlf , 'by http').
  Transcript showCr: 'http: ' , (http value: 'GET /notes HTTP/1.1' , crlf , 'Host: a' , crlf , crlf).
  Transcript showCr: 'http: ' , (http value: 'GET /other HTTP/1.1' , crlf , crlf).
  "RPC"
  rpc := RpcChannel on: (RpcStreamTransport on: ((Socket connectTo: '10.0.0.1' port: 8001) waitConnected; yourself)) handler: nil.
  Transcript showCr: 'rpc: ' , (rpc call: 'add' arguments: #(20 22)) printString.
  Transcript showCr: 'rpc: ' , (rpc call: 'add' arguments: {SmallInteger maxVal. 1}) printString.
  rpc call: 'done' arguments: #().
  rpc close
]
