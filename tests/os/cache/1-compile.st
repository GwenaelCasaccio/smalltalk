"Native code cache on the disk (#585), first boot on a blank disk without the shipped cache: the
 regions compiled here are written to the kernel's area of the disk at power-off."
Eval [
  | r |
  r := 0. 1 to: 300000 do: [:i | r := r + (i \\ 7)].
  Transcript showCr: r printString.
  Transcript showCr: ((1 to: 20000) inject: 0 into: [:a :b | a + b]) printString.
  Transcript showCr: (1 to: 50) asArray reverse printString
]
