"Métadonnées de débogage (src/lang/debug.rs) : la VM s'arrête (trap 7) dans leaf, appelée par
 node ; les cadres montrent les paramètres et les locaux"
SysModule subclass: VmFrames [
  VmFrames class >> leaf: a with: b [
    <lisp: 'leaf'>
    <noinline>
    | q |
    q := a + b.
    Sys trap: 7.
    ^q
  ]
  VmFrames class >> node: n [
    <lisp: 'node'>
    <noinline>
    | m |
    m := n * 3.
    ^self leaf: n with: m
  ]
  VmFrames class >> main [
    <lisp: 'main!'>
    Sys print: (self node: 5).
    ^0
  ]
]
