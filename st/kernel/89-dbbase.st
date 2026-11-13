"Base objet, étape 4 : base à une seule session (en Smalltalk), sur le journal (DbLog) et le codec.

 Une base = un répertoire. ObjectDB open: chemin relit le journal (formes, dernière version de
 chaque oid) puis charge tout le graphe atteignable depuis la racine (chargement paresseux :
 étape 6). L'oid 1 est la tenue de la racine (DbRoot) : root / root: (n'importe quel objet
 enregistrable), et at: / at:put: / removeKey: / includesKey: / keys sur une racine Dictionary
 (créée au premier at:put:).

 commit : chaque objet connu de la session est réencodé et comparé à son dernier état enregistré
 (pas encore de barrière d'écriture : étape 5) ; les objets nouveaux atteints depuis un objet
 enregistré reçoivent un oid (parcours en largeur) ; un seul commit (trame) pour toutes les versions
 changées, durable au retour ; rend son numéro, ou nil si rien n'a changé. En cas d'erreur (objet non
 enregistrable…), rien n'est écrit ni attribué. abort : chaque objet connu modifié reprend son
 dernier état enregistré (sur place, ou par becomeForward: si sa taille a changé) ; les objets
 nouveaux redeviennent ordinaires.
 Après chargement, dbAfterLoad (rehachage des dictionnaires) ; l'état de référence de chaque objet
 est alors son encodage (pas les octets lus) : un rehachage n'est pas une modification.
 Un objet enregistré mais devenu inatteignable reste dans la session (et dans le journal) :
 compactage à l'étape 11."

"tenue de la racine d'une base (oid 1)"
Object subclass: DbRoot [
  | value |
  value [ ^value ]
  value: v [ value := v ]
]

Object subclass: ObjectDB [
  | dir log schema codec shells objects oids saved versions nextOid closed |
  ObjectDB class >> open: aDirectory [ ^self new setDir: aDirectory ]
  setDir: aDirectory [
    dir := Fs absolute: aDirectory.
    log := DbLog open: dir.
    schema := DbSchema new.
    codec := DbCodec on: schema.
    "second codec : crée les objets vides pendant qu'un remplissage est en cours"
    shells := DbCodec on: schema.
    objects := Dictionary new.
    oids := IdentityDictionary new.
    saved := Dictionary new.
    versions := Dictionary new.
    nextOid := 2.
    closed := false.
    self readLog.
    self loadGraph
  ]
  directory [ ^dir ]
  log [ ^log ]
  schema [ ^schema ]
  lastCommit [ ^log lastCommit ]
  "nombre d'objets connus de la session"
  size [ ^objects size ]
  isClosed [ ^closed ]
  close [ closed := true ]
  checkOpen [ closed ifTrue: [^DbError signal: 'db: closed'] ]

  "--- ouverture"
  readLog [
    log keepBytes: false.
    log framesDo: [:f |
      f infos do: [:i | (schema includesId: i id) ifFalse: [schema add: i]].
      f records do: [:r |
        versions at: r oid put: r.
        nextOid := nextOid max: r oid + 1]].
    log keepBytes: true.
    schema clearPending
  ]
  bytesOfOid: oid [
    | r |
    r := versions at: oid ifAbsent: [nil].
    r isNil ifTrue: [^DbError signal: 'db: dangling reference to oid ' , oid printString].
    ^log bytesOf: r
  ]
  "graphe atteignable depuis l'oid 1 : objets vides d'abord (cycles), puis remplis"
  loadGraph [
    | queue bytes resolve holder |
    (versions includesKey: 1) ifFalse: [
      holder := DbRoot new.
      objects at: 1 put: holder.
      oids at: holder put: 1.
      ^self].
    queue := OrderedCollection new.
    bytes := Dictionary new.
    resolve := [:oid |
      objects at: oid ifAbsent: [| b o |
        b := self bytesOfOid: oid.
        o := shells instantiate: b.
        bytes at: oid put: b.
        objects at: oid put: o.
        oids at: o put: oid.
        queue add: oid.
        o]].
    resolve value: 1.
    [queue isEmpty] whileFalse: [| oid |
      oid := queue removeFirst.
      codec fill: (objects at: oid) from: (bytes at: oid) resolve: resolve].
    objects do: [:o | o dbAfterLoad].
    "état de référence = encodage après chargement"
    objects keysAndValuesDo: [:oid :o | saved at: oid put: (codec encode: o refs: [:x | oids at: x])]
  ]

  "--- racine"
  holder [ ^objects at: 1 ]
  root [ ^self holder value ]
  root: anObject [ self holder value: anObject. ^anObject ]
  rootDictionary [
    | r |
    r := self root.
    r isNil ifTrue: [^self root: Dictionary new].
    (r isKindOf: Dictionary) ifFalse: [^DbError signal: 'db: root is not a Dictionary'].
    ^r
  ]
  at: key [ ^self rootDictionary at: key ]
  at: key ifAbsent: aBlock [ ^self rootDictionary at: key ifAbsent: aBlock ]
  at: key put: value [ ^self rootDictionary at: key put: value ]
  includesKey: key [ ^self rootDictionary includesKey: key ]
  removeKey: key [ ^self rootDictionary removeKey: key ]
  keys [ ^self rootDictionary keys ]

  "--- identité"
  isPersistent: anObject [ ^oids includesKey: anObject ]
  oidOf: anObject [ ^oids at: anObject ifAbsent: [nil] ]
  objectAt: oid [ ^objects at: oid ifAbsent: [nil] ]

  "--- commit"
  "objets connus dont l'encodage diffère du dernier état enregistré (sans les nouveaux)"
  changedObjects [
    | r |
    r := OrderedCollection new.
    objects keysAndValuesDo: [:oid :o |
      (codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = (saved at: oid ifAbsent: [nil]) ifFalse: [r add: o]].
    ^r
  ]
  commit [
    | work assigned frame encoded i first |
    self checkOpen.
    work := OrderedCollection new.
    objects keysDo: [:oid | work add: oid].
    work := work asArray sort: [:a :b | a <= b]; yourself.
    work := OrderedCollection new addAll: work; yourself.
    assigned := OrderedCollection new.
    first := nextOid.
    encoded := OrderedCollection new.
    [i := 1.
     [i <= work size] whileTrue: [| oid o b |
       oid := work at: i.
       o := oid < first ifTrue: [objects at: oid] ifFalse: [assigned at: oid - first + 1].
       b := codec encode: o refs: [:x |
         oids at: x ifAbsent: [
           assigned add: x.
           oids at: x put: nextOid.
           work add: nextOid.
           nextOid := nextOid + 1.
           nextOid - 1]].
       "une racine vide jamais enregistrée n'est pas une modification"
       (b = (saved at: oid ifAbsent: [nil]) or: [oid = 1 and: [o value isNil and: [(saved includesKey: 1) not]]])
         ifFalse: [encoded add: {oid. b}].
       i := i + 1].
     encoded isEmpty ifFalse: [
       frame := DbFrame new.
       frame infos: schema pending.
       encoded do: [:e | | v |
         v := versions at: (e at: 1) ifAbsent: [nil].
         frame addOid: (e at: 1) prev: (v isNil ifTrue: [0] ifFalse: [v commit]) bytes: (e at: 2)].
       log append: frame]]
      ifCurtailed: [
        assigned do: [:x | oids removeKey: x].
        nextOid := first].
    encoded isEmpty ifTrue: [^nil].
    "écrit : les nouveaux objets entrent dans la session"
    assigned doWithIndex: [:x :k | objects at: first + k - 1 put: x].
    frame records do: [:r | versions at: r oid put: r. saved at: r oid put: r bytes. r forgetBytes].
    schema clearPending.
    ^frame commit
  ]
  "les objets connus modifiés reprennent leur dernier état enregistré"
  abort [
    | resolve |
    self checkOpen.
    resolve := [:oid | objects at: oid ifAbsent: [DbError signal: 'db: dangling reference to oid ' , oid printString]].
    self changedObjects do: [:o | | oid b fresh |
      oid := oids at: o.
      b := saved at: oid ifAbsent: [nil].
      b isNil
        ifTrue: [
          "tenue de racine pas encore enregistrée"
          oid = 1 ifTrue: [o value: nil]]
        ifFalse: [
          (codec refresh: o from: b resolve: resolve) ifFalse: [
            fresh := codec decode: b resolve: resolve.
            o becomeForward: fresh]]]
  ]
  printOn: aStream [ aStream nextPutAll: 'ObjectDB('; nextPutAll: dir; nextPutAll: ', commit '; print: self lastCommit; nextPut: $) ]
]
