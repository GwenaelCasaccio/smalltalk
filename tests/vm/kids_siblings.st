"avec kids"
"VM enfants : le parent crée a et b (site 0), les relie (VM_LINK, 84 : chacun reçoit le numéro du
 canal vers l'autre) ; a envoie 20 à b par le lien, b répond 22 ; a finit et b le voit (4) ; lien
 d'une VM à elle-même refusé"
SysModule subclass: KidsSiblings [
  KidsSiblings class >> main [
    <lisp: 'main!'>
    | a b p n i pa pb |
    Kids init.
    a := Kids spawn: 0.
    a = 0 ifTrue: [
      p := Kids recvInt: 0.
      Kids sendInt: p value: 20.
      Kids sendInt: 0 value: (Kids recvInt: p).
      ^0].
    b := Kids spawn: 0.
    b = 0 ifTrue: [
      p := Kids recvInt: 0.
      Kids sendInt: p value: 2 + (Kids recvInt: p).
      [((Kids state: p) bitAnd: 1) = 1] whileTrue: [Sys idle: 1000].
      Kids sendInt: 0 value: (Kids state: p).
      ^0].
    Sys print: (Kids op: 84 id: a and: b).
    n := Sys op: 20 p1: 0 l1: 0 p2: 0 l2: 0.
    Sys op: 21 p1: Kids buf l1: n p2: 0 l2: 0.
    i := 0.
    [(Memory u8At: Kids buf + i) ~= 32] whileTrue: [i := i + 1].
    pa := Kids parse: Kids buf count: i.
    pb := Kids parse: Kids buf + i + 1 count: n - i - 1.
    Sys print: pa >= 1099511627776.
    Kids sendInt: a value: pa.
    Kids sendInt: b value: pb.
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: b).
    Sys print: (Kids op: 84 id: a and: a).
    ^0
  ]
]
