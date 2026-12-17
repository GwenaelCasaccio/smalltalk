"Base objet serveur, étape 10 (#294) : application web servie par plusieurs gems sur une même
 base (code de l'application déployé dans la base), requêtes non fiables refusées sans déranger
 de gem, moniteur du coordinateur, des gems et du serveur."
Object subclass: WebNotes [
  WebNotes class >> respond: db method: m path: p body: b [
    p = '/notes' ifTrue: [
      m = 'GET' ifTrue: [| w |
        w := WriteStream on: String new.
        (db at: #notes) do: [:n | w nextPutAll: n; nextPut: (Character value: 10)].
        ^{200. 'text/plain'. w contents}].
      m = 'POST' ifTrue: [(db at: #notes) add: b. ^{201. 'text/plain'. (db at: #notes) size printString}].
      ^{405. 'text/plain'. 'no'}].
    p = '/gem' ifTrue: [^{200. 'text/plain'. DbGem current number printString}].
    p = '/boom' ifTrue: [^1 / 0].
    p = '/bad' ifTrue: [^#oops].
    ^{404. 'text/plain'. 'not found: ' , p}
  ]
]

Eval [
  | stone db pool web port get post raw crlf gems done |
  Processor timeSlice: 0.
  VmWorld makeTemplate.
  crlf := String with: (Character value: 13) with: (Character value: 10).
  raw := [:text | | s r chunk |
    s := Socket connectTo: '127.0.0.1' port: port.
    s send: text.
    r := ''.
    [(chunk := s receive) isEmpty] whileFalse: [r := r , chunk].
    s close.
    r].
  get := [:path | raw value: 'GET ' , path , ' HTTP/1.1' , crlf , 'Host: x' , crlf , crlf].
  post := [:path :body | raw value: 'POST ' , path , ' HTTP/1.1' , crlf , 'Content-Length: ' , body size printString , crlf , crlf , body].
  stone := DbStone on: '/web'.
  db := ObjectDB connect: stone access.
  db transaction: [db at: #notes put: OrderedCollection new].
  db deploy: WebNotes.
  pool := DbGemPool on: stone size: 2.
  web := DbWebServer on: pool app: 'WebNotes'.
  web timeoutMs: 500.
  port := web listenOn: 47561.
  (port = 47561) printNl.
  (post value: '/notes' value: 'première') printNl.
  (post value: '/notes' value: 'l''autre') printNl.
  (get value: '/notes') printNl.
  (get value: '/missing') printNl.
  (raw value: 'HEAD /notes HTTP/1.1' , crlf , crlf) printNl.
  "les deux gems servent"
  gems := Set new.
  done := Semaphore new.
  1 to: 6 do: [:i | [[| r | r := get value: '/gem'. gems add: (r copyFrom: (r indexOfSubstring: crlf , crlf) + 4 to: r size)]
    on: Error do: [:e | gems add: e messageText].
    done signal] fork].
  6 timesRepeat: [done wait].
  gems asSortedCollection asArray printNl.
  "erreurs de l'application"
  ((get value: '/boom') copyFrom: 1 to: 34) printNl.
  ((get value: '/bad') copyFrom: 1 to: 34) printNl.
  "requêtes non fiables : refusées sans gem"
  pool served printNl.
  ((raw value: 'BREW /notes HTTP/1.1' , crlf , crlf) copyFrom: 1 to: 30) printNl.
  ((raw value: 'GET notes HTTP/1.1' , crlf , crlf) copyFrom: 1 to: 24) printNl.
  ((raw value: 'GET /notes' , crlf , crlf) copyFrom: 1 to: 24) printNl.
  ((raw value: 'POST /notes HTTP/1.1' , crlf , 'Content-Length: 99999999' , crlf , crlf) copyFrom: 1 to: 30) printNl.
  ((raw value: 'POST /notes HTTP/1.1' , crlf , 'Content-Length: -1' , crlf , crlf) copyFrom: 1 to: 24) printNl.
  ((raw value: 'POST /notes HTTP/1.1' , crlf , 'Transfer-Encoding: chunked' , crlf , crlf) copyFrom: 1 to: 24) printNl.
  ((raw value: 'GET /notes HTTP/1.1' , crlf , 'X: ' , (String new: 20000 withAll: $a) , crlf , crlf) copyFrom: 1 to: 30) printNl.
  ((raw value: 'POST /notes HTTP/1.1' , crlf , 'Content-Length: 10' , crlf , crlf , 'abc') copyFrom: 1 to: 24) printNl.
  ((raw value: 'GET /notes HTTP/1.1' , crlf , 'bad header' , crlf , crlf) copyFrom: 1 to: 24) printNl.
  (raw value: '') printNl.
  pool served printNl.
  "ce que les gems ont écrit est dans la base"
  db begin. (db at: #notes) asArray printNl. db abort.
  "moniteur"
  (stone monitor statAt: 'commits servis') printNl.
  (stone monitor statAt: 'clients') printNl.
  (pool monitor statAt: 'gems') printNl.
  (web monitor statAt: 'réponses') printNl.
  (web monitor statAt: 'erreurs') printNl.
  ((Smalltalk at: 'odb') monitor collect: [:r | r title]) printNl.
  web close.
  pool close.
  db close.
  stone close
]
