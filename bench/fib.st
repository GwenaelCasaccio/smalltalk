"unités: 4181 — appels de fib (envois, activations, comparaisons, arithmétique)"
Integer extend [ benchFib [ self < 2 ifTrue: [^self]. ^(self - 1) benchFib + (self - 2) benchFib ] ]
Eval [ 18 benchFib ]
