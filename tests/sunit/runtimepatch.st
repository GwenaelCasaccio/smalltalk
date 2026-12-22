"Mise à jour à chaud d'une fonction du runtime écrite en Smalltalk système (épique #299, étape 9 :
 SysRuntimePatch, 99-xsystemzupdate.st) : module réduit, vérifié par les types, compilé par
 SysCompiler, appliqué par RuntimeUpdate après validation dans des VM enfants"
TestCase subclass: RuntimePatchTest [
  "(l'analyse d'un module du runtime coûte : #325)"
  RuntimePatchTest class >> defaultTimeoutMs [ ^600000 ]
  "fl-largest (plus grand bloc libre de l'ancien tas), servie par le module SysRtGc de l'objet de
   l'amorçage : même résultat, écrit autrement (recherche de la liste non vide par une boucle à
   compteur montant, maximum en ligne)"
  variant [
    ^'flLargest [
    <lisp: ''fl-largest''>
    | k top r b s |
    r := (Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'').
    top := -1.
    k := 0.
    [k < self flNbins] whileTrue: [(self flHead: k) = 0 ifFalse: [top := k]. k := k + 1].
    top >= 0 ifTrue: [
      b := self flHead: top.
      [b] whileTrue: [s := 8 * (3 + (self oopSize: b)). s > r ifTrue: [r := s]. b := Memory at: b]].
    ^r
  ]'
  ]
  "le texte d'origine de la méthode, dans le source du module"
  original [
    | src f |
    src := SysRuntime sourceOf: #SysRtGc.
    f := ((SysAnalyzer analyze: src) moduleNamed: #SysRtGc) functionAt: #flLargest.
    ^src copyFrom: f node start + 1 to: f node stop
  ]
  testSelectorAndReducedSource [
    | p src |
    p := SysRuntimePatch module: #SysRtGc method: self variant.
    (self expect: p selector) to equal: #flLargest.
    (self expect: p printString) to equal: 'SysRtGc>>flLargest'.
    src := p source.
    (self expect: (src includesSubstring: 'top := -1')) to beTrue.
    (self expect: (src includesSubstring: 'SysRtGc class >> flHead:')) to beTrue.
    (self expect: (src includesSubstring: 'SysRtGc class >> mnCopy')) to beFalse.
    (self expect: src size < 20000) to beTrue
  ]
  "un problème de types refuse tout : rien n'est changé"
  testTypeProblemIsRefused [
    | p before |
    before := (LispEnvironment runtime functionNamed: 'fl-largest') source.
    p := SysRuntimePatch module: #SysRtGc method: 'flLargest [
    <lisp: ''fl-largest''>
    ^Lisp at: ''st-nil''
  ]'.
    (self expect: [p install]) to raise: SysCompileError.
    (self expect: (LispEnvironment runtime functionNamed: 'fl-largest') source) to equal: before
  ]
  testRefusals [
    (self expect: [(SysRuntimePatch module: #SysRtGc method: 'flLargest [ ^0 ]') source]) to raise: SysCompileError.
    (self expect: [(SysRuntimePatch module: #SysRtGc method: 'absente [ <lisp: ''x''> ^0 ]') source]) to raise: SysCompileError.
    (self expect: [(SysRuntimePatch module: #SysRtNope method: 'flLargest [ ^0 ]') source]) to raise: SysCompileError
  ]
  "une fonction du GC changée à chaud : validée (mêmes résultats, tas cohérent), appliquée, servie
   par sa nouvelle version ; puis le texte d'origine reprend sa place"
  testGcFunctionUpdatedValidatedAndApplied [
    <timeout: 1800000>
    | u r f |
    u := RuntimeUpdate module: #SysRtGc method: self variant.
    (self expect: u name) to equal: 'SysRtGc flLargest'.
    "rejeu dans deux VM enfants : 98 s virtuelles en tout, 135 s sous ST_GC_STEP=200 ST_GC_YOUNG=65536
     depuis que le runtime est servi par ses modules (étapes 10c à 10e) ; le délai par défaut, 120 s
     par rejeu, était dépassé sous cette variante"
    u timeoutMs: 600000.
    [r := u validate.
     (self expect: r accepted) to beTrue.
     u apply.
     "l'entrée du nom Lisp saute à la nouvelle version (aucun renvoi en Lisp)"
     (self expect: (RuntimeFunctionMirror named: 'fl-largest') state) to equal: #patched.
     (self expect: (LispEnvironment runtime functionNamed: 'SysRtGc>>flLargest') fileName) to equal: 'runtime-update SysRtGc>>flLargest'.
     Smalltalk gcAtOnce.
     (self expect: (Smalltalk gcStats at: #largestFreeBytes) > 0) to beTrue.
     (self expect: (LispEnvironment runtime evaluate: '(heap-verify)')) to equal: 0]
      ensure: [(SysRuntimePatch module: #SysRtGc method: self original) install].
    (self expect: (LispEnvironment runtime evaluate: '(fl-largest)') > 0) to beTrue
  ]
]
