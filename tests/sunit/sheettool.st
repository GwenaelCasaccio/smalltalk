"Tableur au bureau (99-sheettool.st) : saisie, déplacements, sélection, presse-papiers, recopie,
 annulation, volets figés, script qui modifie la feuille, commande des shells"
TestCase subclass: SheetToolTest [
  | screen desktop app |
  setUp [
    screen := Screen width: 100 height: 30.
    desktop := Desktop on: screen.
    app := desktop launch: SheetTool.
    desktop handleEvent: (Key function: 3)
  ]
  tearDown [ app quit ]
  ctrl: aCharacter [ ^aCharacter value + 67108864 ]
  shift: aKey [ ^aKey + 16777216 ]
  type: aString [ aString do: [:c | desktop handleEvent: c value] ]
  enter: aString [ self type: aString. desktop handleEvent: Key enter ]
  screenText [ desktop draw. ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))] ]
  shows: aString [ ^(self screenText indexOfSubstring: aString) > 0 ]
  sheet [ ^app sheet ]

  testTypingValuesAndAFormula [
    self enter: '1'.
    self enter: '2'.
    self enter: '=A1 + A2 * 10'.
    "Smalltalk : de gauche à droite, (1 + 2) * 10"
    (self expect: (self sheet at: 'A3')) to equal: 30.
    (self expect: (self sheet cellAt: 'A3') formula) to equal: 'A1 + A2 * 10'.
    (self expect: app grid address) to equal: 'A4'.
    (self expect: (self shows: '30')) to beTrue.
    desktop handleEvent: Key up.
    (self expect: app input text) to equal: '=A1 + A2 * 10'
  ]
  testEscapeCancelsEditing [
    self enter: '5'.
    desktop handleEvent: Key up.
    self type: '99'.
    (self expect: app isEditing) to beTrue.
    desktop handleEvent: Key escape.
    (self expect: app isEditing) to beFalse.
    (self expect: (self sheet at: 'A1')) to equal: 5.
    (self expect: app input text) to equal: '5'
  ]
  testTabMovesRightAndEnterEditsTheCell [
    self type: 'a'. desktop handleEvent: Key tab.
    self type: 'b'. desktop handleEvent: Key tab.
    (self expect: {self sheet at: 'A1'. self sheet at: 'B1'. app grid address}) to equal: #('a' 'b' 'C1').
    desktop handleEvent: Key left.
    desktop handleEvent: Key enter.
    (self expect: app isEditing) to beTrue.
    (self expect: app input text) to equal: 'b'.
    self type: 'c'. desktop handleEvent: Key enter.
    (self expect: (self sheet at: 'B1')) to equal: 'bc'
  ]
  testSelectionShowsCountAndSum [
    self enter: '1'. self enter: '2'. self enter: 'x'. self enter: '3'.
    1 to: 4 do: [:i | desktop handleEvent: Key up].
    1 to: 3 do: [:i | desktop handleEvent: (self shift: Key down)].
    (self expect: app grid selectionName) to equal: 'A1:A4'.
    (self expect: (self shows: 'n=4 Σ=6')) to beTrue
  ]
  testDeleteClearsTheSelectionAndUndoRestores [
    self enter: '1'. self enter: '2'.
    desktop handleEvent: Key up. desktop handleEvent: Key up.
    desktop handleEvent: (self shift: Key down).
    desktop handleEvent: Key delete.
    (self expect: {self sheet at: 'A1'. self sheet at: 'A2'}) to equal: #(nil nil).
    desktop handleEvent: (self ctrl: $z).
    (self expect: {self sheet at: 'A1'. self sheet at: 'A2'}) to equal: #(1 2).
    desktop handleEvent: (self ctrl: $y).
    (self expect: (self sheet at: 'A1')) to beNil
  ]
  testCopyAndPasteKeepRelativeFormulas [
    self enter: '1'. self enter: '2'. self enter: '=A1 + A2'.
    desktop handleEvent: Key up.
    app copySelection.
    desktop handleEvent: Key right.
    app paste.
    (self expect: (self sheet cellAt: 'B3') formula) to equal: 'B1 + B2'.
    (self expect: (self sheet at: 'B3')) to beKindOf: SheetFault
  ]
  testPasteTextFromAnotherProgram [
    | nl tab |
    nl := String new: 1 withAll: (Character value: 10).
    tab := String new: 1 withAll: (Character value: 9).
    app pasteText: '1' , tab , 'deux' , nl , '=A1 * 3' , tab , '4.5' , nl.
    (self expect: {self sheet at: 'A1'. self sheet at: 'B1'. self sheet at: 'A2'. self sheet at: 'B2'}) to equal: #(1 'deux' 3 4.5).
    desktop handleEvent: (self ctrl: $z).
    (self expect: self sheet cells isEmpty) to beTrue
  ]
  testFillDownWithCtrlD [
    self enter: '1'. self enter: '=A1 * 2'.
    desktop handleEvent: Key up.
    1 to: 3 do: [:i | desktop handleEvent: (self shift: Key down)].
    desktop handleEvent: (self ctrl: $d).
    (self expect: ((1 to: 5) collect: [:r | self sheet at: {r. 1}])) to equal: #(1 2 4 8 16)
  ]
  testScriptChangesAreShown [
    self sheet at: 'C2' put: 40.
    self sheet at: 'C3' formula: 'C2 + 2'.
    (self expect: (self shows: '42')) to beTrue.
    self sheet at: 'C2' put: 100.
    (self expect: (self shows: '102')) to beTrue
  ]
  testFaultsAreShownAndExplainedInTheStatus [
    self enter: '=1/0'.
    desktop handleEvent: Key up.
    (self expect: (self shows: '#ERR')) to beTrue.
    (self expect: (self shows: 'division')) to beTrue
  ]
  testFrozenRowsStayVisible [
    self sheet at: 'A1' put: 'En-tête'.
    self sheet batch: [2 to: 80 do: [:i | self sheet at: {i. 1} put: i]].
    desktop handleEvent: Key down.
    app freeze.
    (self expect: self sheet frozenRows) to equal: 1.
    1 to: 60 do: [:i | desktop handleEvent: Key down].
    (self expect: (self shows: 'En-tête')) to beTrue.
    (self expect: (self shows: '61')) to beTrue.
    app freeze.
    (self expect: self sheet frozenRows) to equal: 0
  ]
  testStructureActions [
    self enter: '3'. self enter: '1'. self enter: '2'.
    desktop handleEvent: Key up.
    app sortDescending: false.
    (self expect: ((1 to: 3) collect: [:r | self sheet at: {r. 1}])) to equal: #(1 2 3).
    app insertRows.
    (self expect: ((1 to: 4) collect: [:r | self sheet at: {r. 1}])) to equal: #(1 2 nil 3).
    app deleteRows.
    (self expect: ((1 to: 3) collect: [:r | self sheet at: {r. 1}])) to equal: #(1 2 3).
    app widen: 3.
    (self expect: (self sheet widthOfColumn: 1)) to equal: Sheet defaultWidth + 3
  ]
  testFormatsAreApplied [
    self enter: '3.14159'.
    desktop handleEvent: Key up.
    app formatsDo: [:f | f decimals: 2].
    (self expect: (self shows: '3.14 ')) to beTrue.
    app toggleBold.
    (self expect: (self sheet formatAt: 'A1') bold) to beTrue.
    app clearFormat.
    (self expect: (self sheet formatAt: 'A1')) to beNil
  ]
  testFindMovesToTheNextMatch [
    self sheet at: 'B5' put: 'pomme'.
    self sheet at: 'D2' put: 'poire'.
    app findNext: 'po'.
    (self expect: app grid address) to equal: 'D2'.
    app findNext: 'po'.
    (self expect: app grid address) to equal: 'B5'
  ]
  testRegisteredWithACommand [
    (self expect: (Application descriptorNamed: 'Tableur')) to beKindOf: AppDescriptor.
    (self expect: (Smalltalk at: 'sheet') class) to equal: SheetCommand
  ]
  testSheetOfObjects [
    | s |
    s := Sheet on: #('un' 'deux') columns: {#size. #double -> '_ size * 2'}.
    (self expect: s asValues) to equal: #(#('objet' 'size' 'double') #('un' 2 4) #('deux' 4 8)).
    (self expect: (s cellAt: 'C3') formula) to equal: 'A3 size * 2'.
    (self expect: s frozenRows) to equal: 1.
    (self expect: (Sheet substitute: 'A2' in: 'a_b + _ + (_)')) to equal: 'a_b + A2 + (A2)'
  ]
  testDebugFormulaReplaysTheBlock [
    self sheet at: 'A1' put: 20.
    self sheet at: 'A2' formula: 'A1 + 1'.
    "un débogueur de test : debug: aBlock rend la valeur du bloc"
    (self expect: ((self sheet cellAt: 'A2') debugIn: (SheetFakeDebugger new))) to equal: 21
  ]
]

Object subclass: SheetFakeDebugger [
  debug: aBlock [ ^aBlock value ]
]

TestCase subclass: SheetOutlineTest [
  testRowsRoundTrip [
    | rows s |
    rows := #(#('a' 'b' 'somme') #(1 2 '=A2 + B2') #(nil nil '=C sum')).
    s := Sheet rows: rows.
    (self expect: s asValues) to equal: #(#('a' 'b' 'somme') #(1 2 3) #(nil nil 3)).
    (self expect: s asRows) to equal: rows.
    (self expect: (Sheet formulaOf: #'=x')) to beNil.
    (self expect: (Sheet formulaOf: '  = 1 + 1')) to equal: '1 + 1'
  ]
  testPlanTablesComputeFormulas [
    | t |
    t := OutlineTable rows: #(#('x' 'carré') #(3 '=A2 * A2') #(4 '=A3 * A3') #('total' '=(B from: 2 to: 3) sum')).
    (self expect: t hasFormulas) to beTrue.
    (self expect: (t displayTexts collect: [:r | r at: 2])) to equal: #('carré' '9' '16' '25').
    (self expect: (t outlineDetail indexOfSubstring: '| 25') > 0) to beTrue.
    (self expect: (t at: 2 at: 2)) to equal: '=A2 * A2'
  ]
  testUntrustedPlanFormulasHaveNoAuthority [
    | o t |
    o := Outline title: 'p' do: [:n | n table: #(#('=Smalltalk class name') #('=3 + 4'))].
    o trusted: false.
    t := o children first.
    (self expect: (t displayTexts collect: [:r | r first])) to equal: #('#NOM?' '7')
  ]
  testOpenInSheetAndSendBack [
    | d o tool app t |
    d := Desktop on: (Screen width: 100 height: 30).
    o := Outline title: 'Mesures' do: [:n | n table: #(#('a' 'b') #(1 2))].
    t := o children first.
    tool := OutlineTool openIn: d outline: o.
    [tool openInSheet: t.
     app := d applications detect: [:a | a isKindOf: SheetTool].
     (self expect: app sheet asValues) to equal: #(#('a' 'b') #(1 2)).
     app sheet at: 'C2' formula: 'A2 + B2'.
     app sheet at: 'A3' put: 'fin'.
     app sendBack.
     (self expect: t rows asArray) to equal: #(#('a' 'b' nil) #(1 2 '=A2 + B2') #('fin' nil nil)).
     (self expect: (t displayTexts at: 2) last) to equal: '3'.
     tool undo.
     (self expect: t rows asArray) to equal: #(#('a' 'b') #(1 2)).
     app quit]
      ensure: [tool quit]
  ]
]

"graphiques (99-sheetchart.st) : valeur, courbe en caractères, décoration #chart, fenêtre"
TestCase subclass: SheetChartTest [
  SheetChartTest class >> defaultTimeoutMs [ ^120000 ]
  testChartValue [
    | ch |
    ch := #(0 5 'x' 10 nil) chart.
    (self expect: ch values) to equal: #(0 5 10).
    (self expect: (ch scaled: 10)) to equal: #(0 500 1000).
    (self expect: (ch sparkline: 3)) to equal: '▁▄█'.
    (self expect: ((1 to: 100) asArray chart scaled: 4) size) to equal: 4.
    (self expect: (#(3 3) chart scaled: 5)) to equal: #(1000 1000).
    (self expect: (#(0 0) chart scaled: 5)) to equal: #(0 0).
    (self expect: (#(-10 10) lineChart decorationData: 8)) to equal: #(#line #(0 1000)).
    (self expect: #() chart sheetCellText) to equal: ''
  ]
  testFormulaMakesAChart [
    | s |
    s := Sheet new.
    1 to: 4 do: [:i | s at: {i. 1} put: i].
    s at: 'B1' formula: 'A chart'.
    (self expect: (s at: 'B1') isSheetChart) to beTrue.
    (self expect: (s textAtRow: 1 column: 2)) to equal: '▂▄▆█'
  ]
  testChartDataIsChecked [
    (self expect: (PixelLook isValid: #chart data: #(#bars #(0 500 1000)))) to beTrue.
    (self expect: (PixelLook isValid: #chart data: #(#pie #(0)))) to beFalse.
    (self expect: (PixelLook isValid: #chart data: #(#bars #(1001)))) to beFalse.
    (self expect: (PixelLook isValid: #chart data: {#bars. Array new: 1001 withAll: 0})) to beFalse.
    (self expect: (PixelLook isValid: #chart data: #(#bars 'abc'))) to beFalse.
    (self expect: (PixelLook isValid: #chart data: #(#line))) to beFalse
  ]
  testGridDecoratesChartCells [
    | scr d app decos |
    scr := Screen width: 100 height: 30.
    scr collectDecorations.
    d := Desktop on: scr.
    app := d launch: SheetTool.
    [1 to: 4 do: [:i | app sheet at: {i. 1} put: i * i].
     app sheet at: 'B1' formula: 'A lineChart'.
     d draw.
     decos := scr decorations select: [:e | e first == #chart].
     (self expect: decos size) to equal: 1.
     (self expect: (decos first at: 4) first) to equal: #line.
     (self expect: (decos first at: 4) last) to equal: #(63 250 563 1000)]
      ensure: [app quit]
  ]
  testChartsArePaintedInPixels [
    | paint a b |
    paint := [:data | | s p |
      s := Screen width: 20 height: 6. s collectDecorations.
      (Canvas on: s) fill: s bounds attr: Attr plain.
      (Canvas on: s) decorate: #chart rect: (Rect x: 1 y: 1 width: 16 height: 4) data: data.
      p := CellPainter theme: MonolitheTheme default.
      p paint: s.
      (p form copyRect: (p pixelsOf: (Rect x: 1 y: 1 width: 16 height: 4))) bits].
    a := paint value: #(#bars #(100 500 1000)).
    b := paint value: #(#bars #(1000 500 100)).
    (self expect: a = b) to beFalse.
    (self expect: (paint value: #(#line #(100 500 1000))) = a) to beFalse
  ]
  testChartWindowFollowsTheSheet [
    | scr d app text |
    scr := Screen width: 100 height: 30.
    d := Desktop on: scr.
    app := d launch: SheetTool.
    [app sheet at: 'A1' put: 'ventes'.
     app sheet at: 'A2' put: 4. app sheet at: 'A3' put: 8.
     app grid selectTop: 1 left: 1 bottom: 3 right: 1.
     app openChart: #bars.
     text := [d draw. scr lines inject: '' into: [:x :l | x , l]].
     (self expect: (text value indexOfSubstring: 'max 8') > 0) to beTrue.
     app sheet at: 'A3' put: 20.
     (self expect: (text value indexOfSubstring: 'max 20') > 0) to beTrue]
      ensure: [app quit]
  ]
]

"script et macros (99-sheetscript.st)"
Sheet subclass: SheetMacroSample [
  doubler: range [
    <macro: 'Doubler'>
    range top to: range bottom do: [:r | range left to: range right do: [:c | | v |
      v := self valueAtRow: r column: c.
      v isNumber ifTrue: [self at: {r. c} put: v * 2]]]
  ]
  total [ <macro: 'Total'> self formula: 'A sum' at: 'B1' ]
  notAMacro [ ^1 ]
]

TestCase subclass: SheetScriptTest [
  testScriptApi [
    | s seen |
    s := Sheet named: 'script'.
    seen := 0.
    s onChange: [:x | seen := seen + 1].
    s at: 'A1' put: 2.
    s formula: 'A1 raisedTo: 10' at: 'A2'.
    (self expect: (s at: 'A2')) to equal: 1024.
    (self expect: ((s rangeFrom: 'B3' to: 'A1') name)) to equal: 'A1:B3'.
    (self expect: seen > 0) to beTrue
  ]
  testMacrosOfASubclassAndOfTheSheet [
    | s ms |
    s := SheetMacroSample new.
    1 to: 3 do: [:i | s at: {i. 1} put: i].
    s macro: 'Vider A1' do: [:sh :range | sh clear: 'A1'].
    ms := s allMacros.
    (self expect: (ms collect: [:m | m key])) to equal: #('Vider A1' 'Doubler' 'Total').
    s runMacro: (ms at: 2) value on: (s rangeFrom: 'A1' to: 'A3').
    (self expect: (s rangeFrom: 'A1' to: 'A3') values) to equal: #(2 4 6).
    s undo.
    (self expect: (s rangeFrom: 'A1' to: 'A3') values) to equal: #(1 2 3).
    s runMacro: (ms at: 3) value on: nil.
    (self expect: (s at: 'B1')) to equal: 6.
    s runMacro: (ms at: 1) value on: nil.
    (self expect: (s at: 'B1')) to equal: 5.
    s removeMacro: 'Vider A1'.
    (self expect: s allMacros size) to equal: 2
  ]
  testMacroFromTheTool [
    | d app |
    d := Desktop on: (Screen width: 100 height: 30).
    app := SheetTool openIn: d on: SheetMacroSample new.
    [app sheet at: 'A1' put: 5. app sheet at: 'A2' put: 'x'.
     app grid selectTop: 1 left: 1 bottom: 2 right: 1.
     app runMacro: (app sheet allMacros detect: [:m | m key = 'Doubler']) value.
     (self expect: {app sheet at: 'A1'. app sheet at: 'A2'}) to equal: #(10 'x').
     app runMacro: [:range | 1 / 0].
     (self expect: (app sheet at: 'A1')) to equal: 10]
      ensure: [app quit]
  ]
]
