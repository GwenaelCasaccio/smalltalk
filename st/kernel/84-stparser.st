"Compilateur Smalltalk écrit en Smalltalk, étape 3 : analyse syntaxique.
 StParser construit l'arbre (84-stast.st) d'un programme (parseProgram: : instructions, Eval [ ],
 classes GNU), d'une méthode seule (parseMethod: : sel args [ corps ] ou forme Smalltalk-80 sans
 crochets) ou d'un do-it (parseDoIt: : | t | instructions). Il suit pas à pas le parser du runtime
 (st/62-parser.lisp, l'oracle : StParser class>>lispDump:kind:flags:) : mêmes erreurs, mêmes
 lignes de nœuds (la ligne du dernier jeton lu quand le nœud est créé), mêmes sources gardées
 (méthodes ramenées à la marge ; avec keepSource, texte des Eval, des instructions et des
 valeurs initiales des variables de classe). La première erreur lève StParseError (line,
 messageText) ; l'imbrication est bornée (MaxDepth) comme dans le runtime."
Error subclass: StParseError [
  | line |
  line [ ^line ]
  line: n [ line := n ]
]

Object subclass: StParser [
  | scanner source prevLine prevEnd methStart depth keepSource bareMethodOk tok classPragmas |
  "tok : genre du jeton courant (copie de scanner kind)"
  MaxDepth := 100.

  StParser class >> parseProgram: aString [ ^self new parseProgram: aString ]
  StParser class >> parseMethod: aString [ ^self new parseMethod: aString ]
  StParser class >> parseDoIt: aString [ ^self new parseDoIt: aString ]
  "oracle : AST du parser du runtime en texte ; kind 0 programme, 1 méthode, 2 do-it ; flags :
   1 lignes et sources, 2 sources des éléments de premier niveau"
  StParser class >> primLispDump: aString kind: k flags: f [ <primitive: #stParserLispDumpKindFlags> ^self error: 'primLispDump: needs a String' ]
  StParser class >> lispDump: aString kind: k flags: f [ ^self primLispDump: aString kind: k flags: f ]
  "le même texte par StParser"
  StParser class >> dump: aString kind: k flags: f [
    | p tree err |
    p := self new keepSource: (f bitAnd: 2) ~= 0.
    tree := [k = 0 ifTrue: [p parseProgram: aString] ifFalse: [k = 1 ifTrue: [p parseMethod: aString] ifFalse: [p parseDoIt: aString]]]
      on: StParseError do: [:e | err := 'ERROR ' , e line printString , ': ' , e messageText. nil].
    err isNil ifFalse: [^err].
    ^StLispDumper dump: tree lines: (f bitAnd: 1) ~= 0
  ]

  keepSource: aBoolean [ keepSource := aBoolean ]

  "--- entrées"
  init: aString [
    source := aString.
    depth := 0. prevLine := 1. prevEnd := 0. methStart := 0.
    keepSource isNil ifTrue: [keepSource := false].
    bareMethodOk := false.
    scanner := StScanner on: aString.
    tok := scanner kind
  ]
  parseProgram: aString [
    | items start e it |
    self init: aString.
    items := OrderedCollection new.
    [tok == #eof] whileFalse: [
      (tok == #dot or: [tok == #bang])
        ifTrue: [self advance]
        ifFalse: [
          start := scanner start.
          e := tok == #caret
            ifTrue: [self advance. self node: (StReturnNode value: self parseExpression) from: start]
            ifFalse: [self parseExpression].
          tok == #lbrack
            ifTrue: [
              it := self parseTopHeader: e.
              (keepSource and: [it isKindOf: StEvalNode]) ifTrue: [it source: (self sliceFrom: start to: prevEnd)].
              items add: it]
            ifFalse: [
              it := self node: (StDoItNode expression: e) from: start.
              keepSource ifTrue: [it source: (self sliceFrom: start to: prevEnd)].
              items add: it.
              (tok == #dot or: [tok == #bang or: [tok == #eof]]) ifFalse: [self fail: '''.'' expected']]]].
    ^(StProgramNode items: items) start: 0 stop: prevEnd; line: prevLine; yourself
  ]
  parseMethod: aString [
    | m |
    self init: aString.
    methStart := scanner start.
    bareMethodOk := true.
    m := self parseMethodHeader: false.
    bareMethodOk := false.
    tok == #eof ifFalse: [self fail: 'end of method expected'].
    ^m
  ]
  parseDoIt: aString [
    | temps stmts |
    self init: aString.
    temps := self parseTemporariesAndPragmas.
    stmts := self parseStatementsUntil: #eof.
    ^self node: (StEvalNode body: (self sequenceFrom: temps statements: stmts)) from: 0
  ]

  "--- jetons"
  kind [ ^tok ]
  text [ ^scanner text ]
  advance [ prevLine := scanner line. prevEnd := scanner position. tok := scanner next ]
  isBinary: aSymbol [ ^tok == #binary and: [scanner text == aSymbol] ]
  expect: aKind message: msg [ tok == aKind ifTrue: [self advance] ifFalse: [self fail: msg] ]
  fail: msg [
    | m |
    m := tok == #error ifTrue: [scanner text] ifFalse: [msg].
    ^StParseError new line: scanner line; signal: m
  ]
  "nœud créé maintenant : ligne du dernier jeton lu, position de start à la fin de ce jeton"
  node: aNode from: start [ aNode line: prevLine. aNode start: start stop: prevEnd. ^aNode ]
  "nœud d'un seul jeton, le jeton courant (créé avant de le lire, comme le runtime)"
  tokenNode: aNode [ aNode line: prevLine. aNode start: scanner start stop: scanner position. ^aNode ]
  variable: aSymbol at: start [ ^(StVariableNode named: aSymbol) line: prevLine; start: start stop: prevEnd; yourself ]

  "source[from, to) ; les lignes suivantes perdent jusqu'à col blancs de tête (col = blancs de
   tête de la ligne de from) : la méthode est ramenée à la marge (comme source-slice du runtime)"
  sliceFrom: from to: to [
    | out col k i len nl n |
    k := from.
    [k > 0 and: [(source basicAt: k) ~= 10]] whileTrue: [k := k - 1].
    "marge = indentation de la ligne (pas la colonne de from : Foo class >> sel [)"
    col := 0.
    [k + col < from and: [(source basicAt: k + col + 1) = 32 or: [(source basicAt: k + col + 1) = 9]]] whileTrue: [col := col + 1].
    out := WriteStream on: (String new: to - from + 1).
    nl := String with: (Character value: 10).
    i := from.
    [i < to] whileTrue: [
      k := source indexOfSubstring: nl startingAt: i + 1.
      len := (k = 0 or: [k > to]) ifTrue: [to - i] ifFalse: [k - i].
      out nextPutAll: (source copyFrom: i + 1 to: i + len).
      i := i + len.
      ((k ~= 0 and: [k <= to]) and: [col > 0]) ifTrue: [
        n := 0.
        [n < col and: [i < to and: [(source basicAt: i + 1) = 32 or: [(source basicAt: i + 1) = 9]]]]
          whileTrue: [i := i + 1. n := n + 1]]].
    ^out contents
  ]

  "--- expressions"
  parseExpression [
    | r |
    depth := depth + 1.
    depth > MaxDepth ifTrue: [^self fail: 'expression nested too deeply'].
    r := self parseExpression1.
    depth := depth - 1.
    ^r
  ]
  parseExpression1 [
    | name start var |
    tok == #ident ifFalse: [^self parseCascade: self parsePrimary].
    name := self text. start := scanner start.
    self advance.
    tok == #assign ifTrue: [
      var := self variable: name at: start.
      self advance.
      ^self node: (StAssignmentNode variable: var value: self parseExpression) from: start].
    ^self parseCascade: (self variable: name at: start)
  ]
  parseChain: prim [ ^self parseKeywordRest: (self parseBinaryRest: (self parseUnaryRest: prim)) ]
  parseCascade: prim [ ^self parsePipeRest: (self cascadeRest: (self parseChain: prim)) ]
  "e ; message ; … si une cascade suit l'envoi e"
  cascadeRest: e [
    | msgs rcv c |
    tok == #semi ifFalse: [^e].
    e isMessage ifFalse: [^self fail: 'cascade needs a message'].
    msgs := OrderedCollection with: e.
    rcv := e receiver.
    [tok == #semi] whileTrue: [self advance. msgs add: self parseOneMessage].
    c := self node: (StCascadeNode messages: msgs) from: rcv start.
    msgs do: [:m | m receiver: rcv].
    rcv parent: c.
    ^c
  ]
  "e ==> message ==> message… : chaque message (avec sa suite et une cascade éventuelle) est
   envoyé à la valeur de tout ce qui précède"
  parsePipeRest: e [
    | r k |
    r := e.
    [self isBinary: #'==>'] whileTrue: [
      self advance.
      k := tok.
      (k == #ident or: [k == #keyword or: [k == #bar or: [k == #binary and: [(self isBinary: #'==>') not]]]])
        ifFalse: [^self fail: 'message expected after ==>'].
      r := self markPipe: (self cascadeRest: (self parseKeywordRest: (self parseBinaryRest: (self parseUnaryRest: r)))) on: r].
    ^r
  ]
  "le message (ou la cascade) envoyé à e dans le résultat r est écrit après ==>"
  markPipe: r on: e [
    | n |
    n := r.
    [n notNil] whileTrue: [
      (n isCascade and: [n receiver == e]) ifTrue: [n viaPipe: true. ^r].
      (n isMessage and: [n receiver == e]) ifTrue: [n viaPipe: true. ^r].
      n := (n isMessage or: [n isCascade]) ifTrue: [n isCascade ifTrue: [n messages first] ifFalse: [n receiver]] ifFalse: [nil]].
    ^r
  ]
  parseUnaryRest: rcv [
    | r sel |
    r := rcv.
    [tok == #ident] whileTrue: [
      sel := self text.
      self advance.
      r := self node: (StMessageNode receiver: r selector: sel arguments: #()) from: r start].
    ^r
  ]
  parseBinaryRest: rcv [
    | r sel arg |
    r := rcv.
    [(tok == #binary or: [tok == #bar]) and: [(self isBinary: #'==>') not]] whileTrue: [
      sel := tok == #bar ifTrue: [#|] ifFalse: [self text].
      self advance.
      arg := self parseUnaryRest: self parsePrimary.
      r := self node: (StMessageNode receiver: r selector: sel arguments: {arg}) from: r start].
    ^r
  ]
  parseKeywordRest: rcv [
    | sel args |
    tok == #keyword ifFalse: [^rcv].
    sel := WriteStream on: (String new: 16).
    args := OrderedCollection new.
    [tok == #keyword] whileTrue: [
      sel nextPutAll: self text.
      self advance.
      args add: (self parseBinaryRest: (self parseUnaryRest: self parsePrimary))].
    ^self node: (StMessageNode receiver: rcv selector: sel contents asSymbol arguments: args)
      from: (rcv isNil ifTrue: [args first start] ifFalse: [rcv start])
  ]
  "un message de cascade (receveur nil, posé par cascadeRest:)"
  parseOneMessage [
    | sel start |
    start := scanner start.
    tok == #ident ifTrue: [
      sel := self text. self advance.
      ^self node: (StMessageNode receiver: nil selector: sel arguments: #()) from: start].
    (self isBinary: #'==>') ifTrue: [^self fail: '==> cannot start a cascade message'].
    tok == #binary ifTrue: [| arg |
      sel := self text. self advance.
      arg := self parseUnaryRest: self parsePrimary.
      ^self node: (StMessageNode receiver: nil selector: sel arguments: {arg}) from: start].
    tok == #keyword ifTrue: [^self parseKeywordRest: nil].
    ^self fail: 'message expected after ;'
  ]
  parsePrimary [
    | k n start e |
    k := tok.
    start := scanner start.
    k == #ident ifTrue: [n := self tokenNode: (StVariableNode named: self text). self advance. ^n].
    (k == #int or: [k == #large or: [k == #float or: [k == #char or: [k == #string or: [k == #symbol]]]]]) ifTrue: [
      n := self tokenNode: (StLiteralValueNode value: self literalValue). self advance. ^n].
    k == #hashpar ifTrue: [self advance. ^self parseLiteralArrayFrom: start].
    k == #hashbrack ifTrue: [self advance. ^self parseByteArrayFrom: start].
    k == #lpar ifTrue: [
      self advance.
      e := self parseExpression.
      self expect: #rpar message: ''')'' expected'.
      ^e].
    k == #lbrack ifTrue: [self advance. ^self parseBlockFrom: start].
    k == #lbrace ifTrue: [self advance. ^self parseBraceFrom: start].
    ^self fail: 'expression expected'
  ]
  "valeur du jeton littéral courant"
  literalValue [
    | k |
    k := tok.
    (k == #int or: [k == #large or: [k == #float]]) ifTrue: [^scanner value].
    k == #char ifTrue: [^Character value: scanner value].
    ^scanner text
  ]
  parseBraceFrom: start [
    | items |
    items := OrderedCollection new.
    [tok ~~ #rbrace and: [tok ~~ #eof]] whileTrue: [
      items add: self parseExpression.
      tok == #dot
        ifTrue: [self advance]
        ifFalse: [tok == #rbrace ifFalse: [self fail: '''.'' or ''}'' expected']]].
    self expect: #rbrace message: '''}'' expected'.
    ^self node: (StBraceNode elements: items) from: start
  ]
  "après #( ou ( dans un tableau littéral"
  parseLiteralArrayFrom: start [
    | r |
    depth := depth + 1.
    depth > MaxDepth ifTrue: [^self fail: 'literal array nested too deeply'].
    r := self parseLiteralArray1From: start.
    depth := depth - 1.
    ^r
  ]
  parseLiteralArray1From: start [
    | items k s |
    items := OrderedCollection new.
    [tok ~~ #rpar and: [tok ~~ #eof]] whileTrue: [
      k := tok.
      s := scanner start.
      (k == #int or: [k == #large or: [k == #float or: [k == #string or: [k == #char]]]])
        ifTrue: [items add: (self tokenNode: (StLiteralValueNode value: self literalValue)). self advance]
        ifFalse: [
          k == #keyword
            ifTrue: [items add: (self joinedKeywordFrom: s)]
            ifFalse: [
              (k == #binary and: [self text == #- and: [scanner position = (scanner start + 1)
                  and: [(StScanner isDigit: (scanner charAt: 0))]]])
                ifTrue: [| n |
                  self advance.
                  n := StLiteralValueNode value: scanner value negated.
                  items add: (self node: n from: s).
                  n start: s stop: scanner position.
                  self advance]
                ifFalse: [
                  (k == #symbol or: [k == #binary])
                    ifTrue: [items add: (self tokenNode: (StLiteralValueNode value: self text)). self advance]
                    ifFalse: [
                      k == #ident
                        ifTrue: [
                          items add: (self tokenNode: (StLiteralValueNode value: (self pseudoLiteral: self text))).
                          self advance]
                        ifFalse: [
                          (k == #lpar or: [k == #hashpar])
                            ifTrue: [self advance. items add: (self parseLiteralArrayFrom: s)]
                            ifFalse: [
                              (k == #lbrack or: [k == #hashbrack])
                                ifTrue: [self advance. items add: (self parseByteArrayFrom: s)]
                                ifFalse: [self fail: 'bad literal array element']]]]]]]].
    self expect: #rpar message: ''')'' expected'.
    ^self node: (StLiteralArrayNode contents: items byteArray: false) from: start
  ]
  "dans un tableau littéral : true, false, nil, sinon un symbole"
  pseudoLiteral: aSymbol [
    aSymbol == #true ifTrue: [^true].
    aSymbol == #false ifTrue: [^false].
    aSymbol == #nil ifTrue: [^nil].
    ^aSymbol
  ]
  "mots-clés collés (foo:bar:) : un seul symbole"
  joinedKeywordFrom: s [
    | b joined end |
    b := WriteStream on: (String new: 16).
    joined := true.
    [joined] whileTrue: [
      b nextPutAll: self text.
      end := scanner position.
      self advance.
      joined := tok == #keyword and: [scanner start = end]].
    ^self node: (StLiteralValueNode value: b contents asSymbol) from: s
  ]
  "après #[ : entiers 0..255 jusqu'à ]"
  parseByteArrayFrom: start [
    | items |
    items := OrderedCollection new.
    [tok ~~ #rbrack and: [tok ~~ #eof]] whileTrue: [
      (tok == #int and: [scanner value >= 0 and: [scanner value <= 255]])
        ifTrue: [items add: (self tokenNode: (StLiteralValueNode value: scanner value)). self advance]
        ifFalse: [self fail: 'byte expected']].
    self expect: #rbrack message: ''']'' expected'.
    ^self node: (StLiteralArrayNode contents: items byteArray: true) from: start
  ]
  "noms entre | … | (la barre ouvrante est consommée)"
  parseNamesUntilBarInto: names [
    [tok == #ident] whileTrue: [
      names add: (self tokenNode: (StVariableNode named: self text)).
      self advance].
    self expect: #bar message: '''|'' expected'
  ]
  parseTemporaries [
    | names |
    names := OrderedCollection new.
    [tok == #bar] whileTrue: [self advance. self parseNamesUntilBarInto: names].
    ^names
  ]
  "temporaires et pragmas mêlés (blocs, Eval, do-its : pragmas de typage) ; #(temporaires pragmas)"
  parseTemporariesAndPragmas [
    | names pragmas p |
    names := OrderedCollection new.
    pragmas := OrderedCollection new.
    [(self isBinary: #<) or: [tok == #bar]] whileTrue: [
      tok == #bar
        ifTrue: [self advance. self parseNamesUntilBarInto: names]
        ifFalse: [
          p := self parsePragma.
          p isPrimitive ifTrue: [self fail: 'primitive pragma outside a method'].
          pragmas add: p]].
    ^{names. pragmas}
  ]
  sequenceFrom: tp statements: stmts [
    ^(StSequenceNode temporaries: (tp at: 1) statements: stmts) pragmas: (tp at: 2); yourself
  ]
  "après [ : paramètres, temporaires, instructions, ]"
  parseBlockFrom: start [
    | params temps stmts |
    params := OrderedCollection new.
    [tok == #colon] whileTrue: [
      self advance.
      tok == #ident
        ifTrue: [params add: (self tokenNode: (StVariableNode named: self text)). self advance]
        ifFalse: [self fail: 'parameter name expected']].
    params isEmpty ifFalse: [
      tok == #bar
        ifTrue: [self advance]
        ifFalse: [tok == #rbrack ifFalse: [self fail: '''|'' expected after block parameters']]].
    temps := self parseTemporariesAndPragmas.
    stmts := self parseStatementsUntil: #rbrack.
    self expect: #rbrack message: ''']'' expected'.
    ^self node: (StBlockNode arguments: params body: (self sequenceFrom: temps statements: stmts)) from: start
  ]
  parseStatement [
    | start |
    tok == #caret ifFalse: [^self parseExpression].
    start := scanner start.
    self advance.
    ^self node: (StReturnNode value: self parseExpression) from: start
  ]
  "instructions séparées par des points, jusqu'à end (non consommé)"
  parseStatementsUntil: end [
    | stmts |
    stmts := OrderedCollection new.
    [tok == #dot] whileTrue: [self advance].
    [tok ~~ end and: [tok ~~ #eof]] whileTrue: [
      stmts add: self parseStatement.
      tok == #dot
        ifTrue: [[tok == #dot] whileTrue: [self advance]]
        ifFalse: [(tok ~~ end and: [tok ~~ #eof]) ifTrue: [self fail: '''.'' expected']]].
    ^stmts
  ]

  "--- méthodes (syntaxe de classes GNU)"
  "<primitive: N>, <primitive: #nom> ou autre pragma (à mots-clés ou unaire <nom>) ; rend le StPragmaNode"
  parsePragma [
    | start |
    start := scanner start.
    self advance.
    ^self parsePragmaFrom: start
  ]
  "après le < du pragma qui commence à start"
  parsePragmaFrom: start [
    | sel args |
    args := #().
    tok == #keyword
      ifTrue: [
        sel := self text.
        sel == #primitive:
          ifTrue: [
            self advance.
            "numéro, ou nom déclaré dans la table des primitives (21-primtable.lisp)"
            tok == #int
              ifTrue: [
                (Primitive nameOf: scanner value) isNil ifTrue: [self fail: 'undeclared primitive'].
                args := {scanner value}.
                self advance]
              ifFalse: [
                tok == #symbol
                  ifTrue: [| n |
                    n := Primitive numberOf: self literalValue.
                    n isNil ifTrue: [self fail: 'unknown primitive name'].
                    args := {n}.
                    self advance]
                  ifFalse: [self fail: 'primitive number expected']]]
          ifFalse: [| b vals |
            "autre pragma : ignoré par le générateur, gardé dans l'arbre (mots-clés et littéraux)"
            b := WriteStream on: (String new: 16).
            vals := OrderedCollection new.
            [tok ~~ #eof and: [(self isBinary: #>) not]] whileTrue: [
              tok == #keyword ifTrue: [b nextPutAll: self text].
              (#(#int #large #float #char #string #symbol) includes: tok) ifTrue: [vals add: self literalValue].
              tok == #hashpar
                ifTrue: [| as | as := scanner start. self advance. vals add: (self parseLiteralArrayFrom: as) literalArrayValue]
                ifFalse: [self advance]].
            sel := b contents asSymbol.
            args := vals asArray]]
      ifFalse: [
        "pragma unaire <nom>"
        tok == #ident
          ifTrue: [sel := self text asSymbol. self advance]
          ifFalse: [self fail: 'pragma keyword expected']].
    (self isBinary: #>) ifTrue: [self advance] ifFalse: [self fail: '''>'' expected'].
    ^(StPragmaNode selector: sel arguments: args) line: prevLine; start: start stop: prevEnd; yourself
  ]
  "corps jusqu'à end (#rbrack, ou #eof pour une méthode Smalltalk-80 sans crochets)"
  parseMethodBody: m until: end [
    | temps pragmas p |
    temps := OrderedCollection new.
    pragmas := OrderedCollection new.
    [(self isBinary: #<) or: [tok == #bar]] whileTrue: [
      tok == #bar
        ifTrue: [[tok == #bar] whileTrue: [self advance. self parseNamesUntilBarInto: temps]]
        ifFalse: [
          p := self parsePragma.
          pragmas add: p.
          (p isPrimitive and: [p arguments first ~= 0]) ifTrue: [m primitive: p arguments first]]].
    m pragmas: pragmas.
    m body: (StSequenceNode temporaries: temps statements: (self parseStatementsUntil: end)).
    end == #rbrack
      ifTrue: [self expect: #rbrack message: ''']'' expected']
      ifFalse: [prevEnd := scanner position].
    m source: (self sliceFrom: methStart to: prevEnd).
    m start: methStart stop: prevEnd.
    ^m
  ]
  "l'en-tête est lu : sélecteur, paramètres"
  parseMethodRest: sel arguments: params classSide: aBoolean [
    | m bodyStart hdr b |
    m := StMethodNode selector: sel arguments: params body: (StSequenceNode temporaries: #() statements: #()).
    m line: prevLine.
    m classSide: aBoolean.
    tok == #lbrack ifTrue: [self advance. ^self parseMethodBody: m until: #rbrack].
    bareMethodOk ifFalse: [^self fail: '''['' expected'].
    "forme Smalltalk-80 (sans crochets) : le source est gardé sous la forme GNU en-tête [ corps ]"
    bodyStart := scanner start.
    self parseMethodBody: m until: #eof.
    hdr := self sliceFrom: methStart to: bodyStart.
    [hdr notEmpty and: [StScanner isSpace: hdr last value]] whileTrue: [hdr := hdr copyFrom: 1 to: hdr size - 1].
    b := WriteStream on: (String new: 64).
    b nextPutAll: hdr; nextPutAll: ' ['; nextPut: (Character value: 10); nextPutAll: '  ';
      nextPutAll: (self sliceFrom: bodyStart to: prevEnd); nextPut: (Character value: 10); nextPutAll: ']'.
    m source: b contents.
    ^m
  ]
  parseParameterInto: params [
    tok == #ident ifFalse: [^self fail: 'parameter name expected'].
    params add: (self tokenNode: (StVariableNode named: self text)).
    self advance
  ]
  "en-tête : unaire, binaire ou à mots-clés (le jeton courant en est le début)"
  parseMethodHeader: classSide [
    | params sel b |
    params := OrderedCollection new.
    tok == #ident ifTrue: [
      sel := self text. self advance.
      ^self parseMethodRest: sel arguments: params classSide: classSide].
    (tok == #binary or: [tok == #bar]) ifTrue: [
      sel := tok == #bar ifTrue: [#|] ifFalse: [self text].
      self advance.
      self parseParameterInto: params.
      ^self parseMethodRest: sel arguments: params classSide: classSide].
    tok == #keyword ifTrue: [
      b := WriteStream on: (String new: 16).
      [tok == #keyword] whileTrue: [
        b nextPutAll: self text.
        self advance.
        self parseParameterInto: params].
      ^self parseMethodRest: b contents asSymbol arguments: params classSide: classSide].
    ^self fail: 'method definition expected'
  ]
  "corps d'une classe après ["
  parseClassBody [
    | items first names name start e cv |
    items := OrderedCollection new.
    classPragmas := OrderedCollection new.
    [tok ~~ #rbrack and: [tok ~~ #eof]] whileTrue: [
      methStart := scanner start.
      tok == #bar
        ifTrue: [
          self advance.
          names := OrderedCollection new.
          tok == #ident
            ifTrue: [
              first := self tokenNode: (StVariableNode named: self text).
              self advance.
              tok == #lbrack
                ifTrue: [items add: (self parseMethodRest: #| arguments: {first} classSide: false)]
                ifFalse: [
                  names add: first.
                  self parseNamesUntilBarInto: names.
                  items add: (self node: (StInstanceVariablesNode names: (names collect: [:v | v name])) from: methStart)]]
            ifFalse: [
              self parseNamesUntilBarInto: names.
              items add: (self node: (StInstanceVariablesNode names: #()) from: methStart)]]
        ifFalse: [
          (self isBinary: #<)
            ifTrue: [
              self advance.
              tok == #keyword
                ifTrue: [
                  "pragma du corps de la classe (typage) : gardé dans classPragmas, à part des éléments"
                  self text == #primitive:
                    ifTrue: [
                      "comme le runtime : sauté jusqu'au >"
                      [tok ~~ #eof and: [(self isBinary: #>) not]] whileTrue: [self advance].
                      (self isBinary: #>) ifTrue: [self advance] ifFalse: [self fail: '''>'' expected']]
                    ifFalse: [classPragmas add: (self parsePragmaFrom: methStart)]]
                ifFalse: [| params |
                  params := OrderedCollection new.
                  self parseParameterInto: params.
                  "<nom> : pragma unaire ; < x [ … ] : méthode binaire <"
                  (self isBinary: #>)
                    ifTrue: [
                      self advance.
                      classPragmas add: ((StPragmaNode selector: params first name asSymbol arguments: #())
                        line: prevLine; start: methStart stop: prevEnd; yourself)]
                    ifFalse: [items add: (self parseMethodRest: #< arguments: params classSide: false)]]]
            ifFalse: [
              tok == #ident
                ifTrue: [
                  name := self text.
                  self advance.
                  tok == #assign
                    ifTrue: [
                      self advance.
                      start := scanner start.
                      e := self parseExpression.
                      cv := self node: (StClassVariableNode name: name value: e) from: methStart.
                      keepSource ifTrue: [cv source: (self sliceFrom: start to: prevEnd)].
                      self expect: #dot message: '''.'' expected'.
                      items add: cv]
                    ifFalse: [
                      tok == #lbrack
                        ifTrue: [items add: (self parseMethodRest: name arguments: #() classSide: false)]
                        ifFalse: [
                          tok == #ident
                            ifTrue: [
                              self text == #class
                                ifTrue: [
                                  self advance.
                                  (self isBinary: #>>)
                                    ifTrue: [self advance. methStart := scanner start. items add: (self parseMethodHeader: true)]
                                    ifFalse: [self fail: '''>>'' expected']]
                                ifFalse: [self fail: 'method definition expected']]
                            ifFalse: [
                              (self isBinary: #>>)
                                ifTrue: [self advance. methStart := scanner start. items add: (self parseMethodHeader: false)]
                                ifFalse: [self fail: 'method definition expected']]]]]
                ifFalse: [items add: (self parseMethodHeader: false)]]]].
    self expect: #rbrack message: ''']'' expected'.
    ^items
  ]

  "--- premier niveau : Eval [ ], définitions de classes"
  headName: e [ ^e isVariable ifTrue: [e name] ifFalse: [nil] ]
  parseTopHeader: e [
    | temps stmts cn c |
    (e isVariable and: [e name == #Eval]) ifTrue: [
      self advance.
      temps := self parseTemporariesAndPragmas.
      stmts := self parseStatementsUntil: #rbrack.
      self expect: #rbrack message: ''']'' expected'.
      ^self node: (StEvalNode body: (self sequenceFrom: temps statements: stmts)) from: e start].
    (e isMessage and: [e selector == #subclass: and: [(self headName: e receiver) notNil
        and: [(self headName: e arguments first) notNil]]]) ifTrue: [
      self advance.
      cn := self headName: e arguments first.
      ^self classNamed: cn superclass: (self headName: e receiver) kind: #define from: e start].
    (e isMessage and: [e selector == #extend and: [(self headName: e receiver) notNil]]) ifTrue: [
      self advance.
      ^self classNamed: (self headName: e receiver) superclass: nil kind: #extend from: e start].
    (e isMessage and: [e selector == #extend and: [e receiver isMessage and: [e receiver selector == #class
        and: [(self headName: e receiver receiver) notNil]]]]) ifTrue: [
      self advance.
      ^self classNamed: (self headName: e receiver receiver) superclass: nil kind: #classExtend from: e start].
    ^self fail: 'bad declaration'
  ]
  "le nœud est créé après le [ (sa ligne), le corps est lu ensuite"
  classNamed: cn superclass: sn kind: k from: start [
    | line c |
    line := prevLine.
    c := StClassNode name: cn superclassName: sn kind: k items: self parseClassBody.
    c pragmas: classPragmas.
    c line: line.
    c start: start stop: prevEnd.
    ^c
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Error Object OrderedCollection Primitive StAssignmentNode StBlockNode StBraceNode
  StCascadeNode StClassNode StClassVariableNode StDoItNode StEvalNode StInstanceVariablesNode StLispDumper
  StLiteralArrayNode StLiteralValueNode StMessageNode StMethodNode StPragmaNode StProgramNode StReturnNode
  StScanner StSequenceNode StVariableNode String WriteStream"
