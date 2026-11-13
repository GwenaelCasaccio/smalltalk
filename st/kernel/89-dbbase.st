"Base objet, étape 4 : base à une seule session (en Smalltalk), sur le journal (DbLog) et le codec.

 Une base = un répertoire. ObjectDB open: chemin relit le journal (formes, dernière version de
 chaque oid) puis charge la racine ; le reste est chargé à la demande (étape 6) : une référence vers
 un objet pas encore chargé est un DbStub (classe sans superclasse : tout message passe par
 doesNotUnderstand:), qui au premier message charge son objet et ceux qu'il atteint (au plus
 faultBatch objets pas encore chargés, en largeur), puis un seul becomeForward: remplace tous les
 stubs du lot par leurs objets (collecte complète : c'est elle qui garantit qu'un oid n'est jamais
 représenté que par un seul objet, stub avant, objet après) ; le message est alors renvoyé à l'objet. L'oid 1 est la tenue de la racine (DbRoot) : root / root: (n'importe quel objet
 enregistrable), et at: / at:put: / removeKey: / includesKey: / keys sur une racine Dictionary
 (créée au premier at:put:).

 commit : chaque objet écrit depuis le dernier commit (barrière d'écriture, étape 5 : les objets
 enregistrés sont surveillés, la VM note la première écriture dans chacun ; liste relevée par
 ObjectDB distributeDirty et répartie entre les bases ouvertes) est réencodé et comparé à son dernier
 état enregistré ; si la liste a débordé, tous les objets connus le sont ; les objets nouveaux atteints depuis un objet
 enregistré reçoivent un oid (parcours en largeur) ; un seul commit (trame) pour toutes les versions
 changées, durable au retour ; rend son numéro, ou nil si rien n'a changé. En cas d'erreur (objet non
 enregistrable…), rien n'est écrit ni attribué. abort : chaque objet connu modifié reprend son
 dernier état enregistré (sur place, ou par becomeForward: si sa taille a changé) ; les objets
 nouveaux redeviennent ordinaires.
 Après chargement d'un lot, dbAfterLoad (rehachage des dictionnaires, qui peut charger les clés) ;
 l'état de référence de chaque objet est alors son encodage (pas les octets lus) : un rehachage
 n'est pas une modification. Un stub ne se fait pas charger par l'encodage (dbPutOn:), ni par
 identityHash (prim 97) ou == (identité directe) ; un stub d'une autre base rangé dans celle-ci est
 chargé puis copié comme objet nouveau. Les primitives ne lisent les champs d'un argument qu'après
 avoir vérifié sa classe ou son format : un stub (pointeurs, deux champs nommés, rien d'indexé) les
 fait échouer vers leur code de repli, qui lui envoie des messages.
 Un objet enregistré mais devenu inatteignable reste dans la session (et dans le journal) :
 compactage à l'étape 11."

"objet pas encore chargé d'une base (sa superclasse est retirée par l'Eval qui suit)"
Object subclass: DbStub [
  | dbStubDb dbStubOid |
  DbStub class >> db: aDb oid: n [ ^self basicNew dbStubSetDb: aDb oid: n ]
  DbStub class >> dbStorable [ ^false ]
  dbStubSetDb: aDb oid: n [ dbStubDb := aDb. dbStubOid := n ]
  dbStubDb [ ^dbStubDb ]
  dbStubOid [ ^dbStubOid ]
  dbIsStub [ ^true ]
  identityHash [ <primitive: 97> ]
  dbPutOn: aCodec [ aCodec putRef: self ]
  doesNotUnderstand: aMessage [
    "après fault:, self est l'objet chargé : plus de variable d'instance du stub ici"
    ^(dbStubDb fault: self) perform: aMessage selector withArguments: aMessage arguments
  ]
]
Eval [ DbStub instVarAt: 1 put: nil ]

Object extend [ dbIsStub [ ^false ] ]

"tenue de la racine d'une base (oid 1)"
Object subclass: DbRoot [
  | value |
  value [ ^value ]
  value: v [ value := v ]
]

"barrière d'écriture (prims 213-216, 10-object.lisp)"
Object extend [
  "pose (true) ou retire la surveillance ; rend l'ancien état (faux pour un SmallInteger)"
  primDbWatch: aBoolean [ <primitive: 213> ^false ]
  dbIsWatched [ <primitive: 214> ^false ]
]

Object subclass: ObjectDB [
  | dir log schema codec shells objects oids saved versions nextOid closed dirty fullScan encodedCount |
  Open := nil.
  Capacity := 65536.
  FaultBatch := 64.
  "objets chargés au plus par un défaut de stub (lui et ceux qu'il atteint, en largeur)"
  ObjectDB class >> faultBatch [ ^FaultBatch ]
  ObjectDB class >> faultBatch: n [ FaultBatch := n max: 1 ]
  ObjectDB class >> open: aDirectory [
    | db |
    self primDirtyCapacity < Capacity ifTrue: [self primDirtyCapacity: Capacity].
    db := self new setDir: aDirectory.
    self openDatabases add: db.
    ^db
  ]
  ObjectDB class >> openDatabases [ ^Open ifNil: [Open := OrderedCollection new] ]
  "objets écrits depuis le relevé précédent (Array), ou -1 si la liste a débordé"
  ObjectDB class >> primTakeDirty [ <primitive: 215> ^-1 ]
  ObjectDB class >> primDirtyCapacity: n [ <primitive: 216> ^0 ]
  ObjectDB class >> primDirtyCapacity [ ^self primDirtyCapacity: -1 ]
  "capacité de la liste des objets écrits entre deux relevés (au-delà : comparaison complète)"
  ObjectDB class >> dirtyCapacity: n [ Capacity := n. self primDirtyCapacity: n ]
  ObjectDB class >> dirtyCapacity [ ^Capacity ]
  "relève la liste de la VM et la répartit entre les bases ouvertes"
  ObjectDB class >> distributeDirty [
    | d |
    d := self primTakeDirty.
    d = -1 ifTrue: [^self openDatabases do: [:db | db noteOverflow]].
    d do: [:o | self openDatabases do: [:db | db noteWritten: o]]
  ]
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
    dirty := IdentitySet new.
    fullScan := false.
    encodedCount := 0.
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
  close [
    closed ifTrue: [^self].
    ObjectDB distributeDirty.
    closed := true.
    ObjectDB openDatabases remove: self ifAbsent: [nil]
  ]
  "nombre d'objets réencodés par le dernier commit (ou abort)"
  encodedCount [ ^encodedCount ]
  noteWritten: anObject [ (oids includesKey: anObject) ifTrue: [dirty add: anObject] ]
  noteOverflow [ fullScan := true ]
  watch: anObject [ anObject primDbWatch: true ]
  "oids à examiner : écrits depuis le dernier commit (tous si la liste a débordé), triés"
  candidates [
    | r |
    ObjectDB distributeDirty.
    r := OrderedCollection new.
    fullScan
      ifTrue: [objects keysAndValuesDo: [:oid :o | o dbIsStub ifFalse: [r add: oid]]]
      ifFalse: [dirty do: [:o | r add: (oids at: o)]].
    ^r asArray sort: [:a :b | a <= b]; yourself
  ]
  clearCandidates [ dirty := IdentitySet new. fullScan := false ]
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
  "racine : la tenue (oid 1) est chargée tout de suite"
  loadGraph [
    | holder |
    (versions includesKey: 1) ifFalse: [
      holder := DbRoot new.
      objects at: 1 put: holder.
      oids at: holder put: 1.
      ^self watch: holder].
    self fault: (self stubFor: 1)
  ]
  stubFor: oid [
    | st |
    st := DbStub db: self oid: oid.
    objects at: oid put: st.
    oids at: st put: oid.
    ^st
  ]
  "charge l'objet du stub et un lot de ceux qu'il atteint ; rend l'objet (le stub est remplacé)"
  fault: aStub [
    | oid batch bytes queue must stubs reals fill resolve |
    oid := aStub dbStubOid.
    (objects at: oid ifAbsent: [nil]) == aStub ifFalse: [^DbError signal: 'db: stub of another session'].
    batch := OrderedCollection new.
    bytes := Dictionary new.
    queue := OrderedCollection with: oid.
    "must : références d'un objet qui doivent venir avec lui (dbLoadsReferences), hors limite"
    must := OrderedCollection new.
    [must notEmpty or: [queue notEmpty and: [batch size < FaultBatch]]] whileTrue: [| o |
      o := must notEmpty ifTrue: [must removeFirst] ifFalse: [queue removeFirst].
      ((bytes includesKey: o) not and: [(objects at: o ifAbsent: [nil]) == nil or: [(objects at: o) dbIsStub]]) ifTrue: [| b refs |
        b := self bytesOfOid: o.
        bytes at: o put: b.
        batch add: o.
        refs := (shells refsIn: b) reject: [:r | bytes includesKey: r].
        (schema infoAt: (shells classIdOf: b)) liveClass dbLoadsReferences
          ifTrue: [must addAll: refs]
          ifFalse: [queue addAll: refs]]].
    "objets vides, remplis : leurs références vers des objets non chargés sont des stubs"
    reals := batch collect: [:o | shells instantiate: (bytes at: o)].
    fill := DbCodec on: schema.
    resolve := [:r | objects at: r ifAbsent: [self stubFor: r]].
    batch doWithIndex: [:o :k | fill fill: (reals at: k) from: (bytes at: o) resolve: resolve].
    stubs := batch collect: [:o | objects at: o ifAbsent: [self stubFor: o]].
    stubs asArray primBecomeForward: reals asArray.
    "désormais objects, oids et toutes les références désignent les objets chargés"
    reals do: [:o | o dbAfterLoad].
    batch do: [:o | | x |
      x := objects at: o.
      saved at: o put: (fill encode: x refs: [:y | oids at: y]).
      self watch: x].
    ^objects at: oid
  ]
  "nombre d'objets chargés (sans les stubs)"
  loadedCount [ | n | n := 0. objects do: [:o | o dbIsStub ifFalse: [n := n + 1]]. ^n ]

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
  "objet de l'oid (un stub s'il n'est pas encore chargé), nil si l'oid n'a jamais été enregistré"
  objectAt: oid [ ^objects at: oid ifAbsent: [(versions includesKey: oid) ifTrue: [self stubFor: oid] ifFalse: [nil]] ]

  "--- commit"
  "objets connus dont l'encodage diffère du dernier état enregistré (sans les nouveaux)"
  changedObjects [
    | r |
    r := OrderedCollection new.
    self candidates do: [:oid | | o |
      o := objects at: oid.
      (codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = (saved at: oid ifAbsent: [nil]) ifFalse: [r add: o]].
    ^r
  ]
  commit [
    | work assigned frame encoded i first |
    self checkOpen.
    work := OrderedCollection new addAll: self candidates; yourself.
    assigned := OrderedCollection new.
    first := nextOid.
    encoded := OrderedCollection new.
    [i := 1.
     [i <= work size] whileTrue: [| oid o b |
       oid := work at: i.
       o := oid < first ifTrue: [objects at: oid] ifFalse: [assigned at: oid - first + 1].
       b := codec encode: o refs: [:y | | x |
         "un stub d'une autre base : son objet, copié ici comme objet nouveau"
         x := y.
         (x dbIsStub and: [(oids includesKey: x) not]) ifTrue: [x := x dbStubDb fault: x].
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
    encodedCount := work size.
    "examinés (et nouveaux) : de nouveau surveillés"
    assigned doWithIndex: [:x :k | objects at: first + k - 1 put: x].
    work do: [:oid | self watch: (objects at: oid)].
    self clearCandidates.
    encoded isEmpty ifTrue: [^nil].
    frame records do: [:r | versions at: r oid put: r. saved at: r oid put: r bytes. r forgetBytes].
    schema clearPending.
    ^frame commit
  ]
  "les objets connus modifiés reprennent leur dernier état enregistré"
  abort [
    | resolve cands |
    self checkOpen.
    resolve := [:oid | objects at: oid ifAbsent: [DbError signal: 'db: dangling reference to oid ' , oid printString]].
    cands := self candidates.
    encodedCount := cands size.
    cands do: [:oid | | o b fresh |
      o := objects at: oid.
      b := saved at: oid ifAbsent: [nil].
      (codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = b ifFalse: [
        "la reprise elle-même n'est pas une écriture à noter"
        o primDbWatch: false.
        b isNil
          ifTrue: [
            "tenue de racine pas encore enregistrée"
            oid = 1 ifTrue: [o value: nil]]
          ifFalse: [
            (codec refresh: o from: b resolve: resolve) ifFalse: [
              fresh := codec decode: b resolve: resolve.
              o becomeForward: fresh]]].
      self watch: (objects at: oid)].
    self clearCandidates
  ]
  printOn: aStream [ aStream nextPutAll: 'ObjectDB('; nextPutAll: dir; nextPutAll: ', commit '; print: self lastCommit; nextPut: $) ]
]
