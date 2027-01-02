"Apprendre (epic #753), step 6: the virtual teacher.
 - TutorPersona: one teacher per subject with a style (the mathematician who asks why, the physicist
   who starts from an experiment, the chemist of the laboratory, the historian who tells and compares
   sources), invented first names, and the colours of a portrait.
 - TutorPortrait: the portrait as a vector scene, drawn from the persona, with an expression
   (#attentive #happy #puzzled). It imitates no real person.
 - SolutionGuard: does a text give away the answer of an item? Every run of mathematical writing in
   the text (and each side of its equalities) is judged by Item>>correct:; a fragment that would be
   accepted as the answer, and is not already written in the statement, gives it away.
 - TutorDialogue: a Socratic dialogue on one item. The learner answers, asks for a hint (three graded
   hints), asks for the solution, says they are stuck, or asks a question. The solution is given only
   after a real attempt (a readable answer); before that the teacher refuses kindly and gives a hint.
   Any text from the language model goes through the guard before an attempt; a text that gives the
   answer away is dropped for the built-in one. After the solution, a close exercise is proposed.
 - Tutor: the persona, the learner and the model; it opens dialogues. Its memory is the learner's
   (the last misconception seen, the tastes), and the model only ever gets a summary of the profile.
   No guilt mechanics: the welcome does not depend on how long the learner was away; praise is given
   for a right answer only; after three wrong answers in a row, or words of discouragement, the
   teacher lightens (a pause, or an easier exercise). When unsure, the teacher says so."

Object subclass: TutorPersona [
  | subject name style hair skin accent |
  TutorPersona class >> all [
    ^{self subject: #maths name: 'Claire' style: #socratic hair: 16r3B2A20 skin: 16rF1C8A5 accent: 16r1F5FBF.
      self subject: #physics name: 'Paul' style: #experimental hair: 16r7A7A7A skin: 16rE0B08A accent: 16rC0602A.
      self subject: #chemistry name: 'Inès' style: #laboratory hair: 16r1A1A1A skin: 16rC08A60 accent: 16r2A9A5A.
      self subject: #history name: 'Marc' style: #narrative hair: 16r8A5A2A skin: 16rF0D0B0 accent: 16r8A3A8A}
  ]
  TutorPersona class >> subject: s name: n style: st hair: h skin: k accent: a [ ^self new setSubject: s name: n style: st hair: h skin: k accent: a ]
  TutorPersona class >> forSubject: aSymbol [ ^self all detect: [:p | p subject == aSymbol] ifNone: [LearnError signal: 'learn: no teacher for ' , aSymbol printString] ]
  setSubject: s name: n style: st hair: h skin: k accent: a [ subject := s. name := n. style := st. hair := h. skin := k. accent := a ]
  subject [ ^subject ]
  name [ ^name ]
  style [ ^style ]
  hair [ ^hair ]
  skin [ ^skin ]
  accent [ ^accent ]
  "how the teacher speaks, for the model (French)"
  styleText [
    style == #socratic ifTrue: [^'Tu es une mathématicienne rigoureuse et chaleureuse : tu demandes « pourquoi ? » et tu fais justifier chaque étape.'].
    style == #experimental ifTrue: [^'Tu es un physicien qui part toujours d''une expérience ou d''une observation avant la formule.'].
    style == #laboratory ifTrue: [^'Tu es une chimiste de laboratoire, précise sur les unités et la sécurité.'].
    ^'Tu es un historien qui raconte, situe dans le temps et confronte les sources.'
  ]
]

Object subclass: TutorPortrait [
  TutorPortrait class >> expressions [ ^#(#attentive #happy #puzzled) ]
  TutorPortrait class >> scene: aPersona expression: anExpression [
    | s ink brow |
    (self expressions includes: anExpression) ifFalse: [^LearnError signal: 'learn: unknown expression'].
    ink := 16r202020.
    s := VecScene width: 60 height: 70.
    s background: 16rF4F1EA.
    "shoulders in the accent colour, neck, face, hair"
    s add: (VecPolyline points: #(8 70 14 56 46 56 52 70) closed: true) style: (VecStyle stroke: ink width: 1 fill: aPersona accent).
    s add: (VecRect x: 26 y: 46 width: 8 height: 10) style: (VecStyle fill: aPersona skin).
    s add: (VecCircle cx: 30 cy: 30 r: 18) style: (VecStyle stroke: ink width: 1 fill: aPersona skin).
    s add: (VecPolyline points: #(12 28 14 16 22 10 30 8 38 10 46 16 48 28 42 18 30 15 18 18) closed: true) style: (VecStyle stroke: ink width: 1 fill: aPersona hair).
    "eyes"
    s add: (VecCircle cx: 23 cy: 30 r: 1.8) style: (VecStyle fill: ink).
    s add: (VecCircle cx: 37 cy: 30 r: 1.8) style: (VecStyle fill: ink).
    "eyebrows: raised when puzzled, one tilted"
    brow := anExpression == #puzzled ifTrue: [#(19 24 27 22 33 25 41 23)] ifFalse: [#(19 25 27 25 33 25 41 25)].
    s add: (VecLine x1: (brow at: 1) y1: (brow at: 2) x2: (brow at: 3) y2: (brow at: 4)) style: (VecStyle stroke: ink width: 1.2).
    s add: (VecLine x1: (brow at: 5) y1: (brow at: 6) x2: (brow at: 7) y2: (brow at: 8)) style: (VecStyle stroke: ink width: 1.2).
    "mouth"
    anExpression == #happy ifTrue: [s add: (VecPolyline points: #(23 38 26 41 30 42 34 41 37 38) closed: false) style: (VecStyle stroke: ink width: 1.4)].
    anExpression == #attentive ifTrue: [s add: (VecLine x1: 25 y1: 39 x2: 35 y2: 39) style: (VecStyle stroke: ink width: 1.4)].
    anExpression == #puzzled ifTrue: [s add: (VecPolyline points: #(25 40 29 38 32 40 35 39) closed: false) style: (VecStyle stroke: ink width: 1.4)].
    ^s
  ]
]

Object subclass: SolutionGuard [
  SolutionGuard class >> mathChars [ ^'0123456789+-−×*/÷^²³√()[].,=' ]
  "a token of mathematical writing: made of math characters, or a single letter (a variable)"
  SolutionGuard class >> isMathToken: t [
    t isEmpty ifTrue: [^false].
    (t size = 1 and: [t first isLetter]) ifTrue: [^true].
    ^t allSatisfy: [:c | (self mathChars includes: c) or: [c isDigit or: [(c isLetter and: [t anySatisfy: [:d | d isDigit or: [self mathChars includes: d]]]) ]]]
  ]
  "the runs of consecutive math tokens of a text, as arrays of tokens"
  SolutionGuard class >> tokenRunsOf: aString [
    | tokens runs out |
    tokens := (self split: aString on: [:c | c isSeparator or: [';:!?"''' includes: c]]) collect: [:t | self trim: t].
    runs := OrderedCollection new.
    out := OrderedCollection new.
    tokens do: [:t | (self isMathToken: t) ifTrue: [out add: t] ifFalse: [out isEmpty ifFalse: [runs add: out asArray. out := OrderedCollection new]]].
    out isEmpty ifFalse: [runs add: out asArray].
    ^runs asArray
  ]
  SolutionGuard class >> join: tokens [ ^tokens inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , ' ' , b]] ]
  "the last run of mathematical writing of a text, after its last equal sign; nil without one"
  SolutionGuard class >> finalResultOf: aString [
    | runs sides |
    runs := self tokenRunsOf: aString.
    runs isEmpty ifTrue: [^nil].
    sides := self split: (self join: runs last) on: [:c | c = $=].
    ^sides isEmpty ifTrue: [nil] ifFalse: [sides last]
  ]
  "the runs of math tokens of a text, with their sub-runs (at most 9 tokens), and each side of their equalities"
  SolutionGuard class >> fragmentsOf: aString [
    | out |
    out := OrderedCollection new.
    (self tokenRunsOf: aString) do: [:r |
      1 to: r size do: [:i | i to: (r size min: i + 8) do: [:j | | f |
        f := self join: (r copyFrom: i to: j).
        out add: f.
        (f includes: $=) ifTrue: [(self split: f on: [:c | c = $=]) do: [:side | out add: side]]]]].
    ^out asArray
  ]
  "the non-empty pieces of aString between characters for which aBlock is true"
  SolutionGuard class >> split: aString on: aBlock [
    | out cur |
    out := OrderedCollection new. cur := WriteStream on: String new.
    aString do: [:c | (aBlock value: c)
      ifTrue: [cur contents isEmpty ifFalse: [out add: cur contents]. cur := WriteStream on: String new]
      ifFalse: [cur nextPut: c]].
    cur contents isEmpty ifFalse: [out add: cur contents].
    ^out asArray
  ]
  "a trailing full stop or comma is punctuation, not a decimal point"
  SolutionGuard class >> trim: t [
    | e |
    e := t size.
    [e > 0 and: [(t at: e) = $. or: [(t at: e) = $,]]] whileTrue: [e := e - 1].
    ^t copyFrom: 1 to: e
  ]
  SolutionGuard class >> text: aString reveals: anItem [
    | stated |
    stated := anItem statement.
    (self fragmentsOf: aString) do: [:f | | v |
      ((stated includesSubstring: f) or: [(f allSatisfy: [:c | c isSeparator]) or: [f isEmpty]]) ifFalse: [
        v := [anItem correct: f] on: Error do: [:e | nil].
        (v notNil and: [v isCorrect]) ifTrue: [^true]]].
    ^false
  ]
]

Object subclass: TutorTurn [
  | speaker kind text item |
  TutorTurn class >> speaker: s kind: k text: t item: i [ ^self new setSpeaker: s kind: k text: t item: i ]
  setSpeaker: s kind: k text: t item: i [ speaker := s. kind := k. text := t. item := i ]
  "the exercise in play when it was said"
  item [ ^item ]
  "#tutor or #learner"
  speaker [ ^speaker ]
  "tutor turns: #greeting #memory #question #feedback #hint #refusal #solution #praise #lighten #reply #close;
   learner turns: #attempt #hint #solution #stuck #easier #question"
  kind [ ^kind ]
  text [ ^text ]
  isTutor [ ^speaker == #tutor ]
  printOn: aStream [ aStream nextPutAll: speaker; nextPut: $/; nextPutAll: kind; nextPutAll: ': '; nextPutAll: text ]
]

Object subclass: TutorDialogue [
  | tutor item attempts hints transcript solutionGiven wrongStreak expression rejected |
  TutorDialogue class >> tutor: aTutor item: anItem [ ^self new setTutor: aTutor item: anItem ]
  setTutor: aTutor item: anItem [
    tutor := aTutor. transcript := OrderedCollection new. rejected := OrderedCollection new.
    self startItem: anItem
  ]
  startItem: anItem [ item := anItem. attempts := OrderedCollection new. hints := 0. solutionGiven := false. wrongStreak := 0. expression := #attentive ]
  tutor [ ^tutor ]
  item [ ^item ]
  transcript [ ^transcript asArray ]
  attempts [ ^attempts asArray ]
  hintsGiven [ ^hints ]
  solutionGiven [ ^solutionGiven ]
  expression [ ^expression ]
  "texts of the model dropped by the guard"
  rejected [ ^rejected asArray ]
  hasAttempted [ ^attempts notEmpty ]
  t: aKey [ ^I18n text: aKey ]
  t: aKey with: assocs [ ^I18n text: aKey arguments: assocs ]
  tutorSays: aString kind: aKind [ transcript add: (TutorTurn speaker: #tutor kind: aKind text: aString item: item). ^aString ]
  "greeting, memory, then the question"
  open [
    tutor welcomeLines do: [:pair | self tutorSays: pair last kind: pair first].
    self tutorSays: item statement kind: #question.
    ^self transcript
  ]
  "what the learner means"
  classify: aString [
    | s v |
    s := aString asLowercase.
    (#('plus simple' 'plus facile' 'easier') anySatisfy: [:w | s includesSubstring: w]) ifTrue: [^#easier].
    (#('indice' 'aide' 'hint' 'help' 'je ne sais pas' 'sais pas' 'coincé' 'bloqué') anySatisfy: [:w | s includesSubstring: w]) ifTrue: [^#hint].
    (#('solution' 'corrigé' 'donne la réponse' 'donne-moi la réponse' 'la réponse') anySatisfy: [:w | s includesSubstring: w]) ifTrue: [^#solution].
    (#('marre' 'trop dur' 'abandonne' 'fatigué' 'fatiguée' 'nul' 'découragé' 'découragée') anySatisfy: [:w | s includesSubstring: w]) ifTrue: [^#stuck].
    v := [item correct: aString] on: Error do: [:e | nil].
    (v notNil and: [v verdict ~~ #unreadable]) ifTrue: [^#attempt].
    ^#question
  ]
  "the learner speaks; answers the teacher's new turns"
  say: aString [
    | kind n |
    (aString isString and: [aString size between: 1 and: 1000]) ifFalse: [^LearnError signal: 'learn: bad message'].
    kind := self classify: aString.
    transcript add: (TutorTurn speaker: #learner kind: kind text: aString item: item).
    n := transcript size.
    kind == #attempt ifTrue: [self attempt: aString].
    kind == #hint ifTrue: [self giveHint].
    kind == #solution ifTrue: [self giveSolution].
    kind == #stuck ifTrue: [self lighten].
    kind == #easier ifTrue: [self easier].
    kind == #question ifTrue: [self reply: aString].
    ^(transcript copyFrom: n + 1 to: transcript size) asArray
  ]
  attempt: aString [
    | v |
    v := item correct: aString.
    attempts add: aString.
    v isCorrect ifTrue: [
      wrongStreak := 0. expression := #happy.
      self tutorSays: (self t: #'learn.tutor.praise' with: {#why -> (hints = 0 ifTrue: [self t: #'learn.tutor.firstTry'] ifFalse: [self t: #'learn.tutor.withHints' with: {#n -> hints}])}) kind: #praise.
      ^self proposeClose].
    wrongStreak := wrongStreak + 1. expression := #puzzled.
    v verdict == #wrongForm
      ifTrue: [self tutorSays: (self t: #'learn.tutor.wrongForm' with: {#form -> (self t: v detail)}) kind: #feedback]
      ifFalse: [
        self tutorSays: (self t: #'learn.tutor.notYetRight') kind: #feedback.
        v misconception isNil ifFalse: [| n |
          n := tutor graph notionOfMisconception: v misconception.
          self tutorSays: (self t: #'learn.tutor.trap' with: {#text -> (n describeMisconception: v misconception)}) kind: #feedback]].
    wrongStreak >= 3 ifTrue: [^self lighten].
    self tutorSays: (self t: #'learn.tutor.offer') kind: #feedback
  ]
  "the next of the three hints"
  giveHint [
    hints >= 3 ifTrue: [^self tutorSays: (self t: #'learn.tutor.noMoreHints') kind: #hint].
    hints := hints + 1.
    ^self tutorSays: (self hintText: hints) kind: #hint
  ]
  hintText: level [
    | n |
    n := tutor graph at: item notion.
    level = 1 ifTrue: [^self t: #'learn.tutor.hint1' with: {#rule -> (n objectives isEmpty ifTrue: [n name] ifFalse: [n objectives first])}].
    level = 2 ifTrue: [^self t: #'learn.tutor.hint2' with: {#trap -> (n misconceptions isEmpty ifTrue: [n name] ifFalse: [n misconceptions first last])}].
    ^(self firstStep) ifNil: [self t: #'learn.tutor.hint3' with: {#task -> item task}] ifNotNil: [:s | self t: #'learn.tutor.hint3step' with: {#step -> s}]
  ]
  "the first calculation of a checked explanation, if it does not give the answer away"
  firstStep [
    | ex c |
    tutor client isNil ifTrue: [^nil].
    ex := (Explainer client: tutor client graph: tutor graph) explain: item response: nil.
    ex source isNil ifTrue: [^nil].
    c := ex calculations detect: [:x | (SolutionGuard text: x reveals: item) not] ifNone: [nil].
    ^c
  ]
  "only after a real attempt; before, a kind refusal and a hint"
  giveSolution [
    | ex |
    self hasAttempted ifFalse: [
      self tutorSays: (self t: #'learn.tutor.afterAnAttempt') kind: #refusal.
      ^self giveHint].
    ex := (Explainer client: tutor client graph: tutor graph) explain: item response: attempts last.
    solutionGiven := true. expression := #attentive.
    ex lines do: [:l | self tutorSays: l kind: #solution].
    ex source isNil ifFalse: [self tutorSays: (self t: #'learn.tutor.answerIs' with: {#answer -> item answer}) kind: #solution].
    self proposeClose
  ]
  "the generator of a kind, whatever its subject (an assignment may be in physics, chemistry or history)"
  generatorForKind: k [
    {ExerciseGenerator. PhysicsGenerator. ChemGenerator. HistoryGenerator} do: [:c | c all do: [:g | g kind == k ifTrue: [^g]]].
    ^LearnError signal: 'learn: no exercise of kind ' , k printString
  ]
  "an exercise of the same kind, to do again"
  proposeClose [
    | next |
    next := (self generatorForKind: item kind) itemFor: (item seed + 1) \\ 4294967296.
    self startItem: next.
    self tutorSays: (self t: #'learn.tutor.close') kind: #close.
    ^self tutorSays: next statement kind: #question
  ]
  "no guilt: a pause or an easier exercise"
  lighten [
    wrongStreak := 0. expression := #attentive.
    ^self tutorSays: (self t: #'learn.tutor.lighten') kind: #lighten
  ]
  "an exercise of a prerequisite notion when there is one with exercises, else the same kind again"
  easier [
    | pre g |
    pre := (tutor graph at: item notion) prerequisites.
    g := nil.
    pre do: [:p | | gs | g isNil ifTrue: [gs := ExerciseGenerator forNotion: p. gs isEmpty ifFalse: [g := gs first]]].
    g isNil ifTrue: [g := self generatorForKind: item kind].
    self startItem: (g itemFor: item seed).
    self tutorSays: (self t: #'learn.tutor.easier') kind: #close.
    ^self tutorSays: item statement kind: #question
  ]
  "a free question: the model answers in the teacher's voice; before an attempt, a reply that gives the
   answer away is dropped; a low confidence is said"
  reply: aString [
    | r |
    r := tutor replyTo: aString about: item.
    r isNil ifTrue: [^self tutorSays: (self t: #'learn.tutor.noModel') kind: #reply].
    "never a dangerous real manipulation (ChemSafety, 99-learnchemistry.st)"
    (ChemSafety isSafe: r first) ifFalse: [
      rejected add: r first.
      ^self tutorSays: (self t: #'learn.tutor.safety') kind: #reply].
    (solutionGiven not and: [SolutionGuard text: r first reveals: item]) ifTrue: [
      rejected add: r first.
      ^self tutorSays: (self t: #'learn.tutor.keepSearching') kind: #reply].
    ^self tutorSays: (r last == #low ifTrue: [(self t: #'learn.tutor.unsure') , r first] ifFalse: [r first]) kind: #reply
  ]
  "the teacher's face for the current expression"
  portrait [ ^TutorPortrait scene: tutor persona expression: expression ]
]

Object subclass: Tutor [
  | persona learner client graph access |
  Tutor class >> persona: p learner: l client: c graph: g [ ^self new setPersona: p learner: l client: c graph: g ]
  Tutor class >> forLearner: l client: c graph: g [ ^self persona: (TutorPersona forSubject: g subject) learner: l client: c graph: g ]
  setPersona: p learner: l client: c graph: g [ persona := p. learner := l. client := c. graph := g ]
  "the learner's presentation needs, told to the model"
  access [ ^access ifNil: [access := Accessibility new] ]
  access: anAccessibility [ access := anAccessibility ]
  persona [ ^persona ]
  learner [ ^learner ]
  client [ ^client ]
  graph [ ^graph ]
  dialogueOn: anItem [ ^TutorDialogue tutor: self item: anItem ]
  "{kind. text} pairs: hello, then what the teacher remembers (never how long the learner was away)"
  welcomeLines [
    | out last |
    out := OrderedCollection new.
    out add: {#greeting. I18n text: #'learn.tutor.hello' arguments: {#name -> learner name. #tutor -> persona name}}.
    last := self lastMisconception.
    last isNil ifFalse: [
      out add: {#memory. I18n text: #'learn.tutor.remember' arguments: {#text -> ((graph notionOfMisconception: last) describeMisconception: last)}}].
    learner tastes isEmpty ifFalse: [
      out add: {#memory. I18n text: #'learn.tutor.taste' arguments: {#taste -> learner tastes first asString}}].
    ^out asArray
  ]
  lastMisconception [
    | best day |
    learner model misconceptions keysAndValuesDo: [:m :d |
      ((graph notionOfMisconception: m) notNil and: [day isNil or: [d > day or: [d = day and: [m < best]]]]) ifTrue: [best := m. day := d]].
    ^best
  ]
  "a summary of the profile for the model: never the raw history"
  profileSummary [
    | s fragile |
    s := WriteStream on: String new.
    s nextPutAll: 'Élève : niveau '; nextPutAll: learner level asString; nextPutAll: ', public '; nextPutAll: learner audience asString; nextPutAll: '.'.
    learner tastes isEmpty ifFalse: [s nextPutAll: ' Goûts : '. learner tastes do: [:t | s nextPutAll: t asString] separatedBy: [s nextPutAll: ', ']. s nextPutAll: '.'].
    "the profile in words (99-learnaudience.st): register, tone, examples, accessibility"
    s space; nextPutAll: (AudienceProfile for: learner access: self access) summary.
    fragile := learner model startedNotions select: [:id | learner model isFragile: id].
    fragile isEmpty ifFalse: [s nextPutAll: ' Notions fragiles : '. fragile do: [:id | s nextPutAll: (graph at: id) name] separatedBy: [s nextPutAll: ', ']. s nextPutAll: '.'].
    ^s contents
  ]
  "{text. #high or #low}, or nil without a checked reply"
  replyTo: aQuestion about: anItem [
    | req v text conf |
    client isNil ifTrue: [^nil].
    req := LlmRequest
      system: persona styleText , ' Tu aides un élève sans jamais donner la réponse de l''exercice : tu poses des questions et tu donnes des pistes. '
        , 'Réponds uniquement par un objet JSON : {"reply": "deux ou trois phrases", "confidence": "high" ou "low"}. Dis "low" si tu n''es pas sûr.'
      prompt: self profileSummary , (String with: Character lf) , 'Exercice : ' , anItem statement , (String with: Character lf) , 'Question de l''élève : ' , aQuestion
      model: nil maxChars: 2000.
    v := [Json parse: (Explanation jsonPartOf: (client ask: req) text)] on: LlmError, JsonError do: [:e | ^nil].
    (v isKindOf: Dictionary) ifFalse: [^nil].
    text := v at: 'reply' ifAbsent: [nil].
    conf := v at: 'confidence' ifAbsent: ['low'].
    (text isString and: [text size between: 1 and: Explanation maxText]) ifFalse: [^nil].
    ^{text. conf = 'high' ifTrue: [#high] ifFalse: [#low]}
  ]
]

"the teacher's words"
LearnTexts class extend [
  tutorEntries [
    ^#(#(#'learn.tutor.hello' 'Hello {name}, I am {tutor}.' 'Bonjour {name}, je suis {tutor}.')
       #(#'learn.tutor.remember' 'Last time we worked on this: {text}.' 'La dernière fois, on a travaillé sur ceci : {text}.')
       #(#'learn.tutor.taste' 'You told me you like {taste}: I will use it in my examples.' 'Tu m''as dit aimer {taste} : je m''en servirai dans mes exemples.')
       #(#'learn.tutor.praise' 'Right! {why}' 'Exact ! {why}')
       #(#'learn.tutor.firstTry' 'First time, without a hint.' 'Du premier coup, sans indice.')
       #(#'learn.tutor.withHints' 'You used {n} hint(s), and you found it.' 'Tu as utilisé {n} indice(s), et tu as trouvé.')
       #(#'learn.tutor.notYetRight' 'Not yet.' 'Pas encore.')
       #(#'learn.tutor.wrongForm' 'The value is right, but the expected form is: {form}.' 'La valeur est juste, mais la forme attendue est : {form}.')
       #(#'learn.tutor.trap' 'I think this happened: {text}.' 'Il me semble que c''est ceci : {text}.')
       #(#'learn.tutor.offer' 'Try again, or write « hint ».' 'Essaie encore, ou écris « indice ».')
       #(#'learn.tutor.hint1' 'First hint: which rule do you need? {rule}.' 'Premier indice : de quelle règle as-tu besoin ? {rule}.')
       #(#'learn.tutor.hint2' 'Second hint: mind the classic trap: {trap}.' 'Deuxième indice : attention au piège classique : {trap}.')
       #(#'learn.tutor.hint3' 'Last hint: write the calculation {task} and go one step at a time.' 'Dernier indice : écris le calcul {task} et avance d''une étape à la fois.')
       #(#'learn.tutor.hint3step' 'Last hint: start with {step}.' 'Dernier indice : commence par {step}.')
       #(#'learn.tutor.noMoreHints' 'I have given you all my hints: make an attempt, even an incomplete one, and I will show you the solution.' 'Je t''ai donné tous mes indices : fais une tentative, même incomplète, et je te montrerai la solution.')
       #(#'learn.tutor.afterAnAttempt' 'I will give you the solution after an attempt: try, even if you are not sure. Here is a hint.' 'Je te donnerai la solution après une tentative : essaie, même si tu n''es pas sûr. Voici un indice.')
       #(#'learn.tutor.answerIs' 'So the answer is {answer}.' 'La réponse est donc {answer}.')
       #(#'learn.tutor.close' 'Now try this one, very close:' 'Essaie maintenant celui-ci, très proche :')
       #(#'learn.tutor.lighten' 'It is normal to get stuck here. We can take a break, or take an easier exercise: write « easier ».' 'C''est normal de bloquer ici. On peut faire une pause, ou prendre un exercice plus simple : écris « plus simple ».')
       #(#'learn.tutor.easier' 'Let us start with this one:' 'Commençons par celui-ci :')
       #(#'learn.tutor.noModel' 'I cannot answer freely right now; write « hint » for a hint, or give an answer.' 'Je ne peux pas répondre librement pour l''instant ; écris « indice » pour un indice, ou propose une réponse.')
       #(#'learn.tutor.keepSearching' 'Good question. Look for it yourself first: write « hint » if you need one.' 'Bonne question. Cherche d''abord par toi-même : écris « indice » si tu en as besoin.')
       #(#'learn.tutor.unsure' 'I am not certain: ' 'Je ne suis pas certain : '))
  ]
  installTutor [ self tutorEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)] ]
]

Eval [ LearnTexts installTutor ]

"requires: Accessibility AudienceProfile ChemGenerator ChemSafety HistoryGenerator PhysicsGenerator Array Character Dictionary Error ExerciseGenerator Explainer Explanation I18n Json JsonError LearnError LearnTexts LlmError
  LlmRequest Object OrderedCollection String VecCircle VecLine VecPolyline VecRect VecScene VecStyle WriteStream"
