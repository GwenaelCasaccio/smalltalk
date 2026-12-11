"unités: 200 — IHM native : un tour = remplir un bouton 80 × 24, tramer 200 × 24, poser une image 16 × 16 et défiler 200 × 100 de 17 lignes dans une image 400 × 300"
Eval [
  | f g |
  f := Form width: 400 height: 300 color: 16rBDBDBD.
  g := Form width: 16 height: 16 color: 16r000000.
  1 to: 200 do: [:i |
    f fill: (Rect x: 10 y: 10 width: 80 height: 24) color: 16rFFFFFF.
    f dither: (Rect x: 0 y: 40 width: 200 height: 24) color: 16r7D8085 color: 16r74777C.
    f draw: g atX: 100 y: 100.
    f scroll: (Rect x: 0 y: 100 width: 200 height: 100) dx: 0 dy: -17]
]
