"Application « Forum (serveur de discussion) » : le serveur de 99-chat.st dans ce système, piloté
 depuis le bureau — démarrer, arrêter, réglages (répertoire, adresse, port, TLS, inscription
 libre, base objet, débit, itérations PBKDF2, messages gardés), empreinte du certificat et clé
 (SPKI pin, what the clients are asked to trust) à donner aux utilisateurs ; et les utilisateurs : login, mot de passe, courriel (créer, changer le courriel
 ou le mot de passe, supprimer, déconnecter), avec qui est en ligne. Les comptes se gèrent aussi
 serveur arrêté (fichier accounts, ou base). Fermer l'application arrête le serveur (confirmation).
 Réglages gardés dans ~/.st/chat/server. Sans interface : st --chat-server (ChatServer class >>
 runFromEnvironment). Lettres actives quand le tableau a le focus : n nouveau, m courriel,
 p mot de passe, d supprimer, k déconnecter."
Application subclass: ChatServerTool [
  | window info table status server shownRows shownInfo refreshQueued |
  ChatServerTool class >> appName [ ^'Forum (serveur de discussion)' ]
  ChatServerTool class >> appDescription [ ^'serveur de discussion de ce système : démarrer, réglages, utilisateurs (login, mot de passe, courriel)' ]
  ChatServerTool class >> appCategory [ ^'Réseau' ]
  ChatServerTool class >> isSingleInstance [ ^true ]
  ChatServerTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    (act value: #startServer value: 'Démarrer' value: 'Serveur' value: [:t | t startServer])
      enabled: [:t | t isRunning not].
    (act value: #stopServer value: 'Arrêter' value: 'Serveur' value: [:t | t stopServer])
      enabled: [:t | t isRunning].
    (act value: #settings value: 'Réglages…' value: 'Serveur' value: [:t | t editSettings])
      enabled: [:t | t isRunning not].
    act value: #reload value: 'Relire' value: 'Serveur' value: [:t | t refresh].
    act value: #addUser value: 'Nouvel utilisateur…' value: 'Utilisateurs' value: [:t | t promptNewUser].
    (act value: #editEmail value: 'Changer le courriel…' value: 'Utilisateurs' value: [:t | t promptEmail])
      enabled: [:t | t selectedLogin notNil].
    (act value: #resetPassword value: 'Changer le mot de passe…' value: 'Utilisateurs' value: [:t | t promptPassword])
      enabled: [:t | t selectedLogin notNil].
    (act value: #kickUser value: 'Déconnecter' value: 'Utilisateurs' value: [:t | t kickSelected])
      enabled: [:t | t selectedIsOnline].
    (act value: #removeUser value: 'Supprimer…' value: 'Utilisateurs' value: [:t | t promptRemove])
      enabled: [:t | t selectedLogin notNil]
  ]
  ChatServerTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-R' to: #reload.
    k bind: 'Delete' to: #removeUser
  ]
  ChatServerTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  "réglages gardés (~/.st/chat/server : trame Wire, paires clé valeur de ChatServer>>settings)"
  ChatServerTool class >> settingsPath [ ^Fs expand: '~/.st/chat/server' ]
  ChatServerTool class >> savedSettings [
    ^[(Fs exists: self settingsPath) ifTrue: [Wire decode: (Fs read: self settingsPath)] ifFalse: [nil]]
      on: Error do: [:e | nil]
  ]
  ChatServerTool class >> saveSettings: pairs [
    [| dir | dir := Fs dirname: (Fs absolute: self settingsPath).
     (Fs exists: dir) ifFalse: [Mkdir new parents: dir].
     Fs write: self settingsPath with: (Wire encode: pairs)] on: Error do: [:e | nil]
  ]
  start [
    | root |
    server := self newServer.
    info := TextView new.
    info readOnly: true.
    table := DataTable columns: #().
    table columns: {
      (DataColumn title: 'Login') key: [:r | r at: 1]; width: 20; yourself.
      (DataColumn title: 'En ligne') key: [:r | (r at: 3) ifTrue: ['●'] ifFalse: ['']]; width: 8; yourself.
      (DataColumn title: 'Courriel') key: [:r | r at: 2]; yourself}.
    table on: #selected do: [:m | self promptEmail].
    status := StatusBar new.
    root := Vertical new.
    root add: (Block on: info title: 'Serveur') size: (Constraint fixed: 7).
    root add: (Block on: table title: 'Utilisateurs') size: (Constraint fr: 1).
    root add: status size: (Constraint fixed: 1).
    window := self open: root title: 'Forum (serveur de discussion)'.
    window menuBlock: [self contextMenuEntries].
    window onKey: [:ev | self handleToolKey: ev].
    "serveur en marche : fermer demande confirmation (et le bureau aussi, en quittant)"
    window dirtyBlock: [self isRunning].
    window closeGuard: [:close |
      self isRunning
        ifTrue: [window confirm: 'Le serveur tourne : l''arrêter et fermer ?' then: [:ok | ok ifTrue: [close value]]]
        ifFalse: [close value]].
    window focusView: table.
    self refresh
  ]
  stopped [ server isNil ifFalse: [[server stop] on: Error do: [:e | nil]] ]
  window [ ^window ]
  table [ ^table ]
  info [ ^info ]
  server [ ^server ]
  isRunning [ ^server notNil and: [server isRunning] ]
  "serveur (pas encore démarré) d'après les réglages gardés"
  newServer [
    | s |
    s := ChatServer new.
    self class savedSettings ifNotNil: [:p | [s settings: p] on: Error do: [:e | nil]].
    s onChange: [self serverChanged].
    ^s
  ]
  "arrivée, départ, compte changé (processus du serveur, parfois sous son verrou) : la vue est
   relue par l'application, une fois pour une rafale, sans sondage (au repos, rien ne tourne) ;
   bloc discret : rien n'est redessiné si rien n'a changé. Sans processus (tests) : refresh"
  serverChanged [
    (self isAsync and: [refreshQueued ~~ true]) ifFalse: [^self].
    refreshQueued := true.
    self postQuiet: [refreshQueued := false. self refreshIfChanged]
  ]
  message: aString [ status left: aString. status invalidate ]
  statusText [ ^status left ]
  "rend vrai si aBlock passe ; sinon le message de l'erreur dans la ligne d'état"
  try: aBlock [
    ^[aBlock value. true] on: Error do: [:e | self message: 'Erreur : ' , e messageText. self refresh. false]
  ]
  handleToolKey: ev [
    | c |
    window focusView == table ifFalse: [^false].
    (Key isPlain: ev) ifFalse: [^false].
    c := Key code: ev.
    c = $n value ifTrue: [self promptNewUser. ^true].
    c = $m value ifTrue: [self promptEmail. ^true].
    c = $p value ifTrue: [self promptPassword. ^true].
    c = $d value ifTrue: [self promptRemove. ^true].
    c = $k value ifTrue: [self kickSelected. ^true].
    ^false
  ]

  "--- serveur"
  startServer [
    self isRunning ifTrue: [^self].
    (self try: [server startInBackground]) ifFalse: [server := self newServer. ^self].
    self refresh.
    self message: 'Serveur démarré sur le port ' , server port printString
  ]
  stopServer [
    self isRunning ifFalse: [^self].
    self try: [server stop].
    server := self newServer.
    self refresh.
    self message: 'Serveur arrêté'
  ]
  "réglages (serveur arrêté) : Dictionary clé -> texte ou booléen, comme le formulaire ; nil si
   tout est bon, sinon le message"
  applySettings: aDictionary [
    | pairs int s |
    self isRunning ifTrue: [^'Arrêter le serveur d''abord'].
    int := [:k :min | | v | v := (aDictionary at: k) trimSeparators asNumber.
      (v isNil or: [v isInteger not or: [v < min]]) ifTrue: [^'Nombre invalide : ' , k]. v].
    pairs := {
      #directory. (aDictionary at: #directory) trimSeparators.
      #host. (aDictionary at: #host) trimSeparators.
      #port. (int value: #port value: 0).
      #tls. aDictionary at: #tls.
      #openRegistration. aDictionary at: #openRegistration.
      #database. aDictionary at: #database.
      #rateLimit. (int value: #rateLimit value: 0).
      #iterations. (int value: #iterations value: 1).
      #keep. (int value: #keep value: 1)}.
    ((pairs at: 2) isEmpty or: [(pairs at: 4) isEmpty]) ifTrue: [^'Répertoire et adresse obligatoires'].
    s := ChatServer new.
    [s settings: pairs] on: Error do: [:e | ^e messageText].
    [server stop] on: Error do: [:e | nil].
    server := s.
    self class saveSettings: s settings.
    self refresh.
    ^nil
  ]
  "réglages du serveur : Dictionary clé -> valeur"
  settingsDictionary [
    | p a |
    p := Dictionary new.
    a := server settings.
    1 to: a size - 1 by: 2 do: [:i | p at: (a at: i) put: (a at: i + 1)].
    ^p
  ]
  "formulaire des réglages"
  settingsForm [
    | f p text check digits |
    p := self settingsDictionary.
    f := FormDialog title: 'Réglages du serveur'.
    text := [:k :l :v | | i | i := Input new. i text: v. f add: k label: l field: i. i].
    digits := [:k :l | (text value: k value: l value: (p at: k) printString) filter: [:c | c isDigit]].
    check := [:k :l | f add: k label: l field: (Checkbox label: '' value: (p at: k))].
    text value: #directory value: 'Répertoire' value: (p at: #directory).
    text value: #host value: 'Adresse' value: (p at: #host).
    digits value: #port value: 'Port'.
    check value: #tls value: 'TLS'.
    check value: #openRegistration value: 'Inscription libre'.
    check value: #database value: 'Base objet'.
    digits value: #rateLimit value: 'Débit (10 s)'.
    digits value: #iterations value: 'PBKDF2'.
    digits value: #keep value: 'Messages gardés'.
    ^f
  ]
  editSettings [
    self isRunning ifTrue: [^self message: 'Arrêter le serveur d''abord'].
    window openDialog: self settingsForm then: [:d | | m |
      m := self applySettings: d.
      self message: (m ifNil: ['Réglages enregistrés'])]
  ]

  "--- utilisateurs (rendent nil, ou le message d'erreur)"
  errorOf: aBlock [ ^[aBlock value. nil] on: Error do: [:e | e messageText] ]
  createUser: login password: pw email: mail [
    ^self after: (self errorOf: [server addAccount: login password: pw email: mail]) done: 'Utilisateur créé : ' , login
  ]
  setEmail: mail for: login [
    ^self after: (self errorOf: [server email: mail for: login]) done: 'Courriel changé : ' , login
  ]
  setPassword: pw for: login [
    ^self after: (self errorOf: [server resetPassword: pw for: login]) done: 'Mot de passe changé : ' , login
  ]
  deleteUser: login [
    ^self after: (self errorOf: [server removeAccount: login]) done: 'Utilisateur supprimé : ' , login
  ]
  kickUser: login [
    | n |
    n := server disconnect: login.
    self refresh.
    self message: login , ' : ' , n printString , ' connexion(s) fermée(s)'.
    ^nil
  ]
  after: anError done: aString [
    self refresh.
    self message: (anError isNil ifTrue: [aString] ifFalse: ['Erreur : ' , anError]).
    ^anError
  ]
  "rangées #(login courriel en-ligne)"
  rows [ ^[server accountInfos] on: Error do: [:e | self message: 'Comptes : ' , e messageText. #()] ]
  selectedRow [ ^table isNil ifTrue: [nil] ifFalse: [table selectedRow] ]
  selectedLogin [ ^self selectedRow ifNotNil: [:r | r at: 1] ]
  selectedIsOnline [ ^self selectedRow notNil and: [self selectedRow at: 3] ]
  userForm: aTitle login: aBoolean password: pBoolean email: mail [
    | f i |
    f := FormDialog title: aTitle.
    aBoolean ifTrue: [
      i := Input new.
      i placeholder: 'lettres minuscules, chiffres, - _'.
      i validator: [:t | (ChatProtocol validName: t max: 20) ifTrue: [nil] ifFalse: ['login invalide']].
      f add: #login label: 'Login' field: i].
    pBoolean ifTrue: [
      i := Input new.
      i masked: true.
      i validator: [:t | t size >= 4 ifTrue: [nil] ifFalse: ['4 caractères au moins']].
      f add: #password label: 'Mot de passe' field: i].
    mail isNil ifFalse: [
      i := Input new.
      i text: mail.
      i placeholder: 'facultatif'.
      i validator: [:t | (ChatServer validEmail: t trimSeparators) ifTrue: [nil] ifFalse: ['courriel invalide']].
      f add: #email label: 'Courriel' field: i].
    ^f
  ]
  promptNewUser [
    window openDialog: (self userForm: 'Nouvel utilisateur' login: true password: true email: '') then: [:d |
      self createUser: (d at: #login) password: (d at: #password) email: (d at: #email) trimSeparators]
  ]
  promptEmail [
    | l |
    (l := self selectedLogin) isNil ifTrue: [^self].
    window openDialog: (self userForm: 'Courriel de ' , l login: false password: false email: (server emailOf: l)) then: [:d |
      self setEmail: (d at: #email) trimSeparators for: l]
  ]
  promptPassword [
    | l |
    (l := self selectedLogin) isNil ifTrue: [^self].
    window openDialog: (self userForm: 'Mot de passe de ' , l login: false password: true email: nil) then: [:d |
      self setPassword: (d at: #password) for: l]
  ]
  promptRemove [
    | l |
    (l := self selectedLogin) isNil ifTrue: [^self].
    window confirm: 'Supprimer l''utilisateur ' , l , ' ? (ses connexions sont fermées)' then: [:ok |
      ok ifTrue: [self deleteUser: l]]
  ]
  kickSelected [
    | l |
    (l := self selectedLogin) isNil ifTrue: [^self].
    self kickUser: l
  ]

  "--- affichage"
  infoText [
    | w p nl r |
    nl := String with: (Character value: 10).
    p := self settingsDictionary.
    r := self rows.
    w := WriteStream on: String new.
    w nextPutAll: 'État : '.
    self isRunning
      ifTrue: [w nextPutAll: 'en marche — '; nextPutAll: (p at: #host); nextPutAll: ':'; print: server port;
        nextPutAll: ((p at: #tls) ifTrue: [' (TLS)'] ifFalse: [' (sans TLS)'])]
      ifFalse: [w nextPutAll: 'arrêté — '; nextPutAll: (p at: #host); nextPutAll: ':'; print: (p at: #port)].
    w nextPutAll: nl; nextPutAll: 'Empreinte : '.
    w nextPutAll: ((self isRunning and: [server fingerprint notNil]) ifTrue: [server fingerprint] ifFalse: ['—']).
    "what the clients are asked to trust"
    w nextPutAll: nl; nextPutAll: 'Clé (SPKI) : '.
    w nextPutAll: ((self isRunning and: [server spkiPin notNil]) ifTrue: [server spkiPin] ifFalse: ['—']).
    w nextPutAll: nl; nextPutAll: 'Répertoire : '; nextPutAll: (p at: #directory).
    (p at: #database) ifTrue: [w nextPutAll: ' (base objet)'].
    w nextPutAll: nl; nextPutAll: 'Utilisateurs : '; print: r size;
      nextPutAll: ' · en ligne : '; print: (r count: [:x | x at: 3]);
      nextPutAll: ' · inscription libre : '; nextPutAll: ((p at: #openRegistration) ifTrue: ['oui'] ifFalse: ['non']).
    w nextPutAll: nl; nextPutAll: 'n nouveau · m courriel · p mot de passe · d supprimer · k déconnecter'.
    ^w contents
  ]
  refresh [ self refreshRows: self rows ]
  refreshRows: r [
    | keep |
    table isNil ifTrue: [^self].
    keep := self selectedLogin.
    shownRows := r.
    table rows: r.
    keep isNil ifFalse: [r doWithIndex: [:x :i | (x at: 1) = keep ifTrue: [table moveTo: i]]].
    shownInfo := self infoText.
    info text: shownInfo.
    table invalidate.
    info invalidate
  ]
  "les vues ne sont touchées (et la fenêtre redessinée) que si les comptes, les connectés ou l'état
   ont changé"
  refreshIfChanged [
    | r |
    table isNil ifTrue: [^self].
    r := self rows.
    (r = shownRows and: [self infoText = shownInfo]) ifTrue: [^self].
    self refreshRows: r
  ]
]

Application register: ChatServerTool

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Block Character ChatProtocol ChatServer Checkbox Constraint DataColumn DataTable
  Dictionary Error FormDialog Fs Input Key Mkdir StatusBar String TextView Vertical Wire WriteStream"
