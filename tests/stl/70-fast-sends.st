"Sends and returns run on the registers of the interpreter (#694, epic #702): quick methods, getters,
 arguments, primitives found in the method cache, thisContext and sender chains, non-local return,
 ensure: unwinding, and a process switched at a send or a return of a recursion without a loop"

Object subclass: FastSendProbe [
  | a stop |
  a [ ^a ]
  a: x [ a := x ]
  me [ ^self ]
  body [ self ]
  add: x to: y [ ^x + y ]
  add: x to: y to: z [ | t | t := x + y. ^t + z ]
  size [ ^42 ]
  callerOf: n [ n = 0 ifTrue: [^thisContext sender method selector]. ^self callerOf: n - 1 ]
  depth: n [ ^n = 0 ifTrue: [0] ifFalse: [1 + (self depth: n - 1)] ]
  home [ #(1 2 3) do: [:x | x = 2 ifTrue: [^x * 10]]. ^0 ]
  guarded: log [ ^[self add: 1 to: 2] ensure: [log add: #ensured] ]
  stop [ stop := true ]
  spin: n [ stop == true ifTrue: [^n]. ^self spinMore: n + 1 ]
  spinMore: n [ ^self spin: n ]
]

Eval [
  | p log n |
  p := FastSendProbe new.
  p a: 7.
  p a printNl.
  (p me == p) printNl.
  (p body == p) printNl.
  (p add: 3 to: 4) printNl.
  (p add: 1 to: 2 to: 3) printNl.
  p size printNl.
  (p callerOf: 5) printNl.
  (p depth: 2000) printNl.
  p home printNl.
  log := OrderedCollection new.
  (p guarded: log) printNl.
  log asArray printNl.
  (Array with: 1 with: 2) size printNl.
  (SmallInteger maxVal - 1 + 1) = SmallInteger maxVal
    ifTrue: ['maxVal' printNl].
  "a recursion of sends and returns only, without a back jump, is still preempted: the timer wakes
   the higher priority process, which stops it"
  [(Delay forMilliseconds: 2) wait. p stop] forkAt: Processor userInterruptPriority.
  n := p spin: 0.
  (n > 0) printNl
]
