"Base objet serveur, étape 7 (#291) : code versionné dans la base. Les classes déployées sont des
 objets de la base (DbCodeStore, sous une clé cachée de la racine) : pour chaque classe, ses
 versions successives (DbCodeVersion : empreinte complète classHash, formes, sélecteurs, source au
 format de fileOutString). Le code compilé n'est pas gardé : chaque VM recompile la source avec
 son compilateur (le contrat runtime ↔ image n'entre pas dans la base).

 db deploy: classes        une version nouvelle de chaque classe changée, par un commit (visible
                           des transactions qui commencent après)
 db loadCode               classes de la base installées dans cette VM quand elles diffèrent,
                           dans l'ordre des déploiements (superclasses d'abord) ; entre deux
                           transactions : attend que les autres sessions de cette VM aient fini
                           la leur (l'ancienne version sert jusqu'à la fin des transactions en
                           cours)
 db loadCodeIfChanged      le même, seulement si un déploiement a eu lieu depuis (une lecture)
 db codeVersionOf: nom     dernière version déployée, et db loadedCode : celles de cette VM
 db upgrade                instances de formes dépassées réécrites par lots (89-dbbase.st) ;
                           sinon chacune est migrée quand on la lit

 Les gems (89-dbgem.st) chargent le code changé avant chaque requête, puis compilent la requête :
 elle peut nommer une classe qui n'existe que dans la base."

"une version d'une classe dans la base"
Object subclass: DbCodeVersion [
  | className number key shapeHash behaviorHash superclassName fieldNames selectors classSelectors source deployedAt |
  DbCodeVersion class >> of: aClass number: n [ ^self new setClass: aClass number: n ]
  setClass: c number: n [
    className := c name asString.
    number := n.
    key := c classHash.
    shapeHash := c shapeHash.
    behaviorHash := c behaviorHash.
    superclassName := c superclass isNil ifTrue: [nil] ifFalse: [c superclass name asString].
    fieldNames := (c allInstVarNames collect: [:x | x asString]) asArray.
    selectors := (c selectors asArray collect: [:x | x asString]) asArray.
    classSelectors := (c class selectors asArray collect: [:x | x asString]) asArray.
    source := c fileOutString.
    deployedAt := Fs wallClock at: 1
  ]
  className [ ^className ]
  number [ ^number ]
  key [ ^key ]
  shapeHash [ ^shapeHash ]
  behaviorHash [ ^behaviorHash ]
  superclassName [ ^superclassName ]
  fieldNames [ ^fieldNames ]
  selectors [ ^selectors ]
  classSelectors [ ^classSelectors ]
  source [ ^source ]
  deployedAt [ ^deployedAt ]
  printOn: aStream [ aStream nextPutAll: 'DbCodeVersion('; nextPutAll: className; space; print: number; nextPut: $) ]
]

"le code de la base : versions par classe, ordre des déploiements, numéro de série"
Object subclass: DbCodeStore [
  | serial order versions |
  DbCodeStore class >> new [ ^self basicNew init ]
  init [ serial := 0. order := OrderedCollection new. versions := Dictionary new ]
  serial [ ^serial ]
  bump [ serial := serial + 1 ]
  "noms des classes, dans l'ordre de leur premier déploiement"
  order [ ^order ]
  versionsOf: aName [ ^versions at: aName ifAbsent: [#()] ]
  latest: aName [ | l | l := versions at: aName ifAbsent: [nil]. ^(l isNil or: [l isEmpty]) ifTrue: [nil] ifFalse: [l last] ]
  "version nouvelle de aClass si elle diffère de la dernière (rendue), nil sinon"
  deploy: aClass [
    | name last v |
    name := aClass name asString.
    last := self latest: name.
    (last notNil and: [last key = aClass classHash]) ifTrue: [^nil].
    v := DbCodeVersion of: aClass number: (last isNil ifTrue: [1] ifFalse: [last number + 1]).
    (versions at: name ifAbsent: [nil]) isNil ifTrue: [
      versions at: name put: OrderedCollection new.
      order add: name].
    (versions at: name) add: v.
    ^v
  ]
]

DbSession extend [
  evictUnknown [
    | ids |
    ids := OrderedCollection new.
    objects keysAndValuesDo: [:oid :o | (o dbIsStub not and: [o class == DbUnknown]) ifTrue: [ids add: oid]].
    ids isEmpty ifFalse: [self evictOids: ids asArray].
    ^ids size
  ]
  DbSession class >> codeKey [ ^'db: code' ]
  "clés de la racine réservées à la base (index, code) : absentes de keys"
  DbSession class >> isHiddenKey: k [ ^k isString and: [k startsWith: 'db: '] ]
]

ObjectDB extend [
  "versions de cette VM : nom -> numéro"
  loadedCode [ ^loadedCode ifNil: [loadedCode := Dictionary new] ]
  codeStore [ ^self at: DbSession codeKey ifAbsent: [nil] ]
  codeVersionOf: aName [
    ^self codeReading: [| v | v := self codeStore. v isNil ifTrue: [nil] ifFalse: [(v latest: aName asString) ifNotNil: [:x | x number]]]
  ]
  "aBlock dans une session à part (processus à part, fermée ensuite) : la lecture du code charge
   par lots les voisins du magasin dans la racine, qui seraient décodés avant que leurs classes
   soient installées (DbUnknown) dans la session de l'appelant"
  codeReading: aBlock [
    | done r err |
    done := Semaphore new.
    [[r := self reading: aBlock] on: Error do: [:e | err := e messageText].
     self closeSession.
     done signal] fork.
    done wait.
    err isNil ifFalse: [^DbError signal: err].
    ^r
  ]
  "aBlock dans une transaction en lecture (celle en cours s'il y en a une)"
  reading: aBlock [
    self inTransaction ifTrue: [^aBlock value].
    self begin.
    ^[aBlock value] ensure: [self inTransaction ifTrue: [self abort]]
  ]
  "déploie une classe ou une collection de classes ; rend {nom. numéro} des versions nouvelles"
  deploy: classes [
    | cs r |
    cs := ((classes isKindOf: Behavior) ifTrue: [{classes}] ifFalse: [classes asArray]) collect: [:c | c instanceClass].
    cs := (cs asSortedCollection: [:a :b | a allSuperclasses size <= b allSuperclasses size]) asArray.
    r := self transactionRetrying: [| store out |
      out := OrderedCollection new.
      store := self codeStore.
      store isNil ifTrue: [store := DbCodeStore new. self at: DbSession codeKey put: store].
      cs do: [:c | (store deploy: c) ifNotNil: [:v | out add: {v className. v number}]].
      out isEmpty ifFalse: [store bump].
      out].
    "cette VM a ces versions"
    r do: [:e | self loadedCode at: (e at: 1) put: (e at: 2)].
    ^r asArray
  ]
  "installe les classes de la base qui diffèrent de celles de cette VM ; rend {nom. numéro} des
   classes installées"
  loadCode [
    self inTransaction ifTrue: [^DbError signal: 'db: code is loaded between transactions'].
    ^self whenQuiet: [| store out |
      out := OrderedCollection new.
      self codeReading: [
        store := self codeStore.
        store isNil ifFalse: [
          store order do: [:name | | v c |
            v := store latest: name.
            c := Smalltalk at: name asSymbol ifAbsent: [nil].
            ((c isKindOf: Behavior) and: [c classHash = v key]) ifFalse: [
              self install: v.
              out add: {name. v number}].
            self loadedCode at: name put: v number].
          codeSerial := store serial]].
      "objets chargés avant leur classe (DbUnknown) : redeviennent des stubs, rechargés à la
       demande avec la classe installée"
      out isEmpty ifFalse: [
        sessions keysAndValuesDo: [:p :s | p isTerminated ifFalse: [s evictUnknown]]].
      out asArray]
  ]
  "loadCode seulement si un déploiement a eu lieu depuis le dernier chargement"
  loadCodeIfChanged [
    | s |
    s := self codeReading: [| store | store := self codeStore. store isNil ifTrue: [0] ifFalse: [store serial]].
    s = (codeSerial ifNil: [0]) ifTrue: [^#()].
    ^self loadCode
  ]
  "aBlock quand aucune autre session de cette VM n'est dans une transaction (au plus 10 s)"
  whenQuiet: aBlock [
    | limit me |
    me := Processor activeProcess.
    limit := Delay millisecondClock + 10000.
    [sessions keys anySatisfy: [:p | p ~~ me and: [p isTerminated not and: [(sessions at: p) inTransaction]]]] whileTrue: [
      Delay millisecondClock > limit ifTrue: [^DbError signal: 'db: transactions in progress, code not loaded'].
      (Delay forMilliseconds: 2) wait].
    ^aBlock value
  ]
  "la version v dans cette VM : source chargée, méthodes retirées dans cette version enlevées"
  install: v [
    | c |
    ([StLoader load: v source] on: Error do: [:e | e return: false])
      ifFalse: [^DbError signal: 'db: the code of ' , v className , ' does not load'].
    c := Smalltalk at: v className asSymbol ifAbsent: [nil].
    (c isKindOf: Behavior) ifFalse: [^DbError signal: 'db: the code of ' , v className , ' does not define it'].
    (c selectors asArray reject: [:s | v selectors includes: s asString]) do: [:s | c removeSelector: s].
    (c class selectors asArray reject: [:s | v classSelectors includes: s asString]) do: [:s | c class removeSelector: s].
    ^c
  ]
]
"requires: Array Behavior DbError DbSession DbUnknown Delay Dictionary Error Fs Object ObjectDB OrderedCollection Processor
  Semaphore Smalltalk StLoader"
