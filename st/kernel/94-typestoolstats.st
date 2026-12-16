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
  | env counts package problems times stack classTimes methodTimes classCount methodCount |
  TypeStats class >> kinds [ ^#(#receiver #send #argument #ivar #temp #result #element) ]
  TypeStats class >> problemKinds [ ^#(#notUnderstood #maybeNil #argument #assignment #result #condition #annotation #syntax #other) ]
  TypeStats class >> timeKinds [ ^#(#parse #check #inference #annotations #index) ]
  "les classes du système (côté instance), par nom"
  TypeStats class >> allClasses [ ^(Smalltalk allClasses reject: [:c | c isMeta]) asArray ]
  "mesures sur toutes les classes du système"
  TypeStats class >> system [ ^self new run: self allClasses ]
  TypeStats class >> classes: aCollection [ ^self new run: aCollection ]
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
    env := TypeEnvironment standard.
    env stats: self.
    [self time: #index during: [env syncIndex].
     classes do: [:c | self runClass: c]] ensure: [env stats: nil].
    ^self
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
    lines := (problems collect: [:a | a key method , (String with: Character tab) , a key kind , (String with: Character tab) , a key message]) asArray.
    lines sort.
    s := WriteStream on: String new.
    lines do: [:l | s nextPutAll: l; nl].
    ^s contents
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

TypecheckCommand extend [
  "mesures du typage sur tout le système (épique #214) : part de any, problèmes, temps"
  stats [ ^TypeStats system report ]
  "ligne de base des problèmes de tout le système"
  baseline [ ^TypeStats system baseline ]
]

"requires: Array Character Delay Dictionary Error Object OrderedCollection Smalltalk StParseError StParser String
  TyType TypeChecker TypeEnvironment TypeProblem TypecheckCommand WriteStream"
