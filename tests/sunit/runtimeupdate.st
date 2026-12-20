"Mise à jour à chaud du runtime validée par rejeu dans des VM enfants (épique « runtime vivant » :
 piste 1, #117 ; tour sûre, piste 4, #120) : st/kernel/99-runtimeupdate.st"
TestCase subclass: RuntimeUpdateTest [
  RuntimeUpdateTest class >> defaultTimeoutMs [ ^1200000 ]
  env [ ^LispEnvironment runtime ]
  global: aName [ ^(self env globalNamed: aName) value ]
  "l'hôte envoie toujours des messages, closures et exceptions comprises"
  checkHost [
    | adders |
    adders := (1 to: 5) collect: [:i | [:x | x + i]].
    (self expect: (adders inject: 0 into: [:a :b | b value: a])) to equal: 15.
    (self expect: #(3 1 2) asSortedCollection asArray) to equal: #(1 2 3).
    (self expect: ([1 / 0] on: ZeroDivide do: [:e | e return: 7])) to equal: 7
  ]

  "service avec transfert d'état : nouvelle table du cache, entrées rangées de nouveau ; validé
   (mêmes résultats, tas cohérent) puis appliqué chez l'hôte"
  testMethodCacheIsValidatedThenApplied [
    | u r |
    u := RuntimeUpdate methodCacheSize: 4096.
    r := u validate.
    (self expect: r accepted) to beTrue.
    (self expect: r candidateResult) to equal: r referenceResult.
    (self expect: r referenceResult isEmpty) to beFalse.
    (self expect: r installMicros > 0) to beTrue.
    (self expect: r candidateReplayMicros > 0) to beTrue.
    (self expect: (self global: 'mc-size')) to equal: 2048.
    (self expect: u apply > 0) to beTrue.
    (self expect: r pauseMicros) to equal: u pauseMicros.
    (self expect: (self global: 'mc-size')) to equal: 4096.
    self checkHost.
    (RuntimeUpdate methodCacheSize: 2048) install.
    (self expect: (self global: 'mc-size')) to equal: 2048.
    self checkHost
  ]
  "deuxième service : les listes libres des contextes recyclés, recopiées dans un vecteur plus grand"
  testContextFreeListsAreValidatedThenApplied [
    | u |
    u := RuntimeUpdate contextFreeLists: 128.
    (self expect: u validate accepted) to beTrue.
    u apply.
    (self expect: (self global: 'ctx-free-max')) to equal: 128.
    self checkHost.
    (RuntimeUpdate contextFreeLists: 64) install.
    (self expect: (self global: 'ctx-free-max')) to equal: 64.
    self checkHost
  ]
  "mutation volontaire (H1) : un transfert du cache qui range de mauvaises méthodes est refusé,
   l'hôte n'est pas touché"
  testAWrongCacheTransferIsRefused [
    | r |
    r := (RuntimeUpdate mutatedMethodCacheSize: 4096) validate.
    (self expect: r accepted) to beFalse.
    (self expect: (r reason indexOfSubstring: 'candidat') > 0 | ((r reason indexOfSubstring: 'différents') > 0)) to beTrue.
    (self expect: (self global: 'mc-size')) to equal: 2048.
    self checkHost
  ]
  "mutation volontaire : recycler un contexte capturé par une closure change les résultats"
  testRecyclingEscapedContextsIsRefused [
    | r |
    r := RuntimeUpdate mutatedContextRecycling validate.
    (self expect: r accepted) to beFalse.
    (self expect: r reason) to startWith: 'résultats différents'.
    self checkHost
  ]
  "tour sûre (piste 4) : une recherche des méthodes fatale ne tue que l'enfant ; l'hôte, qui n'a
   jamais cessé de tourner sur l'ancien runtime, rapporte le refus et refuse de l'appliquer"
  testAFatalLookupOnlyKillsTheChild [
    | u r before |
    before := (self env functionNamed: 'lookup') source.
    u := RuntimeUpdate fatalLookup.
    r := u validate.
    (self expect: r accepted) to beFalse.
    (self expect: r reason) to startWith: 'candidat en échec : ''conteneur mort'.
    (self expect: [u apply]) to raise: Error.
    "lookup inchangé (sa source est celle du module SysRtObject depuis l'étape 8a de #299)"
    (self expect: (self env functionNamed: 'lookup') source) to equal: before.
    self checkHost
  ]
  "un changement qui ne compile pas : refusé dans l'enfant"
  testALispErrorIsRefused [
    | r |
    r := (RuntimeUpdate named: 'faux' lisp: '(define (lookup c sel) (+ c') validate.
    (self expect: r accepted) to beFalse.
    (self expect: r reason) to startWith: 'candidat en échec'.
    self checkHost
  ]
  testApplyNeedsAnAcceptedValidation [
    (self expect: [(RuntimeUpdate methodCacheSize: 4096) apply]) to raise: Error.
    (self expect: (self global: 'mc-size')) to equal: 2048
  ]
  "le changement relance la boucle de l'interpréteur (son ancien code s'arrête au prochain
   gestionnaire) ; tailles refusées"
  testUnitSourceAndArguments [
    (self expect: ((RuntimeUpdate methodCacheSize: 4096) unitSource endsWith: '(run-retune!)')) to beTrue.
    (self expect: [RuntimeUpdate methodCacheSize: 1000]) to raise: Error.
    (self expect: [RuntimeUpdate contextFreeLists: 3]) to raise: Error.
    (self expect: (RuntimeUpdate text: 'a-N-N' replacing: 'N' with: '12')) to equal: 'a-12-12'
  ]
]
