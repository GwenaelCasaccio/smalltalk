"Base objet (ObjectDB), étape 2 : schéma et codec, entièrement en Smalltalk (version de référence ;
 une primitive ne viendra que si les bancs l'exigent, avec les mêmes octets).

 Schéma (DbSchema) : chaque forme de classe rencontrée reçoit un numéro (DbClassInfo : numéro, nom
 de classe, noms des champs enregistrés, format 0 pointeurs / 1 octets / 2 mots). Les champs
 enregistrés = variables d'instance (héritées d'abord) moins les champs transitoires de la classe
 (Behavior>>dbTransientFieldNames). Une classe dont les variables changent reçoit une nouvelle forme
 (nouveau numéro, même nom) ; les anciennes restent lisibles : au décodage, les champs sont
 rapprochés par nom (champ disparu = ignoré, champ nouveau = nil). Le schéma s'écrit en données
 simples (asData / fromData:, transportables par Wire).
 Empreinte d'une forme (hash des classes, 82-classhash.st) : ClassShape « à plat » (nom, format,
 tous les champs enregistrés, sans parent : la base les liste elle-même), même valeur dans toutes
 les bases et tous les processus ; Behavior>>dbShapeHash = empreinte de la forme actuelle d'une
 classe. Pas écrite sur disque (elle se recalcule : le format du journal ne change pas) ; asData la
 porte et fromData: la vérifie (schéma transporté).

 Codec (DbCodec) : état d'un objet ↔ octets (un enregistrement) :
   varint n° de forme, varint taille de la partie indexée, valeurs des champs, partie indexée
   (pointeurs : valeurs ; octets : bruts ; mots : entiers).
 Valeur = octet de type : 0 nil, 1 true, 2 false, 3 entier ≥ 0 (varint), 4 entier < 0 (varint de
 -1 - n), 5 caractère (varint), 6 symbole (varint longueur, octets), 7 référence (varint oid),
 8 classe (nom), 9 métaclasse (nom de la classe), 10 case vide d'un dictionnaire (EmptySlot),
 11 flottant (écriture la plus courte : relue à l'identique), 12 grand entier positif et
 13 négatif (magnitude en octets), 16 + k entier k de 0 à 239.
 Valeurs immédiates : nil, booléens, entiers, flottants, Character, Symbol, classes (une fraction
 est un objet ordinaire, ses deux champs des entiers) ; tout autre objet
 (chaînes comprises : elles ont une identité) est une référence, numérotée par le bloc refs: de
 l'appelant et rendue par son bloc resolve:. Une classe refuse d'être enregistrée par
 dbStorable (blocs, contextes, processus, sémaphores, méthodes, verrous, sockets) : DbError.
 Varints : 7 bits par octet, poids faibles d'abord, au plus 9 octets (le 9e au plus 63 : les
 SmallIntegers vont jusqu'à SmallInteger maxVal = 2^62 - 1)."

Error subclass: DbError [ ]

String extend [
  "octets d'un texte hexadécimal (prim 218 ; repli : même résultat en Smalltalk)"
  hexToBytes [ <primitive: #stringHexToBytes> ^self hexToBytesSlow ]
  hexToBytesSlow [
    | r v |
    self size odd ifTrue: [^DbError signal: 'db: odd hexadecimal length'].
    r := String new: self size // 2.
    1 to: r size do: [:i |
      v := 0.
      i * 2 - 1 to: i * 2 do: [:j | | c d |
        c := (self at: j) value.
        d := c <= 57 ifTrue: [c - 48] ifFalse: [c >= 97 ifTrue: [c - 87] ifFalse: [c - 55]].
        (d between: 0 and: 15) ifFalse: [^DbError signal: 'db: bad hexadecimal digit'].
        v := v * 16 + d].
      r basicAt: i put: v].
    ^r
  ]
]

Behavior extend [
  "nom écrit dans une base pour cette classe (ClassRegistry persistentNameOf:)"
  dbClassName [ ^ClassRegistry persistentNameOf: self ]
]
Behavior extend [
  "les instances peuvent-elles être enregistrées dans une base ?"
  dbStorable [ ^true ]
  "évolution du schéma (étape 12) : champs renommés depuis leur enregistrement ({'ancien' -> 'nouveau'})"
  dbRenamedFields [ ^#() ]
  "anciens noms de la classe (ses instances enregistrées sous ces noms sont les siennes)"
  dbFormerNames [ ^#() ]
  "variables d'instance non enregistrées (caches…) : relues à nil"
  dbTransientFieldNames [ ^#() ]
  "format des instances : 0 pointeurs, 1 octets, 2 mots"
  dbFormat [ ^self instVarAt: 3 ]
  "forme enregistrée actuelle (ClassShape à plat : champs enregistrés, transitoires exclus)"
  dbShape [ ^ClassShape name: self name format: self dbFormat fieldNames: (DbClassInfo fieldNamesOf: self) parentHash: nil ]
  dbShapeHash [ ^self dbShape digest ]
]

BlockClosure class extend [ dbStorable [ ^false ] ]
Context class extend [ dbStorable [ ^false ] ]
Process class extend [ dbStorable [ ^false ] ]
Semaphore class extend [ dbStorable [ ^false ] ]
CompiledMethod class extend [ dbStorable [ ^false ] ]
FileLock class extend [ dbStorable [ ^false ] ]
Socket class extend [ dbStorable [ ^false ] ]
ServerSocket class extend [ dbStorable [ ^false ] ]

"--- valeurs : double aiguillage (un envoi par valeur)"
Object extend [ dbPutOn: aCodec [ aCodec putRef: self ] ]
UndefinedObject extend [ dbPutOn: aCodec [ aCodec byte: 0 ] ]
True extend [ dbPutOn: aCodec [ aCodec byte: 1 ] ]
False extend [ dbPutOn: aCodec [ aCodec byte: 2 ] ]
SmallInteger extend [
  dbPutOn: aCodec [
    self < 0 ifTrue: [aCodec byte: 4. ^aCodec varint: -1 - self].
    self < 240 ifTrue: [^aCodec byte: self + 16].
    aCodec byte: 3.
    aCodec varint: self
  ]
]
Character extend [ dbPutOn: aCodec [ aCodec byte: 5. aCodec varint: self value ] ]
"un sélecteur privé d'un module lié n'a pas de nom hors du module : refusé (relu, il deviendrait le
 symbole global du même texte) ; une classe s'écrit par son nom persistant (qualifié si elle est
 privée à un module). La primitive de l'encodeur laisse ces deux cas au code Smalltalk."
Symbol extend [
  dbPutOn: aCodec [
    | m |
    m := self privateModule.
    m isNil ifFalse: [^DbError signal: 'db: ' , self printString , ' is a private selector of module ' , m unit name , ' (not persistent)'].
    aCodec byte: 6. aCodec putBytes: self
  ]
]
Class extend [ dbPutOn: aCodec [ aCodec byte: 8. aCodec putBytes: self dbClassName ] ]
Metaclass extend [ dbPutOn: aCodec [ aCodec byte: 9. aCodec putBytes: self soleInstance dbClassName ] ]
EmptySlot extend [ dbPutOn: aCodec [ aCodec byte: 10 ] ]
Float extend [ dbPutOn: aCodec [ aCodec byte: 11. aCodec putBytes: self printString ] ]
LargePositiveInteger extend [
  dbPutOn: aCodec [
    | b |
    b := ByteArray new: self digitLength.
    1 to: b size do: [:i | b at: i put: (self digitAt: i)].
    aCodec byte: (self negative ifTrue: [13] ifFalse: [12]).
    aCodec putBytes: b
  ]
]
Dictionary class extend [ emptyMarker [ ^Empty ] ]

"Table oid → valeur des tables de la base et des sessions (versions, objets, états enregistrés…) :
 les oids sont des petits entiers attribués à la suite, la table est faite de pages de 256 cases,
 créées au premier oid de la page — pas de hachage ni de comparaison par clé, mémoire en proportion
 des pages touchées. Pages des oids de 0 à MaxPaged - 1 dans un tableau ; au-delà (oids sur 64 bits
 d'une grande base, ou forgés), pages rangées par numéro dans un Dictionary (far) : même coût par
 clé, sans falaise, et jamais de tableau démesuré. Une clé qui n'est pas un SmallInteger positif
 va dans un Dictionary à part (other). Protocole des dictionnaires utilisé par la base ; parcours
 par oid croissant (puis les clés à part)."
Collection subclass: DbOidTable [
  | pages count other far |
  Absent := Object new.
  MaxPaged := 16777216.
  DbOidTable class >> new [ ^self basicNew init ]
  init [ pages := Array new: 4. count := 0 ]
  size [ ^count ]
  "page de la clé k (SmallInteger >= 0), ou nil ; create : créée au besoin"
  pageOf: k create: aBoolean [
    | i p |
    k < MaxPaged ifFalse: [
      far isNil ifTrue: [aBoolean ifFalse: [^nil]. far := Dictionary new].
      i := k bitShift: -8.
      ^aBoolean
        ifTrue: [far at: i ifAbsent: [far at: i put: (Array new: 256 withAll: Absent)]]
        ifFalse: [far at: i ifAbsent: [nil]]].
    i := (k bitShift: -8) + 1.
    i > pages size ifTrue: [| a n |
      aBoolean ifFalse: [^nil].
      n := pages size.
      [n < i] whileTrue: [n := n * 2].
      a := Array new: n.
      1 to: pages size do: [:j | a at: j put: (pages at: j)].
      pages := a].
    p := pages at: i.
    (p isNil and: [aBoolean]) ifTrue: [pages at: i put: (p := Array new: 256 withAll: Absent)].
    ^p
  ]
  at: k ifAbsent: aBlock [
    | p v |
    (k class == SmallInteger and: [k >= 0])
      ifFalse: [^other isNil ifTrue: [aBlock value] ifFalse: [other at: k ifAbsent: aBlock]].
    (p := self pageOf: k create: false) isNil ifTrue: [^aBlock value].
    (v := p at: (k bitAnd: 255) + 1) == Absent ifTrue: [^aBlock value].
    ^v
  ]
  at: k [ ^self at: k ifAbsent: [self error: 'key not found'] ]
  includesKey: k [
    | p |
    (k class == SmallInteger and: [k >= 0]) ifFalse: [^other notNil and: [other includesKey: k]].
    (p := self pageOf: k create: false) isNil ifTrue: [^false].
    ^(p at: (k bitAnd: 255) + 1) == Absent ifTrue: [false] ifFalse: [true]
  ]
  at: k ifAbsentPut: aBlock [ ^self at: k ifAbsent: [self at: k put: aBlock value] ]
  at: k put: v [
    | i p |
    (k class == SmallInteger and: [k >= 0]) ifFalse: [
      other isNil ifTrue: [other := Dictionary new].
      (other includesKey: k) ifFalse: [count := count + 1].
      ^other at: k put: v].
    p := self pageOf: k create: true.
    i := (k bitAnd: 255) + 1.
    (p at: i) == Absent ifTrue: [count := count + 1].
    p at: i put: v.
    ^v
  ]
  removeKey: k ifAbsent: aBlock [
    | p v i |
    (k class == SmallInteger and: [k >= 0]) ifFalse: [
      (other notNil and: [other includesKey: k]) ifFalse: [^aBlock value].
      count := count - 1.
      ^other removeKey: k].
    (p := self pageOf: k create: false) isNil ifTrue: [^aBlock value].
    i := (k bitAnd: 255) + 1.
    (v := p at: i) == Absent ifTrue: [^aBlock value].
    p at: i put: Absent.
    count := count - 1.
    ^v
  ]
  removeKey: k [ ^self removeKey: k ifAbsent: [self error: 'key not found'] ]
  keysAndValuesDo: aBlock [
    | p v |
    1 to: pages size do: [:i |
      (p := pages at: i) isNil ifFalse: [
        1 to: 256 do: [:j | (v := p at: j) == Absent ifFalse: [aBlock value: i - 1 * 256 + j - 1 value: v]]]].
    far isNil ifFalse: [
      far keys asSortedCollection do: [:i |
        p := far at: i.
        1 to: 256 do: [:j | (v := p at: j) == Absent ifFalse: [aBlock value: i * 256 + j - 1 value: v]]]].
    other isNil ifFalse: [other keysAndValuesDo: aBlock]
  ]
  do: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: v] ]
  keysDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k] ]
  keys [ | r | r := OrderedCollection new: count. self keysDo: [:k | r add: k]. ^r ]
  values [ | r | r := OrderedCollection new: count. self do: [:v | r add: v]. ^r ]
]

"Après le chargement de tout un graphe : un objet dont l'état dépend de la session (hachages par
 identité) se remet en ordre ; vrai s'il a changé quelque chose"
Object extend [
  dbAfterLoad [ ^false ]
  "objet chargé d'une forme enregistrée différente de sa classe actuelle (champs ajoutés, retirés,
   renommés, classe renommée) : oldFields (DbOldFields) donne toutes les valeurs enregistrées, sous
   leurs anciens noms ; les champs vivants sont déjà remplis par nom (renommages compris)"
  dbMigrateFrom: oldFields [ ^self ]
  "forme dépassée, après le chargement du lot : migrations déclarées par la classe (shapeMigrations,
   89-classmigrate.st) s'il y a un chemin de la forme enregistrée à l'actuelle (leurs valeurs
   remplacent alors celles rapprochées par nom ; les champs transitoires restent nil), puis
   dbMigrateFrom: ; migrators : cache classe -> ShapeMigrator du lot ; une erreur d'une migration
   est une DbError"
  dbMigrateLoaded: oldFields migrators: aDictionary [
    | cls m vals transient |
    cls := self class.
    m := aDictionary isNil ifTrue: [ShapeMigrator for: cls] ifFalse: [aDictionary at: cls ifAbsentPut: [ShapeMigrator for: cls]].
    vals := [m migrate: oldFields values names: oldFields fieldNames hash: oldFields shapeHash]
      on: MigrationError do: [:e | ^DbError signal: 'db: ' , e messageText].
    vals isNil ifFalse: [
      transient := cls dbTransientFieldNames collect: [:n | n asString].
      cls allInstVarNames doWithIndex: [:n :i | (transient includes: n asString) ifFalse: [self instVarAt: i put: (vals at: i)]]].
    ^self dbMigrateFrom: oldFields
  ]
]

"valeurs d'un enregistrement sous leurs noms enregistrés (migrations)"
Object subclass: DbOldFields [
  | className names values shapeHash |
  DbOldFields class >> className: aString names: anArray values: vals [ ^self new setClassName: aString names: anArray values: vals ]
  DbOldFields class >> className: aString names: anArray values: vals shapeHash: aHash [
    ^(self className: aString names: anArray values: vals) setShapeHash: aHash
  ]
  setClassName: aString names: anArray values: vals [ className := aString. names := anArray. values := vals ]
  setShapeHash: aHash [ shapeHash := aHash ]
  className [ ^className ]
  fieldNames [ ^names ]
  values [ ^values ]
  "empreinte de la forme enregistrée (DbClassInfo shapeHash), ou nil"
  shapeHash [ ^shapeHash ]
  includes: aName [ ^names includes: aName asString ]
  at: aName ifAbsent: aBlock [ | i | i := names indexOf: aName asString. ^i = 0 ifTrue: [aBlock value] ifFalse: [values at: i] ]
  at: aName [ ^self at: aName ifAbsent: [DbError signal: 'db: no stored field ' , aName asString , ' in ' , className] ]
  keysAndValuesDo: aBlock [ 1 to: names size do: [:i | aBlock value: (names at: i) value: (values at: i)] ]
  printOn: aStream [ aStream nextPutAll: 'DbOldFields('; nextPutAll: className; nextPut: $) ]
]

"objet enregistré dont la classe n'existe plus (ni sous un ancien nom) : consultable, pas
 enregistrable (la classe d'origine serait perdue)"
Object subclass: DbUnknown [
  | className fields indexed |
  DbUnknown class >> dbStorable [ ^false ]
  setClassName: aString fields: oldFields indexed: anObject [ className := aString. fields := oldFields. indexed := anObject ]
  className [ ^className ]
  "les valeurs enregistrées (DbOldFields)"
  fields [ ^fields ]
  fieldNamed: aName [ ^fields at: aName ]
  "partie indexée : Array (pointeurs, mots) ou String (octets), nil s'il n'y en a pas"
  indexed [ ^indexed ]
  printOn: aStream [ aStream nextPutAll: 'a DbUnknown('; nextPutAll: className; nextPut: $) ]
]
"les références directes d'une instance sont chargées avec elle (son dbAfterLoad écrit dedans :
 chargées plus tard, elles seraient déjà surveillées et passeraient pour modifiées)"
Behavior extend [ dbLoadsReferences [ ^false ] ]
Dictionary class extend [ dbLoadsReferences [ ^true ] ]
Dictionary extend [
  "rehachage sur place (mêmes tableaux) : les hachages d'identité changent d'une session à l'autre"
  dbAfterLoad [
    | ks vs |
    "untrusted stored fields: two arrays of the same nonzero size, or the format's error (a missing
     or empty table made the next lookup divide by zero)"
    (keys isArray and: [values isArray and: [keys size > 0 and: [keys size = values size]]])
      ifFalse: [^DbError signal: 'db: bad record: dictionary without a valid table'].
    ks := OrderedCollection new. vs := OrderedCollection new.
    self keysAndValuesDo: [:k :v | ks add: k. vs add: v].
    1 to: keys size do: [:i | keys at: i put: Empty. values at: i put: nil].
    count := 0.
    1 to: ks size do: [:i | self at: (ks at: i) put: (vs at: i)].
    ^true
  ]
]

"forme d'une classe dans une base"
Object subclass: DbClassInfo [
  | id className fieldNames format liveClass liveIvars slots map outdated digest missingStamp |
  DbClassInfo class >> id: n className: aString fieldNames: names format: f [
    ^self new setId: n className: aString fieldNames: names format: f
  ]
  "{id. nom. champs. format} ou {id. nom. champs. format. empreinte} : l'empreinte, si elle est
   donnée, doit être celle de la forme (sinon DbError : schéma altéré ou d'une autre version)"
  DbClassInfo class >> fromData: anArray [
    | i |
    (anArray isArray and: [anArray size = 4 or: [anArray size = 5]]) ifFalse: [^DbError signal: 'db: bad class info'].
    i := self id: (anArray at: 1) className: (anArray at: 2) fieldNames: (anArray at: 3) format: (anArray at: 4).
    (anArray size = 5 and: [(anArray at: 5) ~= i shapeHash])
      ifTrue: [^DbError signal: 'db: shape hash mismatch for ' , i className].
    ^i
  ]
  "classe qui déclare ce nom parmi ses anciens noms, ou nil"
  "classes du système, sans ordre (leur nombre date aussi un échec de résolution)"
  DbClassInfo class >> liveClasses [ ^Smalltalk primAllClasses ]
  "la classe qui a aName parmi ses anciens noms (la première par nom s'il y en a plusieurs), ou nil"
  DbClassInfo class >> classFormerlyNamed: aName [
    | best |
    best := nil.
    self liveClasses do: [:c |
      ((c dbFormerNames anySatisfy: [:x | x asString = aName]) and: [best isNil or: [c name < best name]]) ifTrue: [best := c]].
    ^best
  ]
  "forme actuelle d'une classe vivante : champs enregistrés = variables moins les transitoires"
  DbClassInfo class >> fieldNamesOf: aClass [
    | transient |
    transient := aClass dbTransientFieldNames collect: [:n | n asString].
    ^(aClass allInstVarNames reject: [:n | transient includes: n]) asArray
  ]
  setId: n className: aString fieldNames: names format: f [
    id := n. className := aString asString. fieldNames := names asArray. format := f
  ]
  id [ ^id ]
  "nouveau numéro (forme pas encore écrite, dont le numéro a été pris par un autre processus)"
  id: n [ id := n ]
  className [ ^className ]
  sameShapeAs: anInfo [ ^className = anInfo className and: [fieldNames = anInfo fieldNames and: [format = anInfo format]] ]
  fieldNames [ ^fieldNames ]
  format [ ^format ]
  asData [ ^{id. className. fieldNames. format. self shapeHash} ]
  "forme à plat (ClassShape) et son empreinte (calculée une fois)"
  shape [ ^ClassShape name: className format: format fieldNames: fieldNames parentHash: nil ]
  shapeHash [ ^digest ifNil: [digest := self shape digest] ]
  "la forme enregistrée est-elle exactement la forme actuelle de aClass ? (par les empreintes)"
  hasShapeOf: aClass [ ^self shapeHash = aClass dbShapeHash ]
  "la forme décrit-elle encore aClass ? (vérification rapide : même tableau de variables)"
  matches: aClass [
    | iv |
    iv := aClass instVarAt: 7.
    "liée pour décoder ne veut pas dire identique : une forme dépassée est liée aussi"
    (liveClass == aClass and: [liveIvars == iv and: [outdated == false]]) ifTrue: [^true].
    (className = aClass dbClassName and: [format = aClass dbFormat
      and: [fieldNames = (DbClassInfo fieldNamesOf: aClass)]]) ifFalse: [^false].
    self bindTo: aClass.
    ^true
  ]
  "rangs : slots = case vivante de chaque champ enregistré, renommages de la classe compris (0 =
   absent de la classe vivante) ; outdated = la forme enregistrée n'est plus celle de la classe"
  bindTo: aClass [
    | live renames |
    live := aClass allInstVarNames asArray.
    renames := aClass dbRenamedFields.
    slots := fieldNames collect: [:n | | r |
      r := renames detect: [:a | a key asString = n] ifNone: [nil].
      live indexOf: (r isNil ifTrue: [n] ifFalse: [r value asString])].
    outdated := className ~= aClass dbClassName or: [fieldNames ~= (DbClassInfo fieldNamesOf: aClass)].
    liveClass := aClass.
    liveIvars := aClass instVarAt: 7
  ]
  "classe vivante de ce nom, ou qui l'a porté (dbFormerNames) ; nil si aucune ; DbError si son
   format a changé"
  liveClassOrNil [
    | c |
    (liveClass notNil and: [liveIvars == (liveClass instVarAt: 7)]) ifTrue: [^liveClass].
    c := ClassRegistry classNamed: className.
    c isNil ifTrue: [| n |
      "classe disparue : l'échec est gardé tant qu'aucune classe n'est ajoutée ou retirée (chaque
       objet d'une forme inconnue relancerait sinon la recherche dans toutes les classes)"
      n := DbClassInfo liveClasses size.
      missingStamp = n ifTrue: [^nil].
      c := DbClassInfo classFormerlyNamed: className.
      "variante cachée d'un composite (Nom[emplacement=Composant,…]) : recréée au besoin"
      c isNil ifTrue: [c := (Smalltalk at: #Composite ifAbsent: [nil]) ifNotNil: [:k | k variantNamed: className]].
      c isNil ifTrue: [missingStamp := n. ^nil]].
    c dbFormat = format ifFalse: [^DbError signal: 'db: format of ' , className , ' changed'].
    self bindTo: c.
    ^c
  ]
  "classe vivante (DbError si elle n'existe plus)"
  liveClass [
    | c |
    (liveClass notNil and: [liveIvars == (liveClass instVarAt: 7)]) ifTrue: [^liveClass].
    c := self liveClassOrNil.
    c isNil ifTrue: [^DbError signal: 'db: unknown class ' , className].
    ^c
  ]
  "la classe n'existe plus"
  isMissing [ ^self liveClassOrNil isNil ]
  "forme enregistrée différente de la classe actuelle (ou classe disparue)"
  isOutdated [ ^self liveClassOrNil isNil or: [outdated] ]
  slots [
    (liveClass notNil and: [liveIvars == (liveClass instVarAt: 7)]) ifTrue: [^slots].
    self liveClass.
    ^slots
  ]
  "rangs des champs (nil si la classe a disparu) : une seule résolution de la classe vivante"
  slotsOrNil [
    (liveClass notNil and: [liveIvars == (liveClass instVarAt: 7)]) ifTrue: [^slots].
    ^self liveClassOrNil isNil ifTrue: [nil] ifFalse: [slots]
  ]
  "après slotsOrNil ou liveClass : la forme liée est-elle dépassée ?"
  boundOutdated [ ^outdated ]
  printOn: aStream [ aStream nextPutAll: 'DbClassInfo('; print: id; space; nextPutAll: className; nextPut: $) ]
]

"formes connues d'une base : par numéro (tableau, numéros denses) et par classe ; pending = formes
 créées depuis clearPending"
Object subclass: DbSchema [
  | byId byClass nextId pending count |
  DbSchema class >> new [ ^self basicNew init ]
  DbSchema class >> fromData: anArray [ | s | s := self new. anArray do: [:d | s add: (DbClassInfo fromData: d)]. ^s ]
  init [ byId := Array new: 16. byClass := IdentityDictionary new. nextId := 1. count := 0. pending := OrderedCollection new ]
  add: anInfo [
    | i a |
    i := anInfo id.
    (i isInteger and: [i >= 1]) ifFalse: [^DbError signal: 'db: bad class id ' , i printString].
    "numéros attribués à la suite : un numéro bien au-delà des formes connues vient d'octets
     forgés (point de reprise, trame) ; jamais de tableau démesuré"
    i > (byId size * 2 + 4096) ifTrue: [^DbError signal: 'db: bad class id ' , i printString].
    (self includesId: i) ifTrue: [^DbError signal: 'db: duplicate class id ' , i printString].
    i > byId size ifTrue: [
      a := Array new: (byId size * 2 max: i).
      a primReplaceFrom: 1 to: byId size with: byId startingAt: 1.
      byId := a].
    byId at: i put: anInfo.
    count := count + 1.
    nextId := nextId max: anInfo id + 1.
    ^anInfo
  ]
  "forme de aClass pour l'encodage, créée si besoin (nouvelle forme si la classe a changé)"
  infoFor: aClass [
    | info |
    info := byClass at: aClass ifAbsent: [nil].
    (info notNil and: [info matches: aClass]) ifTrue: [^info].
    aClass dbStorable ifFalse: [^DbError signal: 'db: cannot store instances of ' , aClass name].
    aClass isPrivateToVat ifTrue: [^DbError signal: 'db: class ' , aClass name , ' is private to a vat (not persistent)'].
    "création sans être interrompu : le schéma est partagé par les sessions des processus"
    ^Smalltalk withoutInterrupts: [| i |
      i := self infos detect: [:x | x matches: aClass] ifNone: [nil].
      i isNil ifTrue: [
        i := self add: (DbClassInfo id: nextId className: aClass dbClassName fieldNames: (DbClassInfo fieldNamesOf: aClass) format: aClass dbFormat).
        pending add: i].
      byClass at: aClass put: i.
      i]
  ]
  "forme lue dans le journal (commit d'un autre processus compris) : ajoutée ; si son numéro est
   celui d'une forme locale pas encore écrite, la même forme devient écrite, une autre forme
   locale prend un nouveau numéro ; un conflit avec une forme écrite est une corruption"
  merge: anInfo [
    | local |
    (self includesId: anInfo id) ifFalse: [^self add: anInfo].
    local := self infoAt: anInfo id.
    (local sameShapeAs: anInfo) ifTrue: [pending remove: local ifAbsent: [nil]. ^local].
    (pending includes: local) ifFalse: [^DbError signal: 'db: schema conflict on class id ' , anInfo id printString].
    ^Smalltalk withoutInterrupts: [
      byId at: local id put: nil.
      count := count - 1.
      self add: anInfo.
      local id: nextId.
      self add: local.
      anInfo]
  ]
  infoAt: id [
    | i |
    (id >= 1 and: [id <= byId size and: [(i := byId at: id) notNil]]) ifTrue: [^i].
    ^DbError signal: 'db: unknown class id ' , id printString
  ]
  includesId: id [ ^id >= 1 and: [id <= byId size and: [(byId at: id) notNil]] ]
  size [ ^count ]
  infos [ ^(byId select: [:i | i notNil]) asArray ]
  "numéro de la prochaine forme nouvelle"
  nextId [ ^nextId ]
  "forme d'empreinte aHash, ou nil"
  infoWithHash: aHash [ ^self infos detect: [:i | i shapeHash = aHash] ifNone: [nil] ]
  pending [ ^pending asArray ]
  clearPending [ pending := OrderedCollection new ]
  asData [ ^self infos collect: [:i | i asData] ]
]

"encodeur et décodeur d'enregistrements ; un codec sert à une base (son schéma)"
Object subclass: DbCodec [
  | schema buf n data pos limit refs resolve lastClass lastInfo old slowOnly |
  DbCodec class >> on: aSchema [ ^self new setSchema: aSchema ]
  setSchema: aSchema [ schema := aSchema. buf := String new: 256 ]
  schema [ ^schema ]
  "tests : vrai = code Smalltalk seulement (référence des primitives 219-222)"
  slowOnly: aBoolean [ slowOnly := aBoolean ]
  fast [ ^slowOnly ~~ true ]

  "--- encodage"
  "octets de l'état de anObject ; refBlock donne l'oid de chaque objet référencé"
  "octets de l'état de anObject (primitives 220-221 de 47-dbcodec.lisp : objets référencés, puis
   octets avec leurs oids ; repli et référence : encodeSlow:refs:, mêmes octets)"
  encode: anObject refs: refBlock [
    | info objs oids r sl marker |
    self fast ifFalse: [^self encodeSlow: anObject refs: refBlock].
    info := self infoOf: anObject.
    sl := info slots.
    marker := Dictionary emptyMarker.
    objs := self primRefsOf: anObject slots: sl format: info format empty: marker.
    objs isNil ifTrue: [^self encodeSlow: anObject refs: refBlock].
    oids := Array new: objs size.
    1 to: objs size do: [:i | oids at: i put: (refBlock value: (objs at: i))].
    r := self primEncode: anObject id: info id slots: sl format: info format oids: oids empty: marker.
    ^r isNil ifTrue: [self encodeSlow: anObject refs: refBlock] ifFalse: [r]
  ]
  primRefsOf: obj slots: sl format: f empty: marker [ <primitive: #dbCodecRefsOfSlotsFormat> ^nil ]
  primEncode: obj id: id slots: sl format: f oids: oids empty: marker [ <primitive: #dbCodecEncodeIdSlots> ^nil ]
  "forme de la classe de anObject (une entrée de cache : la dernière classe encodée)"
  infoOf: anObject [
    | cls |
    cls := anObject basicClass.
    (cls == lastClass and: [lastInfo matches: cls]) ifTrue: [^lastInfo].
    lastInfo := schema infoFor: cls.
    lastClass := cls.
    ^lastInfo
  ]
  encodeSlow: anObject refs: refBlock [
    | info k f sl |
    refs := refBlock.
    n := 0.
    info := self infoOf: anObject.
    self varint: info id.
    k := anObject basicSize.
    self varint: k.
    sl := info slots.
    1 to: sl size do: [:i |
      f := sl at: i.
      f = 0 ifTrue: [self byte: 0] ifFalse: [(anObject instVarAt: f) dbPutOn: self]].
    k > 0 ifTrue: [
      f := info format.
      f = 0 ifTrue: [1 to: k do: [:i | (anObject basicAt: i) dbPutOn: self]].
      f = 1 ifTrue: [self rawBytes: anObject size: k].
      f = 2 ifTrue: [1 to: k do: [:i | self putInt: (anObject basicAt: i)]]].
    refs := nil.
    ^buf copyFrom: 1 to: n
  ]
  grow: extra [
    | b |
    b := String new: (buf size * 2 max: n + extra + 64).
    b primReplaceFrom: 1 to: n with: buf startingAt: 1.
    buf := b
  ]
  byte: b [
    n = buf size ifTrue: [self grow: 1].
    n := n + 1.
    buf basicAt: n put: b
  ]
  varint: anInteger [
    | v |
    anInteger < 128 ifTrue: [^self byte: anInteger].
    v := anInteger.
    [v >= 128] whileTrue: [self byte: (v bitAnd: 127) + 128. v := v bitShift: -7].
    self byte: v
  ]
  putInt: i [ i < 0 ifTrue: [self byte: 4. ^self varint: -1 - i]. self byte: 3. self varint: i ]
  rawBytes: anObject size: k [
    n + k > buf size ifTrue: [self grow: k].
    (anObject isKindOf: ArrayedCollection)
      ifTrue: [buf primReplaceFrom: n + 1 to: n + k with: anObject startingAt: 1]
      ifFalse: [1 to: k do: [:i | buf basicAt: n + i put: (anObject basicAt: i)]].
    n := n + k
  ]
  putBytes: aString [ self varint: aString size. self rawBytes: aString size: aString size ]
  putRef: anObject [ self byte: 7. self varint: (refs value: anObject) ]

  "--- décodage"
  "nouvel objet décrit par les octets ; resolveBlock rend l'objet de chaque oid référencé"
  decode: aString resolve: resolveBlock [
    | info obj k c |
    self start: aString resolve: resolveBlock.
    info := schema infoAt: self varint.
    k := self varint.
    k > (limit - pos + 1) ifTrue: [^self fail: 'bad indexed size'].
    c := info liveClassOrNil.
    "un symbole est gelé dès sa création : ses octets sont lus dans une chaîne, puis internés"
    c == Symbol ifTrue: [obj := String new: k. self fill: obj info: info size: k. ^obj asSymbol].
    obj := c isNil ifTrue: [DbUnknown basicNew] ifFalse: [k = 0 ifTrue: [c basicNew] ifFalse: [c basicNew: k]].
    self fill: obj info: info size: k.
    ^obj
  ]
  newFor: info size: k [
    | c |
    c := info liveClassOrNil.
    c == Symbol ifTrue: [^String new: k].
    ^self newForClass: c size: k
  ]
  newForClass: c size: k [
    c isNil ifTrue: [^DbUnknown basicNew].
    ^k = 0 ifTrue: [c basicNew] ifFalse: [c basicNew: k]
  ]
  "après un remplissage : valeurs enregistrées (DbOldFields) si la forme était dépassée, sinon nil"
  migrationData [ ^old ]
  "remet l'état de anObject à celui des octets, sur place ; faux (rien n'est changé) si la classe ou
   la taille indexée diffère : l'appelant crée alors un nouvel objet (decode:resolve:) et le substitue"
  refresh: anObject from: aString resolve: resolveBlock [
    | info k |
    self start: aString resolve: resolveBlock.
    info := schema infoAt: self varint.
    k := self varint.
    k > (limit - pos + 1) ifTrue: [^self fail: 'bad indexed size'].
    (info isMissing not and: [anObject class == info liveClass and: [anObject basicSize = k]]) ifFalse: [resolve := nil. ^false].
    "les cases absentes de l'enregistrement (champ nouveau ou transitoire) valent nil"
    1 to: anObject instSize do: [:i | anObject instVarAt: i put: nil].
    self fill: anObject info: info size: k.
    ^true
  ]
  "objet vide (sans état) de la forme et de la taille décrites : premier temps d'un chargement de
   graphe (cycles) ; fill:from:resolve: le remplit ensuite"
  instantiate: aString [
    | info k |
    self start: aString resolve: nil.
    info := schema infoAt: self varint.
    k := self varint.
    k > (limit - pos + 1) ifTrue: [^self fail: 'bad indexed size'].
    ^self newFor: info size: k
  ]
  "remplit un objet créé par instantiate: avec les mêmes octets"
  fill: anObject from: aString resolve: resolveBlock [
    | info k |
    self start: aString resolve: resolveBlock.
    info := schema infoAt: self varint.
    k := self varint.
    k > (limit - pos + 1) ifTrue: [^self fail: 'bad indexed size'].
    ^self fill: anObject info: info size: k
  ]
  "n° de forme d'un enregistrement"
  classIdOf: aString [ self start: aString resolve: nil. ^self varint ]
  "oids référencés par un enregistrement, dans l'ordre (doublons compris)"
  "oids référencés par un enregistrement (prim 222 ; repli : refsInSlow:)"
  refsIn: aString [
    | info k r |
    self fast ifFalse: [^self refsInSlow: aString].
    self start: aString resolve: nil.
    info := schema infoAt: self varint.
    k := self varint.
    k > (limit - pos + 1) ifTrue: [^self fail: 'bad indexed size'].
    r := self primRefsIn: aString at: pos fields: info fieldNames size size: k format: info format.
    ^r isNil ifTrue: [self refsInSlow: aString] ifFalse: [r]
  ]
  primRefsIn: s at: p fields: nf size: k format: f [ <primitive: #dbCodecRefsInAtFields> ^nil ]
  refsInSlow: aString [
    | info k r |
    r := OrderedCollection new.
    self start: aString resolve: [:oid | r add: oid. nil].
    info := schema infoAt: self varint.
    k := self varint.
    k > (limit - pos + 1) ifTrue: [^self fail: 'bad indexed size'].
    info fieldNames size timesRepeat: [self value].
    info format = 0 ifTrue: [k timesRepeat: [self value]].
    resolve := nil.
    ^r asArray
  ]
  "taille indexée d'un enregistrement (k > limit - pos + 1 refusé, en ligne aux lectures) : chaque
   élément prend au moins un octet (octets non fiables : pas d'objet démesuré alloué pour un
   enregistrement qui ne le contient pas)"
  start: aString resolve: aBlock [ data := aString. pos := 1. limit := aString size. resolve := aBlock ]
  fill: obj info: info size: k [
    | sl f v vals |
    old := nil.
    sl := info slotsOrNil.
    sl isNil ifTrue: [^self fillUnknown: obj info: info size: k].
    "forme à jour : primitive 219 (valeurs immédiates écrites, références rendues) ; repli : la suite"
    (self fast and: [info boundOutdated not]) ifTrue: [| refs2 |
      refs2 := self primFill: obj bytes: data at: pos size: k slots: sl format: info format empty: Dictionary emptyMarker.
      refs2 isNil ifFalse: [
        1 to: refs2 size by: 2 do: [:i | | slot |
          slot := refs2 at: i.
          slot > 0
            ifTrue: [obj instVarAt: slot put: (resolve value: (refs2 at: i + 1))]
            ifFalse: [obj basicAt: 0 - slot put: (resolve value: (refs2 at: i + 1))]].
        resolve := nil.
        ^obj]].
    info boundOutdated
      ifTrue: [
        "forme dépassée : valeurs gardées pour dbMigrateFrom:"
        vals := Array new: sl size.
        1 to: sl size do: [:i |
          v := self value.
          vals at: i put: v.
          f := sl at: i.
          f = 0 ifFalse: [obj instVarAt: f put: v]].
        old := DbOldFields className: info className names: info fieldNames values: vals shapeHash: info shapeHash]
      ifFalse: [
        1 to: sl size do: [:i |
          v := self value.
          f := sl at: i.
          f = 0 ifFalse: [obj instVarAt: f put: v]]].
    k > 0 ifTrue: [
      f := info format.
      f = 0 ifTrue: [1 to: k do: [:i | obj basicAt: i put: self value]].
      f = 1 ifTrue: [
        pos + k - 1 > limit ifTrue: [^self fail: 'truncated'].
        (obj isKindOf: ArrayedCollection)
          ifTrue: [obj primReplaceFrom: 1 to: k with: data startingAt: pos]
          ifFalse: [1 to: k do: [:i | obj basicAt: i put: (data basicAt: pos + i - 1)]].
        pos := pos + k].
      f = 2 ifTrue: [1 to: k do: [:i | obj basicAt: i put: self value]]].
    pos <= limit ifTrue: [^self fail: 'trailing bytes'].
    resolve := nil.
    ^obj
  ]
  "classe disparue : un DbUnknown avec les valeurs enregistrées"
  fillUnknown: obj info: info size: k [
    | vals ix f |
    vals := Array new: info fieldNames size.
    1 to: vals size do: [:i | vals at: i put: self value].
    ix := nil.
    k > 0 ifTrue: [
      f := info format.
      f = 1
        ifTrue: [
          pos + k - 1 > limit ifTrue: [^self fail: 'truncated'].
          ix := data copyFrom: pos to: pos + k - 1.
          pos := pos + k]
        ifFalse: [ix := Array new: k. 1 to: k do: [:i | ix at: i put: self value]]].
    pos <= limit ifTrue: [^self fail: 'trailing bytes'].
    resolve := nil.
    obj setClassName: info className fields: (DbOldFields className: info className names: info fieldNames values: vals) indexed: ix.
    ^obj
  ]
  primFill: obj bytes: s at: p size: k slots: sl format: f empty: marker [ <primitive: #dbCodecFillBytesAt> ^nil ]
  fail: msg [ resolve := nil. ^DbError signal: 'db: bad record: ' , msg ]
  nextByte [
    | b |
    pos > limit ifTrue: [^self fail: 'truncated'].
    b := data basicAt: pos.
    pos := pos + 1.
    ^b
  ]
  varint [
    | v b shift |
    "un seul octet : le cas courant"
    pos > limit ifTrue: [^self fail: 'truncated'].
    b := data basicAt: pos.
    b < 128 ifTrue: [pos := pos + 1. ^b].
    v := 0. shift := 0.
    [b := self nextByte.
     shift >= 56 ifTrue: [
       "9e octet : le dernier, borné pour rester un SmallInteger"
       (shift > 56 or: [b > 63]) ifTrue: [^self fail: 'integer too long']].
     v := v bitOr: ((b bitAnd: 127) bitShift: shift).
     shift := shift + 7.
     b >= 128] whileTrue.
    ^v
  ]
  bytes [
    | k s |
    k := self varint.
    pos + k - 1 > limit ifTrue: [^self fail: 'truncated'].
    s := data copyFrom: pos to: pos + k - 1.
    pos := pos + k.
    ^s
  ]
  value [
    | t c |
    "octet lu sur place (pas d'envoi de nextByte : chemin le plus fréquent)"
    pos > limit ifTrue: [^self fail: 'truncated'].
    t := data basicAt: pos.
    pos := pos + 1.
    t >= 16 ifTrue: [^t - 16].
    t = 7 ifTrue: [^resolve value: self varint].
    t = 0 ifTrue: [^nil].
    t = 1 ifTrue: [^true].
    t = 2 ifTrue: [^false].
    t = 3 ifTrue: [^self varint].
    t = 4 ifTrue: [^-1 - self varint].
    t = 5 ifTrue: [| n | n := self varint. n > 16r10FFFF ifTrue: [^self fail: 'bad character']. ^Character value: n].
    t = 6 ifTrue: [^self bytes asSymbol].
    t = 10 ifTrue: [^Dictionary emptyMarker].
    t = 11 ifTrue: [| f | f := Float readFrom: self bytes. f isNil ifTrue: [^self fail: 'invalid float']. ^f].
    (t = 12 or: [t = 13]) ifTrue: [| b |
      b := self bytes.
      b size > 32768 ifTrue: [^self fail: 'integer too large'].
      ^Integer fromBytes: b negative: t = 13].
    (t = 8 or: [t = 9]) ifTrue: [
      c := ClassRegistry classNamed: self bytes asString.
      c isNil ifTrue: [^self fail: 'unknown class'].
      ^t = 8 ifTrue: [c] ifFalse: [c class]].
    ^self fail: 'unknown value type ' , t printString
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection Behavior BlockClosure ByteArray Character Class ClassRegistry ClassShape
  Collection CompiledMethod Context Dictionary EmptySlot Error False FileLock Float IdentityDictionary Integer
  LargePositiveInteger Metaclass MigrationError Object OrderedCollection Process Semaphore ServerSocket
  ShapeMigrator SmallInteger Smalltalk Socket String Symbol True UndefinedObject"
