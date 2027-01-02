"Counted loops in translated code (#760): + and - write their result straight to its register and go
 straight to the send on overflow, and a back jump stores ip-pc and ip-sp only when an interrupt is
 pending. Cost of an empty loop, then the same results as the interpreter at the bounds of the
 SmallIntegers, on floats, with operands that are results of operations, on a deep stack, and
 preempted in the middle of a loop."
Object subclass: JitAddLoop [
  JitAddLoop class >> empty: n [ 1 to: n do: [:i | ]. ^n ]
  JitAddLoop class >> while: n [ | i | i := 0. [i < n] whileTrue: [i := i + 1]. ^i ]
  JitAddLoop class >> up: x [ | s | s := x. 1 to: 6 do: [:i | s := s + 1]. ^s ]
  JitAddLoop class >> down: x [ | s | s := x. 1 to: 6 do: [:i | s := s - 1]. ^s ]
  JitAddLoop class >> chain: x with: y [ | s | s := 0. 1 to: 3 do: [:i | s := ((x + y) - (y - x)) + (s - (x + i))]. ^s ]
  JitAddLoop class >> deep: x [ | s | s := 0.
    1 to: 3 do: [:i | s := x + (1 + (2 + (3 + (4 + (5 + (6 + (7 + (8 + (9 + (10 + (11 + (12 + (13 + (14 + (15 + (16 + (17 + (x - (i - 1)))))))))))))))))))].
    ^s ]
  JitAddLoop class >> costOf: aBlock [ | t | t := Fs sys: 74 a: '' b: nil. aBlock value. ^(Fs sys: 74 a: '' b: nil) - t ]
  JitAddLoop class >> results [ | max min |
    max := SmallInteger maxVal. min := SmallInteger minVal.
    ^(OrderedCollection new
      add: (self up: max - 6); add: (self up: max - 3); add: (self up: max); add: (self up: -3);
      add: (self down: min + 6); add: (self down: min + 3); add: (self down: min); add: (self down: 3);
      add: (self up: 1.5); add: (self down: 1/2); add: (self up: (2 raisedTo: 70));
      add: (self chain: max with: 1); add: (self chain: min with: max); add: (self chain: 7 with: 9);
      add: (self chain: 2.5 with: 1);
      add: (self deep: 5); add: (self deep: max - 20); add: (self deep: 0.5);
      yourself) asArray ]
]
Eval [
  | interpreted c1 c2 other done |
  Lisp swapGlobal: 'stjit-threshold' with: 0.
  interpreted := JitAddLoop results.
  interpreted do: [:r | r printNl].
  Lisp swapGlobal: 'stjit-threshold' with: 1.
  #(#empty: #while: #up: #down: #chain:with: #deep:) do: [:s | JitAddLoop class compile: (JitAddLoop class >> s) source].
  3 timesRepeat: [JitAddLoop results. JitAddLoop empty: 5. JitAddLoop while: 5].
  (#(#empty: #while: #up: #down: #chain:with: #deep:) allSatisfy: [:s | | j | j := (JitAddLoop class >> s) instVarAt: 12. j isInteger and: [j < -1]]) printNl.
  (JitAddLoop results = interpreted) printNl.
  "VM instructions per turn: 41 before, 31 after (the interpreter: about 360)"
  #(#empty: #while:) do: [:s |
    c1 := JitAddLoop costOf: [JitAddLoop perform: s with: 1000].
    c2 := JitAddLoop costOf: [JitAddLoop perform: s with: 3000].
    (c2 - c1) // 2000 < 34 ifTrue: [#cheap printNl] ifFalse: [((c2 - c1) // 2000) printNl]].
  "another process of the same priority runs while a translated loop turns, and the loop ends right"
  done := 0.
  other := [20 timesRepeat: [done := done + 1. Processor yield]] newProcess.
  other resume.
  (JitAddLoop while: 300000) printNl.
  (done > 0) printNl.
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value
]
