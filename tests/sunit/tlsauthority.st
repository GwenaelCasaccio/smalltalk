"TLS within the capability model (epic #587, step 5): a light vat may wrap a byte stream it holds
 in TLS (the session ops are computation), may not load or save keys outside its file roots
 (TlsError #refused, without the path), may use an identity it was given, not one it guesses (the
 VM's numbers are sparse), nor an attenuated identity for another role; a process port (a test
 double under Fs useCapability:during:) sees the TLS ops and can refuse or record them."

"a double of the process's capability: records the TLS ops, refuses them when asked, forwards the
 rest to the root capability"
Object subclass: TlsTestPort [
  | seen refuse |
  TlsTestPort class >> refusing: aBoolean [ ^self new setRefuse: aBoolean ]
  setRefuse: aBoolean [ refuse := aBoolean. seen := OrderedCollection new ]
  seen [ ^seen ]
  sys: op a: a b: b dir: d env: e [
    (op between: 97 and: 106) ifTrue: [
      seen add: {op. a}.
      refuse ifTrue: [^-1]].
    ^Fs capSys: op a: a b: b cap: Capability system
  ]
]

TestCase subclass: TlsAuthorityTest [
  | id |
  setUp [
    Processor timeSlice: 0.
    (Fs exists: '/home/u') ifFalse: [Fs mkdir: '/home'. Fs mkdir: '/home/u'].
    (Fs exists: '/srv') ifFalse: [Fs mkdir: '/srv'].
    id := TlsIdentity generateFor: 'localhost'.
    id saveCertificate: '/srv/cert.pem' key: '/srv/key.pem'.
    (TlsIdentity generateFor: 'localhost') saveCertificate: '/home/u/cert.pem' key: '/home/u/key.pem'
  ]
  "aBlock run in a process of a light vat whose files are /home/u (no network); answers its value,
   or the TlsError's reason, or the text of another error"
  inVat: aBlock [
    | v acc done r |
    acc := FileAccess new.
    acc addRoot: '/home/u' writable: true.
    v := Vat light: 'tls'.
    done := Semaphore new.
    ^[| p |
      p := v newProcess: [r := [aBlock value] on: TlsError do: [:e | e reason -> e messageText]. done signal].
      p environment at: #fileAccess put: acc.
      p resume.
      done wait.
      r] ensure: [v stop]
  ]
  "a TLS server in the host on one end of a pipe; answers the other end"
  serverEndPresenting: anIdentity [
    | ends |
    ends := BytePipe pair.
    [| s | s := TlsStream on: (ends at: 2) config: (TlsConfig server: anIdentity).
      [s waitConnectedMs: 2000. s sendLine: 'hello ' , s nextLine] on: TlsError do: [:e | nil]] fork.
    ^ends at: 1
  ]
  testAVatWrapsAStreamItWasGiven [
    | end r |
    end := self serverEndPresenting: id.
    r := self inVat: [| t | t := TlsStream on: end config: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: id spkiPin)).
      t waitConnected. t sendLine: 'vat'. t nextLine].
    (self expect: r) to equal: 'hello vat'
  ]
  testAVatLoadsKeysUnderItsRootsOnly [
    | r |
    r := self inVat: [(TlsIdentity certificate: '/home/u/cert.pem' key: '/home/u/key.pem') spkiPin size].
    (self expect: r) to equal: 64.
    r := self inVat: [TlsIdentity certificate: '/srv/cert.pem' key: '/srv/key.pem'].
    (self expect: r key) to equal: #refused.
    (self expect: (r value indexOfSubstring: '/srv')) to equal: 0.
    "the legacy server options name files too"
    r := self inVat: [TlsStream on: BytePipe pair first config: (TlsConfig serverCert: '/srv/cert.pem' key: '/srv/key.pem')].
    (self expect: r key) to equal: #refused.
    "nor may it write a key outside its roots"
    r := self inVat: [(TlsIdentity generateFor: 'x') saveCertificate: '/srv/x.pem' key: '/srv/x-key.pem'].
    (self expect: r key) to equal: #refused.
    (self expect: (Fs exists: '/srv/x-key.pem')) to beFalse.
    "generating needs nothing but randomness"
    r := self inVat: [(TlsIdentity generateFor: 'x') spkiPin size].
    (self expect: r) to equal: 64
  ]
  testAVatUsesAnIdentityItWasGiven [
    | ends r client |
    ends := BytePipe pair.
    r := nil.
    [r := self inVat: [| s | s := TlsStream on: (ends at: 2) config: (TlsConfig server: id). s waitConnected. s sendLine: 'from the vat'. #served]] fork.
    client := TlsStream on: (ends at: 1) config: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: id spkiPin)).
    client waitConnected.
    (self expect: client nextLine) to equal: 'from the vat'.
    client close
  ]
  "numbers of the VM's objects cannot be guessed: a nearby number names nothing"
  testNumbersAreSparse [
    | n st |
    n := id handle.
    (self expect: n) to beGreaterThan: (1 bitShift: 20).
    -3 to: 3 do: [:k |
      k = 0 ifFalse: [
        st := Fs primSys: 105 a: 'info ' , (n + k) printString , ' fingerprint' b: nil.
        (self expect: st) to beLessThan: 0]].
    st := Fs primSys: 97 a: 'server identity=' , (n + 1) printString b: nil.
    (self expect: st) to beLessThan: 0
  ]
  testAttenuatedIdentities [
    | facet r |
    facet := id restrictedTo: #client.
    (self expect: facet fingerprint) to equal: id fingerprint.
    (self expect: [TlsStream on: BytePipe pair first config: (TlsConfig server: facet)]) to raise: TlsError.
    r := [TlsStream on: BytePipe pair first config: (TlsConfig server: facet)] on: TlsError do: [:e | e reason].
    (self expect: r) to equal: #refused.
    "for one protocol only"
    facet := id restrictedTo: #server alpn: #('st-chat/1').
    (self expect: [TlsStream on: BytePipe pair first config: (TlsConfig server: facet)]) to raise: TlsError.
    (self expect: [TlsStream on: BytePipe pair first config: ((TlsConfig server: facet) alpn: #('st-chat/1' 'st-odb/1'); yourself)]) to raise: TlsError.
    (TlsStream on: BytePipe pair first config: ((TlsConfig server: facet) alpn: #('st-chat/1'); yourself)) close.
    (self expect: (facet respondsTo: #handle)) to beFalse
  ]
  testAPortRefusesTls [
    | port r |
    port := TlsTestPort refusing: true.
    r := Fs useCapability: port during: [[TlsStream on: BytePipe pair first config: (TlsConfig client: 'localhost' pin: nil)] on: TlsError do: [:e | e reason]].
    (self expect: r) to equal: #refused.
    r := Fs useCapability: port during: [[TlsIdentity generateFor: 'x'] on: TlsError do: [:e | e reason]].
    (self expect: r) to equal: #refused
  ]
  testAPortSeesTheHandshakes [
    | port end r new |
    port := TlsTestPort refusing: false.
    end := self serverEndPresenting: id.
    r := Fs useCapability: port during: [| t |
      t := TlsStream on: end config: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: id spkiPin)).
      t waitConnected. t sendLine: 'seen'. t nextLine].
    (self expect: r) to equal: 'hello seen'.
    new := port seen detect: [:x | (x at: 1) = 97].
    (self expect: ((new at: 2) startsWith: 'client name=localhost spki=')) to beTrue.
    (self expect: (port seen anySatisfy: [:x | (x at: 1) = 100])) to beTrue
  ]
]

"a network without TLS of its own (bare metal, the web page's relay): connect and listen with
 'tls' answer EOPNOTSUPP, and record what crosses the clear connections"
Object subclass: TlsNoTlsNetwork [
  | sent |
  TlsNoTlsNetwork class >> new [ ^super new setUp ]
  setUp [ sent := WriteStream on: String new ]
  sent [ ^sent contents ]
  sys: op a: a b: b dir: d env: e [
    ((op = 45 or: [op = 47]) and: [b isString and: [b substrings includes: 'tls']]) ifTrue: [^-95].
    op = 48 ifTrue: [sent nextPutAll: b].
    ^Fs capSys: op a: a b: b cap: Capability system
  ]
]

"a transport that refuses what it is sent until it is connected (the web page's relay socket)"
BytePipe subclass: TlsSlowPipe [
  | connecting |
  isConnecting [ ^connecting == true ]
  startConnecting [ connecting := true ]
  connected [ connecting := false. sem signal ]
  send: aString [ connecting == true ifTrue: [^NetError signal: 'send: not connected']. ^super send: aString ]
]

TestCase subclass: TlsFallbackTest [
  setUp [
    Processor timeSlice: 0.
    (Fs exists: '/srv') ifFalse: [Fs mkdir: '/srv'].
    (TlsIdentity generateFor: 'localhost') saveCertificate: '/srv/fb-cert.pem' key: '/srv/fb-key.pem'
  ]
  "the legacy calls (Socket tlsTo:…, ServerSocket tlsOn:…) work over a network without TLS: a
   TlsServer and TlsStreams, the same fingerprints and pins, and only ciphertext on the wire"
  testLegacyCallsFallBackToTlsInTheImage [
    | net srv fp c line |
    net := TlsNoTlsNetwork new.
    Fs useCapability: net during: [
      srv := ServerSocket tlsOn: 47630 host: '127.0.0.1' cert: '/srv/fb-cert.pem' key: '/srv/fb-key.pem'.
      (self expect: srv class) to equal: TlsServer.
      fp := srv fingerprint.
      (self expect: fp size) to equal: 64.
      [| s | s := srv accept. s waitConnected. s sendLine: 'secret ' , s nextLine. s close] fork.
      c := Socket tlsTo: '127.0.0.1' port: srv port pin: fp.
      (self expect: c class) to equal: TlsStream.
      c waitConnected.
      (self expect: c fingerprint) to equal: fp.
      c sendLine: 'words'.
      line := c nextLine.
      c close. srv close].
    (self expect: line) to equal: 'secret words'.
    (self expect: net sent size) to beGreaterThan: 100.
    (self expect: (net sent indexOfSubstring: 'words')) to equal: 0
  ]
  testAWrongPinIsRefused [
    | net srv r |
    net := TlsNoTlsNetwork new.
    r := Fs useCapability: net during: [
      srv := ServerSocket tlsOn: 47631 host: '127.0.0.1' cert: '/srv/fb-cert.pem' key: '/srv/fb-key.pem'.
      srv serve.
      [[(Socket tlsTo: '127.0.0.1' port: 47631 pin: (String new: 64 withAll: $0)) waitConnectedMs: 5000. 'connected']
        on: NetError do: [:e | e messageText]] ensure: [srv close]].
    (self expect: (r indexOfSubstring: 'fingerprint mismatch')) to beGreaterThan: 0
  ]
  "the ClientHello is not lost on a transport still connecting"
  testATransportStillConnecting [
    | ends id server client |
    ends := TlsSlowPipe pair.
    (ends at: 1) startConnecting.
    id := TlsIdentity generateFor: 'localhost'.
    [server := TlsStream on: (ends at: 2) config: (TlsConfig server: id). server waitConnected. server sendLine: 'on time'] fork.
    client := TlsStream on: (ends at: 1) config: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: id spkiPin)).
    [(Delay forMilliseconds: 50) wait. (ends at: 1) connected] fork.
    client waitConnectedMs: 5000.
    (self expect: client nextLine) to equal: 'on time'.
    client close
  ]
  "without a pin the certificate seen is accepted and answered, as before"
  testWithoutAPinTheFingerprintIsAnswered [
    | net srv c fp |
    net := TlsNoTlsNetwork new.
    Fs useCapability: net during: [
      srv := ServerSocket tlsOn: 47632 host: '127.0.0.1' cert: '/srv/fb-cert.pem' key: '/srv/fb-key.pem'.
      [| s | s := srv accept. s waitConnected. s sendLine: 'hi'] fork.
      c := Socket tlsTo: '127.0.0.1' port: 47632 pin: nil.
      c waitConnected.
      fp := c fingerprint.
      (self expect: c nextLine) to equal: 'hi'.
      c close. srv close].
    (self expect: fp) to equal: (TlsIdentity certificate: '/srv/fb-cert.pem' key: '/srv/fb-key.pem') fingerprint
  ]
]
