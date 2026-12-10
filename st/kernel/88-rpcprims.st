"Primitives distantes (plan des primitives distantes, étape 4) : un port (82-ports.st) qui fait
 exécuter les primitives d'autorité d'un processus par un autre bout d'un canal RPC (88-rpc.st) —
 une autre VM, une VM enfant, un autre processus Unix — et le serveur qui les exécute de l'autre côté,
 sous une politique qui est elle-même un port.

   port := RemotePort on: aTransport.               (créer le port, donc son canal, hors du port)
   Primitive usePort: port during: [ … ]            ou aProcess imposePrimitivePort: port
   server := PrimitiveServer on: aTransport policy: aPort.

 Ne partent que les primitives qui touchent le monde extérieur (étape 0) :
 - la sortie (genre 1 : primPutChar:, primPrintInt:, primPutString:), par une notification, sans
   attendre (l'ordre est gardé) ;
 - les appels système (fsSys, fsSysDir, fsSysDirEnv) dont l'opération est dans remoteOps (par
   défaut les fichiers et l'environnement : RemotePort fileOps) ; la capacité passée en dernier
   argument reste ici : si elle ne permet plus les appels système, l'appel est refusé ici (-1),
   sinon il part sans elle et s'exécute avec les droits du serveur. Le résultat de longueur
   variable (Fs primFetch) revient avec le statut et devient celui du processus appelant ;
 - le terminal (genre 7 : terminalReadEvent, Flush, SizeCode, WakeInput, WaitInput). L'attente de
   l'entrée prend un sémaphore, qui ne se copie pas : le serveur attend sur le sien et envoie la
   notification 'signal' avec un jeton ; le port signale alors celui du processus.
 Les autres primitives d'autorité (les opérations système qui ne sont pas dans remoteOps, comme
 les événements du réseau, l'horloge ou le compte d'instructions, et tout ce qui agit sur cette VM :
 globales, classes, processus, tas) s'exécutent ici, avec les contrôles habituels.

 Les numéros rendus par le serveur (fichiers ouverts, programmes, sockets) sont les siens : une
 opération sur l'un d'eux doit retourner au même serveur. Attendre un programme ou une socket du
 serveur (événements, vecteur 19) n'est pas fait : les événements arrivent chez lui.

 Un appel qui ne revient pas (le serveur refuse, lève, ou meurt) lève RpcError (RpcDied) dans le
 processus appelant, à la place de la primitive.

 Le serveur ne sert que ces primitives-là, sur leurs receveurs (Fs, Terminal ; nil pour la sortie),
 et les exécute sous sa politique (Primitive usePort: policy during: […]) : FilterPort pour un
 sous-ensemble, RecordingPort pour un journal, StubPort pour un double, ou tout autre port ; un
 refus de la politique revient au client comme une erreur (ou comme sa réponse : -1 pour un appel
 système). Les appels système passent par Fs primSys:… du serveur : sa capacité (Fs capability), ou
 son accès dans un vat léger."
PrimitivePort subclass: RemotePort [
  | channel remoteOps waiters nextToken lock |
  RemotePort class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  "opérations système des fichiers et de l'environnement (numéros de src/fs.rs)"
  RemotePort class >> fileOps [ ^#(1 2 3 4 5 6 7 8 9 10 11 12 13 15 16 17 18 19 23 24 25 26 27 28 29 44 55 56 57 72 73) ]
  "lancer des programmes chez le serveur (RUN, EXEC, EXEC_ENV par fsSysDirEnv)"
  RemotePort class >> execOps [ ^#(14 22) ]
  setTransport: aTransport [
    waiters := Dictionary new.
    nextToken := 0.
    lock := Semaphore forMutualExclusion.
    remoteOps := RemotePort fileOps asSet.
    channel := RpcChannel on: aTransport handler: self
  ]
  channel [ ^channel ]
  remoteOps [ ^remoteOps ]
  remoteOps: aCollection [ remoteOps := aCollection asSet ]
  close [ channel close ]
  "--- ce qui part"
  isRemote: aPrimitive receiver: anObject arguments: anArray [
    | g |
    g := aPrimitive genre.
    g = 1 ifTrue: [^true].
    g = 6 ifTrue: [^anArray notEmpty and: [remoteOps includes: anArray first]].
    g = 7 ifTrue: [^anObject == Terminal and: [PrimitiveServer terminalNames includes: aPrimitive name]].
    ^false
  ]
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    | args c reply |
    (self isRemote: aPrimitive receiver: anObject arguments: anArray)
      ifFalse: [^self forward: aPrimitive receiver: anObject arguments: anArray].
    aPrimitive genre = 1 ifTrue: [
      channel notify: 'out' arguments: {aPrimitive name. anArray first}.
      ^anObject].
    aPrimitive name == #terminalWaitInput ifTrue: [^self waitInput: anArray first for: anObject].
    args := anArray.
    "un argument de plus que l'appel système : la capacité (capSys:…), qui reste ici"
    (aPrimitive genre = 6 and: [args size > (PrimitiveServer systemArity: aPrimitive name)]) ifTrue: [
      c := args last.
      (c allows: #system) ifFalse: [^-1].
      args := args copyFrom: 1 to: args size - 1].
    reply := channel call: 'prim' arguments: {aPrimitive name. anObject name. args}.
    aPrimitive genre = 6 ifTrue: [Process active sysResult: (reply at: 3)].
    ^(reply at: 1) = 0 ifTrue: [anObject] ifFalse: [reply at: 2]
  ]
  "le serveur attend l'entrée sur son sémaphore ; sa notification signale celui-ci"
  waitInput: aSemaphore for: anObject [
    | t |
    lock critical: [
      nextToken := nextToken + 1 \\ 1073741824.
      t := nextToken.
      waiters at: t put: aSemaphore].
    [channel call: 'prim' arguments: {#terminalWaitInput. anObject name. {t}}]
      on: Error do: [:e | lock critical: [waiters removeKey: t ifAbsent: [nil]]. ^e pass].
    ^anObject
  ]
  "--- ce que le serveur envoie"
  rpcRequest: aMethod arguments: args [ ^self error: 'a remote port serves nothing' ]
  rpcNotification: aMethod arguments: args [
    | s |
    (aMethod = 'signal' and: [args size = 1]) ifFalse: [^self].
    s := lock critical: [waiters removeKey: args first ifAbsent: [nil]].
    s isNil ifFalse: [s signal]
  ]
  printOn: aStream [ aStream nextPutAll: 'a RemotePort('; print: channel; nextPut: $) ]
]

"l'autre bout : exécute les primitives qu'un RemotePort lui envoie, sous sa politique"
Object subclass: PrimitiveServer [
  | channel policy |
  "politique : un port (FilterPort, RecordingPort, StubPort…) ; PrimitivePort new : les droits du
   serveur, sans restriction"
  PrimitiveServer class >> on: aTransport policy: aPort [ ^self basicNew setTransport: aTransport policy: aPort ]
  PrimitiveServer class >> terminalNames [
    ^#(#terminalReadEvent #terminalFlush #terminalSizeCode #terminalWakeInput #terminalWaitInput)
  ]
  PrimitiveServer class >> systemNames [ ^#(#fsSys #fsSysDir #fsSysDirEnv) ]
  "nombre d'arguments d'un appel système, sans la capacité"
  PrimitiveServer class >> systemArity: aName [ ^(self systemNames indexOf: aName) + 2 ]
  setTransport: aTransport policy: aPort [
    policy := aPort.
    channel := RpcChannel on: aTransport handler: self
  ]
  channel [ ^channel ]
  policy [ ^policy ]
  close [ channel close ]
  "--- requêtes : #(nom receveur arguments), octets non fiables"
  rpcRequest: aMethod arguments: args [
    | p rcv a |
    (aMethod = 'prim' and: [args size = 3]) ifFalse: [^self error: 'unknown request ' , aMethod printString].
    p := self primitiveNamed: (args at: 1).
    rcv := args at: 2.
    a := args at: 3.
    (a isKindOf: Array) ifFalse: [^self error: 'arguments must be an array'].
    p genre = 6 ifTrue: [
      (self is: rcv named: 'Fs') ifFalse: [^self error: p name , ' is served on Fs only'].
      ^self system: p arguments: a].
    p genre = 7 ifTrue: [
      (self is: rcv named: 'Terminal') ifFalse: [^self error: p name , ' is served on Terminal only'].
      p name == #terminalWaitInput ifTrue: [^self waitInput: a].
      ^self reply: (self apply: p to: Terminal arguments: a) receiver: Terminal fetched: nil].
    ^self error: p name , ' is not served'
  ]
  "nom de receveur reçu (chaîne ou symbole)"
  is: aName named: aString [ ^(aName isString or: [aName isSymbol]) and: [aName asString = aString] ]
  "la sortie : sans réponse"
  rpcNotification: aMethod arguments: args [
    | p |
    (aMethod = 'out' and: [args size = 2]) ifFalse: [^self].
    p := self primitiveNamed: (args at: 1).
    p genre = 1 ifTrue: [self apply: p to: nil arguments: {args at: 2}]
  ]
  "une primitive servie (nom reçu : chaîne ou symbole)"
  primitiveNamed: aName [
    | p |
    (aName isString or: [aName isSymbol]) ifFalse: [^self error: 'primitive name expected'].
    p := Primitive named: aName.
    ((p genre = 1) or: [(PrimitiveServer systemNames includes: p name) or: [PrimitiveServer terminalNames includes: p name]])
      ifFalse: [^self error: p name , ' is not served'].
    ^p
  ]
  "appliquée sous la politique"
  apply: aPrimitive to: anObject arguments: anArray [
    ^Primitive usePort: policy during: [aPrimitive value: anObject withArguments: anArray]
  ]
  "#(0 nil fetched) : le receveur ; #(1 valeur fetched)"
  reply: aValue receiver: anObject fetched: aString [
    aValue == anObject ifTrue: [^{0. nil. aString}].
    ^{1. aValue. aString}
  ]
  "un appel système par Fs primSys:… du serveur (sa capacité, ou son accès dans un vat), puis son
   résultat de longueur variable, lu dans le même processus"
  system: aPrimitive arguments: a [
    | status |
    a size = (PrimitiveServer systemArity: aPrimitive name) ifFalse: [^self error: aPrimitive name , ': wrong number of arguments'].
    (a first isInteger) ifFalse: [^self error: aPrimitive name , ': operation number expected'].
    status := Primitive usePort: policy during: [
      a size = 3
        ifTrue: [Fs primSys: (a at: 1) a: (a at: 2) b: (a at: 3)]
        ifFalse: [a size = 4
          ifTrue: [Fs primSys: (a at: 1) a: (a at: 2) b: (a at: 3) dir: (a at: 4)]
          ifFalse: [Fs primSys: (a at: 1) a: (a at: 2) b: (a at: 3) dir: (a at: 4) env: (a at: 5)]]].
    ^{1. status. Fs primFetch}
  ]
  "l'attente de l'entrée sur un sémaphore d'ici ; le client apprend l'événement par 'signal' et son jeton"
  waitInput: a [
    | s |
    (a size = 1 and: [a first isInteger]) ifFalse: [^self error: 'terminalWaitInput: token expected'].
    s := Semaphore new.
    self apply: (Primitive named: #terminalWaitInput) to: Terminal arguments: {s}.
    [s wait. channel isClosed ifFalse: [channel notify: 'signal' arguments: a]] fork.
    ^{0. nil. nil}
  ]
  printOn: aStream [ aStream nextPutAll: 'a PrimitiveServer('; print: channel; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary Error Fs Object Primitive PrimitivePort Process RpcChannel Semaphore Terminal"
