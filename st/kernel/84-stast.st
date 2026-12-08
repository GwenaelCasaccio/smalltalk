"Compilateur Smalltalk écrit en Smalltalk, étape 2 : arbre syntaxique, à la manière du Refactoring
 Browser. Chaque nœud connaît son parent, sa position dans le source (start = premier octet,
 stop = octet suivant le dernier, à partir de 0) et sa ligne : celle que le parser du runtime lui
 donne (ligne du dernier jeton lu à sa création) ; le générateur de bytecodes s'en sert pour la
 table des lignes, elle doit donc être identique.
 Égalité (=) structurelle : genre, noms, valeurs et enfants ; ni positions, ni lignes, ni sources.
 Visiteur : StNodeVisitor (visitXxx: pour chaque genre ; par défaut, visite des enfants).
 Réécriture : formattedCode (StFormatter), qui se relit en un arbre égal.
 Oracle : lispDump / lispDumpWithLines (StLispDumper), au format de parse-dump du runtime."
Object subclass: StNode [
  | parent start stop line |
  parent [ ^parent ]
  parent: aNode [ parent := aNode ]
  start [ ^start ]
  stop [ ^stop ]
  start: a stop: b [ start := a. stop := b ]
  line [ ^line ]
  line: n [ line := n ]
  "source du nœud dans le texte analysé (nil sans positions)"
  sourceIn: aString [ ^(start isNil or: [stop isNil]) ifTrue: [nil] ifFalse: [aString copyFrom: start + 1 to: stop] ]
  children [ ^#() ]
  "le nœud et tous ses descendants, en profondeur d'abord"
  nodesDo: aBlock [ aBlock value: self. self children do: [:c | c nodesDo: aBlock] ]
  allNodes [ | r | r := OrderedCollection new. self nodesDo: [:n | r add: n]. ^r ]
  "premier nœud ancêtre (lui-même compris) qui répond vrai au bloc, ou nil"
  ancestorSatisfying: aBlock [ | n | n := self. [n isNil or: [aBlock value: n]] whileFalse: [n := n parent]. ^n ]
  methodNode [ ^self ancestorSatisfying: [:n | n isMethod] ]
  acceptVisitor: aVisitor [ ^aVisitor visitNode: self ]
  adopt: aNode [ aNode isNil ifFalse: [aNode parent: self]. ^aNode ]
  adoptAll: aCollection [ aCollection do: [:n | self adopt: n]. ^aCollection ]
  isMethod [ ^false ]
  isSequence [ ^false ]
  isMessage [ ^false ]
  isCascade [ ^false ]
  isBlock [ ^false ]
  isVariable [ ^false ]
  isLiteral [ ^false ]
  isLiteralArray [ ^false ]
  isAssignment [ ^false ]
  isReturn [ ^false ]
  isBrace [ ^false ]
  isValue [ ^false ]
  "égalité structurelle"
  = other [ ^self class == other class and: [self equalFields: other] ]
  equalFields: other [ ^true ]
  hash [ ^self class hash ]
  formattedCode [ ^StFormatter format: self ]
  printOn: aStream [ aStream nextPutAll: self class name; nextPutAll: '('; nextPutAll: self formattedCode; nextPutAll: ')' ]
  lispDump [ ^StLispDumper dump: self lines: false ]
  lispDumpWithLines [ ^StLispDumper dump: self lines: true ]
]

"--- expressions"
StNode subclass: StValueNode [
  isValue [ ^true ]
]

StValueNode subclass: StVariableNode [
  | name |
  StVariableNode class >> named: aSymbol [ ^self new setName: aSymbol ]
  setName: aSymbol [ name := aSymbol ]
  name [ ^name ]
  isVariable [ ^true ]
  isSelf [ ^name == #self ]
  isSuper [ ^name == #super ]
  isPseudo [ ^#(#self #super #nil #true #false #thisContext) includes: name ]
  equalFields: other [ ^name == other name ]
  hash [ ^name hash ]
  acceptVisitor: aVisitor [ ^aVisitor visitVariableNode: self ]
]

"valeur littérale : entier, chaîne, symbole, caractère, ou true / false / nil dans un tableau littéral"
StValueNode subclass: StLiteralValueNode [
  | value |
  StLiteralValueNode class >> value: anObject [ ^self new setValue: anObject ]
  setValue: anObject [ value := anObject ]
  value [ ^value ]
  isLiteral [ ^true ]
  equalFields: other [ ^value class == other value class and: [value = other value] ]
  hash [ ^value hash ]
  acceptVisitor: aVisitor [ ^aVisitor visitLiteralValueNode: self ]
]

"#( … ) ou #[ … ] : contents = nœuds littéraux"
StValueNode subclass: StLiteralArrayNode [
  | contents isByteArray |
  "valeur du tableau (Array ou ByteArray ; tableaux imbriqués compris)"
  literalArrayValue [
    | a |
    isByteArray ifTrue: [a := ByteArray new: contents size. contents doWithIndex: [:n :i | a at: i put: n value]. ^a].
    ^contents collect: [:n | n isLiteralArray ifTrue: [n literalArrayValue] ifFalse: [n value]]
  ]
  StLiteralArrayNode class >> contents: nodes byteArray: aBoolean [ ^self new setContents: nodes byteArray: aBoolean ]
  setContents: nodes byteArray: aBoolean [ contents := self adoptAll: nodes asArray. isByteArray := aBoolean ]
  contents [ ^contents ]
  isByteArray [ ^isByteArray ]
  isLiteral [ ^true ]
  isLiteralArray [ ^true ]
  children [ ^contents ]
  equalFields: other [ ^isByteArray = other isByteArray and: [contents = other contents] ]
  acceptVisitor: aVisitor [ ^aVisitor visitLiteralArrayNode: self ]
]

StValueNode subclass: StAssignmentNode [
  | variable value |
  StAssignmentNode class >> variable: aVariableNode value: aNode [ ^self new setVariable: aVariableNode value: aNode ]
  setVariable: aVariableNode value: aNode [ variable := self adopt: aVariableNode. value := self adopt: aNode ]
  variable [ ^variable ]
  value [ ^value ]
  isAssignment [ ^true ]
  children [ ^{variable. value} ]
  equalFields: other [ ^variable = other variable and: [value = other value] ]
  acceptVisitor: aVisitor [ ^aVisitor visitAssignmentNode: self ]
]

"envoi : dans une cascade, receiver est le receveur commun (celui de la cascade) ; viaPipe :
 message écrit après ==> (envoyé à la valeur de tout ce qui précède)"
StValueNode subclass: StMessageNode [
  | receiver selector arguments viaPipe |
  StMessageNode class >> receiver: aNode selector: aSymbol arguments: nodes [
    ^self new setReceiver: aNode selector: aSymbol arguments: nodes
  ]
  setReceiver: aNode selector: aSymbol arguments: nodes [
    receiver := aNode isNil ifTrue: [nil] ifFalse: [self adopt: aNode].
    selector := aSymbol. arguments := self adoptAll: nodes asArray. viaPipe := false
  ]
  receiver [ ^receiver ]
  receiver: aNode [ receiver := aNode ]
  selector [ ^selector ]
  arguments [ ^arguments ]
  viaPipe [ ^viaPipe ]
  viaPipe: aBoolean [ viaPipe := aBoolean ]
  isMessage [ ^true ]
  "message d'une cascade (pas son receveur, dont le parent est aussi la cascade)"
  isCascaded [ ^parent notNil and: [parent isCascade and: [parent receiver ~~ self]] ]
  isUnary [ ^arguments isEmpty and: [selector first isLetter] ]
  isKeyword [ ^selector last = $: ]
  isBinary [ ^self isUnary not and: [self isKeyword not] ]
  isSuperSend [ ^receiver notNil and: [receiver isVariable and: [receiver isSuper]] ]
  "mots-clés du sélecteur (un seul pour un unaire ou un binaire)"
  keywords [
    | r k |
    self isKeyword ifFalse: [^{selector}].
    r := OrderedCollection new. k := WriteStream on: (String new: 8).
    selector do: [:c | k nextPut: c. c = $: ifTrue: [r add: k contents. k := WriteStream on: (String new: 8)]].
    ^r asArray
  ]
  "un message de cascade ne compare pas le receveur commun (il est comparé par la cascade)"
  children [ ^self isCascaded ifTrue: [arguments] ifFalse: [{receiver} , arguments] ]
  equalFields: other [
    selector == other selector ifFalse: [^false].
    arguments = other arguments ifFalse: [^false].
    viaPipe = other viaPipe ifFalse: [^false].
    self isCascaded = other isCascaded ifFalse: [^false].
    ^self isCascaded or: [receiver = other receiver]
  ]
  hash [ ^selector hash ]
  acceptVisitor: aVisitor [ ^aVisitor visitMessageNode: self ]
]

StValueNode subclass: StCascadeNode [
  | messages viaPipe |
  StCascadeNode class >> messages: msgs [ ^self new setMessages: msgs ]
  setMessages: msgs [ messages := self adoptAll: msgs asArray. viaPipe := false ]
  messages [ ^messages ]
  receiver [ ^messages first receiver ]
  viaPipe [ ^viaPipe ]
  viaPipe: aBoolean [ viaPipe := aBoolean ]
  isCascade [ ^true ]
  children [ ^{self receiver} , messages ]
  equalFields: other [ ^self receiver = other receiver and: [messages = other messages] ]
  acceptVisitor: aVisitor [ ^aVisitor visitCascadeNode: self ]
]

"{ a. b }"
StValueNode subclass: StBraceNode [
  | elements |
  StBraceNode class >> elements: nodes [ ^self new setElements: nodes ]
  setElements: nodes [ elements := self adoptAll: nodes asArray ]
  elements [ ^elements ]
  isBrace [ ^true ]
  children [ ^elements ]
  equalFields: other [ ^elements = other elements ]
  acceptVisitor: aVisitor [ ^aVisitor visitBraceNode: self ]
]

StValueNode subclass: StBlockNode [
  | arguments body |
  StBlockNode class >> arguments: vars body: aSequenceNode [ ^self new setArguments: vars body: aSequenceNode ]
  setArguments: vars body: aSequenceNode [ arguments := self adoptAll: vars asArray. body := self adopt: aSequenceNode ]
  arguments [ ^arguments ]
  argumentNames [ ^arguments collect: [:v | v name] ]
  body [ ^body ]
  temporaries [ ^body temporaries ]
  statements [ ^body statements ]
  isBlock [ ^true ]
  numArgs [ ^arguments size ]
  children [ ^arguments , {body} ]
  equalFields: other [ ^arguments = other arguments and: [body = other body] ]
  acceptVisitor: aVisitor [ ^aVisitor visitBlockNode: self ]
]

"--- instructions"
StNode subclass: StSequenceNode [
  | temporaries statements pragmas |
  StSequenceNode class >> temporaries: vars statements: nodes [ ^self new setTemporaries: vars statements: nodes ]
  setTemporaries: vars statements: nodes [ temporaries := self adoptAll: vars asArray. statements := self adoptAll: nodes asArray. pragmas := #() ]
  temporaries [ ^temporaries ]
  temporaryNames [ ^temporaries collect: [:v | v name] ]
  statements [ ^statements ]
  "pragmas écrits parmi les temporaires d'un bloc, d'un Eval ou d'un do-it (typage ; ceux d'une
   méthode sont ceux du StMethodNode)"
  pragmas [ ^pragmas ]
  pragmas: aCollection [ pragmas := self adoptAll: aCollection asArray ]
  isSequence [ ^true ]
  children [ ^pragmas , temporaries , statements ]
  equalFields: other [ ^temporaries = other temporaries and: [statements = other statements and: [pragmas = other pragmas]] ]
  acceptVisitor: aVisitor [ ^aVisitor visitSequenceNode: self ]
]

StNode subclass: StReturnNode [
  | value |
  StReturnNode class >> value: aNode [ ^self new setValue: aNode ]
  setValue: aNode [ value := self adopt: aNode ]
  value [ ^value ]
  isReturn [ ^true ]
  children [ ^{value} ]
  equalFields: other [ ^value = other value ]
  acceptVisitor: aVisitor [ ^aVisitor visitReturnNode: self ]
]

"<primitive: #smallIntegerBitAnd> ou autre pragma (arguments : littéraux)"
StNode subclass: StPragmaNode [
  | selector arguments |
  StPragmaNode class >> selector: aSymbol arguments: values [ ^self new setSelector: aSymbol arguments: values ]
  setSelector: aSymbol arguments: values [ selector := aSymbol. arguments := values asArray ]
  selector [ ^selector ]
  arguments [ ^arguments ]
  isPrimitive [ ^selector == #primitive: ]
  equalFields: other [ ^selector == other selector and: [arguments = other arguments] ]
  acceptVisitor: aVisitor [ ^aVisitor visitPragmaNode: self ]
]

"méthode : primitive = numéro (0 : aucune) ; source = texte gardé par le parser (forme GNU) ;
 classSide = méthode écrite Foo class >> sel dans un corps de classe"
StNode subclass: StMethodNode [
  | selector arguments body primitive pragmas source classSide |
  StMethodNode class >> selector: aSymbol arguments: vars body: aSequenceNode [
    ^self new setSelector: aSymbol arguments: vars body: aSequenceNode
  ]
  setSelector: aSymbol arguments: vars body: aSequenceNode [
    selector := aSymbol. arguments := self adoptAll: vars asArray. body := self adopt: aSequenceNode.
    primitive := 0. pragmas := #(). classSide := false
  ]
  selector [ ^selector ]
  arguments [ ^arguments ]
  argumentNames [ ^arguments collect: [:v | v name] ]
  body [ ^body ]
  body: aSequenceNode [ body := self adopt: aSequenceNode ]
  temporaries [ ^body temporaries ]
  statements [ ^body statements ]
  primitive [ ^primitive ]
  primitive: n [ primitive := n ]
  pragmas [ ^pragmas ]
  pragmas: aCollection [ pragmas := self adoptAll: aCollection asArray ]
  source [ ^source ]
  source: aString [ source := aString ]
  classSide [ ^classSide ]
  classSide: aBoolean [ classSide := aBoolean ]
  numArgs [ ^arguments size ]
  isMethod [ ^true ]
  children [ ^pragmas , arguments , {body} ]
  equalFields: other [
    ^selector == other selector and: [arguments = other arguments and: [body = other body
      and: [primitive = other primitive and: [classSide = other classSide and: [pragmas = other pragmas]]]]]
  ]
  hash [ ^selector hash ]
  acceptVisitor: aVisitor [ ^aVisitor visitMethodNode: self ]
]

"--- premier niveau d'un fichier (syntaxe de classes GNU)"
StNode subclass: StProgramNode [
  | items |
  StProgramNode class >> items: nodes [ ^self new setItems: nodes ]
  setItems: nodes [ items := self adoptAll: nodes asArray ]
  items [ ^items ]
  children [ ^items ]
  equalFields: other [ ^items = other items ]
  acceptVisitor: aVisitor [ ^aVisitor visitProgramNode: self ]
]

"Eval [ | t | instructions ] ; source : texte de l'élément (modèles)"
StNode subclass: StEvalNode [
  | body source |
  StEvalNode class >> body: aSequenceNode [ ^self new setBody: aSequenceNode ]
  setBody: aSequenceNode [ body := self adopt: aSequenceNode ]
  body [ ^body ]
  temporaries [ ^body temporaries ]
  statements [ ^body statements ]
  source [ ^source ]
  source: aString [ source := aString ]
  children [ ^{body} ]
  equalFields: other [ ^body = other body ]
  acceptVisitor: aVisitor [ ^aVisitor visitEvalNode: self ]
]

"instruction isolée du premier niveau (ou ^ expression)"
StNode subclass: StDoItNode [
  | expression source |
  StDoItNode class >> expression: aNode [ ^self new setExpression: aNode ]
  setExpression: aNode [ expression := self adopt: aNode ]
  expression [ ^expression ]
  source [ ^source ]
  source: aString [ source := aString ]
  children [ ^{expression} ]
  equalFields: other [ ^expression = other expression ]
  acceptVisitor: aVisitor [ ^aVisitor visitDoItNode: self ]
]

"Super subclass: Nom [ … ] (kind #define), Nom extend [ … ] (#extend), Nom class extend [ … ]
 (#classExtend) ; items : StInstanceVariablesNode, StClassVariableNode, StMethodNode"
StNode subclass: StClassNode [
  | superclassName name kind items pragmas |
  StClassNode class >> name: aSymbol superclassName: superName kind: aKind items: nodes [
    ^self new setName: aSymbol superclassName: superName kind: aKind items: nodes
  ]
  setName: aSymbol superclassName: superName kind: aKind items: nodes [
    name := aSymbol. superclassName := superName. kind := aKind. items := self adoptAll: nodes asArray. pragmas := #()
  ]
  "pragmas du corps de la classe (`<ivar: #a type: 'Integer'>`…), à part des éléments"
  pragmas [ ^pragmas ]
  pragmas: aCollection [ pragmas := self adoptAll: aCollection asArray ]
  "catégorie de <category: 'Nom'> dans le corps (comme le runtime : première chaîne), nil sinon"
  categoryPragma [
    pragmas do: [:p | | a |
      (p selector == #category: and: [p arguments size = 1]) ifTrue: [
        a := p arguments first.
        (a isString and: [a isSymbol not]) ifTrue: [^a]]].
    ^nil
  ]
  name [ ^name ]
  superclassName [ ^superclassName ]
  kind [ ^kind ]
  items [ ^items ]
  isDefinition [ ^kind == #define ]
  methods [ ^items select: [:i | i isMethod] ]
  instanceVariableNames [ | r | r := OrderedCollection new. items do: [:i | (i isKindOf: StInstanceVariablesNode) ifTrue: [r addAll: i names]]. ^r asArray ]
  classVariables [ ^items select: [:i | i isKindOf: StClassVariableNode] ]
  children [ ^pragmas , items ]
  equalFields: other [ ^name == other name and: [superclassName == other superclassName and: [kind == other kind and: [items = other items and: [pragmas = other pragmas]]]] ]
  acceptVisitor: aVisitor [ ^aVisitor visitClassNode: self ]
]

"| a b | dans un corps de classe"
StNode subclass: StInstanceVariablesNode [
  | names |
  StInstanceVariablesNode class >> names: symbols [ ^self new setNames: symbols ]
  setNames: symbols [ names := symbols asArray ]
  names [ ^names ]
  equalFields: other [ ^names = other names ]
  acceptVisitor: aVisitor [ ^aVisitor visitInstanceVariablesNode: self ]
]

"Nom := expression. dans un corps de classe ; source : texte de l'expression (modèles)"
StNode subclass: StClassVariableNode [
  | name value source |
  StClassVariableNode class >> name: aSymbol value: aNode [ ^self new setName: aSymbol value: aNode ]
  setName: aSymbol value: aNode [ name := aSymbol. value := self adopt: aNode ]
  name [ ^name ]
  value [ ^value ]
  source [ ^source ]
  source: aString [ source := aString ]
  children [ ^{value} ]
  equalFields: other [ ^name == other name and: [value = other value] ]
  acceptVisitor: aVisitor [ ^aVisitor visitClassVariableNode: self ]
]

"--- visiteurs"
Object subclass: StNodeVisitor [
  visit: aNode [ ^aNode acceptVisitor: self ]
  visitNode: aNode [ aNode children do: [:c | self visit: c]. ^aNode ]
  visitVariableNode: aNode [ ^self visitNode: aNode ]
  visitLiteralValueNode: aNode [ ^self visitNode: aNode ]
  visitLiteralArrayNode: aNode [ ^self visitNode: aNode ]
  visitAssignmentNode: aNode [ ^self visitNode: aNode ]
  visitMessageNode: aNode [ ^self visitNode: aNode ]
  visitCascadeNode: aNode [ ^self visitNode: aNode ]
  visitBraceNode: aNode [ ^self visitNode: aNode ]
  visitBlockNode: aNode [ ^self visitNode: aNode ]
  visitSequenceNode: aNode [ ^self visitNode: aNode ]
  visitReturnNode: aNode [ ^self visitNode: aNode ]
  visitPragmaNode: aNode [ ^self visitNode: aNode ]
  visitMethodNode: aNode [ ^self visitNode: aNode ]
  visitProgramNode: aNode [ ^self visitNode: aNode ]
  visitEvalNode: aNode [ ^self visitNode: aNode ]
  visitDoItNode: aNode [ ^self visitNode: aNode ]
  visitClassNode: aNode [ ^self visitNode: aNode ]
  visitInstanceVariablesNode: aNode [ ^self visitNode: aNode ]
  visitClassVariableNode: aNode [ ^self visitNode: aNode ]
]

"texte au format de parse-dump du runtime (st/62-parser.lisp) ; avec lines, chaque nœud est
 précédé de @ligne et les sources gardées suivent entre accolades (prim 236, drapeau 1)"
StNodeVisitor subclass: StLispDumper [
  | out lines |
  StLispDumper class >> dump: aNode lines: aBoolean [ ^self new setLines: aBoolean; dump: aNode ]
  setLines: aBoolean [ lines := aBoolean. out := WriteStream on: (String new: 256) ]
  dump: aNode [
    (aNode isKindOf: StProgramNode)
      ifTrue: [aNode items doWithIndex: [:it :i | i > 1 ifTrue: [out nextPut: (Character value: 10)]. self visit: it]]
      ifFalse: [self visit: aNode].
    ^out contents
  ]
  at: aNode [ lines ifTrue: [out nextPut: $@; print: aNode line; space] ]
  source: aString [ (lines and: [aString notNil]) ifTrue: [out nextPutAll: ' {'; nextPutAll: aString; nextPut: $}] ]
  list: nodes [ nodes do: [:n | out space. self visit: n] ]
  names: symbols [ symbols doWithIndex: [:s :i | i > 1 ifTrue: [out space]. out nextPutAll: s] ]
  visitVariableNode: aNode [ self at: aNode. out nextPutAll: aNode name ]
  visitLiteralValueNode: aNode [
    | v |
    self at: aNode.
    v := aNode value.
    v isSymbol ifTrue: [^out nextPut: $#; nextPutAll: v].
    v isString ifTrue: [^out nextPut: $'; nextPutAll: v; nextPut: $'].
    (v isKindOf: Character) ifTrue: [^out nextPut: $$; nextPut: v].
    (v isNil or: [v == true or: [v == false]]) ifTrue: [^out print: v].
    out print: v
  ]
  visitLiteralArrayNode: aNode [
    self at: aNode.
    aNode isByteArray
      ifTrue: [out nextPutAll: '#['. aNode contents do: [:n | out space; print: n value]. out nextPutAll: ' ]']
      ifFalse: [out nextPutAll: '#('. self list: aNode contents. out nextPutAll: ' )']
  ]
  visitBraceNode: aNode [ self at: aNode. out nextPutAll: '{'. self list: aNode elements. out nextPutAll: ' }' ]
  visitAssignmentNode: aNode [
    self at: aNode.
    out nextPutAll: '(:= '; nextPutAll: aNode variable name; space.
    self visit: aNode value.
    out nextPut: $)
  ]
  visitMessageNode: aNode [
    self at: aNode.
    out nextPut: $(; nextPutAll: aNode selector.
    aNode isCascaded ifFalse: [out space. self visit: aNode receiver].
    self list: aNode arguments.
    out nextPut: $)
  ]
  visitCascadeNode: aNode [
    self at: aNode.
    out nextPutAll: '(cascade '.
    self visit: aNode receiver.
    self list: aNode messages.
    out nextPut: $)
  ]
  visitBlockNode: aNode [
    self at: aNode.
    out nextPut: $[.
    self names: aNode argumentNames.
    out nextPutAll: ' | '.
    self names: aNode body temporaryNames.
    out nextPutAll: ' |'.
    self list: aNode body statements.
    out nextPutAll: ' ]'
  ]
  visitReturnNode: aNode [ self at: aNode. out nextPutAll: '(^ '. self visit: aNode value. out nextPut: $) ]
  visitMethodNode: aNode [
    self at: aNode.
    out nextPutAll: (aNode classSide ifTrue: ['(class-method '] ifFalse: ['(method ']); nextPutAll: aNode selector; nextPutAll: ' ('.
    self names: aNode argumentNames.
    out nextPutAll: ') ('.
    self names: aNode body temporaryNames.
    out nextPut: $).
    aNode primitive ~= 0 ifTrue: [out nextPutAll: ' prim '; print: aNode primitive].
    self list: aNode body statements.
    self source: aNode source.
    out nextPut: $)
  ]
  visitInstanceVariablesNode: aNode [ self at: aNode. out nextPutAll: '(ivars '. self names: aNode names. out nextPut: $) ]
  visitClassVariableNode: aNode [
    self at: aNode.
    out nextPutAll: '(cvar '; nextPutAll: aNode name; space.
    self visit: aNode value.
    self source: aNode source.
    out nextPut: $)
  ]
  visitClassNode: aNode [
    self at: aNode.
    out nextPutAll: '(class '; nextPutAll: aNode name.
    aNode superclassName isNil ifFalse: [out nextPutAll: ' < '; nextPutAll: aNode superclassName].
    aNode kind == #extend ifTrue: [out nextPutAll: ' extend'].
    aNode kind == #classExtend ifTrue: [out nextPutAll: ' class-extend'].
    self list: aNode items.
    out nextPut: $)
  ]
  visitEvalNode: aNode [
    self at: aNode.
    out nextPutAll: '(eval ('.
    self names: aNode body temporaryNames.
    out nextPut: $).
    self list: aNode body statements.
    self source: aNode source.
    out nextPut: $)
  ]
  visitDoItNode: aNode [
    self at: aNode.
    out nextPutAll: '(doit '.
    self visit: aNode expression.
    self source: aNode source.
    out nextPut: $)
  ]
]

"réécriture en texte Smalltalk (syntaxe GNU pour les classes) ; le texte se relit en un arbre
 égal (=). Indentation de deux espaces, une instruction par ligne dans les méthodes et les
 corps de classes ; les expressions sont parenthésées au besoin seulement."
StNodeVisitor subclass: StFormatter [
  | out indent |
  StFormatter class >> format: aNode [ ^self new setUp; format: aNode ]
  setUp [ out := WriteStream on: (String new: 256). indent := 0 ]
  format: aNode [ self visit: aNode. ^out contents ]
  newLine [ out nextPut: (Character value: 10). indent timesRepeat: [out nextPutAll: '  '] ]
  indented: aBlock [ indent := indent + 1. aBlock value. indent := indent - 1 ]
  "précédence d'un nœud dans une expression : 1 unaire ou primaire, 2 binaire, 3 mots-clés,
   4 cascade, pipe ou affectation"
  precedenceOf: aNode [
    aNode isMessage ifTrue: [
      aNode viaPipe ifTrue: [^4].
      aNode isUnary ifTrue: [^1].
      ^aNode isKeyword ifTrue: [3] ifFalse: [2]].
    aNode isCascade ifTrue: [^4].
    aNode isAssignment ifTrue: [^4].
    ^0
  ]
  "écrit aNode, entre parenthèses si sa précédence dépasse limit"
  visit: aNode max: limit [
    (self precedenceOf: aNode) > limit
      ifTrue: [out nextPut: $(. self visit: aNode. out nextPut: $)]
      ifFalse: [self visit: aNode]
  ]
  visitVariableNode: aNode [ out nextPutAll: aNode name ]
  literal: v [
    v isSymbol ifTrue: [^out nextPutAll: v symbolLiteral].
    v isString ifTrue: [^out nextPutAll: v quotedLiteral].
    (v isKindOf: Array) ifTrue: [out nextPut: $#. ^self arrayLiteral: v].
    out print: v
  ]
  "tableau littéral (argument d'un pragma) : symboles et tableaux imbriqués écrits avec leur #"
  arrayLiteral: v [
    out nextPut: $(.
    v doWithIndex: [:e :i | i > 1 ifTrue: [out space]. self literal: e].
    out nextPut: $)
  ]
  visitLiteralValueNode: aNode [ self literal: aNode value ]
  "élément d'un tableau littéral (sans # pour les symboles imbriqués, comme à la lecture)"
  arrayElement: aNode [
    aNode isLiteralArray ifTrue: [^self visit: aNode].
    self literal: aNode value
  ]
  visitLiteralArrayNode: aNode [
    out nextPutAll: (aNode isByteArray ifTrue: ['#['] ifFalse: ['#(']).
    aNode contents doWithIndex: [:n :i | i > 1 ifTrue: [out space]. self arrayElement: n].
    out nextPutAll: (aNode isByteArray ifTrue: [']'] ifFalse: [')'])
  ]
  visitBraceNode: aNode [
    out nextPut: ${.
    aNode elements doWithIndex: [:n :i | i > 1 ifTrue: [out nextPutAll: '. ']. self visit: n].
    out nextPut: $}
  ]
  visitAssignmentNode: aNode [ out nextPutAll: aNode variable name; nextPutAll: ' := '. self visit: aNode value max: 4 ]
  "receveur d'un message selon le genre du message"
  receiverOf: aNode [
    aNode receiver isNil ifTrue: [^self].
    aNode viaPipe ifTrue: [^self visit: aNode receiver max: 4].
    aNode isUnary ifTrue: [^self visit: aNode receiver max: 1].
    aNode isKeyword ifTrue: [^self visit: aNode receiver max: 2].
    self visit: aNode receiver max: 2
  ]
  messagePart: aNode [
    aNode isUnary ifTrue: [^out nextPutAll: aNode selector].
    aNode isKeyword ifFalse: [out nextPutAll: aNode selector; space. ^self visit: aNode arguments first max: 1].
    aNode keywords doWithIndex: [:k :i |
      i > 1 ifTrue: [out space].
      out nextPutAll: k; space.
      self visit: (aNode arguments at: i) max: 2]
  ]
  visitMessageNode: aNode [
    self receiverOf: aNode.
    out nextPutAll: (aNode viaPipe ifTrue: [' ==> '] ifFalse: [' ']).
    self messagePart: aNode
  ]
  visitCascadeNode: aNode [
    | first |
    first := aNode messages first.
    aNode viaPipe
      ifTrue: [self visit: aNode receiver max: 4. out nextPutAll: ' ==> ']
      ifFalse: [self visit: aNode receiver max: (first isUnary ifTrue: [1] ifFalse: [2]). out space].
    aNode messages doWithIndex: [:m :i | i > 1 ifTrue: [out nextPutAll: '; ']. self messagePart: m]
  ]
  statements: nodes [
    nodes doWithIndex: [:s :i | i > 1 ifTrue: [out nextPut: $.. self newLine]. self visit: s]
  ]
  temporaries: names [
    names isEmpty ifTrue: [^self].
    out nextPut: $|.
    names do: [:n | out space; nextPutAll: n].
    out nextPutAll: ' |'
  ]
  visitBlockNode: aNode [
    out nextPut: $[.
    aNode arguments do: [:a | out nextPutAll: ':'; nextPutAll: a name; space].
    aNode arguments isEmpty ifFalse: [out nextPutAll: '| '].
    aNode body temporaries isEmpty ifFalse: [self temporaries: aNode body temporaryNames. out space].
    aNode body pragmas do: [:p | self visit: p. out space].
    aNode body statements doWithIndex: [:s :i | i > 1 ifTrue: [out nextPutAll: '. ']. self visit: s].
    out nextPut: $]
  ]
  visitSequenceNode: aNode [
    aNode temporaries isEmpty ifFalse: [self temporaries: aNode temporaryNames. self newLine].
    aNode pragmas do: [:p | self visit: p. self newLine].
    self statements: aNode statements
  ]
  visitReturnNode: aNode [ out nextPut: $^. self visit: aNode value max: 4 ]
  visitPragmaNode: aNode [
    | kws |
    out nextPut: $<.
    kws := (StMessageNode receiver: nil selector: aNode selector arguments: #()) keywords.
    (aNode arguments isEmpty or: [kws size ~= aNode arguments size])
      ifTrue: [out nextPutAll: aNode selector]
      ifFalse: [kws doWithIndex: [:k :i | i > 1 ifTrue: [out space]. out nextPutAll: k; space. self literal: (aNode arguments at: i)]].
    out nextPut: $>
  ]
  header: aNode [
    | m |
    aNode numArgs = 0 ifTrue: [^out nextPutAll: aNode selector].
    m := StMessageNode receiver: nil selector: aNode selector arguments: aNode arguments.
    m isKeyword ifFalse: [^out nextPutAll: aNode selector; space; nextPutAll: aNode arguments first name].
    m keywords doWithIndex: [:k :i | i > 1 ifTrue: [out space]. out nextPutAll: k; space; nextPutAll: (aNode arguments at: i) name]
  ]
  visitMethodNode: aNode [
    self header: aNode.
    out nextPutAll: ' ['.
    self indented: [
      aNode primitive ~= 0 ifTrue: [
        "le nom de la table des primitives (21-primtable.lisp), le numéro pour une primitive non déclarée"
        self newLine. out nextPutAll: '<primitive: '.
        (Primitive nameOf: aNode primitive) ifNil: [out print: aNode primitive] ifNotNil: [:nm | out nextPut: $#; nextPutAll: nm].
        out nextPut: $>].
      aNode pragmas do: [:p | p isPrimitive ifFalse: [self newLine. self visit: p]].
      (aNode temporaries isEmpty and: [aNode statements isEmpty]) ifFalse: [self newLine. self visit: aNode body]].
    self newLine.
    out nextPut: $]
  ]
  visitProgramNode: aNode [ aNode items doWithIndex: [:it :i | i > 1 ifTrue: [self newLine. self newLine]. self visit: it] ]
  visitEvalNode: aNode [
    out nextPutAll: 'Eval ['.
    self indented: [self newLine. self visit: aNode body].
    self newLine.
    out nextPut: $]
  ]
  visitDoItNode: aNode [ self visit: aNode expression. out nextPut: $. ]
  visitInstanceVariablesNode: aNode [ self temporaries: aNode names ]
  visitClassVariableNode: aNode [ out nextPutAll: aNode name; nextPutAll: ' := '. self visit: aNode value max: 4. out nextPut: $. ]
  visitClassNode: aNode [
    aNode kind == #define ifTrue: [out nextPutAll: aNode superclassName; nextPutAll: ' subclass: '; nextPutAll: aNode name].
    aNode kind == #extend ifTrue: [out nextPutAll: aNode name; nextPutAll: ' extend'].
    aNode kind == #classExtend ifTrue: [out nextPutAll: aNode name; nextPutAll: ' class extend'].
    out nextPutAll: ' ['.
    self indented: [aNode pragmas do: [:p | self newLine. self visit: p]].
    self indented: [aNode items do: [:it |
      self newLine.
      (it isMethod and: [it classSide]) ifTrue: [out nextPutAll: aNode name; nextPutAll: ' class >> '].
      self visit: it]].
    self newLine.
    out nextPut: $]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Object OrderedCollection Primitive String WriteStream"
