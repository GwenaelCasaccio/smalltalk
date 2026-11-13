"Base objet (ObjectDB), étape 2 : schéma et codec, entièrement en Smalltalk (version de référence ;
 une primitive ne viendra que si les bancs l'exigent, avec les mêmes octets).

 Schéma (DbSchema) : chaque forme de classe rencontrée reçoit un numéro (DbClassInfo : numéro, nom
 de classe, noms des champs enregistrés, format 0 pointeurs / 1 octets / 2 mots). Les champs
 enregistrés = variables d'instance (héritées d'abord) moins les champs transitoires de la classe
 (Behavior>>dbTransientFieldNames). Une classe dont les variables changent reçoit une nouvelle forme
 (nouveau numéro, même nom) ; les anciennes restent lisibles : au décodage, les champs sont
 rapprochés par nom (champ disparu = ignoré, champ nouveau = nil). Le schéma s'écrit en données
 simples (asData / fromData:, transportables par Wire).

 Codec (DbCodec) : état d'un objet ↔ octets (un enregistrement) :
   varint n° de forme, varint taille de la partie indexée, valeurs des champs, partie indexée
   (pointeurs : valeurs ; octets : bruts ; mots : entiers).
 Valeur = octet de type : 0 nil, 1 true, 2 false, 3 entier ≥ 0 (varint), 4 entier < 0 (varint de
 -1 - n), 5 caractère (varint), 6 symbole (varint longueur, octets), 7 référence (varint oid),
 8 classe (nom), 9 métaclasse (nom de la classe), 10 case vide d'un dictionnaire (EmptySlot),
 16 + k entier k de 0 à 239.
 Valeurs immédiates : nil, booléens, SmallInteger, Character, Symbol, classes ; tout autre objet
 (chaînes comprises : elles ont une identité) est une référence, numérotée par le bloc refs: de
 l'appelant et rendue par son bloc resolve:. Une classe refuse d'être enregistrée par
 dbStorable (blocs, contextes, processus, sémaphores, méthodes, verrous, sockets) : DbError.
 Varints : 7 bits par octet, poids faibles d'abord, au plus 9 octets."

Error subclass: DbError [ ]

Behavior extend [
  "les instances peuvent-elles être enregistrées dans une base ?"
  dbStorable [ ^true ]
  "variables d'instance non enregistrées (caches…) : relues à nil"
  dbTransientFieldNames [ ^#() ]
  "format des instances : 0 pointeurs, 1 octets, 2 mots"
  dbFormat [ ^self instVarAt: 3 ]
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
Symbol extend [ dbPutOn: aCodec [ aCodec byte: 6. aCodec putBytes: self ] ]
Class extend [ dbPutOn: aCodec [ aCodec byte: 8. aCodec putBytes: self name ] ]
Metaclass extend [ dbPutOn: aCodec [ aCodec byte: 9. aCodec putBytes: self soleInstance name ] ]
EmptySlot extend [ dbPutOn: aCodec [ aCodec byte: 10 ] ]
Dictionary class extend [ emptyMarker [ ^Empty ] ]

"Après le chargement de tout un graphe : un objet dont l'état dépend de la session (hachages par
 identité) se remet en ordre ; vrai s'il a changé quelque chose"
Object extend [ dbAfterLoad [ ^false ] ]
"les références directes d'une instance sont chargées avec elle (son dbAfterLoad écrit dedans :
 chargées plus tard, elles seraient déjà surveillées et passeraient pour modifiées)"
Behavior extend [ dbLoadsReferences [ ^false ] ]
Dictionary class extend [ dbLoadsReferences [ ^true ] ]
Dictionary extend [
  "rehachage sur place (mêmes tableaux) : les hachages d'identité changent d'une session à l'autre"
  dbAfterLoad [
    | ks vs |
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
  | id className fieldNames format liveClass liveIvars slots map |
  DbClassInfo class >> id: n className: aString fieldNames: names format: f [
    ^self new setId: n className: aString fieldNames: names format: f
  ]
  DbClassInfo class >> fromData: anArray [
    ^self id: (anArray at: 1) className: (anArray at: 2) fieldNames: (anArray at: 3) format: (anArray at: 4)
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
  asData [ ^{id. className. fieldNames. format} ]
  "la forme décrit-elle encore aClass ? (vérification rapide : même tableau de variables)"
  matches: aClass [
    | iv |
    iv := aClass instVarAt: 7.
    (liveClass == aClass and: [liveIvars == iv]) ifTrue: [^true].
    (className = aClass name asString and: [format = aClass dbFormat
      and: [fieldNames = (DbClassInfo fieldNamesOf: aClass)]]) ifFalse: [^false].
    self bindTo: aClass.
    ^true
  ]
  "rangs : slots = case vivante de chaque champ enregistré (0 = absent de la classe vivante)"
  bindTo: aClass [
    | live |
    live := aClass allInstVarNames asArray.
    slots := fieldNames collect: [:n | live indexOf: n].
    liveClass := aClass.
    liveIvars := aClass instVarAt: 7
  ]
  "classe vivante de ce nom (DbError si elle n'existe plus ou a changé de format)"
  liveClass [
    | c |
    (liveClass notNil and: [liveIvars == (liveClass instVarAt: 7)]) ifTrue: [^liveClass].
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    (c notNil and: [c isClass]) ifFalse: [^DbError signal: 'db: unknown class ' , className].
    c dbFormat = format ifFalse: [^DbError signal: 'db: format of ' , className , ' changed'].
    self bindTo: c.
    ^c
  ]
  slots [ self liveClass. ^slots ]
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
    "création sans être interrompu : le schéma est partagé par les sessions des processus"
    ^Smalltalk withoutInterrupts: [| i |
      i := self infos detect: [:x | x matches: aClass] ifNone: [nil].
      i isNil ifTrue: [
        i := self add: (DbClassInfo id: nextId className: aClass name fieldNames: (DbClassInfo fieldNamesOf: aClass) format: aClass dbFormat).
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
    (id <= byId size and: [(i := byId at: id) notNil]) ifTrue: [^i].
    ^DbError signal: 'db: unknown class id ' , id printString
  ]
  includesId: id [ ^id <= byId size and: [(byId at: id) notNil] ]
  size [ ^count ]
  infos [ ^(byId select: [:i | i notNil]) asArray ]
  pending [ ^pending asArray ]
  clearPending [ pending := OrderedCollection new ]
  asData [ ^self infos collect: [:i | i asData] ]
]

"encodeur et décodeur d'enregistrements ; un codec sert à une base (son schéma)"
Object subclass: DbCodec [
  | schema buf n data pos limit refs resolve lastClass lastInfo |
  DbCodec class >> on: aSchema [ ^self new setSchema: aSchema ]
  setSchema: aSchema [ schema := aSchema. buf := String new: 256 ]
  schema [ ^schema ]

  "--- encodage"
  "octets de l'état de anObject ; refBlock donne l'oid de chaque objet référencé"
  encode: anObject refs: refBlock [
    | info cls k f sl |
    refs := refBlock.
    n := 0.
    cls := anObject class.
    "une entrée de cache : la dernière classe encodée (sa forme vérifiée par identité)"
    (cls == lastClass and: [lastInfo matches: cls])
      ifTrue: [info := lastInfo]
      ifFalse: [info := schema infoFor: cls. lastClass := cls. lastInfo := info].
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
    | info obj k |
    self start: aString resolve: resolveBlock.
    info := schema infoAt: self varint.
    k := self varint.
    obj := k = 0 ifTrue: [info liveClass basicNew] ifFalse: [info liveClass basicNew: k].
    self fill: obj info: info size: k.
    ^obj
  ]
  "remet l'état de anObject à celui des octets, sur place ; faux (rien n'est changé) si la classe ou
   la taille indexée diffère : l'appelant crée alors un nouvel objet (decode:resolve:) et le substitue"
  refresh: anObject from: aString resolve: resolveBlock [
    | info k |
    self start: aString resolve: resolveBlock.
    info := schema infoAt: self varint.
    k := self varint.
    (anObject class == info liveClass and: [anObject basicSize = k]) ifFalse: [resolve := nil. ^false].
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
    ^k = 0 ifTrue: [info liveClass basicNew] ifFalse: [info liveClass basicNew: k]
  ]
  "remplit un objet créé par instantiate: avec les mêmes octets"
  fill: anObject from: aString resolve: resolveBlock [
    | info k |
    self start: aString resolve: resolveBlock.
    info := schema infoAt: self varint.
    k := self varint.
    ^self fill: anObject info: info size: k
  ]
  "n° de forme d'un enregistrement"
  classIdOf: aString [ self start: aString resolve: nil. ^self varint ]
  "oids référencés par un enregistrement, dans l'ordre (doublons compris)"
  refsIn: aString [
    | info k r |
    r := OrderedCollection new.
    self start: aString resolve: [:oid | r add: oid. nil].
    info := schema infoAt: self varint.
    k := self varint.
    info fieldNames size timesRepeat: [self value].
    info format = 0 ifTrue: [k timesRepeat: [self value]].
    resolve := nil.
    ^r asArray
  ]
  start: aString resolve: aBlock [ data := aString. pos := 1. limit := aString size. resolve := aBlock ]
  fill: obj info: info size: k [
    | sl f v |
    sl := info slots.
    1 to: sl size do: [:i |
      v := self value.
      f := sl at: i.
      f = 0 ifFalse: [obj instVarAt: f put: v]].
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
       (shift > 56 or: [b > (SmallInteger maxVal bitShift: -56)]) ifTrue: [^self fail: 'integer too long']].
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
    t = 5 ifTrue: [^Character value: self varint].
    t = 6 ifTrue: [^self bytes asSymbol].
    t = 10 ifTrue: [^Dictionary emptyMarker].
    (t = 8 or: [t = 9]) ifTrue: [
      c := Smalltalk at: self bytes asSymbol ifAbsent: [nil].
      (c notNil and: [c isClass]) ifFalse: [^self fail: 'unknown class'].
      ^t = 8 ifTrue: [c] ifFalse: [c class]].
    ^self fail: 'unknown value type ' , t printString
  ]
]
