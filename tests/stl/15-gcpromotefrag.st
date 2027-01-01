"Promotion into a fragmented old space at its maximum: free blocks big enough for one young object
 each are not enough when the earlier objects of the same minor collection take them. The heap is
 filled up to its maximum, half of it freed in pieces of a bit less than half a young object; two
 holes of a bit more than one young object are freed between live separators, and every bigger free
 block is taken. Then more young objects than these two holes take survive a collection. The runtime
 compacts the old space first (gc-promote-blocked-for?) instead of stopping on a full heap (trap 2).
 Sizes come from Smalltalk gcStats"
Eval [ | ym hole stats pairs seps holes plugs k young n c0 c1 big |
  Processor timeSlice: 0.
  Smalltalk gcAtOnce.
  ym := (Smalltalk gcStats at: #edenBytes) // 8.
  "a free block of hole bytes takes one young object of ym bytes, not two"
  hole := ym + 1024.
  "allocated first: a growing collection would make young arrays bigger than the free pieces made
   below, which the minor collections must then compact to promote (the GC's own rule)"
  plugs := Array new: 5000.
  "the two holes between live separators, allocated in the old space (24 bytes of header)"
  seps := Array new: 3.
  holes := Array new: 2.
  seps at: 1 put: (ByteArray new: ym + 64).
  holes at: 1 put: (ByteArray new: hole - 24).
  seps at: 2 put: (ByteArray new: ym + 64).
  holes at: 2 put: (ByteArray new: hole - 24).
  seps at: 3 put: (ByteArray new: ym + 64).
  "live objects of a bit less than half a young object up to the maximum of the heap, about 1 MB at a
   time: once one in two is dead, two free pieces side by side take no young object of ym bytes (the
   promotion order need not alternate live and dead ones; three side by side make a block bigger than
   a hole, which the plugs below take), but they take small young objects well (pieces of 1 KB made
   every minor collection compact at the maximum, any small young object leaving them too little room
   for sure)"
  pairs := OrderedCollection new.
  n := 0.
  [stats := Smalltalk gcStats. (stats at: #heapBytes) = (stats at: #heapMaxBytes)] whileFalse: [
    1 to: (1048576 // (ym // 2) max: 1) do: [:i | pairs add: (ByteArray new: ym // 2 - 88)].
    n := n + 1].
  (n > 0) printNl.
  "half of them dead: free pieces of half a young object, about half of the heap; the holes free too,
   before the plugs: with no free block of a young object left, the GC would rightly compact the
   fragmented old space at its next slow allocation check (gc-fragmented?)"
  1 to: pairs size by: 2 do: [:i | pairs at: i put: nil].
  holes := nil.
  Smalltalk gcAtOnce.
  Smalltalk gcAtOnce.
  "every free block bigger than a hole taken (kept live), with no compaction from here on, which would
   undo the fragmentation"
  c1 := Smalltalk gcStats at: #compactions.
  k := 0.
  [big := Smalltalk gcStats at: #oldLargestFreeBytes. big > hole and: [k < plugs size]]
    whileTrue: [k := k + 1. plugs at: k put: (ByteArray new: big - 24)].
  stats := Smalltalk gcStats.
  ((stats at: #oldLargestFreeBytes) = hole) printNl.
  ((stats at: #heapBytes) = (stats at: #heapMaxBytes)) printNl.
  ((stats at: #compactions) = c1) printNl.
  ((stats at: #freeBytes) > (8 * ym)) printNl.
  "six live young objects of young-max bytes: the two holes take two of them"
  c0 := stats at: #compactions.
  young := (1 to: 6) collect: [:i | ByteArray new: ym - 24].
  Smalltalk gcAtOnce.
  young size printNl.
  ((young inject: 0 into: [:a :b | a + b size]) = (6 * (ym - 24))) printNl.
  ((Smalltalk gcStats at: #compactions) > c0) printNl.
  pairs := plugs := seps := young := nil.
  Smalltalk gcAtOnce.
  'done' printNl
]
