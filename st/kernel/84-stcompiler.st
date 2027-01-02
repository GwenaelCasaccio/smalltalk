"Compilateur Smalltalk écrit en Smalltalk, étapes 4 et 5 : portées et génération de bytecodes.
 StCompiler parcourt l'arbre (84-stast.st) comme le générateur du runtime (st/70-codegen.lisp)
 et produit les mêmes CompiledMethod, octet pour octet : mêmes bytecodes (st/20-bytecode.lisp),
 littéraux dans le même ordre (dédoublonnés par identité), même hauteur de pile, mêmes lignes,
 mêmes noms de cases, mêmes méthodes rapides ; les globales inconnues sont créées au même moment.
 Portées : un StFrame par vrai contexte (méthode ou bloc non inliné) ; les blocs inlinés
 (ifTrue:, and:, whileTrue:, to:do: …) prennent des cases du frame englobant ; binds = pile des
 liaisons visibles (nom, frame, case), tronquée en sortie de portée. Un ^ dans un vrai bloc est
 un retour non local (RETURN_HOME puis BLOCK_RETURN).
 Erreurs : la première est gardée (errorMessage, errorLine) et la génération continue, comme
 dans le runtime ; le résultat est alors nil.
 Mode vérification (checkMethod:ivars:classVars:globals:) : les noms sont résolus par des
 tableaux de noms (modèle) au lieu des classes et des globales vivantes, rien n'est créé ni
 installé ; une majuscule inconnue est un avertissement (warnings)."
"opcodes (numéros de st/20-bytecode.lisp), partagés par l'assembleur et le générateur"
Object subclass: StBytecodes [

  PushSelf := 0. PushNil := 1. PushTrue := 2. PushFalse := 3. PushLit := 4. PushTemp := 5.
  PushIvar := 6. PushGlobal := 7. PushOuter := 8. StoreTemp := 9. StoreIvar := 10.
  StoreGlobal := 11. StoreOuter := 12. Pop := 13. Dup := 14. Send := 15. SuperSend := 16.
  ReturnTop := 17. ReturnSelf := 18. BlockReturn := 19. Jump := 20. JumpFalse := 21.
  JumpTrue := 22. PushBlock := 23. SendArith := 26. ReturnHome := 27. SendSpecial := 28.
  "réservés aux méthodes optimisées (JIT adaptatif, st/32-optimized.lisp) : jamais émis par le
   compilateur, seulement par l'optimiseur"
  TestClass := 29. PushIvarOf := 30. StoreIvarOf := 31. PushContext := 32. IntArith := 33.
  "genre des opérandes de chaque opcode : 0 aucun, 1 un octet, 2 deux octets, 3 adresse sur 16 bits"
  Kinds := #(0 0 0 0 1 1 1 1 2 1 1 1 2 0 0 2 2 0 0 0 3 3 3 1 0 0 2 0 2 1 2 2 0 2).
  "opérations de SEND_ARITH (chemin rapide)"
  ArithOps := #(#+ #- #< #> #<= #>= #= #~= #* #==).
  "sélecteurs envoyés par SEND_SPECIAL (special-sels de st/20-bytecode.lisp)"
  SpecialSels := #(#at: #at:put: #size #basicAt: #basicAt:put: #basicSize #class #\\ #// #bitAnd: #bitOr: #bitXor: #bitShift:).

  "effet de op sur la hauteur de pile (y : nombre d'arguments des envois ; op-delta de 20-bytecode.lisp)"
  delta: op y: y [
    op <= PushOuter ifTrue: [^1].
    op = PushBlock ifTrue: [^1].
    (op = TestClass or: [op = PushIvarOf or: [op = PushContext]]) ifTrue: [^1].
    op = Pop ifTrue: [^-1].
    op = Dup ifTrue: [^1].
    (op = Send or: [op = SuperSend or: [op = SendSpecial]]) ifTrue: [^0 - y].
    (op = SendArith or: [op = IntArith]) ifTrue: [^-1].
    (op = ReturnTop or: [op = BlockReturn]) ifTrue: [^-1].
    (op = JumpFalse or: [op = JumpTrue]) ifTrue: [^-1].
    ^0
  ]
]

StBytecodes subclass: StAssembler [
  | nargs ntemps code lits depth maxDepth lines names |
  StAssembler class >> nargs: n [ ^self new setNargs: n ]
  "rang par identité (Symbol>>= est l'identité) : appelés pour chaque envoi compilé"
  StAssembler class >> arithIndexOf: aSymbol [ 1 to: ArithOps size do: [:i | (ArithOps at: i) == aSymbol ifTrue: [^i - 1]]. ^-1 ]
  StAssembler class >> isSpecial: aSymbol [
    | s |
    s := aSymbol asSymbol.
    1 to: SpecialSels size do: [:i | (SpecialSels at: i) == s ifTrue: [^true]].
    ^false
  ]
  setNargs: n [
    nargs := n. ntemps := 0.
    code := OrderedCollection new. lits := OrderedCollection new.
    depth := 0. maxDepth := 0.
    lines := OrderedCollection new. names := OrderedCollection new
  ]
  ntemps: n [ ntemps := n ]
  pc [ ^code size ]
  depth [ ^depth ]
  depth: n [ depth := n ]
  "note la ligne (relative) des bytecodes émis à partir d'ici, si elle change"
  noteLine: n [ (n > 0 and: [lines isEmpty or: [lines last ~= n]]) ifTrue: [lines add: code size; add: n] ]
  "nom de la case idx du contexte"
  name: aSymbol at: idx [ [names size <= idx] whileTrue: [names add: nil]. names at: idx + 1 put: aSymbol ]
  "indice du littéral (ajouté s'il n'y est pas, par identité)"
  literal: anObject [
    1 to: lits size do: [:i | (lits at: i) == anObject ifTrue: [^i - 1]].
    lits add: anObject.
    ^lits size - 1
  ]
  "émet op et ses opérandes ; rend la position (à partir de 0) du premier opérande"
  op: op x: x y: y [
    | k p |
    k := Kinds at: op + 1.
    code add: op.
    p := code size.
    k = 1 ifTrue: [code add: x].
    k = 2 ifTrue: [code add: x; add: y].
    k = 3 ifTrue: [code add: (x bitAnd: 255); add: (x bitShift: -8)].
    depth := depth + (self delta: op y: y).
    depth > maxDepth ifTrue: [maxDepth := depth].
    ^p
  ]
  "saut en avant : adresse fixée par patch:"
  jumpForward: op [ ^self op: op x: 0 y: 0 ]
  patch: p [
    | here |
    here := code size.
    code at: p + 1 put: (here bitAnd: 255).
    code at: p + 2 put: (here bitShift: -8).
    ^here
  ]
  "la CompiledMethod (sélecteur, classe) ; primitive 0, sans source"
  finishSelector: sel class: owner [
    | m bytes |
    m := CompiledMethod basicNew.
    bytes := ByteArray new: code size.
    1 to: code size do: [:i | bytes at: i put: (code at: i)].
    m instVarAt: 1 put: nargs.
    m instVarAt: 2 put: ntemps.
    m instVarAt: 3 put: maxDepth + 2.
    m instVarAt: 4 put: lits asArray.
    m instVarAt: 5 put: bytes.
    m instVarAt: 6 put: sel.
    m instVarAt: 7 put: owner.
    m instVarAt: 8 put: 0.
    m instVarAt: 9 put: nil.
    m instVarAt: 10 put: lines asArray.
    m instVarAt: 11 put: (names collect: [:n | n isNil ifTrue: [nil] ifFalse: [n asString]]) asArray.
    ^m
  ]
]

"vrai contexte : son assembleur, le frame englobant, ses cases (arguments compris)"
Object subclass: StFrame [
  | asm parent nslots nargs isBlock |
  StFrame class >> asm: a parent: f nargs: n block: aBoolean [ ^self new setAsm: a parent: f nargs: n block: aBoolean ]
  setAsm: a parent: f nargs: n block: aBoolean [ asm := a. parent := f. nslots := n. nargs := n. isBlock := aBoolean ]
  asm [ ^asm ]
  parent [ ^parent ]
  nslots [ ^nslots ]
  nslots: n [ nslots := n ]
  nargs [ ^nargs ]
  isBlock [ ^isBlock ]
]

StBytecodes subclass: StCompiler [
  | frame binds theClass ivars failed message line errorLine isDoIt baseLine depth checking checkClassVars checkGlobals warnings curAsm view syms scope implicitComponent strict bindNames |
  MaxDepth := 1000.
  QuickSelf := -1. QuickGetter := -2. QuickSetter := -1000. QuickConst := -1000000.

  "--- entrées (texte)"
  "compile la méthode (source GNU sel [ corps ] ou Smalltalk-80) dans aClass et l'installe ;
   rend la CompiledMethod, ou un StCompileError (line, messageText) en cas d'erreur"
  StCompiler class >> compile: aString in: aClass [ ^self compile: aString in: aClass install: true ]
  StCompiler class >> compile: aString in: aClass install: aBoolean [ ^self compile: aString in: aClass install: aBoolean view: nil symbols: nil ]
  "#(ligne message) si aString (une méthode de aClass) nomme une variable inconnue, sinon nil ;
   rien n'est installé ni créé (les autres erreurs sont laissées au compilateur qui installera)"
  StCompiler class >> undeclaredNameIn: aString for: aClass [
    | node c m |
    node := [StParser parseMethod: aString] on: StParseError do: [:e | nil].
    node isNil ifTrue: [^nil].
    c := self new.
    c strict: true.
    m := c compileMethod: node in: aClass install: false.
    m isNil ifFalse: [^nil].
    ^(c errorMessage notNil and: [c errorMessage startsWith: 'undeclared variable '])
      ifTrue: [{c errorLine. c errorMessage}]
      ifFalse: [nil]
  ]
  "méthode d'une classe d'un module instancié dans un vat : contre sa vue et sa table de symboles"
  StCompiler class >> compile: aString in: aClass view: aView symbols: aVatSymbols [
    ^self compile: aString in: aClass install: true view: aView symbols: aVatSymbols
  ]
  StCompiler class >> compile: aString in: aClass install: aBoolean view: aView symbols: aVatSymbols [
    | node c m err |
    node := [StParser parseMethod: aString] on: StParseError do: [:e | err := StCompileError line: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    c := self new.
    c view: aView.
    c symbols: aVatSymbols.
    m := c compileMethod: node in: aClass install: aBoolean.
    ^m isNil ifTrue: [StCompileError line: c errorLine message: c errorMessage] ifFalse: [m]
  ]
  "méthode compilée avec la portée d'un composant (classes par composition, 83-composite.st) :
   #(champs refs sélecteur sansSuper), comme la prim 143 à trois arguments"
  StCompiler class >> compile: aString in: aClass scope: aScope [
    | node c m err |
    node := [StParser parseMethod: aString] on: StParseError do: [:e | err := StCompileError line: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    c := self new.
    c scope: aScope.
    m := c compileMethod: node in: aClass install: true.
    ^m isNil ifTrue: [StCompileError line: c errorLine message: c errorMessage] ifFalse: [m]
  ]
  "do-it (| t | instructions) compilé dans aClass (accès aux variables d'instance du receveur) ;
   rend la CompiledMethod (sélecteur #doit, texte en source) ou un StCompileError"
  StCompiler class >> compileDoIt: aString in: aClass [ ^self compileDoIt: aString in: aClass view: nil ]
  "idem, toute erreur rendue en StCompileError (appel depuis le runtime : conteneur démarré à vide,
   58-vmworld.lisp, sans gestionnaire au-dessus)"
  StCompiler class >> compileDoItOrError: aString in: aClass [
    ^[self compileDoIt: aString in: aClass] on: Error do: [:e | StCompileError line: 0 message: e messageText]
  ]
  "do-it d'une demande du parent d'un conteneur (VmWorld class>>handle:, VatBootstrap>>evaluate: ;
   épique #299, étape 7d) : la CompiledMethod, ou {ligne. message} ; sous scellé, les noms existants
   se lisent (prim 237), une globale nouvelle est refusée"
  StCompiler class >> compileRequest: aString [
    | r |
    r := self compileDoItOrError: aString in: UndefinedObject.
    (r isKindOf: StCompileError) ifTrue: [^{r line. r messageText}].
    ^r
  ]
  "idem, noms libres résolus dans la vue (Array d'Associations à clé Symbol ; vats légers, étape 4) :
   absent = erreur de link, liaison partagée (l'Association de la globale) non affectable"
  StCompiler class >> compileDoIt: aString in: aClass view: aView [ ^self compileDoIt: aString in: aClass view: aView symbols: nil ]
  "idem, sélecteurs et littéraux symboles pris dans la table de symboles d'un vat (VatSymbols)"
  StCompiler class >> compileDoIt: aString in: aClass view: aView symbols: aVatSymbols [
    | node c m err |
    node := [StParser parseDoIt: aString] on: StParseError do: [:e | err := StCompileError line: e line message: e messageText. nil].
    err isNil ifFalse: [^err].
    c := self new.
    c view: aView.
    c symbols: aVatSymbols.
    m := c compileDoItTemporaries: node temporaries statements: node statements in: aClass.
    m isNil ifTrue: [^StCompileError line: c errorLine message: c errorMessage].
    m instVarAt: 9 put: aString.
    ^m
  ]
  "amorce par le compilateur Smalltalk (st --bootstrap smalltalk) : chaque méthode des classes du
   noyau recompilée et réinstallée depuis le texte d'origine de son fichier (les Eval ne sont pas
   réexécutés) ; rend le nombre de méthodes, ou signale la première erreur"
  StCompiler class >> recompileKernel [
    | n |
    n := 0.
    World kernelFileNames do: [:f |
      (StParser parseProgram: (World kernelSource: f)) items do: [:it |
        (it isKindOf: StClassNode) ifTrue: [| cls |
          cls := (self primGlobalAt: it name create: false) ifNotNil: [:g | g value].
          it methods do: [:m | | target c |
            target := (it kind == #classExtend or: [m classSide]) ifTrue: [cls class] ifFalse: [cls].
            c := self new.
            (c compileMethod: m in: target install: true) isNil
              ifTrue: [self error: f , ' : ' , c errorMessage].
            n := n + 1]]]].
    ^n
  ]
  "échec : pas un nom, ou primitive refusée (création d'une globale dans un conteneur scellé)"
  StCompiler class >> primGlobalAt: aName create: aBoolean [
    <primitive: #stCompilerGlobalAtCreate>
    (aName isString and: [aBoolean == true]) ifTrue: [^self error: 'new global refused: ' , aName].
    ^self error: 'primGlobalAt:create: needs a name'
  ]

  errorMessage [ ^message ]
  errorLine [ ^errorLine ]
  failed [ ^failed ]
  warnings [ ^warnings ]

  "--- état"
  reset: aClass [
    depth := 0. failed := false. message := nil. line := 0. errorLine := 0.
    theClass := aClass.
    ivars := (aClass isNil or: [aClass class == Metaclass]) ifTrue: [nil] ifFalse: [aClass instVarAt: 7].
    "portée d'un composant : seuls ses champs sont visibles (rang à nil : caché)"
    (scope notNil and: [(scope at: 1) notNil]) ifTrue: [ivars := scope at: 1].
    implicitComponent := scope isNil and: [self isComponentClass: aClass].
    binds := OrderedCollection new.
    checking := false. warnings := OrderedCollection new
  ]
  fail: msg [ failed ifFalse: [failed := true. message := msg. errorLine := line]. ^nil ]
  asm [ ^curAsm ]
  "frame courant (et son assembleur)"
  frame: aFrame [ frame := aFrame. curAsm := aFrame isNil ifTrue: [nil] ifFalse: [aFrame asm] ]
  emit: op [ ^self emit: op x: 0 y: 0 ]
  emit: op x: x [ ^self emit: op x: x y: 0 ]
  emit: op x: x y: y [
    line > 0 ifTrue: [curAsm noteLine: (1 max: 1 + (line - baseLine))].
    ^curAsm op: op x: x y: y
  ]
  literal: anObject [ | i | i := self asm literal: anObject. i > 255 ifTrue: [self fail: 'too many literals']. ^i ]
  emitLiteral: anObject [ ^self emit: PushLit x: (self literal: anObject) ]
  allocSlot [
    | i |
    i := frame nslots.
    i >= 255 ifTrue: [self fail: 'too many temporaries'].
    frame nslots: i + 1.
    ^i
  ]
  bind: aSymbol frame: aFrame index: idx [
    aFrame asm name: aSymbol at: idx.
    binds add: {aSymbol. aFrame. idx}.
    (bindNames isNil or: [bindNames size < binds size]) ifTrue: [| a |
      a := Array new: binds size * 2 + 8.
      bindNames isNil ifFalse: [1 to: bindNames size do: [:i | a at: i put: (bindNames at: i)]].
      bindNames := a].
    bindNames at: binds size put: aSymbol
  ]
  declare: names [ names do: [:n | self bind: n frame: frame index: self allocSlot] ]
  "la liaison la plus récente de ce nom ; bindNames : les noms de binds aux mêmes rangs (un tableau,
   parcouru sans envoi : chemin de chaque variable compilée)"
  findBind: aSymbol [ binds size to: 1 by: -1 do: [:i | (bindNames at: i) == aSymbol ifTrue: [^binds at: i]]. ^nil ]
  truncateBinds: n [ [binds size > n] whileTrue: [binds removeLast] ]
  frameDepth: target [ | f d | f := frame. d := 0. [f ~~ target and: [f notNil]] whileTrue: [f := f parent. d := d + 1]. ^d ]
  "même nom (Symbol ou String : mêmes octets ; sans allocation)"
  name: a is: b [ ^a == b or: [a size = b size and: [(a primCompare: b) = 0]] ]
  "indice (à partir de 0) de la variable d'instance, ou -1"
  ivarIndex: aSymbol [
    "la dernière de même nom (une sous-classe peut reprendre un nom) : parcours depuis la fin"
    ivars isNil ifTrue: [^-1].
    ivars size to: 1 by: -1 do: [:i | | n | n := ivars at: i. (n notNil and: [self name: n is: aSymbol]) ifTrue: [^i - 1]].
    ^-1
  ]
  "classe dont dépendent les variables de classe (l'instance d'une métaclasse)"
  classVarClass [ ^theClass class == Metaclass ifTrue: [theClass instVarAt: 6] ifFalse: [theClass] ]
  "Association de la variable de classe (chaîne des superclasses), ou nil"
  classVarAt: aSymbol [
    | c d |
    c := self classVarClass.
    [c notNil] whileTrue: [
      d := c instVarAt: 8.
      d isNil ifFalse: [d size to: 1 by: -1 do: [:i | (self name: (d at: i) key is: aSymbol) ifTrue: [^d at: i]]].
      c := c instVarAt: 1].
    ^nil
  ]

  "références de composant (refs de la portée ; local d'un composant compilé seul) : noms qui ne
   sont que des receveurs d'envois, compilés en PUSH_SELF + envoi de sélecteur , suffixe. Rang du nom
   dans les refs (1, 3…), 0 pour local implicite (suffixe nil), nil si ce n'en est pas une (un
   temporaire ou un argument de même nom l'emporte)"
  refIndex: aSymbol [
    "sans portée de composant, rien à chercher (chemin de chaque receveur d'envoi)"
    ((scope isNil or: [(scope at: 2) isNil]) and: [implicitComponent ~~ true]) ifTrue: [^nil].
    (self findBind: aSymbol) isNil ifFalse: [^nil].
    ^self unboundRefIndex: aSymbol
  ]
  "refIndex: d'un nom sans liaison (ni temporaire ni argument)"
  unboundRefIndex: aSymbol [
    | r |
    r := scope isNil ifTrue: [nil] ifFalse: [scope at: 2].
    r isNil ifFalse: [
      1 to: r size by: 2 do: [:i | (self name: (r at: i) is: aSymbol) ifTrue: [^i]].
      ^nil].
    (implicitComponent and: [aSymbol == #local]) ifTrue: [^0].
    ^nil
  ]
  "--- variables"
  genVariable: aSymbol [
    | b i |
    aSymbol == #self ifTrue: [^self emit: PushSelf].
    aSymbol == #nil ifTrue: [^self emit: PushNil].
    aSymbol == #true ifTrue: [^self emit: PushTrue].
    aSymbol == #false ifTrue: [^self emit: PushFalse].
    aSymbol == #super ifTrue: [self fail: 'super must be a message receiver'. ^self emit: PushNil].
    "thisContext : le contexte actif, rendu par la primitive 125 (nil primContext)"
    "pas pour le code d'un vat (table de symboles ou vue) : la chaîne des expéditeurs mènerait aux
     cadres de l'hôte ; le nom y est résolu comme une variable (not in the view)"
    (aSymbol == #thisContext and: [syms isNil and: [view isNil]])
      ifTrue: [self emit: PushNil. ^self emitSend: #primContext argc: 0 sup: false].
    b := self findBind: aSymbol.
    (b isNil and: [(self unboundRefIndex: aSymbol) notNil]) ifTrue: [
      self fail: 'component reference ' , aSymbol , ' is only a message receiver'.
      ^self emit: PushNil].
    b isNil ifFalse: [
      (b at: 2) == frame ifTrue: [^self emit: PushTemp x: (b at: 3)].
      ^self emit: PushOuter x: (self frameDepth: (b at: 2)) y: (b at: 3)].
    i := self ivarIndex: aSymbol.
    i >= 0 ifTrue: [^self emit: PushIvar x: i].
    ^self emit: PushGlobal x: (self literal: (self globalAssociation: aSymbol))
  ]
  "la valeur à stocker est au sommet de la pile (non dépilée)"
  genStore: aSymbol [
    | b i |
    b := self findBind: aSymbol.
    (#(#self #super #nil #true #false #thisContext) includes: aSymbol) ifTrue: [^self fail: 'cannot assign to a pseudo-variable'].
    (b isNil and: [(self unboundRefIndex: aSymbol) notNil]) ifTrue: [^self fail: 'cannot assign to a component reference'].
    b isNil ifFalse: [
      (b at: 2) == frame ifTrue: [^self emit: StoreTemp x: (b at: 3)].
      ^self emit: StoreOuter x: (self frameDepth: (b at: 2)) y: (b at: 3)].
    i := self ivarIndex: aSymbol.
    i >= 0 ifTrue: [^self emit: StoreIvar x: i].
    self viewStoreCheck: aSymbol.
    ^self emit: StoreGlobal x: (self literal: (self globalAssociation: aSymbol))
  ]
  isUppercase: aSymbol [ | c | c := aSymbol first value. ^c >= 65 and: [c <= 90] ]
  "Association d'une variable de classe ou d'une globale (créée selon le contexte)"
  globalAssociation: aSymbol [
    | a |
    checking ifTrue: [^self checkAssociation: aSymbol].
    view isNil ifFalse: [^self viewAssociation: aSymbol].
    a := self classVarAt: aSymbol.
    a isNil ifFalse: [^a].
    a := StCompiler primGlobalAt: aSymbol create: false.
    a isNil ifFalse: [^a].
    (strict == true and: [isDoIt not]) ifTrue: [^self fail: 'undeclared variable ' , aSymbol].
    ((self isUppercase: aSymbol) or: [isDoIt]) ifTrue: [^StCompiler primGlobalAt: aSymbol create: true].
    ^self fail: 'undefined variable ' , aSymbol
  ]
  "mode strict (étape 7 du plan « sans globales ») : un nom inconnu est une erreur au lieu d'une
   globale créée à nil"
  strict: aBoolean [ strict := aBoolean ]
  view: anArray [ view := anArray ]
  symbols: aVatSymbols [ syms := aVatSymbols ]
  "portée d'un composant (voir compile:in:scope:)"
  scope: anArray [ scope := anArray ]
  "classe d'un composant (hérite de la globale Component) : compilée seule, elle reçoit la portée
   implicite — local = self, pas de super (comme component-class? du runtime)"
  isComponentClass: aClass [
    | a |
    (aClass isNil or: [aClass class == Metaclass]) ifTrue: [^false].
    a := StCompiler primGlobalAt: #Component create: false.
    (a isNil or: [(a value isKindOf: Behavior) not]) ifTrue: [^false].
    ^aClass ~~ a value and: [aClass inheritsFrom: a value]
  ]
  refIndexOf: aNode [ ^aNode isVariable ifTrue: [self refIndex: aNode name] ifFalse: [nil] ]
  "sélecteur envoyé à la référence de rang k"
  refSelector: k for: aSymbol [
    | suffix |
    suffix := k = 0 ifTrue: [nil] ifFalse: [(scope at: 2) at: k + 1].
    ^suffix isNil ifTrue: [aSymbol] ifFalse: [(aSymbol , suffix) asSymbol]
  ]
  noSuper [ ^implicitComponent or: [scope notNil and: [(scope at: 4) == true]] ]
  "le symbole d'un sélecteur ou d'un littéral : celui du vat quand on compile pour lui"
  sym: aSymbol [ ^syms isNil ifTrue: [aSymbol] ifFalse: [syms intern: aSymbol] ]
  "méthode ou bloc compilé contre la table d'un vat : code d'un vat (comme cg-mark! du Lisp ; un grant:
   de l'hôte ne lui donne jamais de droits)"
  markVatCode: aMethod [ syms isNil ifFalse: [aMethod primMarkVatCode]. ^aMethod ]
  viewFind: aSymbol [ view do: [:a | (self name: a key is: aSymbol) ifTrue: [^a]]. ^nil ]
  viewAssociation: aSymbol [
    | a |
    a := self classVarAt: aSymbol.
    a isNil ifFalse: [^a].
    a := self viewFind: aSymbol.
    a isNil ifFalse: [^a].
    ^self fail: 'link error: ' , aSymbol , ' is not in the view'
  ]
  "affectation d'un nom de la vue : refusée pour une liaison partagée"
  viewStoreCheck: aSymbol [
    | a |
    (view isNil or: [(self classVarAt: aSymbol) notNil]) ifTrue: [^self].
    a := self viewFind: aSymbol.
    (a notNil and: [a == (StCompiler primGlobalAt: aSymbol create: false)])
      ifTrue: [self fail: 'link error: ' , aSymbol , ' is shared (read-only)']
  ]
  checkAssociation: aSymbol [
    | s |
    s := aSymbol asString.
    (checkClassVars anySatisfy: [:n | self name: n is: aSymbol]) ifTrue: [^nil].
    (checkGlobals anySatisfy: [:n | self name: n is: aSymbol]) ifTrue: [^nil].
    (self isUppercase: aSymbol) ifTrue: [(warnings anySatisfy: [:w | w = s]) ifFalse: [warnings add: s]. ^nil].
    ^self fail: 'undefined variable ' , aSymbol
  ]

  "--- littéraux (un objet neuf à chaque fois, comme literal-of du runtime)"
  literalOf: aNode [
    | v bytes a |
    aNode isLiteralArray ifTrue: [
      aNode isByteArray ifTrue: [
        bytes := ByteArray new: aNode contents size.
        aNode contents doWithIndex: [:n :i | bytes at: i put: n value].
        ^bytes].
      a := Array new: aNode contents size.
      aNode contents doWithIndex: [:n :i | a at: i put: (self literalOf: n)].
      ^a].
    v := aNode value.
    (v isString and: [v isSymbol not]) ifTrue: [^v copy].
    v isSymbol ifTrue: [^self sym: v].
    ^v
  ]

  "--- expressions"
  genExpression: aNode [
    depth := depth + 1.
    depth > MaxDepth
      ifTrue: [self fail: 'expression too deep']
      ifFalse: [self genExpression1: aNode].
    depth := depth - 1
  ]
  genExpression1: aNode [
    line := aNode line.
    aNode isLiteral ifTrue: [^self emitLiteral: (self literalOf: aNode)].
    aNode isVariable ifTrue: [^self genVariable: aNode name].
    aNode isAssignment ifTrue: [self genExpression: aNode value. ^self genStore: aNode variable name].
    aNode isMessage ifTrue: [^self genSend: aNode].
    aNode isCascade ifTrue: [^self genCascade: aNode].
    aNode isBlock ifTrue: [^self genBlock: aNode].
    aNode isBrace ifTrue: [^self genBrace: aNode].
    self fail: 'bad expression'.
    ^self emit: PushNil
  ]
  genArguments: nodes [ nodes do: [:n | self genExpression: n] ]
  isSuper: aNode [ ^aNode isVariable and: [aNode name == #super] ]
  genSendTo: rcv selector: sel arguments: args [
    | sup k |
    sup := self isSuper: rcv.
    k := self refIndexOf: rcv.
    (sup and: [self noSuper]) ifTrue: [self fail: 'super is not allowed in a component'].
    (sup or: [k notNil]) ifTrue: [self emit: PushSelf] ifFalse: [self genExpression: rcv].
    self genArguments: args.
    self emitSend: (k isNil ifTrue: [sel] ifFalse: [self refSelector: k for: sel]) argc: args size sup: sup
  ]
  "SEND_ARITH pour les sélecteurs binaires à chemin rapide, SEND_SPECIAL pour les sélecteurs courants"
  emitSend: sel argc: argc sup: sup [
    | k |
    k := (sup or: [argc ~= 1]) ifTrue: [-1] ifFalse: [StAssembler arithIndexOf: sel].
    sup ifTrue: [^self emit: SuperSend x: (self literal: (self sym: sel)) y: argc].
    k >= 0 ifTrue: [^self emit: SendArith x: (self literal: (self sym: sel)) y: k].
    (StAssembler isSpecial: sel) ifTrue: [^self emit: SendSpecial x: (self literal: (self sym: sel)) y: argc].
    ^self emit: Send x: (self literal: (self sym: sel)) y: argc
  ]
  genSend: aNode [
    (self genInline: aNode) ifFalse: [self genSendTo: aNode receiver selector: aNode selector arguments: aNode arguments]
  ]
  genCascade: aNode [
    | msgs rcv sup last k |
    msgs := aNode messages. rcv := aNode receiver.
    sup := self isSuper: rcv.
    k := self refIndexOf: rcv.
    (sup and: [self noSuper]) ifTrue: [self fail: 'super is not allowed in a component'].
    (sup or: [k notNil]) ifTrue: [self emit: PushSelf] ifFalse: [self genExpression: rcv].
    last := msgs size.
    msgs doWithIndex: [:m :i |
      i < last ifTrue: [self emit: Dup].
      self genArguments: m arguments.
      self emit: (sup ifTrue: [SuperSend] ifFalse: [Send])
        x: (self literal: (self sym: (k isNil ifTrue: [m selector] ifFalse: [self refSelector: k for: m selector])))
        y: m arguments size.
      i < last ifTrue: [self emit: Pop]]
  ]
  "{a. b} : Array basicNew: n puis basicAt:put:"
  genBrace: aNode [
    self emit: PushGlobal x: (self literal: (StCompiler primGlobalAt: #Array create: true)).
    self emitLiteral: aNode elements size.
    self emit: Send x: (self literal: #basicNew:) y: 1.
    aNode elements doWithIndex: [:e :i |
      self emit: Dup.
      self emitLiteral: i.
      self genExpression: e.
      self emit: Send x: (self literal: #basicAt:put:) y: 2.
      self emit: Pop]
  ]

  "--- instructions et corps"
  genReturn: aNode [
    line := aNode line.
    self genExpression: aNode value.
    "dans un vrai bloc : retour non local (la méthode englobante rend la valeur)"
    frame isBlock ifTrue: [^self emit: ReturnHome; emit: BlockReturn].
    self emit: ReturnTop
  ]
  "instructions dont la dernière laisse sa valeur (nil si vide ou si c'est un ^)"
  genBodyValue: stmts [
    | n |
    n := stmts size.
    n = 0 ifTrue: [^self emit: PushNil].
    1 to: n - 1 do: [:i | self genStatement: (stmts at: i)].
    stmts last isReturn
      ifTrue: [self genReturn: stmts last. self emit: PushNil]
      ifFalse: [self genExpression: stmts last]
  ]
  "bloc inliné (sans paramètre) : laisse sa valeur"
  genInlineBody: aBlockNode [
    | mark |
    mark := binds size.
    self declare: aBlockNode body temporaryNames.
    self genBodyValue: aBlockNode body statements.
    self truncateBinds: mark
  ]

  "inlined block (without parameter) whose value is dropped: its statements only"
  genInlineBodyEffect: aBlockNode [
    | mark |
    mark := binds size.
    self declare: aBlockNode body temporaryNames.
    aBlockNode body statements do: [:s | self genStatement: s].
    self truncateBinds: mark
  ]

  "--- vrais blocs"
  genBlock: aNode [
    | params saved mark a f m |
    params := aNode argumentNames.
    saved := frame. mark := binds size.
    a := StAssembler nargs: params size.
    f := StFrame asm: a parent: saved nargs: params size block: true.
    self frame: f.
    params doWithIndex: [:p :i | self bind: p frame: f index: i - 1].
    self declare: aNode body temporaryNames.
    self genBodyValue: aNode body statements.
    self emit: BlockReturn.
    a ntemps: f nslots - params size.
    m := self markVatCode: (a finishSelector: nil class: theClass).
    self frame: saved.
    self truncateBinds: mark.
    self emit: PushBlock x: (self literal: m)
  ]

  "--- structures de contrôle inlinées"
  isLiteralBlock: aNode args: n [ ^aNode isBlock and: [aNode numArgs = n] ]
  argument: aNode at: i isBlock: n [ ^self isLiteralBlock: (aNode arguments at: i) args: n ]
  "nil tests (#659, as in Pharo): a receiver that is neither super nor a component reference (those
   are sends to self) can be compared with nil by the sealed == (SEND_ARITH), without a send"
  canTestNil: rcv [ ^(self isSuper: rcv) not and: [(self refIndexOf: rcv) isNil] ]
  "#isNil or #notNil when aNode is such a unary send that is compiled inline, nil otherwise"
  nilTestOf: aNode [
    | sel |
    aNode isMessage ifFalse: [^nil].
    sel := aNode selector.
    ((sel == #isNil or: [sel == #notNil]) and: [self canTestNil: aNode receiver]) ifFalse: [^nil].
    ^sel
  ]
  "rcv == nil (true when it is nil)"
  genNilTest: rcv [
    self genExpression: rcv.
    self emit: PushNil.
    self emitSend: #== argc: 1 sup: false
  ]
  "condition of an inlined if, and:, or: ; true when the value left is its negation (x notNil
   leaves x == nil)"
  genCondition: rcv [
    | t |
    t := self nilTestOf: rcv.
    t isNil ifTrue: [self genExpression: rcv. ^false].
    self genNilTest: rcv receiver.
    ^t == #notNil
  ]
  genIf: rcv then: tb else: fb [
    | jf d je |
    jf := self asm jumpForward: ((self genCondition: rcv) ifTrue: [JumpTrue] ifFalse: [JumpFalse]).
    d := self asm depth.
    tb isNil ifTrue: [self emit: PushNil] ifFalse: [self genInlineBody: tb].
    je := self asm jumpForward: Jump.
    self asm depth: d.
    self asm patch: jf.
    fb isNil ifTrue: [self emit: PushNil] ifFalse: [self genInlineBody: fb].
    self asm patch: je
  ]
  "and: / or: : jop = saut quand le receveur décide, result = valeur alors"
  genShort: rcv block: blk jump: jop result: result [
    | j d je |
    j := self asm jumpForward: ((self genCondition: rcv)
      ifTrue: [jop = JumpFalse ifTrue: [JumpTrue] ifFalse: [JumpFalse]]
      ifFalse: [jop]).
    d := self asm depth.
    self genInlineBody: blk.
    je := self asm jumpForward: Jump.
    self asm depth: d.
    self asm patch: j.
    self emit: result.
    self asm patch: je
  ]
  "the loops leave nil; the ...Loop: variants leave nothing (statement position)"
  genWhileLoop: condBlock body: bodyBlock jump: jop [
    | top jx |
    top := self asm pc.
    self genInlineBody: condBlock.
    jx := self asm jumpForward: jop.
    bodyBlock isNil ifFalse: [self genInlineBodyEffect: bodyBlock].
    self emit: Jump x: top.
    self asm patch: jx
  ]
  genWhile: condBlock body: bodyBlock jump: jop [ self genWhileLoop: condBlock body: bodyBlock jump: jop. self emit: PushNil ]
  genWhile0Loop: condBlock jump: jop [
    | top |
    top := self asm pc.
    self genInlineBody: condBlock.
    self emit: jop x: top
  ]
  genWhile0: condBlock jump: jop [ self genWhile0Loop: condBlock jump: jop. self emit: PushNil ]
  genRepeatLoop: aBlock [
    | top |
    top := self asm pc.
    self genInlineBodyEffect: aBlock.
    self emit: Jump x: top
  ]
  genRepeat: aBlock [ self genRepeatLoop: aBlock. self emit: PushNil ]
  "rcv to: limit [by: step] do: [:i | …] ; step = entier littéral"
  genTo: rcv limit: limit step: step block: blk [ self genToLoop: rcv limit: limit step: step block: blk. self emit: PushNil ]
  genToLoop: rcv limit: limit step: step block: blk [
    | mark i lim top jx |
    mark := binds size.
    i := self allocSlot.
    lim := self allocSlot.
    self genExpression: rcv.
    self emit: StoreTemp x: i.
    self emit: Pop.
    self genExpression: limit.
    self emit: StoreTemp x: lim.
    self emit: Pop.
    top := self asm pc.
    self emit: PushTemp x: i.
    self emit: PushTemp x: lim.
    self emitSend: (step > 0 ifTrue: [#<=] ifFalse: [#>=]) argc: 1 sup: false.
    jx := self asm jumpForward: JumpFalse.
    self bind: blk argumentNames first frame: frame index: i.
    self genInlineBodyEffect: blk.
    self emit: PushTemp x: i.
    self emitLiteral: step.
    self emitSend: #+ argc: 1 sup: false.
    self emit: StoreTemp x: i.
    self emit: Pop.
    self emit: Jump x: top.
    self asm patch: jx.
    self truncateBinds: mark
  ]
  "rcv timesRepeat: [...] : the receiver is the limit of a counter from 1 (Integer>>timesRepeat:),
   the value is the receiver"
  genTimes: rcv block: blk [ self emit: PushTemp x: (self genTimesLoop: rcv block: blk) ]
  "the loop alone; answers the slot of the limit"
  genTimesLoop: rcv block: blk [
    | i lim top jx |
    i := self allocSlot.
    lim := self allocSlot.
    self genExpression: rcv.
    self emit: StoreTemp x: lim.
    self emit: Pop.
    self emitLiteral: 1.
    self emit: StoreTemp x: i.
    self emit: Pop.
    top := self asm pc.
    self emit: PushTemp x: i.
    self emit: PushTemp x: lim.
    self emitSend: #<= argc: 1 sup: false.
    jx := self asm jumpForward: JumpFalse.
    self genInlineBodyEffect: blk.
    self emit: PushTemp x: i.
    self emitLiteral: 1.
    self emitSend: #+ argc: 1 sup: false.
    self emit: StoreTemp x: i.
    self emit: Pop.
    self emit: Jump x: top.
    self asm patch: jx.
    ^lim
  ]
  "rcv ifNil: [...] : the receiver when it is not nil, else the block's value"
  genIfNil: rcv block: blk [
    | j |
    self genExpression: rcv.
    self emit: Dup.
    self emit: PushNil.
    self emitSend: #== argc: 1 sup: false.
    j := self asm jumpForward: JumpFalse.
    self emit: Pop.
    self genInlineBody: blk.
    self asm patch: j
  ]
  "ifNotNil:, ifNil:ifNotNil:, ifNotNil:ifNil: ; nilBlk nil: the value is nil when the receiver is
   nil. A one-argument notNilBlk binds its argument to a slot: the receiver is duplicated, compared
   with nil, and stored only on the not-nil path (the type inference of the bytecodes narrows the
   duplicate after the jump, TyBytecodeInferrer)"
  genIfNil: rcv then: nilBlk else: notNilBlk [
    | mark slot jf d je |
    notNilBlk numArgs = 0 ifTrue: [
      self genNilTest: rcv.
      jf := self asm jumpForward: JumpFalse.
      d := self asm depth.
      nilBlk isNil ifTrue: [self emit: PushNil] ifFalse: [self genInlineBody: nilBlk].
      je := self asm jumpForward: Jump.
      self asm depth: d.
      self asm patch: jf.
      self genInlineBody: notNilBlk.
      ^self asm patch: je].
    mark := binds size.
    slot := self allocSlot.
    self genExpression: rcv.
    self emit: Dup.
    self emit: PushNil.
    self emitSend: #== argc: 1 sup: false.
    nilBlk isNil
      ifTrue: [
        "nil: the duplicate (nil) is the value"
        je := self asm jumpForward: JumpTrue]
      ifFalse: [
        jf := self asm jumpForward: JumpFalse.
        d := self asm depth.
        self emit: Pop.
        self genInlineBody: nilBlk.
        je := self asm jumpForward: Jump.
        self asm depth: d.
        self asm patch: jf].
    self emit: StoreTemp x: slot.
    self emit: Pop.
    self bind: notNilBlk argumentNames first frame: frame index: slot.
    self genInlineBody: notNilBlk.
    self truncateBinds: mark.
    self asm patch: je
  ]
  "if in statement position: the branches leave nothing, a missing branch is only a jump"
  genIfEffect: rcv then: tb else: fb [
    | neg jf je |
    neg := self genCondition: rcv.
    tb isNil ifTrue: [
      jf := self asm jumpForward: (neg ifTrue: [JumpFalse] ifFalse: [JumpTrue]).
      self genInlineBodyEffect: fb.
      ^self asm patch: jf].
    jf := self asm jumpForward: (neg ifTrue: [JumpTrue] ifFalse: [JumpFalse]).
    self genInlineBodyEffect: tb.
    fb isNil ifTrue: [^self asm patch: jf].
    je := self asm jumpForward: Jump.
    self asm patch: jf.
    self genInlineBodyEffect: fb.
    self asm patch: je
  ]
  "inline the send of a statement whose value is dropped, leaving nothing; true if done (the same
   conditions as genInline:, for the ifs and loops only)"
  genInlineEffect: aNode [
    | rcv sel args |
    rcv := aNode receiver. sel := aNode selector. args := aNode arguments.
    (sel == #timesRepeat: and: [(self canTestNil: rcv) and: [self argument: aNode at: 1 isBlock: 0]])
      ifTrue: [self genTimesLoop: rcv block: args first. ^true].
    (sel == #ifTrue: and: [self argument: aNode at: 1 isBlock: 0]) ifTrue: [self genIfEffect: rcv then: args first else: nil. ^true].
    (sel == #ifFalse: and: [self argument: aNode at: 1 isBlock: 0]) ifTrue: [self genIfEffect: rcv then: nil else: args first. ^true].
    (sel == #ifTrue:ifFalse: and: [(self argument: aNode at: 1 isBlock: 0) and: [self argument: aNode at: 2 isBlock: 0]])
      ifTrue: [self genIfEffect: rcv then: args first else: args last. ^true].
    (sel == #ifFalse:ifTrue: and: [(self argument: aNode at: 1 isBlock: 0) and: [self argument: aNode at: 2 isBlock: 0]])
      ifTrue: [self genIfEffect: rcv then: args last else: args first. ^true].
    (sel == #whileTrue: and: [(self isLiteralBlock: rcv args: 0) and: [self argument: aNode at: 1 isBlock: 0]])
      ifTrue: [self genWhileLoop: rcv body: args first jump: JumpFalse. ^true].
    (sel == #whileFalse: and: [(self isLiteralBlock: rcv args: 0) and: [self argument: aNode at: 1 isBlock: 0]])
      ifTrue: [self genWhileLoop: rcv body: args first jump: JumpTrue. ^true].
    (sel == #whileTrue and: [self isLiteralBlock: rcv args: 0]) ifTrue: [self genWhile0Loop: rcv jump: JumpTrue. ^true].
    (sel == #whileFalse and: [self isLiteralBlock: rcv args: 0]) ifTrue: [self genWhile0Loop: rcv jump: JumpFalse. ^true].
    (sel == #repeat and: [self isLiteralBlock: rcv args: 0]) ifTrue: [self genRepeatLoop: rcv. ^true].
    (sel == #to:do: and: [self argument: aNode at: 2 isBlock: 1])
      ifTrue: [self genToLoop: rcv limit: args first step: 1 block: args last. ^true].
    (sel == #to:by:do: and: [(self argument: aNode at: 3 isBlock: 1) and: [(args at: 2) isLiteral
        and: [(args at: 2) isLiteralArray not and: [(args at: 2) value isInteger and: [(args at: 2) value ~= 0]]]]])
      ifTrue: [self genToLoop: rcv limit: args first step: (args at: 2) value block: args last. ^true].
    ^false
  ]
  "tente d'inliner l'envoi ; vrai si c'est fait"
  genInline: aNode [
    | rcv sel args step |
    rcv := aNode receiver. sel := aNode selector. args := aNode arguments.
    ((sel == #isNil or: [sel == #notNil or: [sel == #ifNil: or: [sel == #ifNotNil: or: [sel == #ifNil:ifNotNil:
        or: [sel == #ifNotNil:ifNil: or: [sel == #timesRepeat:]]]]]]) and: [self canTestNil: rcv]) ifTrue: [
      sel == #isNil ifTrue: [self genNilTest: rcv. ^true].
      "(x == nil) == false"
      sel == #notNil ifTrue: [self genNilTest: rcv. self emit: PushFalse. self emitSend: #== argc: 1 sup: false. ^true].
      (sel == #ifNil: and: [self argument: aNode at: 1 isBlock: 0]) ifTrue: [self genIfNil: rcv block: args first. ^true].
      (sel == #ifNotNil: and: [(self argument: aNode at: 1 isBlock: 0) or: [self argument: aNode at: 1 isBlock: 1]])
        ifTrue: [self genIfNil: rcv then: nil else: args first. ^true].
      (sel == #ifNil:ifNotNil: and: [(self argument: aNode at: 1 isBlock: 0)
          and: [(self argument: aNode at: 2 isBlock: 0) or: [self argument: aNode at: 2 isBlock: 1]]])
        ifTrue: [self genIfNil: rcv then: args first else: args last. ^true].
      (sel == #ifNotNil:ifNil: and: [(self argument: aNode at: 2 isBlock: 0)
          and: [(self argument: aNode at: 1 isBlock: 0) or: [self argument: aNode at: 1 isBlock: 1]]])
        ifTrue: [self genIfNil: rcv then: args last else: args first. ^true].
      (sel == #timesRepeat: and: [self argument: aNode at: 1 isBlock: 0]) ifTrue: [self genTimes: rcv block: args first. ^true]].
    (sel == #ifTrue: and: [self argument: aNode at: 1 isBlock: 0]) ifTrue: [self genIf: rcv then: args first else: nil. ^true].
    (sel == #ifFalse: and: [self argument: aNode at: 1 isBlock: 0]) ifTrue: [self genIf: rcv then: nil else: args first. ^true].
    (sel == #ifTrue:ifFalse: and: [(self argument: aNode at: 1 isBlock: 0) and: [self argument: aNode at: 2 isBlock: 0]])
      ifTrue: [self genIf: rcv then: args first else: args last. ^true].
    (sel == #ifFalse:ifTrue: and: [(self argument: aNode at: 1 isBlock: 0) and: [self argument: aNode at: 2 isBlock: 0]])
      ifTrue: [self genIf: rcv then: args last else: args first. ^true].
    (sel == #and: and: [self argument: aNode at: 1 isBlock: 0])
      ifTrue: [self genShort: rcv block: args first jump: JumpFalse result: PushFalse. ^true].
    (sel == #or: and: [self argument: aNode at: 1 isBlock: 0])
      ifTrue: [self genShort: rcv block: args first jump: JumpTrue result: PushTrue. ^true].
    (sel == #whileTrue: and: [(self isLiteralBlock: rcv args: 0) and: [self argument: aNode at: 1 isBlock: 0]])
      ifTrue: [self genWhile: rcv body: args first jump: JumpFalse. ^true].
    (sel == #whileFalse: and: [(self isLiteralBlock: rcv args: 0) and: [self argument: aNode at: 1 isBlock: 0]])
      ifTrue: [self genWhile: rcv body: args first jump: JumpTrue. ^true].
    (sel == #whileTrue and: [self isLiteralBlock: rcv args: 0]) ifTrue: [self genWhile0: rcv jump: JumpTrue. ^true].
    (sel == #whileFalse and: [self isLiteralBlock: rcv args: 0]) ifTrue: [self genWhile0: rcv jump: JumpFalse. ^true].
    (sel == #repeat and: [self isLiteralBlock: rcv args: 0]) ifTrue: [self genRepeat: rcv. ^true].
    (sel == #to:do: and: [self argument: aNode at: 2 isBlock: 1])
      ifTrue: [self genTo: rcv limit: args first step: 1 block: args last. ^true].
    (sel == #to:by:do: and: [(self argument: aNode at: 3 isBlock: 1) and: [(args at: 2) isLiteral
        and: [(args at: 2) isLiteralArray not and: [(args at: 2) value isInteger and: [(args at: 2) value ~= 0]]]]])
      ifTrue: [self genTo: rcv limit: args first step: (args at: 2) value block: args last. ^true].
    ^false
  ]

  "--- statements (after the inlining methods they use, callees first: the compiler recompiles
   itself in file order)"
  "aNode for its effect only: leaves nothing on the stack. A literal and a
   pseudo-variable (self, nil, true, false) emit nothing, and the control structures that are
   inlined emit no value to drop (#762: no PUSH_NIL; POP for an empty block)"
  genEffect1: aNode [
    line := aNode line.
    aNode isLiteral ifTrue: [^self].
    (aNode isVariable and: [#(#self #nil #true #false) includes: aNode name]) ifTrue: [^self].
    (aNode isMessage and: [self genInlineEffect: aNode]) ifTrue: [^self].
    self genExpression1: aNode.
    self emit: Pop
  ]
  genEffect: aNode [
    depth := depth + 1.
    depth > MaxDepth
      ifTrue: [self fail: 'expression too deep']
      ifFalse: [self genEffect1: aNode].
    depth := depth - 1
  ]
  "statement: its value is dropped; true if it was a ^"
  genStatement: aNode [
    aNode isReturn ifTrue: [self genReturn: aNode. ^true].
    self genEffect: aNode.
    ^false
  ]

  "--- méthodes"
  "méthode rapide (exécutée sans contexte) : -1 corps vide ou ^self, -2 - i ^ivar,
   -1000 - i ivar := argument, -1000000 - k constante (k : 0 ^nil, 1 ^true, 2 ^false,
   3 + j ^littéral j) ; 0 sinon"
  quickKindOf: m [
    | code n size op0 op1 op2 |
    code := m instVarAt: 5. n := m instVarAt: 1.
    size := code size.
    op0 := code at: 1.
    op1 := size > 1 ifTrue: [code at: 2] ifFalse: [-1].
    op2 := size > 2 ifTrue: [code at: 3] ifFalse: [-1].
    op0 = ReturnSelf ifTrue: [^QuickSelf].
    (op0 = PushSelf and: [op1 = ReturnTop]) ifTrue: [^QuickSelf].
    (n = 0 and: [op0 = PushIvar and: [op2 = ReturnTop]]) ifTrue: [^QuickGetter - op1].
    ((op0 between: PushNil and: PushFalse) and: [op1 = ReturnTop]) ifTrue: [^QuickConst - (op0 - PushNil)].
    (op0 = PushLit and: [op2 = ReturnTop]) ifTrue: [^QuickConst - (3 + op1)].
    "PUSH_TEMP 0, STORE_IVAR i, POP, RETURN_SELF : 6 octets"
    (n = 1 and: [size >= 6 and: [op0 = PushTemp and: [op1 = 0 and: [op2 = StoreIvar
        and: [(code at: 5) = Pop and: [(code at: 6) = ReturnSelf]]]]]])
      ifTrue: [^QuickSetter - (code at: 4)].
    ^0
  ]
  "corps d'une méthode dans un frame neuf : arguments, temporaires, instructions, ^self"
  genMethodBody: aMethodNode [
    | params a |
    params := aMethodNode argumentNames.
    a := StAssembler nargs: params size.
    self frame: (StFrame asm: a parent: nil nargs: params size block: false).
    params doWithIndex: [:p :i | self bind: p frame: frame index: i - 1].
    self declare: aMethodNode body temporaryNames.
    aMethodNode body statements do: [:s | self genStatement: s].
    self emit: ReturnSelf.
    a ntemps: frame nslots - params size.
    ^a
  ]
  "compile la méthode dans aClass ; l'installe si install ; rend la CompiledMethod ou nil
   (errorMessage, errorLine)"
  compileMethod: aMethodNode in: aClass install: install [
    | a cm sel |
    self reset: aClass.
    isDoIt := false.
    baseLine := aMethodNode line.
    a := self genMethodBody: aMethodNode.
    (view notNil and: [aMethodNode primitive ~= 0]) ifTrue: [self fail: 'primitive pragma not allowed in a vat'].
    failed ifTrue: [^nil].
    sel := (scope notNil and: [(scope at: 3) notNil]) ifTrue: [scope at: 3] ifFalse: [self sym: aMethodNode selector].
    cm := self markVatCode: (a finishSelector: sel class: aClass).
    cm instVarAt: 8 put: aMethodNode primitive.
    aMethodNode primitive = 0 ifTrue: [cm instVarAt: 8 put: (self quickKindOf: cm)].
    aMethodNode source isNil ifFalse: [cm instVarAt: 9 put: aMethodNode source].
    install ifTrue: [aClass primInstall: cm selector: sel].
    ^cm
  ]
  "instructions d'un Eval ou d'un do-it comme méthode #doit de aClass qui rend la valeur de la
   dernière ; une minuscule inconnue y est une globale"
  compileDoItTemporaries: temps statements: stmts in: aClass [
    | a |
    self reset: aClass.
    isDoIt := true.
    baseLine := 1.
    a := StAssembler nargs: 0.
    self frame: (StFrame asm: a parent: nil nargs: 0 block: false).
    self declare: (temps collect: [:v | v isSymbol ifTrue: [v] ifFalse: [v name]]).
    self genBodyValue: stmts.
    self emit: ReturnTop.
    a ntemps: frame nslots.
    failed ifTrue: [^nil].
    ^self markVatCode: (a finishSelector: #doit class: aClass)
  ]
  "vérifie la méthode contre un modèle (tableaux de noms) ; vrai si elle est correcte (sinon
   errorMessage, errorLine) ; avertissements dans warnings ; le code est jeté"
  checkMethod: aMethodNode ivars: ivarNames classVars: cvarNames globals: globalNames [
    self reset: nil.
    ivars := ivarNames.
    checking := true.
    checkClassVars := cvarNames.
    checkGlobals := globalNames.
    isDoIt := false.
    baseLine := aMethodNode line.
    self genMethodBody: aMethodNode.
    ^failed not
  ]
]

Error subclass: StCompileError [
  | line |
  StCompileError class >> line: n message: aString [ ^self new setLine: n message: aString ]
  setLine: n message: aString [ line := n. self messageText: aString ]
  line [ ^line ]
  isCompileError [ ^true ]
]

Object extend [ isCompileError [ ^false ] ]

Behavior extend [
  "installe une méthode (table des méthodes, cache vidé) ; prim 238"
  primInstall: aMethod selector: aSymbol [ ^self primInstall: aMethod selector: aSymbol mirror: StructureMirror system ]
  primInstall: aMethod selector: aSymbol mirror: aMirror [
    <primitive: #behaviorInstallSelectorMirror>
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    ((aMethod isKindOf: CompiledMethod) and: [aSymbol isSymbol]) ifTrue: [
      (aMethod primVerifyIn: self) ifNotNil: [:why | ^InvalidMethod new signal: 'invalid method: ' , why].
      "méthode scellée remplacée sans sa primitive (22-verify, sealed-conflict?)"
      ((self whichClassIncludesSelector: aSymbol) ifNotNil: [:d | | old | old := d compiledMethodAt: aSymbol. old isSealed and: [old primitive ~= aMethod primitive]]) == true
        ifTrue: [^InvalidMethod new signal: 'invalid method: sealed method (fast path): a redefinition must keep its primitive'].
      "primitive d'autorité sous un miroir atténué (22-verify, vf-prim-ok?)"
      ((aMethod primitive isInteger and: [aMethod primitive > 0]) and: [(Primitive genreOf: aMethod primitive) ~= 0])
        ifTrue: [^InvalidMethod new signal: 'invalid method: authority primitive needs the root structure mirror']].
    ^self error: 'primInstall:selector: failed'
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior ByteArray CompiledMethod Error InvalidMethod Metaclass Object OrderedCollection
  Primitive StClassNode StParseError StParser StructureMirror UndefinedObject World"
