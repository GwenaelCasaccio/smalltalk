"Are We Fast Yet benchmark, ported from its SOM version. MIT licence, and Mario Wolczko's
 notice for the original Smalltalk Richards: see bench/awfy/LICENSE.

 The task functions of SOM are blocks [:work :word | ...] stored in each task control block."

Object subclass: AwfyRBObject [
  append: packet head: queueHead [ | mouse link |
    packet link: nil.
    queueHead isNil ifTrue: [^packet].
    mouse := queueHead.
    [(link := mouse link) notNil] whileTrue: [mouse := link].
    mouse link: packet.
    ^queueHead ]
]

AwfyRBObject subclass: AwfyPacket [
  | link identity kind datum data |
  AwfyPacket class >> link: aLink identity: anIdentity kind: aKind [ ^self new link: aLink identity: anIdentity kind: aKind ]
  link: aLink identity: anIdentity kind: aKind [
    link := aLink. identity := anIdentity. kind := aKind. datum := 1. data := Array new: 4 withAll: 0 ]
  data [ ^data ]
  datum [ ^datum ]
  datum: someData [ datum := someData ]
  identity [ ^identity ]
  identity: anIdentity [ identity := anIdentity ]
  kind [ ^kind ]
  link [ ^link ]
  link: aWorkQueue [ link := aWorkQueue ]
]

AwfyRBObject subclass: AwfyTaskState [
  | packetPending taskWaiting taskHolding |
  isPacketPending [ ^packetPending ]
  isTaskHolding [ ^taskHolding ]
  isTaskWaiting [ ^taskWaiting ]
  taskHolding: aBoolean [ taskHolding := aBoolean ]
  taskWaiting: aBoolean [ taskWaiting := aBoolean ]
  packetPending: aBoolean [ packetPending := aBoolean ]
  packetPending [ packetPending := true. taskWaiting := false. taskHolding := false ]
  running [ packetPending := taskWaiting := taskHolding := false ]
  waiting [ packetPending := taskHolding := false. taskWaiting := true ]
  waitingWithPacket [ taskHolding := false. taskWaiting := packetPending := true ]
  isRunning [ ^packetPending not and: [taskWaiting not and: [taskHolding not]] ]
  isTaskHoldingOrWaiting [ ^taskHolding or: [packetPending not and: [taskWaiting]] ]
  isWaiting [ ^packetPending not and: [taskWaiting and: [taskHolding not]] ]
  isWaitingWithPacket [ ^packetPending and: [taskWaiting and: [taskHolding not]] ]
  AwfyTaskState class >> packetPending [ ^self new packetPending ]
  AwfyTaskState class >> running [ ^self new running ]
  AwfyTaskState class >> waiting [ ^self new waiting ]
  AwfyTaskState class >> waitingWithPacket [ ^self new waitingWithPacket ]
]

AwfyTaskState subclass: AwfyTaskControlBlock [
  | link identity priority input function handle |
  AwfyTaskControlBlock class >> link: aLink create: anIdentity priority: aPriority initialWorkQueue: anInitialWorkQueue
      initialState: anInitialState function: aBlock privateData: aPrivateData [
    ^self new link: aLink identity: anIdentity priority: aPriority initialWorkQueue: anInitialWorkQueue
      initialState: anInitialState function: aBlock privateData: aPrivateData ]
  link: aLink identity: anIdentity priority: aPriority initialWorkQueue: anInitialWorkQueue
      initialState: anInitialState function: aBlock privateData: aPrivateData [
    link := aLink.
    identity := anIdentity.
    priority := aPriority.
    input := anInitialWorkQueue.
    packetPending := anInitialState isPacketPending.
    taskWaiting := anInitialState isTaskWaiting.
    taskHolding := anInitialState isTaskHolding.
    function := aBlock.
    handle := aPrivateData ]
  identity [ ^identity ]
  link [ ^link ]
  priority [ ^priority ]
  addInput: packet checkPriority: oldTask [
    input isNil
      ifTrue: [
        input := packet.
        packetPending := true.
        priority > oldTask priority ifTrue: [^self]]
      ifFalse: [input := self append: packet head: input].
    ^oldTask ]
  runTask [ | message |
    self isWaitingWithPacket
      ifTrue: [
        message := input.
        input := message link.
        input isNil ifTrue: [self running] ifFalse: [self packetPending]]
      ifFalse: [message := nil].
    ^function value: message value: handle ]
]

AwfyRBObject subclass: AwfyDeviceTaskDataRecord [
  | pending |
  pending [ ^pending ]
  pending: packet [ pending := packet ]
]

AwfyRBObject subclass: AwfyHandlerTaskDataRecord [
  | workIn deviceIn |
  deviceIn [ ^deviceIn ]
  deviceIn: aPacket [ deviceIn := aPacket ]
  deviceInAdd: packet [ deviceIn := self append: packet head: deviceIn ]
  workIn [ ^workIn ]
  workIn: aWorkQueue [ workIn := aWorkQueue ]
  workInAdd: packet [ workIn := self append: packet head: workIn ]
]

AwfyRBObject subclass: AwfyIdleTaskDataRecord [
  | control count |
  AwfyIdleTaskDataRecord class >> new [ ^super new init ]
  init [ control := 1. count := 10000 ]
  control [ ^control ]
  control: aNumber [ control := aNumber ]
  count [ ^count ]
  count: aCount [ count := aCount ]
]

AwfyRBObject subclass: AwfyWorkerTaskDataRecord [
  | destination count |
  AwfyWorkerTaskDataRecord class >> new [ ^super new init ]
  init [ destination := 3. count := 0 ]
  count [ ^count ]
  count: aCount [ count := aCount ]
  destination [ ^destination ]
  destination: aHandler [ destination := aHandler ]
]

"Identities: idler 1, worker 2, handler A 3, handler B 4, device A 5, device B 6.
 Packet kinds: device 1, work 2."
AwfyRBObject subclass: AwfyScheduler [
  | taskList currentTask currentTaskIdentity taskTable queuePacketCount holdCount |
  AwfyScheduler class >> new [ ^super new init ]
  init [ taskList := nil. currentTask := nil. currentTaskIdentity := 0. taskTable := Array new: 6. queuePacketCount := 0. holdCount := 0 ]
  createDevice: identity priority: priority work: workPacket state: state [ | data |
    data := AwfyDeviceTaskDataRecord new.
    self createTask: identity priority: priority work: workPacket state: state
      function: [:work :word | | dataRecord functionWork |
        dataRecord := word.
        functionWork := work.
        functionWork isNil
          ifTrue: [
            (functionWork := dataRecord pending) isNil
              ifTrue: [self markWaiting]
              ifFalse: [dataRecord pending: nil. self queuePacket: functionWork]]
          ifFalse: [dataRecord pending: functionWork. self holdSelf]]
      data: data ]
  createHandler: identity priority: priority work: workPacket state: state [ | data |
    data := AwfyHandlerTaskDataRecord new.
    self createTask: identity priority: priority work: workPacket state: state
      function: [:work :word | | dataRecord workPacket2 count devicePacket |
        dataRecord := word.
        work notNil ifTrue: [
          2 = work kind ifTrue: [dataRecord workInAdd: work] ifFalse: [dataRecord deviceInAdd: work]].
        (workPacket2 := dataRecord workIn) isNil
          ifTrue: [self markWaiting]
          ifFalse: [
            count := workPacket2 datum.
            count > 4
              ifTrue: [dataRecord workIn: workPacket2 link. self queuePacket: workPacket2]
              ifFalse: [
                (devicePacket := dataRecord deviceIn) isNil
                  ifTrue: [self markWaiting]
                  ifFalse: [
                    dataRecord deviceIn: devicePacket link.
                    devicePacket datum: (workPacket2 data at: count).
                    workPacket2 datum: count + 1.
                    self queuePacket: devicePacket]]]]
      data: data ]
  createIdler: identity priority: priority work: workPacket state: state [ | data |
    data := AwfyIdleTaskDataRecord new.
    self createTask: identity priority: priority work: workPacket state: state
      function: [:work :word | | dataRecord |
        dataRecord := word.
        dataRecord count: dataRecord count - 1.
        0 = dataRecord count
          ifTrue: [self holdSelf]
          ifFalse: [
            0 = (dataRecord control bitAnd: 1)
              ifTrue: [dataRecord control: dataRecord control // 2. self release: 5]
              ifFalse: [dataRecord control: ((dataRecord control // 2) bitXor: 53256). self release: 6]]]
      data: data ]
  createPacket: link identity: identity kind: kind [ ^AwfyPacket link: link identity: identity kind: kind ]
  createTask: identity priority: priority work: work state: state function: aBlock data: data [ | t |
    t := AwfyTaskControlBlock link: taskList create: identity priority: priority initialWorkQueue: work
      initialState: state function: aBlock privateData: data.
    taskList := t.
    taskTable at: identity put: t ]
  createWorker: identity priority: priority work: workPacket state: state [ | data |
    data := AwfyWorkerTaskDataRecord new.
    self createTask: identity priority: priority work: workPacket state: state
      function: [:work :word | | dataRecord |
        dataRecord := word.
        work isNil
          ifTrue: [self markWaiting]
          ifFalse: [
            dataRecord destination: (3 = dataRecord destination ifTrue: [4] ifFalse: [3]).
            work identity: dataRecord destination.
            work datum: 1.
            1 to: 4 do: [:i |
              dataRecord count: dataRecord count + 1.
              dataRecord count > 26 ifTrue: [dataRecord count: 1].
              work data at: i put: 65 + dataRecord count - 1].
            self queuePacket: work]]
      data: data ]
  start [ | workQ |
    self createIdler: 1 priority: 0 work: nil state: AwfyTaskState running.
    workQ := self createPacket: nil identity: 2 kind: 2.
    workQ := self createPacket: workQ identity: 2 kind: 2.
    self createWorker: 2 priority: 1000 work: workQ state: AwfyTaskState waitingWithPacket.
    workQ := self createPacket: nil identity: 5 kind: 1.
    workQ := self createPacket: workQ identity: 5 kind: 1.
    workQ := self createPacket: workQ identity: 5 kind: 1.
    self createHandler: 3 priority: 2000 work: workQ state: AwfyTaskState waitingWithPacket.
    workQ := self createPacket: nil identity: 6 kind: 1.
    workQ := self createPacket: workQ identity: 6 kind: 1.
    workQ := self createPacket: workQ identity: 6 kind: 1.
    self createHandler: 4 priority: 3000 work: workQ state: AwfyTaskState waitingWithPacket.
    self createDevice: 5 priority: 4000 work: nil state: AwfyTaskState waiting.
    self createDevice: 6 priority: 5000 work: nil state: AwfyTaskState waiting.
    self schedule.
    ^queuePacketCount = 23246 and: [holdCount = 9297] ]
  findTask: identity [ | t |
    t := taskTable at: identity.
    t isNil ifTrue: [self error: 'findTask failed'].
    ^t ]
  holdSelf [
    holdCount := holdCount + 1.
    currentTask taskHolding: true.
    ^currentTask link ]
  queuePacket: packet [ | t |
    t := self findTask: packet identity.
    t isNil ifTrue: [^nil].
    queuePacketCount := queuePacketCount + 1.
    packet link: nil.
    packet identity: currentTaskIdentity.
    ^t addInput: packet checkPriority: currentTask ]
  release: identity [ | t |
    t := self findTask: identity.
    t isNil ifTrue: [^nil].
    t taskHolding: false.
    t priority > currentTask priority ifTrue: [^t] ifFalse: [^currentTask] ]
  schedule [
    currentTask := taskList.
    [currentTask isNil] whileFalse: [
      currentTask isTaskHoldingOrWaiting
        ifTrue: [currentTask := currentTask link]
        ifFalse: [
          currentTaskIdentity := currentTask identity.
          currentTask := currentTask runTask]] ]
  markWaiting [ currentTask taskWaiting: true. ^currentTask ]
]

AwfyBenchmark subclass: AwfyRichards [
  benchmark [ ^AwfyScheduler new start ]
  verifyResult: result [ ^result ]
]
