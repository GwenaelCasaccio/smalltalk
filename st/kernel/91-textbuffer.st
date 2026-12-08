"Texte d'un TextView : des lignes (String d'octets UTF-8, sans saut de ligne) numérotées à partir de
 0, au moins une. TextBuffer est le protocole commun ; LineBuffer garde les lignes en mémoire
 (OrderedCollection) ; PieceTable (gros fichiers) les tire d'un fichier et de ses ajouts. Le
 TextView ne passe que par ce protocole : lignes visibles seulement au dessin, modifications ligne
 par ligne (une ligne rendue n'est jamais modifiée sur place : l'annulation garde les chaînes)."
Object subclass: TextBuffer [
  TextBuffer class >> on: aString [ ^self new setText: aString ]
  setText: aString [ ^self subclassResponsibility ]
  lineCount [ ^self subclassResponsibility ]
  "ligne r (0..lineCount - 1)"
  lineAt: r [ ^self subclassResponsibility ]
  lineAt: r put: aString [ ^self subclassResponsibility ]
  "aString devient la ligne r (r = lineCount : à la fin)"
  insertLine: aString at: r [ ^self subclassResponsibility ]
  removeLineAt: r [ ^self subclassResponsibility ]
  "remplace les n lignes à partir de r par celles de anArray"
  replaceLinesAt: r count: n with: anArray [
    n timesRepeat: [self removeLineAt: r].
    anArray doWithIndex: [:l :i | self insertLine: l at: r + i - 1].
    self lineCount = 0 ifTrue: [self insertLine: '' at: 0]
  ]
  "lignes r..r+n-1 (bornées au texte), Array"
  linesFrom: r count: n [
    | a b |
    a := r max: 0. b := (r + n min: self lineCount) - 1.
    ^(a to: b) asArray collect: [:i | self lineAt: i]
  ]
  allLines [ ^self linesFrom: 0 count: self lineCount ]
  "retire les n premières lignes (il en reste au moins une)"
  removeFirstLines: n [ (n min: self lineCount - 1) timesRepeat: [self removeLineAt: 0] ]
  "le texte entier (lignes jointes par des sauts de ligne)"
  text [
    | s n |
    s := WriteStream on: (String new: 64).
    n := self lineCount.
    0 to: n - 1 do: [:i | s nextPutAll: (self lineAt: i). i < (n - 1) ifTrue: [s nl]].
    ^s contents
  ]
  "position #(ligne octet) de la prochaine occurrence de s à partir de (r, c), nil sinon (le motif
   tient sur une ligne) ; wrap : reprend au début du texte"
  find: s fromRow: r col: c wrap: wrap [
    | i n |
    s isEmpty ifTrue: [^nil].
    n := self lineCount.
    i := (self lineAt: r) indexOfSubstring: s startingAt: c + 1.
    i > 0 ifTrue: [^Array with: r with: i - 1].
    r + 1 to: n - 1 do: [:k |
      i := (self lineAt: k) indexOfSubstring: s.
      i > 0 ifTrue: [^Array with: k with: i - 1]].
    wrap ifTrue: [
      0 to: r do: [:k |
        i := (self lineAt: k) indexOfSubstring: s.
        i > 0 ifTrue: [^Array with: k with: i - 1]]].
    ^nil
  ]
]

TextBuffer subclass: LineBuffer [
  | lines |
  setText: aString [ lines := aString linesWithFinal ]
  lineCount [ ^lines size ]
  lineAt: r [ ^lines at: r + 1 ]
  lineAt: r put: aString [ lines at: r + 1 put: aString ]
  insertLine: aString at: r [ r >= lines size ifTrue: [lines addLast: aString] ifFalse: [lines add: aString beforeIndex: r + 1] ]
  removeLineAt: r [ lines removeIndex: r + 1 ]
  replaceLinesAt: r count: n with: anArray [
    n timesRepeat: [lines removeIndex: r + 1].
    anArray reverseDo: [:l | lines add: l beforeIndex: r + 1].
    lines isEmpty ifTrue: [lines add: '']
  ]
  linesFrom: r count: n [
    | a b |
    a := r max: 0. b := r + n min: lines size.
    a >= b ifTrue: [^#()].
    ^(lines copyFrom: a + 1 to: b) asArray
  ]
  removeFirstLines: n [ (n min: lines size - 1) timesRepeat: [lines removeFirst] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Object String WriteStream"
