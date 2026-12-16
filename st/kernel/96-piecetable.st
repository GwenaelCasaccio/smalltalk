"Tampon de texte par pièces (piece table) pour les gros fichiers. Le texte d'origine reste dans sa
 source (un fichier lu à la demande par morceaux de 64 Ko, PieceFileChunk, dont au plus MaxLoaded
 restent en mémoire : hors du tas recopié par le GC), les ajouts vont dans des textes d'ajout
 (PieceText : 64 Ko qui se remplissent ; un texte plus grand a le sien). Le document est la suite des
 pièces (TextPiece : texte, début, taille, nombre de sauts de ligne), groupées en blocs (PieceBlock, au
 plus 2 * BlockSize pièces, avec la somme des tailles et des sauts de ligne) : trouver une ligne ou
 une position parcourt les blocs puis les pièces d'un bloc, puis les positions des sauts de ligne
 du texte (calculées au premier besoin, primitive 264). Une pièce ne déborde jamais de son texte.
 Protocole des lignes : celui de TextBuffer ; une ligne remplacée ne touche que ce qui change entre
 l'ancienne et la nouvelle (préfixe et suffixe communs, primitives 262 et 263), et une frappe à la
 suite de la précédente allonge la même pièce."

String extend [
  primCommonPrefix: s [ <primitive: #stringCommonPrefix> | k | k := 0. [k < self size and: [k < s size and: [(self basicAt: k + 1) = (s basicAt: k + 1)]]] whileTrue: [k := k + 1]. ^k ]
  primCommonSuffix: s [ <primitive: #stringCommonSuffix> | k | k := 0. [k < self size and: [k < s size and: [(self basicAt: self size - k) = (s basicAt: s size - k)]]] whileTrue: [k := k + 1]. ^k ]
  "positions (0..) des sauts de ligne des octets i..j"
  primNewlinesFrom: i to: j [
    <primitive: #stringNewlinesFromTo>
    | r |
    r := OrderedCollection new.
    i to: j do: [:k | (self basicAt: k) = 10 ifTrue: [r add: k - 1]].
    ^r asArray
  ]
]

"un texte (String bytes, dont used octets valides) et les positions de ses sauts de ligne"
Object subclass: PieceText [
  | bytes used nls |
  PieceText class >> on: aString [ ^self new setBytes: aString used: aString size ]
  PieceText class >> growable: n [ ^self new setBytes: (String new: n) used: 0 ]
  setBytes: s used: n [ bytes := s. used := n. nls := nil ]
  load [ ^bytes ]
  used [ ^used ]
  room [ ^bytes size - used ]
  nls [ nls isNil ifTrue: [nls := (used = 0 ifTrue: [#()] ifFalse: [self load primNewlinesFrom: 1 to: used]) asOrderedCollection]. ^nls ]
  "ajoute aString (place suffisante) ; rend sa position"
  append: aString [
    | p |
    p := used.
    bytes primReplaceFrom: p + 1 to: p + aString size with: aString startingAt: 1.
    nls isNil ifFalse: [(aString primNewlinesFrom: 1 to: aString size) do: [:k | nls add: k + p]].
    used := used + aString size.
    ^p
  ]
  "nombre de sauts de ligne avant la position p"
  rankOf: p [
    | ns lo hi mid |
    ns := self nls.
    lo := 1. hi := ns size + 1.
    [lo < hi] whileTrue: [mid := (lo + hi) // 2. (ns at: mid) < p ifTrue: [lo := mid + 1] ifFalse: [hi := mid]].
    ^lo - 1
  ]
  "sauts de ligne de [a, a + n)"
  linesFrom: a size: n [ ^(self rankOf: a + n) - (self rankOf: a) ]
  "position du k-ième (1..) saut de ligne à partir de a"
  nlFrom: a rank: k [ ^self nls at: (self rankOf: a) + k ]
  bytesFrom: a size: n [ ^self load copyFrom: a + 1 to: a + n ]
]

"morceau d'un fichier : lu au premier besoin, oublié quand le cache de la PieceTable déborde"
PieceText subclass: PieceFileChunk [
  | source pos owner |
  source: s pos: p size: n owner: o [ source := s. pos := p. used := n. owner := o ]
  pos [ ^pos ]
  load [
    bytes isNil ifTrue: [
      bytes := source readFrom: pos size: used.
      bytes size = used ifFalse: [bytes := nil. ^PieceTableError signal: 'file changed on disk: ' , source path].
      owner noteLoaded: self].
    ^bytes
  ]
  isLoaded [ ^bytes notNil ]
  unload [ bytes := nil. nls := nil ]
]

Error subclass: PieceTableError [ description [ ^'piece table error' ] ]

Object subclass: TextPiece [
  | text start size lines |
  TextPiece class >> text: t start: s size: n lines: l [ ^self new setText: t start: s size: n lines: l ]
  setText: t start: s size: n lines: l [ text := t. start := s. size := n. lines := l ]
  text [ ^text ]
  start [ ^start ]
  size [ ^size ]
  lines [ ^lines ]
  grow: n lines: l [ size := size + n. lines := lines + l ]
  "parties [0, k) et [k, size)"
  leftOf: k [ ^TextPiece text: text start: start size: k lines: (text linesFrom: start size: k) ]
  rightOf: k [ ^TextPiece text: text start: start + k size: size - k lines: (text linesFrom: start + k size: size - k) ]
]

Object subclass: PieceBlock [
  | pieces size lines |
  PieceBlock class >> new [ ^self basicNew setPieces: OrderedCollection new ]
  PieceBlock class >> withAll: aCollection [ ^self basicNew setPieces: aCollection asOrderedCollection ]
  setPieces: c [ pieces := c. self recount ]
  recount [ size := 0. lines := 0. pieces do: [:p | size := size + p size. lines := lines + p lines] ]
  pieces [ ^pieces ]
  size [ ^size ]
  lines [ ^lines ]
  add: n lines: l [ size := size + n. lines := lines + l ]
]

TextBuffer subclass: PieceTable [
  | blocks size lines adds loaded source |
  Chunk := 65536.
  BlockSize := 64.
  MaxLoaded := 32.
  AddSize := 65536.
  PieceTable class >> onFile: aPath [ ^self new setFile: (Fs absolute: aPath) ]
  PieceTable class >> chunk [ ^Chunk ]
  PieceTable class >> chunk: n [ Chunk := n ]
  PieceTable class >> blockSize: n [ BlockSize := n ]
  PieceTable class >> maxLoaded [ ^MaxLoaded ]
  PieceTable class >> maxLoaded: n [ MaxLoaded := n ]
  reset [ blocks := OrderedCollection new. size := 0. lines := 0. adds := nil. loaded := OrderedCollection new. source := nil ]
  setText: aString [
    self reset.
    aString isEmpty ifFalse: [self appendPiece: (TextPiece text: (PieceText on: aString) start: 0 size: aString size lines: (aString primCount: 10 from: 1 to: aString size))]
  ]
  "texte d'un fichier : un morceau par Chunk octets, sauts de ligne comptés en le lisant une fois"
  setFile: aPath [
    | n p c |
    self reset.
    source := FileText on: aPath.
    n := source size.
    p := 0.
    [p < n] whileTrue: [
      c := PieceFileChunk new source: source pos: p size: (Chunk min: n - p) owner: self.
      self appendPiece: (TextPiece text: c start: 0 size: c used lines: c nls size).
      p := p + c used]
  ]
  source [ ^source ]
  path [ ^source isNil ifTrue: [nil] ifFalse: [source path] ]
  "--- cache des morceaux du fichier"
  noteLoaded: aChunk [
    loaded addLast: aChunk.
    [loaded size > MaxLoaded] whileTrue: [loaded removeFirst unload]
  ]
  loadedCount [ ^(loaded select: [:c | c isLoaded]) size ]
  appendPiece: p [
    (blocks isEmpty or: [blocks last pieces size >= (2 * BlockSize)]) ifTrue: [blocks addLast: PieceBlock new].
    blocks last pieces addLast: p.
    blocks last add: p size lines: p lines.
    size := size + p size. lines := lines + p lines
  ]
  size [ ^size ]
  pieceCount [ ^blocks inject: 0 into: [:a :b | a + b pieces size] ]
  blockCount [ ^blocks size ]

  "--- positions"
  "position (0..size) du début de la ligne r"
  offsetOfLine: r [
    | k acc |
    r <= 0 ifTrue: [^0].
    r > lines ifTrue: [^size].
    k := r. acc := 0.
    blocks do: [:b |
      k <= b lines
        ifTrue: [
          b pieces do: [:p |
            k <= p lines ifTrue: [^acc + (p text nlFrom: p start rank: k) - p start + 1].
            k := k - p lines. acc := acc + p size]]
        ifFalse: [k := k - b lines. acc := acc + b size]].
    ^size
  ]
  "ligne de la position off (sauts de ligne avant elle)"
  lineOfOffset: off [
    | n acc |
    n := 0. acc := 0.
    blocks do: [:b |
      off >= (acc + b size)
        ifTrue: [n := n + b lines. acc := acc + b size]
        ifFalse: [
          b pieces do: [:p |
            off >= (acc + p size)
              ifTrue: [n := n + p lines. acc := acc + p size]
              ifFalse: [^n + (p text linesFrom: p start size: off - acc)]]]].
    ^n
  ]
  "octets [off, off + n)"
  readFrom: off size: n [
    | out w acc e |
    e := (off + n) min: size.
    out := String new: (e - off max: 0).
    w := 0. acc := 0.
    blocks do: [:b |
      (acc + b size > off and: [acc < e])
        ifTrue: [
          b pieces do: [:p | | a z |
            a := off max: acc. z := e min: acc + p size.
            z > a ifTrue: [
              out primReplaceFrom: w + 1 to: w + z - a with: p text load startingAt: p start + (a - acc) + 1.
              w := w + z - a].
            acc := acc + p size]]
        ifFalse: [acc := acc + b size]].
    ^out
  ]
  "#(bloc pièce décalage) de l'octet off (off < size), nil à la fin"
  locate: off [
    | acc |
    acc := 0.
    blocks doWithIndex: [:b :bi |
      off < (acc + b size)
        ifTrue: [
          b pieces doWithIndex: [:p :pi |
            off < (acc + p size) ifTrue: [^Array with: bi with: pi with: off - acc].
            acc := acc + p size]]
        ifFalse: [acc := acc + b size]].
    ^nil
  ]
  "une frontière de pièce en off ; rend #(bloc pièce) de la pièce qui commence en off (nil à la fin)"
  splitAt: off [
    | loc b p |
    loc := self locate: off.
    loc isNil ifTrue: [^nil].
    (loc at: 3) = 0 ifTrue: [^loc copyFrom: 1 to: 2].
    b := blocks at: (loc at: 1).
    p := b pieces at: (loc at: 2).
    b pieces at: (loc at: 2) put: (p leftOf: (loc at: 3)).
    b pieces add: (p rightOf: (loc at: 3)) beforeIndex: (loc at: 2) + 1.
    self balance: (loc at: 1).
    ^self splitAt: off
  ]
  "bloc bi trop grand : coupé en deux"
  balance: bi [
    | b n |
    b := blocks at: bi.
    b pieces size > (2 * BlockSize) ifFalse: [^self].
    n := b pieces size // 2.
    blocks add: (PieceBlock withAll: (b pieces copyFrom: n + 1 to: b pieces size)) beforeIndex: bi + 1.
    blocks at: bi put: (PieceBlock withAll: (b pieces copyFrom: 1 to: n))
  ]

  "--- modifications (octets)"
  deleteFrom: a to: e [
    | loc left b p |
    e > a ifFalse: [^self].
    self splitAt: e.
    loc := self splitAt: a.
    left := e - a.
    [left > 0] whileTrue: [
      b := blocks at: (loc at: 1).
      p := b pieces removeIndex: (loc at: 2).
      b add: p size negated lines: p lines negated.
      size := size - p size. lines := lines - p lines.
      left := left - p size.
      b pieces isEmpty ifTrue: [blocks removeIndex: (loc at: 1)].
      (left > 0 and: [b pieces isEmpty not and: [(loc at: 2) > b pieces size]]) ifTrue: [loc := Array with: (loc at: 1) + 1 with: 1]]
  ]
  insert: aString at: off [
    | n nl loc prev text start piece bi pi |
    n := aString size.
    n = 0 ifTrue: [^self].
    nl := aString primCount: 10 from: 1 to: n.
    "à la suite de la frappe précédente : la même pièce s'allonge"
    off > 0 ifTrue: [
      "off - 1 < size : l'octet existe"
      loc := (self locate: off - 1) ifNil: [^self error: 'position hors du texte'].
      prev := (blocks at: (loc at: 1)) pieces at: (loc at: 2).
      ((loc at: 3) = (prev size - 1) and: [prev text == adds and: [prev start + prev size = adds used and: [adds room >= n]]]) ifTrue: [
        adds append: aString.
        prev grow: n lines: nl.
        (blocks at: (loc at: 1)) add: n lines: nl.
        size := size + n. lines := lines + nl.
        ^self]].
    n > (AddSize // 4)
      ifTrue: [text := PieceText on: aString copy. start := 0]
      ifFalse: [
        (adds isNil or: [adds room < n]) ifTrue: [adds := PieceText growable: AddSize].
        text := adds.
        start := adds append: aString].
    piece := TextPiece text: text start: start size: n lines: nl.
    loc := self splitAt: off.
    loc isNil
      ifTrue: [^self appendPiece: piece].
    bi := loc at: 1. pi := loc at: 2.
    (blocks at: bi) pieces add: piece beforeIndex: pi.
    (blocks at: bi) add: n lines: nl.
    size := size + n. lines := lines + nl.
    self balance: bi
  ]
  "octets [a, e) remplacés par aString"
  replaceFrom: a to: e with: aString [
    self deleteFrom: a to: e.
    self insert: aString at: a
  ]

  "--- protocole des lignes"
  lineCount [ ^lines + 1 ]
  "fin (exclue, sans le saut de ligne) de la ligne r"
  endOfLine: r [ ^r + 1 < self lineCount ifTrue: [(self offsetOfLine: r + 1) - 1] ifFalse: [size] ]
  lineAt: r [
    | a |
    a := self offsetOfLine: r.
    ^self readFrom: a size: (self endOfLine: r) - a
  ]
  lineAt: r put: aString [
    | a e old p q |
    a := self offsetOfLine: r.
    e := self endOfLine: r.
    old := self readFrom: a size: e - a.
    p := old primCommonPrefix: aString.
    q := ((old copyFrom: p + 1 to: old size) primCommonSuffix: (aString copyFrom: p + 1 to: aString size)).
    self replaceFrom: a + p to: e - q with: (aString copyFrom: p + 1 to: aString size - q)
  ]
  nl [ ^String with: (Character value: 10) ]
  join: anArray [
    | s |
    s := WriteStream on: (String new: 64).
    anArray doWithIndex: [:l :i | i > 1 ifTrue: [s nl]. s nextPutAll: l].
    ^s contents
  ]
  insertLine: aString at: r [
    r < self lineCount
      ifTrue: [self insert: aString , self nl at: (self offsetOfLine: r)]
      ifFalse: [self insert: self nl , aString at: size]
  ]
  removeLineAt: r [
    self lineCount = 1 ifTrue: [^self deleteFrom: 0 to: size].
    r < (self lineCount - 1)
      ifTrue: [self deleteFrom: (self offsetOfLine: r) to: (self offsetOfLine: r + 1)]
      ifFalse: [self deleteFrom: (self offsetOfLine: r) - 1 to: size]
  ]
  replaceLinesAt: r count: n with: anArray [
    | a m |
    m := anArray size.
    n = 0 ifTrue: [
      m = 0 ifTrue: [^self].
      ^r < self lineCount
        ifTrue: [self insert: (self join: anArray) , self nl at: (self offsetOfLine: r)]
        ifFalse: [self insert: self nl , (self join: anArray) at: size]].
    a := self offsetOfLine: r.
    r + n < self lineCount ifTrue: [
      ^self replaceFrom: a to: (self offsetOfLine: r + n) with: (m = 0 ifTrue: [''] ifFalse: [(self join: anArray) , self nl])].
    m > 0 ifTrue: [^self replaceFrom: a to: size with: (self join: anArray)].
    r = 0 ifTrue: [^self deleteFrom: 0 to: size].
    self deleteFrom: a - 1 to: size
  ]
  linesFrom: r count: n [
    | a e k |
    a := r max: 0.
    k := (a + n min: self lineCount) - a.
    k <= 0 ifTrue: [^#()].
    e := self endOfLine: a + k - 1.
    ^((self readFrom: (self offsetOfLine: a) size: e - (self offsetOfLine: a)) linesWithFinal) asArray
  ]
  text [ ^self readFrom: 0 size: size ]
  "écrit le texte dans aPath sans le charger en entier : par morceaux dans un fichier temporaire
   (même répertoire, mêmes droits que le fichier remplacé), synchronisé, puis renommé ; le fichier
   source n'est jamais écrit pendant qu'on le lit. Ensuite, la PieceTable doit être refaite sur le
   nouveau fichier (le texte qu'elle lisait a été remplacé) : TextEditor le fait."
  writeTo: aPath [
    | p tmp pos n |
    p := Fs absolute: aPath.
    tmp := p , '.st-save'.
    pos := Chunk min: size.
    Fs write: tmp with: (self readFrom: 0 size: pos).
    [pos < size] whileTrue: [
      n := Chunk min: size - pos.
      Fs append: tmp with: (self readFrom: pos size: n).
      pos := pos + n].
    (Fs exists: p) ifTrue: [Fs chmod: tmp to: (Fs mode: p)].
    Fs fsync: tmp.
    Fs rename: tmp to: p
  ]
  "première occurrence de s (sans saut de ligne) à partir de l'octet a et avant e, nil sinon : par
   fenêtres de Chunk octets qui se chevauchent"
  findBytes: s from: a to: e [
    | pos n buf i |
    pos := a.
    [pos < e] whileTrue: [
      n := Chunk min: e - pos.
      buf := self readFrom: pos size: (n + s size - 1 min: e - pos).
      i := buf indexOfSubstring: s.
      i > 0 ifTrue: [^pos + i - 1].
      pos := pos + n].
    ^nil
  ]
  find: s fromRow: r col: c wrap: wrap [
    | p row |
    s isEmpty ifTrue: [^nil].
    p := self findBytes: s from: (self offsetOfLine: r) + c to: size.
    (p isNil and: [wrap]) ifTrue: [p := self findBytes: s from: 0 to: size].
    p isNil ifTrue: [^nil].
    row := self lineOfOffset: p.
    ^Array with: row with: p - (self offsetOfLine: row)
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Error FileText Fs Object OrderedCollection String TextBuffer WriteStream"
