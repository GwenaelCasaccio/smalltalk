"Typage, épique #214, étape 0 (#215) : mesures. TypeStats vérifie des classes (par défaut tout le
 système) en relevant, par paquet (catégorie de la classe) :
 - la part de any : receveurs des envois (#receiver), résultats des envois (#send), arguments des
   méthodes (#argument), lectures des variables d'instance (#ivar), affectations des temporaires sans
   type (#temp), résultat inféré de chaque méthode (#result), éléments des collections dans tous ces
   types (#element : Array<any> compte un any) ;
 - les problèmes signalés, par genre (TypeProblem>>kind) ; la ligne de base (un problème par ligne,
   triée) sert à l'étape 4 (porte en CI) ;
 - le temps : analyse (StParser), vérification (hors inférence), inférence des résultats
   (TyBytecodeInferrer), annotations, index des sélecteurs ; par classe et par méthode (les plus
   lentes). Les temps sont des temps réels (horloge de Delay, µs) : à comparer sur une même machine.
 Les relevés passent par TypeEnvironment>>stats (nil hors mesure). Commande : typecheck stats,
 typecheck baseline ; script : bench/types.sh."

Object subclass: TypeStats [
  | env counts package problems times stack classTimes methodTimes classCount methodCount wall |
  TypeStats class >> kinds [ ^#(#receiver #send #argument #ivar #temp #result #element) ]
  TypeStats class >> problemKinds [ ^#(#notUnderstood #maybeNil #argument #assignment #result #condition #annotation #strict #syntax #other) ]
  TypeStats class >> timeKinds [ ^#(#parse #check #inference #annotations #index) ]
  "les classes du système (côté instance), par nom"
  TypeStats class >> allClasses [ ^(Smalltalk allClasses reject: [:c | c isMeta]) asArray ]
  "mesures sur toutes les classes du système"
  TypeStats class >> system [ ^self new run: self allClasses ]
  TypeStats class >> classes: aCollection [ ^self new run: aCollection ]
  "réparties dans n VM enfants (TypeCheckRun) : mêmes comptes et mêmes problèmes ; les temps sont
   ceux des enfants additionnés, wall le temps écoulé"
  TypeStats class >> system: n [ ^self classes: self allClasses jobs: n ]
  TypeStats class >> classes: aCollection jobs: n [
    | r t0 |
    n <= 1 ifTrue: [^self classes: aCollection].
    t0 := Delay clock.
    r := self new.
    (TypeCheckRun evaluateParts: (TypeCheckRun names: aCollection parts: n) with: 'TypeStats exportOfNames: ')
      do: [:d | r merge: d].
    ^r wall: Delay clock - t0
  ]
  "dans un enfant : mesures des classes nommées, en données (exportData)"
  TypeStats class >> exportOfNames: names [ ^(self classes: (TypeCheckRun classesNamed: names)) exportData ]
  "ligne d'un problème : « Classe>>sélecteur<TAB>genre<TAB>message » (sans la ligne : elle bouge à
   chaque modification)"
  TypeStats class >> lineOf: aProblem [
    ^aProblem method , (String with: Character tab) , aProblem kind , (String with: Character tab) , aProblem message
  ]
  TypeStats class >> new [ ^super new init ]
  init [
    counts := Dictionary new. problems := OrderedCollection new. times := Dictionary new.
    stack := OrderedCollection new. classTimes := OrderedCollection new. methodTimes := OrderedCollection new.
    classCount := 0. methodCount := 0
  ]
  counts [ ^counts ]
  problems [ ^problems asArray ]
  times [ ^times ]
  classCount [ ^classCount ]
  methodCount [ ^methodCount ]
  wall [ ^wall ]
  wall: us [ wall := us ]

  "--- relevés (appelés par le vérificateur)"
  "un type vu pour le genre kind dans le paquet en cours ; les arguments des types paramétrés
   comptent comme éléments"
  note: kind type: aType [
    | t |
    aType isNil ifTrue: [^self].
    self count: kind any: aType isAny.
    aType isAny ifTrue: [^self].
    aType members do: [:m |
      (m isRef and: [m args notEmpty]) ifTrue: [m args do: [:a | self count: #element any: a isAny]]]
  ]
  count: kind any: aBoolean [
    | c |
    c := (counts at: (package ifNil: ['(hors paquet)']) ifAbsentPut: [Dictionary new]) at: kind ifAbsentPut: [Array with: 0 with: 0].
    c at: 1 put: (c at: 1) + 1.
    aBoolean ifTrue: [c at: 2 put: (c at: 2) + 1]
  ]
  "temps de aBlock compté pour key ; les temps imbriqués sont retirés de l'englobant"
  time: key during: aBlock [
    | t0 r |
    stack addLast: 0.
    t0 := Delay clock.
    r := aBlock ensure: [| d inner |
      d := Delay clock - t0.
      inner := stack removeLast.
      times at: key put: (times at: key ifAbsent: [0]) + d - inner.
      stack isEmpty ifFalse: [stack at: stack size put: stack last + d]].
    ^r
  ]

  "--- passe"
  run: classes [
    | t0 |
    t0 := Delay clock.
    env := TypeEnvironment standard.
    env stats: self.
    [self time: #index during: [env syncIndex].
     classes do: [:c | self runClass: c]] ensure: [env stats: nil].
    wall := Delay clock - t0
  ]
  runClass: aClass [
    | t0 |
    package := aClass category ifNil: ['(sans catégorie)'].
    classCount := classCount + 1.
    t0 := Delay clock.
    self time: #annotations during: [env loadAnnotationsOf: aClass].
    {aClass. aClass class} do: [:side |
      (side selectors asArray sort; yourself) do: [:sel | | src |
        src := (side compositeProvenanceOf: sel) isNil ifTrue: [side sourceCodeAt: sel] ifFalse: [nil].
        src isNil ifFalse: [self runMethod: sel source: src side: side]]].
    classTimes add: (Delay clock - t0) -> aClass name asString
  ]
  runMethod: sel source: src side: side [
    | t0 node ps name |
    methodCount := methodCount + 1.
    name := side name asString , '>>' , sel.
    t0 := Delay clock.
    node := self time: #parse during: [[StParser new parseMethod: src] on: StParseError do: [:e | e]].
    (node isKindOf: StParseError)
      ifTrue: [ps := {TypeProblem line: node line message: 'syntaxe : ' , node messageText}]
      ifFalse: [
        ps := self time: #check during: [
          [(TypeChecker new setEnv: env) checkMethodNode: node className: side instanceClass name asString meta: side isMeta]
            on: Error do: [:e | {TypeProblem line: 0 message: 'erreur du vérificateur : ' , (e messageText ifNil: [e class name])}]].
        side isMeta ifFalse: [self note: #result type: ([env inferredResultOf: sel in: side] on: Error do: [:e | TyType any])]].
    ps do: [:p | p method: name; methodClass: side selector: sel. problems add: p -> package].
    methodTimes add: (Delay clock - t0) -> name
  ]

  "--- résultats"
  packages [ ^(counts keys asArray , (problems collect: [:a | a value]) asArray) asSet asArray sort; yourself ]
  "{total. any} d'un genre, pour un paquet (nil : tous)"
  total: kind in: aPackage [
    | t a |
    t := 0. a := 0.
    counts keysAndValuesDo: [:p :d |
      (aPackage isNil or: [p = aPackage]) ifTrue: [| c |
        c := d at: kind ifAbsent: [#(0 0)].
        t := t + (c at: 1). a := a + (c at: 2)]].
    ^Array with: t with: a
  ]
  "pourcentage entier, arrondi"
  percent: c [ ^(c at: 1) = 0 ifTrue: [0] ifFalse: [((c at: 2) * 100 + ((c at: 1) // 2)) // (c at: 1)] ]
  problemsOfKind: k [ ^problems select: [:a | a key kind == k] ]
  problemCount: k in: aPackage [ ^(problems select: [:a | a key kind == k and: [a value = aPackage]]) size ]
  ms: us [ ^(us + 500) // 1000 ]
  "ligne de base : « Classe>>sélecteur<TAB>genre<TAB>message », triée (sans les lignes : elles
   bougent à chaque modification)"
  baseline [
    | lines s |
    lines := (problems collect: [:a | self class lineOf: a key]) asArray.
    lines sort.
    s := WriteStream on: String new.
    lines do: [:l | s nextPutAll: l; nl].
    ^s contents
  ]
  "--- données (copiées entre VM par Wire) et fusion"
  exportData [
    | c ps ts ms |
    c := OrderedCollection new.
    counts keysAndValuesDo: [:p :d | d keysAndValuesDo: [:k :v | c add: p; add: k; add: (v at: 1); add: (v at: 2)]].
    ps := OrderedCollection new.
    problems do: [:a | ps add: a key method; add: a key line; add: a key message; add: a value].
    ts := OrderedCollection new.
    times keysAndValuesDo: [:k :v | ts add: k; add: v].
    "les méthodes les plus lentes seulement"
    ms := OrderedCollection new.
    ((methodTimes asArray sort: [:a :b | a key >= b key]; yourself) first: (20 min: methodTimes size)) do: [:a | ms add: a key; add: a value].
    ^{classCount. methodCount. c asArray. ps asArray. ts asArray. (classTimes inject: OrderedCollection new into: [:o :a | o add: a key; add: a value; yourself]) asArray. ms asArray}
  ]
  merge: data [
    | c ps ts xs |
    classCount := classCount + (data at: 1).
    methodCount := methodCount + (data at: 2).
    c := data at: 3.
    1 to: c size by: 4 do: [:i | | v |
      v := (counts at: (c at: i) ifAbsentPut: [Dictionary new]) at: (c at: i + 1) ifAbsentPut: [Array with: 0 with: 0].
      v at: 1 put: (v at: 1) + (c at: i + 2).
      v at: 2 put: (v at: 2) + (c at: i + 3)].
    ps := data at: 4.
    1 to: ps size by: 4 do: [:i |
      problems add: ((TypeProblem line: (ps at: i + 1) message: (ps at: i + 2)) method: (ps at: i); yourself) -> (ps at: i + 3)].
    ts := data at: 5.
    1 to: ts size by: 2 do: [:i | times at: (ts at: i) put: (times at: (ts at: i) ifAbsent: [0]) + (ts at: i + 1)].
    xs := data at: 6.
    1 to: xs size by: 2 do: [:i | classTimes add: (xs at: i) -> (xs at: i + 1)].
    xs := data at: 7.
    1 to: xs size by: 2 do: [:i | methodTimes add: (xs at: i) -> (xs at: i + 1)]
  ]
  report [
    | s pad |
    pad := [:x :n | | t | t := x printString. (String new: (n - t size max: 0) withAll: $ ) , t].
    s := WriteStream on: String new.
    s nextPutAll: 'classes '; print: classCount; nextPutAll: ', méthodes '; print: methodCount; nl.
    s nextPutAll: 'part de any (any / total) :'; nl.
    self class kinds do: [:k | | c |
      c := self total: k in: nil.
      s nextPutAll: '  '; nextPutAll: k; nextPutAll: ' '; print: (self percent: c); nextPutAll: ' % ('; print: (c at: 2); nextPut: $/; print: (c at: 1); nextPut: $); nl].
    s nextPutAll: 'problèmes : '; print: problems size; nl.
    self class problemKinds do: [:k | | n |
      n := (self problemsOfKind: k) size.
      n > 0 ifTrue: [s nextPutAll: '  '; nextPutAll: k; nextPutAll: ' '; print: n; nl]].
    s nextPutAll: 'temps (ms) :'; nl.
    self class timeKinds do: [:k | s nextPutAll: '  '; nextPutAll: k; nextPutAll: ' '; print: (self ms: (times at: k ifAbsent: [0])); nl].
    s nextPutAll: '  total '; print: (self ms: (times inject: 0 into: [:a :b | a + b])); nl.
    wall isNil ifFalse: [s nextPutAll: '  écoulé '; print: (self ms: wall); nl].
    s nextPutAll: 'par paquet (envois à any %, temporaires any %, arguments any %, ivars any %, problèmes) :'; nl.
    self packages do: [:p |
      s nextPutAll: '  '; nextPutAll: p; nextPutAll: ' :'.
      #(#receiver #temp #argument #ivar) do: [:k | s space; print: (self percent: (self total: k in: p))].
      s space; print: (problems count: [:a | a value = p]); nl].
    s nextPutAll: 'classes les plus lentes (ms) :'; nl.
    ((classTimes asArray sort: [:a :b | a key >= b key]; yourself) first: (10 min: classTimes size)) do: [:a |
      s nextPutAll: '  '; print: (self ms: a key); space; nextPutAll: a value; nl].
    s nextPutAll: 'méthodes les plus lentes (ms) :'; nl.
    ((methodTimes asArray sort: [:a :b | a key >= b key]; yourself) first: (10 min: methodTimes size)) do: [:a |
      s nextPutAll: '  '; print: (self ms: a key); space; nextPutAll: a value; nl].
    ^s contents
  ]
]

Object subclass: TypeCheckRun [
  "vérification de classes, éventuellement répartie dans des VM enfants (VmWorld new : copies du
   système, index et cache compris) ; les résultats sont fusionnés dans l'ordre (lignes triées) :
   mêmes problèmes avec ou sans répartition. Commande : st typecheck (cliRun:)."
  TypeCheckRun class >> defaultJobs [ ^4 ]
  "lignes des problèmes des classes (TypeStats lineOf:), triées ; n VM enfants si n > 1"
  TypeCheckRun class >> lines: classes jobs: n [
    | r |
    n <= 1 ifTrue: [^self linesOf: classes].
    r := OrderedCollection new.
    (self evaluateParts: (self names: classes parts: n) with: 'TypeCheckRun linesOfNames: ') do: [:ls | r addAll: ls].
    ^r asArray sort; yourself
  ]
  TypeCheckRun class >> linesOf: classes [
    | r |
    r := OrderedCollection new.
    classes do: [:c | (TypeChecker checkClass: c) do: [:p | r add: (TypeStats lineOf: p)]].
    ^r asArray sort; yourself
  ]
  TypeCheckRun class >> linesOfNames: names [ ^self linesOf: (self classesNamed: names) ]
  TypeCheckRun class >> classesNamed: names [ ^names collect: [:n | TypecheckCommand new classNamed: n] ]
  "noms des classes en n parts de travail voisin (nombre de méthodes, la plus grosse d'abord dans la
   part la moins chargée) ; les parts vides sont omises"
  TypeCheckRun class >> names: classes parts: n [
    | loads parts sized |
    loads := Array new: n withAll: 0.
    parts := (1 to: n) collect: [:i | OrderedCollection new].
    sized := (classes asArray collect: [:c | (c selectors size + c class selectors size) -> c name asSymbol])
      sort: [:a :b | a key > b key or: [a key = b key and: [a value <= b value]]]; yourself.
    sized do: [:a | | best |
      best := 1.
      2 to: n do: [:j | (loads at: j) < (loads at: best) ifTrue: [best := j]].
      loads at: best put: (loads at: best) + a key + 1.
      (parts at: best) add: a value].
    ^(parts reject: [:p | p isEmpty]) collect: [:p | p asArray]
  ]
  "chaque part évaluée dans sa VM enfant (prefix suivi du tableau littéral des noms) ; valeurs dans
   l'ordre des parts"
  TypeCheckRun class >> evaluateParts: parts with: prefix [
    | worlds results sem |
    "toutes les copies d'abord, depuis ce processus : une copie reprend là où elle est faite"
    worlds := parts collect: [:p | VmWorld new].
    results := Array new: parts size.
    sem := Semaphore new.
    [(1 to: parts size) do: [:i |
       [results at: i put: ([(worlds at: i) evaluate: prefix , (self literalOf: (parts at: i))] on: Error do: [:e | e]).
        sem signal] fork].
     parts size timesRepeat: [sem wait]]
      ensure: [worlds do: [:w | w kill]].
    results do: [:r | (r isKindOf: Exception) ifTrue: [^WorldError signal: 'typecheck : ' , (r messageText ifNil: [r class name])]].
    ^results
  ]
  TypeCheckRun class >> literalOf: names [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: '#('.
    names do: [:n | s nextPutAll: n printString; space].
    s nextPut: $).
    ^s contents
  ]
]

TypecheckCommand extend [
  "mesures du typage sur tout le système (épique #214) : part de any, problèmes, temps"
  stats [ ^(TypeStats system: TypeCheckRun defaultJobs) report ]
  "base de faits (étape 2) : calculée sur tout le système ou un paquet, donnée au vérificateur (Browser,
   complétion, survol) ; rendue pour être interrogée (deadMethods, possibleDnus, suggestionsFor:…)"
  facts [ ^self installFacts: TypeFacts system ]
  factsOf: aPackage [ ^self installFacts: (TypeFacts package: aPackage) ]
  installFacts: f [
    f run.
    TypeEnvironment standard typeFacts: f.
    ^f
  ]
  noFacts [ TypeEnvironment standard typeFacts: nil. ^'type facts off' ]
  "annotations proposées par la base installée"
  suggest: x [
    | f s |
    f := TypeEnvironment standard typeFacts.
    f isNil ifTrue: [^RunError signal: 'typecheck: no facts (typecheck facts)'].
    s := WriteStream on: String new.
    (f suggestionsFor: (self classNamed: x) instanceClass) do: [:l | s nextPutAll: l; nl].
    ^s contents
  ]
  "ligne de base des problèmes de tout le système"
  baseline [
    | s |
    s := WriteStream on: String new.
    (TypeCheckRun lines: TypeStats allClasses jobs: TypeCheckRun defaultJobs) do: [:l | s nextPutAll: l; nl].
    ^s contents
  ]
  "couverture des types par paquet (étape 3)"
  coverage [ ^(TypeCoverage classes: TypeStats allClasses) report ]
  coverageOf: aPackage [ ^(TypeCoverage classes: (TypecheckCommand classesOfPackage: aPackage)) report ]
  "types extraits d'un paquet (épique #279) : propositions validées et texte d'une déclaration à
   part, sans rien écrire"
  extract: aPackage [ ^self class extractionTextOf: (TypeExtraction package: aPackage) named: (self class declarationsNameOf: aPackage) ]
  "nom d'une classe : lettres sans accents (Données-Registre -> DonneesRegistreTypes)"
  TypecheckCommand class >> declarationsNameOf: aPackage [
    | s up plain |
    plain := aPackage.
    #(#('é' 'e') #('è' 'e') #('ê' 'e') #('ë' 'e') #('à' 'a') #('â' 'a') #('ç' 'c') #('î' 'i') #('ï' 'i') #('ô' 'o') #('û' 'u') #('ù' 'u')
      #('É' 'E') #('È' 'E') #('À' 'A') #('Ç' 'C')) do: [:p | | i |
        [(i := plain indexOfSubstring: (p at: 1)) > 0] whileTrue: [
          plain := (plain copyFrom: 1 to: i - 1) , (p at: 2) , (plain copyFrom: i + (p at: 1) size to: plain size)]].
    s := WriteStream on: String new.
    up := true.
    plain do: [:c | c isLetter ifTrue: [s nextPut: (up ifTrue: [c asUppercase] ifFalse: [c]). up := false] ifFalse: [up := true]].
    s nextPutAll: 'Types'.
    ^s contents
  ]
  TypecheckCommand class >> extractionTextOf: anExtraction named: aName [
    anExtraction run.
    ^anExtraction report , (String with: Character lf) , (anExtraction declarationsSourceNamed: aName)
  ]
  "déclarations tirées des faits pour un paquet, à relire (texte d'une méthode declareIn:)"
  declarationsOf: aPackage [ ^TypeCoverage sourceOf: (TypeFacts declarationsFor: (TypecheckCommand classesOfPackage: aPackage)) ]
  "contrats à l'exécution (étape 7, 94-typescontracts.st) : une classe ou un nom de paquet"
  contracts: x [
    | n |
    n := (x isKindOf: Behavior) ifTrue: [TypeContracts enableClass: x] ifFalse: [TypeContracts enablePackage: x asString].
    ^n printString , ' méthode(s) gardée(s)'
  ]
  contractsOff [
    | n |
    n := TypeContracts guardedMethods size.
    TypeContracts disableAll.
    ^n printString , ' méthode(s) remise(s)'
  ]
]

TypecheckCommand class extend [
  "st typecheck … (src/bin/st.rs) : --all (tout le système), --class C, --package P (catégorie P ou
   P-…), --jobs N (VM enfants, 4 par défaut), --stats (mesures), --baseline F (comparaison : les
   problèmes nouveaux font échouer, code de sortie 1), --update (réécrit F), --facts (base de faits
   calculée d'abord sur les mêmes classes, 84-typeszfacts.st, et donnée au vérificateur : les VM
   enfants en héritent), --extract (types extraits des classes, validés, écrits comme une déclaration
   à part : sur la sortie, ou dans le fichier --output F ; rien n'est changé dans le code), --init
   (recensement de l'initialisation des variables d'instance, InitCensus, sans vérifier)"
  cliRun: args [
    | out code |
    out := WriteStream on: String new.
    code := [self run: args asArray on: out] on: Error do: [:e | out nextPutAll: 'typecheck : '; nextPutAll: (e messageText ifNil: [e class name]); nl. 2].
    Transcript show: out contents.
    ImageCommand exit: code.
    ^code
  ]
  "la commande, son texte écrit sur out ; rend le code de sortie"
  run: args on: out [
    | classes jobs stats base update i a lines old added removed facts coverage extract output pkg init |
    classes := OrderedCollection new. jobs := TypeCheckRun defaultJobs. stats := false. update := false. facts := false. coverage := false. extract := false. init := false.
    i := 1.
    [i <= args size] whileTrue: [
      a := args at: i.
      a = '--all' ifTrue: [classes addAll: TypeStats allClasses].
      a = '--class' ifTrue: [i := i + 1. classes add: (self new classNamed: (args at: i)) instanceClass].
      a = '--package' ifTrue: [i := i + 1. pkg := args at: i. classes addAll: (self classesOfPackage: pkg)].
      a = '--extract' ifTrue: [extract := true].
      a = '--output' ifTrue: [i := i + 1. output := args at: i].
      a = '--jobs' ifTrue: [i := i + 1. jobs := (args at: i) asNumber].
      a = '--stats' ifTrue: [stats := true].
      a = '--baseline' ifTrue: [i := i + 1. base := args at: i].
      a = '--update' ifTrue: [update := true].
      a = '--facts' ifTrue: [facts := true].
      a = '--coverage' ifTrue: [coverage := true].
      a = '--init' ifTrue: [init := true].
      (#('--all' '--class' '--package' '--jobs' '--stats' '--baseline' '--update' '--facts' '--coverage' '--init' '--extract' '--output') includes: a)
        ifFalse: [^self error: 'option inconnue ' , a].
      i := i + 1].
    classes isEmpty ifTrue: [^self error: '--all, --class C ou --package P attendu'].
    (jobs isInteger and: [jobs >= 1]) ifFalse: [^self error: '--jobs : entier positif attendu'].
    "couverture par les signatures seulement (sans vérifier)"
    coverage ifTrue: [out nextPutAll: (TypeCoverage classes: classes asArray) report. ^0].
    "le nil (#502) : recensement de l'initialisation, sans vérifier ; le détail par variable pour une
     partie du système"
    init ifTrue: [out nextPutAll: (self initReportOf: classes asArray detail: classes size < TypeStats allClasses size). ^0].
    extract ifTrue: [| x name |
      x := TypeExtraction classes: classes asArray.
      name := self declarationsNameOf: (pkg ifNil: ['Extracted']).
      x run.
      out nextPutAll: x report.
      output isNil
        ifTrue: [out nextPutAll: (x declarationsSourceNamed: name)]
        ifFalse: [self fs write: output with: (x declarationsSourceNamed: name). out nextPutAll: 'déclarations écrites dans ' , output; nl].
      ^0].
    facts ifTrue: [| f |
      f := TypeFacts on: classes asArray.
      f run.
      f isComplete ifFalse: [^self error: 'base de faits incomplète'].
      out nextPutAll: 'faits : ' , f analyses printString , ' analyses, ' , (f openMs + f elapsedMs) printString , ' ms'; nl.
      TypeEnvironment standard typeFacts: f].
    [stats
      ifTrue: [| s | s := TypeStats classes: classes asArray jobs: jobs. out nextPutAll: s report. lines := (s baseline splitLines reject: [:l | l isEmpty]) asArray]
      ifFalse: [lines := TypeCheckRun lines: classes asArray jobs: jobs].
    ] ensure: [facts ifTrue: [TypeEnvironment standard typeFacts: nil]].
    base isNil ifTrue: [
      stats ifFalse: [lines do: [:l | out nextPutAll: l; nl]].
      out nextPutAll: lines size printString , ' problèmes'; nl.
      ^0].
    update ifTrue: [
      self fs write: base with: (lines inject: '' into: [:t :l | t , l , (String with: Character lf)]).
      out nextPutAll: 'ligne de base : ' , lines size printString , ' problèmes'; nl.
      ^0].
    old := ((self fs read: base) splitLines reject: [:l | l isEmpty]) asArray.
    "une partie du système (--class, --package) : seulement les lignes de ses classes"
    (classes size < TypeStats allClasses size) ifTrue: [| names |
      names := (classes collect: [:c | c instanceClass name asString]) asSet.
      old := (old select: [:l | names includes: (self classNameOfLine: l)]) asArray].
    added := self linesOf: lines notIn: old.
    removed := self linesOf: old notIn: lines.
    added do: [:l | out nextPutAll: '+ '; nextPutAll: l; nl].
    removed do: [:l | out nextPutAll: '- '; nextPutAll: l; nl].
    out nextPutAll: lines size printString , ' problèmes ; nouveaux : ' , added size printString , ', corrigés : ' , removed size printString; nl.
    ^added isEmpty ifTrue: [0] ifFalse: [1]
  ]
  "rapport --init : une ligne par paquet et le total (InitCensus report) ; avec detail, une ligne
   par variable : classe, variable, catégorie, et * quand la classe est vérifiée (<initStrict>)"
  initReportOf: classes detail: aBoolean [
    | c w env |
    c := InitCensus classes: classes.
    w := WriteStream on: String new.
    w nextPutAll: c report.
    aBoolean ifTrue: [
      env := TypeEnvironment standard.
      c rows do: [:r |
        w nextPutAll: (r at: 1) name; nextPutAll: ' '; nextPutAll: (r at: 2); nextPutAll: ' '; nextPutAll: (r at: 3).
        (env isInitStrict: (r at: 1) name) ifTrue: [w nextPutAll: ' *'].
        w nl]].
    ^w contents
  ]
  "nom de la classe d'une ligne de problème (« Foo class>>bar\t… » : Foo)"
  classNameOfLine: l [
    | i n |
    i := l indexOfSubstring: '>>'.
    i = 0 ifTrue: [^''].
    n := l copyFrom: 1 to: i - 1.
    (n endsWith: ' class') ifTrue: [n := n copyFrom: 1 to: n size - 6].
    ^n
  ]
  "lignes de a absentes de b, en comptant les répétitions (deux problèmes identiques d'une méthode)"
  linesOf: a notIn: b [
    | left r |
    left := Dictionary new.
    b do: [:l | left at: l put: (left at: l ifAbsent: [0]) + 1].
    r := OrderedCollection new.
    a do: [:l | | n |
      n := left at: l ifAbsent: [0].
      n > 0 ifTrue: [left at: l put: n - 1] ifFalse: [r add: l]].
    ^r asArray
  ]
  classesOfPackage: aName [
    ^(TypeStats allClasses select: [:c | | cat |
      cat := c category ifNil: [''].
      cat = aName or: [cat startsWith: aName , '-']]) asArray
  ]
  "fichiers de la commande (la ligne de base)"
  fs [ ^Fs ]
]

"couverture des types (épique #214, étape 3), par paquet : méthodes dont la signature est déclarée
 (pragmas, déclarations à part ; une signature héritée compte : c'est celle que voient les
 appelants), variables d'instance déclarées (<ivar:type:>). Sans vérifier : rapide."
Object subclass: TypeCoverage [
  | env counts |
  TypeCoverage class >> classes: aCollection [ ^self new run: aCollection ]
  TypeCoverage class >> packages: names [ ^self classes: (TypeStats allClasses select: [:c | names includes: (c category ifNil: [''])]) ]
  run: classes [
    env := TypeEnvironment standard.
    counts := Dictionary new.
    classes do: [:c | self runClass: c instanceClass]
  ]
  runClass: c [
    | cnt |
    cnt := counts at: (c category ifNil: ['(sans catégorie)']) ifAbsentPut: [Array new: 4 withAll: 0].
    {c. c class} do: [:side |
      side selectors do: [:sel |
        (side compositeProvenanceOf: sel) isNil ifTrue: [
          cnt at: 1 put: (cnt at: 1) + 1.
          (self isDeclared: sel in: side) ifTrue: [cnt at: 2 put: (cnt at: 2) + 1]]]].
    c instVarNames do: [:n | | info |
      cnt at: 3 put: (cnt at: 3) + 1.
      env loadAnnotationsOf: c.
      info := env classInfo: c name asString.
      (info notNil and: [info ivars includesKey: n asString]) ifTrue: [cnt at: 4 put: (cnt at: 4) + 1]]
  ]
  "signature déclarée pour sel, dans side ou en remontant"
  isDeclared: sel in: side [
    | k |
    k := side.
    [k notNil] whileTrue: [| info |
      env loadAnnotationsOf: k instanceClass.
      info := env classInfo: k instanceClass name asString.
      (info notNil and: [(info declaredSigFor: sel meta: k isMeta) notNil]) ifTrue: [^true].
      k := k superclass].
    ^false
  ]
  "texte des déclarations (TypeFacts class>>declarationsFor:) : env class: 'C' sigs: #(…)"
  TypeCoverage class >> sourceOf: declarations [
    | s |
    s := WriteStream on: String new.
    declarations do: [:d |
      s nextPutAll: '    env '; nextPutAll: ((d at: 2) == #ivars ifTrue: ['class: '] ifFalse: [(d at: 2) ifTrue: ['classSide: '] ifFalse: ['class: ']]);
        nextPutAll: (d at: 1) printString; nextPutAll: ((d at: 2) == #ivars ifTrue: [' ivars: #('] ifFalse: [' sigs: #(']).
      (d at: 3) do: [:sig | s nl; nextPutAll: '      '; nextPutAll: sig printString].
      s nextPutAll: ').'; nl].
    ^s contents
  ]
  packages [ ^counts keys asArray sort; yourself ]
  "{méthodes. déclarées. variables. déclarées}"
  countsOf: aPackage [ ^counts at: aPackage ifAbsent: [#(0 0 0 0)] ]
  "pourcentages entiers (arrondis) : méthodes, variables"
  methodPercentOf: aPackage [ ^self percent: (self countsOf: aPackage) at: 1 ]
  ivarPercentOf: aPackage [ ^self percent: (self countsOf: aPackage) at: 3 ]
  percent: c at: i [ ^(c at: i) = 0 ifTrue: [100] ifFalse: [((c at: i + 1) * 100 + ((c at: i) // 2)) // (c at: i)] ]
  total [
    | t |
    t := Array new: 4 withAll: 0.
    counts do: [:c | 1 to: 4 do: [:i | t at: i put: (t at: i) + (c at: i)]].
    ^t
  ]
  report [
    | s line |
    s := WriteStream on: String new.
    line := [:name :c |
      s nextPutAll: name; nextPutAll: ' : méthodes '; print: (self percent: c at: 1); nextPutAll: ' % ('; print: (c at: 2);
        nextPut: $/; print: (c at: 1); nextPutAll: '), variables '; print: (self percent: c at: 3); nextPutAll: ' % (';
        print: (c at: 4); nextPut: $/; print: (c at: 3); nextPut: $); nl].
    self packages do: [:p | line value: p value: (counts at: p)].
    line value: 'total' value: self total.
    ^s contents
  ]
]

"requires: Array Behavior Character Delay Dictionary Error Exception Fs ImageCommand InitCensus Object
  OrderedCollection RunError Semaphore Smalltalk StParseError StParser String Transcript TyType TypeChecker
  TypeContracts TypeEnvironment TypeExtraction TypeFacts TypeProblem TypecheckCommand VmWorld WorldError
  WriteStream"
