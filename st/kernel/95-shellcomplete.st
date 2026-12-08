"Complétion de la ligne du shell (Tab), commune au REPL (LineEditor) et au shell du bureau (ShellTool) :
 rien n'est évalué, la ligne est seulement découpée en jetons jusqu'au curseur.

 - dans une chaîne ('src/ma|) : chemins (relatifs au répertoire du processus, ~ développé ;
   répertoires suivis de /, noms cachés si le début commence par . ; apostrophes doublées) ;
 - commandes du REPL (:lo| -> :load) et chemin après :load ;
 - après un receveur (nom d'une globale ou variable de la session, littéral, bloc, tableau, étape
   de pipe ==>) : messages compris par sa classe (et ses superclasses ; prim… seulement si le début
   commence par prim) ; un mot-clé est complété avec son espace, et la suite d'un message à
   mots-clés commencé (cp from: 'a' t| -> to:) ;
 - sinon : noms des globales (commandes, classes, variables de la session) et nil true false.

 ShellCompleter complete: ligne cursor: n -> ShellCompletion (ou nil : rien à compléter) ;
 ShellCompletion>>applyTo: ligne -> #(ligne curseur) ou nil (rien à insérer : montrer labels)."

Object subclass: ShellCompletion [
  | start stop word candidates inserts labels |
  "start, stop : octets (à partir de 0) du texte remplacé ; candidates : Associations insertion -> libellé"
  ShellCompletion class >> start: s stop: e word: w candidates: c [ ^self basicNew setStart: s stop: e word: w candidates: c ]
  setStart: s stop: e word: w candidates: c [ start := s. stop := e. word := w. candidates := c ]
  start [ ^start ] stop [ ^stop ] word [ ^word ]
  candidates [ ^candidates ]
  isEmpty [ ^candidates isEmpty ]
  isUnique [ ^self inserts size = 1 ]
  "insertions distinctes, dans l'ordre"
  inserts [
    | seen r |
    inserts isNil ifFalse: [^inserts].
    seen := Set new. r := OrderedCollection new.
    candidates do: [:a | (seen includes: a key) ifFalse: [seen add: a key. r add: a key]].
    ^inserts := r asArray
  ]
  "libellés distincts, triés (pour une liste)"
  labels [
    | seen r |
    labels isNil ifFalse: [^labels].
    seen := Set new. r := OrderedCollection new.
    candidates do: [:a | (seen includes: a value) ifFalse: [seen add: a value. r add: a value]].
    ^labels := r asArray sort; yourself
  ]
  commonPrefix [
    | p |
    p := self inserts first.
    inserts do: [:s | | n |
      n := 0.
      [n < p size and: [n < s size and: [(p at: n + 1) = (s at: n + 1)]]] whileTrue: [n := n + 1].
      p := p copyFrom: 1 to: n].
    ^p
  ]
  "ligne où le texte remplacé devient anInsert : #(ligne curseur)"
  replace: line with: anInsert [
    ^{(line copyFrom: 1 to: start) , anInsert , (line copyFrom: stop + 1 to: line size). start + anInsert size}
  ]
  "un candidat : il est inséré ; plusieurs : leur début commun s'il allonge le mot ; sinon nil"
  applyTo: line [
    | p |
    candidates isEmpty ifTrue: [^nil].
    self isUnique ifTrue: [^self replace: line with: self inserts first].
    p := self commonPrefix.
    p size > word size ifTrue: [^self replace: line with: p].
    ^nil
  ]
  "insertion du candidat de ce libellé"
  insertFor: aLabel [ candidates do: [:a | a value = aLabel ifTrue: [^a key]]. ^nil ]
]

Object subclass: ShellCompleter [
  | commands maxPaths directory |
  ShellCompleter class >> new [ ^self basicNew init ]
  "au plus autant de candidats listés"
  ShellCompleter class >> maxListed [ ^60 ]
  ShellCompleter class >> complete: line cursor: n [ ^self new complete: line cursor: n ]
  "commandes du REPL"
  ShellCompleter class >> replCommands [ ^#(':help' ':quit' ':clear' ':history' ':keys' ':load' ':gui') ]
  init [ commands := ShellCompleter replCommands. maxPaths := 500 ]
  commands: anArray [ commands := anArray ]
  "répertoire des chemins relatifs (nil : celui du processus)"
  directory: aPath [ directory := aPath ]
  resolve: p [
    (directory isNil or: [p notEmpty and: [(p at: 1) = $/ or: [(p at: 1) = $~]]]) ifTrue: [^Fs absolute: p].
    ^Fs absolute: directory , '/' , p
  ]

  complete: line cursor: n [
    | text |
    text := line copyFrom: 1 to: n.
    (commands notEmpty and: [text notEmpty and: [(text at: 1) = $:]]) ifTrue: [^self commandCompletion: text].
    ^self shellCompletion: text ifNone: [self codeCompletion: text]
  ]

  "--- commandes !…! (ShellSyntax) : dans une commande ouverte, le premier mot est un programme du
   PATH, les suivants des chemins (sans apostrophes) ; dans une interpolation @{…}, du Smalltalk"
  shellCompletion: text ifNone: aBlock [
    | open start rest ws word c |
    open := ShellSyntax openAtEnd: text.
    open isNil ifTrue: [^aBlock value].
    start := open at: 2.
    (open at: 1) == #interp ifTrue: [
      c := self codeCompletion: (text copyFrom: start to: text size).
      c isNil ifTrue: [^nil].
      ^ShellCompletion start: c start + start - 1 stop: c stop + start - 1 word: c word candidates: c candidates].
    rest := text copyFrom: start + 1 to: text size.
    ws := rest size.
    [ws > 0 and: [(rest at: ws) isSeparator not]] whileTrue: [ws := ws - 1].
    word := rest copyFrom: ws + 1 to: rest size.
    ((rest copyFrom: 1 to: ws) allSatisfy: [:ch | ch isSeparator]) ifTrue: [
      ^self programCompletion: word start: start + ws stop: text size].
    c := self pathCompletion: word start: start + ws stop: text size quoted: false.
    ^ShellCompletion start: c start stop: c stop word: c word
      candidates: (c candidates collect: [:a | (self shellWord: a key) -> a value])
  ]
  "chemin inséré dans une commande : tel quel, ou en interpolation s'il contient ce que la
   commande découperait ou interpréterait (blanc, apostrophe, !, @, \)"
  shellWord: p [
    (p anySatisfy: [:ch | ch isSeparator or: ['''!@\' includes: ch]]) ifFalse: [^p].
    ^'@{''' , (self quote: p) , '''}'
  ]
  "programmes du PATH qui commencent par word (au plus maxPaths)"
  programCompletion: word start: s stop: e [
    | path r seen dirs from |
    (word includes: $/) ifTrue: [^self pathCompletion: word start: s stop: e quoted: false].
    path := Fs getenv: 'PATH'.
    r := OrderedCollection new. seen := Set new. dirs := OrderedCollection new.
    path isNil ifFalse: [
      from := 1.
      1 to: path size + 1 do: [:i |
        (i > path size or: [(path at: i) = $:]) ifTrue: [
          dirs add: (i = from ifTrue: ['.'] ifFalse: [path copyFrom: from to: i - 1]).
          from := i + 1]].
      dirs do: [:d |
        ([Fs names: (self resolve: d)] on: Error do: [:x | #()]) do: [:nm |
          (r size < maxPaths and: [(nm startsWith: word) and: [(seen includes: nm) not]]) ifTrue: [
            seen add: nm.
            r add: nm -> nm]]]].
    ^ShellCompletion start: s stop: e word: word candidates: r asArray
  ]

  "--- :commandes"
  commandCompletion: text [
    | sp |
    sp := text indexOf: $ .
    sp = 0 ifTrue: [
      ^ShellCompletion start: 0 stop: text size word: text
        candidates: ((commands select: [:c | c startsWith: text]) collect: [:c | c -> c])].
    (text copyFrom: 1 to: sp - 1) = ':load' ifFalse: [^nil].
    [sp < text size and: [(text at: sp + 1) = $ ]] whileTrue: [sp := sp + 1].
    ^self pathCompletion: (text copyFrom: sp + 1 to: text size) start: sp stop: text size quoted: false
  ]

  "--- chemins"
  pathCompletion: p start: s stop: e quoted: quoted [
    | slash dirPart base dir names r |
    slash := 0.
    p doWithIndex: [:c :i | c = $/ ifTrue: [slash := i]].
    dirPart := p copyFrom: 1 to: slash.
    base := p copyFrom: slash + 1 to: p size.
    dir := dirPart isEmpty ifTrue: ['.'] ifFalse: [dirPart].
    names := [Fs names: (self resolve: dir)] on: Error do: [:e | #()].
    r := OrderedCollection new.
    names do: [:nm |
      (r size < maxPaths and: [(nm startsWith: base) and: [(nm startsWith: '.') not or: [base startsWith: '.']]]) ifTrue: [| full |
        full := dirPart , nm.
        ([Fs isDirectory: (self resolve: full)] on: Error do: [:e | false]) ifTrue: [full := full , '/'].
        r add: (quoted ifTrue: [self quote: full] ifFalse: [full]) -> (full copyFrom: slash + 1 to: full size)]].
    ^ShellCompletion start: s stop: e word: (quoted ifTrue: [self quote: p] ifFalse: [p]) candidates: r asArray
  ]
  quote: s [
    | w |
    (s includes: $') ifFalse: [^s].
    w := WriteStream on: String new.
    s do: [:c | c = $' ifTrue: [w nextPut: $']. w nextPut: c].
    ^w contents
  ]

  "--- code"
  isWordChar: c [ ^c isLetter or: [c isDigit or: [c = $_]] ]
  codeCompletion: text [
    | scan ws word tokens |
    scan := ShellLineScanner new scan: text.
    scan inComment ifTrue: [^nil].
    scan stringStart notNil ifTrue: [
      ^self pathCompletion: scan stringText start: scan stringStart stop: text size quoted: true].
    ws := text size.
    [ws > 0 and: [self isWordChar: (text at: ws)]] whileTrue: [ws := ws - 1].
    word := text copyFrom: ws + 1 to: text size.
    (word notEmpty and: [(word at: 1) isDigit]) ifTrue: [^nil].
    (ws > 0 and: [(text at: ws) = $$ or: [(text at: ws) = $#]]) ifTrue: [^nil].
    tokens := (ShellLineScanner new scan: (text copyFrom: 1 to: ws)) tokens.
    ^self completeWord: word at: ws after: tokens
  ]
  "jetons de l'instruction en cours avant le mot : #(genre valeur)"
  completeWord: word at: ws after: tokens [
    | last kinds cls i kws |
    tokens isEmpty ifTrue: [^self names: word at: ws].
    last := tokens last.
    kinds := #(#keyword #binary #assign).
    (kinds includes: (last at: 1)) ifTrue: [^self names: word at: ws].
    cls := self classOf: tokens first.
    i := 2.
    [i <= tokens size and: [((tokens at: i) at: 1) == #name]] whileTrue: [cls := nil. i := i + 1].
    kws := WriteStream on: String new.
    i <= tokens size ifTrue: [
      ((tokens at: i) at: 1) == #binary ifTrue: [cls := nil].
      i to: tokens size do: [:k | ((tokens at: k) at: 1) == #keyword ifTrue: [kws nextPutAll: ((tokens at: k) at: 2)]]].
    cls isNil ifTrue: [^nil].
    ^self selectorsOf: cls after: kws contents word: word at: ws unary: i > tokens size
  ]
  names: word at: ws [
    | r seen |
    word isEmpty ifTrue: [^nil].
    r := OrderedCollection new.
    seen := Set new.
    #('nil' 'true' 'false') , Smalltalk globalNames asArray do: [:n | | s |
      s := n asString.
      ((s startsWith: word) and: [(seen includes: s) not]) ifTrue: [seen add: s. r add: s -> s]].
    ^ShellCompletion start: ws stop: ws + word size word: word candidates: r asArray
  ]
  "classe de la valeur désignée par un jeton, ou nil si on ne la connaît pas sans évaluer"
  classOf: tok [
    | k v |
    k := tok at: 1. v := tok at: 2.
    k == #literal ifTrue: [^v].
    k == #pipe ifTrue: [^Object].
    k == #group ifTrue: [v = $[ ifTrue: [^BlockClosure]. v = ${ ifTrue: [^Array]. ^nil].
    k == #name ifFalse: [^nil].
    v = 'nil' ifTrue: [^UndefinedObject].
    v = 'true' ifTrue: [^True].
    v = 'false' ifTrue: [^False].
    (#('self' 'super' 'thisContext') includes: v) ifTrue: [^nil].
    (v isEmpty or: [(Smalltalk includesKey: v asSymbol) not]) ifTrue: [^nil].
    ^(Smalltalk at: v asSymbol) class
  ]
  allSelectorsOf: aClass [
    | r c |
    r := Set new.
    c := aClass.
    [c notNil] whileTrue: [c selectorsAndMethodsDo: [:s :m | r add: s]. c := c superclass].
    ^r
  ]
  "messages commencés par kws , word : la partie suivante (jusqu'à son deux-points et une espace)"
  selectorsOf: aClass after: kws word: word at: ws unary: unaryAllowed [
    | prefix r |
    prefix := kws , word.
    r := OrderedCollection new.
    (self allSelectorsOf: aClass) do: [:sel | | s rest j part |
      s := sel asString.
      ((s startsWith: prefix) and: [s size > kws size and: [(self isWordChar: (s at: 1))
          and: [(s startsWith: 'prim') not or: [word startsWith: 'prim']]]]) ifTrue: [
        rest := s copyFrom: kws size + 1 to: s size.
        j := rest indexOf: $:.
        part := j = 0 ifTrue: [rest] ifFalse: [(rest copyFrom: 1 to: j) , ' '].
        (j > 0 or: [unaryAllowed and: [kws isEmpty]]) ifTrue: [r add: part -> s]]].
    ^ShellCompletion start: ws stop: ws + word size word: word candidates: r asArray
  ]
]

"Découpage d'un début de ligne en jetons de l'instruction en cours, au niveau d'imbrication du
 curseur (les groupes fermés deviennent un jeton #group) ; chaîne ou commentaire non fermés notés"
Object subclass: ShellLineScanner [
  | text pos stack openers stringStart stringText inComment temps |
  tokens [ ^stack last asArray ]
  stringStart [ ^stringStart ]
  stringText [ ^stringText ]
  inComment [ ^inComment == true ]
  current [ ^stack last ]
  add: kind value: v [ self current add: {kind. v} ]
  reset [ self current removeAll ]
  peek: k [ ^pos + k <= text size ifTrue: [text at: pos + k] ifFalse: [nil] ]
  scan: aString [
    | c |
    text := aString. pos := 1.
    stack := OrderedCollection with: OrderedCollection new.
    openers := OrderedCollection new.
    [pos <= text size] whileTrue: [
      c := text at: pos.
      c isSeparator ifTrue: [pos := pos + 1] ifFalse: [
      c = $" ifTrue: [self skipComment] ifFalse: [
      c = $' ifTrue: [self scanString] ifFalse: [
      (c isLetter or: [c = $_]) ifTrue: [self scanName] ifFalse: [
      c isDigit ifTrue: [self scanNumber] ifFalse: [
      c = $$ ifTrue: [pos := pos + 2. self add: #literal value: Character] ifFalse: [
      c = $# ifTrue: [self scanHash] ifFalse: [
      ('([{' includes: c) ifTrue: [stack add: OrderedCollection new. openers add: c. temps := false. pos := pos + 1] ifFalse: [
      (')]}' includes: c) ifTrue: [self close: c] ifFalse: [
      self scanOther: c]]]]]]]]]].
    ^self
  ]
  skipComment [
    | i |
    i := text indexOf: $" startingAt: pos + 1.
    i = 0 ifTrue: [inComment := true. pos := text size + 1] ifFalse: [pos := i + 1]
  ]
  scanString [
    | w |
    w := WriteStream on: String new.
    stringStart := pos.
    pos := pos + 1.
    [pos <= text size] whileTrue: [
      (text at: pos) = $'
        ifTrue: [
          (self peek: 1) = $'
            ifTrue: [w nextPut: $'. pos := pos + 2]
            ifFalse: [pos := pos + 1. stringStart := nil. ^self add: #literal value: String]]
        ifFalse: [w nextPut: (text at: pos). pos := pos + 1]].
    stringText := w contents
  ]
  scanName [
    | s |
    s := pos.
    [pos <= text size and: [(text at: pos) isLetter or: [(text at: pos) isDigit or: [(text at: pos) = $_]]]] whileTrue: [pos := pos + 1].
    ((self peek: 0) = $: and: [(self peek: 1) ~= $=]) ifTrue: [
      pos := pos + 1.
      ^self add: #keyword value: (text copyFrom: s to: pos - 1)].
    "temporaires | a b | : sautés"
    temps == true ifTrue: [^self].
    self add: #name value: (text copyFrom: s to: pos - 1)
  ]
  scanNumber [
    | float |
    float := false.
    [pos <= text size and: [(text at: pos) isDigit or: [(text at: pos) isLetter
        or: [(text at: pos) = $. and: [(self peek: 1) notNil and: [(self peek: 1) isDigit]]]]]] whileTrue: [
      (text at: pos) = $. ifTrue: [float := true].
      pos := pos + 1].
    self add: #literal value: (float ifTrue: [Float] ifFalse: [SmallInteger])
  ]
  scanHash [
    | depth |
    (self peek: 1) = $( ifTrue: [
      depth := 0.
      pos := pos + 1.
      [pos <= text size] whileTrue: [
        (text at: pos) = $( ifTrue: [depth := depth + 1].
        (text at: pos) = $) ifTrue: [depth := depth - 1. depth = 0 ifTrue: [pos := pos + 1. ^self add: #literal value: Array]].
        pos := pos + 1].
      ^self].
    pos := pos + 1.
    (self peek: 0) = $' ifTrue: [self scanString. stringStart isNil ifTrue: [self current removeLast. self add: #literal value: Symbol]. ^self].
    [pos <= text size and: [(text at: pos) isLetter or: [(text at: pos) isDigit or: [(text at: pos) = $_ or: [(text at: pos) = $:]]]]] whileTrue: [pos := pos + 1].
    self add: #literal value: Symbol
  ]
  close: c [
    | opener |
    pos := pos + 1.
    stack size > 1 ifFalse: [^self reset].
    opener := openers removeLast.
    stack removeLast.
    self add: #group value: opener
  ]
  scanOther: c [
    | s op |
    c = $. ifTrue: [pos := pos + 1. ^self reset].
    c = $^ ifTrue: [pos := pos + 1. ^self reset].
    c = $; ifTrue: [| first |
      pos := pos + 1.
      first := self current isEmpty ifTrue: [nil] ifFalse: [self current first].
      self reset.
      first isNil ifFalse: [self current add: first].
      ^self].
    (c = $: and: [(self peek: 1) = $=]) ifTrue: [pos := pos + 2. self reset. ^self].
    (c = $: and: [(self peek: 1) notNil and: [(self peek: 1) isLetter]]) ifTrue: [
      "argument de bloc"
      pos := pos + 1.
      [pos <= text size and: [(text at: pos) isLetter or: [(text at: pos) isDigit]]] whileTrue: [pos := pos + 1].
      ^self current add: {#blockArg. nil}].
    c = $| ifTrue: [
      pos := pos + 1.
      (temps == true or: [self current allSatisfy: [:t | (t at: 1) == #blockArg]]) ifTrue: [
        temps == true ifTrue: [temps := false] ifFalse: [
          (self current anySatisfy: [:t | (t at: 1) == #blockArg]) ifFalse: [temps := true]].
        self reset.
        ^self].
      ^self add: #binary value: '|'].
    s := pos.
    [pos <= text size and: ['+-*/\<>=~@%&?,!|' includes: (text at: pos)]] whileTrue: [pos := pos + 1].
    pos = s ifTrue: [pos := pos + 1. ^self].
    op := text copyFrom: s to: pos - 1.
    op = '==>' ifTrue: [self reset. ^self add: #pipe value: nil].
    self add: #binary value: op
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Character Error False Float Fs Object OrderedCollection Set ShellSyntax
  SmallInteger Smalltalk String Symbol True UndefinedObject WriteStream"
