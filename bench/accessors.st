"unités: 5000 — accesseurs (getter, setter) et méthode ordinaire"
Object subclass: BenchPoint [ | x | x [ ^x ] x: v [ x := v ] bump [ x := x + 1 ] ]
Eval [ | p | p := BenchPoint new. p x: 0. 1 to: 5000 do: [:i | p x: p x + 1. p bump] ]
