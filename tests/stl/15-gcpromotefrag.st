"Promotion into a fragmented old space at its maximum: free blocks big enough for one young object
 each are not enough when the earlier objects of the same minor collection take them. The heap is
 filled up to its maximum, half of it freed in small pieces, every big free block taken but two
 of almost two young objects; then more young objects than these two blocks take survive a
 collection. The runtime compacts the old space first (gc-promote-blocked-for?) instead of
 stopping on a full heap (trap 2). Sizes come from Smalltalk gcStats"
Eval [ | ym stats pairs seps holes plugs young n c0 big |
  Processor timeSlice: 0.
  Smalltalk gcAtOnce.
  ym := (Smalltalk gcStats at: #edenBytes) // 8.
  "two holes of two young objects but a few bytes between live separators, allocated in the old space"
  seps := Array new: 3.
  holes := Array new: 2.
  seps at: 1 put: (ByteArray new: ym + 64).
  holes at: 1 put: (ByteArray new: 2 * ym - 64).
  seps at: 2 put: (ByteArray new: ym + 64).
  holes at: 2 put: (ByteArray new: 2 * ym - 64).
  seps at: 3 put: (ByteArray new: ym + 64).
  "small live objects up to the maximum of the heap"
  pairs := OrderedCollection new.
  n := 0.
  [stats := Smalltalk gcStats. (stats at: #heapBytes) = (stats at: #heapMaxBytes)] whileFalse: [
    1 to: 256 do: [:i | pairs add: (ByteArray new: 1000)].
    n := n + 1].
  (n > 0) printNl.
  "half of them dead: small free pieces, about half of the heap"
  1 to: pairs size by: 2 do: [:i | pairs at: i put: nil].
  Smalltalk gcAtOnce.
  Smalltalk gcAtOnce.
  "every free block of a young object or more taken (kept live)"
  plugs := OrderedCollection new.
  [big := Smalltalk gcStats at: #oldLargestFreeBytes. big > ym and: [plugs size < 5000]]
    whileTrue: [plugs add: (ByteArray new: big - 24)].
  ((Smalltalk gcStats at: #oldLargestFreeBytes) <= ym) printNl.
  "the two holes free: the only blocks that take a young object. Compactions counted from here: with
   a small eden (ST_GC_YOUNG) the collection that frees them may already need one"
  c0 := Smalltalk gcStats at: #compactions.
  holes := nil.
  Smalltalk gcAtOnce.
  stats := Smalltalk gcStats.
  ((stats at: #heapBytes) = (stats at: #heapMaxBytes)) printNl.
  ((stats at: #oldLargestFreeBytes) >= (2 * ym - 64)) printNl.
  ((stats at: #freeBytes) > (8 * ym)) printNl.
  "six live young objects of young-max bytes: the two holes take two of them"
  young := (1 to: 6) collect: [:i | ByteArray new: ym - 24].
  Smalltalk gcAtOnce.
  young size printNl.
  ((young inject: 0 into: [:a :b | a + b size]) = (6 * (ym - 24))) printNl.
  ((Smalltalk gcStats at: #compactions) > c0) printNl.
  pairs := plugs := seps := young := nil.
  Smalltalk gcAtOnce.
  'done' printNl
]
