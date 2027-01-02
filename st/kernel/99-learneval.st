"Apprendre (epic #753), step 13: does adapting help? Simulated learners follow the same number of
 exercises twice: with the session planner, and in the fixed order of the programme.
 - SimulatedStudent: a learner with a hidden state the planner never sees: notions known or not, a
   learning speed, notions already known at the start, and forgetting. Its rules are the
   hypotheses of the evaluation (docs/apprendre.md): a notion is learnt by practising it, four times more
   slowly while a prerequisite is unknown; a known notion is forgotten with time, more slowly after
   each spaced recall.
 - EvalAttempt: what the learner's model is told of an answer (right or wrong, misconception).
 - LearnEvaluation: the two courses of a learner, learners by ranges in child VMs (Workers), and the
   result: notions really known after each session, averaged over the learners.
 Everything comes from seeds: the same learners give the same numbers, whatever the number of VMs."

Object subclass: EvalAttempt [
  | notion verdict misconception |
  EvalAttempt class >> notion: n correct: aBoolean misconception: m [ ^self new setNotion: n verdict: (aBoolean ifTrue: [#correct] ifFalse: [#wrong]) misconception: m ]
  setNotion: n verdict: v misconception: m [ notion := n. verdict := v. misconception := m ]
  notion [ ^notion ]
  verdict [ ^verdict ]
  misconception [ ^misconception ]
]

Object subclass: SimulatedStudent [
  | graph practicable speed known last strength random |
  "chances (thousandths) of a right answer with and without the notion"
  SimulatedStudent class >> rightWhenKnown [ ^900 ]
  SimulatedStudent class >> rightWhenUnknown [ ^200 ]
  SimulatedStudent class >> firstStrength [ ^7 ]
  "graph: a KnowledgeGraph; notions: the ids with exercises, prerequisites first"
  SimulatedStudent class >> graph: g notions: ids seed: n [ ^self new setGraph: g notions: ids seed: n ]
  setGraph: g notions: ids seed: n [
    | prior |
    graph := g. practicable := ids.
    random := LearnRandom seed: n stream: #student.
    known := Dictionary new. last := Dictionary new. strength := Dictionary new.
    "learns an exercise's notion 10 to 25 times out of 100; knows 0 to 60 % of the notions it could"
    speed := random between: 100 and: 250.
    prior := random between: 0 and: 600.
    ids do: [:i |
      known at: i put: ((self prerequisitesKnown: i) and: [self chance: prior]).
      last at: i put: 0. strength at: i put: SimulatedStudent firstStrength]
  ]
  speed [ ^speed ]
  chance: thousandths [ ^(random between: 0 and: 999) < thousandths ]
  prerequisitesKnown: id [ ^(graph at: id) prerequisites allSatisfy: [:p | known at: p ifAbsent: [true]] ]
  knows: id [ ^known at: id ]
  "chance (0 to 1) that a known notion is forgotten after a gap"
  forgettingOf: id on: day [ | gap | gap := day - (last at: id) max: 0. ^gap / (gap + (4 * (strength at: id))) ]
  "notions known on a day, each counted for the chance that it is not forgotten"
  knownOn: day [ ^practicable inject: 0 into: [:a :i | (known at: i) ifTrue: [a + 1 - (self forgettingOf: i on: day)] ifFalse: [a]] ]
  "an exercise on a notion: answers whether the answer is right, then the learner learns from it"
  practise: id on: day [
    | right |
    ((known at: id) and: [self chance: ((self forgettingOf: id on: day) * 1000) truncated]) ifTrue: [known at: id put: false. strength at: id put: SimulatedStudent firstStrength].
    right := self chance: ((known at: id) ifTrue: [SimulatedStudent rightWhenKnown] ifFalse: [SimulatedStudent rightWhenUnknown]).
    (known at: id)
      ifTrue: [day > (last at: id) ifTrue: [strength at: id put: (strength at: id) * 2]]
      ifFalse: [(self chance: ((self prerequisitesKnown: id) ifTrue: [speed] ifFalse: [speed // 4])) ifTrue: [known at: id put: true]].
    last at: id put: day.
    ^right
  ]
]

Object subclass: LearnEvaluation [
  | graph generators notions sessions daysBetween minutes perNotion |
  LearnEvaluation class >> new [ ^self basicNew setUp ]
  setUp [
    graph := KnowledgeGraph maths.
    generators := ExerciseGenerator all.
    notions := (graph notions select: [:n | generators anySatisfy: [:g | g notion == n id]]) collect: [:n | n id].
    sessions := 20. daysBetween := 2. minutes := 15. perNotion := nil
  ]
  sessions [ ^sessions ]
  sessions: n [ (n isInteger and: [n between: 1 and: 200]) ifFalse: [^LearnError signal: 'learn: 1 to 200 sessions']. sessions := n ]
  "exercises on each notion in the fixed course, then it starts again; nil: the whole programme
   exactly once, evenly"
  perNotion [ ^perNotion ]
  perNotion: n [ (n isNil or: [n isInteger and: [n between: 1 and: 1000]]) ifFalse: [^LearnError signal: 'learn: bad pace']. perNotion := n ]
  notions [ ^notions ]
  exercisesPerSession [ ^minutes * 60 // SessionPlanner secondsPerItem ]
  studentFor: seed [ ^SimulatedStudent graph: graph notions: notions seed: seed ]
  dayOf: k [ ^k * daysBetween ]
  "notions known after each session, with the session planner"
  adaptiveCourse: seed [
    | st model rnd |
    st := self studentFor: seed. model := LearnerModel new.
    rnd := LearnRandom seed: seed stream: #misconceptions.
    ^(1 to: sessions) collect: [:k | | day plan |
      day := self dayOf: k.
      plan := (SessionPlanner graph: graph model: model day: day minutes: minutes learner: 'sim-' , seed printString generators: generators) plan.
      (plan first: (plan size min: self exercisesPerSession)) do: [:a | | right ms |
        right := st practise: a notion on: day.
        ms := (graph at: a notion) misconceptionIds.
        "half of the wrong answers reveal a misconception of the notion"
        model observe: (EvalAttempt notion: a notion correct: right
          misconception: ((right not and: [ms notEmpty and: [(rnd between: 0 and: 1) = 0]]) ifTrue: [rnd pick: ms] ifFalse: [nil])) day: day].
      st knownOn: day]
  ]
  "the same number of exercises, notion after notion in the order of the programme"
  fixedCourse: seed [
    | st n total |
    st := self studentFor: seed. n := 0. total := sessions * self exercisesPerSession.
    ^(1 to: sessions) collect: [:k | | day |
      day := self dayOf: k.
      self exercisesPerSession timesRepeat: [| i |
        i := perNotion isNil ifTrue: [n * notions size // total] ifFalse: [n // perNotion \\ notions size].
        st practise: (notions at: i + 1) on: day.
        n := n + 1].
      st knownOn: day]
  ]
  "learners first to last: {sums of the adaptive curves. sums of the fixed curves. learners who end
   higher with the planner. learners who end lower}"
  from: first to: last [
    | a f ahead behind |
    a := Array new: sessions withAll: 0. f := Array new: sessions withAll: 0. ahead := 0. behind := 0.
    first to: last do: [:seed | | x y |
      x := self adaptiveCourse: seed. y := self fixedCourse: seed.
      1 to: sessions do: [:k | a at: k put: (a at: k) + (x at: k) asFloat. f at: k put: (f at: k) + (y at: k) asFloat].
      (x at: sessions) > (y at: sessions) ifTrue: [ahead := ahead + 1].
      (x at: sessions) < (y at: sessions) ifTrue: [behind := behind + 1]].
    ^{a. f. ahead. behind}
  ]
  "n learners by ranges of 25, in child VMs"
  run: n workers: aWorkers [
    | ranges parts |
    (n isInteger and: [n between: 1 and: 100000]) ifFalse: [^LearnError signal: 'learn: 1 to 100000 learners'].
    ranges := (1 to: n by: 25) asArray collect: [:i | {i. i + 24 min: n. sessions. perNotion}].
    parts := aWorkers collect: '[:r | (LearnEvaluation new) sessions: (r at: 3); perNotion: (r at: 4); from: (r at: 1) to: (r at: 2)]' over: ranges.
    ^EvaluationResult learners: n notions: notions size parts: parts
  ]
  "n learners in a group of VMs made for it"
  run: n [ | w | w := Workers new: 4. ^[self run: n workers: w] ensure: [w kill] ]
]

Object subclass: EvaluationResult [
  | learners notions adaptive fixed ahead behind |
  EvaluationResult class >> learners: n notions: k parts: parts [ ^self new setLearners: n notions: k parts: parts ]
  setLearners: n notions: k parts: parts [
    | sum |
    learners := n. notions := k.
    "the ranges are added in order: the same floats whatever the VMs"
    sum := [:i | (1 to: (parts first at: i) size) collect: [:s | (parts inject: 0 into: [:a :p | a + ((p at: i) at: s)]) / n]].
    adaptive := (sum value: 1) asArray. fixed := (sum value: 2) asArray.
    ahead := parts inject: 0 into: [:a :p | a + (p at: 3)].
    behind := parts inject: 0 into: [:a :p | a + (p at: 4)]
  ]
  learners [ ^learners ]
  "average number of notions really known after each session"
  adaptive [ ^adaptive ]
  fixed [ ^fixed ]
  ahead [ ^ahead ]
  behind [ ^behind ]
  "the first session after which an average of x notions are known, or nil"
  sessionsTo: x in: curve [ ^(1 to: curve size) detect: [:k | (curve at: k) >= x] ifNone: [nil] ]
  "average over the sessions: who is ahead along the way"
  meanOf: curve [ ^(curve inject: 0 into: [:a :b | a + b]) / curve size ]
  tenths: x [ | n | n := (x * 10) rounded. ^(n // 10) printString , ',' , (n \\ 10) printString ]
  lines [
    | out |
    out := OrderedCollection new.
    out add: learners printString , ' élèves simulés, ' , notions printString , ' notions ; notions connues en moyenne'.
    out add: 'séance  adaptatif  ordre fixe'.
    1 to: adaptive size do: [:k | (k = 1 or: [k \\ 5 = 0]) ifTrue: [
      out add: (k printPaddedWith: $  to: 6) , '  ' , (self tenths: (adaptive at: k)) , '  ' , (self tenths: (fixed at: k))]].
    out add: 'À la fin, ' , ahead printString , ' élèves connaissent plus de notions avec l''adaptatif, ' , behind printString , ' en connaissent moins.'.
    ^out asArray
  ]
]

"requires: Array Dictionary ExerciseGenerator KnowledgeGraph LearnError LearnRandom LearnerModel Object
  OrderedCollection SessionPlanner Workers"
