"Apprendre (epic #753), step 12: a lesson shared through a replicated session. The teacher opens it
 and shows a question, two learners answer, the teacher marks and reveals the solution; every
 participant receives the same events, and the replicas never diverge."
Eval [
  | r t a b waitFor kinds |
  Processor timeSlice: 0.
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47641.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  kinds := [:s | (s events collect: [:e | e first]) asArray].
  t := SharedLesson join: 'lesson' at: 'localhost:47641'.
  (waitFor value: [t isReady]) printNl.
  a := SharedLesson join: 'lesson' at: 'localhost:47641'.
  b := SharedLesson join: 'lesson' at: 'localhost:47641'.
  (waitFor value: [a isReady and: [b isReady]]) printNl.
  t open: 'Fractions'.
  (waitFor value: [(kinds value: b) includes: #opened]) printNl.
  "a learner cannot lead the lesson"
  a show: 'autre question'.
  t show: 'Calculer 1/2 + 1/3'.
  (waitFor value: [((kinds value: a) includes: #question) and: [(kinds value: b) includes: #question]]) printNl.
  a answer: '5/6'.
  (waitFor value: [(kinds value: t) includes: #answered]) printNl.
  b answer: '2/5'.
  (waitFor value: [((kinds value: t) count: [:k | k == #answered]) = 2]) printNl.
  "the teacher's side marks what it received"
  (t events select: [:e | e first == #answered]) do: [:e | t mark: (e at: 2) as: ((Cas equivalent: (e at: 3) to: '5/6') ifTrue: [#correct] ifFalse: [#wrong])].
  t reveal: '5/6'.
  (waitFor value: [((kinds value: a) includes: #solution) and: [(kinds value: b) includes: #solution]]) printNl.
  (kinds value: t) printNl.
  (t events = a events) printNl.
  ((t events select: [:e | e first == #marked]) collect: [:e | e last]) printNl.
  {t link session divergences. a link session divergences. b link session divergences. b link session lastError} printNl.
  t close. a close. b close.
  r close.
  'fin' displayNl
]
