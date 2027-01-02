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

"a channel waiter closed by another process right after the channel tested it (#690): its isNil
 plays the transport's reader preempting VmChannel>>rpcArrived between the test and the send"
Object subclass: RpcClosedWhileTested [
  | channel woken |
  channel: aVmChannel [ channel := aVmChannel ]
  isNil [ channel rpcWaiter: nil. ^false ]
  wake [ woken := true ]
  woken [ ^woken == true ]
]

"a handler whose work dies of the given error"
Object subclass: RpcRaisingHandler [
  | toRaise |
  error: anError [ toRaise := anError ]
  rpcRequest: aMethod arguments: args [ ^RpcDied text: toRaise summary report: (toRaise messageText copyFrom: toRaise summary size + 1 to: toRaise messageText size) ]
]

TestCase subclass: RpcTransportTest [
  "the channel wakes the waiter it tested, not nil (doesNotUnderstand: wake from VmWorld>>kill)"
  testRpcArrivedWhileTheWaiterCloses [
    | ch w |
    ch := VmChannel new setId: -1.
    w := RpcClosedWhileTested new channel: ch; yourself.
    ch rpcWaiter: w.
    ch rpcArrived.
    (self expect: w woken) to beTrue.
    "closed: nothing left to wake"
    ch rpcArrived
  ]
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
  "RpcDied says how the channel ended: the reason, then the program's status and stderr"
  deathOf: argv during: aBlock [
    | job ch |
    job := Job open: argv.
    ch := RpcChannel on: (RpcStreamTransport on: (JobByteStream on: job)) handler: RpcSideHandler new.
    aBlock value: job value: ch.
    ^[ch call: 'never' arguments: #(). nil] on: RpcDied do: [:e | e]
  ]
  waitClosed: aChannel [ [aChannel isClosed] whileFalse: [(Delay forMilliseconds: 5) wait] ]
  testDeathShowsTheStderrAndStatusOfTheProgram [
    | e |
    e := self deathOf: #('warn' 'cannot open display') during: [:job :ch | self waitClosed: ch].
    (self expect: e messageText) to equal: 'rpc: channel closed - end of stream; program exit 3, stderr: cannot open display'.
    (self expect: e summary) to equal: 'rpc: channel closed'
  ]
  "the write meets the closed input first"
  testDeathByAFailedWrite [
    | e |
    e := self deathOf: #('warn' 'no display') during: [:job :ch | job wait].
    (self expect: e messageText) to startWith: 'rpc: the other end is gone (warn no display: input is closed) - '.
    "(the reader may have noted the end of the stream before)"
    (self expect: ((e messageText includesSubstring: ' - write failed; ') or: [e messageText includesSubstring: ' - end of stream; '])) to beTrue.
    (self expect: e messageText) to endWith: '; program exit 3, stderr: no display'
  ]
  testDeathOfAKilledProgram [
    | e |
    e := self deathOf: #('sleep' '100') during: [:job :ch | [(Delay forMilliseconds: 20) wait. job kill] fork].
    (self expect: e messageText) to startWith: 'rpc: the other end is gone (never) - end of stream; program exit '.
    (self expect: e messageText) to endWith: ', nothing on stderr'
  ]
  testDeathByAnInvalidFrame [
    | e |
    "(hell: a length over the limit of a frame)"
    e := self deathOf: #('follow' 'hello') during: [:job :ch | ].
    (self expect: (e messageText includesSubstring: ' - invalid frame: wire: frame too large; program ')) to beTrue.
    (self expect: e messageText) to endWith: ', nothing on stderr'
  ]
  testDeathReportIsBoundedAndPrintable [
    | e long |
    long := (String new: 5000 withAll: $a) , (String with: (Character value: 27)) , 'end'.
    e := self deathOf: {'warn'. long} during: [:job :ch | job wait].
    (self expect: e messageText size) to beLessThan: 1500.
    (self expect: e messageText) to endWith: 'a?end'.
    (self expect: (RpcChannel printable: '' last: 10)) to equal: ''.
    (self expect: (RpcChannel printable: 'ab
c
' last: 10)) to equal: 'ab | c'
  ]
  "closed on this side: no report; the peer of a handler whose own channel died gets the summary only"
  testDeathReportStaysHere [
    | e pair server client inner |
    e := self deathOf: #('cat') during: [:job :ch | ch close].
    (self expect: e messageText) to equal: 'rpc: channel closed'.
    inner := self deathOf: #('warn' 'secret') during: [:job :ch | job wait].
    (self expect: inner messageText) to endWith: 'secret'.
    pair := RpcMemoryTransport pair.
    server := RpcChannel on: (pair at: 1) handler: (RpcRaisingHandler new error: inner; yourself).
    client := RpcChannel on: (pair at: 2) handler: nil.
    e := [client call: 'x' arguments: #(). nil] on: RpcError do: [:x | x].
    (self expect: e messageText) to equal: inner summary.
    server close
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
  "une attente de socket ne refait pas de tours pour rien : un signal resté d'une attente précédente
   faisait un tour de plus et réinscrivait la socket, d'où deux signaux au prochain événement, etc.
   (Socket>>waitUntil:) ; compté par les primitives d'autorité du client (port d'enregistrement)"
  testSocketWaitsDoNotSpin [
    | srv server client done nl calls |
    nl := String with: (Character value: 10).
    srv := ServerSocket listenOn: 47401.
    done := Semaphore new.
    [server := srv accept. done signal] fork.
    client := Socket connectTo: 'localhost' port: 47401.
    client waitConnected.
    done wait.
    [| l | [(l := server nextLine) notNil] whileTrue: [server send: l , nl]] fork.
    "un signal en trop (sous l'horloge virtuelle, les événements arrivent à des points exacts : il
     n'y en aurait pas) : avant la correction, il se perpétuait d'aller-retour en aller-retour"
    client wake. server wake.
    calls := Primitive record: [
      50 timesRepeat: [client send: 'ligne' , nl. (self expect: client nextLine) to equal: 'ligne']].
    (self expect: calls size) to beAtMost: 50 * 6.
    client close. server close. srv close
  ]
  "un signal resté (réveil d'avant, sans attente) est oublié avant l'inscription : sinon l'attente
   faisait un tour pour rien et inscrivait la socket deux fois, et le prochain événement laissait à
   son tour un signal en trop — de quoi se perpétuer (Socket>>waitUntil:)"
  testStaleSignalIsForgotten [
    | srv server client done finished p |
    srv := ServerSocket listenOn: 47402.
    done := Semaphore new.
    [server := srv accept. done signal] fork.
    client := Socket connectTo: 'localhost' port: 47402.
    client waitConnected.
    done wait.
    client wake.
    finished := Semaphore new.
    p := [client waitUntil: [client pull. client buffered > 0]. finished signal] fork.
    [p isWaiting] whileFalse: [Processor yield].
    server send: 'x'.
    finished wait.
    "le sémaphore de la socket (2e champ) n'a plus de signal"
    (self expect: ((client instVarAt: 2) instVarAt: 1)) to equal: 0.
    client close. server close. srv close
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
