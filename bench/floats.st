"unités: 1000 — par unité : un point de Mandelbrot (au plus 50 itérations de + - * <= sur des SmallFloat64, épique #654), et une accumulation flottant × entier"
Eval [
  | count acc |
  count := 0. acc := 0.0.
  0 to: 39 do: [:y |
    0 to: 24 do: [:x | | cr ci zr zi tr ti i |
      cr := 2.0 * x / 25.0 - 1.5.
      ci := 2.0 * y / 40.0 - 1.0.
      zr := 0.0. zi := 0.0. tr := 0.0. ti := 0.0. i := 0.
      [i < 50 and: [tr + ti <= 4.0]] whileTrue: [
        zi := 2.0 * zr * zi + ci.
        zr := tr - ti + cr.
        tr := zr * zr.
        ti := zi * zi.
        i := i + 1].
      acc := acc + (0.5 * i) - (0.25 * x).
      i = 50 ifTrue: [count := count + 1]]].
  {count. acc}
]
