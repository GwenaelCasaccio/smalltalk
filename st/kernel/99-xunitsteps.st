"Scénarios Gherkin exécutés (plan des tests, étape 7) : définitions d'étapes (méthodes des
 sous-classes de StepDefinitions marquées <given: 'expr'>, <when:>, <then:>, <step:>, ou blocs
 given:do:…), expressions de Cucumber ({int} {string} {word} {} et types déclarés, texte optionnel
 (s), alternatives a/b), un ScenarioTest par scénario (un test comme les autres : TestResult,
 délai, isolation par le tag @isolated), FeatureRunner (fichiers, textes, filtre de tags).
   StepDefinitions subclass: CartSteps [
     | cart |
     emptyCart [ <given: 'an empty cart'> cart := OrderedCollection new ]
     add: n of: fruit [ <when: 'I add {int} {string}'> n timesRepeat: [cart add: fruit] ]
     check: n [ <then: 'the cart has {int} item(s)'> (self expect: cart) to haveSize: n ]
   ]"

SequenceableCollection extend [
  "rang du premier élément égal à x à partir du rang i, 0 sinon"
  indexOf: x startingAt: i [ i to: self size do: [:k | (self at: k) = x ifTrue: [^k]]. ^0 ]
]

"étape en attente (self pending) : le scénario est ignoré"
TestSkipped subclass: StepPending [ description [ ^'étape en attente' ] ]

"type de paramètre d'une expression : nom, critère sur le texte (bloc ou regex), conversion"
Object subclass: StepParameterType [
  | name accepts transformer |
  Types := nil.
  StepParameterType class >> name: aString accepting: aBlock transformer: tBlock [ ^self new setName: aString accepts: aBlock transformer: tBlock ]
  StepParameterType class >> name: aString regex: aPattern transformer: tBlock [
    | re |
    re := Regex on: aPattern.
    ^self name: aString accepting: [:s | re fullMatches: s] transformer: tBlock
  ]
  "types connus : int string word et anonyme ({}), plus ceux déclarés par register:"
  StepParameterType class >> types [
    Types isNil ifTrue: [self resetTypes].
    ^Types
  ]
  StepParameterType class >> resetTypes [
    Types := Dictionary new.
    Types at: 'int' put: (self name: 'int' accepting: [:s | StepParameterType isInteger: s] transformer: [:s | s asNumber]).
    Types at: 'word' put: (self name: 'word' accepting: [:s | s notEmpty and: [(s includes: $ ) not]] transformer: [:s | s]).
    Types at: 'string' put: (self name: 'string' accepting: [:s | StepParameterType isQuoted: s] transformer: [:s | s copyFrom: 2 to: s size - 1]).
    Types at: '' put: (self name: '' accepting: [:s | true] transformer: [:s | s])
  ]
  StepParameterType class >> register: aType [ ^self types at: aType name put: aType ]
  StepParameterType class >> named: aString [ ^self types at: aString ifAbsent: [nil] ]
  StepParameterType class >> isInteger: s [
    | i |
    s isEmpty ifTrue: [^false].
    i := (s first = $-) ifTrue: [2] ifFalse: [1].
    i > s size ifTrue: [^false].
    i to: s size do: [:k | (s at: k) isDigit ifFalse: [^false]].
    ^true
  ]
  StepParameterType class >> isQuoted: s [
    ^s size >= 2 and: [(s first = $" or: [s first = $']) and: [s last = s first and: [((s copyFrom: 2 to: s size - 1) includes: s first) not]]]
  ]
  setName: aString accepts: aBlock transformer: tBlock [ name := aString. accepts := aBlock. transformer := tBlock ]
  name [ ^name ]
  accepts: aString [ ^(accepts value: aString) == true ]
  transform: aString [ ^transformer value: aString ]
]

"expression de Cucumber : texte, {paramètre}, (optionnel), alternatives a/b ; \\ échappe"
Object subclass: StepExpression [
  | source parts |
  StepExpression class >> on: aString [ ^self new setSource: aString ]
  source [ ^source ]
  parts [ ^parts ]
  printOn: aStream [ aStream nextPutAll: source ]
  setSource: aString [
    | buf i c out |
    source := aString.
    out := OrderedCollection new.
    buf := WriteStream on: (String new: 32).
    i := 1.
    [i <= aString size] whileTrue: [
      c := aString at: i.
      (c = $\ and: [i < aString size]) ifTrue: [i := i + 1. buf nextPut: (aString at: i)] ifFalse: [
      c = ${ ifTrue: [ | j |
        j := aString indexOf: $} startingAt: i.
        j = 0 ifTrue: [^self error: 'accolade non fermée dans ' , aString printString].
        self flush: buf into: out.
        out add: {#param. self typeNamed: (aString copyFrom: i + 1 to: j - 1)}.
        i := j] ifFalse: [
      c = $( ifTrue: [ | j |
        j := aString indexOf: $) startingAt: i.
        j = 0 ifTrue: [^self error: 'parenthèse non fermée dans ' , aString printString].
        self flush: buf into: out.
        out add: {#opt. aString copyFrom: i + 1 to: j - 1}.
        i := j] ifFalse: [
      c = $/ ifTrue: [i := self alternativeFrom: i buffer: buf into: out] ifFalse: [
      buf nextPut: c]]]].
      i := i + 1].
    self flush: buf into: out.
    parts := out asArray
  ]
  typeNamed: aString [
    ^(StepParameterType named: aString) ifNil: [self error: 'type de paramètre inconnu : {' , aString , '}']
  ]
  flush: buf into: out [ buf contents isEmpty ifFalse: [out add: {#lit. buf contents}]. buf reset ]
  "a/b/c : le mot avant le / (depuis le dernier blanc) et les mots qui suivent ; rend la position
   du dernier caractère lu"
  alternativeFrom: i buffer: buf into: out [
    | text k word alts j |
    text := buf contents.
    k := text size.
    [k > 0 and: [(text at: k) ~= $ ]] whileTrue: [k := k - 1].
    word := text copyFrom: k + 1 to: text size.
    buf reset. buf nextPutAll: (text copyFrom: 1 to: k).
    self flush: buf into: out.
    alts := OrderedCollection with: word.
    j := i.
    [j <= source size and: [(source at: j) = $/]] whileTrue: [ | w |
      w := WriteStream on: (String new: 16).
      j := j + 1.
      [j <= source size and: [((' /{(' includes: (source at: j))) not]] whileTrue: [w nextPut: (source at: j). j := j + 1].
      alts add: w contents].
    out add: {#alt. alts asArray}.
    ^j - 1
  ]
  "arguments convertis si le texte entier correspond, sinon nil"
  match: aString [ ^self match: aString part: 1 at: 1 args: #() ]
  match: t part: k at: p args: args [
    | part kind |
    k > parts size ifTrue: [^p = (t size + 1) ifTrue: [args] ifFalse: [nil]].
    part := parts at: k. kind := part at: 1.
    kind == #lit ifTrue: [
      ^(self text: t has: (part at: 2) at: p) ifTrue: [self match: t part: k + 1 at: p + (part at: 2) size args: args] ifFalse: [nil]].
    kind == #opt ifTrue: [
      (self text: t has: (part at: 2) at: p) ifTrue: [
        (self match: t part: k + 1 at: p + (part at: 2) size args: args) ifNotNil: [:r | ^r]].
      ^self match: t part: k + 1 at: p args: args].
    kind == #alt ifTrue: [
      (part at: 2) do: [:w | (self text: t has: w at: p) ifTrue: [(self match: t part: k + 1 at: p + w size args: args) ifNotNil: [:r | ^r]]].
      ^nil].
    "paramètre : les fins possibles, de la plus longue à la plus courte"
    t size to: p by: -1 do: [:e | | s |
      s := t copyFrom: p to: e.
      ((part at: 2) accepts: s) ifTrue: [
        (self match: t part: k + 1 at: e + 1 args: args , {(part at: 2) transform: s}) ifNotNil: [:r | ^r]]].
    ^nil
  ]
  text: t has: lit at: p [ ^p + lit size - 1 <= t size and: [(t copyFrom: p to: p + lit size - 1) = lit] ]
  parameterCount [ ^(parts select: [:x | (x at: 1) == #param]) size ]
]

"une définition d'étape : expression, classe, sélecteur (méthode) ou bloc"
Object subclass: StepDefinition [
  | expression keyword stepClass selector block |
  StepDefinition class >> expression: aString keyword: k class: aClass selector: aSymbol block: aBlock [
    ^self new setExpression: (StepExpression on: aString) keyword: k class: aClass selector: aSymbol block: aBlock
  ]
  setExpression: e keyword: k class: aClass selector: aSymbol block: aBlock [
    expression := e. keyword := k. stepClass := aClass. selector := aSymbol. block := aBlock
  ]
  expression [ ^expression ]
  keyword [ ^keyword ]
  stepClass [ ^stepClass ]
  selector [ ^selector ]
  block [ ^block ]
  numArgs [ ^block isNil ifTrue: [selector numArgs] ifFalse: [block numArgs - 1] ]
  label [ ^block isNil ifTrue: [stepClass name , '>>' , selector] ifFalse: [stepClass name , ' (bloc)'] ]
  "exécute l'étape sur l'instance de sa classe avec les arguments convertis"
  runOn: anInstance arguments: args [
    ^block isNil ifTrue: [anInstance perform: selector withArguments: args] ifFalse: [block valueWithArguments: {anInstance} , args]
  ]
]

"définitions d'étapes : une instance de chaque classe par scénario, contexte partagé"
TestCase subclass: StepDefinitions [
  | context |
  Blocks := nil.
  StepDefinitions class >> isAbstract [ ^true ]
  "classes d'étapes (toutes les sous-classes)"
  StepDefinitions class >> allStepClasses [ ^StepDefinitions allSubclasses asArray sort: [:a :b | a name <= b name]; yourself ]
  "définitions sans méthode : CartSteps given: 'a cart' do: [:steps | …] (le bloc reçoit
   l'instance de la classe puis les arguments)"
  StepDefinitions class >> given: aString do: aBlock [ ^self addBlock: aBlock expression: aString keyword: #given: ]
  StepDefinitions class >> when: aString do: aBlock [ ^self addBlock: aBlock expression: aString keyword: #when: ]
  StepDefinitions class >> then: aString do: aBlock [ ^self addBlock: aBlock expression: aString keyword: #then: ]
  StepDefinitions class >> step: aString do: aBlock [ ^self addBlock: aBlock expression: aString keyword: #step: ]
  StepDefinitions class >> addBlock: aBlock expression: aString keyword: k [
    | d |
    Blocks isNil ifTrue: [Blocks := IdentityDictionary new].
    d := StepDefinition expression: aString keyword: k class: self selector: nil block: aBlock.
    (Blocks at: self ifAbsent: [Blocks at: self put: OrderedCollection new]) add: d.
    ^d
  ]
  StepDefinitions class >> forgetBlockSteps [ Blocks isNil ifFalse: [Blocks removeKey: self ifAbsent: [nil]] ]
  "définitions de la classe (méthodes marquées, puis blocs)"
  StepDefinitions class >> stepDefinitions [
    | r |
    r := OrderedCollection new.
    (self selectors asArray sort: [:a :b | a <= b]; yourself) do: [:sel |
      (self pragmasOf: sel) do: [:a |
        (#(#given: #when: #then: #step:) includes: a key) ifTrue: [
          r add: (StepDefinition expression: (a value at: 1) keyword: a key class: self selector: sel block: nil)]]].
    Blocks isNil ifFalse: [r addAll: (Blocks at: self ifAbsent: [#()])].
    ^r
  ]
  context [ ^context ]
  context: aContext [ context := aContext ]
  "instance d'une autre classe d'étapes du même scénario"
  stepsOf: aClass [ ^context stepsOf: aClass ]
  "à redéfinir : avant et après chaque scénario (le pickle : nom, tags)"
  beforeScenario: aPickle [ ]
  afterScenario: aPickle [ ]
  pending [ ^StepPending new signal: 'étape en attente' ]
  pending: aString [ ^StepPending new signal: aString ]
]

"état partagé d'un scénario : valeurs nommées, instances des classes d'étapes, scénario"
Object subclass: ScenarioContext [
  | values instances pickle |
  ScenarioContext class >> new [ ^self basicNew setUp ]
  setUp [ values := Dictionary new. instances := OrderedCollection new ]
  at: aKey [ ^values at: aKey ]
  at: aKey ifAbsent: aBlock [ ^values at: aKey ifAbsent: aBlock ]
  at: aKey put: v [ ^values at: aKey put: v ]
  includesKey: aKey [ ^values includesKey: aKey ]
  pickle [ ^pickle ]
  pickle: p [ pickle := p ]
  instances [ ^instances ]
  stepsOf: aClass [
    ^instances detect: [:i | i class == aClass] ifNone: [ | s |
      s := aClass new. s context: self. instances add: s. s setUp. s beforeScenario: pickle. s]
  ]
]

"définitions disponibles : recherche d'une étape (aucune, une, plusieurs)"
Object subclass: StepRegistry [
  | classes definitions |
  StepRegistry class >> forClasses: aCollection [ ^self new setClasses: aCollection ]
  StepRegistry class >> default [ ^self forClasses: StepDefinitions allStepClasses ]
  setClasses: aCollection [
    classes := aCollection asArray.
    definitions := OrderedCollection new.
    classes do: [:c | definitions addAll: c stepDefinitions]
  ]
  classes [ ^classes ]
  definitions [ ^definitions ]
  "Array {définition. arguments} de chaque définition qui correspond"
  matchesFor: aString [
    | r |
    r := OrderedCollection new.
    definitions do: [:d | (d expression match: aString) ifNotNil: [:args | r add: {d. args}]].
    ^r
  ]
  "squelette de méthode pour une étape non définie"
  snippetFor: aStep [
    | text expr names sel n words kw |
    text := aStep text.
    expr := WriteStream on: (String new: 64). names := OrderedCollection new.
    (self tokensOf: text) do: [:tok |
      (StepParameterType isInteger: tok) ifTrue: [expr nextPutAll: '{int}'. names add: 'int'] ifFalse: [
      (StepParameterType isQuoted: tok) ifTrue: [expr nextPutAll: '{string}'. names add: 'string'] ifFalse: [
      expr nextPutAll: (self escape: tok)]]].
    words := (text substrings reject: [:w | (StepParameterType isInteger: w) or: [w first = $" or: [w first = $']]]) asArray.
    kw := self camel: (words copyFrom: 1 to: (words size min: 4)).
    kw isEmpty ifTrue: [kw := 'step'].
    n := names size + (aStep argument isNil ifTrue: [0] ifFalse: [1]).
    aStep argument isNil ifFalse: [names add: (aStep argument isDocString ifTrue: ['docString'] ifFalse: ['table'])].
    sel := WriteStream on: (String new: 64).
    n = 0 ifTrue: [sel nextPutAll: kw] ifFalse: [
      names doWithIndex: [:a :i | sel nextPutAll: (i = 1 ifTrue: [kw , ': '] ifFalse: [' with: ']); nextPutAll: a; print: i]].
    ^'  ' , sel contents , ' [ <' , (self pragmaFor: aStep) , ' ' , expr contents quotedLiteral , '> self pending ]'
  ]
  pragmaFor: aStep [
    aStep keywordType == #context ifTrue: [^'given:'].
    aStep keywordType == #action ifTrue: [^'when:'].
    aStep keywordType == #outcome ifTrue: [^'then:'].
    ^'step:'
  ]
  "texte découpé en mots, blancs et chaînes entre guillemets (gardées entières)"
  tokensOf: aString [
    | r i c j |
    r := OrderedCollection new. i := 1.
    [i <= aString size] whileTrue: [
      c := aString at: i.
      ((c = $" or: [c = $']) and: [(j := aString indexOf: c startingAt: i + 1) > 0])
        ifTrue: [r add: (aString copyFrom: i to: j). i := j + 1]
        ifFalse: [
          j := i.
          c = $  ifTrue: [[j <= aString size and: [(aString at: j) = $ ]] whileTrue: [j := j + 1]]
            ifFalse: [[j <= aString size and: [((aString at: j) = $  or: [(aString at: j) = $"]) not]] whileTrue: [j := j + 1]].
          r add: (aString copyFrom: i to: j - 1). i := j]].
    ^r
  ]
  escape: aString [
    | s |
    s := WriteStream on: (String new: aString size).
    aString do: [:c | ('{}()/\' includes: c) ifTrue: [s nextPut: $\]. s nextPut: c].
    ^s contents
  ]
  camel: words [
    | s |
    s := WriteStream on: (String new: 32).
    words doWithIndex: [:w :i | | clean |
      clean := WriteStream on: (String new: w size).
      w do: [:c | (c isLetter or: [c isDigit]) ifTrue: [clean nextPut: c]].
      clean := clean contents.
      clean isEmpty ifFalse: [
        s nextPutAll: (i = 1 ifTrue: [clean asLowercase] ifFalse: [(String with: clean first asUppercase) , (clean copyFrom: 2 to: clean size) asLowercase])]].
    ^s contents
  ]
]

"un scénario exécuté comme un test : étapes cherchées dans le registre, une instance de chaque
 classe d'étapes à la demande, contexte partagé ; issue avec l'état de chaque étape"
TestCase subclass: ScenarioTest [
  | pickle registry source uri index stepStates |
  ScenarioTest class >> isAbstract [ ^true ]
  ScenarioTest class >> defaultTimeoutMs [ ^30000 ]
  ScenarioTest class >> pickle: aPickle registry: aRegistry source: aString uri: aPath index: n [
    ^self new setPickle: aPickle registry: aRegistry source: aString uri: aPath index: n
  ]
  "reconstruit le n-ième scénario d'un texte (isolation : dans le conteneur)"
  ScenarioTest class >> fromSource: aString uri: aPath index: n [
    | doc |
    doc := GherkinParser parse: aString uri: aPath.
    ^self pickle: (doc pickles at: n) registry: StepRegistry default source: aString uri: aPath index: n
  ]
  setPickle: aPickle registry: aRegistry source: aString uri: aPath index: n [
    pickle := aPickle. registry := aRegistry. source := aString. uri := aPath. index := n.
    self setSelector: aPickle name asSymbol argument: nil text: (aPickle exampleLine isNil ifTrue: [nil] ifFalse: ['ligne ' , aPickle exampleLine printString])
  ]
  pickle [ ^pickle ]
  stepStates [ ^stepStates ifNil: [#()] ]
  featureName [ ^pickle featureName ifNil: ['Feature'] ]
  testName [ ^self featureName , '>>' , pickle name , (testArgumentText isNil ifTrue: [''] ifFalse: [' (' , testArgumentText , ')']) ]
  matchName [ ^self featureName , '>>' , pickle name ]
  = other [ ^(other isKindOf: ScenarioTest) and: [self location = other location] ]
  hash [ ^self location hash ]
  location [ ^pickle location ]
  tags [ ^pickle tags collect: [:t | (t copyFrom: 2 to: t size) asSymbol] ]
  newOutcome [
    ^TestOutcome new className: self featureName; selector: pickle name asSymbol; argument: testArgumentText; yourself
  ]
  isolatedSource [
    ^'(ScenarioTest fromSource: ' , source quotedLiteral , ' uri: ' , (uri ifNil: ['']) quotedLiteral , ' index: ' , index printString , ') runProtected asData'
  ]
  "--- exécution"
  runCase [
    | ctx |
    ctx := ScenarioContext new.
    ctx pickle: pickle.
    stepStates := OrderedCollection new.
    [pickle steps do: [:st | self runStep: st in: ctx]]
      ensure: [
        pickle steps size > stepStates size ifTrue: [
          (pickle steps copyFrom: stepStates size + 1 to: pickle steps size) do: [:st | stepStates add: {st. #skipped. nil}]].
        self finish: ctx]
  ]
  finish: ctx [
    ctx instances reverse do: [:i | [i afterScenario: pickle] ensure: [[i tearDown] ensure: [i runCleanups]]]
  ]
  runStep: st in: ctx [
    | found d args inst n state |
    found := registry matchesFor: st text.
    found isEmpty ifTrue: [
      stepStates add: {st. #undefined. nil}.
      ^StepPending new signal: 'étape non définie : ' , st keyword , ' ' , st text , ' (' , (self stepLocation: st) , ')' ,
        (String with: (Character value: 10)) , 'à définir, par exemple :' , (String with: (Character value: 10)) , (registry snippetFor: st)].
    found size > 1 ifTrue: [
      stepStates add: {st. #ambiguous. nil}.
      ^self error: 'étape ambiguë : ' , st text , ' (' , (self stepLocation: st) , ') : ' ,
        (Matcher join: (found collect: [:f | (f at: 1) label , ' ' , (f at: 1) expression source printString]) asArray with: ', ')].
    d := (found at: 1) at: 1. args := (found at: 1) at: 2.
    st argument isNil ifFalse: [args := args , {st argument isDocString ifTrue: [st argument content] ifFalse: [st argument]}].
    n := d numArgs.
    n = args size ifFalse: [
      stepStates add: {st. #failed. nil}.
      ^self error: d label , ' attend ' , n printString , ' arguments, l''étape en donne ' , args size printString].
    inst := ctx stepsOf: d stepClass.
    state := #failed.
    [[d runOn: inst arguments: args. state := #passed] on: StepPending do: [:e | state := #pending. e pass]]
      ensure: [stepStates add: {st. state. d}]
  ]
  stepLocation: st [ ^(uri ifNil: ['']) , ':' , st line printString ]
  "issue : endroit = étape qui a échoué, détails = chaque étape avec son état"
  runProtected [
    | o failing |
    o := super runProtected.
    o details: (self stepStates collect: [:a | (self markOf: (a at: 2)) , ' ' , (a at: 1) keyword , ' ' , (a at: 1) text]) asArray.
    failing := self stepStates detect: [:a | (a at: 2) ~~ #passed and: [(a at: 2) ~~ #skipped]] ifNone: [nil].
    failing isNil ifFalse: [o location: (self stepLocation: (failing at: 1))].
    (failing notNil and: [(failing at: 2) == #undefined]) ifTrue: [o status: #error].
    ^o
  ]
  markOf: aState [
    aState == #passed ifTrue: [^'✓'].
    aState == #skipped ifTrue: [^'-'].
    aState == #undefined ifTrue: [^'?'].
    aState == #ambiguous ifTrue: [^'⚠'].
    aState == #pending ifTrue: [^'…'].
    ^'✗'
  ]
]

"expression de tags : @a, and, or, not, parenthèses"
Object subclass: TagExpression [
  | tokens pos tree |
  TagExpression class >> parse: aString [ ^self new setSource: aString ]
  setSource: aString [
    tokens := OrderedCollection new.
    (self split: aString) do: [:t | tokens add: t].
    pos := 1.
    tree := self parseOr.
    pos <= tokens size ifTrue: [^self error: 'expression de tags : ' , (tokens at: pos) , ' inattendu']
  ]
  split: aString [
    | r w |
    r := OrderedCollection new. w := WriteStream on: (String new: 16).
    aString do: [:c |
      ((c = $( or: [c = $)]) or: [c = $ ]) ifTrue: [w contents isEmpty ifFalse: [r add: w contents]. w reset. c = $  ifFalse: [r add: (String with: c)]]
        ifFalse: [w nextPut: c]].
    w contents isEmpty ifFalse: [r add: w contents].
    ^r
  ]
  peek [ ^pos <= tokens size ifTrue: [tokens at: pos] ifFalse: [nil] ]
  next [ pos := pos + 1. ^tokens at: pos - 1 ]
  parseOr [ | l | l := self parseAnd. [self peek = 'or'] whileTrue: [ | a r | self next. a := l. r := self parseAnd. l := [:t | (a value: t) or: [r value: t]]]. ^l ]
  parseAnd [ | l | l := self parseNot. [self peek = 'and'] whileTrue: [ | a r | self next. a := l. r := self parseNot. l := [:t | (a value: t) and: [r value: t]]]. ^l ]
  parseNot [ | e | self peek = 'not' ifTrue: [self next. e := self parseNot. ^[:t | (e value: t) not]]. ^self parseAtom ]
  parseAtom [
    | t e |
    t := self peek.
    t isNil ifTrue: [^self error: 'expression de tags incomplète'].
    t = '(' ifTrue: [self next. e := self parseOr. self peek = ')' ifFalse: [^self error: 'expression de tags : ) attendue']. self next. ^e].
    (t first = $@) ifFalse: [^self error: 'expression de tags : ' , t , ' n''est pas un tag'].
    self next.
    ^[:tags | tags includes: t]
  ]
  "vrai si les tags (chaînes @x) vérifient l'expression"
  matches: tagCollection [ ^(tree value: tagCollection) == true ]
]

"lancement des fonctionnalités : textes ou fichiers .feature, registre d'étapes, filtre de tags"
Object subclass: FeatureRunner [
  | registry tagFilter |
  FeatureRunner class >> new [ ^self basicNew setRegistry: nil ]
  setRegistry: aRegistry [ registry := aRegistry ]
  registry [ ^registry ifNil: [registry := StepRegistry default] ]
  stepClasses: classes [ registry := StepRegistry forClasses: classes ]
  "seulement les scénarios dont les tags vérifient l'expression ('@smoke and not @slow')"
  tags: aString [ tagFilter := aString isNil ifTrue: [nil] ifFalse: [TagExpression parse: aString] ]
  suiteForSource: aString uri: aPath [
    | doc s |
    doc := GherkinParser parse: aString uri: aPath.
    s := TestSuite named: (doc feature isNil ifTrue: [aPath] ifFalse: [doc feature name]).
    doc pickles doWithIndex: [:p :i |
      (tagFilter isNil or: [tagFilter matches: p tags]) ifTrue: [
        s add: (ScenarioTest pickle: p registry: self registry source: aString uri: aPath index: i)]].
    ^s
  ]
  suiteForFile: aPath [ ^self suiteForSource: (Fs read: aPath) uri: aPath ]
  "fichiers *.feature d'un répertoire, triés"
  suiteForDirectory: aPath [
    | s |
    s := TestSuite named: aPath.
    ((Fs names: aPath) select: [:n | n endsWith: '.feature']) asArray sort do: [:n | s addAll: (self suiteForFile: aPath , '/' , n) tests].
    ^s
  ]
  runSource: aString uri: aPath [ ^TestRunner run: (self suiteForSource: aString uri: aPath) ]
  runFile: aPath [ ^TestRunner run: (self suiteForFile: aPath) ]
  runDirectory: aPath [ ^TestRunner run: (self suiteForDirectory: aPath) ]
]
