"Sends and returns of translated code (#713, epic #702): with the method JIT at threshold 1, the
 probes of 70-fast-sends run translated, so their sends take stjit-send!'s fast path (inline cache hit,
 free-list context, translated callee called directly, primitives and quick methods answered in place)
 and their returns stjit-return!'s (returnFast:ctx: to a translated sender): quick methods, getters,
 setters, constants, arguments, primitives, thisContext and sender chains, a recursion deeper than the
 nesting limit, non-local return, ensure:, a process switched in a recursion without a loop, and the
 cost of a send and return, well below what it was before #713. Since #756 the translation tests the cache inline,
 answers ^self and getters in place, gives the other hits to stjit-send-hit! and returns to a
 translated sender inline when no interrupt is pending: the same probes go through them, an old
 receiver keeps the young values its setter stores (write barrier), and the cost bounds are below
 those of #713"

Object subclass: FastJitProbe [
  | a stop |
  a [ ^a ]
  a: x [ a := x ]
  me [ ^self ]
  body [ | t | t := self ]
  add: x to: y [ ^x + y ]
  add: x to: y to: z [ | t | t := x + y. ^t + z ]
  size [ ^42 ]
  none [ ^nil ]
  yes [ ^true ]
  no [ ^false ]
  word [ ^#lit ]
  callerOf: n [ n = 0 ifTrue: [^thisContext sender method selector]. ^self callerOf: n - 1 ]
  depth: n [ ^n = 0 ifTrue: [0] ifFalse: [1 + (self depth: n - 1)] ]
  home [ #(1 2 3) do: [:x | x = 2 ifTrue: [^x * 10]]. ^0 ]
  guarded: log [ ^[self add: 1 to: 2] ensure: [log add: #ensured] ]
  stop [ stop := true ]
  spin: n [ stop == true ifTrue: [^n]. ^self spinMore: n + 1 ]
  spinMore: n [ ^self spin: n ]
  sends: n [ 1 to: n do: [:i | self body] ]
  quicks: n [ 1 to: n do: [:i | self me] ]
  "VM instructions per iteration of the loop of selector, translated"
  costOf: selector [
    | c0 c1 c2 |
    3 timesRepeat: [self perform: selector with: 2000].
    c0 := Fs sys: 74 a: '' b: nil.
    self perform: selector with: 1000.
    c1 := Fs sys: 74 a: '' b: nil.
    self perform: selector with: 2000.
    c2 := Fs sys: 74 a: '' b: nil.
    ^(c2 - c1) - (c1 - c0) // 1000
  ]
  fill: n [ 1 to: n do: [:i | self a: (Array new: 3)] ]
  all [
    | log |
    log := OrderedCollection new.
    self a: 7.
    ^{self a. self me == self. self body == self. self add: 3 to: 4. self add: 1 to: 2 to: 3. self size.
      self none. self yes. self no. self word. (self a: 8) == self. self a.
      self callerOf: 5. self depth: 2000. self home. self guarded: log. log asArray. (Array with: 1 with: 2) size}
  ]
]

Eval [
  | p n |
  Lisp swapGlobal: 'stjit-threshold' with: 1.
  p := FastJitProbe new.
  "the first run translates, the others run translated"
  3 timesRepeat: [p all printNl].
  [(Delay forMilliseconds: 2) wait. p stop] forkAt: Processor userInterruptPriority.
  n := p spin: 0.
  "(the stop flag comes from a higher-priority process woken by its Delay: about 80 spins)"
  (n > 0 and: [n < 200]) printNl.
  "an activation and its return, then a ^self, loop included: 653 and 245 before #756, about 595 and
   126 after"
  ((p costOf: #sends:) < 625) printNl.
  ((p costOf: #quicks:) < 180) printNl.
  "an old receiver, young values stored by the setter, then collections"
  Smalltalk gcAtOnce. Smalltalk gcAtOnce.
  p fill: 5000. Smalltalk gc. Smalltalk gc.
  p a size printNl.
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value
]
