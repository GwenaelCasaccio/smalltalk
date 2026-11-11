"unités: 3000 — Dictionary at:put: puis at: (1000 SmallIntegers, 500 chaînes, 500 symboles), Set add: / includes: (1000)"
Eval [ | d s n |
  d := Dictionary new.
  1 to: 1000 do: [:i | d at: i put: i].
  1 to: 1000 do: [:i | n := d at: i].
  1 to: 500 do: [:i | d at: i printString put: i].
  1 to: 500 do: [:i | d at: #abc put: i].
  s := Set new.
  1 to: 1000 do: [:i | s add: i].
  1 to: 1000 do: [:i | s includes: i] ]
