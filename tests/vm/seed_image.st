"Fuzz : programme qui écrit son image (op IMAGE_SAVE, 59) ; entrées de départ des cibles image,
 snapshot, instr et interp (tests/fuzz_seeds.rs)"
SysModule subclass: VmSeedImage [
  VmSeedImage class >> f: x [
    <noinline>
    ^x * 2
  ]
  "écrit n en décimal à buf ; rend le nombre de chiffres"
  VmSeedImage class >> decimal: n into: buf [
    | k v t i |
    k := 0.
    v := n.
    [v > 0 or: [k = 0]] whileTrue: [k := k + 1. v := v quo: 10].
    v := n.
    i := k.
    [i > 0] whileTrue: [
      i := i - 1.
      t := v quo: 10.
      Memory u8At: buf + i put: $0 + (v - (t * 10)).
      v := t].
    ^k
  ]
  VmSeedImage class >> main [
    <lisp: 'main!'>
    | v n |
    v := Memory heapBase.
    Sys print: (self f: 21).
    Memory at: v put: 7.
    Memory at: v + 8 put: 3.
    Sys print: (Memory at: v) + (Memory at: v + 8).
    n := self decimal: v + 256 into: v + 64.
    Sys op: 59 p1: v + 64 l1: n p2: 0 l2: 0.
    Sys print: 99.
    ^0
  ]
]
