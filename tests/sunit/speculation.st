"Research track #96 (epic #93), first prototype: a throwaway copy of the running system.
 SpeculativeWorld forks the host VM with the opt-in VM_SPAWN word cow: the memory is shared in
 copy-on-write, and the base is brought up to date in place between two copies, so creating one costs
 the pages written since the previous copy, not the heap (docs/journal/recherche/piste-96-execution-speculative.md).
 The prototype stays here, outside the kernel, until the track is validated."
Object subclass: SpeculativeWorld [
  | world |
  "a copy of the system as it is now; the caller kills it (discard)"
  SpeculativeWorld class >> fork [ ^self basicNew setWorld: (VmWorld spawn: 'cow') ]
  "aString evaluated in a throwaway copy: its value (copied back), the copy discarded"
  SpeculativeWorld class >> try: aString [
    | w |
    w := self fork.
    ^[w evaluate: aString] ensure: [w discard]
  ]
  setWorld: aVmWorld [ world := aVmWorld ]
  evaluate: aString [ ^world evaluate: aString ]
  discard [ world kill ]
]

TestCase subclass: SpeculationTest [
  SpeculationTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ Smalltalk at: #SpeculationProbe put: (Array with: 1 with: 'host' with: (1 to: 100) asArray) ]
  tearDown [ (Smalltalk includesKey: #SpeculationProbe) ifTrue: [Smalltalk removeKey: #SpeculationProbe] ]
  "the copy starts from the host state of the moment"
  testSeesTheHostState [
    (self expect: (SpeculativeWorld try: '((Smalltalk at: #SpeculationProbe) at: 3) inject: 0 into: [:a :b | a + b]')) to equal: 5050.
    (self expect: (SpeculativeWorld try: '(Smalltalk at: #SpeculationProbe) at: 2')) to equal: 'host'
  ]
  "what the copy writes stays in the copy"
  testHostIsUnchanged [
    | w |
    w := SpeculativeWorld fork.
    [(self expect: (w evaluate: '(Smalltalk at: #SpeculationProbe) at: 1 put: 99. (Smalltalk at: #SpeculationProbe) at: 1')) to equal: 99.
     (self expect: (w evaluate: '(Smalltalk at: #SpeculationProbe) at: 1')) to equal: 99] ensure: [w discard].
    (self expect: ((Smalltalk at: #SpeculationProbe) at: 1)) to equal: 1
  ]
  "copies made one after the other, the host writing in between (the base is refreshed in place when
   no copy maps it any more): each sees the host as it was when it was made"
  testSuccessiveCopiesSeeTheLatestHostState [
    1 to: 5 do: [:k |
      (Smalltalk at: #SpeculationProbe) at: 1 put: k.
      (Smalltalk at: #SpeculationProbe) at: 3 put: ((1 to: 1000 * k) collect: [:i | i printString]).
      (self expect: (SpeculativeWorld try: '((Smalltalk at: #SpeculationProbe) at: 1) * 100000 + ((Smalltalk at: #SpeculationProbe) at: 3) size')) to equal: k * 100000 + (1000 * k)]
  ]
  "two copies alive at once: each its own memory, the host unchanged"
  testTwoCopiesAtOnce [
    | a b |
    a := SpeculativeWorld fork.
    (Smalltalk at: #SpeculationProbe) at: 1 put: 2.
    b := SpeculativeWorld fork.
    [a evaluate: '(Smalltalk at: #SpeculationProbe) at: 2 put: ''a''. 0'.
     (self expect: (a evaluate: '(Smalltalk at: #SpeculationProbe) at: 1')) to equal: 1.
     (self expect: (b evaluate: '(Smalltalk at: #SpeculationProbe) at: 1')) to equal: 2.
     (self expect: (b evaluate: '(Smalltalk at: #SpeculationProbe) at: 2')) to equal: 'host'.
     (self expect: (a evaluate: '(Smalltalk at: #SpeculationProbe) at: 2')) to equal: 'a'] ensure: [a discard. b discard].
    (self expect: ((Smalltalk at: #SpeculationProbe) at: 2)) to equal: 'host'
  ]
  "the same action gives the same value in a copy-on-write copy and in a copy of the zones"
  testSameResultAsAZoneCopy [
    | src w z |
    src := '| d | d := Dictionary new. 1 to: 300 do: [:i | d at: i put: i * i]. Smalltalk gcAtOnce. (d at: 17) + ((Smalltalk at: #SpeculationProbe) at: 3) size'.
    w := VmWorld new.
    z := [w evaluate: src] ensure: [w kill].
    (self expect: (SpeculativeWorld try: src)) to equal: z.
    (self expect: z) to equal: 389
  ]
]
