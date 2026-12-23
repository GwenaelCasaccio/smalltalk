"avec kids"
"VM enfants : options du site 0 (nospawn, nonative) : l'enfant essaie un fork au site 1 et
 rend le résultat (-1 refusé)"
SysModule subclass: KidsNospawn [
  KidsNospawn class >> main [
    <lisp: 'main!'>
    | id |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifTrue: [Kids sendInt: 0 value: (Kids spawn: 1)] ifFalse: [Sys print: (Kids recvInt: id)].
    ^0
  ]
]
