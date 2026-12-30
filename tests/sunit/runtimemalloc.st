"The malloc of the runtime (SysRtBase, 99-xsystemzruntime.st) joins a freed block with its free
 neighbours and gives a free block that reaches heap-ptr back to it, so that freeing does not cut the
 runtime memory into pieces too small for a later large block. Each scenario runs in one body of the
 system dialect (SysCompiler evaluate:, nothing else runs meanwhile) and answers 0 when it holds,
 another number naming what failed; malloc-verify walks every block and checks the invariants."
TestCase subclass: RuntimeMallocTest [
  run: aString [ ^SysCompiler evaluate: aString ]
  "a, b and c: three blocks of 1000 bytes that follow each other (the blocks that do not are kept)"
  adjacent [
    ^'| a b c d e t h tries | tries := 0. a := 0. b := 0. c := 0. d := 0. e := 0. t := 0. h := 0.
      [a := Lisp call: ''malloc'' with: 1000. b := Lisp call: ''malloc'' with: 1000. c := Lisp call: ''malloc'' with: 1000.
       (b = (a + 1008) and: [c = (b + 1008)]) or: [tries > 100]] whileFalse: [tries := tries + 1].
      tries > 100 ifTrue: [^99]. '
  ]
  testHeapIsConsistent [
    (self expect: (self run: '^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testFreedNeighboursAreJoined [
    (self expect: (self run: self adjacent , '
      Lisp call: ''free'' with: a. Lisp call: ''free'' with: b.
      (Lisp call: ''malloc-verify'') = 0 ifFalse: [^1].
      d := Lisp call: ''malloc'' with: 2008.
      d = a ifFalse: [^2].
      Lisp call: ''free'' with: d. Lisp call: ''free'' with: c.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testFreedBlockJoinsTheOneBefore [
    (self expect: (self run: self adjacent , '
      Lisp call: ''free'' with: b. Lisp call: ''free'' with: a.
      d := Lisp call: ''malloc'' with: 2008.
      d = a ifFalse: [^1].
      Lisp call: ''free'' with: d. Lisp call: ''free'' with: c.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testThreeBlocksBecomeOne [
    (self expect: (self run: self adjacent , '
      e := Lisp call: ''malloc'' with: 1000.
      Lisp call: ''free'' with: a. Lisp call: ''free'' with: c. Lisp call: ''free'' with: b.
      (Lisp call: ''malloc-verify'') = 0 ifFalse: [^1].
      d := Lisp call: ''malloc'' with: 3016.
      d = a ifFalse: [^2].
      Lisp call: ''free'' with: d. Lisp call: ''free'' with: e.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testJoinedBlockIsSplitAgain [
    (self expect: (self run: self adjacent , '
      Lisp call: ''free'' with: a. Lisp call: ''free'' with: b.
      d := Lisp call: ''malloc'' with: 1000.
      e := Lisp call: ''malloc'' with: 1000.
      (d = a and: [e = b]) ifFalse: [^1].
      Lisp call: ''free'' with: d. Lisp call: ''free'' with: e. Lisp call: ''free'' with: c.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  "(a block larger than all the free ones together comes from heap-ptr)"
  testLastBlockGoesBackToHeapPtr [
    (self expect: (self run: '| t n |
      n := ((Lisp call: ''mfree-total'') + 300000) bitAnd: -8.
      t := Lisp call: ''malloc'' with: n.
      (t + n) = (Lisp at: ''heap-ptr'') ifFalse: [^1].
      Lisp call: ''free'' with: t.
      (Lisp at: ''heap-ptr'') <= (t - 8) ifFalse: [^2].
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testFreeNeighbourGoesBackToHeapPtrToo [
    (self expect: (self run: '| a b n |
      n := ((Lisp call: ''mfree-total'') + 300000) bitAnd: -8.
      a := Lisp call: ''malloc'' with: n.
      b := Lisp call: ''malloc'' with: n.
      b = ((a + n) + 8) ifFalse: [^1].
      (b + n) = (Lisp at: ''heap-ptr'') ifFalse: [^2].
      Lisp call: ''free'' with: a.
      (Lisp call: ''malloc-verify'') = 0 ifFalse: [^3].
      Lisp call: ''free'' with: b.
      (Lisp at: ''heap-ptr'') <= (a - 8) ifFalse: [^4].
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testMemoryIsZeroed [
    (self expect: (self run: self adjacent , '
      Memory at: a put: 77. Memory at: a + 992 put: 78. Memory at: b put: 79.
      Lisp call: ''free'' with: a. Lisp call: ''free'' with: b.
      d := Lisp call: ''malloc'' with: 2008.
      d = a ifFalse: [^1].
      ((Memory at: d) = 0 and: [(Memory at: d + 992) = 0 and: [(Memory at: d + 1000) = 0 and: [(Memory at: d + 1008) = 0]]]) ifFalse: [^2].
      t := Lisp call: ''malloc'' with: 300000.
      Memory at: t + 299992 put: 5.
      Lisp call: ''free'' with: t.
      t := Lisp call: ''malloc'' with: 300000.
      (Memory at: t + 299992) = 0 ifFalse: [^3].
      Lisp call: ''free'' with: t. Lisp call: ''free'' with: d. Lisp call: ''free'' with: c.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testSecondFreeIsIgnored [
    (self expect: (self run: self adjacent , '
      Lisp call: ''free'' with: a.
      t := Lisp call: ''mfree-total''.
      Lisp call: ''free'' with: a.
      (Lisp call: ''mfree-total'') = t ifFalse: [^1].
      Lisp call: ''free'' with: 0.
      Lisp call: ''free'' with: b. Lisp call: ''free'' with: c.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  "a pointer that is not a block of malloc (inside a block, outside the blocks) is left alone"
  testForeignPointerIsIgnored [
    (self expect: (self run: self adjacent , '
      t := Lisp at: ''SysRtBase.MfreeForeign''.
      h := Lisp call: ''mfree-total''.
      Lisp call: ''free'' with: a + 16.
      Lisp call: ''free'' with: 8.
      Lisp call: ''free'' with: (Lisp at: ''heap-ptr'') + 64.
      (Lisp at: ''SysRtBase.MfreeForeign'') = (t + 3) ifFalse: [^1].
      (Lisp call: ''mfree-total'') = h ifFalse: [^2].
      Lisp call: ''free'' with: a. Lisp call: ''free'' with: b. Lisp call: ''free'' with: c.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  testSmallestBlockHoldsTheLinks [
    (self expect: (self run: '| p q |
      p := Lisp call: ''malloc'' with: 1.
      ((Memory at: p - 8) bitAnd: -8) >= 24 ifFalse: [^1].
      q := Lisp call: ''malloc'' with: 0.
      ((Memory at: q - 8) bitAnd: -8) >= 24 ifFalse: [^2].
      Lisp call: ''free'' with: p. Lisp call: ''free'' with: q.
      ^Lisp call: ''malloc-verify''')) to equal: 0
  ]
  "the regression: blocks of many sizes, a large one among them, allocated and freed in turn do not
   make the runtime memory grow (before the joins, each round left the large block cut into pieces)"
  testRoundsOfMixedSizesDoNotGrow [
    (self expect: (self run: '| k i p v h0 h1 |
      v := Lisp call: ''xmalloc'' with: 8 * 64.
      k := 0. h0 := 0.
      [k < 60] whileTrue: [
        i := 0.
        [i < 64] whileTrue: [Memory at: v + (8 * i) put: (Lisp call: ''malloc'' with: ((i * 7919) rem: 20000) + ((i rem: 16) = 0 ifTrue: [1300000] ifFalse: [8])). i := i + 1].
        i := 0.
        [i < 64] whileTrue: [Lisp call: ''free'' with: (Memory at: v + (8 * (((i * 37) + k) rem: 64))). i := i + 1].
        k = 5 ifTrue: [h0 := Lisp at: ''heap-ptr''].
        k := k + 1].
      h1 := Lisp at: ''heap-ptr''.
      Lisp call: ''free'' with: v.
      (Lisp call: ''malloc-verify'') = 0 ifFalse: [^1].
      h1 <= (h0 + 65536) ifFalse: [^2].
      ^0')) to equal: 0
  ]
]
