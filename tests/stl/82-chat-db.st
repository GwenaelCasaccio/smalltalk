"Serveur de discussion sur la base objet (ChatServer database: true) : même scénario et même sortie
 que 82-chat-server, puis contenu de la base et persistance après redémarrage.
 Serveur de discussion (réseau simulé, TLS simulé) : comptes, refus, canaux, messages directs,
 historique, fils, réactions, sujet, liste, débit, données forgées, persistance après redémarrage"
Eval [
  "présence regroupée sur 1 s (au lieu de 100 ms) : la base rend les connexions plus lentes, et
   l'arrivée de bob doit tomber dans la même fenêtre que celle d'alice quel que soit le rythme"
  | pr srv login upTo a b m h fp s2 s ch r |
  srv := ChatServer new directory: '/chat'; port: 7443; iterations: 2; database: true; presenceDelay: 1000; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv addAccount: 'bob' password: 'secret2'.
  ([srv addAccount: 'alice' password: 'xxxx'] on: ChatError do: [:e | e messageText]) printNl.
  ([srv addAccount: 'Ali Ce' password: 'xxxx'] on: ChatError do: [:e | e messageText]) printNl.
  srv startInBackground.
  fp := srv fingerprint.
  (fp size = 64) printNl.
  login := [:nick :pw :create | | sock c |
    sock := (TlsStream connectTo: 'localhost' port: 7443 pin: fp) waitConnected; yourself.
    c := ChatProtocol channel: sock.
    c send: (CLogin new nick: nick; password: pw; create: create; yourself).
    c].
  "message suivant de la classe cls (les autres sont sautés)"
  upTo := [:c :cls | | x | [(x := c receive) isNil or: [x isKindOf: cls]] whileFalse. x].
  "--- refus"
  (upTo value: (login value: 'alice' value: 'mauvais' value: false) value: SRefused) reason printNl.
  (upTo value: (login value: 'zoe' value: 'zzzz' value: true) value: SRefused) reason printNl.
  "--- connexion"
  a := login value: 'alice' value: 'secret1' value: false.
  m := upTo value: a value: SWelcome.
  (Array with: m nick with: m channels with: m server) printNl.
  (upTo value: a value: SChannel) members printNl.
  b := login value: 'bob' value: 'secret2' value: false.
  (upTo value: b value: SWelcome) channels printNl.
  "présence : liste complète pour bob, seulement son arrivée pour alice"
  (upTo value: b value: SPresence) online printNl.
  [(pr := upTo value: a value: SPresence) isFull] whileTrue.
  {pr arrived. pr departed. pr online} printNl.
  "--- canal : les deux reçoivent, numéro et auteur"
  a send: (CPost new target: '#general'; text: 'bonjour à tous'; yourself).
  m := upTo value: b value: SMessage.
  (Array with: m id with: m target with: m author with: m text) printNl.
  (upTo value: a value: SMessage) id printNl.
  "--- fil de réponses, réponse à un message absent"
  b send: (CPost new target: '#general'; text: 'salut'; replyTo: m id; yourself).
  (upTo value: a value: SMessage) replyTo printNl.
  b send: (CPost new target: '#general'; text: 'x'; replyTo: 999; yourself).
  (upTo value: b value: SError) text printNl.
  "--- message direct : chacun voit l'autre pour cible"
  a send: (CPost new target: '@bob'; text: 'psst'; yourself).
  m := upTo value: b value: SMessage.
  (Array with: m target with: m author with: m text) printNl.
  (upTo value: a value: SMessage) target printNl.
  a send: (CPost new target: '@personne'; text: 'x'; yourself).
  (upTo value: a value: SError) text printNl.
  "--- réactions (bascule)"
  "(chacun reçoit la diffusion : les deux files sont lues à chaque fois)"
  b send: (CReact new target: '#general'; id: 1; emoji: ':+1:'; yourself).
  (upTo value: b value: SReactions) reactions printNl.
  (upTo value: a value: SReactions) reactions printNl.
  a send: (CReact new target: '#general'; id: 1; emoji: ':+1:'; yourself).
  (upTo value: a value: SReactions) reactions printNl.
  upTo value: b value: SReactions.
  b send: (CReact new target: '#general'; id: 1; emoji: ':+1:'; yourself).
  (upTo value: b value: SReactions) reactions printNl.
  upTo value: a value: SReactions.
  "--- historique"
  a send: (CHistory new target: '#general'; count: 10; yourself).
  h := upTo value: a value: SHistory.
  (h messages collect: [:x | x text]) printNl.
  h more printNl.
  a send: (CHistory new target: '#general'; count: 1; yourself).
  h := upTo value: a value: SHistory.
  (Array with: (h messages collect: [:x | x id]) with: h more) printNl.
  b send: (CHistory new target: '@alice'; count: 10; yourself).
  h := upTo value: b value: SHistory.
  (h messages collect: [:x | x target -> x text]) printNl.
  "--- canaux : rejoindre, sujet, liste, quitter ; poster sans être membre"
  a send: (CJoin new channel: '#dev'; yourself).
  m := upTo value: a value: SChannel.
  (Array with: m name with: m members) printNl.
  b send: (CPost new target: '#dev'; text: 'x'; yourself).
  (upTo value: b value: SError) text printNl.
  a send: (CTopic new channel: '#dev'; topic: 'le développement'; yourself).
  (upTo value: a value: SChannel) topic printNl.
  a send: (CJoin new channel: '#Pas Bon'; yourself).
  (upTo value: a value: SError) text printNl.
  a send: CList new.
  (upTo value: a value: SChannels) channels printNl.
  a send: (CLeave new channel: '#dev'; yourself).
  (upTo value: a value: SLeft) channel printNl.
  "--- mot de passe"
  a send: (CPassword new old: 'secret1'; new: 'nouveau1'; yourself).
  (upTo value: a value: SOk) text printNl.
  a send: (CPassword new old: 'faux'; new: 'nouveau2'; yourself).
  (upTo value: a value: SError) text printNl.
  "--- modification et suppression : par l'auteur seulement"
  a send: (CEdit new target: '#general'; id: 1; text: 'bonjour (corrigé)'; yourself).
  m := upTo value: b value: SEdited.
  (Array with: m id with: m target with: m text) printNl.
  upTo value: a value: SEdited.
  b send: (CEdit new target: '#general'; id: 1; text: 'piraté'; yourself).
  (upTo value: b value: SError) text printNl.
  b send: (CDelete new target: '#general'; id: 1; yourself).
  (upTo value: b value: SError) text printNl.
  b send: (CEdit new target: '#general'; id: 999; text: 'x'; yourself).
  (upTo value: b value: SError) text printNl.
  b send: (CDelete new target: '#general'; id: 2; yourself).
  (upTo value: a value: SDeleted) id printNl.
  upTo value: b value: SDeleted.
  b send: (CEdit new target: '#general'; id: 2; text: 'revenu'; yourself).
  (upTo value: b value: SError) text printNl.
  a send: (CHistory new target: '#general'; count: 10; yourself).
  h := upTo value: a value: SHistory.
  (h messages collect: [:x | {x id. x text. x edited. x deleted}]) printNl.
  "--- débit : au-delà de 30 requêtes en 10 s"
  1 to: 35 do: [:i | b send: CPing new].
  (upTo value: b value: SError) text printNl.
  "--- données forgées : la raison dans un SRefused, connexion fermée, le serveur continue"
  s := (TlsStream connectTo: 'localhost' port: 7443 pin: fp) waitConnected; yourself.
  ch := ChatProtocol channel: s.
  Framing send: 'pas du wire' on: s.
  ch receive reason printNl.
  ch receive printNl.
  s := (TlsStream connectTo: 'localhost' port: 7443 pin: fp) waitConnected; yourself.
  ch := ChatProtocol channel: s.
  Framing send: (Wire encode: {#graph. #(#ref 1). {{#obj. 1. 'Fs'. #()}}}) on: s.
  ch receive reason printNl.
  ch receive printNl.
  a send: CPing new.
  (upTo value: a value: SPong) class printNl.
  "--- persistance : nouveau serveur, même répertoire"
  srv stop.
  srv := ChatServer new directory: '/chat'; port: 7444; iterations: 2; database: true; yourself.
  srv startInBackground.
  srv accountNames printNl.
  (srv checkPassword: 'nouveau1' for: 'alice') printNl.
  a := (ChatProtocol channel: ((TlsStream connectTo: 'localhost' port: 7444 pin: srv fingerprint) waitConnected; yourself)).
  a send: (CLogin new nick: 'alice'; password: 'nouveau1'; yourself).
  (upTo value: a value: SWelcome) channels printNl.
  a send: (CHistory new target: '#general'; count: 10; yourself).
  h := upTo value: a value: SHistory.
  (h messages collect: [:x | x id -> x reactions]) printNl.
  (h messages collect: [:x | {x text. x edited. x deleted}]) printNl.
  a send: (CPost new target: '#general'; text: 'après'; yourself).
  (upTo value: a value: SMessage) id printNl.
  (srv fingerprint = fp) printNl.
  srv stop.
  "--- contenu de la base, sans fichiers accounts, channels ni log"
  ((#('accounts' 'channels' 'log') collect: [:f | Fs exists: '/chat/' , f]) , {Fs exists: '/chat/db'}) printNl.
  srv := ChatServer new directory: '/chat'; port: 7445; iterations: 2; database: true; keep: 2; yourself.
  srv startInBackground.
  srv store messageCount printNl.
  srv accountNames printNl.
  a := (ChatProtocol channel: ((TlsStream connectTo: 'localhost' port: 7445 pin: srv fingerprint) waitConnected; yourself)).
  a send: (CLogin new nick: 'alice'; password: 'nouveau1'; yourself).
  upTo value: a value: SWelcome.
  "(keep: 2 : seuls les 2 derniers messages de #general sont en mémoire, les autres sont relus dans la base)"
  a send: (CHistory new target: '#general'; count: 10; yourself).
  ((upTo value: a value: SHistory) messages collect: [:x | x id -> x text]) printNl.
  a send: (CHistory new target: '@bob'; count: 10; yourself).
  ((upTo value: a value: SHistory) messages collect: [:x | x text]) printNl.
  srv removeAccount: 'bob'.
  srv stop.
  (ObjectDB verify: '/chat/db') isOk printNl.
  srv := ChatServer new directory: '/chat'; port: 7446; iterations: 2; database: true; yourself.
  srv start.
  srv accountNames printNl.
  "écritures regroupées : confiées sans attendre, faites en un seul commit"
  1 to: 10 do: [:i | srv store message: 1000 + i in: '#bulk' bytes: 'x' isNew: true].
  srv store sync.
  "(une tranche de temps peut couper la suite : moins de commits que d'écritures)"
  {(srv store stats at: 1) < 10. srv store stats at: 2. srv store stats at: 3} printNl.
  (srv store idsIn: '#bulk' before: 1008 count: 3) printNl.
  srv stop
]
