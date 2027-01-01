"Travail du GC facturé au vat qui alloue (plan « mémoire », étape 3) : Vat>>gcInstructions (somme
 de ce que ses processus paient à leurs points sûrs et dans leurs allocations) ; au-delà de
 maxGcInstructions, le vat est arrêté à la fin du tour"
Eval [ | r v h0 n view k |
  r := [:pr | [pr waitMs: 30000] on: Error do: [:e | e class name , ' : ' , e messageText]].
  view := VatView standard. view share: #Vat; allow: #current; allow: #maxGcInstructions:.
  v := Vat light: 'gc' view: view.
  v gcInstructions printNl.
  h0 := Processor activeProcess gcInstructions.
  (r value: (v evaluate: '| a | 1 to: 600 do: [:i | a := Array new: 1000]. #fait')) printNl.
  n := v gcInstructions.
  (n > 0) printNl.
  "le travail du vat n'est pas compté au processus de l'hôte"
  (Processor activeProcess gcInstructions - h0 < n) printNl.
  "le code du vat ne change pas son quota"
  (r value: (v evaluate: '[Vat current maxGcInstructions: nil] on: Error do: [:e | #refuse]')) printNl.
  v maxGcInstructions: n + 1.
  (r value: (v evaluate: '| a | 1 to: 600 do: [:i | a := Array new: 1000]. #encore')) printNl.
  "the vat is stopped at the end of the turn: at most 2 virtual seconds"
  k := 0. [v isDead or: [k >= 200]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1].
  v isDead printNl.
  (v stopReason startsWith: 'GC quota of the vat exceeded') printNl
]
