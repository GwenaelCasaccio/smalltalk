"Base objet serveur, étape 5 (#289) : index et requêtes.

 DbIndexedSet : collection d'objets de la base, avec un index d'identité (members : oid -> élément,
 B-arbre) et des index de chemins (DbPathIndex : index: #(address city), égalité et ordre). Les
 index sont des B-arbres de la base (89-dbtree.st), donc lus à la version de l'instantané de la
 session comme tout objet (MVCC) et rendus par morceaux. Ils sont tenus à jour au commit
 (DbSession>>maintainIndexes:assigned:, avant le contrôle des conflits) : ajouts et retraits notés
 dans la transaction, éléments modifiés, et objets traversés par un chemin (dépendances : l'adresse
 d'une personne changée réindexe la personne) ; un index garde pour chaque élément sa clé et les
 objets traversés. Toutes les collections indexées d'une base sont inscrites dans la racine (clé
 DbSession indexRegistryKey, cachée de keys) : un commit qui modifie un élément d'une collection
 que la session n'a pas chargée la met à jour quand même.

 Requêtes : select:, detect:ifNone:, count:, explain:. Le bloc est d'abord évalué une fois sur un
 témoin (DbQueryPath) qui note les chemins et les comparaisons : [:p | p address city = 'Paris'],
 [:p | (p age >= 30) & (p age < 40)], between:and:, = nil, ~= nil (isNil and notNil are compiled
 inline since #659: an identity test that the witness never sees, so such a block scans the whole
 collection; write = nil). Une conjonction (&) dont un terme
 porte sur un chemin indexé est servie par l'index (égalité d'abord, puis intervalle) ; sinon, ou si
 le bloc fait autre chose (and: en ligne, ifTrue:, calcul sur le témoin), parcours de toute la
 collection. Le bloc réel filtre toujours les éléments trouvés (bornes strictes, autres termes) ;
 les éléments ajoutés, retirés ou modifiés dans la transaction en cours sont pris en compte. Le
 bloc d'une requête ne doit pas avoir d'effet (il est évalué sur le témoin). explain: rend le plan.

 Types : DbIndexedSet of: UneClasse vérifie un chemin à la création de l'index (chaque sélecteur
 compris, type déclaré de la variable d'instance de même nom, <ivar:type:> de classTypes) et fixe
 le genre des clés (nombre, chaîne, symbole) ; sans type connu, le genre vient de la première clé.
 db rebuildIndexes reconstruit tous les index ; upgrade les reconstruit, ObjectDB verify: les
 contrôle."
DbError subclass: DbQueryUnsupported [ ]

Behavior extend [
  "collection indexée (DbIndexedSet) : remplie et inscrite au commit"
  dbIndexed [ ^false ]
]

"--- analyse d'un bloc de requête"
"témoin d'un élément : un message unaire allonge le chemin, une comparaison donne un terme"
Object subclass: DbQueryPath [
  | dbQueryAnalysis dbQueryPath |
  DbQueryPath class >> in: anAnalysis path: anArray [ ^self basicNew dbQuerySet: anAnalysis path: anArray ]
  dbQuerySet: anAnalysis path: anArray [ dbQueryAnalysis := anAnalysis. dbQueryPath := anArray ]
  dbQueryPath [ ^dbQueryPath ]
  doesNotUnderstand: aMessage [
    aMessage arguments isEmpty ifFalse: [^DbQueryUnsupported new signal: 'db: query message ' , aMessage selector printString].
    ^dbQueryAnalysis pathFor: dbQueryPath , {aMessage selector}
  ]
  = x [ ^dbQueryAnalysis term: dbQueryPath op: #= value: x value: nil ]
  < x [ ^dbQueryAnalysis term: dbQueryPath op: #< value: x value: nil ]
  <= x [ ^dbQueryAnalysis term: dbQueryPath op: #<= value: x value: nil ]
  > x [ ^dbQueryAnalysis term: dbQueryPath op: #> value: x value: nil ]
  >= x [ ^dbQueryAnalysis term: dbQueryPath op: #>= value: x value: nil ]
  ~= x [ ^dbQueryAnalysis term: dbQueryPath op: #~= value: x value: nil ]
  between: a and: b [ ^dbQueryAnalysis term: dbQueryPath op: #between value: a value: b ]
  "reached only by perform: (an inline isNil compares with nil)"
  isNil [ ^dbQueryAnalysis term: dbQueryPath op: #= value: nil value: nil ]
  notNil [ ^dbQueryAnalysis term: dbQueryPath op: #~= value: nil value: nil ]
  mustBeBoolean [ ^DbQueryUnsupported new signal: 'db: query path used as a boolean' ]
]
Eval [ DbQueryPath instVarAt: 1 put: nil ]

"comparaison d'un chemin (op : #= #~= #< #<= #> #>= #between) ; & : conjonction"
Object subclass: DbQueryTerm [
  | analysis terms |
  DbQueryTerm class >> in: anAnalysis terms: anArray [ ^self new setAnalysis: anAnalysis terms: anArray ]
  setAnalysis: anAnalysis terms: anArray [ analysis := anAnalysis. terms := anArray ]
  terms [ ^terms ]
  & aTerm [
    (analysis isTerm: aTerm) ifFalse: [^DbQueryUnsupported new signal: 'db: query condition & something else'].
    ^analysis register: (DbQueryTerm in: analysis terms: terms , aTerm terms)
  ]
  and: aBlock [ ^self & aBlock value ]
  | x [ ^DbQueryUnsupported new signal: 'db: query disjunction' ]
  or: aBlock [ ^DbQueryUnsupported new signal: 'db: query disjunction' ]
  not [ ^DbQueryUnsupported new signal: 'db: query negation' ]
  mustBeBoolean [ ^DbQueryUnsupported new signal: 'db: query condition used as a boolean' ]
]

"une analyse : les témoins et les termes qu'elle a créés (reconnus par identité : on n'envoie
 aucun message à une valeur rendue par le bloc)"
Object subclass: DbQueryAnalysis [
  | made |
  DbQueryAnalysis class >> new [ ^self basicNew setMade ]
  "conjonction du bloc : tableau de {chemin. op. valeur. valeur2}, ou nil s'il fait autre chose"
  DbQueryAnalysis class >> termsOf: aBlock [
    | a r |
    a := self new.
    r := [aBlock value: (a pathFor: #())] on: Error do: [:e | e return: a].
    ^(a isTerm: r) ifTrue: [r terms] ifFalse: [nil]
  ]
  setMade [ made := OrderedCollection new ]
  register: x [ made add: x. ^x ]
  pathFor: anArray [ ^self register: (DbQueryPath in: self path: anArray) ]
  isMade: x [ ^made anySatisfy: [:y | y == x] ]
  isTerm: x [ ^(made anySatisfy: [:y | y == x]) and: [(made detect: [:y | y == x]) dbIsQueryTermOf: self] ]
  term: aPath op: op value: v value: w [
    ((self isMade: v) or: [self isMade: w]) ifTrue: [^DbQueryUnsupported new signal: 'db: query compares two paths'].
    ^self register: (DbQueryTerm in: self terms: {{aPath. op. v. w}})
  ]
]
"(envoyé seulement à un objet créé par l'analyse : jamais au témoin)"
DbQueryTerm extend [ dbIsQueryTermOf: anAnalysis [ ^true ] ]
Object extend [ dbIsQueryTermOf: anAnalysis [ ^false ] ]
DbQueryPath extend [ dbIsQueryTermOf: anAnalysis [ ^false ] ]

"--- index d'un chemin"
Object subclass: DbPathIndex [
  | path kind tree nils keyOf viaOf deps |
  DbPathIndex class >> path: anArray [ ^self new setPath: anArray ]
  "genre d'une clé : #number, #string, #symbol (nil : clé nil) ; autre : DbError"
  DbPathIndex class >> kindOf: k [
    k isNil ifTrue: [^nil].
    k isNumber ifTrue: [^#number].
    k isSymbol ifTrue: [^#symbol].
    k isString ifTrue: [^#string].
    ^DbError signal: 'db: an index key is a number, a string or a symbol, not ' , k class name
  ]
  "objet rangé par référence dans la base (pas une valeur immédiate du codec)"
  DbPathIndex class >> isRef: o [
    ^(o isNil or: [o == true or: [o == false or: [o isNumber or: [o isSymbol or: [o isCharacter or: [o isKindOf: Behavior]]]]]]) not
  ]
  "genre des clés tiré des types déclarés (nil : inconnu) ; un sélecteur incompris : DbError"
  DbPathIndex class >> checkPath: aPath from: aClass [
    | cls t |
    cls := aClass.
    aPath do: [:sel |
      cls isNil ifFalse: [
        (cls canUnderstand: sel) ifFalse: [^DbError signal: 'db: ' , cls name , ' does not understand ' , sel printString , ' (index path)'].
        t := self declaredType: sel in: cls.
        cls := t isNil ifTrue: [nil] ifFalse: [self classNamed: t]]].
    cls isNil ifTrue: [^nil].
    (cls == Number or: [cls inheritsFrom: Number]) ifTrue: [^#number].
    (cls == Symbol or: [cls inheritsFrom: Symbol]) ifTrue: [^#symbol].
    (cls == String or: [cls inheritsFrom: String]) ifTrue: [^#string].
    ^DbError signal: 'db: index keys of type ' , cls name , ' are not ordered'
  ]
  "type déclaré de la variable d'instance nommée comme le sélecteur (texte), ou nil"
  DbPathIndex class >> declaredType: sel in: aClass [
    | d k |
    (aClass allInstVarNames anySatisfy: [:n | n asString = sel asString]) ifFalse: [^nil].
    d := Dictionary new.
    k := aClass.
    [k notNil] whileTrue: [[DataRegistry ivarTypesIn: k into: d] on: Error do: [:e | nil]. k := k superclass].
    ^d at: sel asString ifAbsent: [nil]
  ]
  "mots d'un texte, séparés par des blancs ou le caractère extra"
  DbPathIndex class >> words: aString extra: aCharacter [
    | s |
    s := aString copy.
    1 to: s size do: [:i | (s at: i) = aCharacter ifTrue: [s at: i put: $ ]].
    ^s substrings
  ]
  "classe d'un type simple ('Address', 'String | nil'), ou nil"
  DbPathIndex class >> classNamed: aType [
    | parts c |
    parts := (DbPathIndex words: aType extra: $|) reject: [:x | x = 'nil'].
    parts size = 1 ifFalse: [^nil].
    c := Smalltalk at: parts first asSymbol ifAbsent: [nil].
    ^(c isKindOf: Behavior) ifTrue: [c] ifFalse: [nil]
  ]
  setPath: anArray [
    path := anArray.
    tree := PersistentDictionary new.
    nils := PersistentSet new.
    keyOf := PersistentDictionary new.
    viaOf := PersistentDictionary new.
    deps := PersistentDictionary new
  ]
  path [ ^path ]
  kind [ ^kind ]
  kind: aSymbol [ kind := aSymbol ]
  size [ ^keyOf size ]
  "valeur du chemin pour e et objets traversés (ceux auxquels on envoie les sélecteurs suivants)"
  walk: e [
    | o via |
    o := e.
    via := OrderedCollection new.
    path doWithIndex: [:sel :i |
      o isNil ifFalse: [
        (i > 1 and: [DbPathIndex isRef: o]) ifTrue: [via add: o].
        o := o perform: sel]].
    ^{o. via}
  ]
  checkKind: k [
    | kk |
    kk := DbPathIndex kindOf: k.
    kk isNil ifTrue: [^self].
    kind isNil ifTrue: [^kind := kk].
    kind == kk ifFalse: [^DbError signal: 'db: index ' , path printString , ' holds ' , kind , ' keys, not ' , k printString]
  ]
  "--- tenue (au commit, oids déjà attribués)"
  put: oid key: k via: via [
    self checkKind: k.
    k isNil
      ifTrue: [nils add: oid]
      ifFalse: [| b | b := tree at: k ifAbsent: [#()]. (b includes: oid) ifFalse: [tree at: k put: b , {oid}]].
    keyOf at: oid put: {k}.
    via isEmpty ifFalse: [
      viaOf at: oid put: via.
      via do: [:v | | d | d := deps at: v ifAbsent: [#()]. (d includes: oid) ifFalse: [deps at: v put: d , {oid}]]]
  ]
  delete: oid [
    | old k via |
    old := keyOf at: oid ifAbsent: [^self].
    k := old first.
    k isNil
      ifTrue: [nils remove: oid ifAbsent: [nil]]
      ifFalse: [| b |
        b := (tree at: k ifAbsent: [#()]) reject: [:x | x = oid].
        b isEmpty ifTrue: [tree removeKey: k ifAbsent: [nil]] ifFalse: [tree at: k put: b]].
    keyOf removeKey: oid.
    via := viaOf at: oid ifAbsent: [#()].
    via do: [:v | | d |
      d := (deps at: v ifAbsent: [#()]) reject: [:x | x = oid].
      d isEmpty ifTrue: [deps removeKey: v ifAbsent: [nil]] ifFalse: [deps at: v put: d]].
    viaOf removeKey: oid ifAbsent: [nil]
  ]
  "e (élément d'oid oid) indexé selon son état actuel ; oidBlock : oid d'un objet traversé"
  index: oid element: e oids: oidBlock [
    | r k via old oldVia |
    r := self walk: e.
    k := r at: 1.
    via := ((r at: 2) collect: [:o | oidBlock value: o]) asArray.
    old := keyOf at: oid ifAbsent: [nil].
    oldVia := viaOf at: oid ifAbsent: [#()].
    (old notNil and: [(old first = k and: [(DbPathIndex kindOf: old first) == (DbPathIndex kindOf: k)]) and: [oldVia = via]])
      ifTrue: [^self].
    self delete: oid.
    self put: oid key: k via: via
  ]
  dependentsOf: oid [ ^deps at: oid ifAbsent: [#()] ]
  "--- lecture"
  "oids dont la clé peut satisfaire le terme (le bloc refiltre) ; aBlock value: oid"
  oidsFor: aTerm do: aBlock [
    | op v w |
    op := aTerm at: 2. v := aTerm at: 3. w := aTerm at: 4.
    op == #= ifTrue: [
      v isNil ifTrue: [^nils do: aBlock].
      (kind notNil and: [(DbPathIndex kindOf: v) ~~ kind]) ifTrue: [^self].
      ^(tree at: v ifAbsent: [#()]) do: aBlock].
    (v isNil or: [kind notNil and: [(DbPathIndex kindOf: v) ~~ kind]]) ifTrue: [^self].
    (op == #< or: [op == #<=]) ifTrue: [^tree openFrom: nil to: v keysAndValuesDo: [:k :b | b do: aBlock]].
    (op == #> or: [op == #>=]) ifTrue: [^tree openFrom: v to: nil keysAndValuesDo: [:k :b | b do: aBlock]].
    op == #between ifTrue: [
      (w isNil or: [(DbPathIndex kindOf: w) ~~ (DbPathIndex kindOf: v)]) ifTrue: [^self].
      ^tree openFrom: v to: w keysAndValuesDo: [:k :b | b do: aBlock]].
    ^DbError signal: 'db: no index lookup for ' , op printString
  ]
  "un terme que l'index sert (rang : 1 égalité, 2 intervalle fermé, 3 demi-intervalle), ou nil"
  rankOf: aTerm [
    (aTerm at: 1) = path ifFalse: [^nil].
    (aTerm at: 2) == #= ifTrue: [^1].
    (aTerm at: 2) == #between ifTrue: [^2].
    (#(#< #<= #> #>=) includes: (aTerm at: 2)) ifTrue: [^3].
    ^nil
  ]
  "écarts entre l'index et les éléments (vérification) : textes"
  problemsWith: members [
    | r n |
    r := OrderedCollection new.
    n := 0.
    members keysAndValuesDo: [:oid :e | | k old |
      n := n + 1.
      k := (self walk: e) at: 1.
      old := keyOf at: oid ifAbsent: [nil].
      old isNil
        ifTrue: [r add: path printString , ' : oid ' , oid printString , ' absent']
        ifFalse: [
          old first = k ifFalse: [r add: path printString , ' : oid ' , oid printString , ' rangé sous ' , old first printString , ' au lieu de ' , k printString].
          ((k isNil ifTrue: [nils includes: oid] ifFalse: [(tree at: k ifAbsent: [#()]) includes: oid])) ifFalse: [
            r add: path printString , ' : oid ' , oid printString , ' manque sous sa clé']]].
    keyOf size = n ifFalse: [r add: path printString , ' : ' , keyOf size printString , ' clé(s) pour ' , n printString , ' élément(s)'].
    ^r
  ]
  printOn: aStream [ aStream nextPutAll: 'a DbPathIndex'; print: path ]
]

"--- collection indexée"
Object subclass: DbIndexedSet [
  | members indexes elementClass pending owner |
  DbIndexedSet class >> dbTransientFieldNames [ ^#(#pending #owner) ]
  DbIndexedSet class >> dbIndexed [ ^true ]
  DbIndexedSet class >> new [ ^self basicNew init ]
  DbIndexedSet class >> of: aClass [ ^self new elementClass: aClass ]
  DbIndexedSet class >> pathFrom: aPath [
    | p |
    p := aPath isSymbol
      ifTrue: [{aPath}]
      ifFalse: [aPath isString
        ifTrue: [((DbPathIndex words: aPath extra: $.) collect: [:x | x asSymbol]) asArray]
        ifFalse: [aPath asArray]].
    (p notEmpty and: [p allSatisfy: [:s | s isSymbol and: [s numArgs = 0]]]) ifFalse: [^DbError signal: 'db: an index path is unary selectors'].
    ^p asArray
  ]
  init [ members := PersistentDictionary new. indexes := #() ]
  elementClass [ ^elementClass ]
  elementClass: aClass [ elementClass := aClass ]
  indexes [ ^indexes ]
  indexPaths [ ^indexes collect: [:ix | ix path] ]
  members [ ^members ]

  "--- index"
  index: aPath [
    | p ix |
    p := DbIndexedSet pathFrom: aPath.
    ix := indexes detect: [:x | x path = p] ifNone: [nil].
    ix isNil ifFalse: [^ix].
    ix := DbPathIndex path: p.
    elementClass isNil ifFalse: [ix kind: (DbPathIndex checkPath: p from: elementClass)].
    indexes := indexes , {ix}.
    self note: {#build. ix}.
    ^ix
  ]
  removeIndex: aPath [
    | p |
    p := DbIndexedSet pathFrom: aPath.
    indexes := indexes reject: [:x | x path = p].
    ^aPath
  ]
  "index vidés et reconstruits depuis les éléments (au commit)"
  rebuildIndexes [
    indexes := indexes collect: [:ix | (DbPathIndex path: ix path) kind: ix kind; yourself].
    indexes do: [:ix | self note: {#build. ix}]
  ]
  "écarts entre les index et les éléments (textes)"
  verifyIndexes [
    | r |
    r := OrderedCollection new.
    indexes do: [:ix | r addAll: (ix problemsWith: members)].
    ^r
  ]

  "--- éléments (au commit ; la transaction en cours les voit déjà)"
  add: x [
    x isNil ifTrue: [^DbError signal: 'db: nil in an indexed collection'].
    self note: {#add. x}.
    ^x
  ]
  addAll: aCollection [ aCollection do: [:x | self add: x]. ^aCollection ]
  remove: x [ ^self remove: x ifAbsent: [DbError signal: 'db: not in the collection'] ]
  remove: x ifAbsent: aBlock [
    (self includes: x) ifFalse: [^aBlock value].
    self note: {#remove. x}.
    ^x
  ]
  note: op [
    (pending ifNil: [pending := OrderedCollection new]) add: op.
    self attach
  ]
  "session qui tiendra les index au commit : celle qui possède la collection, sinon celle du
   processus en transaction"
  attach [
    | s |
    s := self session.
    s isNil ifTrue: [
      ObjectDB openDatabases do: [:db | | x |
        x := db existingSession.
        (s isNil and: [x notNil and: [x inTransaction]]) ifTrue: [s := x]]].
    s isNil ifFalse: [owner := s. s noteIndexed: self]
  ]
  session [
    | s |
    (owner notNil and: [owner owns: self]) ifTrue: [^owner].
    ObjectDB openDatabases do: [:db | s := db sessionOwning: self. s isNil ifFalse: [^owner := s]].
    ^owner
  ]
  isCommittedMember: e [
    | s oid |
    s := self session.
    s isNil ifTrue: [^false].
    oid := s oidOf: e.
    ^oid notNil and: [members includesKey: oid]
  ]
  "effet net des opérations en attente : {ajoutés. retirés} (IdentitySet)"
  netPending [
    | add rem |
    add := IdentitySet new.
    rem := IdentitySet new.
    pending isNil ifTrue: [^{add. rem}].
    pending do: [:op | | e |
      e := op at: 2.
      (op at: 1) == #add ifTrue: [
        rem remove: e ifAbsent: [nil].
        (self isCommittedMember: e) ifFalse: [add add: e]].
      (op at: 1) == #remove ifTrue: [
        add remove: e ifAbsent: [nil].
        (self isCommittedMember: e) ifTrue: [rem add: e]]].
    ^{add. rem}
  ]
  size [ | n | n := self netPending. ^members size + (n at: 1) size - (n at: 2) size ]
  isEmpty [ ^self size = 0 ]
  notEmpty [ ^self size > 0 ]
  includes: x [
    | n |
    n := self netPending.
    ((n at: 1) includes: x) ifTrue: [^true].
    ((n at: 2) includes: x) ifTrue: [^false].
    ^self isCommittedMember: x
  ]
  do: aBlock [
    | n |
    n := self netPending.
    members do: [:e | ((n at: 2) includes: e) ifFalse: [aBlock value: e]].
    (n at: 1) do: aBlock
  ]
  asArray [ | r | r := OrderedCollection new. self do: [:e | r add: e]. ^r asArray ]

  "--- requêtes"
  "{index. terme} servi par un index (le meilleur), ou nil : parcours"
  planFor: aBlock [
    | terms best rank |
    terms := DbQueryAnalysis termsOf: aBlock.
    terms isNil ifTrue: [^nil].
    best := nil. rank := 99.
    terms do: [:t |
      indexes do: [:ix | | k |
        k := (self isBuilt: ix) ifTrue: [ix rankOf: t] ifFalse: [nil].
        (k notNil and: [k < rank]) ifTrue: [best := {ix. t}. rank := k]]].
    ^best
  ]
  "un index créé dans la transaction n'est rempli qu'au commit"
  isBuilt: ix [ ^pending isNil or: [(pending anySatisfy: [:op | (op at: 1) == #build and: [(op at: 2) == ix]]) not] ]
  explain: aBlock [
    | p t |
    p := self planFor: aBlock.
    p isNil ifTrue: [^'scan of ' , self size printString , ' element(s)'].
    t := p at: 2.
    ^'index ' , (t at: 1) printString , ' ' , (t at: 2) , ' ' , (t at: 3) printString
      , ((t at: 2) == #between ifTrue: [' and ' , (t at: 4) printString] ifFalse: [''])
  ]
  select: aBlock [
    | p r seen n |
    p := self planFor: aBlock.
    r := OrderedCollection new.
    p isNil ifTrue: [self do: [:e | (aBlock value: e) ifTrue: [r add: e]]. ^r].
    seen := IdentitySet new.
    n := self netPending.
    (p at: 1) oidsFor: (p at: 2) do: [:oid | | e |
      e := members at: oid ifAbsent: [nil].
      (e notNil and: [((n at: 2) includes: e) not and: [(seen includes: e) not]]) ifTrue: [
        seen add: e.
        (aBlock value: e) ifTrue: [r add: e]]].
    "éléments ajoutés ou modifiés dans la transaction : l'index (au dernier commit) ne les range
     peut-être pas sous leur clé actuelle"
    self unsureDo: [:e |
      (((n at: 2) includes: e) not and: [(seen includes: e) not]) ifTrue: [
        seen add: e.
        (aBlock value: e) ifTrue: [r add: e]]].
    ^r
  ]
  detect: aBlock ifNone: noneBlock [ | r | r := self select: aBlock. ^r isEmpty ifTrue: [noneBlock value] ifFalse: [r first] ]
  detect: aBlock [ ^self detect: aBlock ifNone: [DbError signal: 'db: no element found'] ]
  count: aBlock [ ^(self select: aBlock) size ]
  "éléments ajoutés dans la transaction, éléments modifiés, éléments dont un objet traversé l'est"
  unsureDo: aBlock [
    | n s |
    n := self netPending.
    (n at: 1) do: aBlock.
    s := self session.
    (s isNil or: [s inTransaction not]) ifTrue: [^self].
    s candidates do: [:oid |
      (members at: oid ifAbsent: [nil]) ifNotNil: [:e | aBlock value: e].
      indexes do: [:ix | (ix dependentsOf: oid) do: [:x | (members at: x ifAbsent: [nil]) ifNotNil: [:e | aBlock value: e]]]]
  ]

  "--- tenue au commit (DbSession>>maintainIndexes:assigned:)"
  "opérations en attente appliquées, éléments changés réindexés ; oidBlock : oid (attribué si
   besoin) d'un objet"
  dbMaintain: changed oids: oidBlock [
    | ops |
    ops := pending.
    pending := nil.
    ops isNil ifFalse: [
      ops do: [:op | | e oid |
        e := op at: 2.
        (op at: 1) == #add ifTrue: [
          oid := oidBlock value: e.
          (members includesKey: oid) ifFalse: [members at: oid put: e].
          indexes do: [:ix | ix index: oid element: e oids: oidBlock]].
        (op at: 1) == #remove ifTrue: [
          oid := self session isNil ifTrue: [nil] ifFalse: [self session oidOf: e].
          (oid notNil and: [members includesKey: oid]) ifTrue: [
            members removeKey: oid.
            indexes do: [:ix | ix delete: oid]]].
        (op at: 1) == #build ifTrue: [
          (indexes includes: e) ifTrue: [members keysAndValuesDo: [:o :x | e index: o element: x oids: oidBlock]]]]].
    (members isEmpty or: [indexes isEmpty]) ifTrue: [^self].
    changed do: [:oid |
      (members at: oid ifAbsent: [nil]) ifNotNil: [:e | indexes do: [:ix | ix index: oid element: e oids: oidBlock]].
      indexes do: [:ix |
        (ix dependentsOf: oid) do: [:x | (members at: x ifAbsent: [nil]) ifNotNil: [:e | ix index: x element: e oids: oidBlock]]]]
  ]
  hasPending [ ^pending notNil and: [pending notEmpty] ]
  dbClearPending [ pending := nil ]
  printOn: aStream [ aStream nextPutAll: 'a DbIndexedSet('; print: members size; nextPutAll: ' element(s)'.
    indexes do: [:ix | aStream space; print: ix path]. aStream nextPut: $) ]
]

DbSession extend [
  DbSession class >> indexRegistryKey [ ^'db: indexes' ]
  noteIndexed: aSet [ (indexed ifNil: [indexed := IdentitySet new]) add: aSet ]
  "collections indexées inscrites (tableau, vide s'il n'y en a pas)"
  indexRegistry [
    | r |
    r := self root.
    (r isKindOf: Dictionary) ifFalse: [^#()].
    ^r at: DbSession indexRegistryKey ifAbsent: [#()]
  ]
  register: aSet [
    | reg |
    reg := self indexRegistry.
    (reg anySatisfy: [:c | c == aSet]) ifTrue: [^self].
    self rootDictionary at: DbSession indexRegistryKey put: reg , {aSet}
  ]
  "(commitLocked) collections notées dans la transaction et collections inscrites : opérations
   appliquées, éléments changés réindexés ; nœuds touchés ajoutés au travail"
  maintainIndexes: work assigned: assigned [
    | colls changed oidBlock |
    "collections persistantes notées ; une nouvelle n'est remplie qu'en encodant (indexNew:), si
     elle est bien enregistrée : sinon ses éléments le seraient pour rien"
    colls := OrderedCollection new.
    indexed isNil ifFalse: [indexed do: [:c | (self owns: c) ifTrue: [colls add: c]]].
    indexed := nil.
    (work isEmpty and: [colls isEmpty]) ifTrue: [^self].
    self indexRegistry do: [:c | (colls anySatisfy: [:x | x == c]) ifFalse: [colls add: c]].
    colls isEmpty ifTrue: [^self].
    changed := work copy.
    oidBlock := [:o | self oidForCommit: o assigned: assigned work: work].
    colls do: [:c | | x |
      x := c dbIsStub ifTrue: [self fault: c] ifFalse: [c].
      x dbMaintain: changed oids: oidBlock].
    self absorbDirty: work
  ]
  "collection nouvelle trouvée en encodant (oidForCommit:) : remplie ici (rien que des objets
   nouveaux), inscrite après la passe (la racine est peut-être en cours d'encodage)"
  indexNew: aSet assigned: assigned work: work [
    aSet dbMaintain: #() oids: [:o | self oidForCommit: o assigned: assigned work: work].
    (indexed ifNil: [indexed := IdentitySet new]) add: aSet
  ]
  "(commitLocked, après une passe d'encodage) collections nouvelles inscrites dans la racine :
   true s'il faut recommencer la passe (la racine et ses tableaux ont changé)"
  registerIndexedIn: work assigned: assigned [
    | news root |
    indexed isNil ifTrue: [^false].
    news := indexed reject: [:c | self indexRegistry anySatisfy: [:x | x == c]].
    indexed := nil.
    news isEmpty ifTrue: [^false].
    root := self rootDictionary.
    (oids includesKey: root) ifTrue: [| r oid |
      "racine déjà enregistrée et pas encore écrite par ce commit : elle ne doit pas avoir changé"
      oid := oids at: root.
      r := db latestRecord: oid.
      (r notNil and: [r commit > snapshot and: [r commit ~= (versionOf at: oid ifAbsent: [0])]])
        ifTrue: [^(CommitConflict new oids: {oid}) signal: 'db: commit conflict on 1 object(s)']].
    news do: [:c | self register: c].
    (work includes: (self oidForCommit: root assigned: assigned work: work)) ifFalse: [work add: (oids at: root)].
    self absorbDirty: work.
    ^true
  ]
  "objets persistants écrits depuis le calcul du travail (nœuds des index, racine) : ajoutés, en
   conflit s'ils ont changé depuis l'instantané"
  absorbDirty: work [
    | have |
    have := Set new addAll: work; yourself.
    self candidates do: [:oid | | r |
      (oid notNil and: [(have includes: oid) not]) ifTrue: [
        r := db latestRecord: oid.
        (r notNil and: [r commit > snapshot and: [r commit ~= (versionOf at: oid ifAbsent: [0])]])
          ifTrue: [^(CommitConflict new oids: {oid}) signal: 'db: commit conflict on 1 object(s)'].
        have add: oid.
        work add: oid]]
  ]
]

ObjectDB extend [
  "session du processus actif si elle existe (sans la créer)"
  existingSession [ ^sessions isNil ifTrue: [nil] ifFalse: [sessions at: Processor activeProcess ifAbsent: [nil]] ]
  indexRegistry [ ^self session indexRegistry ]
  "tous les index de toutes les collections indexées reconstruits (une transaction)"
  rebuildIndexes [ ^self transaction: [self session indexRegistry do: [:c | c rebuildIndexes]. self session indexRegistry size] ]
  "écarts des index (textes)"
  verifyIndexes [
    | r |
    r := OrderedCollection new.
    self session indexRegistry do: [:c | r addAll: c verifyIndexes].
    ^r
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior CommitConflict DataRegistry DbError DbSession Dictionary Error IdentitySet Number Object ObjectDB
  OrderedCollection PersistentDictionary PersistentSet Processor Set Smalltalk String Symbol"
