"unités: 20 — IHM native : un tour = rastériser un anneau de 12 px (2 ellipses de 4 courbes cubiques) et le composer en noir sur blanc"
Eval [
  | p |
  p := Path new ellipseX: 0.5 y: 0.5 width: 11 height: 11; ellipseX: 2.6 y: 2.6 width: 6.8 height: 6.8 reverse: true; yourself.
  1 to: 20 do: [:i | (Rasterizer coverageOf: p width: 12 height: 12) formInk: 16r000000 paper: 16rFFFFFF]
]
