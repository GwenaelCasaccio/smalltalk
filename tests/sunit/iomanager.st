"I/O manager (epic #573, step 3): queue, bounded concurrency, observers that never block jobs,
 asynchronous questions and policies, authority of the submitter (MemFs, virtual clock)"

"A job of n steps, each a checkpoint and a 1 ms wait; it can wait at its first step on a gate
 (a semaphore signalled by the test) and ask questions at given steps"
IoJob subclass: IoStepJob [
  | steps gate asks answers |
  IoStepJob class >> steps: n [ ^self new setSteps: n ]
  setSteps: n [ steps := n. asks := Dictionary new. answers := OrderedCollection new ]
  gate: aSemaphore [ gate := aSemaphore ]
  "at step k, ask a question of kind aKind"
  ask: aKind atStep: k [ asks at: k put: aKind ]
  answers [ ^answers ]
  run [
    1 to: steps do: [:i |
      self checkpoint.
      (i = 1 and: [gate notNil]) ifTrue: [gate wait].
      (asks includesKey: i) ifTrue: [
        answers add: (self ask: (IoQuestion job: self kind: (asks at: i) subject: i choices: #(#skip #replace #rename #retry #cancel)))].
      (Delay forMilliseconds: 1) wait].
    result := steps
  ]
]

"Collects posted blocks and never runs them: an application that does not respond"
Object subclass: IoStuckPoster [
  | posted |
  posted [ ^posted ifNil: [posted := OrderedCollection new] ]
  post: aBlock [ self posted add: aBlock ]
]

TestCase subclass: IoManagerTest [
  | manager |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    manager := IoManager new
  ]
  tearDown [ manager cancelAll ]
  waitAll: jobs [ jobs do: [:j | manager waitFor: j] ]
  testConcurrencyIsBounded [
    | jobs starts most |
    starts := OrderedCollection new. most := 0.
    manager observe: (IoBlockObserver on: [:ev :j |
      ev == #started ifTrue: [starts add: j id. most := most max: manager running size]]).
    jobs := (1 to: 10) collect: [:i | manager submit: (IoStepJob steps: 3)].
    self waitAll: jobs.
    (self expect: most) to equal: 2.
    (self expect: starts asArray) to equal: (1 to: 10) asArray.
    (self expect: (jobs allSatisfy: [:j | j state == #done])) to beTrue.
    (self expect: manager isIdle) to beTrue.
    (self expect: manager history size) to equal: 10
  ]
  testConcurrencyOfOne [
    | jobs most |
    most := 0.
    manager concurrency: 1.
    manager observe: (IoBlockObserver on: [:ev :j | ev == #started ifTrue: [most := most max: manager running size]]).
    jobs := (1 to: 4) collect: [:i | manager submit: (IoStepJob steps: 2)].
    self waitAll: jobs.
    (self expect: most) to equal: 1
  ]
  testMoveToFront [
    | gate a b c d starts |
    manager concurrency: 1.
    gate := Semaphore new. starts := OrderedCollection new.
    manager observe: (IoBlockObserver on: [:ev :j | ev == #started ifTrue: [starts add: j]]).
    a := manager submit: ((IoStepJob steps: 1) gate: gate; yourself).
    b := manager submit: (IoStepJob steps: 1).
    c := manager submit: (IoStepJob steps: 1).
    d := manager submit: (IoStepJob steps: 1).
    manager moveToFront: d.
    (self expect: manager queued) to equal: {d. b. c}.
    gate signal.
    self waitAll: {a. b. c. d}.
    (self expect: starts asArray) to equal: {a. d. b. c}
  ]
  testCancelQueuedJob [
    | gate a b |
    manager concurrency: 1.
    gate := Semaphore new.
    a := manager submit: ((IoStepJob steps: 2) gate: gate; yourself).
    b := manager submit: (IoStepJob steps: 2).
    manager cancel: b.
    manager waitFor: b.
    (self expect: b state) to equal: #cancelled.
    (self expect: b progress startTime) to beNil.
    (self expect: a state) to equal: #running.
    gate signal.
    manager waitFor: a.
    (self expect: a state) to equal: #done
  ]
  testPauseAllKeepsQueuedJobsWaiting [
    | gate a b paused |
    manager concurrency: 1.
    gate := Semaphore new. paused := Semaphore new.
    a := manager submit: ((IoStepJob steps: 3) gate: gate; yourself).
    b := manager submit: (IoStepJob steps: 1).
    a observe: (IoBlockObserver on: [:ev :j | ev == #paused ifTrue: [paused signal]]).
    manager pauseAll.
    gate signal.
    paused wait.
    (self expect: a state) to equal: #paused.
    (Delay forMilliseconds: 20) wait.
    (self expect: b state) to equal: #queued.
    (self expect: manager queued) to equal: {b}.
    manager resumeAll.
    self waitAll: {a. b}.
    (self expect: {a state. b state}) to equal: #(#done #done)
  ]
  testCancelPausedJob [
    | a paused |
    paused := Semaphore new.
    a := IoStepJob steps: 5.
    a checkpointHook: [:j :k | k = 2 ifTrue: [j pause]].
    a observe: (IoBlockObserver on: [:ev :j | ev == #paused ifTrue: [paused signal]]).
    manager submit: a.
    paused wait.
    manager cancel: a.
    manager waitFor: a.
    (self expect: a state) to equal: #cancelled
  ]
  "an application that never runs gets a bounded number of posts and does not slow the job"
  testStuckObserverDoesNotSlowTheJob [
    | free stuck t0 alone observed job |
    job := IoStepJob steps: 300.
    t0 := Delay clock.
    manager run: job.
    alone := Delay clock - t0.
    stuck := IoStuckPoster new.
    manager observe: (IoBlockObserver on: [:ev :j | nil]) in: stuck.
    job := IoStepJob steps: 300.
    t0 := Delay clock.
    manager run: job.
    observed := Delay clock - t0.
    (self expect: job state) to equal: #done.
    (self expect: observed) to beAtMost: alone * 11 // 10.
    "started, one coalesced progress, finished, ended (in the history)"
    (self expect: stuck posted size) to beAtMost: 4
  ]
  "progress reaches an observer at most once per 100 ms of virtual time"
  testProgressIsCoalesced [
    | n job t0 elapsed |
    n := 0.
    manager observe: (IoBlockObserver on: [:ev :j | ev == #progress ifTrue: [n := n + 1]]).
    job := IoStepJob steps: 500.
    t0 := Delay clock.
    manager run: job.
    elapsed := Delay clock - t0.
    (self expect: job checkpointCount) to equal: 500.
    (self expect: n) to beAtLeast: 1.
    (self expect: n) to beAtMost: elapsed // 100000 + 1
  ]
  testObserverErrorsDoNotReachTheJob [
    | job |
    manager observe: (IoBlockObserver on: [:ev :j | 1 / 0]).
    job := manager run: (IoStepJob steps: 3).
    (self expect: job state) to equal: #done
  ]
  testQuestionAnsweredLater [
    | job asked |
    asked := Semaphore new.
    job := (IoStepJob steps: 3) ask: #conflict atStep: 2; yourself.
    manager observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [asked signal]]).
    manager submit: job.
    asked wait.
    (self expect: job question kind) to equal: #conflict.
    (self expect: job question subject) to equal: 2.
    (Delay forMilliseconds: 50) wait.
    (self expect: job state) to equal: #running.
    (self expect: job checkpointCount) to equal: 2.
    job question answer: #rename.
    manager waitFor: job.
    (self expect: job answers asArray) to equal: #(#rename).
    (self expect: job state) to equal: #done
  ]
  testQuestionAnsweredByPolicy [
    | job |
    job := (IoStepJob steps: 3) ask: #conflict atStep: 1; ask: #error atStep: 2; yourself.
    job onConflict: #skip; onError: #retry.
    manager run: job.
    (self expect: job answers asArray) to equal: #(#skip #retry)
  ]
  testAskWithoutAnyoneFails [
    <timeout: 2000>
    | job |
    job := (IoStepJob steps: 3) ask: #conflict atStep: 2; yourself.
    manager observe: (IoBlockObserver on: [:ev :j | nil]).
    manager run: job.
    (self expect: job state) to equal: #failed.
    (self expect: job errors first class) to equal: IoError
  ]
  testApplyToAll [
    | job n |
    n := 0.
    job := (IoStepJob steps: 4) ask: #conflict atStep: 1; ask: #conflict atStep: 2; ask: #error atStep: 3; yourself.
    job onError: #skip.
    manager observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [n := n + 1. j question answer: #replace applyToAll: true]]).
    manager run: job.
    (self expect: job answers asArray) to equal: #(#replace #replace #skip).
    (self expect: n) to equal: 1
  ]
  testAnswerMustBeAChoice [
    | q |
    q := IoQuestion job: nil kind: #error subject: 'x' choices: #(#retry #skip).
    (self expect: [q answer: #replace]) to raise: IoError.
    q answer: #skip.
    q answer: #retry.
    (self expect: q answer) to equal: #skip
  ]
  testCancelWhileAsking [
    | job asked |
    asked := Semaphore new.
    job := (IoStepJob steps: 3) ask: #error atStep: 1; yourself.
    manager observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [asked signal]]).
    manager submit: job.
    asked wait.
    manager cancel: job.
    manager waitFor: job.
    (self expect: job state) to equal: #cancelled.
    (self expect: job answers) to beEmpty
  ]
  testSubmitTwiceIsAnError [
    | job |
    job := manager run: (IoStepJob steps: 1).
    (self expect: [manager submit: job]) to raise: IoError
  ]
  testHistoryIsBounded [
    manager historyLimit: 3.
    self waitAll: ((1 to: 5) collect: [:i | manager submit: (IoStepJob steps: 1)]).
    (self expect: (manager history collect: [:j | j id])) to equal: #(5 4 3)
  ]
  testOneManagerPerDomain [
    | v done other |
    (self expect: IoManager default == IoManager default) to beTrue.
    v := Vat light: 'io'.
    done := Semaphore new.
    (v newProcess: [other := IoManager default. done signal]) resume.
    done wait.
    v stop.
    (self expect: other == IoManager default) to beFalse.
    (self expect: other class) to equal: IoManager
  ]
]

"A job runs with the authority of whoever submitted it (FileAccess of a light vat's process)"
TestCase subclass: IoAuthorityTest [
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    #('/home' '/home/u' '/etc') do: [:d | (Fs exists: d) ifFalse: [Fs mkdir: d]].
    Fs write: '/home/u/f' with: 'data'
  ]
  "aBlock in a process of a light vat whose FileAccess has /home/u writable; its value"
  inVat: aBlock [
    | v acc done r |
    acc := FileAccess new.
    acc addRoot: '/home/u' writable: true.
    v := Vat light: 'io'.
    done := Semaphore new.
    ^[| p |
      p := v newProcess: [r := [aBlock value] on: Error do: [:e | e messageText]. done signal].
      p environment at: #fileAccess put: acc.
      p resume.
      done wait.
      r] ensure: [v stop]
  ]
  testJobOfAVatCannotWriteOutsideItsRoots [
    | job refusals |
    refusals := FileAccess refusalsDuring: [
      job := self inVat: [| m j | m := IoManager default. j := m submit: (IoCopyFile from: '/home/u/f' to: '/etc/f'). m waitFor: j]].
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 1.
    (self expect: (Fs exists: '/etc/f')) to beFalse.
    (self expect: (refusals anySatisfy: [:r | (r at: 2) startsWith: '/etc/'])) to beTrue
  ]
  testJobOfAVatWritesInsideItsRoots [
    | job |
    job := self inVat: [| m j | m := IoManager default. j := m submit: (IoCopyFile from: '/home/u/f' to: '/home/u/g'). m waitFor: j].
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/home/u/g')) to equal: 'data'
  ]
  testHostJobIsNotRestricted [
    | job |
    job := IoManager new run: (IoCopyFile from: '/home/u/f' to: '/etc/f2').
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/etc/f2')) to equal: 'data'
  ]
]
