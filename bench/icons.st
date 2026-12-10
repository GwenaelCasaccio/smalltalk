"unités: 16 — IHM native : un tour = rendre une icône du jeu à 32 px (couches rastérisées et composées, sans le cache)"
Eval [
  Icons names do: [:n | (Icons named: n) renderSize: 32 palette: IconPalette color background: 16rBFBFBA]
]
