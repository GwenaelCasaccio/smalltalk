"Primitives distantes (plan des primitives distantes, étape 4) : RemotePort fait exécuter les
 primitives d'autorité qui touchent le monde extérieur (sortie, fichiers, terminal) par un
 PrimitiveServer, sous sa politique ; le reste s'exécute ici."
TestCase subclass: RemotePrimitiveTest [
  | client server pair |
  "un client et un serveur sur un transport en mémoire, le serveur sous cette politique"
  connect: aPolicy [
    pair := RpcMemoryTransport pair.
    server := PrimitiveServer on: pair last policy: aPolicy.
    client := RemotePort on: pair first
  ]
  tearDown [
    client isNil ifFalse: [client close].
    server isNil ifFalse: [server close]
  ]
  names: calls [ ^(calls collect: [:c | c first]) asArray ]
  testFilesGoToTheServer [
    | policy text |
    policy := RecordingPort new.
    self connect: policy.
    Primitive usePort: client during: [
      Fs write: '/remote.txt' with: 'bonjour'.
      text := Fs read: '/remote.txt'].
    (self expect: text) to equal: 'bonjour'.
    (self expect: (self names: policy calls)) to equal: #(#fsSys #fsSys)
  ]
  "le résultat de longueur variable revient avec le statut et devient celui du processus"
  testFetchedResultComesBack [
    | r |
    Fs write: '/fetched.txt' with: 'abc'.
    self connect: PrimitivePort new.
    r := Primitive usePort: client during: [{Fs primSys: 11 a: '/fetched.txt' b: nil. Fs primFetch}].
    (self expect: r) to equal: #(3 'abc')
  ]
  "la politique du serveur décide : son refus revient au client"
  testServerPolicyRefuses [
    | policy r |
    policy := FilterPort new allowNames: #(#objectPutString); onRefusal: [:p :rcv :args | -1]; yourself.
    self connect: policy.
    Fs write: '/refused.txt' with: 'x'.
    r := Primitive usePort: client during: [Fs primSys: 3 a: '/refused.txt' b: nil].
    (self expect: r) to equal: -1.
    policy onRefusal: nil.
    (self expect: [Primitive usePort: client during: [Fs primSys: 3 a: '/refused.txt' b: nil]]) to raise: RpcError
  ]
  "ce qui n'est pas dans remoteOps, et tout ce qui agit sur cette VM, s'exécute ici"
  testOtherPrimitivesStayHere [
    | local policy |
    local := RecordingPort new.
    policy := RecordingPort new.
    self connect: policy.
    Primitive usePort: local during: [
      Primitive usePort: client during: [
        Fs primSys: 74 a: nil b: nil.
        Smalltalk classGeneration.
        Fs exists: '/']].
    (self expect: (self names: local calls)) to equal: #(#fsSys #systemDictionaryClassGeneration).
    (self expect: (self names: policy calls)) to equal: #(#fsSys).
    client remoteOps: #(74).
    local := Primitive record: [Primitive usePort: client during: [Fs primSys: 74 a: nil b: nil]].
    (self expect: local) to beEmpty
  ]
  "une capacité qui ne permet plus les appels système : refus ici, rien ne part"
  testRevokedCapabilityIsRefusedHere [
    | policy cap r |
    policy := RecordingPort new.
    self connect: policy.
    cap := Capability system attenuateTo: #(#system).
    cap revoke.
    r := Fs useCapability: cap during: [Primitive usePort: client during: [Fs primSys: 3 a: '/' b: nil]].
    (self expect: r) to equal: -1.
    (self expect: policy calls) to beEmpty
  ]
  "la sortie part sans attendre, dans l'ordre"
  testOutputInOrder [
    | got done |
    got := OrderedCollection new.
    done := Semaphore new.
    self connect: (StubPort new
      stub: #objectPutString with: [:r :a | got add: a first. got size = 3 ifTrue: [done signal]];
      stub: #objectPutChar with: [:r :a | got add: a first];
      yourself).
    (self expect: (Primitive usePort: client during: [nil primPutString: 'a'. 3 primPutChar: 66. 4 primPutString: 'c'])) to equal: 4.
    done wait.
    (self expect: got asArray) to equal: #('a' 66 'c')
  ]
  "le terminal : l'attente de l'entrée traduite (le sémaphore du serveur, puis 'signal')"
  testTerminal [
    | s |
    self connect: (StubPort new
      stub: #terminalSizeCode with: [:r :a | 100 * 65536 + 30];
      stub: #terminalFlush with: [:r :a | r];
      stub: #terminalWaitInput with: [:r :a | a first signal. r];
      yourself).
    s := Semaphore new.
    Primitive usePort: client during: [
      (self expect: Terminal columns) to equal: 100.
      (self expect: Terminal flush) to beIdenticalTo: Terminal.
      (self expect: (Terminal primWaitInput: s)) to beIdenticalTo: Terminal].
    s wait.
    (self expect: (client instVarAt: 3) isEmpty) to beTrue
  ]
  "le serveur ne sert que la sortie, les appels système sur Fs et le terminal"
  testServerServesOnlyTheOutsideWorld [
    | ch |
    self connect: PrimitivePort new.
    ch := client channel.
    (self expect: [ch call: 'prim' arguments: #('systemDictionaryClassGeneration' 'Smalltalk' #())]) to raise: RpcError.
    (self expect: [ch call: 'prim' arguments: #('noSuchPrimitive' 'Fs' #())]) to raise: RpcError.
    (self expect: [ch call: 'prim' arguments: #('fsSys' 'Smalltalk' #(3 '/' nil))]) to raise: RpcError.
    (self expect: [ch call: 'prim' arguments: #('fsSys' 'Fs' #(3 '/'))]) to raise: RpcError.
    (self expect: [ch call: 'prim' arguments: #('fsSys' 'Fs' #('3' '/' nil))]) to raise: RpcError.
    (self expect: [ch call: 'other' arguments: #()]) to raise: RpcError.
    (self expect: (ch call: 'prim' arguments: #('fsSys' 'Fs' #(3 '/' nil)))) to equal: #(1 1 '')
  ]
  "le serveur parti : l'appel lève RpcDied à la place de la primitive"
  testServerGone [
    self connect: PrimitivePort new.
    server close.
    (self expect: [Primitive usePort: client during: [Fs exists: '/']]) to raise: RpcDied
  ]
  "les processus créés sous le port héritent de lui"
  testInheritedByForkedProcesses [
    | policy done |
    policy := RecordingPort new.
    self connect: policy.
    done := Semaphore new.
    Primitive usePort: client during: [[Fs exists: '/'. done signal] fork].
    done wait.
    (self expect: (self names: policy calls)) to equal: #(#fsSys)
  ]
  "une VM enfant dont les fichiers sont servis par le parent"
  testChildVmUsesParentFiles [
    | w policy |
    policy := RecordingPort new.
    w := VmWorld new.
    [server := PrimitiveServer on: (RpcVmTransport toWorld: w) policy: policy.
     (self expect: (w evaluate: 'Smalltalk at: #RemoteFiles put: (RemotePort on: RpcVmTransport toParent). 1')) to equal: 1.
     (self expect: (w evaluate: 'Primitive usePort: (Smalltalk at: #RemoteFiles) during: [Fs write: ''/fromchild.txt'' with: ''enfant''. Fs read: ''/fromchild.txt'']')) to equal: 'enfant'.
     (self expect: (Fs read: '/fromchild.txt')) to equal: 'enfant'.
     (self expect: (self names: policy calls)) to equal: #(#fsSys #fsSys)]
      ensure: [w kill]
  ]
]

"Usages (étape 5) : conteneur confiné dont les fichiers sont servis par le parent sous un FileAccess,
 serveur de primitives pour un autre st sur une socket Unix."
TestCase subclass: ConfinedWorldTest [
  | w |
  tearDown [ w isNil ifFalse: [w kill] ]
  "/box lisible et inscriptible par le conteneur, rien d'autre"
  access [
    | acc |
    (Fs exists: '/box') ifFalse: [Fs mkdir: '/box'].
    Fs write: '/box/a.txt' with: 'dedans'.
    Fs write: '/secret.txt' with: 'dehors'.
    acc := FileAccess new.
    acc addRoot: '/box' writable: true.
    ^acc
  ]
  confined [
    w := VmWorld new.
    w confineFiles: (FileAccessPort on: self access).
    ^w
  ]
  testFilesUnderTheAccessOnly [
    self confined.
    (self expect: w isConfined) to beTrue.
    (self expect: (w evaluate: 'Fs read: ''/box/a.txt''')) to equal: 'dedans'.
    (self expect: (w evaluate: 'Fs write: ''/box/b.txt'' with: ''écrit''. 1')) to equal: 1.
    (self expect: (Fs read: '/box/b.txt')) to equal: 'écrit'.
    (self expect: (w evaluate: '[Fs read: ''/secret.txt''. #lu] on: FileError do: [:e | #refuse]')) to equal: #refuse.
    (self expect: (w evaluate: '[Fs write: ''/secret.txt'' with: ''x''. #ecrit] on: FileError do: [:e | #refuse]')) to equal: #refuse.
    (self expect: (Fs read: '/secret.txt')) to equal: 'dehors'
  ]
  "le port est imposé : le code du conteneur ne peut pas le retirer, ses processus en héritent"
  testConfinementCannotBeRemoved [
    self confined.
    (self expect: (w evaluate: 'Primitive currentPort class name')) to equal: #RemotePort.
    (self expect: (w evaluate: '[PortCell primPop: Primitive currentPort. #retire] on: Error do: [:e | #refuse]')) to equal: #refuse.
    (self expect: (w evaluate: '| s r | s := Semaphore new. [r := [Fs read: ''/secret.txt''. #lu] on: FileError do: [:e | #refuse]. s signal] fork. s wait. r')) to equal: #refuse
  ]
  "le reste des appels système est refusé, sauf ce qui est propre à la VM ; pas de conteneur"
  testOtherSystemCallsRefused [
    self confined.
    (self expect: (w evaluate: 'Fs primSys: 47 a: ''localhost:1'' b: nil')) to equal: -1.
    (self expect: (w evaluate: 'Fs primSys: 14 a: ''ls'' b: nil dir: ''/'' ')) to equal: -1.
    (self expect: (w evaluate: '(Fs primSys: 74 a: nil b: nil) > 0')) to beTrue.
    (self expect: (w evaluate: '[VmWorld new. #cree] on: WorldError do: [:e | #refuse]')) to equal: #refuse
  ]
  "remis à neuf : toujours confiné, sous la même politique"
  testResetKeepsConfinement [
    self confined.
    w evaluate: 'Smalltalk at: #Zz put: 3'.
    w reset.
    (self expect: w isConfined) to beTrue.
    (self expect: (w at: 'Zz')) to beNil.
    (self expect: (w evaluate: 'Fs read: ''/box/a.txt''')) to equal: 'dedans'.
    (self expect: (w evaluate: '[Fs read: ''/secret.txt''. #lu] on: FileError do: [:e | #refuse]')) to equal: #refuse
  ]
  testSealedAndConfined [
    self confined.
    w sealed: true.
    (self expect: (w evaluate: 'Fs read: ''/box/a.txt''')) to equal: 'dedans'.
    (self expect: [w load: 'Object subclass: Zz [ ]']) to raise: WorldError.
    (self expect: [w confineFiles: PrimitivePort new]) to raise: WorldError
  ]
  "un autre st : un serveur de primitives sur une socket Unix, un client par connexion"
  testServerOnUnixSocket [
    | srv client r |
    srv := ServerSocket listenOnUnix: '/prims.sock'.
    PrimitiveServer acceptOn: srv policy: (FileAccessPort on: self access).
    client := RemotePort on: (RpcStreamTransport on: (Socket connectToUnix: '/prims.sock')).
    r := Primitive usePort: client during: [
      {Fs read: '/box/a.txt'. [Fs read: '/secret.txt'] on: FileError do: [:e | #refuse]}].
    (self expect: r) to equal: #('dedans' #refuse).
    client close.
    srv close
  ]
]
