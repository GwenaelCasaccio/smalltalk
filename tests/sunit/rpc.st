"Appels à distance sur Wire (plan des primitives distantes, étape 3) : requêtes, réponses et
 notifications entre deux bouts d'un transport en mémoire ; erreurs de l'autre bout, appels
 emboîtés dans les deux sens, réponses dans le désordre, fermeture, délai, messages invalides
 (octets non fiables)."
Object subclass: RpcTestHandler [
  | channel notes gate |
  "le sémaphore est créé avant qu'aucun processus ne s'en serve : paresseux, le processus qui traite
   'slow' pouvait être préempté entre le test de nil et l'affectation (collecte dans Semaphore new) ; le
   test signalait alors un premier sémaphore et le traitement en installait un second, qu'il attendait
   sans fin (délai dépassé sous ST_GC_VERIFY=1 ST_GC_YOUNG=65536)"
  RpcTestHandler class >> new [ ^super new init ]
  init [ gate := Semaphore new. notes := OrderedCollection new ]
  channel: aChannel [ channel := aChannel ]
  notes [ ^notes ]
  gate [ ^gate ]
  rpcRequest: aMethod arguments: args [
    aMethod = 'add' ifTrue: [^(args at: 1) + (args at: 2)].
    aMethod = 'fail' ifTrue: [^self error: 'boom'].
    aMethod = 'echo' ifTrue: [^args].
    "rappelle l'autre bout pendant qu'il répond"
    aMethod = 'twiceThere' ifTrue: [^(channel call: 'add' arguments: {args first. args first}) + 0].
    "attend qu'on lui ouvre"
    aMethod = 'slow' ifTrue: [self gate wait. ^#slow].
    aMethod = 'fast' ifTrue: [^#fast].
    aMethod = 'never' ifTrue: [Semaphore new wait].
    aMethod = 'unsendable' ifTrue: [^Object new].
    ^self error: 'unknown method ' , aMethod
  ]
  rpcNotification: aMethod arguments: args [ self notes add: {aMethod. args}. self gate signal ]
]

TestCase subclass: RpcChannelTest [
  | a b ha hb |
  setUp [
    | t |
    t := RpcMemoryTransport pair.
    ha := RpcTestHandler new. hb := RpcTestHandler new.
    a := RpcChannel on: t first handler: ha.
    b := RpcChannel on: t last handler: hb.
    ha channel: a. hb channel: b
  ]
  tearDown [ a close. b close ]
  testCallAndAnswer [
    (self expect: (a call: 'add' arguments: #(3 4))) to equal: 7.
    (self expect: (b call: 'echo' arguments: {nil. true. 'x'. #(1 2). 3/4. 2.5. SmallInteger maxVal + 1}))
      to equal: {nil. true. 'x'. #(1 2). 3/4. 2.5. SmallInteger maxVal + 1}
  ]
  testRpcErrorIsRaised [
    (self expect: [a call: 'fail' arguments: #()]) to raise: RpcError.
    (self expect: ([a call: 'fail' arguments: #()] on: RpcError do: [:e | e messageText])) to equal: 'boom'.
    (self expect: (a call: 'add' arguments: #(1 1))) to equal: 2
  ]
  testUnsendableResultBecomesAnError [
    (self expect: ([a call: 'unsendable' arguments: #()] on: RpcError do: [:e | e messageText]))
      to startWith: 'rpc: result cannot be sent'
  ]
  testNotification [
    a notify: 'hello' arguments: #(1).
    hb gate wait.
    (self expect: hb notes asArray) to equal: {{'hello'. #(1)}}
  ]
  "b répond à a en rappelant a"
  testNestedCallsBothWays [
    (self expect: (a call: 'twiceThere' arguments: #(21))) to equal: 42
  ]
  "deux appels en même temps : le second répond avant le premier"
  testAnswersOutOfOrder [
    | r1 done |
    done := Semaphore new.
    [r1 := a call: 'slow' arguments: #(). done signal] fork.
    (self expect: (a call: 'fast' arguments: #())) to equal: #fast.
    hb gate signal.
    done wait.
    (self expect: r1) to equal: #slow
  ]
  "l'autre bout se ferme : les appels en attente lèvent RpcDied, les suivants aussi"
  testClosingKillsPendingCalls [
    | r done |
    done := Semaphore new.
    [r := [a call: 'never' arguments: #()] on: RpcDied do: [:e | #died]. done signal] fork.
    Processor yield.
    b close.
    done wait.
    (self expect: r) to equal: #died.
    (self expect: [a call: 'add' arguments: #(1 2)]) to raise: RpcDied.
    (self expect: a isClosed) to beTrue
  ]
  testTimeout [
    (self expect: [a call: 'never' arguments: #() timeoutMs: 20]) to raise: RpcTimeout.
    (self expect: (a call: 'add' arguments: #(2 2) timeoutMs: 1000)) to equal: 4
  ]
  "octets non fiables : un message illisible ou d'une forme inconnue ferme le canal"
  testInvalidMessagesCloseTheChannel [
    {'garbage'. Wire encode: #(9 1 2). Wire encode: #(0 'id' 'm' #()). Wire encode: #(1 1). Wire encode: 42.
     Wire encode: #(0 1 'm' 3). Wire encode: #(2 5 #())} do: [:bytes | | t x y |
      t := RpcMemoryTransport pair.
      x := RpcChannel on: t first handler: RpcTestHandler new.
      t last send: bytes.
      [x isClosed] whileFalse: [Processor yield].
      (self expect: [x call: 'add' arguments: #(1 2)]) to raise: RpcDied.
      t last close]
  ]
  "octets au hasard (graine fixe) : le canal se ferme, jamais d'autre erreur"
  testRandomBytes [
    | seed next |
    seed := 12345.
    next := [:n | seed := seed * 1103515245 + 12345 \\ 2147483648. seed \\ n].
    1 to: 60 do: [:k | | t x bytes |
      bytes := String new: (next value: 40).
      1 to: bytes size do: [:i | bytes at: i put: (Character value: (next value: 256))].
      t := RpcMemoryTransport pair.
      x := RpcChannel on: t first handler: RpcTestHandler new.
      t last send: bytes.
      t last close.
      [x isClosed] whileFalse: [Processor yield]]
  ]
  "une réponse à un appel inconnu est ignorée"
  testUnknownAnswerIsIgnored [
    a transport send: (Wire encode: #(1 999 nil 5)).
    (self expect: (a call: 'add' arguments: #(5 5))) to equal: 10
  ]
]
