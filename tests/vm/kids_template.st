"avec kids"
"VM enfants : un modèle (site 0) prépare une valeur puis attend ; deux copies (options de
 l'élément 1, from= s'il manque) répondent chacune depuis le même état ; copie d'une VM inconnue
 (-3)"
SysModule subclass: KidsTemplate [
  Base := 0.
  KidsTemplate class >> main [
    <lisp: 'main!'>
    | id a b |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifTrue: [
      Base := 1000.
      Kids sendInt: 0 value: 1.
      Kids sendInt: 0 value: Base + (Kids recvInt: 0).
      ^0].
    Kids recvInt: id.
    [((Kids state: id) bitAnd: 2) = 0] whileTrue: [Sys idle: 1000].
    a := Kids spawnFrom: id site: 1.
    b := Kids spawnFrom: id site: 1.
    Kids sendInt: a value: 1.
    Kids sendInt: b value: 2.
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: b).
    Sys print: (Kids spawnFrom: 99 site: 1).
    ^0
  ]
]
