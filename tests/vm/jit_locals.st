"JIT : plus de 16 locaux (mise à zéro par une boucle), mémoire écrite et relue en largeurs mêlées"
SysModule subclass: VmJitLocals [
  VmJitLocals class >> f: n [
    | a b c d e g h i j k l m o p q r s t u v |
    a := 1. b := 2. c := 3. d := 4. e := 5. g := 6. h := 7. i := 8. j := 9. k := 10.
    l := 11. m := 12. o := 13. p := 14. q := 15. r := 16. s := 17. t := 18. u := 19. v := n.
    ^a + b + c + d + e + g + h + i + j + k + l + m + o + p + q + r + s + t + u + v
  ]
  VmJitLocals class >> main [
    <lisp: 'main!'>
    | x i p |
    x := 0.
    i := 0.
    [i < 50] whileTrue: [x := x + (self f: i). i := i + 1].
    Sys print: x.
    p := Memory heapBase.
    i := 0.
    [i < 8] whileTrue: [Memory at: p + (i * 8) put: i * i. i := i + 1].
    Sys print: (Memory at: p + 56).
    Sys print: (Memory u8At: p + 9).
    Memory u16At: p + 1 put: 65535.
    Sys print: (Memory at: p).
    ^0
  ]
]
