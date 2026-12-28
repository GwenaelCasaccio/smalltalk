"Outils réseau 5 (épique #149, #143) : traceur des messages CapTP, comme dbg / seq_trace
 d'Erlang. Une sonde dans VatConnection (89-vatlink.st) : la variable de classe Tracer, nil quand
 la trace est coupée (un test par message, rien d'autre). Allumée (CapTracer start), chaque
 message du lien est noté dans un anneau borné :
   #send   envoi lointain (question q vers l'objet n du pair)      ici → pair
   #pipe   envoi à une promesse avant sa résolution (pipelining)   ici → pair
   #recv   message reçu du pair                                     pair → ici
   #answer réponse envoyée (résolue ou rompue)                      ici → pair
   #resolve réponse reçue : la promesse résolue ou rompue          pair → ici
   #up #down pair vu, pair perdu (NetWatch)
 Chaque entrée : {numéro. horloge en ms. genre. connexion. question. sélecteur. résumé des
 arguments. cause}. La cause d'un envoi est le message reçu dont le traitement l'a fait (même
 processus du vat) ; celle d'une réponse, la question. Les arguments ne sont montrés que par leur
 forme et leur taille, sauf showValues: true (secrets)."

Object subclass: CapTracer [
  | ring size next count running showValues pending names lock |
  CapTracer class >> new [ ^self basicNew init: 512 ]
  CapTracer class >> capacity: n [ ^self basicNew init: n ]
  init: n [
    size := n max: 8. ring := Array new: size. next := 0. count := 0. running := false. showValues := false.
    pending := Dictionary new. names := IdentityDictionary new. lock := Semaphore forMutualExclusion
  ]
  "--- arrêt et reprise : la sonde n'est posée que pendant la trace"
  start [ running := true. VatConnection tracer: self. NetWatch subscribe: self ]
  stop [ running := false. VatConnection tracer == self ifTrue: [VatConnection tracer: nil]. NetWatch unsubscribe: self ]
  isRunning [ ^running ]
  clear [ lock critical: [ring := Array new: size. next := 0. count := 0. pending := Dictionary new] ]
  showValues [ ^showValues ]
  "montrer les valeurs des arguments (demande explicite : ils peuvent porter des secrets)"
  showValues: aBoolean [ showValues := aBoolean ]
  capacity [ ^size ]
  "entrées gardées, de la plus ancienne à la plus récente"
  entries [
    ^lock critical: [| n r |
      n := count min: size.
      r := Array new: n.
      1 to: n do: [:i | r at: i put: (ring at: (next - n + i - 1) \\ size + 1)].
      r]
  ]
  "nombre d'entrées notées depuis le début (les plus anciennes sont sorties de l'anneau)"
  total [ ^count ]
  add: kind conn: c q: q selector: s summary: sum cause: cause [
    ^lock critical: [| e |
      count := count + 1.
      e := {count. Delay millisecondClock. kind. c. q. s. sum. cause}.
      ring at: next + 1 put: e.
      next := next + 1 \\ size.
      count]
  ]
  "--- sonde (VatConnection, sous Tracer notNil)"
  sent: msg on: aConnection [
    | id target |
    target := msg at: 3.
    id := self add: ((target isKindOf: Array) ifTrue: [#pipe] ifFalse: [#send]) conn: aConnection q: (msg at: 2)
      selector: (msg at: 4) summary: (self summarize: (msg at: 5)) cause: self currentCause.
    self remember: {aConnection. #q. msg at: 2} as: id
  ]
  received: m on: aConnection [
    | id |
    id := self add: #recv conn: aConnection q: (m at: 2) selector: (m at: 4) summary: (self summarize: (m at: 5)) cause: nil.
    self remember: {aConnection. #a. m at: 2} as: id.
    ^id
  ]
  answered: msg on: aConnection [
    self add: #answer conn: aConnection q: (msg at: 2) selector: ((msg at: 3) ifTrue: [#ok] ifFalse: [#broken])
      summary: (self summarize: {msg at: 4}) cause: (self forget: {aConnection. #a. msg at: 2})
  ]
  resolved: m on: aConnection [
    self add: #resolve conn: aConnection q: (m at: 2) selector: ((m at: 3) ifTrue: [#ok] ifFalse: [#broken])
      summary: (self summarize: {m at: 4}) cause: (self forget: {aConnection. #q. m at: 2})
  ]
  remember: aKey as: id [
    lock critical: [
      pending at: aKey put: id.
      pending size > (size * 2) ifTrue: [pending := Dictionary new]]
  ]
  forget: aKey [ ^lock critical: [pending removeKey: aKey ifAbsent: [nil]] ]
  "pairs vus et perdus"
  netEvent: e [
    (#(#peerUp #peerDown) includes: e kind) ifFalse: [^self].
    self add: (e kind == #peerUp ifTrue: [#up] ifFalse: [#down]) conn: (e source channel ifNotNil: [:ch | ch connectionOrNil]) q: nil
      selector: nil summary: (e kind == #peerUp ifTrue: [''] ifFalse: [e detail displayString]) cause: nil.
    e source channel isNil ifFalse: [e source channel connectionOrNil ifNotNil: [:c | names at: c put: e source remoteName]]
  ]
  "--- causalité : les envois faits pendant le traitement d'un message reçu ont pour cause ce message"
  currentCause [ ^Process active environment at: #capTraceCause ifAbsent: [nil] ]
  cause: id during: aBlock [
    | env old |
    env := Process active environment.
    old := env at: #capTraceCause ifAbsent: [nil].
    env at: #capTraceCause put: id.
    ^aBlock ensure: [old isNil ifTrue: [env removeKey: #capTraceCause ifAbsent: [nil]] ifFalse: [env at: #capTraceCause put: old]]
  ]
  "--- résumé des arguments (déjà codés pour le lien : jamais de message à un objet lointain)"
  summarize: encodedArgs [
    | w |
    (encodedArgs isKindOf: Array) ifFalse: [^''].
    w := WriteStream on: String new.
    encodedArgs do: [:a | w nextPutAll: (self describe: a)] separatedBy: [w nextPutAll: ', '].
    ^w contents
  ]
  describe: a [
    | s |
    showValues ifTrue: [s := a printString. ^s size > 40 ifTrue: [(s copyFrom: 1 to: 40) , '…'] ifFalse: [s]].
    a isNil ifTrue: [^'nil'].
    a isSymbol ifTrue: [^'Symbol'].
    a isString ifTrue: [^'String(' , a size printString , ')'].
    (a isKindOf: Array) ifTrue: [
      (a notEmpty and: [a first isSymbol]) ifTrue: [^'<' , a first , '>'].
      ^'Array(' , a size printString , ')'].
    ^a class name
  ]
  "--- affichage"
  "nom du pair d'une connexion (son nœud), ou une description"
  nameOf: aConnection [
    aConnection isNil ifTrue: [^'?'].
    ^names at: aConnection ifAbsent: [| n |
      n := nil.
      NetWatch nodes do: [:node | node peers do: [:p |
        (p channel notNil and: [p channel connectionOrNil == aConnection]) ifTrue: [n := p remoteName]]].
      n isNil ifTrue: [n := 'lien ' , aConnection identityHash printString] ifFalse: [names at: aConnection put: n].
      n]
  ]
  "entrées retenues par un filtre : pair (nom), sélecteur, question, chaîne de causalité (numéro)"
  select: entries peer: aName selector: aSelector question: q chain: id [
    | chain |
    chain := id isNil ifTrue: [nil] ifFalse: [Set with: id].
    ^entries select: [:e |
      (chain isNil or: [(chain includes: (e at: 1)) or: [(e at: 8) notNil and: [(chain includes: (e at: 8)) and: [chain add: (e at: 1). true]]]])
        and: [(aName isNil or: [(self nameOf: (e at: 4)) = aName])
        and: [(aSelector isNil or: [(e at: 6) printString = aSelector printString or: [((e at: 6) ifNil: ['']) asString = aSelector asString]])
        and: [q isNil or: [(e at: 5) = q]]]]]
  ]
  "diagramme de séquence en texte : une colonne par participant (ici, puis les pairs)"
  diagramOf: entries [
    | cols w lane |
    cols := OrderedCollection with: 'ici'.
    entries do: [:e | | n | n := self nameOf: (e at: 4). (cols includes: n) ifFalse: [cols add: n]].
    lane := 18.
    w := WriteStream on: String new.
    w nextPutAll: (self pad: '' to: 12).
    cols do: [:c | w nextPutAll: (self pad: c to: lane)].
    w nl.
    entries do: [:e | w nextPutAll: (self rowOf: e columns: cols lane: lane); nl].
    ^w contents
  ]
  rowOf: e columns: cols lane: lane [
    | cells from to kind label w peer |
    kind := e at: 3.
    peer := (cols indexOf: (self nameOf: (e at: 4))) max: 1.
    cells := Array new: cols size * lane withAll: ' '.
    1 to: cols size do: [:i | cells at: (i - 1) * lane + 1 put: '│'].
    (#(#send #pipe #answer) includes: kind) ifTrue: [from := 1. to := peer].
    (#(#recv #resolve) includes: kind) ifTrue: [from := peer. to := 1].
    label := self labelOf: e.
    from isNil
      ifTrue: [cells at: (peer - 1) * lane + 1 put: (kind == #down ifTrue: ['✕'] ifFalse: ['●'])]
      ifFalse: [| a b |
        a := (from min: to) - 1 * lane + 1. b := (from max: to) - 1 * lane + 1.
        a + 1 to: b - 1 do: [:k | cells at: k put: (kind == #pipe ifTrue: ['┄'] ifFalse: ['─'])].
        from < to ifTrue: [cells at: b - 1 put: '▶'] ifFalse: [cells at: a + 1 put: '◀']].
    w := WriteStream on: String new.
    w nextPutAll: (self pad: '#' , (e at: 1) printString to: 6); nextPutAll: (self pad: ((e at: 2) \\ 100000) printString to: 6).
    cells do: [:c | w nextPutAll: c].
    w nextPutAll: ' '; nextPutAll: label.
    ^w contents
  ]
  labelOf: e [
    | k w |
    k := e at: 3.
    w := WriteStream on: String new.
    k == #send ifTrue: [w nextPutAll: (e at: 6) asString; nextPutAll: ' q'; print: (e at: 5)].
    k == #pipe ifTrue: [w nextPutAll: (e at: 6) asString; nextPutAll: ' (à la promesse) q'; print: (e at: 5)].
    k == #recv ifTrue: [w nextPutAll: (e at: 6) asString; nextPutAll: ' q'; print: (e at: 5)].
    k == #answer ifTrue: [w nextPutAll: 'réponse q'; print: (e at: 5); nextPutAll: ((e at: 6) == #ok ifTrue: [' résolue'] ifFalse: [' rompue'])].
    k == #resolve ifTrue: [w nextPutAll: 'q'; print: (e at: 5); nextPutAll: ((e at: 6) == #ok ifTrue: [' résolue'] ifFalse: [' rompue'])].
    k == #up ifTrue: [w nextPutAll: 'pair vu'].
    k == #down ifTrue: [w nextPutAll: 'pair perdu ('; nextPutAll: (e at: 7); nextPut: $)].
    ((#(#send #pipe #recv #answer #resolve) includes: k) and: [(e at: 7) notEmpty]) ifTrue: [w nextPutAll: ' ('; nextPutAll: (e at: 7); nextPut: $)].
    (e at: 8) isNil ifFalse: [w nextPutAll: ' ← #'; print: (e at: 8)].
    ^w contents
  ]
  pad: aString to: n [
    | c |
    c := Utf8 columnsOf: aString.
    ^c >= n ifTrue: [aString , ' '] ifFalse: [aString , (String new: n - c withAll: $ )]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Delay Dictionary IdentityDictionary NetWatch Object OrderedCollection Process Semaphore Set String Utf8
  VatConnection WriteStream"
