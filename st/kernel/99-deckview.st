"Présentations, rendu (épique #190, étapes 2 et 3). Une diapositive se met en page en cellules :
 marges, titre en gros (BigText : le texte de la police sans grasse rastérisé à deux pixels par
 cellule, rendu en demi-blocs ▀▄█, accents compris ; trop large : une ligne en gras), éléments
 empilés (textes et listes par MarkdownViewer, code en bloc, objets vivants dans la place qui reste),
 pied de page (titre de la présentation, numéro). Le même rendu sert l'aperçu de l'éditeur et le
 mode présentation (SlideView, plein écran du bureau : Desktop>>fullScreen:).

 Mode présentation : Espace, →, ↓, Page bas, Entrée : étape suivante ; ←, ↑, Page haut, Retour
 arrière : précédente ; Début / Fin ; un numéro puis Entrée : aller à la diapositive ; b : écran
 noir ; n : notes ; t : minuteur (remis à zéro) ; Échap : sortir.
 Mode #follow (spectateur d'une diffusion, 99-deckshared.st) : la position vient d'ailleurs.
 Le code « live » d'une diapositive est évalué la première fois qu'elle est montrée (une
 présentation sans confiance ne l'évalue pas) ; son résultat s'affiche sous le code."

"gros texte en demi-blocs, gardé en cache (Color caches, #lines)"
Object subclass: BigText [
  "lignes (chaînes de ▀▄█ et d'espaces) de aString sur environ n rangées, au plus w colonnes ;
   #() si le texte n'y tient pas"
  BigText class >> lines: aString rows: n maxWidth: w [
    ^Color caches at: {#bigText. aString. n. w} in: #lines ifAbsentPut: [self render: aString rows: n maxWidth: w]
  ]
  BigText class >> render: aString rows: n maxWidth: w [
    | f tw form dark top bottom left right out |
    (aString isEmpty or: [n < 2]) ifTrue: [^#()].
    f := [Fonts named: #sansBold size: n * 2 + 1] on: Error do: [:e | ^#()].
    tw := f widthOf: aString.
    tw + 2 > w ifTrue: [^#()].
    form := Form width: tw + 2 height: f height + 2 color: 16rFFFFFF.
    f draw: aString on: (PixelCanvas on: form) atX: 1 y: 1 ink: 0 paper: 16rFFFFFF.
    dark := [:x :y | (y between: 0 and: form height - 1) and: [((form pixelAtX: x y: y) bitAnd: 255) < 128]].
    top := nil. bottom := nil. left := nil. right := nil.
    0 to: form height - 1 do: [:y | 0 to: form width - 1 do: [:x |
      (dark value: x value: y) ifTrue: [
        top isNil ifTrue: [top := y]. bottom := y.
        left := left isNil ifTrue: [x] ifFalse: [left min: x].
        right := right isNil ifTrue: [x] ifFalse: [right max: x]]]].
    "un pixel sombre a posé les quatre bords à la fois"
    (top isNil or: [bottom isNil or: [left isNil or: [right isNil]]]) ifTrue: [^#()].
    out := OrderedCollection new.
    top to: bottom by: 2 do: [:y | | s |
      s := WriteStream on: String new.
      left to: right do: [:x | | u d |
        u := dark value: x value: y. d := dark value: x value: y + 1.
        s nextPutAll: (u ifTrue: [d ifTrue: ['█'] ifFalse: ['▀']] ifFalse: [d ifTrue: ['▄'] ifFalse: [' ']])].
      out add: s contents].
    ^out asArray
  ]
  "largeur en colonnes de lignes rendues"
  BigText class >> widthOf: lines [ ^lines inject: 0 into: [:m :l | m max: (Utf8 columnsOf: l)] ]
]

"--- comment chaque élément se dessine"
SlideElement extend [
  "les objets prennent la place qui reste ; le texte, la sienne"
  isFlexible [ ^false ]
  "texte Markdown de l'élément à l'étape k (points révélés : les k premiers)"
  markdownAt: k renderer: r [ ^'' ]
]
SlideText extend [ markdownAt: k renderer: r [ ^self text ] ]
SlideHeading extend [ markdownAt: k renderer: r [ ^'## ' , self text ] ]
SlideBullets extend [
  markdownAt: k renderer: r [
    | w n |
    n := self reveal ifTrue: [k min: self items size] ifFalse: [self items size].
    w := WriteStream on: String new.
    (self items copyFrom: 1 to: n) do: [:i | w nextPutAll: '- '; nextPutAll: i; nl].
    ^w contents
  ]
]
SlideCode extend [
  markdownAt: k renderer: r [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: '```'; nl; nextPutAll: self source; nl; nextPutAll: '```'; nl.
    self live ifTrue: [w nextPutAll: '→ '; nextPutAll: (r resultOf: self)].
    ^w contents
  ]
]
SlideObject extend [
  isFlexible [ ^self object hasSlideView ]
  markdownAt: k renderer: r [ ^'```' , (String with: (Character value: 10)) , ([self object printString] on: Error do: [:e | '?']) , (String with: (Character value: 10)) , '```' ]
]

"--- un objet montré sur une diapositive : une vue (nil : son texte)"
Object extend [
  hasSlideView [ ^false ]
  slideViewIn: aRenderer [ ^nil ]
]
"(feuilles et graphiques du tableur : 99-sheetslides.st)"

"rendu d'une présentation : caches par élément (Markdown, vues des objets, résultats du code)"
Object subclass: SlideRenderer [
  | deck viewers views results |
  SlideRenderer class >> on: aDeck [ ^self new setDeck: aDeck ]
  setDeck: aDeck [ deck := aDeck. viewers := IdentityDictionary new. views := IdentityDictionary new. results := IdentityDictionary new ]
  deck [ ^deck ]
  "résultat du code live d'un élément (évalué une fois ; une présentation sans confiance ne l'évalue pas)"
  resultOf: aCode [
    ^results at: aCode ifAbsentPut: [
      deck isTrusted
        ifFalse: ['(non évalué : présentation sans confiance)']
        ifTrue: [[(Compiler evaluate: aCode source) printString] on: Error do: [:e | 'Erreur : ' , e messageText]]]
  ]
  forgetResults [ results := IdentityDictionary new ]
  viewOf: anObjectElement [ ^views at: anObjectElement ifAbsentPut: [anObjectElement object slideViewIn: self] ]
  linesOf: anElement step: k width: w [
    | m src |
    src := anElement markdownAt: k renderer: self.
    m := viewers at: anElement ifAbsentPut: [MarkdownViewer new].
    m source = src ifFalse: [m markdown: src].
    ^m renderedFor: w
  ]
  "--- dessin d'une diapositive (étape k) sur le canevas c entier"
  draw: aSlide step: k on: c [
    | t w h mx area foot num |
    t := Theme current.
    w := c width. h := c height.
    c fill: c bounds attr: t normal.
    aSlide isNil ifTrue: [^self].
    mx := (w // 16) max: 1.
    foot := h >= 8.
    area := Rect x: mx y: (h >= 16 ifTrue: [1] ifFalse: [0]) width: (w - (2 * mx) max: 1) height: (h - (foot ifTrue: [2] ifFalse: [0]) - (h >= 16 ifTrue: [1] ifFalse: [0]) max: 1).
    foot ifTrue: [
      num := aSlide index printString , ' / ' , deck size printString.
      c text: deck title x: mx y: h - 1 width: (w - mx - num size - 2 max: 0) attr: t dim.
      c text: num x: w - mx - num size y: h - 1 attr: t dim].
    aSlide layout == #title ifTrue: [^self drawTitleSlide: aSlide on: c in: area].
    aSlide layout == #section ifTrue: [^self drawSectionSlide: aSlide on: c in: area].
    self drawBodySlide: aSlide step: k on: c in: area
  ]
  "hauteur du gros titre selon la place (0 : pas de gros titre)"
  bigRowsFor: area [ area height >= 20 ifTrue: [^5]. area height >= 12 ifTrue: [^4]. ^0 ]
  "dessine le titre en haut de r (centré ou non) ; rend le nombre de rangées prises"
  drawTitle: aString on: c in: r centered: aBoolean big: rows [
    | lines tw x n t |
    t := Theme current.
    lines := rows = 0 ifTrue: [#()] ifFalse: [BigText lines: aString rows: rows maxWidth: r width].
    lines isEmpty ifTrue: [
      lines := BigText lines: aString rows: (rows - 1 max: 0) maxWidth: r width].
    lines isEmpty ifTrue: [
      n := Utf8 columnsOf: aString.
      x := aBoolean ifTrue: [r x + ((r width - n) // 2 max: 0)] ifFalse: [r x].
      c text: aString x: x y: r y width: r width attr: (t accent bitOr: Attr bold).
      ^1].
    tw := BigText widthOf: lines.
    x := aBoolean ifTrue: [r x + ((r width - tw) // 2 max: 0)] ifFalse: [r x].
    c isDecorating
      ifTrue: [ | zr |
        zr := Rect x: x y: r y width: tw height: lines size.
        c decorate: #pixels rect: zr data: (PixelView dataFor: zr drawing: [:p |
          p add: (PixelLook slideTextOp: aString role: #sansBold align: #left width: p width height: p height ink: (PixelView color: #text))])]
      ifFalse: [lines doWithIndex: [:l :i | c text: l x: x y: r y + i - 1 width: r width attr: t accent]].
    ^lines size
  ]
  drawTitleSlide: aSlide on: c in: area [
    | rows sub n y lines |
    rows := (self bigRowsFor: area) max: (area height >= 9 ifTrue: [4] ifFalse: [0]).
    sub := aSlide subtitle.
    lines := (self linesOf: (SlideText text: sub) step: 0 width: area width).
    n := rows + 2 + (sub isEmpty ifTrue: [0] ifFalse: [1]).
    y := area y + ((area height - n) // 2 max: 0).
    y := y + (self drawTitle: aSlide title on: c in: (Rect x: area x y: y width: area width height: rows) centered: true big: rows) + 1.
    sub isEmpty ifFalse: [| tw |
      tw := Utf8 columnsOf: sub.
      c text: sub x: area x + ((area width - tw) // 2 max: 0) y: y width: area width attr: Theme current dim]
  ]
  drawSectionSlide: aSlide on: c in: area [
    | rows y n |
    rows := (self bigRowsFor: area) max: (area height >= 9 ifTrue: [4] ifFalse: [0]).
    y := area y + ((area height - rows - 2) // 2 max: 0).
    n := self drawTitle: aSlide title on: c in: (Rect x: area x y: y width: area width height: rows) centered: true big: rows.
    c text: (String new: (area width // 3 max: 1) withAll: $-) x: area x + (area width - (area width // 3)) // 2 y: y + n + 1 attr: Theme current accent
  ]
  drawBodySlide: aSlide step: k on: c in: area [
    | rows n body cols gap cw |
    rows := (aSlide layout == #object) ifTrue: [0] ifFalse: [self bigRowsFor: area].
    n := self drawTitle: aSlide title on: c in: (Rect x: area x y: area y width: area width height: (rows max: 1)) centered: false big: rows.
    body := Rect x: area x y: area y + n + 1 width: area width height: (area height - n - 1 max: 0).
    body height < 1 ifTrue: [^self].
    aSlide layout == #twoColumns ifFalse: [^self drawElements: aSlide elements asArray of: aSlide step: k on: c in: body].
    gap := 3.
    cw := body width - gap // 2.
    self drawElements: (aSlide elementsInColumn: 1) of: aSlide step: k on: c in: (Rect x: body x y: body y width: cw height: body height).
    self drawElements: (aSlide elementsInColumn: 2) of: aSlide step: k on: c in: (Rect x: body x + cw + gap y: body y width: body width - cw - gap height: body height)
  ]
  "étape propre à un élément : les points révélés avant lui sont comptés"
  stepOf: anElement in: aSlide at: k [
    | before |
    before := 0.
    aSlide elements do: [:e | e == anElement ifTrue: [^(k - before) max: 0]. before := before + e revealCount].
    ^0
  ]
  "empile les éléments : texte à sa hauteur, objets se partagent ce qui reste (une rangée entre deux)"
  drawElements: els of: aSlide step: k on: c in: r [
    | fixed flex rest each y |
    els isEmpty ifTrue: [^self].
    fixed := 0. flex := 0.
    els do: [:e | e isFlexible
      ifTrue: [flex := flex + 1]
      ifFalse: [fixed := fixed + (self linesOf: e step: (self stepOf: e in: aSlide at: k) width: r width) size]].
    rest := r height - fixed - (els size - 1) max: 0.
    each := flex = 0 ifTrue: [0] ifFalse: [rest // flex max: 3].
    y := r y.
    els do: [:e | | hgt |
      y < r bottom ifTrue: [
        e isFlexible
          ifTrue: [| v |
            hgt := each min: r bottom - y.
            v := self viewOf: e.
            (v notNil and: [hgt > 0]) ifTrue: [| vr |
              vr := Rect x: r x y: y width: r width height: hgt.
              v bounds: vr.
              v drawOn: (c sub: vr)]]
          ifFalse: [| lines |
            lines := self linesOf: e step: (self stepOf: e in: aSlide at: k) width: r width.
            hgt := lines size min: r bottom - y.
            1 to: hgt do: [:i | (lines at: i) drawOn: (c sub: (Rect x: r x y: y + i - 1 width: r width height: 1)) x: 0 y: 0]].
        y := y + hgt + 1]]
  ]
]

"une diapositive d'une présentation, à une étape ; en mode #present, les touches la font avancer"
View subclass: SlideView [
  | deck renderer index step mode black showNotes timerStart typed onExit onMove |
  initView [ super initView. index := 1. step := 0. mode := #preview. black := false. showNotes := false. typed := '' ]
  deck: aDeck [ deck := aDeck. renderer := SlideRenderer on: aDeck. index := (index min: deck size) max: 1. step := 0 ]
  deck [ ^deck ]
  renderer [ ^renderer ]
  renderer: aRenderer [ renderer := aRenderer ]
  index [ ^index ]
  step [ ^step ]
  mode: aSymbol [ mode := aSymbol. timerStart := Delay millisecondClock ]
  isPresenting [ ^mode == #present ]
  canFocus [ ^mode ~~ #preview ]
  wantsTab [ ^true ]
  onExit: aBlock [ onExit := aBlock ]
  onMove: aBlock [ onMove := aBlock ]
  slide [ ^(deck isNil or: [deck size = 0]) ifTrue: [nil] ifFalse: [deck at: ((index max: 1) min: deck size)] ]
  showNotes [ ^showNotes ]
  isBlack [ ^black ]
  "--- position"
  goTo: i [ self goTo: i step: 0 ]
  goTo: i step: k [
    deck size = 0 ifTrue: [^self].
    index := (i max: 1) min: deck size.
    step := (k max: 0) min: self slide stepCount.
    black := false.
    self invalidate.
    onMove isNil ifFalse: [onMove value: index]
  ]
  next [
    self slide isNil ifTrue: [^self].
    step < self slide stepCount ifTrue: [^self goTo: index step: step + 1].
    index < deck size ifTrue: [self goTo: index + 1 step: 0]
  ]
  previous [
    self slide isNil ifTrue: [^self].
    step > 0 ifTrue: [^self goTo: index step: step - 1].
    index > 1 ifTrue: [self goTo: index - 1 step: (deck at: index - 1) stepCount]
  ]
  "secondes depuis le début (ou la remise à zéro) du minuteur"
  elapsedSeconds [ ^timerStart isNil ifTrue: [0] ifFalse: [Delay millisecondClock - timerStart // 1000] ]
  SlideView class >> clockText: seconds [
    | m s |
    m := seconds // 60. s := seconds \\ 60.
    ^m printString , ':' , (s < 10 ifTrue: ['0'] ifFalse: ['']) , s printString
  ]
  "cadre 16:9 centré dans r (cellules deux fois plus hautes que larges : 32 colonnes pour 9 rangées),
   r entier quand l'écart est faible"
  SlideView class >> frameIn: r [
    | w h |
    w := r width. h := r height.
    (w * 9 > (h * 32 * 11 // 10)) ifTrue: [| nw | nw := h * 32 // 9. ^Rect x: r x + (w - nw // 2) y: r y width: nw height: h].
    (h * 32 > (w * 9 * 11 // 10)) ifTrue: [| nh | nh := w * 9 // 32. ^Rect x: r x y: r y + (h - nh // 2) width: w height: nh].
    ^r
  ]
  "--- dessin"
  drawOn: c [
    | t |
    t := self theme.
    black ifTrue: [^c fill: c bounds attr: (Attr fg: 0 bg: 0)].
    renderer isNil ifTrue: [^c fill: c bounds attr: t normal].
    mode == #preview
      ifTrue: [renderer draw: self slide step: (self slide isNil ifTrue: [0] ifFalse: [self slide stepCount]) on: c]
      ifFalse: [| r |
        r := SlideView frameIn: c bounds.
        r = c bounds ifFalse: [c fill: c bounds attr: (Attr fg: 0 bg: 0)].
        renderer draw: self slide step: step on: (c sub: r)].
    mode == #present ifTrue: [
      typed isEmpty ifFalse: [c text: ' aller à ' , typed , ' ' x: 0 y: c height - 1 attr: t selected].
      showNotes ifTrue: [self drawNotesOn: c]]
  ]
  drawNotesOn: c [
    | t notes h r m |
    t := self theme.
    notes := self slide isNil ifTrue: [''] ifFalse: [self slide notes].
    h := (c height // 3) max: 3.
    r := Rect x: 0 y: c height - h - 1 width: c width height: h.
    c fill: r attr: t status.
    c text: ' Notes · ' , (SlideView clockText: self elapsedSeconds) , ' · étape ' , step printString x: 0 y: r y attr: (t status bitOr: Attr bold).
    m := MarkdownViewer new markdown: (notes isEmpty ifTrue: ['(pas de notes)'] ifFalse: [notes]).
    ((m renderedFor: c width - 2) copyFrom: 1 to: ((m renderedFor: c width - 2) size min: h - 1)) doWithIndex: [:l :i |
      l drawOn: (c sub: (Rect x: 1 y: r y + i width: c width - 2 height: 1)) x: 0 y: 0]
  ]
  "--- touches (mode présentation)"
  handleKey: ev [
    | k |
    k := Key code: ev.
    "spectateur (#follow) : la position vient du présentateur ; Échap seulement"
    mode == #follow ifTrue: [(k = Key escape and: [onExit notNil]) ifTrue: [onExit value. ^true]. ^false].
    mode == #present ifFalse: [^false].
    (k between: 48 and: 57) ifTrue: [typed := typed , (String with: (Character value: k)). self invalidate. ^true].
    k = Key enter ifTrue: [
      typed isEmpty ifTrue: [self next] ifFalse: [self goTo: typed asInteger. typed := '']. ^true].
    typed := ''.
    (k = 32 or: [k = Key right or: [k = Key down or: [k = Key pageDown]]]) ifTrue: [self next. ^true].
    (k = Key left or: [k = Key up or: [k = Key pageUp or: [k = Key backspace]]]) ifTrue: [self previous. ^true].
    k = Key home ifTrue: [self goTo: 1. ^true].
    k = Key end ifTrue: [self goTo: deck size. ^true].
    k = $b value ifTrue: [black := black not. self invalidate. ^true].
    k = $n value ifTrue: [showNotes := showNotes not. self invalidate. ^true].
    k = $t value ifTrue: [timerStart := Delay millisecondClock. self invalidate. ^true].
    k = Key escape ifTrue: [onExit isNil ifFalse: [onExit value]. ^true].
    ^false
  ]
  handleMouse: m [
    mode == #present ifFalse: [^false].
    (m isPress and: [m isLeft]) ifTrue: [self next. ^true].
    m isWheelDown ifTrue: [self next. ^true].
    m isWheelUp ifTrue: [self previous. ^true].
    ^true
  ]
]

"requires: Array Attr Character Color Compiler Delay Error Fonts Form IdentityDictionary Key MarkdownViewer
  Object OrderedCollection PixelCanvas PixelLook PixelView Rect SlideBullets SlideCode SlideElement SlideHeading SlideObject
  SlideText String Theme Utf8 View WriteStream"
