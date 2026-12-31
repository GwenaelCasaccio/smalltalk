"Discussion : dans la ligne « ↳ n réponses (ouvrir le fil) », seul ce texte est souligné (avant :
 toute la largeur de la vue)"
Eval [
  | srv until s d ca ta i y x ul txt w |
  ChatClient knownHostsPath: '/ul/known_hosts'.
  srv := ChatServer new directory: '/srvul'; port: 7710; iterations: 2; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv startInBackground.
  until := [:cond | | n | n := 0. [cond value or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  ca := (ChatClient host: 'localhost' port: 7710 nick: 'alice' password: 'secret1') reconnect: false; yourself.
  ta := ChatTool openIn: d client: ca.
  (until value: [d overlay notNil]) printNl.
  d handleEvent: $o value.
  (until value: [ca isConnected and: [ta current = '#general']]) printNl.
  ca post: 'racine' to: '#general'.
  (until value: [(ca conversation: '#general') messages notEmpty]) printNl.
  w := (ca conversation: '#general') messages first.
  ca post: 'réponse' to: '#general' replyTo: w id.
  (until value: [((ca conversation: '#general') threadCount: w id) = 1]) printNl.
  ta refresh.
  d draw.
  txt := '↳ 1 réponse (ouvrir le fil)'.
  i := (1 to: s lines size) detect: [:k | (s lines at: k) includesSubstring: txt].
  y := i - 1.
  x := Utf8 columnsOf: ((s lines at: i) copyFrom: 1 to: ((s lines at: i) indexOfSubstring: txt) - 1).
  ul := [:col | ((s attrAtX: col y: y) bitAnd: Attr underline) ~= 0].
  "le texte souligné, ni l'indentation ni la suite de la ligne"
  {ul value: x. ul value: x + (Utf8 columnsOf: txt) - 1} printNl.
  {ul value: x - 1. ul value: x + (Utf8 columnsOf: txt)} printNl.
  d close: ta window.
  srv stop
]
