"Interoperability with OpenSSL (epic #587, step 10), driven by tests/tls/interop.sh: one case per
 run, named by TLS_CASE, against an openssl s_server (-rev: it answers each line reversed) or
 for an openssl s_client. The PKI is tests/tls/ (make-pki.sh). Prints one line: 'ok …' or
 'FAIL …'."
Eval [
  | dir port case expect env trust config s line r anchors srv |
  env := [:k | Fs getenv: k].
  dir := env value: 'TLS_DIR'. port := (env value: 'TLS_PORT') asInteger.
  case := env value: 'TLS_CASE'. expect := env value: 'TLS_EXPECT'.
  (expect notNil and: [expect isEmpty]) ifTrue: [expect := nil].
  anchors := TlsAnchorSet fromFile: dir , '/root.pem'.
  trust := TlsTrust anchors: anchors.
  config := TlsConfig client: 'localhost' trust: trust.
  (case = 'mtls') ifTrue: [config identity: (TlsIdentity certificate: dir , '/client-chain.pem' key: dir , '/client-key.pem')].
  (case = 'alpn') ifTrue: [config alpn: #('st-rpc/1' 'st-chat/1')].
  (case = 'tls12') ifTrue: [config policy: #compatible].
  config provider: (env value: 'TLS_PROVIDER').
  (case = 'server' or: [case = 'server-mtls']) ifTrue: [
    config := TlsConfig server: (TlsIdentity certificate: dir , '/server-chain.pem' key: dir , '/server-key.pem').
    config provider: (env value: 'TLS_PROVIDER').
    case = 'server-mtls' ifTrue: [config requireClientCertificate: trust].
    srv := TlsServer on: (ServerSocket listenOn: port host: '127.0.0.1' options: '') config: config.
    Transcript showCr: 'ready'.
    s := srv accept.
    r := [| v who |
      s waitConnectedMs: 20000.
      line := s nextLine.
      v := s protocolVersion. who := s peerFingerprint isNil ifTrue: ['none'] ifFalse: ['certified'].
      s sendLine: line reverse.
      (Delay forMilliseconds: 200) wait.
      s close.
      'ok ' , case , ' ' , v , ' client ' , who]
      on: TlsError do: [:e | 'FAIL ' , case , ' ' , e reason printString , ' ' , e messageText].
    srv close.
    Transcript showCr: r.
    ^nil].
  r := [| v reason |
    s := (TlsStream connectTo: '127.0.0.1' port: port config: config) waitConnectedMs: 20000.
    s sendLine: 'hello'.
    line := s nextLine.
    v := s protocolVersion , ' ' , s cipherSuite , (s alpn isNil ifTrue: [''] ifFalse: [' ' , s alpn]).
    reason := s reason.
    s close.
    expect isNil
      ifTrue: [line = 'olleh'
        ifTrue: ['ok ' , case , ' ' , v]
        ifFalse: ['FAIL ' , case , ' answered ' , line printString]]
      ifFalse: [(line isNil and: [reason = expect asSymbol])
        "TLS 1.3: the server refuses a client certificate after the client's handshake"
        ifTrue: ['ok ' , case , ' refused after the handshake: ' , reason]
        ifFalse: ['FAIL ' , case , ' connected, expected ' , expect , ' (' , reason printString , ')']]]
    on: TlsError do: [:e |
      (expect notNil and: [e reason = expect asSymbol])
        ifTrue: ['ok ' , case , ' refused: ' , e reason]
        ifFalse: ['FAIL ' , case , ' ' , e reason printString , ' ' , e messageText]].
  Transcript showCr: r
]
