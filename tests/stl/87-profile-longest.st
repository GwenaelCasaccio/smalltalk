"Profileur : coût maximal d'un seul appel de chaque primitive (longestPrimitives, section du
 rapport) ; un grand appel unique domine de nombreux petits"
Eval [ | r lp big text |
  r := Profiler spyOn: [
      | a x |
      1 to: 200 do: [:i | a := Array new: 10].
      x := (1 bitShift: 2400) - 1 // 3. x * x.
      a size]
    period: 5000.
  r value printNl.
  lp := r longestPrimitives.
  "trié par plus long appel décroissant"
  ((1 to: lp size - 1) allSatisfy: [:i | (lp at: i) value >= (lp at: i + 1) value]) printNl.
  "200 petits new: et une grande multiplication : le grand appel vient en tête, et le maximum
   de new: est celui d'un appel, pas la somme des 200"
  big := lp first.
  big key printNl.
  (big value > 20000) printNl.
  ((lp detect: [:a | a key = 'Class>>basicNew:']) value < 5000) printNl.
  text := r reportString.
  ((text indexOfSubstring: 'Primitives les plus longues') > 0) printNl.
  "sans comptes exacts : ni arcs ni maxima"
  r := Profiler spyOn: [(1 to: 1000) inject: 0 into: [:x :y | x + y]] period: 5000 counts: false.
  r longestPrimitives isEmpty printNl.
  ((r reportString indexOfSubstring: 'Primitives les plus longues') = 0) printNl
]
