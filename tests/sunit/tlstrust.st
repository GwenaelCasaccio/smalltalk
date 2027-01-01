"TLS identities, trust, SNI, ALPN and client certificates (epic #587, steps 3 and 4): a test PKI
 made in the VM (a root, an intermediate, leaves), each trust mode against each certificate (the
 exact TlsError reason), known hosts (first use, same key, changed key), identities whose key stays
 in the VM, and the server side (names, protocols, client certificates, TlsServer)."

"a case of the trust matrix: a certificate (a selector of the test making it) and the reason
 expected (nil: accepted)"
Object subclass: TlsTrustCase [
  | maker reason |
  TlsTrustCase class >> maker: aSymbol reason: r [ ^self new setMaker: aSymbol reason: r ]
  setMaker: aSymbol reason: r [ maker := aSymbol. reason := r ]
  maker [ ^maker ]
  reason [ ^reason ]
  printOn: aStream [ aStream nextPutAll: maker; nextPutAll: '->'; print: reason ]
]

TestCase subclass: TlsTrustTest [
  | root inter now |
  setUp [
    Processor timeSlice: 0.
    now := Fs wallClock first.
    root := TlsIdentity authorityNamed: 'Test-Root'.
    inter := root issueAuthorityNamed: 'Test-Intermediate'
  ]
  leaf: names [ ^inter issueFor: names usage: #server ]
  leaf: names from: f to: t [
    ^TlsIdentity generate: 'names=' , names , ' usage=server issuer=' , inter handle printString , ' from=' , f printString , ' to=' , t printString
  ]
  anchors [ ^TlsAnchorSet of: {root} ]
  "client and server TlsStreams over a pipe, the server's handshake in its own process; answers
   {client. server. server error. client error} (errors are the TlsErrors)"
  connect: clientConfig server: serverConfig [
    | ends client server done serverError clientError |
    ends := BytePipe pair.
    done := Semaphore new.
    server := TlsStream on: (ends at: 2) config: serverConfig.
    [[server waitConnectedMs: 2000] on: TlsError do: [:e | serverError := e]. done signal] fork.
    client := TlsStream on: (ends at: 1) config: clientConfig.
    [client waitConnectedMs: 2000] on: TlsError do: [:e | clientError := e].
    done wait.
    ^{client. server. serverError. clientError}
  ]
  "--- certificates of the matrix"
  good [ ^self leaf: 'localhost,127.0.0.1' ]
  expired [ ^self leaf: 'localhost' from: now - 1000000 to: now - 1000 ]
  notYetValid [ ^self leaf: 'localhost' from: now + 1000 to: now + 1000000 ]
  wrongHost [ ^self leaf: 'other.test' ]
  clientOnly [ ^inter issueFor: 'localhost' usage: #client ]
  selfSigned [ ^TlsIdentity generateFor: 'localhost' ]
  otherCa [ ^((TlsIdentity authorityNamed: 'Other-Root') issueAuthorityNamed: 'Other-Intermediate') issueFor: 'localhost' usage: #server ]
  cases [
    ^{TlsTrustCase maker: #good reason: nil.
      TlsTrustCase maker: #expired reason: #expired.
      TlsTrustCase maker: #notYetValid reason: #notYetValid.
      TlsTrustCase maker: #wrongHost reason: #hostMismatch.
      TlsTrustCase maker: #clientOnly reason: #wrongUsage.
      TlsTrustCase maker: #selfSigned reason: #unknownCa.
      TlsTrustCase maker: #otherCa reason: #unknownCa}
  ]
  testAnchorsAgainst: aCase [
    <data: #cases>
    <timeout: 30000>
    | id r |
    id := self perform: aCase maker.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) server: (TlsConfig server: id).
    aCase reason isNil
      ifTrue: [
        (self expect: (r at: 4)) to beNil.
        (self expect: (r at: 1) peerFingerprint) to equal: id fingerprint.
        (self expect: (r at: 1) spkiPin) to equal: id spkiPin.
        (self expect: ((r at: 1) peerCertificateChain occurrencesOfString: 'BEGIN CERTIFICATE')) to equal: 2]
      ifFalse: [
        (self expect: (r at: 4) reason) to equal: aCase reason.
        (self expect: (r at: 3) reason) to equal: #peerAlert]
  ]
  testPinsOfCertificatesAndKeys [
    | id r |
    id := self good.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: id spkiPin)) server: (TlsConfig server: id).
    (self expect: (r at: 4)) to beNil.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust pinCertificate: id fingerprint asUppercase)) server: (TlsConfig server: id).
    (self expect: (r at: 4)) to beNil.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: self good spkiPin)) server: (TlsConfig server: id).
    (self expect: (r at: 4) reason) to equal: #pinMismatch.
    "anchors and a pin: both must hold"
    r := self connect: (TlsConfig client: 'localhost' trust: ((TlsTrust anchors: self anchors) addSpkiPin: (String new: 64 withAll: $0); yourself)) server: (TlsConfig server: id).
    (self expect: (r at: 4) reason) to equal: #pinMismatch.
    "pins do not depend on the time"
    id := self expired.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: id spkiPin)) server: (TlsConfig server: id).
    (self expect: (r at: 4)) to beNil
  ]
  "--- known hosts"
  testKnownHostsFirstUseSameKeyChangedKey [
    | kh id r asked |
    kh := TlsKnownHosts file: '/tls-known'.
    id := self selfSigned.
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)) hostKey: 'localhost:1'; yourself) server: (TlsConfig server: id).
    (self expect: (r at: 4)) to beNil.
    (self expect: (kh pinFor: 'localhost:1')) to equal: id spkiPin.
    "remembered in its file"
    (self expect: ((TlsKnownHosts file: '/tls-known') pinFor: 'localhost:1')) to equal: id spkiPin.
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)) hostKey: 'localhost:1'; yourself) server: (TlsConfig server: id).
    (self expect: (r at: 4)) to beNil.
    "another key: refused as #keyChanged, the callback asked, the refusal kept"
    asked := nil.
    kh onChanged: [:host :old :new | asked := {host. old. new}. false].
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)) hostKey: 'localhost:1'; yourself) server: (TlsConfig server: self selfSigned).
    (self expect: (r at: 4) reason) to equal: #keyChanged.
    (self expect: (asked at: 1)) to equal: 'localhost:1'.
    (self expect: (asked at: 2)) to equal: id spkiPin.
    (self expect: (kh pinFor: 'localhost:1')) to equal: id spkiPin.
    "accepted by the callback: remembered for the next connection"
    id := self selfSigned.
    kh onChanged: [:host :old :new | true].
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)) hostKey: 'localhost:1'; yourself) server: (TlsConfig server: id).
    (self expect: (r at: 4) reason) to equal: #keyChanged.
    (self expect: (kh pinFor: 'localhost:1')) to equal: id spkiPin.
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)) hostKey: 'localhost:1'; yourself) server: (TlsConfig server: id).
    (self expect: (r at: 4)) to beNil
  ]
  "a known hosts file is untrusted: corrupted lines are ignored, an oversized file is refused
   before it is read"
  testKnownHostsFileBounds [
    | pin kh |
    pin := String new: 64 withAll: $a.
    Fs write: '/tls-known-bad' with: 'good:1 ' , pin , (String with: (Character value: 10)) , 'bad line' , (String with: (Character value: 10))
      , 'short:2 ' , (String new: 63 withAll: $a) , (String with: (Character value: 10)) , 'upper:3 ' , pin asUppercase , (String with: (Character value: 10))
      , 'three:4 ' , pin , ' x' , (String with: (Character value: 10)) , 'cert:5 cert:' , (String new: 64 withAll: $Z).
    kh := TlsKnownHosts file: '/tls-known-bad'.
    (self expect: kh hosts asArray) to equal: #('good:1').
    (self expect: (kh pinFor: 'good:1')) to equal: pin
  ]
  testKnownHostsFileTooLarge [
    | e |
    "one byte over the limit (extended by truncate: a string that large costs seconds to build)"
    Fs write: '/tls-known-big' with: 'good:1 ' , (String new: 64 withAll: $a).
    Fs truncate: '/tls-known-big' to: TlsKnownHosts maxBytes + 1.
    (self expect: (Fs size: '/tls-known-big')) to equal: TlsKnownHosts maxBytes + 1.
    e := [TlsKnownHosts file: '/tls-known-big'. nil] on: TlsError do: [:x | x].
    (self expect: e reason) to equal: #badConfiguration.
    (self expect: e messageText) to equal: 'tls: known hosts file too large'
  ]
  testKnownHostsRefusingNewHosts [
    | kh r s |
    kh := TlsKnownHosts inMemory.
    kh onNew: [:host :pin | false].
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)) server: (TlsConfig server: self selfSigned).
    (self expect: (r at: 4) reason) to equal: #unknownHost.
    (self expect: kh hosts isEmpty) to beTrue.
    "nothing was sent before the check: send waits for it, and fails"
    s := self connectRefusing: kh.
    (self expect: s) to equal: ''
  ]
  "a client refusing the new host sends a secret before the handshake; answers what the server
   received"
  connectRefusing: kh [
    | ends server client done got |
    ends := BytePipe pair.
    done := Semaphore new.
    server := TlsStream on: (ends at: 2) config: (TlsConfig server: self selfSigned).
    [[server waitConnectedMs: 2000. got := server receive] on: TlsError do: [:e | got := '']. done signal] fork.
    client := TlsStream on: (ends at: 1) config: (TlsConfig client: 'localhost' trust: (TlsTrust knownHosts: kh)).
    (self expect: [client send: 'secret'] ) to raise: TlsError.
    done wait.
    ^got
  ]
  "--- identities"
  testIdentityKeyStaysInTheVm [
    | id fp |
    id := self good.
    fp := id fingerprint.
    (self expect: (TlsIdentity instVarNames includes: #key)) to beFalse.
    (self expect: (Fs primSys: 105 a: 'info ' , id handle printString , ' key' b: nil)) to beLessThan: 0.
    (self expect: [Wire encode: id]) to raise: WireError.
    (self expect: TlsIdentity dbStorable) to beFalse.
    "the VM forgets it (as after an image restart): generated and not saved, it is lost"
    id release.
    (self expect: [id handle]) to raise: TlsError.
    "saved, it comes back from its files, the same"
    id := self good.
    fp := id fingerprint.
    id saveCertificate: '/tls-id-cert.pem' key: '/tls-id-key.pem'.
    id release.
    (self expect: id fingerprint) to equal: fp.
    (self expect: (TlsIdentity certificate: '/tls-id-cert.pem' key: '/tls-id-key.pem') spkiPin) to equal: id spkiPin
  ]
  testBadIdentityFiles [
    Fs write: '/tls-bad-trunc.pem' with: '-----BEGIN CERTIFICATE-----' , (String with: (Character value: 10)) , 'MIIB'.
    Fs write: '/tls-bad-junk.pem' with: (String new: 100000 withAll: $x).
    Fs write: '/tls-bad-nested.pem' with: '-----BEGIN CERTIFICATE-----' , (String with: (Character value: 10)) , '-----BEGIN CERTIFICATE-----'.
    self good saveCertificate: '/tls-bad-cert.pem' key: '/tls-bad-key.pem'.
    #('/tls-bad-trunc.pem' '/tls-bad-junk.pem' '/tls-bad-nested.pem' '/absent.pem') do: [:f |
      (self expect: [TlsIdentity certificate: f key: '/tls-bad-key.pem']) to raise: TlsError.
      (self expect: [TlsIdentity certificate: '/tls-bad-cert.pem' key: f]) to raise: TlsError].
    "a key of another certificate"
    self good saveCertificate: '/tls-bad-cert2.pem' key: '/tls-bad-key2.pem'.
    (self expect: [TlsIdentity certificate: '/tls-bad-cert.pem' key: '/tls-bad-key2.pem']) to raise: TlsError.
    (self expect: [TlsAnchorSet fromPem: 'nothing']) to raise: TlsError.
    (self expect: [TlsAnchorSet fromPem: (Fs read: '/tls-bad-trunc.pem')]) to raise: TlsError.
    (self expect: [TlsIdentity generateFor: 'two words']) to raise: TlsError.
    (self expect: [TlsIdentity generate: 'names=x from=10 to=5']) to raise: TlsError.
    (self expect: [TlsIdentity generate: 'names=x issuer=999999999']) to raise: TlsError
  ]
  testAnchorSets [
    | a |
    a := TlsAnchorSet of: {root. TlsIdentity authorityNamed: 'Second'}.
    (self expect: a size) to equal: 2.
    (self expect: (TlsAnchorSet fromPem: 'junk' , (String with: (Character value: 10)) , root chainPem) size) to equal: 1.
    "the harness's file system has no system anchors"
    (self expect: TlsAnchorSet system) to beNil.
    (self expect: [TlsTrust system]) to raise: TlsError
  ]
  "--- servers: names, protocols, client certificates"
  testServerNames [
    | a b cfg r |
    a := self leaf: 'a.test'. b := self leaf: 'b.test'.
    cfg := TlsConfig server: self good.
    cfg identity: a forName: 'a.test'; identity: b forName: 'b.test'.
    r := self connect: (TlsConfig client: 'b.test' trust: (TlsTrust anchors: self anchors)) server: cfg.
    (self expect: (r at: 4)) to beNil.
    (self expect: (r at: 1) fingerprint) to equal: b fingerprint.
    (self expect: (r at: 2) serverName) to equal: 'b.test'.
    r := self connect: (TlsConfig client: '127.0.0.1' trust: (TlsTrust anchors: self anchors)) server: cfg.
    (self expect: (r at: 4)) to beNil.
    (self expect: (r at: 2) serverName) to beNil.
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) withoutSni; yourself) server: cfg.
    (self expect: (r at: 4)) to beNil
  ]
  testApplicationProtocols [
    | r |
    r := self connect: ((TlsConfig client: 'localhost' pin: nil) alpn: #('st-chat/1' 'st-odb/1'); yourself)
      server: ((TlsConfig server: self good) alpn: #('st-odb/1'); yourself).
    (self expect: (r at: 1) alpn) to equal: 'st-odb/1'.
    (self expect: (r at: 2) alpn) to equal: 'st-odb/1'.
    r := self connect: ((TlsConfig client: 'localhost' pin: nil) alpn: 'st-chat/1'; yourself)
      server: ((TlsConfig server: self good) alpn: 'st-rpc/1'; yourself).
    (self expect: (r at: 3) reason) to equal: #noApplicationProtocol.
    (self expect: (r at: 4) reason) to equal: #noApplicationProtocol.
    r := self connect: (TlsConfig client: 'localhost' pin: nil) server: ((TlsConfig server: self good) alpn: 'st-rpc/1'; yourself).
    (self expect: (r at: 4)) to beNil.
    (self expect: (r at: 1) alpn) to beNil
  ]
  testClientCertificates [
    | alice eve cfg r |
    alice := inter issueFor: 'alice' usage: #client.
    eve := (TlsIdentity authorityNamed: 'Eve-CA') issueFor: 'eve' usage: #client.
    cfg := [:required | | c |
      c := TlsConfig server: self good.
      required
        ifTrue: [c requireClientCertificate: (TlsTrust anchors: self anchors)]
        ifFalse: [c acceptClientCertificate: (TlsTrust anchors: self anchors)].
      c].
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) identity: alice; yourself) server: (cfg value: true).
    (self expect: (r at: 3)) to beNil.
    (self expect: (r at: 2) peerFingerprint) to equal: alice fingerprint.
    (self expect: (r at: 2) peerSpki) to equal: alice spkiPin.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) server: (cfg value: true).
    (self expect: (r at: 3) reason) to equal: #noCertificate.
    r := self connect: (TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) server: (cfg value: false).
    (self expect: (r at: 3)) to beNil.
    (self expect: (r at: 2) peerFingerprint) to beNil.
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) identity: eve; yourself) server: (cfg value: true).
    (self expect: (r at: 3) reason) to equal: #unknownCa.
    "known clients by key"
    r := self connect: ((TlsConfig client: 'localhost' trust: (TlsTrust anchors: self anchors)) identity: eve; yourself)
      server: ((TlsConfig server: self good) requireClientCertificate: (TlsTrust pinSpki: eve spkiPin); yourself).
    (self expect: (r at: 3)) to beNil
  ]
  testPolicyAndConfigurationErrors [
    | r |
    r := self connect: ((TlsConfig client: 'localhost' pin: nil) policy: #compatible; yourself) server: ((TlsConfig server: self good) policy: #strict; yourself).
    (self expect: (r at: 1) protocolVersion) to equal: 'TLSv1.3'.
    (self expect: [TlsStream on: BytePipe pair first config: ((TlsConfig client: 'localhost' pin: nil) policy: #old; yourself)]) to raise: TlsError.
    (self expect: [TlsStream on: BytePipe pair first config: (TlsConfig client: 'localhost' trust: nil)]) to raise: TlsError.
    (self expect: [TlsStream on: BytePipe pair first config: ((TlsConfig client: 'localhost' pin: nil) alpn: #('a b'); yourself)]) to raise: TlsError.
    (self expect: (Fs primSys: 97 a: 'client name=localhost' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 97 a: 'server identity=1' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 97 a: 'client name=localhost pin=zz' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 97 a: 'client name=localhost anchors=1' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 105 a: 'nonsense' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 106 a: 'add' b: '')) to beLessThan: 0.
    (self expect: (Fs primSys: 106 a: 'drop 1' b: nil)) to beLessThan: 0
  ]
  "--- one listener, several protocols"
  testTlsServerDispatchesByProtocol [
    | srv server a b |
    srv := ServerSocket listenOn: 47620.
    server := TlsServer on: srv config: (TlsConfig server: self good).
    server at: 'st-chat/1' handle: [:t | t sendLine: 'chat ' , t nextLine. t close].
    server at: 'st-odb/1' handle: [:t | t sendLine: 'odb ' , t nextLine. t close].
    server serve.
    a := TlsStream connectTo: 'localhost' port: 47620 config: ((TlsConfig client: 'localhost' pin: nil) alpn: 'st-odb/1'; yourself).
    a waitConnected.
    a sendLine: 'hello'.
    (self expect: a nextLine) to equal: 'odb hello'.
    b := TlsStream connectTo: 'localhost' port: 47620 config: ((TlsConfig client: 'localhost' pin: nil) alpn: 'st-chat/1'; yourself).
    b waitConnected.
    b sendLine: 'hi'.
    (self expect: b nextLine) to equal: 'chat hi'.
    a close. b close. server close
  ]
]
