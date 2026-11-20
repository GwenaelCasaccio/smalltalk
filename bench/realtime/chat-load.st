"Générateur de charge pour le serveur de discussion (bench/realtime/chat.sh le lance contre un
 serveur st examples/chat-server.st dans un autre processus). Temps réels (Delay millisecondClock).
 Les clients sont des connexions brutes (pas de ChatClient) : les « muets » vident leur socket sans
 décoder, l'« observateur » décode tout et mesure la latence (le texte porte l'heure d'envoi).
 Variables : BENCH_PORT, BENCH_PIN (empreinte : TLS), BENCH_SCENARIO (connect fanout channels dms
 threads fill), BENCH_N (utilisateurs), BENCH_S (émetteurs), BENCH_M (messages par émetteur),
 BENCH_C (canaux), BENCH_D (messages directs par utilisateur), BENCH_R (réponses), BENCH_PREFIX.
 Sortie : lignes « clé valeur »."

Object subclass: BenchUser [
  | nick socket channel |
  BenchUser class >> port [ ^(Fs getenv: 'BENCH_PORT') asInteger ]
  BenchUser class >> pin [ | p | p := Fs getenv: 'BENCH_PIN'. ^(p isNil or: [p isEmpty]) ifTrue: [nil] ifFalse: [p] ]
  BenchUser class >> nick: n [ ^self new setNick: n ]
  setNick: n [ nick := n ]
  nick [ ^nick ]
  channel [ ^channel ]
  socket [ ^socket ]
  "connexion et identification (compte créé au besoin) ; rend le SWelcome"
  login [
    | m |
    socket := BenchUser pin isNil
      ifTrue: [Socket connectTo: '127.0.0.1' port: BenchUser port]
      ifFalse: [Socket tlsTo: '127.0.0.1' port: BenchUser port pin: BenchUser pin].
    socket waitConnectedMs: 30000.
    channel := ChatProtocol channel: socket.
    channel maxObjects: 100000.
    channel send: (CLogin new nick: nick; password: 'motdepasse'; create: true; yourself).
    [m := channel receive. m isNil or: [(m isKindOf: SWelcome) or: [m isKindOf: SRefused]]] whileFalse.
    (m isKindOf: SWelcome) ifFalse: [^self error: 'refusé : ' , nick].
    ^m
  ]
  "message suivant d'une classe donnée (les autres sont ignorés) ; une erreur du serveur (SError)
   est rendue aussi : l'appelant ne l'attend pas indéfiniment"
  next: aClass [
    | m |
    [m := channel receive. m isNil or: [(m isKindOf: aClass) or: [m isKindOf: SError]]] whileFalse.
    ^m
  ]
  send: aMsg [ channel send: aMsg ]
  post: text to: target [ self send: (CPost new target: target; text: text; yourself) ]
  post: text to: target replyTo: id [ self send: (CPost new target: target; text: text; replyTo: id; yourself) ]
  drain [ socket receiveAvailable ]
  close [ socket close ]
]

Object subclass: ChatBench [
  | users draining observed lat expected done obs |
  ChatBench class >> env: k default: d [ | v | v := Fs getenv: k. ^(v isNil or: [v isEmpty]) ifTrue: [d] ifFalse: [v asInteger] ]
  ChatBench class >> prefix [ | v | v := Fs getenv: 'BENCH_PREFIX'. ^(v isNil or: [v isEmpty]) ifTrue: ['u'] ifFalse: [v] ]
  ChatBench class >> run [
    | sc |
    sc := Fs getenv: 'BENCH_SCENARIO'.
    ^self new perform: (sc , 'Scenario') asSymbol
  ]
  now [ ^Delay millisecondClock ]
  out: k value: v [ Transcript showCr: k , ' ' , v printString. self trace: k , ' ' , v printString ]
  "BENCH_TRACE=fichier : chaque étape notée tout de suite (la sortie de st n'arrive qu'à la fin)"
  trace: aString [
    | f |
    f := Fs getenv: 'BENCH_TRACE'.
    (f isNil or: [f isEmpty]) ifFalse: [Fs append: f with: aString , (String with: Character nl)]
  ]
  "médiane, 95e centile, max d'une liste de nombres"
  stats: aList named: k [
    | a |
    aList isEmpty ifTrue: [^self].
    a := aList asArray sort.
    self out: k , '_p50' value: (a at: (a size + 1) // 2).
    self out: k , '_p95' value: (a at: ((a size * 95 + 99) // 100 max: 1)).
    self out: k , '_max' value: a last
  ]
  "n utilisateurs connectés l'un après l'autre (durée de chaque identification)"
  connect: n [
    | times t0 total |
    users := OrderedCollection new.
    times := OrderedCollection new.
    total := self now.
    1 to: n do: [:i | | u |
      u := BenchUser nick: self class prefix , i printString.
      t0 := self now.
      u login.
      times add: self now - t0.
      users add: u.
      "les autres reçoivent la présence de chacun : vider pendant la montée"
      i \\ 20 = 0 ifTrue: [users do: [:x | x drain]]].
    self out: 'users' value: n.
    self out: 'connect_total_ms' value: self now - total.
    self stats: times named: 'login_ms'.
    ^users
  ]
  startDraining: except [
    draining := true.
    [[draining] whileTrue: [
      users do: [:u | u == except ifFalse: [u drain]].
      (Delay forMilliseconds: 5) wait]] forkAt: Processor userSchedulingPriority
  ]
  stopDraining [ draining := false ]
  "observateur : décode tout, compte les SMessage du banc (texte « b<ms> … ») et leur latence"
  observe: u expecting: n [
    expected := n. observed := 0. lat := OrderedCollection new. done := Semaphore new. obs := u.
    [ | m |
      [observed < expected and: [(m := u channel receive) notNil]] whileTrue: [
        ((m isKindOf: SMessage) and: [m text size > 1 and: [(m text at: 1) = $b]]) ifTrue: [
          lat add: self now - (m text copyFrom: 2 to: ((m text indexOf: $ ) - 1)) asInteger.
          observed := observed + 1]].
      done signal] forkAt: Processor userSchedulingPriority
  ]
  waitObserved: ms [ ^done waitTimeoutMs: ms ]
  stamp: i [ ^'b' , self now printString , ' message numéro ' , i printString , ' du banc de charge' ]
  "--- connexion seule"
  connectScenario [
    | n times t0 |
    n := self class env: 'BENCH_N' default: 100.
    self connect: n.
    users do: [:u | u close].
    (Delay forMilliseconds: 500) wait.
    "seconde vague : comptes et appartenance à #general déjà là (le cas courant)"
    times := OrderedCollection new.
    t0 := self now.
    users do: [:u | | t |
      t := self now.
      u login.
      times add: self now - t.
      times size \\ 20 = 0 ifTrue: [users do: [:x | x socket isNil ifFalse: [x drain]]]].
    self out: 'reconnect_total_ms' value: self now - t0.
    self stats: times named: 'relogin_ms'.
    users do: [:u | u close]
  ]
  "--- diffusion : tous dans #general, S émetteurs envoient M messages chacun"
  fanoutScenario [
    | n s m senders t0 ok ms |
    n := self class env: 'BENCH_N' default: 100.
    s := self class env: 'BENCH_S' default: 1.
    m := self class env: 'BENCH_M' default: 100.
    self connect: n.
    senders := users copyFrom: 2 to: (s + 1 min: users size).
    self observe: users first expecting: senders size * m.
    self startDraining: users first.
    (Delay forMilliseconds: 200) wait.
    t0 := self now.
    senders do: [:u | [1 to: m do: [:i | u post: (self stamp: i) to: '#general']] fork].
    ok := self waitObserved: 600000.
    ms := self now - t0.
    self stopDraining.
    self out: 'senders' value: senders size.
    self out: 'messages' value: senders size * m.
    self out: 'received' value: observed.
    self out: 'complete' value: ok.
    self out: 'elapsed_ms' value: ms.
    self out: 'msgs_per_s' value: (observed * 1000 // (ms max: 1)).
    self out: 'deliveries_per_s' value: (observed * n * 1000 // (ms max: 1)).
    self stats: lat named: 'latency_ms'.
    users do: [:u | u close]
  ]
  "--- canaux : C canaux, chaque utilisateur en rejoint un (l'observateur tous) ; un émetteur
   par canal"
  channelsScenario [
    | n c m t0 joins ok ms per senders |
    n := self class env: 'BENCH_N' default: 100.
    c := self class env: 'BENCH_C' default: 10.
    m := self class env: 'BENCH_M' default: 20.
    n < (2 * c) ifTrue: [^self error: 'channels : il faut BENCH_N >= 2 BENCH_C'].
    self connect: n.
    joins := OrderedCollection new.
    self startDraining: users first.
    t0 := self now.
    self trace: 'joins'.
    2 to: users size do: [:i | (users at: i) send: (CJoin new channel: '#c' , (i \\ c) printString; yourself)].
    0 to: c - 1 do: [:k | users first send: (CJoin new channel: '#c' , k printString; yourself)].
    self trace: 'attente SChannel'.
    0 to: c - 1 do: [:k | users first next: SChannel. self trace: 'SChannel ' , k printString].
    self out: 'channels' value: c.
    self out: 'join_all_ms' value: self now - t0.
    t0 := self now.
    users first send: CList new.
    per := users first next: SChannels.
    self out: 'list_ms' value: self now - t0.
    self out: 'listed' value: per channels size.
    "un émetteur par canal : l'utilisateur i est dans #c(i \\ c), donc k + c pour #ck"
    senders := (0 to: c - 1) collect: [:k | users at: k + c].
    self observe: users first expecting: c * m.
    t0 := self now.
    senders doWithIndex: [:u :k | [1 to: m do: [:i | u post: (self stamp: i) to: '#c' , (k - 1) printString]] fork].
    ok := self waitObserved: 600000.
    ms := self now - t0.
    self stopDraining.
    self out: 'messages' value: c * m.
    self out: 'received' value: observed.
    self out: 'complete' value: ok.
    self out: 'elapsed_ms' value: ms.
    self out: 'msgs_per_s' value: (observed * 1000 // (ms max: 1)).
    self stats: lat named: 'latency_ms'.
    users do: [:u | u close]
  ]
  "--- messages directs : chaque utilisateur écrit à D autres ; puis une nouvelle connexion du
   premier : accueil (liste des conversations) et historique de chacune"
  dmsScenario [
    | n d t0 u w h |
    n := self class env: 'BENCH_N' default: 100.
    d := self class env: 'BENCH_D' default: 10.
    self connect: n.
    self startDraining: nil.
    t0 := self now.
    users doWithIndex: [:x :i |
      1 to: (d min: n - 1) do: [:k | x post: 'salut' to: '@' , (users at: (i + k - 1) \\ n + 1) nick]].
    "fin des envois : un aller-retour par émetteur (ping) après ses messages"
    self stopDraining.
    (Delay forMilliseconds: 50) wait.
    users do: [:x | x send: CPing new].
    users do: [:x | x next: SPong].
    self out: 'dms_sent' value: n * (d min: n - 1).
    self out: 'send_ms' value: self now - t0.
    u := BenchUser nick: users first nick.
    t0 := self now.
    w := u login.
    self out: 'welcome_ms' value: self now - t0.
    self out: 'directs' value: w directs size.
    t0 := self now.
    w directs do: [:e | u send: (CHistory new target: (e at: 1); count: 50; yourself)].
    h := 0.
    w directs do: [:e | u next: SHistory. h := h + 1].
    self out: 'histories_ms' value: self now - t0.
    u close.
    users do: [:x | x close]
  ]
  "--- fils : un message, R réponses ; puis réagir au premier (recherche dans la conversation),
   historique, et le calcul du fil côté client"
  threadsScenario [
    | r u root t0 c times h |
    r := self class env: 'BENCH_R' default: 1000.
    self connect: 2.
    u := users first.
    self startDraining: u.
    u post: 'racine' to: '#general'.
    root := (u next: SMessage) id.
    t0 := self now.
    1 to: r do: [:i | u post: 'réponse ' , i printString to: '#general' replyTo: root].
    c := ChatConversation target: '#general'.
    1 to: r do: [:i | | x | x := u next: SMessage. (x isKindOf: SMessage) ifTrue: [c add: x]].
    self out: 'replies' value: r.
    self out: 'post_replies_ms' value: self now - t0.
    times := OrderedCollection new.
    1 to: 20 do: [:i | | a |
      t0 := self now.
      u send: (CReact new target: '#general'; id: root; emoji: ':+1:'; yourself).
      a := u next: SReactions.
      (a isKindOf: SError) ifTrue: [self out: 'react_refused' value: a text].
      times add: self now - t0].
    self stats: times named: 'react_oldest_ms'.
    t0 := self now.
    u send: (CHistory new target: '#general'; count: 200; yourself).
    h := u next: SHistory.
    self out: 'history200_ms' value: self now - t0.
    t0 := self now.
    10 timesRepeat: [c threadOf: root].
    self out: 'client_threadOf_ms' value: (self now - t0) // 10.
    self stopDraining.
    users do: [:x | x close]
  ]
  "--- remplissage : M messages dans #general (pour mesurer ensuite le redémarrage)"
  fillScenario [
    | m u t0 |
    m := self class env: 'BENCH_M' default: 10000.
    self connect: 1.
    u := users first.
    t0 := self now.
    [1 to: m do: [:i | u post: 'message de remplissage ' , i printString to: '#general']] fork.
    1 to: m do: [:i | u next: SMessage].
    self out: 'filled' value: m.
    self out: 'fill_ms' value: self now - t0.
    self out: 'msgs_per_s' value: m * 1000 // ((self now - t0) max: 1).
    u close
  ]
]

Eval [
  [ChatBench run] on: Error do: [:e | Transcript showCr: 'error ' , e messageText printString].
  Smalltalk at: #Done put: true
]
