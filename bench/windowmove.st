"unités: 60 — IHM native : un tour = déplacer d'une cellule une fenêtre de texte de 60 × 26 cellules sur un bureau natif de 150 × 40 (écran simulé), puis la peindre ; l'image déjà peinte est décalée (bitblt) et seule la bande découverte est repeinte"
Eval [
  | dev d tv w s before |
  dev := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
  dev openTitle: 'banc' columns: 150 rows: 40.
  d := Desktop on: (Screen width: 150 height: 40).
  d device: dev.
  d mode: #floating.
  s := WriteStream on: String new.
  1 to: 40 do: [:i | s nextPutAll: 'ligne ' , i printString , ' : Transcript showCr: (3 + 4) printString'; nl].
  tv := TextView new text: s contents; yourself.
  w := d open: tv title: 'Texte'.
  w floatBounds: (Rect x: 10 y: 4 width: 60 height: 26).
  d relayout. d refresh. d refresh.
  "aller et retour par dizaines de pas, en diagonale un pas sur deux (la mise en place compte peu)"
  1 to: 60 do: [:i | | dx |
    dx := ((i - 1) // 10) even ifTrue: [1] ifFalse: [-1].
    before := w bounds.
    w floatBounds: (w floatBounds moveToX: w floatBounds x + dx y: w floatBounds y + (i \\ 2 * dx)).
    d relayout. d moved: w from: before. d refresh].
  dev close
]
