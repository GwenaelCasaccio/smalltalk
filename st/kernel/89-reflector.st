"Réflecteur des VM répliquées (plan Croquet, étape 3 ; docs/journal/croquet.md) : il ne connaît
 pas l'état du modèle ; pour chaque salle, il numérote et date les entrées de ses participants et
 les renvoie à tous, dans le même ordre ; quand rien ne se passe, il envoie des tops (l'heure
 avance). Le même protocole est servi par le relais de la page (wasm/relay.mjs, adresse
 reflector:SALLE).

 Protocole : des trames Framing (longueur sur 4 octets, 256 Ko au plus), dont le premier octet dit
 la sorte ; nombres sur 8 (heure en µs, numéro) ou 4 octets (participant), grand-boutistes.
   participant → réflecteur : J salle (1 à 128 octets ; la première et une seule fois), S données,
     P destinataire données (envoi direct, étape 4 : instantané pour un arrivant)
   réflecteur → participant : W heure numéro-suivant participant nombre participants… (accueil :
     les présents dans l'ordre d'arrivée, lui compris, en dernier), M numéro heure participant
     données, A numéro heure participant (arrivée), D numéro heure participant (départ), T numéro
     heure (top), P expéditeur données (envoi direct : ni numéroté ni daté), E texte (erreur, puis fin)
 Les numéros se suivent sans trou dans une salle (M, A, D, T : tout le flot) ; l'heure ne recule
 jamais.

   r := Reflector new.  r listenOn: 7100.            (ou r attach: unTransport : salle en mémoire)
   c := ReflectorClient connect: 'hôte:7100' room: 'salle'.
   c onEvent: [:e | …].  c submit: 'octets'.  c send: 'octets' to: 2.  c close.
 Les événements rendus : #(#message n t p données) #(#arrived n t p) #(#departed n t p) #(#tick n t)
 #(#direct p données) #(#error texte) ; ReflectorFrame decode: les lit (ReflectorError sinon)."

WireError subclass: ReflectorError [ ]

Object subclass: ReflectorFrame [
  ReflectorFrame class >> u64: n [ ^self bytes: n count: 8 ]
  ReflectorFrame class >> u32: n [ ^self bytes: n count: 4 ]
  ReflectorFrame class >> bytes: n count: k [
    | s |
    s := String new: k.
    1 to: k do: [:i | s at: i put: (Character value: (n bitShift: (i - k) * 8) \\ 256)].
    ^s
  ]
  ReflectorFrame class >> join: aRoom [ ^'J' , aRoom ]
  ReflectorFrame class >> submit: aString [ ^'S' , aString ]
  ReflectorFrame class >> welcome: t seq: n id: p members: ids [
    | s |
    s := WriteStream on: (String new: 25 + (4 * ids size)).
    s nextPutAll: 'W'; nextPutAll: (self u64: t); nextPutAll: (self u64: n); nextPutAll: (self u32: p); nextPutAll: (self u32: ids size).
    ids do: [:i | s nextPutAll: (self u32: i)].
    ^s contents
  ]
  ReflectorFrame class >> direct: p data: aString [ ^'P' , (self u32: p) , aString ]
  ReflectorFrame class >> message: n time: t from: p data: aString [ ^'M' , (self u64: n) , (self u64: t) , (self u32: p) , aString ]
  ReflectorFrame class >> arrived: n time: t id: p [ ^'A' , (self u64: n) , (self u64: t) , (self u32: p) ]
  ReflectorFrame class >> departed: n time: t id: p [ ^'D' , (self u64: n) , (self u64: t) , (self u32: p) ]
  ReflectorFrame class >> tick: n time: t [ ^'T' , (self u64: n) , (self u64: t) ]
  ReflectorFrame class >> error: aString [ ^'E' , aString ]
  "nombre grand-boutiste de k octets à partir de i"
  ReflectorFrame class >> in: s at: i count: k [
    | n |
    n := 0.
    i to: i + k - 1 do: [:j | n := n * 256 + (s at: j) value].
    ^n
  ]
  "trame -> #(#join salle) #(#submit données) #(#welcome t n p k ids) #(#message n t p données)
   #(#arrived n t p) #(#departed n t p) #(#tick n t) #(#direct p données) #(#error texte) ;
   ReflectorError sinon"
  ReflectorFrame class >> decode: s [
    | k n |
    (s isString and: [s notEmpty]) ifFalse: [^ReflectorError signal: 'reflector: empty frame'].
    k := s first.
    n := s size.
    k = $J ifTrue: [
      (n between: 2 and: 129) ifFalse: [^ReflectorError signal: 'reflector: bad room'].
      ^{#join. s copyFrom: 2 to: n}].
    k = $S ifTrue: [^{#submit. s copyFrom: 2 to: n}].
    k = $E ifTrue: [^{#error. s copyFrom: 2 to: n}].
    k = $T ifTrue: [
      n = 17 ifFalse: [^ReflectorError signal: 'reflector: bad tick'].
      ^{#tick. self in: s at: 2 count: 8. self in: s at: 10 count: 8}].
    k = $W ifTrue: [| m |
      n >= 29 ifFalse: [^ReflectorError signal: 'reflector: bad welcome'].
      m := self in: s at: 22 count: 4.
      n = (25 + (4 * m)) ifFalse: [^ReflectorError signal: 'reflector: bad welcome'].
      ^{#welcome. self in: s at: 2 count: 8. self in: s at: 10 count: 8. self in: s at: 18 count: 4. m.
        (1 to: m) asArray collect: [:i | self in: s at: 22 + (4 * i) count: 4]}].
    k = $P ifTrue: [
      n >= 5 ifFalse: [^ReflectorError signal: 'reflector: bad direct'].
      ^{#direct. self in: s at: 2 count: 4. s copyFrom: 6 to: n}].
    (k = $A or: [k = $D]) ifTrue: [
      n = 21 ifFalse: [^ReflectorError signal: 'reflector: bad member event'].
      ^{k = $A ifTrue: [#arrived] ifFalse: [#departed]. self in: s at: 2 count: 8. self in: s at: 10 count: 8. self in: s at: 18 count: 4}].
    k = $M ifTrue: [
      n >= 21 ifFalse: [^ReflectorError signal: 'reflector: bad message'].
      ^{#message. self in: s at: 2 count: 8. self in: s at: 10 count: 8. self in: s at: 18 count: 4. s copyFrom: 22 to: n}].
    ^ReflectorError signal: 'reflector: unknown frame'
  ]
  "écriture d'un événement décodé (inverse de decode:)"
  ReflectorFrame class >> encode: e [
    | k |
    k := e first.
    k = #join ifTrue: [^self join: (e at: 2)].
    k = #submit ifTrue: [^self submit: (e at: 2)].
    k = #error ifTrue: [^self error: (e at: 2)].
    k = #tick ifTrue: [^self tick: (e at: 2) time: (e at: 3)].
    k = #welcome ifTrue: [^self welcome: (e at: 2) seq: (e at: 3) id: (e at: 4) members: (e at: 6)].
    k = #direct ifTrue: [^self direct: (e at: 2) data: (e at: 3)].
    k = #arrived ifTrue: [^self arrived: (e at: 2) time: (e at: 3) id: (e at: 4)].
    k = #departed ifTrue: [^self departed: (e at: 2) time: (e at: 3) id: (e at: 4)].
    k = #message ifTrue: [^self message: (e at: 2) time: (e at: 3) from: (e at: 4) data: (e at: 5)].
    ^ReflectorError signal: 'reflector: unknown event'
  ]
]

"un participant d'une salle, vu du réflecteur"
Object subclass: ReflectorMember [
  | id transport joined messages bytes |
  ReflectorMember class >> id: n transport: t [ ^self new setId: n transport: t ]
  setId: n transport: t [ id := n. transport := t. joined := 0. messages := 0. bytes := 0 ]
  id [ ^id ]
  transport [ ^transport ]
  "pour le tableau de bord (outils réseau, #146) : heure d'arrivée (µs), entrées soumises et leurs
   octets (jamais leur contenu)"
  joinedAt [ ^joined ]
  joinedAt: us [ joined := us ]
  messageCount [ ^messages ]
  byteCount [ ^bytes ]
  noteSubmit: n [ messages := messages + 1. bytes := bytes + n ]
  "déconnecte le participant : son transport fermé, le réflecteur le voit partir"
  disconnect [ transport close ]
  "faux si la trame n'a pas pu partir"
  send: aString [ ^[transport send: aString. true] on: Error do: [:e | false] ]
]

Object subclass: ReflectorRoom [
  | name reflector members seq last lastSent nextId lock messages bytes directs created |
  ReflectorRoom class >> named: aString reflector: aReflector [ ^self new setName: aString reflector: aReflector ]
  setName: aString reflector: aReflector [
    name := aString. reflector := aReflector. members := OrderedCollection new.
    seq := 0. last := 0. lastSent := 0. nextId := 0. lock := Semaphore forMutualExclusion.
    messages := 0. bytes := 0. directs := 0. created := reflector now
  ]
  "heure de création (µs)"
  createdAt [ ^created ]
  "ferme la salle : tous ses participants déconnectés (elle disparaît au départ du dernier)"
  closeAll [ self members do: [:m | m disconnect] ]
  name [ ^name ]
  members [ ^lock critical: [members asArray] ]
  isEmpty [ ^lock critical: [members isEmpty] ]
  seq [ ^seq ]
  "compteurs (outils réseau, #140) : entrées reçues et leurs octets, envois directs (jamais leur
   contenu, chiffré quand la salle a un secret) ; heure du dernier événement (µs)"
  messageCount [ ^messages ]
  byteCount [ ^bytes ]
  directCount [ ^directs ]
  lastTime [ ^last ]
  "heure de l'événement suivant (jamais en arrière)"
  stamp [ last := reflector now max: last. lastSent := last. ^last ]
  "à tous, dans l'ordre ; ceux qui ne reçoivent plus partent ensuite"
  broadcast: aString [
    | gone |
    gone := members reject: [:m | m send: aString].
    gone do: [:m | members remove: m ifAbsent: [nil]. m transport close].
    gone do: [:m | self departedLocked: m]
  ]
  departedLocked: aMember [
    seq := seq + 1.
    self broadcast: (ReflectorFrame departed: seq time: self stamp id: aMember id)
  ]
  "nouveau participant : accueil (heure, numéro de son arrivée), puis son arrivée à tous ; nil si
   la salle est pleine"
  join: aTransport [
    ^lock critical: [| m t |
      members size >= reflector maxMembers
        ifTrue: [nil]
        ifFalse: [
          nextId := nextId + 1.
          m := ReflectorMember id: nextId transport: aTransport.
          t := self stamp.
          m joinedAt: t.
          (m send: (ReflectorFrame welcome: t seq: seq + 1 id: m id members: ((members collect: [:x | x id]) add: m id; yourself) asArray))
            ifTrue: [
              members add: m.
              seq := seq + 1.
              self broadcast: (ReflectorFrame arrived: seq time: t id: m id)].
          m]]
  ]
  submit: aString from: aMember [
    lock critical: [
      (members includes: aMember) ifTrue: [
        seq := seq + 1.
        messages := messages + 1. bytes := bytes + aString size.
        aMember noteSubmit: aString size.
        self broadcast: (ReflectorFrame message: seq time: self stamp from: aMember id data: aString)]]
  ]
  "envoi direct au participant p de la salle (rien s'il n'y est plus)"
  direct: aString to: p from: aMember [
    lock critical: [| d |
      (members includes: aMember) ifTrue: [
        d := members detect: [:x | x id = p] ifNone: [nil].
        directs := directs + 1.
        d isNil ifFalse: [d send: (ReflectorFrame direct: aMember id data: aString)]]]
  ]
  leave: aMember [
    lock critical: [
      (members includes: aMember) ifTrue: [
        members remove: aMember.
        self departedLocked: aMember]]
  ]
  "un top si rien n'est parti depuis tickUs"
  tickAt: now every: tickUs [
    lock critical: [
      (members notEmpty and: [now - lastSent >= tickUs]) ifTrue: [
        seq := seq + 1.
        self broadcast: (ReflectorFrame tick: seq time: self stamp)]]
  ]
]

Object subclass: Reflector [
  | rooms lock tickMs maxMembers maxRooms servers ticker refused |
  Reflector class >> new [ ^NetWatch register: self basicNew init ]
  init [
    rooms := Dictionary new. lock := Semaphore forMutualExclusion. tickMs := 50.
    maxMembers := 64. maxRooms := 1000. servers := OrderedCollection new. refused := 0
  ]
  tickMs [ ^tickMs ]
  tickMs: n [ tickMs := n ]
  maxMembers [ ^maxMembers ]
  maxMembers: n [ maxMembers := n ]
  maxRooms: n [ maxRooms := n ]
  refusedCount [ ^refused ]
  isListening [ ^servers notEmpty ]
  maxRooms [ ^maxRooms ]
  "heure du réflecteur (µs)"
  now [ ^Delay clock ]
  rooms [ ^lock critical: [rooms values asArray] ]
  roomNamed: aString [ ^lock critical: [rooms at: aString ifAbsent: [nil]] ]
  "écoute : chaque connexion acceptée est un participant"
  listenOn: port [ ^self listenAddress: '0.0.0.0:' , port printString options: '' ]
  listenAddress: anAddress options: opts [
    | srv p |
    srv := ServerSocket listenAddress: anAddress options: opts.
    p := [| s | [(s := srv accept) notNil] whileTrue: [self attach: (RpcStreamTransport on: s)]] newProcess.
    p name: 'réflecteur : écoute'.
    p resume.
    servers add: srv.
    self startTicker.
    ^srv
  ]
  "un participant sur ce transport (send:, receive : nil à la fin, close), servi à part"
  attach: aTransport [
    self startTicker.
    ^[self serve: aTransport] fork
  ]
  startTicker [
    ticker isNil ifFalse: [^self].
    ticker := [[true] whileTrue: [
      (Delay forMilliseconds: tickMs) wait.
      self rooms do: [:r | r tickAt: self now every: tickMs * 1000]]] newProcess.
    ticker name: 'réflecteur : tops'.
    ticker resume
  ]
  refuse: aTransport with: aString [
    refused := refused + 1.
    [aTransport send: (ReflectorFrame error: aString)] on: Error do: [:e | nil].
    aTransport close
  ]
  serve: aTransport [
    | f e room m |
    f := aTransport receive.
    f isNil ifTrue: [^aTransport close].
    e := [ReflectorFrame decode: f] on: ReflectorError do: [:x | nil].
    (e notNil and: [e first = #join]) ifFalse: [^self refuse: aTransport with: 'join expected'].
    room := lock critical: [
      rooms at: (e at: 2) ifAbsent: [
        rooms size >= maxRooms ifTrue: [nil] ifFalse: [rooms at: (e at: 2) put: (ReflectorRoom named: (e at: 2) reflector: self)]]].
    room isNil ifTrue: [^self refuse: aTransport with: 'too many rooms'].
    m := room join: aTransport.
    m isNil ifTrue: [^self refuse: aTransport with: 'room full'].
    [(f := aTransport receive) notNil] whileTrue: [
      e := [ReflectorFrame decode: f] on: ReflectorError do: [:x | nil].
      (e notNil and: [e first = #submit or: [e first = #direct]])
        ifTrue: [e first = #submit
          ifTrue: [room submit: (e at: 2) from: m]
          ifFalse: [room direct: (e at: 3) to: (e at: 2) from: m]]
        ifFalse: [f := nil. room leave: m. ^self refuse: aTransport with: 'submit expected']].
    room leave: m.
    aTransport close.
    lock critical: [(room isEmpty and: [(rooms at: room name ifAbsent: [nil]) == room]) ifTrue: [rooms removeKey: room name]]
  ]
  close [
    servers do: [:s | s close].
    servers := OrderedCollection new.
    ticker isNil ifFalse: [ticker terminate. ticker := nil].
    self rooms do: [:r | r members do: [:m | m transport close]]
  ]
]

"un participant : rejoint une salle, soumet des entrées, reçoit les événements dans l'ordre"
Object subclass: ReflectorClient [
  | transport welcome handler reader ended lock |
  ReflectorClient class >> on: aTransport room: aRoom [ ^self new setTransport: aTransport room: aRoom ]
  ReflectorClient class >> connect: anAddress room: aRoom [ ^self connect: anAddress room: aRoom options: '' ]
  ReflectorClient class >> connect: anAddress room: aRoom options: opts [
    ^self on: (RpcStreamTransport connectAddress: anAddress options: opts timeoutMs: 30000) room: aRoom
  ]
  setTransport: aTransport room: aRoom [
    | f e |
    transport := aTransport. ended := false. lock := Semaphore forMutualExclusion.
    (aRoom size between: 1 and: 128) ifFalse: [^ReflectorError signal: 'reflector: bad room'].
    transport send: (ReflectorFrame join: aRoom).
    f := transport receive.
    f isNil ifTrue: [^ReflectorError signal: 'reflector: no welcome'].
    e := ReflectorFrame decode: f.
    e first = #error ifTrue: [transport close. ^ReflectorError signal: 'reflector: ' , (e at: 2)].
    e first = #welcome ifFalse: [transport close. ^ReflectorError signal: 'reflector: welcome expected'].
    welcome := e
  ]
  "#(#welcome heure numéro-suivant participant nombre présents)"
  welcome [ ^welcome ]
  "les participants présents à l'arrivée, dans l'ordre d'arrivée (lui compris, en dernier)"
  members [ ^welcome at: 6 ]
  time [ ^welcome at: 2 ]
  nextSeq [ ^welcome at: 3 ]
  id [ ^welcome at: 4 ]
  "les événements suivants, un à la fois, dans un processus à part ; #(#end) à la fin"
  onEvent: aBlock [
    handler := aBlock.
    reader := [| f e |
      [(f := transport receive) notNil and: [
        e := [ReflectorFrame decode: f] on: ReflectorError do: [:x | {#error. x messageText}].
        handler value: e.
        e first ~= #error]] whileTrue.
      ended := true.
      handler value: #(#end)] newProcess.
    reader name: 'réflecteur : lecteur'.
    reader resume
  ]
  isEnded [ ^ended ]
  submit: aString [ lock critical: [transport send: (ReflectorFrame submit: aString)] ]
  "envoi direct au participant p (ni numéroté ni daté ; perdu s'il est parti)"
  send: aString to: p [ lock critical: [transport send: (ReflectorFrame direct: p data: aString)] ]
  close [ transport close ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay Dictionary Error NetWatch Object OrderedCollection RpcStreamTransport
  Semaphore ServerSocket String WireError WriteStream"
