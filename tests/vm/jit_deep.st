"JIT : récursion profonde (10 000 cadres)"
SysModule subclass: VmJitDeep [
  VmJitDeep class >> f: n [
    n = 0 ifTrue: [^0].
    ^1 + (self f: n - 1)
  ]
  VmJitDeep class >> main [
    <lisp: 'main!'>
    Sys print: (self f: 10000).
    ^0
  ]
]
