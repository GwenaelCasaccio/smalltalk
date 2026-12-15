"Profileur du code Smalltalk (plan du profileur). Données d'un profil : fonctions (méthodes,
 blocs, pseudo-fonctions du runtime : primitives, GC), coûts propres par ligne et appels (nombre,
 coût cumulé de l'appelé) ; écriture au format callgrind, lu par KCachegrind / qcachegrind et
 callgrind_annotate. Un coût est un Array d'entiers, un par événement (events : Instr = instructions
 de la VM, Alloc = octets alloués...)."

Object subclass: ProfileCall [
  | line callee count costs |
  ProfileCall class >> line: l callee: f events: n [ ^self new setLine: l callee: f events: n ]
  setLine: l callee: f events: n [ line := l. callee := f. count := 0. costs := Array new: n withAll: 0 ]
  line [ ^line ]
  callee [ ^callee ]
  count [ ^count ]
  costs [ ^costs ]
  addCount: n [ count := count + n ]
  setCount: n [ count := n ]
  addCosts: anArray [ 1 to: costs size do: [:i | costs at: i put: (costs at: i) + (anArray at: i)] ]
  printOn: aStream [ aStream nextPutAll: 'call '; print: callee name; nextPutAll: ' x'; print: count ]
]

Object subclass: ProfileFunction [
  | name file line selfCosts calls callIndex nevents |
  ProfileFunction class >> name: n file: f line: l events: k [ ^self new setName: n file: f line: l events: k ]
  setName: n file: f line: l events: k [
    name := n. file := f. line := l. nevents := k.
    selfCosts := Dictionary new. calls := OrderedCollection new. callIndex := Dictionary new
  ]
  name [ ^name ]
  "fichier source (nom tel qu'écrit dans le profil) et première ligne de la fonction"
  file [ ^file ]
  line [ ^line ]
  "ligne -> coûts propres"
  selfCosts [ ^selfCosts ]
  calls [ ^calls ]
  addSelf: anArray line: l [
    | c |
    c := selfCosts at: l ifAbsent: [selfCosts at: l put: (Array new: nevents withAll: 0)].
    1 to: nevents do: [:i | c at: i put: (c at: i) + (anArray at: i)]
  ]
  "coût propre de la ligne l diminué (sans descendre sous 0) ; rend le reste des instructions (premier
   événement) que la ligne n'a pas pu donner : l'échantillon qui contenait le coût exact a été rangé
   ailleurs (autre ligne, appelant) ; les autres événements (octets alloués…) ne sont pris que sur la
   ligne, comme avant"
  subtractSelf: anArray line: l [
    | rest |
    rest := anArray copy.
    (selfCosts includesKey: l) ifTrue: [self take: rest from: (selfCosts at: l)].
    2 to: nevents do: [:k | rest at: k put: 0].
    ^self subtractRest: rest
  ]
  "retire rest (modifié) des coûts propres, dans l'ordre des lignes ; rend ce qui reste"
  subtractRest: rest [
    (selfCosts keys asSortedCollection: [:x :y | x <= y]) do: [:k | self take: rest from: (selfCosts at: k)].
    ^rest
  ]
  take: rest from: c [
    | m |
    1 to: nevents do: [:i |
      m := (c at: i) min: (rest at: i).
      c at: i put: (c at: i) - m.
      rest at: i put: (rest at: i) - m]
  ]
  "appel depuis la ligne l vers aFunction (créé au premier besoin)"
  callTo: aFunction line: l [
    | key |
    key := l -> aFunction name.
    ^callIndex at: key ifAbsent: [| c |
      c := ProfileCall line: l callee: aFunction events: nevents.
      calls add: c.
      callIndex at: key put: c]
  ]
  "coût propre total"
  selfTotal [
    | t |
    t := Array new: nevents withAll: 0.
    selfCosts do: [:c | 1 to: nevents do: [:i | t at: i put: (t at: i) + (c at: i)]].
    ^t
  ]
  "coût cumulé : propre + appels (une récursion compte plusieurs fois, comme callgrind)"
  inclusiveTotal [
    | t |
    t := self selfTotal.
    calls do: [:c | 1 to: nevents do: [:i | t at: i put: (t at: i) + (c costs at: i)]].
    ^t
  ]
  callCount [ ^calls inject: 0 into: [:a :c | a + c count] ]
  printOn: aStream [ aStream nextPutAll: name ]
]

Object subclass: ProfileData [
  | events functions order cmd creator calledCount |
  ProfileData class >> events: names [ ^self new setEvents: names ]
  setEvents: names [
    events := names asArray. functions := Dictionary new. order := OrderedCollection new.
    cmd := 'st'. creator := 'st-profiler'. calledCount := Dictionary new
  ]
  events [ ^events ]
  cmd: aString [ cmd := aString ]
  cmd [ ^cmd ]
  functions [ ^order ]
  functionNamed: aName [ ^functions at: aName ifAbsent: [nil] ]
  "fonction de ce nom, créée au premier besoin"
  function: aName file: aFile line: l [
    ^functions at: aName ifAbsent: [| f |
      f := ProfileFunction name: aName file: aFile line: l events: events size.
      order add: f.
      functions at: aName put: f]
  ]
  "nombre total d'appels reçus par une fonction"
  callsTo: aFunction [
    | n |
    n := 0.
    order do: [:f | f calls do: [:c | c callee == aFunction ifTrue: [n := n + c count]]].
    ^n
  ]
  totals [
    | t |
    t := Array new: events size withAll: 0.
    order do: [:f | | s | s := f selfTotal. 1 to: events size do: [:i | t at: i put: (t at: i) + (s at: i)]].
    ^t
  ]
  "fonctions triées par coût propre décroissant (premier événement)"
  bySelf [ ^order asArray sort: [:a :b | (a selfTotal at: 1) >= (b selfTotal at: 1)]; yourself ]
  byInclusive [ ^order asArray sort: [:a :b | (a inclusiveTotal at: 1) >= (b inclusiveTotal at: 1)]; yourself ]
  callgrindText [ ^CallgrindWriter new write: self ]
  writeCallgrind: aPath [ Fs write: aPath with: self callgrindText. ^aPath ]
]

"Format callgrind (https://valgrind.org/docs/manual/cl-format.html) : noms compressés
 (fl=(n) nom la première fois, fl=(n) ensuite), positions = lignes, coûts nuls de fin omis."
Object subclass: CallgrindWriter [
  | out files fns |
  write: aProfile [
    out := WriteStream on: (String new: 4096).
    files := Dictionary new. fns := Dictionary new.
    out nextPutAll: '# callgrind format'; nl;
      nextPutAll: 'version: 1'; nl;
      nextPutAll: 'creator: '; nextPutAll: 'st-profiler'; nl;
      nextPutAll: 'cmd: '; nextPutAll: (self clean: aProfile cmd); nl;
      nextPutAll: 'positions: line'; nl;
      nextPutAll: 'events:'.
    aProfile events do: [:e | out space; nextPutAll: e].
    out nl; nextPutAll: 'summary:'.
    aProfile totals do: [:v | out space; print: v].
    out nl.
    aProfile functions do: [:f | self writeFunction: f].
    out nl; nextPutAll: 'totals:'.
    aProfile totals do: [:v | out space; print: v].
    out nl.
    ^out contents
  ]
  "pas de saut de ligne dans un nom"
  clean: aString [ ^aString asString collect: [:c | (c = Character nl or: [c = Character cr]) ifTrue: [$ ] ifFalse: [c]] ]
  name: aString in: aTable [
    | id |
    id := aTable at: aString ifAbsent: [nil].
    id isNil ifFalse: [^'(' , id printString , ')'].
    id := aTable size + 1.
    aTable at: aString put: id.
    ^'(' , id printString , ') ' , (self clean: aString)
  ]
  costs: anArray [
    | n |
    n := anArray size.
    [n > 0 and: [(anArray at: n) = 0]] whileTrue: [n := n - 1].
    1 to: (n max: 1) do: [:i | out space; print: (anArray at: i)]
  ]
  writeFunction: f [
    out nl; nextPutAll: 'fl='; nextPutAll: (self name: f file in: files); nl;
      nextPutAll: 'fn='; nextPutAll: (self name: f name in: fns); nl.
    (f selfCosts keys asArray sort; yourself) do: [:l |
      out print: l. self costs: (f selfCosts at: l). out nl].
    f calls do: [:c |
      out nextPutAll: 'cfl='; nextPutAll: (self name: c callee file in: files); nl;
        nextPutAll: 'cfn='; nextPutAll: (self name: c callee name in: fns); nl;
        nextPutAll: 'calls='; print: c count; space; print: c callee line; nl;
        print: c line.
      self costs: c costs.
      out nl]
  ]
]

"Arbre d'appels d'un profil : un nœud par chemin (clé de la fonction, ligne de l'appel dans le
 parent), coûts propres par ligne de la fonction, fils"
Object subclass: ProfileNode [
  | key line parent children selfLines count |
  ProfileNode class >> key: k line: l [ ^self new setKey: k line: l ]
  "enfants et coûts propres créés au premier besoin : un profil peut avoir 200 000 nœuds, la
   plupart sans enfant ou sans coût propre (avant : une collection et un dictionnaire par nœud,
   plusieurs centaines d'octets chacun : le tas débordait à l'arrêt du profileur)"
  setKey: k line: l [ key := k. line := l. count := 0 ]
  key [ ^key ]
  line [ ^line ]
  parent [ ^parent ]
  parent: p [ parent := p ]
  children [ ^children ifNil: [#()] ]
  addChild: aNode [ (children ifNil: [children := OrderedCollection new: 4]) add: aNode ]
  "ligne (relative à la méthode) -> coûts propres"
  selfLines [ ^selfLines ifNil: [Dictionary new] ]
  "appels exacts reçus par ce chemin (0 : inconnu)"
  count [ ^count ]
  count: n [ count := n ]
  childKey: k line: l [
    ^self children detect: [:c | c key = k and: [c line = l]] ifNone: [| c |
      c := ProfileNode key: k line: l.
      c parent: self.
      self addChild: c.
      c]
  ]
  addSelf: costs line: l [
    | a |
    selfLines isNil ifTrue: [selfLines := Dictionary new: 4].
    a := selfLines at: l ifAbsent: [selfLines at: l put: (Array new: costs size withAll: 0)].
    1 to: costs size do: [:i | a at: i put: (a at: i) + (costs at: i)]
  ]
  selfTotal: n [
    | t |
    t := Array new: n withAll: 0.
    selfLines isNil ifFalse: [selfLines do: [:a | 1 to: n do: [:i | t at: i put: (t at: i) + (a at: i)]]].
    ^t
  ]
  total: n [
    | t |
    t := self selfTotal: n.
    self children do: [:c | | s | s := c total: n. 1 to: n do: [:i | t at: i put: (t at: i) + (s at: i)]].
    ^t
  ]
  "ajoute une copie de l'arbre aNode (mêmes clés) sous ce nœud"
  merge: aNode [
    aNode selfLines keysAndValuesDo: [:l :a | self addSelf: a line: l].
    count := count + aNode count.
    aNode children do: [:c | (self childKey: c key line: c line) merge: c]
  ]
  do: aBlock [ aBlock value: self. self children do: [:c | c do: aBlock] ]
]

"Résultat d'un profil : arbre (une racine par processus ; celle du processus profilé ramenée au
 bloc profilé), noms des fonctions, rapport texte, ProfileData (callgrind) et sources."
Object subclass: ProfileResult [
  | events objs roots samples total period value names homes sources cmd edges overhead data keys maxima |
  ProfileResult class >> events [ ^#('Instr' 'Alloc') ]
  "données brutes de la prim 269 ; aBlock : bloc profilé (nil : tout garder) dans aProcess"
  ProfileResult class >> fromRaw: data block: aBlock process: aProcess [
    ^self new setRaw: data block: aBlock process: aProcess
  ]
  setRaw: data block: aBlock process: aProcess [
    | nodes n flat |
    events := self class events.
    objs := data at: 1. samples := data at: 3. total := data at: 4. period := data at: 5.
    edges := data at: 6. overhead := data at: 7.
    maxima := data size >= 8 ifTrue: [data at: 8] ifFalse: [Array new: edges size // 6 withAll: 0].
    names := Dictionary new. homes := IdentityDictionary new. cmd := 'st'.
    n := events size.
    nodes := data at: 2.
    flat := Array new: nodes size // 6.
    flat at: 1 put: (ProfileNode key: (nodes at: 1) line: 0).
    2 to: flat size do: [:i | | b k p |
      b := (i - 1) * 6.
      k := nodes at: b + 1.
      p := flat at: (nodes at: b + 3) + 1.
      k = 0
        ifTrue: [p addSelf: {nodes at: b + 4. nodes at: b + 5} line: (nodes at: b + 2)]
        ifFalse: [| c |
          c := ProfileNode key: k line: (nodes at: b + 2).
          c parent: p.
          p addChild: c.
          flat at: i put: c]].
    roots := OrderedCollection new.
    (flat at: 1) children do: [:proc |
      (aBlock notNil and: [proc key = -6 or: [self isKey: proc key process: aProcess]])
        ifTrue: [self addBlockRoot: aBlock under: proc]
        ifFalse: [roots add: proc]].
    total := (roots inject: 0 into: [:a :r | a + ((r total: n) at: 1)])
  ]
  "les chemins du processus profilé qui passent par le bloc, réunis sous une seule racine"
  addBlockRoot: aBlock under: proc [
    | key root |
    key := objs indexOf: aBlock method.
    key = 0 ifTrue: [^self].
    root := ProfileNode key: key line: 0.
    proc do: [:node |
      (node key = key and: [((self ancestorsOf: node) anySatisfy: [:a | a key = key]) not])
        ifTrue: [root merge: node]].
    roots addFirst: root
  ]
  node: aNode hasAncestorKey: k [
    | p |
    p := aNode parent.
    [p notNil] whileTrue: [p key = k ifTrue: [^true]. p := p parent].
    ^false
  ]
  ancestorsOf: node [
    | r p |
    r := OrderedCollection new.
    p := node parent.
    [p notNil] whileTrue: [r add: p. p := p parent].
    ^r
  ]
  events [ ^events ]
  roots [ ^roots ]
  "arcs exacts : Array plat de 6 entiers [appelant ligne appelé nombre instructions octets]
   (vide sans comptes exacts)"
  edges [ ^edges ]
  "instructions du profileur lui-même (relevés, comptes), non comptées dans le total"
  overhead [ ^overhead ]
  "nombre exact d'activations de la fonction de ce nom (comptes exacts), ou nil"
  callsTo: aName [
    | n |
    edges isEmpty ifTrue: [^nil].
    n := 0.
    1 to: edges size by: 6 do: [:i | (self nameOf: (edges at: i + 2)) = aName ifTrue: [n := n + (edges at: i + 3)]].
    ^n
  ]
  "coût du plus long appel de chaque arc (un entier par arc ; 0 pour une activation)"
  maxima [ ^maxima ]
  "primitives par plus long appel décroissant : Associations nom -> instructions d'un seul appel
   (collectes déclenchées comprises : temps pendant lequel rien d'autre n'a tourné dans la VM ;
   comptes exacts seulement)"
  longestPrimitives [
    | d r |
    d := Dictionary new.
    1 to: maxima size do: [:i | | m name |
      m := maxima at: i.
      m > 0 ifTrue: [
        name := self nameOf: (edges at: (i - 1) * 6 + 3).
        m > (d at: name ifAbsent: [0]) ifTrue: [d at: name put: m]]].
    r := OrderedCollection new.
    d keysAndValuesDo: [:k :v | r add: k -> v].
    ^r asArray sort: [:a :b | a value >= b value]; yourself
  ]
  samples [ ^samples ]
  period [ ^period ]
  "instructions de la VM attribuées (premier événement)"
  total [ ^total ]
  value [ ^value ]
  value: v [ value := v ]
  cmd: aString [ cmd := aString ]
  objectAt: key [ ^(key > 0 and: [key <= objs size]) ifTrue: [objs at: key] ifFalse: [nil] ]
  "un processus n'est pas gardé par le profileur (il pourrait vivre trop longtemps) : sa clé
   désigne une étiquette #(#process nom identityHash)"
  isProcessTag: o [ ^o class == Array and: [o size = 3 and: [(o at: 1) == #process]] ]
  isKey: key process: aProcess [
    | o |
    o := self objectAt: key.
    ^(self isProcessTag: o) and: [(o at: 3) = aProcess identityHash]
  ]

  "--- noms"
  nameOf: key [ ^names at: key ifAbsent: [names at: key put: (self computeNameOf: key)] ]
  computeNameOf: key [
    | o |
    key = -6 ifTrue: [^'<processus principal>'].
    key = -7 ifTrue: [^'<idle>'].
    key = -1 ifTrue: [^'<GC mineure>'].
    key = -2 ifTrue: [^'<GC complète>'].
    key < 0 ifTrue: [^'<runtime ' , key printString , '>'].
    o := self objectAt: key.
    (self isProcessTag: o) ifTrue: [^'<processus ' , ((o at: 2) isNil ifTrue: [key printString] ifFalse: [(o at: 2) asString]) , '>'].
    (o isKindOf: CompiledMethod) ifFalse: [^'<?>'].
    o selector isNil ifTrue: [| h | h := self homeOf: o. ^'[] in ' , (h isNil ifTrue: ['?'] ifFalse: [self methodLabel: h key: (objs indexOf: h)])].
    ^self methodLabel: o key: key
  ]
  methodLabel: m key: key [
    | owner |
    owner := m methodClass.
    (m selector = #doit and: [owner == UndefinedObject or: [m source notNil and: [m selector = #doit]]])
      ifTrue: [^'doit ' , key printString].
    ^(owner isNil ifTrue: ['?'] ifFalse: [owner printString]) , '>>' , m selector
  ]
  "méthode qui contient le bloc aMethod (parmi les fonctions du profil, puis dans sa classe)"
  homeOf: aMethod [
    ^homes at: aMethod ifAbsent: [homes at: aMethod put: (self findHomeOf: aMethod)]
  ]
  findHomeOf: aMethod [
    | found c |
    found := objs detect: [:o | (o isKindOf: CompiledMethod) and: [o selector notNil and: [self method: o contains: aMethod]]] ifNone: [nil].
    found isNil ifFalse: [^found].
    c := aMethod methodClass.
    c isNil ifTrue: [^nil].
    c selectorsAndMethodsDo: [:s :m | (self method: m contains: aMethod) ifTrue: [^m]].
    ^nil
  ]
  method: m contains: aBlockMethod [
    m allLiteralsDo: [:l | l == aBlockMethod ifTrue: [^true]].
    ^false
  ]
  "méthode dont la source porte la fonction (elle-même, ou la méthode englobante d'un bloc)"
  sourceMethodOf: key [
    | o |
    o := self objectAt: key.
    (o isKindOf: CompiledMethod) ifFalse: [^nil].
    ^o selector isNil ifTrue: [self homeOf: o] ifFalse: [o]
  ]

  "--- données (callgrind) : sources = ProfileSources ou nil (lignes relatives aux méthodes)"
  data [ ^data ifNil: [data := self dataWithSources: sources] ]
  dataWithSources: aSources [
    | d n |
    d := ProfileData events: events.
    d cmd: cmd.
    n := events size.
    roots do: [:r | self addNode: r to: d sources: aSources n: n].
    self applyEdgesTo: d sources: aSources.
    ^d
  ]
  "comptes exacts : le nombre de chaque appel remplacé par le compte exact ; une primitive (coût
   exact) devient le coût propre de sa méthode, retiré de la ligne qui l'appelle (où les
   échantillons l'avaient rangé)"
  applyEdgesTo: d sources: aSources [
    | seen |
    seen := IdentitySet new.
    1 to: edges size by: 6 do: [:i | | caller callee call l cost |
      caller := d functionNamed: (self nameOf: (edges at: i)).
      caller isNil ifFalse: [
        callee := self functionKey: (edges at: i + 2) in: d sources: aSources.
        l := self fileLine: (edges at: i + 1) of: caller base: (self lineBaseOf: (self sourceMethodOf: (edges at: i))).
        call := caller callTo: callee line: l.
        (seen includes: call) ifFalse: [seen add: call. call setCount: 0].
        call addCount: (edges at: i + 3).
        cost := {edges at: i + 4. edges at: i + 5}.
        (cost anySatisfy: [:v | v > 0]) ifTrue: [
          call addCosts: cost.
          callee addSelf: cost line: callee line.
          self subtract: (caller subtractSelf: cost line: l) fromCallersOf: caller in: d]]]
  ]
  "ce que l'appelant n'a pas (méthode compilée par le JIT, échantillon rangé chez son appelant) :
   retiré des fonctions qui l'appellent, en remontant (chaque fonction une fois)"
  subtract: rest fromCallersOf: aFunction in: d [
    | todo seen f |
    todo := OrderedCollection with: aFunction.
    seen := IdentitySet new. seen add: aFunction.
    [(rest anySatisfy: [:v | v > 0]) and: [todo notEmpty]] whileTrue: [
      f := todo removeFirst.
      d functions do: [:g |
        ((seen includes: g) not and: [g calls anySatisfy: [:c | c callee == f]]) ifTrue: [
          seen add: g.
          g subtractRest: rest.
          todo add: g]]]
  ]
  functionKey: key in: d sources: aSources [ ^self functionFor: (ProfileNode key: key line: 0) in: d sources: aSources ]
  "clé d'une fonction des données (par son nom)"
  keyOfName: aName [ self data. ^keys at: aName ifAbsent: [nil] ]
  functionFor: node in: d sources: aSources [
    | m file start |
    keys isNil ifTrue: [keys := Dictionary new].
    keys at: (self nameOf: node key) put: node key.
    m := self sourceMethodOf: node key.
    m isNil
      ifTrue: [file := '<runtime>'. start := 0]
      ifFalse: [
        aSources isNil
          ifTrue: [file := self fileNameOf: m. start := 1]
          ifFalse: [file := aSources fileOf: m. start := aSources lineOf: m]].
    ^d function: (self nameOf: node key) file: file line: start
  ]
  fileNameOf: aMethod [
    | c |
    c := aMethod methodClass.
    (c isNil or: [aMethod selector = #doit]) ifTrue: [^'doits.st'].
    ^(c isMeta ifTrue: [c instanceClass name] ifFalse: [c name]) asString , '.st'
  ]
  "première ligne relative d'une méthode : 1 (en-tête), sauf un do-it chargé d'un fichier, dont
   les lignes sont celles du fichier"
  lineBaseOf: m [
    | ls b |
    (m isNil or: [m selector ~= #doit]) ifTrue: [^1].
    ls := m profileLines.
    ls isNil ifTrue: [^1].
    b := nil.
    2 to: ls size by: 2 do: [:i | b := b isNil ifTrue: [ls at: i] ifFalse: [b min: (ls at: i)]].
    ^b isNil ifTrue: [1] ifFalse: [b max: 1]
  ]
  fileLine: rel of: f base: b [ ^f line = 0 ifTrue: [0] ifFalse: [f line + ((rel - b) max: 0)] ]
  addNode: node to: d sources: aSources n: n [
    | f b |
    f := self functionFor: node in: d sources: aSources.
    b := self lineBaseOf: (self sourceMethodOf: node key).
    node selfLines keysAndValuesDo: [:l :c | f addSelf: c line: (self fileLine: l of: f base: b)].
    node children do: [:c | | g call |
      g := self functionFor: c in: d sources: aSources.
      call := f callTo: g line: (self fileLine: c line of: f base: b).
      call addCount: (c count max: 1).
      "un appel récursif (la fonction est déjà sur le chemin) : son coût est déjà compté par l'appel
       le plus externe"
      (self node: c hasAncestorKey: c key) ifFalse: [call addCosts: (c total: n)].
      self addNode: c to: d sources: aSources n: n]
  ]
  callgrindText [ ^self data callgrindText ]
  "écrit le profil au format callgrind dans aPath et les sources des méthodes profilées dans
   aPath , '.sources' (chemins absolus dans le fichier : KCachegrind les affiche annotées)"
  writeCallgrind: aPath [
    | path |
    path := Fs absolute: aPath.
    sources := ProfileSources for: self in: path , '.sources'.
    data := nil.
    sources write.
    Fs write: path with: (self dataWithSources: sources) callgrindText.
    ^path
  ]

  "--- rapport"
  percent: v [
    | p |
    total = 0 ifTrue: [^'  0.0 %'].
    p := v * 1000 // total.
    ^((p // 10) printString: 10) , '.' , (p \\ 10) printString , ' %'
  ]
  pad: s to: n [ ^s size >= n ifTrue: [s] ifFalse: [(String new: n - s size withAll: $ ) , s] ]
  "fonctions par coût propre décroissant : Associations nom -> coût"
  "fonctions par coût propre décroissant (primitives comprises) : Associations nom -> coût"
  selfCosts [
    ^(self data functions asArray collect: [:f | f name -> (f selfTotal at: 1)])
      sort: [:a :b | a value >= b value]; yourself
  ]
  reportString [ ^self reportTop: 20 threshold: 10 ]
  "top : nombre de fonctions ; threshold : pour mille du total en dessous duquel un nœud de l'arbre
   n'est pas montré"
  reportTop: top threshold: threshold [
    | s |
    s := WriteStream on: (String new: 1024).
    s nextPutAll: 'Profil : '; print: samples; nextPutAll: ' échantillons, '; print: total;
      nextPutAll: ' instructions (période '; print: period; nextPutAll: ')'; nl.
    s nextPutAll: 'Coût propre :'; nl.
    (self selfCosts copyFrom: 1 to: (top min: self selfCosts size)) do: [:a |
      a value > 0 ifTrue: [| c |
        s nextPutAll: (self pad: (self percent: a value) to: 9); nextPutAll: (self pad: a value printString to: 12).
        c := self callsTo: a key.
        s nextPutAll: (self pad: (c isNil ifTrue: [''] ifFalse: [c printString , ' x']) to: 11).
        s nextPutAll: '  '; nextPutAll: a key; nl]].
    self longestPrimitives isEmpty ifFalse: [
      s nextPutAll: 'Primitives les plus longues (un appel) :'; nl.
      (self longestPrimitives copyFrom: 1 to: (5 min: self longestPrimitives size)) do: [:a |
        s nextPutAll: (self pad: (self microsOf: a value) to: 9); nextPutAll: (self pad: a value printString to: 12);
          nextPutAll: '  '; nextPutAll: a key; nl]].
    s nextPutAll: 'Arbre :'; nl.
    roots do: [:r | self printNode: r on: s depth: 0 threshold: threshold].
    ^s contents
  ]
  "durée virtuelle d'un nombre d'instructions de la VM (100 par µs)"
  microsOf: n [
    n < 100000 ifTrue: [^(n // 100) printString , ' µs'].
    ^(n // 100000) printString , ' ms'
  ]
  printNode: node on: s depth: d threshold: threshold [
    | t |
    t := (node total: events size) at: 1.
    (total > 0 and: [t * 1000 // total < threshold]) ifTrue: [^self].
    s nextPutAll: (self pad: (self percent: t) to: 9); nextPutAll: '  '.
    d timesRepeat: [s nextPutAll: '  '].
    s nextPutAll: (self nameOf: node key).
    (node line > 0 and: [d > 0]) ifTrue: [s nextPutAll: ' (ligne '; print: node line; nextPutAll: ')'].
    s nl.
    (node children asArray sort: [:a :b | ((a total: 1) at: 1) >= ((b total: 1) at: 1)]; yourself)
      do: [:c | self printNode: c on: s depth: d + 1 threshold: threshold]
  ]
  printOn: aStream [ aStream nextPutAll: 'a ProfileResult ('; print: samples; nextPutAll: ' échantillons)' ]
]

"Sources des méthodes profilées, un fichier par classe (doits.st pour les do-its), pour que
 KCachegrind montre le code annoté : chaque méthode commence à une ligne connue"
Object subclass: ProfileSources [
  | result dir files starts texts |
  ProfileSources class >> for: aResult in: aDir [ ^self new setResult: aResult dir: aDir ]
  setResult: aResult dir: aDir [
    result := aResult. dir := aDir.
    files := IdentityDictionary new. starts := IdentityDictionary new. texts := Dictionary new.
    aResult roots do: [:r | r do: [:node | | m | m := aResult sourceMethodOf: node key. m isNil ifFalse: [self add: m]]]
  ]
  add: m [
    | name s |
    (starts includesKey: m) ifTrue: [^self].
    "sans source (do-it chargé d'un fichier, méthode d'amorçage) : pas de fichier"
    m source isNil ifTrue: [^self].
    name := result fileNameOf: m.
    s := texts at: name ifAbsent: [texts at: name put: (OrderedCollection with: '"' , name , ' : sources des méthodes profilées"')].
    s add: ''.
    starts at: m put: s size + 1.
    files at: m put: dir , '/' , name.
    (self headerOf: m) linesWithFinal do: [:l | s add: l]
  ]
  headerOf: m [
    | c |
    c := m methodClass.
    (c notNil and: [c isMeta]) ifTrue: [^c instanceClass name asString , ' class >> ' , m sourceString].
    ^m sourceString
  ]
  fileOf: m [ ^files at: m ifAbsent: [result fileNameOf: m] ]
  lineOf: m [ ^starts at: m ifAbsent: [1] ]
  dir [ ^dir ]
  fileNames [ ^texts keys asArray sort; yourself ]
  textOf: aName [
    | s |
    s := WriteStream on: (String new: 1024).
    (texts at: aName) do: [:l | s nextPutAll: l; nl].
    ^s contents
  ]
  write [
    (Fs exists: dir) ifFalse: [Fs mkdir: dir].
    texts keysDo: [:name | Fs write: dir , '/' , name with: (self textOf: name)]
  ]
]

BlockClosure extend [ method [ ^method ] ]
CompiledMethod extend [ profileLines [ ^lines ] ]

"Profileur par échantillonnage : Profiler spyOn: [ … ] → ProfileResult"
Object subclass: Profiler [
  "comptes exacts : la primitive échoue tant que l'invariant #noProfiler tient (chemins chauds
   spécialisés sans compte, 17-invariants.lisp) ; il est rompu, puis la primitive rappelée"
  Profiler class >> primStart: n counts: aBoolean [
    <primitive: #profilerStartCounts>
    (aBoolean == true and: [RuntimeInvariant holds: #noProfiler]) ifTrue: [
      (RuntimeInvariant named: #noProfiler) break: 'profileur : comptes exacts'.
      ^self primStart: n counts: aBoolean].
    ^self error: 'profiler unavailable here'
  ]
  Profiler class >> primStop [ <primitive: #profilerStop> ^self ]
  Profiler class >> primData [ <primitive: #profilerData> ^nil ]
  Profiler class >> isRunning [ <primitive: #profilerIsRunning> ^false ]
  "période d'échantillonnage en instructions de la VM (≈ 100 µs)"
  Profiler class >> defaultPeriod [ ^10000 ]
  Profiler class >> spyOn: aBlock [ ^self spyOn: aBlock period: self defaultPeriod ]
  "profil de tout ce qui s'exécute entre start et stop (tous les processus, une racine chacun)"
  Profiler class >> start [ ^self start: self defaultPeriod counts: true ]
  Profiler class >> start: n counts: aBoolean [
    self isRunning ifTrue: [^self error: 'profiler already running'].
    ^self primStart: n counts: aBoolean
  ]
  Profiler class >> stop [
    self isRunning ifFalse: [^self error: 'profiler not running'].
    self primStop.
    ^ProfileResult fromRaw: self primData block: nil process: nil
  ]
  Profiler class >> spyOn: aBlock period: n [ ^self spyOn: aBlock period: n counts: true ]
  "counts : nombre exact des appels et coût exact des primitives (le programme va plus lentement ;
   leur coût n'est pas compté)"
  Profiler class >> spyOn: aBlock period: n counts: aBoolean [
    | v r |
    self isRunning ifTrue: [^self error: 'profiler already running'].
    self primStart: n counts: aBoolean.
    [v := aBlock value] ensure: [self primStop].
    r := ProfileResult fromRaw: self primData block: aBlock process: Processor activeProcess.
    r value: v.
    ^r
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Character CompiledMethod Dictionary Fs IdentityDictionary IdentitySet Object
  OrderedCollection Processor RuntimeInvariant String UndefinedObject WriteStream"
