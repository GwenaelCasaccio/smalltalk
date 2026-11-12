"Outil Discussion au bureau, contre un serveur dans la même VM : barre latérale (canaux, non-lus,
 présence), messages (jour, heure, auteur, repli, réponses, réactions, mentions), saisie, commandes,
 menu d'un message (répondre, réagir, fil), notifications, invite masquée, confiance d'un serveur"
Eval [
  | srv until d s ta tb ca cb lines typeIn w |
  KnownServers path: '/tool/known'.
  srv := ChatServer new directory: '/srv'; port: 7700; iterations: 2; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv addAccount: 'bob' password: 'secret2'.
  srv startInBackground.
  until := [:cond | | n | n := 0. [cond value or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  typeIn := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
  "--- empreinte inconnue : question à l'utilisateur (o)"
  ca := (ChatClient host: 'localhost' port: 7700 nick: 'alice' password: 'secret1') reconnect: false; yourself.
  ta := ChatTool openIn: d client: ca.
  (until value: [d overlay notNil]) printNl.
  ((d overlay label indexOfSubstring: 'inconnu') > 0) printNl.
  typeIn value: 'o'.
  (until value: [ca isConnected]) printNl.
  (until value: [ta sidebar labels includes: '▸ #general']) printNl.
  ta sidebar labels printNl.
  "--- un second utilisateur (empreinte déjà retenue)"
  cb := (ChatClient host: 'localhost' port: 7700 nick: 'bob' password: 'secret2') reconnect: false; yourself.
  tb := ChatTool openIn: d client: cb.
  (until value: [cb isConnected and: [ca online includes: 'bob']]) printNl.
  d activate: ta window.
  ta refresh.
  (ta sidebar labels includes: '  ● bob') printNl.
  "--- envoyer depuis la saisie ; la ligne de bob arrive chez alice"
  d activate: tb window.
  tb window focusView: tb input.
  typeIn value: 'bonjour à tous, voici un message assez long pour être replié sur plusieurs lignes dans la vue des messages'.
  d handleEvent: Key enter.
  (until value: [(ca conversation: '#general') messages size = 1]) printNl.
  d activate: ta window.
  ta refresh.
  d draw.
  (ta messages rows collect: [:r | r at: 1]) printNl.
  ((ta messages rows at: 2) at: 2) printNl.
  ((ta messages rows at: 1) at: 2) printNl.
  "--- non-lus et mention (alice regarde un autre canal)"
  ta join: '#dev'.
  (until value: [ca channels includes: '#dev']) printNl.
  ta select: '#dev'.
  cb post: 'hé @alice regarde' to: '#general'.
  (until value: [(ca conversation: '#general') unread = 1]) printNl.
  ta refresh.
  (ta sidebar labels detect: [:l | (l indexOfSubstring: '#general') > 0]) printNl.
  d activate: tb window.
  cb post: 'encore @alice' to: '#general'.
  (until value: [(ca conversation: '#general') unread = 2]) printNl.
  (until value: [(d message indexOfSubstring: 'Mention de bob') > 0]) printNl.
  d activate: ta window.
  ta select: '#general'.
  (ca conversation: '#general') unread printNl.
  ta window title printNl.
  "--- répondre et réagir par le menu d'un message"
  w := (ca conversation: '#general') messages first.
  ((ta messageActions: w) collect: [:a | a key]) printNl.
  ((ta messageActions: w) first) value value.
  (ta replyTo text size > 0) printNl.
  typeIn value: 'ma réponse'.
  d handleEvent: Key enter.
  (until value: [((ca conversation: '#general') replyCount: w id) = 1]) printNl.
  ta replyTo printNl.
  (((ta messageActions: w) detect: [:a | a key = 'Réagir ▸']) value first) value value.
  (until value: [((ca conversation: '#general') messageId: w id) reactions notEmpty]) printNl.
  d draw.
  ((ta messages rows select: [:r | (r at: 1) == #meta]) collect: [:r | r at: 2]) printNl.
  "--- ses propres messages : modifier, supprimer (menu) ; ↑ dans une saisie vide"
  ca post: 'à moi' to: '#general'.
  (until value: [((ca conversation: '#general') roots anySatisfy: [:x | x author = 'alice'])]) printNl.
  w := (ca conversation: '#general') roots detect: [:x | x author = 'alice'].
  ((ta messageActions: w) collect: [:a | a key]) printNl.
  ((ta messageActions: w) detect: [:a | a key = 'Modifier…']) value value.
  d overlay input text printNl.
  d overlay input text: 'à moi (corrigé)'.
  d handleEvent: Key enter.
  (until value: [w edited]) printNl.
  d draw.
  ((ta messages rows detect: [:r | (r at: 3) == w and: [(r at: 1) == #head]]) at: 2) printNl.
  ta window focusView: ta input.
  d handleEvent: Key up.
  d overlay label printNl.
  d overlay input text printNl.
  d handleEvent: Key escape.
  ((ta messageActions: w) detect: [:a | a key = 'Supprimer…']) value value.
  typeIn value: 'o'.
  (until value: [w deleted]) printNl.
  d draw.
  ((ta messages rows select: [:r | (r at: 1) == #gone]) collect: [:r | r at: 2]) printNl.
  ((ta messageActions: w) collect: [:a | a key]) printNl.
  w := (ca conversation: '#general') messages first.
  "le fil dans une fenêtre"
  ta showThread: w.
  d draw.
  (d active content rows select: [:r | (r at: 1) == #head]) size printNl.
  d close: d active.
  "--- commandes"
  ta window focusView: ta input.
  typeIn value: '/topic Le canal principal'.
  d handleEvent: Key enter.
  (until value: [(ca conversation: '#general') topic = 'Le canal principal']) printNl.
  ta refresh.
  typeIn value: '/msg bob coucou'.
  d handleEvent: Key enter.
  (until value: [(cb conversation: '@alice') messages notEmpty]) printNl.
  ta current printNl.
  typeIn value: '/inconnue'.
  d handleEvent: Key enter.
  d message printNl.
  typeIn value: '/list'.
  d handleEvent: Key enter.
  (until value: [d overlay notNil]) printNl.
  (d overlay entries collect: [:a | a key]) printNl.
  d handleEvent: Key escape.
  d overlay printNl.
  "--- invite masquée"
  d promptSecret: 'Mot de passe :' then: [:p | p printNl].
  typeIn value: 'abc'.
  d draw.
  (s lines anySatisfy: [:l | (l indexOfSubstring: 'Mot de passe : •••') > 0]) printNl.
  (s lines anySatisfy: [:l | (l indexOfSubstring: 'abc') > 0]) printNl.
  d handleEvent: Key enter.
  "--- fermeture : déconnexion"
  d close: ta window.
  (until value: [(srv online includes: 'alice') not]) printNl.
  d close: tb window.
  srv stop
]
