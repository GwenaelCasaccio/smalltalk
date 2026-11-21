"Serveur de discussion (fichiers) : point de reprise — écrit tous les n changements et à l'arrêt,
 repris au démarrage (seule la fin du journal est relue), refusé si le journal ne correspond plus ;
 fin de journal déchirée coupée ; messages directs par personne"
Eval [
  | dir srv login upTo a m start h |
  dir := '/chat-snap'.
  start := [:port :every |
    srv := ChatServer new directory: dir; port: port; iterations: 2; tls: false; keep: 3; snapshotEvery: every; yourself.
    srv startInBackground].
  login := [:nick :pw | | c |
    c := ChatProtocol channel: ((Socket connectTo: 'localhost' port: srv port) waitConnected; yourself).
    c send: (CLogin new nick: nick; password: pw; yourself).
    c].
  upTo := [:c :cls | | x | [(x := c receive) isNil or: [x isKindOf: cls]] whileFalse. x].
  start value: 7460 value: 4.
  srv addAccount: 'alice' password: 'secret1'.
  srv addAccount: 'bob' password: 'secret2'.
  srv addAccount: 'carol' password: 'secret3'.
  srv loadInfo printNl.
  a := login value: 'alice' value: 'secret1'.
  upTo value: a value: SWelcome.
  1 to: 5 do: [:i | a send: (CPost new target: '#general'; text: 'g' , i printString; yourself). upTo value: a value: SMessage].
  a send: (CPost new target: '@bob'; text: 'à bob'; yourself). upTo value: a value: SMessage.
  a send: (CPost new target: '@carol'; text: 'à carol'; yourself). upTo value: a value: SMessage.
  a send: (CReact new target: '#general'; id: 1; emoji: ':+1:'; yourself). upTo value: a value: SReactions.
  "8 trames, point de reprise tous les 4 : écrit deux fois"
  (Fs exists: dir , '/snapshot') printNl.
  a send: (CEdit new target: '#general'; id: 5; text: 'g5 corrigé'; yourself). upTo value: a value: SEdited.
  srv stop.
  "arrêt : point de reprise à jour, rien à relire"
  start value: 7461 value: 4.
  srv loadInfo printNl.
  a := login value: 'alice' value: 'secret1'.
  (upTo value: a value: SWelcome) directs printNl.
  a send: (CHistory new target: '#general'; count: 50; yourself).
  h := upTo value: a value: SHistory.
  (h messages collect: [:x | {x id. x text. x reactions size. x edited}]) printNl.
  a send: (CPost new target: '#general'; text: 'g8'; yourself).
  (upTo value: a value: SMessage) id printNl.
  a send: (CReact new target: '@bob'; id: 6; emoji: ':tada:'; yourself). upTo value: a value: SReactions.
  "le processus s'arrête sans stop : la fin du journal est relue après le dernier point de reprise"
  srv snapshotEvery: nil.
  a send: (CPost new target: '#general'; text: 'g10'; yourself). upTo value: a value: SMessage.
  start value: 7462 value: 4.
  srv loadInfo printNl.
  a := login value: 'alice' value: 'secret1'.
  upTo value: a value: SWelcome.
  a send: (CHistory new target: '#general'; count: 3; yourself).
  ((upTo value: a value: SHistory) messages collect: [:x | x text]) printNl.
  a send: (CHistory new target: '@bob'; count: 3; yourself).
  ((upTo value: a value: SHistory) messages collect: [:x | x reactions]) printNl.
  srv stop.
  "point de reprise d'un autre journal : refusé, tout est relu"
  "(journal ramené à sa première trame)"
  m := Fs read: dir , '/log'.
  Fs write: dir , '/log' with: (m copyFrom: 1 to: 4 + (srv lengthIn: m at: 1)).
  start value: 7463 value: nil.
  srv loadInfo printNl.
  (Fs size: dir , '/log') printNl.
  srv stop.
  "fin déchirée (trame interrompue) : coupée au démarrage, les ajouts suivants restent lisibles"
  Fs append: dir , '/log' with: (String new: 3 withAll: (Character value: 0)) , 'xx'.
  Fs unlink: dir , '/snapshot'.
  start value: 7464 value: nil.
  srv loadInfo printNl.
  (Fs size: dir , '/log') printNl.
  a := login value: 'alice' value: 'secret1'.
  upTo value: a value: SWelcome.
  a send: (CPost new target: '#general'; text: 'après'; yourself).
  (upTo value: a value: SMessage) id printNl.
  srv stop.
  Fs unlink: dir , '/snapshot'.
  start value: 7465 value: nil.
  srv loadInfo printNl.
  a := login value: 'alice' value: 'secret1'.
  upTo value: a value: SWelcome.
  a send: (CHistory new target: '#general'; count: 3; yourself).
  ((upTo value: a value: SHistory) messages collect: [:x | x text]) printNl.
  srv stop
]
