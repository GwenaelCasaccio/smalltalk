"PieceTable : mêmes lignes qu'un LineBuffer après des centaines d'opérations pseudo-aléatoires
 (petits morceaux et petits blocs : frontières partout), fichier lu à la demande, cache borné, TextView
 sur une PieceTable, fichier changé sur le disque"
Eval [
  | nl seed rnd text lb pt fail same k v1 v2 keys scr1 scr2 pt2 big |
  nl := String with: (Character value: 10).
  seed := 12345.
  rnd := [:n | seed := (seed * 1103515245 + 12345) \\ 2147483648. (seed // 65536) \\ n].
  PieceTable chunk: 37; blockSize: 2; maxLoaded: 3.
  text := (1 to: 60) inject: '' into: [:a :i | a , 'ligne ' , i printString , ' été 漢' , nl].
  Fs mkdir: '/p'.
  Fs write: '/p/pt.txt' with: text.
  pt := PieceTable onFile: '/p/pt.txt'.
  lb := LineBuffer on: text.
  {pt lineCount. pt size. pt blockCount > 1. pt pieceCount. pt loadedCount <= 3} printNl.
  (pt allLines = lb allLines) printNl.
  (pt text = text) printNl.
  (pt lineAt: 0) printNl.
  (pt lineAt: 59) printNl.
  (pt lineAt: 60) printNl.
  (pt linesFrom: 58 count: 10) printNl.

  same := [pt allLines = lb allLines and: [pt lineCount = lb lineCount and: [pt text = lb text]]].
  fail := nil.
  1 to: 500 do: [:i | | r s n m arr line p |
    k := rnd value: 7.
    r := rnd value: lb lineCount.
    s := 'x' , (rnd value: 1000) printString , (#('' 'é' '漢') at: (rnd value: 3) + 1).
    k = 0 ifTrue: [
      line := lb lineAt: r.
      p := rnd value: line size + 1.
      line := (line copyFrom: 1 to: p) , s , (line copyFrom: p + 1 to: line size).
      lb lineAt: r put: line. pt lineAt: r put: line].
    k = 1 ifTrue: [n := rnd value: lb lineCount + 1. lb insertLine: s at: n. pt insertLine: s at: n].
    (k = 2 and: [lb lineCount > 1]) ifTrue: [lb removeLineAt: r. pt removeLineAt: r].
    k = 3 ifTrue: [
      n := (rnd value: 3) min: lb lineCount - r.
      m := rnd value: 3.
      arr := (1 to: m) asArray collect: [:j | s , j printString].
      (n < lb lineCount or: [m > 0]) ifTrue: [lb replaceLinesAt: r count: n with: arr. pt replaceLinesAt: r count: n with: arr]].
    k = 4 ifTrue: [lb lineAt: r put: ''. pt lineAt: r put: ''].
    k = 5 ifTrue: [
      "frappe : caractères ajoutés un à un en fin de ligne"
      1 to: 5 do: [:j | line := (lb lineAt: r) , (String with: (Character value: 97 + j)). lb lineAt: r put: line. pt lineAt: r put: line]].
    k = 6 ifTrue: [
      line := lb lineAt: r.
      line size > 2 ifTrue: [line := line copyFrom: 2 to: line size - 1. lb lineAt: r put: line. pt lineAt: r put: line]].
    (fail isNil and: [same value not]) ifTrue: [fail := i -> k]].
  fail printNl.
  {pt lineCount = lb lineCount. pt pieceCount > 10. pt blockCount > 3. pt loadedCount <= 3} printNl.
  ((1 to: 30) allSatisfy: [:j | | r c |
    r := rnd value: lb lineCount. c := rnd value: 3.
    (pt find: 'x1' fromRow: r col: c wrap: true) = (lb find: 'x1' fromRow: r col: c wrap: true)]) printNl.
  (pt find: 'absent' fromRow: 0 col: 0 wrap: true) printNl.
  ((0 to: pt lineCount - 1) allSatisfy: [:r | (pt lineOfOffset: (pt offsetOfLine: r)) = r]) printNl.
  ((0 to: 5) allSatisfy: [:r | (pt linesFrom: r * 7 count: 9) = (lb linesFrom: r * 7 count: 9)]) printNl.

  "vidée puis remplie"
  [pt lineCount > 1] whileTrue: [pt removeLineAt: 0].
  pt lineAt: 0 put: ''.
  {pt lineCount. pt size. pt text} printNl.
  pt insertLine: 'a' at: 1. pt insertLine: 'b' at: 0.
  pt allLines printNl.

  "TextView sur une PieceTable : mêmes effets que sur un LineBuffer (frappe, saut de ligne,
   retour arrière, sélection, coller, annuler, rétablir, dessin)"
  v1 := TextView new. v1 bounds: (Rect x: 0 y: 0 width: 30 height: 6). v1 highlight: true.
  v2 := TextView new. v2 bounds: v1 bounds. v2 highlight: true.
  v1 buffer: (PieceTable onFile: '/p/pt.txt').
  v2 text: text.
  keys := OrderedCollection new.
  keys add: Key down; add: Key down; add: Key end.
  'abc' do: [:ch | keys add: ch value].
  keys add: Key enter; add: 100; add: Key backspace; add: Key backspace; add: Key backspace.
  keys add: (Key withShift: Key down); add: (Key withShift: Key down); add: Key delete.
  keys add: (Key withCtrl: 122); add: (Key withCtrl: 121); add: (Key withCtrl: 122).
  keys add: Key pageDown; add: 120; add: (Key withShift: Key up); add: (Key withCtrl: 120); add: Key up; add: (Key withCtrl: 118).
  keys do: [:ev | v1 handleKey: ev. v2 handleKey: ev].
  (v1 text = v2 text) printNl.
  {v1 row. v1 col} = {v2 row. v2 col}.
  ({v1 row. v1 col} = {v2 row. v2 col}) printNl.
  scr1 := Screen width: 30 height: 6. scr2 := Screen width: 30 height: 6.
  v1 drawOnScreen: scr1. v2 drawOnScreen: scr2.
  (scr1 lines = scr2 lines) printNl.
  ((v1 find: 'ligne 40' fromRow: 0 col: 0 wrap: false) = (v2 find: 'ligne 40' fromRow: 0 col: 0 wrap: false)) printNl.

  "en mémoire (sans fichier)"
  pt := PieceTable on: 'un' , nl , 'deux'.
  pt lineAt: 1 put: 'DEUX'. pt insertLine: 'zéro' at: 0.
  pt allLines printNl.
  (PieceTable on: '') allLines printNl.

  "un gros ajout a son propre texte ; la frappe suivante ne recopie pas la ligne"
  big := String new: 50000 withAll: $z.
  pt := PieceTable on: 'a'.
  pt lineAt: 0 put: 'a' , big.
  k := pt pieceCount.
  pt lineAt: 0 put: 'a' , big , 'q'.
  {pt size. pt pieceCount - k} printNl.

  "le fichier change sur le disque : erreur claire"
  PieceTable maxLoaded: 1.
  pt2 := PieceTable onFile: '/p/pt.txt'.
  Fs write: '/p/pt.txt' with: 'court'.
  [pt2 lineAt: 50. 'lu' printNl] on: PieceTableError do: [:e | e messageText printNl].
  PieceTable chunk: 65536; blockSize: 64; maxLoaded: 32
]
