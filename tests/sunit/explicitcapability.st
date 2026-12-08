"Capacité explicite des primitives d'autorité (plan « sans globales, primitives explicites », étape 3) :
 une primitive d'autorité appelée avec une Capability en dernier argument ne dépend que d'elle (genre,
 révocation) ; les appels système de Fs passent la capacité du processus (Fs capability : la racine
 de l'hôte, ou celle de useCapability:during:) ; un double qui n'est pas une Capability du runtime
 reçoit l'appel (sys:a:b:dir:env:)."
Object subclass: SysDouble [
  | calls |
  calls [ ^calls ifNil: [calls := OrderedCollection new] ]
  sys: op a: a b: b dir: d env: e [ self calls add: {op. a}. ^42 ]
]

TestCase subclass: ExplicitCapabilityTest [
  testHostUsesTheRootCapability [
    (self expect: Fs capability) to beIdenticalTo: Capability system.
    (self expect: (Fs exists: '/')) to beTrue
  ]
  testAttenuatedCapabilityWithSystemWorks [
    | c |
    c := Capability system attenuateTo: #system.
    (self expect: (Fs useCapability: c during: [Fs exists: '/'])) to beTrue.
    (self expect: Fs capability) to beIdenticalTo: Capability system
  ]
  testCapabilityWithoutSystemIsRefused [
    | c r |
    c := Capability system attenuateTo: #output.
    r := Fs useCapability: c during: [Fs primSys: 1 a: nil b: nil].
    (self expect: r) to equal: -1.
    (self expect: ([Fs useCapability: c during: [Fs mkdir: '/zz-cap']. #made] on: FileError do: [:e | #refused])) to equal: #refused.
    (self expect: (Fs exists: '/zz-cap')) to beFalse
  ]
  testRevokedCapabilityIsRefused [
    | c |
    c := Capability system attenuateTo: #system.
    (self expect: (Fs useCapability: c during: [Fs primSys: 1 a: nil b: nil]) >= 0) to beTrue.
    c revoke.
    (self expect: (Fs useCapability: c during: [Fs primSys: 1 a: nil b: nil])) to equal: -1
  ]
  "un double reçoit les appels : rien n'atteint le système de fichiers"
  testDoubleReceivesTheCalls [
    | d r |
    d := SysDouble new.
    r := Fs useCapability: d during: [Fs primSys: 4 a: '/nowhere' b: nil].
    (self expect: r) to equal: 42.
    (self expect: d calls asArray) to equal: {{4. '/nowhere'}}
  ]
  "la capacité est héritée par les processus créés pendant useCapability:during:"
  testInheritedByForkedProcesses [
    | c sem r |
    c := Capability system attenuateTo: #output.
    sem := Semaphore new.
    Fs useCapability: c during: [[r := Fs primSys: 1 a: nil b: nil. sem signal] fork].
    sem wait.
    (self expect: r) to equal: -1
  ]
  "le runtime vérifie le genre : une capacité #output ne rend pas une primitive #system appelée
   directement (sans passer par Fs)"
  testRuntimeChecksTheGenre [
    (self expect: (Fs capSys: 1 a: nil b: nil cap: (Capability system attenuateTo: #output))) to equal: -1.
    (self expect: (Fs capSys: 1 a: nil b: nil cap: Capability system) >= 0) to beTrue
  ]
  "un processus qui entre dans un vat léger n'emporte pas la capacité de son créateur"
  testVatProcessDoesNotInheritTheCapability [
    | vat r |
    vat := Vat light.
    r := Fs useCapability: Capability system during: [
      (vat run: [Processor activeProcess environment includesKey: #capability]) wait].
    (self expect: r) to beFalse.
    vat stop
  ]
]
