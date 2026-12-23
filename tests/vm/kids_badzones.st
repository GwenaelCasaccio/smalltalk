"avec kids"
"VM enfants : textes de fork refusés (EINVAL) : vide, une zone, zone hors de la mémoire, limite
 illisible, deux placements"
SysModule subclass: KidsBadzones [
  KidsBadzones class >> main [
    <lisp: 'main!'>
    Kids init.
    Sys print: (Kids op: 76 text: '').
    Sys print: (Kids op: 76 text: '10').
    Sys print: (Kids op: 76 text: '999999999999 0').
    Sys print: (Kids op: 76 text: 'limit=x 0 0').
    Sys print: (Kids op: 76 text: 'pool det 0 0').
    ^0
  ]
]
