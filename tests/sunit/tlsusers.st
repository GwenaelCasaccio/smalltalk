"The users of TLS in the image (epic #587, step 8): nodes (CapTP) over mutual TLS with
 identities and st-captp/1, a node refused without a client certificate or with the wrong server
 key, the object database's web server over HTTPS with client certificates, RPC frames over a
 TlsStream."
Object subclass: TlsUsersCounter [
  | n |
  add: k [ n := (n ifNil: [0]) + k. ^n ]
]

TestCase subclass: TlsUsersTest [
  | ca server client |
  setUp [
    Processor timeSlice: 0.
    ca := TlsIdentity authorityNamed: 'st-users-ca'.
    server := ca issueFor: #('localhost') usage: #server.
    client := ca issueFor: #('alpha') usage: #client
  ]
  trust [ ^TlsTrust anchors: (TlsAnchorSet of: {ca}) ]
  waitFor: aBlock [ | k | k := 0. [aBlock value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. ^aBlock value ]
  testNodesOverMutualTls [
    | alpha beta srv p q |
    alpha := Node named: 'alpha'.
    beta := Node named: 'beta'.
    beta service: TlsUsersCounter new.
    srv := beta listenOn: 47640 host: '127.0.0.1'
      config: ((TlsConfig server: server) requireClientCertificate: self trust).
    [p := alpha connect: '127.0.0.1:47640' config: ((TlsConfig client: 'localhost' trust: self trust) identity: client).
     (self expect: (p root add: 2) wait) to equal: 2.
     (self expect: p peerSpki) to equal: server spkiPin.
     (self expect: p tlsStream alpn) to equal: 'st-captp/1'.
     (self expect: (self waitFor: [beta peers size = 1])) to beTrue.
     q := beta peerNamed: 'alpha'.
     (self expect: q peerSpki) to equal: client spkiPin.
     (self expect: q tlsStream protocolVersion) to equal: 'TLSv1.3']
      ensure: [alpha close. beta close]
  ]
  testANodeWithoutACertificateIsRefused [
    | alpha beta srv r |
    alpha := Node named: 'alpha'.
    beta := Node named: 'beta'.
    beta service: TlsUsersCounter new.
    srv := beta listenOn: 47641 host: '127.0.0.1'
      config: ((TlsConfig server: server) requireClientCertificate: self trust).
    [r := [alpha connect: '127.0.0.1:47641' config: (TlsConfig client: 'localhost' trust: self trust) timeoutMs: 5000. #connected]
       on: NodeError do: [:e | e messageText].
     (self expect: r isString) to beTrue.
     (self expect: (self waitFor: [srv refusedCount = 1])) to beTrue.
     (self expect: beta peers isEmpty) to beTrue]
      ensure: [alpha close. beta close]
  ]
  testANodeWithTheWrongKeyIsRefused [
    | alpha beta r |
    alpha := Node named: 'alpha'.
    beta := Node named: 'beta'.
    beta listenOn: 47642 host: '127.0.0.1' config: (TlsConfig server: (TlsIdentity generateFor: 'localhost')).
    [r := [alpha connect: '127.0.0.1:47642' config: (TlsConfig client: 'localhost' trust: self trust) timeoutMs: 5000. #connected]
       on: NodeError do: [:e | e messageText].
     (self expect: (r indexOfSubstring: 'UnknownIssuer')) to beGreaterThan: 0]
      ensure: [alpha close. beta close]
  ]
  "the database's web server over HTTPS: a request without a gem (refused by the format) is
   answered to a client whose certificate the server trusts; a client without one is not served"
  testDatabaseWebServerOverHttps [
    | web port crlf ask r |
    crlf := String with: (Character value: 13) with: (Character value: 10).
    web := DbWebServer on: nil app: 'Nothing'.
    web timeoutMs: 2000.
    port := web listenOn: 47643 host: '127.0.0.1' config: ((TlsConfig server: server) requireClientCertificate: self trust).
    ask := [:config | | s out chunk |
      s := (TlsStream connectTo: '127.0.0.1' port: port config: config) waitConnected.
      s send: 'BREW /x HTTP/1.1' , crlf , crlf.
      out := ''.
      [(chunk := s receive) isEmpty] whileFalse: [out := out , chunk].
      s close.
      out].
    [r := ask value: ((TlsConfig client: 'localhost' trust: self trust) identity: client).
     (self expect: (r startsWith: 'HTTP/1.1 4')) to beTrue.
     r := [ask value: (TlsConfig client: 'localhost' trust: self trust)] on: NetError do: [:e | #refused].
     (self expect: (r = #refused or: [r isEmpty])) to beTrue.
     (self expect: web served) to equal: 1]
      ensure: [web close]
  ]
  testRpcFramesOverTls [
    | ends a b got |
    ends := BytePipe pair.
    b := RpcStreamTransport on: (TlsStream on: (ends at: 2) config: (TlsConfig server: server)).
    a := RpcStreamTransport on: (TlsStream on: (ends at: 1) config: (TlsConfig client: 'localhost' trust: self trust)).
    [got := b receive. b send: got reverse] fork.
    a send: 'frame'.
    (self expect: a receive) to equal: 'emarf'.
    (self expect: (ends at: 1) isClosed) to beFalse.
    a close. b close
  ]
]
