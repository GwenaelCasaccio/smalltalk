"Molette dans les messages d'un canal : les rangées ne sont refaites que si la conversation change
 (avant : à chaque cran, avec un parcours de toute la conversation par message) ; en haut, une
 seule demande des messages plus anciens à la fois (avant : une par cran) ; la rangée du haut
 reste la même quand ils arrivent ; un message plus ancien chargé n'est pas oublié aussitôt ;
 compte des réponses en un parcours"
Eval [
  | srv until d s ta ca cb conv histories rows wheel anchor c sm |
  Processor timeSlice: 0.
  ChatClient knownHostsPath: '/scroll/known_hosts'.
  srv := ChatServer new directory: '/scrollsrv'; port: 7720; iterations: 2; rateLimit: 0; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv addAccount: 'bob' password: 'secret2'.
  srv startInBackground.
  ChatClient knownHosts remember: 'localhost:7720' pin: srv spkiPin.
  until := [:cond | | n | n := 0. [cond value or: [n > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  "bob écrit 120 messages avant l'arrivée d'alice"
  cb := (ChatClient host: 'localhost' port: 7720 nick: 'bob' password: 'secret2') reconnect: false; yourself.
  cb connect.
  (until value: [cb isConnected]) printNl.
  1 to: 120 do: [:i | cb post: 'message ' , i printString to: '#general'].
  (until value: [(cb conversation: '#general') messages size = 120]) printNl.
  s := Screen width: 80 height: 30.
  d := Desktop on: s.
  ca := (ChatClient host: 'localhost' port: 7720 nick: 'alice' password: 'secret1') reconnect: false; yourself.
  histories := 0.
  ca onEvent: [:e :x | e == #history ifTrue: [histories := histories + 1]].
  ta := ChatTool openIn: d client: ca.
  conv := ca conversation: '#general'.
  (until value: [conv messages size = 50]) printNl.
  ta select: '#general'.
  d draw.
  {conv messages size. conv more. histories} printNl.
  "--- molette vers le haut : rangées gardées tant que rien ne change"
  rows := ta messages rows.
  wheel := [:b | ta messages handleMouse: (MouseEvent button: b action: 0 x: 1 y: 1). d draw].
  5 timesRepeat: [wheel value: 4].
  (ta messages rows == rows) printNl.
  "--- jusqu'en haut, puis encore 40 crans : une seule demande"
  [ta messages topRow > 0] whileTrue: [wheel value: 4].
  anchor := ((ta messages rows detect: [:r | (r at: 3) notNil]) at: 3) text.
  anchor printNl.
  40 timesRepeat: [wheel value: 4].
  conv pendingOlder printNl.
  (until value: [conv messages size = 100]) printNl.
  (Delay forMilliseconds: 200) wait.
  d draw.
  {conv messages size. conv more. histories. conv pendingOlder} printNl.
  "la rangée du haut montre toujours le même message"
  c := ta messages rows at: ta messages topRow + 3.
  ((c at: 3) text) printNl.
  (ta messages topRow > 0) printNl.
  "--- nouveau message : les rangées des autres messages sont reprises ; une réaction refait
   celles du message concerné"
  rows := ta messages rows.
  c := rows detect: [:r | (r at: 1) == #head].
  cb post: 'dernier' to: '#general'.
  (until value: [conv messages size = 101]) printNl.
  d draw.
  ((ta messages rows detect: [:r | (r at: 1) == #head]) == c) printNl.
  cb react: ':+1:' to: (c at: 3) id in: '#general'.
  (until value: [(c at: 3) reactions notEmpty]) printNl.
  d draw.
  ((ta messages rows detect: [:r | (r at: 1) == #head]) == c) printNl.
  ((ta messages rows select: [:r | (r at: 3) == (c at: 3)]) collect: [:r | r at: 1]) printNl.
  "--- un message plus ancien n'est pas oublié au-delà de 2000 (seul un ajout à la fin oublie le plus ancien)"
  c := ChatConversation target: '#x'.
  sm := [:id | SMessage new id: id; target: '#x'; author: 'bob'; text: 't'; time: 0; reactions: #(); edited: false; deleted: false; yourself].
  2001 to: 4000 do: [:i | c add: (sm value: i)].
  c add: (sm value: 10).
  {c messages size. c messages first id. c hasId: 10} printNl.
  c add: (sm value: 4001).
  {c messages size. c messages first id. c messages last id. c hasId: 10. (c messageId: 4001) id} printNl.
  "--- compte des réponses : comme threadOf:"
  c := ChatConversation target: '#y'.
  #(#(1 nil) #(2 1) #(3 2) #(4 nil) #(5 4) #(6 99) #(7 3) #(8 6)) do: [:p |
    c add: ((SMessage new id: (p at: 1); target: '#y'; author: 'a'; text: 't'; time: 0; reactions: #(); edited: false; deleted: false; yourself) replyTo: (p at: 2); yourself)].
  (#(1 4 6 99) collect: [:i | (c threadCount: i) -> (c threadOf: i) size]) printNl.
  ca disconnect. cb disconnect. srv stop
]
