"Historique des classes (plan du 2026-12-06), étape 0 : le modèle, en mémoire.

 ImageSession : un lancement de la VM. L'image n'est qu'un cache du démarrage (prise juste après le
 noyau) : ce qui fait l'état de l'utilisateur, c'est le lancement et le journal des changements
 qu'il rejoue. Chaque lancement a donc son identifiant (128 bits tirés au hasard), créé à la
 première demande (ImageSession current), jamais pendant le chargement du noyau : sinon l'image
 l'emporterait et deux lancements le partageraient. Une session peut avoir une session parente
 (parentId), dont elle reprend l'histoire jusqu'au point parentSeq (la session d'avant qui a écrit
 le même journal des changements, l'hôte d'un conteneur : étapes suivantes).

 ClassVersion : une version d'une classe, adressée par son contenu (key = classHash : forme et code
 des deux côtés, variables de classe) ; garde aussi shapeHash (forme des instances, pour les
 données), behaviorHash, format, noms de tous les champs, superclasse, définition et source complet
 (fileOutString). Deux classes sans rapport qui portent le même nom ont des versions différentes ;
 deux sessions qui écrivent la même version écrivent la même entrée.

 ClassHistory : versions (par clé) et journal d'événements « dans la session S, la classe N est
 passée à la version K » (seq croissant). La lignée d'une classe dans une session = celle de sa
 parente jusqu'à parentSeq, puis ses propres événements : deux lancements sur la même image ou deux
 conteneurs font deux branches, sans se mélanger ; revenir à une ancienne version est un événement
 de plus (la lignée n'est pas un graphe de versions mais une suite). Rangement dans une base objet
 et branchement sur les compilations : étape 1."

Object subclass: ImageSession [
  | id parentId parentSeq startedAt name |
  Current := nil.
  ImageSession class >> id: anId parent: aParentId seq: n [ ^self new setId: anId parent: aParentId seq: n ]
  "la session de ce lancement (créée à la première demande)"
  ImageSession class >> current [ ^Current ifNil: [Current := self id: self newId parent: nil seq: 0] ]
  ImageSession class >> isStarted [ ^Current notNil ]
  ImageSession class >> resetCurrent [ Current := nil ]
  "128 bits tirés de l'aléa du système (Crypto) ; repli sans lui (vat léger, conteneur scellé) :
   horloge et hachages, moins sûr mais propre au lancement"
  ImageSession class >> newId [
    ^[Crypto randomHex: 16] on: Error do: [:e |
      | s |
      s := WriteStream on: String new.
      s nextPutAll: 'x'; nextPutAll: (Delay clock printString: 16); nextPutAll: (Object new identityHash printString: 16).
      s contents]
  ]
  setId: anId parent: aParentId seq: n [
    id := anId. parentId := aParentId. parentSeq := n.
    startedAt := [Fs localSeconds] on: Error do: [:e | nil]
  ]
  id [ ^id ]
  parentId [ ^parentId ]
  "dernier événement de la parente qui fait partie de l'histoire de cette session"
  parentSeq [ ^parentSeq ]
  startedAt [ ^startedAt ]
  "nom donné par l'utilisateur, sinon d'après la date"
  name [
    | m |
    name isNil ifFalse: [^name].
    startedAt isNil ifTrue: [^id copyFrom: 1 to: (8 min: id size)].
    m := startedAt \\ 86400 // 60.
    ^(Date fromDays: startedAt // 86400) isoString , ' ' , (m // 60 printPaddedWith: $0 to: 2) , ':' , (m \\ 60 printPaddedWith: $0 to: 2)
  ]
  name: aString [ name := aString ]
  = other [ ^(other isKindOf: ImageSession) and: [id = other id] ]
  hash [ ^id hash ]
  printOn: aStream [ aStream nextPutAll: 'ImageSession('; nextPutAll: (id copyFrom: 1 to: (8 min: id size)); nextPut: $) ]
]

Object subclass: ClassVersion [
  | key className shapeHash behaviorHash format fieldNames superclassName definition source recordedAt sessionId |
  "version actuelle de aClass (les deux côtés), notée par la session aSession"
  ClassVersion class >> of: aClass session: aSession [ ^self new setClass: aClass instanceClass session: aSession ]
  setClass: c session: aSession [
    key := c classHash.
    className := c name asString.
    shapeHash := c shapeHash.
    behaviorHash := c behaviorHash.
    format := c instVarAt: 3.
    fieldNames := (c allInstVarNames collect: [:n | n asString]) asArray.
    superclassName := c superclass isNil ifTrue: [nil] ifFalse: [c superclass name asString].
    definition := c definitionString.
    source := c fileOutString.
    recordedAt := [Fs localSeconds] on: Error do: [:e | nil].
    sessionId := aSession id
  ]
  "empreinte complète (classHash) : identifie la version"
  key [ ^key ]
  className [ ^className ]
  shapeHash [ ^shapeHash ]
  behaviorHash [ ^behaviorHash ]
  format [ ^format ]
  "tous les champs des instances, hérités compris, dans l'ordre"
  fieldNames [ ^fieldNames ]
  superclassName [ ^superclassName ]
  definition [ ^definition ]
  source [ ^source ]
  recordedAt [ ^recordedAt ]
  "session qui l'a notée la première"
  sessionId [ ^sessionId ]
  "même forme des instances qu'une autre version ou qu'une classe"
  sameShapeAs: aVersionOrClass [ ^shapeHash = aVersionOrClass shapeHash ]
  = other [ ^(other isKindOf: ClassVersion) and: [key = other key] ]
  hash [ ^key hash ]
  printOn: aStream [ aStream nextPutAll: 'ClassVersion('; nextPutAll: className; space; nextPutAll: (key copyFrom: 1 to: 8); nextPut: $) ]
]

"un événement du journal : dans la session sessionId, la classe className est passée à la version key"
Object subclass: ClassVersionEvent [
  | seq sessionId className key |
  ClassVersionEvent class >> seq: n session: anId className: aName key: aKey [ ^self new setSeq: n session: anId className: aName key: aKey ]
  setSeq: n session: anId className: aName key: aKey [ seq := n. sessionId := anId. className := aName. key := aKey ]
  seq [ ^seq ]
  sessionId [ ^sessionId ]
  className [ ^className ]
  key [ ^key ]
  printOn: aStream [ aStream nextPutAll: 'ClassVersionEvent('; print: seq; space; nextPutAll: className; space; nextPutAll: (key copyFrom: 1 to: 8); nextPut: $) ]
]

Object subclass: ClassHistory [
  | versions events sessions nextSeq |
  ClassHistory class >> new [ ^self basicNew init ]
  init [ versions := Dictionary new. events := OrderedCollection new. sessions := Dictionary new. nextSeq := 1 ]
  "--- sessions"
  addSession: aSession [ ^sessions at: aSession id put: aSession ]
  sessionAt: anId [ ^sessions at: anId ifAbsent: [nil] ]
  sessions [ ^sessions values ]
  "session fille de aSession, qui reprend son histoire jusqu'ici (conteneur, lancement suivant)"
  childOf: aSession [ ^self addSession: (ImageSession id: ImageSession newId parent: aSession id seq: nextSeq - 1) ]
  "--- versions"
  versionAt: aKey [ ^versions at: aKey ifAbsent: [nil] ]
  versionsCount [ ^versions size ]
  "toutes les versions connues sous ce nom, toutes sessions confondues, dans l'ordre où elles
   sont apparues"
  versionsOf: aClassOrName [
    | n seen r |
    n := self nameOf: aClassOrName.
    seen := Set new.
    r := OrderedCollection new.
    events do: [:e | (e className = n and: [(seen includes: e key) not]) ifTrue: [seen add: e key. r add: (versions at: e key)]].
    ^r asArray
  ]
  "--- enregistrement"
  "note la version actuelle de aClass dans la session de ce lancement"
  record: aClass [ ^self record: aClass session: ImageSession current ]
  "note la version actuelle de aClass dans aSession : un événement seulement si elle diffère de la
   dernière de la lignée ; rend la version"
  record: aClass session: aSession [
    | v head |
    (sessions includesKey: aSession id) ifFalse: [self addSession: aSession].
    v := ClassVersion of: aClass session: aSession.
    v := versions at: v key ifAbsentPut: [v].
    head := self headOf: v className in: aSession.
    (head notNil and: [head key = v key]) ifTrue: [^v].
    events add: (ClassVersionEvent seq: nextSeq session: aSession id className: v className key: v key).
    nextSeq := nextSeq + 1.
    ^v
  ]
  "--- lignée"
  "événements de la classe dans la lignée de aSession (parentes comprises, chacune jusqu'au point où
   sa fille est partie), du plus ancien au plus récent"
  eventsOf: aClassOrName in: aSession [
    | n r |
    n := self nameOf: aClassOrName.
    r := OrderedCollection new.
    self lineage: aSession limit: nil do: [:e | e className = n ifTrue: [r add: e]].
    ^r asArray
  ]
  lineage: aSession limit: maxSeq do: aBlock [
    | parent |
    aSession isNil ifTrue: [^self].
    parent := aSession parentId isNil ifTrue: [nil] ifFalse: [self sessionAt: aSession parentId].
    self lineage: parent limit: (maxSeq isNil ifTrue: [aSession parentSeq] ifFalse: [aSession parentSeq min: maxSeq]) do: aBlock.
    events do: [:e | (e sessionId = aSession id and: [maxSeq isNil or: [e seq <= maxSeq]]) ifTrue: [aBlock value: e]]
  ]
  "versions successives de la classe dans la lignée de aSession (une version reprise apparaît
   de nouveau : retour arrière)"
  lineageOf: aClassOrName in: aSession [ ^(self eventsOf: aClassOrName in: aSession) collect: [:e | versions at: e key] ]
  lineageOf: aClassOrName [ ^self lineageOf: aClassOrName in: ImageSession current ]
  "dernière version de la classe dans la lignée de aSession, ou nil"
  headOf: aClassOrName in: aSession [
    | es |
    es := self eventsOf: aClassOrName in: aSession.
    ^es isEmpty ifTrue: [nil] ifFalse: [versions at: es last key]
  ]
  "version précédente de la classe dans la lignée (avant la dernière), ou nil"
  previousOf: aClassOrName in: aSession [
    | es |
    es := self eventsOf: aClassOrName in: aSession.
    ^es size < 2 ifTrue: [nil] ifFalse: [versions at: (es at: es size - 1) key]
  ]
  nameOf: aClassOrName [ ^aClassOrName isString ifTrue: [aClassOrName asString] ifFalse: [aClassOrName instanceClass name asString] ]
  printOn: aStream [ aStream nextPutAll: 'ClassHistory('; print: versions size; nextPutAll: ' versions, '; print: events size; nextPutAll: ' events)' ]
]
