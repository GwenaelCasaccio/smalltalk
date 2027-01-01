"Méthodes optimisées (épique du JIT adaptatif, étape 2 ; st/32-optimized.lisp) : une méthode liée à
 une originale la remplace pour les envois qui la trouvent par recherche, sans entrer dans le
 dictionnaire de méthodes ; le lien est défait par l'installation ou le retrait d'une méthode d'un
 sélecteur dont elle dépend, ou par un changement de forme. Ici la version « optimisée » est écrite à
 la main (autre résultat, pour voir laquelle tourne). Les méthodes ont un vrai corps : un retour de
 constante est un retour rapide (primitive négative), qui ne se lie pas."
Object subclass: OptSample [
  | a |
  answer [ | t | t := 1. ^t ]
  twice [ ^self answer + self answer ]
  helper [ | t | t := 10. ^t ]
  wide [ | a b c d | a := 1. b := 2. c := 3. d := 4. ^a + b + c + d ]
]
OptSample subclass: OptSubSample [
]

TestCase subclass: OptimizedMethodsTest [
  | links |
  setUp [ links := OrderedCollection new ]
  tearDown [
    links do: [:m | StructureMirror system linkOptimized: nil for: m dependencies: #()].
    OptSample compile: 'answer [ | t | t := 1. ^t ]'.
    (OptSample includesSelector: #extra) ifTrue: [OptSample removeSelector: #extra]
  ]
  uninstalled: aSource [ ^StCompiler compile: aSource in: OptSample install: false ]
  link: aSource for: aSelector deps: anArray [
    | m |
    m := OptSample >> aSelector.
    links add: m.
    StructureMirror system linkOptimized: (self uninstalled: aSource) for: m dependencies: anArray.
    ^m
  ]
  testLinkedMethodRunsForSends [
    | m |
    (self expect: OptSample new answer) to equal: 1.
    m := self link: 'answer [ | t | t := 2. ^t ]' for: #answer deps: #().
    (self expect: OptSample new answer) to equal: 2.
    (self expect: OptSample new twice) to equal: 4.
    "les sous-classes la trouvent aussi ; la réflexion voit l'originale"
    (self expect: OptSubSample new answer) to equal: 2.
    (self expect: OptSample >> #answer) to beIdenticalTo: m.
    (self expect: m optimizedVersion notNil) to beTrue.
    (self expect: m optimizedVersion == m) to beFalse.
    (self expect: m optimizedVersion isReadOnlyObject) to beTrue
  ]
  "un envoi déjà dans les caches (global, en ligne) prend la version liée, puis l'originale de nouveau"
  testCachedSendsFollowTheLink [
    | o sum m |
    o := OptSample new.
    sum := 0. 1 to: 200 do: [:i | sum := sum + o answer].
    (self expect: sum) to equal: 200.
    m := self link: 'answer [ | t | t := 3. ^t ]' for: #answer deps: #().
    sum := 0. 1 to: 200 do: [:i | sum := sum + o answer].
    (self expect: sum) to equal: 600.
    StructureMirror system linkOptimized: nil for: m dependencies: #().
    (self expect: m optimizedVersion) to beNil.
    sum := 0. 1 to: 200 do: [:i | sum := sum + o answer].
    (self expect: sum) to equal: 200
  ]
  testInstallingADependencyUndoesTheLink [
    | m |
    m := self link: 'twice [ | t | t := 99. ^t ]' for: #twice deps: #(#answer).
    (self expect: OptSample new twice) to equal: 99.
    "une méthode answer installée ailleurs : même sélecteur, le lien est défait"
    OptSubSample compile: 'answer [ | t | t := 5. ^t ]'.
    (self expect: m optimizedVersion) to beNil.
    (self expect: OptSample new twice) to equal: 2.
    OptSubSample removeSelector: #answer
  ]
  testUnrelatedInstallKeepsTheLink [
    | m |
    m := self link: 'twice [ | t | t := 99. ^t ]' for: #twice deps: #(#answer).
    OptSample compile: 'extra [ | t | t := 0. ^t ]'.
    (self expect: m optimizedVersion notNil) to beTrue.
    (self expect: OptSample new twice) to equal: 99
  ]
  testRedefiningTheOriginalUndoesTheLink [
    | m |
    m := self link: 'answer [ | t | t := 2. ^t ]' for: #answer deps: #().
    OptSample compile: 'answer [ | t | t := 7. ^t ]'.
    (self expect: m optimizedVersion) to beNil.
    (self expect: OptSample new answer) to equal: 7
  ]
  testRemovingADependencyUndoesTheLink [
    | m |
    OptSample compile: 'extra [ | t | t := 0. ^t ]'.
    m := self link: 'twice [ | t | t := 99. ^t ]' for: #twice deps: #(#extra).
    OptSample removeSelector: #extra.
    (self expect: m optimizedVersion) to beNil.
    (self expect: OptSample new twice) to equal: 2
  ]
  "un changement de forme (une variable d'instance de plus) défait tous les liens"
  testReshapeUndoesEveryLink [
    | k m |
    k := Object subclass: #OptReshaped.
    k instanceVariableNames: 'a'.
    k compile: 'value [ | t | t := 1. ^t ]'.
    m := k >> #value.
    StructureMirror system linkOptimized: (StCompiler compile: 'value [ | t | t := 2. ^t ]' in: k install: false) for: m dependencies: #().
    (self expect: k new value) to equal: 2.
    k instanceVariableNames: 'a b'.
    (self expect: m optimizedVersion) to beNil.
    (self expect: k new value) to equal: 1
  ]
  testLinkSurvivesCollections [
    "two full collections of the whole heap (about 1.7 s of virtual time each with the current kernel):
     more than the default 5 s under ST_GC_STEP=200 ST_GC_YOUNG=65536"
    <timeout: 30000>
    | m |
    m := self link: 'answer [ | t | t := 2. ^t ]' for: #answer deps: #().
    Smalltalk gcAtOnce. Smalltalk gcAtOnce.
    (self expect: m optimizedVersion notNil) to beTrue.
    (self expect: OptSample new answer) to equal: 2
  ]
  testRefusedLinks [
    | m refused |
    m := OptSample >> #answer.
    refused := [:block | [block value. false] on: StructureError do: [:e | true]].
    "autre sélecteur"
    (self expect: (refused value: [StructureMirror system linkOptimized: (self uninstalled: 'helper [ | t | t := 2. ^t ]') for: m dependencies: #()])) to beTrue.
    "dépendances qui ne sont pas des symboles"
    (self expect: (refused value: [StructureMirror system linkOptimized: (self uninstalled: 'answer [ | t | t := 2. ^t ]') for: m dependencies: #(1)])) to beTrue.
    "miroir atténué (pas la racine)"
    (self expect: (refused value: [(StructureMirror system attenuateTo: {OptSample}) linkOptimized: (self uninstalled: 'answer [ | t | t := 2. ^t ]') for: m dependencies: #()])) to beTrue.
    "cadre plus petit que celui de l'originale (une désoptimisation le reprend en place) ; assez grand : lié"
    m := OptSample >> #wide.
    (self expect: (refused value: [StructureMirror system linkOptimized: ((self uninstalled: 'wide [ ^1 + 0 ]') copy instVarAt: 3 put: 4; yourself) for: m dependencies: #()])) to beTrue.
    (self expect: (refused value: [StructureMirror system linkOptimized: ((self uninstalled: 'wide [ ^1 + 0 ]') copy instVarAt: 3 put: m numTemps + m stackSize; yourself) for: m dependencies: #()])) to beFalse.
    StructureMirror system linkOptimized: nil for: m dependencies: #().
    (self expect: m optimizedVersion) to beNil.
    (self expect: OptSample new answer) to equal: 1
  ]
]
