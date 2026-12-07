"Lecteur Smalltalk écrit en grammaire (plan des grammaires, étape 8). StGrammar lit le tableau des
 jetons de StScanner (entrée structurée : analyse lexicale, puis grammaire sur les jetons, à la
 OMeta) et construit l'arbre de StParser : mêmes nœuds, mêmes lignes (celle du dernier jeton lu à la
 création du nœud), mêmes positions, mêmes sources gardées, mêmes erreurs. Vérifié par le texte de
 StLispDumper (dump:kind:flags:, comme StParser contre l'oracle du runtime). Grammaire totale : une
 erreur est signalée par une action (StParseError à la ligne du jeton courant ; le message d'un jeton
 #error l'emporte), là où le parser écrit à la main échoue. La profondeur (MaxDepth = 100) est un
 paramètre des règles. Ce lecteur ne remplace pas StParser (plus lent) : il n'est pas dans le noyau."

Object subclass: StToken [
  | kind text value line start stop |
  StToken class >> fromScanner: s [ ^self new setKind: s kind text: s text value: s value line: s line start: s start stop: s position ]
  setKind: k text: t value: v line: l start: a stop: b [ kind := k. text := t. value := v. line := l. start := a. stop := b ]
  kind [ ^kind ]
  text [ ^text ]
  value [ ^value ]
  line [ ^line ]
  start [ ^start ]
  stop [ ^stop ]
  printOn: aStream [ aStream nextPutAll: kind; space; print: text ]
]

Grammar subclass: StGrammar [
  | src keepSource |
  StGrammar class >> grammar [ ^'
-- entrées : programme (instructions, Eval [ ], classes), méthode seule, do-it
program     = (~k(#eof) ( (k(#dot) | k(#bang)) -> [nil] | topItem ))*:xs
              ![(StProgramNode items: (xs reject: [:x | x isNil])) start: 0 stop: self prevEnd; line: self prevLine; yourself]:p k(#eof) -> [p]
method      = ![self startOfCurrent]:ms methodHeader(0, false, ms, true):m ( k(#eof) -> [m] | err("end of method expected") )
doIt        = tempsPragmas(0):tp statements(0, #eof):ss ![self node: (StEvalNode body: (self sequence: tp statements: ss)) from: 0]:n k(#eof) -> [n]

-- jetons
k(kind)     = :t ?[t kind == kind] -> [t]
gt          = :t ?[t kind == #binary and: [t text == #>]]
err(m)      = ![self failWith: m]
close(kind, m) = k(kind) | err(m)
litTok      = :t ?[#(#int #large #float #char #string #symbol) includes: t kind] -> [t]

-- expressions
expression(d) = ?[d >= 100] err("expression nested too deeply")
            | expr1([d + 1])
expr1(d)    = k(#ident):t ![pos]:e ( k(#assign) expression(d):v -> [self node: (StAssignmentNode variable: (self variable: t upTo: e) value: v) from: t start]
                                   | cascade(d, [self variable: t upTo: e]) )
            | primary(d):p cascade(d, p)
cascade(d, p) = unaryRest(p):u binaryRest(d, u):b keywordRest(d, b):c cascadeRest(d, c):r pipeRest(d, r)
unaryRest(r) = (k(#ident):t ![pos]:e -> [{t. e}])*:ms -> [self unary: r messages: ms]
binaryRest(d, r) = (:t ?[(t kind == #binary and: [t text ~~ #''==>'']) or: [t kind == #bar]] primary(d):p unaryRest(p):a ![pos]:e -> [{t. a. e}])*:ms
              -> [self binary: r messages: ms]
keywordRest(d, r) = (k(#keyword):t primary(d):p unaryRest(p):u binaryRest(d, u):a -> [{t. a}])+:ps -> [self keyword: r parts: ps]
            | -> [r]
cascadeRest(d, e) = ?[self kind == #semi] ( ?[e isMessage not] err("cascade needs a message")
                                          | (k(#semi) oneMessage(d))+:ms -> [self cascade: e messages: ms] )
            | -> [e]
oneMessage(d) = ![self startOfCurrent]:s
              ( k(#ident):t -> [self node: (StMessageNode receiver: nil selector: t text arguments: #()) from: s]
              | ?[self isBin: #''==>''] err("==> cannot start a cascade message")
              | k(#binary):t primary(d):p unaryRest(p):a -> [self node: (StMessageNode receiver: nil selector: t text arguments: {a}) from: s]
              | ?[self kind == #keyword] keywordRest(d, nil)
              | err("message expected after ;") )
pipeRest(d, r) = ?[self isBin: #''==>''] :x ( ?[self pipeMessageFollows] unaryRest(r):u binaryRest(d, u):b keywordRest(d, b):c cascadeRest(d, c):m
                                              pipeRest(d, [self markPipe: m on: r])
                                            | err("message expected after ==>") )
            | -> [r]
primary(d)  = ![pos]:i
              ( k(#ident):t -> [self tokenNode: (StVariableNode named: t text) at: i]
              | litTok:t -> [self tokenNode: (StLiteralValueNode value: (self literalValue: t)) at: i]
              | k(#hashpar) litArray(d, [self startAt: i])
              | k(#hashbrack) byteArray([self startAt: i])
              | k(#lpar) expression(d):e close(#rpar, "'')'' expected") -> [e]
              | k(#lbrack) block(d, [self startAt: i])
              | k(#lbrace) brace(d, [self startAt: i])
              | err("expression expected") )
brace(d, s) = (~k(#rbrace) ~k(#eof) expression(d):e ( k(#dot) | ?[self kind == #rbrace] | err("''.'' or ''}'' expected") ) -> [e])*:items
              close(#rbrace, "''}'' expected") -> [self node: (StBraceNode elements: items) from: s]

-- littéraux
litArray(d, s) = ?[d >= 100] err("literal array nested too deeply")
            | (~k(#rpar) ~k(#eof) litElem([d + 1]))*:items close(#rpar, "'')'' expected")
              -> [self node: (StLiteralArrayNode contents: items byteArray: false) from: s]
litElem(d)  = ![pos]:i
              ( :t ?[#(#int #large #float #string #char) includes: t kind] -> [self tokenNode: (StLiteralValueNode value: (self literalValue: t)) at: i]
              | k(#keyword):t (:u ?[u kind == #keyword and: [u start = (input at: pos - 2) stop]] -> [u])*:us
                -> [self node: (StLiteralValueNode value: (self joined: t with: us)) from: t start]
              | ?[self isNegativeNumberAt: i] :m :n -> [self negative: n at: i]
              | :t ?[t kind == #symbol or: [t kind == #binary]] -> [self tokenNode: (StLiteralValueNode value: t text) at: i]
              | k(#ident):t -> [self tokenNode: (StLiteralValueNode value: (self pseudoLiteral: t text)) at: i]
              | :t ?[t kind == #lpar or: [t kind == #hashpar]] litArray(d, [self startAt: i])
              | :t ?[t kind == #lbrack or: [t kind == #hashbrack]] byteArray([self startAt: i])
              | err("bad literal array element") )
byteArray(s) = (~k(#rbrack) ~k(#eof) ![pos]:i ( :t ?[t kind == #int and: [t value >= 0 and: [t value <= 255]]] -> [self tokenNode: (StLiteralValueNode value: t value) at: i]
                                              | err("byte expected") ))*:items
              close(#rbrack, "'']'' expected") -> [self node: (StLiteralArrayNode contents: items byteArray: true) from: s]

-- blocs, temporaires, pragmas, instructions
block(d, s) = (k(#colon) ( ![pos]:i k(#ident):t -> [self tokenNode: (StVariableNode named: t text) at: i] | err("parameter name expected") ))*:params
              ( ?[params isEmpty] | k(#bar) | ?[self kind == #rbrack] | err("''|'' expected after block parameters") )
              tempsPragmas(d):tp statements(d, #rbrack):ss close(#rbrack, "'']'' expected")
              -> [self node: (StBlockNode arguments: params body: (self sequence: tp statements: ss)) from: s]
names       = (![pos]:i k(#ident):t -> [self tokenNode: (StVariableNode named: t text) at: i])*:ns close(#bar, "''|'' expected") -> [ns]
tempsPragmas(d) = ( k(#bar) names:ns -> [{#temps. ns}]
                  | ?[self isBin: #<] pragma(d):p ( ?[p isPrimitive] err("primitive pragma outside a method") | -> [{#pragma. p}] ) )*
pragma(d)   = ![self startOfCurrent]:s :x pragmaFrom(d, s)
pragmaFrom(d, s) = ( k(#keyword):t ( ?[t text == #primitive:] ( k(#int):n -> [{t text. {n value}}] | err("primitive number expected") )
                                   | pragmaItem(d)*:vs -> [self pragmaKeyword: t items: vs] )
                   | k(#ident):t -> [{t text asSymbol. #()}]
                   | err("pragma keyword expected") ):sa
                   ( gt -> [self node: (StPragmaNode selector: (sa at: 1) arguments: (sa at: 2)) from: s] | err("''>'' expected") )
pragmaItem(d) = ~k(#eof) ~gt
              ( k(#keyword):t -> [t text]
              | litTok:t -> [{self literalValue: t}]
              | ![pos]:i k(#hashpar) litArray(d, [self startAt: i]):a -> [{a literalArrayValue}]
              | :x -> [nil] )
statements(d, end) = k(#dot)* (~k(end) ~k(#eof) statement(d):s ( k(#dot)+ | ?[self kind == end or: [self kind == #eof]] | err("''.'' expected") ) -> [s])*
statement(d) = ![pos]:i k(#caret) expression(d):e -> [self node: (StReturnNode value: e) from: (self startAt: i)]
            | expression(d)

-- méthodes : en-tête, puis corps entre crochets (ou jusqu à la fin : forme Smalltalk-80, bare)
methodHeader(d, cs, ms, bare) = k(#ident):t methodRest(d, [t text], [OrderedCollection new], cs, ms, bare)
            | :t ?[t kind == #binary or: [t kind == #bar]] param:p methodRest(d, [t kind == #bar ifTrue: [#|] ifFalse: [t text]], [OrderedCollection with: p], cs, ms, bare)
            | (k(#keyword):t param:p -> [{t. p}])+:ps methodRest(d, [self joined: nil with: (ps collect: [:x | x at: 1])], [ps collect: [:x | x at: 2]], cs, ms, bare)
            | err("method definition expected")
param       = ![pos]:i k(#ident):t -> [self tokenNode: (StVariableNode named: t text) at: i]
            | err("parameter name expected")
methodRest(d, sel, params, cs, ms, bare) = ![(StMethodNode selector: sel arguments: params body: (StSequenceNode temporaries: #() statements: #())) line: self prevLine; classSide: cs; yourself]:m
              ( k(#lbrack) methodBody(d, m, #rbrack, ms)
              | ?[bare] ![self startOfCurrent]:bs methodBody(d, m, #eof, ms):mm -> [self bare: mm header: ms body: bs]
              | err("''['' expected") )
methodBody(d, m, end, ms) = ( k(#bar) names:ns -> [{#temps. ns}] | ?[self isBin: #<] pragma(d):p -> [{#pragma. p}] )*:xs
              statements(d, end):ss
              ( ?[end == #rbrack] close(#rbrack, "'']'' expected") -> [self prevEnd] | -> [(input at: pos) stop] ):pe
              -> [self method: m parts: xs statements: ss start: ms stop: pe]

-- premier niveau et classes (syntaxe GNU)
topItem     = ![self startOfCurrent]:s ( k(#caret) expression(0):e -> [self node: (StReturnNode value: e) from: s] | expression(0) ):e
              ( ?[self kind == #lbrack] topHeader(e, s)
              | ![self doIt: e from: s]:it ( ?[#(#dot #bang #eof) includes: self kind] -> [it] | err("''.'' expected") ) )
topHeader(e, s) = ?[e isVariable and: [e name == #Eval]] :x tempsPragmas(0):tp statements(0, #rbrack):ss close(#rbrack, "'']'' expected")
              -> [self eval: (self node: (StEvalNode body: (self sequence: tp statements: ss)) from: e start) from: s]
            | ?[self isSubclassDeclaration: e] :x classNamed([self headName: e arguments first], [self headName: e receiver], #define, e)
            | ?[e isMessage and: [e selector == #extend and: [(self headName: e receiver) notNil]]] :x classNamed([self headName: e receiver], nil, #extend, e)
            | ?[self isClassExtend: e] :x classNamed([self headName: e receiver receiver], nil, #classExtend, e)
            | err("bad declaration")
classNamed(cn, sn, kind, e) = ![self prevLine]:ln (~k(#rbrack) ~k(#eof) classItem)*:xs close(#rbrack, "'']'' expected")
              -> [self classNamed: cn superclass: sn kind: kind items: xs line: ln from: e start]
classItem   = ![self startOfCurrent]:ms
              ( k(#bar) ( ![pos]:j k(#ident):t ![self tokenNode: (StVariableNode named: t text) at: j]:first
                          ( ?[self kind == #lbrack] methodRest(0, [#|], [{first}], false, ms, false):m -> [{#item. m}]
                          | names:ns -> [{#item. self node: (StInstanceVariablesNode names: (self namesOf: first with: ns)) from: ms}] )
                        | names -> [{#item. self node: (StInstanceVariablesNode names: #()) from: ms}] )
              | ?[self isBin: #<] :x
                ( ?[self kind == #keyword and: [(input at: pos) text == #primitive:]] (~k(#eof) ~gt :y)* ( gt -> [nil] | err("''>'' expected") )
                | ?[self kind == #keyword] pragmaFrom(0, ms):p -> [{#pragma. p}]
                | param:p ( gt -> [{#pragma. self node: (StPragmaNode selector: p name asSymbol arguments: #()) from: ms}]
                          | methodRest(0, [#<], [OrderedCollection with: p], false, ms, false):m -> [{#item. m}] ) )
              | k(#ident):t
                ( k(#assign) ![self startOfCurrent]:st expression(0):e ![self classVariable: t value: e from: ms source: st]:cv close(#dot, "''.'' expected") -> [{#item. cv}]
                | ?[self kind == #lbrack] methodRest(0, [t text], [#()], false, ms, false):m -> [{#item. m}]
                | ?[self kind == #ident] ( ?[(input at: pos) text == #class] :c ( ?[self isBin: #''>>''] :y ![self startOfCurrent]:ms2 methodHeader(0, true, ms2, false):m -> [{#item. m}]
                                                                               | err("''>>'' expected") )
                                         | err("method definition expected") )
                | ?[self isBin: #''>>''] :y ![self startOfCurrent]:ms2 methodHeader(0, false, ms2, false):m -> [{#item. m}]
                | err("method definition expected") )
              | methodHeader(0, false, ms, false):m -> [{#item. m}] )
' ]

  "--- entrées (comme StParser)"
  StGrammar class >> tokensOf: aString [
    | s r |
    s := StScanner on: aString.
    r := OrderedCollection new.
    [r add: (StToken fromScanner: s). s kind == #eof] whileFalse: [s next].
    ^r asArray
  ]
  StGrammar class >> parse: aString rule: aSymbol keepSource: aBoolean [
    | g |
    self ensureCompiled.
    g := self new setSource: aString keepSource: aBoolean.
    ^[g parse: (self tokensOf: aString) rule: aSymbol] on: GrammarError do: [:e |
      e return: (StParseError new line: 0; signal: 'grammar failure: ' , e messageText)]
  ]
  StGrammar class >> parseProgram: aString [ ^self parse: aString rule: #program keepSource: false ]
  StGrammar class >> parseMethod: aString [ ^self parse: aString rule: #method keepSource: false ]
  StGrammar class >> parseDoIt: aString [ ^self parse: aString rule: #doIt keepSource: false ]
  "le texte de StParser class>>dump:kind:flags: (et de l'oracle du runtime)"
  StGrammar class >> dump: aString kind: k flags: f [
    | tree err |
    tree := [self parse: aString rule: (#(#program #method #doIt) at: k + 1) keepSource: (f bitAnd: 2) ~= 0]
      on: StParseError do: [:e | err := 'ERROR ' , e line printString , ': ' , e messageText. nil].
    err isNil ifFalse: [^err].
    ^StLispDumper dump: tree lines: (f bitAnd: 1) ~= 0
  ]
  setSource: aString keepSource: aBoolean [ src := aString. keepSource := aBoolean ]

  "--- jetons et positions : le jeton courant est input at: pos (le dernier est #eof)"
  kind [ ^pos <= limit ifTrue: [(input at: pos) kind] ifFalse: [#eof] ]
  isBin: aSymbol [ | t | pos <= limit ifFalse: [^false]. t := input at: pos. ^t kind == #binary and: [t text == aSymbol] ]
  startAt: i [ ^(input at: i) start ]
  startOfCurrent [ ^(input at: pos) start ]
  "ligne et fin du dernier jeton lu avant le jeton i"
  lineBefore: i [ ^i > 1 ifTrue: [(input at: i - 1) line] ifFalse: [1] ]
  endBefore: i [ ^i > 1 ifTrue: [(input at: i - 1) stop] ifFalse: [0] ]
  prevLine [ ^self lineBefore: pos ]
  prevEnd [ ^self endBefore: pos ]
  failWith: aString [
    | t |
    t := input at: (pos min: limit).
    ^StParseError new line: t line; signal: (t kind == #error ifTrue: [t text] ifFalse: [aString])
  ]
  pipeMessageFollows [
    | k |
    k := self kind.
    ^k == #ident or: [k == #keyword or: [k == #bar or: [k == #binary and: [(self isBin: #'==>') not]]]]
  ]
  "un « - » collé à un chiffre dans un tableau littéral (après un opérande : jeton binaire)"
  isNegativeNumberAt: i [
    | t |
    t := input at: i.
    ^t kind == #binary and: [t text == #- and: [t stop = (t start + 1) and: [t stop < src size and: [StScanner isDigit: (src basicAt: t stop + 1)]]]]
  ]

  "--- nœuds : créés comme StParser (ligne du dernier jeton lu, position de start à sa fin)"
  node: aNode from: start [ ^self node: aNode from: start upTo: pos ]
  node: aNode from: start upTo: e [ aNode line: (self lineBefore: e). aNode start: start stop: (self endBefore: e). ^aNode ]
  "nœud d'un seul jeton, créé avant de le lire"
  tokenNode: aNode at: i [ aNode line: (self lineBefore: i). aNode start: (input at: i) start stop: (input at: i) stop. ^aNode ]
  variable: t upTo: e [ ^self node: (StVariableNode named: t text) from: t start upTo: e ]
  literalValue: t [
    | k |
    k := t kind.
    (k == #int or: [k == #large or: [k == #float]]) ifTrue: [^t value].
    k == #char ifTrue: [^Character value: t value].
    ^t text
  ]
  pseudoLiteral: aSymbol [
    aSymbol == #true ifTrue: [^true].
    aSymbol == #false ifTrue: [^false].
    aSymbol == #nil ifTrue: [^nil].
    ^aSymbol
  ]
  joined: aToken with: tokens [
    | b |
    b := WriteStream on: (String new: 16).
    aToken isNil ifFalse: [b nextPutAll: aToken text].
    tokens do: [:t | b nextPutAll: t text].
    ^b contents asSymbol
  ]
  negative: n at: i [
    | x |
    x := StLiteralValueNode value: n value negated.
    self node: x from: (self startAt: i) upTo: i + 1.
    x start: (self startAt: i) stop: n stop.
    ^x
  ]
  unary: rcv messages: ms [
    | r |
    r := rcv.
    ms do: [:p | r := self node: (StMessageNode receiver: r selector: (p at: 1) text arguments: #()) from: r start upTo: (p at: 2)].
    ^r
  ]
  binary: rcv messages: ms [
    | r |
    r := rcv.
    ms do: [:p | | t |
      t := p at: 1.
      r := self node: (StMessageNode receiver: r selector: (t kind == #bar ifTrue: [#|] ifFalse: [t text]) arguments: {p at: 2}) from: r start upTo: (p at: 3)].
    ^r
  ]
  keyword: rcv parts: ps [
    | args |
    args := OrderedCollection new.
    ps do: [:p | args add: (p at: 2)].
    ^self node: (StMessageNode receiver: rcv selector: (self joined: nil with: (ps collect: [:p | p at: 1])) arguments: args)
      from: (rcv isNil ifTrue: [args first start] ifFalse: [rcv start])
  ]
  cascade: e messages: ms [
    | msgs rcv c |
    msgs := OrderedCollection with: e.
    msgs addAll: ms.
    rcv := e receiver.
    c := self node: (StCascadeNode messages: msgs) from: rcv start.
    msgs do: [:m | m receiver: rcv].
    rcv parent: c.
    ^c
  ]
  "le message (ou la cascade) envoyé à e dans le résultat r est écrit après ==> (StParser>>markPipe:on:)"
  markPipe: r on: e [
    | n |
    n := r.
    [n notNil] whileTrue: [
      (n isCascade and: [n receiver == e]) ifTrue: [n viaPipe: true. ^r].
      (n isMessage and: [n receiver == e]) ifTrue: [n viaPipe: true. ^r].
      n := (n isMessage or: [n isCascade]) ifTrue: [n isCascade ifTrue: [n messages first] ifFalse: [n receiver]] ifFalse: [nil]].
    ^r
  ]
  "#temps / #pragma mêlés -> séquence"
  sequence: parts statements: ss [
    | temps pragmas |
    temps := OrderedCollection new. pragmas := OrderedCollection new.
    parts do: [:p | (p at: 1) == #temps ifTrue: [temps addAll: (p at: 2)] ifFalse: [pragmas add: (p at: 2)]].
    ^(StSequenceNode temporaries: temps statements: ss) pragmas: pragmas; yourself
  ]
  pragmaKeyword: t items: items [
    | b vals |
    b := WriteStream on: (String new: 16).
    b nextPutAll: t text.
    vals := OrderedCollection new.
    items do: [:x | x isNil ifFalse: [x isArray ifTrue: [vals add: x first] ifFalse: [b nextPutAll: x]]].
    ^{b contents asSymbol. vals asArray}
  ]
  method: m parts: parts statements: ss start: ms stop: pe [
    | temps pragmas |
    temps := OrderedCollection new. pragmas := OrderedCollection new.
    parts do: [:p |
      (p at: 1) == #temps ifTrue: [temps addAll: (p at: 2)] ifFalse: [
        pragmas add: (p at: 2).
        ((p at: 2) isPrimitive and: [(p at: 2) arguments first ~= 0]) ifTrue: [m primitive: (p at: 2) arguments first]]].
    m pragmas: pragmas.
    m body: (StSequenceNode temporaries: temps statements: ss).
    m source: (self sliceFrom: ms to: pe).
    m start: ms stop: pe.
    ^m
  ]
  "forme Smalltalk-80 (sans crochets) : le source est gardé sous la forme GNU en-tête [ corps ]"
  bare: m header: ms body: bs [
    | hdr b |
    hdr := self sliceFrom: ms to: bs.
    [hdr notEmpty and: [StScanner isSpace: hdr last value]] whileTrue: [hdr := hdr copyFrom: 1 to: hdr size - 1].
    b := WriteStream on: (String new: 64).
    b nextPutAll: hdr; nextPutAll: ' ['; nextPut: (Character value: 10); nextPutAll: '  ';
      nextPutAll: (self sliceFrom: bs to: m stop); nextPut: (Character value: 10); nextPutAll: ']'.
    m source: b contents.
    ^m
  ]
  sliceFrom: a to: b [ ^(StParser new init: src; yourself) sliceFrom: a to: b ]
  doIt: e from: s [
    | it |
    it := self node: (StDoItNode expression: e) from: s.
    keepSource ifTrue: [it source: (self sliceFrom: s to: self prevEnd)].
    ^it
  ]
  eval: it from: s [ keepSource ifTrue: [it source: (self sliceFrom: s to: self prevEnd)]. ^it ]
  headName: e [ ^e isVariable ifTrue: [e name] ifFalse: [nil] ]
  isSubclassDeclaration: e [
    ^e isMessage and: [e selector == #subclass: and: [(self headName: e receiver) notNil and: [(self headName: e arguments first) notNil]]]
  ]
  isClassExtend: e [
    ^e isMessage and: [e selector == #extend and: [e receiver isMessage and: [e receiver selector == #class and: [(self headName: e receiver receiver) notNil]]]]
  ]
  namesOf: first with: ns [ ^((OrderedCollection with: first) addAll: ns; yourself) collect: [:v | v name] ]
  classVariable: t value: e from: ms source: st [
    | cv |
    cv := self node: (StClassVariableNode name: t text value: e) from: ms.
    keepSource ifTrue: [cv source: (self sliceFrom: st to: self prevEnd)].
    ^cv
  ]
  classNamed: cn superclass: sn kind: k items: xs line: ln from: start [
    | items pragmas c |
    items := OrderedCollection new. pragmas := OrderedCollection new.
    xs do: [:x | x isNil ifFalse: [(x at: 1) == #item ifTrue: [items add: (x at: 2)] ifFalse: [pragmas add: (x at: 2)]]].
    c := StClassNode name: cn superclassName: sn kind: k items: items.
    c pragmas: pragmas.
    c line: ln.
    c start: start stop: self prevEnd.
    ^c
  ]
]

Eval [ StGrammar compileGrammar ]

TestCase subclass: StGrammarTest [
  same: src kind: k [
    ^#(0 1 3) allSatisfy: [:f | (StGrammar dump: src kind: k flags: f) = (StParser dump: src kind: k flags: f)]
  ]
  check: sources kind: k [
    | bad |
    bad := sources reject: [:s | self same: s kind: k].
    (self expect: bad asArray) to equal: #()
  ]
  deep: open close: close n: n [ | s | s := WriteStream on: String new. n timesRepeat: [s nextPutAll: open]. s nextPutAll: '1'. n timesRepeat: [s nextPutAll: close]. ^s contents ]
  nl [ ^String with: (Character value: 10) ]
  "les cas de tests/stl/38-stparser.st"
  testPrograms [
    <timeout: 60000>
    | nl |
    nl := self nl.
    self check: {
      'x := 3 + 4. y foo; bar: 1; + 2'. 'a := b := c foo'. '^ 3 + 4'. '. . x. ! y !'.
      'Object subclass: Foo [ | a b | foo [ ^a ] + x [ ^x ] Foo class >> new [ ^super new ] X := 3. <comment: ''x''> | y [ ^y ] < z [ ^z ] Foo >> qux [ ] ]'.
      'Eval [ | t | t := #(1 -1 a: b:c: true #(x) #[1 2] - -2 foo:bar: baz). ^t ]'.
      'x ==> foo: 1 ==> bar; baz'. 'a b c ==> d e: f ==> + g'. 'x foo ==> bar; baz: 1; - 2'.
      'Foo extend [ bar: x baz: y [ <primitive: 12> | q | | r | ^{x. y} ] ]'. 'Foo class extend [ x [ ] ]'.
      'a := [:x :y | | z | z := x. y]. [] value. [:x | ] value: 1. [ | t | ] value'.
      'Object subclass: Bar [', nl, '    foo [', nl, '        ^1', nl, '    ]', nl, '    Bar class >> baz: x [', nl, '      ^x', nl, '      ]', nl, ']'.
      'Smalltalk at: #Zork put: 3', nl, '.', nl, 'Eval [', nl, '  Zork printNl', nl, ']', nl, '"fin"'.
      'Object subclass: Baz [', nl, '  X := 1 +', nl, '    2.', nl, '  Y := {1. 2}.', nl, ']'.
      'Object subclass: P [ <primitive: 3> <shape: #word> <typed> x [ <returns: ''Integer''> <arg: #a type: #(1 $a)> ^1 ] ]'.
      '1 + '. 'x foo: '. '[:x x]'. '#(1 2'. '''abc'. '{1 2}'. 'Object subclass: #Foo [ ]'. 'Foo extend [ bar ]'.
      'Foo extend [ a := 1 ]'. '^ 3 [ ]'. 'a ; b'. 'x ==> '. 'x ==> ==> y'. 'x foo; ==> y'. 'x foo; | y'.
      'Foo extend [ <primitive: x> ]'. 'Foo extend [ foo [ <primitive: x> ] ]'. 'Foo extend [ foo [ <bar baz> ] ]'.
      'Foo extend [ foo [ <bar: 1 ] ]'. 'Foo extend [ foo [ < ] ]'. 'Foo extend [ class foo [ ] ]'. 'Foo extend [ Foo class foo ]'.
      'Foo extend [ Foo 3 ]'. 'Foo class extend [ | x | ]'. 'x := 16rG'. 'x := $'. 'a b: c d: [ :1 ]'. '[:x | | y ]'.
      'x foo: 1 bar'. '#(1 2 ]'. '#[1 256]'. '#[1 a]'. '{1. 2'. '(1 + 2'. 'Eval [ 1 '. 'Eval [ | a | ^a ] ]'.
      self deep: '(' close: ')' n: 99. self deep: '(' close: ')' n: 100. self deep: '#(' close: ')' n: 100.
      self deep: '#(' close: ')' n: 101. self deep: '[' close: ']' n: 100. self deep: '{' close: '}' n: 101} kind: 0
  ]
  testMethodsAndDoIts [
    | nl |
    nl := self nl.
    self check: {'foo: a [ ^a ]'. 'foo: a ^a + 1'. '+ x [ ^x ]'. 'foo'. 'foo [ ^1 ] x'. '| x [ ^x ]'.
      'foo: a bar: b', nl, '    "commentaire"', nl, '    | t |', nl, '    t := a.', nl, '    ^t', nl, nl.
      '  at: i', nl, '    ^i   '. 'foo: [ ]'. 'foo: a [ '. '3 [ ]'. 'foo [ <primitive: 7> ]'. ''} kind: 1.
    self check: {'| a | a := 3. a'. '^1'. ''. '| a | | b |'. 'x := 1. ^x. y'. '1 +'. '<foo: 1> | t | t'. '<primitive: 1> 3'} kind: 2
  ]
  "un fichier du noyau entier, et les sources de ses méthodes"
  testKernelSample [
    <timeout: 120000>
    self check: {World kernelSource: '84-types.st'} kind: 0.
    self check: ((TypeGrammar selectors asArray collect: [:s | (TypeGrammar compiledMethodAt: s) source]) reject: [:x | x isNil]) kind: 1
  ]
  testErrorsAreParseErrors [
    (self expect: ([StGrammar parseProgram: 'x := 1.' , self nl , 'y := (2'] on: StParseError do: [:e | {e line. e messageText}]))
      to equal: #(2 ''')'' expected').
    (self expect: (StGrammar parseMethod: 'foo: a ^a') selector) to equal: #foo:
  ]
]
