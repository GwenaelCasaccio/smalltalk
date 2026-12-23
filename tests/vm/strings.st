"Chaînes : littéraux (adresse des octets UTF-8 terminés par 0), caractères, sorties"
SysModule subclass: VmStrings [
  VmStrings class >> putStr: s [
    | i |
    i := 0.
    [(Memory u8At: s + i) ~= 0] whileTrue: [Sys putChar: (Memory u8At: s + i). i := i + 1].
    ^0
  ]
  VmStrings class >> compare: a with: b [
    | i |
    i := 0.
    [(Memory u8At: a + i) = (Memory u8At: b + i) and: [(Memory u8At: a + i) ~= 0]] whileTrue: [i := i + 1].
    ^(Memory u8At: a + i) - (Memory u8At: b + i)
  ]
  VmStrings class >> upper: c [
    (c >= $a and: [c <= $z]) ifTrue: [^c - 32].
    ^c
  ]
  VmStrings class >> main [
    <lisp: 'main!'>
    | s i |
    self putStr: 'Bonjour !'.
    Sys putChar: 10.
    Sys print: 42.
    Sys putChar: $Z.
    Sys putChar: 10.
    self putStr: 'déjà vu'.
    Sys putChar: 10.
    Sys print: (Memory stringLength: 'hello world').
    Sys print: (self compare: 'abc' with: 'abc').
    Sys print: (self compare: 'a' with: 'b') < 0.
    s := 'aZ!'.
    i := 0.
    [(Memory u8At: s + i) ~= 0] whileTrue: [Sys print: (self upper: (Memory u8At: s + i)). i := i + 1].
    Sys flush.
    ^0
  ]
]
