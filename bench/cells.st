"unités: 20 — IHM native : un tour = repeindre en pixels un écran de 100 × 32 cellules (texte, filets, barre ; cellules changées par le rendu, lignes en cache) puis une seule rangée changée"
Eval [
  | scr c p |
  scr := Screen width: 100 height: 32.
  c := Canvas on: scr.
  c fill: scr bounds attr: Attr plain.
  c text: (String fromCodePoints: ((1 to: 100) collect: [:i | 16r2500])) x: 0 y: 0 attr: (Attr fg: 8).
  2 to: 30 do: [:i | c text: 'aaaa bbbb aaaa bbbb ' , (i \\ 3) printString x: 2 y: i attr: (i odd ifTrue: [Attr plain] ifFalse: [Attr fg: 4])].
  c fill: (Rect x: 0 y: 31 width: 100 height: 1) attr: Theme current status.
  p := CellPainter theme: MonolitheTheme default.
  1 to: 20 do: [:i |
    scr invalidate. p paint: scr.
    c text: 'ab' , i printString x: 40 y: 10 attr: Attr plain. p paint: scr]
]
