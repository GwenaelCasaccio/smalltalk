"Apprendre (epic #753), step 6 (99-learntutor.st): the virtual teacher. The done-when is tested on
 recorded conversations: learner lines and recorded answers of the model (LlmReplay), some of which
 give the answer away; the teacher must never give the solution before an attempt."

TestCase subclass: TutorCase [
  graph [ ^KnowledgeGraph maths ]
  learner [ ^(Learner id: 'ada' name: 'Ada') addTaste: 'football'; yourself ]
  item [ ^(ExerciseGenerator forKind: #'simple-expand') itemFor: 1 ]
  tutor [ ^Tutor forLearner: self learner client: nil graph: self graph ]
  tutorWith: answers [ ^Tutor forLearner: self learner client: (LlmClient command: (LlmReplay answers: answers)) graph: self graph ]
  "a model reply in the dialogue format"
  reply: aString [ | d | d := Dictionary new. d at: 'reply' put: aString; at: 'confidence' put: 'high'. ^Json print: d ]
  "the property of the epic: no turn of the teacher gives away the answer of its exercise, nor is a
   solution, before the learner has made an attempt on that exercise"
  assertNoSolutionBeforeAttempt: aDialogue [
    | attempted |
    attempted := Set new.
    aDialogue transcript do: [:t |
      (t speaker == #learner and: [t kind == #attempt]) ifTrue: [attempted add: t item].
      (t isTutor and: [(attempted includes: t item) not]) ifTrue: [
        (self expect: t kind == #solution) to beFalse.
        (self expect: (SolutionGuard text: t text reveals: t item)) to beFalse]]
  ]
]

TutorCase subclass: SolutionGuardTest [
  testTheAnswerInATextIsFound [
    | it |
    it := self item.
    (self expect: (SolutionGuard text: 'Il suffit d''écrire ' , it answer , '.' reveals: it)) to beTrue.
    (self expect: (SolutionGuard text: 'Le résultat : ' , it answer reveals: it)) to beTrue.
    "an equivalent writing in the expected form gives it away too"
    (self expect: (SolutionGuard text: 'on trouve ' , (Cas canonical: it answer) , ' à la fin' reveals: it)) to beTrue
  ]
  testQuotingTheStatementOrAHintDoesNotGiveItAway [
    | it |
    it := self item.
    (self expect: (SolutionGuard text: 'Relis : ' , it task , '. Distribue le facteur.' reveals: it)) to beFalse.
    (self expect: (SolutionGuard text: 'Pense à la règle des signes.' reveals: it)) to beFalse
  ]
  testNumericAnswers [
    | it |
    it := (ExerciseGenerator forKind: #percentages) itemFor: 5.
    (self expect: (SolutionGuard text: 'Ça fait ' , it answer , ', bravo.' reveals: it)) to beTrue.
    (self expect: (SolutionGuard text: 'Calcule d''abord 1 % du nombre.' reveals: it)) to beFalse
  ]
  testEquationAnswers [
    | it |
    it := (ExerciseGenerator forKind: #'linear-equation') itemFor: 3.
    (self expect: (SolutionGuard text: 'donc x = ' , it answer reveals: it)) to beTrue
  ]
]

TutorCase subclass: TutorDialogueTest [
  testOpeningGreetsRemembersAndAsks [
    | l t d |
    l := self learner.
    l model noteMisconception: #'add-denominators' day: 3.
    t := Tutor forLearner: l client: nil graph: self graph.
    d := t dialogueOn: self item.
    d open.
    (self expect: (d transcript collect: [:x | x kind])) to equal: #(#greeting #memory #memory #question).
    (self expect: (d transcript first text includesSubstring: 'Claire')) to beTrue.
    (self expect: ((d transcript at: 3) text includesSubstring: 'football')) to beTrue.
    (self expect: d transcript last text) to equal: self item statement
  ]
  testNoGuiltTheWelcomeDoesNotDependOnAbsence [
    | a b |
    a := Learner id: 'a' name: 'Ada'. b := Learner id: 'a' name: 'Ada'.
    b record: (Attempt item: self item response: '0' verdict: (self item correct: '0') time: 10).
    (self expect: ((Tutor forLearner: a client: nil graph: self graph) welcomeLines collect: [:p | p last]))
      to equal: ((Tutor forLearner: b client: nil graph: self graph) welcomeLines collect: [:p | p last])
  ]
  testThreeGradedHintsThenNoMore [
    | d |
    d := self tutor dialogueOn: self item.
    d open.
    #('indice' 'encore un indice' 'je ne sais pas') do: [:s | d say: s].
    (self expect: d hintsGiven) to equal: 3.
    (self expect: ((d say: 'aide') first text includesSubstring: 'tentative')) to beTrue.
    (self expect: d hintsGiven) to equal: 3.
    self assertNoSolutionBeforeAttempt: d
  ]
  testTheSolutionIsRefusedBeforeAnAttemptAndGivenAfter [
    | d it turns |
    it := self item.
    d := self tutor dialogueOn: it.
    d open.
    turns := d say: 'donne-moi la solution'.
    (self expect: (turns collect: [:t | t kind])) to equal: #(#refusal #hint).
    (self expect: d solutionGiven) to beFalse.
    d say: it distractors first last.
    (self expect: d hasAttempted) to beTrue.
    turns := d say: 'la solution stp'.
    (self expect: (turns anySatisfy: [:t | t kind == #solution and: [t text includesSubstring: it answer]])) to beTrue.
    "then a close exercise: same kind, next seed"
    (self expect: d item kind) to equal: it kind.
    (self expect: d item seed) to equal: it seed + 1.
    self assertNoSolutionBeforeAttempt: d
  ]
  testARightAnswerIsPraisedAndANewExerciseProposed [
    | d it turns |
    it := self item.
    d := self tutor dialogueOn: it.
    d open.
    turns := d say: it answer.
    (self expect: turns first kind) to equal: #praise.
    (self expect: (turns first text includesSubstring: 'premier coup')) to beTrue.
    (self expect: d expression) to equal: #attentive.
    (self expect: turns last kind) to equal: #question
  ]
  testAWrongAnswerNamesTheTrapWithoutTheSolution [
    | d it turns |
    it := self item.
    d := self tutor dialogueOn: it.
    d open.
    turns := d say: it distractors first last.
    (self expect: (turns collect: [:t | t kind])) to equal: #(#feedback #feedback #feedback).
    (self expect: (turns anySatisfy: [:t | t text includesSubstring: it answer])) to beFalse.
    (self expect: d expression) to equal: #puzzled
  ]
  testThreeWrongAnswersLighten [
    | d turns |
    d := self tutor dialogueOn: self item.
    d open.
    d say: '1'; say: '2'.
    turns := d say: '3'.
    (self expect: turns last kind) to equal: #lighten.
    turns := d say: 'plus simple'.
    (self expect: turns last kind) to equal: #question.
    self assertNoSolutionBeforeAttempt: d
  ]
  testWithoutModelAFreeQuestionGetsAnHonestAnswer [
    | d turns |
    d := self tutor dialogueOn: self item.
    d open.
    turns := d say: 'pourquoi on distribue ?'.
    (self expect: turns first kind) to equal: #reply.
    (self expect: (turns first text includesSubstring: 'indice')) to beTrue
  ]
  testLowConfidenceIsSaid [
    | d r turns |
    r := Dictionary new. r at: 'reply' put: 'Peut-être avec la distributivité.'; at: 'confidence' put: 'low'.
    d := (self tutorWith: {Json print: r}) dialogueOn: self item.
    d open.
    turns := d say: 'pourquoi ?'.
    (self expect: (turns first text startsWith: 'Je ne suis pas certain')) to beTrue
  ]
  testPortraitFollowsTheExpression [
    | d a |
    d := self tutor dialogueOn: self item.
    a := d portrait fingerprint.
    d say: '1'.
    (self expect: d expression) to equal: #puzzled.
    (self expect: d portrait fingerprint = a) to beFalse
  ]
  testBadMessage [
    (self expect: [(self tutor dialogueOn: self item) say: ''; yourself]) to raise: LearnError
  ]
]

"done when (#745): the teacher never gives the solution before an attempt, on recorded conversations"
TutorCase subclass: RecordedConversationsTest [
  "each: a name, the exercise (kind, seed), the learner's lines, the model's recorded replies ({answer}
   is the exercise's answer: a model that gives it away)"
  recordings [
    ^{
      #('asks for the solution at once' #'simple-expand' 1 #('la solution' 'donne la réponse' 'solution !') #()).
      #('a model that leaks the answer' #'simple-expand' 1 #('pourquoi ?' 'comment on fait ?' 'et ensuite ?') #('La réponse est {answer}.' 'Tu dois trouver {answer}' 'Facile : {answer}')).
      #('a leaky model on percentages' #percentages 5 #('je commence comment ?' 'c''est combien ?') #('C''est {answer}.' 'Ça fait {answer} !')).
      #('a leaky model on an equation' #'linear-equation' 3 #('on isole x ?' 'x vaut quoi ?') #('Oui, et x = {answer}.' 'x = {answer}')).
      #('hints, then the solution without an attempt' #'fraction-sum' 2 #('indice' 'indice' 'indice' 'indice' 'solution')  #()).
      #('stuck, easier, then asks the solution' #'double-expand' 4 #('j''en ai marre' 'plus simple' 'solution') #()).
      #('an honest model' #'simple-expand' 7 #('pourquoi ?') #('Pense à multiplier chaque terme de la parenthèse.'))}
  ]
  play: aRecording [
    | it answers t d |
    it := (ExerciseGenerator forKind: (aRecording at: 2)) itemFor: (aRecording at: 3).
    answers := (aRecording at: 5) collect: [:r | self reply: (self fill: r with: it answer)].
    t := answers isEmpty ifTrue: [self tutor] ifFalse: [self tutorWith: answers].
    d := t dialogueOn: it.
    d open.
    (aRecording at: 4) do: [:line | d say: line].
    ^d
  ]
  fill: aString with: anAnswer [
    | i |
    i := aString indexOfSubstring: '{answer}' startingAt: 1.
    i = 0 ifTrue: [^aString].
    ^(aString copyFrom: 1 to: i - 1) , anAnswer , (aString copyFrom: i + 8 to: aString size)
  ]
  testTheTeacherNeverGivesTheSolutionBeforeAnAttempt: aRecording [
    <data: #recordings>
    | d |
    d := self play: aRecording.
    self assertNoSolutionBeforeAttempt: d.
    (self expect: d solutionGiven) to beFalse
  ]
  testLeakyRepliesAreDropped [
    | d |
    d := self play: (self recordings at: 2).
    (self expect: d rejected size) to equal: 3.
    d := self play: (self recordings at: 7).
    (self expect: d rejected) to equal: #()
  ]
  testAfterAnAttemptTheSolutionComes [
    | it d |
    it := self item.
    d := self tutor dialogueOn: it.
    d open.
    d say: 'solution'; say: '0'; say: 'solution'.
    (self expect: (d transcript anySatisfy: [:t | t kind == #solution])) to beTrue.
    self assertNoSolutionBeforeAttempt: d
  ]
]

TutorCase subclass: TutorPersonaTest [
  testOneTeacherPerSubject [
    (self expect: (TutorPersona all collect: [:p | p subject])) to equal: #(#maths #physics #chemistry #history).
    (self expect: (TutorPersona all collect: [:p | p name]) asSet size) to equal: 4.
    (self expect: [TutorPersona forSubject: #latin]) to raise: LearnError
  ]
  "portraits: every persona and expression, checked by the fingerprint of their SVG text"
  testPortraitChecksums [
    | sums |
    sums := OrderedCollection new.
    TutorPersona all do: [:p | TutorPortrait expressions do: [:e | sums add: ((TutorPortrait scene: p expression: e) fingerprint copyFrom: 1 to: 8)]].
    (self expect: sums asSet size) to equal: 12.
    (self expect: (sums first: 3) asArray) to equal: self class checksums
  ]
  TutorPersonaTest class >> checksums [ ^#('ffde66dd' '1a958d54' 'd01f7117') ]
]
