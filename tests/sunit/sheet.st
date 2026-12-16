"Tableur objet (épique #168) : modèle Sheet (99-sheet.st) — adresses, saisie, formules en
 Smalltalk (cases, colonnes, plages, noms, globales), erreurs, débordement, recalcul incrémental,
 éditions annulables, structure (recopie, insertion, suppression, tri), formats"
TestCase subclass: SheetAddressTest [
  testColumnNames [
    (self expect: ((#(1 2 26 27 52 53 702 703 16384) collect: [:n | Sheet columnName: n]))) to equal: #('A' 'B' 'Z' 'AA' 'AZ' 'BA' 'ZZ' 'AAA' 'XFD').
    (self expect: ((#('A' 'Z' 'AA' 'XFD') collect: [:n | Sheet columnIndexOf: n]))) to equal: #(1 26 27 16384).
    (self expect: (Sheet columnIndexOf: 'XFE')) to beNil.
    (self expect: (Sheet columnIndexOf: 'ABCD')) to beNil.
    (self expect: (Sheet columnIndexOf: 'a')) to beNil.
    (self expect: (Sheet columnIndexOf: '')) to beNil
  ]
  testCellNames [
    (self expect: (Sheet parseName: 'B3')) to equal: #(3 2).
    (self expect: (Sheet parseName: 'XFD1048576')) to equal: #(1048576 16384).
    (self expect: (Sheet parseName: 'A1048577')) to beNil.
    (self expect: (Sheet parseName: 'A0')) to beNil.
    (self expect: (Sheet parseName: 'A01')) to beNil.
    (self expect: (Sheet parseName: 'b3')) to beNil.
    (self expect: (Sheet parseName: 'B')) to beNil.
    (self expect: (Sheet parseName: '3')) to beNil.
    (self expect: (Sheet parseName: 'B3x')) to beNil.
    (self expect: (Sheet nameOfRow: 12 column: 28)) to equal: 'AB12'
  ]
  testAddressOf [
    (self expect: (Sheet addressOf: 'c7')) to equal: #(7 3).
    (self expect: (Sheet addressOf: #D2)) to equal: #(2 4).
    (self expect: (Sheet addressOf: #(5 6))) to equal: #(5 6).
    (self expect: [Sheet addressOf: 'zz'] ) to raise: Error.
    (self expect: [Sheet addressOf: #(0 1)]) to raise: Error.
    (self expect: [Sheet addressOf: 42]) to raise: Error
  ]
  testKeysAreDistinctAndReversible [
    | s keys |
    s := Sheet new.
    keys := Set new.
    #(#(1 1) #(1 16384) #(2 1) #(1048576 16384) #(77 300)) do: [:a | | k |
      k := s keyOfRow: (a at: 1) column: (a at: 2).
      keys add: k.
      (self expect: {s rowOfKey: k. s columnOfKey: k}) to equal: a].
    (self expect: keys size) to equal: 5
  ]
  testParseInput [
    (self expect: (Sheet parseInput: '  =A1 + 2 ')) to equal: #('A1 + 2' nil).
    (self expect: (Sheet parseInput: '42')) to equal: #(nil 42).
    (self expect: (Sheet parseInput: '-7')) to equal: #(nil -7).
    (self expect: ((Sheet parseInput: '2.5') at: 2)) to equal: 2.5.
    (self expect: ((Sheet parseInput: '1e3') at: 2)) to equal: 1000.0.
    (self expect: (Sheet parseInput: 'bonjour')) to equal: #(nil 'bonjour').
    (self expect: (Sheet parseInput: '1.')) to equal: #(nil '1.').
    (self expect: (Sheet parseInput: '--1')) to equal: #(nil '--1').
    (self expect: (Sheet parseInput: '')) to equal: #(nil nil).
    (self expect: (Sheet parseInput: '  ')) to equal: #(nil nil)
  ]
  testFormatDecimals [
    (self expect: (Sheet format: 3.14159 decimals: 2)) to equal: '3.14'.
    (self expect: (Sheet format: 2.5 decimals: 0)) to equal: '3'.
    (self expect: (Sheet format: -0.125 decimals: 2)) to equal: '-0.13'.
    (self expect: (Sheet format: 7 decimals: 3)) to equal: '7.000'.
    (self expect: (Sheet format: 1/3 decimals: 4)) to equal: '0.3333'.
    (self expect: (Sheet format: 0.05 decimals: 1)) to equal: '0.1'
  ]
]

TestCase subclass: SheetFormulaTest [
  | s |
  setUp [ s := Sheet named: 'test' ]
  testValuesAndFormulas [
    s at: 'A1' put: 10. s at: 'A2' put: 20.
    s at: 'A3' formula: 'A1 + A2'.
    (self expect: (s at: 'A3')) to equal: 30.
    s enter: '=A3 * 2' at: 'B1'.
    (self expect: (s at: 'B1')) to equal: 60.
    s at: 'A1' put: 1.
    (self expect: {s at: 'A3'. s at: 'B1'}) to equal: #(21 42)
  ]
  testObjectsInCells [
    s at: 'A1' put: #(3 1 2).
    s at: 'A2' put: 'texte'.
    s at: 'B1' formula: 'A1 asSortedCollection asArray'.
    s at: 'B2' formula: 'A2 reverse asUppercase'.
    s at: 'B3' formula: '3 -> 4'.
    (self expect: (s at: 'B1')) to equal: #(1 2 3).
    (self expect: (s at: 'B2')) to equal: 'ETXET'.
    (self expect: (s at: 'B3') key) to equal: 3
  ]
  testColumnsAndRanges [
    s at: 'A1' put: 'Prix'.
    1 to: 4 do: [:i | s at: {i + 1. 1} put: i * 10].
    s at: 'B1' put: 1. s at: 'B2' put: 2.
    s at: 'C1' formula: 'A sum'.
    s at: 'C2' formula: '(A from: 2 to: 3) sum'.
    s at: 'C3' formula: '((A to: B) from: 1 to: 2) sum'.
    s at: 'C4' formula: 'A count'.
    s at: 'C5' formula: '(A select: [:x | x isNumber and: [x > 15]]) size'.
    s at: 'C6' formula: 'A at: 3'.
    s at: 'C7' formula: '(A from: 2 to: 5) average'.
    s at: 'C8' formula: '{A max. A min}'.
    s at: 'C9' formula: '(A to: B) name'.
    (self expect: ((1 to: 9) collect: [:r | s at: {r. 3}])) to equal: {100. 30. 13. 5. 3. 20. 25. #(40 10). 'A:B'}
  ]
  testColumnGrowsWhenACellIsAddedBelow [
    s at: 'A1' put: 1. s at: 'A2' put: 2.
    s at: 'B1' formula: 'A sum'.
    (self expect: (s at: 'B1')) to equal: 3.
    s at: 'A7' put: 10.
    (self expect: (s at: 'B1')) to equal: 13.
    s clear: 'A7'.
    (self expect: (s at: 'B1')) to equal: 3
  ]
  testHereAndSelf [
    1 to: 3 do: [:i | s at: {i. 1} put: i * i].
    s at: 'B2' formula: 'A here + self row'.
    s at: 'C3' formula: 'self address , '':'' , self column printString'.
    (self expect: (s at: 'B2')) to equal: 6.
    (self expect: (s at: 'C3')) to equal: 'C3:3'
  ]
  testFormulaSeesNoFieldOfItsCell [
    s at: 'A1' formula: 'formula'.
    s at: 'A2' formula: 'sheet'.
    (self expect: (s at: 'A1') kind) to equal: #name.
    (self expect: (s at: 'A2') kind) to equal: #name
  ]
  testNames [
    s at: 'B1' put: 0.2.
    s name: 'taux' at: 'B1'.
    s at: 'A1' put: 100.
    s at: 'A2' formula: 'A1 * taux'.
    (self expect: (s at: 'A2')) to equal: 20.0.
    s at: 'B1' put: 1/2.
    (self expect: (s at: 'A2')) to equal: 50.
    (self expect: [s name: 'Taux' at: 'B1']) to raise: Error
  ]
  testGlobalsAndTemporaries [
    s at: 'A1' formula: '| t | t := 0. #(1 2 3) do: [:x | t := t + x]. t'.
    s at: 'A2' formula: 'OrderedCollection new add: 3; yourself'.
    s at: 'A3' formula: '[:A1 | A1 * 2] value: 21'.
    (self expect: (s at: 'A1')) to equal: 6.
    (self expect: (s at: 'A2') asArray) to equal: #(3).
    (self expect: (s at: 'A3')) to equal: 42
  ]
  testStringsCommentsAndSymbolsAreNotNames [
    s at: 'B1' put: 5.
    s at: 'A1' formula: '''B1'' size + #B1 size + $B value + #(B1 C2) size "B1"'.
    (self expect: (s at: 'A1')) to equal: 2 + 2 + 66 + 2
  ]
  testScanIdentifiers [
    (self expect: ((Sheet scanIdentifiers: 'A1 at: B2 put: #C3. "D4" #(E5 F6) foo: [:G7 | G7 + H8]') collect: [:e | e at: 1]))
      to equal: #('A1' 'B2' 'H8').
    (self expect: (Sheet scanIdentifiers: 'x := 16rFF + 2r101 + 1e3 + 3.5')) to equal: #(#('x' 1 1)).
    (self expect: (Sheet scanIdentifiers: '''it''''s A1''')) to equal: #().
    (self expect: (Sheet scanIdentifiers: '"pas fini A1')) to equal: #()
  ]
  testShiftAndRewrite [
    (self expect: (Sheet shift: 'A1 + B sum + (A from: 1 to: 2) size' rows: 2 columns: 1)) to equal: 'B3 + C sum + (B from: 1 to: 2) size'.
    (self expect: (Sheet shift: 'A1 + ''A1'' + #A1' rows: 1 columns: 0)) to equal: 'A2 + ''A1'' + #A1'.
    (self expect: (Sheet shift: 'A2 * 2' rows: -2 columns: 0)) to equal: 'refError * 2'.
    (self expect: (Sheet shift: 'XFD1 + 1' rows: 0 columns: 1)) to equal: 'refError + 1'
  ]
  testErrorsAreValues [
    s at: 'A1' formula: '1 / 0'.
    s at: 'A2' formula: 'A1 + 1'.
    s at: 'A3' formula: 'inconnu + 1'.
    s at: 'A4' formula: '1 +'.
    s at: 'A5' formula: 'nil foo'.
    (self expect: ((1 to: 5) collect: [:r | (s at: {r. 1}) kind])) to equal: #(#error #error #name #syntax #error).
    (self expect: (s at: 'A2') origin) to equal: 'A1'.
    (self expect: (s at: 'A1') displayString) to equal: '#ERR'.
    (self expect: (s at: 'A3') label) to equal: '#NOM?'.
    (self expect: ((s at: 'A3') message indexOfSubstring: 'inconnu') > 0) to beTrue.
    s at: 'A1' put: 4.
    (self expect: (s at: 'A2')) to equal: 5
  ]
  testCycles [
    s at: 'A1' formula: 'B1 + 1'.
    s at: 'B1' formula: 'A1 + 1'.
    s at: 'C1' formula: 'C1'.
    (self expect: (s at: 'A1') kind) to equal: #cycle.
    (self expect: (s at: 'B1') kind) to equal: #cycle.
    (self expect: (s at: 'C1') kind) to equal: #cycle.
    s at: 'B1' put: 7.
    (self expect: (s at: 'A1')) to equal: 8
  ]
  testTimeLimit [
    <timeout: 20000>
    s timeLimitMs: 30.
    s at: 'A1' formula: '[true] whileTrue'.
    "limite relevée : sous un GC à petits pas, un cycle peut tomber dans le calcul de A2"
    s timeLimitMs: 2000.
    s at: 'A2' formula: '3 + 4'.
    (self expect: (s at: 'A1') kind) to equal: #timeout.
    (self expect: (s at: 'A2')) to equal: 7
  ]
  testSpill [
    s at: 'A1' formula: '#(1 2 3) spill'.
    s at: 'B1' formula: '#(#(1 2) #(3 4)) spill'.
    s at: 'D1' formula: 'A sum'.
    (self expect: {s at: 'A1'. s at: 'A2'. s at: 'A3'. s at: 'A4'}) to equal: #(1 2 3 nil).
    (self expect: {s at: 'B1'. s at: 'C1'. s at: 'B2'. s at: 'C2'}) to equal: #(1 2 3 4).
    (self expect: (s at: 'D1')) to equal: 6.
    (self expect: s rowCount) to equal: 3.
    s at: 'A1' formula: '#(5 5) spill'.
    (self expect: {s at: 'A2'. s at: 'A3'. s at: 'D1'}) to equal: #(5 nil 10).
    s at: 'A2' put: 'bloque'.
    (self expect: (s at: 'A1') kind) to equal: #spill.
    s clear: 'A2'.
    (self expect: (s at: 'A2')) to equal: 5
  ]
  testUndoRedo [
    s at: 'A1' put: 1.
    s at: 'A1' formula: 'A2 + 1'.
    s at: 'A2' put: 10.
    (self expect: (s at: 'A1')) to equal: 11.
    s undo.
    (self expect: (s at: 'A1') kind) to equal: #error.
    s undo.
    (self expect: (s at: 'A1')) to equal: 1.
    (self expect: (s cellAt: 'A1') formula) to beNil.
    s redo. s redo.
    (self expect: (s at: 'A1')) to equal: 11.
    (self expect: s canRedo) to beFalse
  ]
  testFillDownSharesTheCode [
    s at: 'A1' put: 1.
    s at: 'A2' formula: 'A1 + 1'.
    s fillDownTop: 2 left: 1 bottom: 200 right: 1.
    (self expect: (s at: 'A200')) to equal: 200.
    (self expect: (s cellAt: 'A200') formula) to equal: 'A199 + 1'.
    s at: 'A1' put: 101.
    (self expect: (s at: 'A200')) to equal: 300.
    s undo. s undo.
    (self expect: (s cellAt: 'A3')) to beNil
  ]
  testLongChainIsRecomputedInOrder [
    <timeout: 60000>
    s at: 'A1' put: 0.
    s batch: [2 to: 500 do: [:i | s at: {i. 1} formula: 'A' , (i - 1) printString , ' + 2']].
    (self expect: (s at: 'A500')) to equal: 998.
    s at: 'A1' put: 2.
    (self expect: (s at: 'A500')) to equal: 1000
  ]
  testInsertAndDeleteRows [
    s at: 'A1' put: 1. s at: 'A2' put: 2. s at: 'A3' put: 3.
    s at: 'B3' formula: 'A3 + A1'.
    s at: 'C1' formula: 'A sum'.
    s insertRows: 2 at: 2.
    (self expect: (s cellAt: 'B5') formula) to equal: 'A5 + A1'.
    (self expect: {s at: 'A4'. s at: 'B5'. s at: 'C1'}) to equal: #(2 4 6).
    s deleteRows: 1 at: 1.
    (self expect: (s cellAt: 'B4') formula) to equal: 'A4 + refError'.
    (self expect: (s at: 'B4') kind) to equal: #ref.
    s undo.
    (self expect: (s at: 'B5')) to equal: 4.
    s undo.
    (self expect: (s at: 'B3')) to equal: 4
  ]
  testInsertAndDeleteColumns [
    s at: 'A1' put: 1. s at: 'B1' put: 2.
    s at: 'C1' formula: 'A1 + B sum'.
    s column: 2 width: 15.
    s insertColumns: 1 at: 2.
    (self expect: (s cellAt: 'D1') formula) to equal: 'A1 + C sum'.
    (self expect: (s at: 'D1')) to equal: 3.
    (self expect: (s widthOfColumn: 3)) to equal: 15.
    s deleteColumns: 2 at: 2.
    (self expect: (s cellAt: 'B1') formula) to equal: 'A1 + refError sum'.
    s undo.
    (self expect: (s at: 'D1')) to equal: 3
  ]
  testSort [
    #(#('b' 3) #('a' 1) #(nil 2) #(5 4) #('c' 5)) doWithIndex: [:p :i | s at: {i. 1} put: (p at: 1). s at: {i. 2} put: (p at: 2)].
    s at: 'C1' formula: 'B1 * 10'.
    s sortTop: 1 left: 1 bottom: 5 right: 3 by: 1 descending: false.
    (self expect: ((1 to: 5) collect: [:r | s at: {r. 1}])) to equal: #(5 'a' 'b' 'c' nil).
    (self expect: ((1 to: 5) collect: [:r | s at: {r. 2}])) to equal: #(4 1 3 5 2).
    (self expect: (s cellAt: 'C3') formula) to equal: 'B3 * 10'.
    (self expect: (s at: 'C3')) to equal: 30.
    s sortTop: 1 left: 1 bottom: 5 right: 2 by: 2 descending: true.
    (self expect: ((1 to: 5) collect: [:r | s at: {r. 2}])) to equal: #(5 4 3 2 1)
  ]
  testFormatsAndTexts [
    | f |
    s at: 'A1' put: 3.14159.
    s at: 'A2' put: nil.
    s at: 'A3' formula: '1/0'.
    f := SheetFormat new decimals: 2; yourself.
    s setFormat: f row: 1 column: 1.
    (self expect: (s textAtRow: 1 column: 1)) to equal: '3.14'.
    (self expect: (s textAtRow: 2 column: 1)) to equal: ''.
    (self expect: (s textAtRow: 3 column: 1)) to equal: '#ERR'.
    (self expect: (s formatAt: 'A1') decimals) to equal: 2
  ]
  testUntrustedFormulasSeeNoAuthority [
    s at: 'A1' formula: 'Smalltalk'.
    s at: 'A2' formula: '#(1 2) size'.
    (self expect: (s at: 'A1') == Smalltalk) to beTrue.
    s trusted: false.
    (self expect: (s at: 'A1') kind) to equal: #name.
    (self expect: (s at: 'A2')) to equal: 2.
    s trusted: true.
    (self expect: (s at: 'A1') == Smalltalk) to beTrue
  ]
  testObserversAndSlices [
    | n |
    n := 0.
    s onChange: [:x | n := n + 1].
    s autoCompute: false.
    s at: 'A1' put: 2.
    s at: 'A2' formula: 'A1 * 3'.
    (self expect: s stale isEmpty) to beFalse.
    (self expect: (s computeStaleFor: 1000)) to beTrue.
    (self expect: (s at: 'A2')) to equal: 6.
    (self expect: n >= 3) to beTrue
  ]
]

"fichiers (99-sheetfile.st) : CSV / TSV et format du tableur"
TestCase subclass: SheetFileTest [
  nl [ ^String with: (Character value: 10) ]
  testCsvParsing [
    | nl |
    nl := self nl.
    (self expect: (SheetCsv parse: 'a,b,c' , nl , '1,"x,y",3' , nl separator: $,)) to equal: #(#('a' 'b' 'c') #('1' 'x,y' '3')).
    (self expect: (SheetCsv parse: '"q""q",,"m' , nl , 'l"' separator: $,)) to equal: {{'q"q'. ''. 'm' , nl , 'l'}}.
    (self expect: (SheetCsv parse: 'a;b' , (String with: (Character value: 13) with: (Character value: 10)) , 'c;d' separator: $;)) to equal: #(#('a' 'b') #('c' 'd')).
    (self expect: (SheetCsv parse: '' separator: $,)) to equal: #().
    (self expect: [SheetCsv parse: '"abc' separator: $,]) to raise: SheetFileError.
    (self expect: [SheetCsv parse: 'a"b' separator: $,]) to raise: SheetFileError.
    (self expect: [SheetCsv parse: 42 separator: $,]) to raise: SheetFileError
  ]
  testCsvWritingRoundTrips [
    | rows |
    rows := {{'a'. 'b,c'}. {'"x"'. ''. ' sp'}. {'l1' , self nl , 'l2'}}.
    (self expect: (SheetCsv parse: (SheetCsv write: rows separator: $,) separator: $,)) to equal: rows.
    (self expect: (SheetCsv write: #(#('a' nil)) separator: $;)) to equal: 'a;' , self nl
  ]
  testSeparatorIsGuessed [
    (self expect: (SheetCsv guessSeparator: 'a;b;c,d')) to equal: $;.
    (self expect: (SheetCsv guessSeparator: 'a' , (String with: (Character value: 9)) , 'b')) to equal: (Character value: 9).
    (self expect: (SheetCsv guessSeparator: 'abc')) to equal: $,
  ]
  testCsvGivesValuesNeverFormulas [
    | s |
    s := Sheet fromCsv: 'nom,prix' , self nl , 'pomme,3.5' , self nl , 'poire,=1+1' , self nl.
    (self expect: s asValues) to equal: #(#('nom' 'prix') #('pomme' 3.5) #('poire' '=1+1')).
    (self expect: (s cellAt: 'B3') formula) to beNil.
    (self expect: (s asCsv: $;)) to equal: 'nom;prix' , self nl , 'pomme;3.5' , self nl , 'poire;=1+1' , self nl
  ]
  testSheetFormatRoundTrips [
    | s t b |
    s := Sheet rows: #(#('x' 'double') #(2 '=A2 * 2')).
    s name: 'k' at: 'A2'.
    s setFormat: (SheetFormat new decimals: 1; bold: true; fill: #red; yourself) row: 2 column: 2.
    s column: 2 width: 14.
    s freezeRows: 1 columns: 0.
    s at: 'C1' put: (3 -> 4).
    b := s asBytes.
    t := Sheet fromBytes: b.
    (self expect: t trusted) to beFalse.
    (self expect: t asValues) to equal: #(#('x' 'double' '3->4') #(2 4 nil)).
    (self expect: (t textAtRow: 2 column: 2)) to equal: '4.0'.
    (self expect: (t widthOfColumn: 2)) to equal: 14.
    (self expect: (t names at: 'k')) to equal: #(2 1).
    (self expect: t frozenRows) to equal: 1.
    (self expect: t asBytes) to equal: b
  ]
  testBadSheetDataIsRefused [
    | ok |
    ok := #(#sheet 1 'x' #() #() #() #() #(0 0)).
    (self expect: (Sheet fromData: ok) rowCount) to equal: 0.
    {#(#sheet 2 'x' #() #() #() #() #(0 0)).
     #(#sheet 1 'x' #(#(0 1 2 nil)) #() #() #() #(0 0)).
     #(#sheet 1 'x' #(#(1 1 2 'A1')) #() #() #() #(0 0)).
     #(#sheet 1 'x' #(#(1 1 2 nil) #(1 1 3 nil)) #() #() #() #(0 0)).
     #(#sheet 1 'x' #() #(#(1 0)) #() #() #(0 0)).
     #(#sheet 1 'x' #() #() #(#(1 1 nil #center false nil)) #() #(0 0)).
     #(#sheet 1 'x' #() #() #() #(#('Grand' 1 1)) #(0 0)).
     #(#sheet 1 'x' #() #() #() #() #(-1 0)).
     #(#sheet 1 'x' #() #() #() #())} do: [:d |
      (self expect: [Sheet fromData: d]) to raise: SheetFileError].
    (self expect: [Sheet fromBytes: 'zz']) to raise: SheetFileError
  ]
  testFilesThroughTheTool [
    | d app fs |
    d := Desktop on: (Screen width: 100 height: 30).
    app := d launch: SheetTool.
    [app sheet at: 'A1' put: 6. app sheet at: 'A2' formula: 'A1 * 7'.
     app writeTo: '/feuille.sheet'.
     app newSheet.
     app loadFile: '/feuille.sheet'.
     (self expect: (app sheet at: 'A2')) to equal: 42.
     (self expect: app sheet trusted) to beFalse.
     (self expect: app sheet name) to equal: 'feuille.sheet'.
     Fs write: '/v.csv' with: 'a;b' , self nl , '1;2' , self nl.
     app grid moveTo: 5 column: 3.
     app importCsv: '/v.csv'.
     (self expect: {app sheet at: 'C5'. app sheet at: 'D6'}) to equal: #('a' 2)]
      ensure: [app quit]
  ]
]
