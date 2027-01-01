"Migration des images préservées, étape 4 (épique #70) : changelog et opérations structurelles, en
 Smalltalk, sur les octets d'une image lue (ImageHeap) : rien n'est chargé ni exécuté de la cible.

 ImageEditor : modifications d'une image, écrites dans une image nouvelle (ImageRewriter : journal,
 sections, jamais à la place de l'original). Les objets gardent leur adresse ; un objet qui change de
 taille (instances d'une classe dont les variables changent) est recopié à la fin et sa place devient
 un ByteArray de même taille que plus rien ne désigne (rendu par la première collecte après l'import) ;
 chaque pointeur vers lui est réécrit (table des objets déplacés). Les objets nouveaux (symboles,
 tableaux, dictionnaires de méthodes) sont ajoutés à la fin, avec des oids neufs.

 ImageMigrationStep : une étape « vN → vN+1 » (préconditions, opérations, empreinte de son texte
 canonique, version produite, notée dans l'en-tête : clé schema) ; ImageChangelog : les étapes, appliquées
 à la suite, l'image vérifiée (ImageVerifier) après chacune."

"valeur d'un champ d'une instance de la cible, vue par une migration déclarée (shapeMigrations) : un
 objet de la cible reste opaque (seuls les immédiats, nil, true et false sortent comme valeurs)"
Object subclass: ImageValueRef [
  | word |
  ImageValueRef class >> word: w [ ^self new setWord: w ]
  setWord: w [ word := w ]
  word [ ^word ]
  = other [ ^(other isKindOf: ImageValueRef) and: [other word = word] ]
  hash [ ^word hash ]
  printOn: aStream [ aStream nextPutAll: 'ImageValueRef('; print: word; nextPut: $) ]
]

Error subclass: ImageMigrationError [
]

ImageRewriter subclass: ImageEditor [
  | contract base limit next nextOid patches bytePatches records forward fwdLo fwdHi roots schema nilAddr trueAddr falseAddr metaclassAddr symbolClass arrayClass stringClass methodClass byteArrayClass assocClass symbols metaclasses window wstart wend opLengths ivarOps targetContract activations |
  setHeap: anImageHeap [
    super setHeap: anImageHeap.
    contract := heap contract.
    base := heap base. limit := heap limit. next := limit.
    patches := Dictionary new. bytePatches := Dictionary new. records := Dictionary new.
    forward := Dictionary new. roots := Dictionary new.
    nilAddr := heap rootNamed: 'st-nil'. trueAddr := heap rootNamed: 'st-true'. falseAddr := heap rootNamed: 'st-false'.
    metaclassAddr := heap rootNamed: 'cls-metaclass'.
    symbolClass := heap rootNamed: 'cls-symbol'. arrayClass := heap rootNamed: 'cls-array'.
    stringClass := heap rootNamed: 'cls-string'. methodClass := heap rootNamed: 'cls-method'.
    byteArrayClass := heap rootNamed: 'cls-bytearray'. assocClass := heap rootNamed: 'cls-assoc'.
    schema := (heap image header includesKey: 'schema') ifTrue: [heap image header integerAt: 'schema'] ifFalse: [0]
  ]
  contract [ ^contract ]
  schema [ ^schema ]
  schema: n [ schema := n ]
  nilAddress [ ^nilAddr ]
  int: n [ ^ImageWords smallInteger: n ]
  fail: aString [ ^ImageMigrationError new signal: 'image: ' , aString ]

  "--- inventaire : un passage sur les en-têtes (oid le plus grand, métaclasses, symboles)"
  inventory [
    | a |
    symbols notNil ifTrue: [^self].
    symbols := Dictionary new. metaclasses := OrderedCollection new. nextOid := 0.
    a := base.
    [a < limit] whileTrue: [a := self inventoryAt: a].
    nextOid := nextOid + 1
  ]
  "octets [a, a + n) dans la fenêtre (ByteArray de 1 Mio au moins) : indice (1…) de a"
  window: a size: n [
    | s |
    (window notNil and: [a >= wstart and: [a + n <= wend]]) ifFalse: [
      s := heap bytesFrom: a size: ((n max: ImageSink blockSize) min: limit - a).
      window := ByteArray new: s size.
      window primReplaceFrom: 1 to: s size with: s startingAt: 1.
      wstart := a. wend := a + window size].
    ^a - wstart + 1
  ]
  inventoryAt: a [
    | k c o m n |
    k := self window: a size: 24.
    c := ImageWords wordIn: window at: k.
    o := ImageWords wordIn: window at: k + 8.
    m := ImageWords wordIn: window at: k + 16.
    o > nextOid ifTrue: [nextOid := o].
    c = metaclassAddr ifTrue: [metaclasses add: a].
    c = symbolClass ifTrue: [symbols at: (heap bytesAt: a) put: a].
    n := m // 256.
    ^a + 24 + (8 * (m \\ 4 = 1 ifTrue: [n + 7 // 8] ifFalse: [n]))
  ]
  "instances (adresses) des classes de aSet : un passage"
  instancesOf: aSet [
    | a found |
    found := OrderedCollection new.
    a := base.
    [a < limit] whileTrue: [a := self instanceAt: a of: aSet into: found].
    records keysAndValuesDo: [:x :r | (aSet includes: (r at: 1)) ifTrue: [found add: x]].
    ^found
  ]
  instanceAt: a of: aSet into: found [
    | k m n |
    k := self window: a size: 24.
    ((aSet includes: (ImageWords wordIn: window at: k)) and: [(forward includesKey: a) not]) ifTrue: [found add: a].
    m := ImageWords wordIn: window at: k + 16.
    n := m // 256.
    ^a + 24 + (8 * (m \\ 4 = 1 ifTrue: [n + 7 // 8] ifFalse: [n]))
  ]

  "--- lecture (modifications comprises) ; un objet déplacé se lit à sa nouvelle place"
  resolve: a [ ^forward at: a ifAbsent: [a] ]
  isNew: a [ ^a >= limit ]
  record: a [ ^records at: a ifAbsent: [self fail: 'no new object at ' , a printString] ]
  classOf: a0 [ | a | a := self resolve: a0. ^(self isNew: a) ifTrue: [(self record: a) at: 1] ifFalse: [heap classAddressAt: a] ]
  oidOf: a0 [ | a | a := self resolve: a0. ^(self isNew: a) ifTrue: [(self record: a) at: 2] ifFalse: [heap oidAt: a] ]
  metaOf: a0 [ | a | a := self resolve: a0. ^(self isNew: a) ifTrue: [(self record: a) at: 3] ifFalse: [heap metaAt: a] ]
  formatOf: a [ ^(self metaOf: a) \\ 4 ]
  sizeOf: a [ ^(self metaOf: a) // 256 ]
  field: i of: a0 [
    | a p |
    a := self resolve: a0.
    (self isNew: a) ifTrue: [^((self record: a) at: 4) at: i].
    p := patches at: a ifAbsent: [nil].
    (p notNil and: [p includesKey: i]) ifTrue: [^p at: i].
    ^heap slotWordAt: a index: i
  ]
  fieldsOf: a [ ^(1 to: (self sizeOf: a)) collect: [:i | self field: i of: a] ]
  bytesOf: a0 [
    | a |
    a := self resolve: a0.
    (self isNew: a) ifTrue: [^((self record: a) at: 4) copy].
    ^bytePatches at: a ifAbsent: [heap bytesAt: a]
  ]
  isPointer: w [ ^(w bitAnd: 7) = 0 and: [w ~= 0] ]
  stringOf: a [ ^((self isPointer: a) and: [(self formatOf: a) = 1]) ifTrue: [self bytesOf: a] ifFalse: [nil] ]

  "--- écriture"
  at: i of: a0 put: w [
    | a |
    a := self resolve: a0.
    (self isNew: a) ifTrue: [^((self record: a) at: 4) at: i put: w].
    (i between: 1 and: (heap sizeAt: a)) ifFalse: [^self fail: 'field ' , i printString , ' out of bounds at ' , a printString].
    (patches at: a ifAbsentPut: [Dictionary new]) at: i put: w
  ]
  bytesOf: a0 put: aString [
    | a |
    a := self resolve: a0.
    (self isNew: a) ifTrue: [^(self record: a) at: 4 put: aString].
    aString size = (heap sizeAt: a) ifFalse: [^self fail: 'the bytes of the object at ' , a printString , ' change size'].
    bytePatches at: a put: aString
  ]
  "objet nouveau : adresse ; fields : Array de mots (format 0) ou chaîne d'octets (format 1)"
  newObject: classAddress format: f contents: x frozen: aBoolean [
    | a n m |
    self inventory.
    a := next.
    n := f = 1 ifTrue: [x size] ifFalse: [x size].
    m := (n * 256) + f + (aBoolean ifTrue: [8] ifFalse: [0]).
    records at: a put: {classAddress. nextOid. m. f = 1 ifTrue: [x asString copy] ifFalse: [x asArray copy]}.
    nextOid := nextOid + 1.
    next := next + 24 + (8 * (f = 1 ifTrue: [n + 7 // 8] ifFalse: [n])).
    ^a
  ]
  newArray: words [ ^self newObject: arrayClass format: 0 contents: words frozen: true ]
  "recopie à la fin, avec d'autres champs (même classe, oid, bits gelé/utilisé/échappé) ; sa place
   devient un ByteArray de même taille"
  move: a0 fields: words [
    | a b r n |
    self inventory.
    a := self resolve: a0.
    b := next.
    records at: b put: {self classOf: a. self oidOf: a. words size * 256 + ((self metaOf: a) \\ 256). words asArray copy}.
    next := next + 24 + (8 * words size).
    (self isNew: a) ifTrue: [
      "objet déjà nouveau : sa place devient un ByteArray de même taille"
      r := self record: a.
      n := (r at: 3) \\ 4 = 1 ifTrue: [(r at: 4) size + 7 // 8 * 8] ifFalse: [8 * (r at: 4) size].
      r at: 1 put: byteArrayClass; at: 2 put: nextOid; at: 3 put: n * 256 + 1; at: 4 put: (String new: n).
      nextOid := nextOid + 1.
      forward keys do: [:k | (forward at: k) = a ifTrue: [forward at: k put: b]]].
    self forward: a0 to: b.
    a = a0 ifFalse: [self forward: a to: b].
    ^b
  ]
  forward: a to: b [
    forward at: a put: b.
    fwdLo isNil ifTrue: [fwdLo := a. fwdHi := a].
    fwdLo := fwdLo min: a. fwdHi := fwdHi max: a
  ]
  "racine par son nom ; une racine du contrat cible que l'image n'a pas (code traduit vers un
   contrat qui en ajoute une) est écrite vide, sauf si le runtime l'exige"
  rootNamed: aName [
    ^roots at: aName ifAbsent: [
      (contract rootNames includes: aName)
        ifTrue: [heap rootNamed: aName]
        ifFalse: [
          ((targetContract ifNil: [contract]) isRequiredRoot: aName) ifTrue: [^self fail: 'no root ' , aName , ' in the image'].
          0]]
  ]
  "les racines s'écrivent dans l'ordre du contrat cible (posées par leur nom à l'import)"
  rootNamesToWrite [ ^(targetContract ifNil: [contract]) rootNames ]
  root: aName put: w [
    (contract rootNames includes: aName) ifFalse: [^self fail: 'no root ' , aName].
    (contract isTransientRoot: aName) ifTrue: [^self fail: 'the root ' , aName , ' is transient (set by the runtime that imports)'].
    roots at: aName put: w
  ]

  "--- symboles, globales, classes"
  symbolNamed: aString [ self inventory. ^symbols at: aString asString ifAbsent: [nil] ]
  internSymbol: aString [
    | a |
    (self symbolNamed: aString) ifNotNil: [:s | ^s].
    a := self newObject: symbolClass format: 1 contents: aString asString frozen: true.
    symbols at: aString asString put: a.
    ^a
  ]
  "associations des globales (jusqu'au premier nil)"
  globalAssociations [
    | g out i w |
    g := self rootNamed: 'st-globals'.
    out := OrderedCollection new.
    i := 1.
    [i <= (self sizeOf: g) and: [(w := self field: i of: g) ~= nilAddr and: [self isPointer: w]]] whileTrue: [out add: w. i := i + 1].
    ^out
  ]
  globalAssociationNamed: aString [
    ^self globalAssociations detect: [:x | (self stringOf: (self field: 1 of: x)) = aString asString] ifNone: [nil]
  ]
  "valeur de la globale (adresse ou mot), nil si elle n'existe pas"
  globalNamed: aString [ ^(self globalAssociationNamed: aString) ifNotNil: [:x | self field: 2 of: x] ]
  "classe (ou métaclasse : « Foo class ») de ce nom"
  classNamed: aString [
    | s meta c |
    s := aString asString.
    meta := s endsWith: ' class'.
    meta ifTrue: [s := s copyFrom: 1 to: s size - 6].
    c := self globalNamed: s.
    (c notNil and: [self isClass: c]) ifFalse: [^self fail: 'no class ' , aString asString].
    ^meta ifTrue: [self classOf: c] ifFalse: [c]
  ]
  hasClassNamed: aString [ | c | c := self globalNamed: aString. ^c notNil and: [self isClass: c] ]
  isClass: c [ ^(self isPointer: c) and: [(self classOf: c) = metaclassAddr or: [(self classOf: (self classOf: c)) = metaclassAddr]] ]
  isMetaclass: c [ ^(self classOf: c) = metaclassAddr ]
  classField: aName [ ^(contract classField: aName) + 1 ]
  classField: aName of: c [ ^self field: (self classField: aName) of: c ]
  nameOf: c [
    (self isMetaclass: c) ifTrue: [^(self nameOf: (self classField: 'this' of: c)) , ' class'].
    ^(self stringOf: (self classField: 'name' of: c)) ifNil: ['?']
  ]
  superclassOf: c [ | s | s := self classField: 'superclass' of: c. ^s = nilAddr ifTrue: [nil] ifFalse: [s] ]
  fixedOf: c [ ^ImageWords smallIntegerValue: (self classField: 'fixed' of: c) ]
  ivarNamesOf: c [
    | a |
    a := self classField: 'ivars' of: c.
    a = nilAddr ifTrue: [^#()].
    ^(self fieldsOf: a) collect: [:w | self stringOf: w]
  ]
  "classes de l'image (pas les métaclasses)"
  allClasses [ self inventory. ^metaclasses collect: [:m | self classField: 'this' of: m] ]
  "sous-classes de c, à toute profondeur"
  allSubclassesOf: c [
    ^self allClasses select: [:x | | s |
      s := self superclassOf: x.
      [s notNil and: [s ~= c]] whileTrue: [s := self superclassOf: s].
      s = c]
  ]
  "forme fixée par le runtime (une ligne « class » du contrat)"
  isRuntimeShape: c [ ^(contract layoutOf: (self nameOf: c)) notNil ]

  "--- méthodes"
  methodField: aName [ ^heap indexOf: aName in: 'CompiledMethod' ]
  methodField: aName of: m [ ^self field: (self methodField: aName) of: m ]
  "#(sélecteur méthode) de la table de c"
  methodPairsOf: c [
    | d out |
    d := self classField: 'methods' of: c.
    out := OrderedCollection new.
    d = nilAddr ifTrue: [^out].
    1 to: (self sizeOf: d) by: 2 do: [:i | | s |
      s := self field: i of: d.
      s = nilAddr ifFalse: [out add: {s. self field: i + 1 of: d}]].
    ^out
  ]
  selectorNameOf: s [ ^self stringOf: s ]
  methodOf: c named: aSelector [
    ^((self methodPairsOf: c) detect: [:p | (self selectorNameOf: (p at: 1)) = aSelector asString] ifNone: [^nil]) at: 2
  ]
  "« Classe>>sélecteur » (« Classe class>>sélecteur ») : #(classe sélecteur méthode)"
  methodDesignated: aString [
    | i c sel m |
    i := (1 to: aString size - 1) detect: [:j | (aString at: j) = $> and: [(aString at: j + 1) = $>]] ifNone: [^self fail: 'not a method: ' , aString asString].
    c := self classNamed: (aString asString copyFrom: 1 to: i - 1).
    sel := aString asString copyFrom: i + 2 to: aString size.
    m := self methodOf: c named: sel.
    m isNil ifTrue: [^self fail: 'no method ' , aString asString].
    ^{c. sel. m}
  ]
  "la méthode et ses blocs (littéraux CompiledMethod, à toute profondeur)"
  codeOf: m [
    | out todo |
    out := OrderedCollection new. todo := OrderedCollection with: m.
    [todo isEmpty] whileFalse: [| x lits |
      x := todo removeFirst.
      (out includes: x) ifFalse: [
        out add: x.
        lits := self methodField: 'literals' of: x.
        lits = nilAddr ifFalse: [
          (self fieldsOf: lits) do: [:w | ((self isPointer: w) and: [(self classOf: w) = methodClass]) ifTrue: [todo add: w]]]]].
    ^out
  ]
  "table de méthodes neuve (adressage ouvert sur l'oid du sélecteur, capacité : puissance de deux, au
   plus à moitié pleine comme celles du runtime) ; pairs : #(sélecteur méthode)"
  methodTableFor: pairs [
    | cap d |
    cap := 8.
    [pairs size * 2 > cap] whileTrue: [cap := cap * 2].
    d := Array new: cap * 2 withAll: nilAddr.
    pairs do: [:p | | i |
      i := (self oidOf: (p at: 1)) * 2654435769 // 8 \\ cap.
      [(d at: i * 2 + 1) = nilAddr] whileFalse: [i := i + 1 \\ cap].
      d at: i * 2 + 1 put: (p at: 1).
      d at: i * 2 + 2 put: (p at: 2)].
    ^self newArray: d
  ]
  setMethods: pairs of: c [
    self at: (self classField: 'methods') of: c put: (self methodTableFor: pairs).
    self at: (self classField: 'mcount') of: c put: (self int: pairs size)
  ]
  "longueur de chaque instruction (opcode → 1 + opérandes)"
  opLengths [
    opLengths isNil ifTrue: [
      opLengths := Dictionary new.
      ivarOps := Dictionary new.
      (contract linesAt: 'opcode') do: [:l | | k |
        k := (l at: 4) asInteger.
        opLengths at: (l at: 2) asInteger put: 1 + (k = 3 ifTrue: [2] ifFalse: [k]).
        ivarOps at: (l at: 2) asInteger put: (l at: 3)]].
    ^opLengths
  ]
  "indices (0…) des variables d'instance lues ou écrites par le code de m (blocs compris)"
  ivarIndicesUsedBy: m [
    | used |
    used := Set new.
    (self codeOf: m) do: [:x | self bytecodesOf: x do: [:name :bytes :k |
      (name = 'PUSH_IVAR' or: [name = 'STORE_IVAR']) ifTrue: [used add: (bytes at: k + 1) value].
      (name = 'PUSH_IVAR_OF' or: [name = 'STORE_IVAR_OF']) ifTrue: [self fail: 'the method ' , (self describeMethod: m) , ' is an optimized version (instance variables of another object)']]].
    ^used
  ]
  bytecodesOf: m do: aBlock [
    | bytes k |
    bytes := self bytesOf: (self methodField: 'bytecodes' of: m).
    self opLengths.
    k := 1.
    [k <= bytes size] whileTrue: [| op |
      op := (bytes at: k) value.
      aBlock value: (ivarOps at: op ifAbsent: [self fail: 'unknown opcode ' , op printString]) value: bytes value: k.
      k := k + (opLengths at: op)]
  ]
  "réécrit les indices des variables d'instance du code de m (blocs compris) : map, de l'ancien indice
   (1…) au nouveau (0 : variable retirée, refus)"
  remapIvarsOf: m by: map [
    (self codeOf: m) do: [:x | | bytes changed b |
      b := self methodField: 'bytecodes' of: x.
      bytes := self bytesOf: b.
      changed := false.
      self bytecodesOf: x do: [:name :old :k |
        (name = 'PUSH_IVAR_OF' or: [name = 'STORE_IVAR_OF']) ifTrue: [self fail: 'the method ' , (self describeMethod: m) , ' is an optimized version (instance variables of another object)'].
        (name = 'PUSH_IVAR' or: [name = 'STORE_IVAR']) ifTrue: [| i j |
          i := (old at: k + 1) value + 1.
          j := i <= map size ifTrue: [map at: i] ifFalse: [i].
          j = 0 ifTrue: [self fail: 'the method ' , (self describeMethod: m) , ' uses a removed instance variable'].
          j > 256 ifTrue: [self fail: 'the method ' , (self describeMethod: m) , ': more than 256 instance variables'].
          j = i ifFalse: [bytes at: k + 1 put: (Character value: j - 1). changed := true]]].
      changed ifTrue: [self bytesOf: b put: bytes].
      self remapQuickOf: x by: map]
  ]
  "méthode rapide (champ primitive négatif, ligne « quick » du contrat) : lecteur ou écrivain d'une
   variable dont l'indice change"
  remapQuickOf: m by: map [
    | q p getter setter |
    q := (contract linesAt: 'quick') first.
    getter := (q at: 5) asInteger. setter := (q at: 7) asInteger.
    p := ImageWords smallIntegerValue: (self methodField: 'primitive' of: m).
    #(1 2) do: [:k | | top bottom i j |
      top := k = 1 ifTrue: [getter] ifFalse: [setter].
      bottom := k = 1 ifTrue: [setter] ifFalse: [(q at: 9) asInteger].
      (p <= top and: [p > bottom]) ifTrue: [
        i := top - p + 1.
        j := i <= map size ifTrue: [map at: i] ifFalse: [i].
        j = 0 ifTrue: [self fail: 'the method ' , (self describeMethod: m) , ' uses a removed instance variable'].
        j = i ifFalse: [self at: (self methodField: 'primitive') of: m put: (self int: top - (j - 1))].
        ^self]]
  ]
  describeMethod: m [
    | c |
    c := self methodField: 'methodClass' of: m.
    ^(((self isPointer: c) and: [self isClass: c]) ifTrue: [self nameOf: c] ifFalse: ['?']) , '>>' , ((self selectorNameOf: (self methodField: 'selector' of: m)) ifNil: ['?'])
  ]

  "--- opérations structurelles"
  "renomme une classe : son nom, la clé de sa liaison dans les globales (la même association), un
   symbole ajouté s'il n'existe pas"
  renameClass: oldName to: newName [
    | c a s |
    c := self classNamed: oldName.
    (self isMetaclass: c) ifTrue: [^self fail: 'a metaclass has no name of its own'].
    (self globalNamed: newName) notNil ifTrue: [^self fail: 'a global ' , newName asString , ' exists'].
    a := self globalAssociationNamed: oldName.
    s := self internSymbol: newName.
    self at: (self classField: 'name') of: c put: s.
    self at: 1 of: a put: s.
    self noteStep: 'rename class ' , oldName asString , ' ' , newName asString
  ]
  "nouvelle liste (complète, héritées comprises) des variables d'instance de la classe ; les champs de
   même nom sont gardés, les autres valent nil (ou ce que valuesBlock rend : les valeurs dans l'ordre
   des nouveaux champs, à partir des anciennes valeurs et des anciens noms) ; sous-classes, instances et
   code (indices des variables) suivent"
  reshape: c names: newNames values: valuesBlock [
    | old sup classes olds insts |
    (self isMetaclass: c) ifTrue: [^self fail: 'the instance variables of a metaclass do not change here'].
    (self isRuntimeShape: c) ifTrue: [^self fail: 'the runtime fixes the shape of ' , (self nameOf: c)].
    old := self ivarNamesOf: c.
    sup := self superclassOf: c.
    sup notNil ifTrue: [| inherited |
      inherited := self ivarNamesOf: sup.
      (newNames size >= inherited size and: [(newNames copyFrom: 1 to: inherited size) asArray = inherited asArray])
        ifFalse: [^self fail: 'the inherited instance variables of ' , (self nameOf: c) , ' do not change']].
    newNames asSet size = newNames size ifFalse: [^self fail: 'an instance variable is named twice'].
    classes := (OrderedCollection with: c) addAll: (self allSubclassesOf: c); yourself.
    olds := Dictionary new.
    classes do: [:x | | xOld xNew |
      (self isRuntimeShape: x) ifTrue: [^self fail: 'the runtime fixes the shape of ' , (self nameOf: x)].
      ((self classField: 'format' of: x) = (self int: 0)) ifFalse: [^self fail: (self nameOf: x) , ' does not hold pointers'].
      xOld := self ivarNamesOf: x.
      xNew := newNames asArray , (xOld copyFrom: old size + 1 to: xOld size) asArray.
      xNew asSet size = xNew size ifFalse: [^self fail: 'an instance variable of ' , (self nameOf: x) , ' would be named twice'].
      olds at: x put: xOld].
    "code d'abord (un refus n'a encore rien changé aux classes ni aux instances)"
    classes do: [:x | | xOld xNew map |
      xOld := olds at: x.
      xNew := newNames asArray , (xOld copyFrom: old size + 1 to: xOld size) asArray.
      map := xOld collect: [:n | xNew indexOf: n].
      (self methodPairsOf: x) do: [:p | self remapIvarsOf: (p at: 2) by: map]].
    insts := self instancesOf: classes asSet.
    classes do: [:x | | xNew |
      xNew := newNames asArray , ((olds at: x) copyFrom: old size + 1 to: (olds at: x) size) asArray.
      self at: (self classField: 'ivars') of: x put: (self newArray: (xNew collect: [:n | self internSymbol: n])).
      self at: (self classField: 'fixed') of: x put: (self int: xNew size)].
    insts do: [:a | | fields vals xOld |
      xOld := olds at: (self classOf: a).
      fields := self fieldsOf: a.
      vals := valuesBlock isNil
        ifTrue: [newNames collect: [:n | | i | i := old indexOf: n. i = 0 ifTrue: [nilAddr] ifFalse: [fields at: i]]]
        ifFalse: [valuesBlock value: (fields copyFrom: 1 to: old size) value: old value: newNames].
      self move: a fields: vals asArray , (fields copyFrom: old size + 1 to: fields size) asArray].
    self noteStep: 'shape ' , (self nameOf: c) , ' ' , (newNames inject: '' into: [:s :n | s isEmpty ifTrue: [n] ifFalse: [s , ' ' , n]]) , ' (' , insts size printString , ' instances)'
  ]
  addInstanceVariable: aName to: className at: position [
    | c names k |
    c := self classNamed: className.
    names := (self ivarNamesOf: c) asArray.
    (names includes: aName asString) ifTrue: [^self fail: (self nameOf: c) , ' has an instance variable ' , aName asString].
    k := position isNil ifTrue: [names size + 1] ifFalse: [position].
    (k between: ((self superclassOf: c) ifNil: [1] ifNotNil: [:s | (self ivarNamesOf: s) size + 1]) and: names size + 1)
      ifFalse: [^self fail: 'position ' , k printString , ' is not among the instance variables of ' , (self nameOf: c)].
    self reshape: c names: (names copyFrom: 1 to: k - 1) asArray , {aName asString} , (names copyFrom: k to: names size) asArray values: nil
  ]
  removeInstanceVariable: aName from: className [
    | c names |
    c := self classNamed: className.
    names := self ivarNamesOf: c.
    (names includes: aName asString) ifFalse: [^self fail: (self nameOf: c) , ' has no instance variable ' , aName asString].
    self reshape: c names: (names reject: [:n | n = aName asString]) asArray values: nil
  ]
  "renomme une variable d'instance (classe et sous-classes : noms seulement, aucune instance ne change)"
  renameInstanceVariable: oldName to: newName in: className [
    | c i |
    c := self classNamed: className.
    i := (self ivarNamesOf: c) indexOf: oldName asString.
    i = 0 ifTrue: [^self fail: (self nameOf: c) , ' has no instance variable ' , oldName asString].
    ((OrderedCollection with: c) addAll: (self allSubclassesOf: c); yourself) do: [:x | | names |
      names := (self ivarNamesOf: x) copy.
      (names includes: newName asString) ifTrue: [^self fail: (self nameOf: x) , ' has an instance variable ' , newName asString].
      names at: i put: newName asString.
      self at: (self classField: 'ivars') of: x put: (self newArray: (names collect: [:n | self internSymbol: n]))].
    self noteStep: 'rename ivar ' , (self nameOf: c) , ' ' , oldName asString , ' ' , newName asString
  ]
  "migrations de forme déclarées par la classe de l'hôte de même nom (shapeMigrations, docs/history.md) :
   chemin de la forme de l'image à celle de l'hôte ; les blocs voient les champs d'un objet de la cible
   comme des ImageValueRef opaques (seuls les immédiats, nil, true et false sont des valeurs)"
  migrateClass: className using: hostClass [
    | c migrator names |
    c := self classNamed: className.
    names := self ivarNamesOf: c.
    migrator := ShapeMigrator for: hostClass.
    (migrator canMigrate: names hash: nil) ifFalse: [^self fail: 'no declared migration of ' , className asString , ' from ' , names printString].
    migrator target = names asArray ifTrue: [^self].
    self reshape: c names: migrator target values: [:fields :old :new | | vals |
      vals := migrator migrate: (fields collect: [:w | self valueOf: w]) names: old hash: nil.
      vals collect: [:v | self wordOf: v]]
  ]
  valueOf: w [
    (ImageWords isSmallInteger: w) ifTrue: [^ImageWords smallIntegerValue: w].
    w = nilAddr ifTrue: [^nil]. w = trueAddr ifTrue: [^true]. w = falseAddr ifTrue: [^false].
    ^ImageValueRef word: w
  ]
  wordOf: v [
    v isNil ifTrue: [^nilAddr]. v == true ifTrue: [^trueAddr]. v == false ifTrue: [^falseAddr].
    (v isKindOf: ImageValueRef) ifTrue: [^v word].
    (v isKindOf: SmallInteger) ifTrue: [^self int: v].
    ^self fail: 'a migration made a value that is not in the image (' , v class name , ') : a semantic migration (step 7)'
  ]
  "remplace un littéral (et dans les blocs de la méthode) ; old, new : valeurs (ImageLiteral)"
  replaceLiteral: old with: new in: aDesignator [
    | m count |
    m := (self methodDesignated: aDesignator) at: 3.
    count := 0.
    (self codeOf: m) do: [:x | | lits |
      lits := self methodField: 'literals' of: x.
      lits = nilAddr ifFalse: [
        1 to: (self sizeOf: lits) do: [:i |
          (old matches: (self field: i of: lits) in: self) ifTrue: [
            self at: i of: lits put: (new wordIn: self).
            count := count + 1]]]].
    count = 0 ifTrue: [^self fail: 'no literal ' , old printString , ' in ' , aDesignator asString].
    self noteStep: 'replace literal ' , aDesignator asString
  ]
  "déplace une méthode vers une autre classe (sa table, la classe de la méthode et de ses blocs) ; les
   variables d'instance qu'elle lit doivent être les mêmes, aux mêmes places, dans l'autre classe"
  moveMethod: aDesignator to: className [
    | d from to m sel |
    d := self methodDesignated: aDesignator.
    from := d at: 1. sel := d at: 2. m := d at: 3.
    to := self classNamed: className.
    (self methodOf: to named: sel) notNil ifTrue: [^self fail: (self nameOf: to) , ' already has ' , sel].
    (self ivarIndicesUsedBy: m) do: [:i | | a b |
      a := self ivarNamesOf: from. b := self ivarNamesOf: to.
      (i + 1 <= b size and: [(a at: i + 1) = (b at: i + 1)])
        ifFalse: [^self fail: (self nameOf: to) , ' does not have the instance variable ' , (a at: i + 1) , ' at the same place']].
    self setMethods: ((self methodPairsOf: from) reject: [:p | (p at: 2) = m]) of: from.
    self setMethods: ((self methodPairsOf: to) add: {self methodField: 'selector' of: m. m}; yourself) of: to.
    (self codeOf: m) do: [:x | (self methodField: 'methodClass' of: x) = from ifTrue: [self at: (self methodField: 'methodClass') of: x put: to]].
    self noteStep: 'move method ' , aDesignator asString , ' ' , className asString
  ]
  removeMethod: aDesignator [
    | d |
    d := self methodDesignated: aDesignator.
    self setMethods: ((self methodPairsOf: (d at: 1)) reject: [:p | (p at: 2) = (d at: 3)]) of: (d at: 1).
    self noteStep: 'remove method ' , aDesignator asString
  ]
  "objet spécial (racine du contrat)"
  setRoot: aName to: aValue [
    self root: aName put: (aValue wordIn: self).
    self noteStep: 'set root ' , aName
  ]

  "--- écriture de l'image"
  layout [ ]
  objectCount [ ^(heap image header integerAt: 'objects') + records size ]
  "objets de l'image lue recopiés à la fin"
  movedCount [ ^(forward keys select: [:a | a < limit]) size ]
  objectsSize [ ^next - base ]
  relocate: w [
    (fwdLo isNil or: [w < fwdLo or: [w > fwdHi]]) ifTrue: [^w].
    ^forward at: w ifAbsent: [w]
  ]
  rootWordNamed: aName [ ^self relocate: (self rootNamed: aName) ]
  "contrat de l'image écrite : celui du runtime, sauf traduction vers un autre (translateCodeTo:) ; une
   image d'un autre contrat ne s'écrit qu'après la traduction de son code"
  writeHeaderOf: f [
    | c |
    c := targetContract ifNil: [contract].
    c text = ImageContract current text ifFalse: [
      (targetContract isNil and: [(ImageContract current accepts: c) not]) ifTrue: [^self fail: 'the image is compiled for another contract: translate its code first (translate code)'].
      f header at: 'contract' put: c version printString.
      f header at: 'contract-description' put: c text].
    super writeHeaderOf: f.
    f header at: 'schema' put: schema printString
  ]
  writeObjectsOn: aSink [
    | a b |
    self inventory.
    a := base.
    [a < limit] whileTrue: [a := self writeWindowFrom: a on: aSink].
    b := ImageWordBuffer on: aSink.
    (records keys asSortedCollection: [:x :y | x <= y]) do: [:x | self writeRecord: x on: b].
    b flush
  ]
  "objets entiers d'une fenêtre, réécrits sur place puis envoyés ; rend l'adresse du suivant"
  writeWindowFrom: a on: aSink [
    | k p e s |
    k := self window: a size: 24.
    window := window copyFrom: k to: window size. wstart := a. wend := a + window size.
    p := a.
    [p + 24 <= wend and: [(e := self endAt: p) <= wend]] whileTrue: [self patchAt: p. p := e].
    p = a ifTrue: [
      "objet plus grand que la fenêtre"
      window := nil. self window: a size: (self endAt: a) - a.
      self patchAt: a. p := self endAt: a].
    s := String new: p - a.
    s primReplaceFrom: 1 to: s size with: window startingAt: 1.
    aSink nextPutAll: s.
    window := nil.
    ^p
  ]
  endAt: p [ | m n | m := ImageWords wordIn: window at: p - wstart + 17. n := m // 256. ^p + 24 + (8 * (m \\ 4 = 1 ifTrue: [n + 7 // 8] ifFalse: [n])) ]
  put: w at: k [ window word64At: k put: (w < 0 ifTrue: [ImageWords two64 + w] ifFalse: [w]) ]
  patchAt: a [
    | k m f n p bp |
    k := a - wstart + 1.
    m := ImageWords wordIn: window at: k + 16.
    f := m \\ 4. n := m // 256.
    (fwdLo notNil and: [a >= fwdLo and: [a <= fwdHi and: [forward includesKey: a]]]) ifTrue: [
      "place d'un objet déplacé : un ByteArray de même taille"
      self put: byteArrayClass at: k.
      self put: nextOid at: k + 8. nextOid := nextOid + 1.
      self put: (8 * (f = 1 ifTrue: [n + 7 // 8] ifFalse: [n])) * 256 + 1 at: k + 16.
      k + 24 to: k + 23 + (8 * (f = 1 ifTrue: [n + 7 // 8] ifFalse: [n])) do: [:i | window at: i put: 0].
      ^self].
    fwdLo notNil ifTrue: [self forwardWordAt: k].
    f = 1 ifTrue: [
      bp := bytePatches at: a ifAbsent: [nil].
      bp notNil ifTrue: [window primReplaceFrom: k + 24 to: k + 23 + bp size with: bp startingAt: 1].
      ^self].
    f = 0 ifFalse: [^self].
    fwdLo notNil ifTrue: [1 to: n do: [:i | self forwardWordAt: k + 16 + (8 * i)]].
    p := patches at: a ifAbsent: [nil].
    p notNil ifTrue: [p keysAndValuesDo: [:i :w | self put: (self relocate: w) at: k + 16 + (8 * i)]]
  ]
  forwardWordAt: j [
    | w |
    ((window at: j) bitAnd: 7) = 0 ifFalse: [^self].
    w := ImageWords wordIn: window at: j.
    (w >= fwdLo and: [w <= fwdHi]) ifFalse: [^self].
    (forward includesKey: w) ifTrue: [self put: (forward at: w) at: j]
  ]
  writeRecord: a on: b [
    | r f |
    r := records at: a.
    b putWord: (self relocate: (r at: 1)).
    b putWord: (r at: 2).
    b putWord: (r at: 3).
    f := (r at: 3) \\ 4.
    f = 1 ifTrue: [^b putBytesOf: (r at: 4) size: (r at: 4) size].
    "mots bruts (format 2) : jamais des pointeurs"
    f = 2 ifTrue: [^(r at: 4) do: [:w | b putWord: w]].
    (r at: 4) do: [:w | b putWord: (self relocate: w)]
  ]
]

"valeur d'une opération (littéral remplacé, racine) : immédiat, nil/true/false, symbole, chaîne,
 globale (@Nom : la liaison dans un littéral, la valeur pour une racine)"
Object subclass: ImageLiteral [
  | kind value |
  ImageLiteral class >> kind: k value: v [ ^self new setKind: k value: v ]
  ImageLiteral class >> from: x [
    x isNil ifTrue: [^self kind: #nil value: nil].
    x == true ifTrue: [^self kind: #true value: nil].
    x == false ifTrue: [^self kind: #false value: nil].
    (x isKindOf: Integer) ifTrue: [^self kind: #integer value: x].
    (x isKindOf: Symbol) ifTrue: [^self kind: #symbol value: x asString].
    (x isKindOf: String) ifTrue: [^self kind: #string value: x].
    (x isKindOf: ImageLiteral) ifTrue: [^x].
    ^ImageMigrationError new signal: 'image: not a value of a migration step: ' , x printString
  ]
  ImageLiteral class >> global: aName [ ^self kind: #global value: aName asString ]
  setKind: k value: v [ kind := k. value := v ]
  kind [ ^kind ]
  value [ ^value ]
  = other [ ^(other isKindOf: ImageLiteral) and: [other kind = kind and: [other value = value]] ]
  hash [ ^kind hash bitXor: value hash ]
  "écriture canonique (texte des étapes)"
  printOn: aStream [
    kind = #nil ifTrue: [^aStream nextPutAll: 'nil'].
    kind = #true ifTrue: [^aStream nextPutAll: 'true'].
    kind = #false ifTrue: [^aStream nextPutAll: 'false'].
    kind = #integer ifTrue: [^aStream print: value].
    kind = #symbol ifTrue: [^aStream nextPut: $#; nextPutAll: value].
    kind = #global ifTrue: [^aStream nextPut: $@; nextPutAll: value].
    aStream nextPut: $'.
    value do: [:c | c = $' ifTrue: [aStream nextPut: $']. aStream nextPut: c].
    aStream nextPut: $'
  ]
  "ce littéral est-il le mot w de l'image ?"
  matches: w in: anEditor [
    kind = #integer ifTrue: [^(ImageWords isSmallInteger: w) and: [(ImageWords smallIntegerValue: w) = value]].
    (kind = #nil or: [kind = #true or: [kind = #false]]) ifTrue: [^w = (self wordIn: anEditor)].
    (anEditor isPointer: w) ifFalse: [^false].
    kind = #symbol ifTrue: [^w = (anEditor symbolNamed: value)].
    kind = #global ifTrue: [^w = (anEditor globalAssociationNamed: value)].
    ^(anEditor classOf: w) = (anEditor rootNamed: 'cls-string') and: [(anEditor bytesOf: w) = value]
  ]
  "mot de l'image pour ce littéral (créé s'il le faut : symbole, chaîne gelée)"
  wordIn: anEditor [
    kind = #nil ifTrue: [^anEditor rootNamed: 'st-nil'].
    kind = #true ifTrue: [^anEditor rootNamed: 'st-true'].
    kind = #false ifTrue: [^anEditor rootNamed: 'st-false'].
    kind = #integer ifTrue: [
      (value between: SmallInteger minVal and: SmallInteger maxVal) ifFalse: [^anEditor fail: 'not a SmallInteger: ' , value printString].
      ^anEditor int: value].
    kind = #symbol ifTrue: [^anEditor internSymbol: value].
    kind = #global ifTrue: [^(anEditor globalAssociationNamed: value) ifNil: [anEditor fail: 'no global ' , value]].
    ^anEditor newObject: (anEditor rootNamed: 'cls-string') format: 1 contents: value frozen: true
  ]
  "valeur d'une globale (racine), pas sa liaison"
  valueWordIn: anEditor [
    kind = #global ifTrue: [^(anEditor globalNamed: value) ifNil: [anEditor fail: 'no global ' , value]].
    ^self wordIn: anEditor
  ]
]

"Une étape de migration « from → to » : préconditions, puis opérations, dans un texte (une par ligne ;
 « -- » commente) ; l'empreinte (SHA-256 du texte canonique) la désigne dans le journal :
   step 1 2 nom
   require class Point ivars x y
   require method Point>>x
   require absent class Point3
   rename class Point Point2
   add ivar Point2 z [at 3]
   remove ivar Point2 y
   rename ivar Point2 x abscissa
   migrate class Point2            (shapeMigrations de la classe de l'hôte de même nom)
   replace literal Point2>>x 3 4   (valeurs : 42 #sym 'texte' nil true false @Global)
   move method Point2>>x Object
   remove method Point2>>x
   set root low-space-sem @Foo
   translate code                  (bytecodes du contrat de l'image à celui du runtime)
   recompile class Point2          (depuis les sources, par le compilateur de l'hôte)
   recompile method Point2>>x
   add method Point2 'norm ^x * x'  (compilée par le compilateur de l'hôte, ajoutée ou remplacée)
   rehash collections              (tables de hachage pour la fonction du runtime ; étape 7)
   simulate instances Cache rebuild (code de l'image simulé sur chaque instance)
   simulate class Cache reset
   defer instances Cache rebuild caches (au premier démarrage, avec suivi)
   defer class Cache reset reset"
Object subclass: ImageMigrationStep [
  | from to name requires operations |
  ImageMigrationStep class >> from: a to: b name: aString [ ^self new setFrom: a to: b name: aString ]
  ImageMigrationStep class >> fromText: aString [ ^(ImageChangelog fromText: aString) steps first ]
  setFrom: a to: b name: aString [
    (a isKindOf: Integer) & (b isKindOf: Integer) ifFalse: [^ImageMigrationError new signal: 'image: a step goes from a version to another (integers)'].
    b > a ifFalse: [^ImageMigrationError new signal: 'image: a step goes to a later version (' , a printString , ' -> ' , b printString , ')'].
    from := a. to := b. name := aString.
    requires := OrderedCollection new. operations := OrderedCollection new
  ]
  from [ ^from ]
  to [ ^to ]
  name [ ^name ]
  requires [ ^requires ]
  operations [ ^operations ]
  "une ligne (tokens : mots, entiers, 'chaînes', #symboles, @globales, nil, true, false)"
  addLine: tokens [
    tokens isEmpty ifTrue: [^self].
    ((tokens at: 1) = 'require' ifTrue: [requires] ifFalse: [operations]) add: tokens asArray.
    self checkLine: tokens asArray
  ]
  checkLine: t [
    | shapes ok |
    shapes := #(#('require' 'class' 3) #('require' 'absent' 4) #('require' 'method' 3) #('require' 'root' 3) #('rename' 'class' 4) #('add' 'ivar' 4) #('remove' 'ivar' 4) #('rename' 'ivar' 5) #('migrate' 'class' 3) #('replace' 'literal' 5) #('move' 'method' 4) #('remove' 'method' 3) #('set' 'root' 4) #('add' 'method' 4) #('recompile' 'class' 3) #('recompile' 'method' 3) #('translate' 'code' 2) #('rehash' 'collections' 2) #('simulate' 'instances' 4) #('simulate' 'class' 4) #('defer' 'instances' 5) #('defer' 'class' 5)).
    ok := shapes anySatisfy: [:s | t size >= (s at: 3) and: [(t at: 1) = (s at: 1) and: [(t at: 2) = (s at: 2)]]].
    ok ifFalse: [^ImageMigrationError new signal: 'image: unknown step line: ' , (ImageChangelog lineText: t)]
  ]
  "texte canonique (une ligne par instruction)"
  text [
    | s |
    s := WriteStream on: (String new: 256).
    s nextPutAll: 'step '; print: from; space; print: to.
    name isNil ifFalse: [s space; nextPutAll: name].
    s nl.
    requires , operations do: [:t | s nextPutAll: (ImageChangelog lineText: t); nl].
    ^s contents
  ]
  digest [ ^Sha256 hexDigestOf: self text ]
  printOn: aStream [ aStream nextPutAll: 'ImageMigrationStep('; print: from; nextPutAll: ' -> '; print: to; nextPut: $) ]

  "préconditions (toutes vérifiées avant toute opération) : la liste des échecs"
  failuresOn: anEditor [
    | out |
    out := OrderedCollection new.
    anEditor schema = from ifFalse: [out add: 'the image is at version ' , anEditor schema printString , ', the step starts at ' , from printString].
    requires do: [:t | (self require: t on: anEditor) ifNotNil: [:m | out add: m]].
    ^out
  ]
  require: t on: e [
    (t at: 2) = 'class' ifTrue: [| c |
      (e hasClassNamed: (t at: 3)) ifFalse: [^'no class ' , (t at: 3)].
      (t size >= 4 and: [(t at: 4) = 'ivars']) ifTrue: [
        c := e classNamed: (t at: 3).
        (e ivarNamesOf: c) asArray = (t copyFrom: 5 to: t size) asArray ifFalse: [
          ^(t at: 3) , ' has the instance variables ' , (e ivarNamesOf: c) asArray printString]].
      ^nil].
    (t at: 2) = 'absent' ifTrue: [^(e globalNamed: (t at: 4)) isNil ifTrue: [nil] ifFalse: ['a global ' , (t at: 4) , ' exists']].
    (t at: 2) = 'method' ifTrue: [^[e methodDesignated: (t at: 3). nil] on: ImageMigrationError do: [:x | x return: x messageText]].
    (t at: 2) = 'root' ifTrue: [^(e rootNamed: (t at: 3)) = 0 ifTrue: ['the root ' , (t at: 3) , ' is empty'] ifFalse: [nil]].
    ^'unknown precondition'
  ]
  "applique l'étape à l'éditeur (préconditions d'abord : une seule qui manque, rien n'est fait) ;
   hostClasses : nom → classe de l'hôte dont les migrations déclarées servent (migrate class)"
  applyTo: anEditor [ ^self applyTo: anEditor hostClasses: Dictionary new ]
  applyTo: anEditor hostClasses: aDictionary [
    | f |
    f := self failuresOn: anEditor.
    f isEmpty ifFalse: [^ImageMigrationError new signal: 'image: step ' , from printString , ' -> ' , to printString , ': ' , f first].
    operations do: [:t | self apply: t to: anEditor hostClasses: aDictionary].
    anEditor schema: to.
    anEditor noteStep: 'changelog ' , from printString , ' ' , to printString , ' ' , self digest , (name isNil ifTrue: [''] ifFalse: [' ' , name]).
    ^anEditor
  ]
  apply: t to: e hostClasses: aDictionary [
    | op |
    op := (t at: 1) , ' ' , (t at: 2).
    op = 'rename class' ifTrue: [^e renameClass: (t at: 3) to: (t at: 4)].
    op = 'add ivar' ifTrue: [^e addInstanceVariable: (t at: 4) to: (t at: 3) at: ((t size >= 6 and: [(t at: 5) = 'at']) ifTrue: [t at: 6] ifFalse: [nil])].
    op = 'remove ivar' ifTrue: [^e removeInstanceVariable: (t at: 4) from: (t at: 3)].
    op = 'rename ivar' ifTrue: [^e renameInstanceVariable: (t at: 4) to: (t at: 5) in: (t at: 3)].
    op = 'migrate class' ifTrue: [^e migrateClass: (t at: 3) using: (aDictionary at: (t at: 3) ifAbsent: [
      ^ImageMigrationError new signal: 'image: no class ' , (t at: 3) , ' given for its declared migrations (hostClasses:)'])].
    op = 'replace literal' ifTrue: [^e replaceLiteral: (ImageLiteral from: (t at: 4)) with: (ImageLiteral from: (t at: 5)) in: (t at: 3)].
    op = 'move method' ifTrue: [^e moveMethod: (t at: 3) to: (t at: 4)].
    op = 'remove method' ifTrue: [^e removeMethod: (t at: 3)].
    op = 'set root' ifTrue: [^e root: (t at: 3) put: ((ImageLiteral from: (t at: 4)) valueWordIn: e)].
    op = 'add method' ifTrue: [^e compile: (t at: 4) in: (t at: 3)].
    op = 'recompile class' ifTrue: [^e recompileClass: (t at: 3) translator: nil].
    op = 'recompile method' ifTrue: [^e recompile: (t at: 3)].
    op = 'translate code' ifTrue: [^e translateCode].
    op = 'rehash collections' ifTrue: [^e rehashCollections: nil].
    op = 'simulate instances' ifTrue: [^e simulate: (t at: 4) asSymbol onInstancesOf: (t at: 3)].
    op = 'simulate class' ifTrue: [^e simulate: (t at: 4) asSymbol onClass: (t at: 3)].
    op = 'defer instances' ifTrue: [^e defer: (t at: 4) asSymbol onInstancesOf: (t at: 3) named: (t at: 5)].
    op = 'defer class' ifTrue: [^e defer: (t at: 4) asSymbol onClass: (t at: 3) named: (t at: 5)].
    ^ImageMigrationError new signal: 'image: unknown operation ' , op
  ]
]

"Suite d'étapes (texte : des lignes « step a b nom » suivies de leurs instructions) ; appliquée à une
 image depuis sa version (clé schema, 0 sans elle), une étape après l'autre, chacune écrite puis
 vérifiée (ImageVerifier) avant la suivante ; rien n'est écrit à la place de l'image lue"
Object subclass: ImageChangelog [
  | steps hostClasses |
  ImageChangelog class >> new [ ^self basicNew setSteps: OrderedCollection new ]
  ImageChangelog class >> fromText: aString [
    | log step |
    log := self new.
    aString splitLines do: [:line | | t |
      t := self tokens: line.
      t isEmpty ifFalse: [
        (t at: 1) = 'step'
          ifTrue: [
            t size >= 3 ifFalse: [^ImageMigrationError new signal: 'image: a step line is « step from to [name] »'].
            "(the name is kept as the text of its word: a number, a symbol or a quoted word is a name too)"
            step := ImageMigrationStep from: (t at: 2) to: (t at: 3) name: ((t size >= 4 and: [(t at: 4) notNil]) ifTrue: [self tokenText: (t at: 4)] ifFalse: [nil]).
            log add: step]
          ifFalse: [
            step isNil ifTrue: [^ImageMigrationError new signal: 'image: an instruction before the first step'].
            step addLine: t]]].
    ^log
  ]
  ImageChangelog class >> read: aPath [ ^self fromText: (ImageFile files read: aPath) ]
  "mots d'une ligne : 'chaîne' (String), #symbole (Symbol), @Globale (ImageLiteral), entier, nil,
   true, false, sinon le mot (String) ; « -- » commente la fin de la ligne"
  ImageChangelog class >> tokens: aLine [
    | out i s n |
    out := OrderedCollection new. i := 1. s := aLine. n := s size.
    [i <= n] whileTrue: [| c j w |
      c := s at: i.
      c isSeparator
        ifTrue: [i := i + 1]
        ifFalse: [
          (c = $- and: [i < n and: [(s at: i + 1) = $-]]) ifTrue: [^out].
          c = $'
            ifTrue: [
              w := WriteStream on: (String new: 16). j := i + 1.
              [j <= n and: [(s at: j) ~= $' or: [j < n and: [(s at: j + 1) = $']]]] whileTrue: [
                w nextPut: (s at: j). j := j + ((s at: j) = $' ifTrue: [2] ifFalse: [1])].
              j > n ifTrue: [^ImageMigrationError new signal: 'image: unterminated string in: ' , aLine].
              out add: w contents. i := j + 1]
            ifFalse: [
              j := i.
              [j <= n and: [(s at: j) isSeparator not]] whileTrue: [j := j + 1].
              out add: (self wordValue: (s copyFrom: i to: j - 1)).
              i := j]]].
    ^out
  ]
  ImageChangelog class >> wordValue: w [
    w = 'nil' ifTrue: [^nil]. w = 'true' ifTrue: [^true]. w = 'false' ifTrue: [^false].
    (w size > 1 and: [(w at: 1) = $#]) ifTrue: [^(w copyFrom: 2 to: w size) asSymbol].
    (w size > 1 and: [(w at: 1) = $@]) ifTrue: [^ImageLiteral global: (w copyFrom: 2 to: w size)].
    ((w allSatisfy: [:c | c isDigit]) or: [w size > 1 and: [(w at: 1) = $- and: [(w copyFrom: 2 to: w size) allSatisfy: [:c | c isDigit]]]])
      ifTrue: [^Integer readFrom: w radix: 10].
    ^w
  ]
  "écriture canonique d'une instruction"
  ImageChangelog class >> lineText: t [
    | s |
    s := WriteStream on: (String new: 64).
    t doWithIndex: [:x :i | i > 1 ifTrue: [s space]. s nextPutAll: (self tokenText: x)].
    ^s contents
  ]
  "un mot s'écrit tel quel s'il se relit en lui-même, sinon entre apostrophes"
  ImageChangelog class >> tokenText: x [
    ((x isKindOf: String) and: [(x isKindOf: Symbol) not]) ifTrue: [
      (x notEmpty and: [(x allSatisfy: [:c | c isSeparator not and: [c ~= $']]) and: [(self wordValue: x) = x and: [((self wordValue: x) isKindOf: Symbol) not and: [(x startsWith: '--') not]]]])
        ifTrue: [^x]].
    ^(ImageLiteral from: x) printString
  ]
  setSteps: aCollection [ steps := aCollection. hostClasses := Dictionary new ]
  "classes de l'hôte (nom → classe) dont les migrations déclarées servent aux instructions « migrate
   class » : données par celui qui applique le changelog"
  hostClasses: aDictionary [ hostClasses := aDictionary ]
  hostClass: aClass [ hostClasses at: aClass name asString put: aClass ]
  steps [ ^steps ]
  add: aStep [
    (steps notEmpty and: [steps last to ~= aStep from]) ifTrue: [
      ^ImageMigrationError new signal: 'image: step ' , aStep from printString , ' -> ' , aStep to printString , ' does not follow version ' , steps last to printString].
    steps add: aStep
  ]
  text [ ^steps inject: '' into: [:a :s | a , s text] ]
  "étapes à appliquer à une image de cette version (vide : elle est à jour)"
  stepsFrom: aVersion [
    | i |
    i := (1 to: steps size) detect: [:k | (steps at: k) from = aVersion] ifNone: [0].
    i = 0 ifTrue: [
      (steps notEmpty and: [aVersion = steps last to]) ifTrue: [^#()].
      ^ImageMigrationError new signal: 'image: no step from version ' , aVersion printString].
    ^steps copyFrom: i to: steps size
  ]
  "applique les étapes à l'image srcPath, écrit dstPath (jamais une image existante) ; rend les
   étapes appliquées"
  migrate: srcPath to: dstPath [
    | todo cur parts |
    (ImageFile files exists: dstPath) ifTrue: [^ImageFormatError new signal: 'image: ' , dstPath , ' exists (a preserved image is never replaced)'].
    "l'image de départ est vérifiée (chaque image écrite l'est ensuite) : des octets abîmés ne donnent
     qu'une ImageFormatError, jamais une autre erreur de l'éditeur"
    (ImageVerifier on: (ImageHeap read: srcPath)) check.
    todo := self stepsFrom: (ImageEditor on: (ImageHeap read: srcPath)) schema.
    todo isEmpty ifTrue: [^ImageMigrationError new signal: 'image: ' , srcPath , ' is at the last version'].
    cur := srcPath. parts := OrderedCollection new.
    todo doWithIndex: [:step :i | | out e |
      out := i = todo size ifTrue: [dstPath] ifFalse: [dstPath , '.part' , i printString].
      e := ImageEditor on: (ImageHeap read: cur).
      step applyTo: e hostClasses: hostClasses.
      e writeTo: out.
      (ImageVerifier on: (ImageHeap read: out)) check.
      out = dstPath ifFalse: [parts add: out].
      cur := out].
    parts do: [:p | ImageFile files unlink: p. ImageFile files unlink: p , '.journal'].
    ^todo
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Dictionary Error ImageContract ImageFile ImageFormatError ImageHeap ImageRewriter ImageSink ImageVerifier ImageWordBuffer ImageWords Integer Object OrderedCollection Set Sha256 ShapeMigrator SmallInteger String Symbol WriteStream"
