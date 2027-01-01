"Discussion (façon Slack), entièrement en Smalltalk, sans HTTP ni JSON : sockets TLS (88-net.st),
 trames Wire (88-wire.st), messages typés décodés par le registre #chat (le récepteur fait
 autorité). Canaux (#nom), messages directs (@pseudo), historique, présence, sujets, fils de
 réponses (replyTo), réactions, modification et suppression par l'auteur (edited, deleted : un
 message supprimé reste, vidé, pour ses réponses) ; comptes enregistrés côté serveur (PBKDF2). Ce fichier : le
 protocole (ChatMsg et ses sous-classes, ChatProtocol registry) et le serveur (ChatServer : un
 processus par connexion, état commun sous verrou, journal des messages en trames Wire relu au
 démarrage). Client : 99-chatclient.st ; outil du bureau : 99-chattool.st."

Error subclass: ChatError [ ]

"--- messages (champs typés dans ChatProtocol registry)"
Object subclass: ChatMsg [
  isChatMsg [ ^true ]
  printOn: aStream [ aStream nextPutAll: self class name ]
]
"client → serveur"
ChatMsg subclass: CLogin [
  | nick password create |
  nick [ ^nick ] nick: x [ nick := x ]
  password [ ^password ] password: x [ password := x ]
  "vrai : créer le compte (si le serveur accepte les inscriptions)"
  create [ ^create == true ] create: x [ create := x ]
]
ChatMsg subclass: CJoin [ | channel | channel [ ^channel ] channel: x [ channel := x ] ]
ChatMsg subclass: CLeave [ | channel | channel [ ^channel ] channel: x [ channel := x ] ]
ChatMsg subclass: CTopic [
  | channel topic |
  channel [ ^channel ] channel: x [ channel := x ]
  topic [ ^topic ] topic: x [ topic := x ]
]
"target : '#canal' ou '@pseudo' ; replyTo : numéro du message parent (fil), ou nil"
ChatMsg subclass: CPost [
  | target text replyTo |
  target [ ^target ] target: x [ target := x ]
  text [ ^text ] text: x [ text := x ]
  replyTo [ ^replyTo ] replyTo: x [ replyTo := x ]
]
"ajoute ou retire (bascule) sa réaction emoji au message id"
ChatMsg subclass: CReact [
  | target id emoji |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
  emoji [ ^emoji ] emoji: x [ emoji := x ]
]
"les count messages avant le numéro before (nil : les derniers)"
ChatMsg subclass: CHistory [
  | target before count |
  target [ ^target ] target: x [ target := x ]
  before [ ^before ] before: x [ before := x ]
  count [ ^count ] count: x [ count := x ]
]
"modifie (texte) ou supprime son propre message id"
ChatMsg subclass: CEdit [
  | target id text |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
  text [ ^text ] text: x [ text := x ]
]
ChatMsg subclass: CDelete [
  | target id |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
]
ChatMsg subclass: CList [ ]
ChatMsg subclass: CPing [ ]
ChatMsg subclass: CPassword [
  | old new |
  old [ ^old ] old: x [ old := x ]
  new [ ^new ] new: x [ new := x ]
]
"serveur → client"
ChatMsg subclass: SWelcome [
  | nick channels server directs |
  "messages directs de l'utilisateur, le plus récent d'abord : #('@pseudo' n° du dernier message)…"
  directs [ ^directs ifNil: [#()] ] directs: x [ directs := x ]
  nick [ ^nick ] nick: x [ nick := x ]
  channels [ ^channels ] channels: x [ channels := x ]
  server [ ^server ] server: x [ server := x ]
]
ChatMsg subclass: SRefused [ | reason | reason [ ^reason ] reason: x [ reason := x ] ]
ChatMsg subclass: SError [ | text | text [ ^text ] text: x [ text := x ] ]
"reactions : Array de #(emoji pseudo pseudo…)"
ChatMsg subclass: SMessage [
  | id target author time text replyTo reactions edited deleted |
  id [ ^id ] id: x [ id := x ]
  target [ ^target ] target: x [ target := x ]
  author [ ^author ] author: x [ author := x ]
  time [ ^time ] time: x [ time := x ]
  text [ ^text ] text: x [ text := x ]
  replyTo [ ^replyTo ] replyTo: x [ replyTo := x ]
  reactions [ ^reactions ifNil: [#()] ] reactions: x [ reactions := x ]
  "modifié par son auteur ; supprimé (texte vidé, gardé pour ses réponses)"
  edited [ ^edited == true ] edited: x [ edited := x ]
  deleted [ ^deleted == true ] deleted: x [ deleted := x ]
  "copie vue par un autre destinataire (messages directs : la cible est l'interlocuteur)"
  copyWithTarget: t [ ^self copy target: t; yourself ]
  printOn: aStream [ aStream nextPutAll: 'SMessage('; print: id; space; nextPutAll: (target ifNil: ['?']); space; nextPutAll: (author ifNil: ['?']); nextPutAll: ': '; nextPutAll: (text ifNil: ['']); nextPut: $) ]
]
ChatMsg subclass: SReactions [
  | target id reactions |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
  reactions [ ^reactions ] reactions: x [ reactions := x ]
]
ChatMsg subclass: SEdited [
  | target id text |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
  text [ ^text ] text: x [ text := x ]
]
ChatMsg subclass: SDeleted [
  | target id |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
]
ChatMsg subclass: SHistory [
  | target messages more |
  target [ ^target ] target: x [ target := x ]
  messages [ ^messages ] messages: x [ messages := x ]
  "vrai : il y a des messages plus anciens"
  more [ ^more == true ] more: x [ more := x ]
]
"channels : Array de #(nom sujet membres)"
ChatMsg subclass: SChannels [ | channels | channels [ ^channels ] channels: x [ channels := x ] ]
ChatMsg subclass: SChannel [
  | name topic members |
  name [ ^name ] name: x [ name := x ]
  topic [ ^topic ] topic: x [ topic := x ]
  members [ ^members ] members: x [ members := x ]
]
ChatMsg subclass: SLeft [ | channel | channel [ ^channel ] channel: x [ channel := x ] ]
"présence : à la connexion, online = Array des pseudos connectés (liste complète) ; ensuite,
 seulement les changements, regroupés par le serveur (arrived, departed : Arrays de pseudos) ;
 nick + here = un seul changement (forme d'avant, encore comprise par le client)"
ChatMsg subclass: SPresence [
  | nick online here arrived departed |
  nick [ ^nick ] nick: x [ nick := x ]
  online [ ^online ] online: x [ online := x ]
  here [ ^here == true ] here: x [ here := x ]
  arrived [ ^arrived ifNil: [(nick notNil and: [here == true]) ifTrue: [{nick}] ifFalse: [#()]] ]
  arrived: x [ arrived := x ]
  departed [ ^departed ifNil: [(nick notNil and: [here == false]) ifTrue: [{nick}] ifFalse: [#()]] ]
  departed: x [ departed := x ]
  isFull [ ^online notNil ]
]
ChatMsg subclass: SPong [ ]
"mention de son pseudo (@pseudo) dans un canal dont on n'est pas membre : le message, pour la
 notification (il n'est pas ajouté à une conversation)"
ChatMsg subclass: SMention [
  | target id author text |
  target [ ^target ] target: x [ target := x ]
  id [ ^id ] id: x [ id := x ]
  author [ ^author ] author: x [ author := x ]
  text [ ^text ] text: x [ text := x ]
]
ChatMsg subclass: SOk [ | text | text [ ^text ] text: x [ text := x ] ]

Object subclass: ChatProtocol [
  Registry := nil.
  "le registre #chat (le même des deux côtés ; celui du récepteur fait autorité)"
  ChatProtocol class >> registry [ ^Registry ifNil: [Registry := self buildRegistry] ]
  ChatProtocol class >> nickType [ ^DataType string max: 20 ]
  ChatProtocol class >> textType [ ^DataType string max: 4000 ]
  ChatProtocol class >> targetType [ ^DataType string max: 64 ]
  ChatProtocol class >> idType [ ^DataType integer min: 1 ]
  ChatProtocol class >> buildRegistry [
    | r s nick text target id reactions msg |
    r := DataRegistry new.
    s := DataType string max: 200.
    nick := self nickType. text := self textType. target := self targetType. id := self idType.
    reactions := DataType arrayOf: ((DataType arrayOf: (DataType string max: 32)) max: 101).
    r register: CLogin fields: {#nick -> nick. #password -> (DataType string max: 200). #create -> (DataType optional: DataType boolean)}.
    r register: CJoin fields: {#channel -> target}.
    r register: CLeave fields: {#channel -> target}.
    r register: CTopic fields: {#channel -> target. #topic -> s}.
    r register: CPost fields: {#target -> target. #text -> text. #replyTo -> (DataType optional: id)}.
    r register: CReact fields: {#target -> target. #id -> id. #emoji -> (DataType string max: 32)}.
    r register: CHistory fields: {#target -> target. #before -> (DataType optional: id). #count -> (DataType integer min: 1 max: 200)}.
    r register: CEdit fields: {#target -> target. #id -> id. #text -> text}.
    r register: CDelete fields: {#target -> target. #id -> id}.
    r register: CList fields: #().
    r register: CPing fields: #().
    r register: CPassword fields: {#old -> s. #new -> s}.
    r register: SWelcome fields: {#nick -> nick. #channels -> (DataType arrayOf: target). #server -> s.
      #directs -> (DataType optional: ((DataType arrayOf: (DataType arrayOf: (DataType union: {target. id}))) max: 200))}.
    r register: SRefused fields: {#reason -> s}.
    r register: SError fields: {#text -> s}.
    msg := DataType object: SMessage.
    r register: SMessage fields: {#id -> id. #target -> target. #author -> nick. #time -> DataType integer.
      #text -> (DataType string max: 4000). #replyTo -> (DataType optional: id). #reactions -> (DataType optional: reactions).
      #edited -> (DataType optional: DataType boolean). #deleted -> (DataType optional: DataType boolean)}.
    r register: SEdited fields: {#target -> target. #id -> id. #text -> text}.
    r register: SDeleted fields: {#target -> target. #id -> id}.
    r register: SReactions fields: {#target -> target. #id -> id. #reactions -> reactions}.
    r register: SHistory fields: {#target -> target. #messages -> ((DataType arrayOf: msg) max: 200). #more -> (DataType optional: DataType boolean)}.
    r register: SChannels fields: {#channels -> (DataType arrayOf: (DataType arrayOf: (DataType union: {s. DataType integer})))}.
    r register: SChannel fields: {#name -> target. #topic -> s. #members -> (DataType arrayOf: nick)}.
    r register: SLeft fields: {#channel -> target}.
    r register: SPresence fields: {#nick -> (DataType optional: nick). #online -> (DataType optional: (DataType arrayOf: nick)). #here -> (DataType optional: DataType boolean).
      #arrived -> (DataType optional: (DataType arrayOf: nick)). #departed -> (DataType optional: (DataType arrayOf: nick))}.
    r register: SPong fields: #().
    r register: SMention fields: {#target -> target. #id -> id. #author -> nick. #text -> (DataType string max: 4000)}.
    r register: SOk fields: {#text -> s}.
    r root: #msg put: (DataType kindOf: ChatMsg).
    ^r
  ]
  "références d'un texte : #canal et @pseudo (lettres minuscules, chiffres, - et _ ; 30 et 20
   caractères au plus), pas collées à ce qui précède (une adresse a@b.org, x.org/#ancre ne comptent
   pas), rien entre accents graves ; Array de #(genre nom début fin) — genre #channel ou #user,
   nom sans # ni @, positions en octets (fin comprise, # ou @ compris)"
  ChatProtocol class >> referencesIn: aString [
    | r i n code |
    r := OrderedCollection new.
    (aString isString and: [(aString includes: $#) or: [aString includes: $@]]) ifFalse: [^#()].
    i := 1. n := aString size. code := false.
    [i <= n] whileTrue: [| ch |
      ch := aString at: i.
      ch = $` ifTrue: [code := code not].
      (code not and: [(ch = $# or: [ch = $@]) and: [i = 1 or: [(self isNameStop: (aString at: i - 1))]]])
        ifTrue: [| j max |
          j := i + 1.
          max := ch = $# ifTrue: [30] ifFalse: [20].
          [j <= n and: [self isNameChar: (aString at: j)]] whileTrue: [j := j + 1].
          (j > (i + 1) and: [j - i - 1 <= max]) ifTrue: [
            r add: {ch = $# ifTrue: [#channel] ifFalse: [#user]. aString copyFrom: i + 1 to: j - 1. i. j - 1}].
          i := j]
        ifFalse: [i := i + 1]].
    ^r asArray
  ]
  ChatProtocol class >> isNameChar: c [ ^(c value between: 97 and: 122) or: [(c value between: 48 and: 57) or: [c = $- or: [c = $_]]] ]
  "ce qui peut précéder une référence : blanc, ponctuation ouvrante ou séparatrice (pas une lettre,
   un chiffre, ni . / : @ # - _ qui la colleraient à un mot, une adresse ou un chemin)"
  ChatProtocol class >> isNameStop: c [
    c value <= 32 ifTrue: [^true].
    ^'([{<,;!?"''*' includes: c
  ]
  "pseudo, nom de canal : lettres minuscules, chiffres, - et _"
  ChatProtocol class >> validName: aString max: n [
    (aString isString and: [aString size between: 1 and: n]) ifFalse: [^false].
    ^aString allSatisfy: [:c | (c value between: 97 and: 122) or: [(c value between: 48 and: 57) or: [c = $- or: [c = $_]]]]
  ]
  ChatProtocol class >> channel: aSocket [ ^MessageChannel on: aSocket registry: self registry root: #msg ]
]

"--- serveur. Répertoire : accounts (une ligne par compte : pseudo itérations sel haché),
 channels (trame Wire : #(nom sujet membres…)), log (trames Wire des SMessage / SReactions, relues
 au démarrage), cert.pem / key.pem (TLS, créés au premier démarrage). Conversations : clé
 '#canal' ou '@a|b' (pseudos triés) ; les messages directs sont livrés à chacun avec l'autre pour
 cible."
Object subclass: ChatServer [
  | dir port host tls name openRegistration iterations server lock accounts channels convs sessions nextId keep log running onChange database store rateLimit onlineNicks arrived departed presenceDue presenceDelay logSize logIndex logDeltas convIds lastFrameRef framesSinceSnap snapshotEvery loaded dmIndex loadInfo accountsLoaded onTrace |
  ChatServer class >> new [ ^self basicNew init ]
  init [
    port := 7443. host := '0.0.0.0'. tls := true. name := 'st-chat'.
    openRegistration := false. iterations := 100000. keep := 1000. rateLimit := 30.
    lock := Semaphore forMutualExclusion.
    accounts := Dictionary new. channels := Dictionary new. convs := Dictionary new. sessions := Dictionary new.
    onlineNicks := SortedCollection new.
    arrived := OrderedCollection new. departed := OrderedCollection new. presenceDue := false. presenceDelay := 100.
    nextId := 1. running := false.
    snapshotEvery := 2000. loaded := false. dmIndex := Dictionary new. accountsLoaded := false.
    self resetLogState
  ]
  resetLogState [
    logSize := 0. logIndex := Dictionary new. logDeltas := Dictionary new. convIds := Dictionary new.
    lastFrameRef := 0. framesSinceSnap := 0
  ]
  "--- réglages"
  "réglages modifiables (outil du serveur, variables d'environnement) : paires #(clé valeur…)"
  ChatServer class >> settingKeys [ ^#(#directory #host #port #tls #openRegistration #database #rateLimit #iterations #keep) ]
  settings [
    ^{#directory. dir ifNil: [Fs absolute: '~/.st/chat-server']. #host. host. #port. port. #tls. tls.
      #openRegistration. openRegistration. #database. database == true. #rateLimit. rateLimit ifNil: [0].
      #iterations. iterations. #keep. keep}
  ]
  "applique les paires connues (les autres sont ignorées) ; avant le démarrage"
  settings: pairs [
    1 to: pairs size - 1 by: 2 do: [:i | | k |
      k := pairs at: i.
      (ChatServer settingKeys includes: k) ifTrue: [self perform: (k , ':') asSymbol with: (pairs at: i + 1)]]
  ]
  "serveur réglé par les variables d'environnement ST_CHAT_* (voir runFromEnvironment)"
  ChatServer class >> fromEnvironment [
    | srv env accounts |
    env := [:k :default | | v | v := Fs getenv: k. (v isNil or: [v isEmpty]) ifTrue: [default] ifFalse: [v]].
    srv := self new.
    srv directory: (env value: 'ST_CHAT_DIR' value: '~/.st/chat-server');
      host: (env value: 'ST_CHAT_HOST' value: '0.0.0.0');
      port: (env value: 'ST_CHAT_PORT' value: '7443') asInteger;
      openRegistration: (env value: 'ST_CHAT_OPEN' value: '0') = '1';
      tls: (env value: 'ST_CHAT_PLAIN' value: '0') ~= '1';
      database: (env value: 'ST_CHAT_DB' value: '0') = '1';
      rateLimit: (env value: 'ST_CHAT_RATE' value: '30') asInteger;
      iterations: (env value: 'ST_CHAT_ITER' value: '100000') asInteger;
      keep: (env value: 'ST_CHAT_KEEP' value: '1000') asInteger.
    accounts := (env value: 'ST_CHAT_ACCOUNTS' value: '') substrings.
    accounts do: [:a | | i |
      i := a indexOf: $:.
      (i > 1 and: [(srv hasAccount: (a copyFrom: 1 to: i - 1)) not])
        ifTrue: [srv addAccount: (a copyFrom: 1 to: i - 1) password: (a copyFrom: i + 1 to: a size)]].
    ^srv
  ]
  "serveur sans interface (st --chat-server) : réglé par l'environnement, ne rend jamais la main.
   ST_CHAT_DIR répertoire (comptes, canaux, journal, certificat ; ~/.st/chat-server),
   ST_CHAT_HOST adresse d'écoute (0.0.0.0), ST_CHAT_PORT port (7443 ; 0 : choisi par le système),
   ST_CHAT_OPEN 1 : inscription libre, ST_CHAT_ACCOUNTS 'alice:motdepasse bob:autre' (créés s'ils
   manquent), ST_CHAT_PLAIN 1 : sans TLS, ST_CHAT_DB 1 : base objet, ST_CHAT_RATE requêtes par
   connexion et par 10 s (30 ; 0 : sans limite), ST_CHAT_ITER itérations PBKDF2 (100000),
   ST_CHAT_KEEP messages gardés en mémoire par conversation (1000). Au démarrage, le fichier ready
   du répertoire contient « port empreinte clé » (the certificate's SHA-256 and the key's SPKI pin). Journal des connexions (connexion, refus, erreur,
   départ) sur la sortie standard."
  ChatServer class >> runFromEnvironment [
    | srv |
    srv := self fromEnvironment.
    srv onTrace: [:line | Transcript showCr: 'chat: ' , line; flush].
    srv start.
    srv trace: 'écoute sur ' , srv port printString , (srv fingerprint ifNil: [' sans TLS'] ifNotNil: [:f | ' (TLS, empreinte ' , f , ', clé ' , (srv spkiPin ifNil: ['-']) , ')']).
    ^srv run
  ]
  directory: aPath [ dir := Fs absolute: aPath ]
  directory [ ^dir ]
  port: n [ port := n ]
  port [ ^server isNil ifTrue: [port] ifFalse: [server port] ]
  host: aString [ host := aString ]
  tls: aBoolean [ tls := aBoolean ]
  name: aString [ name := aString ]
  "inscription libre (CLogin create: true) ; sinon comptes créés par addAccount:password:"
  openRegistration: aBoolean [ openRegistration := aBoolean ]
  iterations: n [ iterations := n ]
  "changements de présence regroupés pendant ms millisecondes avant d'être diffusés (100 ; 0 :
   tout de suite) : une vague de départs ou d'arrivées (coupure réseau) ne coûte qu'une trame par
   client au lieu d'une par changement"
  presenceDelay: ms [ presenceDelay := ms ]
  "bloc sans argument appelé à chaque arrivée ou départ d'un pseudo et à chaque compte créé, changé
   ou supprimé (parfois sous le verrou : il ne doit que noter ou poster, sans appeler le serveur)"
  onChange: aBlock [ onChange := aBlock ]
  noteChange [ onChange isNil ifFalse: [onChange value] ]
  "bloc d'un argument (une ligne de texte) appelé pour chaque événement d'une connexion : arrivée,
   session ouverte, refus, erreur qui la ferme, départ (nil : pas de journal)"
  onTrace: aBlock [ onTrace := aBlock ]
  trace: aString [ onTrace isNil ifFalse: [[onTrace value: aString] on: Error do: [:e | nil]] ]
  "requêtes permises par connexion et par 10 s (30 ; nil ou 0 : sans limite, pour les bancs)"
  rateLimit: n [ rateLimit := (n isNil or: [n = 0]) ifTrue: [nil] ifFalse: [n] ]
  "messages gardés en mémoire par conversation ; les plus anciens restent accessibles (réactions,
   modification, suppression, réponses, historique) : relus dans le journal ou dans la base"
  keep: n [ keep := n ]
  "fichiers : point de reprise (fichier snapshot) écrit tous les n messages et changements ajoutés
   au journal, et à l'arrêt ; au démarrage, seul le journal écrit après lui est relu (nil : jamais)"
  snapshotEvery: n [ snapshotEvery := n ]
  "données dans une base objet (répertoire db du serveur) au lieu des fichiers accounts, channels, log"
  database: aBoolean [ database := aBoolean ]
  usesDatabase [ ^database == true ]
  store [ ^store ]
  "dernier démarrage (fichiers) : #(point-de-reprise-repris trames-relues-dans-le-journal)"
  loadInfo [ ^loadInfo ]
  isRunning [ ^running ]
  fingerprint [ ^server isNil ifTrue: [nil] ifFalse: [server fingerprint] ]
  "the SHA-256 of the server's public key: what clients are asked to trust and remember"
  spkiPin [ ^(tls and: [server notNil]) ifTrue: [server config identity spkiPin] ifFalse: [nil] ]
  path: f [
    dir isNil ifTrue: [self directory: '~/.st/chat-server'].
    (Fs exists: dir) ifFalse: [Mkdir new parents: dir].
    ^dir , '/' , f
  ]
  "--- comptes : pseudo -> #(itérations sel haché courriel) (courriel : '' si aucun). Les comptes
   sont lus au premier besoin (avant le démarrage aussi : l'administration d'un serveur arrêté)"
  hash: password salt: salt [ ^Crypto pbkdf2: password salt: salt iterations: iterations ]
  "(sous verrou)"
  ensureAccounts [ accountsLoaded ifFalse: [accountsLoaded := true. self loadAccounts] ]
  addAccount: nick password: password [ ^self addAccount: nick password: password email: '' ]
  addAccount: nick password: password email: mail [
    (ChatProtocol validName: nick max: 20) ifFalse: [^ChatError signal: 'invalid nick: ' , nick printString].
    password size < 4 ifTrue: [^ChatError signal: 'password too short'].
    (ChatServer validEmail: mail) ifFalse: [^ChatError signal: 'invalid email: ' , mail printString].
    ^lock critical: [
      self ensureAccounts.
      (accounts includesKey: nick) ifTrue: [ChatError signal: 'account exists: ' , nick].
      self setPassword: password for: nick email: mail.
      nick]
  ]
  "courriel : vide, ou une adresse sans blanc ni contrôle, avec un seul @ entre deux parties non vides"
  ChatServer class >> validEmail: aString [
    | i |
    aString isString ifFalse: [^false].
    aString isEmpty ifTrue: [^true].
    aString size > 254 ifTrue: [^false].
    (aString anySatisfy: [:c | c value <= 32 or: [c value = 127]]) ifTrue: [^false].
    i := aString indexOf: $@.
    ^i > 1 and: [i < aString size and: [(aString count: [:c | c = $@]) = 1]]
  ]
  "(sous verrou)"
  setPassword: password for: nick [ self setPassword: password for: nick email: ((self emailIn: nick) ifNil: ['']) ]
  setPassword: password for: nick email: mail [
    | salt |
    salt := Crypto randomHex: 16.
    accounts at: nick put: (Array with: iterations with: salt with: (self hash: password salt: salt) with: mail).
    self saveAccount: nick
  ]
  "(sous verrou) courriel d'un compte ('' si aucun ; nil si le compte n'existe pas)"
  emailIn: nick [
    | a |
    a := accounts at: nick ifAbsent: [^nil].
    ^a size >= 4 ifTrue: [a at: 4] ifFalse: ['']
  ]
  "--- administration (outil du serveur) : erreurs = ChatError"
  hasAccount: nick [ ^lock critical: [self ensureAccounts. accounts includesKey: nick] ]
  emailOf: nick [ ^lock critical: [self ensureAccounts. self emailIn: nick] ]
  email: mail for: nick [
    (ChatServer validEmail: mail) ifFalse: [^ChatError signal: 'invalid email: ' , mail printString].
    lock critical: [| a |
      self ensureAccounts.
      a := accounts at: nick ifAbsent: [ChatError signal: 'no account: ' , nick].
      accounts at: nick put: (Array with: (a at: 1) with: (a at: 2) with: (a at: 3) with: mail).
      self saveAccount: nick]
  ]
  "nouveau mot de passe choisi par l'administrateur (les connexions ouvertes restent)"
  resetPassword: password for: nick [
    password size < 4 ifTrue: [^ChatError signal: 'password too short'].
    lock critical: [
      self ensureAccounts.
      (accounts includesKey: nick) ifFalse: [ChatError signal: 'no account: ' , nick].
      self setPassword: password for: nick]
  ]
  "compte retiré ; ses connexions sont fermées"
  removeAccount: nick [
    lock critical: [self ensureAccounts. accounts removeKey: nick ifAbsent: [nil]. self saveAccount: nick].
    self disconnect: nick
  ]
  "ferme toutes les connexions de nick ; rend leur nombre"
  disconnect: nick [
    | l |
    l := lock critical: [(sessions at: nick ifAbsent: [#()]) copy].
    l do: [:ses | ses close].
    ^l size
  ]
  "comptes : #(pseudo courriel en-ligne) triés par pseudo"
  accountInfos [
    ^lock critical: [
      self ensureAccounts.
      accounts keys asArray sort collect: [:k | {k. self emailIn: k. sessions includesKey: k}]]
  ]
  "(sous verrou)"
  saveAccount: nick [
    | a |
    self noteChange.
    self openStore isNil ifTrue: [
      "un compte créé ou changé : une ligne ajoutée (la dernière d'un pseudo l'emporte à la
       relecture) ; avant, tout le fichier était réécrit à chaque compte (quadratique) ; un compte
       retiré : fichier réécrit"
      a := accounts at: nick ifAbsent: [nil].
      a isNil ifTrue: [^self saveAccounts].
      ^Fs append: (self path: 'accounts') with: (self accountLine: nick account: a)].
    store account: nick put: (accounts at: nick ifAbsent: [nil])
  ]
  "pseudo itérations sel haché [courriel]"
  accountLine: k account: a [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: k; space; print: (a at: 1); space; nextPutAll: (a at: 2); space; nextPutAll: (a at: 3).
    (a size >= 4 and: [(a at: 4) notEmpty]) ifTrue: [s space; nextPutAll: (a at: 4)].
    s nl.
    ^s contents
  ]
  accountNames [ ^lock critical: [self ensureAccounts. accounts keys asArray sort] ]
  checkPassword: password for: nick [
    | a |
    a := accounts at: nick ifAbsent: [nil].
    a isNil ifTrue: [^false].
    ^Crypto constantTimeEquals: (Crypto pbkdf2: password salt: (a at: 2) iterations: (a at: 1)) with: (a at: 3)
  ]
  saveAccounts [
    | s |
    s := WriteStream on: String new.
    accounts keysAndValuesDo: [:k :a | s nextPutAll: (self accountLine: k account: a)].
    Fs write: (self path: 'accounts') with: s contents
  ]
  "(sous verrou, une fois : ensureAccounts)"
  loadAccounts [
    self openStore isNil ifFalse: [^store accounts keysAndValuesDo: [:k :a | accounts at: k put: a]].
    (Fs exists: (self path: 'accounts')) ifFalse: [^self].
    (Fs read: (self path: 'accounts')) splitLines do: [:l | | w |
      w := l substrings.
      (w size between: 4 and: 5) ifTrue: [
        accounts at: (w at: 1) put: (Array with: (w at: 2) asInteger with: (w at: 3) with: (w at: 4)
          with: (w size = 5 ifTrue: [w at: 5] ifFalse: ['']))]]
  ]
  "--- canaux : nom -> #(sujet membres) ; membres toujours triés (SortedCollection : pas de tri
   de toute la liste à chaque connexion)"
  channel: n [ ^channels at: n ifAbsent: [nil] ]
  ensureChannel: n [ ^channels at: n ifAbsent: [channels at: n put: (Array with: '' with: SortedCollection new)] ]
  saveChannels [
    self openStore isNil ifFalse: [^store channels: (channels keys asArray collect: [:k | | c |
      c := channels at: k. {k. c at: 1. (c at: 2) asArray}])].
    Fs write: (self path: 'channels') with: (Wire encode: (channels keys asArray sort collect: [:k | | c |
      c := channels at: k. {k. c at: 1. (c at: 2) asArray}]))
  ]
  loadChannels [
    self openStore isNil ifFalse: [^store channels do: [:c |
      channels at: (c at: 1) put: (Array with: (c at: 2) with: (c at: 3) asSortedCollection)]].
    (Fs exists: (self path: 'channels')) ifFalse: [^self].
    ([Wire decode: (Fs read: (self path: 'channels'))] on: WireError do: [:e | #()]) do: [:c |
      channels at: (c at: 1) put: (Array with: (c at: 2) with: (c at: 3) asSortedCollection)]
  ]
  "--- conversations"
  "messages en mémoire de la conversation (rien n'est créé : remember:in: s'en charge)"
  conv: key [ ^convs at: key ifAbsent: [#()] ]
  dmKey: a with: b [ ^a < b ifTrue: ['@' , a , '|' , b] ifFalse: ['@' , b , '|' , a] ]
  "cible vue par nick pour une conversation"
  target: key for: nick [
    | i |
    (key at: 1) = $# ifTrue: [^key].
    i := key indexOf: $|.
    ^(key copyFrom: 2 to: i - 1) = nick ifTrue: ['@' , (key copyFrom: i + 1 to: key size)] ifFalse: ['@' , (key copyFrom: 2 to: i - 1)]
  ]
  "clé de la conversation que nick désigne par target, nil si elle lui est interdite"
  keyOf: target for: nick [
    | n c |
    (target isString and: [target size > 1]) ifFalse: [^nil].
    n := target copyFrom: 2 to: target size.
    c := self channel: n.
    (target at: 1) = $# ifTrue: [^(c notNil and: [(c at: 2) includes: nick]) ifTrue: [target] ifFalse: [nil]].
    (target at: 1) = $@ ifTrue: [^(accounts includesKey: n) ifTrue: [self dmKey: nick with: n] ifFalse: [nil]].
    ^nil
  ]
  "pseudos qui voient la conversation"
  viewers: key [
    | i |
    (key at: 1) = $# ifTrue: [^((self channel: (key copyFrom: 2 to: key size)) ifNil: [#(nil #())]) at: 2].
    i := key indexOf: $|.
    ^Array with: (key copyFrom: 2 to: i - 1) with: (key copyFrom: i + 1 to: key size)
  ]
  "messages directs de nick (sous verrou) : #('@autre' n° du dernier message), le plus récent
   d'abord, 200 au plus"
  directsOf: nick [
    | r |
    r := OrderedCollection new.
    "dmIndex : pseudo -> clés de ses conversations directes (tenu par remember:in:)"
    (dmIndex at: nick ifAbsent: [#()]) do: [:k | | c |
      c := convs at: k ifAbsent: [nil].
      (c notNil and: [c notEmpty]) ifTrue: [r add: {self target: k for: nick. c last id}]].
    r := r asArray sort: [:a :b | (a at: 2) >= (b at: 2)].
    ^r size > 200 ifTrue: [r copyFrom: 1 to: 200] ifFalse: [r]
  ]
  "message id de la conversation key : en mémoire, sinon relu (nil s'il n'existe pas)"
  find: id in: key [ ^(self conv: key) detect: [:m | m id = id] ifNone: [self archived: id in: key] ]
  findLoaded: id in: key [ ^(self conv: key) detect: [:m | m id = id] ifNone: [nil] ]
  "--- messages sortis de la mémoire (sous verrou). Fichiers : chaque trame du journal est repérée
   (position du contenu << 20 + taille) : logIndex n° -> trame du SMessage, logDeltas n° -> trames
   des SReactions / SEdited / SDeleted, convIds clé -> n° dans l'ordre ; un message est relu puis ses
   changements rejoués. Base : octets du message (toujours à jour), liste des n° de la conversation."
  archived: id in: key [
    | m ref |
    (id isKindOf: SmallInteger) ifFalse: [^nil].
    self openStore isNil
      ifFalse: [m := self decode: (store messageBytes: id)]
      ifTrue: [
        ref := logIndex at: id ifAbsent: [^nil].
        m := self logMessageAt: ref.
        (m isKindOf: SMessage) ifTrue: [
          (logDeltas at: id ifAbsent: [#()]) do: [:r | (self logMessageAt: r) ifNotNil: [:d | self apply: d to: m]]]].
    ^((m isKindOf: SMessage) and: [m target = key]) ifTrue: [m] ifFalse: [nil]
  ]
  decode: bytes [
    bytes isNil ifTrue: [^nil].
    ^[ChatProtocol registry decode: (Wire decode: bytes) root: #msg] on: Error do: [:e | nil]
  ]
  logMessageAt: ref [
    ^self decode: ([Fs read: (self path: 'log') at: (ref bitShift: -20) size: (ref bitAnd: 1048575)] on: Error do: [:e | nil])
  ]
  apply: d to: x [
    (d isKindOf: SReactions) ifTrue: [x reactions: d reactions].
    (d isKindOf: SEdited) ifTrue: [x text: d text; edited: true].
    (d isKindOf: SDeleted) ifTrue: [x text: ''; deleted: true; reactions: #()]
  ]
  "trame du journal : contenu à la position pos (à partir de 0), n octets"
  noteLog: m at: pos size: n [
    | ref |
    ref := (pos bitShift: 20) + n.
    lastFrameRef := ref.
    framesSinceSnap := framesSinceSnap + 1.
    (m isKindOf: SMessage) ifTrue: [
      logIndex at: m id put: ref.
      (convIds at: m target ifAbsentPut: [OrderedCollection new]) add: m id.
      ^self].
    ((m isKindOf: SReactions) or: [(m isKindOf: SEdited) or: [m isKindOf: SDeleted]]) ifTrue: [
      (logDeltas at: m id ifAbsentPut: [OrderedCollection new]) add: ref]
  ]
  "les n derniers n° de la conversation key avant limit (nil : les derniers), dans l'ordre"
  archivedIdsIn: key before: limit count: n [
    | ids lo hi mid |
    n <= 0 ifTrue: [^#()].
    self openStore isNil ifFalse: [^store idsIn: key before: limit count: n].
    ids := convIds at: key ifAbsent: [^#()].
    lo := 1. hi := ids size + 1.
    limit isNil ifFalse: [
      [lo < hi] whileTrue: [
        mid := lo + hi // 2.
        (ids at: mid) < limit ifTrue: [lo := mid + 1] ifFalse: [hi := mid]]].
    ^((hi - n max: 1) to: hi - 1) asArray collect: [:i | ids at: i]
  ]
  "les n derniers messages de key avant le n° before (nil : les derniers), dans l'ordre : ceux en
   mémoire, complétés au besoin par les plus anciens"
  messagesIn: key before: before count: n [
    | sel ids old |
    sel := (self conv: key) asArray.
    before isNil ifFalse: [sel := sel select: [:m | m id < before]].
    sel size >= n ifTrue: [^sel copyFrom: sel size - n + 1 to: sel size].
    ids := self archivedIdsIn: key before: (sel isEmpty ifTrue: [before] ifFalse: [sel first id]) count: n - sel size.
    old := OrderedCollection new.
    ids do: [:i | (self archived: i in: key) ifNotNil: [:m | old add: m]].
    ^old asArray , sel
  ]
  remember: aMessage in: key [
    | c |
    c := convs at: key ifAbsent: [nil].
    c isNil ifTrue: [
      c := convs at: key put: OrderedCollection new.
      (key at: 1) = $@ ifTrue: [(self viewers: key) do: [:n | (dmIndex at: n ifAbsentPut: [Set new]) add: key]]].
    c addLast: aMessage.
    c size > keep ifTrue: [c removeFirst]
  ]
  "journal : trames Wire des SMessage (cible = clé) et SReactions"
  appendLog: aChatMsg [ ^self appendLog: aChatMsg message: aChatMsg ]
  "aChatMsg : le message ou son changement ; m : le message, à jour (sous verrou)"
  appendLog: aChatMsg message: m [
    | f |
    self openStore isNil ifFalse: [
      "base : chaque message est enregistré en entier (réactions, modification, suppression comprises)"
      ^store message: m id in: m target bytes: (Wire encode: (ChatProtocol registry encode: m root: #msg)) isNew: m == aChatMsg].
    f := Framing frame: (Wire encode: (ChatProtocol registry encode: aChatMsg root: #msg)).
    Fs append: (self path: 'log') with: f.
    self noteLog: aChatMsg at: logSize + 4 size: f size - 4.
    logSize := logSize + f size.
    (snapshotEvery notNil and: [framesSinceSnap >= snapshotEvery]) ifTrue: [self writeSnapshot]
  ]
  loadLog [
    | data p n m |
    self openStore isNil ifFalse: [
      nextId := nextId max: store nextId.
      store lastMessages: keep do: [:key :bytes |
        m := [ChatProtocol registry decode: (Wire decode: bytes) root: #msg] on: Error do: [:e | nil].
        (m isKindOf: SMessage) ifTrue: [self remember: m in: key]].
      ^self].
    loadInfo := {self loadSnapshot. nil}.
    (loadInfo at: 1) ifFalse: [
      convs := Dictionary new. dmIndex := Dictionary new.
      self resetLogState. self replayLogFrom: 0].
    loadInfo at: 2 put: framesSinceSnap.
    (snapshotEvery notNil and: [framesSinceSnap >= snapshotEvery]) ifTrue: [self writeSnapshot]
  ]
  "relit le journal à partir de la position start (début d'une trame, à partir de 0), par morceaux ;
   une fin déchirée (écriture interrompue) est coupée"
  replayLogFrom: start [
    | path size pos chunk bp n |
    path := self path: 'log'.
    logSize := start.
    (Fs exists: path) ifFalse: [^self].
    size := Fs size: path.
    pos := start.
    [pos + 4 <= size and: [
      chunk := Fs read: path at: pos size: (8388608 min: size - pos).
      bp := 1.
      [bp + 3 <= chunk size and: [n := self lengthIn: chunk at: bp. bp + 3 + n <= chunk size]] whileTrue: [
        self noteFrame: (self decode: (chunk copyFrom: bp + 4 to: bp + 3 + n)) at: pos + bp + 3 size: n.
        bp := bp + 4 + n].
      pos := pos + bp - 1.
      bp > 1]] whileTrue.
    pos < size ifTrue: [Fs truncate: path to: pos].
    logSize := pos
  ]
  lengthIn: aString at: i [
    ^((((aString at: i) value bitShift: 24) + ((aString at: i + 1) value bitShift: 16)) + ((aString at: i + 2) value bitShift: 8)) + (aString at: i + 3) value
  ]
  lengthBytes: n [ ^String with: (Character value: (n bitShift: -24)) with: (Character value: ((n bitShift: -16) bitAnd: 255)) with: (Character value: ((n bitShift: -8) bitAnd: 255)) with: (Character value: (n bitAnd: 255)) ]
  "une trame relue (nil si illisible : seulement repérée)"
  noteFrame: m at: pos size: n [
    (m isKindOf: SMessage) ifTrue: [self remember: m in: m target. nextId := nextId max: m id + 1].
    ((m isKindOf: SReactions) or: [(m isKindOf: SEdited) or: [m isKindOf: SDeleted]]) ifTrue: [
      (self findLoaded: m id in: m target) ifNotNil: [:x | self apply: m to: x]].
    m isNil
      ifTrue: [lastFrameRef := (pos bitShift: 20) + n. framesSinceSnap := framesSinceSnap + 1]
      ifFalse: [self noteLog: m at: pos size: n]
  ]
  "--- point de reprise (fichiers) : suite de trames Wire (longueur sur 4 octets) — en-tête
   {#chatsnap 1 taille-du-journal nextId dernière-trame SHA-256-de-ses-octets}, messages en mémoire
   {#m clé données…}, repères {#i n° trame…} {#d n° trames…} {#c clé n°…}, puis {#end}. Valable si
   le journal a au moins cette taille et que sa dernière trame est la même ; sinon tout est relu."
  snapshotPath [ ^self path: 'snapshot' ]
  frameSha: ref [
    ref = 0 ifTrue: [^''].
    ^Crypto sha256: (Fs read: (self path: 'log') at: (ref bitShift: -20) size: (ref bitAnd: 1048575))
  ]
  dataOf: m [ ^{m id. m target. m author. m time. m text. m replyTo. m reactions. m edited. m deleted} ]
  messageFrom: d [
    ^SMessage new id: (d at: 1); target: (d at: 2); author: (d at: 3); time: (d at: 4); text: (d at: 5);
      replyTo: (d at: 6); reactions: (d at: 7); edited: (d at: 8); deleted: (d at: 9); yourself
  ]
  "(sous verrou)"
  writeSnapshot [
    | s put items flush count tmp |
    s := WriteStream on: String new.
    put := [:x | | b | b := Wire encode: x. s nextPutAll: (self lengthBytes: b size); nextPutAll: b].
    put value: {#chatsnap. 1. logSize. nextId. lastFrameRef. self frameSha: lastFrameRef}.
    "morceaux de 20 000 valeurs au plus (Wire en relit 100 000 par trame)"
    flush := [:head | items isEmpty ifFalse: [put value: head , items asArray]. items := OrderedCollection new. count := 0].
    items := OrderedCollection new. count := 0.
    convs keysAndValuesDo: [:k :c |
      c do: [:m | items add: (self dataOf: m). count := count + 12 + (m reactions size * 4).
        count > 20000 ifTrue: [flush value: {#m. k}]].
      flush value: {#m. k}].
    logIndex keysAndValuesDo: [:id :ref | items add: id; add: ref. count := count + 2.
      count > 20000 ifTrue: [flush value: #(#i)]].
    flush value: #(#i).
    logDeltas keysAndValuesDo: [:id :refs | items add: id; add: refs asArray. count := count + 2 + refs size.
      count > 20000 ifTrue: [flush value: #(#d)]].
    flush value: #(#d).
    convIds keysAndValuesDo: [:k :ids |
      ids do: [:id | items add: id. count := count + 1. count > 20000 ifTrue: [flush value: {#c. k}]].
      flush value: {#c. k}].
    put value: #(#end).
    tmp := self snapshotPath , '.tmp'.
    Fs write: tmp with: s contents.
    Fs rename: tmp to: self snapshotPath.
    framesSinceSnap := 0
  ]
  "vrai si le point de reprise a été repris (puis la fin du journal relue)"
  loadSnapshot [
    | data |
    (Fs exists: self snapshotPath) ifFalse: [^false].
    data := Fs read: self snapshotPath.
    ^[self readSnapshot: data] on: Error do: [:e | false]
  ]
  readSnapshot: data [
    | p n x head msgs idx dlt cids ended |
    p := 1. msgs := OrderedCollection new. idx := Dictionary new. dlt := Dictionary new. cids := Dictionary new.
    ended := false.
    [ended not and: [p + 3 <= data size]] whileTrue: [
      n := self lengthIn: data at: p.
      p + 3 + n > data size ifTrue: [^false].
      x := Wire decode: (data copyFrom: p + 4 to: p + 3 + n).
      p := p + 4 + n.
      head isNil
        ifTrue: [
          ((x at: 1) == #chatsnap and: [(x at: 2) = 1]) ifFalse: [^false].
          ((Fs exists: (self path: 'log')) ifTrue: [Fs size: (self path: 'log')] ifFalse: [0]) >= (x at: 3) ifFalse: [^false].
          (self frameSha: (x at: 5)) = (x at: 6) ifFalse: [^false].
          head := x]
        ifFalse: [ | tag |
          tag := x at: 1.
          tag == #end ifTrue: [ended := true].
          tag == #m ifTrue: [3 to: x size do: [:i | msgs add: (x at: 2) -> (x at: i)]].
          tag == #i ifTrue: [2 to: x size by: 2 do: [:i | idx at: (x at: i) put: (x at: i + 1)]].
          tag == #d ifTrue: [2 to: x size by: 2 do: [:i | dlt at: (x at: i) put: (x at: i + 1) asOrderedCollection]].
          tag == #c ifTrue: [(cids at: (x at: 2) ifAbsentPut: [OrderedCollection new]) addAll: (x copyFrom: 3 to: x size)]]].
    ended ifFalse: [^false].
    msgs do: [:a | self remember: (self messageFrom: a value) in: a key].
    logIndex := idx. logDeltas := dlt. convIds := cids.
    nextId := nextId max: (head at: 4).
    lastFrameRef := head at: 5. framesSinceSnap := 0.
    self replayLogFrom: (head at: 3).
    ^true
  ]
  "--- démarrage : charge l'état, crée le certificat au besoin, écoute ; run = boucle d'acceptation"
  start [
    | cert |
    self path: 'log'.
    lock critical: [self ensureAccounts. self loadChannels. self loadLog].
    loaded := true.
    (self channel: 'general') isNil ifTrue: [self ensureChannel: 'general'. self saveChannels].
    tls ifTrue: [
      cert := self path: 'cert.pem'.
      (Fs exists: cert) ifFalse: [Crypto newCertificateIn: dir hosts: 'localhost,127.0.0.1'].
      "TLS in the image (TlsServer, ALPN st-chat/1); a client without ALPN is served too"
      server := TlsServer on: (ServerSocket listenOn: port host: host options: '')
        config: ((TlsConfig server: (TlsIdentity certificate: cert key: (self path: 'key.pem'))) alpn: #('st-chat/1'); yourself)]
    ifFalse: [server := ServerSocket listenOn: port host: host options: ''].
    running := true.
    "ready: the real port, the certificate's fingerprint and the key's pin (tools, tests)"
    Fs write: (self path: 'ready') with: self port printString , ' ' , (self fingerprint ifNil: ['-']) , ' ' , (self spkiPin ifNil: ['-']) , (String with: (Character value: 10)).
    ^self
  ]
  run [
    | s |
    server isNil ifTrue: [self start].
    [running and: [(s := server accept) notNil]] whileTrue: [
      [:sock | [self serve: sock] fork] value: s].
    ^self
  ]
  "démarre et accepte dans un processus à part ; rend le serveur"
  startInBackground [ self start. [self run] fork. ^self ]
  "base ouverte au premier besoin (nil sans base)"
  openStore [
    self usesDatabase ifFalse: [^nil].
    store isNil ifTrue: [store := ChatStore on: (self path: 'db')].
    ^store
  ]
  stop [
    running := false.
    (loaded and: [self usesDatabase not]) ifTrue: [lock critical: [self writeSnapshot]].
    store isNil ifFalse: [store close. store := nil].
    server isNil ifFalse: [server close].
    lock critical: [sessions do: [:l | l do: [:ses | ses close]]]
  ]
  "--- une connexion"
  "une erreur avant la session (trame illisible, forme du registre différente : client d'une autre
   version…) est notée puis renvoyée au client dans un SRefused ; après, seulement notée. Notée
   avant le refus : le journal a l'erreur avant toute connexion qui suit la réponse"
  serve: aSocket [
    | ch msg nick peer refused |
    ch := ChatProtocol channel: aSocket.
    peer := '?'.
    refused := false.
    "trame invalide : la raison part avant que le canal ferme la connexion"
    ch onInvalid: [:e | nick isNil ifTrue: [refused := true. self trace: peer error: e nick: nil. self refuse: e on: ch]].
    [aSocket waitConnectedMs: 30000.
     peer := [aSocket peer ifNil: ['?']] on: Error do: [:e | '?'].
     self trace: peer , ' : connexion'.
     msg := ch receive.
     nick := self login: msg on: ch.
     nick isNil
       ifTrue: [self trace: peer , ' : refusé (' , (msg isNil ifTrue: ['fermé avant le login'] ifFalse: [(msg isKindOf: CLogin) ifTrue: ['mauvais pseudo ou mot de passe pour ' , msg nick printString] ifFalse: [msg class name asString , ' au lieu de CLogin']]) , ')']
       ifFalse: [
         self trace: peer , ' : session de ' , nick.
         [[(msg := ch receive) notNil] whileTrue: [self handle: msg from: nick on: ch]]
           ensure: [self logout: nick channel: ch].
         self trace: peer , ' : départ de ' , nick]]
      on: Error do: [:e |
        (nick isNil and: [refused]) ifFalse: [self trace: peer error: e nick: nick].
        (nick isNil and: [refused not]) ifTrue: [self refuse: e on: ch]].
    aSocket close
  ]
  trace: peer error: e nick: nick [
    self trace: peer , (nick isNil ifTrue: [' : erreur avant la session, '] ifFalse: [' : erreur dans la session de ' , nick , ', '])
      , e class name asString , ' : ' , (e messageText ifNil: [''])
  ]
  refuse: anError on: ch [
    | why |
    why := anError class name asString , ' : ' , (anError messageText ifNil: ['']).
    self send: (SRefused new reason: (why size > 200 ifTrue: [why copyFrom: 1 to: 200] ifFalse: [why])) to: ch
  ]
  send: aChatMsg to: ch [ [ch send: aChatMsg] on: Error do: [:e | nil] ]
  login: msg on: ch [
    | nick first |
    (msg isKindOf: CLogin) ifFalse: [self send: (SRefused new reason: 'login expected') to: ch. ^nil].
    nick := msg nick.
    lock critical: [
      (msg create and: [openRegistration and: [(accounts includesKey: nick) not]]) ifTrue: [
        ((ChatProtocol validName: nick max: 20) and: [msg password size >= 4]) ifTrue: [
          self setPassword: msg password for: nick]]].
    (lock critical: [self checkPassword: msg password for: nick]) ifFalse: [
      self send: (SRefused new reason: 'bad nick or password') to: ch. ^nil].
    first := lock critical: [
      first := (sessions includesKey: nick) not.
      first ifTrue: [onlineNicks add: nick].
      (sessions at: nick ifAbsentPut: [OrderedCollection new]) add: ((ChatSession new nick: nick channel: ch) limit: rateLimit; yourself).
      channels keysAndValuesDo: [:k :c | (k = 'general' and: [((c at: 2) includes: nick) not]) ifTrue: [(c at: 2) add: nick. self saveChannels]].
      first].
    self send: (SWelcome new nick: nick; server: name;
      channels: (lock critical: [((channels keys select: [:k | ((channels at: k) at: 2) includes: nick]) collect: [:k | '#' , k]) asArray sort]);
      directs: (lock critical: [self directsOf: nick]); yourself) to: ch.
    (lock critical: [channels keys select: [:k | ((channels at: k) at: 2) includes: nick]]) do: [:k | self send: (self channelInfo: k) to: ch].
    "la liste complète pour la nouvelle connexion ; les autres n'apprennent qu'une arrivée"
    self send: (SPresence new nick: nick; online: self online; yourself) to: ch.
    first ifTrue: [self notePresence: nick here: true].
    ^nick
  ]
  logout: nick channel: ch [
    | gone |
    gone := lock critical: [ | l |
      l := (sessions at: nick ifAbsent: [OrderedCollection new]) reject: [:s | s channel == ch].
      l isEmpty
        ifTrue: [sessions removeKey: nick ifAbsent: [nil]. onlineNicks remove: nick ifAbsent: [nil]]
        ifFalse: [sessions at: nick put: l asOrderedCollection].
      l isEmpty].
    "parti seulement quand sa dernière connexion se ferme"
    gone ifTrue: [self notePresence: nick here: false]
  ]
  "pseudos connectés, triés (tenus à jour à chaque arrivée et départ)"
  online [ ^lock critical: [onlineNicks asArray] ]
  "arrivée ou départ de nick : noté, diffusé avec les autres changements après presenceDelay ms
   (la nouvelle connexion a déjà la liste complète : une arrivée en double ne change rien)"
  notePresence: nick here: aBoolean [
    | start |
    self noteChange.
    start := lock critical: [ | was |
      aBoolean
        ifTrue: [departed remove: nick ifAbsent: [nil]. (arrived includes: nick) ifFalse: [arrived add: nick]]
        ifFalse: [arrived remove: nick ifAbsent: [nil]. (departed includes: nick) ifFalse: [departed add: nick]].
      was := presenceDue.
      presenceDue := true.
      was not].
    start ifTrue: [
      presenceDelay = 0
        ifTrue: [self flushPresence]
        ifFalse: [[(Delay forMilliseconds: presenceDelay) wait. self flushPresence] fork]]
  ]
  "les changements notés, en une trame (encodée une fois) pour toutes les connexions"
  flushPresence [
    | a d f all |
    lock critical: [
      a := arrived asArray. d := departed asArray.
      arrived := OrderedCollection new. departed := OrderedCollection new.
      presenceDue := false.
      all := OrderedCollection new.
      sessions do: [:l | l do: [:x | all add: x channel]]].
    (a isEmpty and: [d isEmpty]) ifTrue: [^self].
    f := self frameOf: (SPresence new arrived: a; departed: d; yourself).
    all do: [:c | self sendFrame: f to: c]
  ]
  "trame prête à envoyer (mêmes octets pour tous les destinataires)"
  frameOf: aChatMsg [ ^Framing frame: (Wire encode: (ChatProtocol registry encode: aChatMsg root: #msg)) ]
  sendFrame: bytes to: ch [ [ch socket send: bytes] on: Error do: [:e | nil] ]
  "envoie aMsg (ou, pour un SMessage, sa copie vue par chacun) aux sessions des pseudos de key ;
   encodé une fois par cible vue (un canal : une fois ; un message direct : une par côté)"
  deliver: aMsg in: key [
    | targets frames retarget |
    targets := lock critical: [(self viewers: key) inject: OrderedCollection new into: [:a :n |
      (sessions at: n ifAbsent: [#()]) do: [:s | a add: n -> s]. a]].
    retarget := aMsg respondsTo: #target:.
    frames := Dictionary new.
    targets do: [:a | | t f |
      t := retarget ifTrue: [self target: key for: a key] ifFalse: [nil].
      f := frames at: t ifAbsent: [
        frames at: t put: (self frameOf: (retarget ifTrue: [aMsg copy target: t; yourself] ifFalse: [aMsg]))].
      self sendFrame: f to: a value channel]
  ]
  "copie prise sous le verrou (jamais appelé en le tenant) : un autre processus qui rejoint le canal
   ajoute à ses membres pendant la copie, qui pouvait garder un nil (DataError à l'encodage, la
   session fermée)"
  channelInfo: k [
    ^lock critical: [ | c |
      c := self channel: k.
      SChannel new name: '#' , k; topic: (c at: 1); members: (c at: 2) asArray; yourself]
  ]
  "--- requêtes"
  handle: msg from: nick on: ch [
    | session |
    session := lock critical: [(sessions at: nick ifAbsent: [#()]) detect: [:s | s channel == ch] ifNone: [nil]].
    (session notNil and: [session allow]) ifFalse: [^self send: (SError new text: 'slow down'; yourself) to: ch].
    (msg isKindOf: CPing) ifTrue: [^self send: SPong new to: ch].
    (msg isKindOf: CPost) ifTrue: [^self post: msg from: nick on: ch].
    (msg isKindOf: CHistory) ifTrue: [^self history: msg for: nick on: ch].
    (msg isKindOf: CJoin) ifTrue: [^self join: msg channel from: nick on: ch].
    (msg isKindOf: CLeave) ifTrue: [^self leave: msg channel from: nick on: ch].
    (msg isKindOf: CTopic) ifTrue: [^self topic: msg from: nick on: ch].
    (msg isKindOf: CReact) ifTrue: [^self react: msg from: nick on: ch].
    (msg isKindOf: CEdit) ifTrue: [^self edit: msg from: nick on: ch].
    (msg isKindOf: CDelete) ifTrue: [^self delete: msg from: nick on: ch].
    (msg isKindOf: CList) ifTrue: [^self send: (SChannels new channels: (lock critical: [channels keys asArray sort collect: [:k | | c |
      c := channels at: k. {'#' , k. c at: 1. (c at: 2) size}]]); yourself) to: ch].
    (msg isKindOf: CPassword) ifTrue: [^self password: msg for: nick on: ch].
    self send: (SError new text: 'unexpected ' , msg class name; yourself) to: ch
  ]
  channelName: aTarget [
    | n |
    (aTarget isString and: [aTarget size > 1 and: [(aTarget at: 1) = $#]]) ifFalse: [^nil].
    n := aTarget copyFrom: 2 to: aTarget size.
    ^(ChatProtocol validName: n max: 30) ifTrue: [n] ifFalse: [nil]
  ]
  join: aTarget from: nick on: ch [
    | n |
    n := self channelName: aTarget.
    n isNil ifTrue: [^self send: (SError new text: 'invalid channel ' , aTarget printString; yourself) to: ch].
    lock critical: [ | c |
      c := self ensureChannel: n.
      ((c at: 2) includes: nick) ifFalse: [(c at: 2) add: nick].
      self saveChannels].
    self deliver: (self channelInfo: n) in: '#' , n
  ]
  leave: aTarget from: nick on: ch [
    | n |
    n := self channelName: aTarget.
    (n isNil or: [(self channel: n) isNil]) ifTrue: [^self send: (SError new text: 'no channel ' , aTarget printString; yourself) to: ch].
    lock critical: [((self channel: n) at: 2) remove: nick ifAbsent: [nil]. self saveChannels].
    (lock critical: [sessions at: nick ifAbsent: [#()]]) do: [:s | self send: (SLeft new channel: '#' , n; yourself) to: s channel].
    self deliver: (self channelInfo: n) in: '#' , n
  ]
  topic: msg from: nick on: ch [
    | n |
    n := self channelName: msg channel.
    (n notNil and: [(self keyOf: msg channel for: nick) notNil]) ifFalse: [^self send: (SError new text: 'not a member of ' , msg channel printString; yourself) to: ch].
    lock critical: [(self channel: n) at: 1 put: msg topic. self saveChannels].
    self deliver: (self channelInfo: n) in: '#' , n
  ]
  post: msg from: nick on: ch [
    | key m |
    key := lock critical: [self keyOf: msg target for: nick].
    key isNil ifTrue: [^self send: (SError new text: 'cannot post to ' , msg target printString; yourself) to: ch].
    msg text isEmpty ifTrue: [^self send: (SError new text: 'empty message'; yourself) to: ch].
    m := lock critical: [
      (msg replyTo notNil and: [(self find: msg replyTo in: key) isNil]) ifTrue: [nil] ifFalse: [
        m := SMessage new id: nextId; target: key; author: nick; time: Fs wallClock first; text: msg text; replyTo: msg replyTo; reactions: #(); yourself.
        nextId := nextId + 1.
        self remember: m in: key.
        self appendLog: m.
        m]].
    m isNil ifTrue: [^self send: (SError new text: 'no message ' , msg replyTo printString; yourself) to: ch].
    self deliver: m in: key.
    self notifyMentions: m in: key
  ]
  "@pseudo dans un canal : les utilisateurs mentionnés qui ne le voient pas (pas membres) et qui
   sont connectés reçoivent un SMention ; pas pour un message direct (il resterait privé)"
  notifyMentions: m in: key [
    | names targets f |
    (key at: 1) = $# ifFalse: [^self].
    names := ((ChatProtocol referencesIn: m text) select: [:x | (x at: 1) == #user]) collect: [:x | x at: 2].
    names isEmpty ifTrue: [^self].
    targets := lock critical: [ | seen viewers |
      seen := Set new.
      viewers := self viewers: key.
      names inject: OrderedCollection new into: [:a :n |
        ((seen includes: n) not and: [n ~= m author and: [(viewers includes: n) not and: [accounts includesKey: n]]]) ifTrue: [
          seen add: n.
          (sessions at: n ifAbsent: [#()]) do: [:x | a add: x channel]].
        a]].
    targets isEmpty ifTrue: [^self].
    f := self frameOf: (SMention new target: key; id: m id; author: m author; text: m text; yourself).
    targets do: [:c | self sendFrame: f to: c]
  ]
  react: msg from: nick on: ch [
    | key m r |
    key := lock critical: [self keyOf: msg target for: nick].
    key isNil ifTrue: [^self send: (SError new text: 'cannot react in ' , msg target printString; yourself) to: ch].
    r := lock critical: [
      m := self find: msg id in: key.
      m isNil ifTrue: [nil] ifFalse: [ | rs e |
        rs := (m reactions collect: [:x | x asOrderedCollection]) asOrderedCollection.
        e := rs detect: [:x | x first = msg emoji] ifNone: [nil].
        e isNil ifTrue: [rs add: (OrderedCollection with: msg emoji with: nick)] ifFalse: [
          (e includes: nick) ifTrue: [e remove: nick] ifFalse: [e add: nick].
          e size = 1 ifTrue: [rs remove: e]].
        m reactions: (rs collect: [:x | x asArray]) asArray.
        self appendLog: (SReactions new target: key; id: m id; reactions: m reactions; yourself) message: m.
        SReactions new target: key; id: m id; reactions: m reactions; yourself]].
    r isNil ifTrue: [^self send: (SError new text: 'no message ' , msg id printString; yourself) to: ch].
    self deliver: r in: key
  ]
  "son propre message, pas supprimé : le message, sinon le texte de l'erreur"
  ownMessage: id in: target for: nick [
    | key m |
    key := self keyOf: target for: nick.
    key isNil ifTrue: [^'cannot access ' , target printString].
    m := self find: id in: key.
    m isNil ifTrue: [^'no message ' , id printString].
    m author = nick ifFalse: [^'not your message'].
    m deleted ifTrue: [^'message deleted'].
    ^m
  ]
  edit: msg from: nick on: ch [
    | m r |
    msg text isEmpty ifTrue: [^self send: (SError new text: 'empty message'; yourself) to: ch].
    r := lock critical: [
      m := self ownMessage: msg id in: msg target for: nick.
      m isString ifTrue: [m] ifFalse: [
        m text: msg text; edited: true.
        r := SEdited new target: m target; id: m id; text: m text; yourself.
        self appendLog: r message: m.
        r]].
    r isString ifTrue: [^self send: (SError new text: r; yourself) to: ch].
    self deliver: r in: r target
  ]
  delete: msg from: nick on: ch [
    | m r |
    r := lock critical: [
      m := self ownMessage: msg id in: msg target for: nick.
      m isString ifTrue: [m] ifFalse: [
        m text: ''; deleted: true; reactions: #().
        r := SDeleted new target: m target; id: m id; yourself.
        self appendLog: r message: m.
        r]].
    r isString ifTrue: [^self send: (SError new text: r; yourself) to: ch].
    self deliver: r in: r target
  ]
  history: msg for: nick on: ch [
    | key ms sel |
    key := lock critical: [self keyOf: msg target for: nick].
    key isNil ifTrue: [^self send: (SError new text: 'cannot read ' , msg target printString; yourself) to: ch].
    "un de plus que demandé : y en a-t-il d'autres avant ?"
    ms := lock critical: [self messagesIn: key before: msg before count: msg count + 1].
    sel := ms size > msg count ifTrue: [ms copyFrom: 2 to: ms size] ifFalse: [ms].
    self send: (SHistory new target: msg target;
      messages: (sel collect: [:m | m copyWithTarget: msg target]);
      more: ms size > msg count; yourself) to: ch
  ]
  password: msg for: nick on: ch [
    | ok |
    ok := lock critical: [(self checkPassword: msg old for: nick) and: [msg new size >= 4]].
    ok ifFalse: [^self send: (SError new text: 'password not changed'; yourself) to: ch].
    lock critical: [self setPassword: msg new for: nick].
    self send: (SOk new text: 'password changed'; yourself) to: ch
  ]
]

"Données du serveur dans une base objet (ObjectDB). Un seul processus, le magasin, a une session
 sur la base : les processus des connexions lui confient leurs opérations (file, puis attente du
 résultat), chacune dans une transaction (un commit par opération). Rien de persistant ne sort du
 magasin ni n'y entre : tout est copié (comptes, canaux) ou transporté en octets (messages, encodés
 en Wire comme dans le journal). Racine : #accounts (PersistentDictionary pseudo -> #(itérations sel
 hachage)), #channels (nom -> #(sujet membres)), #messages (n° -> octets), #convs (clé -> PersistentList
 des n°, dans l'ordre), #nextId. Au démarrage, seuls les keep derniers messages de chaque conversation
 sont relus."
Object subclass: ChatStore [
  | dir db queue process commits writes failures lastError done |
  ChatStore class >> on: aPath [ ^self new setDir: aPath ]
  setDir: aPath [
    dir := aPath.
    queue := SharedQueue new.
    commits := 0. writes := 0. failures := 0. done := Semaphore new.
    process := [self loop] newProcess.
    process name: 'chat-store'.
    process resume.
    self do: [db := ObjectDB open: dir. self ensureRoot]
  ]
  directory [ ^dir ]
  db [ ^db ]
  "travaux : {#do bloc sémaphore résultat}, {#write bloc} (sans attente), {#close}. Les écritures qui
   se suivent dans la file sont faites dans une seule transaction (un commit, donc un fsync, pour
   toutes) : celles qui arrivent pendant un commit partent ensemble au suivant"
  loop [
    | job next batch |
    job := queue next.
    [(job at: 1) == #close] whileFalse: [
      next := nil.
      (job at: 1) == #write
        ifTrue: [
          batch := OrderedCollection with: (job at: 2).
          [batch size < 1000 and: [(next := queue tryNext) notNil and: [(next at: 1) == #write]]]
            whileTrue: [batch add: (next at: 2). next := nil].
          self commitWrites: batch]
        ifFalse: [
          job at: 4 put: ([{#ok. (job at: 2) value}] on: Error do: [:e | {#error. e messageText}]).
          (job at: 3) signal].
      job := next ifNil: [queue next]].
    db isNil ifFalse: [db closeSession].
    done signal
  ]
  commitWrites: aCollection [
    [db transaction: [aCollection do: [:b |
      [b value] on: Error do: [:e | failures := failures + 1. lastError := e messageText]]]]
      on: Error do: [:e | failures := failures + aCollection size. lastError := e messageText].
    commits := commits + 1.
    writes := writes + aCollection size
  ]
  "exécute aBlock dans le magasin et rend sa valeur (ChatError si le bloc échoue) ; les écritures
   confiées avant sont faites d'abord"
  do: aBlock [
    | job r |
    process isNil ifTrue: [^ChatError signal: 'chat store closed'].
    job := Array with: #do with: aBlock with: Semaphore new with: nil.
    queue nextPut: job.
    (job at: 3) wait.
    r := job at: 4.
    (r at: 1) == #ok ifFalse: [^ChatError signal: 'chat store: ' , (r at: 2)].
    ^r at: 2
  ]
  "aBlock exécuté plus tard dans une transaction partagée avec les écritures voisines (sans attendre)"
  write: aBlock [
    process isNil ifTrue: [^ChatError signal: 'chat store closed'].
    queue nextPut: (Array with: #write with: aBlock)
  ]
  "toutes les écritures confiées jusqu'ici sont faites"
  sync [ self do: [nil] ]
  "#(commits écritures échecs dernière-erreur)"
  stats [ ^{commits. writes. failures. lastError} ]
  transaction: aBlock [ ^self do: [db transactionRetrying: aBlock] ]
  "les écritures en attente faites, la session fermée"
  close [ process isNil ifFalse: [queue nextPut: (Array with: #close). process := nil. done wait] ]
  ensureRoot [
    db transaction: [
      #(#accounts #channels #messages #convs) do: [:k |
        (db includesKey: k) ifFalse: [db at: k put: PersistentDictionary new]].
      (db includesKey: #nextId) ifFalse: [db at: #nextId put: 1]]
  ]
  "copie non persistante d'un tableau de chaînes, d'entiers et de tableaux"
  copyOut: x [
    x isString ifTrue: [^x copy].
    (x isKindOf: Array) ifTrue: [^x collect: [:e | self copyOut: e]].
    ^x
  ]
  "--- comptes : nil retire"
  account: nick put: anArray [
    | n a |
    n := nick copy. a := self copyOut: anArray.
    self transaction: [a isNil ifTrue: [(db at: #accounts) removeKey: n ifAbsent: [nil]] ifFalse: [(db at: #accounts) at: n put: a]]
  ]
  "Dictionary pseudo -> #(itérations sel hachage)"
  accounts [
    ^self do: [| d | d := Dictionary new. (db at: #accounts) keysAndValuesDo: [:k :v | d at: k copy put: (self copyOut: v)]. d]
  ]
  "--- canaux : tableau de #(nom sujet membres) ; seuls les canaux changés sont réécrits"
  channels: anArray [
    | cs |
    cs := self copyOut: anArray.
    self transaction: [| d |
      d := db at: #channels.
      cs do: [:c | | old v |
        v := Array with: (c at: 2) with: (c at: 3).
        old := d at: (c at: 1) ifAbsent: [nil].
        old = v ifFalse: [d at: (c at: 1) put: v]].
      (d keys reject: [:k | cs anySatisfy: [:c | (c at: 1) = k]]) do: [:k | d removeKey: k]]
  ]
  channels [
    ^self do: [| r | r := OrderedCollection new.
      (db at: #channels) keysAndValuesDo: [:k :v | r add: (self copyOut: {k. v at: 1. v at: 2})].
      r asArray]
  ]
  "--- messages"
  message: id in: key bytes: aString isNew: aBoolean [
    | k b |
    k := key copy. b := aString copy.
    self write: [
      (db at: #messages) at: id put: b.
      aBoolean ifTrue: [
        ((db at: #convs) at: k ifAbsentPut: [PersistentList new]) add: id.
        db at: #nextId put: ((db at: #nextId) max: id + 1)]]
  ]
  nextId [ ^self do: [db at: #nextId] ]
  "les n derniers messages de chaque conversation, dans l'ordre : aBlock value: clé value: octets"
  lastMessages: n do: aBlock [
    | all |
    all := self do: [| r ms | r := OrderedCollection new.
      ms := db at: #messages.
      (db at: #convs) keysAndValuesDo: [:k :l |
        (l size - n + 1 max: 1) to: l size do: [:i | | b |
          b := ms at: (l at: i) ifAbsent: [nil].
          b isNil ifFalse: [r add: {k copy. b copy}]]].
      r].
    all do: [:e | aBlock value: (e at: 1) value: (e at: 2)]
  ]
  messageCount [ ^self do: [(db at: #messages) size] ]
  "octets du message id (nil s'il n'existe pas)"
  messageBytes: id [ ^self do: [((db at: #messages) at: id ifAbsent: [nil]) ifNotNil: [:b | b copy]] ]
  "les n derniers n° de la conversation key avant limit (nil : les derniers), dans l'ordre"
  idsIn: key before: limit count: n [
    | k |
    k := key copy.
    ^self do: [| l lo hi mid |
      l := (db at: #convs) at: k ifAbsent: [nil].
      l isNil ifTrue: [#()] ifFalse: [
        lo := 1. hi := l size + 1.
        limit isNil ifFalse: [
          [lo < hi] whileTrue: [
            mid := lo + hi // 2.
            (l at: mid) < limit ifTrue: [lo := mid + 1] ifFalse: [hi := mid]]].
        ((hi - n max: 1) to: hi - 1) asArray collect: [:i | l at: i]]]
  ]
]

"une session : un client connecté (pseudo, canal d'objets) ; limite de débit (30 requêtes / 10 s)"
Object subclass: ChatSession [
  | nick channel stamps limit |
  nick: n channel: c [ nick := n. channel := c. stamps := OrderedCollection new. limit := 30 ]
  "requêtes permises par 10 s (nil : sans limite)"
  limit: n [ limit := n ]
  nick [ ^nick ]
  channel [ ^channel ]
  close [ channel close ]
  allow [
    | now |
    limit isNil ifTrue: [^true].
    now := Delay millisecondClock.
    [stamps notEmpty and: [now - stamps first > 10000]] whileTrue: [stamps removeFirst].
    stamps size >= limit ifTrue: [^false].
    stamps add: now.
    ^true
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Crypto DataRegistry DataType Delay Dictionary Error Framing Fs MessageChannel Mkdir
  Object ObjectDB OrderedCollection PersistentDictionary PersistentList Semaphore ServerSocket Set SharedQueue
  SmallInteger SortedCollection String TlsConfig TlsIdentity TlsServer Transcript Wire WireError WriteStream"
