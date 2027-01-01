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
  | method code instructions depths byPc indexes targets |
  StBytecodeReader class >> on: aMethod [ ^self new setMethod: aMethod ]
  setMethod: aMethod [
    method := aMethod.
    code := aMethod bytecodes.
    self decode.
    self computeDepths
  ]
  method [ ^method ]
  "instructions dans l'ordre : Array de #(pc op x y delta lues) (delta : effet sur la profondeur de pile,
   lues : valeurs du sommet que l'instruction lit ; calculés une fois)"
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
      r add: {pc. op. x. y. self delta: op y: y. self consumes: op y: y}.
      pc := pc + (self lengthOf: op)].
    instructions := r asArray
  ]
  isJump: op [ ^op = Jump or: [op = JumpFalse or: [op = JumpTrue]] ]
  isReturn: op [ ^op = ReturnTop or: [op = ReturnSelf or: [op = BlockReturn]] ]
  isSend: op [ ^op = Send or: [op = SuperSend or: [op = SendArith or: [op = SendSpecial or: [op = IntArith]]]] ]
  "pcs des cibles de sauts"
  jumpTargets [
    | r |
    r := Set new.
    instructions do: [:i | (self isJump: (i at: 2)) ifTrue: [r add: (i at: 3)]].
    ^r
  ]
  "pc est-il la cible d'un saut (d'une instruction atteinte ou non) ?"
  isTarget: pc [ ^(pc >= 0 and: [pc < code size]) and: [(targets at: pc + 1) == true] ]
  "rang (1…) dans instructions de l'instruction qui commence à pc, ou 0"
  indexAt: pc [ ^(pc >= 0 and: [pc < code size]) ifTrue: [(indexes at: pc + 1) ifNil: [0]] ifFalse: [0] ]
  "profondeur de pile avant chaque instruction atteinte (comme vf-depth-ok? ; nil : jamais atteinte) ;
   tableaux indexés par pc + 1 (l'optimiseur lit beaucoup de méthodes : pas de Dictionary)"
  computeDepths [
    | work |
    depths := Array new: code size.
    byPc := Array new: code size.
    indexes := Array new: code size.
    targets := Array new: code size.
    instructions doWithIndex: [:i :k | | t |
      byPc at: (i at: 1) + 1 put: i.
      indexes at: (i at: 1) + 1 put: k.
      ((self isJump: (i at: 2)) and: [(t := i at: 3) < code size]) ifTrue: [targets at: t + 1 put: true]].
    work := OrderedCollection new.
    work addLast: 0; addLast: 0.
    [work isEmpty] whileFalse: [ | pc d |
      d := work removeLast.
      pc := work removeLast.
      [pc notNil and: [(depths at: pc + 1) isNil]] whileTrue: [ | i op n |
        depths at: pc + 1 put: d.
        i := byPc at: pc + 1.
        op := i at: 2.
        d := d + (i at: 5).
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

"commun au lecteur et à l'optimiseur"
StBytecodes extend [
  "valeurs du sommet que l'instruction lit"
  consumes: op y: y [
    (op = Send or: [op = SuperSend or: [op = SendSpecial]]) ifTrue: [^y + 1].
    (op = SendArith or: [op = IntArith]) ifTrue: [^2].
    (op = Pop or: [op = Dup or: [op = ReturnTop or: [op = BlockReturn or: [op = ReturnHome
      or: [op = JumpFalse or: [op = JumpTrue or: [op = StoreTemp or: [op = StoreIvar or: [op = StoreGlobal
      or: [op = StoreOuter]]]]]]]]]]) ifTrue: [^1].
    ^0
  ]
]

"une valeur d'un cadre d'origine, lue dans l'activation optimisée : #self, #(#slot k) (case k depuis
 0 : arguments puis temporaires), #(#stack k) (case k de sa pile), #(#const valeur), #(#object id
 classe sources) (objet remplacé par des cases : recréé, une seule fois par désoptimisation même s'il
 paraît dans plusieurs cadres, ses variables d'instance données par leurs sources)"
Object subclass: DeoptFrame [
  | method pc receiver slots stack outer |
  DeoptFrame class >> method: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources [
    ^self new setMethod: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources
  ]
  "cadre d'un bloc : outer = indice (depuis 0) du cadre de son contexte englobant, plus extérieur"
  DeoptFrame class >> method: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources outer: anIndex [
    ^(self new setMethod: aMethod pc: anInteger receiver: aSource slots: slotSources stack: stackSources) setOuter: anIndex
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
  setOuter: anIndex [ outer := anIndex ]
  method [ ^method ]
  pc [ ^pc ]
  outer [ ^outer ]
  "sources : #self ou une source ; #identity ou un tableau ; un nombre de cases ou un tableau"
  receiver [ ^receiver ]
  slots [ ^slots ]
  stack [ ^stack ]
  value: aSource in: aContext [ ^self value: aSource in: aContext memo: IdentityDictionary new ]
  value: aSource in: aContext memo: memo [
    | m |
    aSource == #self ifTrue: [^aContext receiver].
    (aSource at: 1) == #object ifTrue: [
      ^memo at: (aSource at: 2) ifAbsent: [ | o |
        o := (aSource at: 3) basicNew.
        memo at: (aSource at: 2) put: o.
        (aSource at: 4) doWithIndex: [:src :k | o instVarAt: k put: (self value: src in: aContext memo: memo)].
        o]].
    (aSource at: 1) == #const ifTrue: [^aSource at: 2].
    (aSource at: 1) == #closure ifTrue: [^DeoptClosure method: (aSource at: 2) outer: (aSource at: 3)].
    (aSource at: 1) == #slot ifTrue: [^aContext tempAt: (aSource at: 2) + 1].
    (aSource at: 1) == #stack ifTrue: [
      m := aContext method.
      ^aContext tempAt: m numArgs + m numTemps + (aSource at: 2) + 1].
    ^self error: 'bad deoptimization source'
  ]
  "le cadre pour la primitive : #(méthode pc receveur cases pile), et l'indice du cadre englobant pour
   un bloc"
  "pile complétée par des sources (piège d'une garde : arguments de l'envoi gardés dans des cases)"
  appendStack: sources [
    stack isInteger ifTrue: [stack := (0 to: stack - 1) collect: [:k | Array with: #stack with: k]].
    stack := stack , sources asArray
  ]
  valuesIn: aContext [ ^self valuesIn: aContext memo: IdentityDictionary new ]
  valuesIn: aContext memo: memo [
    | n r |
    n := method numArgs + method numTemps.
    r := {method. pc. self value: receiver in: aContext memo: memo.
      slots == #identity
        ifTrue: [(1 to: n) collect: [:k | aContext tempAt: k]]
        ifFalse: [slots collect: [:s | self value: s in: aContext memo: memo]].
      stack isInteger
        ifTrue: [(1 to: stack) collect: [:k | aContext tempAt: aContext method numArgs + aContext method numTemps + k]]
        ifFalse: [stack collect: [:s | self value: s in: aContext memo: memo]]}.
    ^outer isNil ifTrue: [r] ifFalse: [r , (Array with: outer)]
  ]
]

"fermeture à recréer par la désoptimisation : la primitive la remplace par une BlockClosure de la
 méthode de bloc method, de contexte englobant le contexte du cadre outer (indice depuis 0) et de son
 receveur ; ordre des variables lu par le runtime (st/32-optimized.lisp)"
Object subclass: DeoptClosure [
  | method outer |
  DeoptClosure class >> method: aMethod outer: anIndex [ ^self new setMethod: aMethod outer: anIndex ]
  setMethod: aMethod outer: anIndex [ method := aMethod. outer := anIndex ]
  method [ ^method ]
  outer [ ^outer ]
]

Object subclass: DeoptPoint [
  | frames |
  DeoptPoint class >> frames: aCollection [ ^self new setFrames: aCollection ]
  setFrames: aCollection [ frames := aCollection asArray ]
  frames [ ^frames ]
  "les cadres décrivent la reprise au pc (la valeur rendue par un envoi déjà sur la pile)"
  valuesIn: aContext [ | memo | memo := IdentityDictionary new. ^frames collect: [:f | f valuesIn: aContext memo: memo] ]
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
  | points pcs origins scopes ssaMethod |
  "points : les points, dans l'ordre de pcs (leurs pcs) ; pas de Dictionary : pointAt: est lu par le piège
   d'une garde avant que la version ne soit déliée, sans envoi qu'une version optimisée puisse prendre
   (Deoptimizer class>>mapOf:). pcs est lu par le runtime (opt-map-has?)"
  DeoptMap class >> new [ ^self basicNew setPoints ]
  setPoints [ points := #(). pcs := #() ]
  "pour le profileur (opt-prof-frames!, étape 8) : origins, triplets (pc optimisé, portée, pc
   d'origine) par instruction d'origine émise ; scopes, par portée #(méthode parent pcDuSite) (parent
   -1 : la méthode optimisée)"
  setOrigins: anArray scopes: scopeArray [ origins := anArray. scopes := scopeArray ]
  "la SsaMethod dont la version est l'abaissement (épique #437, étape 3), ou nil : la liaison la
   traduit en code de la VM au lieu de traduire les bytecodes de la version (cinquième champ, lu par
   le runtime)"
  setSsaMethod: aSsaMethodOrNil [ ssaMethod := aSsaMethodOrNil ]
  ssaMethod [ ^ssaMethod ]
  "méthode et pc d'origine, de la plus intérieure à la méthode optimisée, au pc optimisé"
  originsAt: pc [
    | k r s o |
    k := 0.
    1 to: origins size by: 3 do: [:i | (origins at: i) <= pc ifTrue: [k := i]].
    r := OrderedCollection new.
    k = 0 ifTrue: [^r].
    s := origins at: k + 1. o := origins at: k + 2.
    [s >= 0] whileTrue: [ | d |
      d := scopes at: s + 1.
      r add: (Array with: (d at: 1) with: o).
      o := d at: 3. s := d at: 2].
    ^r
  ]
  at: pc put: aPoint [
    | i |
    i := self indexOfPc: pc.
    i = 0
      ifTrue: [pcs := pcs , (Array with: pc). points := points , (Array with: aPoint)]
      ifFalse: [points at: i put: aPoint]
  ]
  indexOfPc: pc [ 1 to: pcs size do: [:i | (pcs at: i) = pc ifTrue: [^i]]. ^0 ]
  "prend les portées src (celles de la version de l'optimiseur dont cette carte est l'abaissement : elles
   gardent les inlinées sans état) ; chaque portée d'ici va à la portée de src de même méthode sous la
   même parente, au site le plus proche avant le sien (sinon à la parente), et les origines suivent"
  adoptScopes: src [
    | ids |
    (src isEmpty or: [scopes isEmpty]) ifTrue: [^self].
    ids := Array new: scopes size.
    ids at: 1 put: 0.
    2 to: scopes size do: [:k | | d p best |
      d := scopes at: k. p := ids at: (d at: 2) + 1. best := nil.
      1 to: src size do: [:j | | e |
        e := src at: j.
        ((e at: 2) = p and: [(e at: 1) == (d at: 1) and: [(e at: 3) <= (d at: 3)]]) ifTrue: [
          (best isNil or: [(e at: 3) > ((src at: best + 1) at: 3)]) ifTrue: [best := j - 1]]].
      ids at: k put: (best ifNil: [p])].
    origins := (1 to: origins size) collect: [:i |
      (i \\ 3) = 2 ifTrue: [ids at: (origins at: i) + 1] ifFalse: [origins at: i]].
    scopes := src
  ]
  "portées : #(méthode parent pcDuSite) par portée, la première est la méthode optimisée"
  scopes [ ^scopes ifNil: [#()] ]
  pointAt: pc [ | i | i := self indexOfPc: pc. i = 0 ifTrue: [^nil]. ^points at: i ]
  points [ ^points copy ]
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
  "carte de désoptimisation de la méthode (nil : méthode non optimisée). Boucle en ligne, sans bloc passé
   à une méthode générique : le piège d'une garde (Context>>deoptimizeUncommon) la cherche avant de
   délier la version ; si elle passait par une version optimisée (do: des littéraux) dont la garde
   échoue, le piège reviendrait sans fin (récursion dans le code traduit, sans point d'interruption :
   le bureau ne reprenait plus la main)"
  Deoptimizer class >> mapOf: aMethod [
    | lits |
    lits := aMethod literals.
    lits isNil ifTrue: [^nil].
    1 to: lits size do: [:i | (lits at: i) class == DeoptMap ifTrue: [^lits at: i]].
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
  "piège d'une garde (classe inattendue à un site dont la suite garde un objet remplacé par des cases) :
   la version est déliée (les envois suivants exécutent l'originale, qui pourra être réoptimisée) puis
   l'activation reprend dans les méthodes d'origine, à l'envoi"
  deoptimizeUncommon [
    | point |
    "jusqu'à la déliaison, aucun envoi qu'une version optimisée puisse prendre (mapOf:, pointAt:, at:)"
    point := (Deoptimizer mapOf: method) pointAt: pc.
    Optimizer mirror linkOptimized: nil for: (point frames at: 1) method dependencies: #().
    ^Deoptimizer resume: self at: point
  ]
]

"L'optimiseur (étapes 5 et 6) : un processus (Optimizer start, priorité 7) attend les méthodes chaudes
 que le runtime met en file (activations des méthodes traduites échantillonnées : st/32-optimized.lisp)
 et produit pour chacune une version optimisée liée à l'originale. Inlining des envois que le profil
 (CompiledMethod>>sendProfile) montre vers une ou deux classes, quand la méthode trouvée est courte et
 simple : garde de classe (TEST_CLASS) par classe, corps de l'appelée recopié (self et ses arguments
 dans des temporaires nouveaux, variables d'instance par PUSH_IVAR_OF / STORE_IVAR_OF), et si aucune
 garde ne passe l'envoi normal. Les blocs littéraux passés à une appelée (itérateurs : do:, collect:,
 inject:into:…) sont inlinés avec elle quand ils ne s'échappent pas : value… devient leur corps, leurs
 variables des cases de la méthode optimisée, un ^ un retour (ou un saut à la fin de l'appelée d'où il
 revient) ; dans l'appelée, un envoi à self qui passe un tel bloc est inliné lui aussi (classe exacte,
 sans garde). Chaque portée inlinée (OptScope) donne un cadre à la désoptimisation, les blocs leur
 contexte et leur fermeture (DeoptClosure). Une version défaite se désoptimise au retour d'un envoi
 (piège du runtime et carte DeoptMap), au contrôle d'un saut arrière (cellule Association de clé
 l'originale, mise à false par le runtime quand le lien est défait) ou par le parcours de la pile.
 L'optimiseur ne s'optimise pas."
"le processus de l'optimiseur, son sémaphore et ses comptes (un seul par VM)"
Object subclass: OptimizerState [
  | proc sem stats counts events warm reasons noIr pending noIrOpt |
  "les versions passent par l'IR SSA (épique #437, étape 3) : traduites, vérifiées, abaissées et
   traduites par le runtime depuis leur SsaMethod ; sinon la version de l'optimiseur telle quelle"
  "abaissement par l'IR SSA (épique #437), en deux temps (#440), ouvert par défaut depuis #441 ;
   Optimizer lowersThroughIr: false le coupe"
  lowersThroughIr [ ^noIr ~~ true ]
  lowersThroughIr: aBoolean [ noIr := aBoolean not ]
  "passes d'optimisation de l'IR SSA avant l'abaissement (épique #467) ; Optimizer optimizesIr: false
   les coupe (mesures, tests)"
  optimizesIr [ ^noIrOpt ~~ true ]
  optimizesIr: aBoolean [ noIrOpt := aBoolean not ]
  reasons [ ^reasons ifNil: [reasons := Dictionary new] ]
  "versions liées sans passer par l'IR, en attente de leur abaissement (#440) : version -> #(méthode
   dépendances)"
  pending [ ^pending ifNil: [pending := IdentityDictionary new] ]
  resetReasons [ reasons := nil ]
  "derniers événements de l'optimiseur (OptimizerEvent, au plus 200 : outil « Optimiseur »)"
  events [ ^events ifNil: [events := OrderedCollection new] ]
  note: anEvent [
    self events add: anEvent.
    events size > 200 ifTrue: [events removeFirst]
  ]
  "méthodes optimisées gardées avec leurs profils pour le démarrage à chaud : Array de
   #(originale profils) (profils : IdentityDictionary méthode -> profil d'envois), ou nil"
  warm [ ^warm ] warm: anArrayOrNil [ warm := anArrayOrNil ]
  "optimisations faites par Classe>>sélecteur (bornées : Optimizer>>optimize:)"
  counts [ ^counts ifNil: [counts := Dictionary new] ]
  proc [ ^proc ] proc: p [ proc := p ]
  sem [ ^sem ] sem: s [ sem := s ]
  stats [ ^stats ifNil: [stats := Dictionary new. #(#optimized #refused #failed #exhausted #typedSites #provenSites #lowered #plain #intLowered #relinked #relowered #paused) do: [:k | stats at: k put: 0]. stats] ]
]

StBytecodes subclass: Optimizer [
  | method reader code n lits fixups map validity nextSlot deps inlined profileSites maxDepth marks placeholders
    scratch root currentSite origins nOrigins scopes readerCache intCache siteFlags profileCache inlinedBytes
    noVirtual nObjects virtualCache proof savedProfiles refusal guards known knownSelf entryGuards customClasses valueCache emitted |
  MaxMethodBytes := 600.
  "taille au-delà de laquelle le JIT de l'étage 2 ne traduit pas une méthode sans boucle
   (SysRtJit stjitMaxStraight, #427) : au-delà, l'IR (étape 2c)"
  StraightBytes := 400.
  MaxCalleeBytes := 40.
  "itérateur qui reçoit des blocs inlinés, bloc inliné ; portées imbriquées au plus (racine comprise)"
  MaxIteratorBytes := 120.
  MaxBlockBytes := 200.
  MaxScopeDepth := 6.
  MaxCodeBytes := 1500.
  "classes d'un site inliné (le profil en garde 4 ; au-delà, mégamorphe) ; octets de bytecodes des
   appelées inlinées dans les portées inlinées (inlining sur plusieurs niveaux), par optimisation"
  MaxSiteClasses := 4.
  MaxNestedBytes := 300.
  "optimisations d'une même méthode (Classe>>sélecteur : redéfinitions comprises) avant qu'elle ne soit
   plus optimisée ; chaque version traduite par le JIT des méthodes laisse du code qui n'est jamais
   rendu"
  MaxOptimizations := 4.
  "budget de l'optimiseur (#475) : après BurstMicros de travail d'affilée (horloge des Delay, virtuelle
   dans les tests), il dort PauseMicros ; les processus de priorité plus basse tournent pendant ce temps
   (au seuil 1, la file ne se vidait jamais et le processus de priorité 7 les affamait)"
  BurstMicros := 20000.
  PauseMicros := 5000.
  "corps spécialisés par classe de self dans une version (épique #413, étape 3)"
  MaxCustomBodies := 3.
  "appelée spécialisée par valeur d'une variable d'instance (étape 5) : au plus"
  MaxValueCalleeBytes := 120.
  State := OptimizerState new.
  "sites tirés des types (épique #214, étape 8) : objet qui répond à sitesOf: (pc -> classes), ou nil"
  TypeHints := nil.
  Optimizer class >> sharedVariables [ ^#(#State #TypeHints) ]
  "les types comme points de départ : un site que le profil n'a pas vu (branche encore froide) est
   inliné d'après le type de son receveur, toujours derrière ses gardes de classe"
  Optimizer class >> typeHints: anObject [ TypeHints := anObject ]
  Optimizer class >> typeHints [ ^TypeHints ]
  "le miroir racine : seul endroit qui le nomme (optimiseur et désoptimisation)"
  Optimizer class >> mirror [ ^StructureMirror system ]
  "x : Semaphore de l'optimiseur, SmallInteger seuil (0 coupe), CompiledMethod (laissée à
   l'interpréteur), nil ; rend la prochaine méthode chaude"
  Optimizer class >> control: x [ ^self mirror optimizerControl: x ]
  "these methods translated by the method JIT at their next activation, without waiting for the
   threshold (#631: a driver's hot path, entered a few times per interrupt, would stay interpreted
   for thousands of interrupts); root only, nothing on a runtime that does not know the request"
  Optimizer class >> translateSoon: methods [
    [methods do: [:m | self control: {m. 1}]] on: StructureError do: [:e | nil]
  ]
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
    State proc isNil ifFalse: [self warmStart. ^State proc].
    self interpretOwnCode.
    sem := Semaphore new.
    State sem: sem.
    self control: sem.
    p := [[true] whileTrue: [sem wait. self drain]] newProcess.
    p name: 'optimiseur'.
    p priority: aPriority.
    State proc: p.
    p resume.
    self warmStart.
    ^p
  ]
  "les méthodes de l'optimiseur ont un seuil propre du JIT, au moins 1 000 activations (épique #413,
   étape 7) : traduites au seuil bas du JIT, elles coûtaient plus que les optimisations qu'elles font
   (composite au seuil 1 : environ 80 millions d'instructions d'émission pour 150 traductions servies
   une dizaine de fois) ; jamais traduites, elles coûtaient trop quand l'optimiseur travaille beaucoup
   (50 versions)"
  Optimizer class >> interpretOwnCode [
    "un runtime plus ancien refuse : rien n'est marqué (objets d'amorçage de transition)"
    [self ownClasses do: [:c | c selectors do: [:sel | self control: c >> sel]]] on: StructureError do: [:e | nil]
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
  "--- raisons (épique #413, étape 0) : chaque site du profil compté une fois par optimisation essayée,
   inliné (#inlined) ou non, avec la raison (#megamorphic, #tooManyClasses, #coldSite : jamais exécuté,
   #noMethod, appelée refusée :
   #calleePrimitive, #calleeTooBig, #calleeHasBlocks…, abandon pendant l'émission : #codeTooBig,
   #tooDeep, #objectEscapes…) ; méthode refusée : #method…, #noProfile (pas de traduction profilée),
   #noSends (aucun envoi profilé)"
  Optimizer class >> noteReason: aSymbol [ | d | d := State reasons. d at: aSymbol put: (d at: aSymbol ifAbsent: [0]) + 1 ]
  "raison -> nombre, du plus fréquent au moins fréquent"
  Optimizer class >> reasons [
    | r |
    r := OrderedCollection new.
    State reasons keysAndValuesDo: [:k :v | r add: k -> v].
    ^(r asSortedCollection: [:a :b | a value > b value or: [a value = b value and: [a key <= b key]]]) asArray
  ]
  Optimizer class >> resetReasons [ State resetReasons ]
  "la file du runtime, dans l'ordre où les traductions ont atteint leur compte (les plus chaudes d'abord :
   chacune y entre une fois, à opt-countdown activations), travail borné par tranche"
  Optimizer class >> drain [ ^self budgeted: [self control: nil] do: [:m | self optimizeQuietly: m] ]
  "workBlock sur chaque élément que rend nextBlock jusqu'à nil ; après BurstMicros de travail d'affilée,
   une pause de PauseMicros (Delay) laisse tourner les processus moins prioritaires"
  Optimizer class >> budgeted: nextBlock do: workBlock [
    | x t0 |
    t0 := Delay clock.
    [(x := nextBlock value) notNil] whileTrue: [
      workBlock value: x.
      Delay clock - t0 >= BurstMicros ifTrue: [
        self count: #paused.
        (Delay forMicroseconds: PauseMicros) wait.
        t0 := Delay clock]]
  ]
  "une erreur de l'optimiseur ne doit rien arrêter : comptée, la méthode reste telle quelle"
  Optimizer class >> optimizeQuietly: aMethod [
    ^[self optimizeFromQueue: aMethod] on: Error do: [:e |
      self count: #failed.
      State note: (OptimizerEvent kind: #failed method: aMethod detail: e messageText).
      nil]
  ]
  "optimise et lie aMethod ; rend la version optimisée, ou nil (rien à gagner, refusée, ou méthode
   déjà optimisée MaxOptimizations fois : « non optimisable »)"
  Optimizer class >> optimize: aMethod [ ^self optimize: aMethod profiles: nil ]
  "versions liées en attente de leur abaissement par l'IR (#440)"
  Optimizer class >> pendingCount [ ^State pending size ]
  "une méthode de la file du runtime : abaissement par l'IR en deux temps (#440). La traduction par
   l'IR coûte de l'ordre de 0,2 s par méthode (SsaTranslator, juge, abaissement, en Smalltalk) : elle
   n'est payée que par une méthode qui reste chaude une fois optimisée. À sa première entrée dans la
   file, la version de l'optimiseur est liée telle quelle ; le compteur de sa traduction repart de
   zéro, et le runtime met la version dans la file après 8 opt-countdown de ses activations (la liaison
   passe par la recherche : c'est la version qui est activée et comptée, opt-sample!) : elle est alors
   abaissée par l'IR et liée à la place. Un appel direct d'optimize: abaisse tout de suite"
  Optimizer class >> optimizeFromQueue: aMethod [
    (State pending includesKey: aMethod) ifTrue: [^self relowered: aMethod].
    ^self optimize: aMethod profiles: nil deferringIr: true
  ]
  "la version v, en attente et encore liée, abaissée par l'IR et liée à sa place ; nil : refusée par le
   juge ou à la liaison (v reste liée), ou plus liée"
  Optimizer class >> relowered: v [
    | e aMethod low |
    e := State pending removeKey: v ifAbsent: [^nil].
    aMethod := e at: 1.
    (aMethod optimizedVersion == v and: [self isCurrent: aMethod]) ifFalse: [^nil].
    low := self lowered: v dependencies: (e at: 2).
    low == v ifTrue: [^nil].
    [self mirror linkOptimized: low for: aMethod dependencies: (e at: 2)] on: Error do: [:x | self noteReason: #irRefused. ^nil].
    self count: #relowered.
    State note: ((OptimizerEvent kind: #lowered method: aMethod detail: #()) version: low; dependencies: (e at: 2); yourself).
    ^low
  ]
  "note v (version de aMethod liée sans l'IR) en attente ; les entrées dont la version n'est plus liée
   sont retirées au-delà de 256"
  Optimizer class >> deferIr: v for: aMethod dependencies: deps [
    | p |
    p := State pending.
    p size >= 256 ifTrue: [
      (p keys select: [:k | ((p at: k) at: 1) optimizedVersion ~~ k]) do: [:k | p removeKey: k]].
    p at: v put: {aMethod. deps}
  ]
  "même chose, avec des profils gardés (démarrage à chaud : IdentityDictionary méthode -> profil, lu
   quand la méthode n'a pas de traduction qui tienne le sien), ou nil"
  Optimizer class >> optimize: aMethod profiles: aDictionaryOrNil [ ^self optimize: aMethod profiles: aDictionaryOrNil deferringIr: false ]
  "deferIr : la version est liée sans passer par l'IR et notée en attente (optimizeFromQueue:)"
  Optimizer class >> optimize: aMethod profiles: aDictionaryOrNil deferringIr: deferIr [
    | o opt key |
    key := self keyOf: aMethod.
    (State counts at: key ifAbsent: [0]) >= MaxOptimizations ifTrue: [
      self count: #exhausted.
      State note: (OptimizerEvent kind: #exhausted method: aMethod detail: MaxOptimizations printString , ' optimisations').
      ^nil].
    o := self new.
    o savedProfiles: aDictionaryOrNil.
    opt := o build: aMethod.
    opt isNil ifTrue: [
      (self plainLowered: aMethod) ifNotNil: [:low | ^low].
      (self intLowered: aMethod) ifNotNil: [:low | ^low].
      self count: #refused.
      State note: (OptimizerEvent kind: #refused method: aMethod detail: o refusal).
      ^nil].
    (deferIr and: [State lowersThroughIr])
      ifTrue: [
        self mirror linkOptimized: opt for: aMethod dependencies: o dependencies.
        self deferIr: opt for: aMethod dependencies: o dependencies]
      ifFalse: [opt := self link: (self lowered: opt dependencies: o dependencies) or: opt for: aMethod dependencies: o dependencies].
    State counts at: key put: (State counts at: key ifAbsent: [0]) + 1.
    self count: #optimized.
    State note: ((OptimizerEvent kind: (aDictionaryOrNil isNil ifTrue: [#optimized] ifFalse: [#warm]) method: aMethod detail: o guards)
      version: opt; dependencies: o dependencies; shape: o shape; yourself).
    ^opt
  ]
  "la version opt par l'IR SSA (épique #437, étape 3) : traduite, vérifiée (le juge), puis abaissée en
   une version qui porte sa SsaMethod, que la liaison traduit en code de la VM ; une IR refusée (ou
   une erreur de la chaîne) laisse opt, comptée par la raison #irRefused"
  Optimizer class >> lowered: opt dependencies: deps [
    | low |
    (State lowersThroughIr and: [(self ir: #SsaTranslator) notNil]) ifFalse: [^opt].
    low := [| ssa |
      ssa := (self ir: #SsaTranslator) translate: opt.
      self renewValidityIn: ssa.
      ssa setDependencies: deps.
      ssa verify.
      State optimizesIr ifTrue: [ssa := (self ir: #SsaOptimizer) optimize: ssa].
      ssa lowered] on: Error do: [:e | nil].
    low notNil ifTrue: [(Deoptimizer mapOf: low) adoptScopes: (Deoptimizer mapOf: opt) scopes].
    low isNil ifTrue: [self noteReason: #irRefused. ^opt].
    self count: #lowered.
    ^low
  ]
  "la version abaissée reçoit sa propre association de validité (méthode d'origine -> booléen, lue par
   ses contrôles et par opt-validity du runtime) : la traduction de l'IR reprend les littéraux de opt,
   et lier la version abaissée à la place de opt (relowered:) passe à false l'association de opt
   (opt-unlink-at!) ; partagée, elle rendait la nouvelle version invalide dès sa liaison, désoptimisée
   à chaque tour de boucle (#441)"
  Optimizer class >> renewValidityIn: ssa [
    | lits |
    lits := ssa literals.
    1 to: lits size do: [:k | | a |
      a := lits at: k.
      (a class == Association and: [(a key isKindOf: CompiledMethod) and: [a value == true or: [a value == false]]])
        ifTrue: [lits at: k put: a key -> a value]]
  ]
  "étape 2c de l'épique #437 : une méthode que le JIT de l'étage 2 laisse à l'interpréteur (sans boucle,
   plus de stjitMaxStraight octets : le runtime la met dans la file une fois) et que l'optimiseur refuse
   faute de profil est traduite par l'IR sans profil, vérifiée, abaissée et liée comme une version ; le
   runtime traduit sa SsaMethod, dont le code tient moins de place que la traduction des bytecodes
   (#427) ; rend la version liée, ou nil"
  Optimizer class >> plainLowered: aMethod [
    | low |
    (State lowersThroughIr and: [(self ir: #SsaTranslator) notNil and: [self isPlainCandidate: aMethod]]) ifFalse: [^nil].
    low := [| ssa |
      ssa := (self ir: #SsaTranslator) translate: aMethod.
      ssa setDependencies: #().
      ssa verify.
      ssa lowered] on: Error do: [:e | nil].
    low isNil ifTrue: [self noteReason: #irRefused. ^nil].
    [self mirror linkOptimized: low for: aMethod dependencies: #()] on: Error do: [:e | self noteReason: #irRefused. ^nil].
    self count: #lowered.
    self count: #plain.
    State note: ((OptimizerEvent kind: #plain method: aMethod detail: #()) version: low; dependencies: #(); yourself).
    ^low
  ]
  "#470 : une méthode récursive (elle envoie son propre sélecteur, comme fib) que l'optimiseur refuse
   faute de site à inliner, mais dont le profil a vu des envois : son IR, avec les passes (promoteInts :
   garde d'entier sur self à l'entrée, comparaisons et opérations entières sans test d'étiquette ;
   un receveur qui n'est pas un SmallInteger désoptimise), abaissée et liée comme une version si les
   passes y ont mis une opération entière ; rend la version liée, ou nil. Seulement les méthodes
   récursives : une traduction de plus pour chaque méthode refusée alourdirait l'optimiseur"
  Optimizer class >> intLowered: aMethod [
    | low ssa |
    (State lowersThroughIr and: [State optimizesIr and: [(self ir: #SsaTranslator) notNil and: [aMethod sendProfile notNil
      and: [(self isRecursive: aMethod) and: [(self new methodRefusalOf: aMethod) isNil]]]]]) ifFalse: [^nil].
    low := [
      ssa := (self ir: #SsaTranslator) translate: aMethod.
      ssa setDependencies: #().
      ssa verify.
      ssa := (self ir: #SsaOptimizer) optimize: ssa.
      (self hasIntOps: ssa) ifTrue: [ssa lowered] ifFalse: [nil]] on: Error do: [:e | nil].
    low isNil ifTrue: [^nil].
    [self mirror linkOptimized: low for: aMethod dependencies: ssa dependencies] on: Error do: [:e | self noteReason: #irRefused. ^nil].
    self count: #lowered.
    self count: #intLowered.
    State note: ((OptimizerEvent kind: #intLowered method: aMethod detail: #()) version: low; dependencies: ssa dependencies; yourself).
    ^low
  ]
"aMethod s'appelle-t-elle elle-même ? Un site de son profil qui envoie son sélecteur a vu une classe
   où la recherche trouve aMethod (fib : (self - 1) fib, vu SmallInteger). Pas un envoi du même
   sélecteur à un autre objet (OrderedCollection>>at: envoie at: à son Array) : sa traduction par l'IR
   coûtait plus que ce qu'elle rapportait (bancs composite, ocollection, gcpause)"
  Optimizer class >> isRecursive: aMethod [
    | bc sel prof |
    sel := aMethod selector.
    bc := aMethod bytecodes.
    prof := aMethod sendProfile.
    prof isNil ifTrue: [^false].
    ^prof anySatisfy: [:site | | pc |
      pc := (site at: 1) - 3.
      (pc >= 0 and: [pc + 2 <= bc size and: [(#(15 26 28 33) includes: (bc at: pc + 1))
        and: [(aMethod literals at: (bc at: pc + 2) + 1) == sel]]])
        and: [(site at: 2) anySatisfy: [:c | (c whichClassIncludesSelector: sel) ifNil: [false] ifNotNil: [:d | (d compiledMethodAt: sel) == aMethod]]]]
  ]
  "l'IR (avant abaissement) a-t-elle une opération entière (IADD … IEQ) ?"
  Optimizer class >> hasIntOps: ssa [ ^ssa blocks anySatisfy: [:b | b instrs anySatisfy: [:i | i op between: 13 and: 18]] ]
  "aMethod : sans traduction ni profil, plus grande que ce que l'étage 2 traduit sans boucle, pas plus
   grande que ce que l'optimiseur accepte"
  Optimizer class >> isPlainCandidate: aMethod [
    ^aMethod sendProfile isNil
      and: [aMethod bytecodes size > StraightBytes
      and: [(self new methodRefusalOf: aMethod) isNil]]
  ]
  "lie low (abaissée par l'IR) à aMethod ; si la liaison la refuse (vérification), lie la version opt de
   l'optimiseur à la place (raison #irRefused) ; rend la version liée"
  Optimizer class >> link: low or: opt for: aMethod dependencies: deps [
    | refused |
    low == opt ifTrue: [self mirror linkOptimized: opt for: aMethod dependencies: deps. ^opt].
    refused := false.
    [self mirror linkOptimized: low for: aMethod dependencies: deps] on: Error do: [:e | refused := true].
    refused ifFalse: [^low].
    self noteReason: #irRefused.
    self mirror linkOptimized: opt for: aMethod dependencies: deps.
    ^opt
  ]
  "la chaîne de l'IR pour les versions suivantes (vrai par défaut), rend l'ancienne valeur"
  Optimizer class >> lowersThroughIr: aBoolean [ | old | old := State lowersThroughIr. State lowersThroughIr: aBoolean. ^old ]
  "passes de l'IR SSA (épique #467), rend l'ancienne valeur"
  Optimizer class >> optimizesIr: aBoolean [ | old | old := State optimizesIr. State optimizesIr: aBoolean. ^old ]
  "derniers événements (OptimizerEvent), du plus ancien au plus récent"
  Optimizer class >> events [ ^State events asArray ]
  "--- démarrage à chaud : avant l'écriture d'une image (ImageWriter, image du binaire), les méthodes
   optimisées sont notées avec leurs profils d'envois (celui de l'originale et ceux des méthodes
   inlinées : objets du tas, sans le code natif ni les liens, que l'image ne garde pas) ; au démarrage,
   elles sont réoptimisées en tâche de fond d'après ces profils, sans attendre d'être de nouveau
   chaudes"
  "(épique #437, étape 5 : avec la version abaissée par l'IR quand elle en porte une, et le contrat de
   l'image : #(méthode profils version contrat), la version nil sinon)"
  Optimizer class >> rememberForImage [ ^self remember: self report methods ]
  "même chose pour ces méthodes seulement"
  Optimizer class >> remember: someMethods [
    | r contract |
    r := OrderedCollection new.
    contract := ImageContract current version.
    someMethods do: [:m | | v profiles low |
      profiles := IdentityDictionary new.
      v := m optimizedVersion.
      (Array with: m) , (v isNil ifTrue: [#()] ifFalse: [self inlinedMethodsOf: v]) do: [:x |
        (profiles includesKey: x) ifFalse: [x sendProfile ifNotNil: [:p | profiles at: x put: p]]].
      low := (v notNil and: [(Deoptimizer mapOf: v) notNil and: [(Deoptimizer mapOf: v) ssaMethod notNil]]) ifTrue: [v] ifFalse: [nil].
      (profiles isEmpty and: [low isNil]) ifFalse: [r add: (Array with: m with: profiles with: low with: contract)]].
    State warm: (r isEmpty ifTrue: [nil] ifFalse: [r asArray]).
    ^r size
  ]
  "méthodes des portées inlinées d'une version optimisée (sa carte, dernier littéral)"
  Optimizer class >> inlinedMethodsOf: aVersion [
    | map |
    map := Deoptimizer mapOf: aVersion.
    ^map isNil ifTrue: [#()] ifFalse: [(map scopes collect: [:sc | sc at: 1]) asArray]
  ]
  "méthodes notées par rememberForImage et pas encore réoptimisées"
  Optimizer class >> remembered [ ^(State warm ifNil: [#()]) collect: [:e | e at: 1] ]
  "réoptimisation en tâche de fond (priorité 3, sous les applications) ; rien si rien n'est noté"
  Optimizer class >> warmStart [
    State warm isNil ifTrue: [^nil].
    ^[self reoptimizeRemembered] forkAt: 3
  ]
  "réoptimise maintenant les méthodes notées encore installées (pas redéfinies, pas déjà liées) ;
   rend le nombre de versions recréées"
  Optimizer class >> reoptimizeRemembered [
    | w k |
    w := State warm.
    State warm: nil.
    w isNil ifTrue: [^0].
    k := 0.
    w do: [:e | | m |
      m := e at: 1.
      ((self isCurrent: m) and: [m optimizedVersion isNil]) ifTrue: [
        (self relinkRemembered: e)
          ifTrue: [k := k + 1]
          ifFalse: [
            ((e at: 2) isEmpty not and: [([self optimize: m profiles: (e at: 2)] on: Error do: [:x | self count: #failed. nil]) notNil])
              ifTrue: [k := k + 1]]]].
    ^k
  ]
  "épique #437, étape 5 : la version abaissée gardée par l'image est liée telle quelle, sans profiler ni
   optimiser, si sa SsaMethod est celle de la méthode, du même contrat, sur des méthodes inlinées encore
   installées, et si le juge (SsaVerifier) l'accepte : une IR de l'image n'est pas fiable. Le runtime
   la vérifie encore à la liaison avant de la traduire. Rend vrai si elle est liée ; faux : réoptimisée
   d'après les profils (ou laissée)"
  Optimizer class >> relinkRemembered: anEntry [
    | m low map ssa |
    (anEntry size >= 4 and: [(low := anEntry at: 3) notNil]) ifFalse: [^false].
    m := anEntry at: 1.
    (anEntry at: 4) = ImageContract current version ifFalse: [self noteReason: #imageIrStale. ^false].
    (low isKindOf: CompiledMethod) ifFalse: [self noteReason: #imageIrRefused. ^false].
    map := Deoptimizer mapOf: low.
    ssa := map isNil ifTrue: [nil] ifFalse: [map ssaMethod].
    ((self ir: #SsaMethod) notNil and: [(ssa isKindOf: (self ir: #SsaMethod)) and: [ssa method == m]])
      ifFalse: [self noteReason: #imageIrRefused. ^false].
    ((self inlinedMethodsOf: low) allSatisfy: [:x | (x isKindOf: CompiledMethod) and: [self isCurrent: x]])
      ifFalse: [self noteReason: #imageIrStale. ^false].
    ([ssa verify. true] on: Error do: [:e | false]) ifFalse: [self noteReason: #imageIrRefused. ^false].
    ([self mirror linkOptimized: low for: m dependencies: ssa dependencies. true] on: Error do: [:e | false])
      ifFalse: [self noteReason: #imageIrRefused. ^false].
    self count: #relinked.
    State note: ((OptimizerEvent kind: #image method: m detail: #()) version: low; dependencies: ssa dependencies; yourself).
    ^true
  ]
  "aMethod est-elle encore la méthode installée de sa classe pour son sélecteur ?"
  Optimizer class >> isCurrent: aMethod [
    | c |
    c := aMethod methodClass.
    ^c notNil and: [(c includesSelector: aMethod selector) and: [(c compiledMethodAt: aMethod selector) == aMethod]]
  ]
  "les méthodes traduites après cet appel tiennent un profil des envois (sans lui, seulement quand le
   seuil de l'optimiseur n'est pas nul) : tests, optimisation à la main"
  Optimizer class >> profileSends [ self control: #profile ]
  Optimizer class >> keyOf: aMethod [ ^aMethod methodClass -> aMethod selector ]
  "oublie les optimisations comptées de aMethod (tests : une même méthode optimisée par plusieurs)"
  Optimizer class >> forget: aMethod [ State counts removeKey: (self keyOf: aMethod) ifAbsent: [nil] ]
  "aMethod (sa classe et son sélecteur) peut-elle encore être optimisée ?"
  Optimizer class >> maxOptimizations [ ^MaxOptimizations ]
  Optimizer class >> isExhausted: aMethod [ ^(State counts at: (self keyOf: aMethod) ifAbsent: [0]) >= MaxOptimizations ]
  "rapport (Smalltalk optimizer)"
  Optimizer class >> report [ ^OptimizerReport new setCounters: (self control: #report) stats: self stats copy running: self isRunning ]
  "version optimisée de aMethod sans la lier (tests), ou nil"
  Optimizer class >> versionOf: aMethod [ ^self new build: aMethod ]
  "classes de l'optimiseur : leurs méthodes ne sont pas optimisées"
  "classes de l'optimiseur et de la désoptimisation, et leurs métaclasses : jamais optimisées, laissées à
   l'interpréteur (interpretOwnCode)"
  Optimizer class >> ownClasses [
    | r |
    r := OrderedCollection new.
    self ownInstanceClasses do: [:c | r add: c; add: c class].
    ^r asArray
  ]
  Optimizer class >> ownInstanceClasses [
    ^{Optimizer. OptimizerState. StBytecodeReader. Deoptimizer. DeoptFrame. DeoptPoint. DeoptMap. DeoptClosure.
      OptScope. OptClosure. OptObject. OptConst. OptProof. OptimizerBail. OptimizerReport. OptimizerEvent}
  ]
  "classes de l'IR SSA (épique #437 : la chaîne de chaque version) : jamais optimisées non plus, mais
   traduites par le JIT au seuil ordinaire (interprétées, la chaîne coûtait le double)"
  Optimizer class >> irClasses [
    ^(#(#SsaError #SsaRef #SsaInstr #SsaBlock #SsaMethod #SsaVerifier #SsaTranslator #SsaValueSet #SsaPlacement
      #SsaPlan #SsaLowering #SsaBuilder) collect: [:n | self ir: n]) reject: [:c | c isNil]
  ]
  "classe de l'IR SSA (85-optimizerssa.st) nommée aSymbol, ou nil : l'IR n'est pas dans le noyau des
   conteneurs (World hostOnlyFileNames), où ce fichier se compile sans elle"
  Optimizer class >> ir: aSymbol [ ^Smalltalk at: aSymbol ifAbsent: [nil] ]
  "aClass est-elle une classe de l'optimiseur ou de l'IR (ou leur métaclasse) ? (sans construire de
   liste : testé pour chaque appelée)"
  Optimizer class >> isOwnClass: aClass [
    | c |
    c := aClass isMeta ifTrue: [aClass soleInstance] ifFalse: [aClass].
    (self ownInstanceClasses includes: c) ifTrue: [^true].
    "(les classes de l'IR se nomment toutes Ssa… : irClasses, qui les cherche par leur nom, seulement
      pour celles-là)"
    c name size > 3 ifFalse: [^false].
    ((c name at: 1) == $S and: [(c name at: 2) == $s and: [(c name at: 3) == $a]]) ifFalse: [^false].
    ^self irClasses includes: c
  ]
  "texte de l'IR de aMethod pour les outils : celle de la version abaissée liée s'il y en a une, sinon
   la traduction de la méthode (sans la lier), ou la raison du refus"
  Optimizer class >> irTextOf: aMethod [
    | low map ssa nl |
    nl := String with: Character lf.
    (self ir: #SsaTranslator) isNil ifTrue: [^'IR absente de ce système'].
    low := aMethod optimizedVersion.
    map := low isNil ifTrue: [nil] ifFalse: [Deoptimizer mapOf: low].
    ssa := map isNil ifTrue: [nil] ifFalse: [map ssaMethod].
    ssa notNil ifTrue: [^'version liée, abaissée par l''IR (' , low bytecodes size printString , ' octets)' , nl , ssa disassembly].
    ssa := [(self ir: #SsaTranslator) translate: aMethod] on: Error do: [:e | ^'IR refusée : ' , e messageText].
    ^(low isNil ifTrue: ['aucune version liée'] ifFalse: ['version liée sans IR']) , ' ; traduction de la méthode :' , nl , ssa disassembly
  ]

  dependencies [ ^deps asArray ]
  savedProfiles: aDictionaryOrNil [ savedProfiles := aDictionaryOrNil ]
  "profil d'envois de m : celui de sa traduction, sinon celui gardé (démarrage à chaud), ou nil"
  profileOf: m [
    | p |
    p := m sendProfile.
    (p isNil and: [savedProfiles notNil]) ifTrue: [p := savedProfiles at: m ifAbsent: [nil]].
    ^p
  ]
  "pourquoi build: a rendu nil"
  refusal [ ^refusal ifNil: ['rien à gagner'] ]
  noteEmitted: aSymbol [ emitted at: aSymbol put: (emitted at: aSymbol ifAbsent: [0]) + 1 ]
  "ce que la version construite doit aux étapes de l'épique #413 (outil « Optimiseur ») : textes"
  shape [
    | r |
    r := OrderedCollection new.
    (customClasses isNil or: [customClasses isEmpty]) ifFalse: [
      r add: 'corps par classe de self : ' , (customClasses inject: '' into: [:a :c | a , ' ' , c name])].
    (entryGuards isNil or: [entryGuards isEmpty]) ifFalse: [
      r add: 'gardes d''entrée : ' , (entryGuards inject: '' into: [:a :g |
        a , ' ' , ((g at: 1) < 0 ifTrue: ['self'] ifFalse: [(method tempNames ifNil: [#()]) at: (g at: 1) + 1 ifAbsent: ['arg ' , (g at: 1) printString]]) , ' ' , (g at: 2) name])].
    emitted isNil ifFalse: [
      (emitted at: #valueGuard ifAbsent: [0]) > 0 ifTrue: [r add: 'gardes sur une valeur : ' , (emitted at: #valueGuard) printString , ' site(s)'].
      (emitted at: #factSite ifAbsent: [0]) > 0 ifTrue: [r add: 'sites prouvés par les types : ' , (emitted at: #factSite) printString]].
    ^r asArray
  ]
  "gardes de la racine de la version construite : Array de #(pc sélecteur classes)"
  guards [ ^guards ifNil: [#()] ]
  "lecteur de m, fait une fois par optimisation (choix des sites, essais repris après un abandon,
   analyses, portées) : un lecteur ne change plus après sa construction, une méthode non plus"
  readerFor: m [
    readerCache isNil ifTrue: [readerCache := IdentityDictionary new].
    ^readerCache at: m ifAbsent: [readerCache at: m put: (StBytecodeReader on: m)]
  ]
  "cases entières de m (intSlotsOf:reader:), calculées une fois par optimisation"
  intSlotsFor: m [
    intCache isNil ifTrue: [intCache := IdentityDictionary new].
    ^intCache at: m ifAbsent: [intCache at: m put: (self intSlotsOf: m reader: (self readerFor: m))]
  ]
  "classes vues par le site de m à pc (profil de sa traduction : 1 à MaxSiteClasses, pas mégamorphe),
   ou nil ; profil lu une fois par méthode et par optimisation"
  profiledClassesOf: m at: pc [ ^(self profileTableOf: m) at: pc ifAbsent: [nil] ]
  "table du profil de m : pc de l'envoi -> classes (1 à MaxSiteClasses, pas mégamorphe) ; sous #quiet,
   les pc des sites sans aucune classe (un SEND_ARITH qui n'a jamais pris son chemin lent : deux
   SmallInteger, sans débordement)"
  profileTableOf: m [
    profileCache isNil ifTrue: [profileCache := IdentityDictionary new].
    ^profileCache at: m ifAbsent: [ | d prof quiet |
      d := Dictionary new.
      quiet := Set new.
      prof := self profileOf: m.
      prof isNil ifFalse: [prof do: [:site |
        ((site at: 3) not and: [(site at: 2) size between: 1 and: MaxSiteClasses]) ifTrue: [d at: (site at: 1) - 3 put: (site at: 2)].
        ((site at: 3) not and: [(site at: 2) isEmpty]) ifTrue: [quiet add: (site at: 1) - 3]]].
      d at: #quiet put: quiet.
      profileCache at: m put: d]
  ]
  "SEND_ARITH de m à pc dont le profil n'a vu que le chemin rapide : entiers attendus (INT_ARITH ; un
   site jamais atteint en fait partie, son repli désoptimise s'il l'est un jour)"
  isQuietArith: m at: pc [ ^((self profileTableOf: m) at: #quiet) includes: pc ]
  "aMethod peut-elle être optimisée ?"
  acceptsMethod: m [ ^(self methodRefusalOf: m) isNil ]
  "raison du refus d'une méthode (nil : acceptée)"
  methodRefusalOf: m [
    m primitive = 0 ifFalse: [^#methodPrimitive].
    m selector isNil ifTrue: [^#methodNoSelector].
    m isVatCode ifTrue: [^#methodVatCode].
    m bytecodes size > MaxMethodBytes ifTrue: [^#methodTooBig].
    (self class isOwnClass: m methodClass) ifTrue: [^#methodOptimizer].
    (Deoptimizer mapOf: m) isNil ifFalse: [^#methodIsVersion].
    m optimizedVersion isNil ifFalse: [^#methodAlreadyLinked].
    (m sendsSelector: #primContext) ifTrue: [^#methodContext].
    ^nil
  ]
  "un site dont l'inlining échoue (bloc qui s'échappe, portées trop profondes…) est retiré, et
   l'émission recommence sans lui"
  build: aMethod [
    method := aMethod.
    (self methodRefusalOf: aMethod) ifNotNil: [:why |
      self class noteReason: why.
      refusal := 'méthode non acceptée (primitive, trop grande, déjà optimisée…)'. ^nil].
    profileSites := self chooseSites.
    profileSites isEmpty ifTrue: [refusal := 'aucun site à inliner (profil absent ou mégamorphe)'].
    customClasses := profileSites isEmpty ifTrue: [#()] ifFalse: [self chooseCustomClasses].
    [profileSites isEmpty] whileFalse: [ | r |
      r := [self emit] on: OptimizerBail do: [:e | e].
      "trop de code pour un corps par classe : la version sans eux"
      (customClasses notEmpty and: [r isNil or: [(r isKindOf: OptimizerBail) and: [#(#codeTooBig #tooManyTemps) includes: r reason]]]) ifTrue: [
        self class noteReason: #customTooBig.
        customClasses := #().
        r := [self emit] on: OptimizerBail do: [:e | e]].
      (r isKindOf: OptimizerBail) ifFalse: [
        r isNil
          ifTrue: [self class noteReason: #nothingEmitted. refusal := 'rien d''inliné, ou version trop grande']
          ifFalse: [
            self noteGuards.
            profileSites size timesRepeat: [self class noteReason: #inlined].
            entryGuards size timesRepeat: [self class noteReason: #entryGuard].
            customClasses size timesRepeat: [self class noteReason: #customBody]].
        ^r].
      self class noteReason: r reason.
      (r site notNil and: [profileSites includesKey: r site]) ifFalse: [refusal := 'abandon hors d''un site inliné'. ^nil].
      (r isEscape and: [(self noVirtual includes: r site) not])
        ifTrue: [self noVirtual add: r site]
        ifFalse: [profileSites removeKey: r site].
      profileSites isEmpty ifTrue: [refusal := 'chaque site inliné a été abandonné']].
    ^nil
  ]
  noteGuards [
    | r |
    r := OrderedCollection new.
    profileSites keysAndValuesDo: [:pc :info | | i |
      i := reader instructionAt: pc.
      r add: (Array with: pc with: (method literals at: (i at: 3) + 1) with: ((info at: 1) collect: [:c | c at: 1]) asArray)].
    guards := (r asArray asSortedCollection: [:a :b | (a at: 1) <= (b at: 1)]) asArray
  ]
  bail [ ^self bail: #other ]
  "abandon du site en cours, avec sa raison (comptée : Optimizer reasons)"
  bail: aReason [ ^OptimizerBail new site: currentSite; reason: aReason; signal ]
  "sites de la racine où un objet s'est échappé : plus de remplacement par des cases"
  noVirtual [ ^noVirtual ifNil: [noVirtual := Set new] ]
  "sites inlinés : pc de l'envoi -> #(#(#(classe appelée) …) pcs des blocs littéraux passés en
   arguments, à inliner avec l'appelée)"
  chooseSites [
    | prof profile r hinted |
    r := Dictionary new.
    prof := self profileOf: method.
    hinted := self typedSites: prof.
    (prof isNil and: [hinted isEmpty]) ifTrue: [
      self class noteReason: #noProfile.
      "traduction sans profil (gardée dans l'image) : retraduite avec un profil, puis de nouveau dans la
       file à son seuil (sauf démarrage à chaud : ses profils sont ceux gardés)"
      "(pas une méthode que l'étage 2 a refusée : elle passe par l'IR, plainLowered:)"
      (savedProfiles isNil and: [(self class isPlainCandidate: method) not]) ifTrue: [[self class control: {method}] on: StructureError do: [:e | nil]].
      ^r].
    profile := prof isNil ifTrue: [#()] ifFalse: [prof].
    "refus pour pas cher : aucun site vers une ou deux classes, rien à inliner (le cas de la plupart
     des méthodes de la file)"
    (hinted isEmpty and: [(profile anySatisfy: [:site | (site at: 3) not and: [(site at: 2) size between: 1 and: MaxSiteClasses]]) not]) ifTrue: [
      profile isEmpty ifTrue: [self class noteReason: #noSends].
      profile do: [:site | self class noteReason: ((site at: 3)
        ifTrue: [#megamorphic]
        ifFalse: [(site at: 2) isEmpty ifTrue: [#coldSite] ifFalse: [#tooManyClasses]])].
      ^r].
    reader := self readerFor: method.
    profile , hinted do: [:site | | pc classes i |
      pc := (site at: 1) - 3.
      classes := site at: 2.
      i := reader instructionAt: pc.
      (site at: 3) ifTrue: [self class noteReason: #megamorphic].
      ((site at: 3) not and: [classes size > MaxSiteClasses]) ifTrue: [self class noteReason: #tooManyClasses].
      ((site at: 3) not and: [classes isEmpty]) ifTrue: [self class noteReason: #coldSite].
      ((site at: 3) not and: [(classes size between: 1 and: MaxSiteClasses) and: [i notNil and: [(reader depthAt: pc) notNil
          and: [(i at: 2) = Send or: [(i at: 2) = SendSpecial]]]]]) ifTrue: [ | sel callees blocks |
        sel := method literals at: (i at: 3) + 1.
        blocks := self blockArgumentsAt: pc count: (i at: 4).
        callees := OrderedCollection new.
        classes do: [:c | | m why |
          m := self calleeFor: c selector: sel.
          why := m isNil ifTrue: [#noMethod] ifFalse: [self calleeRefusalOf: m nargs: (i at: 4) blocks: blocks notEmpty].
          why isNil
            ifTrue: [callees add: (Array with: c with: m)]
            ifFalse: [self class noteReason: why]].
        callees isEmpty ifFalse: [r at: pc put: (Array with: callees asArray with: blocks)]]].
    ^r
  ]
  "sites que le profil n'a pas vus (absents ou sans classe), d'après les types (TypeHints), à la forme d'un site du profil
   (pc + 3, classes, false) ; vide sans TypeHints"
  typedSites: profile [
    | seen r d |
    TypeHints isNil ifTrue: [^#()].
    d := [TypeHints sitesOf: method] on: Error do: [:e | nil].
    (d isNil or: [d isEmpty]) ifTrue: [^#()].
    seen := Set new.
    profile isNil ifFalse: [profile do: [:site |
      "un site jamais exécuté a un profil vide"
      ((site at: 3) or: [(site at: 2) notEmpty]) ifTrue: [seen add: (site at: 1) - 3]]].
    r := OrderedCollection new.
    d keysAndValuesDo: [:pc :classes |
      ((seen includes: pc) not and: [(classes size between: 1 and: MaxSiteClasses) and: [(self quickSite: pc classes: classes) not]])
        ifTrue: [r add: {pc + 3. classes. false}]].
    r isEmpty ifFalse: [self class stats at: #typedSites put: (self class stats at: #typedSites) + r size].
    ^r asArray
  ]
  "classe exacte du receveur à pc d'après les faits de type à jour (TypeSpeculation>>exactClassAt:in:),
   ou nil"
  factClassAt: pc [
    TypeHints isNil ifTrue: [^nil].
    ^[TypeHints exactClassAt: pc in: method] on: Error do: [:e | nil]
  ]
  "site dont chaque appelée est un retour rapide ou un accesseur (une valeur poussée puis rendue) :
   l'inliner derrière ses gardes coûte plus que l'envoi (épique #214, étape 8 : 380 851 → 441 944
   instructions pour un retour rapide) ; un site typé de ce genre n'est pas proposé"
  quickSite: pc classes: classes [
    | i sel |
    i := (self readerFor: method) instructionAt: pc.
    (i isNil or: [((i at: 2) = Send or: [(i at: 2) = SendSpecial]) not]) ifTrue: [^false].
    sel := method literals at: (i at: 3) + 1.
    ^classes allSatisfy: [:c | | m |
      m := self calleeFor: c selector: sel.
      m notNil and: [(m isKindOf: CompiledMethod) and: [m primitive < 0 or: [m primitive = 0 and: [self isPushReturn: m]]]]]
  ]
  "une valeur poussée (self, variable, littéral, nil, booléen) puis rendue (retour rapide marqué par
   une primitive négative, ou écrit sans)"
  isPushReturn: m [
    | ins |
    ins := (self readerFor: m) instructions.
    ^ins size >= 2 and: [((ins at: 1) at: 2) <= 8 and: [((ins at: 2) at: 2) between: 17 and: 19]]
  ]
  "classe exacte du receveur de l'envoi à pc, prouvée (OptProof), ou nil"
  provenClassAt: pc [
    proof isNil ifTrue: [proof := OptProof sitesOf: method].
    ^proof at: pc ifAbsent: [nil]
  ]
  "pcs des PUSH_BLOCK qui poussent les derniers arguments de l'envoi à pc, juste avant lui (blocs
   littéraux acceptés) ; vide sinon"
  blockArgumentsAt: pc count: nargs [
    | r k at |
    r := OrderedCollection new.
    k := (reader indexAt: pc) - 1.
    [k >= 1 and: [r size < nargs and: [((reader instructions at: k) at: 2) = PushBlock]]] whileTrue: [
      r addFirst: ((reader instructions at: k) at: 1).
      k := k - 1].
    r do: [:p | | b |
      b := method literals at: ((reader instructionAt: p) at: 3) + 1.
      (b bytecodes size <= MaxBlockBytes and: [self acceptsCode: b blocks: true]) ifFalse: [^#()]].
    "aucun saut ne doit arriver entre les blocs et l'envoi"
    at := r isEmpty ifTrue: [#()] ifFalse: [(r asArray copyFrom: 2 to: r size) , (Array with: pc)].
    (at anySatisfy: [:p | reader isTarget: p]) ifTrue: [^#()].
    ^r asArray
  ]
  "Class>>new and Class>>new: are the allocation primitives (#662): where basicNew (basicNew:) also reaches
   Class, a send of new (new:) is inlined as Class>>inlinedNew (inlinedNewSized:), what it did before
   (^self basicNew, ^self basicNew: size), so that its allocation can still become slots or be seen by
   the profile; the version depends on new (new:)"
  calleeFor: aClass selector: sel [
    | owner m |
    owner := aClass whichClassIncludesSelector: sel.
    owner isNil ifTrue: [^nil].
    m := owner >> sel.
    (sel == #new and: [m == (Class >> #new) and: [(aClass whichClassIncludesSelector: #basicNew) == Class]]) ifTrue: [
      deps isNil ifFalse: [self addDep: #new].
      ^Class >> #inlinedNew].
    (sel == #new: and: [m == (Class >> #new:) and: [(aClass whichClassIncludesSelector: #basicNew:) == Class]]) ifTrue: [
      deps isNil ifFalse: [self addDep: #new:].
      ^Class >> #inlinedNewSized:].
    ^m
  ]
  "méthode courte et simple : sans primitive (sauf retour rapide), sans super, sans thisContext ; avec
   des blocs littéraux seulement quand elle reçoit des blocs inlinés (itérateurs) ; pas de code de vat
   ni l'originale elle-même"
  acceptsCallee: m nargs: n blocks: withBlocks [ ^(self calleeRefusalOf: m nargs: n blocks: withBlocks) isNil ]
  "raison du refus d'une appelée (nil : acceptée) ; comptée par chooseSites (Optimizer reasons)"
  calleeRefusalOf: m nargs: n blocks: withBlocks [
    m == method ifTrue: [^#recursive].
    (m isKindOf: CompiledMethod) ifFalse: [^#notMethod].
    m primitive > 0 ifTrue: [^#calleePrimitive].
    m isVatCode ifTrue: [^#calleeVatCode].
    m numArgs = n ifFalse: [^#arity].
    (m bytecodes size > (withBlocks ifTrue: [MaxIteratorBytes] ifFalse: [MaxCalleeBytes])
      and: [withBlocks or: [m bytecodes size > MaxValueCalleeBytes or: [(self valueSpecOf: m) isNil]]]) ifTrue: [
        ^withBlocks ifTrue: [#iteratorTooBig] ifFalse: [#calleeTooBig]].
    ^self codeRefusalOf: m blocks: withBlocks
  ]
  "code recopiable dans une méthode optimisée (méthode ou bloc, et ses blocs)"
  acceptsCode: m blocks: withBlocks [ ^(self codeRefusalOf: m blocks: withBlocks) isNil ]
  codeRefusalOf: m blocks: withBlocks [
    | r |
    (m sendsSelector: #primContext) ifTrue: [^#calleeContext].
    r := self readerFor: m.
    r instructions do: [:i | | op |
      op := i at: 2.
      (r depthAt: (i at: 1)) isNil ifFalse: [
        op = SuperSend ifTrue: [^#calleeSuper].
        (op >= TestClass or: [op = 24 or: [op = 25]]) ifTrue: [^#calleeSpecialBytecode].
        op = PushBlock ifTrue: [ | b |
          withBlocks ifFalse: [^#calleeHasBlocks].
          b := m literals at: (i at: 3) + 1.
          b bytecodes size <= MaxBlockBytes ifFalse: [^#blockTooBig].
          (self codeRefusalOf: b blocks: true) ifNotNil: [:why | ^why]]]].
    ^nil
  ]

  "--- émission : dans un ByteArray de la taille maximale (n octets écrits ; au-delà, abandon)"
  byte: b [ n < code size ifTrue: [code at: (n := n + 1) put: b] ifFalse: [n := n + 1] ]
  emitOp: op [ self byte: op ]
  emitOp: op x: x [ self byte: op; byte: x ]
  emitOp: op x: x y: y [ self byte: op; byte: x; byte: y ]
  "saut vers un pc d'origine de la portée s, ou vers une étiquette (newLabel, place:)"
  emitJump: op to: aTarget scope: s [
    self byte: op; byte: 0; byte: 0.
    fixups add: (Array with: n - 2 with: aTarget with: s)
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
  newTemps: k [
    | t |
    t := nextSlot.
    nextSlot := nextSlot + k.
    nextSlot > 255 ifTrue: [self bail: #tooManyTemps].
    ^t
  ]
  addDep: aSelector [ (deps includes: aSelector) ifFalse: [deps add: aSelector] ]
  isJump: op [ ^op = Jump or: [op = JumpFalse or: [op = JumpTrue]] ]
  isSend: op [ ^op = Send or: [op = SuperSend or: [op = SendArith or: [op = SendSpecial or: [op = IntArith]]]] ]
  endsFlow: op [ ^op = Jump or: [op = ReturnTop or: [op = ReturnSelf or: [op = BlockReturn or: [op = ReturnHome]]]] ]
  isClosure: aMark [ ^aMark class == OptClosure ]
  isObject: aMark [ ^aMark class == OptObject ]
  "presque toutes les marques sont nil : les boucles le testent avant d'appeler"
  isMark: aMark [ ^aMark class == OptClosure or: [aMark class == OptObject] ]
  "un objet remplacé par des cases s'échappe : l'émission recommence sans remplacement pour son site ;
   une fermeture : le site est retiré"
  escape: aMark [
    (self isObject: aMark) ifTrue: [^OptimizerBail new site: aMark site; escape: true; signal].
    ^self bail: #closureEscapes
  ]

  emit [
    | cm |
    code := ByteArray new: MaxCodeBytes.
    n := 0.
    lits := (method literals ifNil: [#()]) asOrderedCollection.
    fixups := OrderedCollection new.
    map := DeoptMap new.
    deps := OrderedCollection new.
    validity := method -> true.
    nextSlot := method numArgs + method numTemps.
    inlined := 0.
    inlinedBytes := 0.
    nObjects := 0.
    emitted := Dictionary new.
    scratch := nil.
    currentSite := nil.
    maxDepth := method stackSize + 1.
    marks := Array new: 1100.
    "tableaux indexés par pc + 1 : sites retenus, blocs littéraux passés à un site"
    placeholders := Array new: method bytecodes size.
    siteFlags := Array new: method bytecodes size.
    profileSites keysAndValuesDo: [:pc :info | siteFlags at: pc + 1 put: true. (info at: 2) do: [:p | placeholders at: p + 1 put: true]].
    origins := Array new: 384.
    nOrigins := 0.
    scopes := OrderedCollection new.
    root := OptScope root: method reader: reader.
    self noteScope: root.
    root ints: (self intSlotsFor: method).
    known := IdentityDictionary new.
    knownSelf := nil.
    entryGuards := self chooseEntryGuards.
    self emitEntryGuards.
    self emitCustomBodies.
    inlined = 0 ifTrue: [^nil].
    "la carte en dernier littéral (lue par le runtime)"
    map setOrigins: (origins copyFrom: 1 to: nOrigins) scopes: scopes asArray.
    self literal: validity.
    lits add: map.
    (n > MaxCodeBytes or: [lits size > 255 or: [nextSlot > 255 or: [maxDepth > 900]]]) ifTrue: [^nil].
    fixups do: [:f | | t |
      t := f at: 2.
      self patch: (f at: 1) to: (t isInteger ifTrue: [(f at: 3) labelAt: t] ifFalse: [t at: 1])].
    cm := CompiledMethod basicNew.
    cm instVarAt: 1 put: method numArgs.
    cm instVarAt: 2 put: nextSlot - method numArgs.
    cm instVarAt: 3 put: maxDepth.
    cm instVarAt: 4 put: lits asArray.
    cm instVarAt: 5 put: (code copyFrom: 1 to: n).
    cm instVarAt: 6 put: method selector.
    cm instVarAt: 7 put: method methodClass.
    cm instVarAt: 8 put: 0.
    ^cm
  ]
  "les instructions atteintes de la portée s, dans l'ordre ; profondeur physique = base de la portée +
   profondeur dans sa méthode (un bloc inliné garde une case de pile, à nil, à sa place)"
  emitScope: s [
    | falls live |
    falls := true.
    live := true.
    s reader instructions do: [:i | | pc d |
      pc := i at: 1.
      d := s reader depthAt: pc.
      "portée pliée (étape 5) : après un saut plié ou un retour, rien jusqu'à une cible d'un saut émis"
      (d notNil and: [s isFolding and: [live not and: [(s isLiveTarget: pc) not]]]) ifTrue: [d := nil. falls := false].
      d isNil ifFalse: [
        s labelAt: pc put: n.
        self noteOrigin: s pc: pc.
        d := s stackBase + d.
        self mergeAt: pc in: s depth: d falls: falls.
        maxDepth := maxDepth max: d + 3.
        self emit: i in: s depth: d.
        falls := (self endsFlow: (i at: 2)) not.
        live := falls and: [s takeCut not]]]
  ]
  "triplet (pc optimisé, portée, pc d'origine) de la table du profileur ; un tableau qui double au
   besoin plutôt que trois add: par instruction"
  noteOrigin: s pc: pc [
    nOrigins + 3 > origins size ifTrue: [origins := (Array new: origins size * 2) primReplaceFrom: 1 to: nOrigins with: origins startingAt: 1; yourself].
    origins at: nOrigins + 1 put: n; at: nOrigins + 2 put: s id; at: nOrigins + 3 put: pc.
    nOrigins := nOrigins + 3
  ]
  "marques de la pile (marks, par position + 1) : nil, une OptClosure (bloc inliné, case à nil) ou
   classe -> case (self d'une appelée, de classe exacte). À un point de jonction, la marque du sommet
   doit être la même par tous les chemins ; un bloc qui n'y est pas partout s'échappe"
  mergeAt: pc in: s depth: d falls: falls [
    | ins m |
    ins := (s merges at: pc + 1) ifNil: [^self].
    d <= s stackBase ifTrue: [^self].
    falls ifTrue: [ins add: (marks at: d)].
    m := ins first.
    (ins allSatisfy: [:x | x = m]) ifFalse: [
      ins do: [:x | (self isMark: x) ifTrue: [self escape: x]].
      m := nil].
    marks at: d put: m
  ]
  recordJumpIn: s target: t depth: d [
    d > s stackBase ifTrue: [ | ins |
      ins := s merges at: t + 1.
      ins isNil ifTrue: [s merges at: t + 1 put: (ins := OrderedCollection new)].
      ins add: (marks at: d)]
  ]
  checkEscape: op y: y depth: d [
    op = Pop ifTrue: [^self].
    d - (self consumes: op y: y) + 1 to: d do: [:k | | mk | mk := marks at: k. (mk ~~ nil and: [self isMark: mk]) ifTrue: [self escape: mk]]
  ]
  "les mêmes, d'après une instruction du lecteur (lues et delta déjà calculés)"
  "avant les instructions ordinaires (méthode à part : emit:in:depth: reste assez petite pour la
   traduction) : DUP d'une marque la duplique (cascade, true : instruction faite) ; un retour d'une portée
   inlinée laisse la marque à returnTo:depth: ; sinon une marque consommée s'échappe"
  passMarkOf: i in: s depth: d [
    | op |
    op := i at: 2.
    (op = Dup and: [ | mk | mk := marks at: d. mk ~~ nil and: [self isMark: mk]]) ifTrue: [
      self emitOp: Dup.
      marks at: d + 1 put: (marks at: d).
      ^true].
    ((op = ReturnTop or: [op = BlockReturn or: [op = ReturnHome]]) and: [s isRoot not]) ifFalse: [
      self checkEscapeOf: i depth: d].
    ^false
  ]
  checkEscapeOf: i depth: d [
    (i at: 2) = Pop ifTrue: [^self].
    d - (i at: 6) + 1 to: d do: [:k | | mk | mk := marks at: k. (mk ~~ nil and: [self isMark: mk]) ifTrue: [self escape: mk]]
  ]
  updateMarksOf: i depth: d [ d - (i at: 6) + 1 to: d + (i at: 5) do: [:k | marks at: k put: nil] ]
  updateMarks: op y: y depth: d [
    d - (self consumes: op y: y) + 1 to: d + (self delta: op y: y) do: [:k | marks at: k put: nil]
  ]
  emit: i in: s depth: d [
    | pc op x y |
    pc := i at: 1. op := i at: 2. x := i at: 3. y := i at: 4.
    s isFolding ifTrue: [
      (self emitFolded: i in: s depth: d) ifTrue: [^self].
      (self killsKnown: op y: y) ifTrue: [s knownIvars: Dictionary new]].
    s isRoot ifTrue: [
      (siteFlags at: pc + 1) == true ifTrue: [^self emitSite: i depth: d].
      (op = PushBlock and: [(placeholders at: pc + 1) == true]) ifTrue: [
        ^self pushMark: (OptClosure method: (method literals at: x + 1) scope: s) depth: d]].
    ((op = Send or: [op = SendSpecial]) and: [self emitStatic: i in: s depth: d]) ifTrue: [^self].
    (self passMarkOf: i in: s depth: d) ifTrue: [^self].
    (self isJump: op) ifTrue: [^self emitJumpInstruction: i in: s depth: d].
    "(entiers attendus par les marques : + - et comparaisons ; par le profil, aussi *)"
    (op = SendArith and: [(y <= 7 and: [(marks at: d - 1) == #int and: [(marks at: d) == #int]])
        or: [y <= 8 and: [self isQuietArith: s method at: pc]]]) ifTrue: [
      ^self emitIntArith: i in: s depth: d].
    s isRoot
      ifTrue: [
        self emitOp: op.
        ((Kinds at: op + 1) between: 1 and: 2) ifTrue: [self byte: x].
        (Kinds at: op + 1) = 2 ifTrue: [self byte: y]]
      ifFalse: [(self emitTranslated: i in: s depth: d) ifTrue: [^self]].
    self updateMarksOf: i depth: d.
    self noteInt: i in: s depth: d.
    s isRoot ifTrue: [self noteKnown: op x: x depth: d].
    op = PushLit ifTrue: [self noteLiteral: i in: s depth: d].
    (self isSend: op) ifTrue: [self notePointIn: s pc: pc + 3 depth: d + (i at: 5)]
  ]
  "valeur de classe connue poussée à la racine : self ou un argument gardés à l'entrée (étape 4)"
  noteKnown: op x: x depth: d [
    (op = PushTemp and: [known includesKey: x]) ifTrue: [^marks at: d + 1 put: (known at: x) -> x].
    (op = PushSelf and: [knownSelf notNil]) ifTrue: [marks at: d + 1 put: knownSelf -> nil]
  ]
  "case physique de classe connue : sa marque (classe -> case), sinon nil"
  knownMarkOf: slot [ ^(slot isInteger and: [known includesKey: slot]) ifTrue: [(known at: slot) -> slot] ifFalse: [nil] ]
  "une case d'argument d'un site reçoit une valeur de classe connue : la case l'est aussi (elle n'est
   écrite qu'au site, toujours par une valeur de même marque)"
  noteKnownSlot: t mark: mk [
    t isInteger ifFalse: [^self].
    mk class == Association ifTrue: [^known at: t put: mk key].
    mk class == OptConst ifTrue: [known at: t put: mk value class]
  ]
  "littéral poussé (ni entier attendu, ni méthode, ni variable globale) : une constante ; la case
   d'argument qui le reçoit à un site est de sa classe (étape 5)"
  noteLiteral: i in: s depth: d [
    | lit |
    lit := (s isRoot ifTrue: [method] ifFalse: [s method]) literals at: (i at: 3) + 1.
    (lit isNil or: [lit class == SmallInteger or: [(lit isKindOf: CompiledMethod) or: [lit isKindOf: Association]]]) ifTrue: [^self].
    marks at: d + 1 put: (OptConst value: lit start: nil pc: (i at: 1))
  ]

  "gardes d'entrée (étape 4, #418) : self ou un argument jamais réaffectés, receveurs de sites de la
   racine qui n'ont vu qu'une classe, et la même, sur au moins deux sites ou un site dans une boucle.
   Une garde en tête de la version au lieu d'une par site et par tour : si elle échoue, la version est
   déliée et l'activation reprend l'originale au début (piège #deoptimizeUncommon au pc 0). Leurs
   valeurs portent la marque classe -> case : leurs sites, à la racine et dans les appelées inlinées
   où elles passent en argument, sont inlinés sans garde. Une écriture de variable d'instance par
   STORE_IVAR_OF reste vérifiée à l'exécution, comme toute lecture par PUSH_IVAR_OF"
  chooseEntryGuards [
    | cands r loops |
    cands := Dictionary new.
    loops := self backJumps.
    profileSites keysAndValuesDo: [:pc :info | | src cls e |
      "un site prouvé (OptProof) n'a déjà pas de garde"
      src := (self provenClassAt: pc) isNil ifTrue: [self receiverSourceAt: pc].
      src isNil ifFalse: [
        cls := self profiledClassesOf: method at: pc.
        e := cands at: src ifAbsent: [cands at: src put: (Array with: Set new with: 0 with: false)].
        cls isNil ifTrue: [e at: 1 put: nil] ifFalse: [(e at: 1) isNil ifFalse: [(e at: 1) addAll: cls]].
        e at: 2 put: (e at: 2) + 1.
        (loops anySatisfy: [:l | (l at: 1) <= pc and: [(l at: 2) > pc]]) ifTrue: [e at: 3 put: true]]].
    r := OrderedCollection new.
    cands keysAndValuesDo: [:src :e |
      ((e at: 1) notNil and: [(e at: 1) size = 1 and: [(e at: 2) >= 2 or: [e at: 3]]]) ifTrue: [
        r add: (Array with: src with: (e at: 1) anyOne)]].
    ^(r asSortedCollection: [:a :b | (a at: 1) <= (b at: 1)]) asArray
  ]
  "receveur de l'envoi à pc poussé juste avant par PUSH_SELF (-1) ou PUSH_TEMP d'un argument (son
   numéro), sans saut qui arrive entre les deux ; nil sinon"
  receiverSourceAt: pc [
    | ins k r |
    ins := reader instructions.
    k := reader indexAt: pc.
    r := (reader depthAt: pc) - ((reader instructionAt: pc) at: 4).
    [k > 1] whileTrue: [ | i dk low |
      (reader isTarget: ((ins at: k) at: 1)) ifTrue: [^nil].
      k := k - 1.
      i := ins at: k.
      dk := reader depthAt: (i at: 1).
      dk isNil ifTrue: [^nil].
      low := dk - (i at: 6) + 1.
      low <= r ifTrue: [
        ((i at: 6) = 0 and: [dk + 1 = r]) ifFalse: [^nil].
        (i at: 2) = PushSelf ifTrue: [^-1].
        ((i at: 2) = PushTemp and: [(i at: 3) < method numArgs]) ifTrue: [^i at: 3].
        ^nil]].
    ^nil
  ]
  "corps par classe de self (étape 3, #417) : une méthode dont les envois à self ont vu de deux à
   MaxCustomBodies classes (méthode héritée : do:, inject:into:, includes: de Collection) a, dans la
   même version, un corps par classe, où self est de cette classe (marque classe -> case : ses envois
   inlinés sans garde), et le corps ordinaire pour toute autre classe ou un envoi à super. Une garde
   par classe en tête choisit le corps. Rien dans le runtime : une seule version liée à la méthode"
  chooseCustomClasses [
    | r loops inLoop |
    r := Set new.
    inLoop := false.
    loops := self backJumps.
    profileSites keysAndValuesDo: [:pc :info |
      ((self provenClassAt: pc) isNil and: [(self receiverSourceAt: pc) = -1]) ifTrue: [
        (self profiledClassesOf: method at: pc) ifNotNil: [:cls | r addAll: cls].
        (loops anySatisfy: [:l | (l at: 1) <= pc and: [(l at: 2) > pc]]) ifTrue: [inLoop := true]]].
    "un envoi à self dans une boucle, au moins : sinon les gardes d'un site ne coûtent qu'une fois par
     activation, et le code doublé ne rapporte rien (inject:into:, includes: de Collection)"
    (inLoop and: [r size between: 2 and: MaxCustomBodies]) ifFalse: [^#()].
    ^(r asSortedCollection: [:a :b | a printString <= b printString]) asArray
  ]
  "sauts arrière de la méthode : {cible. pc du saut}"
  backJumps [
    | loops |
    loops := OrderedCollection new.
    reader instructions do: [:i | ((self isJump: (i at: 2)) and: [(i at: 3) <= (i at: 1)]) ifTrue: [loops add: (Array with: (i at: 3) with: (i at: 1))]].
    ^loops
  ]
  emitCustomBodies [
    | bodies |
    bodies := customClasses collect: [:k | self newLabel].
    customClasses with: bodies do: [:k :l |
      self emitOp: PushSelf.
      self emitOp: TestClass x: (self literal: k).
      self emitJump: JumpTrue to: l scope: root.
      self emitOp: Pop].
    self emitScope: root.
    customClasses with: bodies do: [:k :l |
      self place: l.
      self emitOp: Pop.
      root := OptScope root: method reader: reader.
      self noteScope: root.
      root ints: (self intSlotsFor: method).
      knownSelf := k.
      inlinedBytes := 0.
      self emitScope: root]
  ]
  emitEntryGuards [
    entryGuards do: [:g | | ok point |
      ok := self newLabel.
      (g at: 1) < 0 ifTrue: [self emitOp: PushSelf] ifFalse: [self emitOp: PushTemp x: (g at: 1)].
      self emitOp: TestClass x: (self literal: (g at: 2)).
      self emitJump: JumpTrue to: ok scope: root.
      self emitOp: Pop.
      self emitOp: PushContext.
      self emitOp: Send x: (self literal: #deoptimizeUncommon) y: 0.
      point := self pointIn: root pc: 0 depth: 0.
      map at: self here put: point.
      self emitOp: ReturnTop.
      self place: ok.
      self emitOp: Pop.
      (g at: 1) < 0 ifTrue: [knownSelf := g at: 2] ifFalse: [known at: (g at: 1) put: (g at: 2)]]
  ]
  "--- appelée spécialisée par valeur (étape 5, #419) : self y a une variable d'instance de valeur
   connue (garde sur la valeur au site). Sa lecture est poussée comme constante, == de deux
   constantes devient true ou false (les deux poussées reprises), un saut conditionnel sur une
   constante devient un saut ou rien, et le code mort qui suit n'est pas émis. La connaissance tombe
   au premier envoi ou à la première écriture (un envoi peut changer la variable) ; pas de boucle ni
   de bloc dans l'appelée (Optimizer>>valueSpecOf:). true : instruction faite"
  emitFolded: i in: s depth: d [
    | pc op x y a b start v taken |
    pc := i at: 1. op := i at: 2. x := i at: 3. y := i at: 4.
    (op = PushIvar and: [s selfIsObject not and: [s knownIvars includesKey: x]]) ifTrue: [
      start := n.
      self emitOp: PushLit x: (self literal: (s knownIvars at: x)).
      marks at: d + 1 put: (OptConst value: (s knownIvars at: x) start: start pc: pc).
      ^true].
    (op = PushLit and: [(s method literals at: x + 1) class == Symbol]) ifTrue: [
      start := n.
      self emitOp: PushLit x: (self literal: (s method literals at: x + 1)).
      marks at: d + 1 put: (OptConst value: (s method literals at: x + 1) start: start pc: pc).
      ^true].
    (op = SendArith and: [(ArithOps at: y + 1) == #== and: [d >= 2]]) ifTrue: [
      a := marks at: d - 1. b := marks at: d.
      ((a class == OptConst and: [b class == OptConst and: [a start notNil and: [b start notNil]]])
          and: [b start = (a start + 2) and: [n = (b start + 2)
          and: [(s reader isTarget: b pc) not and: [(s reader isTarget: pc) not]]]]) ifTrue: [
        n := a start.
        v := a value == b value.
        self emitOp: (v ifTrue: [PushTrue] ifFalse: [PushFalse]).
        marks at: d - 1 put: (OptConst value: v start: a start pc: a pc).
        marks at: d put: nil.
        ^true]].
    ((op = JumpFalse or: [op = JumpTrue]) and: [x > pc]) ifTrue: [
      a := marks at: d.
      (a class == OptConst and: [a start notNil and: [(a value == true or: [a value == false]) and: [n = (a start + 1)
          and: [(s reader isTarget: pc) not]]]]) ifTrue: [
        n := a start.
        marks at: d put: nil.
        taken := (op = JumpTrue) == (a value == true).
        taken ifTrue: [
          self recordJumpIn: s target: x depth: d - 1.
          self emitJump: Jump to: x scope: s.
          s noteLive: x.
          s cut].
        ^true]].
    ^false
  ]
  "instruction qui peut changer une variable d'instance (envoi, écriture ; == ne l'est pas)"
  killsKnown: op y: y [
    (op = Send or: [op = SuperSend or: [op = SendSpecial]]) ifTrue: [^true].
    (op = StoreIvar or: [op = StoreGlobal or: [op = StoreOuter]]) ifTrue: [^true].
    ^op = SendArith and: [(ArithOps at: y + 1) ~~ #==]
  ]
  "#(variable valeurs) d'une appelée spécialisable par valeur : une seule variable d'instance
   comparée par == à des symboles littéraux (au plus trois), ni boucle ni bloc ; nil sinon"
  valueSpecOf: m [
    valueCache isNil ifTrue: [valueCache := IdentityDictionary new].
    ^valueCache at: m ifAbsent: [valueCache at: m put: (self computeValueSpecOf: m)]
  ]
  computeValueSpecOf: m [
    | ins ivars syms |
    (m isKindOf: CompiledMethod) ifFalse: [^nil].
    ins := (self readerFor: m) instructions.
    ins do: [:i |
      ((self isJump: (i at: 2)) and: [(i at: 3) <= (i at: 1)]) ifTrue: [^nil].
      (i at: 2) = PushBlock ifTrue: [^nil]].
    ivars := Set new.
    syms := OrderedCollection new.
    1 to: ins size - 2 do: [:k | | a b c lit |
      a := ins at: k. b := ins at: k + 1. c := ins at: k + 2.
      ((a at: 2) = PushIvar and: [(b at: 2) = PushLit and: [(c at: 2) = SendArith and: [(ArithOps at: (c at: 4) + 1) == #==]]]) ifTrue: [
        lit := m literals at: (b at: 3) + 1.
        lit class == Symbol ifTrue: [
          ivars add: (a at: 3).
          (syms includes: lit) ifFalse: [syms add: lit]]]].
    (ivars size = 1 and: [syms size between: 1 and: 3]) ifFalse: [^nil].
    ^Array with: ivars anyOne with: syms asArray
  ]
  "garde sur la valeur, puis l'appelée spécialisée, pour chaque valeur testée par l'appelée ; aucune :
   l'envoi ordinaire. Le receveur (classe exacte) est dans la case base"
  emitValueCallee: c spec: spec base: base args: argSlots scope: s site: pc d0: d0 send: sendOp x: sx y: y done: done results: results [
    self noteEmitted: #valueGuard.
    (spec at: 2) do: [:sym | | nv |
      nv := self newLabel.
      self emitOp: PushIvarOf x: base y: (spec at: 1).
      self emitOp: PushLit x: (self literal: sym).
      self emitOp: SendArith x: (self literal: #==) y: 9.
      self emitJump: JumpFalse to: nv scope: s.
      self emitCallee: (c at: 2) class: (c at: 1) selfTemp: base args: argSlots parent: s site: pc base: d0
        known: (Dictionary new at: (spec at: 1) put: sym; yourself).
      results add: (marks at: d0 + 1).
      self emitJump: Jump to: done scope: s.
      self place: nv].
    self emitOp: PushTemp x: base.
    argSlots do: [:a | self emitOp: PushTemp x: a].
    self emitOp: sendOp x: sx y: y.
    marks at: d0 + 1 put: nil.
    self notePointIn: s pc: pc + 3 depth: d0 + 1.
    results add: nil.
    self emitJump: Jump to: done scope: s
  ]
  "appelée à spécialiser par valeur à ce site : trop grande pour l'inlining ordinaire, arguments dans
   des cases"
  valueSpecAt: c args: argSlots [
    ((c at: 2) bytecodes size > MaxCalleeBytes and: [argSlots allSatisfy: [:a | a isInteger]]) ifFalse: [^nil].
    ^self valueSpecOf: (c at: 2)
  ]

  "SEND_ARITH sur deux entiers attendus (étape 7) : INT_ARITH, même effet, sans point de reprise dans la
   traduction ; + et - d'entiers restent des entiers attendus (un débordement passe par le repli)"
  emitIntArith: i in: s depth: d [
    | x y |
    x := i at: 3. y := i at: 4.
    self emitOp: IntArith x: (s isRoot ifTrue: [x] ifFalse: [self literal: (s method literals at: x + 1)]) y: y.
    self updateMarks: SendArith y: y depth: d.
    y <= 1 ifTrue: [marks at: d - 1 put: #int].
    self notePointIn: s pc: (i at: 1) + 3 depth: d - 1
  ]
  "entiers attendus : littéral SmallInteger, temporaire entier de la portée, résultat de size"
  noteInt: i in: s depth: d [
    | op x |
    op := i at: 2. x := i at: 3.
    (op = PushLit and: [(s method literals at: x + 1) class == SmallInteger]) ifTrue: [^marks at: d + 1 put: #int].
    (op = PushTemp and: [s ints includes: x]) ifTrue: [^marks at: d + 1 put: #int].
    (op = PushOuter and: [((s outerAt: x) ints) includes: (i at: 4)]) ifTrue: [^marks at: d + 1 put: #int].
    (op = SendSpecial and: [(i at: 4) = 0 and: [(s method literals at: x + 1) == #size]]) ifTrue: [^marks at: d put: #int].
    "classe lue dans une globale (Interval de to:) : sa métaclasse sert de profil à l'envoi qui la reçoit,
     sous une garde (la globale peut changer)"
    (op = PushGlobal and: [ | v | v := (s method literals at: x + 1) value. v class isMeta]) ifTrue: [
      ^marks at: d + 1 put: (Array with: #global with: (s method literals at: x + 1) value class)]
  ]
  "cases (temporaires, pas les arguments) qui ne reçoivent que des entiers attendus : un littéral
   SmallInteger, un temporaire entier, + ou - de deux entiers, le résultat de size ; jamais écrites
   par un bloc. Point fixe, insensible au flot (à une cible de saut, la pile est inconnue). Une
   erreur ne coûte que le repli d'INT_ARITH"
  intSlotsOf: m reader: r [
    | cands changed st |
    cands := Set new.
    m numArgs to: m numArgs + m numTemps - 1 do: [:k | cands add: k].
    cands isEmpty ifTrue: [^cands].
    self removeOuterStoresOf: m level: 1 from: cands.
    st := Array new: m stackSize + 4.
    changed := true.
    [changed and: [cands notEmpty]] whileTrue: [
      changed := false.
      r instructions do: [:i | | pc op x y d |
        pc := i at: 1. op := i at: 2. x := i at: 3. y := i at: 4.
        d := r depthAt: pc.
        d isNil ifFalse: [ | a b |
          (r isTarget: pc) ifTrue: [1 to: d do: [:k | st at: k put: false]].
          a := d >= 2 and: [(st at: d - 1) == true].
          b := d >= 1 and: [(st at: d) == true].
          (op = StoreTemp and: [b not and: [cands includes: x]]) ifTrue: [cands remove: x. changed := true].
          d - (i at: 6) + 1 to: d + (i at: 5) do: [:k | st at: k put: false].
          (op = PushLit and: [(m literals at: x + 1) class == SmallInteger]) ifTrue: [st at: d + 1 put: true].
          (op = PushTemp and: [cands includes: x]) ifTrue: [st at: d + 1 put: true].
          ((op = SendArith or: [op = IntArith]) and: [y <= 1 and: [a and: [b]]]) ifTrue: [st at: d - 1 put: true].
          (op = SendSpecial and: [y = 0 and: [(m literals at: x + 1) == #size]]) ifTrue: [st at: d put: true]]]].
    ^cands
  ]
  removeOuterStoresOf: m level: n from: cands [
    (self readerFor: m) instructions do: [:i |
      ((i at: 2) = StoreOuter and: [(i at: 3) = n]) ifTrue: [cands remove: (i at: 4) ifAbsent: [nil]].
      (i at: 2) = PushBlock ifTrue: [self removeOuterStoresOf: (m literals at: (i at: 3) + 1) level: n + 1 from: cands]]
  ]
  emitJumpInstruction: i in: s depth: d [
    | pc op x |
    pc := i at: 1. op := i at: 2. x := i at: 3.
    x <= pc
      ifTrue: [self emitCheckIn: s pc: pc depth: d]
      ifFalse: [self recordJumpIn: s target: x depth: (op = Jump ifTrue: [d] ifFalse: [d - 1])].
    "un saut conditionnel a son point (sauf s'il suit un envoi : celui de l'envoi, au même pc) : la
     reprise d'une activation arrêtée dans mustBeBoolean, et l'état de l'IR (épique #437)"
    (op ~= Jump and: [(map pointAt: self here) isNil]) ifTrue: [self notePointIn: s pc: pc depth: d].
    s isFolding ifTrue: [s noteLive: x].
    self emitJump: op to: x scope: s.
    self updateMarks: op y: 0 depth: d
  ]
  "instruction d'une appelée ou d'un bloc inlinés ; true : marques et flot déjà traités"
  emitTranslated: i in: s depth: d [
    | op x y |
    op := i at: 2. x := i at: 3. y := i at: 4.
    op = PushSelf ifTrue: [
      s selfIsObject ifTrue: [^self pushMark: s selfTemp depth: d].
      s selfTemp isNil ifTrue: [self emitOp: PushSelf] ifFalse: [self emitOp: PushTemp x: s selfTemp].
      marks at: d + 1 put: (s selfClass isNil
        ifTrue: [(s selfTemp isNil and: [knownSelf notNil]) ifTrue: [knownSelf -> nil] ifFalse: [nil]]
        ifFalse: [s selfClass -> s selfTemp]).
      ^true].
    op = PushTemp ifTrue: [
      self pushSlot: (s slots at: x + 1) depth: d.
      (self knownMarkOf: (s slots at: x + 1)) ifNotNil: [:mk | marks at: d + 1 put: mk].
      (s ints includes: x) ifTrue: [marks at: d + 1 put: #int].
      ^true].
    op = StoreTemp ifTrue: [self storeSlot: (s slots at: x + 1). ^false].
    op = PushOuter ifTrue: [
      self pushSlot: ((s outerAt: x) slots at: y + 1) depth: d.
      (self knownMarkOf: ((s outerAt: x) slots at: y + 1)) ifNotNil: [:mk | marks at: d + 1 put: mk].
      ((s outerAt: x) ints includes: y) ifTrue: [marks at: d + 1 put: #int].
      ^true].
    op = StoreOuter ifTrue: [self storeSlot: ((s outerAt: x) slots at: y + 1). ^false].
    op = PushIvar ifTrue: [
      s selfIsObject ifTrue: [^self pushSlot: (s selfTemp slots at: x + 1) depth: d].
      s selfTemp isNil ifTrue: [self emitOp: PushIvar x: x] ifFalse: [self emitOp: PushIvarOf x: s selfTemp y: x].
      ^false].
    op = StoreIvar ifTrue: [
      s selfIsObject ifTrue: [self emitOp: StoreTemp x: (s selfTemp slots at: x + 1). ^false].
      s selfTemp isNil ifTrue: [self emitOp: StoreIvar x: x] ifFalse: [self emitOp: StoreIvarOf x: s selfTemp y: x].
      ^false].
    (op = PushLit or: [op = PushGlobal or: [op = StoreGlobal]]) ifTrue: [
      self emitOp: op x: (self literal: (s method literals at: x + 1)).
      ^false].
    op = PushBlock ifTrue: [^self pushMark: (OptClosure method: (s method literals at: x + 1) scope: s) depth: d].
    (op = Send or: [op = SendSpecial or: [op = SendArith]]) ifTrue: [
      self emitOp: op x: (self literal: (s method literals at: x + 1)) y: y.
      ^false].
    op = ReturnTop ifTrue: [
      s kind == #callee ifFalse: [self bail: #scopeKind].
      self returnTo: s depth: d.
      ^true].
    op = ReturnSelf ifTrue: [
      s kind == #callee ifFalse: [self bail: #scopeKind].
      s selfIsObject
        ifTrue: [self pushMark: s selfTemp depth: d]
        ifFalse: [self emitOp: PushTemp x: s selfTemp. marks at: d + 1 put: nil].
      self returnTo: s depth: d + 1.
      ^true].
    op = BlockReturn ifTrue: [
      s kind == #block ifFalse: [self bail: #scopeKind].
      self returnTo: s depth: d.
      ^true].
    op = ReturnHome ifTrue: [ | h |
      s kind == #block ifFalse: [self bail: #scopeKind].
      h := s home.
      h isRoot
        ifTrue: [(self isMark: (marks at: d)) ifTrue: [self escape: (marks at: d)]. self emitOp: ReturnTop]
        ifFalse: [self returnTo: h depth: d].
      ^true].
    (op = Pop or: [op = Dup or: [op = PushNil or: [op = PushTrue or: [op = PushFalse]]]]) ifTrue: [
      self emitOp: op.
      ^false].
    ^self bail: #unsupportedBytecode
  ]
  pushSlot: v depth: d [
    v isInteger ifFalse: [^self pushMark: v depth: d].
    self emitOp: PushTemp x: v.
    marks at: d + 1 put: nil.
    ^true
  ]
  storeSlot: v [
    v isInteger ifFalse: [self bail: #unsupportedBytecode].
    self emitOp: StoreTemp x: v
  ]
  "un bloc inliné garde sa case de pile, à nil"
  pushMark: aClosure depth: d [
    self emitOp: PushNil.
    marks at: d + 1 put: aClosure.
    ^true
  ]
  "fin d'une portée inlinée : la valeur au sommet descend à la place du receveur (d : profondeur avec
   elle)"
  returnTo: s depth: d [
    | extra mk |
    mk := marks at: d.
    (self isClosure: mk) ifTrue: [self bail: #closureReturn].
    extra := d - (s stackBase + 1).
    s noteReturn: mk.
    "objet remplacé par des cases : sa marque descend à la place du receveur"
    (self isObject: mk) ifTrue: [
      extra > 0 ifTrue: [
        extra + 1 timesRepeat: [self emitOp: Pop].
        self emitOp: PushNil.
        marks at: s stackBase + 1 put: mk].
      ^self emitJump: Jump to: s endLabel scope: s].
    extra > 0 ifTrue: [
      scratch isNil ifTrue: [scratch := self newTemps: 1].
      self emitOp: StoreTemp x: scratch.
      extra + 1 timesRepeat: [self emitOp: Pop].
      self emitOp: PushTemp x: scratch].
    self emitJump: Jump to: s endLabel scope: s
  ]
  "contrôle d'invalidation avant un saut arrière : la version défaite reprend les méthodes d'origine
   au saut"
  emitCheckIn: s pc: pc depth: d [
    | ok |
    ok := self newLabel.
    self emitOp: PushGlobal x: (self literal: validity).
    self emitJump: JumpTrue to: ok scope: s.
    self emitOp: PushContext.
    self emitOp: Send x: (self literal: #deoptimize) y: 0.
    map at: self here put: (self pointIn: s pc: pc depth: d).
    self emitOp: ReturnTop.
    self place: ok
  ]
  "point de reprise après l'envoi qui vient d'être émis (d : profondeur physique avec la valeur rendue) :
   une version défaite s'y désoptimise au retour de l'envoi, le parcours de la pile y désoptimise une
   activation arrêtée dans l'envoi"
  notePointIn: s pc: p depth: d [ map at: self here put: (self pointIn: s pc: p depth: d) ]
  "les cadres d'origine à ce point : une par portée, de la racine à s ; chacune arrêtée dans l'envoi
   du site de la suivante"
  pointIn: s pc: p depth: d [
    | chain |
    chain := s chain.
    ^DeoptPoint frames: ((1 to: chain size) collect: [:k | | sc next |
      sc := chain at: k.
      next := k < chain size ifTrue: [chain at: k + 1] ifFalse: [nil].
      self frameOf: sc
        pc: (next isNil ifTrue: [p] ifFalse: [next sitePc + 3])
        top: (next isNil ifTrue: [d] ifFalse: [next stackBase])
        chain: chain])
  ]
  frameOf: sc pc: p top: top chain: chain [
    | plain |
    sc isRoot ifTrue: [
      plain := true.
      1 to: top do: [:k | | mk | mk := marks at: k. (mk ~~ nil and: [self isMark: mk]) ifTrue: [plain := false]].
      plain ifTrue: [^DeoptFrame identity: method pc: p depth: top].
      ^DeoptFrame method: method pc: p receiver: #self slots: #identity stack: (self stackSources: 0 to: top chain: chain)].
    ^DeoptFrame method: sc method pc: p
      receiver: (sc selfIsObject ifTrue: [self markSource: sc selfTemp chain: chain] ifFalse: [sc receiverSource])
      slots: (sc slots collect: [:v | v isInteger ifTrue: [Array with: #slot with: v] ifFalse: [self markSource: v chain: chain]])
      stack: (self stackSources: sc stackBase to: top chain: chain)
      outer: (sc kind == #block ifTrue: [self indexOf: sc outer in: chain] ifFalse: [nil])
  ]
  stackSources: from to: top chain: chain [
    ^(from to: top - 1) collect: [:pos | | mk |
      mk := marks at: pos + 1.
      (self isMark: mk) ifTrue: [self markSource: mk chain: chain] ifFalse: [Array with: #stack with: pos]]
  ]
  markSource: aMark chain: chain [
    (self isObject: aMark) ifFalse: [^self closureSource: aMark chain: chain].
    ^Array with: #object with: aMark id with: aMark objectClass
      with: (aMark slots collect: [:t | Array with: #slot with: t])
  ]
  closureSource: aClosure chain: chain [ ^Array with: #closure with: aClosure method with: (self indexOf: aClosure scope in: chain) ]
  indexOf: aScope in: chain [
    | k |
    k := chain indexOf: aScope.
    k = 0 ifTrue: [self bail: #scopeKind].
    ^k - 1
  ]

  "site du profil (racine) : receveur et arguments dans des temporaires nouveaux (un bloc inliné n'en
   a pas), une garde par classe, l'envoi normal si aucune ne passe (les blocs y sont créés)"
  emitSite: i depth: d [
    | pc x y base done callees d0 argSlots results sure |
    pc := i at: 1. x := i at: 3. y := i at: 4.
    callees := (profileSites at: pc) at: 1.
    currentSite := pc.
    d0 := d - y - 1.
    "receveur remplacé par des cases : sa classe est connue, pas de garde"
    (self isObject: (marks at: d0 + 1)) ifTrue: [
      self emitObjectSend: i in: root depth: d.
      self addDep: (method literals at: x + 1).
      inlined := inlined + 1.
      currentSite := nil.
      ^self].
    base := self newTemps: 1 + y.
    argSlots := Array new: y.
    y to: 1 by: -1 do: [:k | | mk |
      mk := marks at: d0 + k + 1.
      (self isMark: mk)
        ifTrue: [argSlots at: k put: mk. self emitOp: Pop]
        ifFalse: [argSlots at: k put: base + k. self noteKnownSlot: base + k mark: mk. self emitOp: StoreTemp x: base + k. self emitOp: Pop]].
    self emitOp: StoreTemp x: base.
    "site prouvé (OptProof), ou receveur de classe connue (garde d'entrée, étape 4) : la classe du
     receveur est sûre, l'appelée aussi ; ni garde ni envoi de repli"
    sure := (marks at: d0 + 1) class == Association
      ifTrue: [callees detect: [:c | (c at: 1) == (marks at: d0 + 1) key] ifNone: [nil]]
      ifFalse: [(callees size = 1 and: [(self provenClassAt: pc) == ((callees at: 1) at: 1)]) ifTrue: [callees at: 1]].
    "classe prouvée par les faits de type (étape 6) : la version dépend de #'*facts*'"
    (sure isNil and: [(marks at: d0 + 1) isNil]) ifTrue: [
      (self factClassAt: pc) ifNotNil: [:k |
        sure := callees detect: [:c | (c at: 1) == k] ifNone: [nil].
        sure isNil ifFalse: [self addDep: #'*facts*'. self noteEmitted: #factSite. self class noteReason: #factSite]]].
    sure notNil ifTrue: [ | spec |
      self emitOp: Pop.
      spec := self valueSpecAt: sure args: argSlots.
      spec isNil
        ifTrue: [self emitCallee: (sure at: 2) class: (sure at: 1) selfTemp: base args: argSlots parent: root site: pc base: d0]
        ifFalse: [
          "classe sûre, appelée à spécialiser par valeur : les gardes sur la valeur, sans garde de classe"
          done := self newLabel.
          results := OrderedCollection new.
          self emitValueCallee: sure spec: spec base: base args: argSlots scope: root site: pc d0: d0 send: (i at: 2) x: x y: y done: done results: results.
          ((results , argSlots) detect: [:mk | self isObject: mk] ifNone: [nil]) ifNotNil: [:obj | ^self escape: obj].
          self place: done.
          marks at: d0 + 1 put: nil].
      n > MaxCodeBytes ifTrue: [self bail: #codeTooBig].
      self addDep: (method literals at: x + 1).
      self class stats at: #provenSites put: (self class stats at: #provenSites) + 1.
      inlined := inlined + 1.
      currentSite := nil.
      ^self].
    done := self newLabel.
    results := OrderedCollection new.
    callees do: [:c | | next spec |
      next := self newLabel.
      self emitOp: TestClass x: (self literal: (c at: 1)).
      self emitJump: JumpFalse to: next scope: root.
      self emitOp: Pop.
      spec := self valueSpecAt: c args: argSlots.
      spec isNil
        ifTrue: [
          self emitCallee: (c at: 2) class: (c at: 1) selfTemp: base args: argSlots parent: root site: pc base: d0.
          results add: (marks at: d0 + 1).
          self emitJump: Jump to: done scope: root]
        ifFalse: [self emitValueCallee: c spec: spec base: base args: argSlots scope: root site: pc d0: d0 send: (i at: 2) x: x y: y done: done results: results].
      self place: next].
    "trop de code (appelées et leurs inlinings) : le site est retiré, plutôt que toute l'optimisation"
    n > MaxCodeBytes ifTrue: [self bail: #codeTooBig].
    (self emitTrapIfVirtual: results args: argSlots in: root pc: pc base: d0 done: done) ifTrue: [
      self addDep: (method literals at: x + 1).
      inlined := inlined + 1.
      currentSite := nil.
      ^self].
    argSlots do: [:a |
      a isInteger
        ifTrue: [self emitOp: PushTemp x: a]
        ifFalse: [self emitOp: PushBlock x: (self literal: a method)]].
    self emitOp: (i at: 2) x: x y: y.
    marks at: d0 + 1 put: nil.
    self notePointIn: root pc: pc + 3 depth: d0 + 1.
    self place: done.
    self addDep: (method literals at: x + 1).
    inlined := inlined + 1.
    currentSite := nil
  ]
  "corps de l'appelée m (receveur de classe exacte aClass, dans la case selfTemp) : temporaires neufs
   remis à nil (le site peut être dans une boucle) ; retour = saut à la fin, valeur à la place du
   receveur"
  emitCallee: m class: aClass selfTemp: t args: argSlots parent: p site: pc base: d0 [
    ^self emitCallee: m class: aClass selfTemp: t args: argSlots parent: p site: pc base: d0 known: nil
  ]
  emitCallee: m class: aClass selfTemp: t args: argSlots parent: p site: pc base: d0 known: aDictionaryOrNil [
    | s temps |
    s := OptScope new.
    s method: m reader: (self readerFor: m) kind: #callee parent: p site: pc base: d0 outer: nil
      selfTemp: t selfClass: aClass.
    s knownIvars: aDictionaryOrNil.
    s chain size > MaxScopeDepth ifTrue: [self bail: #tooDeep].
    self noteScope: s.
    s ints: (self intSlotsFor: m).
    temps := self newTemps: m numTemps.
    s slots: argSlots , ((0 to: m numTemps - 1) collect: [:k | temps + k]).
    self resetTemps: temps count: m numTemps.
    self emitScope: s.
    self place: s endLabel.
    marks at: d0 + 1 put: (self returnedMarkOf: s).
    self addDep: m selector
  ]
  "marque de la valeur rendue par la portée s : un objet remplacé par des cases, le même par tous ses
   retours ; sinon nil (un objet rendu par un retour seulement s'échappe)"
  returnedMarkOf: s [
    | rs m |
    rs := s returns.
    rs isEmpty ifTrue: [^nil].
    m := rs first.
    (rs allSatisfy: [:x | x == m]) ifTrue: [^(self isObject: m) ifTrue: [m] ifFalse: [nil]].
    rs do: [:x | (self isObject: x) ifTrue: [self escape: x]].
    ^nil
  ]
  "numéro de la portée (table du profileur)"
  noteScope: s [
    s id: scopes size.
    scopes add: (Array with: s method with: (s parent isNil ifTrue: [-1] ifFalse: [s parent id]) with: (s sitePc ifNil: [0]))
  ]
  resetTemps: t count: k [ 0 to: k - 1 do: [:j | self emitOp: PushNil. self emitOp: StoreTemp x: t + j. self emitOp: Pop] ]
  "envoi dans une portée inlinée : value… à un bloc inliné (son corps), ou envoi à self d'une appelée
   (classe exacte) qui passe un bloc inliné (l'appelée, sans garde) ; false : envoi ordinaire"
  emitStatic: i in: s depth: d [
    | pc x y sel rpos rm m anyBlock |
    pc := i at: 1. x := i at: 3. y := i at: 4.
    sel := s method literals at: x + 1.
    rpos := d - y - 1.
    rm := marks at: rpos + 1.
    (self isObject: rm) ifTrue: [^self emitObjectSend: i in: s depth: d].
    (self isClosure: rm) ifTrue: [
      (sel == (self valueSelector: y) and: [rm method numArgs = y]) ifFalse: [self bail: #closureMisuse].
      self emitBlock: rm args: y depth: d parent: s site: pc.
      self addDep: sel.
      ^true].
    anyBlock := false.
    1 to: y do: [:k | (self isClosure: (marks at: rpos + k + 1)) ifTrue: [anyBlock := true]].
    anyBlock ifFalse: [^self emitNested: i in: s depth: d].
    rm class == Association ifFalse: [self bail: #closureToUnknown].
    m := self calleeFor: rm key selector: sel.
    (m notNil and: [self acceptsCallee: m nargs: y blocks: true]) ifFalse: [self bail: #closureToRefused].
    self emitCallee: m class: rm key selfTemp: rm value args: (self popArgs: y base: rpos then: Pop) parent: s site: pc base: rpos.
    ^true
  ]
  "envoi à un objet remplacé par des cases : l'appelée de sa classe (exacte), sans garde ; son self est
   l'objet (variables d'instance = ses cases) ; sinon il s'échappe"
  emitObjectSend: i in: s depth: d [
    | pc y sel rpos obj m blocks |
    pc := i at: 1. y := i at: 4.
    sel := s isRoot ifTrue: [method literals at: (i at: 3) + 1] ifFalse: [s method literals at: (i at: 3) + 1].
    rpos := d - y - 1.
    obj := marks at: rpos + 1.
    blocks := (1 to: y) anySatisfy: [:k | self isClosure: (marks at: rpos + k + 1)].
    m := self calleeFor: obj objectClass selector: sel.
    (m notNil and: [s chain size < MaxScopeDepth and: [self acceptsCallee: m nargs: y blocks: blocks]]) ifFalse: [^self escape: obj].
    self emitCallee: m class: obj objectClass selfTemp: obj args: (self popArgs: y base: rpos then: Pop) parent: s site: pc base: rpos.
    ^true
  ]
  "classe dont un basicNew inliné peut être remplacé par des cases : instance de pointeurs sans partie
   indexée, que basicNew crée sans erreur (pas une classe du runtime) ; essayé une fois par classe"
  virtualizable: aClass [
    virtualCache isNil ifTrue: [virtualCache := IdentityDictionary new].
    ^virtualCache at: aClass ifAbsent: [
      virtualCache at: aClass put: ([ | o |
        o := aClass basicNew.
        o class == aClass and: [o basicSize = 0 and: [aClass allInstVarNames size < 32]]] on: Error do: [:e | false])]
  ]
  "basicNew inliné (receveur : la classe, de classe exacte) : l'objet devient des cases remises à nil"
  emitVirtualNew: aClass in: s depth: d [
    | k t obj |
    k := aClass allInstVarNames size.
    t := self newTemps: k.
    self emitOp: Pop.
    self resetTemps: t count: k.
    nObjects := nObjects + 1.
    obj := OptObject class: aClass slots: ((0 to: k - 1) collect: [:j | t + j]) site: currentSite id: nObjects.
    self pushMark: obj depth: d - 1.
    ^true
  ]
  "inlining sur plusieurs niveaux (envoi sans bloc inliné dans une appelée ou un bloc inlinés) : à self
   de classe exacte, l'appelée sans garde ; sinon d'après le profil de la méthode de la portée, une
   garde par classe comme à un site de la racine. Borné par la profondeur des portées et par les
   octets déjà inlinés ainsi ; false : envoi ordinaire"
  emitNested: i in: s depth: d [
    | pc y sel rm m callees |
    s isRoot ifTrue: [^false].
    s chain size >= MaxScopeDepth ifTrue: [^false].
    pc := i at: 1. y := i at: 4.
    sel := s method literals at: (i at: 3) + 1.
    rm := marks at: d - y.
    rm class == Association ifTrue: [
      m := self calleeFor: rm key selector: sel.
      (sel == #basicNew and: [m == (Class >> #basicNew) and: [currentSite notNil and: [(self noVirtual includes: currentSite) not
          and: [rm key isMeta and: [self virtualizable: rm key instanceClass]]]]])
        ifTrue: [^self emitVirtualNew: rm key instanceClass in: s depth: d].
      (m notNil and: [(self nestedFits: m) and: [self acceptsCallee: m nargs: y blocks: false]]) ifFalse: [^false].
      inlinedBytes := inlinedBytes + m bytecodes size.
      self emitCallee: m class: rm key selfTemp: rm value args: (self popArgs: y base: d - y - 1 then: Pop)
        parent: s site: pc base: d - y - 1.
      ^true].
    (rm isNil or: [rm class == Array or: [rm class == OptConst]]) ifFalse: [^false].
    "arguments gardés dans des cases physiques : pas de marque (l'envoi ordinaire la fait s'échapper)"
    (1 to: y) do: [:k | (self isMark: (marks at: d - y + k)) ifTrue: [^false]].
    callees := OrderedCollection new.
    (rm class == Array ifFalse: [(self profiledClassesOf: s method at: pc) ifNil: [#()]] ifTrue: [Array with: rm last]) do: [:c |
      m := self calleeFor: c selector: sel.
      (m notNil and: [(self nestedFits: m) and: [self acceptsCallee: m nargs: y blocks: false]]) ifTrue: [
        inlinedBytes := inlinedBytes + m bytecodes size.
        callees add: (Array with: c with: m)]].
    callees isEmpty ifTrue: [^false].
    self emitNestedSite: i in: s depth: d callees: callees.
    ^true
  ]
  "après les gardes d'un site : si une appelée rend un objet remplacé par des cases (ou s'il est un
   argument), la suite ne peut pas rejoindre l'envoi ordinaire. Une seule classe : à la garde qui
   échoue, un piège (désoptimisation à l'envoi et version déliée), et la suite garde l'objet ; plusieurs :
   il s'échappe. true : le site est fini (piège émis, done placé)"
  emitTrapIfVirtual: results args: argSlots in: s pc: pc base: d0 done: done [
    | obj point |
    obj := (results , argSlots) detect: [:mk | self isObject: mk] ifNone: [^false].
    (results size = 1 and: [(results first == obj or: [(self isObject: results first) not])]) ifFalse: [^self escape: obj].
    marks at: d0 + 1 put: nil.
    self emitOp: PushContext.
    self emitOp: Send x: (self literal: #deoptimizeUncommon) y: 0.
    point := self pointIn: s pc: pc depth: d0 + 1.
    point frames last appendStack: (argSlots collect: [:a |
      a isInteger ifTrue: [Array with: #slot with: a] ifFalse: [self markSource: a chain: s chain]]).
    map at: self here put: point.
    self emitOp: ReturnTop.
    self place: done.
    marks at: d0 + 1 put: results first.
    ^true
  ]
  nestedFits: m [ ^inlinedBytes + m bytecodes size <= MaxNestedBytes ]
  "site d'une portée inlinée : comme emitSite: (receveur et arguments dans des temporaires neufs, une
   garde par classe, l'envoi ordinaire sinon), sans bloc inliné passé"
  emitNestedSite: i in: s depth: d callees: callees [
    | pc y sel d0 base argSlots done results |
    pc := i at: 1. y := i at: 4.
    sel := s method literals at: (i at: 3) + 1.
    d0 := d - y - 1.
    base := self newTemps: 1 + y.
    argSlots := (1 to: y) collect: [:k | base + k].
    y to: 1 by: -1 do: [:k | self noteKnownSlot: base + k mark: (marks at: d0 + k + 1). self emitOp: StoreTemp x: base + k. self emitOp: Pop].
    self emitOp: StoreTemp x: base.
    done := self newLabel.
    results := OrderedCollection new.
    callees do: [:c | | next spec |
      next := self newLabel.
      self emitOp: TestClass x: (self literal: (c at: 1)).
      self emitJump: JumpFalse to: next scope: s.
      self emitOp: Pop.
      spec := self valueSpecAt: c args: argSlots.
      spec isNil
        ifTrue: [
          self emitCallee: (c at: 2) class: (c at: 1) selfTemp: base args: argSlots parent: s site: pc base: d0.
          results add: (marks at: d0 + 1).
          self emitJump: Jump to: done scope: s]
        ifFalse: [self emitValueCallee: c spec: spec base: base args: argSlots scope: s site: pc d0: d0 send: (i at: 2) x: (self literal: sel) y: y done: done results: results].
      self place: next].
    (self emitTrapIfVirtual: results args: argSlots in: s pc: pc base: d0 done: done) ifTrue: [^self addDep: sel].
    argSlots do: [:a | self emitOp: PushTemp x: a].
    self emitOp: (i at: 2) x: (self literal: sel) y: y.
    marks at: d0 + 1 put: nil.
    self notePointIn: s pc: pc + 3 depth: d0 + 1.
    self place: done.
    self addDep: sel
  ]
  "sélecteur value… d'un bloc à n arguments (nil au-delà de 4)"
  valueSelector: n [ ^n <= 4 ifTrue: [#(#value #value: #value:value: #value:value:value: #value:value:value:value:) at: n + 1] ]
  "arguments du sommet dans des temporaires neufs (un bloc inliné : sa marque), puis le receveur ôté"
  popArgs: y base: rpos then: anOp [
    | slots |
    slots := Array new: y.
    y to: 1 by: -1 do: [:k | | mk |
      mk := marks at: rpos + k + 1.
      (self isMark: mk)
        ifTrue: [slots at: k put: mk. self emitOp: Pop]
        ifFalse: [ | t | t := self newTemps: 1. slots at: k put: t. self noteKnownSlot: t mark: mk. self emitOp: StoreTemp x: t. self emitOp: Pop]].
    self emitOp: anOp.
    ^slots
  ]
  "corps du bloc aClosure : ses arguments et temporaires dans des cases neuves, self et ses variables
   extérieures ceux de la portée qui l'a créé (un ancêtre de s)"
  emitBlock: aClosure args: y depth: d parent: s site: pc [
    | b bm rpos cs temps |
    bm := aClosure method.
    rpos := d - y - 1.
    cs := aClosure scope.
    b := OptScope new.
    b method: bm reader: (self readerFor: bm) kind: #block parent: s site: pc base: rpos outer: cs
      selfTemp: cs selfTemp selfClass: cs selfClass.
    (b chain size > MaxScopeDepth or: [(b chain includes: cs) not]) ifTrue: [self bail: #tooDeep].
    self noteScope: b.
    b ints: (self intSlotsFor: bm).
    b slots: (self popArgs: y base: rpos then: Pop).
    temps := self newTemps: bm numTemps.
    b slots: b slots , ((0 to: bm numTemps - 1) collect: [:k | temps + k]).
    self resetTemps: temps count: bm numTemps.
    self emitScope: b.
    self place: b endLabel.
    marks at: rpos + 1 put: (self returnedMarkOf: b)
  ]
]

"le site qu'un inlining impossible fait retirer (Optimizer>>build:)"
Error subclass: OptimizerBail [
  | site escape reason |
  reason [ ^escape == true ifTrue: [#objectEscapes] ifFalse: [reason ifNil: [#other]] ]
  reason: aSymbol [ reason := aSymbol ]
  site [ ^site ]
  escape: aBoolean [ escape := aBoolean ]
  isEscape [ ^escape == true ]
  site: pc [ site := pc ]
]

"un bloc littéral inliné, créé dans la portée scope"
"objet alloué par un basicNew inliné (classe exacte) que rien ne garde : ses variables d'instance sont
 des cases de la méthode optimisée (slots) ; site : le site de la racine qui l'a créé (abandon du
 remplacement pour ce site s'il s'échappe)"
"preuve de la classe des receveurs (épique #258, étape 5). Interprétation abstraite des bytecodes
 d'une méthode sur un seul fait : la classe exacte d'une valeur, ou rien. Sources sûres quels que
 soient les appelants : self dans une classe sans sous-classe, les littéraux (et nil, true, false,
 un bloc), les temporaires qui ne tiennent qu'elles (suivies le long du flot, avec la valeur nil du
 début ; une temporaire écrite par un bloc ne compte pas) ; les arguments, les variables d'instance
 et les globales jamais (rien ne garantit leur classe : ni les déclarations, ni les contrats à
 l'exécution, qui laissent passer en mode #log et ne se vérifient pas pendant une autre garde).
 Un site prouvé est inliné sans garde ni envoi de repli (Optimizer>>emitSite:depth:). Ce qui peut
 rompre la preuve défait déjà la version liée : une sous-classe nouvelle qui redéfinit un sélecteur
 inliné installe une méthode d'un sélecteur des dépendances, un changement de forme ou un become de
 classe défait tous les liens ; une sous-classe qui ne redéfinit rien d'inliné se comporte comme
 sa superclasse (mêmes variables d'instance en tête) ; une activation en cours garde son self.
 Méthode qui pousse son contexte (PUSH_CONTEXT), bytecode inattendu : rien de prouvé."
Object subclass: OptProof [
  | method code lits states stack temps sites changed outer selfClass |
  "pc d'un envoi -> classe exacte de son receveur (seulement les sites prouvés)"
  OptProof class >> sitesOf: aMethod [ ^[self new setMethod: aMethod; run] on: Error do: [:e | Dictionary new] ]
  setMethod: aMethod [
    | k |
    method := aMethod. code := aMethod instVarAt: 5. lits := aMethod literals.
    outer := TyFlowInferrer outerStoredIn: aMethod.
    k := aMethod methodClass.
    selfClass := (k notNil and: [k instanceClass subclasses isEmpty]) ifTrue: [k] ifFalse: [nil]
  ]
  run [
    | passes r |
    states := Dictionary new.
    passes := 0.
    [changed := false. sites := Dictionary new. self pass. passes := passes + 1. changed and: [passes < 20]] whileTrue.
    changed ifTrue: [^Dictionary new].
    r := Dictionary new.
    sites keysAndValuesDo: [:pc :c | c == #none ifFalse: [r at: pc put: c]].
    ^r
  ]
  join: a with: b [ ^a == b ifTrue: [a] ifFalse: [nil] ]
  "état à pc : la pile et les temporaires de l'état gardé réunies à l'état courant"
  mergeInto: target [
    | old |
    old := states at: target ifAbsent: [nil].
    old isNil ifTrue: [changed := true. ^states at: target put: {stack copy. temps copy}].
    ((old at: 1) size = stack size and: [(old at: 2) size = temps size]) ifFalse: [^self giveUp].
    1 to: stack size do: [:i | | v | v := self join: ((old at: 1) at: i) with: (stack at: i).
      v == ((old at: 1) at: i) ifFalse: [(old at: 1) at: i put: v. changed := true]].
    1 to: temps size do: [:i | | v | v := self join: ((old at: 2) at: i) with: (temps at: i).
      v == ((old at: 2) at: i) ifFalse: [(old at: 2) at: i put: v. changed := true]]
  ]
  giveUp [ ^self error: 'OptProof : rien de prouvé' ]
  push: v [ stack addLast: v ]
  pop [ ^stack isEmpty ifTrue: [self giveUp] ifFalse: [stack removeLast] ]
  litClass: v [ ^((v isKindOf: CompiledMethod) or: [v isKindOf: Association]) ifTrue: [nil] ifFalse: [v class] ]
  tempAt: x [ ^(x < method numArgs or: [outer includes: x]) ifTrue: [nil] ifFalse: [temps at: x + 1 ifAbsent: [nil]] ]
  note: v at: pc [
    | old |
    old := sites at: pc ifAbsent: [#first].
    sites at: pc put: (old == #first ifTrue: [v ifNil: [#none]] ifFalse: [old == v ifTrue: [v] ifFalse: [#none]])
  ]
  pass [
    | pc n live op x y |
    stack := OrderedCollection new.
    temps := Array new: (method numTemps max: method numArgs) withAll: UndefinedObject.
    pc := 1. n := code size. live := true.
    [pc <= n] whileTrue: [
      (states includesKey: pc - 1) ifTrue: [
        live ifTrue: [self mergeInto: pc - 1].
        stack := ((states at: pc - 1) at: 1) copy. temps := ((states at: pc - 1) at: 2) copy.
        live := true].
      op := code at: pc.
      x := pc < n ifTrue: [code at: pc + 1] ifFalse: [0].
      y := pc + 1 < n ifTrue: [code at: pc + 2] ifFalse: [0].
      live ifTrue: [live := self step: op x: x y: y pc: pc - 1].
      pc := pc + (TypeFacts lengthOf: op)]
  ]
  step: op x: x y: y pc: pc [
    op = 0 ifTrue: [self push: selfClass. ^true].
    op = 1 ifTrue: [self push: UndefinedObject. ^true].
    op = 2 ifTrue: [self push: True. ^true].
    op = 3 ifTrue: [self push: False. ^true].
    op = 4 ifTrue: [self push: (self litClass: (lits at: x + 1)). ^true].
    op = 5 ifTrue: [self push: (self tempAt: x). ^true].
    (op = 6 or: [op = 7]) ifTrue: [self push: nil. ^true].
    op = 9 ifTrue: [x + 1 <= temps size ifTrue: [temps at: x + 1 put: stack last]. ^true].
    (op = 10 or: [op = 11]) ifTrue: [^true].
    op = 13 ifTrue: [self pop. ^true].
    op = 14 ifTrue: [self push: stack last. ^true].
    (op = 15 or: [op = 28]) ifTrue: [y timesRepeat: [self pop]. self note: self pop at: pc. self push: nil. ^true].
    op = 26 ifTrue: [self pop. self note: self pop at: pc. self push: nil. ^true].
    op = 16 ifTrue: [y timesRepeat: [self pop]. self pop. self push: nil. ^true].
    (op between: 17 and: 19) ifTrue: [^false].
    op = 20 ifTrue: [self mergeInto: x + (y * 256). ^false].
    (op = 21 or: [op = 22]) ifTrue: [self pop. self mergeInto: x + (y * 256). ^true].
    op = 23 ifTrue: [self push: BlockClosure. ^true].
    op = 27 ifTrue: [^false].
    "autre (PUSH_CONTEXT, écriture d'une temporaire extérieure, retours de bloc…) : rien de prouvé"
    ^self giveUp
  ]
]

Object subclass: OptObject [
  | cls slots site id |
  OptObject class >> class: aClass slots: anArray site: pc id: n [ ^self new setClass: aClass slots: anArray site: pc id: n ]
  setClass: aClass slots: anArray site: pc id: n [ cls := aClass. slots := anArray. site := pc. id := n ]
  objectClass [ ^cls ] slots [ ^slots ] site [ ^site ] id [ ^id ]
]
"constante poussée dans une appelée spécialisée par valeur (étape 5) : sa valeur, la position de sa
 poussée dans le code émis (reprise par le pliage) et son pc d'origine"
Object subclass: OptConst [
  | value start pc |
  OptConst class >> value: v start: n pc: p [ ^self new setValue: v start: n pc: p ]
  setValue: v start: n pc: p [ value := v. start := n. pc := p ]
  value [ ^value ] start [ ^start ] pc [ ^pc ]
]
Object subclass: OptClosure [
  | method scope |
  OptClosure class >> method: aMethod scope: aScope [ ^self new setMethod: aMethod scope: aScope ]
  setMethod: aMethod scope: aScope [ method := aMethod. scope := aScope ]
  method [ ^method ]
  scope [ ^scope ]
]

"portée de l'émission : la méthode optimisée (racine, #method), une appelée inlinée (#callee) ou un
 bloc inliné (#block). parent : la portée où elle est inlinée, au site sitePc ; stackBase : position
 physique de son receveur (sa pile commence là) ; outer : pour un bloc, la portée qui l'a créé ;
 selfTemp : case de self (nil : self de la méthode optimisée), selfClass sa classe exacte (nil : pas
 connue) ; slots : par case d'origine, la case physique ou une OptClosure"
Object subclass: OptScope [
  | method reader kind parent sitePc stackBase outer selfTemp selfClass slots labels merges endLabel ints id returns known liveTargets cut |
  OptScope class >> root: aMethod reader: aReader [
    ^self new
      method: aMethod reader: aReader kind: #method parent: nil site: nil base: 0 outer: nil selfTemp: nil selfClass: nil;
      slots: (0 to: aMethod numArgs + aMethod numTemps - 1) asArray;
      yourself
  ]
  method: m reader: r kind: k parent: p site: pc base: b outer: o selfTemp: t selfClass: c [
    method := m. reader := r. kind := k. parent := p. sitePc := pc. stackBase := b. outer := o.
    selfTemp := t. selfClass := c.
    labels := Array new: m bytecodes size.
    merges := Array new: m bytecodes size.
    endLabel := Array with: nil
  ]
  method [ ^method ] reader [ ^reader ] kind [ ^kind ] parent [ ^parent ] sitePc [ ^sitePc ]
  stackBase [ ^stackBase ] outer [ ^outer ] selfTemp [ ^selfTemp ] selfClass [ ^selfClass ]
  slots [ ^slots ] slots: anArray [ slots := anArray ]
  merges [ ^merges ] endLabel [ ^endLabel ]
  "marques des valeurs rendues par les retours de la portée"
  returns [ ^returns ifNil: [#()] ]
  noteReturn: aMark [ returns isNil ifTrue: [returns := OrderedCollection new]. returns add: aMark ]
  "self est un objet remplacé par des cases"
  selfIsObject [ ^selfTemp class == OptObject ]
  "cases d'origine qui ne reçoivent que des entiers attendus (Optimizer>>intSlotsOf:reader:)"
  ints [ ^ints ifNil: [#()] ] ints: aSet [ ints := aSet ]
  id [ ^id ] id: anInteger [ id := anInteger ]
  labelAt: pc [ ^labels at: pc + 1 ]
  labelAt: pc put: anInteger [ labels at: pc + 1 put: anInteger ]
  isRoot [ ^kind == #method ]
  "appelée spécialisée par valeur (étape 5) : variables d'instance de self de valeur connue (index ->
   valeur ; vide une fois oubliées), cibles des sauts émis, saut plié qui coupe le flot"
  knownIvars [ ^known ] knownIvars: aDictionaryOrNil [ known := aDictionaryOrNil ]
  isFolding [ ^known notNil ]
  noteLive: pc [ liveTargets isNil ifTrue: [liveTargets := Set new]. liveTargets add: pc ]
  isLiveTarget: pc [ ^liveTargets notNil and: [liveTargets includes: pc] ]
  cut [ cut := true ]
  takeCut [ | r | r := cut == true. cut := false. ^r ]
  "portée du contexte de niveau d (PUSH_OUTER d : 0 soi-même, 1 l'englobant…)"
  outerAt: d [
    | o |
    o := self.
    d timesRepeat: [o isNil ifFalse: [o := o outer]].
    o isNil ifTrue: [^OptimizerBail new signal].
    ^o
  ]
  "portée d'où un ^ d'un bloc revient"
  home [
    | h |
    h := self.
    [h kind == #block] whileTrue: [h := h outer].
    ^h
  ]
  "de la racine à soi"
  chain [
    | r s |
    r := OrderedCollection new.
    s := self.
    [s notNil] whileTrue: [r addFirst: s. s := s parent].
    ^r
  ]
  receiverSource [
    selfTemp isNil ifTrue: [^#self].
    self selfIsObject ifTrue: [^nil].
    ^Array with: #slot with: selfTemp
  ]
]

"rapport de l'optimiseur (Smalltalk optimizer) : liens faits et défaits (invalidations), versions
 vivantes, désoptimisations, méthodes mises en file par le runtime, seuil, comptes de l'optimiseur,
 et les méthodes optimisées"
"un événement de l'optimiseur (outil « Optimiseur ») : #optimized, #warm (réoptimisée au démarrage),
 #plain (traduite par l'IR sans profil, étape 2c de l'épique #437), #intLowered (méthode récursive traduite par
 l'IR avec ses opérations entières, #470), #image (version gardée par l'image,
 liée au démarrage sans réoptimiser, étape 5), #refused, #exhausted, #failed ;
 detail : gardes (#optimized, #warm) ou raison"
Object subclass: OptimizerEvent [
  | kind method detail version deps time shape |
  OptimizerEvent class >> kind: aSymbol method: aMethod detail: anObject [
    ^self new setKind: aSymbol method: aMethod detail: anObject
  ]
  setKind: aSymbol method: aMethod detail: anObject [ kind := aSymbol. method := aMethod. detail := anObject. time := Delay millisecondClock ]
  version: aMethod [ version := aMethod ]
  dependencies: anArray [ deps := anArray ]
  kind [ ^kind ] method [ ^method ] detail [ ^detail ] version [ ^version ] time [ ^time ]
  dependencies [ ^deps ifNil: [#()] ]
  shape: anArray [ shape := anArray ]
  shape [ ^shape ifNil: [#()] ]
  isOptimization [ ^#(#optimized #warm #plain #intLowered #image #lowered) includes: kind ]
  "la version est-elle encore liée à l'originale ?"
  isLive [ ^version notNil and: [method optimizedVersion == version] ]
  "pourquoi une version n'est plus liée : l'originale remplacée, ou un changement d'une dépendance
   (méthode d'un sélecteur inliné installée ou retirée, changement de forme, become)"
  undoneCause [
    (Optimizer isCurrent: method) ifFalse: [^'méthode redéfinie ou retirée'].
    ^'dépendance changée (' , (self dependencies size printString) , ' sélecteur(s) : ' ,
      ((self dependencies first: (self dependencies size min: 4)) inject: '' into: [:a :b | a , ' ' , b]) , ')'
  ]
  label [ ^method methodClass printString , '>>' , method selector ]
  printOn: aStream [ aStream nextPutAll: kind; space; nextPutAll: self label ]
]

Object subclass: OptimizerReport [
  | counters stats running |
  setCounters: anArray stats: aDictionary running: aBoolean [ counters := anArray. stats := aDictionary. running := aBoolean ]
  linksMade [ ^counters at: 1 ]
  invalidations [ ^counters at: 2 ]
  live [ ^counters at: 3 ]
  deoptimizations [ ^counters at: 4 ]
  queued [ ^counters at: 5 ]
  threshold [ ^counters at: 6 ]
  methods [ ^counters at: 7 ]
  stats [ ^stats ]
  isRunning [ ^running ]
  printOn: aStream [
    aStream nextPutAll: 'Optimiseur : '; nextPutAll: (running ifTrue: ['en marche'] ifFalse: ['arrêté']);
      nextPutAll: ', seuil '; print: self threshold; nl.
    aStream nextPutAll: '  optimisées '; print: (stats at: #optimized);
      nextPutAll: ', refusées '; print: (stats at: #refused);
      nextPutAll: ', épuisées '; print: (stats at: #exhausted);
      nextPutAll: ', erreurs '; print: (stats at: #failed); nl.
    aStream nextPutAll: '  liens '; print: self linksMade;
      nextPutAll: ', invalidations '; print: self invalidations;
      nextPutAll: ', vivantes '; print: self live;
      nextPutAll: ', désoptimisations '; print: self deoptimizations;
      nextPutAll: ', mises en file '; print: self queued.
    self methods do: [:m | aStream nl; nextPutAll: '  '; print: m methodClass; nextPutAll: '>>'; nextPutAll: m selector]
  ]
]

SystemDictionary extend [
  "rapport de l'optimiseur adaptatif (méthodes optimisées, désoptimisations, invalidations)"
  optimizer [ ^Optimizer report ]
]

CompiledMethod extend [
  bytecodes [ ^bytecodes ]
  stackSize [ ^stackSize ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association BlockClosure ByteArray Character Class CompiledMethod Context Delay Dictionary Error ImageContract
  False IdentityDictionary Object OrderedCollection Semaphore Set SmallInteger Smalltalk StBytecodes StructureMirror StructureError String Symbol SystemDictionary True TyFlowInferrer TypeFacts
  UndefinedObject"
