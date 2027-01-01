"Client de discussion (modèle de l'outil du bureau) : TLS (ALPN st-chat/1) whose server key is
 trusted on first use after confirmation and remembered in a TlsKnownHosts (~/.st/chat/known_hosts),
 a changed key being refused; identification,
 processus lecteur qui tient les conversations à jour (messages, réactions, historique, sujets,
 membres, présence, non-lus, mentions) et prévient les observateurs (onEvent: [:événement :donnée |
 ], appelé depuis le processus lecteur : l'interface passe par la file du bureau) ; reconnexion
 automatique (délais croissants) tant qu'on n'a pas été refusé."

"une conversation : canal (#nom) ou message direct (@pseudo)"
Object subclass: ChatConversation [
  | target messages unread mentions more topic members loaded activity byId version counts countsVersion pendingOlder |
  ChatConversation class >> target: t [ ^self new setTarget: t ]
  setTarget: t [
    target := t. messages := OrderedCollection new. unread := 0. mentions := 0. more := false. topic := ''. members := #(). loaded := false.
    byId := Dictionary new. version := 0. pendingOlder := false
  ]
  "numéro de version : change à chaque message ajouté, retiré ou modifié (texte, réactions,
   suppression : changed) et quand more change ; les vues gardent leurs rangées tant qu'il est le même"
  version [ ^version ]
  changed [ version := version + 1 ]
  "une demande des messages plus anciens est en cours (une seule à la fois : la molette en haut de
   la liste en enverrait une par cran)"
  pendingOlder [ ^pendingOlder ]
  pendingOlder: aBoolean [ pendingOlder := aBoolean ]
  target [ ^target ]
  isChannel [ ^(target at: 1) = $# ]
  messages [ ^messages ]
  "messages du fil principal (sans les réponses)"
  roots [ ^messages reject: [:m | m replyTo notNil] ]
  repliesTo: id [ ^messages select: [:m | m replyTo = id] ]
  replyCount: id [ ^(messages select: [:m | m replyTo = id]) size ]
  "le fil du message id (plat, comme Slack) : toutes ses réponses, réponses aux réponses
   comprises, dans l'ordre des numéros"
  threadOf: id [
    | ids r |
    ids := Set new.
    ids add: id.
    r := OrderedCollection new.
    messages do: [:m | (m replyTo notNil and: [ids includes: m replyTo]) ifTrue: [ids add: m id. r add: m]].
    ^r
  ]
  "taille du fil du message id ; pour une racine chargée, par la table gardée (threadCounts)"
  threadCount: id [
    | m |
    m := byId at: id ifAbsent: [nil].
    (m notNil and: [m replyTo isNil]) ifTrue: [^self threadCounts at: id ifAbsent: [0]].
    ^(self threadOf: id) size
  ]
  "message racine -> taille de son fil (comme threadOf: pour chacun), en un seul parcours, gardé
   tant que la conversation ne change pas (avant : un parcours de tous les messages par racine, à
   chaque dessin)"
  threadCounts [
    | root |
    (counts notNil and: [countsVersion = version]) ifTrue: [^counts].
    counts := Dictionary new.
    root := Dictionary new.
    messages do: [:m |
      m replyTo isNil
        ifTrue: [root at: m id put: m id]
        ifFalse: [(root at: m replyTo ifAbsent: [nil]) ifNotNil: [:r |
          root at: m id put: r.
          counts at: r put: (counts at: r ifAbsent: [0]) + 1]]].
    countsVersion := version.
    ^counts
  ]
  messageId: id [ ^byId at: id ifAbsent: [nil] ]
  unread [ ^unread ]
  mentions [ ^mentions ]
  markRead [ unread := 0. mentions := 0 ]
  more [ ^more ]
  more: aBoolean [ more = aBoolean ifFalse: [more := aBoolean. self changed] ]
  loaded [ ^loaded ]
  loaded: aBoolean [ loaded := aBoolean ]
  topic [ ^topic ]
  topic: t [ topic := t ]
  members [ ^members ]
  members: m [ members := m ]
  oldestId [ ^messages isEmpty ifTrue: [nil] ifFalse: [messages first id] ]
  "dernière activité connue : numéro du dernier message (ou celui annoncé par le serveur avant
   l'historique) ; nil = conversation ouverte ici, sans message"
  activity: n [ (activity isNil or: [n > activity]) ifTrue: [activity := n] ]
  lastActivity [
    messages isEmpty ifTrue: [^activity].
    ^activity isNil ifTrue: [messages last id] ifFalse: [activity max: messages last id]
  ]
  "ajoute (sans doublon, dans l'ordre des numéros) ; rend vrai si le message est nouveau. Au-delà
   de 2000 messages, un message ajouté à la fin fait oublier le plus ancien ; pas un message plus
   ancien (chargé en remontant : avant, il était oublié aussitôt, et la remontée recommençait)"
  add: aMessage [
    | i |
    (byId includesKey: aMessage id) ifTrue: [^false].
    i := messages size.
    [i > 0 and: [(messages at: i) id > aMessage id]] whileTrue: [i := i - 1].
    messages add: aMessage beforeIndex: i + 1.
    byId at: aMessage id put: aMessage.
    (messages size > 2000 and: [i = (messages size - 1)]) ifTrue: [byId removeKey: messages removeFirst id].
    self changed.
    ^true
  ]
  countUnread: isMention [ unread := unread + 1. isMention ifTrue: [mentions := mentions + 1] ]
  hasId: n [ ^byId includesKey: n ]
  printOn: aStream [ aStream nextPutAll: 'ChatConversation('; nextPutAll: target; nextPut: $) ]
]

Object subclass: ChatClient [
  | host port nick password tls create channel state lastError conversations joined online listeners trust reader active reconnect stopping delays serverName fingerprint convLock spkiPin |
  KnownHostsPath := nil.
  ChatClient class >> host: h port: p nick: n password: pw [ ^self new setHost: h port: p nick: n password: pw ]
  "--- the servers' keys: a TlsKnownHosts file of 'host:port pin' lines (SPKI pins). The chat's
   former store, known_servers next to it ('host:port certificate-fingerprint' lines), is migrated
   once, when the new file does not exist yet: its entries become certificate entries that the
   next connection to each server replaces by the server's key. The old file is kept as it was
   (an older system still reads it); it is no longer read once known_hosts exists"
  ChatClient class >> knownHostsPath [ ^KnownHostsPath ifNil: [Fs expand: '~/.st/chat/known_hosts'] ]
  ChatClient class >> knownHostsPath: aString [ KnownHostsPath := aString ]
  ChatClient class >> knownServersPath [ ^(Fs dirname: (Fs absolute: self knownHostsPath)) , '/known_servers' ]
  "the known hosts, read now (migrated first if needed)"
  ChatClient class >> knownHosts [
    | dir |
    dir := Fs dirname: (Fs absolute: self knownHostsPath).
    (Fs exists: dir) ifFalse: [Mkdir new parents: dir].
    (Fs exists: self knownHostsPath) ifFalse: [
      [self migrateKnownServers] on: ChatError do: [:e |
        "nothing imported: the servers will be asked about again; the old file stays for a look"
        Transcript showCr: 'chat: ' , self knownServersPath , ' not migrated (' , e messageText , ')'.
        (TlsKnownHosts file: self knownHostsPath) save]].
    ^TlsKnownHosts file: self knownHostsPath
  ]
  "writes known_hosts from known_servers if it does not exist yet; the number of servers imported.
   A ChatError if the old file is not in its format (nothing is written then)"
  ChatClient class >> migrateKnownServers [
    | old d |
    (Fs exists: self knownHostsPath) ifTrue: [^0].
    old := self knownServersPath.
    (Fs exists: old) ifFalse: [^0].
    (Fs size: old) > self maxKnownServersBytes ifTrue: [^ChatError signal: 'known_servers: file too large'].
    d := self parseKnownServers: (Fs read: old).
    ^(TlsKnownHosts file: self knownHostsPath) importCertificatePins: d
  ]
  ChatClient class >> maxKnownServersBytes [ ^65536 ]
  "the entries of the former store: 'host:port fingerprint' lines (SHA-256 of the certificate, 64
   hexadecimal digits); blank lines are skipped. Untrusted text: anything else, or more than
   maxKnownServersBytes, is a ChatError"
  ChatClient class >> parseKnownServers: aString [
    | d n |
    aString size > self maxKnownServersBytes ifTrue: [^ChatError signal: 'known_servers: file too large'].
    d := Dictionary new.
    n := 0.
    aString splitLines do: [:l | | w f |
      n := n + 1.
      w := l substrings.
      w isEmpty ifFalse: [
        w size = 2 ifFalse: [^ChatError signal: 'known_servers: line ' , n printString , ' is not ''host:port fingerprint'''].
        f := (w at: 2) asLowercase.
        (TlsKnownHosts isKeyPin: f) ifFalse: [^ChatError signal: 'known_servers: line ' , n printString , ' has no SHA-256 fingerprint'].
        d at: (w at: 1) put: f]].
    ^d
  ]
  setHost: h port: p nick: n password: pw [
    host := h. port := p. nick := n. password := pw. tls := true. create := false.
    state := #disconnected. conversations := Dictionary new. convLock := Semaphore forMutualExclusion. joined := #(). online := SortedCollection new.
    listeners := OrderedCollection new. reconnect := true. stopping := false.
    delays := #(1000 2000 4000 8000 15000 30000 60000).
    "unknown server key: refused by default (the desktop tool asks)"
    trust := [:pin | false]
  ]
  "--- réglages"
  tls: aBoolean [ tls := aBoolean ]
  "créer le compte à la connexion (serveur à inscription libre)"
  create: aBoolean [ create := aBoolean ]
  reconnect: aBoolean [ reconnect := aBoolean ]
  "délais (ms) entre les tentatives de reconnexion"
  delays: anArray [ delays := anArray ]
  "[:pin | true to accept it]: called for a server seen for the first time with the SHA-256 of its
   public key (SPKI pin, what ChatServer>>spkiPin answers), which is then remembered"
  trust: aBlock [ trust := aBlock ]
  onEvent: aBlock [ listeners add: aBlock ]
  address [ ^host , ':' , port printString ]
  nick [ ^nick ]
  state [ ^state ]
  isConnected [ ^state == #connected ]
  lastError [ ^lastError ]
  serverName [ ^serverName ]
  "the server's certificate (SHA-256) and public key (SPKI pin) of the last connection"
  fingerprint [ ^fingerprint ]
  spkiPin [ ^spkiPin ]
  online [ ^online asArray ]
  isOnline: aNick [ ^online includes: aNick ]
  "canaux rejoints ('#nom'), triés"
  channels [ ^joined ]
  "conversations : créées par conversation: dans le processus qui la demande (outil, do-it) et dans le
   lecteur ; le dictionnaire n'est touché que sous convLock, et les autres le parcourent par une copie
   (un parcours pendant un ajout d'un autre processus rendait autre chose qu'une conversation)"
  conversations [ | d | d := Dictionary new. convLock critical: [conversations keysAndValuesDo: [:k :v | d at: k put: v]]. ^d ]
  conversation: target [
    ^convLock critical: [conversations at: target ifAbsent: [conversations at: target put: (ChatConversation target: target)]]
  ]
  "messages directs (ceux annoncés à la connexion et ceux ouverts ici), le plus récemment actif
   d'abord ; une conversation ouverte ici sans message encore en tête"
  directs [
    | big |
    big := SmallInteger maxVal.
    ^(self conversations values select: [:c | (c target at: 1) = $@]) asArray
      sort: [:a :b | | x y |
        x := a lastActivity ifNil: [big]. y := b lastActivity ifNil: [big].
        x = y ifTrue: [a target <= b target] ifFalse: [x > y]];
      collect: [:c | c target]
  ]
  "la conversation affichée : ses nouveaux messages ne comptent pas comme non lus"
  active: target [ active := target. target isNil ifFalse: [(self conversation: target) markRead] ]
  active [ ^active ]
  notify: event with: data [ listeners do: [:b | [b value: event value: data] on: Error do: [:e | nil]] ]
  setState: s [
    "connexion perdue : les demandes en cours n'auront pas de réponse"
    s == #connected ifFalse: [self conversations do: [:c | c pendingOlder: false]].
    state := s.
    self notify: #state with: s
  ]

  "--- connexion : dans un processus à part ; rend tout de suite"
  connect [
    stopping := false.
    reader := [self runLoop] newProcess.
    reader name: 'chat ' , self address.
    reader resume.
    ^self
  ]
  disconnect [
    stopping := true.
    channel isNil ifFalse: [channel close].
    self setState: #disconnected
  ]
  "tentatives successives tant qu'on n'est ni refusé ni arrêté"
  runLoop [
    | attempt |
    attempt := 0.
    [stopping not] whileTrue: [
      self session.
      (stopping or: [state == #refused or: [reconnect not]]) ifTrue: [^self].
      self setState: #waiting.
      (Delay forMilliseconds: (delays at: (attempt + 1 min: delays size))) wait.
      attempt := attempt + 1]
  ]
  "une connexion : jusqu'à sa fin"
  session [
    | sock m |
    self setState: #connecting.
    lastError := nil.
    [[sock := tls ifTrue: [self tlsConnect] ifFalse: [Socket connectTo: host port: port].
      sock waitConnectedMs: 15000]
       on: TlsError do: [:e | self tlsRefused: e. sock := nil].
     sock isNil ifFalse: [
       tls ifTrue: [fingerprint := sock fingerprint. spkiPin := sock spkiPin].
       channel := ChatProtocol channel: sock.
       channel send: (CLogin new nick: nick; password: password; create: create; yourself).
       [(m := channel receive) notNil and: [stopping not]] whileTrue: [self handle: m]]]
      on: Error do: [:e | lastError := e messageText. self notify: #error with: lastError].
    channel isNil ifFalse: [channel close].
    channel := nil.
    state == #refused ifFalse: [self setState: #disconnected]
  ]
  "a TLS client of the server, its key checked against the known hosts: a new one is asked to
   trust (then remembered), a changed one is refused (the known key stays)"
  tlsConnect [
    | known |
    known := self class knownHosts.
    known onNew: [:h :pin | spkiPin := pin. trust value: pin].
    known onChanged: [:h :old :new | spkiPin := new. false].
    ^TlsStream connectTo: host port: port
      config: ((TlsConfig client: host trust: (TlsTrust knownHosts: known)) alpn: #('st-chat/1'); yourself)
  ]
  "a refused key ends the attempts with a clear reason; other TLS failures are retried"
  tlsRefused: aTlsError [
    | r |
    r := aTlsError reason.
    r == #unknownHost ifTrue: [^self refusedBecause: 'server key not accepted (' , (spkiPin ifNil: ['?']) , ')'].
    r == #keyChanged ifTrue: [
      ^self refusedBecause: 'server key changed for ' , self address , ', refused (presented ' , (spkiPin ifNil: ['?'])
        , '; if the server really changed its key, forget it in ' , self class knownHostsPath , ')'].
    lastError := aTlsError messageText.
    self notify: #error with: lastError
  ]
  refusedBecause: aString [
    lastError := aString.
    state := #refused.
    self notify: #error with: lastError
  ]
  "--- messages du serveur"
  handle: m [
    | c new |
    (m isKindOf: SWelcome) ifTrue: [
      serverName := m server. joined := m channels.
      joined do: [:t | self conversation: t].
      m directs do: [:d | (self conversation: (d at: 1)) activity: (d at: 2)].
      self setState: #connected.
      joined do: [:t | self history: t].
      m directs do: [:d | self history: (d at: 1)].
      ^self].
    (m isKindOf: SRefused) ifTrue: [lastError := m reason. state := #refused. self notify: #error with: m reason. ^channel close].
    (m isKindOf: SMessage) ifTrue: [
      c := self conversation: m target.
      "compteurs mis à jour avant que le message ne soit visible : qui attend le message voit
       aussi son non-lu (un processus peut reprendre la main entre les deux)"
      new := (c hasId: m id) not.
      (new and: [m author ~= nick and: [active ~= m target]]) ifTrue: [c countUnread: (self mentionsMe: m text)].
      c add: m.
      (new and: [m author ~= nick and: [self mentionsMe: m text]]) ifTrue: [self notify: #mention with: m].
      ^self notify: #message with: m].
    (m isKindOf: SReactions) ifTrue: [
      c := self conversation: m target.
      (c messageId: m id) ifNotNil: [:x | x reactions: m reactions. c changed].
      ^self notify: #reactions with: m].
    (m isKindOf: SEdited) ifTrue: [
      c := self conversation: m target.
      (c messageId: m id) ifNotNil: [:x | x text: m text; edited: true. c changed].
      ^self notify: #edited with: m].
    (m isKindOf: SDeleted) ifTrue: [
      c := self conversation: m target.
      (c messageId: m id) ifNotNil: [:x | x text: ''; deleted: true; reactions: #(). c changed].
      ^self notify: #deleted with: m].
    (m isKindOf: SHistory) ifTrue: [| newest catchUp |
      c := self conversation: m target.
      "après une reconnexion, l'historique ramène les messages manqués : plus récents que le
       dernier connu, ils comptent comme non lus (pas au premier chargement, ni en remontant)"
      catchUp := c loaded and: [c messages notEmpty].
      newest := catchUp ifTrue: [c messages last id] ifFalse: [nil].
      m messages do: [:x |
        (((c hasId: x id) not) and: [catchUp and: [x id > newest and: [x author ~= nick]]]) ifTrue: [
          active ~= m target ifTrue: [c countUnread: (self mentionsMe: x text)].
          (self mentionsMe: x text) ifTrue: [self notify: #mention with: x]].
        c add: x].
      c more: m more. c loaded: true. c pendingOlder: false.
      ^self notify: #history with: c].
    (m isKindOf: SChannel) ifTrue: [
      c := self conversation: m name.
      c topic: m topic. c members: m members.
      ((m members includes: nick) and: [(joined includes: m name) not]) ifTrue: [
        joined := (joined , (Array with: m name)) asArray sort.
        c loaded ifFalse: [self history: m name]].
      ^self notify: #channel with: c].
    (m isKindOf: SLeft) ifTrue: [joined := (joined reject: [:t | t = m channel]) asArray. ^self notify: #left with: m channel].
    (m isKindOf: SPresence) ifTrue: [
      "liste tenue triée : une arrivée ou un départ ne retrie pas tout ; modifiée sur une copie puis
       remplacée d'un coup (un autre processus peut lire online pendant ce temps)"
      m isFull
        ifTrue: [online := m online asSortedCollection]
        ifFalse: [| o |
          o := online copy.
          m departed do: [:x | o remove: x ifAbsent: [nil]].
          m arrived do: [:x | (o includes: x) ifFalse: [o add: x]].
          online := o].
      ^self notify: #presence with: self online].
    (m isKindOf: SChannels) ifTrue: [^self notify: #channels with: m channels].
    "mentionné dans un canal dont on n'est pas membre : notification seule"
    (m isKindOf: SMention) ifTrue: [^self notify: #mention with: m].
    (m isKindOf: SError) ifTrue: [^self notify: #error with: m text].
    (m isKindOf: SOk) ifTrue: [^self notify: #ok with: m text].
    ^self
  ]
  "le texte mentionne-t-il @pseudo ? (référence entière : ChatProtocol referencesIn:)"
  mentionsMe: aString [
    (aString isString and: [(aString indexOfSubstring: '@' , nick) > 0]) ifFalse: [^false].
    ^(ChatProtocol referencesIn: aString) anySatisfy: [:r | (r at: 1) == #user and: [(r at: 2) = nick]]
  ]
  "--- requêtes"
  send: aChatMsg [
    channel isNil ifTrue: [^ChatError signal: 'not connected'].
    ^channel send: aChatMsg
  ]
  post: text to: target [ ^self post: text to: target replyTo: nil ]
  post: text to: target replyTo: id [ ^self send: (CPost new target: target; text: text; replyTo: id; yourself) ]
  react: emoji to: id in: target [ ^self send: (CReact new target: target; id: id; emoji: emoji; yourself) ]
  history: target [ ^self send: (CHistory new target: target; count: 50; yourself) ]
  "son propre message : nouveau texte, ou suppression"
  edit: id in: target text: aString [ ^self send: (CEdit new target: target; id: id; text: aString; yourself) ]
  delete: id in: target [ ^self send: (CDelete new target: target; id: id; yourself) ]
  "son dernier message (non supprimé) de la conversation, nil s'il n'y en a pas"
  lastOwnIn: target [ ^(self conversation: target) messages reverse detect: [:m | m author = nick and: [m deleted not]] ifNone: [nil] ]
  "messages plus anciens que ceux déjà chargés"
  olderIn: target [
    | c |
    c := self conversation: target.
    c pendingOlder ifTrue: [^nil].
    c oldestId isNil ifTrue: [^self history: target].
    c pendingOlder: true.
    ^[self send: (CHistory new target: target; before: c oldestId; count: 50; yourself)]
      ifCurtailed: [c pendingOlder: false]
  ]
  join: target [ ^self send: (CJoin new channel: target; yourself) ]
  leave: target [ ^self send: (CLeave new channel: target; yourself) ]
  topic: aString in: target [ ^self send: (CTopic new channel: target; topic: aString; yourself) ]
  listChannels [ ^self send: CList new ]
  changePassword: old to: new [ ^self send: (CPassword new old: old; new: new; yourself) ]
  "ouvre un message direct (conversation locale, l'historique est demandé)"
  direct: aNick [
    | t |
    t := '@' , aNick.
    self conversation: t.
    self history: t.
    ^t
  ]
  printOn: aStream [ aStream nextPutAll: 'ChatClient('; nextPutAll: nick; nextPut: $@; nextPutAll: self address; space; print: state; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array CDelete CEdit CHistory CJoin CLeave CList CLogin CPassword CPost CReact CTopic ChatError
  ChatProtocol Delay Dictionary Error Fs Mkdir Object OrderedCollection SChannel SChannels SDeleted SEdited
  SError SHistory SLeft SMention SMessage SOk SPresence SReactions SRefused SWelcome Semaphore Set SmallInteger Socket
  SortedCollection TlsConfig TlsError TlsKnownHosts TlsStream TlsTrust Transcript"
