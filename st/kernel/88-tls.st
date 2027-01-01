"TLS over any byte stream (epic #587): the VM's TLS engine (src/tls.rs) through its session ops
 (TLS_* 97-106), which only transform bytes. A TlsStream moves the ciphertext between its session
 and the stream it wraps, and offers the protocol of Socket to its user (send:, receive, receive:,
 nextLine, atEnd, waitConnected, fingerprint, close...). The wrapped stream may be a Socket, a
 BytePipe end, or any object with send:, receiveAvailable, ended, atEnd, waitUntil:,
 waitUntil:timeoutMs: and close.
 A TlsConfig says the role and what to check or present:
 - a client checks the server by a TlsTrust: anchors (a TlsAnchorSet: CA chain and host name),
   certificate pins, public key (SPKI) pins, known hosts (TlsKnownHosts: trust on first use,
   remembered) or first use alone (any certificate, its fingerprint reported); it may offer ALPN
   names and a client certificate (a TlsIdentity);
 - a server presents TlsIdentities (one by default, others by name: SNI), may offer ALPN names
   and ask for client certificates, checked by a TlsTrust.
 A TlsIdentity is a certificate and its private key held by the VM: Smalltalk holds a number,
 never the key; it is reloaded from its files after an image restart, never stored or sent.
 Every failure is a TlsError (a NetError) with a reason: #badCertificate #unknownCa #expired
 #notYetValid #hostMismatch #wrongUsage #pinMismatch #keyChanged #unknownHost #noCertificate
 #unknownServerName #handshakeFailure #protocolVersion #noApplicationProtocol #badRecord
 #truncated #peerAlert #protocolError #badConfiguration #identityLost #timeout #closed."

NetError subclass: TlsError [
  | reason |
  TlsError class >> reason: aSymbol text: aString [ ^self new reason: aSymbol; signal: aString ]
  reason [ ^reason ]
  reason: aSymbol [ reason := aSymbol ]
]

"A certificate chain and its private key, kept by the VM (op 105): this object holds the VM's
 number for it, its fingerprint, and how to make it again after an image restart (its files)"
Object subclass: TlsIdentity [
  | handle fingerprint certPath keyPath |
  "a certificate chain (PEM, the first is ours) and its private key (PEM) from files"
  TlsIdentity class >> certificate: certPath key: keyPath [ ^self new setCert: (TlsStream absolute: certPath) key: (TlsStream absolute: keyPath) ]
  "a new self-signed certificate for names (a comma-separated string or a collection: host names
   or addresses), with a new ECDSA P-256 key; kept by the VM only (saveCertificate:key: writes it)"
  TlsIdentity class >> generateFor: names [ ^self generate: 'names=' , (self namesText: names) ]
  "a new certificate authority (self-signed) named aName"
  TlsIdentity class >> authorityNamed: aName [ ^self generate: 'names=' , (TlsConfig word: aName) , ' ca usage=any' ]
  "options of TLS_IDENTITY generate (names= ca usage= issuer= from= to= days=)"
  TlsIdentity class >> generate: options [
    | st |
    st := TlsStream sys: 105 a: 'generate ' , options b: nil.
    st < 0 ifTrue: [^TlsStream fail: st].
    ^self new setHandle: st
  ]
  TlsIdentity class >> namesText: names [
    | t |
    names isString ifTrue: [^TlsConfig word: names].
    t := ''.
    names do: [:n | t := t , (t isEmpty ifTrue: [''] ifFalse: [',']) , (TlsConfig word: n)].
    ^t
  ]
  "never in the object database (the key is the VM's)"
  TlsIdentity class >> dbStorable [ ^false ]
  setCert: c key: k [ certPath := c. keyPath := k. self handle ]
  setHandle: n [
    handle := n.
    fingerprint := self info: 'fingerprint'
  ]
  info: key [
    | st |
    st := TlsStream sys: 105 a: 'info ' , handle printString , ' ' , key b: nil.
    st < 0 ifTrue: [^nil].
    ^TlsStream fetch
  ]
  "the VM's number of the identity: the same as before if the VM still holds it (same
   fingerprint), else loaded again from its files (image restart)"
  handle [
    | st |
    (handle notNil and: [(self info: 'fingerprint') = fingerprint]) ifTrue: [^handle].
    certPath isNil ifTrue: [^TlsError reason: #identityLost text: 'tls: identity lost (generated, never saved: see saveCertificate:key:)'].
    st := TlsStream sys: 105 a: 'load cert=' , (TlsConfig word: certPath) , ' key=' , (TlsConfig word: keyPath) b: nil.
    st < 0 ifTrue: [^TlsStream fail: st].
    handle := st.
    (fingerprint notNil and: [(self info: 'fingerprint') ~= fingerprint]) ifTrue: [
      ^TlsError reason: #identityLost text: 'tls: the files of the identity changed'].
    fingerprint := self info: 'fingerprint'.
    ^handle
  ]
  "SHA-256 of the certificate, and of its public key (what peers pin)"
  fingerprint [ self handle. ^fingerprint ]
  spkiPin [ ^self infoOf: 'spki' ]
  "the certificate chain in PEM (public)"
  chainPem [ ^self infoOf: 'chain' ]
  infoOf: key [ self handle. ^self info: key ]
  "a certificate for names issued by this identity (a certificate authority); usage: #server,
   #client, #both or #any"
  issueFor: names usage: aSymbol [
    ^TlsIdentity generate: 'names=' , (TlsIdentity namesText: names) , ' usage=' , aSymbol , ' issuer=' , self handle printString
  ]
  issueAuthorityNamed: aName [
    ^TlsIdentity generate: 'names=' , (TlsConfig word: aName) , ' ca usage=any issuer=' , self handle printString
  ]
  "writes the chain and the key (mode 0600) in PEM files; the identity is then reloaded from them
   after an image restart"
  saveCertificate: c key: k [
    | st cp kp |
    cp := TlsStream absolute: c. kp := TlsStream absolute: k.
    st := TlsStream sys: 105 a: 'save ' , self handle printString , ' cert=' , (TlsConfig word: cp) , ' key=' , (TlsConfig word: kp) b: nil.
    st < 0 ifTrue: [^TlsStream fail: st].
    certPath := cp. keyPath := kp
  ]
  certificatePath [ ^certPath ]
  "the number of the identity for a session of aRole ('client' or 'server') agreeing on protocols
   alpnList (a facet may refuse)"
  handleFor: aRole alpn: alpnList [ ^self handle ]
  "a facet of this identity usable only for aRole (#client or #server), and only for sessions
   offering exactly protocols among alpnList (nil: any)"
  restrictedTo: aRole [ ^self restrictedTo: aRole alpn: nil ]
  restrictedTo: aRole alpn: alpnList [ ^TlsIdentityFacet on: self role: aRole alpn: alpnList ]
  "the VM forgets the key (the files stay)"
  release [ handle isNil ifFalse: [TlsStream sys: 105 a: 'drop ' , handle printString b: nil. handle := nil] ]
  printOn: aStream [ aStream nextPutAll: 'TlsIdentity('; nextPutAll: (fingerprint isNil ifTrue: ['?'] ifFalse: [fingerprint copyFrom: 1 to: 16]); nextPut: $) ]
]

"An attenuated TlsIdentity: it presents the identity's certificate only in sessions of one role,
 and with application protocols among a list; it gives neither the identity nor its number"
Object subclass: TlsIdentityFacet [
  | identity role alpn |
  TlsIdentityFacet class >> on: anIdentity role: aRole alpn: alpnList [ ^self new setIdentity: anIdentity role: aRole alpn: alpnList ]
  TlsIdentityFacet class >> dbStorable [ ^false ]
  setIdentity: anIdentity role: aRole alpn: alpnList [ identity := anIdentity. role := aRole. alpn := alpnList ]
  handleFor: aRole alpn: alpnList [
    (role notNil and: [role asString ~= aRole]) ifTrue: [^TlsError reason: #refused text: 'tls: identity restricted to the ' , role , ' side'].
    (alpn notNil and: [(alpnList isNil or: [alpnList isEmpty]) or: [(alpnList allSatisfy: [:p | alpn includes: p]) not]])
      ifTrue: [^TlsError reason: #refused text: 'tls: identity restricted to the protocols ' , alpn printString].
    ^identity handleFor: aRole alpn: alpnList
  ]
  fingerprint [ ^identity fingerprint ]
  spkiPin [ ^identity spkiPin ]
  chainPem [ ^identity chainPem ]
  restrictedTo: aRole alpn: alpnList [ ^TlsIdentityFacet on: self role: aRole alpn: alpnList ]
  printOn: aStream [ aStream nextPutAll: 'TlsIdentityFacet('; print: role; nextPut: $) ]
]

"Trust anchors (certificate authorities), a value: their PEM text; the VM parses them once per
 run (op 106)"
Object subclass: TlsAnchorSet [
  | pem handle count |
  TlsAnchorSet class >> fromPem: aString [ ^self new setPem: aString ]
  TlsAnchorSet class >> fromFile: aPath [
    | st |
    st := TlsStream sys: 11 a: (TlsStream absolute: aPath) b: nil.
    st = -1 ifTrue: [^TlsStream fail: st].
    st < 0 ifTrue: [^TlsError reason: #badConfiguration text: 'tls: anchors: ' , aPath , ': ' , (TlsStream errorText: st)].
    ^self fromPem: TlsStream fetch
  ]
  "the system's anchors (the first readable file of Platform current tlsAnchorPaths); nil if none"
  TlsAnchorSet class >> system [
    Platform current tlsAnchorPaths do: [:p | | st |
      st := TlsStream sys: 11 a: p b: nil.
      st > 0 ifTrue: [^self fromPem: TlsStream fetch]].
    ^nil
  ]
  "anchors of identities (certificate authorities made here)"
  TlsAnchorSet class >> of: identities [
    | t |
    t := ''.
    identities do: [:i | t := t , i chainPem].
    ^self fromPem: t
  ]
  setPem: aString [ pem := aString. self handle ]
  pem [ ^pem ]
  handle [
    | st |
    (handle notNil and: [(TlsStream sys: 106 a: 'info ' , handle printString , ' count' b: nil) > 0
      and: [TlsStream fetch = count printString]]) ifTrue: [^handle].
    st := TlsStream sys: 106 a: 'add' b: pem.
    st < 0 ifTrue: [^TlsStream fail: st].
    handle := st.
    count := TlsStream fetch substrings first asInteger.
    ^handle
  ]
  size [ self handle. ^count ]
  printOn: aStream [ aStream nextPutAll: 'TlsAnchorSet('; print: count; nextPut: $) ]
]

"Hosts seen before and their public keys (SPKI pins), like SSH's known_hosts: a file of lines
 'host:port pin' (or none: in memory). A new host is accepted by onNew: (default: yes) and
 remembered; a changed key is refused unless onChanged: accepts it (then remembered for the next
 connection, which must be made again). An entry imported from an older store of certificate
 fingerprints is 'host:port cert:fingerprint': the next connection must present that certificate,
 and its key then replaces the entry (no question asked)"
Object subclass: TlsKnownHosts [
  | path pins onNew onChanged |
  TlsKnownHosts class >> inMemory [ ^self new setPath: nil ]
  TlsKnownHosts class >> file: aPath [ ^self new setPath: (TlsStream absolute: aPath) ]
  setPath: p [
    path := p. pins := Dictionary new.
    onNew := [:host :pin | true]. onChanged := [:host :old :new | false].
    self load
  ]
  "the entries of a known hosts file (untrusted text: a line that is not 'host pin', with a pin of
   64 lowercase hexadecimal digits or cert: and 64 of them, is ignored; never an error)"
  TlsKnownHosts class >> parse: aString [
    | d |
    d := Dictionary new.
    aString splitLines do: [:l | | w |
      w := l substrings.
      (w size = 2 and: [self isPin: (w at: 2)]) ifTrue: [d at: (w at: 1) put: (w at: 2)]].
    ^d
  ]
  TlsKnownHosts class >> isPin: aString [ ^(self isKeyPin: aString) or: [(self certificatePinOf: aString) notNil] ]
  "a public key pin: 64 lowercase hexadecimal digits"
  TlsKnownHosts class >> isKeyPin: aString [
    aString size = 64 ifFalse: [^false].
    1 to: 64 do: [:i | ('0123456789abcdef' includes: (aString at: i)) ifFalse: [^false]].
    ^true
  ]
  "the certificate fingerprint of an imported entry ('cert:' and a key pin's digits), or nil"
  TlsKnownHosts class >> certificatePinOf: aString [
    | f |
    (aString size = 69 and: [(aString copyFrom: 1 to: 5) = 'cert:']) ifFalse: [^nil].
    f := aString copyFrom: 6 to: 69.
    ^(self isKeyPin: f) ifTrue: [f] ifFalse: [nil]
  ]
  "the text of entries (sorted by host)"
  TlsKnownHosts class >> textOf: aDictionary [
    | w |
    w := WriteStream on: String new.
    (aDictionary keys asSortedCollection: [:a :b | a <= b]) do: [:k |
      w nextPutAll: k; space; nextPutAll: (aDictionary at: k); nextPut: (Character value: 10)].
    ^w contents
  ]
  "the largest known hosts file read (about 10,000 hosts)"
  TlsKnownHosts class >> maxBytes [ ^1048576 ]
  "the file's entries (a missing file: none). Its size is checked before it is read: a larger
   file is a TlsError #badConfiguration; a line that is not an entry is ignored (parse:)"
  load [
    | st |
    path isNil ifTrue: [^self].
    st := TlsStream sys: 4 a: path b: nil.
    st < 0 ifTrue: [^self].
    st > TlsKnownHosts maxBytes ifTrue: [^TlsError reason: #badConfiguration text: 'tls: known hosts file too large'].
    st := TlsStream sys: 11 a: path b: nil.
    st < 0 ifTrue: [^self].
    pins := TlsKnownHosts parse: TlsStream fetch
  ]
  save [
    path isNil ifTrue: [^self].
    TlsStream sys: 12 a: path b: (TlsKnownHosts textOf: pins)
  ]
  pinFor: aHost [ ^pins at: aHost ifAbsent: [nil] ]
  remember: aHost pin: aPin [ pins at: aHost put: aPin. self save ]
  forget: aHost [ pins removeKey: aHost ifAbsent: [nil]. self save ]
  "imports certificate fingerprints of an older store (a Dictionary host -> SHA-256 of the
   certificate, 64 lowercase hexadecimal digits) for the hosts not known yet, saved once; the
   number imported"
  importCertificatePins: aDictionary [
    | n |
    n := 0.
    aDictionary keysAndValuesDo: [:h :f |
      ((pins includesKey: h) not and: [TlsKnownHosts isKeyPin: f]) ifTrue: [pins at: h put: 'cert:' , f. n := n + 1]].
    self save.
    ^n
  ]
  "the certificate fingerprint an imported entry still waits for, or nil"
  certificatePinFor: aHost [ ^(self pinFor: aHost) ifNotNil: [:p | TlsKnownHosts certificatePinOf: p] ]
  "aBlock value: host value: pin → true to accept and remember a host seen for the first time"
  onNew: aBlock [ onNew := aBlock ]
  "aBlock value: host value: oldPin value: newPin → true to remember the new key"
  onChanged: aBlock [ onChanged := aBlock ]
  acceptNew: aHost pin: aPin [ ^(onNew value: aHost value: aPin) == true ]
  acceptChange: aHost from: old to: new [ ^(onChanged value: aHost value: old value: new) == true ]
  hosts [ ^pins keys ]
]

"How a peer's certificate is accepted. Anchors and pins together must both hold"
Object subclass: TlsTrust [
  | anchors certPins spkiPins firstUse knownHosts |
  TlsTrust class >> anchors: aTlsAnchorSet [ ^self new setUp anchors: aTlsAnchorSet; yourself ]
  "the system's anchors (TlsError if the system has none)"
  TlsTrust class >> system [
    | a |
    a := TlsAnchorSet system.
    a isNil ifTrue: [^TlsError reason: #badConfiguration text: 'tls: no system trust anchors'].
    ^self anchors: a
  ]
  TlsTrust class >> pinCertificate: aFingerprint [ ^self new setUp addCertificatePin: aFingerprint; yourself ]
  TlsTrust class >> pinSpki: aPin [ ^self new setUp addSpkiPin: aPin; yourself ]
  TlsTrust class >> knownHosts: aTlsKnownHosts [ ^self new setUp knownHosts: aTlsKnownHosts; yourself ]
  "any certificate whose handshake signature verifies; its fingerprint is given by the stream:
   the caller decides (trust on first use)"
  TlsTrust class >> firstUse [ ^self new setUp setFirstUse ]
  setUp [ certPins := OrderedCollection new. spkiPins := OrderedCollection new. firstUse := false ]
  setFirstUse [ firstUse := true ]
  anchors: a [ anchors := a ]
  anchors [ ^anchors ]
  addCertificatePin: p [ certPins add: (TlsConfig word: p) ]
  addSpkiPin: p [ spkiPins add: (TlsConfig word: p) ]
  knownHosts: k [ knownHosts := k ]
  knownHosts [ ^knownHosts ]
  isFirstUse [ ^firstUse ]
  "the trust options of TLS_NEW, named with prefix ('' or 'client-'); hostKey: the entry of the
   known hosts"
  optionsPrefixed: prefix for: hostKey [
    | t pin |
    t := ''.
    anchors isNil ifFalse: [t := t , ' ' , prefix , 'anchors=' , anchors handle printString].
    certPins isEmpty ifFalse: [t := t , ' ' , prefix , 'pin=' , (TlsTrust join: certPins)].
    spkiPins isEmpty ifFalse: [t := t , ' ' , prefix , 'spki=' , (TlsTrust join: spkiPins)].
    firstUse ifTrue: [t := t , ' ' , prefix , 'first-use'].
    knownHosts isNil ifFalse: [
      pin := knownHosts pinFor: hostKey.
      t := pin isNil
        ifTrue: [t , ' ' , prefix , 'first-use']
        ifFalse: [(TlsKnownHosts certificatePinOf: pin)
          ifNil: [t , ' ' , prefix , 'spki=' , pin]
          ifNotNil: [:f | t , ' ' , prefix , 'pin=' , f]]].
    t isEmpty ifTrue: [^TlsError reason: #badConfiguration text: 'tls: an empty trust'].
    ^t
  ]
  TlsTrust class >> join: aCollection [
    | t |
    t := ''.
    aCollection do: [:x | t := t , (t isEmpty ifTrue: [''] ifFalse: [',']) , x].
    ^t
  ]
]

Object subclass: TlsConfig [
  | role serverName trust provider alpn identity names clientTrust clientRequired policy noSni hostKey |
  "a client of aHostName checking its certificate by aTlsTrust"
  TlsConfig class >> client: aHostName trust: aTlsTrust [ ^self new setRole: 'client' name: aHostName trust: aTlsTrust ]
  "a client pinning the server's certificate (SHA-256), or without a pin trusting it on first use
   (its fingerprint is then given by TlsStream>>fingerprint: the caller decides)"
  TlsConfig class >> client: aHostName pin: aStringOrNil [
    ^self client: aHostName trust: (aStringOrNil isNil ifTrue: [TlsTrust firstUse] ifFalse: [TlsTrust pinCertificate: aStringOrNil])
  ]
  TlsConfig class >> client: aHostName [ ^self client: aHostName pin: nil ]
  "a server presenting aTlsIdentity"
  TlsConfig class >> server: aTlsIdentity [ ^self new setRole: 'server' identity: aTlsIdentity ]
  "a server presenting the certificate of certPath with the key of keyPath (PEM files)"
  TlsConfig class >> serverCert: certPath key: keyPath [ ^self server: (TlsIdentity certificate: certPath key: keyPath) ]
  "a word of the options: no blank (it would cut the options)"
  TlsConfig class >> word: aString [
    (aString isNil or: [aString isEmpty or: [aString anySatisfy: [:c | c value <= 32]]])
      ifTrue: [^TlsError reason: #badConfiguration text: 'tls: bad option ' , aString printString].
    ^aString
  ]
  setRole: aString name: aHostName trust: aTrust [ role := aString. serverName := aHostName. trust := aTrust. hostKey := aHostName. self setUp ]
  setRole: aString identity: anIdentity [ role := aString. identity := anIdentity. self setUp ]
  setUp [ names := OrderedCollection new. noSni := false ]
  role [ ^role ]
  isClient [ ^role = 'client' ]
  serverName [ ^serverName ]
  trust [ ^trust ]
  "the entry of the known hosts ('host:port' when the port is known, else the name)"
  hostKey [ ^hostKey ]
  hostKey: aString [ hostKey := aString ]
  "the pinned certificate fingerprint, if any (compatibility)"
  pin: aStringOrNil [ trust := aStringOrNil isNil ifTrue: [TlsTrust firstUse] ifFalse: [TlsTrust pinCertificate: aStringOrNil] ]
  "'rust' (pure Rust, the default of these sessions) or 'ring' (hosts)"
  provider: aStringOrNil [ provider := aStringOrNil ]
  provider [ ^provider ]
  "application protocols offered (client, in order of preference) or accepted (server):
   'st-captp/1', 'st-chat/1', 'st-odb/1', 'st-rpc/1'..."
  alpn: aCollection [ alpn := aCollection isString ifTrue: [Array with: aCollection] ifFalse: [aCollection] ]
  alpn [ ^alpn ]
  "client: the certificate presented when the server asks for one; server: the default one"
  identity: aTlsIdentity [ identity := aTlsIdentity ]
  identity [ ^identity ]
  "server: another certificate, presented to clients asking for aName (SNI)"
  identity: aTlsIdentity forName: aName [ names add: aName -> aTlsIdentity ]
  "server: client certificates required, or asked but optional, checked by aTlsTrust"
  requireClientCertificate: aTlsTrust [ clientTrust := aTlsTrust. clientRequired := true ]
  acceptClientCertificate: aTlsTrust [ clientTrust := aTlsTrust. clientRequired := false ]
  clientTrust [ ^clientTrust ]
  "#strict (TLS 1.3, the default) or #compatible (also TLS 1.2 where the provider has it: ring)"
  policy: aSymbol [ policy := aSymbol ]
  "client: no server name sent (SNI)"
  withoutSni [ noSni := true ]
  "the options of TLS_NEW"
  optionsText [
    | t |
    t := self isClient
      ifTrue: [
        trust isNil ifTrue: [^TlsError reason: #badConfiguration text: 'tls: a client needs a trust'].
        'client name=' , (TlsConfig word: serverName) , (trust optionsPrefixed: '' for: hostKey)
          , (identity isNil ifTrue: [''] ifFalse: [' identity=' , (identity handleFor: 'client' alpn: alpn) printString])
          , (noSni ifTrue: [' no-sni'] ifFalse: [''])]
      ifFalse: [
        identity isNil ifTrue: [^TlsError reason: #badConfiguration text: 'tls: a server needs an identity'].
        'server identity=' , (identity handleFor: 'server' alpn: alpn) printString , self sniText , self clientAuthText].
    (alpn isNil or: [alpn isEmpty]) ifFalse: [t := t , ' alpn=' , (TlsTrust join: (alpn collect: [:a | TlsConfig word: a]))].
    policy isNil ifFalse: [t := t , ' policy=' , (TlsConfig word: policy)].
    provider isNil ifFalse: [t := t , ' provider=' , (TlsConfig word: provider)].
    ^t
  ]
  sniText [
    names isEmpty ifTrue: [^''].
    ^' sni=' , (TlsTrust join: (names collect: [:a | (TlsConfig word: a key) , ':' , (a value handleFor: 'server' alpn: alpn) printString]))
  ]
  clientAuthText [
    clientTrust isNil ifTrue: [^''].
    ^' client-auth=' , (clientRequired ifTrue: ['required'] ifFalse: ['optional']) , (clientTrust optionsPrefixed: 'client-' for: nil)
  ]
  printOn: aStream [ aStream nextPutAll: 'TlsConfig('; nextPutAll: role; nextPutAll: ' '; print: (self isClient ifTrue: [serverName] ifFalse: [identity]); nextPut: $) ]
]

Object subclass: TlsStream [
  | stream config session ids buf pos closed pendingIn eofSent verified lock owner |
  "the file system's services, named here only (inventory ratchet)"
  TlsStream class >> sys: op a: a b: b [ ^Fs primSys: op a: a b: b ]
  TlsStream class >> fetch [ ^Fs primFetch ]
  TlsStream class >> absolute: aPath [ ^Fs absolute: aPath ]
  "the TlsError of a failed op: refused by the process's port or file access (-1: EPERM, no
   detail, no path), else the VM's message"
  TlsStream class >> fail: st [
    st = -1 ifTrue: [^TlsError reason: #refused text: 'tls: refused'].
    ^TlsError reason: #badConfiguration text: (self errorText: st)
  ]
  "message of a failed op (text given by the VM, else the code)"
  TlsStream class >> errorText: st [
    | t |
    t := TlsStream fetch.
    ^(t notNil and: [t notEmpty]) ifTrue: [t] ifFalse: ['error ' , (0 - st) printString]
  ]
  "TLS on aByteStream (the handshake starts at once; waitConnected waits for its end)"
  TlsStream class >> on: aByteStream config: aTlsConfig [ ^self basicNew setStream: aByteStream config: aTlsConfig ]
  "SHA-256 of the certificate of a server configuration, as its sessions give it (a session made
   and closed at once; a bad certificate or key raises its TlsError)"
  TlsStream class >> fingerprintOf: aServerConfig [
    | st ids fp |
    st := TlsStream sys: 97 a: aServerConfig optionsText b: ''.
    st < 0 ifTrue: [^TlsError signal: (TlsStream errorText: st)].
    ids := st printString.
    fp := (TlsStream sys: 103 a: ids b: 'fingerprint') < 0 ifTrue: [nil] ifFalse: [TlsStream fetch].
    TlsStream sys: 104 a: ids b: ''.
    ^fp
  ]
  "a client over a new TCP connection"
  TlsStream class >> connectTo: host port: port pin: aStringOrNil [
    ^self connectTo: host port: port config: (TlsConfig client: host pin: aStringOrNil)
  ]
  "a client over a new TCP connection (the known hosts entry is 'host:port')"
  TlsStream class >> connectTo: host port: port config: aTlsConfig [
    aTlsConfig hostKey: host , ':' , port printString.
    ^self on: (Socket connectTo: host port: port) config: aTlsConfig
  ]
  setStream: aByteStream config: aTlsConfig [
    | st |
    stream := aByteStream. config := aTlsConfig.
    buf := ''. pos := 1. closed := false. pendingIn := ''. eofSent := false.
    lock := Semaphore forMutualExclusion.
    st := TlsStream sys: 97 a: aTlsConfig optionsText b: ''.
    st < 0 ifTrue: [^TlsStream fail: st].
    session := st. ids := st printString.
    "a host not known yet is checked after the handshake, before any data leaves; an imported
     certificate entry is replaced by the key then"
    verified := (aTlsConfig isClient and: [aTlsConfig trust knownHosts notNil
      and: [| p | p := aTlsConfig trust knownHosts pinFor: aTlsConfig hostKey.
        p isNil or: [(TlsKnownHosts certificatePinOf: p) notNil]]]) not.
    self pump
  ]
  stream [ ^stream ]
  config [ ^config ]
  session [ ^session ]
  "one process at a time moves the session's records (pump, pull:, send:, close): a reader and a
   writer (a chat client's reader process and the process that posts) would otherwise give the
   session the same ciphertext twice, or interleave its records. Reentrant for the process that
   holds it; never held while waiting"
  exclusive: aBlock [
    | me |
    me := Process active.
    owner == me ifTrue: [^aBlock value].
    ^lock critical: [owner := me. aBlock ensure: [owner := nil]]
  ]
  "--- state of the session (bits of TLS_STATE); a session the VM no longer knows (image
   restart) is an error"
  state [
    | st |
    closed ifTrue: [^0].
    st := TlsStream sys: 102 a: ids b: nil.
    ^st < 0 ifTrue: [16] ifFalse: [st]
  ]
  isConnected [ ^(self state bitAnd: 2) > 0 ]
  isConnecting [ ^self isConnected not and: [self ended not] ]
  localAddress [ ^(stream respondsTo: #localAddress) ifTrue: [stream localAddress] ifFalse: [nil] ]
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
  "the failure's reason (a Symbol), nil without failure"
  reason [ | r | r := self info: 'reason'. ^r isNil ifTrue: [nil] ifFalse: [r asSymbol] ]
  "SHA-256 of the server's certificate and public key (ours for a server)"
  fingerprint [ ^self info: 'fingerprint' ]
  spkiPin [ ^self info: 'spki' ]
  "the peer's certificate: the server's for a client, the client's for a server (nil if it
   presented none); the chain in PEM"
  peerFingerprint [ ^self info: 'peer-fingerprint' ]
  peerSpki [ ^self info: 'peer-spki' ]
  peerCertificateChain [ ^self info: 'peer-chain' ]
  version [ ^self info: 'version' ]
  protocolVersion [ ^self version ]
  suite [ ^self info: 'suite' ]
  cipherSuite [ ^self suite ]
  "the application protocol agreed (ALPN), nil if none"
  alpn [ ^self info: 'alpn' ]
  "the name the client asked for (SNI; for a client, the name it checks)"
  serverName [ ^self info: 'server-name' ]
  peer [ ^(stream respondsTo: #peer) ifTrue: [stream peer] ifFalse: [nil] ]
  "--- moving the ciphertext: what the session has to send goes to the stream, what the stream
   received goes to the session (what it does not take yet waits in pendingIn, and nothing more
   is received meanwhile); the end of the stream is told to the session once"
  flush [
    | st |
    "a transport still connecting may refuse what it is sent (the web page's relay): the records
     stay in the session until it can carry them"
    ((stream respondsTo: #isConnecting) and: [stream isConnecting]) ifTrue: [^self].
    [(st := TlsStream sys: 99 a: ids , ' 65536' b: nil) > 0] whileTrue: [
      | out |
      out := TlsStream fetch.
      [stream send: out] on: NetError do: [:e | ^self]]
  ]
  pump [
    closed ifTrue: [^self].
    self exclusive: [| st |
      closed ifFalse: [
        self flush.
        pendingIn isEmpty ifTrue: [pendingIn := stream receiveAvailable].
        pendingIn isEmpty ifFalse: [
          st := TlsStream sys: 98 a: ids b: pendingIn.
          st > 0 ifTrue: [pendingIn := pendingIn copyFrom: st + 1 to: pendingIn size]].
        (pendingIn isEmpty and: [eofSent not and: [stream atEnd]]) ifTrue: [
          eofSent := true.
          TlsStream sys: 104 a: ids b: 'eof'].
        self flush]]
  ]
  "--- waiting: on the wrapped stream, moving the ciphertext at each turn"
  waitUntil: aBlock [ ^stream waitUntil: [self pump. aBlock value] ]
  waitUntil: aBlock timeoutMs: ms [ ^stream waitUntil: [self pump. aBlock value] timeoutMs: ms ]
  waitConnected [ ^self waitConnectedMs: 30000 ]
  waitConnectedMs: ms [
    | e r |
    (self waitUntil: [self isConnected or: [self hasError]] timeoutMs: ms)
      ifFalse: [self close. ^TlsError reason: #timeout text: 'tls: handshake timeout'].
    self isConnected ifTrue: [^self checkKnownHost].
    e := self error. r := self reason.
    r == #pinMismatch ifTrue: [r := self keyChanged].
    self close.
    ^TlsError reason: (r ifNil: [#handshakeFailure]) text: (e ifNil: ['tls: handshake failed'])
  ]
  "the known host's key did not match: #keyChanged (the new key is remembered only if the known
   hosts' onChanged: accepts it; the connection is refused anyway)"
  keyChanged [
    | k old new |
    k := config isClient ifTrue: [config trust knownHosts] ifFalse: [nil].
    k isNil ifTrue: [^#pinMismatch].
    old := k pinFor: config hostKey. new := self peerSpki.
    (new notNil and: [k acceptChange: config hostKey from: old to: new]) ifTrue: [k remember: config hostKey pin: new].
    ^#keyChanged
  ]
  "a host seen for the first time: accepted (and remembered) by the known hosts, or refused"
  checkKnownHost [
    | k pin |
    verified ifTrue: [^self].
    k := config trust knownHosts.
    pin := self spkiPin.
    "the imported certificate was presented (the handshake checked it): its key replaces it"
    ((k certificatePinFor: config hostKey) notNil and: [pin notNil]) ifTrue: [
      k remember: config hostKey pin: pin.
      ^verified := true].
    (pin notNil and: [k acceptNew: config hostKey pin: pin]) ifFalse: [
      self close.
      ^TlsError reason: #unknownHost text: 'tls: unknown host ' , config hostKey , ' refused'].
    k remember: config hostKey pin: pin.
    verified := true
  ]
  "--- reading: plaintext kept in a buffer"
  buffered [ ^buf size - pos + 1 ]
  pull [ ^self pull: 65536 ]
  pull: n [
    closed ifTrue: [^self].
    self exclusive: [| st |
      self pump.
      [closed not and: [self buffered < n and: [(st := TlsStream sys: 101 a: ids , ' 65536' b: nil) > 0]]] whileTrue: [
        pos > (buf size // 2) ifTrue: [buf := buf copyFrom: pos to: buf size. pos := 1].
        buf := buf , TlsStream fetch.
        "reading made room: waiting records can be deciphered"
        self pump]]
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
  "--- writing: the session takes what fits, the rest after the ciphertext went to the stream.
   The whole string is written under exclusive:, so two processes writing on one stream (a
   server's broadcast and a session's reply) never interleave their bytes"
  send: aString [
    closed ifTrue: [^TlsError reason: #closed text: 'send: tls stream closed'].
    verified ifFalse: [self waitConnected].
    ^self exclusive: [| off st rest |
      off := 0.
      [off < aString size] whileTrue: [
        rest := off = 0 ifTrue: [aString] ifFalse: [aString copyFrom: off + 1 to: aString size].
        st := closed ifTrue: [-1] ifFalse: [TlsStream sys: 100 a: ids b: rest].
        st < 0 ifTrue: [
          closed ifTrue: [^TlsError reason: #closed text: 'send: tls stream closed'].
          ^TlsError reason: (self reason ifNil: [#closed]) text: 'send: ' , (TlsStream errorText: st)].
        off := off + st.
        self pump].
      aString]
  ]
  sendLine: aString [ ^self send: aString , (String with: (Character value: 10)) ]
  "close_notify to the peer, then the wrapped stream is closed and the session forgotten"
  close [
    closed ifTrue: [^self].
    self exclusive: [
      closed ifFalse: [
        TlsStream sys: 104 a: ids b: 'notify'.
        self flush.
        TlsStream sys: 104 a: ids b: ''.
        closed := true.
        stream close]]
  ]
  printOn: aStream [ aStream nextPutAll: 'TlsStream('; print: session; nextPutAll: (closed ifTrue: [' closed'] ifFalse: ['']); nextPut: $) ]
]

"A TLS server over a ServerSocket (or anything with accept and close): each connection accepted
 is a TlsStream with the config. serve runs a handler per connection in its own process, chosen
 by the application protocol agreed (ALPN): one listener serves several protocols"
Object subclass: TlsServer [
  | listener config handlers process |
  TlsServer class >> on: aServerSocket config: aTlsConfig [ ^self new setListener: aServerSocket config: aTlsConfig ]
  setListener: l config: c [ listener := l. config := c. handlers := Dictionary new ]
  listener [ ^listener ]
  config [ ^config ]
  "the next connection (nil once the listener is closed); its handshake is not awaited"
  accept [
    | s |
    s := listener accept.
    ^s isNil ifTrue: [nil] ifFalse: [TlsStream on: s config: config]
  ]
  "aBlock value: aTlsStream for the connections agreeing on protocol aString (nil: no ALPN)"
  at: aStringOrNil handle: aBlock [
    handlers at: (aStringOrNil isNil ifTrue: [''] ifFalse: [aStringOrNil]) put: aBlock.
    config alpn: (handlers keys reject: [:k | k isEmpty]) asArray
  ]
  "accepts connections in a process of its own; a failed handshake, or a protocol without a
   handler, closes the connection"
  serve [ process := [[| t | t := self accept. t isNil ifFalse: [self spawn: t]. t notNil] whileTrue] fork ]
  spawn: aTlsStream [ [self handle: aTlsStream] fork ]
  handle: aTlsStream [
    | h p |
    [aTlsStream waitConnected] on: TlsError do: [:e | ^nil].
    p := aTlsStream alpn.
    h := handlers at: (p isNil ifTrue: [''] ifFalse: [p]) ifAbsent: [nil].
    h isNil ifTrue: [^aTlsStream close].
    ^h value: aTlsStream
  ]
  close [ listener close ]
  "--- as a ServerSocket (Socket's TLS fallback answers a TlsServer)"
  "the next connection already waiting, or nil"
  acceptNow [
    | s |
    s := listener acceptNow.
    ^s isNil ifTrue: [nil] ifFalse: [TlsStream on: s config: config]
  ]
  hasPending [ ^listener hasPending ]
  port [ ^listener port ]
  localAddress [ ^listener localAddress ]
  isClosed [ ^listener isClosed ]
  "the fingerprint of the certificate presented (the default identity's)"
  fingerprint [ ^config identity isNil ifTrue: [nil] ifFalse: [config identity fingerprint] ]
  printOn: aStream [ aStream nextPutAll: 'TlsServer('; print: listener; nextPut: $) ]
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
"requires: Array Character Delay Dictionary Fs NetError Object OrderedCollection Platform Process Semaphore Socket
  String WriteStream"
