"Tableur objet (épique #168) : modèle, formules, plages, recalcul.

 Une feuille (Sheet) range ses cellules (SheetCell) par adresse ; une cellule porte un objet
 quelconque, ou une formule : une expression Smalltalk ordinaire, sans syntaxe nouvelle. Les noms
 libres d'une formule sont liés par la vue du compilateur (Compiler compile:for:view:) :
   A1, B12…   la valeur d'une cellule ;
   A, B, AA…  une colonne (SheetRange : une collection de ses valeurs) : A sum, (A from: 1 to: 5) sum,
              ((A to: C) from: 1 to: 5) sum, A at: n, A here (la case de la ligne de la formule) ;
   taux…      un nom donné à une cellule (Sheet>>name:at:) ;
   self       la cellule elle-même (self row, self column, self sheet) ;
 et les autres noms sont les globales (seulement celles de VatView standard pour une feuille qui
 n'est pas de confiance). Les dépendances sont notées pendant le calcul (chaque case lue, et
 l'étendue d'une colonne entière) ; un changement rend périmé ce qui en dépend, et le recalcul
 suit l'ordre des adresses à la demande (une case lue est calculée d'abord). Une erreur, un cycle,
 un nom inconnu ou une formule trop longue donnent une valeur SheetFault, jamais une interruption.
 Une formule qui rend `collection spill` remplit les cases d'en dessous (et à droite pour une
 collection de rangées). Toute modification est une édition annulable (SheetEdit)."

"valeur d'erreur d'une cellule : genre, message, adresse de la cellule où elle est née"
Object subclass: SheetFault [
  | kind message origin |
  "genre -> libellé"
  SheetFault class >> labels [
    ^#(#error '#ERR' #cycle '#CYCLE' #name '#NOM?' #syntax '#SYNTAXE' #spill '#DÉBORD' #ref '#REF'
       #timeout '#TEMPS' #interrupted '#INTERROMPU')
  ]
  SheetFault class >> kind: aSymbol message: aString [ ^self new setKind: aSymbol message: aString ]
  SheetFault class >> error: anException [
    | m |
    m := anException messageText.
    (m isNil or: [m isEmpty]) ifTrue: [m := anException class name asString].
    ^self kind: #error message: m
  ]
  setKind: aSymbol message: aString [ kind := aSymbol. message := aString ]
  kind [ ^kind ]
  message [ ^message ]
  origin [ ^origin ]
  origin: aString [ origin := aString ]
  label [ | l | l := self class labels. 1 to: l size by: 2 do: [:i | (l at: i) == kind ifTrue: [^l at: i + 1]]. ^'#ERR' ]
  isSheetFault [ ^true ]
  "la même erreur vue depuis une autre cellule (propagation)"
  propagated [ ^self ]
  description [ ^self label , ' ' , (message ifNil: ['']) , (origin isNil ifTrue: [''] ifFalse: [' (' , origin , ')']) ]
  displayString [ ^self label ]
  printOn: aStream [ aStream nextPutAll: self description ]
]

Object extend [
  isSheetFault [ ^false ]
  "texte d'une valeur dans une case du tableur (étape 5 : rendus par classe)"
  sheetCellText [ ^self displayString ]
  "alignement dans une case : #left ou #right"
  sheetAlign [ ^#left ]
  "marque une collection pour qu'elle remplisse les cases d'en dessous"
  spill [ ^SheetSpill on: self ]
]

UndefinedObject extend [ sheetCellText [ ^'' ] ]
Number extend [ sheetAlign [ ^#right ] ]

"interruption d'une formule qui dépasse sa limite de temps (pas une Error : le code de la formule
 ne la rattrape pas par on: Error do:)"
Exception subclass: SheetTimeout [
  messageText [ ^'formula time limit exceeded' ]
]

"résultat d'une formule qui déborde : la collection (ou les rangées : collections de collections)"
Object subclass: SheetSpill [
  | collection |
  SheetSpill class >> on: aCollection [ ^self new setCollection: aCollection ]
  setCollection: c [ collection := c ]
  collection [ ^collection ]
  "#(rangée …) : une rangée par élément (un élément collection non texte = une rangée de cases)"
  grid [
    | rows |
    (collection isString or: [(collection isKindOf: Collection) not]) ifTrue: [^Array with: (Array with: collection)].
    rows := OrderedCollection new.
    collection do: [:e |
      rows add: (((e isKindOf: SequenceableCollection) and: [e isString not])
        ifTrue: [e asArray]
        ifFalse: [Array with: e])].
    ^rows asArray
  ]
  first [ | g | g := self grid. ^g isEmpty ifTrue: [nil] ifFalse: [(g at: 1) isEmpty ifTrue: [nil] ifFalse: [(g at: 1) at: 1]] ]
  sheetCellText [ ^self first sheetCellText ]
  sheetAlign [ ^self first sheetAlign ]
  displayString [ ^self first displayString ]
  printOn: aStream [ aStream nextPutAll: 'spill '; print: collection ]
]

"plage d'une feuille : colonnes left..right, rangées top..bottom (bottom nil : jusqu'à la dernière
 rangée occupée de ces colonnes). Une collection de valeurs, rangée par rangée ; ses agrégats
 (sum average max min) ignorent les cases vides et ce qui n'est pas un nombre. Créée par les noms de
 colonne d'une formule (owner : la cellule de la formule)."
SequenceableCollection subclass: SheetRange [
  | sheet left right top bottom owner |
  SheetRange class >> sheet: aSheet left: l right: r top: t bottom: b owner: aCell [
    ^self basicNew setSheet: aSheet left: l right: r top: t bottom: b owner: aCell
  ]
  SheetRange class >> column: i sheet: aSheet owner: aCell [ ^self sheet: aSheet left: i right: i top: 1 bottom: nil owner: aCell ]
  setSheet: aSheet left: l right: r top: t bottom: b owner: aCell [
    sheet := aSheet. left := l min: r. right := l max: r. top := t. bottom := b. owner := aCell
  ]
  sheet [ ^sheet ]
  left [ ^left ]
  right [ ^right ]
  top [ ^top ]
  "dernière rangée : fixée, sinon la dernière occupée (l'étendue lue est une dépendance)"
  bottom [
    | b |
    bottom isNil ifFalse: [^bottom].
    b := 0.
    left to: right do: [:c | b := b max: (sheet extentOfColumn: c)].
    ^b
  ]
  width [ ^right - left + 1 ]
  height [ ^self bottom - top + 1 max: 0 ]
  isColumn [ ^left = right ]
  size [ ^self height * self width ]
  "i-ème case, rangée par rangée"
  at: i [
    | w |
    (i between: 1 and: self size) ifFalse: [^self error: 'index out of range: ' , i printString].
    w := self width.
    ^sheet valueAtRow: top + (i - 1 // w) column: left + (i - 1 \\ w)
  ]
  at: i put: v [ ^self error: 'a range is read-only in a formula' ]
  do: aBlock [
    | b |
    b := self bottom.
    top to: b do: [:r | left to: right do: [:c | aBlock value: (sheet valueAtRow: r column: c)]]
  ]
  copyEmpty: n [ ^Array new: n ]
  collect: aBlock [ | r | r := OrderedCollection new. self do: [:e | r add: (aBlock value: e)]. ^r asArray ]
  select: aBlock [ | r | r := OrderedCollection new. self do: [:e | (aBlock value: e) ifTrue: [r add: e]]. ^r asArray ]
  "--- formes"
  "rangée n de la plage (colonne seule : la valeur ; plusieurs colonnes : Array des valeurs)"
  row: n [
    self isColumn ifTrue: [^sheet valueAtRow: n column: left].
    ^(left to: right) asArray collect: [:c | sheet valueAtRow: n column: c]
  ]
  "case de la ligne de la formule"
  here [ owner isNil ifTrue: [^self error: 'here needs a formula cell']. ^self row: owner row ]
  "plage des rangées a..b de ces colonnes"
  from: a to: b [ ^SheetRange sheet: sheet left: left right: right top: a bottom: b owner: owner ]
  "colonnes de celle-ci jusqu'à une autre (A to: C)"
  to: aRange [
    (aRange isKindOf: SheetRange) ifFalse: [^self error: 'to: : une colonne attendue (A to: C)'].
    ^SheetRange sheet: sheet left: (left min: aRange left) right: (right max: aRange right) top: top bottom: bottom owner: owner
  ]
  rows [ ^(top to: self bottom) asArray collect: [:r | (left to: right) asArray collect: [:c | sheet valueAtRow: r column: c]] ]
  columns [ ^(left to: right) asArray collect: [:c | (top to: self bottom) asArray collect: [:r | sheet valueAtRow: r column: c]] ]
  "valeurs non vides"
  values [ ^self select: [:v | v notNil] ]
  numbers [ ^self select: [:v | v isNumber] ]
  "--- agrégats"
  sum [ ^self numbers inject: 0 into: [:a :b | a + b] ]
  average [ | n | n := self numbers. ^n isEmpty ifTrue: [0] ifFalse: [(n inject: 0 into: [:a :b | a + b]) / n size] ]
  max [ | n | n := self numbers. ^n isEmpty ifTrue: [nil] ifFalse: [n inject: n first into: [:a :b | a max: b]] ]
  min [ | n | n := self numbers. ^n isEmpty ifTrue: [nil] ifFalse: [n inject: n first into: [:a :b | a min: b]] ]
  "nombre de cases non vides"
  count [ ^self values size ]
  name [
    | a b |
    a := Sheet columnName: left. b := Sheet columnName: right.
    (top = 1 and: [bottom isNil]) ifTrue: [^left = right ifTrue: [a] ifFalse: [a , ':' , b]].
    ^a , top printString , ':' , b , (bottom isNil ifTrue: [''] ifFalse: [bottom printString])
  ]
  printOn: aStream [ aStream nextPutAll: 'SheetRange '; nextPutAll: self name ]
  sheetCellText [ ^self name ]
]

"classe des formules : sans variable d'instance, pour que le code d'une formule (compilé dans cette
 classe, exécuté avec la cellule pour receveur) n'atteigne aucun champ de la cellule"
Object subclass: SheetCellBase [
]

"une case : objet (contents) ou formule (formula : texte source) ; valeur calculée à la demande"
SheetCellBase subclass: SheetCell [
  | sheet row column key contents formula block slots state value fault reads extents spillKeys volatile queued |
  SheetCell class >> sheet: aSheet row: r column: c [ ^self new setSheet: aSheet row: r column: c ]
  setSheet: aSheet row: r column: c [ sheet := aSheet. row := r. column := c. key := aSheet keyOfRow: r column: c. state := #clean ]
  sheet [ ^sheet ]
  row [ ^row ]
  column [ ^column ]
  setRow: r column: c [ row := r. column := c. key := sheet keyOfRow: r column: c ]
  key [ ^key ]
  address [ ^Sheet nameOfRow: row column: column ]
  contents [ ^contents ]
  formula [ ^formula ]
  hasFormula [ ^formula notNil ]
  isEmpty [ ^contents isNil and: [formula isNil] ]
  isStale [ ^state == #stale ]
  isQueued [ ^queued == true ]
  queued: aBoolean [ queued := aBoolean ]
  isComputing [ ^state == #computing ]
  isVolatile [ ^volatile == true ]
  "la formule se déclare volatile (recalculée à chaque Sheet>>recalc) ; rend la cellule"
  volatile [ volatile := true ]
  "texte à éditer : la formule précédée de =, sinon la valeur (texte, nombre)"
  editText [
    formula isNil ifFalse: [^'=' , formula].
    contents isNil ifTrue: [^''].
    contents isString ifTrue: [^contents asString].
    ^contents printString
  ]
  setContents: anObject formula: aString [
    contents := aString isNil ifTrue: [anObject] ifFalse: [nil].
    formula := aString.
    block := nil. slots := nil. fault := nil. value := nil. volatile := nil.
    state := formula isNil ifTrue: [#clean] ifFalse: [#stale]
  ]
  becomeStale [ formula isNil ifFalse: [state := #stale] ]
  "valeur : l'objet, ou celle de la formule (calculée si périmée ; pendant son propre calcul : cycle)"
  value [
    formula isNil ifTrue: [^contents].
    state == #computing ifTrue: [^SheetFault kind: #cycle message: 'circular reference' ] .
    state == #stale ifTrue: [self compute].
    ^value
  ]
  "valeur vue dans la grille : le premier élément d'un débordement"
  gridValue [ | v | v := self value. ^v class == SheetSpill ifTrue: [v first] ifFalse: [v] ]
  "--- calcul"
  compute [
    | prev v |
    state := #computing.
    sheet clearSpillOf: self.
    prev := sheet evaluating.
    sheet evaluating: self.
    v := [self evaluate] ensure: [sheet evaluating: prev].
    v isSheetFault ifTrue: [v origin isNil ifTrue: [v origin: self address]].
    value := v.
    state := #clean.
    sheet noteComputed: self.
    v class == SheetSpill ifTrue: [sheet placeSpillOf: self]
  ]
  evaluate [
    | args |
    block isNil ifTrue: [
      fault isNil ifTrue: [self compileFormula].
      fault isNil ifFalse: [^fault]].
    args := Array new: slots size.
    slots doWithIndex: [:sl :i | | v |
      (sl at: 1) == #cell
        ifTrue: [
          v := sheet valueAtRow: (sl at: 2) column: (sl at: 3).
          v isSheetFault ifTrue: [^v propagated]]
        ifFalse: [v := SheetRange column: (sl at: 2) sheet: sheet owner: self].
      args at: i put: v].
    ^sheet timed: [
      [block valueWithArguments: args]
        on: Error do: [:e | e return: (SheetFault error: e)]]
  ]
  "bloc de la formule : les cases et colonnes nommées sont ses arguments (slots), les globales sont
   liées par la vue ; le code compilé est partagé par les formules de même forme (recopiées)"
  compileFormula [
    | t |
    t := [sheet templateFor: self] on: Error do: [:e |
      fault := SheetFault kind: ((e isKindOf: LinkError) ifTrue: [#name] ifFalse: [#syntax]) message: (Sheet cleanMessage: e messageText).
      ^self].
    t isNil ifTrue: [fault := SheetFault kind: #ref message: 'reference to a deleted cell'. ^self].
    slots := t at: 2.
    block := (t at: 1) valueWithReceiver: self
  ]
  "lectures notées (gardées d'un calcul à l'autre : une lecture qui n'a plus lieu ne fait que
   périmer la cellule une fois de trop ; oubliées quand la formule change)"
  noteRead: aKey [ reads isNil ifTrue: [reads := Set new]. ^reads add: aKey ]
  readsKey: aKey [ ^reads notNil and: [reads includes: aKey] ]
  noteExtent: aColumn [ extents isNil ifTrue: [extents := Set new]. extents add: aColumn ]
  readsExtent: aColumn [ ^extents notNil and: [extents includes: aColumn] ]
  reads [ ^reads ifNil: [#()] ]
  extents [ ^extents ifNil: [#()] ]
  forgetReads [ reads := nil. extents := nil ]
  spillKeys [ ^spillKeys ifNil: [#()] ]
  spillKeys: aCollection [ spillKeys := aCollection ]
  "le bloc de la formule, recompilé au prochain calcul (formule réécrite, confiance changée)"
  forgetCode [ block := nil. fault := nil. slots := nil ]
  printOn: aStream [ aStream nextPutAll: 'SheetCell '; nextPutAll: self address; nextPutAll: ' '; nextPutAll: self editText ]
]

"une feuille : cellules creuses par clé (ligne - 1) * Stride + colonne (Stride premier : des clés
 multiples d'une puissance de deux tomberaient dans les mêmes alvéoles des Dictionary)"
Object subclass: Sheet [
  | name cells names spills dependents extentDependents stale evaluating listeners widths formats trusted history redoList timeLimitMs formulaStart watchdog autoCompute frozenRows frozenColumns codeCache macros columnTypes |
  MaxColumns := 16384.
  MaxRows := 1048576.
  MaxHistory := 500.
  Stride := 16411.
  DefaultWidth := 10.
  Sheet class >> new [ ^self basicNew initSheet ]
  Sheet class >> named: aString [ ^self new name: aString; yourself ]
  "feuille faite de rangées (Arrays) : un texte qui commence par = est une formule, le reste une valeur"
  Sheet class >> rows: aCollection [ ^self rows: aCollection trusted: true ]
  Sheet class >> rows: aCollection trusted: aBoolean [ ^self new trusted: aBoolean; loadRows: aCollection ]
  "remplit une feuille vide"
  loadRows: aCollection [
    | s |
    s := self.
    aCollection doWithIndex: [:r :i | r asArray doWithIndex: [:v :j | | f |
      f := Sheet formulaOf: v.
      (f notNil or: [v notNil]) ifTrue: [
        s rawSetRow: i column: j contents: (f isNil ifTrue: [v] ifFalse: [nil]) formula: f]]].
    s recalc.
    ^s
  ]
  "texte de formule d'une valeur (=… ), sinon nil"
  Sheet class >> formulaOf: anObject [
    | t |
    (anObject isString and: [anObject isSymbol not]) ifFalse: [^nil].
    t := anObject trimSeparators.
    (t notEmpty and: [t first = $=]) ifFalse: [^nil].
    ^(t copyFrom: 2 to: t size) trimSeparators
  ]
  "une rangée par élément de aCollection : la colonne A tient l'élément lui-même, chaque colonne
   suivante est une formule sur lui ; une spécification est un sélecteur unaire (#name : A2 name)
   ou une Association titre -> texte de formule où _ désigne l'élément (#taille -> '_ size * 2') ;
   la rangée 1 donne les titres"
  Sheet class >> on: aCollection columns: specs [
    | s titles |
    s := self new.
    titles := OrderedCollection with: 'objet'.
    specs do: [:sp | titles add: (sp isSymbol ifTrue: [sp asString] ifFalse: [sp key asString])].
    s batch: [
      titles doWithIndex: [:t :j | s at: {1. j} put: t. s setFormat: (SheetFormat new bold: true; yourself) row: 1 column: j].
      aCollection asArray doWithIndex: [:x :i | | r ref |
        r := i + 1.
        ref := 'A' , r printString.
        s at: {r. 1} put: x.
        specs doWithIndex: [:sp :j |
          s at: {r. j + 1} formula: (sp isSymbol
            ifTrue: [ref , ' ' , sp]
            ifFalse: [self substitute: ref in: sp value])]]].
    s freezeRows: 1 columns: 0.
    ^s
  ]
  "remplace chaque _ isolé (pas dans un nom comme a_b) par aString"
  Sheet class >> substitute: aString in: aFormula [
    | w n |
    w := WriteStream on: String new.
    n := aFormula size.
    1 to: n do: [:i | | ch |
      ch := aFormula at: i.
      (ch = $_ and: [(i = 1 or: [((aFormula at: i - 1) isLetter or: [(aFormula at: i - 1) isDigit]) not])
          and: [i = n or: [((aFormula at: i + 1) isLetter or: [(aFormula at: i + 1) isDigit]) not and: [(aFormula at: i + 1) ~= $_]]]])
        ifTrue: [w nextPutAll: aString]
        ifFalse: [w nextPut: ch]].
    ^w contents
  ]
  "rangées des cases (de A1 au coin des données) : formules en texte =…, valeurs telles quelles"
  asRows [
    ^(1 to: self rowCount) collect: [:r | (1 to: self columnCount) collect: [:c | | cell |
      cell := cells at: (self keyOfRow: r column: c) ifAbsent: [nil].
      cell isNil ifTrue: [nil] ifFalse: [cell formula isNil ifTrue: [cell contents] ifFalse: ['=' , cell formula]]]]
  ]
  "rangées des valeurs calculées"
  asValues [ ^(1 to: self rowCount) collect: [:r | (1 to: self columnCount) collect: [:c | self valueAtRow: r column: c]] ]
  Sheet class >> maxColumns [ ^MaxColumns ]
  Sheet class >> maxRows [ ^MaxRows ]
  Sheet class >> defaultWidth [ ^DefaultWidth ]
  initSheet [
    name := 'Feuille'.
    cells := Dictionary new. names := Dictionary new. spills := Dictionary new.
    dependents := Dictionary new. extentDependents := Dictionary new. stale := OrderedCollection new.
    listeners := OrderedCollection new. widths := Dictionary new. formats := Dictionary new.
    history := OrderedCollection new. redoList := OrderedCollection new.
    trusted := true. autoCompute := true. frozenRows := 0. frozenColumns := 0
  ]
  name [ ^name ]
  name: aString [ name := aString ]
  printOn: aStream [ aStream nextPutAll: 'Sheet '; nextPutAll: name ]

  "--- adresses"
  "nom d'une colonne : 1 → A, 27 → AA"
  Sheet class >> columnName: n [
    | s k |
    s := ''. k := n.
    [k > 0] whileTrue: [s := (String new: 1 withAll: (Character value: 65 + (k - 1 \\ 26))) , s. k := k - 1 // 26].
    ^s
  ]
  "rang d'un nom de colonne en majuscules (1 à 3 lettres, jusqu'à MaxColumns), sinon nil"
  Sheet class >> columnIndexOf: aString [
    | n |
    (aString isEmpty or: [aString size > 3]) ifTrue: [^nil].
    n := 0.
    aString do: [:c | (c value between: 65 and: 90) ifFalse: [^nil]. n := n * 26 + (c value - 64)].
    ^n <= MaxColumns ifTrue: [n] ifFalse: [nil]
  ]
  "#(ligne colonne) d'un nom de case en majuscules (B3), sinon nil"
  Sheet class >> parseName: aString [
    | i col row |
    i := 0.
    [i < aString size and: [(aString at: i + 1) value between: 65 and: 90]] whileTrue: [i := i + 1].
    (i = 0 or: [i = aString size]) ifTrue: [^nil].
    col := self columnIndexOf: (aString copyFrom: 1 to: i).
    col isNil ifTrue: [^nil].
    ((aString at: i + 1) value between: 49 and: 57) ifFalse: [^nil].
    row := 0.
    i + 1 to: aString size do: [:k | | c |
      c := (aString at: k) value.
      (c between: 48 and: 57) ifFalse: [^nil].
      row := row * 10 + (c - 48).
      row > MaxRows ifTrue: [^nil]].
    ^Array with: row with: col
  ]
  "adresse donnée par un nom (casse indifférente) ou #(ligne colonne)"
  Sheet class >> addressOf: anAddress [
    | a |
    anAddress isString ifTrue: [
      a := self parseName: anAddress asString asUppercase.
      a isNil ifTrue: [^self error: 'invalid cell address: ' , anAddress asString].
      ^a].
    ((anAddress isKindOf: Array) and: [anAddress size = 2 and: [((anAddress at: 1) between: 1 and: MaxRows) and: [(anAddress at: 2) between: 1 and: MaxColumns]]])
      ifTrue: [^anAddress].
    ^self error: 'invalid cell address: ' , anAddress printString
  ]
  "nombre écrit avec d décimales (arrondi au plus proche)"
  Sheet class >> format: aNumber decimals: d [
    | scale n neg ip fp s |
    scale := 10 raisedTo: (d max: 0).
    n := (aNumber * scale) rounded.
    neg := n < 0.
    n := n abs.
    ip := n // scale. fp := n \\ scale.
    s := ip printString.
    d > 0 ifTrue: [| f | f := fp printString. s := s , '.' , (String new: d - f size withAll: $0) , f].
    ^neg ifTrue: ['-' , s] ifFalse: [s]
  ]
  Sheet class >> nameOfRow: r column: c [ ^(self columnName: c) , r printString ]
  keyOfRow: r column: c [ ^r - 1 * Stride + c ]
  rowOfKey: k [ ^k - 1 // Stride + 1 ]
  columnOfKey: k [ ^k - 1 \\ Stride + 1 ]

  "--- formules : compilation et liaisons (un seul endroit nomme le compilateur et les globales)"
  Sheet class >> compileFormula: aString view: anArray [ ^Compiler compile: aString for: SheetCellBase new view: anArray ]
  "liaison d'une globale pour une formule : celle du système (confiance), ou de la vue standard des
   vats légers (sans autorité)"
  globalBinding: aSymbol [
    | a |
    trusted ifTrue: [
      a := StCompiler primGlobalAt: aSymbol create: false.
      ^(a isNil or: [a class ~~ Association]) ifTrue: [nil] ifFalse: [a]].
    ^(VatView standardNames includes: aSymbol)
      ifTrue: [StCompiler primGlobalAt: aSymbol create: false]
      ifFalse: [nil]
  ]
  "identifiants d'un texte qui peuvent être des variables : #(nom début fin) (positions de 1),
   sans chaînes, commentaires, caractères, symboles, tableaux littéraux, mots-clés des messages ni
   arguments de blocs (lecteur simple : un nom de case pris pour un sélecteur unaire serait une
   variable)"
  Sheet class >> scanIdentifiers: aString [
    | r declared i n c |
    r := OrderedCollection new. declared := Set new.
    i := 1. n := aString size.
    [i <= n] whileTrue: [
      c := aString at: i.
      c = $' ifTrue: [i := self skipString: aString from: i] ifFalse: [
      c = $" ifTrue: [i := i + 1. [i < n and: [(aString at: i) ~= $"]] whileTrue: [i := i + 1]] ifFalse: [
      c = $$ ifTrue: [i := i + 1] ifFalse: [
      c = $# ifTrue: [i := self skipLiteral: aString from: i] ifFalse: [
      c isDigit ifTrue: [
        [i < n and: [(aString at: i + 1) isLetter or: [(aString at: i + 1) isDigit
          or: [(aString at: i + 1) = $. and: [i + 1 < n and: [(aString at: i + 2) isDigit]]]]]] whileTrue: [i := i + 1]] ifFalse: [
      (c isLetter or: [c = $_]) ifTrue: [| j word |
        j := i.
        [j < n and: [(aString at: j + 1) isLetter or: [(aString at: j + 1) isDigit or: [(aString at: j + 1) = $_]]]] whileTrue: [j := j + 1].
        word := aString copyFrom: i to: j.
        ((i > 1 and: [(aString at: i - 1) = $:]) and: [i > 2 and: [(aString at: i - 2) ~= $:]])
          ifTrue: [declared add: word]
          ifFalse: [
            (j < n and: [(aString at: j + 1) = $: and: [j + 1 >= n or: [(aString at: j + 2) ~= $=]]])
              ifFalse: [r add: (Array with: word with: i with: j)]].
        i := j]]]]]].
      i := i + 1].
    ^(r reject: [:e | declared includes: (e at: 1)]) asArray
  ]
  "position du ' qui ferme la chaîne commencée en i"
  Sheet class >> skipString: aString from: i [
    | j |
    j := i + 1.
    [j <= aString size] whileTrue: [
      (aString at: j) = $' ifTrue: [(j < aString size and: [(aString at: j + 1) = $']) ifTrue: [j := j + 1] ifFalse: [^j]].
      j := j + 1].
    ^aString size
  ]
  "fin d'un littéral commencé par # en i : symbole, #'…', #(…) ou #[…]"
  Sheet class >> skipLiteral: aString from: i [
    | j c depth |
    j := i + 1.
    j > aString size ifTrue: [^i].
    c := aString at: j.
    c = $' ifTrue: [^self skipString: aString from: j].
    (c = $( or: [c = $[]) ifTrue: [
      depth := 0.
      [j <= aString size] whileTrue: [
        c := aString at: j.
        c = $' ifTrue: [j := self skipString: aString from: j] ifFalse: [
        c = $$ ifTrue: [j := j + 1] ifFalse: [
        (c = $( or: [c = $[]) ifTrue: [depth := depth + 1] ifFalse: [
        (c = $) or: [c = $]]) ifTrue: [depth := depth - 1. depth = 0 ifTrue: [^j]]]]].
        j := j + 1].
      ^aString size].
    [j < aString size and: [| d | d := aString at: j + 1. d isLetter or: [d isDigit or: [d = $: or: [d = $_]]]]] whileTrue: [j := j + 1].
    (c isLetter or: [c = $_]) ifFalse: [[j < aString size and: [('+-*/\\<>=~@%|&?,' includes: (aString at: j + 1))]] whileTrue: [j := j + 1]].
    ^j
  ]
  "ce que désigne un nom d'une formule : #(#cell ligne colonne), #(#column colonne), #(#global
   association), ou nil (pas un nom de la feuille ni une globale)"
  meaningOf: aString [
    | a i g |
    a := Sheet parseName: aString.
    a isNil ifTrue: [a := names at: aString ifAbsent: [nil]].
    a isNil ifFalse: [^Array with: #cell with: (a at: 1) with: (a at: 2)].
    i := Sheet columnIndexOf: aString.
    i isNil ifFalse: [^Array with: #column with: i].
    (aString at: 1) isUppercase ifFalse: [^nil].
    g := self globalBinding: aString asSymbol.
    ^g isNil ifTrue: [nil] ifFalse: [Array with: #global with: g]
  ]
  "#(méthode slots) d'une formule : la méthode rend le bloc [:sheetSlot1 … | formule], slots =
   #(#cell ligne colonne) ou #(#column colonne) pour chaque argument ; méthodes gardées par texte
   du modèle (les formules recopiées ne se compilent qu'une fois)"
  templateFor: aCell [
    | src ids slots keys view out last text m |
    src := aCell formula.
    ids := Sheet scanIdentifiers: src.
    (ids anySatisfy: [:id | (id at: 1) = 'refError']) ifTrue: [^nil].
    slots := OrderedCollection new. keys := OrderedCollection new. view := OrderedCollection new.
    out := WriteStream on: String new.
    last := 0.
    ids do: [:id | | mean k |
      mean := self meaningOf: (id at: 1).
      (mean notNil and: [(mean at: 1) ~~ #global]) ifTrue: [
        k := keys indexOf: mean.
        k = 0 ifTrue: [keys add: mean. slots add: mean. k := keys size].
        out nextPutAll: (src copyFrom: last + 1 to: (id at: 2) - 1); nextPutAll: 'sheetSlot'; print: k.
        last := id at: 3].
      (mean notNil and: [(mean at: 1) == #global and: [(view includes: (mean at: 2)) not]]) ifTrue: [view add: (mean at: 2)]].
    out nextPutAll: (src copyFrom: last + 1 to: src size).
    text := WriteStream on: String new.
    text nextPut: $[.
    1 to: slots size do: [:k | text nextPutAll: ':sheetSlot'; print: k; space].
    slots isEmpty ifFalse: [text nextPutAll: '| '].
    text nextPutAll: out contents; nextPutAll: (String new: 1 withAll: (Character value: 10)); nextPut: $].
    text := text contents.
    codeCache isNil ifTrue: [codeCache := Dictionary new].
    codeCache size > 2000 ifTrue: [codeCache := Dictionary new].
    m := codeCache at: text ifAbsent: [nil].
    m isNil ifTrue: [
      m := Sheet compileFormula: text view: view asArray.
      codeCache at: text put: m].
    ^Array with: m with: slots asArray
  ]
  Sheet class >> cleanMessage: aString [
    | s |
    s := aString.
    (s startsWith: 'line ') ifTrue: [s := s copyFrom: (s indexOf: $:) + 2 to: s size].
    (s startsWith: 'link error: ') ifTrue: [s := s copyFrom: 13 to: s size].
    ^s
  ]
  "confiance : faux, les formules ne voient que les globales sans autorité (fichier non fiable)"
  isTrusted [ ^trusted ]
  "vrai : les formules voient les globales du système ; faux : seulement les noms sans autorité"
  trusted [ ^trusted ]
  trusted: aBoolean [
    trusted = aBoolean ifTrue: [^self].
    trusted := aBoolean.
    codeCache := nil.
    cells do: [:c | c forgetCode].
    self recalc
  ]
  "noms de cellules : #(ligne colonne) par nom (minuscules : pas de conflit avec les colonnes)"
  names [ ^names ]
  name: aString at: anAddress [
    (aString isEmpty or: [(aString at: 1) isLowercase not]) ifTrue: [^self error: 'a cell name starts with a lowercase letter'].
    names at: aString put: (Sheet addressOf: anAddress).
    cells do: [:c | c hasFormula ifTrue: [c forgetCode]].
    self recalc
  ]
  removeName: aString [ names removeKey: aString ifAbsent: [nil]. cells do: [:c | c hasFormula ifTrue: [c forgetCode]]. self recalc ]

  "--- lecture (notée comme dépendance pendant le calcul d'une formule)"
  evaluating [ ^evaluating ]
  evaluating: aCell [ evaluating := aCell ]
  cellAtRow: r column: c [ ^cells at: (self keyOfRow: r column: c) ifAbsent: [nil] ]
  cellAt: anAddress [ | a | a := Sheet addressOf: anAddress. ^self cellAtRow: (a at: 1) column: (a at: 2) ]
  cells [ ^cells ]
  valueAtRow: r column: c [
    | k cell |
    k := self keyOfRow: r column: c.
    evaluating isNil ifFalse: [self note: evaluating reads: k].
    cell := cells at: k ifAbsent: [nil].
    cell isNil ifTrue: [^self spillValueAt: k].
    ^cell gridValue
  ]
  "valeur d'une case (formule calculée au besoin)"
  at: anAddress [ | a | a := Sheet addressOf: anAddress. ^self valueAtRow: (a at: 1) column: (a at: 2) ]
  "dernière rangée occupée d'une colonne (cases et débordements)"
  extentOfColumn: c [
    | m |
    evaluating isNil ifFalse: [self note: evaluating extent: c].
    m := 0.
    cells keysDo: [:k | (self columnOfKey: k) = c ifTrue: [m := m max: (self rowOfKey: k)]].
    spills keysDo: [:k | (self columnOfKey: k) = c ifTrue: [m := m max: (self rowOfKey: k)]].
    ^m
  ]
  rowCount [ | m | m := 0. cells keysDo: [:k | m := m max: (self rowOfKey: k)]. spills keysDo: [:k | m := m max: (self rowOfKey: k)]. ^m ]
  columnCount [ | m | m := 0. cells keysDo: [:k | m := m max: (self columnOfKey: k)]. spills keysDo: [:k | m := m max: (self columnOfKey: k)]. ^m ]
  note: aCell reads: k [
    (aCell readsKey: k) ifTrue: [^self].
    aCell noteRead: k.
    (dependents at: k ifAbsent: [dependents at: k put: IdentitySet new]) add: aCell
  ]
  note: aCell extent: c [
    (aCell readsExtent: c) ifTrue: [^self].
    aCell noteExtent: c.
    (extentDependents at: c ifAbsent: [extentDependents at: c put: IdentitySet new]) add: aCell
  ]
  forgetReadsOf: aCell [
    aCell reads do: [:k | (dependents at: k ifAbsent: [nil]) ifNotNil: [:s | s remove: aCell ifAbsent: [nil]. s isEmpty ifTrue: [dependents removeKey: k]]].
    aCell extents do: [:c | (extentDependents at: c ifAbsent: [nil]) ifNotNil: [:s | s remove: aCell ifAbsent: [nil]. s isEmpty ifTrue: [extentDependents removeKey: c]]].
    aCell forgetReads
  ]
  "cellules qui dépendent d'une case (lue, ou étendue de sa colonne)"
  dependentsOfKey: k [
    | r |
    r := OrderedCollection new.
    (dependents at: k ifAbsent: [#()]) do: [:c | r add: c].
    (extentDependents at: (self columnOfKey: k) ifAbsent: [#()]) do: [:c | r add: c].
    ^r
  ]

  "--- débordements"
  spillValueAt: k [ | e | e := spills at: k ifAbsent: [nil]. ^e isNil ifTrue: [nil] ifFalse: [e at: 2] ]
  spillAnchorAt: k [ | e | e := spills at: k ifAbsent: [nil]. ^e isNil ifTrue: [nil] ifFalse: [e at: 1] ]
  clearSpillOf: aCell [
    aCell spillKeys do: [:k | spills removeKey: k ifAbsent: [nil]].
    aCell spillKeys: nil
  ]
  "place le débordement d'une cellule calculée ; une case occupée sur sa route : #DÉBORD"
  placeSpillOf: aCell [
    | g keys |
    g := aCell value grid.
    keys := OrderedCollection new.
    g doWithIndex: [:rowVals :i |
      rowVals doWithIndex: [:v :j | | r c k |
        r := aCell row + i - 1. c := aCell column + j - 1.
        (i = 1 and: [j = 1]) ifFalse: [
          (r > MaxRows or: [c > MaxColumns]) ifTrue: [^self spillBlocked: aCell].
          k := self keyOfRow: r column: c.
          "la formule dépend des cases de son débordement : une case qui le bloquait, une fois vidée, la relance"
          self note: aCell reads: k.
          ((cells includesKey: k) or: [spills includesKey: k]) ifTrue: [^self spillBlocked: aCell].
          keys add: k -> v]]].
    keys do: [:a | spills at: a key put: (Array with: aCell with: a value)].
    aCell spillKeys: (keys collect: [:a | a key]) asArray.
    "ce qui lisait ces cases (vides jusque-là) est périmé"
    keys do: [:a | self markStaleKeys: (Array with: a key) except: aCell]
  ]
  spillBlocked: aCell [ aCell setSpillFault: (SheetFault kind: #spill message: 'the spill range is not empty') ]

  "--- périmé et recalcul"
  stale [ ^stale ]
  isComputing [ ^stale anySatisfy: [:c | c isStale] ]
  autoCompute [ ^autoCompute ]
  "faux : les cellules périmées attendent computeStale (outil : calcul hors de son processus)"
  autoCompute: aBoolean [ autoCompute := aBoolean ]
  markStale: aCell [ self markStaleCells: (Array with: aCell) ]
  "périme ces cellules et, de proche en proche, ce qui en dépend"
  markStaleCells: aCollection [
    | todo |
    todo := OrderedCollection new.
    aCollection do: [:c | todo add: c].
    [todo isEmpty] whileFalse: [| c |
      c := todo removeFirst.
      (c hasFormula and: [c isComputing not and: [c isQueued not]]) ifTrue: [
        c becomeStale.
        c queued: true.
        stale add: c.
        (self dependentsOfKey: c key) do: [:d | todo add: d].
        c spillKeys do: [:k | (self dependentsOfKey: k) do: [:d | todo add: d]]]]
  ]
  markStaleKeys: keys except: aCell [
    | ds |
    ds := OrderedCollection new.
    keys do: [:k | (self dependentsOfKey: k) do: [:d | d == aCell ifFalse: [ds add: d]]].
    self markStaleCells: ds
  ]
  noteComputed: aCell [ ]
  "calcule les cellules périmées, dans l'ordre des adresses (une case lue est calculée d'abord)"
  computeStale [
    [stale isEmpty] whileFalse: [| c |
      c := stale removeFirst.
      c queued: false.
      c isStale ifTrue: [c value]].
    self changed
  ]
  "calcule des cellules périmées pendant au plus ms millisecondes ; vrai s'il n'en reste plus
   (l'outil enchaîne les tranches entre deux événements)"
  computeStaleFor: ms [
    | t0 |
    t0 := Delay clock.
    [stale isEmpty] whileFalse: [| c |
      (Delay clock - t0) > (ms * 1000) ifTrue: [self changed. ^false].
      c := stale removeFirst.
      c queued: false.
      c isStale ifTrue: [c value]].
    self changed.
    ^true
  ]
  "tout recalculer (cellules volatiles comprises)"
  recalc [
    | todo |
    todo := OrderedCollection new.
    cells do: [:c | c hasFormula ifTrue: [self forgetReadsOf: c. c becomeStale. todo add: c]].
    "dans l'ordre des adresses : une case lue est en général calculée avant (pile peu profonde)"
    (todo asArray sort: [:a :b | a key <= b key]; yourself) do: [:c | c isQueued ifFalse: [c queued: true. stale add: c]].
    autoCompute ifTrue: [self computeStale] ifFalse: [self changed]
  ]
  "limite de temps d'une formule (ms ; nil : aucune)"
  timeLimitMs [ ^timeLimitMs ]
  timeLimitMs: n [ timeLimitMs := n ]
  "exécute le bloc d'une formule ; au-delà de la limite, SheetTimeout la coupe (valeur #TEMPS),
   Ctrl-C (UserInterrupt) aussi (#INTERROMPU)"
  timed: aBlock [
    | prev r |
    timeLimitMs isNil ifTrue: [
      ^[aBlock value] on: UserInterrupt do: [:e | e return: (SheetFault kind: #interrupted message: 'interrupted')]].
    prev := formulaStart.
    "le chien de garde part et s'arrête sous le gestionnaire : un signal ne peut pas arriver hors de
     lui (sous un GC lent, il arrivait pendant startWatchdog)"
    r := [formulaStart := Delay clock.
      self startWatchdog.
      [aBlock value] ensure: [formulaStart := prev]] on: SheetTimeout, UserInterrupt do: [:e |
      e return: ((e isKindOf: SheetTimeout)
        ifTrue: [SheetFault kind: #timeout message: 'longer than ' , timeLimitMs printString , ' ms']
        ifFalse: [SheetFault kind: #interrupted message: 'interrupted'])].
    formulaStart := prev.
    prev isNil ifTrue: [self stopWatchdog].
    ^r
  ]
  "processus qui surveille la formule en cours (un seul pour un calcul)"
  startWatchdog [
    | p |
    watchdog isNil ifFalse: [^self].
    p := Processor activeProcess.
    watchdog := [[true] whileTrue: [
      (Delay forMilliseconds: (timeLimitMs // 4 max: 1)) wait.
      (formulaStart notNil and: [Delay clock - formulaStart > (timeLimitMs * 1000)])
        ifTrue: [formulaStart := Delay clock. p signal: SheetTimeout new]]] newProcess.
    watchdog priority: (p priority + 1 min: Processor highestPriority).
    watchdog resume
  ]
  stopWatchdog [ watchdog isNil ifFalse: [watchdog terminate. watchdog := nil] ]

  "--- écritures (annulables)"
  "un objet tel quel (pas de formule)"
  at: anAddress put: anObject [ | a | a := Sheet addressOf: anAddress. self apply: (SheetCellEdit row: (a at: 1) column: (a at: 2) contents: anObject formula: nil). ^anObject ]
  "une formule (texte sans le = initial)"
  at: anAddress formula: aString [ | a | a := Sheet addressOf: anAddress. ^self apply: (SheetCellEdit row: (a at: 1) column: (a at: 2) contents: nil formula: aString) ]
  "ce que l'utilisateur tape : =formule, nombre, sinon texte ; vide efface"
  "colonnes typées (types valeurs 7) : une valeur saisie dans la colonne doit être de son type
   (types raffinés compris) ; une formule n'est pas vérifiée (sa valeur se calcule plus tard)"
  column: aColumn type: aTypeOrString [
    | c d |
    c := aColumn isInteger ifTrue: [aColumn] ifFalse: [((Sheet addressOf: aColumn asString , '1') at: 2)].
    d := columnTypes ifNil: [Dictionary new].
    columnTypes := d.
    aTypeOrString isNil
      ifTrue: [d removeKey: c ifAbsent: [nil]]
      ifFalse: [d at: c put: (aTypeOrString isString ifTrue: [aTypeOrString asType] ifFalse: [aTypeOrString])]
  ]
  typeOfColumn: c [ ^columnTypes isNil ifTrue: [nil] ifFalse: [columnTypes at: c ifAbsent: [nil]] ]
  "nil, ou le message qui refuse la valeur v dans la colonne c"
  errorOf: v column: c [
    | t |
    t := self typeOfColumn: c.
    (t isNil or: [v isNil or: [t includes: v]]) ifTrue: [^nil].
    ^'colonne ' , (Sheet columnName: c) , ' : ' , ((TypedFormField name: (Sheet columnName: c) type: t) outOfType: v)
  ]
  enter: aString at: anAddress [
    | a p |
    a := Sheet addressOf: anAddress.
    p := Sheet parseInput: aString.
    (p at: 1) isNil ifTrue: [(self errorOf: (p at: 2) column: (a at: 2)) ifNotNil: [:msg | ^self error: msg]].
    ^self apply: (SheetCellEdit row: (a at: 1) column: (a at: 2) contents: (p at: 2) formula: (p at: 1))
  ]
  clear: anAddress [ | a | a := Sheet addressOf: anAddress. ^self apply: (SheetCellEdit row: (a at: 1) column: (a at: 2) contents: nil formula: nil) ]
  "#(formule valeur) d'une saisie"
  Sheet class >> parseInput: aString [
    | s n |
    s := aString trimSeparators.
    s isEmpty ifTrue: [^#(nil nil)].
    (s at: 1) = $= ifTrue: [^Array with: (s copyFrom: 2 to: s size) trimSeparators with: nil].
    n := self parseNumber: s.
    ^Array with: nil with: (n isNil ifTrue: [aString] ifFalse: [n])
  ]
  "entier, décimal (3.5, -0.25, 1e3) ou nil"
  Sheet class >> parseNumber: s [
    | i digits dot exp |
    i := 1. digits := 0. dot := false. exp := false.
    (s notEmpty and: [(s at: 1) = $-]) ifTrue: [i := 2].
    i > s size ifTrue: [^nil].
    i to: s size do: [:k | | c |
      c := s at: k.
      c isDigit ifTrue: [digits := digits + 1] ifFalse: [
        (c = $. and: [dot not and: [exp not]]) ifTrue: [dot := true] ifFalse: [
          ((c = $e or: [c = $E]) and: [exp not and: [digits > 0 and: [k < s size]]]) ifTrue: [exp := true] ifFalse: [
            ((c = $- or: [c = $+]) and: [k > 1 and: [((s at: k - 1) = $e or: [(s at: k - 1) = $E]) and: [k < s size]]]) ifFalse: [^nil]]]]].
    digits = 0 ifTrue: [^nil].
    (dot or: [exp]) ifFalse: [^s asInteger].
    ((s at: s size) = $.) ifTrue: [^nil].
    ^Float readFrom: s
  ]
  apply: anEdit [
    anEdit doIn: self.
    history addLast: anEdit.
    history size > MaxHistory ifTrue: [history removeFirst].
    redoList := OrderedCollection new.
    ^anEdit
  ]
  "plusieurs éditions en une (coller, recopier) : bloc qui reçoit un SheetGroupEdit à remplir par add:"
  group: aBlock [
    | g |
    g := SheetGroupEdit new.
    aBlock value: g.
    g isEmpty ifTrue: [^nil].
    ^self apply: g
  ]
  canUndo [ ^history notEmpty ]
  canRedo [ ^redoList notEmpty ]
  undo [ | e | history isEmpty ifTrue: [^nil]. e := history removeLast. e undoIn: self. redoList addLast: e. ^e ]
  redo [ | e | redoList isEmpty ifTrue: [^nil]. e := redoList removeLast. e doIn: self. history addLast: e. ^e ]
  history [ ^history ]
  "écriture brute d'une case (par les éditions) : périme ce qui en dépend, recalcule"
  basicSetRow: r column: c contents: anObject formula: aString [
    self rawSetRow: r column: c contents: anObject formula: aString.
    self contentsChangedAt: (Array with: (self keyOfRow: r column: c))
  ]
  rawSetRow: r column: c contents: anObject formula: aString [
    | k cell |
    k := self keyOfRow: r column: c.
    cell := cells at: k ifAbsent: [nil].
    cell isNil ifFalse: [self forgetReadsOf: cell. self clearSpillOf: cell].
    (anObject isNil and: [aString isNil]) ifTrue: [cell isNil ifFalse: [cells removeKey: k]. ^nil].
    cell isNil ifTrue: [cell := cells at: k put: (SheetCell sheet: self row: r column: c)].
    cell setContents: anObject formula: aString.
    ^cell
  ]
  "des cases ont changé : leurs lecteurs (et les cases dont le débordement passait par là) sont périmés"
  contentsChangedAt: keys [
    | todo |
    todo := OrderedCollection new.
    keys do: [:k |
      (cells at: k ifAbsent: [nil]) ifNotNil: [:c | c hasFormula ifTrue: [todo add: c]].
      (self spillAnchorAt: k) ifNotNil: [:a | todo add: a].
      (self dependentsOfKey: k) do: [:d | todo add: d]].
    self markStaleCells: todo.
    autoCompute ifTrue: [self computeStale] ifFalse: [self changed]
  ]

  "--- format, largeurs"
  widthOfColumn: c [ ^widths at: c ifAbsent: [DefaultWidth] ]
  column: c width: n [ (n isNil or: [n = DefaultWidth]) ifTrue: [widths removeKey: c ifAbsent: [nil]] ifFalse: [widths at: c put: (n max: 1)]. self changed ]
  widths [ ^widths ]
  formatAtRow: r column: c [ ^formats at: (self keyOfRow: r column: c) ifAbsent: [nil] ]
  formatAt: anAddress [ | a | a := Sheet addressOf: anAddress. ^self formatAtRow: (a at: 1) column: (a at: 2) ]
  setFormat: aFormat row: r column: c [
    aFormat isNil ifTrue: [formats removeKey: (self keyOfRow: r column: c) ifAbsent: [nil]] ifFalse: [formats at: (self keyOfRow: r column: c) put: aFormat].
    self changed
  ]
  formats [ ^formats ]
  frozenRows [ ^frozenRows ]
  frozenColumns [ ^frozenColumns ]
  freezeRows: r columns: c [ frozenRows := r max: 0. frozenColumns := c max: 0. self changed ]
  "texte affiché d'une case"
  textAtRow: r column: c [
    | v f |
    v := self valueAtRow: r column: c.
    f := self formatAtRow: r column: c.
    ^f isNil ifTrue: [self textOf: v] ifFalse: [f textOf: v]
  ]
  textOf: v [ ^[v sheetCellText] on: Error do: [:e | '#AFFICHAGE'] ]

  "--- observateurs"
  "bloc appelé (avec la feuille) après chaque changement ou recalcul"
  onChange: aBlock [ listeners add: aBlock ]
  removeListener: aBlock [ listeners remove: aBlock ifAbsent: [nil] ]
  changed [ listeners do: [:b | b value: self] ]

  "--- vue d'une collection (étape 5)"
]

SheetCell extend [
  setSpillFault: aFault [ aFault origin: self address. value := aFault ]
]

"format d'une case : décimales, alignement, gras, fond (nom d'une couleur du thème)"
Object subclass: SheetFormat [
  | decimals align bold fill |
  decimals [ ^decimals ]
  decimals: n [ decimals := n ]
  align [ ^align ]
  align: aSymbol [ align := aSymbol ]
  bold [ ^bold == true ]
  bold: aBoolean [ bold := aBoolean ]
  fill [ ^fill ]
  fill: aSymbol [ fill := aSymbol ]
  isEmpty [ ^decimals isNil and: [align isNil and: [bold not and: [fill isNil]]] ]
  copy [ ^SheetFormat new decimals: decimals; align: align; bold: bold; fill: fill; yourself ]
  textOf: v [
    (decimals notNil and: [v isNumber]) ifTrue: [^[Sheet format: v decimals: decimals] on: Error do: [:e | v sheetCellText]].
    ^[v sheetCellText] on: Error do: [:e | '#AFFICHAGE']
  ]
  = other [ ^other class == SheetFormat and: [decimals = other decimals and: [align = other align and: [self bold = other bold and: [fill = other fill]]]] ]
  hash [ ^decimals hash bitXor: align hash ]
]

"--- éditions annulables"
Object subclass: SheetEdit [
  doIn: aSheet [ ^self subclassResponsibility ]
  undoIn: aSheet [ ^self subclassResponsibility ]
  label [ ^'modification' ]
]
SheetEdit subclass: SheetCellEdit [
  | row column contents formula oldContents oldFormula |
  SheetCellEdit class >> row: r column: c contents: v formula: f [ ^self new setRow: r column: c contents: v formula: f ]
  setRow: r column: c contents: v formula: f [ row := r. column := c. contents := v. formula := f ]
  row [ ^row ]
  column [ ^column ]
  doIn: aSheet [
    | cell |
    cell := aSheet cellAtRow: row column: column.
    oldContents := cell isNil ifTrue: [nil] ifFalse: [cell contents].
    oldFormula := cell isNil ifTrue: [nil] ifFalse: [cell formula].
    aSheet basicSetRow: row column: column contents: contents formula: formula
  ]
  undoIn: aSheet [ aSheet basicSetRow: row column: column contents: oldContents formula: oldFormula ]
  label [ ^'case ' , (Sheet nameOfRow: row column: column) ]
]
"plusieurs éditions de cases, faites ensemble (un seul recalcul)"
SheetEdit subclass: SheetGroupEdit [
  | edits label |
  edits [ ^edits ifNil: [edits := OrderedCollection new] ]
  add: anEdit [ self edits add: anEdit. ^anEdit ]
  isEmpty [ ^self edits isEmpty ]
  label [ ^label ifNil: ['groupe'] ]
  label: aString [ label := aString ]
  doIn: aSheet [ aSheet batch: [self edits do: [:e | e doIn: aSheet]] ]
  undoIn: aSheet [ aSheet batch: [self edits reverse do: [:e | e undoIn: aSheet]] ]
]

Sheet extend [
  "écritures groupées : un seul calcul à la fin"
  batch: aBlock [
    | was |
    was := autoCompute.
    autoCompute := false.
    [aBlock value] ensure: [autoCompute := was].
    autoCompute ifTrue: [self computeStale] ifFalse: [self changed]
  ]
]

"--- structure : réécriture des références, insertion, suppression, recopie, tri"
Sheet extend [
  "texte de la formule dont chaque nom de case et de colonne passe par aBlock : il reçoit
   #(#cell ligne colonne) ou #(#column colonne) et rend la nouvelle désignation (même forme), ou
   nil pour une référence perdue (écrite refError : la formule vaut #REF)"
  Sheet class >> rewrite: aString with: aBlock [
    | out last |
    out := WriteStream on: String new.
    last := 0.
    (self scanIdentifiers: aString) do: [:id | | a i new txt |
      txt := nil.
      a := self parseName: (id at: 1).
      a isNil
        ifFalse: [new := aBlock value: (Array with: #cell with: (a at: 1) with: (a at: 2))]
        ifTrue: [
          i := self columnIndexOf: (id at: 1).
          new := i isNil ifTrue: [#keep] ifFalse: [aBlock value: (Array with: #column with: i)]].
      new == #keep ifFalse: [
        txt := new isNil ifTrue: ['refError'] ifFalse: [
          (new at: 1) == #cell
            ifTrue: [self nameOfRow: (new at: 2) column: (new at: 3)]
            ifFalse: [self columnName: (new at: 2)]].
        out nextPutAll: (aString copyFrom: last + 1 to: (id at: 2) - 1); nextPutAll: txt.
        last := id at: 3]].
    out nextPutAll: (aString copyFrom: last + 1 to: aString size).
    ^out contents
  ]
  "la formule recopiée de dr rangées et dc colonnes plus loin (références relatives)"
  Sheet class >> shift: aString rows: dr columns: dc [
    ^self rewrite: aString with: [:ref |
      (ref at: 1) == #cell
        ifTrue: [| r c | r := (ref at: 2) + dr. c := (ref at: 3) + dc.
          ((r between: 1 and: MaxRows) and: [c between: 1 and: MaxColumns]) ifTrue: [Array with: #cell with: r with: c] ifFalse: [nil]]
        ifFalse: [| c | c := (ref at: 2) + dc. (c between: 1 and: MaxColumns) ifTrue: [Array with: #column with: c] ifFalse: [nil]]]
  ]
  "--- instantané (annulation des éditions de structure)"
  snapshot [
    | e |
    e := OrderedCollection new.
    cells do: [:c | e add: (Array with: c row with: c column with: c contents with: c formula)].
    ^Array with: e asArray with: formats copy with: names copy with: widths copy
  ]
  restore: aSnapshot [
    self loadEntries: (aSnapshot at: 1).
    formats := (aSnapshot at: 2) copy. names := (aSnapshot at: 3) copy. widths := (aSnapshot at: 4) copy.
    self recalc
  ]
  "remplace toutes les cases par ces entrées #(ligne colonne valeur formule), sans calcul"
  loadEntries: entries [
    cells := Dictionary new. spills := Dictionary new.
    dependents := Dictionary new. extentDependents := Dictionary new. stale := OrderedCollection new.
    entries do: [:e | self rawSetRow: (e at: 1) column: (e at: 2) contents: (e at: 3) formula: (e at: 4)]
  ]
  "applique une transformation des adresses à toute la feuille : aBlock reçoit #(ligne colonne)
   et rend la nouvelle adresse ou nil (case supprimée) ; colBlock fait de même pour un rang de
   colonne (références à des colonnes entières)"
  remapCells: aBlock columns: colBlock label: aString [
    ^self apply: (SheetStructEdit sheet: self label: aString do: [
      | entries nf nn nw |
      entries := OrderedCollection new.
      cells do: [:c | | to f |
        to := aBlock value: (Array with: c row with: c column).
        to isNil ifFalse: [
          f := c formula isNil ifTrue: [nil] ifFalse: [Sheet rewrite: c formula with: [:ref |
            (ref at: 1) == #cell
              ifTrue: [| t | t := aBlock value: (Array with: (ref at: 2) with: (ref at: 3)). t isNil ifTrue: [nil] ifFalse: [Array with: #cell with: (t at: 1) with: (t at: 2)]]
              ifFalse: [| k | k := colBlock value: (ref at: 2). k isNil ifTrue: [nil] ifFalse: [Array with: #column with: k]]]].
          entries add: (Array with: (to at: 1) with: (to at: 2) with: c contents with: f)]].
      nf := Dictionary new.
      formats keysAndValuesDo: [:k :v | | t | t := aBlock value: (Array with: (self rowOfKey: k) with: (self columnOfKey: k)). t isNil ifFalse: [nf at: (self keyOfRow: (t at: 1) column: (t at: 2)) put: v]].
      nn := Dictionary new.
      names keysAndValuesDo: [:k :v | | t | t := aBlock value: v. t isNil ifFalse: [nn at: k put: t]].
      nw := Dictionary new.
      widths keysAndValuesDo: [:k :v | | t | t := colBlock value: k. t isNil ifFalse: [nw at: t put: v]].
      self loadEntries: entries.
      formats := nf. names := nn. widths := nw.
      codeCache := nil.
      self recalc])
  ]
  insertRows: n at: r [
    ^self remapCells: [:a | (a at: 1) >= r ifTrue: [(a at: 1) + n > MaxRows ifTrue: [nil] ifFalse: [Array with: (a at: 1) + n with: (a at: 2)]] ifFalse: [a]]
      columns: [:c | c] label: 'insérer des rangées'
  ]
  deleteRows: n at: r [
    ^self remapCells: [:a | (a at: 1) < r ifTrue: [a] ifFalse: [(a at: 1) < (r + n) ifTrue: [nil] ifFalse: [Array with: (a at: 1) - n with: (a at: 2)]]]
      columns: [:c | c] label: 'supprimer des rangées'
  ]
  insertColumns: n at: col [
    ^self remapCells: [:a | (a at: 2) >= col ifTrue: [(a at: 2) + n > MaxColumns ifTrue: [nil] ifFalse: [Array with: (a at: 1) with: (a at: 2) + n]] ifFalse: [a]]
      columns: [:c | c >= col ifTrue: [c + n > MaxColumns ifTrue: [nil] ifFalse: [c + n]] ifFalse: [c]] label: 'insérer des colonnes'
  ]
  deleteColumns: n at: col [
    ^self remapCells: [:a | (a at: 2) < col ifTrue: [a] ifFalse: [(a at: 2) < (col + n) ifTrue: [nil] ifFalse: [Array with: (a at: 1) with: (a at: 2) - n]]]
      columns: [:c | c < col ifTrue: [c] ifFalse: [c < (col + n) ifTrue: [nil] ifFalse: [c - n]]] label: 'supprimer des colonnes'
  ]
  "contenu d'une case recopié dans une autre : formule décalée, objet tel quel"
  copyCellRow: r column: c toRow: r2 column: c2 into: aGroup [
    | cell |
    cell := self cellAtRow: r column: c.
    ^aGroup add: (SheetCellEdit row: r2 column: c2
      contents: (cell isNil ifTrue: [nil] ifFalse: [cell contents])
      formula: ((cell isNil or: [cell formula isNil]) ifTrue: [nil] ifFalse: [Sheet shift: cell formula rows: r2 - r columns: c2 - c]))
  ]
  "recopie la première rangée de la plage vers les suivantes (vers le bas)"
  fillDownTop: top left: left bottom: bottom right: right [
    ^self group: [:g | g label: 'recopier vers le bas'.
      top + 1 to: bottom do: [:r | left to: right do: [:c | self copyCellRow: top column: c toRow: r column: c into: g]]]
  ]
  fillRightTop: top left: left bottom: bottom right: right [
    ^self group: [:g | g label: 'recopier à droite'.
      top to: bottom do: [:r | left + 1 to: right do: [:c | self copyCellRow: r column: left toRow: r column: c into: g]]]
  ]
  "trie les rangées top..bottom (colonnes left..right) selon la colonne col ; les formules
   déplacées gardent leurs références relatives"
  sortTop: top left: left bottom: bottom right: right by: col descending: aBoolean [
    | rows |
    rows := (top to: bottom) asArray collect: [:r | Array with: r with: (self valueAtRow: r column: col)].
    rows sort: [:a :b | | x y |
      x := a at: 2. y := b at: 2.
      aBoolean ifTrue: [| t | t := x. x := y. y := t].
      Sheet value: x lessOrEqual: y].
    ^self group: [:g | | moves |
      g label: 'trier'.
      moves := OrderedCollection new.
      rows doWithIndex: [:e :i | | from |
        from := e at: 1.
        left to: right do: [:c | | cell |
          cell := self cellAtRow: from column: c.
          moves add: (SheetCellEdit row: top + i - 1 column: c
            contents: (cell isNil ifTrue: [nil] ifFalse: [cell contents])
            formula: ((cell isNil or: [cell formula isNil]) ifTrue: [nil] ifFalse: [Sheet shift: cell formula rows: top + i - 1 - from columns: 0]))]].
      moves do: [:m | g add: m]]
  ]
  "ordre du tri : vides à la fin, nombres avant textes, sinon displayString"
  Sheet class >> value: a lessOrEqual: b [
    a isNil ifTrue: [^b isNil].
    b isNil ifTrue: [^true].
    (a isNumber and: [b isNumber]) ifTrue: [^a <= b].
    a isNumber ifTrue: [^true].
    b isNumber ifTrue: [^false].
    ((a isKindOf: Magnitude) and: [b isKindOf: a class]) ifTrue: [^a <= b].
    ^a displayString <= b displayString
  ]
]

"édition de structure : un bloc qui change toute la feuille, annulée par un instantané"
SheetEdit subclass: SheetStructEdit [
  | sheet action before after label |
  SheetStructEdit class >> sheet: aSheet label: aString do: aBlock [ ^self new setSheet: aSheet label: aString action: aBlock ]
  setSheet: aSheet label: aString action: aBlock [ sheet := aSheet. label := aString. action := aBlock ]
  label [ ^label ]
  doIn: aSheet [
    before := aSheet snapshot.
    after isNil
      ifTrue: [action value. after := aSheet snapshot. action := nil]
      ifFalse: [aSheet restore: after]
  ]
  undoIn: aSheet [ aSheet restore: before ]
]

Collection extend [
  "somme (0 pour une collection vide) et moyenne des éléments"
  sum [ ^self inject: 0 into: [:a :b | a + b] ]
  average [ ^self isEmpty ifTrue: [0] ifFalse: [(self inject: 0 into: [:a :b | a + b]) / self size] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Character Collection Compiler Delay Dictionary Error Exception Float IdentitySet
  LinkError Magnitude Number Object OrderedCollection Processor SequenceableCollection Set StCompiler String
  TypedFormField UndefinedObject UserInterrupt VatView WriteStream"
