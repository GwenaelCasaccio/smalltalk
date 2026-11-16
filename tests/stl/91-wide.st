"Largeur d'affichage : caractères larges (2 colonnes), marques combinantes (0), écran, rendu, curseur"
Eval [
  | scr c v s acute |
  acute := String fromCodePoints: #(769).
  {'a漢b' displayWidth. 'é' displayWidth. ('e' , acute) displayWidth. '😀' displayWidth. 'abc' displayWidth} printNl.
  {$漢 displayWidth. (Character value: 769) displayWidth. $a displayWidth. $€ displayWidth. (Character value: 8203) displayWidth. $⚠ displayWidth} printNl.
  ((0 to: 4) collect: [:k | Utf8 byteIndexOf: 'a漢b' column: k]) printNl.
  ((0 to: 5) collect: [:k | Utf8 widthOf: 'a漢b' upTo: k]) printNl.
  (Utf8 columnsOf: 'ab' , acute , 'c') printNl.

  "écran : un caractère large occupe deux cellules (la seconde : 0)"
  scr := Screen width: 10 height: 3.
  c := Canvas on: scr.
  c text: 'a漢字b' x: 0 y: 0 attr: 0.
  (scr lineAt: 0) printNl.
  ((0 to: 6) collect: [:x | scr charAtX: x y: 0]) printNl.
  "tronqué : … dans la dernière colonne ; un caractère large qui ne tient pas laisse une espace"
  c text: '漢字漢字' x: 0 y: 1 width: 5 attr: 0.
  (scr lineAt: 1) printNl.
  c text: 'x漢字' x: 0 y: 2 width: 3 attr: 0.
  (scr lineAt: 2) printNl.
  "marques combinantes : non affichées, sans colonne"
  scr := Screen width: 10 height: 1.
  (Canvas on: scr) text: 'e' , acute , 'z' x: 0 y: 0 attr: 0.
  (scr lineAt: 0) printNl.
  "colonnes sautées : un caractère large coupé laisse une espace"
  scr := Screen width: 10 height: 1.
  (Canvas on: scr) lines: #('a漢字b') from: 1 x: 0 y: 0 width: 10 height: 1 attr: 0 mark: 0 markAttr: 0 skip: 2 ellipsis: false.
  (scr lineAt: 0) printNl.
  "clip : un caractère large à moitié dehors devient une espace"
  scr := Screen width: 10 height: 1.
  ((Canvas on: scr) sub: (Rect x: 0 y: 0 width: 2 height: 1)) text: 'a漢' x: 0 y: 0 attr: 0.
  ((0 to: 2) collect: [:x | scr charAtX: x y: 0]) printNl.

  "rendu"
  scr := Screen width: 6 height: 1.
  (Canvas on: scr) text: 'a漢b' x: 0 y: 0 attr: 0.
  s := scr render.
  s withoutAnsi printNl.
  scr lastCells printNl.
  (s includes: (Character value: 0)) printNl.
  scr render withoutAnsi printNl.
  "écrire sur la seconde moitié : le terminal efface le caractère large, la rangée est réémise"
  scr atX: 2 y: 0 put: 90 attr: 0.
  scr render withoutAnsi printNl.
  "remplacer un caractère large par deux étroits"
  scr := Screen width: 6 height: 1.
  (Canvas on: scr) text: '漢xy' x: 0 y: 0 attr: 0.
  scr render.
  (Canvas on: scr) text: 'ab' x: 0 y: 0 attr: 0.
  scr render withoutAnsi printNl.
  "un étroit change avant un large : seul ce qui change est émis (rien de large touché)"
  (Canvas on: scr) text: 'Q' x: 0 y: 0 attr: 0.
  scr render withoutAnsi printNl.
  scr lastCells printNl.

  "TextView : le curseur saute un caractère entier, les colonnes suivent la largeur"
  v := TextView new.
  v bounds: (Rect x: 0 y: 0 width: 20 height: 2).
  v text: 'a漢b'.
  v row: 0 col: 0.
  v handleKey: Key right. v col printNl.
  v handleKey: Key right. v col printNl. v cursorColumn printNl.
  v handleKey: Key left. v col printNl.
  v text: 'xe' , acute , 'y'.
  v row: 0 col: 1.
  v handleKey: Key right. v col printNl.
  v handleKey: Key left. v col printNl.
  v row: 0 col: 4.
  v handleKey: Key backspace. v text printNl.
  v text: 'a漢b'.
  v placeCursorX: 2 y: 0. v col printNl.
  v placeCursorX: 3 y: 0. v col printNl.
  scr := Screen width: 20 height: 2.
  v drawOnScreen: scr.
  (scr lineAt: 0) printNl.
  v text: '漢字漢字'. v row: 0 col: 6.
  v handleKey: Key down. v handleKey: Key up. v col printNl.
  v selectAll. v drawOnScreen: scr. (scr lineAt: 0) printNl
]
