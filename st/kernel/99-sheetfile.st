"Tableur, fichiers (épique #168, étape 8). Deux formats, lus depuis des octets non fiables :
 - CSV / TSV (SheetCsv) : RFC 4180 (guillemets doublés, fins de ligne CRLF ou LF, champs entre
   guillemets sur plusieurs lignes), séparateur au choix ; lu en valeurs seulement (nombre ou
   texte : un champ =… reste du texte, pas de formule venue d'ailleurs) ; écrit les textes affichés.
 - format du tableur (.sheet) : Wire d'un tableau de données simples (Sheet>>asData : version,
   nom, cases {rangée colonne valeur formule}, largeurs, formats, noms, volets figés). Une valeur qui
   n'est pas une donnée simple (nil, booléen, nombre, chaîne, symbole, tableau de celles-ci) est
   écrite par son texte affiché. Relu par Sheet class>>fromData: qui vérifie tout et ne lève que
   SheetFileError ; une feuille lue d'un fichier est sans autorité (trusted: false) tant qu'on ne
   lui fait pas confiance.
 Tailles bornées par ce qui reste à lire (au plus MaxCells cases)."

Error subclass: SheetFileError [ ]

Object subclass: SheetCsv [
  MaxCells := 1000000.
  SheetCsv class >> maxCells [ ^MaxCells ]
  "rangées (Arrays de chaînes) d'un texte CSV ; sep : un Character ($, $; ou la tabulation)"
  SheetCsv class >> parse: aString separator: sep [
    | rows row field i n quoted cells ch s |
    aString isString ifFalse: [SheetFileError signal: 'csv: text expected'].
    s := aString.
    rows := OrderedCollection new.
    row := OrderedCollection new.
    field := WriteStream on: String new.
    quoted := false.
    cells := 0.
    n := s size.
    i := 1.
    n = 0 ifTrue: [^#()].
    [i <= n] whileTrue: [
      ch := s at: i.
      quoted
        ifTrue: [
          ch = $"
            ifTrue: [(i < n and: [(s at: i + 1) = $"]) ifTrue: [field nextPut: $". i := i + 1] ifFalse: [quoted := false]]
            ifFalse: [field nextPut: ch]]
        ifFalse: [
          ch = $"
            ifTrue: [
              field contents isEmpty ifFalse: [SheetFileError signal: 'csv: quote inside an unquoted field (line ' , (rows size + 1) printString , ')'].
              quoted := true]
            ifFalse: [
              (ch = sep or: [ch value = 10 or: [ch value = 13]])
                ifTrue: [
                  row add: field contents.
                  field := WriteStream on: String new.
                  (cells := cells + 1) > MaxCells ifTrue: [SheetFileError signal: 'csv: too many cells'].
                  row size > Sheet maxColumns ifTrue: [SheetFileError signal: 'csv: too many columns'].
                  ch = sep ifFalse: [
                    (ch value = 13 and: [i < n and: [(s at: i + 1) value = 10]]) ifTrue: [i := i + 1].
                    rows add: row asArray.
                    rows size > Sheet maxRows ifTrue: [SheetFileError signal: 'csv: too many rows'].
                    row := OrderedCollection new]]
                ifFalse: [field nextPut: ch]]].
      i := i + 1].
    quoted ifTrue: [SheetFileError signal: 'csv: unterminated quoted field'].
    "dernière ligne sans fin de ligne"
    ((s at: n) value = 10 or: [(s at: n) value = 13]) ifFalse: [
      row add: field contents.
      rows add: row asArray].
    ^rows asArray
  ]
  "texte CSV de rangées de chaînes (nil : champ vide)"
  SheetCsv class >> write: rows separator: sep [
    | w nl |
    nl := String with: (Character value: 10).
    w := WriteStream on: String new.
    rows do: [:r |
      r doWithIndex: [:f :j |
        j > 1 ifTrue: [w nextPut: sep].
        self put: (f ifNil: ['']) on: w separator: sep].
      w nextPutAll: nl].
    ^w contents
  ]
  SheetCsv class >> put: aString on: w separator: sep [
    | q |
    q := aString isEmpty not and: [(aString anySatisfy: [:c | c = sep or: [c = $" or: [c value = 10 or: [c value = 13]]]])
      or: [aString first = $  or: [aString last = $ ]]].
    q ifFalse: [^w nextPutAll: aString].
    w nextPut: $".
    aString do: [:c | c = $" ifTrue: [w nextPut: $"]. w nextPut: c].
    w nextPut: $"
  ]
  "séparateur probable d'un texte : tabulation, point-virgule ou virgule, le plus fréquent sur la
   première ligne"
  SheetCsv class >> guessSeparator: aString [
    | best bestN line |
    line := aString copyFrom: 1 to: ((1 to: aString size) detect: [:i | (aString at: i) value = 10] ifNone: [aString size]).
    best := $,. bestN := 0.
    {Character value: 9. $;. $,} do: [:c | | k |
      k := line inject: 0 into: [:m :x | x = c ifTrue: [m + 1] ifFalse: [m]].
      k > bestN ifTrue: [best := c. bestN := k]].
    ^best
  ]
]

Sheet class extend [
  "valeur d'un champ venu d'ailleurs : nombre, sinon le texte (jamais une formule)"
  valueOfField: aString [
    | t |
    t := aString trimSeparators.
    t isEmpty ifTrue: [^nil].
    (t first = $=) ifTrue: [^aString].
    ^(self parseNumber: t) ifNil: [aString]
  ]
  fromCsv: aString [ ^self fromCsv: aString separator: (SheetCsv guessSeparator: aString) ]
  fromCsv: aString separator: sep [
    | s |
    s := self new.
    (SheetCsv parse: aString separator: sep) doWithIndex: [:r :i | r doWithIndex: [:f :j | | v |
      v := self valueOfField: f.
      v isNil ifFalse: [s rawSetRow: i column: j contents: v formula: nil]]].
    ^s
  ]
  "--- format du tableur"
  dataVersion [ ^1 ]
  fromBytes: aString [
    | d |
    d := [Wire decode: aString] on: Error do: [:e | SheetFileError signal: 'sheet: not a sheet file (' , e messageText , ')'].
    ^self fromData: d
  ]
  "feuille de ses données (asData) ; tout est vérifié ; sans autorité"
  fromData: d [
    | s fail entries |
    fail := [:why | SheetFileError signal: 'sheet: ' , why].
    (d isArray and: [d size = 8 and: [(d at: 1) = #sheet]]) ifFalse: [fail value: 'bad header'].
    (d at: 2) = self dataVersion ifFalse: [fail value: 'unknown version'].
    ((d at: 3) isString and: [(d at: 3) isSymbol not and: [(d at: 3) size <= 200]]) ifFalse: [fail value: 'bad name'].
    s := self new.
    s trusted: false.
    s name: (d at: 3).
    entries := d at: 4.
    (entries isArray and: [entries size <= SheetCsv maxCells]) ifFalse: [fail value: 'bad cells'].
    entries do: [:e | | r c v f |
      (e isArray and: [e size = 4]) ifFalse: [fail value: 'bad cell'].
      r := e at: 1. c := e at: 2. v := e at: 3. f := e at: 4.
      ((r isInteger and: [r between: 1 and: Sheet maxRows]) and: [c isInteger and: [c between: 1 and: Sheet maxColumns]])
        ifFalse: [fail value: 'bad address'].
      (f isNil or: [f isString and: [f isSymbol not and: [f size <= 100000]]]) ifFalse: [fail value: 'bad formula'].
      (self isPlainData: v depth: 0) ifFalse: [fail value: 'bad value'].
      (f notNil and: [v notNil]) ifTrue: [fail value: 'cell with a value and a formula'].
      (s cellAtRow: r column: c) isNil ifFalse: [fail value: 'duplicate cell'].
      (v notNil or: [f notNil]) ifTrue: [s rawSetRow: r column: c contents: v formula: f]].
    ((d at: 5) isArray and: [(d at: 5) size <= Sheet maxColumns]) ifFalse: [fail value: 'bad widths'].
    (d at: 5) do: [:e |
      (e isArray and: [e size = 2 and: [((e at: 1) isInteger and: [(e at: 1) between: 1 and: Sheet maxColumns])
        and: [(e at: 2) isInteger and: [(e at: 2) between: 1 and: 200]]]]) ifFalse: [fail value: 'bad width'].
      s widths at: (e at: 1) put: (e at: 2)].
    ((d at: 6) isArray and: [(d at: 6) size <= SheetCsv maxCells]) ifFalse: [fail value: 'bad formats'].
    (d at: 6) do: [:e | | f |
      (e isArray and: [e size = 6 and: [((e at: 1) isInteger and: [(e at: 1) between: 1 and: Sheet maxRows])
        and: [(e at: 2) isInteger and: [(e at: 2) between: 1 and: Sheet maxColumns]]]]) ifFalse: [fail value: 'bad format'].
      ((e at: 3) isNil or: [(e at: 3) isInteger and: [(e at: 3) between: 0 and: 15]]) ifFalse: [fail value: 'bad decimals'].
      ((e at: 4) isNil or: [#(#left #right) includes: (e at: 4)]) ifFalse: [fail value: 'bad alignment'].
      ((e at: 5) == true or: [(e at: 5) == false]) ifFalse: [fail value: 'bad bold'].
      ((e at: 6) isNil or: [SheetView colorNames includes: (e at: 6)]) ifFalse: [fail value: 'bad fill'].
      f := SheetFormat new decimals: (e at: 3); align: (e at: 4); bold: (e at: 5); fill: (e at: 6); yourself.
      f isEmpty ifFalse: [s formats at: (s keyOfRow: (e at: 1) column: (e at: 2)) put: f]].
    ((d at: 7) isArray and: [(d at: 7) size <= 10000]) ifFalse: [fail value: 'bad names'].
    (d at: 7) do: [:e |
      (e isArray and: [e size = 3 and: [(e at: 1) isString and: [(e at: 1) isSymbol not and: [(e at: 1) notEmpty
        and: [(e at: 1) size <= 100 and: [((e at: 1) allSatisfy: [:ch | ch isLetter or: [ch isDigit or: [ch = $_]]])
        and: [((e at: 1) at: 1) isLowercase]]]]]]]) ifFalse: [fail value: 'bad name entry'].
      (((e at: 2) isInteger and: [(e at: 2) between: 1 and: Sheet maxRows]) and: [(e at: 3) isInteger and: [(e at: 3) between: 1 and: Sheet maxColumns]])
        ifFalse: [fail value: 'bad name address'].
      s names at: (e at: 1) put: {e at: 2. e at: 3}].
    ((d at: 8) isArray and: [(d at: 8) size = 2 and: [(d at: 8) allSatisfy: [:k | k isInteger and: [k between: 0 and: 1000]]]])
      ifFalse: [fail value: 'bad frozen panes'].
    s freezeRows: ((d at: 8) at: 1) columns: ((d at: 8) at: 2).
    s recalcLater.
    ^s
  ]
  "donnée simple, écrite telle quelle par Wire : nil, booléen, entier, flottant, fraction, chaîne,
   symbole, tableau de celles-ci (profondeur et taille bornées)"
  isPlainData: v depth: k [
    (v isNil or: [v == true or: [v == false]]) ifTrue: [^true].
    (v isNumber and: [v isInteger or: [v isFloat or: [v isFraction]]]) ifTrue: [^true].
    v isString ifTrue: [^v size <= 1000000].
    (v isArray and: [k < 8 and: [v size <= 100000]]) ifTrue: [^v allSatisfy: [:x | self isPlainData: x depth: k + 1]].
    ^false
  ]
]

Sheet extend [
  "données du format du tableur (Wire)"
  asData [
    | es fs ns |
    es := OrderedCollection new.
    (cells values asArray sort: [:a :b | a key <= b key]; yourself) do: [:c | | v |
      v := c contents.
      (v notNil and: [(Sheet isPlainData: v depth: 0) not]) ifTrue: [v := self textOf: v].
      es add: {c row. c column. c formula isNil ifTrue: [v] ifFalse: [nil]. c formula}].
    fs := OrderedCollection new.
    formats keysAndValuesDo: [:k :f |
      fs add: {self rowOfKey: k. self columnOfKey: k. f decimals. f align. f bold. f fill}].
    ns := OrderedCollection new.
    names keysAndValuesDo: [:k :a | ns add: {k. a at: 1. a at: 2}].
    ^{#sheet. Sheet dataVersion. name. es asArray.
      (widths keys asArray sort) collect: [:c | {c. widths at: c}].
      (fs asArray sort: [:a :b | (a at: 1) < (b at: 1) or: [(a at: 1) = (b at: 1) and: [(a at: 2) <= (b at: 2)]]]; yourself).
      (ns asArray sort: [:a :b | (a at: 1) <= (b at: 1)]; yourself).
      {frozenRows. frozenColumns}}
  ]
  asBytes [ ^Wire encode: self asData ]
  "texte CSV des valeurs affichées (de A1 au coin des données)"
  asCsv: sep [
    ^SheetCsv write: ((1 to: self rowCount) collect: [:r | (1 to: self columnCount) collect: [:c | self textAtRow: r column: c]]) separator: sep
  ]
  "toutes les formules périmées, calculées à la demande"
  recalcLater [ | a | a := autoCompute. autoCompute := false. self recalc. autoCompute := a ]
]

"requires: Array Character Error Object OrderedCollection Sheet SheetFormat SheetView String Wire WriteStream"
