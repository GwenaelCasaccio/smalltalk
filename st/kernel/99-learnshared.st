"Apprendre (epic #753), step 12: a lesson shared live through a replicated session.
In its own unit, since it loads on SharedModel, which the model package does not require."

"--- shared lessons (in the replica of a replicated session, 93-sharedworkspace.st)"
SharedModel subclass: SharedLessonModel [
  | title teacher question answers marks solution |
  SharedLessonModel class >> inputs [ ^#(#open: #show: #answer: #mark:as: #reveal: #refresh) ]
  SharedLessonModel class >> maxText [ ^2000 ]
  SharedLessonModel class >> maxAnswers [ ^200 ]
  answers [ ^answers ifNil: [answers := Dictionary new] ]
  marks [ ^marks ifNil: [marks := Dictionary new] ]
  title [ ^title ]
  teacher [ ^teacher ]
  question [ ^question ]
  solution [ ^solution ]
  text: s [ ^(s isKindOf: String) and: [s size between: 1 and: SharedLessonModel maxText] ]
  isTeacher [ ^teacher notNil and: [participant = teacher] ]
  "the first to open the lesson is its teacher"
  open: aTitle [
    (teacher isNil and: [self text: aTitle]) ifFalse: [^self].
    teacher := participant. title := aTitle.
    self publish: {#opened. aTitle. teacher}
  ]
  show: aQuestion [
    (self isTeacher and: [self text: aQuestion]) ifFalse: [^self].
    question := aQuestion. solution := nil. answers := Dictionary new. marks := Dictionary new.
    self publish: {#question. aQuestion}
  ]
  answer: aString [
    (question notNil and: [solution isNil and: [(self text: aString) and: [self isTeacher not]]]) ifFalse: [^self].
    ((self answers includesKey: participant) not and: [self answers size >= SharedLessonModel maxAnswers]) ifTrue: [^self].
    self answers at: participant put: aString.
    "the text too: only the teacher's side shows it before the solution"
    self publish: {#answered. participant. aString}
  ]
  mark: aParticipant as: aVerdict [
    (self isTeacher and: [(self answers includesKey: aParticipant) and: [#(#correct #wrong #wrongForm) includes: aVerdict]]) ifFalse: [^self].
    self marks at: aParticipant put: aVerdict.
    self publish: {#marked. aParticipant. aVerdict}
  ]
  reveal: aSolution [
    (self isTeacher and: [question notNil and: [self text: aSolution]]) ifFalse: [^self].
    solution := aSolution.
    self publish: {#solution. aSolution}
  ]
  "the whole state, for a participant who arrives"
  refresh [ self publish: {#state. title. question. self answers size. solution} ]
]

"a participant's side of a shared lesson"
Object subclass: SharedLesson [
  | link events |
  SharedLesson class >> join: aRoom at: anAddress [ ^self new setRoom: aRoom address: anAddress ]
  setRoom: aRoom address: anAddress [
    events := OrderedCollection new.
    link := SharedModelView join: aRoom at: anAddress model: #SharedLessonModel onEvent: [:e | events size < 1000 ifTrue: [events add: e]]
  ]
  events [ ^events asArray ]
  link [ ^link ]
  isReady [ ^link isReady ]
  send: aSelector with: args [ link do: aSelector with: args ]
  open: aTitle [ self send: #open: with: {aTitle} ]
  show: aQuestion [ self send: #show: with: {aQuestion} ]
  answer: aString [ self send: #answer: with: {aString} ]
  mark: aParticipant as: aVerdict [ self send: #mark:as: with: {aParticipant. aVerdict} ]
  reveal: aSolution [ self send: #reveal: with: {aSolution} ]
  close [ link close ]
]

"requires: Array Dictionary Object OrderedCollection SharedModel SharedModelView String"
