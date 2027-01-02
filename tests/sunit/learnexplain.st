"Apprendre (epic #753), step 5 (99-learnexplain.st): explanations from a language model, checked
 with the computer algebra before they are shown, and free answers analysed against the notion. The
 model is a fake command (LlmReplay) replaying recorded answers."

TestCase subclass: ExplainerTest [
  graph [ ^KnowledgeGraph maths ]
  "2(x + 3) expanded: the expected answer is 2x + 6"
  item [ ^(ExerciseGenerator forKind: #'simple-expand') itemFor: 1 ]
  json: steps answer: a [
    | d |
    d := Dictionary new.
    d at: 'steps' put: (steps collect: [:s | | x | x := Dictionary new. x at: 'text' put: s first. s size > 1 ifTrue: [x at: 'calc' put: s last]. x]).
    d at: 'answer' put: a.
    ^Json print: d
  ]
  good: it [ ^self json: {{'On développe en distribuant.'. it task , ' = ' , it answer}} answer: it answer ]
  wrongCalc: it [ ^self json: {{'On développe.'. it task , ' = ' , it answer , ' + 1'}} answer: it answer ]

  "done when (#744): an explanation with a wrong calculation is rejected and asked again"
  testAWrongCalculationIsRejectedAndAskedAgain [
    | it r c e ex |
    it := self item.
    r := LlmReplay answers: {self wrongCalc: it. self good: it}.
    c := LlmClient command: r.
    e := Explainer client: c graph: self graph.
    ex := e explain: it response: it distractors first last.
    (self expect: (e attempts collect: [:a | a at: 3])) to equal: #(#rejected #accepted).
    (self expect: ex calculations) to equal: {it task , ' = ' , it answer}.
    "the second request says why the first was refused"
    (self expect: ((r requests at: 2) prompt includesSubstring: 'refusée')) to beTrue.
    (self expect: ((r requests at: 2) prompt includesSubstring: 'est faux')) to beTrue.
    "the misconception of the learner's answer is in the prompt"
    (self expect: ((r requests at: 1) prompt includesSubstring: 'Confusion probable')) to beTrue.
    "the rejected answer is not kept in the cache, the accepted one is"
    (self expect: (c cache at: (r requests at: 1) key)) to beNil.
    (self expect: (c cache at: (r requests at: 2) key)) to equal: (self good: it)
  ]
  testAWrongFinalAnswerIsRejected [
    | it e |
    it := self item.
    e := Explainer client: (LlmClient command: (LlmReplay answers: {self json: {{'Facile.'}} answer: it answer , ' + 1'. self good: it})) graph: self graph.
    e explain: it response: nil.
    (self expect: ((e attempts first at: 4) includesSubstring: 'réponse finale')) to beTrue.
    (self expect: (e attempts collect: [:a | a at: 3])) to equal: #(#rejected #accepted)
  ]
  testUnreadableAnswersAreRejected [
    | it e ex |
    it := self item.
    e := Explainer client: (LlmClient command: (LlmReplay answers: #('pas du JSON' '{"steps": []}' '{"steps": [{"text": "x"}]}'))) graph: self graph.
    ex := e explain: it response: nil.
    (self expect: (e attempts collect: [:a | a at: 3])) to equal: #(#rejected #rejected #rejected).
    "after three refusals: the built-in explanation"
    (self expect: ex answer) to equal: it answer.
    (self expect: ex source) to beNil
  ]
  testJsonInACodeFence [
    | it ex |
    it := self item.
    ex := (Explainer client: (LlmClient command: (LlmReplay answers: {'```json' , (String with: Character lf) , (self good: it) , (String with: Character lf) , '```'})) graph: self graph)
      explain: it response: nil.
    (self expect: ex source notNil) to beTrue
  ]
  testEquationStepsMustKeepTheSolution [
    | it good bad |
    it := (ExerciseGenerator forKind: #'linear-equation') itemFor: 3.
    good := Explanation fromJson: (self json: {{'On garde la même équation.'. it task}} answer: it answer).
    (self expect: (good problemFor: it)) to beNil.
    bad := Explanation fromJson: (self json: {{'Étape fausse.'. 'x = 1000'}} answer: it answer).
    (self expect: (bad problemFor: it) notNil) to beTrue
  ]
  testWithoutModelTheBuiltInExplanationNamesTheMisconception [
    | it ex |
    it := self item.
    ex := (Explainer client: nil graph: self graph) explain: it response: it distractors first last.
    (self expect: ex lines size) to equal: 2.
    (self expect: (ex lines first startsWith: 'Attention')) to beTrue.
    (self expect: (ex lines last includesSubstring: it answer)) to beTrue
  ]
  testOfflineFallsBackToTheBuiltInExplanation [
    | it c e ex |
    it := self item.
    c := LlmClient command: (LlmReplay answers: {self good: it}).
    c offline: true.
    e := Explainer client: c graph: self graph.
    ex := e explain: it response: nil.
    (self expect: ex source) to beNil.
    (self expect: (e attempts first at: 3)) to equal: #failed
  ]
  testAFailingCommandFallsBackToTheBuiltInExplanation [
    | it ex |
    it := self item.
    ex := (Explainer client: (LlmClient command: (LlmCommand argv: #('warn' 'x') format: #json)) graph: self graph) explain: it response: nil.
    (self expect: ex answer) to equal: it answer
  ]
  badExplanations [
    ^{
      'no steps' -> '{"steps": [], "answer": "1"}'.
      'no answer' -> '{"steps": [{"text": "a"}]}'.
      'too many steps' -> ('{"answer": "1", "steps": [' , ((1 to: 13) inject: '' into: [:a :i | a , (i > 1 ifTrue: [','] ifFalse: ['']) , '{"text": "a"}']) , ']}').
      'empty text' -> '{"steps": [{"text": ""}], "answer": "1"}'.
      'calculation not a text' -> '{"steps": [{"text": "a", "calc": 3}], "answer": "1"}'.
      'not an object' -> '[1]'}
  ]
  testBadExplanation: anAssociation [
    <data: #badExplanations>
    (self expect: [Explanation fromJson: anAssociation value]) to raise: ExplanationError
  ]
]

TestCase subclass: FreeAnswerAnalysisTest [
  notion [ ^KnowledgeGraph maths at: #'fraction-sum' ]
  analyse: aJson [
    ^FreeAnswerAnalysis of: 'on additionne les numérateurs et les dénominateurs' question: 'Comment additionner 1/2 et 1/3 ?'
      notion: self notion client: (LlmClient command: (LlmReplay answers: {aJson}))
  ]
  testAKnownMisconceptionIsAccepted [
    | a |
    a := self analyse: '{"verdict": "wrong", "misconception": "add-denominators", "feedback": "Il faut un dénominateur commun."}'.
    (self expect: a verdict) to equal: #wrong.
    (self expect: a misconception) to equal: #'add-denominators'
  ]
  testAnUnknownMisconceptionOrVerdictIsRefused [
    (self expect: (self analyse: '{"verdict": "wrong", "misconception": "invented", "feedback": "x"}')) to beNil.
    (self expect: (self analyse: '{"verdict": "maybe", "misconception": null, "feedback": "x"}')) to beNil.
    (self expect: (self analyse: '{"verdict": "correct", "misconception": null}')) to beNil
  ]
  testNullMisconception [
    (self expect: (self analyse: '{"verdict": "correct", "misconception": null, "feedback": "Bien."}') misconception) to beNil
  ]
]
