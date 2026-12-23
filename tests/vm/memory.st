"Mémoire : allocation dans le tas, octets (crible), mots (tri), listes chaînées, champs typés
 (troncature, lectures signées), copie, remplissage, comparaison, recherche, empreinte, longueur"
SysModule subclass: VmMemory [
  Next := 0.
  VmMemory class >> alloc: n [
    | p |
    Next = 0 ifTrue: [Next := Memory heapBase].
    p := Next.
    Next := Next + (n + 7 bitAnd: -8).
    Memory fill: p words: (n + 7 bitAnd: -8) >> 3 with: 0.
    ^p
  ]
  VmMemory class >> sieve: n [
    | flags i j |
    flags := self alloc: n + 1.
    i := 2.
    [i <= n] whileTrue: [
      (Memory u8At: flags + i) = 0 ifTrue: [
        Sys print: i.
        j := i * i.
        [j <= n] whileTrue: [Memory u8At: flags + j put: 1. j := j + i]].
      i := i + 1]
  ]
  VmMemory class >> sort: a count: n [
    | swapped i t |
    swapped := true.
    [swapped] whileTrue: [
      swapped := false.
      i := 1.
      [i < n] whileTrue: [
        (Memory at: a + (8 * (i - 1))) > (Memory at: a + (8 * i)) ifTrue: [
          t := Memory at: a + (8 * (i - 1)).
          Memory at: a + (8 * (i - 1)) put: (Memory at: a + (8 * i)).
          Memory at: a + (8 * i) put: t.
          swapped := true].
        i := i + 1]]
  ]
  "nœud : [valeur][suivant]"
  VmMemory class >> push: v on: head [
    | n |
    n := self alloc: 16.
    Memory at: n put: v.
    Memory at: n + 8 put: head.
    ^n
  ]
  VmMemory class >> sum: l [
    l = 0 ifTrue: [^0].
    ^(Memory at: l) + (self sum: (Memory at: l + 8))
  ]
  VmMemory class >> reverse: list [
    | l prev next |
    l := list.
    prev := 0.
    [l ~= 0] whileTrue: [next := Memory at: l + 8. Memory at: l + 8 put: prev. prev := l. l := next].
    ^prev
  ]
  VmMemory class >> printList: list [
    | l |
    l := list.
    [l ~= 0] whileTrue: [Sys print: (Memory at: l). l := Memory at: l + 8]
  ]
  VmMemory class >> main [
    <lisp: 'main!'>
    | a l r i b c |
    self sieve: 50.
    a := self alloc: 64.
    i := 0.
    Memory at: a put: 5. Memory at: a + 8 put: 2. Memory at: a + 16 put: 9. Memory at: a + 24 put: 1.
    Memory at: a + 32 put: 5. Memory at: a + 40 put: 6. Memory at: a + 48 put: -3. Memory at: a + 56 put: 0.
    self sort: a count: 8.
    [i < 8] whileTrue: [Sys print: (Memory at: a + (8 * i)). i := i + 1].
    l := self push: 3 on: (self push: 2 on: (self push: 1 on: 0)).
    Sys print: (self sum: l).
    self printList: l.
    self printList: (self reverse: l).
    "enregistrements typés : [tag u8][- ][id i16][score i32], 8 octets"
    r := self alloc: 24.
    i := 0.
    [i < 3] whileTrue: [
      Memory u8At: r + (8 * i) put: 250 + (i * 3).
      Memory i16At: r + (8 * i) + 2 put: i * 1000 - 1000.
      Memory i32At: r + (8 * i) + 4 put: i * -100000.
      i := i + 1].
    i := 0.
    [i < 3] whileTrue: [
      Sys print: (Memory u8At: r + (8 * i)).
      Sys print: (Memory i16At: r + (8 * i) + 2).
      Sys print: (Memory u16At: r + (8 * i) + 2).
      Sys print: (Memory i32At: r + (8 * i) + 4).
      Sys print: (Memory u32At: r + (8 * i) + 4).
      Sys print: (Memory i8At: r + (8 * i)).
      i := i + 1].
    "blocs : copie, remplissage, comparaison, recherche, empreinte, longueur"
    b := self alloc: 32.
    c := self alloc: 32.
    Memory fill: b words: 4 with: 16r4142434445464748.
    Memory copyTo: c from: b count: 32.
    Sys print: (Memory compare: b with: c count: 32).
    Memory u8At: c + 20 put: 0.
    Sys print: (Memory compare: b with: c count: 32) > 0.
    Sys print: (Memory in: b count: 32 find: 'EDC' count: 3).
    Sys print: (Memory in: b count: 32 find: 'xyz' count: 3).
    Sys print: (Memory hash: b count: 32) = (Memory hash: b count: 32).
    Sys print: (Memory stringLength: 'hello world').
    Sys print: (Memory stringLength: c).
    ^0
  ]
]
