"unités: 1000 — par unité : quatre opérations sur des flottants, une multiplication et une division de grands entiers (≈ 40 chiffres), une addition de fractions"
Eval [
  | x big q f |
  x := 0.0. big := 30 factorial. f := 0.
  1 to: 1000 do: [:i |
    x := x * 0.5 + (i asFloat / 3.0) - 1.25.
    q := (big * i) // 7.
    f := f + (1 / (i \\ 13 + 1))].
  {x. q. f}
]
