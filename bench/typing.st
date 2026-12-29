"unités: 100 — IHM native : un tour = une touche tapée dans un texte de 100 × 32 cellules (fenêtre zoomée sur un bureau natif de 100 × 32, écran simulé), puis le bureau peint : application, composition, cellules, décorations, envoi des dommages à l'assistant"
Eval [
  | dev d tv w s |
  dev := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
  dev openTitle: 'banc' columns: 100 rows: 32.
  d := Desktop on: (Screen width: 100 height: 32).
  d device: dev.
  s := WriteStream on: String new.
  1 to: 40 do: [:i | s nextPutAll: 'ligne ' , i printString , ' : Transcript showCr: (3 + 4) printString'; nl].
  tv := TextView new text: s contents; yourself.
  w := d open: tv title: 'Texte'.
  d toggleZoom.
  d refresh. d refresh.
  tv handleKey: Key down. tv handleKey: Key down. d refresh.
  1 to: 100 do: [:i |
    d handleKey: (i \\ 10 = 0 ifTrue: [32] ifFalse: [96 + (i \\ 26) + 1]).
    d refresh].
  dev close
]
