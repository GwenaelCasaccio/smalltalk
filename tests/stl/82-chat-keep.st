"Serveur de discussion : messages sortis de la mémoire (keep: 2) toujours accessibles — réagir,
 modifier, supprimer, répondre, historique paginé — avec les fichiers puis avec la base objet,
 avant et après un redémarrage"
Eval [
  | run |
  run := [:dir :db | | srv fp login upTo a b m h ids |
    srv := ChatServer new directory: dir; port: 7450; iterations: 2; database: db; keep: 2; yourself.
    srv addAccount: 'alice' password: 'secret1'.
    srv addAccount: 'bob' password: 'secret2'.
    srv startInBackground.
    fp := srv fingerprint.
    login := [:nick :pw :port :pin | | c |
      c := ChatProtocol channel: ((TlsStream connectTo: 'localhost' port: port pin: pin) waitConnected; yourself).
      c send: (CLogin new nick: nick; password: pw; yourself).
      c].
    upTo := [:c :cls | | x | [(x := c receive) isNil or: [x isKindOf: cls]] whileFalse. x].
    a := login value: 'alice' value: 'secret1' value: 7450 value: fp.
    upTo value: a value: SWelcome.
    1 to: 6 do: [:i |
      a send: (CPost new target: '#general'; text: 'm' , i printString; yourself).
      upTo value: a value: SMessage].
    a send: (CPost new target: '@bob'; text: 'direct'; yourself).
    upTo value: a value: SMessage.
    "réaction, modification, réponse, suppression sur des messages qui ne sont plus en mémoire"
    a send: (CReact new target: '#general'; id: 1; emoji: ':+1:'; yourself).
    (upTo value: a value: SReactions) reactions printNl.
    a send: (CEdit new target: '#general'; id: 2; text: 'm2 corrigé'; yourself).
    (upTo value: a value: SEdited) text printNl.
    a send: (CPost new target: '#general'; text: 'réponse'; replyTo: 1; yourself).
    (upTo value: a value: SMessage) replyTo printNl.
    a send: (CDelete new target: '#general'; id: 3; yourself).
    (upTo value: a value: SDeleted) id printNl.
    "un message d'une autre conversation reste introuvable ici"
    a send: (CReact new target: '#general'; id: 7; emoji: ':+1:'; yourself).
    (upTo value: a value: SError) text printNl.
    a send: (CReact new target: '#general'; id: 99; emoji: ':+1:'; yourself).
    (upTo value: a value: SError) text printNl.
    "historique : tout, puis par pages qui remontent au-delà de la mémoire"
    a send: (CHistory new target: '#general'; count: 50; yourself).
    h := upTo value: a value: SHistory.
    ((h messages collect: [:x | {x id. x text. x reactions size. x edited. x deleted}]), {h more}) printNl.
    a send: (CHistory new target: '#general'; count: 3; yourself).
    h := upTo value: a value: SHistory.
    {h messages collect: [:x | x id]. h more} printNl.
    a send: (CHistory new target: '#general'; before: 5; count: 3; yourself).
    h := upTo value: a value: SHistory.
    {h messages collect: [:x | x id]. h more} printNl.
    a send: (CHistory new target: '#general'; before: 2; count: 3; yourself).
    h := upTo value: a value: SHistory.
    {h messages collect: [:x | x id]. h more} printNl.
    srv stop.
    "redémarrage : même état"
    srv := ChatServer new directory: dir; port: 7451; iterations: 2; database: db; keep: 2; yourself.
    srv startInBackground.
    b := login value: 'bob' value: 'secret2' value: 7451 value: srv fingerprint.
    upTo value: b value: SWelcome.
    b send: (CHistory new target: '#general'; count: 50; yourself).
    h := upTo value: b value: SHistory.
    (h messages collect: [:x | {x id. x text. x reactions size. x edited. x deleted}]) printNl.
    b send: (CReact new target: '#general'; id: 1; emoji: ':+1:'; yourself).
    (upTo value: b value: SReactions) reactions printNl.
    b send: (CHistory new target: '@alice'; count: 50; yourself).
    ((upTo value: b value: SHistory) messages collect: [:x | x text]) printNl.
    srv stop].
  'fichiers' displayNl.
  run value: '/chat-files' value: false.
  'base' displayNl.
  run value: '/chat-db' value: true
]
