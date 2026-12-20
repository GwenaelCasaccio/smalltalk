"Sondes dans le runtime, posées depuis l'image (épique « runtime vivant », piste 5, #121) :
 st/16-probes.lisp, st/kernel/99-lispprobes.st"
Object subclass: ProbeTarget [
  | a |
  a: x [ a := x ]
  probedSelector [ ^1 ]
  otherSelector [ ^2 ]
]

TestCase subclass: RuntimeProbeTest [
  RuntimeProbeTest class >> defaultTimeoutMs [ ^600000 ]
  tearDown [ RuntimeProbe removeAll ]
  env [ ^LispEnvironment runtime ]
  pointSource: aName [ ^(self env functionNamed: aName) source ]
  allocate: n [ | keep | keep := OrderedCollection new. 1 to: n do: [:i | keep add: (ProbeTarget new a: i)]. Smalltalk gcAtOnce. ^keep ]

  testPointsAndFields [
    (self expect: RuntimeProbe points) to equal: #(#gcMove #lookupMiss #contextRefused).
    (self expect: (RuntimeProbe fieldsOf: #gcMove)) to equal: #(#object #class #bytes #promoted).
    (self expect: (RuntimeProbe fieldsOf: #lookupMiss)) to equal: #(#class #selector #found).
    (self expect: [RuntimeProbe on: #nope]) to raise: Error.
    (self expect: [(RuntimeProbe on: #gcMove) where: #nope is: 1]) to raise: Error
  ]
  "sans sonde, un point inliné ne laisse aucune instruction : aucun appel dans le code qui l'inline"
  testEmptyPointsLeaveNoCode [
    "probe-lookup-miss! et probe-context-refused! ne sont plus inlinés : lookup et do-return! sont
     servies par les modules SysRtObject et SysRtInterp de l'objet de l'amorçage (épique #299, étapes
     8a et 8e), qui les appellent"
    #('probe-gc-move!') do: [:n | | users |
      users := (self env functionNamed: n) inlinedInto select: [:f | f isCurrent].
      (self expect: users isEmpty) to beFalse.
      users do: [:f | (self expect: (f disassembly includesSubstring: n)) to beFalse]]
  ]
  "un échec du cache sur un sélecteur : un événement (l'appel suivant trouve le cache) ; classe et
   sélecteur retrouvés par leur oid"
  testLookupMiss [
    | p ev |
    p := RuntimeProbe on: #lookupMiss.
    p where: #selector is: #probedSelector.
    ev := p during: [ProbeTarget new probedSelector; otherSelector; probedSelector].
    (self expect: ev size) to equal: 1.
    (self expect: (ev first objectAt: #class)) to beIdenticalTo: ProbeTarget.
    (self expect: (ev first objectAt: #selector)) to beIdenticalTo: #probedSelector.
    (self expect: (ev first at: #found)) to beTrue
  ]
  "le point retrouve sa source d'origine une fois la dernière sonde retirée ; deux sondes au même
   point voient chacune ce qu'elles filtrent"
  testRemoveRestoresThePoint [
    | before p q n |
    before := self pointSource: 'probe-lookup-miss!'.
    p := RuntimeProbe on: #lookupMiss. p where: #selector is: #probedSelector.
    q := RuntimeProbe on: #lookupMiss. q where: #selector is: #otherSelector.
    p install. q install.
    (self expect: (self pointSource: 'probe-lookup-miss!') = before) to beFalse.
    (self expect: RuntimeProbe installed size) to equal: 2.
    ProbeTarget new probedSelector; otherSelector.
    p remove.
    n := q count.
    Smalltalk gcAtOnce.
    ProbeTarget new probedSelector; otherSelector.
    RuntimeProbe drain.
    (self expect: p count) to equal: 1.
    (self expect: q count) to equal: n + 1.
    q remove.
    (self expect: (self pointSource: 'probe-lookup-miss!')) to equal: before.
    (self expect: RuntimeProbe installed isEmpty) to beTrue
  ]
  "la collecte mineure : chaque copie d'une instance, et rien d'autre ; tas cohérent ensuite"
  testGcMove [
    | p ev |
    p := RuntimeProbe on: #gcMove.
    p where: #class is: ProbeTarget.
    ev := p during: [self allocate: 300].
    (self expect: p count) to beAtLeast: 300.
    (self expect: (ev allSatisfy: [:e | (e objectAt: #class) == ProbeTarget])) to beTrue.
    (self expect: (ev first at: #bytes)) to equal: 32.
    (self expect: (self env evaluate: '(heap-verify)')) to equal: 0
  ]
  "deux filtres (oid, entier) ; plus d'événements que le tampon entre deux lectures : les plus anciens sont
   comptés perdus"
  testLostEvents [
    | p lost |
    lost := RuntimeProbe lost.
    p := RuntimeProbe on: #gcMove.
    p where: #class is: ProbeTarget; where: #bytes atLeast: 32.
    p during: [self allocate: 6000].
    (self expect: RuntimeProbe lost - lost) to beAtLeast: 1.
    (self expect: p events size) to equal: p keep
  ]
  "un contexte capturé par un bloc n'est pas recyclé : raison #escaped"
  testContextRefused [
    | p ev |
    p := RuntimeProbe on: #contextRefused.
    p where: #reason is: #escaped.
    ev := p during: [1 to: 5 do: [:i | [:x | x] value: i]].
    (self expect: ev isEmpty) to beFalse.
    (self expect: (ev allSatisfy: [:e | (e at: #reason) == #escaped])) to beTrue
  ]
  "le code de la sonde : filtres, puis l'écriture d'un événement"
  testLispCode [
    | p |
    p := RuntimeProbe on: #lookupMiss.
    p where: #found is: false.
    (self expect: (p lispCode includesSubstring: '(= (if method 1 0) 0)')) to beTrue.
    (self expect: (p lispCode includesSubstring: '(probe-record! ')) to beTrue
  ]
]
