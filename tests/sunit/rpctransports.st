"Transports du canal RPC (plan des primitives distantes, étape 3b) : trames sur les tubes d'un
 programme (cat renvoie ce qu'on lui écrit : le canal se parle à lui-même), sur une socket, et sur
 le lien d'une VM enfant (appels dans les deux sens, mort de l'enfant)."
Object subclass: RpcSideHandler [
  rpcRequest: aMethod arguments: args [
    aMethod = 'add' ifTrue: [^(args at: 1) + (args at: 2)].
    aMethod = 'where' ifTrue: [^VmWorld isChild].
    aMethod = 'never' ifTrue: [Semaphore new wait].
    ^self error: 'unknown method ' , aMethod
  ]
  rpcNotification: aMethod arguments: args [ ]
]

TestCase subclass: RpcTransportTest [
  testJobPipes [
    | job ch |
    job := Job open: #('cat').
    ch := RpcChannel on: (RpcStreamTransport on: (JobByteStream on: job)) handler: RpcSideHandler new.
    (self expect: (ch call: 'add' arguments: #(3 4))) to equal: 7.
    (self expect: (ch call: 'add' arguments: {SmallInteger maxVal. 1})) to equal: SmallInteger maxVal + 1.
    ch close.
    (self expect: [ch call: 'add' arguments: #(1 1)]) to raise: RpcDied
  ]
  "le programme finit : les appels en attente meurent"
  testJobEndKillsTheChannel [
    | job ch |
    job := Job open: #('cat').
    ch := RpcChannel on: (RpcStreamTransport on: (JobByteStream on: job)) handler: RpcSideHandler new.
    job closeInput.
    (self expect: [ch call: 'add' arguments: #(1 1)]) to raise: RpcDied
  ]
  testSockets [
    | srv server client done sch cch |
    srv := ServerSocket listenOn: 47400.
    done := Semaphore new.
    [server := srv accept. done signal] fork.
    client := Socket connectTo: 'localhost' port: 47400.
    client waitConnected.
    done wait.
    sch := RpcChannel on: (RpcStreamTransport on: server) handler: RpcSideHandler new.
    cch := RpcChannel on: (RpcStreamTransport on: client) handler: RpcSideHandler new.
    (self expect: (cch call: 'add' arguments: #(20 22))) to equal: 42.
    (self expect: (sch call: 'add' arguments: #(1 2))) to equal: 3.
    cch close.
    (self expect: [sch call: 'add' arguments: #(1 1)]) to raise: RpcDied.
    srv close
  ]
  "socket Unix (chemin relatif au répertoire du processus)"
  testUnixSocket [
    | srv server client done sch cch |
    srv := ServerSocket listenOnUnix: '/tmp/rpc.sock'.
    (self expect: (srv info: 'local')) to equal: 'unix:/tmp/rpc.sock'.
    done := Semaphore new.
    [server := srv accept. done signal] fork.
    client := Socket connectToUnix: '/tmp/rpc.sock'.
    client waitConnected.
    done wait.
    sch := RpcChannel on: (RpcStreamTransport on: server) handler: RpcSideHandler new.
    cch := RpcChannel on: (RpcStreamTransport on: client) handler: RpcSideHandler new.
    (self expect: (cch call: 'add' arguments: #(40 2))) to equal: 42.
    (self expect: (sch call: 'add' arguments: #(2 40))) to equal: 42.
    (self expect: [ServerSocket listenOnUnix: '/tmp/rpc.sock']) to raise: NetError.
    cch close. sch close. srv close
  ]
  "parent et enfant s'appellent l'un l'autre"
  testChildVm [
    | w ch |
    w := VmWorld new.
    [w evaluate: 'Smalltalk at: #RpcSide put: (RpcChannel on: RpcVmTransport toParent handler: RpcSideHandler new). 1'.
     ch := RpcChannel on: (RpcVmTransport toWorld: w) handler: RpcSideHandler new.
     (self expect: (ch call: 'add' arguments: #(5 6))) to equal: 11.
     (self expect: (ch call: 'where' arguments: #())) to beTrue.
     (self expect: (w evaluate: '(Smalltalk at: #RpcSide) call: ''where'' arguments: #()')) to beFalse.
     (self expect: (w evaluate: '(Smalltalk at: #RpcSide) call: ''add'' arguments: #(7 8)')) to equal: 15.
     "les autres demandes au conteneur passent toujours"
     (self expect: (w evaluate: '3 + 4')) to equal: 7]
      ensure: [w kill]
  ]
  testChildDeathKillsPendingCalls [
    | w ch r done |
    w := VmWorld new.
    w evaluate: 'Smalltalk at: #RpcSide put: (RpcChannel on: RpcVmTransport toParent handler: RpcSideHandler new). 1'.
    ch := RpcChannel on: (RpcVmTransport toWorld: w) handler: RpcSideHandler new.
    done := Semaphore new.
    [r := [ch call: 'never' arguments: #()] on: RpcDied do: [:e | #died]. done signal] fork.
    (self expect: (ch call: 'add' arguments: #(1 1))) to equal: 2.
    w kill.
    done wait.
    (self expect: r) to equal: #died
  ]
]
