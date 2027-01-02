"Apprendre (epic #753), step 13 (99-learneval.st): simulated learners in child VMs. Done when: over
 1,000 simulated learners, mastery progresses faster than with the fixed programme order."

TestCase subclass: LearnEvaluationTest [
  "the done-when, with the VMs on real threads (replicas: the result does not depend on them)"
  testAThousandLearnersProgressFasterThanInTheFixedOrder [
    <timeout: 3600000>
    | w r |
    w := Workers replicated: 4.
    r := [(LearnEvaluation new) sessions: 10; run: 1000 workers: w] ensure: [w kill].
    (self expect: r learners) to equal: 1000.
    "more notions really known at the end, and on average along the way"
    (self expect: r adaptive last - r fixed last) to beGreaterThan: 1/2.
    (self expect: (r meanOf: r adaptive)) to beGreaterThan: (r meanOf: r fixed).
    (self expect: (r sessionsTo: r fixed last in: r adaptive)) to beLessThan: 10.
    (self expect: r ahead) to beGreaterThan: r behind * 2
  ]
  "the same seeds give the same numbers, in this VM or in children"
  testTheResultDoesNotDependOnTheVMs [
    <timeout: 600000>
    | e here there w |
    e := (LearnEvaluation new) sessions: 3; yourself.
    here := EvaluationResult learners: 30 notions: e notions size parts: {e from: 1 to: 25. e from: 26 to: 30}.
    w := Workers new: 2.
    there := [e run: 30 workers: w] ensure: [w kill].
    (self expect: there adaptive) to equal: here adaptive.
    (self expect: there fixed) to equal: here fixed.
    (self expect: there lines) to equal: here lines
  ]
  "both courses start from the same learner and give the same number of exercises"
  testTheSimulatedStudent [
    | e a b id r |
    e := LearnEvaluation new.
    a := e studentFor: 7. b := e studentFor: 7.
    (self expect: a speed) to equal: b speed.
    (self expect: (e notions allSatisfy: [:n | (a knows: n) = (b knows: n)])) to beTrue.
    (self expect: (a knownOn: 0)) to equal: (e notions count: [:n | a knows: n]).
    "a notion known is learnt with practice, and forgotten with time"
    id := e notions first.
    60 timesRepeat: [a practise: id on: 1].
    (self expect: (a knows: id)) to beTrue.
    (self expect: (a forgettingOf: id on: 1)) to equal: 0.
    (self expect: (a forgettingOf: id on: 100)) to beGreaterThan: (a forgettingOf: id on: 10).
    r := a forgettingOf: id on: 31.
    a practise: id on: 2.
    (self expect: (a forgettingOf: id on: 32)) to beLessThan: r
  ]
  testBadParameters [
    | e |
    e := LearnEvaluation new.
    (self expect: [e sessions: 0]) to raise: LearnError.
    (self expect: [e perNotion: 0]) to raise: LearnError.
    (self expect: [e run: 0 workers: nil]) to raise: LearnError
  ]
]

"requires: EvaluationResult LearnError LearnEvaluation TestCase Workers"
