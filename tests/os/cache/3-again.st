"Native code cache on the disk (#585), the boots after: the same work, its regions served from the
 cache kept in the kernel's area (or compiled again when it is damaged); the files named like a
 cache are still there, never read by the kernel."
Eval [
  | r |
  r := 0. 1 to: 300000 do: [:i | r := r + (i \\ 7)].
  Transcript showCr: r printString.
  Transcript showCr: ((1 to: 20000) inject: 0 into: [:a :b | a + b]) printString.
  Transcript showCr: (1 to: 50) asArray reverse printString.
  Transcript showCr: (Fs exists: '/boot/st-os.native') printString
]
