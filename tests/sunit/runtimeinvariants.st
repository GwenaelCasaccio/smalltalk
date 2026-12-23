"Registre des invariants du runtime et politiques des vats (épique « runtime vivant » : piste 2,
 #118 ; piste 3, #119) : st/17-invariants.lisp, st/kernel/99-runtimeinvariants.st. Une rupture est
 définitive dans sa VM : elle se fait dans une VM enfant, l'hôte garde son code spécialisé."
TestCase subclass: RuntimeInvariantTest [
  RuntimeInvariantTest class >> defaultTimeoutMs [ ^1200000 ]
  "évalue aString dans une copie de l'hôte"
  inChild: aString [
    | w |
    w := VmWorld new.
    ^[w evaluate: aString timeoutMs: 600000] ensure: [w kill]
  ]

  testRegistryDescribesTheInvariants [
    (self expect: (RuntimeInvariant all collect: [:i | i name])) to equal: #(#noProfiler #noStepping).
    (self expect: (RuntimeInvariant named: #noProfiler) global) to equal: 'inv-no-profiler'.
    (self expect: [RuntimeInvariant named: #nope]) to raise: Error.
    (self expect: (RuntimeInvariant holds: #noProfiler)) to beTrue.
    (self expect: (RuntimeInvariant holds: #noStepping)) to beTrue
  ]
  "le code des chemins chauds est spécialisé : la branche a disparu (aucun appel au compte du
   profileur dans l'activation) ; le registre sait quelles fonctions en dépendent"
  testHotPathsAreSpecialized [
    (self expect: ((RuntimeInvariant named: #noProfiler) dependents includes: 'activate!')) to beTrue.
    (self expect: ((RuntimeInvariant named: #noStepping) dependents includes: 'do-return!')) to beTrue.
    (self expect: ((LispEnvironment runtime functionNamed: 'activate!') disassembly includesSubstring: 'prof-call!')) to beFalse
  ]
  "rompre un invariant désoptimise ses dépendants : ils lisent de nouveau le drapeau ; la rupture est
   notée avec sa raison, son coût et les fonctions recompilées"
  testBreakingDeoptimizesItsDependents [
    | r |
    "l'entrée d'activate! renvoie à sa version recompilée par SysCompiler, qui lit le drapeau : elle
     appelle le profileur"
    r := self inChild: '| i b e t | i := RuntimeInvariant named: #noProfiler. b := i break: ''essai''.
      e := LispEnvironment runtime. t := (e instructionAt: (e functionNamed: ''activate!'') entry) at: 2.
      {i holds. i dependents size. b functions includes: ''activate!''. b reason. b micros >= 0.
       (RuntimeInvariant whyDeoptimized: ''activate!'') size.
       ((e functions detect: [:f | f entry = t]) disassembly includesSubstring: ''prof-call!''). i break: ''encore''}'.
    (self expect: r) to equal: #(false 0 true 'essai' true 1 true nil).
    (self expect: (RuntimeInvariant holds: #noProfiler)) to beTrue
  ]
  "un écrivain du fait (primitive du profileur) échoue tant que l'invariant tient ; son repli le
   rompt puis la rappelle : les comptes exacts marchent"
  testTheProfilerBreaksTheInvariantItNeeds [
    | r |
    r := self inChild: '| p n | p := Profiler spyOn: [n := (1 to: 200) inject: 0 into: [:a :x | a + x printString size]] period: 10000 counts: true.
      {n. RuntimeInvariant holds: #noProfiler. RuntimeInvariant breaks first reason. p notNil}'.
    (self expect: r) to equal: #(492 false 'profileur : comptes exacts' true)
  ]
  "même chose pour le pas à pas (primitive refusée ensuite pour ses arguments)"
  testSteppingBreaksTheInvariantItNeeds [
    | r |
    r := self inChild: '{DebugSession primRunTo: 1 method: nil floor: nil. RuntimeInvariant holds: #noStepping. RuntimeInvariant breaks first reason}'.
    (self expect: r) to equal: #(false false 'débogueur : exécuter jusqu''à une ligne')
  ]
  "désoptimisation correcte prouvée par le différentiel déterministe de la piste 1 : le runtime
   sans spécialisation donne les mêmes résultats"
  testDeoptimizedRuntimeGivesTheSameResults [
    | r |
    r := (RuntimeUpdate breaking: #(#noProfiler #noStepping)) validate.
    (self expect: r accepted) to beTrue.
    (self expect: (RuntimeInvariant holds: #noStepping)) to beTrue
  ]

  "--- politiques (piste 3)"
  testPoliciesComposeOrConflict [
    | prod dbg trace both |
    prod := (RuntimePolicy named: 'production') require: #noProfiler; require: #noStepping; yourself.
    dbg := (RuntimePolicy named: 'mise au point') allow: #noStepping; yourself.
    trace := (RuntimePolicy named: 'traces') require: #noStepping; allow: #noProfiler; yourself.
    (self expect: (prod conflictsWith: dbg)) to equal: #(#noStepping).
    (self expect: [prod compose: dbg]) to raise: RuntimePolicyConflict.
    both := dbg compose: ((RuntimePolicy named: 'serveur') require: #noProfiler; yourself).
    (self expect: (both requires: #noProfiler)) to beTrue.
    (self expect: (both requires: #noStepping)) to beFalse.
    (self expect: [both compose: trace]) to raise: RuntimePolicyConflict.
    (self expect: (dbg conflictsWith: trace)) to equal: #(#noStepping).
    (self expect: [RuntimePolicy new setName: 'x'; require: #nope]) to raise: Error.
    (self expect: prod unsatisfiable) to equal: #()
  ]
  "une politique posée sur le vat refuse qu'un de ses processus rompe un invariant qu'elle exige :
   la rupture et l'écrivain échouent, le code reste spécialisé"
  testAPolicyRefusesABreakInItsVat [
    | r |
    r := self inChild: '| p e1 e2 |
      p := (RuntimePolicy named: ''production'') require: #noProfiler; yourself.
      RuntimePolicy for: Vat current put: p.
      e1 := [(RuntimeInvariant named: #noProfiler) break: ''essai''. nil] on: RuntimePolicyViolation do: [:e | e class name].
      e2 := [Profiler spyOn: [3 + 4] period: 10000 counts: true. nil] on: RuntimePolicyViolation do: [:e | e class name].
      {e1. e2. RuntimeInvariant holds: #noProfiler. RuntimePolicy current name. ((RuntimeInvariant named: #noStepping) break: ''permis'') printString. RuntimeInvariant holds: #noStepping}'.
    (self expect: (r copyFrom: 1 to: 4)) to equal: #(#RuntimePolicyViolation #RuntimePolicyViolation true 'production').
    (self expect: (r at: 5)) to startWith: '#noStepping rompu'.
    (self expect: (r at: 6)) to beFalse
  ]
  "la politique ne coûte rien ailleurs : elle n'est lue qu'à la rupture, le code des chemins chauds
   est le même avec ou sans elle ; la politique de l'hôte (sans) n'exige rien"
  testAPolicyCostsNothingOnHotPaths [
    | r |
    (self expect: RuntimePolicy current name) to equal: 'aucune'.
    r := self inChild: '| before |
      before := (LispEnvironment runtime functionNamed: ''activate!'') disassembly.
      RuntimePolicy for: Vat current put: ((RuntimePolicy named: ''p'') require: #noProfiler; yourself).
      {before = (LispEnvironment runtime functionNamed: ''activate!'') disassembly. RuntimePolicy current unsatisfiable}'.
    (self expect: r) to equal: #(true #())
  ]
]
