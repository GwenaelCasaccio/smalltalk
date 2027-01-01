"A vat's turn loop (Vat>>runTurns) drops a turn's block once it has run. Kept while the loop
 waits for the next turn, the block held everything it reached: a light vat stopped for heap
 exhaustion enqueues [self terminateOwnProcesses] in the host's vat, and that block's contexts
 kept the stopped vat's whole stack (a 97 MB endless recursion in 88-vatmemory) alive until the
 host's next turn."
Object subclass: TurnBlockHelper [
  "a turn of the host's vat that captures an object nothing else holds (created in a method: no
   reference stays on the stack of the do-it); answers a weak reference to it"
  TurnBlockHelper class >> enqueueHolding: done [
    | big |
    big := Array new: 1000.
    Vat local enqueue: [big size. done signal].
    ^WeakRef on: big
  ]
]
Eval [
  | done w |
  done := Semaphore new.
  w := TurnBlockHelper enqueueHolding: done.
  done wait.
  "the turn has run; the host's vat now waits for the next one"
  (Delay forMilliseconds: 10) wait.
  Smalltalk gcAtOnce. Smalltalk gcAtOnce.
  w isAlive printNl.
  "the vat still runs turns"
  done := Semaphore new.
  Vat local enqueue: [done signal].
  done wait.
  #done printNl
]
