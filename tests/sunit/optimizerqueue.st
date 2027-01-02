"The runtime queue of the adaptive optimizer (opt-sample!, opt-enqueue!): an optimizer version offers
 itself once, when its activation count reaches 8 times the trigger, to be lowered through the IR. A
 full queue (opt-queue-max entries) used to drop it, and the count never met the trigger again: a
 version that stays hot was never lowered (testQueueLowersThroughIrOnlyAVersionThatStaysHot of
 optimizerssa.st at threshold 1, where every method the optimizer and the IR run enters the queue).
 The count of a version is now put back while the queue is full, so it offers itself again at its
 next activation. A method entering the queue for the first time is still dropped by a full queue."
Object subclass: QueuePt [
  | x |
  x [ ^x ]
  setX: ax [ x := ax ]
]
Object subclass: QueueFill [
  target1: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p x]. ^s ]
  target2: p n: n [ | s | s := 1. 1 to: n do: [:i | s := s + p x]. ^s ]
  target3: p n: n [ | s | s := 2. 1 to: n do: [:i | s := s + p x]. ^s ]
]

TestCase subclass: OptimizerQueueTest [
  isTranslated: m [ | j | j := m instVarAt: 12. ^j isInteger and: [j < -1] ]
  "every method left in the runtime queue, which is then empty"
  drainQueue [
    | r x k |
    r := IdentitySet new. k := 0.
    [k < 100000 and: [(x := Optimizer control: nil) notNil]] whileTrue: [r add: x. k := k + 1].
    ^r
  ]
  "the selectors of the 70 filler methods (more than opt-queue-max, 64), compiled fresh: their
   translations are new, with no count yet"
  fillers [ ^(1 to: 70) collect: [:k | ('fill' , k printString , ':') asSymbol] ]
  compileFillers [
    self fillers do: [:sel |
      QueueFill compile: sel , ' n [ | s | s := 0. 1 to: n do: [:i | s := s + (i * 2)]. ^s ]']
  ]
  targets [ ^#(#target1:n: #target2:n: #target3:n:) ]
  "the target methods, profiled and optimized: their versions are linked (no optimizer process: at
   once, not deferred)"
  optimizeTargets: p [
    self targets do: [:sel | | m k |
      m := QueueFill >> sel.
      Optimizer translateSoon: {m}.
      k := 0.
      [m sendProfile isNil and: [k < 30000]] whileTrue: [QueueFill new perform: sel with: p with: 5. k := k + 1].
      5 timesRepeat: [QueueFill new perform: sel with: p with: 5].
      Optimizer forget: m.
      Optimizer optimize: m.
      m optimizedVersion isNil ifFalse: [Optimizer translateSoon: {m optimizedVersion}]]
  ]
  versions [ ^(self targets collect: [:sel | (QueueFill >> sel) optimizedVersion]) select: [:v | v notNil] ]
  testAVersionThatMetAFullQueueEntersItLater [
    <timeout: 120000>
    | wasRunning threshold p versions first second |
    wasRunning := Optimizer isRunning.
    threshold := (Optimizer control: #report) at: 6.
    "no optimizer process: only this test takes methods out of the queue; threshold 1: a translation
     offers itself at its first counted activation, a version at its eighth"
    wasRunning ifTrue: [Optimizer stop].
    Optimizer control: 1.
    p := QueuePt new setX: 3.
    [self compileFillers.
     self optimizeTargets: p.
     versions := self versions.
     (versions notEmpty and: [versions allSatisfy: [:v | self isTranslated: v]]) ifFalse: [^self skip: 'no method JIT or no version'].
     self drainQueue.
     "the fillers fill the queue, then the versions pass their trigger"
     Optimizer translateSoon: (self fillers collect: [:sel | QueueFill >> sel]).
     self fillers do: [:sel | 1 to: 3 do: [:i | QueueFill new perform: sel with: 2]].
     self targets do: [:sel | 1 to: 12 do: [:i | QueueFill new perform: sel with: p with: 2]].
     first := self drainQueue.
     (self expect: (first includes: QueueFill >> #fill1:)) to beTrue.
     (self expect: (versions anySatisfy: [:v | first includes: v])) to beFalse.
     "one more activation, the queue now has room: they enter it (any of them: a translation whose
      counter slot is shared with an older one, opt-hits, could have started past its trigger)"
     self targets do: [:sel | QueueFill new perform: sel with: p with: 2].
     second := self drainQueue.
     (self expect: (versions anySatisfy: [:v | second includes: v])) to beTrue]
      ensure: [
        self drainQueue.
        self targets do: [:sel | Optimizer mirror linkOptimized: nil for: QueueFill >> sel dependencies: #()].
        self fillers do: [:sel | QueueFill removeSelector: sel].
        Optimizer control: threshold.
        wasRunning ifTrue: [Optimizer startFromRuntime: threshold]]
  ]
]
