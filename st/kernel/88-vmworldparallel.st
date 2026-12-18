"Parallélisme de données (multicœur, étape 3 : #228 ; docs/parallelisme.md) : un groupe de VM
 préchauffées depuis le modèle des conteneurs (Workers) fait les morceaux d'une collection en
 parallèle (une VM par morceau, dans le groupe de fils) ; résultats toujours dans l'ordre de la
 collection. Un bloc passé à une autre VM y est recompilé depuis son texte : il doit être clos (ni
 self, ni variable de son contexte, ni ^) ; ses arguments et ses résultats passent par Wire (nil,
 booléens, nombres, caractères, chaînes, symboles, tableaux de ces valeurs). Sans fil (harnais,
 mode déterministe), les mêmes VM sont servies dans la file déterministe : mêmes résultats."
Error subclass: ParallelError [ ]

"texte d'un bloc retrouvé dans la source de sa méthode : la méthode est recompilée par un
 compilateur qui note de quel nœud vient chaque bloc, puis le bloc est suivi par sa place parmi
 les littéraux (les deux compilateurs produisent les mêmes méthodes octet pour octet)"
StCompiler subclass: StBlockLocator [
  | pending found |
  found [ ^found ifNil: [found := IdentityDictionary new] ]
  genBlock: aNode [
    pending isNil ifTrue: [pending := OrderedCollection new].
    pending addLast: aNode.
    [super genBlock: aNode] ensure: [pending removeLast]
  ]
  literal: anObject [
    (anObject class == CompiledMethod and: [pending notNil and: [pending notEmpty]])
      ifTrue: [self found at: anObject put: pending last].
    ^super literal: anObject
  ]
]

Object subclass: BlockSource [
  | block home source node |
  BlockSource class >> of: aBlock [ ^self new setBlock: aBlock ]
  setBlock: aBlock [ block := aBlock ]
  "méthode qui contient le bloc"
  homeMethod [
    | c |
    home isNil ifFalse: [^home].
    c := block instVarAt: 1.
    c isNil ifTrue: [^nil].
    ^home := c homeContext method
  ]
  "place de m parmi les littéraux de aMethod (blocs imbriqués compris) : indices, ou nil"
  pathTo: m in: aMethod [
    aMethod literals doWithIndex: [:l :i |
      l == m ifTrue: [^{i}].
      l class == CompiledMethod ifTrue: [(self pathTo: m in: l) ifNotNil: [:p | ^{i} , p]]].
    ^nil
  ]
  "le nœud du bloc dans l'arbre de la source (nil sans source)"
  node [
    | hm path c tree m |
    node isNil ifFalse: [^node].
    hm := self homeMethod.
    (hm isNil or: [hm source isNil]) ifTrue: [^nil].
    source := hm source.
    path := self pathTo: (block instVarAt: 2) in: hm.
    path isNil ifTrue: [^nil].
    c := StBlockLocator new.
    hm selector == #doit
      ifTrue: [
        tree := [StParser parseDoIt: source] on: Error do: [:e | ^nil].
        m := [c compileDoItTemporaries: tree temporaries statements: tree statements in: hm methodClass] on: Error do: [:e | ^nil]]
      ifFalse: [
        tree := [StParser parseMethod: source] on: Error do: [:e | ^nil].
        m := [c compileMethod: tree in: hm methodClass install: false] on: Error do: [:e | ^nil]].
    m isNil ifTrue: [^nil].
    path do: [:i | m := m literals at: i].
    ^node := c found at: m ifAbsent: [nil]
  ]
  "texte du bloc, nil s'il est introuvable"
  text [ ^self node ifNotNil: [:n | n sourceIn: source] ]
  "noms libres du bloc qui le lient à son contexte : self, super, thisContext, variables de la
   méthode ou d'un bloc englobant, variables d'instance ; ^ compte comme #'^'"
  freeNames [
    | r |
    r := OrderedCollection new.
    self node ifNil: [^r].
    self free: node bound: Set new into: r.
    ^r
  ]
  free: aNode bound: names into: r [
    | inner |
    aNode isNil ifTrue: [^self].
    (aNode isKindOf: StReturnNode) ifTrue: [(r includes: #'^') ifFalse: [r add: #'^']].
    (aNode isKindOf: StVariableNode) ifTrue: [| n |
      n := aNode name asSymbol.
      ((names includes: n) or: [(#(#nil #true #false) includes: n) or: [(r includes: n) or: [n first isUppercase]]])
        ifFalse: [r add: n]].
    inner := names.
    (aNode isKindOf: StBlockNode) ifTrue: [inner := (Set withAll: names) addAll: aNode argumentNames; yourself].
    (aNode isKindOf: StSequenceNode) ifTrue: [inner := (Set withAll: names) addAll: aNode temporaryNames; yourself].
    aNode children do: [:c |
      ((aNode isKindOf: StBlockNode) and: [aNode arguments includes: c]) ifFalse: [
        ((aNode isKindOf: StSequenceNode) and: [aNode temporaries includes: c]) ifFalse: [
          self free: c bound: inner into: r]]]
  ]
  isClosed [ ^self node notNil and: [self freeNames isEmpty] ]
  "texte d'un bloc clos ; ParallelError sinon"
  closedText [
    self node isNil ifTrue: [^ParallelError new signal: 'bloc sans source : passer son texte'].
    self freeNames isEmpty ifFalse: [
      ^ParallelError new signal: 'bloc non clos (' , (self freeNames inject: '' into: [:a :n | a , ' ' , n]) , ' ) : passer les valeurs en arguments'].
    ^self text
  ]
]

BlockClosure extend [
  "texte du bloc dans la source de sa méthode (nil s'il n'y en a pas)"
  sourceText [ ^(BlockSource of: self) text ]
  "le bloc ne dépend-il que de ses arguments (et des globales) ?"
  isClosed [ ^(BlockSource of: self) isClosed ]
]

Object subclass: Workers [
  | worlds options log stats |
  Default := nil.
  Workers class >> sharedVariables [ ^#(#Default) ]
  Workers class >> new: n [ n < 1 ifTrue: [^ParallelError new signal: 'au moins une VM']. ^self basicNew setSize: n ]
  "n VM répliques (VM_SPAWN clock=0, 89-replica.st : un message n'est vu que quand rien d'autre ne
   tourne, pas d'heure ni d'aléa à elles) : chacune ne dépend que de la suite de ce qu'on lui envoie,
   sur des fils ou dans la file déterministe ; avec un journal (log), l'exécution se rejoue"
  Workers class >> replicated: n [ ^(self new: n) setOptions: 'pool clock=0' log: WorkersLog new ]
  "les mêmes, dans la file déterministe de l'arbre (rejeu)"
  Workers class >> replicatedDeterministic: n [ ^(self new: n) setOptions: 'det clock=0' log: WorkersLog new ]
  "le groupe partagé (4 VM par défaut ; ses VM créées au premier usage)"
  Workers class >> default [ Default isNil ifTrue: [Default := self new: 4]. ^Default ]
  "remplace le groupe partagé par un groupe de n VM"
  Workers class >> defaultSize: n [ self reset. Default := self new: n ]
  Workers class >> reset [ Default isNil ifFalse: [Default kill]. Default := nil ]
  "un groupe partagé existe déjà (sans le créer)"
  Workers class >> hasDefault [ ^Default notNil ]
  setSize: n [ worlds := Array new: n. stats := (1 to: n) collect: [:i | Array with: 0 with: 0] ]
  "par VM : #(requêtes faites, ms passées à les attendre) depuis la création du groupe"
  stats [ ^stats ]
  "VM i, ou nil si elle n'a pas encore servi"
  worldOrNilAt: i [ ^worlds at: i ]
  setOptions: aString log: aLog [ options := aString. log := aLog setSize: worlds size ]
  "journal des requêtes et des réponses (WorkersLog), ou nil"
  log [ ^log ]
  size [ ^worlds size ]
  "la VM i, créée depuis le modèle au premier usage (le modèle aussi, s'il n'existe pas)"
  worldAt: i [
    | w |
    w := worlds at: i.
    (w notNil and: [w isAlive]) ifTrue: [^w].
    VmWorld template isNil ifTrue: [VmWorld makeTemplate].
    options isNil ifTrue: [^worlds at: i put: VmWorld fromTemplate].
    log isNil ifFalse: [log fresh: i].
    ^worlds at: i put: (VmWorld cloneOf: VmWorld template options: options)
  ]
  kill [ worlds do: [:w | w isNil ifFalse: [w kill]]. worlds := Array new: worlds size ]
  "détruit la VM i (refaite au prochain usage)"
  killAt: i [ (worlds at: i) isNil ifFalse: [(worlds at: i) kill. worlds at: i put: nil] ]
  "texte d'un bloc à k arguments (ou un texte de bloc donné tel quel)"
  sourceOf: aBlock arity: k [
    aBlock isString ifTrue: [^aBlock].
    aBlock numArgs = k ifFalse: [^ParallelError new signal: 'un bloc à ' , k printString , ' argument(s) est attendu'].
    ^(BlockSource of: aBlock) closedText
  ]
  "aCollection en morceaux contigus (des Array) : jusqu'à quatre par VM, pour qu'une VM qui finit
   tôt reprenne du travail quand les éléments ne coûtent pas tous autant"
  chunksOf: aCollection [
    | a n per r i |
    a := aCollection asArray.
    n := self size * 4 min: a size.
    r := OrderedCollection new.
    i := 1.
    1 to: n do: [:k |
      per := a size - i + 1 + (n - k) // (n - k + 1).
      r add: (a copyFrom: i to: i + per - 1).
      i := i + per].
    ^r asArray
  ]
  "blockSource (un bloc à un argument, en texte) appliqué à chaque morceau : chaque VM prend le
   morceau suivant dès qu'elle a fini le sien (un processus par VM) ; les résultats dans l'ordre des
   morceaux. À la première erreur, plus aucun morceau ne part, les VM sont détruites (refaites au
   prochain usage) et l'erreur est signalée (ParallelError). Avec un journal, chaque requête et sa
   réponse sont notées avec les instructions de la VM qui l'a faite (déterministe pour une réplique)"
  run: blockSource on: chunks [
    | src results next err mutex done n |
    src := log isNil ifTrue: [blockSource] ifFalse: [WorkersLog wrap: blockSource].
    results := Array new: chunks size.
    next := 0.
    mutex := Semaphore forMutualExclusion.
    done := Semaphore new.
    n := self size min: chunks size.
    (1 to: n) do: [:i | self feed: i source: src block: blockSource chunks: chunks into: results
      next: [mutex critical: [err isNil ifTrue: [next := next + 1] ifFalse: [chunks size + 1]]]
      failed: [:m | mutex critical: [err isNil ifTrue: [err := m]]]
      done: done].
    n timesRepeat: [done wait].
    err isNil ifFalse: [self kill. ^ParallelError new signal: err].
    ^log isNil ifTrue: [results] ifFalse: [results collect: [:r | r first]]
  ]
  "processus qui fait faire à la VM i les morceaux que nextBlock lui donne"
  feed: i source: src block: blockSource chunks: chunks into: results next: nextBlock failed: failBlock done: done [
    [| k |
     [(k := nextBlock value) <= chunks size] whileTrue: [| r t0 |
       t0 := Delay millisecondClock.
       r := [((self worldAt: i) root evaluate: src with: (chunks at: k)) wait]
         on: Error do: [:e | failBlock value: e messageText. e return: {#error. e messageText. 0}].
       (stats at: i) at: 1 put: ((stats at: i) at: 1) + 1; at: 2 put: ((stats at: i) at: 2) + (Delay millisecondClock - t0).
       log isNil ifFalse: [log add: i source: blockSource argument: (chunks at: k) result: r].
       results at: k put: r].
     done signal] fork
  ]
  collect: aBlock over: aCollection [
    | src parts r |
    src := self sourceOf: aBlock arity: 1.
    aCollection isEmpty ifTrue: [^#()].
    parts := self run: '[:c | c collect: ' , src , ']' on: (self chunksOf: aCollection).
    r := WriteStream on: (Array new: aCollection size).
    parts do: [:p | r nextPutAll: p].
    ^r contents
  ]
  do: aBlock over: aCollection [
    | src |
    src := self sourceOf: aBlock arity: 1.
    aCollection isEmpty ifTrue: [^self].
    self run: '[:c | c do: ' , src , '. nil]' on: (self chunksOf: aCollection)
  ]
  "réduction (aBlock associatif) : chaque morceau réduit dans sa VM, puis les réductions des
   morceaux, dans l'ordre, à partir de init, dans la première VM"
  inject: init into: aBlock over: aCollection [
    | src parts |
    src := self sourceOf: aBlock arity: 2.
    aCollection isEmpty ifTrue: [^init].
    parts := self run: '[:c | (c copyFrom: 2 to: c size) inject: c first into: ' , src , ']' on: (self chunksOf: aCollection).
    ^self reduce: ({init} , parts) by: src
  ]
  "map-reduce : mapBlock sur chaque élément puis reduceBlock (associatif) dans chaque VM ; les
   réductions des morceaux combinées dans l'ordre, dans la première VM"
  map: mapBlock reduce: reduceBlock over: aCollection [
    | m r parts |
    m := self sourceOf: mapBlock arity: 1.
    r := self sourceOf: reduceBlock arity: 2.
    aCollection isEmpty ifTrue: [^ParallelError new signal: 'map:reduce: sur une collection vide'].
    parts := self run: '[:c | | b | b := ' , r , '. ((c copyFrom: 2 to: c size) collect: ' , m , ') inject: (' , m , ' value: c first) into: b]'
      on: (self chunksOf: aCollection).
    ^self reduce: parts by: r
  ]
  "values (un Array non vide) réduites dans l'ordre par blockSource (texte d'un bloc à deux
   arguments), dans la première VM : le bloc n'est compilé que là-bas, comme pour les morceaux"
  reduce: values by: blockSource [
    ^(self run: '[:c | (c copyFrom: 2 to: c size) inject: c first into: ' , blockSource , ']' on: {values}) first
  ]
]

"Journal d'un groupe Workers répliqué : pour chaque VM, dans l'ordre, ses requêtes (texte du bloc,
 argument) et leurs réponses (valeur, instructions de la VM à la fin de la requête), et ses
 recréations. replay refait tout dans des répliques neuves de la file déterministe et compare : une
 exécution sur plusieurs cœurs se retrouve à l'identique, résultats et instructions par VM (même
 modèle des conteneurs : dans la même session)."
Object subclass: WorkersLog [
  | entries |
  "le bloc envoyé, enveloppé : sa valeur et les instructions de la VM (op INSTR_COUNT, l1 = 2 : le
   temps virtuel, sans CLOCK_HIDE)"
  WorkersLog class >> wrap: blockSource [ ^'[:c | {(' , blockSource , ') value: c. Fs sys: 74 a: ''..'' b: nil}]' ]
  setSize: n [ entries := (1 to: n) collect: [:i | OrderedCollection new] ]
  size [ ^entries size ]
  entriesAt: i [ ^entries at: i ]
  "la VM i vient d'être créée (ou recréée après une erreur)"
  fresh: i [ (entries at: i) add: #fresh ]
  add: i source: aString argument: anObject result: aPair [ (entries at: i) add: {aString. anObject. aPair first. aPair at: 2} ]
  requestCount [ ^entries inject: 0 into: [:a :e | a + (e count: [:x | x ~~ #fresh])] ]
  "instructions de chaque VM à la fin de sa dernière requête"
  instructions [ ^entries collect: [:e | | r | r := e reverse detect: [:x | x ~~ #fresh] ifNone: [nil]. r isNil ifTrue: [0] ifFalse: [r at: 4]] ]
  "rejoue dans des répliques neuves de la file déterministe ; rend les différences (vide : à
   l'identique)"
  replay [
    | w diffs |
    w := Workers replicatedDeterministic: entries size.
    diffs := OrderedCollection new.
    [1 to: entries size do: [:i |
      (entries at: i) do: [:x |
        x == #fresh
          ifTrue: [w killAt: i. w worldAt: i]
          ifFalse: [| r |
            r := [((w worldAt: i) root evaluate: (WorkersLog wrap: (x at: 1)) with: (x at: 2)) wait]
              on: Error do: [:e | e return: {#error. e messageText. 0}].
            r first = (x at: 3) ifFalse: [diffs add: 'VM ' , i printString , ' : ' , r first printString , ' au lieu de ' , (x at: 3) printString].
            (r at: 2) = (x at: 4) ifFalse: [diffs add: 'VM ' , i printString , ' : ' , (r at: 2) printString , ' instructions au lieu de ' , (x at: 4) printString]]]]]
      ensure: [w kill].
    ^diffs asArray
  ]
]

SequenceableCollection extend [
  "parallélisme de données (Workers default) : voir 88-vmworldparallel.st"
  parallelCollect: aBlock [ ^Workers default collect: aBlock over: self ]
  parallelDo: aBlock [ Workers default do: aBlock over: self ]
  parallelInject: init into: aBlock [ ^Workers default inject: init into: aBlock over: self ]
  parallelMap: mapBlock reduce: reduceBlock [ ^Workers default map: mapBlock reduce: reduceBlock over: self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure CompiledMethod Delay Error IdentityDictionary Object OrderedCollection
  Semaphore SequenceableCollection Set StBlockNode StCompiler StParser StReturnNode StSequenceNode
  StVariableNode VmWorld WriteStream"
