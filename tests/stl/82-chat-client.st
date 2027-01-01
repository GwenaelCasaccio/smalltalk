"Client de discussion contre un serveur dans la même VM (réseau et TLS simulés) : empreinte
 inconnue refusée puis acceptée et retenue, empreinte changée refusée, mauvais mot de passe,
 historique, messages, non-lus, mentions, conversation active, fils, réactions, sujet, membres,
 canaux, messages directs, présence, reconnexion automatique"
Eval [
  | srv until mk a b events c m k b2 |
  ChatClient knownHostsPath: '/chat-client/known_hosts'.
  srv := ChatServer new directory: '/srv'; port: 7500; iterations: 2; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv addAccount: 'bob' password: 'secret2'.
  srv addAccount: 'carol' password: 'secret3'.
  srv startInBackground.
  until := [:cond | | n | n := 0. [cond value or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  mk := [:nick :pw | (ChatClient host: 'localhost' port: 7500 nick: nick password: pw) reconnect: false; yourself].

  "--- empreinte inconnue : refusée par défaut ; acceptée : retenue"
  a := mk value: 'alice' value: 'secret1'.
  a connect.
  (until value: [a state == #refused]) printNl.
  ((a lastError indexOfSubstring: 'server key not accepted') > 0) printNl.
  (ChatClient knownHosts pinFor: 'localhost:7500') printNl.
  a := mk value: 'alice' value: 'secret1'.
  a reconnect: true; delays: #(50).
  events := OrderedCollection new.
  a onEvent: [:e :d | events add: e].
  a trust: [:pin | pin = srv spkiPin].
  a connect.
  (until value: [a isConnected]) printNl.
  ((ChatClient knownHosts pinFor: 'localhost:7500') = srv spkiPin) printNl.
  (a fingerprint = srv fingerprint and: [a spkiPin = srv spkiPin]) printNl.
  a channels printNl.
  a serverName printNl.
  "--- mauvais mot de passe ; empreinte changée"
  b := mk value: 'bob' value: 'faux'.
  b connect.
  (until value: [b state == #refused]) printNl.
  b lastError printNl.
  "another server (another key) where a different key was remembered: refused, for good (no
   retry), with the reason; the known key stays"
  m := ChatServer new directory: '/srv2'; port: 7501; iterations: 2; yourself.
  m startInBackground.
  ChatClient knownHosts remember: 'localhost:7501' pin: (String new: 64 withAll: $a).
  b := (ChatClient host: 'localhost' port: 7501 nick: 'bob' password: 'secret2') delays: #(50); yourself.
  b trust: [:pin | true].
  b connect.
  (until value: [b state == #refused]) printNl.
  ((b lastError indexOfSubstring: 'server key changed for localhost:7501') > 0) printNl.
  ((b lastError indexOfSubstring: m spkiPin) > 0) printNl.
  ((ChatClient knownHosts pinFor: 'localhost:7501') = (String new: 64 withAll: $a)) printNl.
  m stop.
  "--- reconnexion automatique d'alice après le redémarrage du serveur (même certificat : même empreinte)"
  srv stop.
  (until value: [a isConnected not]) printNl.
  srv := ChatServer new directory: '/srv'; port: 7500; iterations: 2; yourself.
  srv startInBackground.
  (until value: [a isConnected]) printNl.
  "--- échanges"
  b := mk value: 'bob' value: 'secret2'.
  b connect.
  (until value: [b isConnected]) printNl.
  (until value: [(a online includes: 'bob')]) printNl.
  a active: '#general'.
  b post: 'bonjour alice' to: '#general'.
  (until value: [(a conversation: '#general') messages notEmpty]) printNl.
  c := a conversation: '#general'.
  (c messages collect: [:x | x author -> x text]) asArray printNl.
  c unread printNl.
  a active: nil.
  b post: 'tu es là @alice ?' to: '#general'.
  b post: 'et @alicex non' to: '#general'.
  (until value: [c messages size = 3]) printNl.
  (Array with: c unread with: c mentions) printNl.
  (events includes: #mention) printNl.
  a active: '#general'.
  (Array with: c unread with: c mentions) printNl.
  "--- fil et réactions"
  m := c messages first.
  a post: 'oui' to: '#general' replyTo: m id.
  (until value: [(c replyCount: m id) = 1]) printNl.
  (c roots collect: [:x | x text]) asArray printNl.
  b react: ':tada:' to: m id in: '#general'.
  (until value: [(c messageId: m id) reactions notEmpty]) printNl.
  (c messageId: m id) reactions printNl.
  "--- modification et suppression (b est l'auteur du premier message)"
  b edit: m id in: '#general' text: 'bonjour alice !'.
  (until value: [(c messageId: m id) edited]) printNl.
  (c messageId: m id) text printNl.
  (b lastOwnIn: '#general') text printNl.
  a post: 'à supprimer' to: '#general'.
  (until value: [(a lastOwnIn: '#general') notNil and: [(a lastOwnIn: '#general') text = 'à supprimer']]) printNl.
  a delete: (a lastOwnIn: '#general') id in: '#general'.
  (until value: [(c messages last) deleted]) printNl.
  (Array with: c messages last text with: (a lastOwnIn: '#general') text) printNl.
  "--- canaux, sujet, membres"
  a join: '#dev'.
  (until value: [a channels includes: '#dev']) printNl.
  a topic: 'Smalltalk' in: '#dev'.
  (until value: [(a conversation: '#dev') topic = 'Smalltalk']) printNl.
  (a conversation: '#dev') members printNl.
  a leave: '#dev'.
  (until value: [(a channels includes: '#dev') not]) printNl.
  "--- message direct"
  a direct: 'bob'.
  a post: 'secret' to: '@bob'.
  (until value: [(b conversation: '@alice') messages notEmpty]) printNl.
  ((b conversation: '@alice') messages first text) printNl.
  b directs printNl.
  "--- messages directs annoncés à la connexion, le plus récent d'abord, avec leur historique"
  k := mk value: 'carol' value: 'secret3'.
  k connect.
  (until value: [k isConnected]) printNl.
  k direct: 'bob'.
  k post: 'coucou bob' to: '@bob'.
  (until value: [(b conversation: '@carol') messages notEmpty]) printNl.
  b2 := mk value: 'bob' value: 'secret2'.
  b2 connect.
  (until value: [b2 isConnected and: [(b2 conversation: '@alice') messages notEmpty and: [(b2 conversation: '@carol') messages notEmpty]]]) printNl.
  b2 directs printNl.
  ((b2 conversation: '@alice') messages first text) printNl.
  k directs printNl.
  "un nouveau message réordonne ; une conversation ouverte ici, encore vide, est en tête"
  a post: 'encore' to: '@bob'.
  (until value: [(b2 conversation: '@alice') messages size = 2]) printNl.
  b2 directs printNl.
  b2 direct: 'zoe'.
  b2 directs printNl.
  b2 disconnect. k disconnect.
  (until value: [(srv online includes: 'carol') not]) printNl.
  "--- erreur rapportée"
  m := OrderedCollection new.
  a onEvent: [:e :d | e == #error ifTrue: [m add: d]].
  a post: 'x' to: '#inconnu'.
  (until value: [m notEmpty]) printNl.
  m first printNl.
  a disconnect. b disconnect.
  "les deux déconnexions sont traitées par le serveur dans l'ordre où elles arrivent : attendre les deux"
  (until value: [(srv online includes: 'alice') not and: [(srv online includes: 'bob') not]]) printNl.
  srv online printNl.
  a state printNl.
  srv stop
]
