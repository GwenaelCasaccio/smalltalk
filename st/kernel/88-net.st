"Réseau : sockets TCP, en clair ou TLS, sans bloquer la VM (ops NET_* de la VM, src/net.rs). Comme
 pour les jobs, seul le processus qui attend une socket attend : chaque événement (connexion, données,
 fin, erreur, connexion entrante) lève le vecteur 19, dont le handler réveille les inscrits (Job
 addWaiter:). TLS : le serveur présente un certificat (souvent auto-signé : Crypto
 newCertificateIn:hosts:) ; le client épingle l'empreinte SHA-256 du certificat (pin:) ; sans
 épingle, l'empreinte vue est disponible (fingerprint) pour être retenue, comme SSH."

Error subclass: NetError [ ]

Object subclass: Socket [
  | id sem buf pos closed ids wkey |
  "another network stack for the connections and listeners it handles (TcpSockets, #628: the
   stack in Smalltalk on a bare-metal machine); nil: the VM's sockets for all"
  Backend := nil.
  Socket class >> sharedVariables [ ^#(#Backend) ]
  Socket class >> backend [ ^Backend ]
  Socket class >> backend: aBackendOrNil [ Backend := aBackendOrNil ]
  "connexion (asynchrone : waitConnected) ; options : 'tls', 'tls pin=EMPREINTE'"
  "opérations des sockets (46-52) : directement la primitive (pas de traitement des chemins de
   Fs class>>sys:a:b:, qui comptait pour une bonne part d'une diffusion à des centaines de
   connexions)"
  Socket class >> sys: op a: a b: b [ ^Fs primSys: op a: a b: b ]
  Socket class >> connectTo: host port: port [ ^self connectTo: host port: port options: '' ]
  Socket class >> connectTo: host port: port options: opts [ ^self connectAddress: host , ':' , port printString options: opts ]
  "connexion à une socket Unix (fichier aPath, relatif au répertoire du processus)"
  Socket class >> connectToUnix: aPath [ ^self connectAddress: 'unix:' , aPath options: '' ]
  "adresse 'hôte:port' ou 'unix:chemin' (rendu absolu)"
  Socket class >> connectAddress: anAddress options: opts [
    (Backend notNil and: [Backend handles: anAddress]) ifTrue: [^Backend connect: anAddress options: opts].
    ^self vmConnectAddress: anAddress options: opts
  ]
  "the same through the VM's sockets, whatever the backend"
  Socket class >> vmConnectAddress: anAddress options: opts [
    | st |
    st := self sys: 47 a: (Socket absoluteAddress: anAddress) b: opts.
    (st = -95 and: [opts substrings includes: 'tls']) ifTrue: [^self tlsOver: anAddress options: opts].
    st < 0 ifTrue: [^NetError signal: 'connect: ' , (self errorText: st)].
    ^self basicNew setId: st
  ]
  "TLS where the transport has none of its own (bare metal, the web page: EOPNOTSUPP, epic #587
   steps 6 and 7): a TlsStream in the image over a clear connection, with the same options (pin=,
   else the certificate seen is accepted and answered by fingerprint); the relay or the network
   card see only ciphertext"
  Socket class >> tlsOver: anAddress options: opts [
    | pin i host |
    pin := nil.
    opts substrings do: [:w | (w startsWith: 'pin=') ifTrue: [pin := w copyFrom: 5 to: w size]].
    i := anAddress size.
    [i > 0 and: [(anAddress at: i) ~= $:]] whileTrue: [i := i - 1].
    host := (anAddress copyFrom: 1 to: i - 1) reject: [:c | c = $[ or: [c = $]]].
    ^TlsStream
      on: (self connectAddress: anAddress options: '')
      config: ((TlsConfig client: host pin: pin) hostKey: anAddress; yourself)
  ]
  "une socket Unix : chemin rendu absolu par rapport au répertoire du processus"
  Socket class >> absoluteAddress: anAddress [
    ^(anAddress startsWith: 'unix:')
      ifTrue: ['unix:' , (Fs absolute: (anAddress copyFrom: 6 to: anAddress size))]
      ifFalse: [anAddress]
  ]
  "TLS ; pin : empreinte attendue du certificat du serveur (nil : acceptée et rendue par fingerprint)"
  Socket class >> tlsTo: host port: port pin: aStringOrNil [
    ^self connectTo: host port: port options: (aStringOrNil isNil ifTrue: ['tls'] ifFalse: ['tls pin=' , aStringOrNil])
  ]
  "message d'une erreur de la VM (texte rendu, sinon le code)"
  Socket class >> errorText: st [
    | t |
    t := Fs primFetch.
    ^(t notNil and: [t notEmpty]) ifTrue: [t] ifFalse: ['error ' , (0 - st) printString]
  ]
  "ids : le numéro en texte (argument de chaque opération), wkey : la clé des attentes ciblées ;
   calculés une fois"
  setId: n [ id := n. ids := n printString. wkey := 's' , ids. sem := Semaphore new. buf := ''. pos := 1. closed := false ]
  id [ ^id ]
  "clé des attentes ciblées (réveil seulement par un événement de cette socket : op 85)"
  waitKey [ ^wkey ]
  wake [ sem signal ]
  "--- état"
  state [ closed ifTrue: [^0]. ^(Socket sys: 50 a: ids b: nil) max: 0 ]
  isConnected [ ^self state \\ 2 = 1 ]
  isConnecting [ ^self state // 16 \\ 2 = 1 ]
  hasError [ ^self state // 8 \\ 2 = 1 ]
  isClosed [ ^closed ]
  "plus rien n'arrivera : le pair a fermé (tout reçu), erreur, ou fermée par nous"
  ended [ ^closed or: [(self state bitAnd: 12) > 0] ]
  "fin : plus rien n'arrivera et tout a été lu"
  atEnd [ self pull. ^self buffered = 0 and: [self ended] ]
  info: key [
    | st |
    closed ifTrue: [^nil].
    st := Socket sys: 52 a: ids b: key.
    st < 0 ifTrue: [^nil].
    ^Fs primFetch
  ]
  error [ ^self info: 'error' ]
  peer [ ^self info: 'peer' ]
  localAddress [ ^self info: 'local' ]
  "TLS : empreinte SHA-256 du certificat du serveur (nil en clair)"
  fingerprint [ ^self info: 'fingerprint' ]
  "--- attente : seul le processus appelant attend ; la condition commence par interroger le système.
   À chaque tour : signaux restés d'avant oubliés (setSignals: 0), puis inscription, puis condition —
   un événement arrivé entre la condition et l'attente n'est pas perdu (son signal vient après).
   Sans cet oubli, un signal en trop faisait un tour de plus, qui réinscrivait la socket une
   deuxième fois, d'où deux signaux au prochain événement, et ainsi de suite (quatre tours par
   attente, trente opérations système par aller-retour au lieu de huit). Réveillé par le
   gestionnaire, qui a retiré l'inscription : la condition vraie, rien à retirer"
  waitUntil: aBlock [
    [sem setSignals: 0. Job addWaiter: self key: wkey. aBlock value] whileFalse: [
      sem wait.
      aBlock value ifTrue: [^self]].
    Job removeWaiter: self key: wkey
  ]
  "attend au plus ms millisecondes ; rend la valeur de la condition"
  waitUntil: aBlock timeoutMs: ms [
    | end ok |
    end := Delay millisecondClock + ms.
    [sem setSignals: 0. Job addWaiter: self key: wkey. (ok := aBlock value) or: [Delay millisecondClock >= end]]
      whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    Job removeWaiter: self key: wkey.
    ^ok
  ]
  waitConnected [ ^self waitConnectedMs: 30000 ]
  waitConnectedMs: ms [
    (self waitUntil: [self isConnected or: [self hasError]] timeoutMs: ms)
      ifFalse: [self close. ^NetError signal: 'connect: timeout'].
    self hasError ifTrue: [ | e | e := self error. self close. ^NetError signal: 'connect: ' , (e ifNil: ['error'])].
    ^self
  ]
  "--- lecture : données reçues mises en tampon"
  buffered [ ^buf size - pos + 1 ]
  pull [ ^self pull: 65536 ]
  "lit ce qui est arrivé, jusqu'à avoir n octets en tampon : une lecture qui rend moins que le
   maximum a tout pris (pas d'appel de plus pour l'apprendre) ; pas plus d'avance que demandé,
   car chaque ajout recopie le tampon (un flot de plusieurs Mo déjà arrivé coûterait sinon le carré
   de sa taille, et des collectes dans un petit tas) : le reste attend dans le système"
  pull: n [
    | st |
    closed ifTrue: [^self].
    [self buffered < n and: [(st := Socket sys: 49 a: ids b: '65536') > 0]] whileTrue: [
      pos > (buf size // 2) ifTrue: [buf := buf copyFrom: pos to: buf size. pos := 1].
      buf := buf , Fs primFetch.
      st < 65536 ifTrue: [^self]]
  ]
  take: n [
    | r |
    r := buf copyFrom: pos to: pos + n - 1.
    pos := pos + n.
    ^r
  ]
  "tout ce qui est arrivé ('' s'il n'y a rien)"
  receiveAvailable [ self pull. ^self take: self buffered ]
  "attend des données ; '' à la fin"
  receive [
    self waitUntil: [self pull. self buffered > 0 or: [self ended]].
    ^self receiveAvailable
  ]
  "exactement n octets (moins à la fin)"
  receive: n [
    self waitUntil: [self pull: n. self buffered >= n or: [self ended]].
    ^self take: (n min: self buffered)
  ]
  "ligne suivante (sans le saut de ligne ni le retour chariot), nil à la fin"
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
  "--- écriture (mise en file, ne bloque pas)"
  send: aString [
    | st |
    closed ifTrue: [^NetError signal: 'send: socket closed'].
    st := Socket sys: 48 a: ids b: aString.
    st < 0 ifTrue: [^NetError signal: 'send: socket closed'].
    ^aString
  ]
  sendLine: aString [ ^self send: aString , (String with: (Character value: 10)) ]
  close [
    closed ifFalse: [Socket sys: 51 a: ids b: nil. closed := true].
    sem signal
  ]
  printOn: aStream [ aStream nextPutAll: 'Socket('; print: id; nextPutAll: (closed ifTrue: [' closed'] ifFalse: [' ' , (self peer ifNil: ['?'])]); nextPut: $) ]
]

Object subclass: ServerSocket [
  | id sem closed ids wkey |
  "écoute sur port (0 : choisi par le système, voir port) ; host : '0.0.0.0', '127.0.0.1'…"
  ServerSocket class >> listenOn: port [ ^self listenOn: port host: '0.0.0.0' options: '' ]
  ServerSocket class >> listenOn: port host: host options: opts [ ^self listenAddress: host , ':' , port printString options: opts ]
  "adresse 'hôte:port' ou 'unix:chemin' (rendu absolu)"
  ServerSocket class >> listenAddress: anAddress options: opts [
    | b |
    b := Socket backend.
    (b notNil and: [b handles: anAddress]) ifTrue: [^b listen: anAddress options: opts].
    ^self vmListenAddress: anAddress options: opts
  ]
  "the same through the VM's sockets, whatever the backend; aBlock's value when opts ask for TLS
   and the VM's sockets have none (EOPNOTSUPP: bare metal, the web page)"
  ServerSocket class >> vmListenAddress: anAddress options: opts ifNoTls: aBlock [
    | st |
    st := Socket sys: 45 a: (Socket absoluteAddress: anAddress) b: opts.
    (st = -95 and: [opts substrings includes: 'tls']) ifTrue: [^aBlock value].
    st < 0 ifTrue: [^NetError signal: 'listen: ' , (Socket errorText: st)].
    ^self basicNew setId: st
  ]
  "the same through the VM's sockets, whatever the backend (TLS in the image when they have none)"
  ServerSocket class >> vmListenAddress: anAddress options: opts [
    ^self vmListenAddress: anAddress options: opts ifNoTls: [self tlsOver: anAddress options: opts]
  ]
  "TLS where the transport has none (see Socket class>>tlsOver:options:): a TlsServer over a clear
   listener, presenting cert= and key= (else a new self-signed certificate)"
  ServerSocket class >> tlsOver: anAddress options: opts [
    | cert key |
    opts substrings do: [:w |
      (w startsWith: 'cert=') ifTrue: [cert := w copyFrom: 6 to: w size].
      (w startsWith: 'key=') ifTrue: [key := w copyFrom: 5 to: w size]].
    ^TlsServer
      on: (self listenAddress: anAddress options: '')
      config: (TlsConfig server: ((cert isNil or: [key isNil])
        ifTrue: [TlsIdentity generateFor: 'localhost']
        ifFalse: [TlsIdentity certificate: cert key: key]))
  ]
  "socket Unix (fichier aPath, relatif au répertoire du processus ; retiré à la fermeture du serveur)"
  ServerSocket class >> listenOnUnix: aPath [ ^self listenAddress: 'unix:' , aPath options: '' ]
  "TLS avec un certificat et sa clé (fichiers PEM)"
  ServerSocket class >> tlsOn: port host: host cert: certPath key: keyPath [
    ^self listenOn: port host: host options: 'tls cert=' , (Fs absolute: certPath) , ' key=' , (Fs absolute: keyPath)
  ]
  setId: n [ id := n. ids := n printString. wkey := 's' , ids. sem := Semaphore new. closed := false ]
  id [ ^id ]
  "clé des attentes ciblées (réveil seulement par un événement de cette socket : op 85)"
  waitKey [ ^wkey ]
  wake [ sem signal ]
  state [ closed ifTrue: [^0]. ^(Socket sys: 50 a: ids b: nil) max: 0 ]
  hasPending [ ^self state // 32 \\ 2 = 1 ]
  info: key [
    | st |
    closed ifTrue: [^nil].
    st := Socket sys: 52 a: ids b: key.
    st < 0 ifTrue: [^nil].
    ^Fs primFetch
  ]
  localAddress [ ^self info: 'local' ]
  port [
    | a i |
    a := self localAddress.
    a isNil ifTrue: [^nil].
    i := a size.
    [i > 0 and: [(a at: i) ~= $:]] whileTrue: [i := i - 1].
    ^(a copyFrom: i + 1 to: a size) asInteger
  ]
  fingerprint [ ^self info: 'fingerprint' ]
  "connexion entrante, sans attendre (nil s'il n'y en a pas)"
  acceptNow [
    | st |
    closed ifTrue: [^nil].
    st := Socket sys: 46 a: ids b: nil.
    st < 0 ifTrue: [^nil].
    ^Socket basicNew setId: st
  ]
  "attend une connexion entrante (nil si le serveur est fermé)"
  accept [
    | s |
    [sem setSignals: 0. Job addWaiter: self key: wkey. closed or: [(s := self acceptNow) notNil]] whileFalse: [sem wait].
    Job removeWaiter: self key: wkey.
    ^s
  ]
  close [
    closed ifFalse: [Socket sys: 51 a: ids b: nil. closed := true].
    sem signal
  ]
  isClosed [ ^closed ]
  printOn: aStream [ aStream nextPutAll: 'ServerSocket('; nextPutAll: (self localAddress ifNil: ['closed']); nextPut: $) ]
]

"Cryptographie de la VM (ring) : résultats en hexadécimal"
Object subclass: Crypto [
  Crypto class >> run: cmd data: aString [
    | st |
    st := Fs sys: 53 a: cmd b: aString.
    st < 0 ifTrue: [^NetError signal: 'crypto: ' , cmd].
    ^Fs primFetch
  ]
  Crypto class >> sha256: aString [ ^self run: 'sha256' data: aString ]
  "n octets aléatoires (système), en hexadécimal"
  Crypto class >> randomHex: n [ ^self run: 'random ' , n printString data: '' ]
  "PBKDF2-HMAC-SHA256 (32 octets) ; sel en hexadécimal"
  Crypto class >> pbkdf2: password salt: saltHex iterations: n [ ^self run: 'pbkdf2 ' , n printString , ' ' , saltHex data: password ]
  "chiffrement authentifié (ChaCha20-Poly1305) par une clé de 32 octets en hexadécimal : nonce tiré
   par la VM, puis chiffré et étiquette (octets bruts)"
  Crypto class >> seal: aString key: keyHex [ ^self run: 'seal ' , keyHex data: aString ]
  "le clair d'un scellé, nil s'il a été altéré ou scellé par une autre clé"
  Crypto class >> open: aString key: keyHex [ ^[self run: 'open ' , keyHex data: aString] on: NetError do: [:e | nil] ]
  "clé (hexadécimal) tirée d'un secret partagé et d'un nom (sel : le même nom donne la même clé)"
  Crypto class >> keyFor: aSecret room: aName [
    ^self pbkdf2: aSecret salt: (self sha256: 'clé de salle : ' , aName) iterations: 20000
  ]
  "certificat auto-signé (cert.pem, key.pem) dans dir ; rend son empreinte"
  Crypto class >> newCertificateIn: dir hosts: aString [
    | st |
    st := Fs sys: 54 a: dir b: aString.
    st < 0 ifTrue: [^NetError signal: 'certificate: ' , (Socket errorText: st)].
    ^Fs primFetch
  ]
  "comparaison en temps constant (empreintes, hachés)"
  Crypto class >> constantTimeEquals: a with: b [
    | d |
    a size = b size ifFalse: [^false].
    d := 0.
    1 to: a size do: [:i | d := d bitOr: ((a at: i) value bitXor: (b at: i) value)].
    ^d = 0
  ]
]

"Descriptors passed over Unix sockets and shared memory (op FD 107, epic #616; src/fs.rs). The VM keeps
 the descriptors in a handle table; a Descriptor is one handle. A received descriptor is read-only;
 memory made here (sharedMemory:) is writable. Reads are positional (no mmap): when the peer
 truncates its memory, a read answers fewer bytes, never a fault."
NetError subclass: DescriptorError [
  | code |
  code [ ^code ]
  code: n [ code := n ]
]

Object subclass: Descriptor [
  | handle hs closed |
  Descriptor class >> sys: aCommand b: aString [ ^Socket sys: 107 a: aCommand b: aString ]
  "the result of the last command (op FETCH)"
  Descriptor class >> fetch [ ^Fs primFetch ]
  "status of a command; a negative one raises DescriptorError (EBADF 9, EACCES 13, EINVAL 22, EFBIG 27…)"
  Descriptor class >> check: st doing: aCommand [
    st < 0 ifTrue: [^(DescriptorError new) code: 0 - st; signal: aCommand , ': error ' , (0 - st) printString].
    ^st
  ]
  "new anonymous shared memory of n bytes, zeroed, writable"
  Descriptor class >> sharedMemory: n [
    | cmd |
    cmd := 'memfd ' , n printString.
    ^self handle: (self check: (self sys: cmd b: nil) doing: cmd)
  ]
  Descriptor class >> handle: n [ ^self basicNew setHandle: n ]
  setHandle: n [ handle := n. hs := n printString. closed := false ]
  handle [ ^handle ]
  "handle number as text (argument of the commands)"
  handleString [ ^hs ]
  run: aCommand b: aString [
    closed ifTrue: [^(DescriptorError new) code: 9; signal: aCommand , ': descriptor closed'].
    ^Descriptor check: (Descriptor sys: aCommand b: aString) doing: aCommand
  ]
  size [ ^self run: 'size ' , hs b: nil ]
  "#(kind size writable): kind 'file', 'pipe', 'socket', 'directory' or 'other'"
  info [
    | w |
    self run: 'info ' , hs b: nil.
    w := Descriptor fetch substrings.
    ^{w first. (w at: 2) asNumber. (w at: 3) = 'rw'}
  ]
  isWritable [ ^(self info at: 3) ]
  "n bytes at offset (0-based); fewer at the end of the memory"
  read: n at: offset [ ^self readRows: 1 of: n at: offset stride: n ]
  "rows of n bytes at offset, offset + stride…, concatenated (one call for a rectangle of pixels);
   stops at the end of the memory"
  readRows: rows of: n at: offset stride: stride [
    | st |
    st := self run: 'read ' , hs , ' ' , offset printString , ' ' , n printString , ' ' , stride printString , ' ' , rows printString b: nil.
    st = 0 ifTrue: [^''].
    ^Descriptor fetch
  ]
  "aString written at offset, inside the size (memory made here only)"
  write: aString at: offset [ ^self run: 'write ' , hs , ' ' , offset printString b: aString ]
  resize: n [ ^self run: 'resize ' , hs , ' ' , n printString b: nil ]
  "--- pipes (the clipboard of the Wayland compositor): reads and writes that never wait"
  "a new pipe: {read end. write end}"
  Descriptor class >> pipe [
    | st r |
    st := self check: (self sys: 'pipe' b: nil) doing: 'pipe'.
    r := self handle: st.
    ^{r. self handle: self fetch asNumber}
  ]
  "at most max bytes waiting in a pipe: '' once every writer is gone, nil when nothing waits yet"
  readSome: max [
    | st |
    closed ifTrue: [^(DescriptorError new) code: 9; signal: 'pread: descriptor closed'].
    st := Descriptor sys: 'pread ' , hs , ' ' , max printString b: nil.
    st = -11 ifTrue: [^nil].
    Descriptor check: st doing: 'pread'.
    st = 0 ifTrue: [^''].
    ^Descriptor fetch
  ]
  "how many bytes of aString a pipe took (0 when it is full; at most 4096 at once)"
  writeSome: aString [
    | st |
    aString isEmpty ifTrue: [^0].
    closed ifTrue: [^(DescriptorError new) code: 9; signal: 'pwrite: descriptor closed'].
    st := Descriptor sys: 'pwrite ' , hs b: aString.
    st = -11 ifTrue: [^0].
    ^Descriptor check: st doing: 'pwrite'
  ]
  close [
    closed ifFalse: [closed := true. Descriptor sys: 'close ' , hs b: nil]
  ]
  isClosed [ ^closed ]
  printOn: aStream [ aStream nextPutAll: 'Descriptor('; print: handle; nextPutAll: (closed ifTrue: [' closed)'] ifFalse: [')']) ]
]

Socket extend [
  "aString sent with descriptors attached to its first byte (Unix sockets only, at most 28)"
  send: aString fds: aCollection [
    | cmd st |
    closed ifTrue: [^NetError signal: 'send: socket closed'].
    cmd := aCollection inject: 'send ' , ids into: [:acc :d | acc , ' ' , d handleString].
    st := Descriptor sys: cmd b: aString.
    st < 0 ifTrue: [^(DescriptorError new) code: 0 - st; signal: 'send: error ' , (0 - st) printString].
    ^aString
  ]
  "descriptors received and not yet taken"
  fdCount [ closed ifTrue: [^0]. ^(Descriptor sys: 'count ' , ids b: nil) max: 0 ]
  "the next received descriptor (they come in the order they were sent), nil if none waits"
  nextFd [
    | st |
    closed ifTrue: [^nil].
    st := Descriptor sys: 'recv ' , ids b: nil.
    st = -11 ifTrue: [^nil].
    ^Descriptor handle: (Descriptor check: st doing: 'recv')
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay Error Fs Job Object Semaphore String TlsConfig TlsIdentity TlsServer TlsStream"
