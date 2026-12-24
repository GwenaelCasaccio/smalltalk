"Les types comme valeurs, étape 3 (#240) : facettes décrites par un protocole (84-typesvaluesfacet.st)."

Object subclass: FacetAccount [
  | owner balance history secret |
  owner [ ^owner ]
  balance [ ^balance ]
  history [ ^history ]
  me [ ^self ]
  secret [ ^secret ]
  setOwner: o [ owner := o. balance := 0. history := OrderedCollection new. secret := 'clé' ]
  deposit: n [ balance := balance + n. history add: n ]
  "un résultat menteur : le protocole promet un entier"
  lie [ ^'pas un entier' ]
  wrongAnswer [ ^#bad ]
]

TestCase subclass: TypeValuesFacetTest [
  | account |
  setUp [ account := FacetAccount new setOwner: 'Ann' ]
  reader [ ^account restrictedTo: '{ balance -> Integer; owner -> String }' ]
  denied: aBlock [
    | e |
    e := nil.
    aBlock on: FacetViolation do: [:x | e := x. x return: nil].
    self expect: e notNil.
    ^e
  ]

  testProtocolMessagesPass [
    | r |
    r := self reader.
    (self expect: r balance) to equal: 0.
    (self expect: r owner) to equal: 'Ann'.
    account deposit: 7.
    (self expect: r balance) to equal: 7
  ]

  testNoMessageOutsideTheProtocolPasses [
    | r e |
    r := self reader.
    e := self denied: [r deposit: 3].
    (self expect: e selector) to equal: #deposit:.
    self expect: (e messageText includesSubstring: 'hors du protocole').
    #(#secret #history #yourself #me #hash #copy #shallowCopy #inspect #basicSize #size)
      do: [:s | self denied: [r perform: s]].
    (self expect: account balance) to equal: 0
  ]

  testPerformIsTheMessageItNames [
    | r |
    r := self reader.
    (self expect: (r perform: #balance)) to equal: 0.
    (self expect: (r perform: #owner withArguments: #())) to equal: 'Ann'.
    self denied: [r perform: #deposit: with: 3].
    self denied: [r perform: #deposit: withArguments: #(3)].
    self denied: [r perform: #perform:with: with: #deposit: with: 3].
    (self expect: account balance) to equal: 0
  ]

  testReflectionIsRefused [
    | r |
    r := self reader.
    self denied: [r instVarAt: 4].
    self denied: [r instVarNamed: 'secret'].
    self denied: [r instVarAt: 2 put: 1000].
    self denied: [r basicAt: 1].
    self denied: [r becomeForward: 3].
    self denied: [r instVarNamed: 'balance' put: 1000].
    (self expect: account balance) to equal: 0.
    "un miroir ne lit pas les champs d'un mandataire"
    (self expect: [(LiveObjectMirror on: r) fieldNamed: 'target']) to raise: MirrorError
  ]

  testTheFacetAnswersForItself [
    | r |
    r := self reader.
    self expect: (r respondsTo: #balance).
    self expect: (r respondsTo: #deposit:) not.
    self expect: (r respondsTo: #secret) not.
    (self expect: r class) to beIdenticalTo: TypedFacet.
    (self expect: r printString) to equal: 'a TypedFacet { balance -> Integer; owner -> String }'.
    self expect: r isNil not.
    (self expect: r facetType printString) to equal: '{ balance -> Integer; owner -> String }'.
    self expect: (r == account) not.
    self expect: (r ~~ account).
    self expect: (LiveObjectMirror isProxy: r)
  ]

  testArgumentsAreChecked [
    | g e |
    g := account restrictedTo: '{ deposit: Integer -> any }'.
    e := self denied: [g deposit: 'dix'].
    (self expect: e messageText) to equal: 'argument 1 de #deposit: : String au lieu de Integer'.
    self denied: [g deposit: nil].
    self denied: [g deposit: 3/2].
    g deposit: 5.
    (self expect: account balance) to equal: 5
  ]

  testResultsAreChecked [
    | g e |
    g := account restrictedTo: '{ lie -> Integer; wrongAnswer -> Integer | nil }'.
    e := self denied: [g lie].
    self expect: (e messageText includesSubstring: 'résultat de #lie').
    self denied: [g wrongAnswer]
  ]

  testResultsAreAttenuated [
    | g h |
    g := account restrictedTo: '{ history -> { size -> Integer }; me -> { balance -> Integer } }'.
    account deposit: 4.
    h := g history.
    (self expect: h class) to beIdenticalTo: TypedFacet.
    (self expect: h size) to equal: 1.
    self denied: [h add: 99].
    self denied: [h first].
    (self expect: account history size) to equal: 1.
    "la cible rendue sort en facette du protocole du résultat, jamais en clair"
    (self expect: g me balance) to equal: 4.
    self denied: [g me deposit: 1].
    self denied: [g me history]
  ]

  testTheTargetNeverEscapes [
    | g |
    g := account restrictedTo: '{ deposit: Integer -> any }'.
    (self expect: (g deposit: 1)) to beIdenticalTo: g
  ]

  testNamedProtocols [
    "l'environnement standard se construit (protocoles nommés)"
    <timeout: 120000>
    | c |
    c := 3 restrictedTo: 'Comparable<Integer>'.
    self expect: c < 5.
    self denied: [c + 1].
    self denied: [c < 'x']
  ]

  testOnlyProtocolsDescribeAFacet [
    self denied: [account restrictedTo: 'Integer'].
    self denied: [account restrictedTo: 'Array<Integer>']
  ]

  testFacetsDoNotCrossByWire [
    (self expect: [Wire encode: self reader]) to raise: WireError
  ]

  testComposesWithEdges [
    | e p |
    e := Edge on: account type: '{ balance -> Integer; history -> { size -> Integer } }'.
    p := e proxy.
    account deposit: 2.
    (self expect: p balance) to equal: 2.
    (self expect: p history size) to equal: 1.
    (self expect: [p deposit: 1]) to raise: MembraneError.
    e revoke.
    (self expect: [p balance]) to raise: RevokedReference
  ]

  testVatInterface [
    <timeout: 60000>
    | v ref stub f |
    Processor timeSlice: 0.
    v := Vat light: 'facette'.
    "l'objet offert est une facette faite par l'hôte (noms résolus ici) : chaque message est vérifié à
     l'arrivée, dans le vat"
    f := (FacetAccount new setOwner: 'Bob') restrictedTo: '{ balance -> Integer; deposit: Integer -> any }'.
    ref := (v run: [f]) wait.
    (ref deposit: 5) wait.
    (self expect: ref balance wait) to equal: 5.
    (self expect: [(ref deposit: 'x') wait]) to raise: Error.
    (self expect: [ref secret wait]) to raise: Error.
    (self expect: ref balance wait) to equal: 5.
    "souche : refus au départ, sans rien envoyer"
    stub := TypedFacet stubOn: ref type: '{ deposit: Integer -> any }'.
    self denied: [stub deposit: 'x'].
    self denied: [stub balance].
    (stub deposit: 1) wait.
    (self expect: ref balance wait) to equal: 6
  ]
]
