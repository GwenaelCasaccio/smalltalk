"Base objet serveur, étape 8 (#292) : utilisateurs, droits par objet et audit, au coordinateur.

 stone enableSecurity      droits actifs (fichiers security et policies.log du répertoire de la
                           base) ; rend le DbSecurity
 security addUser: n password: p groups: g     utilisateurs (mot de passe : PBKDF2 salé)
 security addPolicy: n owner: u readers: r writers: w world: #none|#read|#write
 security user: n defaultPolicy: p              politique des objets que n crée
 security assign: oids policy: p                objets rangés dans une politique
 stone accessFor: n password: p                 facette d'un utilisateur authentifié
 stone serviceFor: pair    droits actifs : une facette de connexion seulement (DbStoneLogin)
 stone auditOf: oid        {commit. heure. auteur} de chaque version, par la méta des trames

 Un objet sans politique est public. Une politique donne la lecture ou l'écriture à son
 propriétaire, aux noms (utilisateurs ou groupes) de ses lecteurs et écrivains, et à tous selon
 world. Le coordinateur vérifie tout ce qu'un client demande, quoi qu'il envoie : lecture d'une
 version (record:at:, fetch:at:, et bytesAt: qui doit nommer l'oid de la version à cet
 emplacement), écriture (chaque objet existant d'une trame), auteur de chaque commit (méta de la
 trame, posée par le coordinateur). La facette de cette VM (stone access) est l'administrateur.
 Les résumés des commits (oids, emplacements) restent servis à tous : ils ne portent pas de
 contenu. En mode fichiers (ObjectDB open:), rien n'est vérifié : qui a les fichiers a tout."

Object subclass: DbUser [
  | name salt hash iterations groups defaultPolicy |
  DbUser class >> name: n password: p groups: g [ ^self new setName: n password: p groups: g ]
  DbUser class >> fromData: a [ ^self new setData: a ]
  setName: n password: p groups: g [
    name := n. groups := g asArray. iterations := 2000.
    salt := Crypto randomHex: 16.
    hash := Crypto pbkdf2: p salt: salt iterations: iterations
  ]
  setData: a [
    (a isArray and: [a size = 6]) ifFalse: [^DbError signal: 'db: bad security file'].
    name := a at: 1. salt := a at: 2. hash := a at: 3. iterations := a at: 4. groups := a at: 5. defaultPolicy := a at: 6.
    ((name isString and: [salt isString]) and: [hash isString and: [iterations isInteger and: [groups isArray]]])
      ifFalse: [^DbError signal: 'db: bad security file']
  ]
  asData [ ^{name. salt. hash. iterations. groups. defaultPolicy} ]
  name [ ^name ]
  groups [ ^groups ]
  defaultPolicy [ ^defaultPolicy ]
  defaultPolicy: p [ defaultPolicy := p ]
  checks: aPassword [ ^Crypto constantTimeEquals: (Crypto pbkdf2: aPassword salt: salt iterations: iterations) with: hash ]
  "noms par lesquels une politique peut le désigner"
  names [ ^{name} , groups ]
  printOn: aStream [ aStream nextPutAll: 'DbUser('; nextPutAll: name; nextPut: $) ]
]

Object subclass: DbPolicy [
  | name owner readers writers world |
  DbPolicy class >> name: n owner: o readers: r writers: w world: aSymbol [ ^self new setData: {n. o. r asArray. w asArray. aSymbol} ]
  DbPolicy class >> fromData: a [ ^self new setData: a ]
  setData: a [
    (a isArray and: [a size = 5]) ifFalse: [^DbError signal: 'db: bad security file'].
    name := a at: 1. owner := a at: 2. readers := a at: 3. writers := a at: 4. world := (a at: 5) asSymbol.
    ((name isString and: [owner isString]) and: [readers isArray and: [writers isArray and: [#(#none #read #write) includes: world]]])
      ifFalse: [^DbError signal: 'db: bad policy']
  ]
  asData [ ^{name. owner. readers. writers. world asString} ]
  name [ ^name ]
  owner [ ^owner ]
  allowsRead: aUser [
    world ~~ #none ifTrue: [^true].
    ^(self allowsWrite: aUser) or: [aUser names anySatisfy: [:n | readers includes: n]]
  ]
  allowsWrite: aUser [
    world == #write ifTrue: [^true].
    owner = aUser name ifTrue: [^true].
    ^aUser names anySatisfy: [:n | writers includes: n]
  ]
  printOn: aStream [ aStream nextPutAll: 'DbPolicy('; nextPutAll: name; nextPut: $) ]
]

"utilisateurs, politiques et objets rangés d'une base servie par un coordinateur"
Object subclass: DbSecurity [
  | dir users policies assigned |
  DbSecurity class >> in: aDirectory [ ^self new setDir: aDirectory ]
  setDir: aDirectory [
    dir := aDirectory.
    users := Dictionary new. policies := Dictionary new. assigned := Dictionary new.
    self load
  ]
  dataPath [ ^dir , '/security' ]
  logPath [ ^dir , '/policies.log' ]
  load [
    | d |
    (Fs exists: self dataPath) ifTrue: [
      d := [Wire decode: (Fs read: self dataPath)] on: Error do: [:e | ^DbError signal: 'db: bad security file'].
      (d isArray and: [d size = 2 and: [(d at: 1) isArray and: [(d at: 2) isArray]]]) ifFalse: [^DbError signal: 'db: bad security file'].
      (d at: 1) do: [:u | | x | x := DbUser fromData: u. users at: x name put: x].
      (d at: 2) do: [:p | | x | x := DbPolicy fromData: p. policies at: x name put: x]].
    "objets rangés : « oid politique » par ligne ; une ligne incomplète (coupure) est ignorée"
    (Fs exists: self logPath) ifTrue: [
      (Fs read: self logPath) splitLines do: [:l | | i oid |
        i := l indexOf: $ .
        i > 1 ifTrue: [
          oid := [(l copyFrom: 1 to: i - 1) asNumber] on: Error do: [:e | nil].
          (oid isInteger and: [oid > 0]) ifTrue: [
            assigned at: oid put: (l copyFrom: i + 1 to: l size)]]]]
  ]
  save [
    | t |
    t := self dataPath , '.tmp'.
    Fs write: t with: (Wire encode: {(users values collect: [:u | u asData]) asArray. (policies values collect: [:p | p asData]) asArray}).
    Fs fsync: t.
    Fs rename: t to: self dataPath.
    Fs fsync: dir
  ]
  addUser: aName password: aPassword groups: someGroups [
    users at: aName put: (DbUser name: aName password: aPassword groups: someGroups).
    self save.
    ^users at: aName
  ]
  addPolicy: aName owner: anOwner readers: r writers: w world: aSymbol [
    policies at: aName put: (DbPolicy name: aName owner: anOwner readers: r writers: w world: aSymbol).
    self save.
    ^policies at: aName
  ]
  user: aName defaultPolicy: aPolicyName [
    (policies includesKey: aPolicyName) ifFalse: [^DbError signal: 'db: unknown policy ' , aPolicyName].
    (users at: aName) defaultPolicy: aPolicyName.
    self save
  ]
  users [ ^users ]
  policies [ ^policies ]
  "utilisateur authentifié, ou nil"
  user: aName password: aPassword [
    | u |
    (aName isString and: [aPassword isString]) ifFalse: [^nil].
    u := users at: aName ifAbsent: [nil].
    u isNil ifTrue: [^nil].
    ^(u checks: aPassword) ifTrue: [u] ifFalse: [nil]
  ]
  policyOf: oid [ | n | n := assigned at: oid ifAbsent: [nil]. ^n isNil ifTrue: [nil] ifFalse: [policies at: n ifAbsent: [nil]] ]
  "objets rangés dans une politique (noté et écrit sur le disque avant de rendre)"
  assign: oids policy: aName [
    | w |
    (policies includesKey: aName) ifFalse: [^DbError signal: 'db: unknown policy ' , aName].
    oids isEmpty ifTrue: [^self].
    w := WriteStream on: String new.
    oids do: [:o | w nextPutAll: o printString; nextPut: $ ; nextPutAll: aName; nextPut: (Character value: 10)].
    (Fs exists: self logPath) ifFalse: [Fs write: self logPath with: ''].
    Fs append: self logPath with: w contents.
    Fs fsync: self logPath.
    oids do: [:o | assigned at: o put: aName]
  ]
  "aUser nil : administrateur (facette de la VM du coordinateur)"
  may: aUser read: oid [ | p | aUser isNil ifTrue: [^true]. p := self policyOf: oid. ^p isNil or: [p allowsRead: aUser] ]
  may: aUser write: oid [ | p | aUser isNil ifTrue: [^true]. p := self policyOf: oid. ^p isNil or: [p allowsWrite: aUser] ]
]

"facette de connexion (pair d'un nœud quand les droits sont actifs)"
Object subclass: DbStoneLogin [
  | stone |
  DbStoneLogin class >> on: aStone [ ^self new setStone: aStone ]
  setStone: aStone [ stone := aStone ]
  login: aName password: aPassword [ ^stone accessFor: aName password: aPassword ]
  printOn: aStream [ aStream nextPutAll: 'a DbStoneLogin' ]
]

DbStone extend [
  enableSecurity [
    ^mutex critical: [
      security isNil ifTrue: [security := DbSecurity in: db directory. clientUsers := Dictionary new].
      security]
  ]
  security [ ^security ]
  "facette d'un utilisateur authentifié (DbError sinon)"
  accessFor: aName password: aPassword [
    | u |
    security isNil ifTrue: [^DbError signal: 'db: security is not enabled'].
    u := security user: aName password: aPassword.
    u isNil ifTrue: [^DbError signal: 'db: login refused'].
    ^mutex critical: [| a |
      self checkOpen.
      a := self newAccess.
      clientUsers at: a clientId put: u.
      a]
  ]
  "utilisateur d'un client (nil : administrateur ou droits inactifs)"
  userOf: aClient [ ^(security isNil or: [aClient isNil]) ifTrue: [nil] ifFalse: [clientUsers at: aClient ifAbsent: [nil]] ]
  may: aClient read: oid [ ^security isNil or: [security may: (self userOf: aClient) read: oid] ]
  checkRead: oid for: aClient [
    (self may: aClient read: oid) ifFalse: [^DbError signal: 'db: read denied (oid ' , oid printString , ')']
  ]
  "octets par emplacement : avec les droits actifs, l'oid est exigé, lisible, et une de ses versions
   connues est à cet emplacement"
  checkBytesAt: anArray for: aClient [
    | oid ok |
    (security isNil or: [(self userOf: aClient) isNil]) ifTrue: [^self].
    anArray size = 4 ifFalse: [^DbError signal: 'db: bytes by location need the oid'].
    oid := anArray at: 4.
    oid isInteger ifFalse: [^DbError signal: 'db: bad request'].
    self checkRead: oid for: aClient.
    ok := false.
    ((db versionsOf: oid) ifNil: [{db latestRecord: oid}]) do: [:r |
      (r notNil and: [r segment = (anArray at: 1) and: [r offset = (anArray at: 2) and: [r size = (anArray at: 3)]]]) ifTrue: [ok := true]].
    ok ifFalse: [^DbError signal: 'db: no such version of oid ' , oid printString]
  ]
  checkWrite: aFrame for: aClient [
    | u fresh |
    u := self userOf: aClient.
    u isNil ifTrue: [^self].
    fresh := OrderedCollection new.
    aFrame records do: [:x |
      (db latestRecord: x oid) isNil
        ifTrue: [fresh add: x oid]
        ifFalse: [(security may: u write: x oid) ifFalse: [^DbError signal: 'db: write denied (oid ' , x oid printString , ')']]].
    (fresh notEmpty and: [u defaultPolicy notNil]) ifTrue: [security assign: fresh policy: u defaultPolicy]
  ]
  "auteur d'un commit (méta de sa trame)"
  authorOf: aClient [
    | u |
    u := self userOf: aClient.
    ^u isNil ifTrue: ['client=' , aClient printString] ifFalse: ['user=' , u name]
  ]
  "{commit. heure. auteur} de chaque version de l'oid encore dans le journal"
  auditOf: oid [
    | r |
    r := OrderedCollection new.
    db log readFramesDo: [:f |
      (f records anySatisfy: [:x | x oid = oid]) ifTrue: [r add: {f commit. f time. f meta}]].
    ^r asArray
  ]
]
"requires: Array Character Crypto DbError DbStone Dictionary Error Fs Object OrderedCollection String Wire WriteStream"
