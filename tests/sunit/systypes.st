"Smalltalk système, types machine et effets (épique #299, étape 2 ; st/kernel/99-xsystemtypes.st,
 docs/smalltalk-systeme.md) : objets gardés à travers un point sûr (locaux, pile, branches, boucles),
 propagation de l'effet par les appels (au Lisp compris, par les faits du lint), racines et
 transitoires, barrière d'écriture, conversions, largeurs, retours ; régressions : les défauts que le
 lint des points sûrs a trouvés dans le runtime, traduits."
TestCase subclass: SysTypesTest [
  "problèmes (descriptions) d'un source"
  problemsOf: aString [ ^(SysTypeChecker problemsOf: aString) collect: [:p | p description] ]
  "un module M : f: o (o un objet), puis d'autres fonctions"
  module: body [ ^self module: body extra: '' ]
  module: body extra: functions [ ^'SysModule subclass: M [
  M class >> f: o [
    <args: #(''Oop'') returns: ''Word''>
    | x t w |
    ' , body , '
  ]
' , functions , '
]' ]
  "messages seulement"
  messagesOf: aString [ ^(SysTypeChecker problemsOf: aString) collect: [:p | p message] ]

  "--- les exemples de l'étape 1 sont bien typés"
  testExamplesAreWellTyped [
    (self expect: (self problemsOf: SysExamples unicodeSource)) to equal: #().
    (self expect: (self problemsOf: SysExamples barrierSource)) to equal: #().
    (self expect: (self problemsOf: SysExamples interpreterSource)) to equal: #()
  ]

  "--- objets gardés à travers un point sûr"
  testObjectKeptAcrossASafePoint [
    (self expect: (self problemsOf: (self module: 'Lisp call: ''gc-check!''.
    ^Memory at: o'))) to equal: #('6:17: l''objet o est gardé à travers un point sûr (ligne 5 : gc-check!)')
  ]
  testReassignedObjectIsFresh [
    (self expect: (self problemsOf: (self module: 'Lisp call: ''gc-check!''.
    o := Lisp call: ''root-get'' with: 0.
    ^Memory at: o'))) to equal: #()
  ]
  testObjectOnTheStack [
    (self expect: (self messagesOf: (self module: '^Lisp call: ''oop-at-put!'' with: o with: 1 with: (Lisp call: ''gc-check!'')')))
      to equal: #('un objet attend sur la pile pendant un appel qui peut collecter')
  ]
  testOperandOrderMatters [
    "l'objet est lu après l'appel qui collecte : rien n'attend sur la pile"
    (self expect: (self problemsOf: (self module: '^Lisp call: ''oop-at-put!'' with: (Lisp call: ''gc-check!'') with: 1 with: (Lisp call: ''root-get'' with: 0)'))) to equal: #()
  ]
  testEffectPropagatesThroughCalls [
    | p |
    p := SysAnalyzer analyze: (self module: 'self g. ^Memory at: o' extra: '  M class >> g [ ^self h ]
  M class >> h [ ^Lisp call: ''gc-ensure!'' with: 8 ]
  M class >> k [ ^1 ]').
    (self expect: ((SysTypeChecker check: p) collect: [:x | x message]) asArray)
      to equal: #('l''objet o est gardé à travers un point sûr (ligne 5 : M g)').
    (self expect: ((SysTypeChecker new check: p; yourself) collects: ((p moduleNamed: #M) functionAt: #k))) to beFalse
  ]
  testNoCollectStopsTheEffect [
    (self expect: (self problemsOf: (self module: 'self g. ^Memory at: o' extra: '  M class >> g [ <noCollect> ^Lisp call: ''gc-check!'' ]'))) to equal: #()
  ]
  testSafepointPragma [
    (self expect: (self messagesOf: (self module: 'self g. ^Memory at: o' extra: '  M class >> g [ <safepoint> ^0 ]')))
      to equal: #('l''objet o est gardé à travers un point sûr (ligne 5 : M g)')
  ]
  testIndirectCallCollects [
    (self expect: (self messagesOf: (self module: 't := #g. t value. ^Memory at: o' extra: '  M class >> g [ ^0 ]')))
      to equal: #('l''objet o est gardé à travers un point sûr (ligne 5 : appel indirect)').
    (self expect: (self problemsOf: ('SysModule subclass: M [
  M class >> f: o [ <args: #(''Oop'')> <indirectSafe> | t | t := #g. t value. ^Memory at: o ]
  M class >> g [ ^0 ]
]'))) to equal: #()
  ]
  testStaleValueAcceptedByAStaleOkFunction [
    (self expect: (self problemsOf: (self module: 'Lisp call: ''gc-check!''. ^Lisp call: ''int?'' with: o'))) to equal: #()
  ]

  "--- chemins"
  testBranchJoin [
    (self expect: (self messagesOf: (self module: 'o ifTrue: [Lisp call: ''gc-check!'']. ^Memory at: o')))
      to equal: #('l''objet o est gardé à travers un point sûr (ligne 5 : gc-check!)')
  ]
  testReturnInABranch [
    (self expect: (self problemsOf: (self module: 'x ifTrue: [Lisp call: ''gc-check!''. ^0]. ^Memory at: o'))) to equal: #()
  ]
  testTrapEndsAPath [
    (self expect: (self problemsOf: (self module: 'x ifTrue: [Lisp call: ''gc-check!''. Sys trap: 9]. ^Memory at: o'))) to equal: #()
  ]
  testLoop [
    "lu au début du corps, périmé au tour suivant"
    (self expect: (self messagesOf: (self module: '[x > 0] whileTrue: [Memory at: o. Lisp call: ''gc-check!''. x := x - 1]. ^0')))
      to equal: #('l''objet o est gardé à travers un point sûr (ligne 5 : gc-check!)')
  ]
  testCaseOf [
    (self expect: (self messagesOf: (self module: 'x caseOf: {[0] -> [Lisp call: ''gc-check!'']. [1] -> [x := 2]}. ^Memory at: o')))
      to equal: #('l''objet o est gardé à travers un point sûr (ligne 5 : gc-check!)')
  ]

  "--- racines et transitoires"
  testObjectGlobalMustBeARoot [
    (self expect: (self messagesOf: 'SysModule subclass: M [ <global: #G type: ''Oop''> G := 0. ]'))
      to equal: #('la globale G garde un objet : la déclarer racine ou transitoire').
    (self expect: (self problemsOf: 'SysModule subclass: M [ <global: #G type: ''Oop''> <roots: #(#G)> G := 0. ]')) to equal: #()
  ]
  testTransientGlobalReadAfterASafePoint [
    (self expect: (self messagesOf: 'SysModule subclass: M [
  <global: #T type: ''Oop''> <transients: #(#T)>
  T := 0.
  M class >> f [ Lisp call: ''gc-check!''. ^T as: ''Word'' ]
  M class >> g [ T := Lisp call: ''root-get'' with: 0. ^T as: ''Word'' ]
]')) to equal: #('la globale transitoire T est relue après un point sûr (ligne 4 : gc-check!)')
  ]
  testLispTransientsAndRoots [
    (self expect: (self messagesOf: (self module: 'Lisp call: ''gc-check!''. ^(Lisp at: ''run-result'') as: ''Word''')))
      to equal: #('la globale transitoire run-result est relue après un point sûr (ligne 5 : gc-check!)').
    "une racine est tenue à jour par le GC"
    (self expect: (self problemsOf: (self module: 'Lisp call: ''gc-check!''. ^(Lisp at: ''ip-ctx'') as: ''Word'''))) to equal: #().
    (self expect: (self messagesOf: (self module: 'Lisp at: ''foo'' put: o. ^0')))
      to equal: #('la globale Lisp foo reçoit un objet : ni racine ni transitoire')
  ]

  "--- barrière d'écriture"
  testBarrier [
    (self expect: (self messagesOf: (self module: 'Memory at: x put: o. ^0')))
      to equal: #('objet écrit en mémoire sans la barrière d''écriture').
    (self expect: (self problemsOf: 'SysModule subclass: M [ M class >> f: o [ <barrier> <args: #(''Oop'')> Memory at: o + 24 put: o ] ]')) to equal: #()
  ]

  "--- types"
  testConversionsAreExplicit [
    (self expect: (self messagesOf: (self module: '<var: #w type: ''Word''> w := o. ^w')))
      to equal: #('w : Word ne reçoit pas Oop').
    (self expect: (self problemsOf: (self module: '<var: #w type: ''Word''> w := o as: ''Word''. ^w'))) to equal: #()
  ]
  testMixedLocal [
    (self expect: (self messagesOf: (self module: 'x ifTrue: [t := o] ifFalse: [t := 1]. ^t as: ''Word''')))
      to equal: #('t est un objet ou un mot selon le chemin : déclarer son type')
  ]
  testPointerWidth [
    (self expect: (self messagesOf: (self module: '<var: #w type: ''Ptr<UInt32>''> w := x as: ''Ptr<UInt32>''. ^Memory u8At: w')))
      to equal: #('accès u8At: par un Ptr<UInt32>').
    (self expect: (self problemsOf: (self module: '<var: #w type: ''Ptr<UInt32>''> w := x as: ''Ptr<UInt32>''. ^Memory u32At: w + 4'))) to equal: #()
  ]
  testReturnTypes [
    (self expect: (self messagesOf: (self module: '^o'))) to equal: #('M f: rend Oop, déclaré Word').
    (self expect: (self messagesOf: 'SysModule subclass: M [ M class >> f [ <returns: ''Oop''> ^1 ] ]')) to equal: #('M f rend Word, déclaré Oop')
  ]
  testArgumentTypes [
    (self expect: (self messagesOf: (self module: '^self g: 1' extra: '  M class >> g: y [ <arg: #y type: ''Oop''> ^0 ]')))
      to equal: #('argument 1 de M g: : Oop ne reçoit pas Word')
  ]
  testArithmeticOnObjects [
    (self expect: (self messagesOf: (self module: '^(o * 2) as: ''Word'''))) to equal: #('* sur Oop et Word').
    "adresse d'un champ, différence de deux objets, test d'étiquette : permis"
    (self expect: (self problemsOf: (self module: '^((o + 24) - o) + (o bitAnd: 7)'))) to equal: #()
  ]
  testStructFieldTypes [
    (self expect: (self messagesOf: 'SysStruct subclass: Asm [ <field: #code type: ''Ptr<UInt8>''> | code len | ]
SysModule subclass: M [ M class >> f [ | a | a := Asm new. Asm len: a put: 3. Asm code: a put: 1. ^Memory u8At: (Asm code: a) ] ]'))
      to equal: #('champ code : Ptr<UInt8> ne reçoit pas Word')
  ]
  testUnknownType [
    | e |
    e := [SysAnalyzer analyze: 'SysModule subclass: M [ M class >> f [ <returns: ''Foo''> ^1 ] ]'. nil] on: SysDialectError do: [:x | x return: x].
    (self expect: e messageText) to equal: 'type inconnu : Foo'
  ]

  "--- régressions : défauts trouvés par le lint dans le runtime (docs/journal/lisp.md), traduits"
  "send! : la méthode gardée à travers la primitive, puis activée par le repli"
  testRegressionPrimitiveFallback [
    (self expect: (self messagesOf: 'SysModule subclass: M [
  M class >> send: cls selector: sel argc: n [
    <args: #(''Oop'' ''Oop'' ''Word'')>
    | m |
    m := (Lisp call: ''mc-probe'' with: cls with: sel) as: ''Oop''.
    (Lisp call: ''do-prim!'' with: 1 with: n) = 0 ifTrue: [^Lisp call: ''activate!'' with: m with: n with: 0].
    ^0
  ]
]')) to equal: #('l''objet m est gardé à travers un point sûr (ligne 6 : do-prim!)')
  ]
  "basicNew: : la taille recalculée avec le receveur d'avant la collecte"
  testRegressionBasicNew [
    (self expect: (self messagesOf: 'SysModule subclass: M [
  M class >> basicNew: rcv [
    <args: #(''Oop'')>
    Lisp call: ''gc-ensure!'' with: 64.
    ^Lisp call: ''oop-size'' with: rcv
  ]
]')) to equal: #('l''objet rcv est gardé à travers un point sûr (ligne 4 : gc-ensure!)')
  ]
  "création du processus idle : la classe Process lue avant gc-ensure!"
  testRegressionIdleProcess [
    (self expect: (self messagesOf: 'SysModule subclass: M [
  M class >> idle [
    | cls |
    cls := Lisp at: ''cls-process''.
    Lisp call: ''gc-ensure!'' with: 128.
    ^(Lisp call: ''oop-alloc'' with: cls with: 14) as: ''Word''
  ]
]')) to equal: #('l''objet cls est gardé à travers un point sûr (ligne 5 : gc-ensure!)')
  ]
  "run! : le résultat d'un run! englobant gardé dans un local pendant l'interprétation imbriquée"
  testRegressionNestedRun [
    (self expect: (self messagesOf: 'SysModule subclass: M [
  M class >> run [
    | saved |
    saved := Lisp at: ''run-result''.
    Lisp call: ''run!''.
    Lisp at: ''run-result'' put: saved.
    ^0
  ]
]')) to equal: #('l''objet saved est gardé à travers un point sûr (ligne 5 : run!)')
  ]
  "stjit-send! : le contexte d'avant l'envoi comparé par adresse à ip-ctx"
  testRegressionContextCompared [
    (self expect: (self messagesOf: 'SysModule subclass: M [
  M class >> send [
    | c |
    c := Lisp at: ''ip-ctx''.
    Lisp call: ''do-prim!'' with: 1 with: 0.
    ^(Lisp at: ''ip-ctx'') = c
  ]
]')) to equal: #('l''objet c est gardé à travers un point sûr (ligne 5 : do-prim!)')
  ]
]
