"Mémoire Lisp (malloc, jamais rendue) en régime établi : ce qu'un tour de chaque travail fait
 grossir, après les tours de mise en route (plan de la mémoire Lisp). Les fuites connues ont une borne
 (resserrée à mesure qu'elles sont corrigées) : un test échoue si une opération se met à consommer."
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
  testDesktopWorkDoesNotGrow [
    | d b ed |
    d := Desktop on: (Screen width: 100 height: 30).
    b := Browser openIn: d.
    ed := TextEditor openIn: d.
    d draw.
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
  testKnownLeaksStayBounded [
    (self expect: (self perRound: 20 do: [:i | Compiler evaluate: '3 + ' , i printString]) <= 256) to beTrue.
    (self expect: (self perRound: 10 do: [:i | Object compile: 'zzLispMemTmp ^' , i printString]) <= 256) to beTrue.
    (self expect: (self perRound: 5 do: [:i | | c | c := VmWorld new. c evaluate: '3 + 4'. c kill]) <= 128) to beTrue
  ]
]
