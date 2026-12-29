"Mémoire Lisp (malloc, jamais rendue) en régime établi : ce qu'un tour de chaque travail fait
 grossir, après les tours de mise en route (plan de la mémoire Lisp). Les fuites connues ont une borne
 (resserrée à mesure qu'elles sont corrigées) : un test échoue si une opération se met à consommer."
Object subclass: LmOptPoint [
  | x | setX: ax [ x := ax ] x [ ^x ]
]
Object subclass: LmOptBench [
  loop: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p x + p x]. ^s ]
]
TestCase subclass: LispMemoryTest [
  LispMemoryTest class >> defaultTimeoutMs [ ^120000 ]
  "octets Lisp par tour en régime établi : après deux tours de mise en route (un pair et un impair :
   un travail qui alterne selon la parité passe par ses deux chemins), la plus petite des moyennes
   de deux fenêtres de n tours. Un coût ponctuel (une traduction du JIT faite quand une méthode
   devient chaude, à un moment qui dépend des comptes d'exécution, donc de la taille du noyau) ne
   tombe que dans une fenêtre ; une fuite, dans les deux"
  perRound: n do: aBlock [
    | first |
    aBlock value: 0.
    aBlock value: -1.
    first := self window: n do: aBlock.
    ^first min: (self window: n do: aBlock)
  ]
  window: n do: aBlock [
    | m0 |
    m0 := Smalltalk lispMemory at: 1.
    1 to: n do: [:i | aBlock value: i].
    ^((Smalltalk lispMemory at: 1) - m0) / n
  ]
  testReport [
    | r |
    r := Smalltalk memoryReport.
    (self expect: (#(#lispUsed #lispFree #codeInstructions #heapBytes #liveBytes #heapMaxBytes #heapOccupancy #lowSpaceLevel #lowSpaceSpareBytes #gcInstructions) allSatisfy: [:k | (r at: k) isInteger])) to beTrue.
    (self expect: (r at: #lispUsed) > 0 & ((r at: #codeInstructions) > 1000)) to beTrue
  ]
  "rien ne doit consommer de mémoire Lisp en régime établi"
  "le Browser met ≈ 100 sélections à se stabiliser (tables qui doublent : 4, 8, 16 Ko, JIT coupé
   aussi, déjà sur master 35906b6b) : chauffé d'abord, sinon les deux fenêtres mesurées peuvent
   chacune tomber sur un doublement selon le rythme"
  testDesktopWorkDoesNotGrow [
    <timeout: 600000>
    | d b ed |
    d := Desktop on: (Screen width: 100 height: 30).
    b := Browser openIn: d.
    ed := TextEditor openIn: d.
    d draw.
    1 to: 120 do: [:i | b selectClass: (i odd ifTrue: [OrderedCollection] ifFalse: [Dictionary])].
    (self expect: (self perRound: 20 do: [:i | b selectClass: (i odd ifTrue: [OrderedCollection] ifFalse: [Dictionary])])) to equal: 0.
    (self expect: (self perRound: 20 do: [:i | ed view insert: 'ligne ' , i printString. ed view newline. d draw])) to equal: 0.
    (self expect: (self perRound: 20 do: [:i | d invalidate. d draw])) to equal: 0
  ]
  testObjectsDoNotGrow [
    (self expect: (self perRound: 50 do: [:i | (1 to: 100) asOrderedCollection collect: [:x | x printString]])) to equal: 0.
    (self expect: (self perRound: 20 do: [:i | Smalltalk gc])) to equal: 0
  ]
  "bornes : compilateur du runtime (arbres et tampons dans une arène rendue après chaque compilation ;
   avant l'étape 2 : ≈ 1 Ko par évaluation, 1,5 Ko par méthode), conteneur (quelques octets à
   l'hôte ; avant l'étape 1 : 176)"
  "JIT adaptatif (étape 8) : chaque version optimisée traduite laisse du code et de la mémoire Lisp
   jamais rendus (≈ 1 700 instructions pour celle-ci) ; les réoptimisations d'une méthode (lien
   défait, comme par une invalidation, puis profil rempli de nouveau) sont bornées (Optimizer
   maxOptimizations), ensuite la boucle ne consomme plus rien. Pas de compilation dans la boucle :
   le compilateur qui chauffe ajouterait ses traductions"
  testReoptimizationsStopConsuming [
    | b p m round lisp code |
    "profils tenus à partir d'ici seulement (dans tout le fichier, l'index des profils ferait grandir
     la mémoire Lisp des autres tests à chaque traduction)"
    Optimizer profileSends.
    b := LmOptBench new. p := LmOptPoint new setX: 2.
    m := LmOptBench >> #loop:n:.
    round := [ | k |
      Optimizer mirror linkOptimized: nil for: m dependencies: #().
      k := 0.
      [m sendProfile isNil and: [k < 30000]] whileTrue: [b loop: p n: 5. k := k + 1].
      m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
      5 timesRepeat: [b loop: p n: 5].
      Optimizer optimize: m.
      200 timesRepeat: [b loop: p n: 5]].
    Optimizer forget: m.
    Optimizer maxOptimizations + 2 timesRepeat: round.
    (self expect: (Optimizer isExhausted: m)) to beTrue.
    "code ajouté par tour : la plus petite de deux fenêtres de dix tours ; au seuil par défaut du JIT,
     la dernière version liée peut n'être traduite qu'une fois chaude, dans une fenêtre (≈ 170 par
     tour) ; sans la borne, chaque tour en traduirait une nouvelle (≈ 1 700)"
    lisp := self perRound: 10 do: [:i | round value].
    code := (1 to: 2) inject: SmallInteger maxVal into: [:a :w | | c0 |
      c0 := Smalltalk memoryReport at: #codeInstructions.
      10 timesRepeat: round.
      a min: ((Smalltalk memoryReport at: #codeInstructions) - c0) // 10].
    (self expect: lisp <= 256) to beTrue.
    (self expect: code) to beAtMost: 256.
    (self expect: (b loop: p n: 10)) to equal: 40
  ]
  testKnownLeaksStayBounded [
    (self expect: (self perRound: 20 do: [:i | Compiler evaluate: '3 + ' , i printString]) <= 256) to beTrue.
    (self expect: (self perRound: 10 do: [:i | Object compile: 'zzLispMemTmp ^' , i printString]) <= 256) to beTrue.
    (self expect: (self perRound: 5 do: [:i | | c | c := VmWorld new. c evaluate: '3 + 4'. c kill]) <= 128) to beTrue
  ]
]
