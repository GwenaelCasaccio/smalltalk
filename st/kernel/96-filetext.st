"Gros fichiers : FileText = texte d'un fichier lu à la demande, par morceaux (op READ_AT), jamais
 chargé en entier sauf si on le demande (contents). cat file: rend un FileText au-delà de
 FileText threshold (1 Mo). Aperçu des blocs du shell et du REPL : les premières lignes seulement ;
 visionneuse FileTextViewer : pager (↑↓, pages, début/fin, recherche Ctrl-F) qui ne lit que ce
 qu'il affiche. Étapes de pipe sans tout charger : grep: count first: last: (lignes en texte)."

Fs class extend [
  "n octets à partir de pos (moins à la fin du fichier)"
  read: p at: pos size: n [ ^self data: 44 a: p b: pos printString , ' ' , n printString ]
]

Object subclass: FileText [
  | path size lineCount |
  Chunk := 65536.
  Threshold := 1048576.
  FileText class >> on: aPath [ ^self new setPath: (Fs absolute: aPath) ]
  FileText class >> threshold [ ^Threshold ]
  FileText class >> threshold: n [ Threshold := n ]
  FileText class >> chunk [ ^Chunk ]
  FileText class >> chunk: n [ Chunk := n ]
  setPath: p [ path := p. size := Fs size: p ]
  path [ ^path ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  nl [ ^String with: (Character value: 10) ]
  readFrom: pos size: n [ ^Fs read: path at: pos size: n ]
  "texte complet (lecture de tout le fichier)"
  contents [ ^Fs read: path ]
  "n lignes à partir de pos (début d'une ligne) : #(lignes position-suivante) ; une ligne plus
   longue qu'un morceau est coupée"
  linesFrom: pos count: n [
    | r p buf i start |
    r := OrderedCollection new.
    p := pos.
    [r size < n and: [p < size]] whileTrue: [
      buf := self readFrom: p size: Chunk.
      start := 1.
      [r size < n and: [(i := buf indexOfSubstring: self nl startingAt: start) > 0]] whileTrue: [
        r add: (buf copyFrom: start to: i - 1).
        start := i + 1].
      r size < n
        ifTrue: [
          p + buf size >= size
            ifTrue: [start <= buf size ifTrue: [r add: (buf copyFrom: start to: buf size)]. p := size]
            ifFalse: [start = 1
              ifTrue: [r add: buf. p := p + buf size]
              ifFalse: [p := p + start - 1]]]
        ifFalse: [p := p + start - 1]].
    ^Array with: r asArray with: p
  ]
  "n lignes qui finissent avant pos (début d'une ligne) : #(lignes position-de-la-première)"
  linesBefore: pos count: n [
    | from buf starts r k window |
    pos <= 0 ifTrue: [^Array with: #() with: 0].
    window := Chunk.
    "fenêtre doublée jusqu'à contenir n lignes complètes (ou le début du fichier)"
    [from := (pos - window) max: 0.
     buf := self readFrom: from size: pos - from.
     (buf notEmpty and: [buf last value = 10]) ifTrue: [buf := buf copyFrom: 1 to: buf size - 1].
     starts := self lineStartsIn: buf.
     "un morceau commencé au milieu d'une ligne : sa première ligne est incomplète"
     (from > 0 and: [starts size > 1]) ifTrue: [starts := starts copyFrom: 2 to: starts size].
     starts size < n and: [from > 0 and: [window < (16 * Chunk)]]] whileTrue: [window := window * 2].
    k := (starts size - n + 1) max: 1.
    r := OrderedCollection new.
    k to: starts size do: [:j | | e |
      e := j < starts size ifTrue: [(starts at: j + 1) - 2] ifFalse: [buf size].
      r add: (buf copyFrom: (starts at: j) to: e)].
    ^Array with: r asArray with: from + (starts at: k) - 1
  ]
  "positions (1..) des débuts de ligne d'un texte"
  lineStartsIn: aString [
    | r i start |
    r := OrderedCollection with: 1.
    start := 1.
    [(i := aString indexOfSubstring: self nl startingAt: start) > 0] whileTrue: [r add: i + 1. start := i + 1].
    ^r asArray
  ]
  "début de la ligne qui contient l'octet pos (0..)"
  lineStartBefore: pos [
    | from buf i j |
    pos <= 0 ifTrue: [^0].
    from := (pos - Chunk) max: 0.
    buf := self readFrom: from size: pos - from.
    j := 0. i := 1.
    [(i := buf indexOfSubstring: self nl startingAt: i) > 0] whileTrue: [j := i. i := i + 1].
    ^j = 0 ifTrue: [from] ifFalse: [from + j]
  ]
  "chaque ligne, par morceaux"
  linesDo: aBlock [
    | p r |
    p := 0.
    [p < size] whileTrue: [
      r := self linesFrom: p count: 1000.
      (r at: 1) do: aBlock.
      p := r at: 2]
  ]
  lineCount [
    | p buf i n |
    lineCount isNil ifFalse: [^lineCount].
    n := 0. p := 0.
    [p < size] whileTrue: [
      buf := self readFrom: p size: Chunk.
      i := 1.
      [(i := buf indexOfSubstring: self nl startingAt: i) > 0] whileTrue: [n := n + 1. i := i + 1].
      p := p + buf size.
      (p >= size and: [buf notEmpty and: [buf last value ~= 10]]) ifTrue: [n := n + 1]].
    ^lineCount := n
  ]
  "position (0..) de la première occurrence de aString à partir de pos, nil si absente"
  find: aString from: pos [
    | p buf i m |
    m := aString size.
    m = 0 ifTrue: [^nil].
    p := pos max: 0.
    [p < size] whileTrue: [
      buf := self readFrom: p size: Chunk.
      i := buf indexOfSubstring: aString.
      i > 0 ifTrue: [^p + i - 1].
      "chevauchement : une occurrence à cheval sur deux morceaux"
      p + buf size >= size ifTrue: [^nil].
      p := p + (buf size - m + 1 max: 1)].
    ^nil
  ]
  joined: lines [ ^lines inject: '' into: [:a :l | a isEmpty ifTrue: [l] ifFalse: [a , self nl , l]] ]
  "étapes de pipe sans tout charger (texte = lignes)"
  grep: pattern [
    | re r |
    re := Regex on: pattern.
    r := OrderedCollection new.
    self linesDo: [:l | (re matches: l) ifTrue: [r add: l]].
    ^self joined: r
  ]
  count [ ^self lineCount ]
  first: n [ ^self joined: ((self linesFrom: 0 count: n) at: 1) ]
  last: n [ ^self joined: ((self linesBefore: size count: n) at: 1) ]
  text [ ^self contents ]
  asPipeInput [ ^self contents ]
  displayString [ ^self contents ]
  printOn: aStream [ aStream nextPutAll: 'FileText('; nextPutAll: path; nextPutAll: ', '; nextPutAll: size humanSize; nextPut: $) ]
  "aperçu : les n premières lignes ; total inconnu (on ne lit pas tout le fichier)"
  shellPreview: n [
    | ls r |
    r := self linesFrom: 0 count: n.
    ls := (r at: 1) collect: [:l | ShellLine text: l withoutAnsi].
    "tout lu : total connu ; sinon inconnu (on ne lit pas tout le fichier)"
    ^Array with: ls with: ((r at: 2) >= size ifTrue: [ls size] ifFalse: [nil])
  ]
  shellString [ ^self joined: ((self linesFrom: 0 count: ShellBlock previewLines) at: 1) ]
]

"pager : affiche les lignes à partir d'une position (octets) ; ne lit que ce qui est visible"
View subclass: FilePagerView [
  | text pos lines nextPos |
  text: aFileText [ text := aFileText. pos := 0. lines := #(). nextPos := 0 ]
  text [ ^text ]
  position [ ^pos ]
  lines [ ^lines ]
  canFocus [ ^true ]
  visibleRows [ ^bounds height max: 1 ]
  layout [ text isNil ifFalse: [self reload] ]
  reload [
    | r |
    r := text linesFrom: pos count: self visibleRows.
    lines := r at: 1. nextPos := r at: 2
  ]
  atEnd [ ^nextPos >= text size ]
  down: n [ self atEnd ifTrue: [^self]. pos := (text linesFrom: pos count: n) at: 2. self reload ]
  up: n [ pos = 0 ifTrue: [^self]. pos := (text linesBefore: pos count: n) at: 2. self reload ]
  home [ pos := 0. self reload ]
  end [ pos := (text linesBefore: text size count: self visibleRows) at: 2. self reload ]
  goToByte: p [ pos := text lineStartBefore: p. self reload ]
  percent [ text size = 0 ifTrue: [^100]. ^nextPos * 100 // text size ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t normal.
    lines doWithIndex: [:l :i | c text: l x: 0 y: i - 1 width: c width attr: t normal]
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key down ifTrue: [self down: 1. ^true].
    c = Key up ifTrue: [self up: 1. ^true].
    (c = Key pageDown or: [c = 32]) ifTrue: [self down: self visibleRows. ^true].
    c = Key pageUp ifTrue: [self up: self visibleRows. ^true].
    c = Key home ifTrue: [self home. ^true].
    c = Key end ifTrue: [self end. ^true].
    ^false
  ]
  handleMouse: m [
    m isWheelUp ifTrue: [self up: 3. ^true].
    m isWheelDown ifTrue: [self down: 3. ^true].
    ^true
  ]
]

"fenêtre de lecture d'un FileText : pager, ligne d'état (chemin, taille, position), barre de
 recherche (Ctrl-F, Entrée ou Ctrl-G : suivante, reprise au début)"
Application subclass: FileTextViewer [
  | window pager status findBar frame lastSearch |
  FileTextViewer class >> appName [ ^'Lecteur de fichier' ]
  FileTextViewer class >> appDescription [ ^'gros fichier lu à la demande, recherche' ]
  FileTextViewer class >> appCategory [ ^'Édition' ]
  FileTextViewer class >> defineActions: a [
    super defineActions: a.
    (a name: #find label: 'Rechercher…' do: [:v | v find]) category: 'Édition'.
    (a name: #findNext label: 'Suivant' do: [:v | v findNext]) category: 'Édition'
  ]
  FileTextViewer class >> defineKeys: k [ super defineKeys: k. k bind: 'Ctrl-F' to: #find. k bind: 'Ctrl-G' to: #findNext ]
  find [ frame showBar: true. findBar activate: lastSearch. desktop invalidate ]
  FileTextViewer class >> openIn: aDesktop on: aFileText [ ^self runNew: [:app | app openIn: aDesktop on: aFileText] in: aDesktop ]
  openIn: aDesktop on: aFileText [
    | split |
    self attachTo: aDesktop.
    lastSearch := ''.
    pager := FilePagerView new text: aFileText.
    status := StatusBar new.
    findBar := InputBar new.
    findBar label: 'Rechercher :'; keepOpen: true;
      onAccept: [:t | t isEmpty ifFalse: [lastSearch := t. self findNext]];
      onDeactivate: [frame showBar: false. desktop invalidate].
    frame := BarFrame new.
    frame bar: findBar; body: pager; showBar: false.
    split := SplitView vertical: (Array with: frame with: status).
    split weights: #(1 -1).
    window := self open: split title: (Fs basename: aFileText path) , ' (' , aFileText size humanSize , ')'.
    window menuBlock: [self contextMenuEntries].
    window onKey: [:ev | self handleKey: ev].
    window focusView: pager.
    self updateStatus.
    ^self
  ]
  window [ ^window ]
  pager [ ^pager ]
  findBar [ ^findBar ]
  updateStatus [ status left: pager text path , ' · ' , pager text size humanSize , ' · ' , pager percent printString , ' %' ]
  "touches du pager (pas des raccourcis) : la ligne d'état suit la position"
  handleKey: ev [
    "le pager a traité la touche : mettre à jour la ligne d'état"
    ((window focusView == pager) and: [pager handleKey: ev]) ifTrue: [self updateStatus. ^true].
    ^false
  ]
  "occurrence suivante (après le début de la ligne affichée en haut), reprise au début"
  findNext [
    | p |
    lastSearch isEmpty ifTrue: [^self].
    p := pager text find: lastSearch from: pager position + 1.
    p isNil ifTrue: [
      p := pager text find: lastSearch from: 0.
      p isNil ifTrue: [^desktop message: 'Introuvable : ' , lastSearch].
      desktop message: 'Recherche reprise au début'].
    pager goToByte: p.
    self updateStatus
  ]
]


"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array BarFrame Character Fs InputBar Key Object OrderedCollection Regex ShellBlock
  ShellLine SplitView StatusBar String View"
