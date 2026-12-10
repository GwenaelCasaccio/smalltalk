"unités: 10 — IHM native : un tour = rastériser les glyphes de « Monolithe » (TeX Gyre Heros, CFF, 13 px, fonte neuve) et poser la ligne (cache de ligne)"
Eval [
  | face f |
  face := Fonts face: #sans.
  f := Form width: 200 height: 24 color: 16rE6E6E1.
  1 to: 10 do: [:i | (Font face: face size: 13) draw: 'Monolithe' on: (PixelCanvas on: f) atX: 4 y: 2 ink: 16r1A1A1A paper: 16rE6E6E1]
]
