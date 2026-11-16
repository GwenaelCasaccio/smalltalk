"Tampons de texte (TextBuffer) : protocole de LineBuffer, TextView par le tampon, coloration recalculée
 seulement depuis la ligne modifiée (comparée à un recalcul complet)"
Eval [
  | b nl v fresh same check scr |
  nl := String with: (Character value: 10).
  b := LineBuffer on: 'a' , nl , 'b' , nl , 'c'.
  b lineCount printNl.
  (b lineAt: 1) printNl.
  b lineAt: 1 put: 'B'.
  b insertLine: 'x' at: 0.
  b insertLine: 'z' at: b lineCount.
  b allLines printNl.
  b removeLineAt: 2.
  b allLines printNl.
  (b linesFrom: 1 count: 10) printNl.
  (b linesFrom: 5 count: 2) printNl.
  b replaceLinesAt: 1 count: 2 with: #('p' 'q' 'r').
  b allLines printNl.
  b text printNl.
  b removeFirstLines: 10.
  b allLines printNl.
  ((LineBuffer on: '') lineCount) printNl.
  ((LineBuffer on: 'un' , nl) allLines) printNl.
  ((LineBuffer on: 'chat' , nl , 'chien chat') find: 'chat' fromRow: 0 col: 1 wrap: false) printNl.
  ((LineBuffer on: 'chat' , nl , 'chien') find: 'chat' fromRow: 1 col: 0 wrap: true) printNl.

  "TextView : coloration incrémentale = coloration complète"
  v := TextView new.
  v bounds: (Rect x: 0 y: 0 width: 40 height: 5).
  v highlight: true.
  v text: ((1 to: 30) inject: '' into: [:a :i | a , 'x := ' , i printString , '. "c" y' , nl]).
  check := [:label | | w |
    w := TextView new.
    w bounds: v bounds.
    w highlight: true.
    w text: v text.
    same := (0 to: v lineCount - 1) allSatisfy: [:r | (v highlightAt: r) = (w highlightAt: r)].
    (label -> same) printNl].
  "toutes les lignes calculées d'abord : les modifications suivantes passent par l'arrêt anticipé"
  v highlightAt: v lineCount - 1.
  v drawOnScreen: (Screen width: 40 height: 5).
  v row: 2 col: 0. v insert: '"'.
  v drawOnScreen: (Screen width: 40 height: 5).
  check value: 'commentaire ouvert'.
  v row: 25 col: 0. v insert: '"'.
  check value: 'fermé plus bas'.
  v row: 10 col: 0. v insert: 'a' , nl , 'b' , nl.
  check value: 'lignes insérées'.
  v row: 3 col: 0. v selectFrom: 3 col: 0 to: 8 col: 0. v backspace.
  check value: 'lignes retirées'.
  v undo. check value: 'annulé'.
  v redo. check value: 'rétabli'.
  v selectAll. v insert: 'n := 1'.
  check value: 'tout remplacé'.
  v keepLast: 1. check value: 'keepLast'.
  scr := Screen width: 40 height: 5.
  v text: '"ouvert' , nl , 'toujours' , nl , 'fin" x'.
  v drawOnScreen: scr.
  ((v highlightAt: 1) collect: [:s | s at: 3]) printNl.
  ((v highlightAt: 2) collect: [:s | s at: 3]) printNl.
  v lines printNl
]
