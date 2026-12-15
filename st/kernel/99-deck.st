"Présentations (épique #190, étape 1) : modèle. Une présentation (Deck) est une suite de
 diapositives (Slide) faites d'éléments (SlideElement) : texte en Markdown, titre secondaire,
 liste (révélée point par point ou non), code (évalué en direct ou non), objet quelconque (une
 feuille, un graphique, un plan… : asSlideElement). DSL en messages ordinaires, comme les plans :

   Deck title: 'Le tableur objet' do: [:d |
     d titleSlide: 'Le tableur objet' subtitle: 'formules en Smalltalk'.
     d slide: 'Pourquoi' do: [:s |
       s bullets: #('formules en Smalltalk' 'cellules objets') reveal: true.
       s notes: 'insister sur A here'].
     d section: 'Démonstration'.
     d slide: 'Démo' layout: #twoColumns do: [:s |
       s left: (Sheet rows: #(#(1 2) #('=A1 + B1'))).
       s right: (1 to: 10) asArray chart.
       s code: 'A sum' live: true]]

 Mises en page : #title (titre et sous-titre centrés), #content (titre puis éléments), #twoColumns
 (titre, éléments des colonnes 1 et 2 côte à côte), #section (intercalaire), #object (titre sur une
 ligne, les objets prennent la place). Étapes : chaque point d'une liste révélée est une étape (étape 0 : la
 diapositive sans les points révélés). Écriture canonique (dslString) : le texte du DSL, relu par
 Deck fromString: sans rien exécuter (DeckReader). Éditions annulables : par instantanés (copie des diapositives ; les éléments
 ne changent pas, une modification les remplace)."

Error subclass: DeckError [ ]

Object subclass: SlideElement [
  | column |
  column [ ^column ifNil: [1] ]
  column: n [ column := n ]
  asSlideElement [ ^self ]
  "nombre d'étapes de révélation"
  revealCount [ ^0 ]
  isSlideText [ ^false ]
  "--- écriture (DSL) : message de construction sur la diapositive s"
  dslOn: aStream [ ^self subclassResponsibility ]
  kindName [ ^'élément' ]
]

SlideElement subclass: SlideText [
  | text |
  SlideText class >> text: aString [ ^self new setText: aString ]
  setText: aString [ text := aString ]
  text [ ^text ifNil: [''] ]
  isSlideText [ ^true ]
  dslOn: s [ s nextPutAll: 'text: '; nextPutAll: self text slideLiteral ]
  kindName [ ^'texte' ]
]

SlideElement subclass: SlideHeading [
  | text |
  SlideHeading class >> text: aString [ ^self new setText: aString ]
  setText: aString [ text := aString ]
  text [ ^text ifNil: [''] ]
  dslOn: s [ s nextPutAll: 'heading: '; nextPutAll: self text slideLiteral ]
  kindName [ ^'titre' ]
]

SlideElement subclass: SlideBullets [
  | items reveal |
  SlideBullets class >> items: aCollection reveal: aBoolean [ ^self new setItems: aCollection reveal: aBoolean ]
  setItems: aCollection reveal: aBoolean [ items := aCollection asArray collect: [:e | e isString ifTrue: [e] ifFalse: [e displayString]]. reveal := aBoolean == true ]
  items [ ^items ifNil: [#()] ]
  reveal [ ^reveal == true ]
  revealCount [ ^self reveal ifTrue: [self items size] ifFalse: [0] ]
  dslOn: s [
    s nextPutAll: 'bullets: '; nextPutAll: self items slideLiteral.
    self reveal ifTrue: [s nextPutAll: ' reveal: true']
  ]
  kindName [ ^'liste' ]
]

SlideElement subclass: SlideCode [
  | source live |
  SlideCode class >> source: aString live: aBoolean [ ^self new setSource: aString live: aBoolean ]
  setSource: aString live: aBoolean [ source := aString. live := aBoolean == true ]
  source [ ^source ifNil: [''] ]
  live [ ^live == true ]
  dslOn: s [
    s nextPutAll: 'code: '; nextPutAll: self source slideLiteral.
    self live ifTrue: [s nextPutAll: ' live: true']
  ]
  kindName [ ^'code' ]
]

SlideElement subclass: SlideObject [
  | object |
  SlideObject class >> on: anObject [ ^self new setObject: anObject ]
  setObject: anObject [ object := anObject ]
  object [ ^object ]
  dslOn: s [ s nextPutAll: 'object: '; nextPutAll: (Deck literalOf: object) ]
  kindName [ ^'objet' ]
]

"--- un objet devient un élément de diapositive"
Object extend [
  asSlideElement [ ^SlideObject on: self ]
  "texte d'un objet écrit dans le DSL (nil : pas de forme littérale)"
  slideLiteral [ ^[self outlineLiteral] on: Error do: [:e | nil] ]
]
String extend [ asSlideElement [ ^SlideText text: self ] ]
Symbol extend [ asSlideElement [ ^SlideText text: self asString ] ]
Float extend [ slideLiteral [ ^self printString ] ]
Fraction extend [ slideLiteral [ ^'(' , self printString , ')' ] ]

Object subclass: Slide [
  | title layout elements notes deck |
  Slide class >> title: aString layout: aSymbol [ ^self new setTitle: aString layout: aSymbol ]
  Slide class >> layouts [ ^#(#title #content #twoColumns #section #object) ]
  setTitle: aString layout: aSymbol [
    (Slide layouts includes: aSymbol) ifFalse: [^DeckError signal: 'unknown layout ' , aSymbol printString].
    title := aString. layout := aSymbol. elements := OrderedCollection new
  ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  layout [ ^layout ifNil: [#content] ]
  layout: aSymbol [
    (Slide layouts includes: aSymbol) ifFalse: [^DeckError signal: 'unknown layout ' , aSymbol printString].
    layout := aSymbol
  ]
  elements [ ^elements ]
  notes [ ^notes ifNil: [''] ]
  notes: aString [ notes := aString ]
  deck [ ^deck ]
  deck: aDeck [ deck := aDeck ]
  index [ ^deck isNil ifTrue: [0] ifFalse: [deck slides indexOf: self] ]
  "éléments d'une colonne (1 : la seule, ou celle de gauche)"
  elementsInColumn: n [ ^(elements select: [:e | e column = n]) asArray ]
  stepCount [ ^elements inject: 0 into: [:a :e | a + e revealCount] ]
  "sous-titre d'une diapositive #title : son premier texte"
  subtitle [ ^(elements detect: [:e | e isSlideText] ifNone: [nil]) ifNotNil: [:e | e text] ifNil: [''] ]
  copy [ ^Slide new setTitle: title layout: self layout; notes: notes; deck: deck; addAll: elements; yourself ]
  addAll: aCollection [ elements addAll: aCollection ]
  replace: anElement with: another [
    | i |
    i := elements indexOf: anElement.
    i = 0 ifTrue: [^DeckError signal: 'no such element'].
    another column: anElement column.
    elements at: i put: another
  ]
  remove: anElement [ elements remove: anElement ifAbsent: [nil] ]

  "--- constructeurs du DSL : chacun ajoute un élément dans la colonne courante et le rend"
  add: anObject [ | e | e := anObject asSlideElement. elements add: e. ^e ]
  text: aString [ ^self add: (SlideText text: aString) ]
  heading: aString [ ^self add: (SlideHeading text: aString) ]
  bullets: aCollection [ ^self add: (SlideBullets items: aCollection reveal: false) ]
  bullets: aCollection reveal: aBoolean [ ^self add: (SlideBullets items: aCollection reveal: aBoolean) ]
  code: aString [ ^self add: (SlideCode source: aString live: false) ]
  code: aString live: aBoolean [ ^self add: (SlideCode source: aString live: aBoolean) ]
  object: anObject [ ^self add: (SlideObject on: anObject) ]
  "colonnes (#twoColumns) : un objet ou un bloc [:s | …] dont les éléments vont dans la colonne"
  left: anObjectOrBlock [ ^self column: 1 put: anObjectOrBlock ]
  right: anObjectOrBlock [ ^self column: 2 put: anObjectOrBlock ]
  column: n put: anObjectOrBlock [
    | e |
    (anObjectOrBlock isKindOf: BlockClosure) ifTrue: [
      anObjectOrBlock value: (SlideColumnBuilder slide: self column: n).
      ^self].
    e := anObjectOrBlock asSlideElement.
    e column: n.
    elements add: e.
    ^e
  ]
  "--- écriture : le bloc du DSL de la diapositive (avec son en-tête dans le Deck)"
  dslCreation [
    layout == #section ifTrue: [^'section: ' , self title slideLiteral].
    layout == #title ifTrue: [^'titleSlide: ' , self title slideLiteral , ' subtitle: ' , self subtitle slideLiteral].
    ^'slide: ' , self title slideLiteral , (layout == #content ifTrue: [''] ifFalse: [' layout: ' , layout slideLiteral])
  ]
  "éléments écrits (une diapositive #title écrit son sous-titre dans l'en-tête)"
  bodyElements [
    | sub |
    layout == #title ifFalse: [^elements asArray].
    sub := elements detect: [:e | e isSlideText] ifNone: [nil].
    ^(elements reject: [:e | e == sub]) asArray
  ]
  hasBody [ ^self bodyElements notEmpty or: [self notes notEmpty] ]
  "les éléments consécutifs d'une même colonne (hors de la seule colonne 1) vont dans un bloc"
  dslBodyOn: s indent: ind [
    | cols runs |
    cols := (self bodyElements collect: [:e | e column]) asSet.
    runs := OrderedCollection new.
    self bodyElements do: [:e |
      (runs notEmpty and: [runs last first column = e column]) ifTrue: [runs last add: e] ifFalse: [runs add: (OrderedCollection with: e)]].
    runs do: [:run |
      (cols size > 1 or: [run first column ~= 1])
        ifTrue: [
          s nextPutAll: ind; nextPutAll: 's '; nextPutAll: (run first column = 1 ifTrue: ['left: [:c |'] ifFalse: ['right: [:c |']).
          run do: [:e | s nextPutAll: ' c '. e dslOn: s] separatedBy: [s nextPut: $.].
          s nextPutAll: '].'; nl]
        ifFalse: [run do: [:e | s nextPutAll: ind; nextPutAll: 's '. e dslOn: s. s nextPut: $.; nl]]].
    self notes isEmpty ifFalse: [s nextPutAll: ind; nextPutAll: 's notes: '; nextPutAll: self notes slideLiteral; nextPut: $.; nl]
  ]
  "texte du DSL de la diapositive seule (éditable dans l'outil) : d slide: … do: [:s | …]"
  dslString [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'd '; nextPutAll: self dslCreation.
    self hasBody ifTrue: [
      s nextPutAll: ' do: [:s |'; nl.
      self dslBodyOn: s indent: '  '.
      s nextPutAll: ']'].
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'a Slide('; print: self title; nextPutAll: ')' ]
]

"éléments ajoutés dans une colonne : s left: [:c | c text: '…'. c code: '…']"
Object subclass: SlideColumnBuilder [
  | slide column |
  SlideColumnBuilder class >> slide: aSlide column: n [ ^self new setSlide: aSlide column: n ]
  setSlide: aSlide column: n [ slide := aSlide. column := n ]
  add: anObject [ | e | e := anObject asSlideElement. e column: column. slide elements add: e. ^e ]
  text: aString [ ^self add: (SlideText text: aString) ]
  heading: aString [ ^self add: (SlideHeading text: aString) ]
  bullets: aCollection [ ^self add: (SlideBullets items: aCollection reveal: false) ]
  bullets: aCollection reveal: aBoolean [ ^self add: (SlideBullets items: aCollection reveal: aBoolean) ]
  code: aString [ ^self add: (SlideCode source: aString live: false) ]
  code: aString live: aBoolean [ ^self add: (SlideCode source: aString live: aBoolean) ]
  object: anObject [ ^self add: (SlideObject on: anObject) ]
]

Object subclass: Deck [
  | title slides history redoList listeners trusted |
  MaxHistory := 200.
  Deck class >> new [ ^self basicNew initDeck ]
  Deck class >> title: aString [ ^self new title: aString; yourself ]
  Deck class >> title: aString do: aBlock [ | d | d := self title: aString. aBlock value: d. ^d ]
  initDeck [ slides := OrderedCollection new. history := OrderedCollection new. redoList := OrderedCollection new. listeners := OrderedCollection new ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  "une présentation lue d'ailleurs est sans confiance : son code n'est pas évalué"
  isTrusted [ ^trusted ~~ false ]
  trusted: aBoolean [ trusted := aBoolean ]
  slides [ ^slides ]
  size [ ^slides size ]
  at: i [ ^slides at: i ]
  "--- constructeurs du DSL"
  addSlide: aSlide [ aSlide deck: self. slides add: aSlide. ^aSlide ]
  slide: aTitle [ ^self slide: aTitle layout: #content do: nil ]
  slide: aTitle do: aBlock [ ^self slide: aTitle layout: #content do: aBlock ]
  slide: aTitle layout: aSymbol [ ^self slide: aTitle layout: aSymbol do: nil ]
  slide: aTitle layout: aSymbol do: aBlock [
    | s |
    s := self addSlide: (Slide title: aTitle layout: aSymbol).
    aBlock isNil ifFalse: [aBlock value: s].
    ^s
  ]
  section: aTitle [ ^self slide: aTitle layout: #section do: nil ]
  section: aTitle do: aBlock [ ^self slide: aTitle layout: #section do: aBlock ]
  titleSlide: aTitle subtitle: aString [ ^self titleSlide: aTitle subtitle: aString do: nil ]
  titleSlide: aTitle subtitle: aString do: aBlock [
    | s |
    s := self addSlide: (Slide title: aTitle layout: #title).
    (aString isNil or: [aString isEmpty]) ifFalse: [s text: aString].
    aBlock isNil ifFalse: [aBlock value: s].
    ^s
  ]
  "--- écriture canonique et lecture"
  dslString [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'Deck title: '; nextPutAll: self title slideLiteral; nextPutAll: ' do: [:d |'; nl.
    slides do: [:sl |
      s nextPutAll: '  d '; nextPutAll: sl dslCreation.
      sl hasBody ifTrue: [
        s nextPutAll: ' do: [:s |'; nl.
        sl dslBodyOn: s indent: '    '.
        s nextPutAll: '  ]'].
      s nextPut: $.; nl].
    s nextPutAll: ']'; nl.
    ^s contents
  ]
  "texte d'un objet dans le DSL : littéral, feuille (Sheet rows:), graphique, sinon son texte
   affiché (l'objet n'est pas gardé : DeckError à l'écriture si strict)"
  Deck class >> literalOf: anObject [
    | l |
    (anObject isKindOf: Sheet) ifTrue: [^'(Sheet rows: ' , (Deck literalOf: anObject asRows) , ')'].
    anObject isSheetChart ifTrue: [^'(SheetChart values: ' , (Deck literalOf: anObject values) , ' kind: ' , anObject kind slideLiteral , ')'].
    anObject isArray ifTrue: [^'{' , ((anObject collect: [:e | Deck literalOf: e]) inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , '. ' , b]]) , '}'].
    l := anObject slideLiteral.
    l isNil ifFalse: [^l].
    ^anObject displayString slideLiteral
  ]
  "--- éditions annulables (instantanés)"
  snapshot [ ^{title. (slides collect: [:s | s copy]) asArray} ]
  restore: aSnapshot [
    title := aSnapshot first.
    slides := OrderedCollection new.
    (aSnapshot at: 2) do: [:s | | c | c := s copy. c deck: self. slides add: c].
    self changed
  ]
  "aBlock modifie la présentation ; une annulation la rend comme avant"
  edit: aBlock [
    | before r |
    before := self snapshot.
    r := aBlock value.
    history addLast: before.
    history size > MaxHistory ifTrue: [history removeFirst].
    redoList := OrderedCollection new.
    self changed.
    ^r
  ]
  canUndo [ ^history notEmpty ]
  canRedo [ ^redoList notEmpty ]
  undo [ history isEmpty ifTrue: [^nil]. redoList addLast: self snapshot. self restore: history removeLast. ^true ]
  redo [ redoList isEmpty ifTrue: [^nil]. history addLast: self snapshot. self restore: redoList removeLast. ^true ]
  "opérations de l'éditeur"
  insertSlide: aSlide at: i [ ^self edit: [aSlide deck: self. slides add: aSlide beforeIndex: ((i max: 1) min: slides size + 1). aSlide] ]
  removeSlideAt: i [ ^self edit: [slides removeIndex: i] ]
  moveSlideAt: i by: d [
    | j s |
    j := i + d.
    (j between: 1 and: slides size) ifFalse: [^nil].
    ^self edit: [s := slides removeIndex: i. slides add: s beforeIndex: j. s]
  ]
  duplicateSlideAt: i [ ^self insertSlide: (slides at: i) copy at: i + 1 ]
  "remplace la diapositive i par celle que décrit le texte d'un d slide: … (Slide>>dslString)"
  replaceSlideAt: i withSource: aString [
    | d s |
    d := (DeckReader trusted: self isTrusted) readSlides: aString into: Deck new.
    d size = 1 ifFalse: [^DeckError signal: 'exactly one slide expected'].
    s := d slides first.
    ^self edit: [s deck: self. slides at: i put: s. s]
  ]
  "--- observateurs"
  onChange: aBlock [ listeners add: aBlock ]
  removeListener: aBlock [ listeners remove: aBlock ifAbsent: [nil] ]
  changed [ listeners do: [:b | b value: self] ]
  printOn: aStream [ aStream nextPutAll: 'a Deck('; print: self title; nextPutAll: ', '; print: slides size; nextPutAll: ' slides)' ]
]

"lecture du DSL sans rien exécuter : le texte est analysé (StParser) et seuls les messages de
 construction sont appliqués, sur des valeurs littérales (nombres, chaînes, symboles, tableaux
 littéraux et {…}, nil, true, false, fractions (1/3)), des feuilles (Sheet rows: …) et des
 graphiques (SheetChart values: … kind: …). Un texte venu d'ailleurs ne peut donc rien faire ; la
 présentation lue n'a pas confiance (son code « live » n'est pas évalué) tant qu'on ne la lui donne
 pas. Toute autre forme lève DeckError."
Object subclass: DeckReader [
  | env trusted budget |
  DeckReader class >> deckBuilders [ ^#(#title: #slide: #slide:do: #slide:layout: #slide:layout:do: #section: #section:do: #titleSlide:subtitle: #titleSlide:subtitle:do:) ]
  DeckReader class >> slideBuilders [ ^#(#text: #heading: #bullets: #bullets:reveal: #code: #code:live: #object: #left: #right: #notes: #title: #layout:) ]
  DeckReader class >> columnBuilders [ ^#(#text: #heading: #bullets: #bullets:reveal: #code: #code:live: #object:) ]
  DeckReader class >> trusted: aBoolean [ ^self new setTrusted: aBoolean ]
  setTrusted: aBoolean [ trusted := aBoolean. env := Dictionary new. budget := 100000 ]
  fail: aString at: aNode [ ^DeckError signal: 'line ' , ((aNode isNil or: [aNode line isNil]) ifTrue: [0] ifFalse: [aNode line]) printString , ': ' , aString ]
  spend [ budget := budget - 1. budget < 0 ifTrue: [DeckError signal: 'text too large'] ]
  parse: aString [
    aString isString ifFalse: [^DeckError signal: 'text expected'].
    ^[StParser parseDoIt: aString] on: StParseError do: [:e | DeckError signal: 'line ' , e line printString , ': ' , e messageText]
  ]
  "un texte entier : Deck title: '…' do: [:d | …]"
  readDeck: aString [
    | stmts m d |
    stmts := (self parse: aString) body statements.
    stmts size = 1 ifFalse: [^self fail: 'one Deck expected' at: nil].
    m := stmts first.
    (m isMessage and: [m receiver isVariable and: [m receiver name asString = 'Deck' and: [m selector == #title: or: [m selector == #title:do:]]]])
      ifFalse: [^self fail: 'Deck title: … do: [:d | …] expected' at: m].
    d := Deck new.
    d trusted: trusted.
    d title: (self stringOf: m arguments first).
    m selector == #title:do: ifTrue: [self run: (m arguments at: 2) on: d].
    ^d
  ]
  "les diapositives d'un texte « d slide: … » (une ou plusieurs instructions), ajoutées à aDeck"
  readSlides: aString into: aDeck [
    | tree |
    tree := self parse: aString.
    tree body temporaries isEmpty ifFalse: [^self fail: 'no temporaries' at: nil].
    env at: 'd' put: aDeck.
    tree body statements do: [:st | self statement: st].
    ^aDeck
  ]
  "un bloc [:x | …] dont les instructions construisent l'objet o"
  run: aBlockNode on: anObject [
    | name old |
    (aBlockNode isBlock and: [aBlockNode arguments size = 1]) ifFalse: [^self fail: 'block [:x | …] expected' at: aBlockNode].
    aBlockNode body temporaries isEmpty ifFalse: [^self fail: 'no temporaries' at: aBlockNode].
    name := aBlockNode arguments first.
    name isString ifFalse: [name := name name].
    name := name asString.
    old := env at: name ifAbsent: [nil].
    env at: name put: anObject.
    aBlockNode body statements do: [:st | self statement: st].
    old isNil ifTrue: [env removeKey: name] ifFalse: [env at: name put: old]
  ]
  statement: aNode [
    self spend.
    aNode isCascade ifTrue: [^aNode messages do: [:m | self send: m]].
    aNode isMessage ifFalse: [^self fail: 'message expected' at: aNode].
    ^self send: aNode
  ]
  send: aMessage [
    | r sel args allowed blockAt |
    (aMessage receiver isVariable and: [env includesKey: aMessage receiver name asString]) ifFalse: [^self fail: 'unknown receiver' at: aMessage].
    r := env at: aMessage receiver name asString.
    sel := aMessage selector.
    allowed := (r isKindOf: Deck) ifTrue: [DeckReader deckBuilders] ifFalse: [(r isKindOf: Slide) ifTrue: [DeckReader slideBuilders] ifFalse: [DeckReader columnBuilders]].
    (allowed includes: sel) ifFalse: [^self fail: 'not allowed: ' , sel printString at: aMessage].
    "un argument bloc : le dernier de *do:, celui de left: / right: (ses éléments vont dans la colonne)"
    ((sel == #left: or: [sel == #right:]) and: [aMessage arguments first isBlock]) ifTrue: [
      ^self run: aMessage arguments first on: (SlideColumnBuilder slide: r column: (sel == #left: ifTrue: [1] ifFalse: [2]))].
    blockAt := (sel endsWith: 'do:') ifTrue: [aMessage arguments size] ifFalse: [0].
    args := (1 to: aMessage arguments size) collect: [:i |
      i = blockAt ifTrue: [nil] ifFalse: [self valueOf: (aMessage arguments at: i) depth: 0]].
    args := args asArray.
    args doWithIndex: [:v :i | i = blockAt ifFalse: [(self arg: v fits: sel at: i) ifFalse: [^self fail: 'bad argument for ' , sel printString at: aMessage]]].
    blockAt = 0 ifTrue: [^[r perform: sel withArguments: args] on: DeckError do: [:e | self fail: e messageText at: aMessage]].
    ^self run: (aMessage arguments at: blockAt) on: ([r perform: sel withArguments: args] on: DeckError do: [:e | self fail: e messageText at: aMessage])
  ]
  "forme attendue de chaque argument : texte (titres, textes, code, notes), symbole (mise en page),
   booléen (révélation, live), tableau de textes (points) ; object: prend toute valeur lue"
  arg: v fits: sel at: i [
    (sel == #object: or: [sel == #left: or: [sel == #right:]]) ifTrue: [^true].
    (sel == #layout: or: [sel == #slide:layout: or: [sel == #slide:layout:do:]]) ifTrue: [
      (i = 2 or: [sel == #layout:]) ifTrue: [^v isSymbol]].
    (sel == #bullets: or: [sel == #bullets:reveal:]) ifTrue: [
      i = 1 ifTrue: [^v isArray and: [v allSatisfy: [:x | x isString]]].
      ^v == true or: [v == false]].
    sel == #code:live: ifTrue: [i = 2 ifTrue: [^v == true or: [v == false]]].
    ^v isString
  ]
  stringOf: aNode [
    | v |
    v := self valueOf: aNode depth: 0.
    v isString ifFalse: [^self fail: 'string expected' at: aNode].
    ^v
  ]
  valueOf: aNode depth: n [
    | sel args |
    self spend.
    n > 32 ifTrue: [^self fail: 'too deep' at: aNode].
    aNode isLiteralArray ifTrue: [^aNode literalArrayValue].
    aNode isLiteral ifTrue: [^aNode value].
    aNode isBrace ifTrue: [^(aNode elements collect: [:e | self valueOf: e depth: n + 1]) asArray].
    aNode isVariable ifTrue: [
      aNode name asString = 'nil' ifTrue: [^nil].
      aNode name asString = 'true' ifTrue: [^true].
      aNode name asString = 'false' ifTrue: [^false].
      ^self fail: 'unknown name ' , aNode name asString at: aNode].
    aNode isMessage ifFalse: [^self fail: 'value expected' at: aNode].
    sel := aNode selector.
    (sel == #/ and: [aNode receiver isLiteral]) ifTrue: [| a b |
      a := aNode receiver value. b := self valueOf: aNode arguments first depth: n + 1.
      ((a isKindOf: Integer) and: [(b isKindOf: Integer) and: [b ~= 0]]) ifFalse: [^self fail: 'fraction expected' at: aNode].
      ^a / b].
    (aNode receiver isVariable and: [aNode receiver name asString = 'Sheet' and: [sel == #rows:]]) ifTrue: [
      args := self valueOf: aNode arguments first depth: n + 1.
      (args isArray and: [args allSatisfy: [:r | r isArray]]) ifFalse: [^self fail: 'rows expected' at: aNode].
      ^[Sheet rows: args trusted: trusted] on: Error do: [:e | self fail: 'bad sheet: ' , e messageText at: aNode]].
    (aNode receiver isVariable and: [aNode receiver name asString = 'SheetChart' and: [sel == #values:kind:]]) ifTrue: [
      args := (aNode arguments collect: [:a | self valueOf: a depth: n + 1]) asArray.
      (args first isArray and: [args first allSatisfy: [:v | v isNumber]]) ifFalse: [^self fail: 'numbers expected' at: aNode].
      (#(#bars #line) includes: (args at: 2)) ifFalse: [^self fail: 'kind expected' at: aNode].
      ^SheetChart values: args first kind: (args at: 2)].
    ^self fail: 'value expected' at: aNode
  ]
]

Deck class extend [
  "relit un texte du DSL (écriture de dslString ou écrit à la main) : rien n'y est exécuté ; la
   présentation lue n'a pas confiance (son code « live » n'est pas évalué)"
  fromString: aString [ ^self fromString: aString trusted: false ]
  fromString: aString trusted: aBoolean [ ^(DeckReader trusted: aBoolean) readDeck: aString ]
]

"requires: Array BlockClosure Dictionary Error Float Fraction Integer Object OrderedCollection Sheet
  SheetChart StParseError StParser String Symbol WriteStream"
