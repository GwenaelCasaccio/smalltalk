"#canal et @pseudo dans la discussion : reconnaissance dans un texte, mention de soi, notification
 d'un utilisateur mentionné qui n'est pas membre du canal (pas pour un message direct), références
 soulignées dans la vue, Ctrl+clic (canal rejoint, canal à rejoindre, conversation directe), menu
 du message, complétion par Tab"
Eval [
  | refs srv until d s typeIn ca cb cc tc m row ctrlClick cands notes |
  refs := [:t | (ChatProtocol referencesIn: t) collect: [:r | {r at: 1. r at: 2. r at: 3. r at: 4}]].
  (refs value: 'salut @bob, viens dans #dev-ops !') printNl.
  (refs value: '(#a) [@b] @c: "#d"') printNl.
  (refs value: 'a@b.org x.org/#top @ # @Bob #') printNl.
  (refs value: '`#code @x` puis #ok') printNl.
  (refs value: '@' , (String new: 21 withAll: $a) , ' #' , (String new: 30 withAll: $b)) printNl.
  (refs value: '') printNl.
  "--- serveur : alice et bob dans #dev, carol non"
  ChatClient knownHostsPath: '/refs/known_hosts'.
  srv := ChatServer new directory: '/refsrv'; port: 7730; iterations: 2; rateLimit: 0; presenceDelay: 0; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv addAccount: 'bob' password: 'secret2'.
  srv addAccount: 'carol' password: 'secret3'.
  srv startInBackground.
  ChatClient knownHosts remember: 'localhost:7730' pin: srv spkiPin.
  until := [:cond | | n | n := 0. [cond value or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  ca := (ChatClient host: 'localhost' port: 7730 nick: 'alice' password: 'secret1') reconnect: false; yourself.
  cb := (ChatClient host: 'localhost' port: 7730 nick: 'bob' password: 'secret2') reconnect: false; yourself.
  ca connect. cb connect.
  (until value: [ca isConnected and: [cb isConnected]]) printNl.
  ca join: '#dev'. cb join: '#dev'.
  (until value: [(ca channels includes: '#dev') and: [cb channels includes: '#dev']]) printNl.
  {ca mentionsMe: 'hé @alice'. ca mentionsMe: 'hé @alice-x'. ca mentionsMe: 'a@alice'. ca mentionsMe: '`@alice`'. ca mentionsMe: '@alice!'} printNl.
  "--- l'outil de carol (sur le bureau)"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  typeIn := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
  cc := (ChatClient host: 'localhost' port: 7730 nick: 'carol' password: 'secret3') reconnect: false; yourself.
  notes := OrderedCollection new.
  cc onEvent: [:e :x | e == #mention ifTrue: [notes add: x]].
  tc := ChatTool openIn: d client: cc.
  (until value: [cc isConnected and: [cc channels includes: '#general']]) printNl.
  tc select: '#general'.
  (until value: [(ca online includes: 'carol')]) printNl.
  "bob mentionne carol (pas membre de #dev) et alice (membre) dans #dev"
  cb post: 'salut @carol et @alice, voyez #general et #dev' to: '#dev'.
  (until value: [notes notEmpty]) printNl.
  (until value: [(ca conversation: '#dev') messages notEmpty]) printNl.
  "the tool's own process notes the mention outside the open channel"
  until value: [tc lastOutsideMention notNil and: [(d message indexOfSubstring: 'Mention de bob dans #dev') > 0]].
  {notes size. notes first class name. notes first target. notes first author. notes first text} printNl.
  (cc conversation: '#dev') messages size printNl.
  tc lastOutsideMention target printNl.
  ((d message indexOfSubstring: 'Mention de bob dans #dev') > 0) printNl.
  "un message direct qui cite carol ne lui est pas montré"
  cb post: '@carol est au courant ?' to: '@alice'.
  (until value: [(ca conversation: '@bob') messages notEmpty]) printNl.
  (Delay forMilliseconds: 100) wait.
  notes size printNl.
  "--- dans la vue de carol : références soulignées, Ctrl+clic"
  cb post: 'pour @carol : #dev ou @alice' to: '#general'.
  (until value: [(cc conversation: '#general') messages notEmpty]) printNl.
  tc refresh.
  d draw.
  row := tc messages rows detect: [:r | (r at: 1) == #text].
  (row at: 2) printNl.
  ((row at: 4) collect: [:r | (r at: 1) -> (r at: 2)]) printNl.
  ((tc messages referenceIn: row atX: 9) at: 2) printNl.
  (tc messages referenceIn: row atX: 3) printNl.
  (Attr describe: (s attrAtX: tc messages absoluteX + 9 y: tc messages absoluteY + (tc messages rows indexOf: row) - 1 - tc messages topRow)) printNl.
  (Attr describe: (s attrAtX: tc messages absoluteX + 16 y: tc messages absoluteY + (tc messages rows indexOf: row) - 1 - tc messages topRow)) printNl.
  ctrlClick := [:x | | y |
    y := (tc messages rows indexOf: row) - 1 - tc messages topRow.
    tc messages handleMouse: (MouseEvent basicNew setButton: 0 action: 1 x: x y: y mods: 4)].
  "@alice : conversation directe"
  ctrlClick value: (Utf8 columnsOf: ((row at: 2) copyFrom: 1 to: ((row at: 2) indexOfSubstring: '@alice') - 1)).
  tc current printNl.
  "#dev (pas rejoint) : confirmation, puis rejoint"
  tc select: '#general'.
  ctrlClick value: (Utf8 columnsOf: ((row at: 2) copyFrom: 1 to: ((row at: 2) indexOfSubstring: '#dev') - 1)).
  (d overlay notNil and: [(d overlay label indexOfSubstring: 'Rejoindre #dev') > 0]) printNl.
  typeIn value: 'o'.
  (until value: [cc channels includes: '#dev']) printNl.
  tc current printNl.
  "@carol (soi) : rien"
  tc select: '#general'.
  ctrlClick value: (Utf8 columnsOf: ((row at: 2) copyFrom: 1 to: ((row at: 2) indexOfSubstring: '@carol') - 1)).
  tc current printNl.
  "--- menu du message : ses références"
  m := (cc conversation: '#general') messages last.
  (((tc messageActions: m) collect: [:a | a key]) select: [:k | (k startsWith: 'Aller') or: [k startsWith: 'Message direct']]) printNl.
  "--- complétion par Tab"
  d activate: tc window.
  tc window focusView: tc input.
  tc input text: ''.
  typeIn value: 'merci @b'.
  d handleEvent: Key tab.
  tc input text printNl.
  typeIn value: 'et #'.
  d handleEvent: Key tab.
  tc input text printNl.
  d message printNl.
  typeIn value: 'g'.
  d handleEvent: Key tab.
  tc input text printNl.
  tc input text: 'rien'.
  tc input wantsTab printNl.
  ca disconnect. cb disconnect. cc disconnect. srv stop
]
