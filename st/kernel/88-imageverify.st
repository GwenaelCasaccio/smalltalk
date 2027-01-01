"Images préservées, étape 3 (épique #70, #74 ; docs/journal/migration-image.md) : vérificateur
 d'intégrité, réécriture d'une image lue (nouvelle image, original jamais touché, table des
 emplacements quand des objets bougent, hash d'identité recopiés), journal de migration (dans l'image
 et à côté), comparaison de deux images objet par objet, et import par le runtime (ImageLoader : le
 système continue dans le monde de l'image). Tout est lu par blocs d'octets : aucun objet de l'image
 n'est créé dans l'hôte, sauf par l'import."

"arrêt du vérificateur quand il a trouvé assez de problèmes (attrapée par verify)"
Error subclass: ImageVerifierDone [
]

"Vérificateur d'intégrité d'une image lue (ImageHeap) : chaque objet tient dans la section et a une
 méta possible, chaque pointeur désigne le début d'un objet, chaque instance a la forme de sa classe
 (format, champs fixes), chaque méthode un en-tête cohérent, chaque contexte une méthode et une pile
 dans ses bornes, chaque processus une pile ; symboles et globales uniques ; racines indispensables
 présentes, et de la classe attendue. Chaque problème a un message précis (adresse, oid, classe,
 champ). Le runtime refait à l'import les seuls contrôles qui gardent sa mémoire (88-image.lisp)."
Object subclass: ImageVerifier [
  | heap contract base limit starts classes problems max count formatIndex fixedIndex nameIndex thisIndex metaclassAddr nilAddr methodClass contextClass processClass symbolClass arrayClass byteArrayClass assocClass characterClass symbols methodFields contextFields processFields window wstart wend lastClass lastInfo |
  ImageVerifier class >> on: anImageHeap [ ^self new setHeap: anImageHeap ]
  setHeap: anImageHeap [
    heap := anImageHeap. contract := heap contract.
    base := heap base. limit := heap limit.
    max := 20
  ]
  "au plus n problèmes (20 par défaut)"
  maxProblems: n [ max := n ]
  heap [ ^heap ]
  problems [ ^problems ]
  objectCount [ ^count ]
  "liste des problèmes (vide : image saine)"
  verify [
    problems := OrderedCollection new.
    [self scanHeaders.
     problems isEmpty ifTrue: [self checkRoots].
     problems isEmpty ifTrue: [
       self checkObjects.
       self checkGlobals.
       self checkProcesses.
       self checkWeak]] on: ImageVerifierDone do: [:e | e return: nil].
    ^problems
  ]
  isValid [ ^self verify isEmpty ]
  "ImageFormatError avec le premier problème, sinon true"
  check [
    self verify.
    problems isEmpty ifFalse: [^ImageFormatError new signal: problems first].
    ^true
  ]
  problem: aString [
    problems add: aString.
    problems size >= max ifTrue: [ImageVerifierDone new signal]
  ]
  "--- description d'un objet dans un message"
  describe: a [
    | s |
    s := WriteStream on: (String new: 64).
    s nextPutAll: 'image: object at '; print: a.
    [s nextPutAll: ' (oid '; print: (heap oidAt: a); nextPutAll: ', '; nextPutAll: (self classNameOf: a); nextPut: $)]
      on: ImageFormatError do: [:e | e return: nil].
    ^s contents
  ]
  classNameOf: a [
    | c n |
    c := heap classAddressAt: a.
    n := self nameOfClassAt: c.
    ^n isNil ifTrue: ['an instance of an unnamed class'] ifFalse: ['an instance of ' , n]
  ]
  "nom d'une classe de l'image (métaclasse : « X class »), nil s'il ne se lit pas"
  nameOfClassAt: c [
    | w this |
    ((self isStart: c) and: [nameIndex notNil]) ifFalse: [^nil].
    (heap classAddressAt: c) = metaclassAddr ifTrue: [
      this := heap slotWordAt: c index: thisIndex.
      ((self isStart: this) and: [(heap classAddressAt: this) ~= metaclassAddr]) ifFalse: [^nil].
      ^(self nameOfClassAt: this) ifNotNil: [:n | n , ' class']].
    w := heap slotWordAt: c index: nameIndex.
    ((self isStart: w) and: [(heap formatAt: w) = 1]) ifFalse: [^nil].
    ^heap bytesAt: w
  ]
  "--- débuts des objets (un octet par mot de la section)"
  isStart: w [ ^(w bitAnd: 7) = 0 and: [w >= base and: [w < limit and: [(starts at: w - base // 8 + 1) = 1]]] ]
  isValue: w [ ^(w bitAnd: 1) = 1 or: [(w bitAnd: 7) = 2 or: [self isStart: w]]]
  "octets [a, a + n) dans la fenêtre (la section est lue par blocs de 1 Mio) : indice (1…) de a"
  window: a size: n [
    | s |
    (window notNil and: [a >= wstart and: [a + n <= wend]]) ifFalse: [
      s := heap bytesFrom: a size: ((n max: ImageSink blockSize) min: limit - a).
      "un ByteArray : at: y rend un entier (sans passer par Character)"
      window := ByteArray new: s size.
      window primReplaceFrom: 1 to: s size with: s startingAt: 1.
      wstart := a. wend := a + window size].
    ^a - wstart + 1
  ]
  "le travail par objet est dans une méthode à part (le JIT des méthodes la traduit ; la boucle,
   une seule activation, resterait interprétée)"
  scanHeaders [
    | a |
    starts := ByteArray new: limit - base // 8 + 1.
    count := 0.
    a := base.
    [a < limit] whileTrue: [a := self scanAt: a]
  ]
  "en-tête de l'objet en a : adresse du suivant (limit : la suite ne se lit pas)"
  scanAt: a [
    | k m f n w |
    a + 24 > limit ifTrue: [self problem: 'image: truncated object header at ' , a printString. ^limit].
    k := self window: a size: 24.
    m := window word64At: k + 16.
    f := m \\ 4.
    f = 3 ifTrue: [self problem: (self describe: a) , ': a free block among the objects'. ^limit].
    (m // 16) \\ 8 = 0 ifFalse: [self problem: (self describe: a) , ': collector bits in its header (mark, replaced or watched)'. ^limit].
    n := m // 256.
    w := f = 1 ifTrue: [n + 7 // 8] ifFalse: [n].
    a + 24 + (8 * w) > limit ifTrue: [self problem: (self describe: a) , ': its ' , n printString , ' slots go past the end of the objects'. ^limit].
    starts at: a - base // 8 + 1 put: 1.
    count := count + 1.
    ^a + 24 + (8 * w)
  ]
  "--- racines"
  root: aName [ ^heap rootNamed: aName ]
  checkRoots [
    | w |
    contract rootNames do: [:name |
      w := self root: name.
      w = 0
        ifTrue: [(contract isRequiredRoot: name) ifTrue: [self problem: 'image: required root ' , name , ' is missing']]
        ifFalse: [
          (contract isTransientRoot: name) ifTrue: [self problem: 'image: root ' , name , ' must be empty (state of a running system)'].
          (self isStart: w) ifFalse: [self problem: 'image: root ' , name , ' does not designate an object']]].
    problems isEmpty ifFalse: [^self].
    metaclassAddr := self root: 'cls-metaclass'.
    nilAddr := self root: 'st-nil'.
    formatIndex := (contract classField: 'format') + 1.
    fixedIndex := (contract classField: 'fixed') + 1.
    nameIndex := (contract classField: 'name') + 1.
    thisIndex := (contract classField: 'this') + 1.
    methodClass := self root: 'cls-method'.
    contextClass := self root: 'cls-context'.
    processClass := self root: 'cls-process'.
    symbolClass := self root: 'cls-symbol'.
    arrayClass := self root: 'cls-array'.
    byteArrayClass := self root: 'cls-bytearray'.
    assocClass := self root: 'cls-assoc'.
    characterClass := self root: 'cls-character'.
    methodFields := self fieldsOf: 'CompiledMethod' named: #('numArgs' 'numTemps' 'stackSize' 'literals' 'bytecodes' 'selector' 'primitive' 'methodClass').
    contextFields := self fieldsOf: 'Context' named: #('sender' 'pc' 'sp' 'method').
    processFields := self fieldsOf: 'Process' named: #('ctx' 'priority').
    {'st-nil' -> 'cls-undefined'. 'st-true' -> 'cls-true'. 'st-false' -> 'cls-false'. 'st-globals' -> 'cls-array'. 'st-chartab' -> 'cls-array'}
      do: [:a | (heap classAddressAt: (self root: a key)) = (self root: a value)
        ifFalse: [self problem: 'image: root ' , a key , ' is not an instance of ' , a value]].
    contract rootNames do: [:name | self checkClassRoot: name]
  ]
  "rangs (1…) des champs nommés d'une classe du contrat"
  fieldsOf: aClassName named: names [ ^names collect: [:f | heap indexOf: f in: aClassName] ]
  "une racine qui est une classe dans le système qui lit : une classe de même nom dans l'image"
  checkClassRoot: aName [
    | g live w n |
    w := self root: aName.
    w = 0 ifTrue: [^self].
    g := LispEnvironment runtime globalNamed: aName.
    (g isNil or: [g value = 0]) ifTrue: [^self].
    live := g object.
    (live isNil or: [live isClass not]) ifTrue: [^self].
    n := self nameOfClassAt: w.
    n = live name asString ifFalse: [
      self problem: 'image: root ' , aName , ' should be the class ' , live name , ', not ' , (n ifNil: ['an object that is not a class'])]
  ]
  "--- objets"
  "mot du champ i (à partir de 1) de l'objet dont l'en-tête est à l'indice k de la fenêtre"
  word: i at: k [ ^ImageWords wordIn: window at: k + 16 + (8 * i) ]
  checkObjects [
    | a |
    classes := ImageAddressTable new.
    symbols := Set new.
    a := base.
    [a < limit] whileTrue: [a := self checkObjectAt: a]
  ]
  "objet en a : adresse du suivant"
  checkObjectAt: a [
    | k m f n w c info b |
    k := self window: a size: 24.
    m := window word64At: k + 16.
    f := m \\ 4. n := m // 256.
    w := f = 1 ifTrue: [n + 7 // 8] ifFalse: [n].
    f = 0 ifTrue: [k := self window: a size: 24 + (8 * n)].
    c := window word64At: k.
    "la classe de l'objet précédent revient souvent : sans recherche"
    (c = lastClass and: [lastInfo notNil])
      ifTrue: [info := lastInfo]
      ifFalse: [info := self classInfoAt: c of: a. lastClass := c. lastInfo := info].
    info isNil ifFalse: [
      (info at: 1) = f ifFalse: [
        self problem: (self describe: a) , ': format ' , f printString , ', its class has format ' , (info at: 1) printString].
      (f = 0 and: [n < (info at: 2)]) ifTrue: [
        self problem: (self describe: a) , ': ' , n printString , ' fields, its class declares ' , (info at: 2) printString]].
    f = 0 ifTrue: [
      self checkFieldsOf: a at: k size: n.
      c = methodClass ifTrue: [self checkMethod: a at: k size: n].
      c = contextClass ifTrue: [self checkContext: a at: k size: n].
      c = processClass ifTrue: [self checkProcess: a at: k]].
    (c = symbolClass and: [f = 1]) ifTrue: [
      b := heap bytesAt: a.
      (symbols includes: b) ifTrue: [self problem: (self describe: a) , ': the symbol #' , b , ' appears twice'] ifFalse: [symbols add: b]].
    ^a + 24 + (8 * w)
  ]
  "champs de l'objet en a (en-tête à l'indice k de la fenêtre), en ligne (un envoi coûte des centaines
   d'instructions de la VM) : étiquette, puis début d'objet ; une méthode à part, plus courte, que le
   JIT traduit mieux que checkObjectAt: entier"
  checkFieldsOf: a at: k size: n [
    | p b x |
    1 to: n do: [:i |
      p := k + 16 + (8 * i).
      b := (window at: p) bitAnd: 7.
      b = 0
        ifTrue: [
          x := window word64At: p.
          (x >= base and: [x < limit and: [(starts at: x - base // 8 + 1) = 1]]) ifFalse: [
            self problem: (self describe: a) , ': field ' , i printString , ' does not designate an object']]
        ifFalse: [(b odd or: [b = 2]) ifFalse: [
          self problem: (self describe: a) , ': field ' , i printString , ' is not a valid immediate']]]
  ]
  "#(format champsFixes) de la classe à l'adresse c, nil (problème noté) si ce n'en est pas une"
  classInfoAt: c of: a [
    | info fmt fixed |
    (c isKindOf: SmallInteger) ifTrue: [info := classes at: c. info isNil ifFalse: [^info]].
    (self isStart: c) ifFalse: [self problem: (self describe: a) , ': its class word does not designate an object'. ^nil].
    "une classe a pour classe une métaclasse (instance de Metaclass) ; une métaclasse, Metaclass"
    (self isClassAddress: c) ifFalse: [
      self problem: (self describe: a) , ': its class (object at ' , c printString , ') is not a class'. ^nil].
    fmt := heap slotWordAt: c index: formatIndex.
    fixed := heap slotWordAt: c index: fixedIndex.
    ((ImageWords isSmallInteger: fmt) and: [ImageWords isSmallInteger: fixed]) ifFalse: [
      self problem: (self describe: c) , ': format or fixed fields are not integers'. ^nil].
    info := {ImageWords smallIntegerValue: fmt. ImageWords smallIntegerValue: fixed}.
    classes at: c put: info.
    ^info
  ]
  "classe d'une valeur (adresse de classe, 0 pour un immédiat)"
  classOfWord: w [ ^(self isStart: w) ifTrue: [heap classAddressAt: w] ifFalse: [0] ]
  isInteger: w atLeast: k [ ^(ImageWords isSmallInteger: w) and: [(ImageWords smallIntegerValue: w) >= k] ]
  "en-tête d'une méthode : les règles de son installation par le runtime (method-verify!, 22-verify)"
  checkMethod: a at: k size: n [
    | w |
    #(255 255 1000) keysAndValuesDo: [:j :top |
      w := self word: (methodFields at: j) at: k.
      ((self isInteger: w atLeast: 0) and: [(ImageWords smallIntegerValue: w) <= top]) ifFalse: [
        self problem: (self describe: a) , ': ' , (#('numArgs' 'numTemps' 'stackSize') at: j) , ' is not an integer from 0 to ' , top printString]].
    w := self word: (methodFields at: 7) at: k.
    (ImageWords isSmallInteger: w) ifFalse: [self problem: (self describe: a) , ': its primitive is not an integer'].
    w := self word: (methodFields at: 5) at: k.
    ((self isStart: w) and: [(heap formatAt: w) = 1 and: [(heap sizeAt: w) between: 1 and: 65535]])
      ifFalse: [self problem: (self describe: a) , ': its bytecodes are not 1 to 65535 bytes'].
    w := self word: (methodFields at: 4) at: k.
    (w = nilAddr or: [(self classOfWord: w) = arrayClass]) ifFalse: [self problem: (self describe: a) , ': its literals are not an Array'].
    w := self word: (methodFields at: 6) at: k.
    (w = nilAddr or: [(self classOfWord: w) = symbolClass]) ifFalse: [self problem: (self describe: a) , ': its selector is not a Symbol'].
    w := self word: (methodFields at: 8) at: k.
    (w = nilAddr or: [self isClassAddress: w]) ifFalse: [self problem: (self describe: a) , ': its methodClass is not a class']
  ]
  "classe ou métaclasse de l'image"
  isClassAddress: c [
    | cc |
    (self isStart: c) ifFalse: [^false].
    cc := heap classAddressAt: c.
    ^cc = metaclassAddr or: [(self isStart: cc) and: [(heap classAddressAt: cc) = metaclassAddr]]
  ]
  checkContext: a at: k size: n [
    | w |
    w := self word: (contextFields at: 1) at: k.
    (w = nilAddr or: [(self classOfWord: w) = contextClass]) ifFalse: [self problem: (self describe: a) , ': its sender is not a Context'].
    w := self word: (contextFields at: 4) at: k.
    (w = nilAddr or: [(self classOfWord: w) = methodClass]) ifFalse: [self problem: (self describe: a) , ': its method is not a CompiledMethod'].
    w := self word: (contextFields at: 2) at: k.
    (w = nilAddr or: [self isInteger: w atLeast: 0]) ifFalse: [self problem: (self describe: a) , ': its pc is not a natural integer'].
    w := self word: (contextFields at: 3) at: k.
    (w = nilAddr or: [(self isInteger: w atLeast: 0) and: [(ImageWords smallIntegerValue: w) <= n]])
      ifFalse: [self problem: (self describe: a) , ': its stack pointer is out of its ' , n printString , ' fields']
  ]
  checkProcess: a at: k [
    | w |
    w := self word: (processFields at: 1) at: k.
    (w = nilAddr or: [(self classOfWord: w) = contextClass]) ifFalse: [self problem: (self describe: a) , ': its context is not a Context'].
    w := self word: (processFields at: 2) at: k.
    (self isInteger: w atLeast: 0) ifFalse: [self problem: (self describe: a) , ': its priority is not a natural integer']
  ]
  "--- globales : Associations de clés Symbol uniques, puis nil jusqu'au bout"
  checkGlobals [
    | g n w names ended key |
    g := self root: 'st-globals'.
    n := heap sizeAt: g.
    names := Set new.
    ended := false.
    1 to: n do: [:i |
      w := heap slotWordAt: g index: i.
      w = nilAddr
        ifTrue: [ended := true]
        ifFalse: [
          ended ifTrue: [self problem: 'image: global ' , i printString , ' after the end of the globals'].
          (self classOfWord: w) = assocClass
            ifFalse: [self problem: 'image: global ' , i printString , ' is not an Association']
            ifTrue: [
              key := heap slotWordAt: w index: 1.
              (self classOfWord: key) = symbolClass
                ifFalse: [self problem: 'image: global ' , i printString , ' has no Symbol for its name']
                ifTrue: [
                  (names includes: (heap bytesAt: key))
                    ifTrue: [self problem: 'image: the global ' , (heap bytesAt: key) , ' is defined twice']
                    ifFalse: [names add: (heap bytesAt: key)]]]]].
    w := self root: 'st-chartab'.
    (heap sizeAt: w) = 256 ifFalse: [^self problem: 'image: the character table does not have 256 entries'].
    1 to: 256 do: [:i |
      (self classOfWord: (heap slotWordAt: w index: i)) = characterClass
        ifFalse: [self problem: 'image: entry ' , i printString , ' of the character table is not a Character']]
  ]
  "processus de l'ordonnanceur : des Process (ou nil)"
  checkProcesses [
    #('st-procs' 'st-ready') do: [:r | | t |
      t := self root: r.
      (t = 0 or: [processClass = 0]) ifFalse: [
        1 to: (heap sizeAt: t) do: [:i | | w |
          w := heap slotWordAt: t index: i.
          (w = nilAddr or: [(self classOfWord: w) = processClass]) ifFalse: [
            self problem: 'image: entry ' , i printString , ' of ' , r , ' is not a Process']]]]
  ]
  "cellules faibles : rang borné, cible morte (0) ou valeur de l'image"
  checkWeak [
    heap weakPairs do: [:p |
      ((p at: 1) < 16777216) ifFalse: [self problem: 'image: weak cell ' , (p at: 1) printString , ' is out of range'].
      ((p at: 2) = 0 or: [self isValue: (p at: 2)]) ifFalse: [
        self problem: 'image: weak cell ' , (p at: 1) printString , ' does not designate an object']]
  ]
]

"Journal de migration : une entrée par écriture (étapes appliquées, empreintes, versions avant et
 après), gardé dans l'image (section journal, entrées des écritures précédentes comprises) et à côté
 (fichier .journal, avec l'empreinte de l'image écrite)"
Object subclass: ImageJournal [
  | entries |
  ImageJournal class >> new [ ^self basicNew setEntries: OrderedCollection new ]
  ImageJournal class >> fromText: aString [
    | j |
    j := self new.
    (aString isNil or: [aString isEmpty]) ifTrue: [^j].
    (aString splitLines reject: [:l | l isEmpty]) do: [:l | j addLine: l].
    ^j
  ]
  ImageJournal class >> of: anImageFile [ ^self fromText: (anImageFile section: 'journal') ]
  "empreinte (32 octets) en hexadécimal"
  ImageJournal class >> hex: aString [
    | s d |
    s := WriteStream on: (String new: aString size * 2).
    aString do: [:ch |
      d := ch value printString: 16.
      d size = 1 ifTrue: [s nextPut: $0].
      s nextPutAll: d asLowercase].
    ^s contents
  ]
  setEntries: aCollection [ entries := aCollection ]
  "lignes (« mot valeur… »), dans l'ordre"
  entries [ ^entries ]
  addLine: aString [ entries add: aString ]
  add: aWord value: aString [ entries add: aWord , ' ' , aString ]
  "nombre d'écritures notées"
  migrationCount [ ^(entries select: [:l | l startsWith: 'migration ']) size ]
  "lignes d'un mot donné"
  linesAt: aWord [ ^(entries select: [:l | l startsWith: aWord , ' ']) collect: [:l | l copyFrom: aWord size + 2 to: l size] ]
  text [
    | s |
    s := WriteStream on: (String new: 256).
    entries do: [:l | s nextPutAll: l; nextPut: Character lf].
    ^s contents
  ]
  copy [ ^ImageJournal fromText: self text ]
]

"Réécriture d'une image lue (ImageHeap) en une image nouvelle au format courant : les objets dans
 l'ordre demandé (par défaut celui de la lecture : aucun ne bouge, la section est recopiée par blocs),
 sinon chacun reçoit une nouvelle adresse et chaque pointeur est réécrit par la table des emplacements
 (plages d'objets contigus qui bougent ensemble : #(ancienDébut ancienneFin nouveauDébut), triées) ;
 le hash d'identité (oid) de chaque objet est recopié. L'image écrite emporte le journal de l'ancienne
 plus une entrée ; l'original n'est jamais touché (fichier temporaire, puis renommage, jamais à la
 place de l'original)."
Object subclass: ImageRewriter [
  | heap order runs steps journal |
  ImageRewriter class >> on: anImageHeap [ ^self new setHeap: anImageHeap ]
  ImageRewriter class >> read: aPath [ ^self on: (ImageHeap read: aPath) ]
  setHeap: anImageHeap [ heap := anImageHeap. steps := OrderedCollection new ]
  heap [ ^heap ]
  "adresses des objets dans l'ordre de l'image à écrire (une permutation de celles de l'image lue)"
  order: aCollection [ order := aCollection asArray. runs := nil ]
  "étape appliquée, notée au journal"
  noteStep: aString [ steps add: aString ]
  "étapes notées (dans l'ordre)"
  steps [ ^steps ]
  "table des emplacements : plages triées par ancienne adresse (nil : aucun objet ne bouge)"
  runs [ self layout. ^runs ]
  layout [
    | next seen r moved |
    (order isNil or: [runs notNil]) ifTrue: [^self].
    order size = heap objectCount ifFalse: [^ImageFormatError new signal: 'image: the new order does not list every object once'].
    seen := ByteArray new: heap byteSize // 8 + 1.
    r := OrderedCollection new.
    next := ImageWriter base.
    moved := false.
    order do: [:a | | e |
      (heap rankOf: a) = 0 ifTrue: [^ImageFormatError new signal: 'image: no object at ' , a printString].
      (seen at: a - heap base // 8 + 1) = 0 ifFalse: [^ImageFormatError new signal: 'image: the object at ' , a printString , ' is listed twice'].
      seen at: a - heap base // 8 + 1 put: 1.
      e := heap after: a.
      (r notEmpty and: [(r last at: 2) = a and: [(r last at: 3) + a - (r last at: 1) = next]])
        ifTrue: [r last at: 2 put: e]
        ifFalse: [r add: {a. e. next}].
      a = next ifFalse: [moved := true].
      next := next + (e - a)].
    moved ifFalse: [order := nil. ^self].
    runs := (r asArray asSortedCollection: [:x :y | (x at: 1) <= (y at: 1)]) asArray
  ]
  "nombre d'objets écrits (sans réordonner : celui de l'en-tête, sans refaire l'index)"
  objectCount [ self layout. ^order isNil ifTrue: [heap image header integerAt: 'objects'] ifFalse: [order size] ]
  "nombre d'objets qui changent d'adresse"
  movedCount [
    | n |
    self layout.
    runs isNil ifTrue: [^0].
    n := 0.
    order do: [:a | (self relocate: a) = a ifFalse: [n := n + 1]].
    ^n
  ]
  "mot de l'image lue → mot de l'image écrite (plage trouvée par dichotomie)"
  relocate: w [
    | lo hi m r |
    (runs isNil or: [w = 0 or: [(w bitAnd: 7) ~= 0]]) ifTrue: [^w].
    lo := 1. hi := runs size.
    [lo <= hi] whileTrue: [
      m := lo + hi // 2. r := runs at: m.
      w < (r at: 1)
        ifTrue: [hi := m - 1]
        ifFalse: [w < (r at: 2) ifTrue: [^w - (r at: 1) + (r at: 3)] ifFalse: [lo := m + 1]]].
    ^ImageFormatError new signal: 'image: pointer to no object (' , w printString , ')'
  ]
  "--- écriture"
  imageFile [
    | src f roots weak |
    self layout.
    src := heap image.
    f := ImageFile new.
    self writeHeaderOf: f.
    f section: 'objects' put: (ImageSectionWriter size: self objectsSize writer: [:sink | self writeObjectsOn: sink]).
    roots := WriteStream on: (String new: self rootNamesToWrite size * 8).
    self rootNamesToWrite do: [:n | ImageWords put: (self rootWordNamed: n) on: roots].
    f section: 'roots' put: roots contents.
    weak := WriteStream on: (String new: 64).
    heap weakPairs do: [:p | ImageWords put: (p at: 1) on: weak. ImageWords put: (self relocate: (p at: 2)) on: weak].
    f section: 'weak' put: weak contents.
    "sections que cette version ne connaît pas : recopiées"
    src sectionNames do: [:n |
      (#('objects' 'roots' 'weak' 'journal') includes: n) ifFalse: [f section: n put: (src section: n)]].
    journal := self journalFor: src.
    f section: 'journal' put: journal text.
    ^f
  ]
  "en-tête de l'image écrite : adresse de base, nombre d'objets, version du schéma (changelog) gardée"
  writeHeaderOf: f [
    f header at: 'base' put: ImageWriter base printString.
    f header at: 'objects' put: self objectCount printString.
    (heap image header includesKey: 'schema') ifTrue: [f header at: 'schema' put: (heap image header at: 'schema')]
  ]
  objectsSize [ ^heap byteSize ]
  "racines de l'image écrite, dans l'ordre de son contrat"
  rootNamesToWrite [ ^heap contract rootNames ]
  rootWordNamed: aName [ ^self relocate: (heap rootNamed: aName) ]
  journalFor: src [
    | j |
    j := ImageJournal of: src.
    j add: 'migration' value: (j migrationCount + 1) printString.
    src source notNil ifTrue: [j add: 'from' value: (ImageJournal hex: (src source bytesAt: src source size - 32 size: 32))].
    j add: 'format' value: src header formatVersion printString , ' ' , ImageFile formatVersion printString.
    j add: 'contract' value: src header contractVersion printString , ' ' , ImageContract current version printString.
    (steps isEmpty ifTrue: [#('copy')] ifFalse: [steps]) do: [:s | j add: 'step' value: s].
    j add: 'objects' value: self objectCount printString , ' moved ' , self movedCount printString.
    ^j
  ]
  journal [ ^journal ]
  writeObjectsOn: aSink [
    | a b |
    runs isNil ifTrue: [
      a := heap base.
      [a < heap limit] whileTrue: [
        aSink nextPutAll: (heap bytesFrom: a size: (ImageSink blockSize min: heap limit - a)).
        a := a + ImageSink blockSize].
      ^self].
    b := ImageWordBuffer on: aSink.
    order do: [:x | self write: x on: b].
    b flush
  ]
  write: a on: b [
    | f n chunk |
    f := heap formatAt: a.
    n := heap slotWordsAt: a.
    chunk := heap bytesFrom: a size: 24 + (8 * n).
    b putWord: (self relocate: (ImageWords wordIn: chunk at: 1)).
    f = 0 ifFalse: [^b putBytesOf: (chunk copyFrom: 9 to: chunk size) size: chunk size - 8].
    b putBytesOf: (chunk copyFrom: 9 to: 24) size: 16.
    1 to: n do: [:i | | k |
      k := 17 + (8 * i).
      ((chunk at: k) value bitAnd: 7) = 0
        ifTrue: [b putWord: (self relocate: (ImageWords wordIn: chunk at: k))]
        ifFalse: [b putBytesOf: (chunk copyFrom: k to: k + 7) size: 8]]
  ]
  "écrit la nouvelle image (jamais à la place de celle lue ni d'une image existante) et son journal
   à côté (aPath , '.journal', avec l'empreinte de l'image écrite) ; rend aPath"
  writeTo: aPath [
    | src j d |
    src := heap image source.
    ((src isKindOf: ImageFileSource) and: [src path = aPath]) ifTrue: [
      ^ImageFormatError new signal: 'image: ' , aPath , ' is the image being read (the original is never replaced)'].
    self imageFile writeTo: aPath.
    d := ImageFileSource on: aPath.
    j := journal copy.
    j add: 'digest' value: (ImageJournal hex: (d bytesAt: d size - 32 size: 32)).
    ImageFile files write: aPath , '.journal' with: j text.
    ^aPath
  ]
]

"Comparaison de deux images lues, objet par objet par oid (hash d'identité recopié à la réécriture) :
 même classe (par son oid), même méta, mêmes champs (pointeurs : par l'oid de l'objet désigné ;
 immédiats et octets : égaux). Rend les oids des objets changés, absents de l'une ou de l'autre."
Object subclass: ImageComparison [
  | left right byOid changed onlyLeft onlyRight same |
  ImageComparison class >> of: aHeap with: anotherHeap [ ^self new setLeft: aHeap right: anotherHeap ]
  setLeft: a right: b [ left := a. right := b ]
  changed [ self compare. ^changed ]
  onlyLeft [ self compare. ^onlyLeft ]
  onlyRight [ self compare. ^onlyRight ]
  sameCount [ self compare. ^same ]
  isIdentical [ self compare. ^changed isEmpty and: [onlyLeft isEmpty and: [onlyRight isEmpty]] ]
  "oid → adresse dans l'image de droite"
  index: aHeap [
    | t |
    t := ImageAddressTable new.
    aHeap objectAddressesDo: [:a | t at: (aHeap oidAt: a) put: a].
    ^t
  ]
  compare [
    | b n |
    changed isNil ifFalse: [^self].
    changed := OrderedCollection new. onlyLeft := OrderedCollection new. onlyRight := OrderedCollection new.
    same := 0. n := 0.
    byOid := self index: right.
    left objectAddressesDo: [:a | | oid |
      oid := left oidAt: a.
      b := byOid at: oid.
      b isNil
        ifTrue: [onlyLeft add: oid]
        ifFalse: [
          n := n + 1.
          (self same: a and: b) ifTrue: [same := same + 1] ifFalse: [changed add: oid]]].
    "les objets de droite qui n'ont pas été rencontrés (seulement s'il y en a : une table de plus)"
    n = right objectCount ifTrue: [^self].
    byOid := self index: left.
    right objectAddressesDo: [:a | (byOid at: (right oidAt: a)) isNil ifTrue: [onlyRight add: (right oidAt: a)]]
  ]
  "oid de l'objet désigné, ou le mot d'un immédiat"
  key: w in: aHeap [ ^(w bitAnd: 7) = 0 ifTrue: [aHeap oidAt: w] ifFalse: [w] ]
  same: a and: b [
    | f n x y |
    (left metaAt: a) = (right metaAt: b) ifFalse: [^false].
    (left oidAt: (left classAddressAt: a)) = (right oidAt: (right classAddressAt: b)) ifFalse: [^false].
    f := left formatAt: a.
    n := left slotWordsAt: a.
    x := left bytesFrom: a + 24 size: 8 * n.
    y := right bytesFrom: b + 24 size: 8 * n.
    f = 0 ifFalse: [^x = y].
    x = y ifTrue: [
      "mêmes octets : seuls les pointeurs peuvent désigner des objets différents (adresses changées)"
      ^(1 to: n) allSatisfy: [:i | | k w |
        k := 8 * i - 7.
        ((x at: k) value bitAnd: 7) ~= 0 or: [
          w := ImageWords wordIn: x at: k.
          (left oidAt: w) = (right oidAt: w)]]].
    ^(1 to: n) allSatisfy: [:i | | k |
      k := 8 * i - 7.
      (self key: (ImageWords wordIn: x at: k) in: left) = (self key: (ImageWords wordIn: y at: k) in: right)]
  ]
]

"Image construite objet par objet (tests, fuzz, outils) : minimal donne la plus petite image saine
 pour le contrat courant (classes des racines indispensables avec leurs métaclasses et leurs noms,
 nil, true, false, table des caractères, globales) ; on y ajoute des objets, puis imageFile"
Object subclass: ImageBuilder [
  | contract next records byAddress roots oid symbols |
  ImageBuilder class >> new [ ^self basicNew setContract: ImageContract current ]
  ImageBuilder class >> minimal [ ^self new buildMinimal ]
  setContract: aContract [
    contract := aContract.
    next := ImageWriter base.
    records := OrderedCollection new.
    byAddress := Dictionary new.
    roots := Dictionary new.
    oid := 0
  ]
  contract [ ^contract ]
  "mot d'un SmallInteger"
  int: n [ ^ImageWords smallInteger: n ]
  "objet de n champs (format 0 : SmallInteger 0) ou de n octets (format 1) ; rend son adresse"
  allocate: n format: f [
    | a r |
    a := next.
    oid := oid + 1.
    r := {a. 0. f. n. f = 1 ifTrue: [String new: n] ifFalse: [Array new: n withAll: (self int: 0)]. oid}.
    records add: r.
    byAddress at: a put: r.
    next := next + 24 + (8 * (f = 1 ifTrue: [n + 7 // 8] ifFalse: [n])).
    ^a
  ]
  object: classAddress size: n [ | a | a := self allocate: n format: 0. self classOf: a put: classAddress. ^a ]
  object: classAddress fields: words [
    | a |
    a := self object: classAddress size: words size.
    words keysAndValuesDo: [:i :w | self at: a field: i put: w].
    ^a
  ]
  bytes: classAddress string: aString [
    | a |
    a := self allocate: aString size format: 1.
    self classOf: a put: classAddress.
    ((byAddress at: a) at: 5) primReplaceFrom: 1 to: aString size with: aString startingAt: 1.
    ^a
  ]
  classOf: a put: c [ (byAddress at: a) at: 2 put: c ]
  at: a field: i put: w [ ((byAddress at: a) at: 5) at: i put: w ]
  field: i of: a [ ^((byAddress at: a) at: 5) at: i ]
  sizeOf: a [ ^(byAddress at: a) at: 4 ]
  oidOf: a [ ^(byAddress at: a) at: 6 ]
  root: aName put: a [ roots at: aName put: a ]
  rootNamed: aName [ ^roots at: aName ifAbsent: [0] ]
  addresses [ ^records collect: [:r | r at: 1] ]
  "--- système minimal"
  buildMinimal [
    | live names cls meta sym nilA chars tab assocs glob slots f |
    slots := contract integerAt: 'class-slots'.
    names := OrderedCollection new.
    contract rootNames do: [:rn |
      ((contract isRequiredRoot: rn) and: [(rn startsWith: 'cls-')]) ifTrue: [
        live := (LispEnvironment runtime globalNamed: rn) object.
        names add: rn -> live name asString]].
    cls := Dictionary new. meta := Dictionary new. sym := Dictionary new.
    names do: [:a |
      cls at: a value put: (self allocate: slots format: 0).
      meta at: a value put: (self allocate: slots format: 0).
      sym at: a value put: (self allocate: a value size format: 1)].
    nilA := self allocate: 0 format: 0.
    roots at: 'st-nil' put: nilA.
    roots at: 'st-true' put: (self allocate: 0 format: 0).
    roots at: 'st-false' put: (self allocate: 0 format: 0).
    names do: [:a | roots at: a key put: (cls at: a value)].
    chars := (0 to: 255) collect: [:i | self allocate: 1 format: 0].
    tab := self allocate: 256 format: 0.
    assocs := names collect: [:a | self allocate: 2 format: 0].
    glob := self allocate: names size + 16 format: 0.
    roots at: 'st-chartab' put: tab.
    roots at: 'st-globals' put: glob.
    "classes : instances de leur métaclasse ; métaclasses : instances de Metaclass"
    names do: [:a | | c m l |
      c := cls at: a value. m := meta at: a value.
      self classOf: c put: m.
      self classOf: m put: (roots at: 'cls-metaclass').
      self classOf: (sym at: a value) put: (roots at: 'cls-symbol').
      ((byAddress at: (sym at: a value)) at: 5) primReplaceFrom: 1 to: a value size with: a value startingAt: 1.
      l := contract layoutOf: a value.
      f := l isNil ifTrue: [#(0 0)] ifFalse: [l].
      {c -> f. m -> {0. slots}} do: [:x |
        1 to: slots do: [:i | self at: x key field: i put: nilA].
        self at: x key field: (contract classField: 'format') + 1 put: (self int: (x value at: 1)).
        self at: x key field: (contract classField: 'fixed') + 1 put: (self int: (x value at: 2)).
        self at: x key field: (contract classField: 'mcount') + 1 put: (self int: 0)].
      self at: c field: (contract classField: 'superclass') + 1 put: (a value = 'Object' ifTrue: [nilA] ifFalse: [roots at: 'cls-object']).
      self at: c field: (contract classField: 'name') + 1 put: (sym at: a value).
      self at: m field: (contract classField: 'this') + 1 put: c].
    self classOf: nilA put: (roots at: 'cls-undefined').
    self classOf: (roots at: 'st-true') put: (roots at: 'cls-true').
    self classOf: (roots at: 'st-false') put: (roots at: 'cls-false').
    chars keysAndValuesDo: [:i :c |
      self classOf: c put: (roots at: 'cls-character').
      self at: c field: 1 put: (self int: i - 1).
      self at: tab field: i put: c].
    self classOf: tab put: (roots at: 'cls-array').
    names keysAndValuesDo: [:i :a | | x |
      x := assocs at: i.
      self classOf: x put: (roots at: 'cls-assoc').
      self at: x field: 1 put: (sym at: a value).
      self at: x field: 2 put: (cls at: a value).
      self at: glob field: i put: x].
    self classOf: glob put: (roots at: 'cls-array').
    names size + 1 to: names size + 16 do: [:i | self at: glob field: i put: nilA].
    symbols := Dictionary new.
    names do: [:a | symbols at: a value put: (sym at: a value)]
  ]
  "--- classes, méthodes et instances (images de test des migrations, après buildMinimal)"
  nilWord [ ^roots at: 'st-nil' ]
  classOf: a [ ^(byAddress at: a) at: 2 ]
  classField: aName [ ^(contract classField: aName) + 1 ]
  symbol: aString [
    ^symbols at: aString ifAbsent: [| a |
      a := self bytes: (roots at: 'cls-symbol') string: aString.
      symbols at: aString put: a.
      a]
  ]
  array: words [ ^self object: (roots at: 'cls-array') fields: words ]
  string: aString [ ^self bytes: (roots at: 'cls-string') string: aString ]
  "classe nouvelle (variables : toutes, héritées comprises), sa métaclasse et sa globale ; son adresse"
  defineClass: aName superclass: superclass ivars: names [
    | slots c m g i |
    slots := contract integerAt: 'class-slots'.
    c := self allocate: slots format: 0.
    m := self allocate: slots format: 0.
    self classOf: c put: m.
    self classOf: m put: (roots at: 'cls-metaclass').
    1 to: slots do: [:k | self at: c field: k put: self nilWord. self at: m field: k put: self nilWord].
    {c -> names size. m -> slots} do: [:x |
      self at: x key field: (self classField: 'format') put: (self int: 0).
      self at: x key field: (self classField: 'fixed') put: (self int: x value).
      self at: x key field: (self classField: 'mcount') put: (self int: 0)].
    self at: c field: (self classField: 'superclass') put: superclass.
    self at: c field: (self classField: 'name') put: (self symbol: aName).
    self at: c field: (self classField: 'ivars') put: (self array: (names collect: [:n | self symbol: n])).
    self at: m field: (self classField: 'superclass') put: (self classOf: superclass).
    self at: m field: (self classField: 'this') put: c.
    g := roots at: 'st-globals'.
    i := (1 to: (self sizeOf: g)) detect: [:k | (self field: k of: g) = self nilWord].
    self at: g field: i put: (self object: (roots at: 'cls-assoc') fields: {self symbol: aName. c}).
    ^c
  ]
  opcode: aName [ ^(((contract linesAt: 'opcode') detect: [:l | (l at: 3) = aName]) at: 2) asInteger ]
  methodField: aName [ ^((contract layoutOf: 'CompiledMethod') at: 3) indexOf: aName ]
  "méthode sans argument de la classe c : code (noms d'opcodes et octets d'opérandes), littéraux
   (mots) ; rangée dans la table de la classe (refaite) ; son adresse"
  method: aSelector in: c code: ops literals: words [
    | bytes m n pairs d cap |
    bytes := WriteStream on: (String new: 16).
    ops do: [:x | bytes nextPut: (Character value: (x isString ifTrue: [self opcode: x] ifFalse: [x]))].
    n := contract integerAt: 'method-slots'.
    m := self object: (roots at: 'cls-method') size: n.
    1 to: n do: [:k | self at: m field: k put: self nilWord].
    #('numArgs' 'numTemps' 'primitive') do: [:f | self at: m field: (self methodField: f) put: (self int: 0)].
    self at: m field: (self methodField: 'stackSize') put: (self int: 8).
    self at: m field: (self methodField: 'literals') put: (self array: words).
    self at: m field: (self methodField: 'bytecodes') put: (self bytes: (roots at: 'cls-bytearray') string: bytes contents).
    self at: m field: (self methodField: 'selector') put: (self symbol: aSelector).
    self at: m field: (self methodField: 'methodClass') put: c.
    pairs := OrderedCollection new.
    d := self field: (self classField: 'methods') of: c.
    d = self nilWord ifFalse: [
      1 to: (self sizeOf: d) by: 2 do: [:k | (self field: k of: d) = self nilWord ifFalse: [pairs add: {self field: k of: d. self field: k + 1 of: d}]]].
    pairs add: {self symbol: aSelector. m}.
    cap := 8.
    [pairs size * 2 > cap] whileTrue: [cap := cap * 2].
    d := self array: (Array new: cap * 2 withAll: self nilWord).
    pairs do: [:p | | i |
      i := (self oidOf: (p at: 1)) * 2654435769 // 8 \\ cap.
      [(self field: i * 2 + 1 of: d) = self nilWord] whileFalse: [i := i + 1 \\ cap].
      self at: d field: i * 2 + 1 put: (p at: 1).
      self at: d field: i * 2 + 2 put: (p at: 2)].
    self at: c field: (self classField: 'methods') put: d.
    self at: c field: (self classField: 'mcount') put: (self int: pairs size).
    ^m
  ]
  "--- image"
  objectsSize [ ^next - ImageWriter base ]
  writeObjectsOn: aSink [
    | b |
    b := ImageWordBuffer on: aSink.
    records do: [:r |
      b putWord: (r at: 2).
      b putWord: (r at: 6).
      b putWord: (r at: 4) * 256 + (r at: 3).
      (r at: 3) = 1
        ifTrue: [b putBytesOf: (r at: 5) size: (r at: 4)]
        ifFalse: [(r at: 5) do: [:w | b putWord: w]]].
    b flush
  ]
  imageFile [
    | f rs |
    f := ImageFile new.
    f header at: 'base' put: ImageWriter base printString.
    f header at: 'objects' put: records size printString.
    f section: 'objects' put: (ImageSectionWriter size: self objectsSize writer: [:sink | self writeObjectsOn: sink]).
    rs := WriteStream on: (String new: 1024).
    contract rootNames do: [:n | ImageWords put: (roots at: n ifAbsent: [0]) on: rs].
    f section: 'roots' put: rs contents.
    f section: 'weak' put: ''.
    ^f
  ]
  "octets de l'image (en mémoire)"
  contents [ ^self imageFile contents ]
]

"Import d'une image préservée dans le système en marche : lue, son contrat vérifié (celui du runtime :
 une image d'une autre version se migre d'abord), vérifiée (ImageVerifier), puis installée par le
 runtime (prim 360, 88-image.lisp) : ses objets remplacent le monde, ses processus reprennent ; le
 processus qui importe ne revient pas : un processus principal neuf du monde importé évalue le texte
 donné (installed:), dont la valeur finit l'évaluation en cours."
Object subclass: ImageLoader [
  "une image d'un contrat plus ancien d'une version est d'abord migrée (compatiblePath:, 88-imagezcommand.st)"
  ImageLoader class >> install: aPath thenEvaluate: aString [ ^self new install: (ImageFile read: (self compatiblePath: aPath)) thenEvaluate: aString ]
  "vérifiée seulement : nil si le runtime accepterait l'image, sinon la raison"
  ImageLoader class >> checkFile: aPath [ ^self new check: (ImageFile read: aPath) ]
  "dans le monde importé : évalue le texte donné à l'import"
  "premier démarrage de l'image importée : ses migrations différées (88-imagezsemantic.st), puis le texte"
  ImageLoader class >> installed: aString [
    ImageDeferred runPending.
    "méthodes optimisées avant l'écriture : réoptimisées en tâche de fond (démarrage à chaud)"
    Optimizer isRunning ifTrue: [Optimizer warmStart].
    ^Compiler evaluate: aString
  ]
  check: anImageFile [
    | objects |
    self verify: anImageFile.
    objects := self objectsOf: anImageFile.
    (self primInstall: objects roots: (anImageFile section: 'roots') weak: ((anImageFile section: 'weak') ifNil: ['']) source: nil) == true
      ifFalse: [^'image: the runtime refused the image'].
    ^nil
  ]
  "in its own method: the verifier and the heap it reads die with this context, before the objects
   section is read"
  verify: anImageFile [ (ImageVerifier on: (self heapOf: anImageFile)) check ]
  "the objects section, read in one string that becomes the new world in place (prim 360 relocates
   it where it is): it cannot be streamed, and it must fit next to the whole live heap. Nothing else
   read from the file is kept while it is allocated: the page cache of the source is dropped, and
   the section itself is read straight into its final string (ImageFileSource>>bigBytesAt:size:)"
  objectsOf: anImageFile [
    | objects |
    anImageFile source ifNotNil: [:s | s release].
    objects := anImageFile section: 'objects'.
    "a small section is read through the cache"
    anImageFile source ifNotNil: [:s | s release].
    ^objects
  ]
  heapOf: anImageFile [
    | c |
    c := anImageFile header contract.
    (c isNil or: [c version ~= ImageContract current version]) ifTrue: [
      ^ImageFormatError new signal: 'image: contract ' , (c ifNil: ['?'] ifNotNil: [:x | x version printString]) , ', this runtime has contract ' , ImageContract current version printString , ' (migrate the image first)'].
    (ImageContract current accepts: c) ifFalse: [^ImageFormatError new signal: 'image: its contract description differs from the runtime'].
    ^ImageHeap on: anImageFile contract: ImageContract current
  ]
  install: anImageFile thenEvaluate: aString [
    | objects |
    self verify: anImageFile.
    objects := self objectsOf: anImageFile.
    self primInstall: objects roots: (anImageFile section: 'roots') weak: ((anImageFile section: 'weak') ifNil: ['']) source: aString.
    ^ImageFormatError new signal: 'image: the runtime refused the image'
  ]
  "installe les objets (ne revient pas) ; source nil : contrôles du runtime seulement (true ou false)"
  primInstall: objects roots: roots weak: weak source: aString [ <primitive: #imageInstall> ^false ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Compiler Dictionary Error ImageAddressTable ImageContract ImageDeferred
  ImageFile ImageFileSource ImageFormatError ImageHeap ImageSectionWriter ImageSink ImageWordBuffer
  ImageWords ImageWriter LispEnvironment Object Optimizer OrderedCollection Set
  SmallInteger String WriteStream"
