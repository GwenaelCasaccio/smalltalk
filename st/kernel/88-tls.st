"TLS over any byte stream (epic #587, step 2): the VM's TLS engine (src/tls.rs) through its
 session ops (TLS_* 97-104), which only transform bytes. A TlsStream moves the ciphertext between
 its session and the stream it wraps, and offers the protocol of Socket to its user (send:,
 receive, receive:, nextLine, atEnd, waitConnected, fingerprint, close...). The wrapped stream may
 be a Socket, a BytePipe end, or any object with send:, receiveAvailable, ended, atEnd,
 waitUntil:, waitUntil:timeoutMs: and close. A TlsConfig says the role and what to check: the
 server name and an optional pin (SHA-256 of the server's certificate) for a client, the
 certificate and key files (PEM) for a server. Every failure is a TlsError (a NetError)."

NetError subclass: TlsError [ ]

Object subclass: TlsConfig [
  | role serverName pin certPath keyPath provider |
  "a client of aHostName; without a pin the server's certificate is accepted and its fingerprint
   given by TlsStream>>fingerprint (trust on first use)"
  TlsConfig class >> client: aHostName [ ^self new setRole: 'client' name: aHostName ]
  TlsConfig class >> client: aHostName pin: aStringOrNil [ ^(self client: aHostName) pin: aStringOrNil; yourself ]
  "a server presenting the certificate of certPath with the key of keyPath (PEM files)"
  TlsConfig class >> serverCert: certPath key: keyPath [ ^self new setRole: 'server' cert: certPath key: keyPath ]
  setRole: aString name: aHostName [ role := aString. serverName := aHostName ]
  setRole: aString cert: c key: k [ role := aString. certPath := c. keyPath := k ]
  role [ ^role ]
  isClient [ ^role = 'client' ]
  serverName [ ^serverName ]
  pin [ ^pin ]
  pin: aStringOrNil [ pin := aStringOrNil ]
  "'rust' (pure Rust, the default of these sessions) or 'ring' (hosts)"
  provider: aStringOrNil [ provider := aStringOrNil ]
  provider [ ^provider ]
  "a word of the options: no blank (it would cut the options)"
  word: aString [
    (aString isNil or: [aString isEmpty or: [aString anySatisfy: [:c | c value <= 32]]])
      ifTrue: [^TlsError signal: 'tls: bad option ' , aString printString].
    ^aString
  ]
  "the options of TLS_NEW (paths made absolute against the process directory)"
  optionsText [
    | t |
    t := self isClient
      ifTrue: ['client name=' , (self word: serverName) , (pin isNil ifTrue: [''] ifFalse: [' pin=' , (self word: pin)])]
      ifFalse: ['server cert=' , (self word: (TlsStream absolute: certPath)) , ' key=' , (self word: (TlsStream absolute: keyPath))].
    provider isNil ifFalse: [t := t , ' provider=' , (self word: provider)].
    ^t
  ]
  printOn: aStream [ aStream nextPutAll: 'TlsConfig('; nextPutAll: role; nextPutAll: ' '; print: (self isClient ifTrue: [serverName] ifFalse: [certPath]); nextPut: $) ]
]

Object subclass: TlsStream [
  | stream config session ids buf pos closed pendingIn eofSent |
  "the file system's services, named here only (inventory ratchet)"
  TlsStream class >> sys: op a: a b: b [ ^Fs primSys: op a: a b: b ]
  TlsStream class >> fetch [ ^Fs primFetch ]
  TlsStream class >> absolute: aPath [ ^Fs absolute: aPath ]
  "message of a failed op (text given by the VM, else the code)"
  TlsStream class >> errorText: st [
    | t |
    t := TlsStream fetch.
    ^(t notNil and: [t notEmpty]) ifTrue: [t] ifFalse: ['error ' , (0 - st) printString]
  ]
  "TLS on aByteStream (the handshake starts at once; waitConnected waits for its end)"
  TlsStream class >> on: aByteStream config: aTlsConfig [ ^self basicNew setStream: aByteStream config: aTlsConfig ]
  "a client over a new TCP connection"
  TlsStream class >> connectTo: host port: port pin: aStringOrNil [
    ^self on: (Socket connectTo: host port: port) config: (TlsConfig client: host pin: aStringOrNil)
  ]
  setStream: aByteStream config: aTlsConfig [
    | st |
    stream := aByteStream. config := aTlsConfig.
    buf := ''. pos := 1. closed := false. pendingIn := ''. eofSent := false.
    st := TlsStream sys: 97 a: aTlsConfig optionsText b: ''.
    st < 0 ifTrue: [^TlsError signal: (TlsStream errorText: st)].
    session := st. ids := st printString.
    self pump
  ]
  stream [ ^stream ]
  config [ ^config ]
  session [ ^session ]
  "--- state of the session (bits of TLS_STATE); a session the VM no longer knows (image
   restart) is an error"
  state [
    | st |
    closed ifTrue: [^0].
    st := TlsStream sys: 102 a: ids b: nil.
    ^st < 0 ifTrue: [16] ifFalse: [st]
  ]
  isConnected [ ^(self state bitAnd: 2) > 0 ]
  hasError [ ^(self state bitAnd: 16) > 0 ]
  isClosed [ ^closed ]
  "nothing more will come: the peer closed cleanly, or an error, or closed by us"
  ended [ ^closed or: [(self state bitAnd: 24) > 0] ]
  "the end: nothing more will come and everything has been read"
  atEnd [ self pull. ^self buffered = 0 and: [self ended] ]
  info: key [
    | st |
    closed ifTrue: [^nil].
    st := TlsStream sys: 103 a: ids b: key.
    st < 0 ifTrue: [^nil].
    ^TlsStream fetch
  ]
  error [
    closed ifTrue: [^nil].
    (TlsStream sys: 102 a: ids b: nil) < 0 ifTrue: [^'tls: session closed by image restart'].
    ^self info: 'error'
  ]
  "SHA-256 of the server's certificate (ours for a server)"
  fingerprint [ ^self info: 'fingerprint' ]
  version [ ^self info: 'version' ]
  suite [ ^self info: 'suite' ]
  peer [ ^(stream respondsTo: #peer) ifTrue: [stream peer] ifFalse: [nil] ]
  "--- moving the ciphertext: what the session has to send goes to the stream, what the stream
   received goes to the session (what it does not take yet waits in pendingIn, and nothing more
   is received meanwhile); the end of the stream is told to the session once"
  flush [
    | st |
    [(st := TlsStream sys: 99 a: ids , ' 65536' b: nil) > 0] whileTrue: [
      | out |
      out := TlsStream fetch.
      [stream send: out] on: NetError do: [:e | ^self]]
  ]
  pump [
    | st |
    closed ifTrue: [^self].
    self flush.
    pendingIn isEmpty ifTrue: [pendingIn := stream receiveAvailable].
    pendingIn isEmpty ifFalse: [
      st := TlsStream sys: 98 a: ids b: pendingIn.
      st > 0 ifTrue: [pendingIn := pendingIn copyFrom: st + 1 to: pendingIn size]].
    (pendingIn isEmpty and: [eofSent not and: [stream atEnd]]) ifTrue: [
      eofSent := true.
      TlsStream sys: 104 a: ids b: 'eof'].
    self flush
  ]
  "--- waiting: on the wrapped stream, moving the ciphertext at each turn"
  waitUntil: aBlock [ ^stream waitUntil: [self pump. aBlock value] ]
  waitUntil: aBlock timeoutMs: ms [ ^stream waitUntil: [self pump. aBlock value] timeoutMs: ms ]
  waitConnected [ ^self waitConnectedMs: 30000 ]
  waitConnectedMs: ms [
    | e |
    (self waitUntil: [self isConnected or: [self hasError]] timeoutMs: ms)
      ifFalse: [self close. ^TlsError signal: 'tls: handshake timeout'].
    self isConnected ifTrue: [^self].
    e := self error.
    self close.
    ^TlsError signal: (e ifNil: ['tls: handshake failed'])
  ]
  "--- reading: plaintext kept in a buffer"
  buffered [ ^buf size - pos + 1 ]
  pull [ ^self pull: 65536 ]
  pull: n [
    | st |
    closed ifTrue: [^self].
    self pump.
    [self buffered < n and: [(st := TlsStream sys: 101 a: ids , ' 65536' b: nil) > 0]] whileTrue: [
      pos > (buf size // 2) ifTrue: [buf := buf copyFrom: pos to: buf size. pos := 1].
      buf := buf , TlsStream fetch.
      "reading made room: waiting records can be deciphered"
      self pump]
  ]
  take: n [
    | r |
    r := buf copyFrom: pos to: pos + n - 1.
    pos := pos + n.
    ^r
  ]
  receiveAvailable [ self pull. ^self take: self buffered ]
  "waits for data; '' at the end"
  receive [
    self waitUntil: [self pull. self buffered > 0 or: [self ended]].
    ^self receiveAvailable
  ]
  "exactly n bytes (fewer at the end)"
  receive: n [
    self waitUntil: [self pull: n. self buffered >= n or: [self ended]].
    ^self take: (n min: self buffered)
  ]
  "the next line (without its line feed or carriage return), nil at the end"
  nextLine [
    | i l nl |
    nl := String with: (Character value: 10).
    self waitUntil: [self pull: self buffered + 65536. (buf indexOfSubstring: nl startingAt: pos) > 0 or: [self ended]].
    i := buf indexOfSubstring: nl startingAt: pos.
    i = 0 ifTrue: [^self buffered > 0 ifTrue: [self take: self buffered] ifFalse: [nil]].
    l := self take: i - pos + 1.
    l := l copyFrom: 1 to: l size - 1.
    (l notEmpty and: [l last value = 13]) ifTrue: [l := l copyFrom: 1 to: l size - 1].
    ^l
  ]
  "--- writing: the session takes what fits, the rest after the ciphertext went to the stream"
  send: aString [
    | off st rest |
    closed ifTrue: [^TlsError signal: 'send: tls stream closed'].
    off := 0.
    [off < aString size] whileTrue: [
      rest := off = 0 ifTrue: [aString] ifFalse: [aString copyFrom: off + 1 to: aString size].
      st := TlsStream sys: 100 a: ids b: rest.
      st < 0 ifTrue: [^TlsError signal: 'send: ' , (TlsStream errorText: st)].
      off := off + st.
      self pump].
    ^aString
  ]
  sendLine: aString [ ^self send: aString , (String with: (Character value: 10)) ]
  "close_notify to the peer, then the wrapped stream is closed and the session forgotten"
  close [
    closed ifFalse: [
      TlsStream sys: 104 a: ids b: 'notify'.
      self flush.
      TlsStream sys: 104 a: ids b: ''.
      closed := true.
      stream close]
  ]
  printOn: aStream [ aStream nextPutAll: 'TlsStream('; print: session; nextPutAll: (closed ifTrue: [' closed'] ifFalse: ['']); nextPut: $) ]
]

"Two connected ends of an in-image byte stream (what one end sends, the other receives), with the
 protocol TlsStream needs from a stream: TLS between two processes of the image, and tests"
Object subclass: BytePipe [
  | inbox peer sem closed peerClosed |
  BytePipe class >> pair [
    | a b |
    a := self basicNew setUp.
    b := self basicNew setUp.
    a setPeer: b.
    b setPeer: a.
    ^Array with: a with: b
  ]
  setUp [ inbox := ''. sem := Semaphore new. closed := false. peerClosed := false ]
  setPeer: aPipe [ peer := aPipe ]
  deliver: aString [ inbox := inbox , aString. sem signal ]
  peerHasClosed [ peerClosed := true. sem signal ]
  send: aString [
    (closed or: [peerClosed]) ifTrue: [^NetError signal: 'send: pipe closed'].
    peer deliver: aString.
    ^aString
  ]
  receiveAvailable [ | r | r := inbox. inbox := ''. ^r ]
  ended [ ^closed or: [peerClosed] ]
  atEnd [ ^inbox isEmpty and: [self ended] ]
  waitUntil: aBlock [ [aBlock value] whileFalse: [sem wait] ]
  waitUntil: aBlock timeoutMs: ms [
    | end ok |
    end := Delay millisecondClock + ms.
    [(ok := aBlock value) or: [Delay millisecondClock >= end]] whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    ^ok
  ]
  close [
    closed ifFalse: [closed := true. peer peerHasClosed].
    sem signal
  ]
  isClosed [ ^closed ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay Fs NetError Object Semaphore Socket String"
