"Motifs de mandataires prêts à l'emploi (épique #259, étape 10 #270 ; st/kernel/81-proxypatterns.st,
 docs/proxys.md) : un exemple qui s'exécute pour chacun"
Object subclass: PpAccount [
  | balance history |
  PpAccount class >> new [ ^self basicNew setUp ]
  setUp [ balance := 0. history := OrderedCollection new ]
  balance [ ^balance ]
  history [ ^history ]
  deposit: n [ balance := balance + n. history add: n ]
  yourself [ ^self ]
]

TestCase subclass: ProxyPatternsTest [
  "contrôle d'accès : une facette qui ne laisse que la lecture"
  testAccessControl [
    | a p |
    a := PpAccount new.
    a deposit: 10.
    p := Proxy on: a allowing: #(#balance).
    (self expect: p balance) to equal: 10.
    (self expect: [p deposit: 5]) to raise: ProxyAccessDenied.
    (self expect: a balance) to equal: 10.
    (self expect: [Wire encode: {p}]) to raise: WireError.
    (self expect: (LiveObjectMirror isProxy: p)) to beTrue
  ]

  "trace et mesure : chaque message noté et compté, le résultat inchangé"
  testTraceAndMeasure [
    | h p |
    h := TraceHandler new.
    p := Proxy target: (OrderedCollection new) handler: h.
    p add: 3; add: 4.
    (self expect: p size) to equal: 2.
    (self expect: (p inject: 0 into: [:x :y | x + y])) to equal: 7.
    (self expect: (h countOf: #add:)) to equal: 2.
    (self expect: (h log collect: [:e | e key]) asArray) to equal: #(#add: #add: #size #inject:into:).
    (self expect: (h timeOf: #add:) >= 0) to beTrue
  ]

  "lecture seule : la lecture passe, toute modification est refusée et la cible reste intacte"
  testReadOnly [
    | a p |
    a := PpAccount new.
    a deposit: 10.
    p := Proxy readOnly: a.
    (self expect: p balance) to equal: 10.
    (self expect: p history first) to equal: 10.
    (self expect: p history == a history) to beTrue.
    (self expect: [p deposit: 1]) to raise: ModificationForbidden.
    (self expect: a balance) to equal: 10.
    (self expect: a history size) to equal: 1.
    (self expect: p yourself == p) to beTrue
  ]

  "versions : la cible n'est jamais changée ; chaque modification fait une version, on peut revenir"
  testVersions [
    | a h p |
    a := PpAccount new.
    h := VersionHandler new.
    p := Proxy target: a handler: h.
    p deposit: 10.
    p deposit: 5.
    (self expect: p balance) to equal: 15.
    (self expect: p history asArray) to equal: #(10 5).
    (self expect: a balance) to equal: 0.
    (self expect: h versions size) to equal: 2.
    "une lecture ne fait pas de version"
    p balance.
    (self expect: h versions size) to equal: 2.
    h revertTo: 2.
    (self expect: p balance) to equal: 10.
    h revertTo: 1.
    (self expect: p balance) to equal: 0
  ]

  "les copies du graphe : partagés laissés tels quels, cycles suivis"
  testGraphCopy [
    | g a b c |
    a := OrderedCollection new.
    a add: a; add: #sym; add: 'texte'.
    g := ProxyGraph new.
    c := g copy: a.
    (self expect: c == a) to beFalse.
    (self expect: c first == c) to beTrue.
    (self expect: (c at: 2) == #sym) to beTrue.
    (self expect: (g same: c as: a)) to beTrue.
    c add: 1.
    (self expect: (g same: c as: a)) to beFalse.
    b := g originalOf: c.
    (self expect: b == a) to beTrue
  ]

  "outil : les mandataires vivants comptés par gestionnaire"
  testLiveReport [
    | p q r |
    p := Proxy readOnly: #(3 4) copy.
    q := Proxy readOnly: #(5 6) copy.
    r := Proxy liveReport.
    (self expect: ((r detect: [:e | e first = #ReadOnlyHandler] ifNone: [{nil. 0}]) at: 2) >= 2) to beTrue.
    (self expect: p first + q first) to equal: 8
  ]
]
