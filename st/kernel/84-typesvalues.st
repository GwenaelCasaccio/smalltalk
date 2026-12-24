"Les types comme valeurs (épique #236, étape 0, #237) : un protocole d'exécution des types, hors
 du vérificateur. Le même langage de types (docs/types.md), sans dialecte à part.

   ('Array<Integer | nil>' asType) includes: #(1 nil 3)        → true
   ('{ size -> Integer }' asType) includes: 'abc'               → true (structurel)
   ('[:Integer | any]' asType) includes: [:x :y | x]            → false (deux arguments)
   'SmallInteger' asType <= 'Integer | nil' asType              → true (assignabilité du vérificateur)
   ('Dictionary<Symbol, Integer>' asType) typeArguments          → (Symbol Integer)

 Appartenance (includes:) : unions, nil strict (String exclut nil), génériques des collections en
 profondeur (Collection<T> : chaque élément ; Dictionary<K, V> : clés et valeurs ; Association<K, V> :
 clé et valeur ; une autre classe générique : la classe seule), tuples (Array de cette taille,
 élément par élément), blocs (BlockClosure du même nombre d'arguments), côté classe (Integer class :
 Integer ou une sous-classe), protocoles anonymes ou nommés (chaque sélecteur compris par la classe
 de la valeur ; les types des signatures ne sont pas regardés à l'exécution). La profondeur suit
 celle du type (finie) : une valeur qui se contient elle-même ne fait pas boucler. Un nom inconnu
 (faute de frappe, paramètre de type libre) est une erreur (TypeNameError), pas une acceptation ;
 self et instance demandent la classe du receveur (includes:self:). Un mandataire (Proxy, DbStub)
 est accepté sans message : il tient la place d'un objet ailleurs (même règle qu'aux frontières,
 84-typesboundary.st).

 Résolution : les noms se résolvent dans un environnement de types (TypeEnvironment standard par
 défaut : les globales du domaine qui exécute, protocoles déclarés) ; aType resolved (ou resolvedIn:)
 rend un ResolvedType qui garde ses classes et la réponse des protocoles par classe, pour tester
 beaucoup de valeurs (une photographie : un code changé ensuite n'y est pas vu).

 Un type ne change plus une fois construit (aucun accesseur d'écriture après la construction) :
 il se partage entre processus et vats ; entre VM, il passe par son écriture canonique (typeString,
 relue par asType)."

"un nom de type qui ne désigne ni une classe ni un protocole dans l'environnement"
Error subclass: TypeNameError [
  | typeName |
  typeName [ ^typeName ]
  typeName: aString [ typeName := aString ]
]

TyType extend [
  "--- appartenance et sous-typage"
  "la valeur v appartient-elle au type ? (classes du domaine qui exécute ; protocoles nommés de
   l'environnement standard)"
  includes: v [ ^self resolved includes: v ]
  "idem, self et instance désignant aClass (la classe du receveur)"
  includes: v self: aClass [ ^(self resolved selfClass: aClass) includes: v ]
  "sous-typage : toute valeur de self est acceptée où aType est attendu (l'assignabilité du
   vérificateur : any est compatible dans les deux sens, unknown est le plus large)"
  <= aType [ ^TypeEnvironment standard isAssignable: self to: (TyType coerce: aType) ]
  >= aType [ ^(TyType coerce: aType) <= self ]
  "le même type résolu, qui garde ses classes"
  resolved [ ^ResolvedType type: self env: nil ]
  resolvedIn: aTypeEnvironment [ ^ResolvedType type: self env: aTypeEnvironment ]

  "--- navigation (vide quand la forme ne s'applique pas)"
  "arguments d'un générique : Dictionary<K, V> → (K V)"
  typeArguments [ ^#() ]
  "nom de la classe ou du protocole d'un type nommé (nil sinon)"
  baseName [ ^nil ]
  "types des éléments d'un tuple"
  elementTypes [ ^#() ]
  "types des arguments et du résultat d'un bloc"
  argumentTypes [ ^#() ]
  resultType [ ^nil ]
  "signatures d'un protocole anonyme (TySig)"
  signatures [ ^#() ]
  "(instanceType : seulement sur un côté classe, TyMeta ; Integer class → Integer)"
  "types qui le composent, un niveau"
  components [ ^#() ]
  "noms de classes ou de protocoles cités, à toute profondeur, sans doublon"
  referencedNames [
    | r |
    r := OrderedCollection new.
    self addReferencedNamesTo: r.
    ^r asArray
  ]
  addReferencedNamesTo: aCollection [ self components do: [:t | t addReferencedNamesTo: aCollection] ]
]

TyType class extend [
  "un type donné en texte ou déjà lu"
  coerce: x [ ^(x isKindOf: TyType) ifTrue: [x] ifFalse: [TypeParser parse: x asString] ]
]

TyRef extend [
  typeArguments [ ^args ]
  baseName [ ^name ]
  components [ ^args ]
  addReferencedNamesTo: aCollection [
    (aCollection includes: name) ifFalse: [aCollection add: name].
    super addReferencedNamesTo: aCollection
  ]
]

TyTuple extend [
  elementTypes [ ^elements ]
  components [ ^elements ]
]

TyUnion extend [
  components [ ^members ]
]

TyBlock extend [
  argumentTypes [ ^args ]
  resultType [ ^result ]
  components [ ^args , {result} ]
]

TyMeta extend [
  baseName [ ^instanceType isRef ifTrue: [instanceType name] ifFalse: [nil] ]
  components [ ^{instanceType} ]
]

TyProtocol extend [
  signatures [ ^sigs ]
  components [
    | r |
    r := OrderedCollection new.
    sigs do: [:s | r addAll: s args; add: s result].
    ^r asArray
  ]
]

"un type résolu dans un environnement : classes des noms trouvées une fois, réponse des protocoles
 gardée par classe (une photographie du système). includes: ne modifie rien d'autre que ces caches"
Object subclass: ResolvedType [
  | type env selfClass classes protocols understood byRef probe live |
  ResolvedType class >> type: aType env: aTypeEnvironment [ ^self new setType: aType env: aTypeEnvironment ]
  setType: aType env: aTypeEnvironment [
    type := aType.
    env := aTypeEnvironment.
    classes := Dictionary new.
    protocols := Dictionary new.
    understood := IdentityDictionary new.
    byRef := IdentityDictionary new.
    "lit la classe d'une valeur sans lui envoyer de message (primClassOf:)"
    probe := LiveObjectMirror on: nil
  ]
  type [ ^type ]
  "environnement des noms qui ne sont pas des classes du domaine (protocoles nommés) : celui donné,
   sinon l'environnement standard, construit seulement s'il en faut un (il coûte environ une seconde
   la première fois)"
  environment [ ^env ifNil: [env := TypeEnvironment standard] ]
  "classe désignée par self et instance (nil : refusés)"
  selfClass [ ^selfClass ]
  selfClass: aClass [ selfClass := aClass ]
  "classes des noms cités par le type (nom → classe ; un protocole nommé n'y est pas)"
  classes [
    type referencedNames do: [:n | self classNamed: n].
    ^classes copy
  ]
  printOn: aStream [ aStream nextPutAll: 'ResolvedType('; print: type; nextPut: $) ]

  includes: v [ ^self value: v in: type ]
  "classe de v, lue sans lui envoyer de message"
  classOf: v [ ^probe primClassOf: v ]

  "--- résolution"
  classNamed: aString [
    ^classes at: aString ifAbsent: [| c |
      c := (env ifNil: [live ifNil: [live := TypeEnvironment live]]) liveClassNamed: aString.
      (c notNil and: [c isKindOf: Behavior]) ifFalse: [
        (self environment isProtocolName: aString) ifTrue: [^nil].
        ^self unknownName: aString].
      classes at: aString put: c]
  ]
  "résout tout de suite chaque nom du type (classes, protocoles nommés et leurs signatures) : une
   facette créée par l'hôte puis confiée à un vat léger (dont Smalltalk ne voit pas les classes du
   noyau) vérifie là-bas sans rien chercher"
  resolveAll [ self resolveAll: type seen: IdentitySet new ]
  resolveAll: t seen: seen [
    (seen includes: t) ifTrue: [^self].
    seen add: t.
    (t isRef and: [t isTuple not and: [(self classOfRef: t) isNil]]) ifTrue: [
      (self protocolNamed: t) sigs do: [:sg | sg args , {sg result} do: [:a | self resolveAll: a seen: seen]]].
    t components do: [:c | self resolveAll: c seen: seen]
  ]
  unknownName: aString [ ^(TypeNameError new) typeName: aString; signal: 'nom de type inconnu : ' , aString ]
  protocolNamed: aRef [ ^protocols at: aRef printString ifAbsentPut: [self environment expandProtocol: aRef] ]
  "v (de classe c) fournit-il le protocole p ? (un TypedRecord par ses champs, étape 1)"
  value: v class: c protocol: p [
    c == TypedRecord ifTrue: [^self record: v understands: p].
    ^self class: c understands: p
  ]
  "la classe c comprend-elle tous les sélecteurs du protocole p ?"
  class: c understands: p [
    | perClass |
    perClass := understood at: c ifAbsentPut: [Dictionary new].
    ^perClass at: p printString ifAbsentPut: [p sigs allSatisfy: [:s | c canUnderstand: s selector]]
  ]

  "--- appartenance"
  value: v in: t [
    | c |
    "type raffiné (étape 6) : la base, puis le prédicat"
    t isRefined ifTrue: [^(self value: v in: t base) and: [t accepts: v]].
    t isUnion ifTrue: [^t members anySatisfy: [:m | self value: v in: m]].
    (t isAny or: [t isUnknown]) ifTrue: [^true].
    t isNever ifTrue: [^false].
    t isNilType ifTrue: [^v == nil].
    c := probe primClassOf: v.
    "un mandataire tient la place d'un objet ailleurs : accepté sans lui envoyer de message"
    (c == Proxy or: [v dbIsStub]) ifTrue: [^true].
    t isRef ifTrue: [t isTuple ifFalse: [^self ref: v class: c in: t]].
    (t isSelfType or: [t isInstanceType]) ifTrue: [
      selfClass isNil ifTrue: [^self unknownName: t printString].
      ^c == selfClass or: [c inheritsFrom: selfClass]].
    t isBlockType ifTrue: [^(c == BlockClosure or: [c inheritsFrom: BlockClosure]) and: [v numArgs = t argumentTypes size]].
    t isProtocol ifTrue: [^self value: v class: c protocol: t].
    t isMeta ifTrue: [^self classValue: v in: t].
    t isTuple ifTrue: [^self tuple: v class: c in: t].
    ^false
  ]
  "côté classe : v est la classe nommée ou une de ses sous-classes"
  classValue: v in: t [
    | c |
    ((v isKindOf: Behavior) and: [v isMeta not]) ifFalse: [^false].
    t instanceType isRef ifFalse: [^true].
    c := self classNamed: t instanceType name.
    c isNil ifTrue: [^self class: v class understands: (self protocolNamed: t instanceType)].
    ^v == c or: [v inheritsFrom: c]
  ]
  tuple: v class: c in: t [
    | els |
    els := t elementTypes.
    (c == Array and: [v size = els size]) ifFalse: [^false].
    1 to: els size do: [:i | (self value: (v at: i) in: (els at: i)) ifFalse: [^false]].
    ^true
  ]
  "classe nommée par un TyRef (gardée par nœud du type : pas de chaîne à hacher par valeur), nil
   pour un protocole nommé"
  classOfRef: t [ ^byRef at: t ifAbsent: [byRef at: t put: (self classNamed: t name)] ]
  ref: v class: c in: t [
    | k as |
    k := self classOfRef: t.
    "protocole nommé : structurel"
    k isNil ifTrue: [^self value: v class: c protocol: (self protocolNamed: t)].
    "nil strict : nil n'est que dans nil et UndefinedObject (comme pour le vérificateur)"
    (c == k or: [c ~~ UndefinedObject and: [c inheritsFrom: k]]) ifFalse: [^false].
    as := t typeArguments.
    as isEmpty ifTrue: [^true].
    (as size = 2 and: [v isKindOf: Dictionary]) ifTrue: [
      v keysAndValuesDo: [:k :e | ((self value: k in: as first) and: [self value: e in: as last]) ifFalse: [^false]].
      ^true].
    (as size = 2 and: [v isKindOf: Association]) ifTrue: [^(self value: v key in: as first) and: [self value: v value in: as last]].
    (as size = 1 and: [v isKindOf: Collection]) ifTrue: [
      v do: [:e | (self value: e in: as first) ifFalse: [^false]].
      ^true].
    "autre classe générique (Promise<T>…) : son contenu n'est pas suivi"
    ^true
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior BlockClosure Collection Dictionary Error IdentityDictionary IdentitySet LiveObjectMirror UndefinedObject
  Object OrderedCollection Proxy TyBlock TyMeta TyProtocol TyRef TyTuple TyType TyUnion TypeEnvironment TypeParser TypedRecord"
