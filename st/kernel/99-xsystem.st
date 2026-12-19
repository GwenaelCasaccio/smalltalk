"Smalltalk système (épique #299, étape 1, #301 ; docs/smalltalk-systeme.md) : le dialecte du runtime,
 sans objets ni envois dynamiques, compilé plus tard en instructions de la VM. Ici l'analyse seulement :
 SysAnalyzer lit le source d'un ou plusieurs modules (StParser), résout les noms, convertit chaque
 fonction en tableaux étiquetés, et la grammaire d'arbres totale SysDialect vérifie qu'on ne sort pas du
 dialecte. Toute construction refusée l'est par une SysDialectError à sa ligne et sa colonne."

Error subclass: SysDialectError [
  | line column |
  SysDialectError class >> signal: aString line: l column: c [ ^self new setLine: l column: c; signal: aString ]
  setLine: l column: c [ line := l. column := c ]
  line [ ^line ]
  column [ ^column ]
  "ligne:colonne : message"
  description [ ^line printString , ':' , column printString , ': ' , self messageText ]
]

"une fonction : sélecteur (côté classe du module), arguments, temporaires (de la fonction et de ses
 blocs inlinés), pragmas (sélecteurs), arbre vérifié"
Object subclass: SysFunction [
  | module selector argumentNames temporaryNames pragmas tree node |
  SysFunction class >> module: m node: aMethodNode [ ^self new setModule: m node: aMethodNode ]
  setModule: m node: aMethodNode [
    module := m. node := aMethodNode. selector := aMethodNode selector.
    argumentNames := aMethodNode argumentNames asArray collect: [:n | n asSymbol].
    pragmas := (aMethodNode pragmas collect: [:p | p selector]) asArray.
    temporaryNames := #()
  ]
  module [ ^module ]
  selector [ ^selector ]
  node [ ^node ]
  numArgs [ ^argumentNames size ]
  argumentNames [ ^argumentNames ]
  temporaryNames [ ^temporaryNames ]
  temporaryNames: anArray [ temporaryNames := anArray ]
  pragmas [ ^pragmas ]
  hasPragma: aSymbol [ ^pragmas includes: aSymbol ]
  isConstant [ ^self hasPragma: #constant ]
  isExpand [ ^self hasPragma: #expand ]
  tree [ ^tree ]
  tree: anArray [ tree := anArray ]
  printOn: aStream [ aStream nextPutAll: module name; nextPutAll: ' '; nextPutAll: selector ]
]

"un module : ses fonctions, ses globales (variables de classe, valeur initiale constante), ses
 constantes (fonctions <constant>), ses racines et transitoires (pragmas du corps)"
Object subclass: SysModuleInfo [
  | name functions globals constants roots transients |
  SysModuleInfo class >> named: aSymbol [ ^self new setName: aSymbol ]
  setName: aSymbol [
    name := aSymbol. functions := Dictionary new. globals := Dictionary new. constants := Dictionary new.
    roots := #(). transients := #()
  ]
  name [ ^name ]
  functions [ ^functions ]
  globals [ ^globals ]
  constants [ ^constants ]
  roots [ ^roots ]
  roots: anArray [ roots := anArray ]
  transients [ ^transients ]
  transients: anArray [ transients := anArray ]
  functionAt: aSymbol [ ^functions at: aSymbol ifAbsent: [nil] ]
  defines: aSymbol [ ^functions includesKey: aSymbol ]
  printOn: aStream [ aStream nextPutAll: 'module '; nextPutAll: name ]
]

"une structure : champs d'un mot chacun, dans l'ordre (comme struct en Lisp)"
Object subclass: SysStructInfo [
  | name fields |
  SysStructInfo class >> named: aSymbol fields: anArray [ ^self new setName: aSymbol fields: anArray ]
  setName: aSymbol fields: anArray [ name := aSymbol. fields := anArray ]
  name [ ^name ]
  fields [ ^fields ]
  "octets"
  size [ ^fields size * 8 ]
  offsetOf: aSymbol [ ^((fields indexOf: aSymbol) - 1) * 8 ]
  "Asm new, Asm size, Asm code: p, Asm code: p put: v"
  understands: aSelector [
    | i field |
    (aSelector == #new or: [aSelector == #size]) ifTrue: [^true].
    i := aSelector indexOf: $:.
    i < 2 ifTrue: [^false].
    field := (aSelector copyFrom: 1 to: i - 1) asSymbol.
    (i = aSelector size or: [(aSelector copyFrom: i + 1 to: aSelector size) = 'put:']) ifFalse: [^false].
    ^fields includes: field
  ]
  printOn: aStream [ aStream nextPutAll: 'structure '; nextPutAll: name ]
]

"résultat de l'analyse : modules et structures par nom"
Object subclass: SysProgram [
  | modules structs source |
  SysProgram class >> source: aString [ ^self new setSource: aString ]
  setSource: aString [ source := aString. modules := Dictionary new. structs := Dictionary new ]
  source [ ^source ]
  modules [ ^modules ]
  structs [ ^structs ]
  moduleNamed: aSymbol [ ^modules at: aSymbol ifAbsent: [nil] ]
  structNamed: aSymbol [ ^structs at: aSymbol ifAbsent: [nil] ]
  functions [ | r | r := OrderedCollection new. modules do: [:m | r addAll: m functions values]. ^r ]
]

"lecture et vérification ; SysAnalyzer analyze: source -> SysProgram, ou SysDialectError"
Object subclass: SysAnalyzer [
  | program module function scopes temps builtins |
  SysAnalyzer class >> analyze: aString [ ^self new analyze: aString ]
  "pragmas permis sur une fonction"
  SysAnalyzer class >> functionPragmas [
    ^#(#inline #noinline #expand #constant #safepoint #noCollect #oopResult #barrier #staleOk #indirectSafe)
  ]
  "opérations de la VM nommées par leurs messages : receveur -> sélecteurs"
  SysAnalyzer class >> builtins [
    | d mem |
    d := Dictionary new.
    mem := Set new.
    #(#at: #at:put:) do: [:s | mem add: s].
    #('u8' 'i8' 'u16' 'i16' 'u32' 'i32' 'u64' 'i64') do: [:w |
      mem add: (w , 'At:') asSymbol; add: (w , 'At:put:') asSymbol].
    #(#copyTo:from:count: #fill:words:with: #compare:with:count: #in:count:find:count: #hash:count: #stringLength:
      #at:compareAndSwap:with: #at:atomicSwap: #at:atomicAdd: #heapBase #heapEnd #framePointer) do: [:s | mem add: s].
    d at: #Memory put: mem.
    d at: #Sys put: (Set withAll: #(#op:p1:l1:p2:l2: #trap: #clock #idle #idleQuiet #inputReady #enableInterrupts
      #disableInterrupts #raise: #handler:at: #interruptKey: #quantum: #print: #putChar: #readKey #flush #terminalSize)).
    d at: #Float put: (Set withAll: #(#add:to: #subtract:from: #multiply:by: #divide:by: #negated: #less:than:
      #lessOrEqual:than: #equal:to: #fromInteger: #truncated: #math:of: #binary:of:and: #print:into: #read:)).
    d at: #Lisp put: (Set withAll: #(#call: #call:with: #call:with:with: #call:with:with:with: #call:with:with:with:with:
      #at: #at:put:)).
    ^d
  ]
  isBuiltin: aSymbol [ ^builtins includesKey: aSymbol ]

  analyze: aString [
    | ast |
    program := SysProgram source: aString.
    builtins := self class builtins.
    ast := [StParser parseProgram: aString] on: Error do: [:e |
      ^SysDialectError signal: 'syntaxe : ' , e messageText line: 1 column: 1].
    ast items do: [:item | self declare: item].
    program modules do: [:m | m functions do: [:f | self convert: f]].
    program modules do: [:m | m functions do: [:f | self check: f]].
    ^program
  ]

  "--- premier passage : modules, structures, globales, fonctions"
  declare: item [
    (item isKindOf: StClassNode) ifFalse: [^self refuseNode: item because: 'seulement des modules (SysModule subclass: …) et des structures (SysStruct subclass: …)'].
    item isDefinition ifFalse: [^self refuseNode: item because: 'extend hors du dialecte'].
    (self isBuiltin: item name) ifTrue: [^self refuseNode: item because: item name , ' est un nom réservé'].
    ((program moduleNamed: item name) notNil or: [(program structNamed: item name) notNil])
      ifTrue: [^self refuseNode: item because: item name , ' est défini deux fois'].
    item superclassName == #SysStruct ifTrue: [^self declareStruct: item].
    item superclassName == #SysModule ifTrue: [^self declareModule: item].
    self refuseNode: item because: 'superclasse SysModule ou SysStruct attendue'
  ]
  declareStruct: item [
    item items do: [:i |
      (i isKindOf: StInstanceVariablesNode) ifFalse: [^self refuseNode: i because: 'une structure ne déclare que ses champs (| a b |)']].
    program structs at: item name put: (SysStructInfo named: item name fields: (item instanceVariableNames collect: [:n | n asSymbol]))
  ]
  declareModule: item [
    | m |
    m := SysModuleInfo named: item name.
    program modules at: item name put: m.
    item pragmas do: [:p | self declarePragma: p in: m].
    item items do: [:i |
      (i isKindOf: StInstanceVariablesNode) ifTrue: [^self refuseNode: i because: 'un module n''a pas de variables d''instance : des globales (Nom := valeur.)'].
      (i isKindOf: StClassVariableNode) ifTrue: [self declareGlobal: i in: m].
      i isMethod ifTrue: [self declareFunction: i in: m]]
  ]
  declarePragma: p in: m [
    | names |
    ((p selector == #roots: or: [p selector == #transients:]) and: [p arguments size = 1
      and: [(names := p arguments first) isArray and: [names allSatisfy: [:n | n isSymbol]]]])
      ifFalse: [^self refuseNode: p because: 'pragma de module : <roots: #(…)> ou <transients: #(…)>'].
    p selector == #roots: ifTrue: [m roots: names] ifFalse: [m transients: names]
  ]
  declareGlobal: i in: m [
    | v |
    v := i value.
    (v isLiteral and: [v isLiteralArray not and: [self isWordLiteral: v value]]) ifFalse: [^self refuseNode: i because: 'valeur initiale d''une globale : un entier, un caractère, true ou false'].
    (m globals includesKey: i name asSymbol) ifTrue: [^self refuseNode: i because: i name , ' est défini deux fois'].
    m globals at: i name asSymbol put: v value
  ]
  declareFunction: i in: m [
    | f |
    i classSide ifFalse: [^self refuseNode: i because: 'une fonction est une méthode de classe (' , m name , ' class >> …)'].
    i primitive = 0 ifFalse: [^self refuseNode: i because: 'pas de primitive dans le dialecte'].
    i pragmas do: [:p |
      ((self class functionPragmas includes: p selector) and: [p arguments isEmpty])
        ifFalse: [^self refuseNode: p because: 'pragma inconnu : <' , p selector , '>']].
    (m defines: i selector) ifTrue: [^self refuseNode: i because: m name , ' ' , i selector , ' est défini deux fois'].
    f := SysFunction module: m node: i.
    m functions at: i selector put: f.
    f isConstant ifTrue: [self declareConstant: f]
  ]
  "<constant> : ^littéral, sans argument"
  declareConstant: f [
    | st |
    st := f node statements.
    (f numArgs = 0 and: [st size = 1 and: [st first isReturn and: [st first value isLiteral
      and: [st first value isLiteralArray not and: [self isWordLiteral: st first value value]]]]])
      ifFalse: [^self refuseNode: f node because: 'une constante est ^littéral, sans argument'].
    f module constants at: f selector put: st first value value
  ]

  "--- deuxième passage : arbre étiqueté de chaque fonction (noms résolus)"
  convert: f [
    | body |
    module := f module. function := f.
    scopes := OrderedCollection new. temps := OrderedCollection new.
    self pushScope: f argumentNames.
    self pushScope: f node body temporaryNames.
    body := f node statements collect: [:s | self tree: s].
    f temporaryNames: temps asArray.
    f tree: {#function. body asArray. f node}
  ]
  pushScope: names [
    | syms |
    syms := names asArray collect: [:n | n asSymbol].
    syms do: [:n |
      (scopes anySatisfy: [:s | s includes: n]) ifTrue: [self refuseName: n because: n , ' masque une variable'].
      ((self isBuiltin: n) or: [(program moduleNamed: n) notNil or: [(program structNamed: n) notNil]])
        ifTrue: [self refuseName: n because: n , ' est un nom de module']].
    scopes addLast: syms asSet.
    (scopes size > 1) ifTrue: [temps addAll: syms]
  ]
  popScope [ scopes removeLast ]
  refuseName: n because: aString [ ^self refuseNode: function node because: aString ]
  tree: node [
    node isReturn ifTrue: [^{#return. self tree: node value. node}].
    node isAssignment ifTrue: [^{#assign. self variable: node variable. self tree: node value. node}].
    node isVariable ifTrue: [^self variable: node].
    node isLiteralArray ifTrue: [^{#lit. node literalArrayValue. node}].
    node isLiteral ifTrue: [^{#lit. node value. node}].
    node isBlock ifTrue: [^self block: node].
    node isCascade ifTrue: [^{#cascade. node}].
    node isBrace ifTrue: [^{#brace. (node children collect: [:c | self tree: c]) asArray. node}].
    node isMessage ifTrue: [^self message: node].
    ^{#other. node}
  ]
  block: node [
    | r |
    self pushScope: node argumentNames.
    self pushScope: (node temporaries asArray collect: [:v | v name]).
    r := {#block. node argumentNames asArray. (node statements collect: [:s | self tree: s]) asArray. node}.
    self popScope; popScope.
    ^r
  ]
  variable: node [
    | n |
    n := node name asSymbol.
    (scopes anySatisfy: [:s | s includes: n]) ifTrue: [^{#local. n. node}].
    (module globals includesKey: n) ifTrue: [^{#global. n. node}].
    n == #self ifTrue: [^{#self. node}].
    n == #true ifTrue: [^{#lit. 1. node}].
    n == #false ifTrue: [^{#lit. 0. node}].
    n == #nil ifTrue: [^{#bad. 'nil n''existe pas dans le dialecte (0, ou une constante du module)'. node}].
    (n == #super or: [n == #thisContext]) ifTrue: [^{#bad. n , ' hors du dialecte'. node}].
    (self isBuiltin: n) ifTrue: [^{#builtin. n. node}].
    (program moduleNamed: n) notNil ifTrue: [^{#module. n. node}].
    (program structNamed: n) notNil ifTrue: [^{#struct. n. node}].
    "fonction <expand> : un nom libre est un local de l'appelant (vérifié à l'expansion)"
    function isExpand ifTrue: [^{#local. n. node}].
    ^{#bad. 'nom inconnu : ' , n. node}
  ]
  message: node [
    | rcv args sel |
    sel := node selector.
    rcv := self tree: node receiver.
    args := (node arguments collect: [:a | self tree: a]) asArray.
    (rcv first == #builtin) ifTrue: [^self builtin: rcv first: sel args: args node: node].
    (rcv first == #self and: [(module defines: sel) and: [(module functionAt: sel) isConstant]])
      ifTrue: [^{#lit. module constants at: sel. node}].
    (rcv first == #module and: [| m f | m := program moduleNamed: (rcv at: 2). f := m functionAt: sel. f notNil and: [f isConstant]])
      ifTrue: [^{#lit. (program moduleNamed: (rcv at: 2)) constants at: sel. node}].
    ^{#send. sel. rcv. args. node}
  ]
  "appel d'une opération de la VM : littéraux exigés là où le Lisp les exige"
  builtin: rcv first: sel args: args node: node [
    | b |
    b := (rcv at: 2).
    ((builtins at: b) includes: sel) ifFalse: [^{#bad. b , ' ne connaît pas ' , sel. node}].
    (b == #Sys and: [sel == #trap:]) ifTrue: [
      (args first first == #lit and: [(args first at: 2) isInteger and: [(args first at: 2) >= 0]])
        ifFalse: [^{#bad. 'Sys trap: demande un entier littéral positif'. node}]].
    (b == #Lisp and: [args first first ~~ #lit or: [(args first at: 2) isString not or: [(args first at: 2) isSymbol]]])
      ifTrue: [^{#bad. 'Lisp ' , sel , ' demande le nom littéral (une chaîne)'. node}].
    ^{#send. sel. rcv. args. node}
  ]

  "--- troisième passage : la grammaire"
  check: f [
    module := f module. function := f.
    SysDialect ensureCompiled.
    (SysDialect new setAnalyzer: self) parse: {f tree} rule: #function
  ]

  "--- prédicats de la grammaire"
  isWordLiteral: v [
    v isInteger ifTrue: [^v between: -9223372036854775808 and: 9223372036854775807].
    v isCharacter ifTrue: [^true].
    ^v == true or: [v == false]
  ]
  "valeur d'un littéral : entier sur 64 bits, caractère (son code), chaîne (adresse de ses octets),
   symbole (adresse d'une fonction du module)"
  isValueLiteral: v [
    v isSymbol ifTrue: [^module defines: v].
    v isString ifTrue: [^true].
    ^self isWordLiteral: v
  ]
  isCaseKey: v [
    v isInteger ifTrue: [^v between: 0 and: 4095].
    ^v isArray and: [v notEmpty and: [v allSatisfy: [:k | k isInteger and: [k between: 0 and: 4095]]]]
  ]
  module: aSymbol defines: aSelector [
    | m |
    m := aSymbol isNil ifTrue: [module] ifFalse: [program moduleNamed: aSymbol].
    ^m notNil and: [m defines: aSelector]
  ]
  struct: aSymbol understands: aSelector [ ^(program structNamed: aSymbol) understands: aSelector ]
  isValueSelector: aSelector [ ^#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: aSelector ]
  isBinaryOperator: aSelector [
    ^#(#+ #- #* #quo: #rem: #bitAnd: #bitOr: #bitXor: #<< #>> #>>> #< #<= #> #>= #= #~= #== #~~) includes: aSelector
  ]
  isUnaryOperator: aSelector [ ^#(#negated #not #isZero) includes: aSelector ]
  isOverflowOperator: aSelector [ ^#(#+ #- #*) includes: aSelector ]

  "--- refus"
  refuseNode: node because: aString [
    | src start line col |
    src := program source. start := node start.
    start isNil ifTrue: [^SysDialectError signal: aString line: (node line ifNil: [1]) column: 1].
    line := 1. col := 1.
    1 to: (start min: src size) do: [:i | (src at: i) = Character nl ifTrue: [line := line + 1. col := 1] ifFalse: [col := col + 1]].
    ^SysDialectError signal: aString line: line column: col
  ]
  "élément que la grammaire n'a pu lire : la raison selon sa sorte"
  refuse: x [ ^self refuseNode: x last because: (self reasonFor: x) ]
  reasonFor: x [
    | tag sel |
    tag := x first.
    tag == #bad ifTrue: [^(x at: 2)].
    tag == #lit ifTrue: [
      (x at: 2) isFloat ifTrue: [^'pas de flottant littéral dans le dialecte (Float read:, ou ses bits)'].
      (x at: 2) isSymbol ifTrue: [^'fonction inconnue : #' , (x at: 2)].
      (x at: 2) isArray ifTrue: [^'tableau littéral hors du dialecte (seulement une clé de caseOf:)'].
      ^'littéral hors du dialecte : ' , (x at: 2) printString].
    tag == #cascade ifTrue: [^'cascade hors du dialecte'].
    tag == #brace ifTrue: [^'tableau {…} hors du dialecte (seulement dans caseOf:)'].
    tag == #block ifTrue: [^'bloc non inliné : seulement en argument de ifTrue:, and:, whileTrue:, to:do:, caseOf:…'].
    (tag == #module or: [tag == #struct or: [tag == #builtin]]) ifTrue: [^(x at: 2) , ' n''est pas une valeur'].
    tag == #self ifTrue: [^'self n''est pas une valeur (seulement le receveur d''un appel)'].
    (tag == #assign and: [(x at: 2) first == #bad]) ifTrue: [^((x at: 2) at: 2)].
    tag == #assign ifTrue: [^'affectation seulement à un local ou à une globale du module'].
    tag == #return ifTrue: [^'^ seulement en instruction'].
    tag == #send ifFalse: [^'construction hors du dialecte'].
    sel := (x at: 2).
    (#(#ifTrue: #ifFalse: #ifTrue:ifFalse: #ifFalse:ifTrue: #and: #or: #timesRepeat:) includes: sel)
      ifTrue: [^sel , ' demande des blocs littéraux sans argument'].
    (#(#whileTrue: #whileFalse: #whileTrue #whileFalse) includes: sel)
      ifTrue: [^sel , ' demande un bloc littéral sans argument en receveur (et en argument)'].
    (#(#to:do: #to:by:do:) includes: sel) ifTrue: [^sel , ' demande un bloc littéral à un argument (et un pas entier littéral non nul)'].
    (#(#caseOf: #caseOf:otherwise:) includes: sel) ifTrue: [^sel , ' demande {[clé] -> […]. …} : clés entières littérales de 0 à 4095'].
    sel == #ifOverflow: ifTrue: [^'ifOverflow: suit une addition, une soustraction ou une multiplication, avec un bloc littéral'].
    (x at: 3) first == #block ifTrue: [^'bloc non inliné : seulement en argument de ifTrue:, and:, whileTrue:, to:do:, caseOf:…'].
    (x at: 3) first == #module ifTrue: [^'fonction inconnue : ' , ((x at: 3) at: 2) , ' ' , sel].
    (x at: 3) first == #self ifTrue: [^'fonction inconnue : ' , module name , ' ' , sel].
    (x at: 3) first == #struct ifTrue: [^((x at: 3) at: 2) , ' n''a pas de champ pour ' , sel].
    (#(#// #\\) includes: sel) ifTrue: [^sel , ' hors du dialecte : quo: et rem: (division tronquée de la VM)'].
    ^'envoi dynamique hors du dialecte : ' , sel , ' (appels à un module, opérateurs, value… sur une fonction)'
  ]
]

"vérification de la forme : chaque construction permise est une règle ; ce qui reste est refusé avec sa
 raison par l'analyseur (grammaire totale : jamais rejouée)"
Grammar subclass: SysDialect [
  | analyzer |
  setAnalyzer: a [ analyzer := a ]
  SysDialect class >> grammar [ ^'
function   = {#function {stmt*} :n} -> [true]
stmt       = {#return expr :n} | expr
expr       = {#local :x :n}
           | {#global :x :n}
           | {#lit :v :n} ?[analyzer isValueLiteral: v]
           | {#assign assignable expr :n}
           | control
           | {#send :s {#module :m :r} {expr*} :n} ?[analyzer module: m defines: s]
           | {#send :s {#self :r} {expr*} :n} ?[analyzer module: nil defines: s]
           | {#send :s {#struct :t :r} {expr*} :n} ?[analyzer struct: t understands: s]
           | {#send :s {#builtin :b :r} {expr*} :n}
           | {#send :s ?[analyzer isValueSelector: s] {#local :f :r} {expr*} :n}
           | {#send :s ?[analyzer isBinaryOperator: s] expr {expr} :n}
           | {#send :s ?[analyzer isUnaryOperator: s] expr {end} :n}
           | :x -> [analyzer refuse: x]
assignable = {#local :x :n} | {#global :x :n}
control    = {#send #"ifTrue:" expr {block0} :n}
           | {#send #"ifFalse:" expr {block0} :n}
           | {#send #"ifTrue:ifFalse:" expr {block0 block0} :n}
           | {#send #"ifFalse:ifTrue:" expr {block0 block0} :n}
           | {#send #"and:" expr {block0} :n}
           | {#send #"or:" expr {block0} :n}
           | {#send #"whileTrue:" block0 {block0} :n}
           | {#send #"whileFalse:" block0 {block0} :n}
           | {#send #whileTrue block0 {end} :n}
           | {#send #whileFalse block0 {end} :n}
           | {#send #"timesRepeat:" expr {block0} :n}
           | {#send #"to:do:" expr {expr block1} :n}
           | {#send #"to:by:do:" expr {expr step block1} :n}
           | {#send #"caseOf:" expr {{#brace {case+} :b}} :n}
           | {#send #"caseOf:otherwise:" expr {{#brace {case+} :b} block0} :n}
           | {#send #"ifOverflow:" {#send :o ?[analyzer isOverflowOperator: o] expr {expr} :m} {block0} :n}
block0     = {#block {end} {stmt*} :n}
block1     = {#block {:a} {stmt*} :n}
step       = {#lit :v :n} ?[v isInteger and: [v ~= 0]]
case       = {#send #"->" {#block {end} {{#lit :k :m}} :b} {block0} :n} ?[analyzer isCaseKey: k]
' ]
]

Eval [ SysDialect compileGrammar ]

"requires: Array Character Dictionary Error Grammar Object OrderedCollection Set StClassNode StClassVariableNode StInstanceVariablesNode StParser"
