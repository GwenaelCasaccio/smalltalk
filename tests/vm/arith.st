"Arithmétique de la VM : récursion, boucles, division tronquée, décalages, opérations bit à bit,
 dépassements rattrapés par les instructions à drapeau (ifOverflow:), bornes des entiers"
SysModule subclass: VmArith [
  VmArith class >> fact: n [
    n <= 1 ifTrue: [^1].
    ^n * (self fact: n - 1)
  ]
  VmArith class >> gcd: a with: b [
    b = 0 ifTrue: [^a].
    ^self gcd: b with: (a rem: b)
  ]
  VmArith class >> collatz: start [
    | n steps |
    n := start.
    steps := 0.
    [n ~= 1] whileTrue: [
      (n rem: 2) = 0 ifTrue: [n := n quo: 2] ifFalse: [n := 3 * n + 1].
      steps := steps + 1].
    ^steps
  ]
  VmArith class >> fib: n [
    n < 2 ifTrue: [^n].
    ^(self fib: n - 1) + (self fib: n - 2)
  ]
  VmArith class >> main [
    <lisp: 'main!'>
    | i s max min |
    Sys print: (self fact: 0). Sys print: (self fact: 5). Sys print: (self fact: 20).
    Sys print: (self gcd: 48 with: 18). Sys print: (self gcd: 17 with: 5). Sys print: (self gcd: 0 with: 9).
    Sys print: (self collatz: 1). Sys print: (self collatz: 6). Sys print: (self collatz: 27).
    i := 0.
    [i < 20] whileTrue: [Sys print: (self fib: i). i := i + 1].
    "division et reste tronqués vers zéro"
    Sys print: (7 quo: 2). Sys print: (-7 quo: 2). Sys print: (7 rem: -2). Sys print: (-7 rem: 2).
    "décalages et opérations bit à bit"
    Sys print: 1 << 62. Sys print: -16 >> 2. Sys print: -16 >>> 60.
    Sys print: (12 bitAnd: 10). Sys print: (12 bitOr: 3). Sys print: (12 bitXor: 9).
    Sys print: 5 negated. Sys print: 0 isZero. Sys print: 3 isZero. Sys print: 0 not.
    "bornes : dépassements rattrapés"
    max := 9223372036854775807.
    min := max negated - 1.
    Sys print: max. Sys print: min.
    Sys print: ((max + 1) ifOverflow: [-1]).
    Sys print: ((min - 1) ifOverflow: [-2]).
    Sys print: ((max * 2) ifOverflow: [-3]).
    Sys print: ((max - 1) ifOverflow: [-4]).
    "comparaisons"
    Sys print: 3 < 4. Sys print: 4 <= 3. Sys print: min < max. Sys print: 5 = 5. Sys print: 5 ~= 5.
    "boucle chaude"
    s := 0.
    1 to: 20000 do: [:k | s := s + (k rem: 7) - (k bitAnd: 3)].
    Sys print: s.
    s := 0.
    10 to: 1 by: -3 do: [:k | s := s * 10 + k].
    Sys print: s.
    ^0
  ]
]
