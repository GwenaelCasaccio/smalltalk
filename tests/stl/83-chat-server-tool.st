"Application « Forum (serveur de discussion) » (réseau simulé) : réglages enregistrés, comptes
 (login, mot de passe, courriel) gérés serveur arrêté puis en marche, démarrer / arrêter, en
 ligne, déconnecter, supprimer (connexions fermées), redémarrage (comptes relus), formulaire au
 clavier, confirmation à la fermeture quand le serveur tourne"
Eval [
  | until s d t login upTo a b m typeIn words |
  until := [:cond | | n | n := 0. [cond value or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  login := [:nick :pw | | sock c |
    sock := (TlsStream connectTo: 'localhost' port: 7810 pin: t server fingerprint) waitConnected; yourself.
    c := ChatProtocol channel: sock.
    c send: (CLogin new nick: nick; password: pw; create: false; yourself).
    c].
  upTo := [:c :cls | | x | [(x := c receive) isNil or: [x isKindOf: cls]] whileFalse. x].
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  typeIn := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
  t := ChatServerTool launchIn: d.
  t isRunning printNl.
  "--- réglages (serveur arrêté), gardés dans ~/.st/chat/server"
  (t applySettings: (Dictionary new at: #directory put: '/forum'; at: #host put: '127.0.0.1'; at: #port put: 'x';
    at: #tls put: true; at: #openRegistration put: false; at: #database put: false; at: #rateLimit put: '0';
    at: #iterations put: '2'; at: #keep put: '100'; yourself)) printNl.
  (t applySettings: (Dictionary new at: #directory put: '/forum'; at: #host put: '127.0.0.1'; at: #port put: '7810';
    at: #tls put: true; at: #openRegistration put: false; at: #database put: false; at: #rateLimit put: '0';
    at: #iterations put: '2'; at: #keep put: '100'; yourself)) printNl.
  (Fs exists: '/home/.st/chat/server') printNl.
  ((ChatServerTool savedSettings) copyFrom: 1 to: 6) printNl.
  "--- comptes, serveur arrêté"
  (t createUser: 'alice' password: 'secret1' email: 'alice@example.org') printNl.
  (t createUser: 'bob' password: 'secret2' email: '') printNl.
  (t createUser: 'alice' password: 'xxxx' email: '') printNl.
  (t createUser: 'carol' password: 'x' email: '') printNl.
  (t createUser: 'carol' password: 'secret3' email: 'pas une adresse') printNl.
  (t createUser: 'Carol' password: 'secret3' email: '') printNl.
  t rows printNl.
  "fichier accounts : pseudo itérations sel haché [courriel]"
  words := (Fs read: '/forum/accounts') splitLines collect: [:l | l substrings].
  (words collect: [:w | {w first. w size. w size = 5 ifTrue: [w last] ifFalse: [nil]}]) printNl.
  (ChatServer validEmail: 'a@b') printNl.
  (#('' 'a@b.org' '@b' 'a@' 'a b@c' 'a@b@c') collect: [:x | ChatServer validEmail: x]) printNl.
  "--- démarrer ; alice se connecte"
  t startServer.
  t isRunning printNl.
  t statusText printNl.
  (t server fingerprint size = 64) printNl.
  (t server spkiPin = (t infoText splitLines at: 3) substrings last) printNl.
  a := login value: 'alice' value: 'secret1'.
  (upTo value: a value: SWelcome) nick printNl.
  (until value: [t refresh. t rows first at: 3]) printNl.
  t rows printNl.
  (t infoText splitLines collect: [:l | (l indexOf: $:) > 0 ifTrue: [l copyFrom: 1 to: (l indexOf: $:)] ifFalse: [l]]) printNl.
  (t infoText splitLines at: 1) printNl.
  (t infoText splitLines at: 5) printNl.
  "--- courriel, mot de passe, déconnecter"
  (t setEmail: 'alice@autre.org' for: 'alice') printNl.
  (t setEmail: 'non' for: 'alice') printNl.
  (t setEmail: 'x@y' for: 'zoe') printNl.
  (t server emailOf: 'alice') printNl.
  (t setPassword: 'nouveau2' for: 'bob') printNl.
  (t setPassword: 'x' for: 'bob') printNl.
  b := login value: 'bob' value: 'secret2'.
  (upTo value: b value: SRefused) reason printNl.
  b := login value: 'bob' value: 'nouveau2'.
  (upTo value: b value: SWelcome) nick printNl.
  t kickUser: 'alice'.
  t statusText printNl.
  (until value: [a receive isNil]) printNl.
  "supprimer : ses connexions sont fermées"
  t deleteUser: 'bob'.
  (until value: [b receive isNil]) printNl.
  t rows printNl.
  "--- arrêter, puis redémarrer : comptes relus"
  t stopServer.
  t isRunning printNl.
  t statusText printNl.
  (t infoText splitLines at: 1) printNl.
  t startServer.
  a := login value: 'alice' value: 'secret1'.
  (upTo value: a value: SWelcome) nick printNl.
  (t server emailOf: 'alice') printNl.
  b := login value: 'bob' value: 'nouveau2'.
  (upTo value: b value: SRefused) reason printNl.
  "--- au clavier : n ouvre le formulaire (login, mot de passe, courriel), Entrée valide"
  d activate: t window.
  t window focusView: t table.
  d handleEvent: $n value.
  typeIn value: 'dave'.
  d handleEvent: Key tab.
  typeIn value: 'secret4'.
  d handleEvent: Key tab.
  typeIn value: 'dave@exemple.fr'.
  d handleEvent: Key enter.
  t statusText printNl.
  t rows printNl.
  "--- fermer pendant que le serveur tourne : confirmation"
  d close: t window.
  (d windows includes: t window) printNl.
  d handleEvent: Key enter.
  (d windows includes: t window) printNl.
  t isRunning printNl.
  "--- base objet : courriel gardé dans la base, relu par un nouveau serveur"
  t := ChatServerTool launchIn: d.
  (t applySettings: (Dictionary new at: #directory put: '/forumdb'; at: #host put: '127.0.0.1'; at: #port put: '7811';
    at: #tls put: false; at: #openRegistration put: true; at: #database put: true; at: #rateLimit put: '0';
    at: #iterations put: '2'; at: #keep put: '100'; yourself)) printNl.
  (t createUser: 'eve' password: 'secret5' email: 'eve@base.org') printNl.
  t startServer.
  (t infoText splitLines at: 1) printNl.
  (t infoText splitLines at: 4) printNl.
  t stopServer.
  (Fs exists: '/forumdb/accounts') printNl.
  t rows printNl
]
