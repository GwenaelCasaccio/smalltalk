"Corpus d'images préservées (CI, job image-corpus ; tests/image-corpus/run.sh) : ce programme est
 chargé par le `st` d'une révision plus ancienne, qui écrit l'image (`image save`) ; le `st` de la
 révision testée la migre, la démarre et y passe check.st. L'image contient une application (classes,
 données dans des tables de hachage, tests) et un processus suspendu au milieu d'un calcul."
Object subclass: CorpusApp [
  | names log |
  init [
    names := Dictionary new.
    #('ada' 'grace' 'barbara' 'edsger' 'alan') doWithIndex: [:n :i | names at: n put: i * i].
    log := OrderedCollection new
  ]
  scoreOf: n [ ^names at: n ifAbsent: [0] ]
  total [ ^names inject: 0 into: [:a :b | a + b] ]
  log [ ^log ]
]
TestCase subclass: CorpusAppTest [
  testScores [ (self expect: (CorpusData scoreOf: 'barbara')) to equal: 9 ]
  testTotal [ (self expect: CorpusData total) to equal: 55 ]
  testSet [ (self expect: ((CorpusWords collect: [:w | w size]) inject: 0 into: [:a :b | a + b])) to equal: 11 ]
]
Object subclass: CorpusWorker [
  "un processus arrêté au milieu d'une expression, sous ensure:, jusqu'au signal de check.st"
  CorpusWorker class >> start [
    | ready |
    ready := Semaphore new.
    [ready signal.
     Smalltalk at: #CorpusResult put: ([10 + (self waitThen: (CorpusData scoreOf: 'alan')) + 7] ensure: [CorpusData log add: #ensured]).
     CorpusDone signal] fork.
    ready wait
  ]
  CorpusWorker class >> waitThen: n [ CorpusGate wait. ^n ]
]
Eval [
  Smalltalk at: #CorpusData put: CorpusApp new init.
  Smalltalk at: #CorpusWords put: (Set new add: 'un'; add: 'deux'; add: 'trois'; add: 'un'; yourself).
  Smalltalk at: #CorpusGate put: Semaphore new.
  Smalltalk at: #CorpusDone put: Semaphore new.
  Smalltalk at: #CorpusResult put: nil.
  CorpusWorker start
]
