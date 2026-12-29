"Shell du bureau (ShellTool) en blocs, façon notebook : chaque commande tourne en arrière-plan dans
 son propre processus (la saisie reste libre) et a son bloc (ShellBlock) : en-tête (numéro, prompt,
 commande, état, durée), sortie au fil de l'eau, aperçu du résultat (ShellBlock previewLines, 20
 lignes), pliage, dépliage avec défilement propre au bloc. Le résultat reste un objet : variable
 _n (numéro du bloc), `out at: n`, `_` (dernier résultat), menu du bloc (ouvrir dans une fenêtre,
 inspecter, éditeur, copier, relancer, modifier, épingler, supprimer), lignes liées (ls, grep…).
 Règle d'état : une commande part avec le répertoire et les variables du shell au moment de son
 lancement ; cd et env at:put: valent pour les commandes lancées après leur fin."

"sortie du ShellTool : texte en lecture seule, non focalisable ; des lignes peuvent être liées à un
 objet (ShellLine : FileEntry, GrepMatch, Job…), leur partie cliquable mise en évidence ; un clic
 (au relâchement) sur une ligne liée appelle onLink: [:objet :x :y | ] (coordonnées de l'écran) ;
 selectedLink = ligne liée choisie au clavier (dessinée en inverse)"
TextView subclass: OutputView [
  | links removed onLink selectedLink |
  canFocus [ ^false ]
  onLink: aBlock [ onLink := aBlock ]
  links [ ^links ifNil: [links := Dictionary new] ]
  removed [ ^removed ifNil: [0] ]
  "ajoute une ligne (ShellLine) ; liée, elle retient son objet"
  appendShellLine: aShellLine [
    self appendLine: aShellLine text.
    aShellLine isLink ifTrue: [self links at: self removed + self lineCount put: aShellLine]
  ]
  "lien de la ligne r (à partir de 0), nil si elle n'est pas liée"
  linkAtRow: r [ ^self links at: self removed + r + 1 ifAbsent: [nil] ]
  "lignes liées (indices à partir de 0), dans l'ordre"
  linkedRows [ ^(self links keys collect: [:k | k - self removed - 1]) asArray sort; yourself ]
  selectedLink [ ^selectedLink ]
  selectedLink: r [ selectedLink := r. r isNil ifFalse: [self scrollToRow: r] ]
  scrollToRow: r [
    r < top ifTrue: [top := r].
    r >= (top + self visibleRows) ifTrue: [top := r - self visibleRows + 1]
  ]
  keepLast: n [
    | before gone |
    before := self lineCount.
    super keepLast: n.
    gone := before - self lineCount.
    gone > 0 ifTrue: [
      removed := self removed + gone.
      (self links keys select: [:k | k <= removed]) do: [:k | links removeKey: k].
      (selectedLink notNil and: [selectedLink < gone]) ifTrue: [selectedLink := nil].
      selectedLink isNil ifFalse: [selectedLink := selectedLink - gone]]
  ]
  text: aString [ super text: aString. links := nil. removed := 0. selectedLink := nil ]
  drawOn: c [
    | t |
    super drawOn: c.
    t := self theme.
    0 to: (self visibleRows min: self lineCount - top) - 1 do: [:y | | l line x a |
      l := self linkAtRow: top + y.
      (l notNil and: [l from > 0]) ifTrue: [
        line := self lineAt: top + y.
        x := (Utf8 columnsOf: (line copyFrom: 1 to: l from - 1)) - left.
        a := l object shellLinkAttr ifNil: [t normal + Attr underline].
        top + y = selectedLink ifTrue: [a := t selectedFocus].
        x >= 0 ifTrue: [c text: (line copyFrom: l from to: (l to min: line size)) x: x y: y attr: a]]]
  ]
  handleMouse: m [
    | l |
    (m isLeft and: [m isPress or: [m isRelease]]) ifTrue: [
      l := self linkAtRow: top + m y.
      l notNil ifTrue: [
        (m isRelease and: [onLink notNil]) ifTrue: [onLink value: l object value: self absoluteX + m x value: self absoluteY + m y].
        ^true]].
    ^super handleMouse: m
  ]
]


"sortie d'une commande, écrite par son processus : ajoutée à son bloc par la file du bureau"
Object subclass: ShellOutput [
  | tool block |
  ShellOutput class >> on: aShellTool block: aShellBlock [ ^self basicNew setTool: aShellTool block: aShellBlock ]
  setTool: aShellTool block: aShellBlock [ tool := aShellTool. block := aShellBlock ]
  nextPutAll: aString [
    aString isEmpty ifTrue: [^aString].
    "sans outil (REPL, arrière-plan) : directement dans le bloc"
    tool isNil
      ifTrue: [block appendLive: aString]
      ifFalse: [tool post: [block appendLive: aString. tool changed]].
    ^aString
  ]
  nextPut: c [ ^self nextPutAll: (String with: c) ]
  nl [ ^self nextPutAll: (String with: (Character value: 10)) ]
  cr [ ^self nl ]
  tab [ ^self nextPutAll: (String with: (Character value: 9)) ]
  space [ ^self nextPutAll: ' ' ]
  print: anObject [ ^self nextPutAll: anObject printString ]
  show: aString [ ^self nextPutAll: aString displayString ]
  showCr: aString [ self show: aString. ^self nl ]
  display: anObject [ ^self nextPutAll: anObject displayString ]
  flush [ ]
]

"--- un bloc : une commande et son résultat (un objet)"
Object subclass: ShellBlock [
  | number line cwd prompt state value error live liveLines lines total start stop job pinned folded expanded scroll interrupted envAtLaunch frames debugErrors |
  Counter := AtomicValue value: 0.
  All := nil.
  PreviewLines := 20.
  ExpandedLines := 500.
  LiveLimit := 200000.
  ShellBlock class >> all [ ^All ifNil: [All := Dictionary new] ]
  "bloc numéro n (tous les shells du bureau et le REPL partagent la numérotation), nil sinon"
  ShellBlock class >> at: n [ ^self all at: n ifAbsent: [nil] ]
  ShellBlock class >> previewLines [ ^PreviewLines ]
  ShellBlock class >> previewLines: n [ PreviewLines := n ]
  "lignes gardées pour un bloc déplié (au-delà : ouvrir dans une fenêtre)"
  ShellBlock class >> expandedLines [ ^ExpandedLines ]
  ShellBlock class >> line: aString cwd: dir prompt: p [
    "numéro attribué atomiquement : deux shells qui lancent une commande en même temps ont des
     numéros différents"
    ^self new setNumber: Counter incrementAndGet line: aString cwd: dir prompt: p
  ]
  setNumber: n line: aString cwd: dir prompt: p [
    number := n. line := aString. cwd := dir. prompt := p.
    state := #waiting. live := ''. lines := #(). total := 0.
    pinned := false. folded := false. expanded := false. scroll := 0. interrupted := false.
    self class all at: n put: self
  ]
  number [ ^number ]
  line [ ^line ]
  cwd [ ^cwd ]
  prompt [ ^prompt ]
  "#waiting (file d'attente) #running #done #failed #interrupted"
  state [ ^state ]
  value [ ^value ]
  error [ ^error ]
  "pile de l'erreur en texte (nil : pas d'erreur, ou débogueur)"
  frames [ ^frames ]
  "vrai : une erreur de la commande ouvre le débogueur (Relancer dans le débogueur)"
  debugErrors [ ^debugErrors == true ]
  debugErrors: aBoolean [ debugErrors := aBoolean ]
  job [ ^job ]
  envAtLaunch [ ^envAtLaunch ]
  envAtLaunch: aDictionary [ envAtLaunch := aDictionary ]
  isRunning [ ^state == #running or: [state == #waiting] ]
  isDone [ ^self isRunning not ]
  succeeded [ ^state == #done ]
  isPinned [ ^pinned ]
  pinned: aBoolean [ pinned := aBoolean ]
  isFolded [ ^folded ]
  folded: aBoolean [ folded := aBoolean ]
  toggleFold [ folded := folded not ]
  isExpanded [ ^expanded ]
  expanded: aBoolean [ expanded := aBoolean. scroll := 0. aBoolean ifTrue: [folded := false] ]
  scroll [ ^scroll ]
  scroll: n [ scroll := n max: 0 ]
  variableName [ ^'_' , number printString ]
  "lancement : l'état passe à #running avant que le calcul ne parte (il peut finir avant que
   ToolJob ne rende la main : finish: est alors déjà passé, started: ne change plus l'état)"
  starting [ state := #running. start := Delay millisecondClock ]
  started: aJob [ state == #running ifTrue: [job := aJob] ]
  "résultat d'une évaluation déjà faite (REPL au premier plan)"
  finishWith: anObject [
    start := stop := Delay millisecondClock.
    self finish: (Array with: true with: anObject with: '') preview: nil
  ]
  "évaluation dans un processus à part, sans bureau (REPL : ligne finie par &)"
  startInBackground [
    | p |
    p := [| r |
      r := ToolEval evaluateShell: line for: nil live: (ShellOutput on: nil block: self).
      ((r at: 1) and: [(r at: 2) isKindOf: Command]) ifTrue: [
        r := [Array with: true with: (r at: 2) value with: (r at: 3)] on: Error do: [:e | Array with: false with: (ToolEval describe: e) with: (r at: 3) with: (ToolEval framesTextOf: e)]].
      self finish: r preview: (ShellTool previewOf: r)] newProcess.
    p priority: Processor userSchedulingPriority.
    p name: 'bloc ' , number printString.
    self starting.
    self started: (ProcessJob on: p).
    p resume
  ]
  interrupt [ job isNil ifFalse: [interrupted := true. job interrupt] ]
  abort [ job isNil ifFalse: [job abort. job := nil. state := #interrupted. stop := Delay millisecondClock] ]
  "durée en ms (jusqu'à maintenant s'il tourne ; nil s'il n'est pas parti)"
  duration [ start isNil ifTrue: [^nil]. ^(stop ifNil: [Delay millisecondClock]) - start ]
  durationString [
    | d |
    d := self duration.
    d isNil ifTrue: [^''].
    d < 1000 ifTrue: [^d printString , ' ms'].
    ^(d // 1000) printString , ',' , (d \\ 1000 // 100) printString , ' s'
  ]
  "sortie au fil de l'eau (gardée jusqu'à LiveLimit octets, les plus récents)"
  appendLive: aString [
    live := live , aString.
    live size > LiveLimit ifTrue: [live := live copyFrom: live size - LiveLimit + 1 to: live size].
    liveLines := nil
  ]
  live [ ^live ]
  liveShellLines [
    | t |
    liveLines isNil ifFalse: [^liveLines].
    t := live.
    (t notEmpty and: [t last value = 10]) ifTrue: [t := t copyFrom: 1 to: t size - 1].
    ^liveLines := t isEmpty ifTrue: [#()] ifFalse: [t withoutAnsi linesWithFinal asArray collect: [:l | ShellLine text: l]]
  ]
  "fin : r = #(réussi valeur-ou-message sortie), p = #(lignes total) (nil : erreur)"
  finish: r preview: p [
    stop := Delay millisecondClock.
    job := nil.
    (r at: 1)
      ifTrue: [state := #done. value := r at: 2.
        Smalltalk at: self variableName put: value.
        Smalltalk at: '_' put: value]
      ifFalse: [state := interrupted ifTrue: [#interrupted] ifFalse: [#failed]. error := r at: 2.
        frames := r size >= 4 ifTrue: [r at: 4] ifFalse: [nil]].
    p isNil ifFalse: [lines := p at: 1. total := p at: 2]
  ]
  "le bloc est oublié (plus de variable _n)"
  forget [
    self class all removeKey: number ifAbsent: [nil].
    (Smalltalk includesKey: self variableName) ifTrue: [Smalltalk removeKey: self variableName]
  ]
  "lignes du résultat : aperçu calculé à la fin (ShellLine), ou le message d'erreur"
  resultLines [
    state == #failed ifTrue: [^Array with: (ShellLine text: 'Erreur : ' , (error isString ifTrue: [error] ifFalse: [error printString]))].
    state == #interrupted ifTrue: [^Array with: (ShellLine text: 'Interrompu')].
    ^lines
  ]
  isErrorLine: aShellLine [ ^(state == #failed or: [state == #interrupted]) and: [self resultLines includes: aShellLine] ]
  "toutes les lignes du corps : sortie au fil de l'eau puis résultat"
  bodyLines [ ^self liveShellLines , self resultLines ]
  "le résultat a-t-il plus de lignes que celles gardées ?"
  isTruncated [ ^state == #done and: [total isNil or: [total > lines size]] ]
  hiddenResultLines [ ^total isNil ifTrue: [nil] ifFalse: [total - lines size max: 0] ]
  "texte du bloc : sortie puis résultat (texte complet pour une chaîne)"
  fullText [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 256).
    s nextPutAll: live.
    (live notEmpty and: [live last value ~= 10]) ifTrue: [s nextPutAll: nl].
    (state == #done and: [value isString])
      ifTrue: [s nextPutAll: value]
      ifFalse: [self resultLines do: [:l | s nextPutAll: l text; nextPutAll: nl]].
    ^s contents
  ]
  headerText [ ^(folded ifTrue: ['▸ '] ifFalse: ['▾ ']) , '[' , number printString , '] ' , prompt , line ]
  statusText [
    state == #waiting ifTrue: [^'… en attente'].
    state == #running ifTrue: [^'⟳ ' , self durationString].
    state == #done ifTrue: [^'✓ ' , self durationString].
    state == #interrupted ifTrue: [^'■ ' , self durationString].
    ^'✗ ' , self durationString
  ]
  printOn: aStream [ aStream nextPutAll: 'ShellBlock('; print: number; space; nextPutAll: line; nextPut: $) ]
]

"--- vue des blocs : liste verticale de hauteur variable, défilement global (suit la fin tant qu'on
 n'est pas remonté), défilement propre à un bloc déplié (molette dans son corps, barre à droite) ;
 un clic (au relâchement) sur un en-tête = menu du bloc, sur une ligne liée = menu de l'objet, sur
 « … N lignes de plus » = déplier (ou ouvrir dans une fenêtre si le résultat est tronqué)"
View subclass: ShellBlocksView [
  | tool top follow selection |
  tool: aShellTool [ tool := aShellTool. top := 0. follow := true ]
  canFocus [ ^false ]
  blocks [ ^tool blocks ]
  top [ ^top ]
  follow: aBoolean [ follow := aBoolean ]
  "sélection au clavier : #(bloc genre indice) (genre #header #line #more), nil sinon"
  selection [ ^selection ]
  selection: anArray [ selection := anArray. anArray isNil ifFalse: [follow := false. self scrollToSelection] ]
  maxExpanded [ ^(bounds height - 2) max: 3 ]
  bodyRowsOf: b [
    | n |
    n := b bodyLines size.
    ^b isExpanded ifTrue: [n min: self maxExpanded] ifFalse: [n min: ShellBlock previewLines]
  ]
  hasMoreRow: b [
    b isExpanded ifTrue: [^b isTruncated].
    ^b bodyLines size > ShellBlock previewLines or: [b isTruncated]
  ]
  heightOf: b [
    b isFolded ifTrue: [^1].
    ^1 + (self bodyRowsOf: b) + ((self hasMoreRow: b) ifTrue: [1] ifFalse: [0])
  ]
  totalHeight [ ^self blocks inject: 0 into: [:a :b | a + (self heightOf: b)] ]
  moreText: b [
    | n h |
    h := b hiddenResultLines.
    b isExpanded ifTrue: [^h isNil
      ifTrue: ['… suite : ouvrir dans une fenêtre']
      ifFalse: ['… ' , h printString , ' lignes de plus : ouvrir dans une fenêtre']].
    n := b bodyLines size - ShellBlock previewLines max: 0.
    h isNil ifTrue: [^'… ' , (n > 0 ifTrue: [n printString , ' lignes de plus, puis la suite'] ifFalse: ['suite']) , ' (clic : déplier)'].
    ^'… ' , (n + h) printString , ' lignes de plus (clic : déplier)'
  ]
  "rangées du bloc b : #(genre indice texte ShellLine-ou-nil), indice = ligne du corps (1..)"
  rowsOf: b [
    | r body first k |
    r := OrderedCollection new.
    r add: (Array with: #header with: 0 with: b headerText with: nil).
    b isFolded ifTrue: [^r].
    body := b bodyLines.
    first := b isExpanded ifTrue: [(b scroll min: (body size - self maxExpanded max: 0))] ifFalse: [0].
    b isExpanded ifTrue: [b scroll: first].
    k := self bodyRowsOf: b.
    1 to: k do: [:i | | l | l := body at: first + i. r add: (Array with: #line with: first + i with: l text with: l)].
    (self hasMoreRow: b) ifTrue: [r add: (Array with: #more with: 0 with: (self moreText: b) with: nil)].
    ^r
  ]
  "rangée à la ligne y de la vue : #(bloc genre indice ShellLine), nil si aucune"
  hitAt: y [
    | row bs b h e |
    row := top + y.
    row < 0 ifTrue: [^nil].
    bs := self blocks.
    1 to: bs size do: [:i |
      b := bs at: i.
      h := self heightOf: b.
      row < h ifTrue: [e := (self rowsOf: b) at: row + 1. ^Array with: b with: (e at: 1) with: (e at: 2) with: (e at: 4)].
      row := row - h].
    ^nil
  ]
  "première rangée (globale) du bloc b"
  rowOfBlock: b [
    | r bs |
    r := 0.
    bs := self blocks.
    1 to: bs size do: [:i | (bs at: i) == b ifTrue: [^r]. r := r + (self heightOf: (bs at: i))].
    ^r
  ]
  "rangées sélectionnables au clavier, dans l'ordre : en-têtes, lignes liées, « … plus »"
  selectables [
    | r |
    r := OrderedCollection new.
    self blocks do: [:b |
      (self rowsOf: b) do: [:e |
        ((e at: 1) ~~ #line or: [(e at: 4) isLink]) ifTrue: [r add: (Array with: b with: (e at: 1) with: (e at: 2))]]].
    ^r
  ]
  scrollToSelection [
    | b row k |
    selection isNil ifTrue: [^self].
    b := selection at: 1.
    row := self rowOfBlock: b.
    k := 0.
    (self rowsOf: b) doWithIndex: [:e :i | ((e at: 1) == (selection at: 2) and: [(e at: 2) = (selection at: 3)]) ifTrue: [k := i - 1]].
    row := row + k.
    row < top ifTrue: [top := row].
    row >= (top + bounds height) ifTrue: [top := row - bounds height + 1]
  ]
  scrollBy: n [
    | maxTop |
    maxTop := self totalHeight - bounds height max: 0.
    top := ((top + n) max: 0) min: maxTop.
    follow := top >= maxTop
  ]
  "texte de toutes les rangées, sans l'état ni la durée des en-têtes (tests)"
  renderedLines [
    | r |
    r := OrderedCollection new.
    self blocks do: [:b | (self rowsOf: b) do: [:e | r add: (e at: 3)]].
    ^r asArray
  ]
  renderedText [ ^self renderedLines inject: '' into: [:a :l | a isEmpty ifTrue: [l] ifFalse: [a , (String with: (Character value: 10)) , l]] ]
  drawOn: c [
    | t y maxTop |
    t := self theme.
    c fill: c bounds attr: t normal.
    maxTop := self totalHeight - bounds height max: 0.
    (follow or: [top > maxTop]) ifTrue: [top := maxTop].
    y := 0 - top.
    self blocks do: [:b | | h |
      h := self heightOf: b.
      (y + h > 0 and: [y < bounds height]) ifTrue: [self drawBlock: b at: y on: c].
      y := y + h]
  ]
  drawBlock: b at: y0 on: c [
    | t rows y body overflow |
    t := self theme.
    rows := self rowsOf: b.
    body := b bodyLines size.
    overflow := b isExpanded and: [body > self maxExpanded].
    rows doWithIndex: [:e :i | | kind sel a st w l |
      y := y0 + i - 1.
      (y >= 0 and: [y < bounds height]) ifTrue: [
        kind := e at: 1.
        sel := selection notNil and: [(selection at: 1) == b and: [(selection at: 2) == kind and: [(selection at: 3) = (e at: 2)]]].
        kind == #header ifTrue: [
          a := b isRunning ifTrue: [(Attr fg: 11) + Attr bold] ifFalse: [b succeeded ifTrue: [Attr bold] ifFalse: [t error]].
          sel ifTrue: [a := t selectedFocus].
          st := b statusText , (b isPinned ifTrue: [' ·'] ifFalse: ['']).
          w := Utf8 columnsOf: st.
          c fill: (Rect x: 0 y: y width: c width height: 1) attr: (sel ifTrue: [a] ifFalse: [t normal]).
          c text: (e at: 3) x: 0 y: y width: (c width - w - 1 max: 0) attr: a.
          c text: st x: (c width - w max: 0) y: y attr: (sel ifTrue: [a] ifFalse: [Attr fg: 8])].
        kind == #line ifTrue: [
          l := e at: 4.
          a := (b isErrorLine: l) ifTrue: [t error] ifFalse: [t normal].
          c text: (e at: 3) x: 2 y: y width: (c width - 3 max: 0) attr: a.
          (l isLink and: [l from > 0]) ifTrue: [ | x2 la seg |
            x2 := 2 + (Utf8 columnsOf: ((e at: 3) copyFrom: 1 to: l from - 1)).
            la := l object shellLinkAttr ifNil: [t normal + Attr underline].
            sel ifTrue: [la := t selectedFocus].
            "largeur de la partie liée seulement (text:x:y:width:attr: complète avec l'attribut jusqu'à
             la largeur donnée : le soulignement irait jusqu'au bord)"
            seg := (e at: 3) copyFrom: l from to: (l to min: (e at: 3) size).
            c text: seg x: x2 y: y width: ((Utf8 columnsOf: seg) min: (c width - x2 - 1 max: 0)) attr: la].
          (sel and: [l from = 0]) ifTrue: [c text: (e at: 3) x: 2 y: y width: (c width - 3 max: 0) attr: t selectedFocus].
          overflow ifTrue: [self drawScrollbarFor: b row: (e at: 2) - b scroll at: y on: c]].
        kind == #more ifTrue: [
          c text: (e at: 3) x: 2 y: y width: (c width - 3 max: 0) attr: (sel ifTrue: [t selectedFocus] ifFalse: [Attr fg: 8])]]]
  ]
  "colonne de la barre de défilement d'un bloc déplié : à droite, ou à gauche (réglage scrollSide du
   thème ; le corps commence à la colonne 2, la colonne 0 est libre)"
  barX [ ^self theme scrollSide == #left ifTrue: [0] ifFalse: [bounds width - 1] ]
  "{position. taille} de l'ascenseur d'un bloc déplié, en rangées du corps visible"
  thumbOf: b [
    | n h len |
    n := b bodyLines size. h := self maxExpanded.
    len := (h * h // n) max: 1.
    ^{(b scroll * (h - len)) // ((n - h) max: 1). len}
  ]
  "barre de défilement d'un bloc déplié : rangée i (1..) du corps visible ; en natif, la décoration
   #scroll (comme ScrollView), notée une fois, à la première rangée visible de la barre"
  drawScrollbarFor: b row: i at: y on: c [
    | t in x |
    t := self thumbOf: b.
    x := self barX.
    in := i - 1 between: t first and: t first + t last - 1.
    c text: (in ifTrue: [' '] ifFalse: ['│']) x: x y: y attr: (in ifTrue: [Attr inverse] ifFalse: [Attr fg: 8]).
    (c isDecorating and: [i = 1 or: [y = 0]]) ifTrue: [
      c decorate: #scroll rect: (Rect x: x y: y - i + 1 width: 1 height: self maxExpanded) data: t]
  ]
  "clic ou tirer sur la barre d'un bloc déplié : le corps défile à la position du point ; h : la
   rangée touchée (hitAt:) ; true si l'événement était pour la barre"
  scrollBarMouse: m hit: h [
    | b n i rows |
    b := h at: 1.
    (m x = self barX and: [(h at: 2) == #line and: [b isExpanded and: [(n := b bodyLines size) > self maxExpanded]]]) ifFalse: [^false].
    "relâché sur la barre : rien d'autre (pas de clic sur la ligne)"
    m isRelease ifTrue: [^true].
    rows := self maxExpanded.
    i := (h at: 3) - b scroll.
    b scroll: (n - rows) * (i - 1) // (rows - 1 max: 1).
    ^true
  ]
  handleMouse: m [
    | h b |
    (m isWheelUp or: [m isWheelDown]) ifTrue: [
      h := self hitAt: m y.
      b := h isNil ifTrue: [nil] ifFalse: [h at: 1].
      (h notNil and: [b notNil and: [b isExpanded and: [(h at: 2) == #line and: [b bodyLines size > self maxExpanded]]]])
        ifTrue: [b scroll: (b scroll + (m isWheelUp ifTrue: [-3] ifFalse: [3]) min: b bodyLines size - self maxExpanded)]
        ifFalse: [self scrollBy: (m isWheelUp ifTrue: [-3] ifFalse: [3])].
      ^true].
    m isLeft ifTrue: [
      h := self hitAt: m y.
      (h notNil and: [self scrollBarMouse: m hit: h]) ifTrue: [^true]].
    (m isLeft and: [m isRelease]) ifTrue: [
      h := self hitAt: m y.
      h isNil ifFalse: [tool clicked: h atX: self absoluteX + m x y: self absoluteY + m y]].
    ^true
  ]
]

"--- visionneuses : un résultat dans sa propre fenêtre, selon son type (ResultViewer register:with:
 pour une classe à soi) : texte → éditeur en lecture seule (recherche Ctrl-F), FileText → pager,
 collection → liste (Entrée : inspecter l'élément), autre → Inspecteur"
Object subclass: ResultViewer [
  Viewers := nil.
  ResultViewer class >> viewers [ ^Viewers ifNil: [Viewers := OrderedCollection new] ]
  "aBlock value: objet value: bureau value: titre ; les dernières inscrites sont essayées d'abord"
  ResultViewer class >> register: aClass with: aBlock [ self viewers addFirst: aClass -> aBlock ]
  ResultViewer class >> open: anObject title: aString in: aDesktop [
    | v |
    v := self viewers detect: [:a | anObject isKindOf: a key] ifNone: [nil].
    v isNil ifFalse: [^v value value: anObject value: aDesktop value: aString].
    (anObject isKindOf: (Smalltalk at: #FileText ifAbsent: [UndefinedObject])) ifTrue: [^(Smalltalk at: #FileTextViewer) openIn: aDesktop on: anObject].
    anObject isString ifTrue: [^self openText: anObject title: aString in: aDesktop].
    ((anObject isKindOf: Collection) and: [anObject isSymbol not]) ifTrue: [^CollectionViewer openIn: aDesktop on: anObject title: aString].
    ^Inspector inspect: anObject in: aDesktop
  ]
  ResultViewer class >> openText: aString title: t in: aDesktop [
    | e |
    e := TextEditor openIn: aDesktop.
    e sync: [e setText: aString name: t. e view readOnly: true].
    ^e
  ]
]

"liste des éléments d'une collection (libellés tronqués) ; Entrée ou clic : inspecter l'élément"
Application subclass: CollectionViewer [
  | window list collection |
  CollectionViewer class >> appName [ ^'Collection' ]
  CollectionViewer class >> appDescription [ ^'éléments d''une collection ; Entrée : inspecter' ]
  CollectionViewer class >> appCategory [ ^'Développement' ]
  CollectionViewer class >> openIn: aDesktop on: aCollection title: aString [ ^self runNew: [:app | app openIn: aDesktop on: aCollection title: aString] in: aDesktop ]
  openIn: aDesktop on: aCollection title: aString [
    self attachTo: aDesktop.
    collection := aCollection.
    list := NavList new.
    list displayBlock: [:e | ToolEval print: e max: 300].
    list items: aCollection asArray.
    list onOpen: [:e | self openElement: e].
    window := self open: list title: aString , ' (' , aCollection size printString , ')'.
    window menuBlock: [self contextMenuEntries].
    window focusView: list.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  openElement: e [ ^Inspector inspect: e in: desktop ]
]

"--- shell : blocs + ligne de commande ; chaque shell garde son répertoire et ses variables"
Application subclass: ShellTool [
  | window view input cwd number keep blocks queue |
  ShellTool class >> appName [ ^'Shell' ]
  ShellTool class >> appDescription [ ^'commandes en blocs, en arrière-plan, résultats cliquables' ]
  ShellTool class >> appCategory [ ^'Système' ]
  ShellTool class >> defineActions: a [
    super defineActions: a.
    ((a name: #interrupt label: 'Interrompre' do: [:t | t interruptTarget interrupt]) category: 'Commandes'; yourself)
      enabled: [:t | t interruptTarget notNil].
    (a name: #interruptAll label: 'Interrompre tout' do: [:t | t blocks do: [:b | b interrupt]]) category: 'Commandes'.
    (a name: #selectLast label: 'Choisir un bloc' do: [:t | t selectLast]) category: 'Blocs'.
    (a name: #clearBlocks label: 'Effacer (les blocs terminés)' do: [:t | t clearBlocks]) category: 'Blocs'.
    (a name: #foldAll label: 'Tout replier' do: [:t | t foldAll: true]) category: 'Blocs'.
    (a name: #unfoldAll label: 'Tout déplier' do: [:t | t foldAll: false]) category: 'Blocs'
  ]
  ShellTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-C' to: #interrupt.
    k bind: 'Ctrl-Up' to: #selectLast
  ]
  start [ self openIn: desktop ]
  foldAll: aBoolean [ blocks do: [:b | b folded: aBoolean]. self changed ]
  "bloc qu'interrompt Ctrl-C : celui choisi s'il tourne, sinon le dernier lancé qui tourne (nil : aucun,
   Ctrl-C copie)"
  interruptTarget [
    | b |
    b := view selection isNil ifTrue: [nil] ifFalse: [(view selection at: 1) isRunning ifTrue: [view selection at: 1] ifFalse: [nil]].
    b isNil ifTrue: [b := blocks reverse detect: [:x | x isRunning] ifNone: [nil]].
    ^b
  ]
  Count := 0.
  MaxRunning := 8.
  MaxBlocks := 200.
  ShellTool class >> openIn: aDesktop [ ^self runNew: [:app | app openIn: aDesktop] in: aDesktop ]
  ShellTool class >> maxRunning [ ^MaxRunning ]
  ShellTool class >> maxRunning: n [ MaxRunning := n ]
  ShellTool class >> maxBlocks [ ^MaxBlocks ]
  ShellTool class >> maxBlocks: n [ MaxBlocks := n ]
  window [ ^window ]
  view [ ^view ]
  "compatibilité : la vue des résultats"
  output [ ^view ]
  input [ ^input ]
  cwd [ ^cwd ]
  blocks [ ^blocks ]
  openIn: aDesktop [
    | split |
    self attachTo: aDesktop.
    Count := Count + 1.
    number := Count.
    cwd := Fs cwdOrNil.
    "variables d'environnement propres à ce shell (export dans un shell : pas dans les autres)"
    keep := ToolJob newState.
    blocks := OrderedCollection new.
    queue := OrderedCollection new.
    view := ShellBlocksView new tool: self.
    input := LineInput new.
    input onAccept: [:line | self run: line].
    input completer: [:text :n | self completionFor: text cursor: n].
    input onCompletions: [:c | self showCompletions: c].
    split := SplitView vertical: (Array with: view with: input).
    split weights: #(1 -1).
    window := self open: split title: self titleString.
    window menuBlock: [self menuEntries].
    "rangée choisie (Ctrl-↑) : ↑↓, Entrée, Espace, m, Échap (mode de sélection, pas des raccourcis)"
    window onKey: [:ev | view selection notNil and: [self selectionKey: ev]].
    window onClose: [:w | blocks do: [:b | b abort]].
    window focusView: input.
    ^self
  ]
  menuEntries [ ^self contextMenuEntries ]
  "Tab dans la saisie : noms, messages, chemins relatifs au répertoire de ce shell (ShellCompleter)"
  completionFor: text cursor: n [ ^ShellCompleter new commands: #(':clear'); directory: cwd; complete: text cursor: n ]
  "plusieurs candidats sans début commun : menu au-dessus de la saisie, l'entrée choisie est insérée"
  showCompletions: c [
    | ls entries |
    ls := c labels.
    ls size > ShellCompleter maxListed ifTrue: [ls := ls copyFrom: 1 to: ShellCompleter maxListed].
    entries := ls collect: [:l | l -> [input setCompleted: (c replace: input text with: (c insertFor: l))]].
    desktop openMenu: entries asArray
      atX: input absoluteX + (Utf8 widthOf: input text upTo: c start) y: input absoluteY - (entries size min: 12) - 2
  ]
  "une commande tourne-t-elle encore ?"
  isRunning [ ^blocks anySatisfy: [:b | b isRunning] ]
  runningCount [ ^(blocks select: [:b | b state == #running]) size ]
  changed [ desktop invalidate ]
  "Ctrl-C : interrompt le bloc choisi (sinon le dernier lancé qui tourne) ; Ctrl-↑ : choisir un bloc
   ou une ligne liée (↑↓, Entrée = ouvrir / plier, Espace = plier, m ou Maj-F10 = menu, Échap)"
  selectLast [
    | s |
    s := view selectables.
    s isEmpty ifTrue: [^desktop message: 'Aucun bloc'].
    view selection: s last
  ]
  selectionKey: ev [
    | c s i e b |
    c := Key code: ev.
    s := view selectables.
    i := 0.
    s doWithIndex: [:x :k | (i = 0 and: [(x at: 1) == (view selection at: 1) and: [(x at: 2) == (view selection at: 2) and: [(x at: 3) = (view selection at: 3)]]]) ifTrue: [i := k]].
    c = Key up ifTrue: [i > 1 ifTrue: [view selection: (s at: i - 1)]. ^true].
    c = Key down ifTrue: [(i > 0 and: [i < s size]) ifTrue: [view selection: (s at: i + 1)]. ^true].
    c = Key escape ifTrue: [view selection: nil. ^true].
    e := view selection.
    b := e at: 1.
    c = 32 ifTrue: [b toggleFold. view selection: (Array with: b with: #header with: 0). ^true].
    c = Key enter ifTrue: [self activate: e. ^true].
    (c = 109 or: [c = (Key function: 10) and: [Key shift: ev]]) ifTrue: [
      self menuFor: e atX: view absoluteX + 2 y: view absoluteY + (view rowOfBlock: b) - view top + 1.
      ^true].
    view selection: nil.
    ^false
  ]
  "Entrée sur une rangée choisie : en-tête = plier / déplier, ligne liée = action par défaut,
   « … plus » = déplier ou fenêtre"
  activate: e [
    | b |
    b := e at: 1.
    (e at: 2) == #header ifTrue: [b toggleFold. ^self changed].
    (e at: 2) == #more ifTrue: [^self moreClicked: b].
    (self lineOf: b at: (e at: 3)) ifNotNil: [:l | l object ifNotNil: [:o |
      view selection: nil. o shellDefaultActionIn: self]]
  ]
  menuFor: e atX: x y: y [
    | l |
    (e at: 2) == #header ifTrue: [^self openBlockMenu: (e at: 1) atX: x y: y].
    (e at: 2) == #line ifTrue: [
      l := self lineOf: (e at: 1) at: (e at: 3).
      (l notNil and: [l isLink]) ifTrue: [^self openActionsFor: l object atX: x y: y]].
    ^self moreClicked: (e at: 1)
  ]
  "ligne i du corps du bloc b, nil si elle n'existe plus"
  lineOf: b at: i [
    | ls |
    ls := b bodyLines.
    ^(i between: 1 and: ls size) ifTrue: [ls at: i] ifFalse: [nil]
  ]
  "clic (relâchement) dans la vue : h = #(bloc genre indice ShellLine)"
  clicked: h atX: x y: y [
    (h at: 2) == #header ifTrue: [^self openBlockMenu: (h at: 1) atX: x y: y].
    (h at: 2) == #more ifTrue: [^self moreClicked: (h at: 1)].
    ((h at: 4) notNil and: [(h at: 4) isLink]) ifTrue: [^self openActionsFor: (h at: 4) object atX: x y: y]
  ]
  moreClicked: b [
    b isExpanded ifTrue: [^self viewResult: b].
    b expanded: true.
    self changed
  ]
  "menu du bloc ; sa première entrée (plier / déplier) est sous le pointeur : double-clic"
  openBlockMenu: b atX: x y: y [ desktop openMenu: (self blockActions: b) atX: x - 1 y: y - 1 ]
  blockActions: b [
    | r |
    r := OrderedCollection new.
    r add: (b isFolded ifTrue: ['Déplier'] ifFalse: ['Replier']) -> [b toggleFold. self changed].
    b isRunning ifTrue: [r add: 'Interrompre (Ctrl-C)' -> [b interrupt]].
    b isDone ifTrue: [
      (b isExpanded or: [view hasMoreRow: b]) ifTrue: [
        r add: (b isExpanded ifTrue: ['Aperçu (' , ShellBlock previewLines printString , ' lignes)'] ifFalse: ['Tout afficher']) -> [b expanded: b isExpanded not. self changed]].
      b succeeded ifTrue: [
        r add: 'Ouvrir dans une fenêtre' -> [self viewResult: b];
          add: 'Inspecter' -> [self inspect: b value];
          add: 'Insérer ' , b variableName -> [self insertText: b variableName]].
      (b value isKindOf: (Smalltalk at: #FileText)) ifFalse: [r add: 'Ouvrir dans l''éditeur' -> [self openText: b fullText title: b line]].
      r
        add: 'Copier le résultat' -> [self copyText: b fullText].
      b state == #failed ifTrue: [
        b frames isNil ifFalse: [r add: 'Voir la pile' -> [self openText: b frames title: 'Pile : ' , b line]].
        r add: 'Relancer dans le débogueur' -> [self runDebugging: b line]]].
    r add: 'Copier la commande' -> [self copyText: b line];
      add: 'Relancer' -> [self runCommand: b line];
      add: 'Modifier' -> [self editCommand: b line];
      add: (b isPinned ifTrue: ['Désépingler'] ifFalse: ['Épingler (jamais oublié)']) -> [b pinned: b isPinned not. self changed].
    b isDone ifTrue: [r add: 'Supprimer le bloc' -> [self removeBlock: b]].
    ^r asArray
  ]
  viewResult: b [
    b succeeded ifFalse: [^self openText: b fullText title: b line].
    ^ResultViewer open: b value title: '[' , b number printString , '] ' , b line in: desktop
  ]
  removeBlock: b [
    b isRunning ifTrue: [^desktop message: 'Le bloc tourne encore (Ctrl-C)'].
    blocks remove: b ifAbsent: [nil].
    b forget.
    view selection notNil ifTrue: [((view selection at: 1) == b) ifTrue: [view selection: nil]].
    self changed
  ]
  "Effacer : les blocs terminés et non épinglés"
  clearBlocks [
    (blocks select: [:b | b isDone and: [b isPinned not]]) do: [:b | blocks remove: b. b forget].
    view selection: nil.
    view follow: true.
    self changed
  ]
  "au-delà de MaxBlocks, les plus anciens blocs terminés et non épinglés sont oubliés"
  trimBlocks [
    [blocks size > MaxBlocks and: [(blocks detect: [:b | b isDone and: [b isPinned not]] ifNone: [nil]) notNil]] whileTrue: [ | b |
      b := blocks detect: [:x | x isDone and: [x isPinned not]].
      blocks remove: b. b forget]
  ]

  "--- actions sur les entrées des résultats (96-shellactions.st)"
  "menu de l'objet ; placé pour que sa première entrée (Ouvrir) soit sous le pointeur : un
   double-clic l'ouvre"
  openActionsFor: anObject atX: x y: y [
    | entries |
    entries := anObject shellActionsIn: self.
    (entries isNil or: [entries isEmpty]) ifTrue: [^self].
    desktop openMenu: entries atX: x - 1 y: y - 1
  ]
  "commande exécutée comme si elle avait été tapée (historique)"
  runCommand: aString [
    | h |
    h := input history.
    (h isEmpty or: [h last ~= aString]) ifTrue: [h add: aString].
    ^self run: aString
  ]
  "la commande relancée ; une erreur ouvre alors le débogueur"
  runDebugging: aString [
    | b |
    b := ShellBlock line: aString cwd: cwd prompt: self prompt.
    b debugErrors: true.
    blocks add: b.
    self trimBlocks.
    view follow: true.
    self start: b.
    self changed.
    ^b
  ]
  insertText: aString [ input insert: aString. window focusView: input ]
  "fichiers déposés sur le shell : leurs chemins, entre apostrophes, à la place du curseur"
  ShellTool class >> acceptsDroppedFiles [ ^true ]
  acceptFiles: paths [
    | w |
    w := WriteStream on: String new.
    paths do: [:p |
      w nextPut: $'.
      p do: [:c | c = $' ifTrue: [w nextPutAll: '''\'''''] ifFalse: [w nextPut: c]].
      w nextPut: $'] separatedBy: [w space].
    self insertText: w contents , ' '
  ]
  copyText: aString [ TextView clipboard: aString. desktop message: 'Copié : ' , (aString size > 60 ifTrue: [(aString copyFrom: 1 to: 60) , '…'] ifFalse: [aString]) ]
  prompt: label initial: text then: aBlock [ desktop prompt: label initial: text then: aBlock ]
  confirm: label then: aBlock [ desktop confirm: label then: aBlock ]
  inspect: anObject [ Inspector inspect: anObject in: desktop ]
  "nouveau shell dans ce répertoire"
  openShellAt: aPath [
    | t |
    t := ShellTool openIn: desktop.
    t setCwd: aPath.
    ^t
  ]
  setCwd: aPath [ cwd := aPath. window title: self titleString ]
  "remet une commande dans la ligne de saisie"
  editCommand: aString [ input text: aString. input moveToEnd. window focusView: input ]
  "texte dans un éditeur (document sans fichier, non modifié)"
  openText: aString title: aTitle [
    | e |
    e := TextEditor openIn: desktop.
    e sync: [e setText: aString name: aTitle].
    ^e
  ]
  titleString [ ^'Shell ', number printString, (cwd isNil ifTrue: [''] ifFalse: [' ', cwd]) ]
  prompt [ ^cwd isNil ifTrue: ['st> '] ifFalse: ['st:', cwd, '> '] ]

  "--- exécution : chaque commande dans son processus, tout de suite (au plus MaxRunning à la fois,
   les suivantes attendent) ; rend le bloc"
  run: line [
    | b |
    line isEmpty ifTrue: [^nil].
    line = ':clear' ifTrue: [^self clearBlocks].
    b := ShellBlock line: line cwd: cwd prompt: self prompt.
    blocks add: b.
    self trimBlocks.
    view selection: nil.
    view follow: true.
    self runningCount >= MaxRunning ifTrue: [queue add: b] ifFalse: [self start: b].
    self changed.
    ^b
  ]
  start: b [
    | dir env0 |
    dir := b cwd.
    "vraie copie : Dictionary>>copy partagerait le stockage avec keep"
    env0 := Dictionary new.
    keep keysAndValuesDo: [:k :x | env0 at: k put: x].
    b envAtLaunch: env0.
    b starting.
    b started: (ToolJob run: [| r env |
        env := Processor activeProcess environment.
        env0 keysAndValuesDo: [:k :v | env at: k put: v].
        dir isNil ifFalse: [[Fs chdir: dir] on: Error do: [:e | ]].
        "sortie au fil de l'eau : Transcript et programmes lancés par run (Fs echoing)"
        env at: #liveOutput put: true.
        env at: #desktop put: desktop.
        env at: #debugErrors put: b debugErrors.
        r := ToolEval evaluateShell: b line for: nil live: (ShellOutput on: self block: b).
        "une commande seule (pwd, ls…) s'évalue ici, dans le répertoire et avec les variables du bloc"
        ((r at: 1) and: [(r at: 2) isKindOf: Command]) ifTrue: [
          r := [Array with: true with: (r at: 2) value with: (r at: 3)] on: Error do: [:e | Array with: false with: (ToolEval describe: e) with: (r at: 3) with: (ToolEval framesTextOf: e)]].
        "aperçu, répertoire et variables : calculés dans le processus de la commande"
        Array with: r with: Fs cwdOrNil with: (self previewOf: r)
          with: (env0 keys asArray collect: [:k | k -> (env at: k ifAbsent: [nil])])]
      in: desktop grace: 0
      then: [:a | self finished: b with: a])
  ]
  "fin d'une commande (dans l'interface) : un cd ou une variable modifiés valent pour la suite"
  finished: b with: a [
    b finish: (a at: 1) preview: (a at: 3).
    (a at: 2) ~= b cwd ifTrue: [cwd := a at: 2. window title: self titleString].
    (a at: 4) do: [:x | (x value ~~ (b envAtLaunch at: x key ifAbsent: [nil])) ifTrue: [keep at: x key put: x value]].
    [queue notEmpty and: [self runningCount < MaxRunning]] whileTrue: [self start: queue removeFirst].
    self changed.
    "un programme interactif (run tty:) a pu écrire sur le terminal"
    desktop repaint
  ]
  previewOf: r [ ^self class previewOf: r ]
  "aperçu du résultat : #(lignes total) (au plus ShellBlock expandedLines lignes), nil si erreur"
  ShellTool class >> previewOf: r [
    | p ls |
    (r at: 1) ifFalse: [^nil].
    (r at: 2) isSilentResult ifTrue: [^Array with: #() with: 0].
    p := [(r at: 2) shellPreview: ShellBlock expandedLines] on: Error do: [:e |
      Array with: ((ToolEval print: (r at: 2) max: 20000) linesWithFinal asArray collect: [:x | ShellLine text: x]) with: 1].
    ls := p at: 1.
    ls isEmpty ifTrue: [ls := Array with: (ShellLine text: '')].
    ^Array with: (Array with: ((ls at: 1) prefixedBy: '=> ')) , (ls copyFrom: 2 to: ls size) with: (p at: 2)
  ]
  "texte du résultat (comme affiché, tests)"
  resultText: r [
    | p |
    p := self previewOf: r.
    p isNil ifTrue: [^'Erreur : ' , (r at: 2)].
    ^(p at: 1) inject: '' into: [:acc :l | acc isEmpty ifTrue: [l text] ifFalse: [acc , (String with: (Character value: 10)) , l text]]
  ]
  "attend la fin de toutes les commandes (tests)"
  waitIdle [ [self isRunning] whileTrue: [(Delay forMilliseconds: 10) wait] ]
]

"--- un processus lancé à part (bloc d'arrière-plan du REPL), vu comme un ToolJob"
Object subclass: ProcessJob [
  | process |
  ProcessJob class >> on: aProcess [ ^self new setProcess: aProcess ]
  setProcess: aProcess [ process := aProcess ]
  isRunning [ ^process notNil ]
  interrupt [ process isNil ifFalse: [process signal: UserInterrupt new] ]
  abort [ | p | p := process. process := nil. p isNil ifFalse: [p terminate] ]
]

"--- out at: n = résultat du bloc n (aussi la variable _n)"
Command subclass: Out [
  helpText [ ^'out                 the known blocks (number, state, duration, command)
  out at: n           result of block n (also the variable _n)
  out block: n        the block itself (line, state, value, duration…)
  out show: n         the whole result of block n (not truncated)
  out wait: n         wait for block n (background), then its result
  out kill: n         interrupt block n' ]
  value [ ^(ShellBlock all keys asArray sort collect: [:k | ShellBlock at: k]) ]
  at: n [ ^(self block: n) value ]
  show: n [
    | b |
    b := self block: n.
    b live isEmpty ifFalse: [Transcript show: b live].
    b succeeded
      ifTrue: [Transcript show: (FileEntry hyperlinks: Shell hyperlinks during: [b value shellString]); nl]
      ifFalse: [Transcript show: b resultLines first text; nl].
    ^ShellSilent new
  ]
  wait: n [
    | b |
    b := self block: n.
    [b isRunning] whileTrue: [(Delay forMilliseconds: 20) wait].
    ^b value
  ]
  kill: n [ (self block: n) interrupt. ^ShellSilent new ]
  block: n [ ^(ShellBlock at: n) ifNil: [RunError signal: 'out: no block ' , n printString] ]
  printOn: aStream [ aStream nextPutAll: 'out' ]
]

"résultat à ne pas afficher"
Object subclass: ShellSilent [
  isSilentResult [ ^true ]
]

ShellBlock extend [
  isShellBlock [ ^true ]
  "liste des blocs (out) : une ligne par bloc"
  shellRow [ ^'[' , number printString , '] ' , self statusText , '  ' , line ]
  shellString [ ^self shellRow ]
]

Eval [ Smalltalk at: 'out' put: Out new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array AtomicValue Attr Character Collection Command Delay Dictionary Error FileEntry Fs
  Inspector Key LineInput NavList Object OrderedCollection Processor Rect RunError Shell ShellCompleter
  ShellLine Smalltalk SplitView String TextEditor TextView ToolEval ToolJob Transcript UndefinedObject
  UserInterrupt Utf8 View WriteStream"
