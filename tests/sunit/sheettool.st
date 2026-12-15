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
