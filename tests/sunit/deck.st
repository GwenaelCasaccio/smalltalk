"Présentations (99-deck.st, 99-deckview.st, 99-decktool.st) : modèle et DSL, écriture relue à
 l'identique, lecture sans exécution (textes refusés), annulation, gros titres, rendu des mises en
 page, révélation, mode présentation au bureau, éditeur"
TestCase subclass: DeckModelTest [
  sample [
    ^Deck title: 'Le tableur objet' do: [:d |
      d titleSlide: 'Le tableur objet' subtitle: 'formules en Smalltalk'.
      d slide: 'Pourquoi' do: [:s |
        s bullets: #('formules en Smalltalk' 'cellules objets') reveal: true.
        s text: 'Un **objet** par case.'.
        s notes: 'insister'].
      d section: 'Démonstration'.
      d slide: 'Démo' layout: #twoColumns do: [:s |
        s left: (Sheet rows: #(#(1 2) #('=A1 + B1'))).
        s right: [:c | c code: '3 + 4' live: true. c object: #(1 2 3) chart]]]
  ]
  testBuildsSlidesAndSteps [
    | d |
    d := self sample.
    (self expect: d size) to equal: 4.
    (self expect: (d slides collect: [:s | s layout]) asArray) to equal: #(#title #content #section #twoColumns).
    (self expect: (d slides collect: [:s | s stepCount]) asArray) to equal: #(0 2 0 0).
    (self expect: (d at: 1) subtitle) to equal: 'formules en Smalltalk'.
    (self expect: ((d at: 4) elementsInColumn: 2) size) to equal: 2.
    (self expect: (d at: 2) notes) to equal: 'insister'.
    (self expect: (d at: 3) index) to equal: 3
  ]
  testUnknownLayoutIsAnError [
    self should: [Deck new slide: 'x' layout: #nope] raise: DeckError
  ]
  testWritingReadsBackIdentically [
    | d text e |
    d := self sample.
    text := d dslString.
    e := Deck fromString: text.
    (self expect: e dslString) to equal: text.
    (self expect: e size) to equal: 4.
    (self expect: ((e at: 4) elements first object at: 'A2')) to equal: 3
  ]
  testReadingRunsNoCode [
    #('Deck title: Smalltalk do: [:d | ]'
      'Deck title: ''x'' do: [:d | d slide: (Smalltalk at: #Fs)]'
      'Deck title: ''x'' do: [:d | d perform: #slide: with: ''y'']'
      'Deck title: ''x'' do: [:d | d slide: ''y'' do: [:s | s text: 3 printString]]'
      'Deck title: ''x'' do: [:d | | t | d slide: ''y'']'
      'Deck title: ''x'' do: [:d | d slide: ''y'']. Deck title: ''z'''
      'Deck title: ''x'' do: [:d | d slide: ''y'' layout: #nope]'
      'Deck title: ''x'' do: [:d | d slide: ''y'' do: [:s | s object: (Sheet new)]]'
      'Deck title: ''x'' do: [:d | d slide: ''y'' do: [:s | s object: (SheetChart values: #(1 $a) kind: #bars)]]'
      'Deck title: ''x'' do: [:d | d slide: ''y'' do: [:s | s object: (1/0)]]'
      'Deck title: ''x'' do: [:d') do: [:t |
        self should: [Deck fromString: t] raise: DeckError].
    self should: [Deck fromString: 42] raise: DeckError.
    (self expect: (Deck fromString: 'Deck title: ''x''') size) to equal: 0
  ]
  testReadDeckIsUntrustedAndItsSheetsToo [
    | e |
    e := Deck fromString: self sample dslString.
    (self expect: e isTrusted) to beFalse.
    (self expect: (e at: 4) elements first object trusted) to beFalse.
    (self expect: self sample isTrusted) to beTrue
  ]
  testLiteralValues [
    | e |
    e := Deck fromString: 'Deck title: ''x'' do: [:d | d slide: ''y'' do: [:s | s object: {1/3. -2. 1.5. #a. nil. true. #(1 $b)}]]'.
    (self expect: (e at: 1) elements first object) to equal: {1/3. -2. 1.5. #a. nil. true. #(1 $b)}
  ]
  testEditsUndoAndRedo [
    | d |
    d := self sample.
    d replaceSlideAt: 2 withSource: 'd slide: ''Autre'' do: [:s | s text: ''non'']'.
    (self expect: (d at: 2) title) to equal: 'Autre'.
    d moveSlideAt: 1 by: 1.
    (self expect: (d at: 1) title) to equal: 'Autre'.
    d undo.
    (self expect: (d at: 1) title) to equal: 'Le tableur objet'.
    d undo.
    (self expect: (d at: 2) title) to equal: 'Pourquoi'.
    (self expect: d canUndo) to beFalse.
    d redo.
    (self expect: (d at: 2) title) to equal: 'Autre'.
    d removeSlideAt: 1. d duplicateSlideAt: 1.
    (self expect: d size) to equal: 4.
    (self expect: (d at: 1) title) to equal: (d at: 2) title
  ]
  testReplaceWithBadTextChangesNothing [
    | d |
    d := self sample.
    self should: [d replaceSlideAt: 2 withSource: 'd slide: Fs'] raise: DeckError.
    self should: [d replaceSlideAt: 2 withSource: 'd slide: ''a''. d slide: ''b'''] raise: DeckError.
    (self expect: (d at: 2) title) to equal: 'Pourquoi'.
    (self expect: d canUndo) to beFalse
  ]
  testObjectsBecomeElements [
    (self expect: 'du texte' asSlideElement class) to equal: SlideText.
    (self expect: 3 asSlideElement class) to equal: SlideObject.
    (self expect: (Sheet new slideViewIn: nil) class) to equal: SheetView.
    (self expect: 3 hasSlideView) to beFalse
  ]
]

TestCase subclass: DeckRenderTest [
  | screen |
  setUp [ screen := Screen width: 100 height: 30 ]
  render: aDeck at: i step: k [
    | v |
    v := SlideView new deck: aDeck; yourself.
    v mode: #present.
    v goTo: i step: k.
    v bounds: screen bounds.
    v drawOn: (Canvas on: screen).
    ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))]
  ]
  testBigTitleIsHalfBlocksWithAccents [
    | lines |
    lines := BigText lines: 'Éé' rows: 4 maxWidth: 80.
    (self expect: lines size) to beAtLeast: 4.
    (self expect: (lines allSatisfy: [:l | l allSatisfy: [:c | ' ▀▄█' includes: c]])) to beTrue.
    (self expect: (BigText lines: 'Éé' rows: 4 maxWidth: 80)) to beIdenticalTo: lines.
    (self expect: (BigText lines: 'un titre bien trop long pour la place' rows: 5 maxWidth: 20)) to equal: #()
  ]
  testTitleSlideCentersTitleAndSubtitle [
    | t |
    t := self render: DeckModelTest new sample at: 1 step: 0.
    (self expect: (t indexOfSubstring: '█')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: 'formules en Smalltalk')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: '1 / 4')) to beGreaterThan: 0
  ]
  testBulletsAreRevealedStepByStep [
    | d |
    d := DeckModelTest new sample.
    (self expect: ((self render: d at: 2 step: 0) indexOfSubstring: 'cellules objets')) to equal: 0.
    (self expect: ((self render: d at: 2 step: 1) indexOfSubstring: 'formules en Smalltalk')) to beGreaterThan: 0.
    (self expect: ((self render: d at: 2 step: 1) indexOfSubstring: 'cellules objets')) to equal: 0.
    (self expect: ((self render: d at: 2 step: 2) indexOfSubstring: 'cellules objets')) to beGreaterThan: 0.
    (self expect: ((self render: d at: 2 step: 0) indexOfSubstring: 'Un objet par case')) to beGreaterThan: 0
  ]
  testTwoColumnsShowLiveObjectsAndCode [
    | t |
    t := self render: DeckModelTest new sample at: 4 step: 0.
    (self expect: (t indexOfSubstring: '3 + 4')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: '→ 7')) to beGreaterThan: 0.
    "la feuille vivante : A3 calculée"
    (self expect: (t indexOfSubstring: '3')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: 'A')) to beGreaterThan: 0
  ]
  testUntrustedDeckDoesNotEvaluateCode [
    | t |
    t := self render: (Deck fromString: DeckModelTest new sample dslString) at: 4 step: 0.
    (self expect: (t indexOfSubstring: '→ 7')) to equal: 0.
    (self expect: (t indexOfSubstring: 'non évalué')) to beGreaterThan: 0
  ]
  testNavigationThroughSteps [
    | v d seen |
    d := DeckModelTest new sample.
    v := SlideView new deck: d; yourself.
    seen := OrderedCollection new.
    v onMove: [:i | seen add: i].
    v mode: #present.
    6 timesRepeat: [seen add: v index -> v step. v next].
    (self expect: seen asArray) to equal: {1 -> 0. 2. 2 -> 0. 2. 2 -> 1. 2. 2 -> 2. 3. 3 -> 0. 4. 4 -> 0}.
    v previous.
    (self expect: v index -> v step) to equal: 3 -> 0.
    v previous.
    (self expect: v index -> v step) to equal: 2 -> 2
  ]
  testNativeTitleIsADecoration [
    | v decos |
    screen collectDecorations.
    v := SlideView new deck: DeckModelTest new sample; yourself.
    v mode: #present.
    v bounds: screen bounds.
    v drawOn: (Canvas on: screen).
    "zone en pixels (épique #522, étape 9) : le titre en une opération de texte"
    decos := screen decorations select: [:e | e first == #pixels].
    (self expect: decos size) to equal: 1.
    (self expect: (((decos first at: 4) at: 3) first at: 4)) to equal: 'Le tableur objet'.
    (self expect: (((decos first at: 4) at: 3) first at: 5)) to equal: #sansBold.
    (self expect: (PixelLook isValid: #pixels data: (decos first at: 4))) to beTrue
  ]
  testSlideTextDataIsChecked [
    (self expect: (PixelLook isValid: #slidetext data: #('x' #serif #left))) to beFalse.
    (self expect: (PixelLook isValid: #slidetext data: #('x' #sans #justify))) to beFalse.
    (self expect: (PixelLook isValid: #slidetext data: {String new: 1001 withAll: $a. #sans. #left})) to beFalse.
    (self expect: (PixelLook isValid: #slidetext data: #(3 #sans #left))) to beFalse.
    (self expect: (PixelLook isValid: #slidetext data: #('Été' #code #center))) to beTrue
  ]
  testSlideTextIsPaintedInPixels [
    | paint a b |
    paint := [:data | | s p |
      s := Screen width: 40 height: 6. s collectDecorations.
      (Canvas on: s) fill: s bounds attr: Attr plain.
      (Canvas on: s) decorate: #slidetext rect: (Rect x: 1 y: 1 width: 36 height: 4) data: data.
      p := CellPainter theme: MonolitheTheme default.
      p paint: s.
      (p form copyRect: (p pixelsOf: (Rect x: 1 y: 1 width: 36 height: 4))) bits].
    a := paint value: #('Titre' #sansBold #left).
    b := paint value: #('Autre' #sansBold #left).
    (self expect: a = b) to beFalse.
    (self expect: (paint value: #('Titre' #sansBold #center)) = a) to beFalse.
    (self expect: (a anySatisfy: [:px | px ~= (a at: 1)])) to beTrue
  ]
  testPresentationIsFramedInSixteenByNine [
    (self expect: (SlideView frameIn: (Rect x: 0 y: 0 width: 100 height: 30))) to equal: (Rect x: 0 y: 0 width: 100 height: 30).
    (self expect: (SlideView frameIn: (Rect x: 0 y: 0 width: 200 height: 30))) to equal: (Rect x: 47 y: 0 width: 106 height: 30).
    (self expect: (SlideView frameIn: (Rect x: 0 y: 0 width: 64 height: 40))) to equal: (Rect x: 0 y: 11 width: 64 height: 18)
  ]
  testSmallScreensStillRender [
    | d |
    d := DeckModelTest new sample.
    #(#(10 3) #(30 8) #(1 1)) do: [:wh |
      screen := Screen width: wh first height: wh last.
      1 to: d size do: [:i | self render: d at: i step: 9]]
  ]
]

TestCase subclass: DeckToolTest [
  | screen desktop app |
  setUp [
    screen := Screen width: 100 height: 30.
    desktop := Desktop on: screen.
    app := desktop launch: DeckTool.
    app setDeck: DeckModelTest new sample
  ]
  tearDown [ app quit ]
  ctrl: aCharacter [ ^aCharacter value + 67108864 ]
  screenText [ desktop draw. ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))] ]
  shows: aString [ ^(self screenText indexOfSubstring: aString) > 0 ]
  testListAndEditorFollowTheSelection [
    (self expect: (self shows: '2. Pourquoi')) to beTrue.
    (self expect: (self shows: '3. § Démonstration')) to beTrue.
    app list selection: 2.
    (self expect: app editor text) to equal: (app deck at: 2) dslString.
    (self expect: (self shows: 'formules en Smalltalk')) to beTrue
  ]
  testEditedTextIsAppliedWithCtrlE [
    app list selection: 2.
    app editor text: 'd slide: ''Nouveau titre'' do: [:s | s text: ''corps'']'.
    app textChanged.
    (self expect: (self shows: 'Ctrl-E')) to beTrue.
    desktop handleEvent: (self ctrl: $e).
    (self expect: (app deck at: 2) title) to equal: 'Nouveau titre'.
    (self expect: (self shows: '2. Nouveau titre')) to beTrue.
    app editor text: 'd slide: Smalltalk'.
    desktop handleEvent: (self ctrl: $e).
    (self expect: (self shows: 'Erreur')) to beTrue.
    (self expect: (app deck at: 2) title) to equal: 'Nouveau titre'.
    desktop handleEvent: (self ctrl: $z).
    (self expect: (app deck at: 2) title) to equal: 'Pourquoi'
  ]
  testSlidesAreAddedMovedAndRemoved [
    app list selection: 1.
    desktop handleEvent: (self ctrl: $n).
    (self expect: app deck size) to equal: 5.
    (self expect: (app deck at: 2) title) to equal: 'Nouvelle diapositive'.
    app moveSlide: 1.
    (self expect: (app deck at: 3) title) to equal: 'Nouvelle diapositive'.
    app removeSlide.
    (self expect: app deck size) to equal: 4.
    app duplicateSlide.
    (self expect: app deck size) to equal: 5
  ]
  testPresentingIsFullScreenAndEscapeLeaves [
    | v |
    app list selection: 2.
    v := app presentFrom: 2.
    (self expect: desktop isFullScreen) to beTrue.
    (self expect: (self shows: '2 / 4')) to beTrue.
    (self expect: (self shows: 'cellules objets')) to beFalse.
    desktop handleEvent: 32. desktop handleEvent: 32.
    (self expect: (self shows: 'cellules objets')) to beTrue.
    desktop handleEvent: 32.
    (self expect: v index) to equal: 3.
    (self expect: app list selection) to equal: 3.
    desktop handleEvent: $b value.
    (self expect: (self shows: 'Démonstration')) to beFalse.
    desktop handleEvent: $b value.
    desktop handleEvent: $n value.
    (self expect: (self shows: 'Notes')) to beTrue.
    desktop handleEvent: $1 value. desktop handleEvent: Key enter.
    (self expect: v index) to equal: 1.
    desktop handleEvent: Key escape.
    (self expect: desktop isFullScreen) to beFalse.
    (self expect: (self shows: '2. Pourquoi')) to beTrue
  ]
  testFilesAreWrittenAndReadUntrusted [
    app writeTo: '/essai.deck'.
    app newDeck.
    (self expect: app deck size) to equal: 2.
    app loadFile: '/essai.deck'.
    (self expect: app deck size) to equal: 4.
    (self expect: app deck isTrusted) to beFalse.
    (self expect: (self shows: 'sans confiance')) to beTrue
  ]
  testDeckCommandHelp [
    (self expect: (DeckCommand new helpText indexOfSubstring: 'deck on: aDeck')) to beGreaterThan: 0
  ]
]

TestCase subclass: DeckOutlineTest [
  plan [
    ^Outline title: 'Projet' do: [:p |
      p section: 'Objectifs' do: [:s | s task: 'écrire'. s task: 'tester'. s note: 'Pourquoi
parce que'].
      p section: 'Détails' do: [:s |
        s section: 'Partie A' do: [:a | a task: 'x'].
        s code: '3 + 4' language: #smalltalk.
        s table: #(#(1 2) #('=A1 + B1'))].
      p note: 'Conclusion
fin du plan']
  ]
  testOutlineBecomesADeck [
    | d |
    d := self plan asDeck.
    (self expect: (d slides collect: [:s | s title]) asArray) to equal: #('Projet' 'Objectifs' 'Détails' 'Partie A' 'Code' 'Tableau' 'Conclusion').
    (self expect: (d slides collect: [:s | s layout]) asArray) to equal: #(#title #content #section #content #content #content #content).
    (self expect: (d at: 2) elements first items) to equal: #('écrire' 'tester').
    (self expect: (d at: 2) elements last text) to equal: 'Pourquoi
parce que'.
    (self expect: (d at: 5) elements first live) to beTrue.
    (self expect: ((d at: 6) elements first object at: 'A2')) to equal: 3.
    (self expect: (d at: 7) elements first text) to equal: 'fin du plan'.
    (self expect: (Deck fromString: d dslString) dslString) to equal: d dslString
  ]
  testUntrustedOutlineGivesUntrustedDeck [
    | o |
    o := self plan.
    o trusted: false.
    (self expect: o asDeck isTrusted) to beFalse.
    (self expect: ((o asDeck at: 6) elements first object) trusted) to beFalse
  ]
  testOutlineOnASlideIsItsTree [
    | scr v d |
    d := Deck title: 'x' do: [:k | k slide: 'Le plan' do: [:s | s object: self plan]].
    scr := Screen width: 80 height: 24.
    v := SlideView new deck: d; yourself.
    v bounds: scr bounds.
    v drawOn: (Canvas on: scr).
    (self expect: ((scr lines inject: '' into: [:a :l | a , l]) indexOfSubstring: 'Objectifs')) to beGreaterThan: 0
  ]
  testPresentThisOutline [
    | scr desktop tool before |
    scr := Screen width: 100 height: 30.
    desktop := Desktop on: scr.
    tool := desktop launch: OutlineTool.
    [tool setOutline: self plan.
     before := desktop applications size.
     tool presentOutline.
     (self expect: desktop applications size) to equal: before + 1.
     (self expect: (desktop applications detect: [:a | a class == DeckTool]) deck size) to equal: 7]
      ensure: [desktop applications copy do: [:a | a quit]]
  ]
]

TestCase subclass: DeckExportTest [
  testMarkdown [
    | m |
    m := DeckModelTest new sample asMarkdown.
    (self expect: (m indexOfSubstring: '# Le tableur objet')) to equal: 1.
    (self expect: (m indexOfSubstring: '- cellules objets')) to beGreaterThan: 0.
    (self expect: (m indexOfSubstring: '> insister')) to beGreaterThan: 0.
    (self expect: (m indexOfSubstring: '| A | B |')) to beGreaterThan: 0.
    (self expect: (m indexOfSubstring: '| 3 |')) to beGreaterThan: 0.
    (self expect: (m indexOfSubstring: '```smalltalk')) to beGreaterThan: 0.
    "le code n'est pas évalué"
    (self expect: (m indexOfSubstring: '→ 7')) to equal: 0
  ]
  testHtmlIsEscapedAndSelfContained [
    | d h |
    d := Deck title: '<script>' do: [:k | k slide: 'a & b' do: [:s | s text: '<b>"x"</b>'. s object: #(1 2) lineChart]].
    h := d asHtml.
    (self expect: (h indexOfSubstring: '<script>')) to equal: 0.
    (self expect: (h indexOfSubstring: '&lt;script&gt;')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: 'a &amp; b')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: '&quot;x&quot;')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: '<polyline')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: 'http')) to equal: 0
  ]
  testMarkdownCellsEscapeBars [
    (self expect: (DeckExport cellText: 'a|b')) to equal: 'a\|b'
  ]
]
