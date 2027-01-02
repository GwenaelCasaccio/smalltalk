"Apprendre (epic #753), step 7: lessons, quizzes and exams.
 - Lesson: the lesson of a notion in a register (#concrete, #standard, #formal), as sections of text
   and worked examples drawn from the notion's generators (their answers computed, not written). A
   lesson is #provisional until a reviewer publishes it; an error report sends it back to provisional.
   LessonWriter asks the language model for a lesson in JSON; every calculation in it is checked by
   the computer algebra before the lesson exists, and it always starts provisional.
 - Quiz: five items chosen to measure: those whose predicted success for the learner is closest to
   one half (where an answer tells the most), among notions the learner has started or can start.
 - Exam: a test in a format (#brevet, #bac, #licence): exercises of questions with points, over the
   notions of a level, drawn from a seed. Its answer key holds each expected answer; recompute checks
   every one again independently (exact evaluation or equation solving, then the item's own check),
   and lists what does not agree. Answers are graded with a rubric: full points for a right answer,
   half for the right value in the wrong form, none otherwise; a written answer graded by the model
   against the rubric is accepted only within the question's points, and its numeric result is
   checked by the code.
 - ItemStats: per kind of exercise, attempts, successes, success by level, discrimination (success of
   the better half of learners minus the weaker half) and the misconceptions it revealed; a kind too
   easy, too hard, not discriminating or reported is flagged.
 - ContentReport and ReportBox: one-click reports of an error in an item or a lesson."

Object subclass: Lesson [
  | notion register status sections examples source reports |
  Lesson class >> registers [ ^#(#concrete #standard #formal) ]
  Lesson class >> maxSections [ ^12 ]
  Lesson class >> maxText [ ^2000 ]
  "the register that suits a learner: concrete for children, formal for students or a university goal"
  Lesson class >> registerFor: aLearner [
    aLearner audience == #child ifTrue: [^#concrete].
    (aLearner audience == #student or: [aLearner goal == #university]) ifTrue: [^#formal].
    ^#standard
  ]
  Lesson class >> notion: n register: r sections: s examples: e source: src [ ^self new setNotion: n register: r sections: s examples: e source: src ]
  setNotion: n register: r sections: s examples: e source: src [
    (Lesson registers includes: r) ifFalse: [^LearnError signal: 'learn: unknown register'].
    (s isArray and: [s size between: 1 and: Lesson maxSections]) ifFalse: [^LearnError signal: 'learn: bad lesson sections'].
    s do: [:x | ((x isArray and: [x size = 2]) and: [(x first isString and: [x first size <= 200]) and: [x last isString and: [x last size <= Lesson maxText]]])
      ifFalse: [^LearnError signal: 'learn: bad lesson section']].
    notion := n. register := r. sections := s. examples := e. source := src. status := #provisional. reports := OrderedCollection new
  ]
  "built from the notion's data and its generators: always right, published at once"
  Lesson class >> builtIn: aNotion register: aRegister [
    | secs ex l |
    secs := OrderedCollection new.
    secs add: {aNotion name. self introOf: aNotion register: aRegister}.
    aNotion objectives isEmpty ifFalse: [
      secs add: {'Ce que tu vas savoir faire'. aNotion objectives inject: '' into: [:a :o | a , '• ' , o , (String with: Character lf)]}].
    aNotion misconceptions isEmpty ifFalse: [
      secs add: {'Les pièges'. aNotion misconceptions inject: '' into: [:a :m | a , '• ' , m last , (String with: Character lf)]}].
    aRegister == #formal ifTrue: [secs add: {'Pour aller plus loin'. aNotion university}].
    ex := (self examplesOf: aNotion).
    l := self notion: aNotion id register: aRegister sections: secs asArray examples: ex asArray source: #builtIn.
    l publish.
    ^l
  ]
  "worked examples: an item of each of the first two generators of the notion"
  Lesson class >> examplesOf: aNotion [
    | gs |
    gs := (ExerciseGenerator forNotion: aNotion id) asArray.
    ^(gs copyFrom: 1 to: (gs size min: 2)) collect: [:g | g itemFor: 1]
  ]
  Lesson class >> introOf: aNotion register: aRegister [
    aRegister == #concrete ifTrue: [^'Regardons sur un exemple avant la règle : ' , aNotion name , '.'].
    aRegister == #formal ifTrue: [^'Définitions, énoncé, puis démonstration : ' , aNotion name , '.'].
    ^'La règle, un exemple, puis à toi : ' , aNotion name , '.'
  ]
  notion [ ^notion ]
  register [ ^register ]
  status [ ^status ]
  isPublished [ ^status == #published ]
  "{heading. text}"
  sections [ ^sections ]
  "worked examples: Items"
  examples [ ^examples ]
  source [ ^source ]
  reports [ ^reports asArray ]
  publish [ status := #published ]
  report: aContentReport [ reports add: aContentReport. status := #provisional ]
  "lines for the screen"
  lines [
    | out |
    out := OrderedCollection new.
    sections do: [:s | out add: s first. (s last splitLines) do: [:l | out add: '  ' , l]. out add: ''].
    examples isEmpty ifFalse: [
      out add: 'Exemples'.
      examples do: [:it | out add: '  ' , it statement. out add: '    → ' , it answer]].
    ^out asArray
  ]
]

Object subclass: LessonWriter [
  | client graph |
  LessonWriter class >> client: c graph: g [ ^self new setClient: c graph: g ]
  setClient: c graph: g [ client := c. graph := g ]
  "a provisional lesson from the model, its calculations checked; the built-in lesson without a model
   or when the model's lesson is not right"
  write: aNotion register: aRegister [
    | req v secs ex |
    client isNil ifTrue: [^Lesson builtIn: aNotion register: aRegister].
    req := LlmRequest
      system: 'Tu rédiges un cours de mathématiques en français. Réponds uniquement par un objet JSON : {"sections": [{"heading": "…", "text": "…"}], "calcs": ["égalité exacte", …]}. Chaque calcul est une égalité vraie écrite avec + - * / ^ sqrt( ).'
      prompt: 'Notion : ' , aNotion name , '. Registre : ' , (self registerText: aRegister) , '. Objectifs : ' , (aNotion objectives inject: '' into: [:a :o | a , o , ' ; '])
      model: nil maxChars: 12000.
    v := [Json parse: (Explanation jsonPartOf: (client ask: req) text)] on: LlmError, JsonError do: [:e | ^Lesson builtIn: aNotion register: aRegister].
    secs := [self sectionsOf: v] on: LearnError do: [:e | client forget: req. ^Lesson builtIn: aNotion register: aRegister].
    ((v at: 'calcs' ifAbsent: [#()]) allSatisfy: [:c | self isTrueEquality: c]) ifFalse: [
      client forget: req. ^Lesson builtIn: aNotion register: aRegister].
    ex := Lesson examplesOf: aNotion.
    ^Lesson notion: aNotion id register: aRegister sections: secs examples: ex asArray source: #llm
  ]
  registerText: r [
    r == #concrete ifTrue: [^'concret, avec des exemples de la vie courante, phrases simples'].
    r == #formal ifTrue: [^'formel, niveau universitaire, définitions et démonstrations'].
    ^'standard, règle puis exemple'
  ]
  sectionsOf: v [
    | s |
    (v isKindOf: Dictionary) ifFalse: [^LearnError signal: 'lesson: an object expected'].
    s := v at: 'sections' ifAbsent: [nil].
    ((s isKindOf: SequenceableCollection) and: [s size between: 1 and: Lesson maxSections]) ifFalse: [^LearnError signal: 'lesson: bad sections'].
    ^(s collect: [:x | | h t |
      (x isKindOf: Dictionary) ifFalse: [^LearnError signal: 'lesson: bad section'].
      h := x at: 'heading' ifAbsent: [nil]. t := x at: 'text' ifAbsent: [nil].
      ((h isString and: [h size between: 1 and: 200]) and: [t isString and: [t size between: 1 and: Lesson maxText]]) ifFalse: [^LearnError signal: 'lesson: bad section'].
      {h. t}]) asArray
  ]
  isTrueEquality: c [
    | e |
    c isString ifFalse: [^false].
    e := [Cas parse: c] on: CasError do: [:x | ^false].
    e isEquation ifFalse: [^false].
    ^[Cas equivalent: e left to: e right] on: CasError do: [:x | false]
  ]
]

Object subclass: Quiz [
  | items |
  Quiz class >> size [ ^5 ]
  "the items that measure best: predicted success closest to one half, one per notion, drawn from
   seed; among notions started, ready, or of the learner's level"
  Quiz class >> for: aLearner graph: aGraph seed: aSeed [
    | candidates r |
    candidates := (aGraph notions select: [:n |
      (ExerciseGenerator forNotion: n id) notEmpty and: [
        (aLearner model masteryOf: n id) notNil or: [n level == aLearner level
          or: [(aGraph prerequisitesOf: n id) allSatisfy: [:p | aLearner model isMastered: p id]]]]]) asArray.
    candidates := candidates asSortedCollection: [:a :b | | ua ub |
      ua := ((self successOf: a for: aLearner) - 0.5) abs. ub := ((self successOf: b for: aLearner) - 0.5) abs.
      ua < ub or: [ua = ub and: [a id <= b id]]].
    r := LearnRandom seed: aSeed stream: 'quiz'.
    ^self new setItems: ((candidates asArray copyFrom: 1 to: (candidates size min: self size)) collect: [:n | | gs |
      gs := ExerciseGenerator forNotion: n id.
      (gs at: (r between: 1 and: gs size)) itemFor: (r between: 0 and: 1000000)])
  ]
  Quiz class >> successOf: aNotion for: aLearner [
    | m |
    m := aLearner model masteryOf: aNotion id.
    ^m isNil ifTrue: [(Mastery notion: aNotion id) predictedSuccess] ifFalse: [m predictedSuccess]
  ]
  setItems: anArray [ items := anArray ]
  items [ ^items ]
  "grade out of 20 of answers (one per item)"
  grade: answers [
    | right |
    answers size = items size ifFalse: [^LearnError signal: 'learn: one answer per question'].
    right := (1 to: items size) inject: 0 into: [:a :i | ((items at: i) correct: (answers at: i)) isCorrect ifTrue: [a + 1] ifFalse: [a]].
    ^(right * 20 / items size) rounded
  ]
]

"a question of an exam: its item and its points"
Object subclass: ExamQuestion [
  | item points |
  ExamQuestion class >> item: i points: p [ ^self new setItem: i points: p ]
  setItem: i points: p [ item := i. points := p ]
  item [ ^item ]
  points [ ^points ]
  "the rubric: full points for a right answer, half for the right value in another form"
  pointsFor: anAnswer [
    | v |
    v := [item correct: anAnswer] on: Error do: [:e | ^0].
    v isCorrect ifTrue: [^points].
    v verdict == #wrongForm ifTrue: [^points / 2].
    ^0
  ]
]

Object subclass: Exam [
  | format level exercises seed |
  Exam class >> formats [ ^#(#brevet #bac #licence) ]
  "{title. duration in minutes. points per question}"
  Exam class >> formatData: f [
    f == #brevet ifTrue: [^#('Épreuve de mathématiques, format brevet' 60 2)].
    f == #bac ifTrue: [^#('Épreuve de mathématiques, format baccalauréat' 120 3)].
    ^#('Partiel de mathématiques, format licence' 120 4)
  ]
  "exercises over the notions of a level that have generators: one exercise per domain, three questions each"
  Exam class >> format: f level: aLevel graph: aGraph seed: aSeed [
    | r byDomain ex pts |
    (self formats includes: f) ifFalse: [^LearnError signal: 'learn: unknown exam format'].
    r := LearnRandom seed: aSeed stream: 'exam'.
    pts := (self formatData: f) at: 3.
    byDomain := Dictionary new.
    (aGraph atLevel: aLevel) do: [:n | (ExerciseGenerator forNotion: n id) isEmpty ifFalse: [(byDomain at: n domain ifAbsentPut: [OrderedCollection new]) add: n]].
    byDomain isEmpty ifTrue: [^LearnError signal: 'learn: no exercise at this level'].
    ex := (byDomain keys asArray sort: [:a :b | a <= b]) collect: [:d | | ns |
      ns := byDomain at: d.
      {d. (1 to: 3) collect: [:k | | n gs |
        n := ns at: (r between: 1 and: ns size).
        gs := ExerciseGenerator forNotion: n id.
        ExamQuestion item: ((gs at: (r between: 1 and: gs size)) itemFor: (r between: 0 and: 1000000)) points: pts]}].
    ^self new setFormat: f level: aLevel exercises: ex seed: aSeed
  ]
  setFormat: f level: l exercises: e seed: s [ format := f. level := l. exercises := e. seed := s ]
  format [ ^format ]
  level [ ^level ]
  seed [ ^seed ]
  "{domain. questions}"
  exercises [ ^exercises ]
  questions [ ^exercises inject: OrderedCollection new into: [:a :e | a addAll: e last; yourself] ]
  total [ ^self questions inject: 0 into: [:a :q | a + q points] ]
  title [ ^(Exam formatData: format) first ]
  duration [ ^(Exam formatData: format) at: 2 ]
  "the answer key: {question number. expected answer. points}"
  answerKey [ | i | i := 0. ^(self questions collect: [:q | i := i + 1. {i. q item answer. q points}]) asArray ]
  "every answer of the key computed again, independently of its generator: question numbers that do not agree"
  recompute [
    | bad i |
    bad := OrderedCollection new. i := 0.
    self questions do: [:q | | it ok |
      i := i + 1. it := q item.
      ok := [self recomputed: it agreesWith: it answer] on: Error do: [:e | false].
      ok ifFalse: [bad add: i]].
    ^bad asArray
  ]
  "the key's answer equals the value of the task (or the solution of its equation), and the item accepts it"
  recomputed: anItem agreesWith: anAnswer [
    | t |
    t := Cas parse: anItem task.
    t isEquation
      ifTrue: [| a |
        a := (anAnswer includes: $=) ifTrue: [Cas parse: anAnswer] ifFalse: [CasEquation left: (Cas parse: (Cas unknownOf: t)) right: (Cas parse: anAnswer)].
        (Cas solve: t) = (Cas solve: a) ifFalse: [^false]]
      ifFalse: [(Cas equivalent: t to: anAnswer) ifFalse: [^false]].
    ^(anItem correct: anAnswer) isCorrect
  ]
  "points of answers (one per question), with the rubric"
  grade: answers [
    | qs |
    qs := self questions.
    answers size = qs size ifFalse: [^LearnError signal: 'learn: one answer per question'].
    ^(1 to: qs size) inject: 0 into: [:a :i | a + ((qs at: i) pointsFor: (answers at: i))]
  ]
  "grade out of 20"
  gradeOutOf20: answers [ ^((self grade: answers) * 20 / self total) rounded ]
  "a written answer graded by the model against the rubric: {points. justification lines}. The points
   are bounded by the question's; the final result of the writing is checked by the code, and a wrong
   one keeps at most half the points (the method)"
  gradeWritten: aText question: n client: aClient [
    | q req v pts just final |
    q := self questions at: n.
    aClient isNil ifTrue: [^nil].
    req := LlmRequest
      system: 'Tu corriges une copie selon un barème. Réponds uniquement par un objet JSON : {"points": nombre, "justification": ["une ligne par critère"]}.'
      prompt: 'Question (' , q points printString , ' points) : ' , q item statement , (String with: Character lf) , 'Barème : méthode la moitié des points, résultat exact l''autre moitié.' , (String with: Character lf) , 'Copie : ' , aText
      model: nil maxChars: 3000.
    v := [Json parse: (Explanation jsonPartOf: (aClient ask: req) text)] on: LlmError, JsonError do: [:e | ^nil].
    (v isKindOf: Dictionary) ifFalse: [^nil].
    pts := v at: 'points' ifAbsent: [nil].
    just := v at: 'justification' ifAbsent: [nil].
    ((pts isNumber and: [pts between: 0 and: q points]) and: [(just isKindOf: SequenceableCollection) and: [(just size between: 1 and: 10) and: [just allSatisfy: [:l | l isString and: [l size <= 300]]]]]) ifFalse: [^nil].
    final := self finalResultOf: aText.
    ((final isNil or: [((q item correct: final) isCorrect) not]) and: [pts > (q points / 2)]) ifTrue: [pts := q points / 2].
    ^{pts. just asArray}
  ]
  finalResultOf: aText [ ^SolutionGuard finalResultOf: aText ]
  "lines of the subject (French)"
  lines [
    | out i |
    out := OrderedCollection new.
    out add: self title , ' — ' , level asString , ' — ' , self duration printString , ' min — ' , self total printString , ' points'.
    i := 0.
    exercises doWithIndex: [:e :k |
      out add: ''.
      out add: 'Exercice ' , k printString.
      e last do: [:q | i := i + 1. out add: '  ' , i printString , '. (' , q points printString , ' pt) ' , q item statement]].
    ^out asArray
  ]
]

Object subclass: ItemStats [
  | byKind |
  ItemStats class >> minAttempts [ ^20 ]
  "statistics of the attempts of learners, per kind of exercise"
  ItemStats class >> of: learners [ ^self new setLearners: learners ]
  setLearners: learners [
    | scores median ordered |
    byKind := Dictionary new.
    scores := Dictionary new.
    learners do: [:l | scores at: l id put: (l attempts isEmpty ifTrue: [0] ifFalse: [(l attempts count: [:a | a verdict == #correct]) / l attempts size])].
    ordered := (learners collect: [:l | scores at: l id]) asArray sort.
    "the upper median: the better half is at least it"
    median := ordered isEmpty ifTrue: [0] ifFalse: [ordered at: ordered size // 2 + 1].
    learners do: [:l | | better |
      better := (scores at: l id) >= median.
      l attempts do: [:a | | e p |
        e := byKind at: a kind ifAbsentPut: [Dictionary new at: #n put: 0; at: #ok put: 0; at: #nb put: 0; at: #okb put: 0; at: #nw put: 0; at: #okw put: 0;
          at: #levels put: Dictionary new; at: #misconceptions put: Dictionary new; at: #reports put: 0; yourself].
        self bump: e key: #n. a verdict == #correct ifTrue: [self bump: e key: #ok].
        better ifTrue: [self bump: e key: #nb. a verdict == #correct ifTrue: [self bump: e key: #okb]]
          ifFalse: [self bump: e key: #nw. a verdict == #correct ifTrue: [self bump: e key: #okw]].
        p := (e at: #levels) at: l level ifAbsentPut: [{0. 0}].
        p at: 1 put: p first + 1. a verdict == #correct ifTrue: [p at: 2 put: p last + 1].
        a misconception isNil ifFalse: [(e at: #misconceptions) at: a misconception put: ((e at: #misconceptions) at: a misconception ifAbsent: [0]) + 1]]]
  ]
  bump: e key: k [ e at: k put: (e at: k) + 1 ]
  kinds [ ^byKind keys asArray sort: [:a :b | a <= b] ]
  entry: aKind [ ^byKind at: aKind ifAbsent: [LearnError signal: 'learn: no statistics for ' , aKind printString] ]
  attemptsOf: aKind [ ^(self entry: aKind) at: #n ]
  successOf: aKind [ | e | e := self entry: aKind. ^(e at: #n) = 0 ifTrue: [0] ifFalse: [(e at: #ok) / (e at: #n)] ]
  "success of the better half minus the weaker half"
  discriminationOf: aKind [
    | e sb sw |
    e := self entry: aKind.
    sb := (e at: #nb) = 0 ifTrue: [0] ifFalse: [(e at: #okb) / (e at: #nb)].
    sw := (e at: #nw) = 0 ifTrue: [0] ifFalse: [(e at: #okw) / (e at: #nw)].
    ^sb - sw
  ]
  misconceptionsOf: aKind [ ^(self entry: aKind) at: #misconceptions ]
  successByLevelOf: aKind [ ^(self entry: aKind) at: #levels ]
  noteReport: aKind [ | e | e := byKind at: aKind ifAbsent: [^self]. self bump: e key: #reports ]
  "#tooEasy #tooHard #notDiscriminating #reported, or nil"
  flagOf: aKind [
    | e s |
    e := self entry: aKind.
    (e at: #reports) > 0 ifTrue: [^#reported].
    (e at: #n) < ItemStats minAttempts ifTrue: [^nil].
    s := self successOf: aKind.
    s > (95/100) ifTrue: [^#tooEasy].
    s < (1/10) ifTrue: [^#tooHard].
    (self discriminationOf: aKind) < (5/100) ifTrue: [^#notDiscriminating].
    ^nil
  ]
  flagged [ ^(self kinds select: [:k | (self flagOf: k) notNil]) asArray ]
]

Object subclass: ContentReport [
  | kind seed notion text day learnerId |
  ContentReport class >> item: anItem text: aString learner: anId day: n [ ^self new setKind: anItem kind seed: anItem seed notion: anItem notion text: aString learner: anId day: n ]
  ContentReport class >> lesson: aLesson text: aString learner: anId day: n [ ^self new setKind: #lesson seed: nil notion: aLesson notion text: aString learner: anId day: n ]
  setKind: k seed: s notion: n text: t learner: l day: d [
    (t isString and: [t size <= 500]) ifFalse: [^LearnError signal: 'learn: bad report'].
    kind := k. seed := s. notion := n. text := t. learnerId := l. day := d
  ]
  kind [ ^kind ]
  seed [ ^seed ]
  notion [ ^notion ]
  text [ ^text ]
  day [ ^day ]
  learnerId [ ^learnerId ]
  printOn: aStream [ aStream nextPutAll: 'ContentReport('; nextPutAll: kind; nextPut: $) ]
]

"reports, in memory or kept in the learner store's database (key #reports)"
Object subclass: ReportBox [
  | reports db |
  ReportBox class >> new [ ^self basicNew setDb: nil ]
  ReportBox class >> on: anObjectDB [ ^self basicNew setDb: anObjectDB ]
  setDb: anObjectDB [
    db := anObjectDB. reports := OrderedCollection new.
    db isNil ifFalse: [db transaction: [(db includesKey: #reports) ifFalse: [db at: #reports put: OrderedCollection new]]]
  ]
  add: aReport [
    db isNil ifTrue: [reports size >= 10000 ifTrue: [reports removeFirst]. ^reports add: aReport].
    db transaction: [(db at: #reports) add: aReport].
    ^aReport
  ]
  reports [ ^db isNil ifTrue: [reports asArray] ifFalse: [(db at: #reports) asArray] ]
  reportsOf: aKind [ ^self reports select: [:r | r kind == aKind] ]
]

"requires: Array Cas CasError Character Dictionary Error ExerciseGenerator Explanation Json JsonError LearnError LearnRandom LlmError
  CasEquation LlmRequest Mastery Object OrderedCollection SequenceableCollection SolutionGuard String"
