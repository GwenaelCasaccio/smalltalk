"Navigation dans le code depuis n'importe quel texte du bureau (éditeur, Workspace, Browser,
 débogueur, champs de saisie) : sur la sélection, sinon le mot sous le curseur —
 Ctrl-B navigateur de la classe (Foo, Foo class), Ctrl-M implementors du sélecteur,
 Ctrl-N senders. Ctrl-M n'est distinct d'Entrée qu'avec le protocole clavier kitty.
 Les recherches passent par l'environnement de l'application courante (codeEnvironment : celui du
 Browser, des miroirs d'une liste de méthodes) ; dans un vat, par défaut, un environnement en
 lecture seule que l'hôte a pris au chargement (la navigation marche, compiler y est refusé)."
TextView extend [
  codeDesktop [ | w | w := self enclosingWindow. ^w isNil ifTrue: [nil] ifFalse: [w desktop] ]
  codeNavigation: c [
    | d t |
    d := self codeDesktop.
    d isNil ifTrue: [^false].
    t := self wordOrSelection.
    t isEmpty ifTrue: [d message: 'Rien sous le curseur'. ^true].
    c = 98 ifTrue: [CodeNavigation browseClass: t in: d. ^true].
    c = 109 ifTrue: [CodeNavigation implementorsOf: t in: d. ^true].
    c = 110 ifTrue: [CodeNavigation sendersOf: t in: d. ^true].
    ^false
  ]
]

Object subclass: CodeNavigation [
  ReadOnly := nil.
  "environnement en lecture seule pour le code placé dans un vat (pris dans l'hôte au chargement)"
  CodeNavigation class >> initCapability [ Capability system isNil ifFalse: [ReadOnly := LiveEnvironment readOnly] ]
  "environnement par défaut du processus courant : le système vivant dans l'hôte, la lecture seule
   dans un vat"
  CodeNavigation class >> defaultEnvironment [
    ^Processor activeProcess vat isNil ifTrue: [LiveEnvironment default] ifFalse: [ReadOnly]
  ]
  "environnement des recherches : celui de l'application courante, sinon celui par défaut"
  CodeNavigation class >> environment [
    | app |
    app := Application current.
    ^app isNil ifTrue: [self defaultEnvironment] ifFalse: [app codeEnvironment]
  ]
  "miroir de la classe (ou métaclasse : 'Foo class') nommée par aString dans anEnvironment, ou nil"
  CodeNavigation class >> classNamed: aString in: anEnvironment [
    | parts m |
    parts := aString substrings.
    (parts isEmpty or: [parts size > 2]) ifTrue: [^nil].
    (parts size = 2 and: [(parts at: 2) ~= 'class']) ifTrue: [^nil].
    m := anEnvironment classNamed: parts first.
    m isNil ifTrue: [^nil].
    ^parts size = 2 ifTrue: [m classSide] ifFalse: [m]
  ]
  "classe (ou métaclasse) nommée par aString, ou nil"
  CodeNavigation class >> classNamed: aString [
    | m |
    m := self classNamed: aString in: self environment.
    ^(m isNil or: [(m respondsTo: #reflectee) not]) ifTrue: [nil] ifFalse: [m reflectee]
  ]
  "sélecteur désigné par aString : écrit tel quel (#at:put:, at:put:, foo, +), ou celui du message
   le plus externe d'une expression (a at: 1 put: 100 → at:put: ; at: 1 put: 100 sans receveur
   aussi ; a foo bar → bar), ou nil"
  CodeNavigation class >> selectorFrom: aString [
    | s sel |
    s := aString trimSeparators.
    (s notEmpty and: [s first = $#]) ifTrue: [s := s copyFrom: 2 to: s size].
    s isEmpty ifTrue: [^nil].
    (self isSelectorText: s) ifTrue: [^s asSymbol].
    sel := self selectorOfExpression: s.
    sel isNil ifTrue: [sel := self selectorOfExpression: 'x ' , s].
    sel isNil ifTrue: [sel := self keywordsIn: s].
    ^sel
  ]
  "un sélecteur écrit d'un seul tenant : mots-clés (at:put:), unaire (foo), binaire (+, ->)"
  CodeNavigation class >> isSelectorText: s [
    (s allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $_ or: [c = $:]]]]) ifTrue: [
      ^s first isLetter and: [(s includes: $:) not or: [s last = $:]]].
    ^s allSatisfy: [:c | '+-*/\<>=~@%|&?,' includes: c]
  ]
  "sélecteur du message le plus externe de la première instruction (après ^ et :=), ou nil"
  CodeNavigation class >> selectorOfExpression: s [
    | tree stmts n |
    tree := [StParser parseDoIt: s] on: Error do: [:e | ^nil].
    stmts := tree body statements.
    stmts isEmpty ifTrue: [^nil].
    n := stmts first.
    [(n isKindOf: StReturnNode) or: [n isKindOf: StAssignmentNode]] whileTrue: [n := n value].
    (n isKindOf: StCascadeNode) ifTrue: [n := n messages first].
    (n isKindOf: StMessageNode) ifTrue: [^n selector asSymbol].
    ^nil
  ]
  "repli (texte qui ne s'analyse pas) : les mots-clés au premier niveau, hors chaînes et commentaires"
  CodeNavigation class >> keywordsIn: s [
    | out depth i word c |
    out := WriteStream on: String new.
    depth := 0. i := 1. word := WriteStream on: String new.
    [i <= s size] whileTrue: [
      c := s at: i.
      (c = $' or: [c = $"]) ifTrue: [| q | q := c. i := i + 1. [i <= s size and: [(s at: i) ~= q]] whileTrue: [i := i + 1]].
      ('([{' includes: c) ifTrue: [depth := depth + 1].
      (')]}' includes: c) ifTrue: [depth := depth - 1].
      (c isLetter or: [c isDigit or: [c = $_]])
        ifTrue: [word nextPut: c]
        ifFalse: [
          (c = $: and: [depth = 0 and: [word contents notEmpty and: [(i < s size and: [(s at: i + 1) = $=]) not]]])
            ifTrue: [out nextPutAll: word contents; nextPut: $:].
          word := WriteStream on: String new].
      i := i + 1].
    ^out contents isEmpty ifTrue: [nil] ifFalse: [out contents asSymbol]
  ]
  CodeNavigation class >> browseClass: aString in: aDesktop [
    | c b |
    c := self classNamed: aString.
    c isNil ifTrue: [^aDesktop message: 'Pas une classe : ' , aString].
    "(le navigateur ouvert a son propre environnement : la classe, pas le miroir)"
    b := Browser openIn: aDesktop.
    b sync: [b selectClass: c].
    ^b
  ]
  CodeNavigation class >> implementorsOf: aString in: aDesktop [
    | sel ms |
    sel := self selectorFrom: aString.
    sel isNil ifTrue: [^aDesktop message: 'Pas un sélecteur : ' , aString].
    ms := self environment implementorsOf: sel.
    ms isEmpty ifTrue: [^aDesktop message: 'Aucun implementor de #' , sel].
    ^MethodList openIn: aDesktop title: 'Implementors de #' , sel , ' (' , ms size printString , ')' methods: ms
  ]
  CodeNavigation class >> sendersOf: aString in: aDesktop [
    | sel ms |
    sel := self selectorFrom: aString.
    sel isNil ifTrue: [^aDesktop message: 'Pas un sélecteur : ' , aString].
    ms := self environment sendersOf: sel.
    ms isEmpty ifTrue: [^aDesktop message: 'Aucun sender de #' , sel].
    ^MethodList openIn: aDesktop title: 'Senders de #' , sel , ' (' , ms size printString , ')' methods: ms
  ]
]

Eval [ CodeNavigation initCapability ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Browser Capability Error LiveEnvironment MethodList Object Processor StAssignmentNode
  StCascadeNode StMessageNode StParser StReturnNode String TextView WriteStream"
