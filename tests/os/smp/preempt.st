"Preemption between the threads of one processor (epic #81, #90). Six child VMs loop for ever, so
 the three workers of the VM's thread pool (one per other processor) are always busy; the pool's
 monitor shares a processor with one of them, and it is the monitor that wakes a child VM whose
 wait has a deadline. Without preemption that worker never let the monitor run: a child's delay
 or timeout never ended (tests/stl/99-vmworld-nested hung so). Then the threads end with their
 VMs, and tests/os/run.sh checks that their per-thread values were dropped."
Eval [
  | loops w r |
  loops := (1 to: 6) collect: [:i | VmWorld pooled].
  loops do: [:x | x evaluateLater: '[true] whileTrue'].
  w := VmWorld pooled.
  (w evaluate: '(Delay forMilliseconds: 50) wait. 6 * 7') printNl.
  (w evaluate: '| g | g := VmWorld new. [g evaluate: ''[true] whileTrue'' timeoutMs: 200] on: WorldError do: [:e | g state]') printNl.
  r := (1 to: 3) collect: [:i | | v | v := VmWorld pooled. v -> (v evaluateLater: '| s | s := 0. 1 to: 200000 do: [:j | s := s + (j \\ 13)]. s')].
  (r collect: [:a | a value value]) printNl.
  (loops allSatisfy: [:x | x isAlive]) printNl.
  "one long slice (a whole collection at once over 200000 objects: about 0.1 to 1 s) while the
   loops wait for a thread: the monitor takes that worker for stuck and brings a relief thread,
   which leaves once the worker is back, its per-thread values dropped, whatever the speed of
   the machine (otherwise a relief thread came only from slices that happened to be slow)"
  (w evaluate: '| a | a := (1 to: 200000) collect: [:i | Array new: 2]. Smalltalk gcAtOnce. a size') printNl.
  loops do: [:x | x kill].
  r do: [:a | a key kill].
  w kill.
  (loops collect: [:x | x state]) asSet asArray printNl
]
