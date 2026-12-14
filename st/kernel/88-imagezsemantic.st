"Migration des images préservées, étape 7 (épique #70) : les migrations qui demandent la sémantique
 du code. Trois mécanismes, du plus pur au plus pragmatique :
 - réimplémentation dans l'outil (ImageRehasher) : tables de hachage du noyau dont on connaît la
   structure (Dictionary, IdentityDictionary, Set par son dictionnaire), recalculées pour une fonction
   de hachage des chaînes donnée, sans rien exécuter de l'image ;
 - exécution isolée (ImageSimulator) : le code de l'image elle-même (sa méthode rehash, un recalcul de
   cache) interprété en Smalltalk sur le tas en cours de migration, sans démarrer l'image : recherche
   dans ses tables de méthodes, un petit jeu de primitives (arithmétique, accès aux champs, allocation,
   blocs, hachage), aucune entrée ni sortie ; tout le reste est un refus ;
 - migrations différées (ImageDeferred) : actions notées dans l'image, faites au premier démarrage
   (import) avec leur suivi (état, tentatives, erreur) ; une action interrompue ou en échec est refaite
   au démarrage suivant.
 Règle : une structure du noyau → l'outil ; du code de l'image sans effet hors de ses objets → la
 simulation ; ce qui demande le runtime entier (fichiers, réseau, processus, primitives non simulées) →
 différé."

"--- réimplémentation : tables de hachage du noyau"
Object subclass: ImageRehasher [
  | e stringHash empty dictClass identityClass hashers unresolved count otherHash |
  ImageRehasher class >> on: anEditor [ ^self new setEditor: anEditor ]
  "fonction de hachage des chaînes du runtime (mem-hash, djb2 sur 32 bits, masquée sur 30 bits)"
  ImageRehasher class >> djb2 [
    ^[:bytes | | h |
      h := 5381.
      bytes do: [:c | h := (h * 33 + c value) bitAnd: 4294967295].
      h bitAnd: 1073741823]
  ]
  setEditor: anEditor [
    e := anEditor.
    stringHash := self class djb2.
    hashers := Dictionary new.
    unresolved := OrderedCollection new.
    count := 0
  ]
  "bloc : octets (String) → hachage ; celui du runtime qui reprendra l'image"
  stringHash: aBlock [ stringHash := aBlock ]
  "bloc : mot d'une clé dont la classe a son propre hash → son hachage, ou nil (par défaut : nil)"
  otherHash: aBlock [ otherHash := aBlock ]
  stringHash [ ^stringHash ]
  "dictionnaires dont une clé ou la classe n'est pas connue de l'outil (pour la simulation)"
  unresolved [ ^unresolved ]
  rehashedCount [ ^count ]
  prepare [
    | d |
    dictClass := e classNamed: 'Dictionary'.
    identityClass := e classNamed: 'IdentityDictionary'.
    d := e classField: 'cvars' of: dictClass.
    empty := nil.
    (e fieldsOf: d) do: [:a | (e stringOf: (e field: 1 of: a)) = 'Empty' ifTrue: [empty := e field: 2 of: a]].
    empty isNil ifTrue: [^e fail: 'Dictionary has no Empty marker']
  ]
  "toutes les instances de Dictionary et de ses sous-classes : rend le nombre de tables recalculées"
  rehashAll [
    | classes |
    self prepare.
    classes := (e allSubclassesOf: dictClass) asSet.
    classes add: dictClass.
    (e instancesOf: classes) do: [:d | self rehash: d].
    e noteStep: 'rehash collections ' , count printString , ' unresolved ' , unresolved size printString.
    ^count
  ]
  "#identity, #equality ou nil (une sous-classe qui change le hachage, la comparaison ou le sondage)"
  kindOf: c [
    | k x |
    ^hashers at: c ifAbsent: [
      k := #equality. x := c.
      [x = dictClass] whileFalse: [
        x = identityClass
          ifTrue: [k notNil ifTrue: [k := #identity]]
          ifFalse: [(#('hashOf:' 'key:matches:' 'slotFor:' 'homeOf:') anySatisfy: [:s | (e methodOf: x named: s) notNil]) ifTrue: [k := nil]].
        x := e superclassOf: x].
      hashers at: c put: k]
  ]
  rehash: d [
    | kind keys values n words hashes newKeys newValues |
    kind := self kindOf: (e classOf: d).
    kind isNil ifTrue: [^unresolved add: d].
    keys := e field: (self slot: 'keys') of: d.
    values := e field: (self slot: 'values') of: d.
    n := e sizeOf: keys.
    words := (1 to: n) select: [:i | (e field: i of: keys) ~= empty].
    hashes := words collect: [:i | self hashOfKey: (e field: i of: keys) kind: kind].
    (hashes includes: nil) ifTrue: [^unresolved add: d].
    newKeys := Array new: n withAll: empty.
    newValues := Array new: n withAll: e nilAddress.
    words doWithIndex: [:i :j | | s |
      s := ((hashes at: j) bitAnd: 1073741823) * 40503 \\ n + 1.
      [(newKeys at: s) = empty] whileFalse: [s := s \\ n + 1].
      newKeys at: s put: (e field: i of: keys).
      newValues at: s put: (e field: i of: values)].
    1 to: n do: [:i |
      (e field: i of: keys) = (newKeys at: i) ifFalse: [e at: i of: keys put: (newKeys at: i)].
      (e field: i of: values) = (newValues at: i) ifFalse: [e at: i of: values put: (newValues at: i)]].
    count := count + 1
  ]
  slot: aName [ ^(e ivarNamesOf: dictClass) indexOf: aName ]
  "hachage d'une clé comme le runtime le calculerait : identité (oid, valeur d'un entier), entiers,
   chaînes et symboles (stringHash), grands entiers ; nil si la classe de la clé a son propre hash"
  hashOfKey: w kind: kind [
    | c m |
    (ImageWords isSmallInteger: w) ifTrue: [^ImageWords smallIntegerValue: w].
    (ImageWords isFloat: w) ifTrue: [^kind = #identity ifTrue: [w bitShift: -3] ifFalse: [nil]].
    kind = #identity ifTrue: [^e oidOf: w].
    c := e classOf: w.
    m := self hashMethodOf: c.
    m isNil ifTrue: [^e oidOf: w].
    m = #string ifTrue: [^stringHash value: (e bytesOf: w)].
    m = #large ifTrue: [^(self largeValueOf: w) \\ 1073741789].
    ^otherHash isNil ifTrue: [nil] ifFalse: [otherHash value: w]
  ]
  "méthode hash de la classe c dans l'image : nil (celle d'Object : identité), #string, #large, #other"
  hashMethodOf: c [
    | x m p |
    ^hashers at: c -> #hash ifAbsent: [
      x := c. m := nil.
      [m isNil and: [x notNil]] whileTrue: [m := e methodOf: x named: 'hash'. m isNil ifTrue: [x := e superclassOf: x]].
      p := m isNil ifTrue: [nil] ifFalse: [ImageWords smallIntegerValue: (e methodField: 'primitive' of: m)].
      hashers at: c -> #hash put: (
        (x isNil or: [x = (e rootNamed: 'cls-object')]) ifTrue: [nil]
        ifFalse: [p = (self primitiveNumber: 'stringHash') ifTrue: [#string]
        ifFalse: [(x = (e rootNamed: 'cls-lpi') or: [x = (e rootNamed: 'cls-lni')]) ifTrue: [#large] ifFalse: [#other]]])]
  ]
  primitiveNumber: aName [ ^(((e contract linesAt: 'primitive') detect: [:l | (l at: 3) = aName]) at: 2) asInteger ]
  largeValueOf: w [
    | b v |
    b := e bytesOf: w.
    v := 0.
    b size to: 1 by: -1 do: [:i | v := v * 256 + (b at: i) value].
    ^(e classOf: w) = (e rootNamed: 'cls-lni') ifTrue: [v negated] ifFalse: [v]
  ]
  "clé cherchée comme Dictionary>>slotFor: le ferait dans l'image (vérification hors ligne)"
  lookup: keyWord in: d [
    | kind keys n h s k |
    empty isNil ifTrue: [self prepare].
    kind := self kindOf: (e classOf: d).
    keys := e field: (self slot: 'keys') of: d.
    n := e sizeOf: keys.
    h := self hashOfKey: keyWord kind: kind.
    s := (h bitAnd: 1073741823) * 40503 \\ n + 1.
    [(k := e field: s of: keys) = empty] whileFalse: [
      (k = keyWord or: [kind = #equality and: [(self sameString: k as: keyWord)]]) ifTrue: [^e field: s of: (e field: (self slot: 'values') of: d)].
      s := s \\ n + 1].
    ^nil
  ]
  sameString: a as: b [
    ((e isPointer: a) and: [e isPointer: b]) ifFalse: [^false].
    (e formatOf: a) = 1 ifFalse: [^false].
    ^(e classOf: a) = (e classOf: b) and: [(e bytesOf: a) = (e bytesOf: b)]
  ]
]

"--- exécution isolée : le code de l'image interprété sur son tas"
Object subclass: ImageSimFrame [
  | method receiver temps stack outer pc info |
  method [ ^method ] receiver [ ^receiver ] temps [ ^temps ] stack [ ^stack ] outer [ ^outer ] pc [ ^pc ] info [ ^info ]
  setMethod: m receiver: r temps: t outer: o info: i [ method := m. receiver := r. temps := t. outer := o. info := i. stack := OrderedCollection new. pc := 0 ]
  pc: n [ pc := n ]
  home [ | f | f := self. [f outer notNil] whileTrue: [f := f outer]. ^f ]
]
Object subclass: ImageSimClosure [
  | block outer receiver |
  ImageSimClosure class >> block: b outer: f receiver: r [ ^self new setBlock: b outer: f receiver: r ]
  setBlock: b outer: f receiver: r [ block := b. outer := f. receiver := r ]
  block [ ^block ] outer [ ^outer ] receiver [ ^receiver ]
]
Error subclass: ImageSimReturn [
  | home value |
  home [ ^home ] value [ ^value ]
  home: f value: v [ home := f. value := v ]
]

Object subclass: ImageSimulator [
  | e ops prims lookups infos budget limit stringHash smallInt smallFloat |
  ImageSimulator class >> on: anEditor [ ^self new setEditor: anEditor ]
  "nom de l'opcode → sélecteur qui l'exécute (le reste : refus)"
  ImageSimulator class >> opcodeSelectors [
    ^#('PUSH_SELF' #pushSelf:x: 'PUSH_NIL' #pushNil:x: 'PUSH_TRUE' #pushTrue:x: 'PUSH_FALSE' #pushFalse:x:
       'PUSH_LIT' #pushLit:x: 'PUSH_TEMP' #pushTemp:x: 'PUSH_IVAR' #pushIvar:x: 'PUSH_GLOBAL' #pushGlobal:x:
       'PUSH_OUTER' #pushOuter:x: 'STORE_TEMP' #storeTemp:x: 'STORE_IVAR' #storeIvar:x: 'STORE_GLOBAL' #storeGlobal:x:
       'STORE_OUTER' #storeOuter:x: 'POP' #pop:x: 'DUP' #dup:x: 'SEND' #send:x: 'SEND_SPECIAL' #send:x: 'SEND_ARITH' #sendArith:x:
       'SUPER_SEND' #superSend:x: 'JUMP' #jump:x: 'JUMP_FALSE' #jumpFalse:x: 'JUMP_TRUE' #jumpTrue:x: 'PUSH_BLOCK' #pushBlock:x:)
  ]
  "primitives simulées, par nom (une autre : refus)"
  ImageSimulator class >> primitiveSelectors [
    ^#('smallIntegerAdd' #intAdd:args: 'smallIntegerSub' #intSub:args: 'smallIntegerMul' #intMul:args:
       'smallIntegerFloorDiv' #intDiv:args: 'smallIntegerRem' #intMod:args: 'smallIntegerQuo' #intQuo:args:
       'smallIntegerLt' #intLt:args: 'smallIntegerGt' #intGt:args: 'smallIntegerLe' #intLe:args: 'smallIntegerGe' #intGe:args:
       'smallIntegerEq' #intEq:args: 'smallIntegerNe' #intNe:args: 'smallIntegerBitAnd' #intAnd:args: 'smallIntegerBitOr' #intOr:args:
       'smallIntegerBitXor' #intXor:args: 'smallIntegerBitShift' #intShift:args:
       'objectIdentical' #identical:args: 'objectClass' #class:args: 'objectBasicSize' #basicSize:args:
       'objectBasicAt' #basicAt:args: 'objectBasicAtPut' #basicAtPut:args: 'objectIdentityHash' #identityHash:args:
       'objectInstVarAt' #instVarAt:args: 'objectInstVarAtPut' #instVarAtPut:args: 'stringHash' #stringHash:args: 'stringEq' #stringEq:args:
       'classBasicNew' #basicNew:args: 'classBasicNewSized' #basicNewSized:args:
       'blockValue0' #blockValue:args: 'blockValue1' #blockValue:args: 'blockValue2' #blockValue:args: 'blockValue3' #blockValue:args: 'blockValue4' #blockValue:args:)
  ]
  setEditor: anEditor [
    | names |
    e := anEditor.
    e codeIsCurrent ifFalse: [^e fail: 'the simulator runs the code of the runtime contract: translate the code first'].
    ops := Array new: 256.
    names := self class opcodeSelectors.
    (e contract linesAt: 'opcode') do: [:l | | i |
      i := names indexOf: (l at: 3).
      i > 0 ifTrue: [ops at: (l at: 2) asInteger + 1 put: (names at: i + 1)]].
    prims := Dictionary new.
    names := self class primitiveSelectors.
    (e contract linesAt: 'primitive') do: [:l | | i |
      i := names indexOf: (l at: 3).
      i > 0 ifTrue: [prims at: (l at: 2) asInteger put: (names at: i + 1)]].
    lookups := Dictionary new. infos := Dictionary new.
    limit := 1000000.
    stringHash := ImageRehasher djb2.
    smallInt := e rootNamed: 'cls-smallint'. smallFloat := e rootNamed: 'cls-smallfloat'
  ]
  stringHash: aBlock [ stringHash := aBlock ]
  "au plus n bytecodes par envoi demandé (puis refus)"
  budget: n [ limit := n ]
  fail: aString [ ^ImageMigrationError new signal: 'image: simulation: ' , aString ]
  "envoi d'un message de l'image : receveur et arguments sont des mots de l'image ; rend un mot"
  send: aSelector to: rcv with: args [
    budget := limit.
    ^self send: (e internSymbol: aSelector asString) to: rcv args: args asArray
  ]
  send: selWord to: rcv args: args [
    | m |
    m := self lookup: selWord in: (self classOf: rcv).
    m isNil ifTrue: [^self fail: (self describe: rcv) , ' does not understand #' , (e stringOf: selWord)].
    ^self invoke: m receiver: rcv args: args
  ]
  classOf: w [
    (ImageWords isSmallInteger: w) ifTrue: [^smallInt].
    (ImageWords isFloat: w) ifTrue: [^smallFloat].
    ^e classOf: w
  ]
  describe: w [ ^'a ' , (e nameOf: (self classOf: w)) ]
  lookup: selWord in: c [
    | t |
    t := lookups at: c ifAbsent: [| d |
      d := Dictionary new.
      (e methodPairsOf: c) do: [:p | d at: (p at: 1) put: (p at: 2)].
      lookups at: c put: d].
    ^t at: selWord ifAbsent: [| s | s := e superclassOf: c. s isNil ifTrue: [nil] ifFalse: [self lookup: selWord in: s]]
  ]
  "#(bytecodes littéraux nargs ntemps primitive) d'une méthode ou d'un bloc de l'image"
  infoOf: m [
    ^infos at: m ifAbsent: [
      infos at: m put: {self byteArrayOf: (e bytesOf: (e methodField: 'bytecodes' of: m)).
        e fieldsOf: (e methodField: 'literals' of: m).
        e methodValue: 'numArgs' of: m.
        e methodValue: 'numTemps' of: m.
        e methodValue: 'primitive' of: m}]
  ]
  byteArrayOf: aString [ | b | b := ByteArray new: aString size. 1 to: b size do: [:i | b at: i put: (aString at: i) value]. ^b ]
  invoke: m receiver: rcv args: args [
    | info p r f |
    info := self infoOf: m.
    args size = (info at: 3) ifFalse: [^self fail: 'wrong argument count for ' , (e describeMethod: m)].
    p := info at: 5.
    p > 0 ifTrue: [
      r := self perform: (prims at: p ifAbsent: [^self fail: 'the primitive ' , p printString , ' of ' , (e describeMethod: m) , ' is not simulated']) with: rcv with: args.
      r == #fail ifFalse: [^r]].
    f := ImageSimFrame new setMethod: m receiver: rcv temps: (self tempsFor: info args: args) outer: nil info: info.
    ^[self execute: f] on: ImageSimReturn do: [:x | x home == f ifTrue: [x return: x value] ifFalse: [x pass]]
  ]
  tempsFor: info args: args [
    | t |
    t := Array new: (info at: 3) + (info at: 4) withAll: e nilAddress.
    args doWithIndex: [:a :i | t at: i put: a].
    ^t
  ]
  "exécute la trame jusqu'à son retour ; rend la valeur rendue"
  execute: f [
    | code |
    code := f info at: 1.
    [| op sel r |
      budget := budget - 1.
      budget < 0 ifTrue: [^self fail: 'budget exhausted'].
      op := code at: f pc + 1.
      f pc: f pc + 1.
      sel := ops at: op + 1.
      sel isNil
        ifTrue: [r := self other: op frame: f]
        ifFalse: [r := self perform: sel with: f with: code].
      r == nil] whileTrue.
    ^f stack removeLast
  ]
  byte: code frame: f [ | b | b := code at: f pc + 1. f pc: f pc + 1. ^b ]
  "les retours et les opcodes non simulés ; rend non nil pour finir la trame"
  other: op frame: f [
    | name |
    name := ((e contract linesAt: 'opcode') detect: [:l | (l at: 2) asInteger = op]) at: 3.
    (#('RETURN_TOP' 'BLOCK_RETURN') includes: name) ifTrue: [^true].
    name = 'RETURN_SELF' ifTrue: [f stack addLast: f receiver. ^true].
    name = 'RETURN_HOME' ifTrue: [^(ImageSimReturn new home: f home value: f stack removeLast) signal].
    ^self fail: 'the bytecode ' , name , ' is not simulated'
  ]
  literal: k of: f [ ^(f info at: 2) at: k + 1 ]
  pushSelf: f x: code [ f stack addLast: f receiver. ^nil ]
  pushNil: f x: code [ f stack addLast: e nilAddress. ^nil ]
  pushTrue: f x: code [ f stack addLast: (e rootNamed: 'st-true'). ^nil ]
  pushFalse: f x: code [ f stack addLast: (e rootNamed: 'st-false'). ^nil ]
  pushLit: f x: code [ f stack addLast: (self literal: (self byte: code frame: f) of: f). ^nil ]
  pushTemp: f x: code [ f stack addLast: (f temps at: (self byte: code frame: f) + 1). ^nil ]
  pushIvar: f x: code [ f stack addLast: (e field: (self byte: code frame: f) + 1 of: f receiver). ^nil ]
  pushGlobal: f x: code [ f stack addLast: (e field: 2 of: (self literal: (self byte: code frame: f) of: f)). ^nil ]
  outer: d of: f [ | x | x := f. d timesRepeat: [x := x outer]. ^x ]
  pushOuter: f x: code [ | d | d := self byte: code frame: f. f stack addLast: ((self outer: d of: f) temps at: (self byte: code frame: f) + 1). ^nil ]
  storeTemp: f x: code [ f temps at: (self byte: code frame: f) + 1 put: (self stored: f stack last). ^nil ]
  storeIvar: f x: code [ self write: (self stored: f stack last) at: (self byte: code frame: f) + 1 of: f receiver. ^nil ]
  storeGlobal: f x: code [ self write: (self stored: f stack last) at: 2 of: (self literal: (self byte: code frame: f) of: f). ^nil ]
  storeOuter: f x: code [ | d | d := self byte: code frame: f. (self outer: d of: f) temps at: (self byte: code frame: f) + 1 put: f stack last. ^nil ]
  "une fermeture ne va pas dans un objet de l'image (elle n'existe que dans la simulation)"
  stored: v [ (v isKindOf: ImageSimClosure) ifTrue: [^v]. ^v ]
  write: v at: i of: o [
    (v isKindOf: ImageSimClosure) ifTrue: [^self fail: 'a block escapes into an object of the image'].
    ((e metaOf: o) bitAnd: 8) = 0 ifFalse: [^self fail: 'write into a frozen ' , (e nameOf: (e classOf: o))].
    e at: i of: o put: v
  ]
  pop: f x: code [ f stack removeLast. ^nil ]
  dup: f x: code [ f stack addLast: f stack last. ^nil ]
  args: n from: f [ | a | a := Array new: n. n to: 1 by: -1 do: [:i | a at: i put: f stack removeLast]. ^a ]
  send: f x: code [
    | sel n args |
    sel := self literal: (self byte: code frame: f) of: f.
    n := self byte: code frame: f.
    args := self args: n from: f.
    f stack addLast: (self sendValue: sel to: f stack removeLast args: args).
    ^nil
  ]
  sendArith: f x: code [
    | sel args |
    sel := self literal: (self byte: code frame: f) of: f.
    self byte: code frame: f.
    args := self args: 1 from: f.
    f stack addLast: (self sendValue: sel to: f stack removeLast args: args).
    ^nil
  ]
  superSend: f x: code [
    | sel n args m c |
    sel := self literal: (self byte: code frame: f) of: f.
    n := self byte: code frame: f.
    args := self args: n from: f.
    c := e superclassOf: (e methodField: 'methodClass' of: f home method).
    m := c isNil ifTrue: [nil] ifFalse: [self lookup: sel in: c].
    m isNil ifTrue: [^self fail: 'super does not understand #' , (e stringOf: sel)].
    f stack addLast: (self invoke: m receiver: f stack removeLast args: args).
    ^nil
  ]
  "envoi à une fermeture : value… comme les primitives blockValue"
  sendValue: sel to: rcv args: args [
    (rcv isKindOf: ImageSimClosure) ifTrue: [
      (#('value' 'value:' 'value:value:' 'value:value:value:' 'value:value:value:value:' 'numArgs') includes: (e stringOf: sel))
        ifFalse: [^self fail: 'a block does not understand #' , (e stringOf: sel) , ' in the simulation'].
      (e stringOf: sel) = 'numArgs' ifTrue: [^e int: ((self infoOf: rcv block) at: 3)].
      ^self value: rcv args: args].
    ^self send: sel to: rcv args: args
  ]
  value: aClosure args: args [
    | info f |
    info := self infoOf: aClosure block.
    args size = (info at: 3) ifFalse: [^self fail: 'wrong argument count for a block'].
    f := ImageSimFrame new setMethod: aClosure block receiver: aClosure receiver temps: (self tempsFor: info args: args) outer: aClosure outer info: info.
    ^self execute: f
  ]
  jump: f x: code [ f pc: (code at: f pc + 1) + ((code at: f pc + 2) * 256). ^nil ]
  jumpFalse: f x: code [ ^self jumpIf: (e rootNamed: 'st-false') frame: f code: code ]
  jumpTrue: f x: code [ ^self jumpIf: (e rootNamed: 'st-true') frame: f code: code ]
  jumpIf: w frame: f code: code [
    | t v |
    t := (code at: f pc + 1) + ((code at: f pc + 2) * 256).
    f pc: f pc + 2.
    v := f stack removeLast.
    (v = (e rootNamed: 'st-true') or: [v = (e rootNamed: 'st-false')]) ifFalse: [^self fail: 'a non boolean in a condition'].
    v = w ifTrue: [f pc: t].
    ^nil
  ]
  pushBlock: f x: code [ f stack addLast: (ImageSimClosure block: (self literal: (self byte: code frame: f) of: f) outer: f receiver: f receiver). ^nil ]

  "--- primitives : #fail = échec (le code de repli de la méthode suit)"
  int: w [ ^(ImageWords isSmallInteger: w) ifTrue: [ImageWords smallIntegerValue: w] ifFalse: [nil] ]
  intResult: n [ ^(n between: SmallInteger minVal and: SmallInteger maxVal) ifTrue: [e int: n] ifFalse: [#fail] ]
  bool: b [ ^e rootNamed: (b ifTrue: ['st-true'] ifFalse: ['st-false']) ]
  arith: rcv args: args do: aBlock [
    | a b |
    a := self int: rcv. b := self int: (args at: 1).
    (a isNil or: [b isNil]) ifTrue: [^#fail].
    ^aBlock value: a value: b
  ]
  intAdd: r args: a [ ^self arith: r args: a do: [:x :y | self intResult: x + y] ]
  intSub: r args: a [ ^self arith: r args: a do: [:x :y | self intResult: x - y] ]
  intMul: r args: a [ ^self arith: r args: a do: [:x :y | self intResult: x * y] ]
  intDiv: r args: a [ ^self arith: r args: a do: [:x :y | y = 0 ifTrue: [#fail] ifFalse: [self intResult: x // y]] ]
  intMod: r args: a [ ^self arith: r args: a do: [:x :y | y = 0 ifTrue: [#fail] ifFalse: [self intResult: x \\ y]] ]
  intQuo: r args: a [ ^self arith: r args: a do: [:x :y | y = 0 ifTrue: [#fail] ifFalse: [self intResult: (x quo: y)]] ]
  intLt: r args: a [ ^self arith: r args: a do: [:x :y | self bool: x < y] ]
  intGt: r args: a [ ^self arith: r args: a do: [:x :y | self bool: x > y] ]
  intLe: r args: a [ ^self arith: r args: a do: [:x :y | self bool: x <= y] ]
  intGe: r args: a [ ^self arith: r args: a do: [:x :y | self bool: x >= y] ]
  intEq: r args: a [ ^self arith: r args: a do: [:x :y | self bool: x = y] ]
  intNe: r args: a [ ^self arith: r args: a do: [:x :y | self bool: x ~= y] ]
  intAnd: r args: a [ ^self arith: r args: a do: [:x :y | self intResult: (x bitAnd: y)] ]
  intOr: r args: a [ ^self arith: r args: a do: [:x :y | self intResult: (x bitOr: y)] ]
  intXor: r args: a [ ^self arith: r args: a do: [:x :y | self intResult: (x bitXor: y)] ]
  intShift: r args: a [ ^self arith: r args: a do: [:x :y | (y > 62 or: [y < -62]) ifTrue: [#fail] ifFalse: [self intResult: (x bitShift: y)]] ]
  identical: r args: a [ ^self bool: r = (a at: 1) ]
  class: r args: a [ ^self classOf: r ]
  identityHash: r args: a [
    (ImageWords isSmallInteger: r) ifTrue: [^r].
    (ImageWords isFloat: r) ifTrue: [^e int: (r bitShift: -3)].
    ^e int: (e oidOf: r)
  ]
  fixedOf: o [ ^(e formatOf: o) = 1 ifTrue: [0] ifFalse: [ImageWords smallIntegerValue: (e classField: 'fixed' of: (e classOf: o))] ]
  basicSize: r args: a [
    (e isPointer: r) ifFalse: [^e int: 0].
    ^e int: ((e formatOf: r) = 1 ifTrue: [(e bytesOf: r) size] ifFalse: [(e sizeOf: r) - (self fixedOf: r)])
  ]
  indexOf: i in: o [
    | k |
    (e isPointer: o) ifFalse: [^nil].
    k := self int: i.
    k isNil ifTrue: [^nil].
    (e formatOf: o) = 1 ifTrue: [^(k between: 1 and: (e bytesOf: o) size) ifTrue: [k] ifFalse: [nil]].
    ^(k between: 1 and: (e sizeOf: o) - (self fixedOf: o)) ifTrue: [k + (self fixedOf: o)] ifFalse: [nil]
  ]
  basicAt: r args: a [
    | k |
    k := self indexOf: (a at: 1) in: r.
    k isNil ifTrue: [^#fail].
    (e formatOf: r) = 1 ifTrue: [^e int: ((e bytesOf: r) at: k) value].
    (e formatOf: r) = 2 ifTrue: [^#fail].
    ^e field: k of: r
  ]
  basicAtPut: r args: a [
    | k v b |
    k := self indexOf: (a at: 1) in: r.
    v := a at: 2.
    (k isNil or: [((e metaOf: r) bitAnd: 8) ~= 0]) ifTrue: [^#fail].
    (e formatOf: r) = 2 ifTrue: [^#fail].
    (e formatOf: r) = 1 ifTrue: [
      ((self int: v) notNil and: [(self int: v) between: 0 and: 255]) ifFalse: [^#fail].
      b := e bytesOf: r.
      b at: k put: (Character value: (self int: v)).
      e bytesOf: r put: b.
      ^v].
    (v isKindOf: ImageSimClosure) ifTrue: [^self fail: 'a block escapes into an object of the image'].
    e at: k of: r put: v.
    ^v
  ]
  instVarAt: r args: a [
    | k |
    k := self int: (a at: 1).
    ((e isPointer: r) and: [k notNil and: [(e formatOf: r) = 0 and: [k between: 1 and: (e sizeOf: r)]]]) ifFalse: [^#fail].
    ^e field: k of: r
  ]
  instVarAtPut: r args: a [
    | k |
    k := self int: (a at: 1).
    ((e isPointer: r) and: [k notNil and: [(e formatOf: r) = 0 and: [(k between: 1 and: (e sizeOf: r)) and: [((e metaOf: r) bitAnd: 8) = 0]]]]) ifFalse: [^#fail].
    self write: (a at: 2) at: k of: r.
    ^a at: 2
  ]
  stringHash: r args: a [ ((e isPointer: r) and: [(e formatOf: r) = 1]) ifFalse: [^#fail]. ^e int: (stringHash value: (e bytesOf: r)) ]
  stringEq: r args: a [
    | o |
    o := a at: 1.
    ((e isPointer: r) and: [(e isPointer: o) and: [(e formatOf: r) = 1 and: [(e formatOf: o) = 1]]]) ifFalse: [^self bool: false].
    ^self bool: ((e classOf: r) = (e classOf: o) and: [(e bytesOf: r) = (e bytesOf: o)])
  ]
  newOf: c size: n [
    | fmt fixed |
    fmt := ImageWords smallIntegerValue: (e classField: 'format' of: c).
    fixed := ImageWords smallIntegerValue: (e classField: 'fixed' of: c).
    (n < 0 or: [n > 1000000]) ifTrue: [^#fail].
    fmt = 1 ifTrue: [^e newObject: c format: 1 contents: (String new: n) frozen: false].
    fmt = 0 ifTrue: [^e newObject: c format: 0 contents: (Array new: fixed + n withAll: e nilAddress) frozen: false].
    ^#fail
  ]
  basicNew: r args: a [ ^self newOf: r size: 0 ]
  basicNewSized: r args: a [ ^(self int: (a at: 1)) ifNil: [#fail] ifNotNil: [:n | self newOf: r size: n] ]
  blockValue: r args: a [ ^(r isKindOf: ImageSimClosure) ifTrue: [self value: r args: a] ifFalse: [#fail] ]
]

ImageEditor extend [
  "--- étape 7"
  "tables de hachage du noyau recalculées pour la fonction de hachage des chaînes aBlock (nil : celle du
   runtime) ; les autres (clés à hachage propre, sous-classes) passent par leur méthode rehash simulée
   quand l'image en a une ; rend #(recalculées simulées restantes)"
  rehashCollections: aBlockOrNil [
    | r sim rest simulated |
    r := ImageRehasher on: self.
    aBlockOrNil isNil ifFalse: [r stringHash: aBlockOrNil].
    r rehashAll.
    "clés à hachage propre : leur méthode hash simulée (lecture seule ; un échec laisse la table)"
    rest := OrderedCollection new. simulated := 0.
    sim := ImageSimulator on: self.
    sim stringHash: r stringHash.
    r otherHash: [:w | | h |
      h := [sim send: #hash to: w with: #()] on: ImageMigrationError do: [:x | x return: nil].
      (h notNil and: [ImageWords isSmallInteger: h]) ifTrue: [ImageWords smallIntegerValue: h] ifFalse: [nil]].
    r unresolved copy do: [:d | | before |
      before := r rehashedCount.
      r rehash: d.
      r rehashedCount > before ifTrue: [simulated := simulated + 1] ifFalse: [rest add: d]].
    "le reste : au premier démarrage, par la méthode rehash de l'image"
    rest isEmpty ifFalse: [self defer: #rehash to: rest asArray named: 'rehash collections'].
    self noteStep: 'rehash collections simulated ' , simulated printString , ' deferred ' , rest size printString.
    ^{r rehashedCount - simulated. simulated. rest size}
  ]
  "envoie aSelector (unaire) à chaque instance de la classe (sous-classes comprises), dans la simulation"
  simulate: aSelector onInstancesOf: aClassName [
    | sim c n |
    c := self classNamed: aClassName.
    sim := ImageSimulator on: self.
    n := 0.
    (self instancesOf: ((self allSubclassesOf: c) asSet add: c; yourself)) do: [:o | sim send: aSelector to: o with: #(). n := n + 1].
    self noteStep: 'simulate ' , aClassName , ' ' , aSelector , ' ' , n printString.
    ^n
  ]
  simulate: aSelector onClass: aClassName [
    | sim |
    sim := ImageSimulator on: self.
    sim send: aSelector to: (self classNamed: aClassName) with: #().
    self noteStep: 'simulate class ' , aClassName , ' ' , aSelector
  ]
  "action différée : aSelector (unaire) envoyé au premier démarrage à chaque instance de la classe
   (ou à la classe elle-même) ; notée dans ImageDeferred de l'image"
  defer: aSelector onInstancesOf: aClassName named: aName [
    | c |
    c := self classNamed: aClassName.
    ^self defer: aSelector to: (self instancesOf: ((self allSubclassesOf: c) asSet add: c; yourself)) asArray named: aName
  ]
  defer: aSelector onClass: aClassName named: aName [ ^self defer: aSelector to: {self classNamed: aClassName} named: aName ]
  defer: aSelector to: receivers named: aName [
    | d a old entry |
    d := self classNamed: 'ImageDeferred'.
    a := (self fieldsOf: (self classField: 'cvars' of: d)) detect: [:x | (self stringOf: (self field: 1 of: x)) = 'Actions'] ifNone: [^self fail: 'ImageDeferred has no Actions'].
    old := self field: 2 of: a.
    old := old = nilAddr ifTrue: [#()] ifFalse: [self fieldsOf: old].
    entry := self newObject: arrayClass format: 0 contents: {
      self newObject: stringClass format: 1 contents: aName frozen: false.
      self newObject: arrayClass format: 0 contents: receivers frozen: false.
      self internSymbol: aSelector asString.
      self internSymbol: 'pending'.
      self int: 0.
      nilAddr} frozen: false.
    self at: 2 of: a put: (self newObject: arrayClass format: 0 contents: old , {entry} frozen: false).
    self noteStep: 'defer ' , aName , ' ' , aSelector , ' ' , receivers size printString.
    ^entry
  ]
]

"Migrations différées : faites au premier démarrage d'une image importée (ImageLoader class >>
 installed:), chacune dans son processus ; état #pending, #running (commencée : interrompue si on la
 retrouve ainsi au démarrage suivant), #done, #failed (erreur notée) ; tout ce qui n'est pas #done est
 refait au démarrage suivant : une action doit pouvoir être refaite (idempotente)."
Object subclass: ImageDeferred [
  Actions := nil.
  ImageDeferred class >> sharedVariables [ ^#(#Actions) ]
  ImageDeferred class >> actions [ ^Actions ifNil: [#()] ]
  ImageDeferred class >> reset [ Actions := nil ]
  "#(nom état tentatives erreur) de chaque action"
  ImageDeferred class >> report [ ^self actions collect: [:a | {a at: 1. a at: 4. a at: 5. a at: 6}] ]
  ImageDeferred class >> pending [ ^self actions reject: [:a | (a at: 4) == #done] ]
  "fait les actions qui ne sont pas finies ; rend le nombre de celles qui ont réussi"
  ImageDeferred class >> runPending [
    | n |
    n := 0.
    self pending do: [:a | (self run: a) ifTrue: [n := n + 1]].
    ^n
  ]
  ImageDeferred class >> run: a [
    | done |
    a at: 4 put: #running.
    a at: 5 put: (a at: 5) + 1.
    a at: 6 put: nil.
    done := Semaphore new.
    [[[(a at: 2) do: [:r | r perform: (a at: 3)].
       a at: 4 put: #done]
        on: Error do: [:x | a at: 4 put: #failed. a at: 6 put: x messageText. x return: nil]]
      ensure: [done signal]] fork.
    done wait.
    ^(a at: 4) == #done
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Dictionary Error ImageEditor ImageMigrationError ImageWords Object OrderedCollection Semaphore SmallInteger String"
