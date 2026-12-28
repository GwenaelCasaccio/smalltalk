"Croquet, étape 8 : discussion partagée, sans serveur. Les messages sont l'état d'un modèle de la
 réplique d'une session (SharedChatModel) ; chaque participant en a sa propre fenêtre
 (SharedChat). À la différence de la Discussion (99-chat*.st : un serveur qui garde comptes,
 salons et historique), rien n'est gardé ailleurs que dans les répliques : l'historique est celui de
 la session, et un arrivant le reçoit avec l'instantané."

"--- dans la réplique"
SharedModel subclass: SharedChatModel [
  | messages |
  SharedChatModel class >> inputs [ ^#(#say:as: #refresh) ]
  "messages gardés, longueur d'un message et d'un nom"
  SharedChatModel class >> keep [ ^500 ]
  SharedChatModel class >> maxText [ ^4096 ]
  SharedChatModel class >> maxName [ ^64 ]
  messages [ ^messages ifNil: [messages := OrderedCollection new] ]
  "un message : {participant. nom. texte. heure de la réplique (µs)}"
  say: aString as: aName [
    | m |
    ((aString isKindOf: String) and: [(aName isKindOf: String) and: [aString notEmpty]]) ifFalse: [^self].
    m := {participant. self cut: aName max: self class maxName. self cut: aString max: self class maxText. Replica now}.
    self messages addLast: m.
    self messages size > self class keep ifTrue: [self messages removeFirst].
    self publish: {#message} , m
  ]
  refresh [ self publish: {#history. self messages asArray. participant} ]
  "au plus n octets, sans couper un caractère"
  cut: aString max: n [
    | k |
    aString size <= n ifTrue: [^aString].
    k := n.
    [k > 0 and: [Utf8 isContinuation: (aString at: k + 1) value]] whileTrue: [k := k - 1].
    ^aString copyFrom: 1 to: k
  ]
]

"--- sur chaque hôte"
Application subclass: SharedChat [
  | link room name window log input lines |
  SharedChat class >> appName [ ^'Discussion partagée' ]
  SharedChat class >> appDescription [ ^'discuter à plusieurs, sans serveur : les messages sont l''état d''une session répliquée' ]
  SharedChat class >> appCategory [ ^'Réseau' ]
  "rejoint (ou crée) la salle aRoom du réflecteur anAddress, sous le nom aName"
  SharedChat class >> join: aRoom at: anAddress in: aDesktop as: aName [
    ^self runNew: [:app | app openIn: aDesktop room: aRoom address: anAddress name: aName] in: aDesktop
  ]
  openIn: aDesktop room: aRoom address: anAddress name: aName [
    | split |
    self attachTo: aDesktop.
    room := SharedModelView labelOf: aRoom.
    name := aName.
    lines := OrderedCollection new.
    log := TextView new.
    log readOnly: true.
    input := LineInput new.
    input onAccept: [:t | self say: t].
    split := SplitView vertical: (Array with: log with: input).
    split weights: #(1 -1).
    window := self open: split title: 'Discussion partagée : ' , room , ' (arrivée…)'.
    window onClose: [:w | self leave].
    window focusView: input.
    link := SharedModelView join: aRoom at: anAddress model: #SharedChatModel onEvent: [:e |
      e = #(#joined) ifTrue: [link do: #refresh with: #()] ifFalse: [self post: [self modelEvent: e]]].
    ^self
  ]
  link [ ^link ]
  "la session répliquée (moniteur de session), nil avant l'arrivée"
  sharedSession [ ^link isNil ifTrue: [nil] ifFalse: [link session] ]
  window [ ^window ]
  input [ ^input ]
  "lignes affichées (texte de chaque message)"
  lines [ ^lines ]
  isReady [ ^window title = ('Discussion partagée : ' , room) ]
  say: aString [
    aString isEmpty ifTrue: [^self].
    link isNil ifTrue: [^self].
    link do: #say:as: with: {aString. name}.
    input text: ''
  ]
  modelEvent: e [
    (e isKindOf: Array) ifFalse: [^self].
    e = #(#failed) ifTrue: [^window title: 'Discussion partagée : ' , room , ' (échec)'].
    (e first = #history and: [e size = 3]) ifTrue: [
      (e at: 3) = link me ifFalse: [^self].
      lines := OrderedCollection new.
      log text: ''.
      (e at: 2) do: [:m | self show: m].
      ^window title: 'Discussion partagée : ' , room].
    (e first = #message and: [e size = 5 and: [self isReady]]) ifTrue: [self show: (e copyFrom: 2 to: 5)]
  ]
  "un message : heure (de la réplique, UTC), nom, texte"
  show: m [
    | t s |
    t := ((m at: 4) isKindOf: Integer) ifTrue: [(m at: 4) // 1000000 \\ 86400] ifFalse: [0].
    s := (self two: t // 3600) , ':' , (self two: t \\ 3600 // 60) , ' ' , (m at: 2) , ' : ' , (m at: 3).
    lines addLast: (m at: 2) , ' : ' , (m at: 3).
    log appendLine: s.
    log keepLast: 1000
  ]
  two: n [ ^n < 10 ifTrue: ['0' , n printString] ifFalse: [n printString] ]
  leave [ link isNil ifFalse: [link close. link := nil] ]
  stopProcess [
    self leave.
    super stopProcess
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Integer LineInput OrderedCollection Replica SharedModel SharedModelView SplitView
  String TextView Utf8"
