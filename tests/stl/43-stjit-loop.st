"Countdown to the translation of a method by the method JIT (#763): a back jump counts for four
 activations, so a loop in a method called once is translated, and continued in its translation, after
 a quarter of the threshold; activations alone still count for one. Same results in both."
Object subclass: JitLoopCount [
  JitLoopCount class >> translated: aSelector [ | j |
    j := (self class >> aSelector) instVarAt: 12. ^j isInteger and: [j < -1] ]
  JitLoopCount class >> short: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  JitLoopCount class >> long: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  JitLoopCount class >> while: n [ | i | i := 0. [i < n] whileTrue: [i := i + 1]. ^i ]
  JitLoopCount class >> call [ ^#(1 2) size ]
  JitLoopCount class >> off: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
]
Eval [
  Lisp swapGlobal: 'stjit-threshold' with: 1000.
  "245 back jumps: below 1000 / 4; 260 and more: translated in the middle of the loop"
  (JitLoopCount short: 245) printNl. (JitLoopCount translated: #short:) printNl.
  (JitLoopCount long: 5000) printNl. (JitLoopCount translated: #long:) printNl.
  (JitLoopCount while: 260) printNl. (JitLoopCount translated: #while:) printNl.
  "the loop of the caller counts for itself only: 900 activations, then 200 more"
  1 to: 900 do: [:i | JitLoopCount call]. (JitLoopCount translated: #call) printNl.
  1 to: 200 do: [:i | JitLoopCount call]. (JitLoopCount translated: #call) printNl.
  "no method JIT: never"
  Lisp swapGlobal: 'stjit-threshold' with: 0.
  (JitLoopCount off: 5000) printNl. (JitLoopCount translated: #off:) printNl.
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value
]
