"FFI distant (plan des primitives distantes, étape 6) : le protocole, contre un assistant simulé en
 Smalltalk qui le parle comme l'assistant en C (ffi/) : espace 'Sim' (Widget, Button, Window),
 handles comptés, signaux par requêtes emboîtées."
Object subclass: FfiSimulator [
  | channel objects counts nextId conns nextConn required |
  FfiSimulator class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  "type -> #(parent méthodes propriétés signaux)"
  FfiSimulator class >> types [
    ^Dictionary new
      at: 'Sim.Widget' put: #(nil #('show' 'hide' 'get_visible') #('visible') #('destroy'));
      at: 'Sim.Button' put: #('Sim.Widget' #('set_label' 'get_label' 'clicked') #('label') #('clicked'));
      at: 'Sim.Window' put: #('Sim.Widget' #('set_title' 'get_title' 'set_child' 'get_child' 'close') #('title' 'child') #('close-request'));
      yourself
  ]
  setTransport: aTransport [
    objects := Dictionary new. counts := Dictionary new. conns := Dictionary new.
    nextId := 0. nextConn := 0. required := false.
    channel := RpcChannel on: aTransport handler: self
  ]
  channel [ ^channel ]
  liveObjects [ ^objects size ]
  close [ channel close ]
  "--- objets"
  info: aType [ ^FfiSimulator types at: aType ifAbsent: [self error: 'unknown type ' , aType printString] ]
  chainOf: aType [
    | r t |
    r := OrderedCollection new. t := aType.
    [t isNil] whileFalse: [r add: t. t := (self info: t) first].
    ^r
  ]
  type: aType has: anIndex named: aName [ ^(self chainOf: aType) anySatisfy: [:t | ((self info: t) at: anIndex) includes: aName] ]
  create: aType [
    | o |
    required ifFalse: [self error: 'namespace Sim not loaded'].
    self info: aType.
    nextId := nextId + 1.
    o := Dictionary new.
    o at: #type put: aType; at: #id put: nextId; at: #visible put: false.
    objects at: nextId put: o.
    counts at: nextId put: 0.
    ^o
  ]
  "un objet envoyé : compté"
  ref: o [
    o isNil ifTrue: [^nil].
    counts at: (o at: #id) put: (counts at: (o at: #id)) + 1.
    ^{#obj. o at: #id. o at: #type}
  ]
  objectOf: aRef [
    ((aRef isKindOf: Array) and: [aRef size >= 2 and: [aRef first == #obj]]) ifFalse: [self error: 'object expected'].
    ^objects at: (aRef at: 2) ifAbsent: [self error: 'unknown object ' , (aRef at: 2) printString]
  ]
  valueOf: v [ ^((v isKindOf: Array) and: [v notEmpty and: [v first == #obj]]) ifTrue: [self objectOf: v] ifFalse: [v] ]
  out: v [ ^(v isKindOf: Dictionary) ifTrue: [self ref: v] ifFalse: [v] ]
  get: o property: p [
    (self type: (o at: #type) has: 3 named: p) ifFalse: [self error: 'no property ' , p printString].
    ^o at: p asSymbol ifAbsent: [nil]
  ]
  set: o property: p to: v [
    (self type: (o at: #type) has: 3 named: p) ifFalse: [self error: 'no property ' , p printString].
    o at: p asSymbol put: (self valueOf: v)
  ]
  "un signal : chaque connexion, par une requête à la VM ; la réponse de la dernière"
  emit: o signal: aName arguments: args [
    | r |
    r := nil.
    (conns keys asSortedCollection: [:x :y | x <= y]) do: [:n | | c |
      c := conns at: n.
      (c first == o and: [c last = aName]) ifTrue: [r := channel call: 'signal' arguments: {n. self ref: o. args}]].
    ^r
  ]
  invoke: o method: m arguments: a [
    (self type: (o at: #type) has: 2 named: m) ifFalse: [self error: 'no method ' , m printString , ' in ' , (o at: #type)].
    m = 'show' ifTrue: [^o at: #visible put: true. nil].
    m = 'hide' ifTrue: [o at: #visible put: false. ^nil].
    m = 'get_visible' ifTrue: [^o at: #visible].
    (m startsWith: 'set_') ifTrue: [self set: o property: (m copyFrom: 5 to: m size) to: a first. ^nil].
    (m startsWith: 'get_') ifTrue: [^self get: o property: (m copyFrom: 5 to: m size)].
    m = 'clicked' ifTrue: [self emit: o signal: 'clicked' arguments: #(). ^nil].
    m = 'close' ifTrue: [
      (self emit: o signal: 'close-request' arguments: #()) == true ifTrue: [^false].
      o at: #visible put: false.
      ^true].
    ^self error: 'not simulated: ' , m
  ]
  "--- protocole"
  rpcRequest: aMethod arguments: a [
    | o |
    aMethod = 'hello' ifTrue: [a first = 1 ifFalse: [^self error: 'protocol version']. ^#(1 'simulateur')].
    aMethod = 'require' ifTrue: [
      ((a at: 1) = 'Sim' and: [(a at: 2) isNil or: [(a at: 2) = '1.0']])
        ifFalse: [^self error: 'Typelib file for namespace ' , (a at: 1) printString , ' not found'].
      required := true.
      ^true].
    aMethod = 'new' ifTrue: [
      o := self create: (a at: 1).
      1 to: (a at: 2) size by: 2 do: [:i | self set: o property: ((a at: 2) at: i) to: ((a at: 2) at: i + 1)].
      ^self ref: o].
    aMethod = 'call' ifTrue: [
      (a at: 1) isString ifTrue: [
        ((a at: 1) = 'Sim.Button' and: [(a at: 2) = 'new_with_label']) ifFalse: [^self error: 'no function ' , (a at: 2)].
        o := self create: 'Sim.Button'.
        o at: #label put: (a at: 3) first.
        ^self ref: o].
      ^self out: (self invoke: (self objectOf: (a at: 1)) method: (a at: 2) arguments: ((a at: 3) collect: [:v | self valueOf: v]))].
    aMethod = 'get' ifTrue: [^self out: (self get: (self objectOf: (a at: 1)) property: (a at: 2))].
    aMethod = 'set' ifTrue: [self set: (self objectOf: (a at: 1)) property: (a at: 2) to: (a at: 3). ^nil].
    aMethod = 'connect' ifTrue: [
      o := self objectOf: (a at: 1).
      (self type: (o at: #type) has: 4 named: (a at: 2)) ifFalse: [^self error: 'no signal ' , (a at: 2) printString].
      nextConn := nextConn + 1.
      conns at: nextConn put: {o. a at: 2}.
      ^nextConn].
    aMethod = 'disconnect' ifTrue: [conns removeKey: (a at: 2) ifAbsent: [nil]. ^nil].
    aMethod = 'emit' ifTrue: [
      o := self objectOf: (a at: 1).
      (self type: (o at: #type) has: 4 named: (a at: 2)) ifFalse: [^self error: 'no signal ' , (a at: 2) printString].
      ^self out: (self emit: o signal: (a at: 2) arguments: (a at: 3))].
    aMethod = 'describe' ifTrue: [^self info: (a at: 1)].
    aMethod = 'typeOf' ifTrue: [^(self objectOf: (a at: 1)) at: #type].
    ^self error: 'unknown request ' , aMethod
  ]
  rpcNotification: aMethod arguments: a [
    | id n |
    aMethod = 'release' ifFalse: [^self].
    id := a at: 1. n := a at: 2.
    (counts includesKey: id) ifFalse: [^self].
    counts at: id put: (counts at: id) - n.
    (counts at: id) <= 0 ifTrue: [
      counts removeKey: id. objects removeKey: id ifAbsent: [nil].
      conns := conns reject: [:c | (c first at: #id) = id]]
  ]
]

TestCase subclass: FfiTest [
  | sim ffi |
  setUp [
    | pair |
    pair := RpcMemoryTransport pair.
    sim := FfiSimulator on: pair last.
    ffi := FfiSession on: pair first.
    ffi require: 'Sim' version: '1.0'
  ]
  tearDown [ ffi close. sim close ]
  testMethodNames [
    (self expect: (FfiSession methodNameFor: #setTitle:)) to equal: 'set_title'.
    (self expect: (FfiSession methodNameFor: #show)) to equal: 'show'.
    (self expect: (FfiSession methodNameFor: #attach:left:top:width:height:)) to equal: 'attach'.
    (self expect: (FfiSession methodNameFor: #newWithLabel:)) to equal: 'new_with_label'
  ]
  testHelloAndRequire [
    (self expect: ffi hello) to equal: #(1 'simulateur').
    (self expect: [ffi require: 'Gtk' version: '4.0']) to raise: FfiError
  ]
  testObjectsMethodsProperties [
    | win |
    win := ffi new: 'Sim.Window' props: {'title' -> 'A'}.
    (self expect: win ffiType) to equal: 'Sim.Window'.
    (self expect: win getTitle) to equal: 'A'.
    win setTitle: 'B'.
    (self expect: (win get: 'title')) to equal: 'B'.
    win set: 'title' to: 'C'.
    (self expect: (win call: 'get_title')) to equal: 'C'.
    (self expect: win getVisible) to beFalse.
    win call: 'show'.
    (self expect: win getVisible) to beTrue.
    (self expect: (ffi typeOf: win)) to equal: 'Sim.Window'
  ]
  "un objet passé puis rendu : le même mandataire"
  testObjectsAsArgumentsKeepIdentity [
    | win b |
    win := (ffi type: 'Sim.Window') new.
    b := (ffi type: 'Sim.Button') newWithLabel: 'OK'.
    (self expect: b getLabel) to equal: 'OK'.
    win setChild: b.
    (self expect: win getChild) to beIdenticalTo: b.
    (self expect: (win get: 'child')) to beIdenticalTo: b
  ]
  "un signal : requête de l'assistant, le bloc reçoit l'émetteur ; il peut rappeler l'assistant"
  testSignals [
    | b n label c |
    b := (ffi type: 'Sim.Button') newWithLabel: 'OK'.
    n := 0.
    c := b on: 'clicked' do: [:btn | n := n + 1. label := btn getLabel. btn == b].
    b clicked. b clicked.
    (self expect: n) to equal: 2.
    (self expect: label) to equal: 'OK'.
    b disconnect: c.
    b clicked.
    (self expect: n) to equal: 2
  ]
  "signal émis par l'assistant à la demande ; sa valeur est celle du bloc"
  testEmit [
    | win b n |
    win := ffi new: 'Sim.Window'.
    b := (ffi type: 'Sim.Button') newWithLabel: 'OK'.
    n := 0.
    b on: 'clicked' do: [:btn | n := n + 1].
    win on: 'close-request' do: [:w | #garde].
    b emit: 'clicked'.
    (self expect: n) to equal: 1.
    (self expect: (win emit: 'close-request')) to equal: #garde.
    (self expect: [b emit: 'nothing']) to raise: FfiError
  ]
  "la réponse du bloc est celle du signal"
  testSignalAnswer [
    | win |
    win := ffi new: 'Sim.Window'.
    win show.
    win on: 'close-request' do: [:w | true].
    (self expect: win close) to beFalse.
    (self expect: win getVisible) to beTrue
  ]
  testErrors [
    | win |
    win := ffi new: 'Sim.Window'.
    (self expect: [win frobnicate]) to raise: FfiError.
    (self expect: [ffi new: 'Sim.Nothing']) to raise: FfiError.
    (self expect: [win get: 'nothing']) to raise: FfiError.
    (self expect: [win on: 'nothing' do: [:w | nil]]) to raise: FfiError.
    (self expect: [(ffi type: 'Sim.Window') frobnicate]) to raise: FfiError
  ]
  testDescribe [
    | d |
    d := (ffi type: 'Sim.Button') describe.
    (self expect: d first) to equal: 'Sim.Widget'.
    (self expect: ((d at: 2) includes: 'set_label')) to beTrue
  ]
  "un mandataire mort : son handle est rendu, l'assistant oublie l'objet"
  testReleaseWhenProxyDies [
    "pas de compte avant la boucle : sous une collecte par petits pas, un mandataire peut déjà être
     mort et son handle rendu"
    self makeGarbage.
    [sim liveObjects > 0] whileTrue: [Smalltalk gc. (Delay forMilliseconds: 10) wait].
    (self expect: ffi liveHandles) to equal: 0
  ]
  makeGarbage [ 3 timesRepeat: [(ffi new: 'Sim.Window') setTitle: 'x'] ]
  "rendu explicite ; un handle reçu de nouveau pendant ce temps reste bon"
  testExplicitRelease [
    | win b |
    win := ffi new: 'Sim.Window'.
    b := (ffi type: 'Sim.Button') newWithLabel: 'OK'.
    win setChild: b.
    win getChild. win getChild.
    ffi release: b.
    [sim liveObjects > 1] whileTrue: [(Delay forMilliseconds: 1) wait].
    (self expect: [b getLabel]) to raise: FfiError
  ]
  "l'assistant parti : RpcDied"
  testAssistantGone [
    | win |
    win := ffi new: 'Sim.Window'.
    sim close.
    (self expect: [win getTitle]) to raise: RpcDied
  ]
]
