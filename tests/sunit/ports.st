"Ports de primitives (plan des primitives distantes, étape 2) : le runtime confie les primitives
 d'autorité d'un processus à son port, même appelées directement ; le code du port qui répond va au
 port d'en dessous (pas de boucle) ; héritage par les processus créés ; port imposé à un processus
 neuf ; cellules créées par le runtime seul ; un port n'ajoute aucun droit dans un vat."
PrimitivePort subclass: EchoPort [
  | seen |
  "le port appelle lui-même des primitives d'autorité en répondant : elles ne lui reviennent pas"
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    seen := (seen ifNil: [0]) + 1.
    Smalltalk classGeneration.
    ^self forward: aPrimitive receiver: anObject arguments: anArray
  ]
  seen [ ^seen ifNil: [0] ]
]

PrimitivePort subclass: InnerProbePort [
  | inside |
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    inside := Primitive currentPort.
    ^self forward: aPrimitive receiver: anObject arguments: anArray
  ]
  inside [ ^inside ]
]

TestCase subclass: PrimitivePortTest [
  names: calls [ ^(calls collect: [:c | c first]) asArray ]
  testRecordsAuthorityPrimitivesOnly [
    | r |
    r := Primitive record: [3 + 4. 'abc' size. Smalltalk classGeneration].
    (self expect: (self names: r)) to equal: #(#systemDictionaryClassGeneration).
    (self expect: (r first at: 2)) to beIdenticalTo: Smalltalk
  ]
  "appelée directement (sans enveloppe comme Fs) : la primitive va quand même au port"
  testDirectCallGoesToThePort [
    | r |
    r := Primitive record: [Fs capSys: 1 a: nil b: nil cap: Capability system].
    (self expect: (self names: r)) to equal: #(#fsSys).
    (self expect: ((r first at: 3) at: 4)) to beIdenticalTo: Capability system
  ]
  testResultIsTheForwardedOne [
    | g |
    g := Primitive record: [Smalltalk classGeneration].
    (self expect: (Primitive usePort: RecordingPort new during: [Smalltalk classGeneration])) to equal: Smalltalk classGeneration
  ]
  testStubAnswersInsteadOfThePrimitive [
    | r |
    r := Primitive stub: #systemDictionaryClassGeneration with: [:rcv :args | {rcv. args}] during: [Smalltalk classGeneration].
    (self expect: r first) to beIdenticalTo: Smalltalk.
    (self expect: r last) to equal: #().
    (self expect: Primitive currentPort) to beNil
  ]
  testStubOfUnknownPrimitiveIsRefused [
    (self expect: [StubPort new stub: #noSuchPrimitive with: [:r :a | 0]]) to raise: PrimitiveError
  ]
  "le code du port qui répond ne lui revient pas"
  testPortCodeIsNotSentBackToItself [
    | p |
    p := EchoPort new.
    Primitive usePort: p during: [Smalltalk classGeneration. Smalltalk classGeneration].
    (self expect: p seen) to equal: 2
  ]
  "ports emboîtés : celui du dessus répond, et ce qu'il fait exécuter passe par celui d'en dessous"
  testNestedPorts [
    | outer inner |
    outer := RecordingPort new.
    inner := InnerProbePort new.
    Primitive usePort: outer during: [Primitive usePort: inner during: [Smalltalk classGeneration]].
    (self expect: inner inside) to beIdenticalTo: outer.
    (self expect: (self names: outer calls)) to equal: #(#systemDictionaryClassGeneration).
    (self expect: Primitive currentPort) to beNil
  ]
  testPortIsRemovedOnNonLocalExit [
    [Primitive usePort: RecordingPort new during: [Error signal: 'out']] on: Error do: [:e | nil].
    (self expect: Primitive currentPort) to beNil.
    (self expect: (Primitive usePort: RecordingPort new during: [^Primitive currentPort]) class) to equal: RecordingPort
  ]
  testOnlyTheLastPortIsPopped [
    | a b |
    a := RecordingPort new. b := RecordingPort new.
    Primitive usePort: a during: [
      (self expect: [PortCell primPop: b]) to raise: PrimitiveError.
      (self expect: Primitive currentPort) to beIdenticalTo: a]
  ]
  testInheritedByForkedProcesses [
    | p sem |
    p := RecordingPort new.
    sem := Semaphore new.
    Primitive usePort: p during: [[Smalltalk classGeneration. sem signal] fork].
    sem wait.
    (self expect: (self names: p calls)) to equal: #(#systemDictionaryClassGeneration)
  ]
  "imposé à un processus neuf : le processus ne peut pas le retirer"
  testImposedPortCannotBeRemoved [
    | p proc sem r |
    p := RecordingPort new.
    sem := Semaphore new.
    proc := [r := [PortCell primPop: p. #removed] on: PrimitiveError do: [:e | #refused].
      Smalltalk classGeneration. sem signal] newProcess.
    proc imposePrimitivePort: p.
    proc resume. sem wait.
    (self expect: r) to equal: #refused.
    (self expect: (self names: p calls)) to equal: #(#systemDictionaryClassGeneration)
  ]
  testImposeOnARunningProcessIsRefused [
    (self expect: [Processor activeProcess imposePrimitivePort: RecordingPort new]) to raise: PrimitiveError
  ]
  testFilterPort [
    | f r |
    f := FilterPort new allowGenres: #(#globals); onRefusal: [:prim :rcv :args | -1]; yourself.
    r := Primitive usePort: f during: [{Smalltalk classGeneration. Fs capSys: 1 a: nil b: nil cap: Capability system}].
    (self expect: r first) to equal: Smalltalk classGeneration.
    (self expect: r last) to equal: -1.
    f := FilterPort new allowNames: #(#fsSys); yourself.
    (self expect: [Primitive usePort: f during: [Smalltalk classGeneration]]) to raise: PrimitiveError
  ]
  testPortCellsComeFromTheRuntimeOnly [
    (self expect: [PortCell basicNew]) to raise: Error.
    (self expect: [PortCell subclass: #FakeCell]) to raise: Error.
    (self expect: [PortCell primPush: nil on: nil]) to raise: PrimitiveError.
    (self expect: [PortCell primPush: RecordingPort new on: 3]) to raise: PrimitiveError
  ]
  "dans un vat léger : un port qui fait suivre n'ajoute aucun droit (refus du runtime)"
  testNoRightsAddedInALightVat [
    | v done r inVat |
    v := Vat light: 'ports'.
    done := Semaphore new.
    inVat := [:aBlock | | p |
      r := nil.
      p := v newProcess: [r := [aBlock value] on: Error do: [:e | #refused]. done signal].
      p resume. done wait. r].
    (self expect: (inVat value: [Fs read: '/nowhere'])) to equal: #refused.
    (self expect: (inVat value: [Primitive usePort: PrimitivePort new during: [Fs read: '/nowhere']])) to equal: #refused
  ]
]
