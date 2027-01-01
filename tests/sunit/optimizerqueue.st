"The runtime queue of the adaptive optimizer (opt-sample!, opt-enqueue!): a translation offers itself
 once, when its activation count reaches its trigger. A full queue (opt-queue-max entries) used to drop
 it, and the count never met the trigger again: a hot method, or an optimizer version that stays hot,
 was never optimized or lowered (testQueueLowersThroughIrOnlyAVersionThatStaysHot of optimizerssa.st
 at threshold 1, where every method the optimizer and the IR run enters the queue). The count is now
 put back while the queue is full, so the method offers itself again at its next activation."
Object subclass: QueueFill [
  target1: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  target2: n [ | s | s := 1. 1 to: n do: [:i | s := s + i]. ^s ]
  target3: n [ | s | s := 2. 1 to: n do: [:i | s := s + i]. ^s ]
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
  "translated at their next call (Optimizer translateSoon:), then called until their count passed the
   trigger (one activation at threshold 1)"
  runHot: selectors [
    Optimizer translateSoon: (selectors collect: [:sel | QueueFill >> sel]).
    selectors do: [:sel | 1 to: 3 do: [:i | QueueFill new perform: sel with: 2]]
  ]
  testAMethodThatMetAFullQueueEntersItLater [
    <timeout: 120000>
    | wasRunning threshold targets first second |
    wasRunning := Optimizer isRunning.
    threshold := (Optimizer control: #report) at: 6.
    targets := #(#target1: #target2: #target3:).
    "no optimizer process: only this test takes methods out of the queue; threshold 1: a translation
     offers itself at its first counted activation"
    wasRunning ifTrue: [Optimizer stop].
    Optimizer control: 1.
    [self compileFillers.
     self drainQueue.
     self runHot: self fillers.
     self runHot: targets.
     (targets allSatisfy: [:sel | self isTranslated: QueueFill >> sel]) ifFalse: [^self skip: 'no method JIT'].
     "the queue was full when the targets passed their trigger: not in it"
     first := self drainQueue.
     (self expect: (first includes: QueueFill >> #fill1:)) to beTrue.
     (self expect: (targets anySatisfy: [:sel | first includes: QueueFill >> sel])) to beFalse.
     "one more activation, the queue now has room: they enter it (any of them: a translation whose
      counter slot is shared with an older one, opt-hits, could have started past its trigger)"
     targets do: [:sel | QueueFill new perform: sel with: 2].
     second := self drainQueue.
     (self expect: (targets anySatisfy: [:sel | second includes: QueueFill >> sel])) to beTrue]
      ensure: [
        self drainQueue.
        self fillers do: [:sel | QueueFill removeSelector: sel].
        Optimizer control: threshold.
        wasRunning ifTrue: [Optimizer startFromRuntime: threshold]]
  ]
]
