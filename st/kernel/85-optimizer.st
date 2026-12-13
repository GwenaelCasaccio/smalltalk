"JIT adaptatif (épique #60, docs/journal/jit.md) : la partie en Smalltalk. Lecture des bytecodes
 (StBytecodeReader : instructions, profondeur de pile à chaque instruction, comme le vérificateur de
 st/22-verify.lisp) et désoptimisation (étape 4) : une activation d'une méthode optimisée
 (st/32-optimized.lisp) redevient la chaîne des activations des méthodes d'origine qu'elle
 remplaçait (la méthode elle-même et les méthodes inlinées dans son corps).

 Le code optimisé désoptimise par un envoi ordinaire : PUSH_CONTEXT, PUSH_LIT point, SEND
 #deoptimize: (Context>>deoptimize:, jamais de retour : les activations d'origine reprennent). Un point
 (DeoptPoint) décrit les cadres d'origine, du plus extérieur au plus intérieur (DeoptFrame) : méthode,
 pc, receveur, cases (arguments puis temporaires) et pile, chaque valeur donnée par une source lue
 dans l'activation optimisée. La méthode optimisée porte en littéral sa carte (DeoptMap) : le point de
 chaque pc de reprise d'un envoi, pour désoptimiser une activation arrêtée dans un envoi (pile
 parcourue : Deoptimizer class>>deoptimizeChainFrom:). La primitive (StructureMirror>>deoptimize:
 above:frames:) vérifie chaque cadre et matérialise la chaîne ; le cadre le plus extérieur reprend le
 contexte optimisé lui-même (les closures déjà créées le gardent pour contexte englobant)."

StBytecodes subclass: StBytecodeReader [
  | method code instructions depths byPc |
  StBytecodeReader class >> on: aMethod [ ^self new setMethod: aMethod ]
  setMethod: aMethod [
    method := aMethod.
    code := aMethod bytecodes.
    self decode.
    self computeDepths
  ]
  method [ ^method ]
  "instructions dans l'ordre : Array de #(pc op x y)"
  instructions [ ^instructions ]
  lengthOf: op [ | k | k := Kinds at: op + 1. ^k = 0 ifTrue: [1] ifFalse: [k = 1 ifTrue: [2] ifFalse: [3]] ]
  decode [
    | pc r |
    r := OrderedCollection new.
    pc := 0.
    [pc < code size] whileTrue: [ | op k x y |
      op := code at: pc + 1.
      k := Kinds at: op + 1.
      x := k >= 1 ifTrue: [code at: pc + 2] ifFalse: [0].
      y := k >= 2 ifTrue: [code at: pc + 3] ifFalse: [0].
      k = 3 ifTrue: [x := x + (y bitShift: 8). y := 0].
      r add: (Array with: pc with: op with: x with: y).
      pc := pc + (self lengthOf: op)].
    instructions := r asArray
  ]
  isJump: op [ ^op = Jump or: [op = JumpFalse or: [op = JumpTrue]] ]
  isReturn: op [ ^op = ReturnTop or: [op = ReturnSelf or: [op = BlockReturn]] ]
  isSend: op [ ^op = Send or: [op = SuperSend or: [op = SendArith or: [op = SendSpecial]]] ]
  "profondeur de pile avant chaque instruction atteinte (comme vf-depth-ok? ; nil : jamais atteinte) ;
   tableaux indexés par pc + 1 (l'optimiseur lit beaucoup de méthodes : pas de Dictionary)"
  computeDepths [
    | work |
    depths := Array new: code size.
    byPc := Array new: code size.
    instructions do: [:i | byPc at: (i at: 1) + 1 put: i].
    work := OrderedCollection new.
    work addLast: 0; addLast: 0.
    [work isEmpty] whileFalse: [ | pc d |
      d := work removeLast.
      pc := work removeLast.
      [pc notNil and: [(depths at: pc + 1) isNil]] whileTrue: [ | i op n |
        depths at: pc + 1 put: d.
        i := byPc at: pc + 1.
        op := i at: 2.
        d := d + (self delta: op y: (i at: 4)).
        n := pc + (self lengthOf: op).
        (self isJump: op) ifTrue: [work addLast: (i at: 3); addLast: d].
        pc := ((self isReturn: op) or: [op = Jump or: [n >= code size]]) ifTrue: [nil] ifFalse: [n]]]
  ]
  depthAt: pc [ ^(pc >= 0 and: [pc < code size]) ifTrue: [depths at: pc + 1] ifFalse: [nil] ]
  "l'instruction qui commence à pc, ou nil"
  instructionAt: pc [ ^(pc >= 0 and: [pc < code size]) ifTrue: [byPc at: pc + 1] ifFalse: [nil] ]
  "pc des instructions atteintes, dans l'ordre"
  reachablePcs [ ^(instructions collect: [:i | i at: 1]) select: [:pc | (depths at: pc + 1) notNil] ]
]

"une valeur d'un cadre d'origine, lue dans l'activation optimisée : #self, #(#slot k) (case k depuis
 0 : arguments puis temporaires), #(#stack k) (case k de sa pile), #(#const valeur)"
Object subclass: DeoptFrame [
  | method pc receiver slots stack |
  DeoptFrame class >> method: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources [
    ^self new setMethod: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources
  ]
  "cadre identique à l'activation optimisée (même disposition des cases et de la pile) : décrit sans
   tableau de sources (l'optimiseur en note un par envoi)"
  DeoptFrame class >> identity: aMethod pc: anInteger depth: d [
    ^self new setMethod: aMethod pc: anInteger receiver: #self slots: #identity stack: d
  ]
  setMethod: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources [
    method := aMethod. pc := anInteger. receiver := aSource.
    slots := slotSources isSymbol ifTrue: [slotSources] ifFalse: [slotSources asArray].
    stack := stackSources isInteger ifTrue: [stackSources] ifFalse: [stackSources asArray]
  ]
  method [ ^method ]
  pc [ ^pc ]
  value: aSource in: aContext [
    | m |
    aSource == #self ifTrue: [^aContext receiver].
    (aSource at: 1) == #const ifTrue: [^aSource at: 2].
    (aSource at: 1) == #slot ifTrue: [^aContext tempAt: (aSource at: 2) + 1].
    (aSource at: 1) == #stack ifTrue: [
      m := aContext method.
      ^aContext tempAt: m numArgs + m numTemps + (aSource at: 2) + 1].
    ^self error: 'bad deoptimization source'
  ]
  "le cadre pour la primitive : #(méthode pc receveur cases pile)"
  valuesIn: aContext [
    | n |
    n := method numArgs + method numTemps.
    ^{method. pc. self value: receiver in: aContext.
      slots == #identity
        ifTrue: [(1 to: n) collect: [:k | aContext tempAt: k]]
        ifFalse: [slots collect: [:s | self value: s in: aContext]].
      stack isInteger
        ifTrue: [(1 to: stack) collect: [:k | aContext tempAt: aContext method numArgs + aContext method numTemps + k]]
        ifFalse: [stack collect: [:s | self value: s in: aContext]]}
  ]
]

Object subclass: DeoptPoint [
  | frames |
  DeoptPoint class >> frames: aCollection [ ^self new setFrames: aCollection ]
  setFrames: aCollection [ frames := aCollection asArray ]
  frames [ ^frames ]
  "les cadres décrivent la reprise au pc (la valeur rendue par un envoi déjà sur la pile)"
  valuesIn: aContext [ ^frames collect: [:f | f valuesIn: aContext] ]
  "inSend : le cadre le plus intérieur attend encore cette valeur (activation arrêtée dans l'envoi)"
  valuesIn: aContext inSend: aBoolean [
    | r last |
    r := self valuesIn: aContext.
    aBoolean ifTrue: [
      last := r last.
      last at: 5 put: ((last at: 5) copyFrom: 1 to: (last at: 5) size - 1)].
    ^r
  ]
  printOn: aStream [ aStream nextPutAll: 'a DeoptPoint ('; print: frames size; nextPutAll: ' cadres)' ]
]

"carte d'une méthode optimisée : pc de reprise d'un envoi -> DeoptPoint (reprise, valeur rendue sur
 la pile) ; pcs : ces pc dans un Array, lu par le runtime (opt-map-has?, st/32-optimized.lisp). Dernier
 littéral de la méthode optimisée"
Object subclass: DeoptMap [
  | points pcs |
  DeoptMap class >> new [ ^self basicNew setPoints ]
  setPoints [ points := Dictionary new. pcs := #() ]
  at: pc put: aPoint [ (points includesKey: pc) ifFalse: [pcs := pcs , (Array with: pc)]. points at: pc put: aPoint ]
  pointAt: pc [ ^points at: pc ifAbsent: [nil] ]
]

Object subclass: Deoptimizer [
  "les cadres d'origine reprennent à la place de l'activation optimisée aContext (dans la chaîne
   active) : ce qui est au-dessus est abandonné ; ne revient pas"
  Deoptimizer class >> resume: aContext at: aPoint [
    self deoptimize: aContext above: nil at: aPoint.
    ^self error: 'deoptimization did not resume'
  ]
  "désoptimise aContext, arrêté dans un envoi dont l'activation est above (dont c'est l'appelant) ;
   rend le cadre d'origine le plus intérieur, qui recevra la valeur de retour (above nil : voir
   resume:at:)"
  Deoptimizer class >> deoptimize: aContext above: above at: aPoint [
    ^Optimizer mirror deoptimize: aContext above: above frames: (aPoint valuesIn: aContext inSend: above notNil)
  ]
  "carte de désoptimisation de la méthode (nil : méthode non optimisée)"
  Deoptimizer class >> mapOf: aMethod [
    aMethod literals isNil ifTrue: [^nil].
    aMethod literals do: [:l | l class == DeoptMap ifTrue: [^l]].
    ^nil
  ]
  "désoptimise chaque activation optimisée de la chaîne sous aContext (qui reste) ; une activation
   optimisée au sommet d'un processus suspendu n'a pas de contexte au-dessus d'elle : elle reste (elle
   se désoptimisera à son prochain point) ; rend le nombre d'activations désoptimisées"
  Deoptimizer class >> deoptimizeChainFrom: aContext [
    | above c n |
    n := 0.
    above := aContext.
    [above notNil and: [(c := above sender) notNil]] whileTrue: [ | map point |
      map := self mapOf: c method.
      point := map isNil ifTrue: [nil] ifFalse: [map pointAt: c pc].
      point isNil
        ifTrue: [above := c]
        ifFalse: [
          "les cadres nouveaux sont entre above et c, qui devient le cadre d'origine le plus extérieur"
          self deoptimize: c above: above at: point.
          n := n + 1.
          above := c]].
    ^n
  ]
  "toute la pile du processus actif (sous l'appelant)"
  Deoptimizer class >> deoptimizeActiveStack [ ^self deoptimizeChainFrom: thisContext ]
]

Context extend [
  "point de désoptimisation du code optimisé (PUSH_CONTEXT, PUSH_LIT point, SEND #deoptimize:)"
  deoptimize: aPoint [ ^Deoptimizer resume: self at: aPoint ]
  "point de désoptimisation d'après la carte de la méthode (PUSH_CONTEXT, SEND #deoptimize : le pc
   du contexte, juste après l'envoi, désigne le point)"
  deoptimize [ ^Deoptimizer resume: self at: ((Deoptimizer mapOf: method) pointAt: pc) ]
]

"L'optimiseur (étape 5) : un processus (Optimizer start, priorité basse par défaut) attend les
 méthodes chaudes que le runtime met en file (activations des méthodes traduites échantillonnées :
 st/32-optimized.lisp) et produit pour chacune une version optimisée liée à l'originale. Inlining des
 envois que le profil (CompiledMethod>>sendProfile) montre vers une ou deux classes, quand la méthode
 trouvée est courte et simple : garde de classe (TEST_CLASS) par classe, corps de l'appelée recopié
 (self et ses arguments dans des temporaires nouveaux, variables d'instance par PUSH_IVAR_OF /
 STORE_IVAR_OF), et si aucune garde ne passe l'envoi normal (pas de désoptimisation). Un contrôle
 d'invalidation (cellule Association de clé l'originale, mise à false par le runtime quand le lien est
 défait) suit chaque envoi qui reste et chaque site inliné, et précède chaque saut arrière : défaite,
 la version désoptimise (cadre identique de l'originale) ; sans lui, une boucle qui ne revient jamais
 ne verrait jamais une méthode redéfinie. Inlining sur un niveau ; l'optimiseur ne s'optimise pas."
"le processus de l'optimiseur, son sémaphore et ses comptes (un seul par VM)"
Object subclass: OptimizerState [
  | proc sem stats |
  proc [ ^proc ] proc: p [ proc := p ]
  sem [ ^sem ] sem: s [ sem := s ]
  stats [ ^stats ifNil: [stats := Dictionary new. #(#optimized #refused #failed) do: [:k | stats at: k put: 0]. stats] ]
]

StBytecodes subclass: Optimizer [
  | method reader code n lits fixups pcMap map validity nextSlot deps inlined profileSites maxCalleeStack |
  MaxMethodBytes := 600.
  MaxCalleeBytes := 40.
  MaxCodeBytes := 1500.
  State := OptimizerState new.
  Optimizer class >> sharedVariables [ ^#(#State) ]
  "le miroir racine : seul endroit qui le nomme (optimiseur et désoptimisation)"
  Optimizer class >> mirror [ ^StructureMirror system ]
  "x : Semaphore de l'optimiseur, SmallInteger seuil (0 coupe), nil ; rend la prochaine méthode chaude"
  Optimizer class >> control: x [ ^self mirror optimizerControl: x ]
  "priorité 7, au-dessus des processus ordinaires et du compositeur du bureau : sinon un calcul qui ne
   rend jamais la main ne serait jamais optimisé (un seul fil : pas de compilation à côté, comme
   dans une JVM). Le travail est borné : chaque traduction n'entre qu'une fois dans la file ; une
   méthode chaude est optimisée au changement de processus qui suit (fin de tranche au plus tard)"
  Optimizer class >> start [ ^self startAt: 7 ]
  "lancé par le runtime (st --st-opt n, ST_OPT_THRESHOLD=n des harnais)"
  Optimizer class >> startFromRuntime: aThreshold [
    self control: aThreshold.
    ^self start
  ]
  Optimizer class >> startAt: aPriority [
    | p sem |
    State proc isNil ifFalse: [^State proc].
    sem := Semaphore new.
    State sem: sem.
    self control: sem.
    p := [[true] whileTrue: [sem wait. self drain]] newProcess.
    p name: 'optimiseur'.
    p priority: aPriority.
    State proc: p.
    p resume.
    ^p
  ]
  Optimizer class >> stop [
    self control: 0.
    State proc isNil ifFalse: [State proc terminate].
    State proc: nil; sem: nil
  ]
  Optimizer class >> isRunning [ ^State proc notNil ]
  "comptes : #optimized, #refused (rien à gagner, méthode non acceptée), #failed (erreur de l'optimiseur)"
  Optimizer class >> stats [ ^State stats ]
  Optimizer class >> count: aKey [ self stats at: aKey put: (self stats at: aKey) + 1 ]
  Optimizer class >> drain [
    | m |
    [(m := self control: nil) notNil] whileTrue: [self optimizeQuietly: m]
  ]
  "une erreur de l'optimiseur ne doit rien arrêter : comptée, la méthode reste telle quelle"
  Optimizer class >> optimizeQuietly: aMethod [
    ^[self optimize: aMethod] on: Error do: [:e | self count: #failed. nil]
  ]
  "optimise et lie aMethod ; rend la version optimisée, ou nil (rien à gagner, ou refusée)"
  Optimizer class >> optimize: aMethod [
    | o opt |
    o := self new.
    opt := o build: aMethod.
    opt isNil ifTrue: [self count: #refused. ^nil].
    self mirror linkOptimized: opt for: aMethod dependencies: o dependencies.
    self count: #optimized.
    ^opt
  ]
  "version optimisée de aMethod sans la lier (tests), ou nil"
  Optimizer class >> versionOf: aMethod [ ^self new build: aMethod ]
  "classes de l'optimiseur : leurs méthodes ne sont pas optimisées"
  Optimizer class >> ownClasses [ ^{Optimizer. Optimizer class. OptimizerState. StBytecodeReader. Deoptimizer. Deoptimizer class. DeoptFrame. DeoptPoint. DeoptMap} ]

  dependencies [ ^deps asArray ]
  "aMethod peut-elle être optimisée ?"
  acceptsMethod: m [
    m primitive = 0 ifFalse: [^false].
    m selector isNil ifTrue: [^false].
    m isVatCode ifTrue: [^false].
    m bytecodes size > MaxMethodBytes ifTrue: [^false].
    (self class ownClasses includes: m methodClass) ifTrue: [^false].
    (Deoptimizer mapOf: m) isNil ifFalse: [^false].
    m optimizedVersion isNil ifFalse: [^false].
    (m sendsSelector: #primContext) ifTrue: [^false].
    ^true
  ]
  build: aMethod [
    method := aMethod.
    (self acceptsMethod: aMethod) ifFalse: [^nil].
    profileSites := self chooseSites.
    profileSites isEmpty ifTrue: [^nil].
    ^self emit
  ]
  "sites inlinés : pc de l'envoi -> Array de #(classe appelée)"
  chooseSites [
    | profile r |
    r := Dictionary new.
    profile := method sendProfile.
    profile isNil ifTrue: [^r].
    reader := StBytecodeReader on: method.
    profile do: [:site | | pc classes i |
      pc := (site at: 1) - 3.
      classes := site at: 2.
      i := reader instructionAt: pc.
      ((site at: 3) not and: [(classes size between: 1 and: 2) and: [i notNil and: [(reader depthAt: pc) notNil
          and: [(i at: 2) = Send or: [(i at: 2) = SendSpecial]]]]]) ifTrue: [ | sel callees |
        sel := method literals at: (i at: 3) + 1.
        callees := OrderedCollection new.
        classes do: [:c | | m |
          m := self calleeFor: c selector: sel.
          (m notNil and: [self acceptsCallee: m nargs: (i at: 4)]) ifTrue: [callees add: (Array with: c with: m)]].
        callees isEmpty ifFalse: [r at: pc put: callees asArray]]].
    ^r
  ]
  calleeFor: aClass selector: sel [
    | owner |
    owner := aClass whichClassIncludesSelector: sel.
    owner isNil ifTrue: [^nil].
    ^owner >> sel
  ]
  "méthode courte et simple : sans primitive (sauf retour rapide), sans bloc, sans super, sans
   thisContext, retours à la bonne profondeur ; pas de code de vat ni l'originale elle-même"
  acceptsCallee: m nargs: n [
    | r |
    m == method ifTrue: [^false].
    (m isKindOf: CompiledMethod) ifFalse: [^false].
    m primitive > 0 ifTrue: [^false].
    m isVatCode ifTrue: [^false].
    m numArgs = n ifFalse: [^false].
    m bytecodes size > MaxCalleeBytes ifTrue: [^false].
    (m sendsSelector: #primContext) ifTrue: [^false].
    r := StBytecodeReader on: m.
    r instructions do: [:i | | op d |
      op := i at: 2.
      d := r depthAt: (i at: 1).
      d isNil ifFalse: [
        (op = PushBlock or: [op = SuperSend or: [op = PushOuter or: [op = StoreOuter or: [op = ReturnHome
          or: [op = BlockReturn or: [op >= TestClass]]]]]]) ifTrue: [^false].
        (op = ReturnTop and: [d ~= 1]) ifTrue: [^false].
        (op = ReturnSelf and: [d ~= 0]) ifTrue: [^false]]].
    ^true
  ]

  "--- émission : dans un ByteArray de la taille maximale (n octets écrits ; au-delà, abandon)"
  byte: b [ n < code size ifTrue: [code at: (n := n + 1) put: b] ifFalse: [n := n + 1] ]
  emitOp: op [ self byte: op ]
  emitOp: op x: x [ self byte: op; byte: x ]
  emitOp: op x: x y: y [ self byte: op; byte: x; byte: y ]
  "saut vers une étiquette : pc d'origine (pcMap) ou étiquette (newLabel, place:)"
  emitJump: op to: aLabel [
    self byte: op; byte: 0; byte: 0.
    fixups add: (Array with: n - 2 with: aLabel)
  ]
  patch: p to: t [ p + 2 <= code size ifTrue: [code at: p + 1 put: (t bitAnd: 255). code at: p + 2 put: (t bitShift: -8)] ]
  here [ ^n ]
  newLabel [ ^Array with: nil ]
  place: aLabel [ aLabel at: 1 put: n ]
  literal: anObject [
    1 to: lits size do: [:i | (lits at: i) == anObject ifTrue: [^i - 1]].
    lits add: anObject.
    ^lits size - 1
  ]
  "contrôle d'invalidation : la version défaite reprend l'originale à origPc, pile de profondeur d"
  emitCheckAt: origPc depth: d [
    | ok |
    ok := self newLabel.
    self emitOp: PushGlobal x: (self literal: validity).
    self emitJump: JumpTrue to: ok.
    self emitOp: PushContext.
    self emitOp: Send x: (self literal: #deoptimize) y: 0.
    map at: self here put: (DeoptPoint frames: (Array with: (DeoptFrame identity: method pc: origPc depth: d))).
    self emitOp: ReturnTop.
    self place: ok
  ]
  "point de reprise après l'envoi qui vient d'être émis (d : profondeur à origResume, valeur rendue
   comprise) : une version défaite s'y désoptimise au retour de l'envoi, le parcours de la pile y
   désoptimise une activation arrêtée dans l'envoi"
  noteSendAt: origResume depth: d [
    map at: self here put: (DeoptPoint frames: (Array with: (DeoptFrame identity: method pc: origResume depth: d)))
  ]
  "point de reprise après un envoi du corps inliné de m : l'originale arrêtée dans l'envoi du site (pile
   sous le receveur : d0 valeurs) et l'activation de m, au pc de reprise de son envoi (pile de
   profondeur cd au-dessus, valeur rendue comprise)"
  noteBodySendAt: calleeResume depth: cd callee: m receiver: rcv args: n temps: temps site: sitePc depth: d0 [
    | slots |
    slots := (0 to: m numArgs + m numTemps - 1) collect: [:k |
      Array with: #slot with: (k < n ifTrue: [rcv + 1 + k] ifFalse: [temps + k - n])].
    map at: self here put: (DeoptPoint frames: (Array
      with: (DeoptFrame method: method pc: sitePc + 3 receiver: #self slots: #identity stack: d0)
      with: (DeoptFrame method: m pc: calleeResume receiver: (Array with: #slot with: rcv) slots: slots
        stack: ((0 to: cd - 1) collect: [:k | Array with: #stack with: d0 + k]))))
  ]
  emit [
    | cm |
    code := ByteArray new: MaxCodeBytes.
    n := 0.
    lits := (method literals ifNil: [#()]) asOrderedCollection.
    fixups := OrderedCollection new.
    pcMap := Array new: method bytecodes size.
    map := DeoptMap new.
    deps := OrderedCollection new.
    validity := method -> true.
    nextSlot := method numArgs + method numTemps.
    inlined := 0.
    "pile : aux positions de l'originale, sa profondeur (+1 : garde ou contrôle) ; dans un corps, la
     pile sous le receveur plus celle de l'appelée"
    maxCalleeStack := 0.
    reader instructions do: [:i | self emitInstruction: i].
    inlined = 0 ifTrue: [^nil].
    lits add: map.
    "littéraux des contrôles et de la carte avant la fin"
    self literal: validity.
    (n > MaxCodeBytes or: [lits size > 255 or: [nextSlot > 255]]) ifTrue: [^nil].
    fixups do: [:f | | t |
      t := f at: 2.
      self patch: (f at: 1) to: (t isInteger ifTrue: [pcMap at: t + 1] ifFalse: [t at: 1])].
    cm := CompiledMethod basicNew.
    cm instVarAt: 1 put: method numArgs.
    cm instVarAt: 2 put: nextSlot - method numArgs.
    cm instVarAt: 3 put: method stackSize + maxCalleeStack + 1.
    cm instVarAt: 4 put: lits asArray.
    cm instVarAt: 5 put: (code copyFrom: 1 to: n).
    cm instVarAt: 6 put: method selector.
    cm instVarAt: 7 put: method methodClass.
    cm instVarAt: 8 put: 0.
    ^cm
  ]
  emitInstruction: i [
    | pc op x y d |
    pc := i at: 1. op := i at: 2. x := i at: 3. y := i at: 4.
    pcMap at: pc + 1 put: self here.
    d := reader depthAt: pc.
    (profileSites includesKey: pc) ifTrue: [^self emitSite: i depth: d].
    (self isJump: op) ifTrue: [
      (x <= pc and: [d notNil]) ifTrue: [self emitCheckAt: pc depth: d].
      ^self emitJump: op to: x].
    self emitOp: op.
    ((Kinds at: op + 1) between: 1 and: 2) ifTrue: [self byte: x].
    (Kinds at: op + 1) = 2 ifTrue: [self byte: y].
    ((self isSend: op) and: [d notNil]) ifTrue: [
      self noteSendAt: pc + 3 depth: (op = SendArith ifTrue: [d - 1] ifFalse: [d - y])]
  ]
  isJump: op [ ^op = Jump or: [op = JumpFalse or: [op = JumpTrue]] ]
  isSend: op [ ^op = Send or: [op = SuperSend or: [op = SendArith or: [op = SendSpecial]]] ]
  "site inliné : arguments et receveur dans des temporaires nouveaux, une garde par classe, l'envoi
   normal si aucune ne passe"
  emitSite: i depth: d [
    | pc x y base done callees d0 |
    pc := i at: 1. x := i at: 3. y := i at: 4.
    callees := profileSites at: pc.
    base := nextSlot.
    nextSlot := nextSlot + 1 + y.
    d0 := d - y - 1.
    y to: 1 by: -1 do: [:k | self emitOp: StoreTemp x: base + k. self emitOp: Pop].
    self emitOp: StoreTemp x: base.
    done := self newLabel.
    callees do: [:c | | next |
      next := self newLabel.
      self emitOp: TestClass x: (self literal: (c at: 1)).
      self emitJump: JumpFalse to: next.
      self emitOp: Pop.
      self emitBody: (c at: 2) receiver: base args: y site: pc depth: d0.
      self emitJump: Jump to: done.
      self place: next].
    1 to: y do: [:k | self emitOp: PushTemp x: base + k].
    self emitOp: (i at: 2) x: x y: y.
    self noteSendAt: pc + 3 depth: d0 + 1.
    self place: done.
    (deps includes: (method literals at: x + 1)) ifFalse: [deps add: (method literals at: x + 1)].
    inlined := inlined + 1
  ]
  "corps de l'appelée m : self = case rcv, arguments dans les cases qui suivent, temporaires neufs
   (remis à nil : le site peut être dans une boucle) ; retour = saut à la fin, valeur sur la pile"
  emitBody: m receiver: rcv args: n site: sitePc depth: d0 [
    | r map2 temps end fix2 |
    maxCalleeStack := maxCalleeStack max: m stackSize.
    r := StBytecodeReader on: m.
    temps := nextSlot.
    nextSlot := nextSlot + m numTemps.
    0 to: m numTemps - 1 do: [:k | self emitOp: PushNil. self emitOp: StoreTemp x: temps + k. self emitOp: Pop].
    end := self newLabel.
    map2 := Array new: m bytecodes size.
    fix2 := OrderedCollection new.
    r instructions do: [:i | | pc op x y |
      pc := i at: 1. op := i at: 2. x := i at: 3. y := i at: 4.
      map2 at: pc + 1 put: self here.
      (r depthAt: pc) isNil ifFalse: [
        op = PushSelf ifTrue: [self emitOp: PushTemp x: rcv] ifFalse: [
        (op = PushTemp or: [op = StoreTemp]) ifTrue: [self emitOp: op x: (x < n ifTrue: [rcv + 1 + x] ifFalse: [temps + x - n])] ifFalse: [
        op = PushIvar ifTrue: [self emitOp: PushIvarOf x: rcv y: x] ifFalse: [
        op = StoreIvar ifTrue: [self emitOp: StoreIvarOf x: rcv y: x] ifFalse: [
        (op = PushLit or: [op = PushGlobal or: [op = StoreGlobal]]) ifTrue: [self emitOp: op x: (self literal: (m literals at: x + 1))] ifFalse: [
        (op = Send or: [op = SendSpecial or: [op = SendArith]]) ifTrue: [
          self emitOp: op x: (self literal: (m literals at: x + 1)) y: y.
          self noteBodySendAt: pc + 3 depth: (r depthAt: pc) - (op = SendArith ifTrue: [1] ifFalse: [y])
            callee: m receiver: rcv args: n temps: temps site: sitePc depth: d0] ifFalse: [
        (self isJump: op) ifTrue: [self byte: op; byte: 0; byte: 0. fix2 add: (Array with: n - 2 with: x)] ifFalse: [
        op = ReturnTop ifTrue: [self emitJump: Jump to: end] ifFalse: [
        op = ReturnSelf ifTrue: [self emitOp: PushTemp x: rcv. self emitJump: Jump to: end] ifFalse: [
        self emitOp: op]]]]]]]]]]].
    fix2 do: [:f | self patch: (f at: 1) to: (map2 at: (f at: 2) + 1)].
    self place: end
  ]
]

CompiledMethod extend [
  bytecodes [ ^bytecodes ]
  stackSize [ ^stackSize ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray CompiledMethod Context Dictionary Error Object OrderedCollection Semaphore StBytecodes
  StructureMirror"
