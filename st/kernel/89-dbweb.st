"Base objet serveur, étape 10 (#294) : moniteur du coordinateur et des gems, applications web
 servies par les gems.

 stone monitor / pool monitor / server monitor     DbReport (clients, bail, file, commits, conflits,
                                                   verrous, résumés gardés ; gems libres, requêtes ;
                                                   connexions, réponses, erreurs)
 odb monitor                                       ceux de cette VM (shell, bureau)
 DbWebServer on: pool app: 'Classe'                serveur HTTP/1.1 (une requête par connexion) :
 server listenOn: port                             chaque requête est faite par une gem libre,
 server listenOn: port host: h config: tlsConfig   (HTTPS, TLS in the image, client certificates)
                                                   Classe respond: db method: m path: p body: b
                                                   rend {statut. type. corps} ; GET et HEAD en
                                                   lecture (read:), le reste dans une transaction
                                                   (run:) ; la classe est d'ordinaire du code de la
                                                   base (db deploy:, 89-dbcode.st)

 Requête non fiable (réseau) : en-tête au plus 16 Ko, 100 lignes, corps au plus 1 Mo (Content-Length
 seul, pas de découpage chunked), sinon 400, 413 ou 431 sans déranger de gem ; une erreur de la
 gem ou une réponse mal formée : 500."

DbLockTable extend [
  "{oids verrouillés. demandes en attente}"
  counts [ ^mutex critical: [{held size. waiting size}] ]
]

DbStone extend [
  monitor [
    | r l |
    r := DbReport title: 'coordinateur ' , db directory.
    mutex critical: [
      r stat: 'dernier commit' put: db lastCommit.
      r stat: 'commits servis' put: (stats at: #commits ifAbsent: [0]).
      r stat: 'conflits' put: (stats at: #conflicts ifAbsent: [0]).
      r stat: 'clients' put: clients size.
      r stat: 'bail tenu par' put: (holder isNil ifTrue: ['personne'] ifFalse: [holder printString]).
      r stat: 'file du bail' put: queue size.
      r stat: 'abonnés' put: subscribers size.
      r stat: 'résumés gardés' put: recent size.
      l := locks counts.
      r stat: 'objets verrouillés' put: (l at: 1).
      r stat: 'attentes de verrous' put: (l at: 2).
      r stat: 'droits' put: (security isNil ifTrue: ['inactifs'] ifFalse: [security users size printString , ' utilisateurs']).
      closed == true ifTrue: [r note: 'fermé']].
    ^r
  ]
  noteStat: aSymbol [ stats at: aSymbol put: (stats at: aSymbol ifAbsent: [0]) + 1 ]
]

DbGemPool extend [
  monitor [
    | r |
    r := DbReport title: 'gems'.
    r stat: 'gems' put: self size.
    r stat: 'libres' put: free size.
    r stat: 'requêtes servies' put: served.
    r stat: 'gems remplacées' put: (made - self size max: 0).
    ^r
  ]
]

Object subclass: DbWebServer [
  | pool app server process running served errors open timeoutMs |
  DbWebServer class >> on: aPool app: aClassName [ ^self new setPool: aPool app: aClassName ]
  DbWebServer class >> maxHead [ ^16384 ]
  DbWebServer class >> maxBody [ ^1048576 ]
  setPool: aPool app: aClassName [
    (aClassName isString and: [aClassName notEmpty and: [aClassName first isUppercase and: [aClassName allSatisfy: [:c | c isLetter or: [c isDigit]]]]])
      ifFalse: [^DbError signal: 'db: bad application class name'].
    pool := aPool. app := aClassName.
    served := 0. errors := 0. open := 0.
    timeoutMs := 10000
  ]
  "délai de lecture d'une requête (un client qui n'envoie pas tout : 408)"
  timeoutMs: ms [ timeoutMs := ms ]
  "ce qui est arrivé, au plus n octets de plus ('' à la fin) ; DbWebError 408 après le délai"
  receive: aSocket upTo: n deadline: end [
    (aSocket waitUntil: [aSocket pull: n. aSocket buffered > 0 or: [aSocket ended]] timeoutMs: (end - Delay millisecondClock max: 1))
      ifFalse: [^DbWebError status: 408 signal: 'request timeout'].
    ^aSocket take: (n min: aSocket buffered)
  ]
  "écoute (127.0.0.1) ; rend le port"
  listenOn: port [ ^self listenOn: port host: '127.0.0.1' ]
  listenOn: port host: host [ ^self listen: (ServerSocket listenOn: port host: host options: '') ]
  "HTTPS (TLS in the image, epic #587 step 8): aTlsConfig's identity, and with
   requireClientCertificate: only clients whose certificate the trust accepts are served"
  listenOn: port host: host config: aTlsConfig [
    aTlsConfig alpn: #('http/1.1').
    ^self listen: (TlsServer on: (ServerSocket listenOn: port host: host options: '') config: aTlsConfig)
  ]
  "serves the connections of aServerSocket (or a TlsServer); answers the port"
  listen: aServerSocket [
    server := aServerSocket.
    running := true.
    process := [[running] whileTrue: [| s |
      s := server accept.
      s isNil ifTrue: [running := false] ifFalse: [self spawn: s]]] newProcess.
    process name: 'web ' , app.
    process resume.
    ^server port
  ]
  "une connexion, un processus (dans une méthode à part : s, variable de la boucle en ligne, est
   la même à chaque tour)"
  spawn: aSocket [ [self serve: aSocket] fork ]
  port [ ^server isNil ifTrue: [nil] ifFalse: [server port] ]
  close [ running := false. server isNil ifFalse: [server close] ]
  served [ ^served ]
  errors [ ^errors ]
  monitor [
    | r |
    r := DbReport title: 'serveur web ' , app.
    r stat: 'port' put: self port.
    r stat: 'connexions ouvertes' put: open.
    r stat: 'réponses' put: served.
    r stat: 'erreurs' put: errors.
    ^r
  ]
  serve: aSocket [
    | resp |
    "HTTPS: a failed handshake (no client certificate, a wrong one) is not a request"
    (aSocket isKindOf: TlsStream) ifTrue: [
      [aSocket waitConnectedMs: timeoutMs] on: TlsError do: [:e | ^aSocket close]].
    open := open + 1.
    [resp := [self respondTo: (self readRequest: aSocket)] on: Error do: [:e | e return: (self errorResponse: e)].
     (resp at: 1) >= 500 ifTrue: [errors := errors + 1].
     served := served + 1.
     [aSocket send: (self render: resp)] on: Error do: [:e | nil]]
      ensure: [open := open - 1. aSocket close]
  ]
  "réponse d'une erreur : celles du format (DbWebError) ont leur statut, les autres 500"
  errorResponse: anError [
    (anError isKindOf: DbWebError) ifTrue: [^{anError status. 'text/plain'. anError messageText}].
    ^{500. 'text/plain'. 'internal error'}
  ]
  "{méthode. chemin. en-têtes. corps}"
  readRequest: aSocket [
    | head i lines line parts headers n body crlf end |
    end := Delay millisecondClock + timeoutMs.
    crlf := String with: (Character value: 13) with: (Character value: 10).
    head := ''.
    [(i := head indexOfSubstring: crlf , crlf) = 0] whileTrue: [| chunk |
      head size > DbWebServer maxHead ifTrue: [^DbWebError status: 431 signal: 'header too large'].
      chunk := self receive: aSocket upTo: 4096 deadline: end.
      chunk isEmpty ifTrue: [^DbWebError status: 400 signal: 'incomplete request'].
      head := head , chunk].
    i > DbWebServer maxHead ifTrue: [^DbWebError status: 431 signal: 'header too large'].
    body := head copyFrom: i + 4 to: head size.
    head := head copyFrom: 1 to: i - 1.
    lines := (head splitOn: (Character value: 10)) collect: [:l |
      (l notEmpty and: [l last value = 13]) ifTrue: [l copyFrom: 1 to: l size - 1] ifFalse: [l]].
    lines size > 100 ifTrue: [^DbWebError status: 431 signal: 'too many header lines'].
    parts := lines first splitOn: $ .
    (parts size = 3 and: [(parts at: 3) startsWith: 'HTTP/1.']) ifFalse: [^DbWebError status: 400 signal: 'bad request line'].
    (#('GET' 'HEAD' 'POST' 'PUT' 'DELETE') includes: (parts at: 1)) ifFalse: [^DbWebError status: 405 signal: 'method not allowed'].
    ((parts at: 2) notEmpty and: [(parts at: 2) first = $/]) ifFalse: [^DbWebError status: 400 signal: 'bad path'].
    headers := Dictionary new.
    2 to: lines size do: [:k | | c |
      line := lines at: k.
      c := line indexOf: $:.
      c < 2 ifTrue: [^DbWebError status: 400 signal: 'bad header'].
      headers at: (line copyFrom: 1 to: c - 1) asLowercase put: (line copyFrom: c + 1 to: line size) trimSeparators].
    (headers includesKey: 'transfer-encoding') ifTrue: [^DbWebError status: 400 signal: 'chunked bodies are not supported'].
    n := headers at: 'content-length' ifAbsent: ['0'].
    (n notEmpty and: [n size <= 9 and: [n allSatisfy: [:c | c isDigit]]]) ifFalse: [^DbWebError status: 400 signal: 'bad content length'].
    n := n asInteger.
    n > DbWebServer maxBody ifTrue: [^DbWebError status: 413 signal: 'body too large'].
    body size > n ifTrue: [^DbWebError status: 400 signal: 'body longer than its length'].
    [body size < n] whileTrue: [| rest |
      rest := self receive: aSocket upTo: n - body size deadline: end.
      rest isEmpty ifTrue: [^DbWebError status: 400 signal: 'incomplete body'].
      body := body , rest].
    ^{parts at: 1. parts at: 2. headers. body}
  ]
  "réponse de l'application, faite par une gem : {statut. type. corps}"
  respondTo: aRequest [
    | m src r |
    m := aRequest at: 1.
    "HEAD : la réponse de GET, sans le corps"
    src := '[:db | ' , app , ' respond: db method: ' , (m = 'HEAD' ifTrue: ['GET'] ifFalse: [m]) quotedLiteral , ' path: ' , (aRequest at: 2) quotedLiteral
      , ' body: ' , (aRequest at: 4) quotedLiteral , ']'.
    r := (m = 'GET' or: [m = 'HEAD']) ifTrue: [pool read: src] ifFalse: [pool run: src].
    ((r isArray and: [r size = 3]) and: [((r at: 1) isInteger and: [(r at: 1) between: 100 and: 599])
      and: [(r at: 2) isString and: [(r at: 3) isString]]]) ifFalse: [^{500. 'text/plain'. 'bad response from the application'}].
    m = 'HEAD' ifTrue: [^{r at: 1. r at: 2. ''. (r at: 3) size}].
    ^r
  ]
  render: aResponse [
    | w crlf |
    crlf := String with: (Character value: 13) with: (Character value: 10).
    w := WriteStream on: String new.
    w nextPutAll: 'HTTP/1.1 '; print: (aResponse at: 1); nextPut: $ ; nextPutAll: (self reasonOf: (aResponse at: 1)); nextPutAll: crlf.
    w nextPutAll: 'Content-Type: '; nextPutAll: (aResponse at: 2); nextPutAll: crlf.
    "HEAD : la longueur du corps de GET"
    w nextPutAll: 'Content-Length: '; print: (aResponse size = 4 ifTrue: [aResponse at: 4] ifFalse: [(aResponse at: 3) size]); nextPutAll: crlf.
    w nextPutAll: 'Connection: close'; nextPutAll: crlf; nextPutAll: crlf.
    w nextPutAll: (aResponse at: 3).
    ^w contents
  ]
  reasonOf: aStatus [
    | e |
    e := #(#(200 'OK') #(201 'Created') #(204 'No Content') #(303 'See Other') #(400 'Bad Request') #(403 'Forbidden')
      #(404 'Not Found') #(405 'Method Not Allowed') #(408 'Request Timeout') #(409 'Conflict') #(413 'Content Too Large')
      #(431 'Request Header Fields Too Large') #(500 'Internal Server Error'))
        detect: [:a | (a at: 1) = aStatus] ifNone: [nil].
    ^e isNil ifTrue: ['Status'] ifFalse: [e at: 2]
  ]
  printOn: aStream [ aStream nextPutAll: 'DbWebServer('; nextPutAll: app; nextPutAll: ', port '; print: self port; nextPut: $) ]
]

"erreur du format d'une requête HTTP : son statut"
Error subclass: DbWebError [
  | status |
  DbWebError class >> status: n signal: aString [ ^self new status: n; signal: aString ]
  status [ ^status ]
  status: n [ status := n ]
]

OdbCommand extend [
  "coordinateurs, groupes de gems et serveurs web de cette VM"
  monitor [
    | r |
    r := OrderedCollection new.
    (DbStone allInstances reject: [:s | s isClosed]) do: [:s | r add: s monitor].
    DbGemPool allInstances do: [:p | r add: p monitor].
    DbWebServer allInstances do: [:w | w port isNil ifFalse: [r add: w monitor]].
    r isEmpty ifTrue: [^'odb: no coordinator in this VM'].
    ^r size = 1 ifTrue: [r first] ifFalse: [r asArray]
  ]
]
"requires: Array Character DbError DbGemPool DbLockTable DbReport DbStone Delay Dictionary Error Object OdbCommand OrderedCollection ServerSocket String TlsError TlsServer TlsStream WriteStream"
