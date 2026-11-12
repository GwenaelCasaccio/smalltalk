"Sockets (réseau simulé de MemFs) : serveur, clients, lignes, plusieurs connexions servies par des
 processus, fin, refus, TLS (épingle), cryptographie"
Eval [
  | srv c s got server clients r fp nl |
  nl := String with: (Character value: 10).
  Processor timeSlice: 0.
  "--- un serveur, un client"
  srv := ServerSocket listenOn: 7000.
  srv port printNl.
  c := Socket connectTo: 'localhost' port: 7000.
  c waitConnected.
  c isConnected printNl.
  s := srv accept.
  s isConnected printNl.
  c send: 'bonjour'.
  s receive printNl.
  s sendLine: 'ligne un'.
  s send: 'ligne deux' , (String with: (Character value: 13)) , nl , 'fin sans saut'.
  c nextLine printNl.
  c nextLine printNl.
  (c receive: 3) printNl.
  c receiveAvailable printNl.
  "fin : le pair ferme, la lecture rend ce qui reste puis nil / ''"
  s send: 'dernier'.
  s close.
  c nextLine printNl.
  c nextLine printNl.
  c atEnd printNl.
  c receive printNl.
  ([c send: 'x'. #envoye] on: NetError do: [:e | e messageText]) printNl.
  c close.
  ([c send: 'x'] on: NetError do: [:e | e messageText]) printNl.

  "--- plusieurs clients servis chacun par un processus (écho en majuscules)"
  server := [[(s := srv accept) notNil] whileTrue: [
      [:k | [| l | [(l := k nextLine) notNil] whileTrue: [k sendLine: l asUppercase]. k close] fork] value: s]] fork.
  clients := (1 to: 3) collect: [:i | (Socket connectTo: '127.0.0.1' port: 7000) waitConnected; yourself].
  clients doWithIndex: [:k :i | k sendLine: 'client ' , i printString].
  (clients collect: [:k | k nextLine]) printNl.
  clients do: [:k | k close].
  srv close.
  srv accept printNl.
  "--- erreurs : refus, port déjà pris, adresse invalide"
  ([(Socket connectTo: 'localhost' port: 7999) waitConnected] on: NetError do: [:e | e messageText]) printNl.
  srv := ServerSocket listenOn: 7001.
  ([ServerSocket listenOn: 7001] on: NetError do: [:e | e messageText]) printNl.
  ([Socket connectTo: 'sans-port' port: nil] on: Error do: [:e | #refuse]) printNl.

  "--- TLS : empreinte vue sans épingle, épingle juste, épingle fausse, serveur en clair"
  srv close.
  Crypto newCertificateIn: '/certs' hosts: 'localhost'.
  srv := ServerSocket tlsOn: 7002 host: '0.0.0.0' cert: '/certs/cert.pem' key: '/certs/key.pem'.
  fp := srv fingerprint.
  fp size printNl.
  c := (Socket tlsTo: 'localhost' port: 7002 pin: nil) waitConnected; yourself.
  (c fingerprint = fp) printNl.
  c close.
  "sa connexion côté serveur : finie"
  srv accept atEnd printNl.
  c := (Socket tlsTo: 'localhost' port: 7002 pin: fp) waitConnected; yourself.
  c isConnected printNl.
  s := srv accept.
  c send: 'secret'.
  s receive printNl.
  ([(Socket tlsTo: 'localhost' port: 7002 pin: (String new: 64 withAll: $0)) waitConnected] on: NetError do: [:e | (e messageText indexOfSubstring: 'fingerprint mismatch') > 0]) printNl.
  srv close.
  srv := ServerSocket listenOn: 7003.
  ([(Socket tlsTo: 'localhost' port: 7003 pin: nil) waitConnected] on: NetError do: [:e | e messageText]) printNl.
  srv close.

  "--- cryptographie"
  (Crypto sha256: 'abc') printNl.
  (Crypto pbkdf2: 'password' salt: '73616c74' iterations: 1) printNl.
  r := Crypto randomHex: 16.
  (r size = 32 and: [r ~= (Crypto randomHex: 16)]) printNl.
  (Crypto constantTimeEquals: 'abc' with: 'abc') printNl.
  (Crypto constantTimeEquals: 'abc' with: 'abd') printNl.
  (Crypto constantTimeEquals: 'abc' with: 'ab') printNl
]
