"Smalltalk système, compilateur vers les instructions de la VM (épique #299, étape 3, #303 ;
 docs/smalltalk-systeme.md). Un programme analysé (SysAnalyzer) et vérifié (SysTypeChecker) devient
 une unité, comme celles du compilateur Lisp : code ajouté à la fin du code de la VM, anciennes
 entrées redirigées, métadonnées de débogage (LDBG1) données au service de la VM et au Lisp, puis
 initialisation des globales du module. Même convention d'appel que le Lisp (arguments empilés,
 Call, locaux par Alloc, Ret 1) : le Lisp appelle une fonction par son nom, Module>>sélecteur, et
 lit une globale par Module.Nom ; une fonction du Smalltalk système appelle le Lisp par Lisp call:.
 Passes : génération (pliage des constantes, inlining, compilation pour effet, conditions en sauts,
 tables de sauts, dépassements), lucarne (grammaire SysPeephole), assemblage (étiquettes, appels),
 encodage (24 octets par instruction). Un SysCompiler gardé recompile en incrémental : une fonction
 dont le source et les fonctions inlinées n'ont pas changé n'est pas recompilée."

Error subclass: SysCompileError [
]

"état du runtime pour une compilation (requête 26 du miroir Lisp)"
Object subclass: SysEnvironment [
  | codeSize firstCell cellLimit fileCount heapBase heapEnd spareBase entries arities globals folded |
  SysEnvironment class >> functions: fnNames globals: globalNames [
    | r |
    r := LispEnvironment primQuery: 26 with: {fnNames asArray. globalNames asArray}.
    ^self new setFrom: r functions: fnNames globals: globalNames
  ]
  setFrom: r functions: fnNames globals: globalNames [
    codeSize := r at: 1. firstCell := r at: 2. cellLimit := r at: 3. fileCount := r at: 4.
    heapBase := r at: 5. heapEnd := r at: 6. spareBase := r at: 11.
    entries := Dictionary new. arities := Dictionary new. globals := Dictionary new. folded := Set new.
    fnNames doWithIndex: [:n :k | ((r at: 7) at: k) >= 0 ifTrue: [entries at: n put: ((r at: 7) at: k). arities at: n put: ((r at: 8) at: k)]].
    globalNames doWithIndex: [:n :k |
      ((r at: 9) at: k) >= 0 ifTrue: [globals at: n put: ((r at: 9) at: k)].
      ((r at: 10) at: k) ~= 0 ifTrue: [folded add: n]]
  ]
  codeSize [ ^codeSize ]
  firstCell [ ^firstCell ]
  cellLimit [ ^cellLimit ]
  fileCount [ ^fileCount ]
  heapBase [ ^heapBase ]
  heapEnd [ ^heapEnd ]
  "réserve des globales en octets : son début et sa fin"
  spareBase [ ^spareBase ]
  spareEnd [ ^cellLimit * 8 ]
  "entrée actuelle d'une fonction (Lisp ou Smalltalk système), ou nil"
  entryOf: aName [ ^entries at: aName ifAbsent: [nil] ]
  arityOf: aName [ ^arities at: aName ifAbsent: [nil] ]
  "adresse (octets) d'une globale, ou nil"
  addressOf: aName [ ^globals at: aName ifAbsent: [nil] ]
  isFolded: aName [ ^folded includes: aName ]
]

"une unité compilée, prête à installer"
Object subclass: SysUnit [
  | name source origin firstCell cellCount code strings patches written writtenNames functions lines newGlobals initIndex fileIndex compiled pieces compiler |
  SysUnit class >> name: aName source: aString [ ^self new setName: aName source: aString ]
  setName: aName source: aString [
    name := aName. source := aString. written := OrderedCollection new. writtenNames := OrderedCollection new. compiled := OrderedCollection new.
    self clearLayout
  ]
  "disposition refaite à chaque installation (le JIT des méthodes ajoute du code entre-temps)"
  clearLayout [
    strings := OrderedCollection new. patches := OrderedCollection new. functions := OrderedCollection new.
    lines := OrderedCollection new. newGlobals := OrderedCollection new
  ]
  "{nom. fonction ou nil. instructions symboliques. noms des locaux}"
  pieces [ ^pieces ]
  pieces: aCollection [ pieces := aCollection ]
  compiler: aCompiler [ compiler := aCompiler ]
  name [ ^name ]
  source [ ^source ]
  origin [ ^origin ]
  origin: n [ origin := n ]
  firstCell [ ^firstCell ]
  firstCell: n [ firstCell := n ]
  cellCount [ ^newGlobals size ]
  fileIndex: n [ fileIndex := n ]
  "instructions {opcode. a. b}, à partir de l'origine"
  code [ ^code ]
  code: anArray [ code := anArray ]
  "(rang de l'instruction push, chaîne) ; (ancienne entrée, nouvelle) ; cellules écrites"
  strings [ ^strings ]
  patches [ ^patches ]
  written [ ^written ]
  "noms des globales Lisp écrites (objet de l'amorçage)"
  writtenNames [ ^writtenNames ]
  "{nom. entrée. fin. paramètres. locaux. ligne. dernière ligne}"
  functions [ ^functions ]
  "{adresse. ligne}, adresses croissantes"
  lines [ ^lines ]
  "{nom. adresse}"
  newGlobals [ ^newGlobals ]
  initIndex [ ^initIndex ]
  initIndex: n [ initIndex := n ]
  "sélecteurs des fonctions recompilées (les autres gardent leur code)"
  compiled [ ^compiled ]
  size [ ^code size ]
  entryOf: aName [ functions do: [:f | f first = aName ifTrue: [^f at: 2]]. ^nil ]

  "24 octets par instruction : opcode, a, b en mots petit-boutistes"
  encodedCode [
    | b i |
    b := ByteArray new: code size * 24.
    i := 0.
    code do: [:ins | ins do: [:w | SysUnit put: w in: b at: i. i := i + 8]].
    ^b
  ]
  SysUnit class >> put: w in: b at: i [
    | v |
    v := w.
    (v >= 0 and: [v <= SmallInteger maxVal]) ifTrue: [
      0 to: 7 do: [:k | b at: i + k + 1 put: (v bitAnd: 255). v := v bitShift: -8].
      ^self].
    v < 0 ifTrue: [v := v + 18446744073709551616].
    0 to: 7 do: [:k | b at: i + k + 1 put: v \\ 256. v := v // 256]
  ]
  "métadonnées ajoutées, format LDBG1 (lang::debug::DebugInfo::encode)"
  encodedDebug [
    | w |
    w := SysLeb128Writer new.
    w bytes: #(76 68 66 71 49 10).
    w uint: 1; string: name; string: source.
    w uint: functions size.
    functions do: [:f |
      w string: f first; uint: (f at: 2); uint: (f at: 3).
      w uint: (f at: 4) size. (f at: 4) do: [:p | w string: p].
      w uint: (f at: 5) size. (f at: 5) do: [:p | w string: p].
      w uint: fileIndex; uint: (f at: 6); uint: (f at: 7).
      w uint: 0; uint: 0].
    w uint: lines size.
    lines do: [:l | w uint: l first; uint: fileIndex; uint: (l at: 2)].
    w uint: newGlobals size.
    newGlobals do: [:g | w string: g first; uint: (g at: 2); uint: 0].
    w uint: 0.
    ^w contents
  ]
  "installe l'unité : code, patchs, métadonnées, puis l'initialisation ; rend sa valeur"
  "le JIT des méthodes est suspendu le temps de la disposition et de l'installation : la disposition
   d'une grosse unité dure assez pour que des traductions ajoutent du code et déplacent l'origine à
   chaque essai (épique #299, étape 9 : une mise à jour de l'interpréteur ne s'installait jamais)"
  install [
    | old |
    old := LispEnvironment runtime swapGlobal: 'stjit-threshold' with: 0.
    ^[self installAttempts] ensure: [LispEnvironment runtime swapGlobal: 'stjit-threshold' with: old]
  ]
  installAttempts [
    | ps ss r |
    1 to: 8 do: [:attempt |
      compiler layout: self.
      ps := OrderedCollection new. patches do: [:p | ps add: p first; add: (p at: 2)].
      ss := OrderedCollection new. strings do: [:s | ss add: s first; add: (s at: 2)].
      r := LispEnvironment primQuery: 27 with: {self encodedCode. self encodedDebug. ps asArray. ss asArray. written asArray.
        origin. firstCell. self cellCount. initIndex}.
      LispEnvironment runtime reset.
      (r isString and: [(r endsWith: 'changed since the unit was compiled')]) ifFalse: [
        r isString ifTrue: [^SysCompileError new signal: name , ' : ' , r].
        ^r]].
    ^SysCompileError new signal: name , ' : ' , r
  ]
  printOn: aStream [ aStream nextPutAll: 'unité '; nextPutAll: name; nextPutAll: ' ('; print: code size; nextPutAll: ' instructions)' ]
]

"entiers LEB128 et chaînes préfixées par leur longueur"
Object subclass: SysLeb128Writer [
  | out |
  out [ ^out ifNil: [out := WriteStream on: (ByteArray new: 256)] ]
  bytes: anArray [ anArray do: [:b | self out nextPut: b] ]
  uint: n [
    | v b |
    v := n.
    [b := v \\ 128. v := v // 128. v = 0] whileFalse: [self out nextPut: b + 128].
    self out nextPut: b
  ]
  string: aString [
    self uint: aString size.
    1 to: aString size do: [:i | self out nextPut: (aString basicAt: i)]
  ]
  contents [ | c b | c := self out contents. b := ByteArray new: c size. 1 to: c size do: [:i | b at: i put: (c at: i)]. ^b ]
]

"optimisation à lucarne sur les instructions symboliques d'une fonction ({#push. 3}, {#label. 7}…)"
Grammar subclass: SysPeephole [
  SysPeephole class >> grammar [ ^'
code  = piece*:ps                                   -> [self flatten: ps]
piece = {#push :a} {#pop}                           -> [#()]
      | {#loadLocal :k} {#pop}                      -> [#()]
      | {#dup} {#storeLocal :k} {#pop}              -> [{{#storeLocal. k}}]
      | {#jump :l} &label(l)                        -> [#()]
      | {#push :a} {#jf :l} ?[a isInteger and: [a ~= 0]] -> [#()]
      | {#push :a} {#jf :l} ?[a = 0]                -> [{{#jump. l}}]
      | {#ret :n} {#jump :l}                        -> [{{#ret. n}}]
      | :i                                          -> [{i}]
label(l) = {#label :m} ?[m = l]
' ]
  flatten: pieces [ | r | r := OrderedCollection new. pieces do: [:p | r addAll: p]. ^r ]
]

Object subclass: SysCompiler [
  | program env unit source lineStarts installed loadedModules baseProgram cells
    fn code slots slotNames labelCount frames noLines ops inlinable scans aliases pureBodies effects invariants
    evaluating heldInvariants lispInlines |
  "compile, vérifie et installe : l'unité installée"
  SysCompiler class >> load: aString [ ^self new load: aString named: 'smalltalk-systeme' ]
  SysCompiler class >> load: aString named: aName [ ^self new load: aString named: aName ]
  "évaluation (épique #299, étape 10g) : aString, corps d'une méthode du dialecte (une valeur se rend
   par ^), compilé en une unité courte (module SysDoIt, redéfini à chaque fois) et exécuté à son
   installation ; rend le mot rendu (entier), comme Lisp evaluate: rendait la valeur de sa dernière
   forme. Sans le Lisp ni le service de compilation de la VM :
     SysCompiler evaluate: '^Lisp call: ''heap-verify'''"
  SysCompiler class >> evaluate: aString [ ^self new evaluate: aString ]
  "numéros des instructions de la VM (ordre de déclaration de src/instr.rs, jamais changé)"
  SysCompiler class >> opcodes [
    | d |
    d := Dictionary new.
    #(#nop #halt #push #pop #dup #print #putChar #readKey #flush #termSize #sti #cli #setHandler #raise #setIrqKey
      #setQuantum #clock #idle #idleQuiet #inputReady #sys #trap #add #sub #mul #div #mod #neg #addOvf #subOvf #mulOvf
      #and #or #xor #not #shl #shr #shru #eq #neq #gt #gte #lt #lte #jump #jt #jf #alloc #free #loadLocal #storeLocal
      #load #store #load8 #load16 #load32 #load8s #load16s #load32s #store8 #store16 #store32 #memCopy #memFill #memCmp
      #strLen #memFind #memHash #cas #xchg #fetchAdd #fetchAnd #fetchOr #fetchXor #call #ret #callIndirect #fp #fAdd
      #fSub #fMul #fDiv #fNeg #fLt #fLte #fEq #iToF #fToI #fMath #fBin #fToText #textToF #jumpTable #irqWanted)
      doWithIndex: [:op :k | d at: op put: k - 1].
    ^d
  ]

  "--- entrées"
  load: aString named: aName [
    | u |
    u := self compile: aString named: aName.
    u install.
    self noteInstalled: u.
    ^u
  ]
  evaluate: aString [
    evaluating := true.
    ^(self compile: 'SysModule subclass: SysDoIt [
  SysDoIt class >> doIt [
' , aString , '
  ]
]' named: 'evaluate') install
  ]
  "analyse, vérification des types (un problème refuse tout), puis compilation contre le runtime"
  compile: aString named: aName [
    | p problems |
    p := SysAnalyzer analyze: aString including: ((SysAnalyzer includesBase: aString) ifTrue: [self baseProgram]).
    problems := SysTypeChecker check: p.
    problems isEmpty ifFalse: [^SysCompileError new signal: problems first description].
    ^self compileProgram: p named: aName
  ]
  compileProgram: aProgram named: aName [
    program := aProgram.
    lispInlines := nil.
    source := aProgram source.
    self computeLineStarts.
    unit := SysUnit name: aName source: source.
    unit compiler: self.
    env := SysEnvironment functions: self functionNames globals: self globalNames.
    self generate.
    self layout: unit at: env codeSize cell: env firstCell file: env fileCount.
    ^unit
  ]
  "--- objet de l'amorçage (étape 6, docs/smalltalk-systeme.md) : le module compilé, sans rien
   installer, en instructions symboliques (appels, globales et chaînes par leur nom) : il ne dépend
   pas des adresses du runtime qui l'a produit. Une fonction prend son nom Lisp (<lisp:>), qu'elle
   remplace à la construction ; les autres gardent Module>>sélecteur."
  objectOf: aString named: aName [
    | w |
    w := WriteStream on: String new.
    self writeObjectOf: aString named: aName on: w.
    ^w contents
  ]
  "objet d'un programme autonome (programmes de test de la VM, tests/vm, étape 10i-3a) : ses modules
   sans globale ni initialisation du runtime, lié par le lieur avec sa fonction d'entrée (main!)"
  SysCompiler class >> programObjectOf: aString named: aName [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: 'sysobj 2'; nl.
    self new writeObjectOf: aString named: aName on: w.
    ^w contents
  ]
  writeObjectOf: aString named: aName on: w [
    | names u globals |
    u := self compile: aString named: aName.
    names := Dictionary new.
    self compiledFunctions do: [:f | names at: (self lispName: f) put: (f lispName ifNil: [self lispName: f])].
    w nextPutAll: 'module '; nextPutAll: aName asString; nl.
    w nextPutAll: 'source '; print: source size; nl; nextPutAll: source; nl.
    globals := OrderedCollection new.
    program ownModules do: [:m | m globals keysAndValuesDo: [:g :v | globals add: {self globalName: g in: m. self wordOf: v}]].
    (globals asSortedCollection: [:a :b | a first <= b first]) do: [:g |
      w nextPutAll: 'global '; nextPutAll: g first; space; print: (g at: 2); nl].
    (u writtenNames asSortedCollection: [:a :b | a <= b]) do: [:n | w nextPutAll: 'written '; nextPutAll: n; nl].
    self writePieces: u names: names only: nil suffix: '' on: w.
    "versions désoptimisées des dépendants d'un invariant (nom@deopt), compilées sans le pli : la
     rupture renvoie l'entrée de chaque dépendant vers elles, sans compiler (RuntimeInvariant>>break:) ;
     le pli ne touche que la génération : le programme déjà analysé et vérifié resservi (#325)"
    (aString includesSubstring: '<invariant: ') ifTrue: [| deps d du dnames |
      deps := Set new.
      self invariantDependents do: [:l | deps addAll: l].
      d := SysCompiler new assumeInvariantsBroken; yourself.
      du := d compileProgram: program named: aName.
      dnames := Dictionary new.
      d compiledFunctions do: [:f | dnames at: (d lispName: f) put: (f lispName ifNil: [d lispName: f])].
      d writePieces: du names: dnames only: deps suffix: self class deoptSuffix on: w]
  ]
  "suffixe du nom de la version désoptimisée d'un dépendant d'invariant"
  SysCompiler class >> deoptSuffix [ ^'@deopt' ]
  "pièces de l'unité u (fonctions compilées) ; only : noms à écrire (nil : toutes), suffix ajouté au nom
   de la définition (les appels gardent leurs noms)"
  writePieces: u names: names only: aSet suffix: aSuffix on: w [
    u pieces do: [:p | | f |
      f := p at: 2.
      (f notNil and: [aSet isNil or: [aSet includes: (names at: p first)]]) ifTrue: [
        w nextPutAll: 'function '; nextPutAll: (names at: p first) , aSuffix; space; print: f numArgs;
          space; print: (self lineOf: f node); space; print: (self endLineOf: f node); nl.
        w nextPutAll: 'params'. f argumentNames do: [:x | w space; nextPutAll: x asString]. w nl.
        w nextPutAll: 'locals'. (p at: 4) do: [:x | w space; nextPutAll: (x isEmpty ifTrue: ['-'] ifFalse: [x asString])]. w nl.
        (p at: 3) do: [:i | self writeObjectInstruction: i names: names on: w].
        w nextPutAll: 'end'; nl]]
  ]
  writeObjectInstruction: i names: names on: w [
    | op |
    op := i first.
    w space; nextPutAll: op.
    op == #pushStr ifTrue: [w space. 1 to: (i at: 2) size do: [:k | | v | v := (i at: 2) basicAt: k.
      w nextPut: ('0123456789abcdef' at: v // 16 + 1); nextPut: ('0123456789abcdef' at: v \\ 16 + 1)]. ^w nl].
    (op == #call or: [op == #pushFn]) ifTrue: [w space; nextPutAll: (names at: (i at: 2) ifAbsent: [i at: 2])]
      ifFalse: [i size > 1 ifTrue: [| a | a := i at: 2. w space. a isString ifTrue: [w nextPutAll: a] ifFalse: [w print: a]]].
    i size > 2 ifTrue: [w space; print: (i at: 3)].
    w nl
  ]
  "fonctions installées par ce compilateur : nom → empreinte (sources de la fonction et des inlinées)"
  installed [ ^installed ifNil: [installed := Dictionary new] ]
  noteInstalled: u [
    u compiled do: [:k | self installed at: k first put: (k at: 2)].
    program ownModules do: [:m | self loadedModules at: m name put: m]
  ]
  "modules installés par ce compilateur, de tous ses programmes (nom -> module)"
  loadedModules [ ^loadedModules ifNil: [loadedModules := Dictionary new] ]

  "--- noms"
  lispName: f [ ^f module name asString , '>>' , f selector asString ]
  globalName: g in: m [ ^m name asString , '.' , g asString ]
  "SysRtBase analysé une fois par compilateur (≈ 1,5 s), pour tous les modules qu'il charge"
  baseProgram [ ^baseProgram ifNil: [baseProgram := SysAnalyzer analyzeBase] ]
  "celui d'un autre compilateur (modules de l'objet de l'amorçage, #325 : ≈ 0,9 G instructions par
   module) ; lu seulement, comme pour plusieurs modules d'un même compilateur"
  baseProgram: aProgram [ baseProgram := aProgram ]
  "SysRtBase s'il a été analysé, sinon nil"
  analyzedBase [ ^baseProgram ]
  "nom d'appel de g : celui de son unité (Module>>sélecteur), ou son nom Lisp s'il vient d'un module inclus"
  callNameOf: g [
    (program isIncluded: g module) ifFalse: [^self lispName: g].
    ^g lispName ifNil: [SysCompileError new signal: (self lispName: g) , ' : fonction d''un module inclus, sans nom Lisp ni inlinable']
  ]
  compiledFunctions [
    | r |
    r := OrderedCollection new.
    program ownModules do: [:m | m functions do: [:f | (f isConstant or: [f isExpand]) ifFalse: [r add: f]]].
    ^(r asSortedCollection: [:a :b | a module name < b module name or: [a module name = b module name and: [a node start <= b node start]]]) asArray
  ]
  functionNames [
    | r |
    r := Set new.
    self compiledFunctions do: [:f | r add: (self lispName: f)].
    program ownModules do: [:m | m functions do: [:f | r addAll: ((self scanOf: f) at: 1)]].
    program modules do: [:m | (program isIncluded: m) ifTrue: [m functions do: [:f |
      f lispName notNil ifTrue: [r add: f lispName].
      "une fonction <inline> d'un module inclus peut être inlinée par Lisp call: : ses appels aussi"
      (f hasPragma: #inline) ifTrue: [r addAll: ((self scanOf: f) at: 1)]]]].
    program structs isEmpty ifFalse: [r add: 'xmalloc'].
    ^r asArray
  ]
  globalNames [
    | r |
    r := Set new.
    program modules do: [:m |
      m globals keysDo: [:g | r add: (self globalName: g in: m)].
      m functions do: [:f | r addAll: ((self scanOf: f) at: 2)]].
    ^r asArray
  ]
  "ce que l'arbre d'une fonction contient, en un parcours : {fonctions Lisp appelées. globales Lisp.
   fonctions du module appelées. variables de blocs. locaux affectés. nombre de nœuds}"
  scanOf: f [
    scans isNil ifTrue: [scans := IdentityDictionary new].
    ^scans at: f ifAbsent: [scans at: f put: (self scan: f)]
  ]
  scan: f [
    | calls globals callees blockArgs assigned n uses |
    calls := Set new. globals := Set new. callees := OrderedCollection new. blockArgs := OrderedCollection new.
    assigned := Set new. n := 0. uses := Dictionary new.
    self tree: f tree do: [:t | | tag |
      n := n + 1.
      tag := t first.
      tag == #local ifTrue: [uses at: (t at: 2) put: (uses at: (t at: 2) ifAbsent: [0]) + 1].
      tag == #send ifTrue: [| rcv |
        rcv := t at: 3.
        (rcv first == #builtin and: [(rcv at: 2) == #Lisp]) ifTrue: [
          "addressOf: : une fonction ou une globale"
          (t at: 2) == #addressOf: ifTrue: [calls add: ((t at: 4) first at: 2). globals add: ((t at: 4) first at: 2)]
            ifFalse: [((t at: 2) startsWith: 'call:') ifTrue: [calls add: ((t at: 4) first at: 2)] ifFalse: [globals add: ((t at: 4) first at: 2)]]].
        (rcv first == #self or: [rcv first == #module]) ifTrue: [| g |
          g := self functionCalledBy: t in: f module.
          (g notNil and: [(callees includes: g) not]) ifTrue: [callees add: g]]].
      tag == #block ifTrue: [(t at: 2) do: [:a | (blockArgs includes: a) ifFalse: [blockArgs add: a]]].
      (tag == #assign and: [(t at: 2) first == #local]) ifTrue: [assigned add: ((t at: 2) at: 2)]].
    "(#704) a dispatch function also calls the bytecode handlers of its module"
    (f hasPragma: #opDispatch) ifTrue: [
      f module functions do: [:g | (g opcodes notEmpty and: [(callees includes: g) not]) ifTrue: [callees add: g]]].
    ^{calls. globals. callees. blockArgs. assigned. n. uses}
  ]
  "t := argument (instruction du niveau principal), l'argument n'étant lu nulle part ailleurs et t
   pas avant : t prend la case de l'argument (le Smalltalk n'affecte pas un argument, le Lisp si)"
  argumentAliasesOf: f [
    | r uses ss seen |
    r := Dictionary new.
    uses := (self scanOf: f) at: 7.
    ss := f tree at: 2.
    seen := Set new.
    ss do: [:st |
      ((st first == #assign and: [(st at: 2) first == #local and: [(st at: 3) first == #local]])
        and: [| t a | t := (st at: 2) at: 2. a := (st at: 3) at: 2.
          (f temporaryNames includes: t) and: [(f argumentNames includes: a) and: [(uses at: a) = 1
            and: [(seen includes: t) not and: [(r includesKey: t) not and: [(r includes: a) not]]]]]])
        ifTrue: [r at: ((st at: 2) at: 2) put: ((st at: 3) at: 2)]
        ifFalse: [self tree: st do: [:x | x first == #local ifTrue: [seen add: (x at: 2)]]]].
    ^r
  ]
  tree: t do: aBlock [
    t isArray ifFalse: [^self].
    (t notEmpty and: [t first isSymbol]) ifTrue: [aBlock value: t].
    t do: [:e | self tree: e do: aBlock]
  ]
  functionCalledBy: t in: m [
    | rcv owner |
    rcv := t at: 3.
    owner := rcv first == #self ifTrue: [m] ifFalse: [program moduleNamed: (rcv at: 2)].
    ^owner functionAt: (t at: 2)
  ]

  "--- lignes (début de chaque ligne, recherche dichotomique)"
  computeLineStarts [ lineStarts := program lineStarts ]
  lineAt: offset [
    | lo hi mid |
    lo := 1. hi := lineStarts size.
    [lo < hi] whileTrue: [
      mid := lo + hi + 1 // 2.
      (lineStarts at: mid) <= offset ifTrue: [lo := mid] ifFalse: [hi := mid - 1]].
    ^lo
  ]
  lineOf: node [ ^node start isNil ifTrue: [node line ifNil: [1]] ifFalse: [self lineAt: node start] ]
  endLineOf: node [ ^node stop isNil ifTrue: [self lineOf: node] ifFalse: [self lineAt: (node stop - 1 max: 0)] ]

  "--- unité : globales, fonctions, initialisation, assemblage"
  generate [
    | pieces |
    cells := OrderedCollection new.
    program ownModules do: [:m | (m globals keys asSortedCollection: [:a :b | a <= b]) do: [:g | | n |
      n := self globalName: g in: m.
      (env addressOf: n) isNil ifTrue: [cells add: n]]].
    env firstCell + cells size > env cellLimit ifTrue: [^SysCompileError new signal: 'plus de cellules libres pour les globales'].
    pieces := OrderedCollection new.
    self compiledFunctions do: [:f | | key name |
      name := self lispName: f.
      key := self fingerprintOf: f.
      ((env entryOf: name) notNil and: [(self installed at: name ifAbsent: [nil]) = key]) ifFalse: [
        pieces add: {name. f. self peephole: (self functionCode: f). slotNames asArray}.
        unit compiled add: {name. key}]].
    pieces add: {'(init) ' , unit name. nil. self peephole: self initCode. #()}.
    unit pieces: pieces
  ]
  "disposition de l'unité à partir de la fin actuelle du code et des globales"
  layout: aUnit [
    | r |
    r := LispEnvironment primQuery: 26 with: {#(). #()}.
    self layout: aUnit at: (r at: 1) cell: (r at: 2) file: (r at: 4)
  ]
  layout: aUnit at: origin cell: firstCell file: fileIndex [
    | entries pos all pieces |
    unit := aUnit.
    unit clearLayout.
    unit origin: origin; firstCell: firstCell; fileIndex: fileIndex.
    cells doWithIndex: [:n :k | unit newGlobals add: {n. (firstCell + k - 1) * 8}].
    entries := Dictionary new.
    pos := unit origin.
    pieces := unit pieces.
    pieces do: [:p | entries at: p first put: pos. pos := pos + (self sizeOf: (p at: 3))].
    all := OrderedCollection new.
    pieces do: [:p | | entry f ins |
      entry := entries at: p first.
      f := p at: 2.
      ins := self assemble: (p at: 3) at: entry entries: entries.
      all addAll: ins.
      unit functions add: {p first. entry. entry + ins size.
        f isNil ifTrue: [#()] ifFalse: [f argumentNames collect: [:a | a asString]].
        p at: 4.
        f isNil ifTrue: [1] ifFalse: [self lineOf: f node].
        f isNil ifTrue: [1] ifFalse: [self endLineOf: f node]}.
      (f notNil and: [(env entryOf: p first) notNil]) ifTrue: [unit patches add: {env entryOf: p first. entry}]].
    unit code: all asArray.
    unit initIndex: (entries at: '(init) ' , unit name) - unit origin
  ]
  "empreinte d'une fonction : son source et ceux des fonctions qu'elle peut inliner"
  fingerprintOf: f [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: (program sourceOfFunction: f).
    ((self scanOf: f) at: 3) do: [:g | (g isExpand or: [self canInline: g]) ifTrue: [s nextPutAll: (program sourceOfFunction: g)]].
    "(#704) a dispatch function depends on which functions handle which bytecodes"
    (f hasPragma: #opDispatch) ifTrue: [
      ((f module functions values select: [:g | g opcodes notEmpty]) asSortedCollection: [:a :b | a selector <= b selector])
        do: [:g | s nextPutAll: g selector; print: g opcodes]].
    ^s contents
  ]
  sizeOf: instrs [ ^(instrs reject: [:i | i first == #label or: [i first == #line]]) size ]
  "initialisation : les globales nouvelles prennent leur valeur ; une globale déjà là garde la sienne"
  initCode [
    code := OrderedCollection new.
    program modules do: [:m | m globals keysAndValuesDo: [:g :v | | n |
      n := self globalName: g in: m.
      (cells includes: n) ifTrue: [
        self emit: #pushCell with: n; emit: #push with: (self wordOf: v); emit: #store]]].
    "unité d'une évaluation : l'initialisation rend la valeur de SysDoIt doIt"
    evaluating == true
      ifTrue: [self emit: #call with: 'SysDoIt>>doIt' with: 0]
      ifFalse: [self emit: #push with: 0].
    self emit: #ret with: 1.
    ^code
  ]
  wordOf: v [
    v == true ifTrue: [^1].
    v == false ifTrue: [^0].
    v isCharacter ifTrue: [^v value].
    ^v
  ]
  "lucarne, écrite à la main (la grammaire SysPeephole, mêmes règles, coûtait le quart de la compilation) ;
   un seul passage de gauche à droite, comme la grammaire, qui reste son oracle dans les tests"
  peephole: instrs [
    | out i n a b c |
    out := OrderedCollection new: instrs size.
    i := 1. n := instrs size.
    [i <= n] whileTrue: [
      a := instrs at: i.
      b := i < n ifTrue: [instrs at: i + 1] ifFalse: [#(#none)].
      c := i + 1 < n ifTrue: [instrs at: i + 2] ifFalse: [#(#none)].
      ((a first == #push or: [a first == #loadLocal]) and: [a size = 2 and: [b first == #pop and: [b size = 1]]])
        ifTrue: [i := i + 2]
        ifFalse: [(a first == #dup and: [b first == #storeLocal and: [c first == #pop and: [c size = 1]]])
          ifTrue: [out add: b. i := i + 3]
          ifFalse: [(a first == #jump and: [b first == #label and: [(a at: 2) = (b at: 2)]])
            ifTrue: [i := i + 1]
            ifFalse: [(a first == #push and: [a size = 2 and: [b first == #jf]])
              ifTrue: [
                ((a at: 2) isInteger and: [(a at: 2) ~= 0]) ifFalse: [(a at: 2) = 0 ifTrue: [out add: {#jump. b at: 2}] ifFalse: [out add: a; add: b]].
                i := i + 2]
              ifFalse: [(a first == #ret and: [b first == #jump])
                ifTrue: [out add: a. i := i + 2]
                ifFalse: [out add: a. i := i + 1]]]]]].
    ^out asArray
  ]
  "étiquettes → adresses, appels → entrées ; instructions encodables {opcode. a. b}"
  assemble: instrs at: entry entries: entries [
    | addr labels out lastLine |
    ops isNil ifTrue: [ops := self class opcodes].
    labels := Dictionary new.
    addr := entry.
    instrs do: [:i |
      i first == #label ifTrue: [labels at: (i at: 2) put: addr] ifFalse: [i first == #line ifFalse: [addr := addr + 1]]].
    out := OrderedCollection new.
    addr := entry.
    instrs do: [:i | | op |
      op := i first.
      op == #line
        ifTrue: [lastLine = (i at: 2) ifFalse: [unit lines add: {addr. i at: 2}. lastLine := i at: 2]]
        ifFalse: [op == #label ifFalse: [
          out add: (self encode: i ops: ops labels: labels entries: entries index: addr - unit origin).
          addr := addr + 1]]].
    ^out
  ]
  encode: i ops: ops labels: labels entries: entries index: k [
    | op t |
    op := i first.
    (op == #jump or: [op == #jt or: [op == #jf]]) ifTrue: [^{ops at: op. labels at: (i at: 2). 0}].
    op == #pushStr ifTrue: [unit strings add: {k. i at: 2}. ^{ops at: #push. 0. 0}].
    op == #pushFn ifTrue: [^{ops at: #push. self entryOf: (i at: 2) in: entries. 0}].
    op == #pushCell ifTrue: [^{ops at: #push. self cellAddressOf: (i at: 2). 0}].
    op == #pushGlobal ifTrue: [^{ops at: #push. env addressOf: (i at: 2). 0}].
    op == #pushHeap ifTrue: [^{ops at: #push. env perform: ((i at: 2) == #base ifTrue: [#heapBase] ifFalse: [(i at: 2) == #end ifTrue: [#heapEnd] ifFalse: [i at: 2]]). 0}].
    op == #call ifTrue: [
      t := i at: 2.
      t isString ifTrue: [t := self entryOf: t in: entries].
      ^{ops at: #call. t. i at: 3}].
    ^{ops at: op. i size > 1 ifTrue: [i at: 2] ifFalse: [0]. 0}
  ]
  "globale du module : nouvelle (posée à la disposition) ou déjà là"
  cellAddressOf: aName [
    unit newGlobals do: [:g | g first = aName ifTrue: [^g at: 2]].
    ^env addressOf: aName
  ]
  entryOf: aName in: entries [
    ^entries at: aName ifAbsent: [(env entryOf: aName) ifNil: [SysCompileError new signal: 'fonction inconnue : ' , aName]]
  ]

  "--- émission"
  emit: op [ code add: {op} ]
  emit: op with: a [ code add: {op. a} ]
  emit: op with: a with: b [ code add: {op. a. b} ]
  newLabel [ labelCount := labelCount + 1. ^labelCount ]
  place: l [ code add: {#label. l} ]
  noteLine: node [
    | n |
    (noLines or: [node isNil]) ifTrue: [^self].
    n := self lineOf: node.
    code add: {#line. n}
  ]
  newSlot: aName [ slotNames add: aName asString. ^slotNames size - 1 ]

  "--- fonctions : cadre (arguments à -n…-1, locaux à 0…), corps, Ret 1"
  functionCode: f [
    | scope n |
    aliases := Dictionary new.
    fn := f.
    code := OrderedCollection new.
    slotNames := OrderedCollection new.
    labelCount := 0.
    noLines := false.
    scope := Dictionary new.
    n := f numArgs.
    f argumentNames doWithIndex: [:a :k | scope at: a put: k - n - 1].
    aliases := self argumentAliasesOf: f.
    f temporaryNames do: [:t | scope at: t put: ((aliases includesKey: t) ifTrue: [scope at: (aliases at: t)] ifFalse: [self newSlot: t])].
    ((self scanOf: f) at: 4) do: [:a | (scope includesKey: a) ifFalse: [scope at: a put: (self newSlot: a)]].
    frames := OrderedCollection with: {f. scope. false}.
    self emit: #alloc with: 0.
    self body: (f tree at: 2).
    slotNames isEmpty ifTrue: [code removeFirst] ifFalse: [code at: 1 put: {#alloc. slotNames size}].
    ^code
  ]
  body: statements [
    statements do: [:s |
      (s first == #assign and: [(s at: 2) first == #local and: [(s at: 3) first == #local and: [(aliases at: ((s at: 2) at: 2) ifAbsent: [nil]) = ((s at: 3) at: 2)]]])
        ifFalse: [self noteLine: s last. self effect: s]].
    (statements notEmpty and: [statements last first == #return]) ifFalse: [self emit: #push with: 0; emit: #ret with: 1]
  ]
  "fonction en cours (celle d'un corps inliné compris) et résolution des noms"
  current [ ^frames last first ]
  slotOf: aName [
    frames reverseDo: [:fr | | v |
      v := (fr at: 2) at: aName ifAbsent: [nil].
      v notNil ifTrue: [^v].
      (fr at: 3) ifFalse: [^SysCompileError new signal: 'nom inconnu : ' , aName]].
    ^SysCompileError new signal: 'nom inconnu : ' , aName
  ]
  "un argument substitué (local de l'appelant, constante) se compile dans le cadre de l'appelant"
  inCallerOf: aSymbol do: aBlock [
    | saved k r |
    k := frames size.
    [k > 1 and: [((frames at: k) at: 2) includesKey: aSymbol]] whileFalse: [k := k - 1].
    saved := frames.
    frames := frames copyFrom: 1 to: k - 1.
    r := aBlock ensure: [frames := saved].
    ^r
  ]

  "--- constantes pliées : entier ou nil"
  constantOf: t [
    | tag a b sel |
    tag := t first.
    tag == #lit ifTrue: [
      (t at: 2) isInteger ifTrue: [^t at: 2].
      (t at: 2) isCharacter ifTrue: [^(t at: 2) value].
      ^nil].
    tag == #local ifTrue: [| v | v := self slotOf: (t at: 2). ^v isArray ifTrue: [self inCallerOf: (t at: 2) do: [self constantOf: v first]] ifFalse: [nil]].
    tag == #send ifFalse: [^nil].
    sel := t at: 2.
    "valeur pliée d'un invariant (<invariant:>) : la constante de son corps"
    (((t at: 3) first == #self or: [(t at: 3) first == #module]) and: [(t at: 4) isEmpty]) ifTrue: [| f |
      f := self functionCalledBy: t in: self current module.
      ^(f notNil and: [f invariant notNil and: [(f tree at: 2) size = 1 and: [((f tree at: 2) first) first == #return]]])
        ifTrue: [self constantOf: ((f tree at: 2) first at: 2)]
        ifFalse: [nil]].
    "conditionnelle dont la condition est constante et la branche prise une seule expression
     constante (prédicat d'un invariant : (Lisp at: 'inv-…') ifTrue: [0] ifFalse: […])"
    ((sel == #ifTrue:ifFalse: or: [sel == #ifFalse:ifTrue:]) and: [(t at: 4) size = 2]) ifTrue: [| k branch |
      k := self constantOf: (t at: 3).
      k isNil ifTrue: [^nil].
      branch := (t at: 4) at: (((k ~= 0) = (sel == #ifTrue:ifFalse:)) ifTrue: [1] ifFalse: [2]).
      ^(branch first == #block and: [(branch at: 3) size = 1]) ifTrue: [self constantOf: ((branch at: 3) first)] ifFalse: [nil]].
    "fait d'un invariant du runtime qui tient : 1 (voir invariantFolded:)"
    ((t at: 3) first == #builtin and: [((t at: 3) at: 2) == #Lisp and: [sel == #at: and: [self invariantFolded: ((t at: 4) first at: 2)]]]) ifTrue: [^1].
    ((t at: 3) first == #builtin or: [(t at: 3) first == #self or: [(t at: 3) first == #module or: [(t at: 3) first == #struct]]]) ifTrue: [^nil].
    (self isControl: sel) ifTrue: [^nil].
    a := self constantOf: (t at: 3).
    a isNil ifTrue: [^nil].
    (t at: 4) isEmpty ifTrue: [
      sel == #negated ifTrue: [^self fit: a negated].
      sel == #not ifTrue: [^a = 0 ifTrue: [1] ifFalse: [0]].
      sel == #isZero ifTrue: [^a = 0 ifTrue: [1] ifFalse: [0]].
      ^nil].
    (t at: 4) size = 1 ifFalse: [^nil].
    b := self constantOf: (t at: 4) first.
    b isNil ifTrue: [^nil].
    sel == #+ ifTrue: [^self fit: a + b].
    sel == #- ifTrue: [^self fit: a - b].
    sel == #* ifTrue: [^self fit: a * b].
    (sel == #quo: and: [b ~= 0]) ifTrue: [^self fit: (a quo: b)].
    (sel == #rem: and: [b ~= 0]) ifTrue: [^self fit: (a rem: b)].
    sel == #bitAnd: ifTrue: [^a bitAnd: b].
    sel == #bitOr: ifTrue: [^a bitOr: b].
    sel == #bitXor: ifTrue: [^a bitXor: b].
    (sel == #<< and: [b >= 0 and: [b < 64]]) ifTrue: [^self fit: (a bitShift: b)].
    (sel == #>> and: [b >= 0 and: [b < 64]]) ifTrue: [^a bitShift: b negated].
    (sel == #>>> and: [b >= 0 and: [b < 64 and: [a >= 0]]]) ifTrue: [^a bitShift: b negated].
    (#(#< #<= #> #>= #= #~= #== #~~) includes: sel) ifTrue: [^(self compare: a with: b by: sel) ifTrue: [1] ifFalse: [0]].
    ^nil
  ]
  "entier de 64 bits, ou nil (laissé à la VM : son erreur de dépassement)"
  fit: n [ ^(n >= -9223372036854775808 and: [n <= 9223372036854775807]) ifTrue: [n] ifFalse: [nil] ]
  compare: a with: b by: sel [
    sel == #< ifTrue: [^a < b].
    sel == #<= ifTrue: [^a <= b].
    sel == #> ifTrue: [^a > b].
    sel == #>= ifTrue: [^a >= b].
    (sel == #= or: [sel == #==]) ifTrue: [^a = b].
    ^a ~= b
  ]

  "--- expressions : pour leur valeur (une valeur reste), pour effet (rien ne reste), en sauts"
  value: t [
    | c tag |
    c := self constantOf: t.
    c notNil ifTrue: [^self emit: #push with: c].
    tag := t first.
    tag == #lit ifTrue: [^self literal: (t at: 2)].
    tag == #local ifTrue: [^self readLocal: (t at: 2)].
    tag == #global ifTrue: [self pushGlobal: (t at: 2). ^self emit: #load].
    tag == #assign ifTrue: [^self assign: t value: true].
    tag == #return ifTrue: [^self return: t].
    tag == #send ifTrue: [^self send: t value: true].
    ^SysCompileError new signal: 'expression hors du dialecte : ' , tag
  ]
  effect: t [
    | tag |
    tag := t first.
    (tag == #lit or: [tag == #local or: [tag == #global]]) ifTrue: [^self].
    tag == #assign ifTrue: [^self assign: t value: false].
    tag == #return ifTrue: [^self return: t].
    tag == #send ifTrue: [^self send: t value: false].
    self value: t.
    self emit: #pop
  ]
  literal: v [
    v isString ifFalse: [^SysCompileError new signal: 'littéral hors du dialecte'].
    v isSymbol ifTrue: [^self emit: #pushFn with: self current module name asString , '>>' , v asString].
    self emit: #pushStr with: v
  ]
  readLocal: aName [
    | s |
    s := self slotOf: aName.
    s isArray ifTrue: [^self inCallerOf: aName do: [self value: s first]].
    self emit: #loadLocal with: s
  ]
  "adresse d'une globale du module : connue si elle existe déjà, sinon posée à la disposition"
  pushGlobal: g [
    | n |
    n := self globalName: g in: self current module.
    self emit: #pushCell with: n
  ]
  assign: t value: needValue [
    | target |
    target := t at: 2.
    target first == #local ifTrue: [| s |
      s := self slotOf: (target at: 2).
      s isArray ifTrue: [^SysCompileError new signal: 'affectation d''un argument substitué'].
      self value: (t at: 3).
      needValue ifTrue: [self emit: #dup].
      ^self emit: #storeLocal with: s].
    self pushGlobal: (target at: 2).
    self value: (t at: 3).
    self emit: #store.
    needValue ifTrue: [self pushGlobal: (target at: 2). self emit: #load]
  ]
  return: t [
    self value: (t at: 2).
    frames size > 1 ifFalse: [self emit: #ret with: 1]
  ]
  "instructions d'un bloc : toutes pour effet, la dernière pour sa valeur (0 si vide)"
  block: b value: needValue [
    | ss |
    ss := b at: 3.
    ss isEmpty ifTrue: [needValue ifTrue: [self emit: #push with: 0]. ^self].
    1 to: ss size - 1 do: [:k | self noteLine: (ss at: k) last. self effect: (ss at: k)].
    self noteLine: ss last last.
    needValue ifTrue: [self value: ss last] ifFalse: [self effect: ss last]
  ]
  endsWithReturn: b [ ^(b at: 3) notEmpty and: [(b at: 3) last first == #return and: [frames size = 1]] ]
  "la condition d'un bloc : toutes ses instructions pour effet, saut sur la dernière"
  block: b jumpIfFalse: l [
    | ss |
    ss := b at: 3.
    ss isEmpty ifTrue: [^self emit: #jump with: l].
    1 to: ss size - 1 do: [:k | self effect: (ss at: k)].
    self jumpIfFalse: ss last to: l
  ]
  block: b jumpIfTrue: l [
    | ss |
    ss := b at: 3.
    ss isEmpty ifTrue: [^self].
    1 to: ss size - 1 do: [:k | self effect: (ss at: k)].
    self jumpIfTrue: ss last to: l
  ]
  comparisonOp: sel [
    ^#(#< #lt #<= #lte #> #gt #>= #gte #= #eq #~= #neq #== #eq #~~ #neq) at: (#(#< #<= #> #>= #= #~= #== #~~) indexOf: sel) * 2 ifAbsent: [nil]
  ]
  isOperatorSend: t [ ^t first == #send and: [(t at: 3) first ~~ #builtin and: [(t at: 3) first ~~ #self and: [(t at: 3) first ~~ #module and: [(t at: 3) first ~~ #struct]]]] ]
  "(#713) a condition that calls a function inlined here whose body ends with ^e: the function is
   inlined with e compiled as the jump itself (jumpIfTrue:to: when aBoolean, else jumpIfFalse:to:), so
   an and:, or: or comparison in e jumps directly instead of leaving a value that is tested again.
   Answers false, with nothing emitted, when t is not such a call"
  inlinedJump: t ifTrue: aBoolean to: l [
    | g ss |
    (t first == #send and: [((t at: 3) first == #self or: [(t at: 3) first == #module]) and: [(self isControl: (t at: 2)) not]]) ifFalse: [^false].
    g := self functionCalledBy: t in: self current module.
    (g isNil or: [g isExpand]) ifTrue: [^false].
    ((self canInline: g) and: [(frames anySatisfy: [:fr | fr first == g]) not]) ifFalse: [^false].
    ss := g tree at: 2.
    (ss notEmpty and: [ss last first == #return]) ifFalse: [^false].
    self inline: g args: (t at: 4) value: {aBoolean. l} expand: false.
    ^true
  ]
  jumpIfFalse: t to: l [
    | c sel l2 |
    c := self constantOf: t.
    c notNil ifTrue: [c = 0 ifTrue: [self emit: #jump with: l]. ^self].
    (self isOperatorSend: t) ifTrue: [
      sel := t at: 2.
      sel == #and: ifTrue: [self jumpIfFalse: (t at: 3) to: l. ^self block: (t at: 4) first jumpIfFalse: l].
      sel == #or: ifTrue: [
        l2 := self newLabel.
        self jumpIfTrue: (t at: 3) to: l2.
        self block: (t at: 4) first jumpIfFalse: l.
        ^self place: l2].
      sel == #not ifTrue: [^self jumpIfTrue: (t at: 3) to: l].
      (self comparisonOp: sel) notNil ifTrue: [
        self value: (t at: 3); value: (t at: 4) first.
        ^self emit: (self comparisonOp: sel); emit: #jf with: l]].
    (self inlinedJump: t ifTrue: false to: l) ifTrue: [^self].
    self value: t.
    self emit: #jf with: l
  ]
  jumpIfTrue: t to: l [
    | c sel l2 |
    c := self constantOf: t.
    c notNil ifTrue: [c ~= 0 ifTrue: [self emit: #jump with: l]. ^self].
    (self isOperatorSend: t) ifTrue: [
      sel := t at: 2.
      sel == #or: ifTrue: [self jumpIfTrue: (t at: 3) to: l. ^self block: (t at: 4) first jumpIfTrue: l].
      sel == #and: ifTrue: [
        l2 := self newLabel.
        self jumpIfFalse: (t at: 3) to: l2.
        self block: (t at: 4) first jumpIfTrue: l.
        ^self place: l2].
      sel == #not ifTrue: [^self jumpIfFalse: (t at: 3) to: l].
      (self comparisonOp: sel) notNil ifTrue: [
        self value: (t at: 3); value: (t at: 4) first.
        ^self emit: (self comparisonOp: sel); emit: #jt with: l]].
    (self inlinedJump: t ifTrue: true to: l) ifTrue: [^self].
    self value: t.
    self emit: #jt with: l
  ]

  "--- envois"
  isControl: sel [
    ^#(#ifTrue: #ifFalse: #ifTrue:ifFalse: #ifFalse:ifTrue: #and: #or: #whileTrue: #whileFalse: #whileTrue #whileFalse
       #timesRepeat: #to:do: #to:by:do: #caseOf: #caseOf:otherwise: #ifOverflow:) includes: sel
  ]
  send: t value: v [
    | sel rcv |
    sel := t at: 2. rcv := t at: 3.
    (self isControl: sel) ifTrue: [^self control: t value: v].
    "x as: 'T' : conversion vue par les types seulement, sans code"
    sel == #as: ifTrue: [^v ifTrue: [self value: rcv] ifFalse: [self effect: rcv]].
    rcv first == #builtin ifTrue: [^self builtin: t value: v].
    rcv first == #struct ifTrue: [^self struct: t value: v].
    (rcv first == #self or: [rcv first == #module]) ifTrue: [^self call: t value: v].
    (#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: sel) ifTrue: [
      (t at: 4) do: [:a | self value: a].
      self value: rcv.
      self emit: #callIndirect with: (t at: 4) size.
      v ifFalse: [self emit: #pop].
      ^self].
    v ifFalse: [
      "une opération sans effet ne laisse rien : ses opérandes pour effet"
      (self constantOf: t) notNil ifTrue: [^self].
      (((t at: 4) isEmpty and: [sel ~~ #negated]) or: [(self comparisonOp: sel) notNil or: [#(#bitAnd: #bitOr: #bitXor:) includes: sel]])
        ifTrue: [self effect: rcv. (t at: 4) do: [:a | self effect: a]. ^self]].
    self operator: t
  ]
  "x + k1 + k2 → x + (k1 + k2) (comme le + à plusieurs termes du Lisp) : {x. k}"
  splitAddend: t [
    | k s |
    (t first == #send and: [((t at: 2) == #+ or: [(t at: 2) == #-]) and: [(self isOperatorSend: t) and: [(t at: 4) size = 1]]]) ifFalse: [^{t. 0}].
    k := self constantOf: (t at: 4) first.
    k isNil ifTrue: [^{t. 0}].
    s := self splitAddend: (t at: 3).
    k := self fit: ((t at: 2) == #+ ifTrue: [(s at: 2) + k] ifFalse: [(s at: 2) - k]).
    ^k isNil ifTrue: [{t. 0}] ifFalse: [{s first. k}]
  ]
  operator: t [
    | sel op s |
    sel := t at: 2.
    ((sel == #+ or: [sel == #-]) and: [(s := self splitAddend: t) first ~~ t]) ifTrue: [
      self value: s first.
      (s at: 2) = 0 ifTrue: [^self].
      ^(s at: 2) > 0
        ifTrue: [self emit: #push with: (s at: 2); emit: #add]
        ifFalse: [self emit: #push with: (s at: 2) negated; emit: #sub]].
    self value: (t at: 3).
    (t at: 4) isEmpty ifTrue: [
      sel == #not ifTrue: [^self emit: #not].
      sel == #negated ifTrue: [^self emit: #neg].
      sel == #isZero ifTrue: [^self emit: #push with: 0; emit: #eq].
      ^SysCompileError new signal: 'opérateur inconnu : ' , sel].
    self value: (t at: 4) first.
    op := (self comparisonOp: sel) ifNil: [
      #(#+ #add #- #sub #* #mul #quo: #div #rem: #mod #bitAnd: #and #bitOr: #or #bitXor: #xor #<< #shl #>> #shr #>>> #shru)
        at: (#(#+ #- #* #quo: #rem: #bitAnd: #bitOr: #bitXor: #<< #>> #>>>) indexOf: sel) * 2 ifAbsent: [nil]].
    op isNil ifTrue: [^SysCompileError new signal: 'opérateur inconnu : ' , sel].
    self emit: op
  ]

  "--- contrôle"
  control: t value: v [
    | sel rcv args |
    sel := t at: 2. rcv := t at: 3. args := t at: 4.
    (sel == #ifTrue: or: [sel == #ifFalse:]) ifTrue: [^self if: rcv then: args first else: nil negated: sel == #ifFalse: value: v].
    sel == #ifTrue:ifFalse: ifTrue: [^self if: rcv then: args first else: (args at: 2) negated: false value: v].
    sel == #ifFalse:ifTrue: ifTrue: [^self if: rcv then: args first else: (args at: 2) negated: true value: v].
    (sel == #and: or: [sel == #or:]) ifTrue: [^self shortCircuit: t value: v].
    (#(#whileTrue: #whileFalse: #whileTrue #whileFalse) includes: sel) ifTrue: [self while: t. v ifTrue: [self emit: #push with: 0]. ^self].
    sel == #timesRepeat: ifTrue: [self timesRepeat: t. v ifTrue: [self emit: #push with: 0]. ^self].
    (sel == #to:do: or: [sel == #to:by:do:]) ifTrue: [self toDo: t. v ifTrue: [self emit: #push with: 0]. ^self].
    (sel == #caseOf: or: [sel == #caseOf:otherwise:]) ifTrue: [^self caseOf: t value: v].
    sel == #ifOverflow: ifTrue: [self overflow: t. v ifFalse: [self emit: #pop]. ^self].
    ^SysCompileError new signal: 'contrôle inconnu : ' , sel
  ]
  if: c then: a else: b negated: neg value: v [
    | lElse lEnd k |
    "condition constante (invariant plié, constante du module) : seule la branche prise est compilée"
    k := self constantOf: c.
    k notNil ifTrue: [
      ^(k ~= 0) ~= neg
        ifTrue: [self block: a value: v]
        ifFalse: [b isNil ifTrue: [v ifTrue: [self emit: #push with: 0]] ifFalse: [self block: b value: v]]].
    lElse := self newLabel. lEnd := self newLabel.
    neg ifTrue: [self jumpIfTrue: c to: lElse] ifFalse: [self jumpIfFalse: c to: lElse].
    self block: a value: v.
    (b notNil or: [v]) ifTrue: [(self endsWithReturn: a) ifFalse: [self emit: #jump with: lEnd]].
    self place: lElse.
    b isNil
      ifTrue: [v ifTrue: [self emit: #push with: 0]]
      ifFalse: [self block: b value: v].
    self place: lEnd
  ]
  "valeur comme en Lisp : and → 0 ou la valeur du bloc, or → la première valeur non nulle"
  shortCircuit: t value: v [
    | lEnd lFalse |
    lEnd := self newLabel.
    v ifFalse: [
      (t at: 2) == #and: ifTrue: [self jumpIfFalse: (t at: 3) to: lEnd] ifFalse: [self jumpIfTrue: (t at: 3) to: lEnd].
      self block: (t at: 4) first value: false.
      ^self place: lEnd].
    (t at: 2) == #and: ifTrue: [
      lFalse := self newLabel.
      self jumpIfFalse: (t at: 3) to: lFalse.
      self block: (t at: 4) first value: true.
      self emit: #jump with: lEnd.
      self place: lFalse.
      self emit: #push with: 0.
      ^self place: lEnd].
    self value: (t at: 3).
    self emit: #dup; emit: #jt with: lEnd; emit: #pop.
    self block: (t at: 4) first value: true.
    self place: lEnd
  ]
  while: t [
    | sel lTop lEnd |
    sel := t at: 2.
    lTop := self newLabel. lEnd := self newLabel.
    self place: lTop.
    (sel == #whileTrue or: [sel == #whileFalse]) ifTrue: [
      sel == #whileTrue ifTrue: [self block: (t at: 3) jumpIfTrue: lTop] ifFalse: [self block: (t at: 3) jumpIfFalse: lTop].
      ^self].
    sel == #whileTrue: ifTrue: [self block: (t at: 3) jumpIfFalse: lEnd] ifFalse: [self block: (t at: 3) jumpIfTrue: lEnd].
    self block: (t at: 4) first value: false.
    self emit: #jump with: lTop.
    self place: lEnd
  ]
  timesRepeat: t [
    | n lTop lEnd |
    n := self newSlot: '(fois)'.
    lTop := self newLabel. lEnd := self newLabel.
    self value: (t at: 3).
    self emit: #storeLocal with: n.
    self place: lTop.
    self emit: #loadLocal with: n; emit: #push with: 0; emit: #gt; emit: #jf with: lEnd.
    self block: (t at: 4) first value: false.
    self emit: #loadLocal with: n; emit: #push with: 1; emit: #sub; emit: #storeLocal with: n.
    self emit: #jump with: lTop.
    self place: lEnd
  ]
  "i := début ; tant que i <= fin (pas négatif : >=) : corps, i := i + pas ; fin évaluée une fois"
  toDo: t [
    | args b step i limit c lTop lEnd |
    args := t at: 4.
    b := args last.
    step := args size = 3 ifTrue: [(args at: 2) at: 2] ifFalse: [1].
    i := self slotOf: (b at: 2) first.
    lTop := self newLabel. lEnd := self newLabel.
    self value: (t at: 3).
    self emit: #storeLocal with: i.
    c := self constantOf: args first.
    c isNil ifTrue: [
      limit := self newSlot: '(fin)'.
      self value: args first.
      self emit: #storeLocal with: limit].
    self place: lTop.
    self emit: #loadLocal with: i.
    c isNil ifTrue: [self emit: #loadLocal with: limit] ifFalse: [self emit: #push with: c].
    self emit: (step > 0 ifTrue: [#lte] ifFalse: [#gte]); emit: #jf with: lEnd.
    self block: b value: false.
    self emit: #loadLocal with: i; emit: #push with: step; emit: #add; emit: #storeLocal with: i.
    self emit: #jump with: lTop.
    self place: lEnd
  ]
  "(#704) the dispatch function of a module (<opDispatch>): its caseOf:otherwise: gets a case for each
   bytecode k that a function of the module handles (<op: k>) and that no written case takes, sorted by
   bytecode. The case is the otherwise block, whose dispatch through the table
   (fn := Memory at: table + (index * 8). fn value) becomes the index expression, for its effect, and a
   direct Call of the handler: a jump of the jump table and a Call instead of a CallIndirect. The
   handler is always called, never inlined, so profiles and backtraces still name it and a live runtime
   update of it (its entry becomes a jump) is followed without recompiling the dispatch function"
  opHandlersFor: t keyed: keyed [
    | r |
    r := OrderedCollection new.
    ((t at: 2) == #caseOf:otherwise: and: [self current hasPragma: #opDispatch]) ifFalse: [^r].
    self current module functions do: [:g |
      g opcodes do: [:k | ((keyed includesKey: k) or: [r anySatisfy: [:a | a key = k]]) ifFalse: [r add: k -> g]]].
    ^(r asSortedCollection: [:a :b | a key <= b key]) asArray
  ]
  "the bytecode read by fn := Memory at: table + (index * 8): the index expression (it reads the
   bytecode and moves past it), or the whole expression when it has another shape"
  opIndexOf: e [
    | sum prod |
    (e first == #send and: [(e at: 2) == #at: and: [(e at: 3) first == #builtin and: [((e at: 3) at: 2) == #Memory]]]) ifFalse: [^e].
    sum := (e at: 4) first.
    (sum first == #send and: [(sum at: 2) == #+]) ifFalse: [^e].
    prod := (sum at: 4) first.
    (prod first == #send and: [(prod at: 2) == #* and: [(prod at: 4) first first == #lit and: [((prod at: 4) first at: 2) = 8]]]) ifFalse: [^e].
    ^prod at: 3
  ]
  opArm: b handler: g value: needValue [
    | ss i |
    ss := b at: 3.
    i := (1 to: ss size) detect: [:k | | st |
        st := ss at: k.
        k > 1 and: [st first == #send and: [(st at: 2) == #value and: [(st at: 3) first == #local and: [(st at: 4) isEmpty and: [
          (ss at: k - 1) first == #assign and: [((ss at: k - 1) at: 2) first == #local and: [(((ss at: k - 1) at: 2) at: 2) = ((st at: 3) at: 2)]]]]]]]]
      ifNone: [^SysCompileError new signal: self current selector , ' : <opDispatch> without fn := … fn value in its otherwise block'].
    1 to: ss size do: [:k | | st |
      st := ss at: k.
      self noteLine: st last.
      k = (i - 1)
        ifTrue: [self effect: (self opIndexOf: (st at: 3))]
        ifFalse: [k = i
          ifTrue: [self emit: #call with: (self callNameOf: g) with: 0; emit: #pop]
          ifFalse: [(k = ss size and: [needValue]) ifTrue: [self value: st] ifFalse: [self effect: st]]]]
  ]
  "table de sauts : la valeur, une case par clé de 0 au maximum, le défaut, puis les cas"
  caseOf: t value: v [
    | cases keyed n lEnd lDef labels ops opLabels |
    cases := (t at: 4) first at: 2.
    keyed := Dictionary new.
    labels := cases collect: [:c | self newLabel].
    cases doWithIndex: [:c :k | | key |
      key := ((c at: 3) at: 3) first at: 2.
      key isArray ifTrue: [key do: [:x | keyed at: x put: (labels at: k)]] ifFalse: [keyed at: key put: (labels at: k)]].
    ops := self opHandlersFor: t keyed: keyed.
    opLabels := ops collect: [:a | self newLabel].
    ops doWithIndex: [:a :k | keyed at: a key put: (opLabels at: k)].
    n := (keyed keys inject: 0 into: [:m :x | m max: x]) + 1.
    lEnd := self newLabel. lDef := self newLabel.
    self value: (t at: 3).
    self emit: #jumpTable with: n.
    0 to: n - 1 do: [:x | self emit: #jump with: (keyed at: x ifAbsent: [lDef])].
    self place: lDef.
    (t at: 2) == #caseOf:otherwise:
      ifTrue: [self block: ((t at: 4) at: 2) value: v]
      ifFalse: [v ifTrue: [self emit: #push with: 0]].
    cases doWithIndex: [:c :k |
      self emit: #jump with: lEnd.
      self place: (labels at: k).
      self block: (c at: 4) first value: v].
    ops doWithIndex: [:a :k |
      self emit: #jump with: lEnd.
      self place: (opLabels at: k).
      self opArm: ((t at: 4) at: 2) handler: a value value: v].
    self place: lEnd
  ]
  "a op b : résultat et drapeau ; drapeau levé : le repli"
  overflow: t [
    | op lOk |
    op := t at: 3.
    self value: (op at: 3); value: (op at: 4) first.
    self emit: ((op at: 2) == #+ ifTrue: [#addOvf] ifFalse: [(op at: 2) == #- ifTrue: [#subOvf] ifFalse: [#mulOvf]]).
    lOk := self newLabel.
    self emit: #jf with: lOk; emit: #pop.
    self block: (t at: 4) first value: true.
    self place: lOk
  ]

  "--- appels de fonctions du module : inlinés, recopiés (<expand>) ou par Call"
  call: t value: v [
    | g |
    g := self functionCalledBy: t in: self current module.
    g isExpand ifTrue: [^self inline: g args: (t at: 4) value: v expand: true].
    ((self canInline: g) and: [(frames anySatisfy: [:fr | fr first == g]) not])
      ifTrue: [^self inline: g args: (t at: 4) value: v expand: false].
    (t at: 4) do: [:a | self value: a].
    self emit: #call with: (self callNameOf: g) with: g numArgs.
    v ifFalse: [self emit: #pop]
  ]
  "inlinée : <inline>, ou petite (une instruction ^e de peu de nœuds) ; jamais <noinline> ;
   ^ seulement en dernière instruction (sinon le corps ne se termine pas au même endroit)"
  canInline: g [
    inlinable isNil ifTrue: [inlinable := IdentityDictionary new].
    ^inlinable at: g ifAbsent: [inlinable at: g put: (self computeCanInline: g)]
  ]
  computeCanInline: g [
    | ss |
    (g hasPragma: #noinline) ifTrue: [^false].
    ss := g tree at: 2.
    (self returnsOnlyAtEnd: g) ifFalse: [
      (g hasPragma: #inline) ifTrue: [SysCompileError new signal: g printString , ' : <inline> avec un ^ ailleurs qu''à la fin'].
      ^false].
    (g hasPragma: #inline) ifTrue: [^true].
    ^ss size = 1 and: [ss first first == #return and: [(self nodeCount: ss first) <= 12 and: [(((self scanOf: g) at: 3) includes: g) not]]]
  ]
  returnsOnlyAtEnd: g [
    | ss |
    ss := g tree at: 2.
    (1 to: ss size) do: [:k | | s |
      s := ss at: k.
      self tree: (k = ss size ifTrue: [s first == #return ifTrue: [s at: 2] ifFalse: [s]] ifFalse: [s]) do: [:x |
        x first == #return ifTrue: [^false]]].
    ^true
  ]
  nodeCount: t [ | n | n := 0. self tree: t do: [:x | n := n + 1]. ^n ]
  "invariants du runtime dont dépend le code compilé de f : f emploie leur valeur pliée (<invariant:>),
   directement ou dans une fonction qu'elle inline"
  invariantFolded: aName [
    "la globale aName est le fait d'un invariant du runtime déclaré dans le module en cours
     (<invariant: 'inv-…'>) et il tient (sa globale vaut 1) : sa lecture vaut la constante 1, et la
     branche qu'il ferme disparaît. Rompu (RuntimeInvariant>>break:), la lecture est compilée : toute
     compilation qui suit la rupture lit le drapeau (épique #299, étape 10h-4a)"
    | m |
    (aName isString and: [aName startsWith: 'inv-']) ifFalse: [^false].
    frames isNil ifTrue: [^false].
    frames isEmpty ifTrue: [^false].
    m := self current module.
    (m functions values anySatisfy: [:f | f invariant = aName]) ifFalse: [^false].
    ^self invariantHolds: aName
  ]
  "compilation pour les versions désoptimisées : aucun invariant ne tient"
  assumeInvariantsBroken [ heldInvariants := #broken ]
  invariantHolds: aName [
    heldInvariants == #broken ifTrue: [^false].
    heldInvariants isNil ifTrue: [heldInvariants := Dictionary new].
    ^heldInvariants at: aName ifAbsentPut: [| g | g := LispEnvironment runtime globalNamed: aName. g notNil and: [g value = 1]]
  ]
  invariantsOf: f [
    invariants isNil ifTrue: [invariants := IdentityDictionary new].
    f invariant notNil ifTrue: [^Set with: f invariant].
    ^invariants at: f ifAbsent: [| r |
      invariants at: f put: Set new.
      r := Set new.
      self tree: (f tree at: 2) do: [:t |
        (t first == #send and: [(t at: 3) first == #self or: [(t at: 3) first == #module]]) ifTrue: [| h |
          h := self functionCalledBy: t in: f module.
          h notNil ifTrue: [
            h invariant notNil
              ifTrue: [r add: h invariant]
              ifFalse: [(h isExpand or: [self canInline: h]) ifTrue: [r addAll: (self invariantsOf: h)]]]]].
      invariants at: f put: r]
  ]
  "invariant -> noms (Lisp, sinon Module>>sélecteur) des fonctions compilées qui en dépendent, triés"
  invariantDependents [
    | d |
    d := Dictionary new.
    self compiledFunctions do: [:f |
      f invariant isNil ifTrue: [
        (self invariantsOf: f) do: [:i | (d at: i ifAbsentPut: [SortedCollection new]) add: (f lispName ifNil: [self lispName: f])]]].
    ^d
  ]
  "argument substitué tel quel (règle du compilateur Lisp, src/lang/opt.rs substitutable) : il ne fait
   que lire, les arguments suivants aussi, le paramètre est lu une fois hors d'une boucle ; s'il lit la
   mémoire ou une globale, le corps n'appelle rien et n'écrit ni la mémoire ni ces globales"
  substitutable: a later: rest param: p in: g [
    | r e n |
    r := self pureReads: a.
    r isNil ifTrue: [^false].
    (rest allSatisfy: [:x | (self pureReads: x) notNil]) ifFalse: [^false].
    n := self readsOf: p in: (g tree at: 2) looped: false.
    n = 1 ifFalse: [^false].
    (r first not and: [r last isEmpty]) ifTrue: [^true].
    e := self effectsOf: g.
    (e at: 1) ifTrue: [^false].
    (r first and: [e at: 2]) ifTrue: [^false].
    ^(r last anySatisfy: [:x | (e at: 3) includes: x]) not
  ]
  "lectures d'un paramètre (nombre ; une lecture dans une boucle compte pour deux)"
  readsOf: p in: t looped: looped [
    | n inner |
    t isArray ifFalse: [^0].
    (t notEmpty and: [t first == #local and: [t size >= 2 and: [(t at: 2) == p]]]) ifTrue: [^looped ifTrue: [2] ifFalse: [1]].
    inner := looped or: [t notEmpty and: [t first == #send and: [#(#whileTrue: #whileFalse: #whileTrue #whileFalse #timesRepeat: #to:do: #to:by:do:) includes: (t at: 2)]]].
    n := 0.
    t do: [:x | n := n + (self readsOf: p in: x looped: inner)].
    ^n
  ]
  "expression qui ne fait que lire : nil sinon, ou {lit la mémoire. globales lues}"
  pureReads: t [
    | tag sel rcv args r |
    tag := t first.
    (tag == #lit or: [tag == #local]) ifTrue: [^{false. Set new}].
    tag == #global ifTrue: [^{false. Set with: 'M:' , (t at: 2)}].
    tag == #send ifFalse: [^nil].
    sel := t at: 2. rcv := t at: 3. args := t at: 4.
    sel == #as: ifTrue: [^self pureReads: rcv].
    rcv first == #builtin ifTrue: [
      ((rcv at: 2) == #Lisp and: [sel == #at:]) ifTrue: [^{false. Set with: 'L:' , (args first at: 2)}].
      ((rcv at: 2) == #Memory and: [#(#at: #u8At: #i8At: #u16At: #i16At: #u32At: #i32At: #u64At: #i64At:) includes: sel]) ifTrue: [
        r := self pureReads: args first.
        ^r isNil ifTrue: [nil] ifFalse: [{true. r last}]].
      ^nil].
    (rcv first == #self or: [rcv first == #module]) ifTrue: [| f b |
      f := self functionCalledBy: t in: self current module.
      (f isNil or: [f isExpand or: [(self canInline: f) not]]) ifTrue: [^nil].
      b := self pureBodyOf: f.
      b isNil ifTrue: [^nil].
      ^self merge: b with: args].
    (#(#+ #- #* #// #\\ #quo: #rem: #bitAnd: #bitOr: #bitXor: #<< #>> #>>> #= #~= #< #<= #> #>= #negated #not #isZero) includes: sel)
      ifFalse: [^nil].
    r := self pureReads: rcv.
    r isNil ifTrue: [^nil].
    ^self merge: r with: args
  ]
  merge: r with: args [
    | m g |
    m := r first. g := Set withAll: r last.
    args do: [:x | | q |
      q := self pureReads: x.
      q isNil ifTrue: [^nil].
      m := m or: [q first]. g addAll: q last].
    ^{m. g}
  ]
  "corps d'une fonction inlinable qui ne fait que lire (une instruction ^e, paramètres compris)"
  pureBodyOf: f [
    | ss |
    pureBodies isNil ifTrue: [pureBodies := IdentityDictionary new].
    ^pureBodies at: f ifAbsent: [
      pureBodies at: f put: nil.
      ss := f tree at: 2.
      pureBodies at: f put: ((ss size = 1 and: [ss first first == #return]) ifTrue: [self pureReads: (ss first at: 2)] ifFalse: [nil])]
  ]
  "effets d'un corps inliné : {appelle du code. écrit la mémoire. globales écrites}"
  effectsOf: g [
    effects isNil ifTrue: [effects := IdentityDictionary new].
    ^effects at: g ifAbsent: [| e |
      effects at: g put: {true. true. Set new}.
      e := {false. false. Set new}.
      self tree: (g tree at: 2) do: [:t | self effectOf: t into: e in: g].
      effects at: g put: e]
  ]
  effectOf: t into: e in: g [
    | tag sel rcv |
    tag := t first.
    (tag == #assign and: [(t at: 2) first == #global]) ifTrue: [^(e at: 3) add: 'M:' , ((t at: 2) at: 2)].
    tag == #send ifFalse: [^self].
    sel := t at: 2. rcv := t at: 3.
    rcv first == #builtin ifTrue: [
      (rcv at: 2) == #Lisp ifTrue: [
        sel == #at:put: ifTrue: [^(e at: 3) add: 'L:' , ((t at: 4) first at: 2)].
        sel == #at: ifTrue: [^self].
        ^e at: 1 put: true].
      (rcv at: 2) == #Memory ifTrue: [
        ((sel endsWith: 'put:') or: [#(#copyTo:from:count: #fill:words:with: #at:compareAndSwap:with: #at:atomicSwap: #at:atomicAdd: #at:atomicAnd: #at:atomicOr: #at:atomicXor:) includes: sel])
          ifTrue: [e at: 2 put: true].
        ^self].
      (rcv at: 2) == #Float ifTrue: [^self].
      ^e at: 1 put: true].
    rcv first == #struct ifTrue: [^sel == #size ifFalse: [e at: 1 put: true]].
    (rcv first == #self or: [rcv first == #module]) ifTrue: [| f fe |
      f := self functionCalledBy: t in: g module.
      (f isNil or: [f isExpand or: [(self canInline: f) not]]) ifTrue: [^e at: 1 put: true].
      fe := self effectsOf: f.
      (fe at: 1) ifTrue: [e at: 1 put: true].
      (fe at: 2) ifTrue: [e at: 2 put: true].
      ^(e at: 3) addAll: (fe at: 3)].
    (#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: sel) ifTrue: [^e at: 1 put: true]
  ]
  "arguments : substitués s'ils sont constants, un local de l'appelant que rien ne réaffecte ou s'ils
   sont substituables (ci-dessus), sinon évalués dans un local ; locaux de la fonction inlinée : des
   locaux de l'appelant, remis à 0"
  "(#713) definite assignment of the temporary x of an inlined function g, which inline:args:value:expand:
   resets to 0 only when a read of it can come first. assigned:after:given: answers the state after the
   tree t, given the state a before it: true when x is assigned on every path that reaches the end of t
   (vacuously after a return), false when it may not be, nil when t can read x before any assignment.
   Conservative: a non-control send reads and assigns its parts in any order (each part checked from
   a), a loop body or a one-armed branch may not run, a node it does not know reads x"
  assigned: x afterAll: ss given: a [
    | r |
    r := a.
    ss do: [:st | r := self assigned: x after: st given: r. r isNil ifTrue: [^nil]].
    ^r
  ]
  assigned: x after: t given: a [
    | tag r |
    t isArray ifFalse: [^a].
    t isEmpty ifTrue: [^a].
    tag := t first.
    tag isSymbol ifFalse: [
      r := a.
      t do: [:e | | s | s := self assigned: x after: e given: a. s isNil ifTrue: [^nil]. r := r or: [s]].
      ^r].
    (tag == #lit or: [tag == #self or: [tag == #builtin or: [tag == #module or: [tag == #global]]]]) ifTrue: [^a].
    tag == #local ifTrue: [^((t at: 2) = x and: [a not]) ifTrue: [nil] ifFalse: [a]].
    tag == #assign ifTrue: [
      r := self assigned: x after: (t at: 3) given: a.
      r isNil ifTrue: [^nil].
      ^((t at: 2) first == #local and: [((t at: 2) at: 2) = x]) or: [r]].
    tag == #return ifTrue: [^(self assigned: x after: (t at: 2) given: a) isNil ifTrue: [nil] ifFalse: [true]].
    tag == #block ifTrue: [^self assigned: x afterAll: (t at: 3) given: a].
    tag == #send ifTrue: [
      (self isControl: (t at: 2)) ifTrue: [^self assigned: x afterControl: t given: a].
      r := a.
      (Array with: (t at: 3)) , (t at: 4) do: [:e | | s |
        s := self assigned: x after: e given: a.
        s isNil ifTrue: [^nil].
        "a block argument of a send that is not inlined may not run"
        ((e isArray and: [e notEmpty]) and: [e first == #block]) ifFalse: [r := r or: [s]]].
      ^r].
    tag == #brace ifTrue: [^self assigned: x after: (t at: 2) given: a].
    ^nil
  ]
  "the same for a control send: the receiver first (the condition block of a loop, run at least once),
   then the blocks that may run"
  assigned: x afterControl: t given: a [
    | sel args c r s |
    sel := t at: 2. args := t at: 4.
    c := self assigned: x after: (t at: 3) given: a.
    c isNil ifTrue: [^nil].
    (sel == #whileTrue or: [sel == #whileFalse]) ifTrue: [^c].
    (#(#whileTrue: #whileFalse: #ifTrue: #ifFalse: #and: #or: #timesRepeat: #ifOverflow:) includes: sel) ifTrue: [
      ^(self assigned: x after: args first given: c) isNil ifTrue: [nil] ifFalse: [c]].
    (sel == #ifTrue:ifFalse: or: [sel == #ifFalse:ifTrue:]) ifTrue: [
      r := self assigned: x after: args first given: c.
      r isNil ifTrue: [^nil].
      s := self assigned: x after: (args at: 2) given: c.
      s isNil ifTrue: [^nil].
      ^r and: [s]].
    (sel == #to:do: or: [sel == #to:by:do:]) ifTrue: [
      1 to: args size - 1 do: [:k | c := self assigned: x after: (args at: k) given: c. c isNil ifTrue: [^nil]].
      ^(self assigned: x after: args last given: c) isNil ifTrue: [nil] ifFalse: [c]].
    (sel == #caseOf: or: [sel == #caseOf:otherwise:]) ifTrue: [
      r := true.
      (args first at: 2) do: [:case |
        s := self assigned: x after: (case at: 4) first given: c.
        s isNil ifTrue: [^nil].
        r := r and: [s]].
      sel == #caseOf: ifTrue: [^c].
      s := self assigned: x after: (args at: 2) given: c.
      s isNil ifTrue: [^nil].
      ^r and: [s]].
    ^nil
  ]
  readsBeforeAssigning: x in: g [
    ^(self assigned: x afterAll: (g tree at: 2) given: false) isNil
  ]
  "v: whether the value is needed, or {jumpIfTrue. label} for a condition (inlinedJump:ifTrue:to:, g
   ends with ^e)"
  inline: g args: args value: v expand: isExpand [
    | map ss assigned anyAssign saved |
    map := Dictionary new.
    assigned := (self scanOf: g) at: 5.
    anyAssign := args anySatisfy: [:a | | r | r := false. self tree: a do: [:x | x first == #assign ifTrue: [r := true]]. r].
    g argumentNames doWithIndex: [:p :k | | a |
      a := args at: k.
      ((((self constantOf: a) notNil or: [a first == #local and: [anyAssign not]])
          or: [isExpand not and: [self substitutable: a later: (args copyFrom: k + 1 to: args size) param: p in: g]])
        and: [(assigned includes: p) not])
        ifTrue: [map at: p put: {a}]
        ifFalse: [| s |
          s := self newSlot: g selector , '/' , p.
          self value: a.
          self emit: #storeLocal with: s.
          map at: p put: s]].
    g temporaryNames do: [:x | | s |
      s := self newSlot: g selector , '/' , x.
      map at: x put: s.
      (self readsBeforeAssigning: x in: g) ifTrue: [self emit: #push with: 0; emit: #storeLocal with: s]].
    ((self scanOf: g) at: 4) do: [:a | (map includesKey: a) ifFalse: [map at: a put: (self newSlot: g selector , '/' , a)]].
    saved := noLines.
    noLines := true.
    frames add: {g. map. isExpand}.
    [ss := g tree at: 2.
     ss isEmpty ifTrue: [v ifTrue: [self emit: #push with: 0]] ifFalse: [
       1 to: ss size - 1 do: [:k | self effect: (ss at: k)].
       ss last first == #return
         ifTrue: [v isArray
           ifTrue: [(v at: 1) ifTrue: [self jumpIfTrue: (ss last at: 2) to: (v at: 2)] ifFalse: [self jumpIfFalse: (ss last at: 2) to: (v at: 2)]]
           ifFalse: [v ifTrue: [self value: (ss last at: 2)] ifFalse: [self effect: (ss last at: 2)]]]
         ifFalse: [self effect: ss last. v ifTrue: [self emit: #push with: 0]]]]
      ensure: [frames removeLast. noLines := saved]
  ]

  "--- structures : blocs à zéro (xmalloc), champs d'un mot"
  struct: t value: v [
    | s sel off |
    s := program structNamed: ((t at: 3) at: 2).
    sel := t at: 2.
    sel == #size ifTrue: [v ifTrue: [self emit: #push with: s size]. ^self].
    sel == #new ifTrue: [
      self emit: #push with: s size; emit: #call with: 'xmalloc' with: 1.
      v ifFalse: [self emit: #pop].
      ^self].
    off := s offsetOf: (sel copyFrom: 1 to: (sel indexOf: $:) - 1) asSymbol.
    self value: (t at: 4) first.
    off = 0 ifFalse: [self emit: #push with: off; emit: #add].
    (t at: 4) size = 2
      ifTrue: [self value: ((t at: 4) at: 2); emit: #store. v ifTrue: [self emit: #push with: 0]]
      ifFalse: [self emit: #load. v ifFalse: [self emit: #pop]]
  ]

  "--- opérations de la VM"
  builtin: t value: v [
    | b sel args |
    b := (t at: 3) at: 2. sel := t at: 2. args := t at: 4.
    b == #Lisp ifTrue: [^self lisp: t value: v].
    b == #Memory ifTrue: [^self memory: t value: v].
    b == #Float ifTrue: [^self float: t value: v].
    ^self sys: t value: v
  ]
  "valeur d'une instruction qui n'en laisse pas : 0"
  void: aBlock value: v [ aBlock value. v ifTrue: [self emit: #push with: 0] ]
  result: aBlock value: v [ aBlock value. v ifFalse: [self emit: #pop] ]
  memory: t value: v [
    | sel args w |
    sel := t at: 2. args := t at: 4.
    sel == #heapBase ifTrue: [v ifTrue: [self emit: #pushHeap with: #base]. ^self].
    sel == #heapEnd ifTrue: [v ifTrue: [self emit: #pushHeap with: #end]. ^self].
    sel == #spareBase ifTrue: [v ifTrue: [self emit: #pushHeap with: #spareBase]. ^self].
    sel == #spareEnd ifTrue: [v ifTrue: [self emit: #pushHeap with: #spareEnd]. ^self].
    sel == #framePointer ifTrue: [^self result: [self emit: #fp] value: v].
    args do: [:a | self value: a].
    sel == #at: ifTrue: [^self result: [self emit: #load] value: v].
    sel == #at:put: ifTrue: [^self void: [self emit: #store] value: v].
    (sel endsWith: 'At:') ifTrue: [
      w := sel copyFrom: 1 to: sel size - 3.
      ^self result: [self emit: (#(#u8 #load8 #i8 #load8s #u16 #load16 #i16 #load16s #u32 #load32 #i32 #load32s #u64 #load #i64 #load)
        at: (#(#u8 #i8 #u16 #i16 #u32 #i32 #u64 #i64) indexOf: w asSymbol) * 2)] value: v].
    (sel endsWith: 'At:put:') ifTrue: [
      w := sel copyFrom: 1 to: sel size - 7.
      ^self void: [self emit: (#(#u8 #store8 #i8 #store8 #u16 #store16 #i16 #store16 #u32 #store32 #i32 #store32 #u64 #store #i64 #store)
        at: (#(#u8 #i8 #u16 #i16 #u32 #i32 #u64 #i64) indexOf: w asSymbol) * 2)] value: v].
    sel == #copyTo:from:count: ifTrue: [^self void: [self emit: #memCopy] value: v].
    sel == #fill:words:with: ifTrue: [^self void: [self emit: #memFill] value: v].
    ^self result: [self emit: (#(#compare:with:count: #memCmp #in:count:find:count: #memFind #hash:count: #memHash #stringLength: #strLen
        #at:compareAndSwap:with: #cas #at:atomicSwap: #xchg #at:atomicAdd: #fetchAdd #at:atomicAnd: #fetchAnd
        #at:atomicOr: #fetchOr #at:atomicXor: #fetchXor)
      at: (#(#compare:with:count: #in:count:find:count: #hash:count: #stringLength: #at:compareAndSwap:with: #at:atomicSwap: #at:atomicAdd:
        #at:atomicAnd: #at:atomicOr: #at:atomicXor:) indexOf: sel) * 2)] value: v
  ]
  sys: t value: v [
    | sel args |
    sel := t at: 2. args := t at: 4.
    sel == #op:p1:l1:p2:l2: ifTrue: [
      (args copyFrom: 2 to: 5) do: [:a | self value: a].
      self value: args first.
      ^self result: [self emit: #sys] value: v].
    sel == #trap: ifTrue: [^self void: [self emit: #trap with: (args first at: 2)] value: v].
    sel == #handler:at: ifTrue: [self value: (args at: 2); value: args first. ^self void: [self emit: #setHandler] value: v].
    args do: [:a | self value: a].
    (#(#print: #putChar: #flush #enableInterrupts #disableInterrupts #raise: #interruptKey: #quantum:) includes: sel) ifTrue: [
      ^self void: [self emit: (#(#print: #print #putChar: #putChar #flush #flush #enableInterrupts #sti #disableInterrupts #cli
          #raise: #raise #interruptKey: #setIrqKey #quantum: #setQuantum) at: (#(#print: #putChar: #flush #enableInterrupts #disableInterrupts #raise: #interruptKey: #quantum:) indexOf: sel) * 2)] value: v].
    "interruptWanted: IrqWanted, 1 when a Sti now would deliver an interrupt (the interpreter tests it
     before opening an interrupt window, #694)"
    ^self result: [self emit: (#(#clock #clock #idle: #idle #idleQuiet: #idleQuiet #inputReady #inputReady #readKey #readKey #terminalSize #termSize
        #interruptWanted #irqWanted)
      at: (#(#clock #idle: #idleQuiet: #inputReady #readKey #terminalSize #interruptWanted) indexOf: sel) * 2)] value: v
  ]
  "Float subtract: a from: b = b - a ; les autres dans l'ordre écrit"
  float: t value: v [
    | sel args |
    sel := t at: 2. args := t at: 4.
    sel == #subtract:from: ifTrue: [self value: (args at: 2); value: args first. ^self result: [self emit: #fSub] value: v].
    args do: [:a | self value: a].
    ^self result: [self emit: (#(#add:to: #fAdd #multiply:by: #fMul #divide:by: #fDiv #negated: #fNeg #less:than: #fLt
        #lessOrEqual:than: #fLte #equal:to: #fEq #fromInteger: #iToF #truncated: #fToI #math:of: #fMath #binary:of:and: #fBin
        #print:into: #fToText #read:count: #textToF)
      at: (#(#add:to: #multiply:by: #divide:by: #negated: #less:than: #lessOrEqual:than: #equal:to: #fromInteger: #truncated:
        #math:of: #binary:of:and: #print:into: #read:count:) indexOf: sel) * 2)] value: v
  ]
  "Lisp call: (entrée résolue à la compilation, arité vérifiée), Lisp at:, Lisp at:put:"
  "fonction d'un module du programme dont le nom Lisp est aName et qui se déclare <inline> : un
   appel Lisp call: est inliné comme un envoi (étape 10h-6 : le lien depuis l'objet seul n'a plus les
   petites fonctions du Lisp que celui-ci inlinait, gc-check!, finish-return!) ; nil sinon"
  inlinedLispFunction: aName [
    | g |
    lispInlines isNil ifTrue: [
      lispInlines := Dictionary new.
      program modules do: [:m | m functions do: [:f |
        (f lispName notNil and: [f hasPragma: #inline]) ifTrue: [lispInlines at: f lispName put: f]]]].
    g := lispInlines at: aName ifAbsent: [^nil].
    ((self canInline: g) and: [(frames anySatisfy: [:fr | fr first == g]) not]) ifFalse: [^nil].
    ^g
  ]
  lisp: t value: v [
    | sel name args a g |
    sel := t at: 2. args := t at: 4.
    name := args first at: 2.
    (sel startsWith: 'call:') ifTrue: [
      a := env arityOf: name.
      a isNil ifTrue: [^SysCompileError new signal: 'fonction Lisp inconnue : ' , name].
      a = (args size - 1) ifFalse: [^SysCompileError new signal: name , ' prend ' , a printString , ' arguments'].
      g := self inlinedLispFunction: name.
      g notNil ifTrue: [^self inline: g args: (args copyFrom: 2 to: args size) value: v expand: false].
      (args copyFrom: 2 to: args size) do: [:x | self value: x].
      ^self result: [self emit: #call with: name with: a] value: v].
    "adresse d'une fonction du Lisp : pushFn par son nom, résolu au lien comme un appel ; d'une
     globale : l'adresse de sa cellule (opérandes de la LIR du JIT)"
    sel == #addressOf: ifTrue: [
      (env arityOf: name) notNil ifTrue: [v ifTrue: [self emit: #pushFn with: name]. ^self].
      (env addressOf: name) isNil ifTrue: [^SysCompileError new signal: 'fonction ou globale Lisp inconnue : ' , name].
      v ifTrue: [self emit: #pushGlobal with: name]. ^self].
    (env addressOf: name) isNil ifTrue: [^SysCompileError new signal: 'globale Lisp inconnue : ' , name].
    (sel == #at: and: [self invariantFolded: name]) ifTrue: [v ifTrue: [self emit: #push with: 1]. ^self].
    sel == #at: ifTrue: [v ifTrue: [self emit: #pushGlobal with: name; emit: #load]. ^self].
    (env isFolded: name) ifTrue: [^SysCompileError new signal: 'la globale Lisp ' , name , ' est pliée en constante dans le code Lisp'].
    (unit written includes: (env addressOf: name) // 8) ifFalse: [unit written add: (env addressOf: name) // 8].
    (unit writtenNames includes: name) ifFalse: [unit writtenNames add: name].
    self emit: #pushGlobal with: name.
    self value: (args at: 2).
    self void: [self emit: #store] value: v
  ]
]

"requires: Array ByteArray Dictionary Error Grammar IdentityDictionary LispEnvironment Object OrderedCollection Set SmallInteger SortedCollection String SysAnalyzer SysTypeChecker WriteStream"

Eval [ SysPeephole compileGrammar ]
