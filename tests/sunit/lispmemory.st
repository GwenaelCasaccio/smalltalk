"Mémoire Lisp (malloc, jamais rendue) en régime établi : ce qu'un tour de chaque travail fait
 grossir, après un tour de mise en route (plan de la mémoire Lisp). Les fuites connues ont une borne
 (resserrée à mesure qu'elles sont corrigées) : un test échoue si une opération se met à consommer."
TestCase subclass: LispMemoryTest [
  LispMemoryTest class >> defaultTimeoutMs [ ^120000 ]
  "octets Lisp par tour (moyenne sur n tours, après un tour de mise en route)"
  perRound: n do: aBlock [
    | m0 |
    aBlock value: 0.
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
