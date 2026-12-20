"Registre des invariants du runtime (runtime vivant : piste 2, #118 ; politiques des vats, piste 3,
 #119 ; docs/journal/recherche/runtime-vivant/).

 Un invariant est un fait vrai au démarrage sur lequel les chemins chauds du runtime sont
 spécialisés (st/17-invariants.lisp) : une globale Lisp à 1, pliée en constante, qui fait disparaître
 une branche (comptes exacts du profileur, pas à pas). Le registre est un objet du système qu'on
 interroge : le fait tient-il, quel code en dépend, quand et pourquoi il a été rompu, quel code a été
 désoptimisé et ce que la rupture a coûté.

 Rompre un invariant (break:) écrit sa globale à 0 par une unité : les fonctions qui l'avaient pliée
 sont recompilées (désoptimisées) et la boucle de l'interpréteur relancée. Les écrivains du fait
 (primitives) échouent tant qu'il tient ; leur repli le rompt, puis les rappelle.

 Une politique (RuntimePolicy) est un ensemble d'exigences sur ces invariants : tenu, ou libre de
 tomber. Posée sur un vat (RuntimePolicy for: aVat put:), elle refuse qu'un processus du vat rompe
 un invariant qu'elle exige. Deux politiques se composent par union ; elles sont en conflit si l'une
 exige un invariant que l'autre veut pouvoir rompre. Tout se vérifie à la rupture, jamais sur un
 chemin chaud : aucun coût ailleurs."
Object subclass: RuntimeInvariant [
  | name global description |
  "ruptures, dans l'ordre (RuntimeInvariantBreak) ; partagées par tous les domaines : le runtime
   est un"
  Breaks := nil.
  RuntimeInvariant class >> sharedVariables [ ^#(#Breaks) ]

  "nom, globale Lisp, description"
  RuntimeInvariant class >> table [
    ^#(#(#noProfiler 'inv-no-profiler' 'aucun comptage exact du profileur : activation, envoi et primitive sans compte')
       #(#noStepping 'inv-no-stepping' 'aucun processus suivi pas à pas : chargement de contexte sans piège, retour qui recycle toujours'))
  ]
  RuntimeInvariant class >> all [ ^self table collect: [:t | self new setName: (t at: 1) global: (t at: 2) description: (t at: 3)] ]
  RuntimeInvariant class >> named: aSymbol [
    ^self all detect: [:i | i name == aSymbol] ifNone: [self error: 'invariant inconnu : ' , aSymbol printString]
  ]
  RuntimeInvariant class >> holds: aSymbol [ ^(self named: aSymbol) holds ]
  RuntimeInvariant class >> breaks [ ^Breaks ifNil: [#()] ifNotNil: [:b | b asArray] ]
  "pourquoi la fonction Lisp aName a-t-elle été désoptimisée ? les ruptures qui l'ont recompilée"
  RuntimeInvariant class >> whyDeoptimized: aName [ ^self breaks select: [:b | b functions includes: aName] ]

  setName: aSymbol global: aString description: d [ name := aSymbol. global := aString. description := d ]
  name [ ^name ]
  global [ ^global ]
  description [ ^description ]
  printOn: aStream [ aStream nextPutAll: 'RuntimeInvariant '; print: name; nextPutAll: (self holds ifTrue: [' (tient)'] ifFalse: [' (rompu)']) ]

  env [ ^LispEnvironment runtime ]
  holds [ ^(self env globalNamed: global) value = 1 ]
  "fonctions actuelles spécialisées sur ce fait (elles ont plié sa globale) : celles du Lisp, et
   celles des modules de l'objet de l'amorçage tant qu'il tient"
  dependents [
    | r |
    r := (self env query: 25 with: global) asOrderedCollection.
    self moduleDependents do: [:n | (r includes: n) ifFalse: [r add: n]].
    ^r
  ]
  "fonctions de l'objet de l'amorçage (Smalltalk système) qui ont plié ce fait (SysRuntime
   invariantDependents) : elles reprennent leur Lisp d'origine à la rupture"
  moduleDependents [
    (self holds and: [SysRuntime isBooted]) ifFalse: [^#()].
    ^(SysRuntime invariantDependentsOf: global) select: [:n | (self env functionNamed: '(lisp) ' , n) notNil]
  ]
  "ruptures de cet invariant (au plus une : une globale écrite n'est plus pliée)"
  breaks [ ^self class breaks select: [:b | b invariant == name] ]

  "rompt le fait (raison : texte) : refusé si la politique du vat du processus actif l'exige
   (RuntimePolicyViolation) ; sinon les fonctions qui en dépendent sont recompilées. Rend la
   rupture notée, ou nil s'il était déjà rompu"
  break: reason [
    | deps mods t0 r b |
    self holds ifFalse: [^nil].
    (RuntimePolicy current requires: name) ifTrue: [
      ^RuntimePolicyViolation new signal: 'invariant ' , name printString , ' exigé par la politique ' , RuntimePolicy current name printString , ' : ' , reason].
    deps := self dependents.
    mods := self moduleDependents.
    t0 := Delay clock.
    r := LispEnvironment primCompile: '(set! ' , global , ' 0)' , (String with: Character lf) , '(run-retune!)' name: 'invariant ' , name line: 1.
    self env reset.
    (r at: 1) ifFalse: [^LispError new signal: (r at: 2)].
    "le code des modules a plié le fait : ses dépendants reprennent leur Lisp d'origine, compilé
     maintenant que la globale est écrite (il lit le drapeau), puis la boucle est relancée"
    mods isEmpty ifFalse: [
      SysRuntime restoreLispOf: mods.
      r := LispEnvironment primCompile: '(run-retune!)' name: 'invariant ' , name line: 1.
      self env reset.
      (r at: 1) ifFalse: [^LispError new signal: (r at: 2)]].
    t0 := Delay clock - t0.
    b := RuntimeInvariantBreak new invariant: name reason: reason micros: t0 functions: deps.
    Breaks isNil ifTrue: [Breaks := OrderedCollection new].
    Breaks add: b.
    ^b
  ]
]

"Une rupture : quel invariant, pourquoi, son coût (µs de la recompilation, horloge virtuelle des
 harnais ou réelle), et les fonctions désoptimisées"
Object subclass: RuntimeInvariantBreak [
  | invariant reason micros functions |
  invariant: aSymbol reason: r micros: m functions: names [
    invariant := aSymbol. reason := r. micros := m. functions := names
  ]
  invariant [ ^invariant ]
  reason [ ^reason ]
  micros [ ^micros ]
  functions [ ^functions ]
  printOn: aStream [
    aStream print: invariant; nextPutAll: ' rompu : '; nextPutAll: reason; nextPutAll: ' ('; print: functions size;
      nextPutAll: ' fonctions recompilées, '; print: micros; nextPutAll: ' µs)'
  ]
]

"Politique de VM d'un vat (piste 3), dite en invariants : chacun exigé (true : il doit tenir) ou
 laissé libre de tomber (false : le vat peut le rompre, par exemple pour se déboguer)"
Object subclass: RuntimePolicy [
  | name requirements |
  RuntimePolicy class >> named: aString [ ^self new setName: aString ]
  "politique de l'hôte et des vats qui n'en ont pas : n'exige rien"
  RuntimePolicy class >> none [ ^self named: 'aucune' ]
  RuntimePolicy class >> for: aVat [ ^(aVat propertyAt: #runtimePolicy) ifNil: [self none] ]
  RuntimePolicy class >> for: aVat put: aPolicy [ aVat propertyAt: #runtimePolicy put: aPolicy. ^aPolicy ]
  RuntimePolicy class >> current [ ^self for: Vat current ]

  setName: aString [ name := aString. requirements := Dictionary new ]
  name [ ^name ]
  requirements [ ^requirements ]
  "l'invariant doit tenir dans ce vat"
  require: aSymbol [ RuntimeInvariant named: aSymbol. requirements at: aSymbol put: true ]
  "le vat peut le rompre"
  allow: aSymbol [ RuntimeInvariant named: aSymbol. requirements at: aSymbol put: false ]
  requires: aSymbol [ ^(requirements at: aSymbol ifAbsent: [false]) == true ]
  printOn: aStream [ aStream nextPutAll: 'RuntimePolicy '; print: name ]

  "invariants sur lesquels les deux politiques se contredisent"
  conflictsWith: other [
    ^(requirements keys select: [:k | (other requirements includesKey: k) and: [(other requirements at: k) ~= (requirements at: k)]]) asArray
  ]
  "union des exigences ; RuntimePolicyConflict si elles se contredisent"
  compose: other [
    | c r |
    c := self conflictsWith: other.
    c isEmpty ifFalse: [^RuntimePolicyConflict new signal: name , ' et ' , other name , ' se contredisent sur ' , c printString].
    r := RuntimePolicy named: name , ' + ' , other name.
    requirements keysAndValuesDo: [:k :v | r requirements at: k put: v].
    other requirements keysAndValuesDo: [:k :v | r requirements at: k put: v].
    ^r
  ]
  "exigences déjà impossibles : invariants exigés mais rompus"
  unsatisfiable [ ^(requirements keys select: [:k | (requirements at: k) and: [(RuntimeInvariant holds: k) not]]) asArray ]
]

Error subclass: RuntimePolicyViolation [ ]
Error subclass: RuntimePolicyConflict [ ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character Delay Dictionary Error LispEnvironment LispError Object OrderedCollection String SysRuntime Vat"
