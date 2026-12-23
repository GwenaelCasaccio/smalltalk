"Code ajouté (CODE_APPEND) puis appelé : élément de démarrage 0 éventuellement une unité de
 remplissage (ajoutée d'abord : l'unité suivante tombe à une autre adresse), 1 l'unité, dont la
 première instruction est l'entrée d'une fonction à un argument ; le test les fait à l'adresse où
 elles seront ajoutées"
SysModule subclass: VmJitAppend [
  Buf := 0.
  Len := 0.
  VmJitAppend class >> item: k [
    Memory u8At: Buf put: $0 + k.
    Len := Sys op: 60 p1: Buf l1: 1 p2: 0 l2: 0.
    Len > 0 ifTrue: [Sys op: 21 p1: Buf l1: Len p2: 0 l2: 0].
    ^Len
  ]
  VmJitAppend class >> run: f with: n [ ^f value: n ]
  VmJitAppend class >> main [
    <lisp: 'main!'>
    | e |
    Buf := Memory heapBase.
    (self item: 0) > 0 ifTrue: [Sys print: (self run: (Sys op: 64 p1: Buf l1: Len p2: 0 l2: 0) with: 41)].
    self item: 1.
    e := Sys op: 64 p1: Buf l1: Len p2: 0 l2: 0.
    Sys print: (self run: e with: 20000).
    ^0
  ]
]
