"unités: 5000 — création et appel de blocs, inject:into:, select:"
Eval [ | b s |
  1 to: 3000 do: [:i | b := [:a | a + i]. b value: 1].
  s := (1 to: 1000) inject: 0 into: [:acc :e | acc + e].
  ((1 to: 1000) select: [:e | e odd]) size ]
