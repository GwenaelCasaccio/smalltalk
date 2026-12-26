"Typage structurel graduel, étape 7 : intégration. TypeReport (compte rendu d'une vérification),
 TypeChecker checkClasses:in: (toute classe par le protocole des miroirs : système vivant, modèle,
 conteneur), commande des shells typecheck, Browser : problèmes de types au Ctrl-S (dans la barre
 d'état, sans empêcher la compilation : TypeChecker enabled:), menu « Vérifier les types de la
 classe » / « … du modèle » (liste des méthodes avec leurs problèmes)."

Object subclass: TypeReport [
  | title problems |
  TypeReport class >> title: aString problems: aCollection [ ^self new setTitle: aString problems: aCollection ]
  setTitle: aString problems: aCollection [ title := aString. problems := aCollection asArray ]
  title [ ^title ]
  problems [ ^problems ]
  size [ ^problems size ]
  isEmpty [ ^problems isEmpty ]
  isOk [ ^problems isEmpty ]
  do: aBlock [ problems do: aBlock ]
  summary [ ^title , ' : ' , (problems isEmpty ifTrue: ['aucun problème de types'] ifFalse: [problems size printString , ' problème(s) de types']) ]
  printOn: aStream [ aStream nextPutAll: self summary ]
  shellString [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: String new.
    s nextPutAll: self summary.
    problems do: [:p | s nextPutAll: nl; nextPutAll: '  '; nextPutAll: p printString].
    ^s contents
  ]
  displayString [ ^self shellString ]
]

TypeProblem extend [
  "miroir de la méthode (pour les outils), nil si inconnue"
  methodMirror [
    (methodClass isNil or: [selector isNil]) ifTrue: [^nil].
    methodClass isClassMirror ifTrue: [^methodClass methodAt: selector].
    ^(methodClass compiledMethodAt: selector ifAbsent: [nil]) ifNotNil: [:m | LiveEnvironment default mirrorOnMethod: m]
  ]
]

TypeChecker class extend [
  enabled [ ^Enabled ]
  enabled: aBoolean [ Enabled := aBoolean ]
  "classes données par leurs miroirs (côté instance), dans leur environnement : système vivant
   (checkClass:), ou modèle / conteneur : classes et annotations déclarées dans une copie de
   l'environnement standard, puis chaque méthode vérifiée ; problèmes avec leur miroir"
  checkClasses: classMirrors in: anEnvironment [
    | env r |
    anEnvironment isLive ifTrue: [
      r := OrderedCollection new.
      classMirrors do: [:c | r addAll: (self checkClass: c reflectee)].
      ^r asArray].
    env := TypeEnvironment standard fork.
    classMirrors do: [:c | self declareMirror: c env: env].
    r := OrderedCollection new.
    classMirrors do: [:c |
      {c. c classSide} do: [:side | | sources |
        sources := OrderedCollection new.
        side methodSourcesDo: [:sel :src | sources add: sel -> src].
        (sources asArray sort: [:a :b | a key <= b key]; yourself) do: [:a |
          a value isNil ifFalse: [| m |
            m := [StParser new parseMethod: a value] on: StParseError do: [:e | nil].
            m isNil ifFalse: [
              ((self new setEnv: env) checkMethodNode: m className: c name meta: side isMeta) do: [:p |
                p method: side name , '>>' , a key; methodClass: side selector: a key.
                r add: p]]]]]].
    ^r asArray
  ]
  declareMirror: c env: env [
    | info |
    info := env ensureClass: c name.
    c superclass isNil ifFalse: [info superRef isNil ifTrue: [info superRef: (TyRef name: c superclass name args: #())]].
    {c. c classSide} do: [:side |
      side methodSourcesDo: [:sel :src |
        src isNil ifFalse: [| m |
          m := [StParser new parseMethod: src] on: StParseError do: [:e | nil].
          m isNil ifFalse: [
            (info declaredSigFor: sel meta: side isMeta) isNil ifTrue: [env declareSig: (env anySigFor: sel) in: c name meta: side isMeta].
            [self declareFrom: m in: c name meta: side isMeta env: env] on: TypeSyntaxError do: [:e | nil]]]]].
    (c classSide includesSelector: #classTypes) ifTrue: [| m |
      m := [StParser new parseMethod: (c classSide sourceAt: #classTypes)] on: StParseError do: [:e | nil].
      m isNil ifFalse: [self declareClassPragmas: m pragmas in: c name env: env]]
  ]
  "problèmes d'une méthode compilée dans le système vivant (ses annotations relues d'abord) ; #()
   si la vérification est coupée ou échoue"
  "texte ajouté à un message : « — types : ligne 2 : … (+2, ⚠ dans le source, Alt-T) »"
  summaryOf: problems [
    | t |
    problems isEmpty ifTrue: [^''].
    t := ' — types : ligne ' , problems first line printString , ' : ' , problems first message.
    problems size > 1 ifTrue: [t := t , ' (+' , (problems size - 1) printString , ')'].
    ^t , ' ⚠ Alt-T'
  ]
  "problèmes des méthodes d'un changeset (ajoutées ou modifiées, classes déjà présentes du système
   vivant), chacun avec sa méthode"
  problemsOfChanges: aChangeList [
    | r |
    self enabled ifFalse: [^#()].
    r := OrderedCollection new.
    aChangeList changes do: [:ch | | cls src |
      cls := ch liveOwnerOrNil.
      src := ch methodSource.
      (cls notNil and: [src notNil]) ifTrue: [
        ([self checkMethod: src in: cls] on: Error do: [:e | #()]) do: [:p |
          p method: ch ownerName , '>>' , (ch selector ifNil: ['?']) asString. r add: p]]].
    ^r asArray
  ]
  problemsAfterCompiling: aSource in: aBehavior [
    self enabled ifFalse: [^#()].
    ^[TypeEnvironment standard forgetAnnotationsOf: aBehavior instanceClass.
      self checkMethod: aSource in: aBehavior] on: Error do: [:e | #()]
  ]
]

"--- commande des shells"
Command subclass: TypecheckCommand [
  helpText [ ^'typecheck class: Foo           check the types of a class (both sides)
  typecheck method: ''Foo>>bar''    one method (''Foo class>>bar'' for the class side)
  typecheck file: ''x.st''          a source file, checked without loading it
  typecheck source: ''…''           a source text (GNU class syntax, Eval)
  typecheck on / off              type problems shown when compiling in the Browser
  typecheck stats                 whole system : share of any, problems by kind, time (slow)
  typecheck baseline              whole system : one line per problem (Class>>sel, kind, message)
  typecheck facts                 whole system : type facts across methods (arguments from the call
                                  sites, instance variables, results), used by the checker (slow)
  typecheck factsOf: ''Agenda''     the same for one package ; typecheck noFacts : back to without
  typecheck suggest: Foo          annotations proposed by the facts for a class
  typecheck coverage              share of declared methods and instance variables, by package
  typecheck coverageOf: ''Agenda''  the same for one package
  typecheck declarationsOf: ''P''   declarations drawn from the facts for a package, to review
  typecheck extract: ''P''          types extracted by inference for a package, validated by the
                                  checker, as a separate declaration (nothing is written)
  typecheck contracts: Foo        run-time contracts for a class (or a package name) : guards on
                                  declared arguments and results, blame on the caller or the method
  typecheck contractsOff          every guarded method back to its original
types are written in pragmas: <args: #(''Integer'') returns: ''String | nil''>, <arg: #x type: ''T''>,
<var: #t type: ''Array<T>''>, <typeParams: ''T''> ; instance variables in a class method
classTypes [ <ivar: #a type: ''Integer''> ] ; <typeStrict> there : no implicit any in the class ;
untyped code is any (see docs/types.md)' ]
  value [ ^self help ]
  classNamed: x [
    | c |
    c := x isString ifTrue: [Smalltalk at: x asSymbol ifAbsent: [nil]] ifFalse: [x].
    (c isNil or: [(c isKindOf: Behavior) not]) ifTrue: [^RunError signal: 'typecheck: no class ' , x printString].
    ^c
  ]
  class: x [ | c | c := self classNamed: x. ^TypeReport title: c name problems: (TypeChecker checkClass: c instanceClass) ]
  method: aString [
    | i cname sel c meta src |
    i := aString indexOfSubstring: '>>'.
    i = 0 ifTrue: [^RunError signal: 'typecheck: Class>>selector expected'].
    cname := (aString copyFrom: 1 to: i - 1) trimSeparators.
    sel := (aString copyFrom: i + 2 to: aString size) trimSeparators asSymbol.
    meta := cname endsWith: ' class'.
    meta ifTrue: [cname := (cname copyFrom: 1 to: cname size - 6) trimSeparators].
    c := self classNamed: cname.
    meta ifTrue: [c := c class].
    src := c sourceCodeAt: sel.
    src isNil ifTrue: [^RunError signal: 'typecheck: no method ' , aString].
    ^TypeReport title: aString problems: (TypeChecker checkMethod: src in: c)
  ]
  file: aPath [ ^TypeReport title: aPath problems: (TypeChecker checkSource: (Fs read: aPath)) ]
  source: aString [ ^TypeReport title: 'source' problems: (TypeChecker checkSource: aString) ]
  on [ TypeChecker enabled: true. ^'type checking on (Browser)' ]
  off [ TypeChecker enabled: false. ^'type checking off (Browser)' ]
  printOn: aStream [ aStream nextPutAll: 'typecheck' ]
]

Eval [ Smalltalk at: 'typecheck' put: TypecheckCommand new ]

"--- pragmas de typage d'une méthode, à part de son texte (Browser : pragmas cachés)"
Object subclass: TypeAnnotations [
  | argNames args result temps tempNames typeParams |
  "pragmas de typage (signature, arguments, résultat, temporaires, paramètres) ; les autres restent"
  TypeAnnotations class >> isTypePragma: p [
    | k |
    k := (TySig selector: p selector args: #() result: nil) keywords.
    ^k anySatisfy: [:x | #('args:' 'returns:' 'return:' 'arg:' 'var:' 'typeParams:') includes: x]
  ]
  "#(annotations texte sans les pragmas de typage de la méthode), ou nil si le texte ne s'analyse pas"
  TypeAnnotations class >> strip: aString [
    | m ps a text |
    m := [StParser new parseMethod: aString] on: StParseError do: [:e | nil].
    m isNil ifTrue: [^nil].
    a := self new setArgs: (m argumentNames collect: [:n | n asString]) temps: (m temporaries collect: [:v | v name asString]).
    ps := m pragmas select: [:p | self isTypePragma: p].
    ps do: [:p | a readPragma: p].
    text := aString.
    (ps asSortedCollection: [:x :y | x start >= y start]) do: [:p | text := self remove: p start to: p stop from: text].
    ^{a. text}
  ]
  "retire [s, e) (octets à partir de 0) : toute la ligne si elle ne contient que ce pragma, sinon le
   pragma et un blanc qui le suit"
  TypeAnnotations class >> remove: s to: e from: t [
    | lf ls le blank e2 |
    lf := Character value: 10.
    blank := [:x | x allSatisfy: [:c | c = $  or: [c = (Character value: 9)]]].
    ls := s. [ls > 0 and: [(t at: ls) ~= lf]] whileTrue: [ls := ls - 1].
    le := e. [le < t size and: [(t at: le + 1) ~= lf]] whileTrue: [le := le + 1].
    ((blank value: (t copyFrom: ls + 1 to: s)) and: [(blank value: (t copyFrom: e + 1 to: le)) and: [le < t size]])
      ifTrue: [^(t copyFrom: 1 to: ls) , (t copyFrom: le + 2 to: t size)].
    e2 := (e < t size and: [(t at: e + 1) = $ ]) ifTrue: [e + 1] ifFalse: [e].
    ^(t copyFrom: 1 to: s) , (t copyFrom: e2 + 1 to: t size)
  ]
  setArgs: names temps: tnames [ argNames := names asArray. tempNames := tnames asArray. args := Dictionary new. temps := Dictionary new ]
  readPragma: p [
    | d |
    d := TypeChecker partsOf: p.
    (d includesKey: 'typeParams:') ifTrue: [typeParams := d at: 'typeParams:'].
    (d includesKey: 'args:') ifTrue: [(d at: 'args:') doWithIndex: [:t :i | (i <= argNames size and: [t ~= 'any']) ifTrue: [args at: (argNames at: i) put: t]]].
    (d includesKey: 'returns:') ifTrue: [result := d at: 'returns:'].
    (d includesKey: 'return:') ifTrue: [result := d at: 'return:'].
    ((d includesKey: 'arg:') and: [d includesKey: 'type:']) ifTrue: [args at: (d at: 'arg:') asString put: (d at: 'type:')].
    ((d includesKey: 'var:') and: [d includesKey: 'type:']) ifTrue: [temps at: (d at: 'var:') asString put: (d at: 'type:')]
  ]
  argNames [ ^argNames ]
  tempNames [ ^tempNames ]
  result [ ^result ]
  result: aString [ result := aString ]
  typeParams [ ^typeParams ]
  typeOfArg: n [ ^args at: n ifAbsent: [nil] ]
  typeOfTemp: n [ ^temps at: n ifAbsent: [nil] ]
  isEmpty [ ^self pragmaLines isEmpty ]
  "kind #result #arg #temp ; nil retire"
  set: kind name: n type: aString [
    kind == #result ifTrue: [^result := aString].
    kind == #arg ifTrue: [^aString isNil ifTrue: [args removeKey: n ifAbsent: [nil]] ifFalse: [args at: n put: aString]].
    ^aString isNil ifTrue: [temps removeKey: n ifAbsent: [nil]] ifFalse: [temps at: n put: aString]
  ]
  "copie limitée aux arguments et temporaires de la méthode (analysée) aMethodNode"
  restrictedTo: aMethodNode [
    | a |
    a := TypeAnnotations new setArgs: (aMethodNode argumentNames collect: [:n | n asString]) temps: (aMethodNode temporaries collect: [:v | v name asString]).
    a result: result.
    a setTypeParams: typeParams.
    a argNames do: [:n | (args includesKey: n) ifTrue: [a set: #arg name: n type: (args at: n)]].
    a tempNames do: [:n | (temps includesKey: n) ifTrue: [a set: #temp name: n type: (temps at: n)]].
    ^a
  ]
  setTypeParams: aString [ typeParams := aString ]
  "pragmas canoniques, un par ligne"
  pragmaLines [
    | r |
    r := OrderedCollection new.
    typeParams isNil ifFalse: [r add: '<typeParams: ' , typeParams quotedLiteral , '>'].
    argNames do: [:n | (args includesKey: n) ifTrue: [r add: '<arg: #' , n , ' type: ' , (args at: n) quotedLiteral , '>']].
    result isNil ifFalse: [r add: '<returns: ' , result quotedLiteral , '>'].
    tempNames do: [:n | (temps includesKey: n) ifTrue: [r add: '<var: #' , n , ' type: ' , (temps at: n) quotedLiteral , '>']].
    ^r asArray
  ]
  "#(texte avec les pragmas, TypeTextShift)"
  insertInto: text [
    | pl lf i line1 idx block indent l2 rest |
    pl := self pragmaLines.
    pl isEmpty ifTrue: [^{text. TypeTextShift none}].
    lf := String with: (Character value: 10).
    i := text indexOf: (Character value: 10).
    line1 := i = 0 ifTrue: [text] ifFalse: [text copyFrom: 1 to: i - 1].
    idx := line1 indexOf: $[.
    (idx > 0 and: [(line1 copyFrom: idx + 1 to: line1 size) trimSeparators notEmpty]) ifTrue: [
      block := pl inject: '' into: [:a :p | a , ' ' , p].
      ^{(text copyFrom: 1 to: idx) , block , (text copyFrom: idx + 1 to: text size). TypeTextShift inlineAtLine: 1 byte: idx size: block size}].
    i = 0 ifTrue: [^{text. TypeTextShift none}].
    rest := text copyFrom: i + 1 to: text size.
    l2 := (rest indexOf: (Character value: 10)) = 0 ifTrue: [rest] ifFalse: [rest copyFrom: 1 to: (rest indexOf: (Character value: 10)) - 1].
    indent := l2 trimSeparators isEmpty
      ifTrue: ['  ']
      ifFalse: [l2 copyFrom: 1 to: ((1 to: l2 size) detect: [:k | ((l2 at: k) = $  or: [(l2 at: k) = (Character value: 9)]) not] ifNone: [1]) - 1].
    indent isEmpty ifTrue: [indent := '  '].
    block := pl inject: '' into: [:a :p | a , indent , p , lf].
    ^{(text copyFrom: 1 to: i) , block , rest. TypeTextShift linesAfter: 1 count: pl size}
  ]
]

"déclarations tirées de la base de faits (épique #258, étape 8) : pragmas des arguments et du
 résultat d'une méthode, <ivar:type:> de classTypes ; seulement ce qui n'est pas déjà écrit, et
 seulement un type utile (ni any ni never). La méthode est recompilée avec ses pragmas ; les faits
 sont ceux du monde clos (à relire : un appelant hors de l'ensemble peut passer autre chose)."
Object subclass: TypeDeclarer [
  | facts |
  TypeDeclarer class >> facts: aTypeFacts [ ^self new setFacts: aTypeFacts ]
  setFacts: f [ facts := f ]
  isUseful: t [ ^t notNil and: [t isAny not and: [t isNever not]] ]
  "texte de la méthode avec les types ajoutés, nil s'il n'y a rien à ajouter"
  declaredSourceOf: aMethod [
    | r a args res n |
    aMethod primitive = 0 ifFalse: [^nil].
    r := TypeAnnotations strip: aMethod sourceString.
    r isNil ifTrue: [^nil].
    a := r at: 1.
    n := 0.
    args := facts argTypesOf: aMethod.
    res := facts resultOf: aMethod.
    (args notNil and: [args size = a argNames size]) ifTrue: [
      a argNames doWithIndex: [:nm :i |
        ((a typeOfArg: nm) isNil and: [self isUseful: (args at: i)]) ifTrue: [
          a set: #arg name: nm type: (args at: i) printString.
          n := n + 1]]].
    (a result isNil and: [self isUseful: res]) ifTrue: [
      a result: (res isSelfType ifTrue: ['self'] ifFalse: [res printString]).
      n := n + 1].
    n = 0 ifTrue: [^nil].
    ^(a insertInto: (r at: 2)) at: 1
  ]
  "recompile la méthode avec ses types ; rend le nombre de méthodes changées (0 ou 1)"
  declareMethod: aMethod [
    | src |
    src := self declaredSourceOf: aMethod.
    src isNil ifTrue: [^0].
    aMethod methodClass compile: src.
    self forget: aMethod methodClass.
    ^1
  ]
  "les environnements relisent les pragmas de la classe (vérificateur, couverture, base de faits)"
  forget: aBehavior [
    TypeEnvironment standard forgetAnnotationsOf: aBehavior instanceClass.
    facts env == TypeEnvironment standard ifFalse: [facts env forgetAnnotationsOf: aBehavior instanceClass]
  ]
  "texte de classTypes de la classe avec les variables d'instance tirées des faits, nil sinon"
  classTypesSourceOf: aClass [ ^self classTypesSourceOf: aClass ivars: (facts ivarDeclarationsOf: aClass) ]
  "iv : nom, type, nom, type…"
  classTypesSourceOf: aClass ivars: iv [
    | old body k |
    old := aClass class compiledMethodAt: #classTypes ifAbsent: [nil].
    "une déclaration déjà écrite (même après le calcul de la base) reste seule"
    body := WriteStream on: String new.
    1 to: iv size by: 2 do: [:i | (old notNil and: [(old sourceString indexOfSubstring: '<ivar: #' , (iv at: i) , ' ') > 0]) ifFalse: [body nextPutAll: ' <ivar: #'; nextPutAll: (iv at: i); nextPutAll: ' type: '; nextPutAll: (iv at: i + 1) quotedLiteral; nextPut: $>]].
    body contents isEmpty ifTrue: [^nil].
    old isNil ifTrue: [^'classTypes [' , body contents , ' ]'].
    k := old sourceString size.
    [k > 0 and: [(old sourceString at: k) ~= $]]] whileTrue: [k := k - 1].
    body := (old sourceString copyFrom: 1 to: k - 1) , body contents.
    [body notEmpty and: [body last isSeparator]] whileTrue: [body := body copyFrom: 1 to: body size - 1].
    ^body , ' ]'
  ]
  declareIvarsOf: aClass [
    | src |
    src := self classTypesSourceOf: aClass.
    src isNil ifTrue: [^0].
    aClass class compile: src.
    self forget: aClass.
    ^1
  ]
  "méthodes (des deux côtés) et variables d'instance de la classe : nombre de déclarations écrites"
  declareClass: aClass [
    | n |
    n := self declareIvarsOf: aClass.
    {aClass. aClass class} do: [:side |
      side selectors asArray do: [:sel | n := n + (self declareMethod: (side compiledMethodAt: sel))]].
    ^n
  ]
]

"validation des propositions (épique #279, étape 4) : chaque déclaration proposée par une base de
 faits (mode proposition : TypeFacts>>beOptimistic, observed:) est posée dans une copie de
 l'environnement de types (TypeEnvironment standard fork) et retenue seulement si le vérificateur ne
 signale rien de nouveau dans les classes qu'elle touche : la classe de la méthode et celles qui
 envoient son sélecteur (pour une variable : sa classe, ses sous-classes et les classes qui envoient
 un sélecteur de son nom) ; la méthode elle-même est vérifiée avec ses pragmas
 (TypeDeclarer>>declaredSourceOf:, la signature que donnera le code écrit). Les déclarations
 retenues restent posées : la suivante est validée avec elles. Rien n'est écrit dans le code.

   v := TypeProposals facts: f.  v validate.  v accepted.  v rejected.  v report"
Object subclass: TypeProposals [
  | facts env declarer accepted rejected senders time |
  TypeProposals class >> facts: aTypeFacts [ ^self new setFacts: aTypeFacts ]
  setFacts: f [
    facts := f.
    declarer := TypeDeclarer facts: f.
    accepted := OrderedCollection new.
    rejected := OrderedCollection new
  ]
  env [ ^env ifNil: [env := TypeEnvironment standard fork] ]
  "{description. raison (premier problème nouveau, nil si retenue). proposition}"
  accepted [ ^accepted ]
  rejected [ ^rejected ]
  "propositions : {#ivar. classe. nom. type} puis {#method. méthode. source avec pragmas}"
  proposals [
    | r cs |
    r := OrderedCollection new.
    cs := facts reportedClasses asArray sort: [:a :b | a printString <= b printString]; yourself.
    cs do: [:k | k isMeta ifFalse: [| iv |
      iv := facts ivarDeclarationsOf: k.
      1 to: iv size by: 2 do: [:i | r add: {#ivar. k. iv at: i. iv at: i + 1}]]].
    cs do: [:side | (side selectors asArray sort; yourself) do: [:sel | | m src |
      m := side compiledMethodAt: sel.
      ((side compositeProvenanceOf: sel) isNil and: [(facts isDeclared: sel in: side) not]) ifTrue: [
        src := [declarer declaredSourceOf: m] on: Error do: [:e | nil].
        src isNil ifFalse: [r add: {#method. m. src}]]]].
    ^r
  ]
  describe: p [
    ^(p at: 1) == #ivar
      ifTrue: [(p at: 2) name , '.' , (p at: 3) , ' : ' , (p at: 4)]
      ifFalse: [(p at: 2) methodClass name , '>>' , (p at: 2) selector , ' : ' , (self sigTextOf: p)]
  ]
  sigTextOf: p [ ^((TypeChecker sigOf: (StParser new parseMethod: (p at: 3))) ifNil: ['?']) printString ]
  validate [
    | ps t0 |
    t0 := Delay clock.
    ps := self proposals.
    self indexSendersOf: ps.
    ps do: [:p | | why |
      why := [self try: p] on: Error do: [:e | 'erreur : ' , e messageText printString].
      why isNil
        ifTrue: [accepted add: {self describe: p. nil. p}]
        ifFalse: [rejected add: {self describe: p. why. p}]].
    self settle.
    time := Delay clock - t0 // 1000
  ]
  "classes qui envoient chacun des sélecteurs en jeu : un seul parcours du système"
  indexSendersOf: ps [
    | want |
    want := IdentitySet new.
    ps do: [:p | want add: ((p at: 1) == #ivar ifTrue: [(p at: 3) asSymbol] ifFalse: [(p at: 2) selector])].
    senders := IdentityDictionary new.
    TypeStats allClasses do: [:c | {c. c class} do: [:side |
      side selectorsAndMethodsDo: [:s :m | m allLiteralsDo: [:l |
        (l isSymbol and: [want includes: l]) ifTrue: [(senders at: l ifAbsentPut: [IdentitySet new]) add: c]]]]]
  ]
  "classes à revérifier. Les expéditeurs d'un sélecteur défini par plus de trois classes ne sont
   revérifiés que dans la base (#run, #count : des centaines de classes l'envoient, presque toujours
   à autre chose) ; pour une variable, ceux de son accesseur s'il existe"
  touchedBy: p [
    | r k sel |
    r := IdentitySet new.
    (p at: 1) == #ivar
      ifTrue: [k := p at: 2. r add: k. r addAll: k allSubclasses.
        sel := (k includesSelector: (p at: 3) asSymbol) ifTrue: [(p at: 3) asSymbol] ifFalse: [nil]]
      ifFalse: [r add: (p at: 2) methodClass instanceClass. sel := (p at: 2) selector].
    sel isNil ifFalse: [| ss few |
      ss := senders at: sel ifAbsent: [#()].
      few := (TypeEnvironment standard definersOf: sel) size <= 3.
      ss do: [:c | (few or: [(facts reportedClasses includes: c) or: [facts reportedClasses includes: c class]]) ifTrue: [r add: c]]].
    ^r asArray
  ]
  "problèmes des classes, sans ceux de la méthode exclue ; clés sans les lignes"
  keysOf: classes except: aMethod [
    | r |
    r := Dictionary new.
    classes do: [:c | (TypeChecker checkClass: c env: self env) do: [:q |
      (aMethod notNil and: [q methodClass == aMethod methodClass and: [q selector == aMethod selector]]) ifFalse: [self count: (self keyOf: q) in: r]]].
    ^r
  ]
  count: k in: d [ d at: k put: (d at: k ifAbsent: [0]) + 1 ]
  keyOf: q [ ^(q method ifNil: ['']) , ' : ' , q message ]
  "nil si la proposition est retenue (elle reste posée), sinon le premier problème nouveau"
  try: p [
    | cs before after m old info news side |
    cs := self touchedBy: p.
    m := (p at: 1) == #method ifTrue: [p at: 2] ifFalse: [nil].
    cs do: [:c | self env loadAnnotationsOf: c].
    before := self keysOf: cs except: nil.
    (p at: 1) == #ivar
      ifTrue: [
        info := self env ensureClass: (p at: 2) name.
        old := info ivars at: (p at: 3) ifAbsent: [nil].
        info ivars at: (p at: 3) put: (TypeParser parse: (p at: 4)).
        self env noteChange: {(p at: 2) name asSymbol}]
      ifFalse: [
        side := m methodClass.
        info := self env ensureClass: side instanceClass name.
        old := (info sigs: side isMeta) at: m selector ifAbsent: [nil].
        (info sigs: side isMeta) at: m selector put: (TypeChecker sigOf: (StParser new parseMethod: (p at: 3))).
        self env noteChange: {m selector}].
    "les résultats inférés gardés peuvent dépendre de ce qui vient d'être déclaré (variable lue par
     un accesseur, résultat d'un appelé) : oubliés"
    self env forgetDerived.
    after := self keysOf: cs except: m.
    m isNil ifFalse: [
      (TypeChecker checkMethod: (p at: 3) in: side env: self env) do: [:q |
        q method: side name , '>>' , m selector. self count: (self keyOf: q) in: after]].
    news := after keys select: [:k | (after at: k) > (before at: k ifAbsent: [0])].
    news isEmpty ifTrue: [^nil].
    "retirée : l'environnement comme avant"
    (p at: 1) == #ivar
      ifTrue: [old isNil ifTrue: [info ivars removeKey: (p at: 3)] ifFalse: [info ivars at: (p at: 3) put: old].
        self env noteChange: {(p at: 2) name asSymbol}]
      ifFalse: [old isNil ifTrue: [(info sigs: side isMeta) removeKey: m selector] ifFalse: [(info sigs: side isMeta) at: m selector put: old].
        self env noteChange: {m selector}].
    self env forgetDerived.
    ^(news asSortedCollection: [:a :b | a <= b]) first
  ]
  "vérification d'ensemble : les retenues posées toutes à la fois dans une copie neuve ; tant qu'un
   problème nouveau apparaît dans une classe touchée, la retenue en cause est rejetée (celle de la
   méthode du problème, sinon une variable de sa classe, sinon la dernière retenue qui touche sa
   classe)"
  settle [
    | rounds news |
    rounds := 0.
    [rounds < 8 and: [(news := self togetherProblems) notEmpty]] whileTrue: [
      rounds := rounds + 1.
      news do: [:q | | a |
        a := self culpritOf: q.
        a isNil ifFalse: [
          accepted remove: a.
          rejected add: {a at: 1. 'ensemble : ' , (self keyOf: q). a at: 3}]]].
    env := nil
  ]
  culpritOf: q [
    | k |
    k := q methodClass.
    k isNil ifTrue: [^nil].
    accepted do: [:a | | p |
      p := a at: 3.
      ((p at: 1) == #method and: [(p at: 2) methodClass == k and: [(p at: 2) selector == q selector]]) ifTrue: [^a]].
    accepted do: [:a | | p |
      p := a at: 3.
      ((p at: 1) == #ivar and: [k instanceClass == (p at: 2) or: [k instanceClass inheritsFrom: (p at: 2)]]) ifTrue: [^a]].
    accepted reverseDo: [:a | ((self touchedBy: (a at: 3)) includes: k instanceClass) ifTrue: [^a]].
    ^nil
  ]
  "problèmes nouveaux (TypeProblem) des classes touchées par les retenues, posées ensemble"
  togetherProblems [
    | e0 e1 cs before r |
    accepted isEmpty ifTrue: [^#()].
    cs := IdentitySet new.
    accepted do: [:a | cs addAll: (self touchedBy: (a at: 3))].
    e0 := TypeEnvironment standard fork.
    before := Dictionary new.
    cs do: [:c | (TypeChecker checkClass: c env: e0) do: [:q | self count: (self keyOf: q) in: before]].
    e1 := TypeEnvironment standard fork.
    cs do: [:c | e1 loadAnnotationsOf: c].
    accepted do: [:a | | p info side |
      p := a at: 3.
      (p at: 1) == #ivar
        ifTrue: [(e1 ensureClass: (p at: 2) name) ivars at: (p at: 3) put: (TypeParser parse: (p at: 4))]
        ifFalse: [
          side := (p at: 2) methodClass.
          ((e1 ensureClass: side instanceClass name) sigs: side isMeta) at: (p at: 2) selector put: (TypeChecker sigOf: (StParser new parseMethod: (p at: 3)))]].
    e1 declarationsChanged; forgetDerived.
    r := OrderedCollection new.
    cs do: [:c | (TypeChecker checkClass: c env: e1) do: [:q | | k |
      k := self keyOf: q.
      (before at: k ifAbsent: [0]) > 0
        ifTrue: [before at: k put: (before at: k) - 1]
        ifFalse: [r add: q]]].
    ^r
  ]
  report [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'propositions retenues : '; print: accepted size; nextPutAll: ', rejetées : '; print: rejected size.
    time isNil ifFalse: [s nextPutAll: ' ('; print: time // 1000; nextPutAll: ' s d''horloge du processus)'].
    s nl.
    rejected do: [:r | s nextPutAll: '  rejetée '; nextPutAll: (r at: 1); nextPutAll: ' ; '; nextPutAll: (r at: 2); nl].
    ^s contents
  ]
]

"extraction des types (épique #279, étape 5) : base de faits en mode proposition sur des classes
 (avec les types observés si un TypeObserver est donné), propositions validées (TypeProposals),
 puis les déclarations retenues écrites, au choix, dans le code (pragmas des méthodes, classTypes)
 ou dans une déclaration à part (texte d'une sous-classe de TypeDeclarations, à relire et charger).

   x := TypeExtraction package: 'Agenda'.  x run.  x report.
   x declarationsSourceNamed: 'AgendaTypes'.   x writeToCode.
 Outils : st typecheck --extract --package P [--output F], le Browser (« Extraire les types… »,
 catégorie choisie, aperçu puis confirmation), le shell (typecheck extract: 'P')."
Object subclass: TypeExtraction [
  | classes observer facts proposals |
  TypeExtraction class >> classes: aCollection [ ^self new setClasses: aCollection ]
  TypeExtraction class >> package: aName [ ^self classes: (TypecheckCommand classesOfPackage: aName) ]
  setClasses: aCollection [ classes := aCollection asArray ]
  classes [ ^classes ]
  observer: aTypeObserver [ observer := aTypeObserver ]
  facts [ ^facts ]
  proposals [ ^proposals ]
  run [
    facts := TypeFacts on: classes.
    facts beOptimistic.
    observer isNil ifFalse: [facts observed: observer].
    facts run.
    proposals := TypeProposals facts: facts.
    proposals validate
  ]
  "propositions retenues : {#ivar. classe. nom. type} et {#method. méthode. source avec pragmas}"
  accepted [ ^proposals accepted collect: [:a | a at: 3] ]
  acceptedIvarsOf: aClass [
    | r |
    r := OrderedCollection new.
    self accepted do: [:p | ((p at: 1) == #ivar and: [(p at: 2) == aClass]) ifTrue: [r add: (p at: 3); add: (p at: 4)]].
    ^r asArray
  ]
  acceptedMethods [ ^self accepted select: [:p | (p at: 1) == #method] ]
  acceptedIvarClasses [
    | r |
    r := OrderedCollection new.
    self accepted do: [:p | ((p at: 1) == #ivar and: [(r includes: (p at: 2)) not]) ifTrue: [r add: (p at: 2)]].
    ^r
  ]
  report [ ^proposals report ]
  "écrit les déclarations retenues dans le code : rend le nombre de méthodes recompilées
   (classTypes compris)"
  writeToCode [
    | d n |
    d := TypeDeclarer facts: facts.
    n := 0.
    self acceptedIvarClasses do: [:k | | src |
      src := d classTypesSourceOf: k ivars: (self acceptedIvarsOf: k).
      src isNil ifFalse: [k class compile: src. d forget: k. n := n + 1]].
    self acceptedMethods do: [:p | | m |
      m := p at: 2.
      "une méthode changée depuis le calcul n'est pas écrasée"
      (m methodClass compiledMethodAt: m selector ifAbsent: [nil]) == m ifTrue: [
        m methodClass compile: (p at: 3). d forget: m methodClass. n := n + 1]].
    ^n
  ]
  "texte d'une déclaration à part (sous-classe de TypeDeclarations nommée aName), par classe"
  declarationsSourceNamed: aName [
    | s byClass names |
    byClass := Dictionary new.
    self accepted do: [:p | | k e |
      k := (p at: 1) == #ivar ifTrue: [p at: 2] ifFalse: [(p at: 2) methodClass].
      e := byClass at: k instanceClass name asString ifAbsentPut: [Array with: OrderedCollection new with: OrderedCollection new with: OrderedCollection new].
      (p at: 1) == #ivar
        ifTrue: [(e at: 1) add: (p at: 3); add: (p at: 4)]
        ifFalse: [(e at: (k isMeta ifTrue: [3] ifFalse: [2])) add: (TypeChecker sigOf: (StParser new parseMethod: (p at: 3))) printString]].
    names := byClass keys asArray sort; yourself.
    s := WriteStream on: String new.
    s nextPutAll: '"types extraits par inférence (TypeExtraction), validés par le vérificateur"'; nl.
    s nextPutAll: 'TypeDeclarations subclass: '; nextPutAll: aName; nextPutAll: ' ['; nl.
    s nextPutAll: '  declareIn: env ['.
    names doWithIndex: [:n :i | | e |
      e := byClass at: n.
      #(1 2 3) do: [:j | (e at: j) isEmpty ifFalse: [
        s nl; nextPutAll: '    env '; nextPutAll: (#('class: ' 'class: ' 'classSide: ') at: j); print: n;
          nextPutAll: (j = 1 ifTrue: [' ivars: #('] ifFalse: [' sigs: #(']).
        "une signature par ligne, une variable (nom et type) par ligne"
        (e at: j) doWithIndex: [:x :k |
          k > 1 ifTrue: [(j > 1 or: [k odd]) ifTrue: [s nl; nextPutAll: '      '] ifFalse: [s space]].
          s print: x].
        s nextPutAll: ').']]].
    s nl; nextPutAll: '  ]'; nl; nextPutAll: ']'; nl.
    ^s contents
  ]
]

"correspondance entre le texte affiché et le texte compilé (pragmas insérés) : #none, #lines (k lignes
 après la ligne h), #inline (size octets à l'octet col de la ligne h) ; lignes à partir de 1"
Object subclass: TypeTextShift [
  | mode line col size |
  TypeTextShift class >> none [ ^self new setMode: #none line: 0 col: 0 size: 0 ]
  TypeTextShift class >> linesAfter: h count: k [ ^self new setMode: #lines line: h col: 0 size: k ]
  TypeTextShift class >> inlineAtLine: h byte: c size: n [ ^self new setMode: #inline line: h col: c size: n ]
  setMode: m line: h col: c size: n [ mode := m. line := h. col := c. size := n ]
  isNone [ ^mode == #none ]
  fullLine: r [ ^(mode == #lines and: [r > line]) ifTrue: [r + size] ifFalse: [r] ]
  fullByte: b line: r [ ^(mode == #inline and: [r = line and: [b >= col]]) ifTrue: [b + size] ifFalse: [b] ]
  displayLine: l [
    mode == #lines ifTrue: [l > (line + size) ifTrue: [^l - size]. l > line ifTrue: [^line]].
    ^l
  ]
]

"carte des types du texte compilé, vue depuis le texte affiché (TextView : bulles)"
Object subclass: ShiftedTypeMap [
  | map shift |
  ShiftedTypeMap class >> map: aTypeMap shift: aShift [ ^self new setMap: aTypeMap shift: aShift ]
  setMap: aTypeMap shift: aShift [ map := aTypeMap. shift := aShift ]
  map [ ^map ]
  declarations [ ^map declarations ]
  describeAtLine: r byte: b [ ^map describeAtLine: (shift fullLine: r) byte: (shift fullByte: b line: r) ]
  problems [ ^map problems collect: [:p | TypeProblem line: (shift displayLine: p line) message: p message] ]
  problemsOnLine: r [ ^self problems select: [:p | p line = r] ]
  completionsAtLine: r byte: b prefix: p [
    b isNil ifTrue: [^map completionsAt: nil prefix: p].
    ^map completionsAtLine: (shift fullLine: r) byte: (shift fullByte: b line: r) prefix: p
  ]
]

"méthode affichée par le Browser : ses annotations et son texte affiché"
Object subclass: BrowserTypeEdit [
  | selector annotations display counter shownCounter |
  BrowserTypeEdit class >> selector: aSymbol annotations: a display: aString [ ^self new setSelector: aSymbol annotations: a display: aString ]
  setSelector: aSymbol annotations: a display: aString [ selector := aSymbol. annotations := a. display := aString. counter := 0 ]
  selector [ ^selector ]
  annotations [ ^annotations ]
  display [ ^display ]
  display: aString [ display := aString ]
  changed [ counter := counter + 1 ]
  isShown [ ^shownCounter = counter ]
  shown [ shownCounter := counter ]
]

"ligne du volet Types"
Object subclass: BrowserTypeRow [
  | kind name declared inferred |
  BrowserTypeRow class >> kind: k name: n declared: d inferred: t [ ^self new setKind: k name: n declared: d inferred: t ]
  setKind: k name: n declared: d inferred: t [ kind := k. name := n. declared := d. inferred := t ]
  kind [ ^kind ]
  name [ ^name ]
  declared [ ^declared ]
  inferred [ ^inferred ]
  "type inféré proposé (texte), vide s'il n'apporte rien"
  proposal [
    (inferred isNil or: [inferred isAny or: [inferred isNever]]) ifTrue: [^''].
    inferred isSelfType ifTrue: [^'self'].
    ^inferred printString
  ]
  label [
    | head |
    head := kind == #result ifTrue: ['↩ résultat'] ifFalse: [kind == #arg ifTrue: ['  ' , name] ifFalse: ['  | ' , name]].
    declared notNil ifTrue: [^head , ' : ' , declared].
    ^self proposal isEmpty ifTrue: [head , ' : —'] ifFalse: [head , ' : —   (inféré : ' , self proposal , ')']
  ]
  printOn: aStream [ aStream nextPutAll: self label ]
]

"--- Browser"
Browser extend [
  "carte des types du source affiché : méthode choisie d'une classe du système vivant ; vérifiée
   avec ses pragmas de typage (cachés de l'affichage), positions ramenées au texte affiché"
  typeMapFor: aString [
    | fs m |
    (env isLive and: [self target notNil and: [selList selectedItem notNil]]) ifFalse: [^nil].
    fs := self fullSourceOf: aString.
    m := TypeChecker typeMapOf: (fs at: 1) in: self target reflectee.
    ^(fs at: 2) isNone ifTrue: [m] ifFalse: [ShiftedTypeMap map: m shift: (fs at: 2)]
  ]
  "--- pragmas de typage cachés : le source affiché n'en a pas, ils sont gardés (typeEdit) et réécrits
   à la compilation (après la ligne d'en-tête, ou juste après le [ d'une méthode sur une ligne)"
  displayedSource: aString selector: aSymbol [
    | r |
    typeEdit := nil.
    (Browser showTypePragmas or: [env isLive not or: [aSymbol isNil]]) ifTrue: [^aString].
    r := TypeAnnotations strip: aString.
    r isNil ifTrue: [^aString].
    typeEdit := BrowserTypeEdit selector: aSymbol annotations: (r at: 1) display: (r at: 2).
    ^r at: 2
  ]
  "texte compilé et correspondance des positions : #(texte TypeTextShift) ; les annotations ne valent
   que pour la même méthode (même sélecteur), et seulement pour les arguments et temporaires présents"
  fullSourceOf: aString [
    | m |
    typeEdit isNil ifTrue: [^{aString. TypeTextShift none}].
    m := [StParser new parseMethod: aString] on: StParseError do: [:e | nil].
    (m isNil or: [m selector ~= typeEdit selector]) ifTrue: [^{aString. TypeTextShift none}].
    ^(typeEdit annotations restrictedTo: m) insertInto: aString
  ]
  sourceToCompile: aString [ ^(self fullSourceOf: aString) at: 1 ]
  "le texte compilé devient le texte de référence (« non modifié »)"
  noteCompiled [ typeEdit isNil ifFalse: [typeEdit display: source text. typeEdit changed] ]
  "volet Types : résultat, arguments, temporaires ; déclaré, sinon type inféré proposé"
  checkTypesPane [
    | p |
    p := self pane: #types.
    typeEdit isNil
      ifTrue: [(p list items isEmpty or: [p list items first isString not]) ifTrue: [self refreshTypes]]
      ifFalse: [typeEdit isShown ifFalse: [self refreshTypes]]
  ]
  refreshTypes [
    | p |
    p := self pane: #types.
    p list displayBlock: [:r | r isString ifTrue: [r] ifFalse: [r label]].
    typeEdit isNil ifTrue: [p title: 'Types'. ^p list items: #('(choisir une méthode)')].
    p title: 'Types : ' , typeEdit selector.
    p list items: self typeRows.
    typeEdit shown
  ]
  typeRows [
    | ann map inferredOf rows res |
    ann := typeEdit annotations.
    map := [self typeMapFor: source text] on: Error do: [:e | nil].
    inferredOf := Dictionary new.
    map isNil ifFalse: [map declarations do: [:sp | inferredOf at: sp name put: sp type]].
    rows := OrderedCollection new.
    res := [TypeEnvironment standard inferredResultOf: typeEdit selector in: self target reflectee] on: Error do: [:e | nil].
    rows add: (BrowserTypeRow kind: #result name: 'résultat' declared: ann result inferred: res).
    ann argNames do: [:n | rows add: (BrowserTypeRow kind: #arg name: n declared: (ann typeOfArg: n) inferred: (inferredOf at: n ifAbsent: [nil]))].
    ann tempNames do: [:n | rows add: (BrowserTypeRow kind: #temp name: n declared: (ann typeOfTemp: n) inferred: (inferredOf at: n ifAbsent: [nil]))].
    rows add: '(Entrée : typer ; vide = retirer)'.
    ^rows asArray
  ]
  typeRowOpened: aRow [
    aRow isString ifTrue: [^self].
    typeEdit isNil ifTrue: [^self].
    desktop prompt: 'Type de ' , aRow name , ' :' initial: (aRow declared ifNil: [aRow proposal]) then: [:s | self setType: s for: aRow]
  ]
  "type écrit pour une ligne du volet (vide : retiré) ; compilé tout de suite si le texte n'a pas été
   modifié, sinon au prochain Ctrl-S"
  setType: aString for: aRow [
    | t |
    t := aString trimSeparators.
    (t notEmpty and: [(TypeParser parseOrNil: t) isNil]) ifTrue: [^desktop message: 'Type invalide : ' , t].
    typeEdit annotations set: aRow kind name: aRow name type: (t isEmpty ifTrue: [nil] ifFalse: [t]).
    typeEdit changed.
    ^self applyTypeEdit
  ]
  applyTypeEdit [
    source text = typeEdit display ifFalse: [^desktop message: 'Types notés : Ctrl-S pour compiler'].
    ^self accept
  ]
  "pose les types inférés (résultat, temporaires) qui ne sont pas encore écrits"
  acceptInferredTypes [
    | n |
    typeEdit isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    n := 0.
    self typeRows do: [:r |
      (r isString not and: [r kind ~~ #arg and: [r declared isNil and: [r proposal notEmpty]]]) ifTrue: [
        typeEdit annotations set: r kind name: r name type: r proposal.
        n := n + 1]].
    n = 0 ifTrue: [^desktop message: 'Aucun type inféré à ajouter'].
    typeEdit changed.
    ^self applyTypeEdit
  ]
  "déclarations tirées de la base de faits (TypeDeclarer) : la méthode choisie, sinon la classe
   (variables d'instance et méthodes) ; base de l'environnement, ou de la catégorie de la classe"
  declareFromFacts [
    | p c |
    env isLive ifFalse: [^desktop message: 'Système vivant seulement'].
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    p := self selectedLiveMethod.
    c := current instanceSide reflectee.
    desktop message: 'Faits…'.
    ToolJob run: [[| f |
        f := TypeEnvironment standard typeFacts.
        f isNil ifTrue: [f := TypeFacts on: (TypeStats allClasses select: [:k | k category = c category]). f run].
        f isComplete
          ifTrue: [| d | d := TypeDeclarer facts: f.
            p isNil ifTrue: [d declareClass: c] ifFalse: [d declareMethod: ((p at: 2) compiledMethodAt: (p at: 1))]]
          ifFalse: ['Faits : base incomplète']] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:n |
        n isString ifTrue: [^desktop message: n].
        n = 0 ifTrue: [^desktop message: 'Aucune déclaration à ajouter'].
        p isNil ifFalse: [self refreshSelectors].
        desktop message: n printString , ' déclaration(s) écrite(s) depuis les faits']
  ]
  "types extraits de la catégorie choisie (épique #279, étape 5) : calcul par ToolJob, aperçu
   (propositions validées, rejets avec leur site, déclaration à part), puis écrits dans le code
   après confirmation"
  extractTypes [
    | cat x |
    env isLive ifFalse: [^desktop message: 'Système vivant seulement'].
    cat := self selectedCategory.
    cat isNil ifTrue: [^desktop message: 'Choisir une catégorie'].
    x := TypeExtraction classes: (TypeStats allClasses select: [:c | c category = cat name]).
    desktop message: 'Extraction des types de ' , cat name , '…'.
    ToolJob run: [[x run. x] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:r | | n |
        r isString ifTrue: [^desktop message: r].
        n := x accepted size.
        ResultViewer openText: x report , (String with: Character lf) , (x declarationsSourceNamed: (TypecheckCommand declarationsNameOf: cat name))
          title: 'Types extraits : ' , cat name in: desktop.
        n = 0 ifTrue: [^desktop message: 'Aucune déclaration retenue'].
        desktop confirm: 'Écrire ' , n printString , ' déclaration(s) dans le code ?' then: [:ok |
          ok ifTrue: [| k |
            k := x writeToCode.
            self refreshSelectors.
            desktop message: k printString , ' méthode(s) recompilée(s) avec leurs types']]]
  ]
  "texte ajouté au message « Compilé : … » : problèmes de types de la méthode (système vivant)"
  typeText: aMethodMirror [
    | ps fs |
    (env isLive and: [self target notNil]) ifFalse: [^''].
    "vérifié avec ses pragmas (cachés) ; lignes ramenées au texte affiché"
    fs := self fullSourceOf: source text.
    ps := TypeChecker problemsAfterCompiling: (fs at: 1) in: self target reflectee.
    ps := ps collect: [:p | TypeProblem line: ((fs at: 2) displayLine: p line) message: p message].
    source showProblems: ps.
    ^TypeChecker summaryOf: ps
  ]
  "problèmes de types de la classe choisie, ou de tout le modèle (calcul par ToolJob)"
  typeCheckClass [
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    desktop message: 'Vérification des types…'.
    ToolJob run: [[TypeChecker checkClasses: {current instanceSide} in: env] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:ps | self showTypeProblems: ps title: 'Types : ' , current instanceSide name]
  ]
  typeCheckModel [
    env isLive ifTrue: [^self typeCheckClass].
    desktop message: 'Vérification des types du modèle…'.
    ToolJob run: [[TypeChecker checkClasses: env classes in: env] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:ps | self showTypeProblems: ps title: 'Types : ' , env name]
  ]
  "--- épique #214, étape 4 : problèmes d'une catégorie (filtre par genre), usages par type,
   renommage guidé par les types, faits de la méthode (système vivant)"
  typeCheckCategory [
    | cat |
    cat := self selectedCategory.
    cat isNil ifTrue: [^desktop message: 'Choisir une catégorie'].
    desktop prompt: 'Genre des problèmes (tous, ' , (TypeStats problemKinds inject: '' into: [:a :k | a isEmpty ifTrue: [k] ifFalse: [a , ', ' , k]]) , ') :'
      initial: 'tous' then: [:k | | kind classes |
        kind := (k isNil or: [k trimSeparators isEmpty or: [k trimSeparators = 'tous']]) ifTrue: [nil] ifFalse: [k trimSeparators asSymbol].
        (kind isNil or: [TypeStats problemKinds includes: kind]) ifFalse: [^desktop message: 'Genre inconnu : ' , k].
        classes := TypeStats allClasses select: [:c | c category = cat name].
        desktop message: 'Vérification des types de ' , cat name , '…'.
        ToolJob run: [[| ps |
            ps := TypeChecker checkClasses: (classes collect: [:c | env mirrorOn: c]) in: env.
            kind isNil ifTrue: [ps] ifFalse: [ps select: [:p | p kind == kind]]] on: Error do: [:e | 'Erreur : ' , e messageText]]
          in: desktop then: [:ps | self showTypeProblems: ps title: 'Types : ' , cat name , (kind isNil ifTrue: [''] ifFalse: [' (' , kind , ')'])]]
  ]
  "IR de la méthode choisie (épique #437, étape 7) : celle de sa version abaissée liée, sinon sa
   traduction ; calcul par ToolJob"
  irOfMethod [
    | p m |
    p := self selectedLiveMethod.
    p isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    m := (p at: 2) compiledMethodAt: (p at: 1).
    desktop message: 'IR de ' , (p at: 1) , '…'.
    ToolJob run: [[Optimizer irTextOf: m] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:t | ResultViewer openText: t title: 'IR : ' , (p at: 2) name , '>>' , (p at: 1) in: desktop]
  ]
  "sélecteur et classe choisis (système vivant), nil sinon"
  selectedLiveMethod [
    | sel c |
    env isLive ifFalse: [^nil].
    sel := selList selectedItem.
    (sel isNil or: [self target isNil]) ifTrue: [^nil].
    c := self target reflectee.
    (c isKindOf: Behavior) ifFalse: [^nil].
    ^{sel asSymbol. c}
  ]
  usesByType [
    | p |
    p := self selectedLiveMethod.
    p isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    desktop message: 'Usages de ' , (p at: 1) , ' par type…'.
    ToolJob run: [[TypeRefactoring new usesOf: (p at: 1) for: (p at: 2)] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:d | self showUses: d title: 'Usages de ' , (p at: 2) name , '>>' , (p at: 1)]
  ]
  renameByType [
    | p |
    p := self selectedLiveMethod.
    p isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    desktop prompt: 'Renommer ' , (p at: 1) , ' (' , (p at: 2) name , ' et ses sous-classes, envois sûrs) en :' initial: (p at: 1) then: [:n |
      (n isNil or: [n trimSeparators isEmpty or: [n trimSeparators = (p at: 1)]]) ifFalse: [| d |
        d := [TypeRefactoring new renameSelector: (p at: 1) to: n trimSeparators asSymbol in: (p at: 2)] on: Error do: [:e | e messageText].
        d isString ifTrue: [^desktop message: d].
        self refreshSelectors.
        self showUses: d title: 'Renommé : ' , (p at: 1) , ' → ' , n trimSeparators]]
  ]
  "usages ou résultat d'un renommage : une fenêtre de méthodes, une note par site"
  showUses: d title: aString [
    | notes ms add |
    d isString ifTrue: [^desktop message: d].
    notes := Dictionary new. ms := OrderedCollection new.
    add := [:m :note | | mm |
      mm := env mirrorOnMethod: m.
      (notes includesKey: mm) ifFalse: [ms add: mm].
      (notes at: mm ifAbsentPut: [OrderedCollection new]) add: note].
    (d at: #changed ifAbsent: [#()]) do: [:m | add value: m value: 'renommé'].
    (d at: #yes ifAbsent: [#()]) do: [:e | add value: (e at: 1) value: 'sûr : receveur ' , (e at: 3)].
    (d at: #maybe ifAbsent: [#()]) do: [:e | add value: (e at: 1) value: 'à revoir : receveur ' , (e at: 3)].
    (d at: #literal ifAbsent: [#()]) do: [:m | add value: m value: 'à revoir : symbole littéral'].
    ms isEmpty ifTrue: [^desktop message: aString , ' : rien'].
    MethodList openIn: desktop title: aString , ' (' , ms size printString , ')' methods: ms notes: notes
  ]
  "faits de la méthode choisie : base installée, sinon celle de la catégorie de sa classe"
  factsOfMethod [
    | p |
    p := self selectedLiveMethod.
    p isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    desktop message: 'Faits de ' , (p at: 1) , '…'.
    ToolJob run: [[| f |
        f := TypeEnvironment standard typeFacts.
        f isNil ifTrue: [f := TypeFacts on: (TypeStats allClasses select: [:c | c category = (p at: 2) instanceClass category]). f run].
        f isComplete ifTrue: [f] ifFalse: ['Faits : base incomplète']] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:f | self showFacts: f of: ((p at: 2) compiledMethodAt: (p at: 1))]
  ]
  showFacts: f of: m [
    | notes ms add args res |
    f isString ifTrue: [^desktop message: f].
    notes := Dictionary new. ms := OrderedCollection new.
    add := [:x :note | | mm |
      mm := env mirrorOnMethod: x.
      (notes includesKey: mm) ifFalse: [ms add: mm].
      (notes at: mm ifAbsentPut: [OrderedCollection new]) add: note].
    args := f argTypesOf: m.
    res := f resultOf: m.
    add value: m value: 'arguments ' , (args isNil ifTrue: ['?'] ifFalse: [(args collect: [:t | t printString]) asArray printString]) ,
      ', résultat ' , (res isNil ifTrue: ['?'] ifFalse: [res printString]).
    (f sitesOf: m) keysAndValuesDo: [:pc :t | add value: m value: 'envoi #' , ((f selectorAt: pc in: m) ifNil: ['?']) , ' à ' , t printString].
    (f callersOf: m) do: [:x | add value: x value: 'appelle ' , m selector].
    (f calleesOf: m) do: [:x | add value: x value: 'appelée par ' , m selector].
    MethodList openIn: desktop title: 'Faits de ' , m methodClass name , '>>' , m selector methods: ms notes: notes
  ]
  showTypeProblems: ps title: aString [
    | notes ms |
    ps isString ifTrue: [^desktop message: ps].
    ps isEmpty ifTrue: [^desktop message: aString , ' : aucun problème'].
    notes := Dictionary new.
    ms := OrderedCollection new.
    ps do: [:p | | m |
      m := p methodMirror.
      m isNil ifFalse: [
        (notes includesKey: m) ifFalse: [ms add: m].
        (notes at: m ifAbsentPut: [OrderedCollection new]) add: 'ligne ' , p line printString , ' [' , p kind , '] : ' , p message]].
    MethodList openIn: desktop title: aString , ' (' , ps size printString , ')' methods: ms notes: notes.
    desktop message: ps size printString , ' problème(s) de types dans ' , ms size printString , ' méthode(s)'
  ]
]

"--- bulles de types : MethodList (méthode choisie, système vivant), Workspace (do-it)"
MethodList extend [
  typeMapFor: aString [
    | m c |
    m := list selectedItem.
    m isNil ifTrue: [^nil].
    c := [m methodClass reflectee] on: Error do: [:e | nil].
    (c isKindOf: Behavior) ifFalse: [^nil].
    ^TypeChecker typeMapOf: aString in: c
  ]
]
Workspace extend [
  typeMapFor: aString [ ^TypeChecker typeMapOfDoIt: aString receiver: self evaluationReceiver values: nil ]
  "le texte évalué (qui commence à la ligne row, à partir de 0) est vérifié, sans empêcher
   l'évaluation : problèmes marqués ⚠ et recopiés dans la sortie ; variables affectées retenues"
  checkBeforeEvaluating: aString from: row [
    | map ps |
    TypeChecker enabled ifFalse: [^self].
    map := [TypeChecker typeMapOfDoIt: aString receiver: self evaluationReceiver values: nil] on: Error do: [:e | nil].
    map isNil ifTrue: [^self].
    ps := map problems reject: [:p | p message startsWith: 'syntaxe'].
    editor showProblems: (ps collect: [:p | TypeProblem line: p line + row message: p message]).
    ps isEmpty ifTrue: [^self].
    ps do: [:p | output appendLine: '⚠ ligne ' , (p line + row) printString , ' : ' , p message].
    desktop message: 'Types' , ((TypeChecker summaryOf: ps) copyFrom: 3 to: (TypeChecker summaryOf: ps) size)
  ]
  "volet des variables : nom, type de la valeur, valeur"
  variableLabel: aName [
    | v |
    v := self valueOfVariable: aName.
    ^aName , ' : ' , (TyType ofValue: v) printString , ' = ' , (ToolEval print: v max: 60)
  ]
  "variables affectées dans ce Workspace : nom, type de la valeur, valeur (dans la sortie)"
  showVariables [
    self variables isEmpty ifTrue: [^output appendLine: '(aucune variable)'].
    self variables do: [:n |
      output appendLine: (self variableLabel: n)].
    output keepLast: 500
  ]
]
MethodList extend [
  typeText: aMethodMirror [
    | c ps |
    c := [aMethodMirror methodClass reflectee] on: Error do: [:e | nil].
    (c isKindOf: Behavior) ifFalse: [^''].
    ps := TypeChecker problemsAfterCompiling: aMethodMirror source in: c.
    source showProblems: ps.
    ^TypeChecker summaryOf: ps
  ]
]
"--- changesets : méthodes vérifiées avant l'application"
Change extend [
  "source d'une méthode ajoutée ou modifiée (nil sinon)"
  methodSource [
    (kind == #addMethod or: [kind == #changeMethod]) ifTrue: [^newText].
    kind == #compile ifTrue: [^commandArray at: 2].
    ^nil
  ]
  "classe (ou métaclasse) vivante qui recevra la méthode, ou nil"
  liveOwnerOrNil [
    | name side c |
    kind == #compile
      ifTrue: [name := commandArray at: 3. side := name endsWith: ' class'. side ifTrue: [name := name copyFrom: 1 to: name size - 6]]
      ifFalse: [name := className. side := self isClassSide].
    name isNil ifTrue: [^nil].
    c := Smalltalk at: name asSymbol ifAbsent: [nil].
    (c isKindOf: Behavior) ifFalse: [^nil].
    ^side ifTrue: [c class] ifFalse: [c]
  ]
]
ChangesTool extend [
  typeNote [
    | ps t |
    ps := TypeChecker problemsOfChanges: changes.
    ps isEmpty ifTrue: [^''].
    t := WriteStream on: String new.
    t nextPutAll: 'Problèmes de types avant l''application :'; nl.
    ps do: [:p | t nextPutAll: p printString; nl].
    list selection: 0.
    text text: t contents.
    ^' (types : ' , ps size printString , ' problème(s), voir le texte)'
  ]
]

"--- inspecteur : type déclaré de chaque variable d'instance, conformité de la valeur ; à la demande
 (t) type inféré des variables (union des écritures par la classe et ses superclasses)"
Inspector extend [
  fieldType: anAssociation [
    | n |
    n := anAssociation key.
    (n = 'self' or: [n first isDigit]) ifTrue: [^nil].
    ^[TypeEnvironment standard declaredIvarType: n in: object class] on: Error do: [:e | nil]
  ]
  inferredType: anAssociation [
    inferredIvars isNil ifTrue: [^nil].
    ^inferredIvars at: anAssociation key ifAbsent: [nil]
  ]
  conforms: v to: t [
    ^[TypeEnvironment standard isAssignable: (TyType ofValue: v) to: t
        in: (TyContext selfType: (TyRef name: object class instanceClass name asString args: #()) params: #())] on: Error do: [:e | true]
  ]
  fieldLabel: anAssociation [
    | t i s |
    s := anAssociation key.
    t := self fieldType: anAssociation.
    (t notNil and: [t isAny not]) ifTrue: [
      s := s , ' : ' , t printString.
      (self conforms: anAssociation value to: t) ifFalse: [s := s , ' ⚠']].
    i := self inferredType: anAssociation.
    (inferredIvars notNil and: [(anAssociation key = 'self' or: [anAssociation key first isDigit]) not and: [t isNil or: [t isAny]]]) ifTrue: [
      s := s , '  (inféré : ' , (i isNil ifTrue: ['jamais affectée'] ifFalse: [i printString]) , ')'].
    ^s
  ]
  fieldText: anAssociation [
    | t i head |
    head := WriteStream on: String new.
    t := self fieldType: anAssociation.
    (anAssociation key = 'self' or: [anAssociation key first isDigit]) ifFalse: [
      head nextPutAll: 'valeur : '; nextPutAll: (TyType ofValue: anAssociation value) printString.
      (t notNil and: [t isAny not]) ifTrue: [
        head nextPutAll: ' — déclaré : '; nextPutAll: t printString.
        (self conforms: anAssociation value to: t) ifFalse: [head nextPutAll: ' ⚠ la valeur ne respecte pas le type']].
      i := self inferredType: anAssociation.
      i isNil ifFalse: [head nextPutAll: ' — écritures : '; nextPutAll: i printString].
      head nl].
    ^head contents , (ToolEval print: anAssociation value)
  ]
  toggleInferredTypes [
    inferredIvars := inferredIvars isNil
      ifTrue: [[TypeEnvironment standard inferredIvarTypesOf: object class] on: Error do: [:e | Dictionary new]]
      ifFalse: [nil].
    self refresh.
    desktop invalidate
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Browser Change ChangesTool Character Command Delay Dictionary Error Fs
  IdentityDictionary IdentitySet Inspector LiveEnvironment MethodList Object Optimizer OrderedCollection ResultViewer
  RunError Smalltalk StParseError StParser String ToolEval ToolJob TyContext TyRef TySig TyType TypeChecker
  TypeEnvironment TypeFacts TypeParser TypeProblem TypeRefactoring TypeStats TypeSyntaxError Workspace
  WriteStream"
