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
  | method code instructions depths |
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
  "profondeur de pile avant chaque instruction atteinte (comme vf-depth-ok? ; nil : jamais atteinte)"
  computeDepths [
    | byPc work |
    depths := Dictionary new.
    byPc := Dictionary new.
    instructions do: [:i | byPc at: (i at: 1) put: i].
    work := OrderedCollection with: 0 -> 0.
    [work isEmpty] whileFalse: [ | a pc d |
      a := work removeFirst.
      pc := a key. d := a value.
      [pc notNil and: [(depths includesKey: pc) not]] whileTrue: [ | i op n |
        depths at: pc put: d.
        i := byPc at: pc.
        op := i at: 2.
        d := d + (self delta: op y: (i at: 4)).
        n := pc + (self lengthOf: op).
        (self isJump: op) ifTrue: [work add: (i at: 3) -> d].
        pc := ((self isReturn: op) or: [op = Jump or: [n >= code size]]) ifTrue: [nil] ifFalse: [n]]]
  ]
  depthAt: pc [ ^depths at: pc ifAbsent: [nil] ]
  "pc des instructions atteintes, dans l'ordre"
  reachablePcs [ ^(instructions collect: [:i | i at: 1]) select: [:pc | depths includesKey: pc] ]
]

"une valeur d'un cadre d'origine, lue dans l'activation optimisée : #self, #(#slot k) (case k depuis
 0 : arguments puis temporaires), #(#stack k) (case k de sa pile), #(#const valeur)"
Object subclass: DeoptFrame [
  | method pc receiver slots stack |
  DeoptFrame class >> method: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources [
    ^self new setMethod: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources
  ]
  "cadre identique à l'activation optimisée (même disposition des cases et de la pile)"
  DeoptFrame class >> identity: aMethod pc: anInteger depth: d [
    ^self method: aMethod pc: anInteger receiver: #self
      slots: ((0 to: aMethod numArgs + aMethod numTemps - 1) collect: [:k | Array with: #slot with: k])
      stack: ((0 to: d - 1) collect: [:k | Array with: #stack with: k])
  ]
  setMethod: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources [
    method := aMethod. pc := anInteger. receiver := aSource. slots := slotSources asArray. stack := stackSources asArray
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
    ^{method. pc. self value: receiver in: aContext.
      slots collect: [:s | self value: s in: aContext].
      stack collect: [:s | self value: s in: aContext]}
  ]
]

Object subclass: DeoptPoint [
  | frames |
  DeoptPoint class >> frames: aCollection [ ^self new setFrames: aCollection ]
  setFrames: aCollection [ frames := aCollection asArray ]
  frames [ ^frames ]
  valuesIn: aContext [ ^frames collect: [:f | f valuesIn: aContext] ]
  printOn: aStream [ aStream nextPutAll: 'a DeoptPoint ('; print: frames size; nextPutAll: ' cadres)' ]
]

"carte d'une méthode optimisée : pc de reprise d'un envoi -> DeoptPoint"
Object subclass: DeoptMap [
  | points |
  DeoptMap class >> new [ ^self basicNew setPoints ]
  setPoints [ points := Dictionary new ]
  at: pc put: aPoint [ points at: pc put: aPoint ]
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
   resume:at:) ; seul endroit qui nomme le miroir racine"
  Deoptimizer class >> deoptimize: aContext above: above at: aPoint [
    ^StructureMirror system deoptimize: aContext above: above frames: (aPoint valuesIn: aContext)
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
]

CompiledMethod extend [
  bytecodes [ ^bytecodes ]
  stackSize [ ^stackSize ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array CompiledMethod Context Dictionary Object OrderedCollection StBytecodes StructureMirror"
