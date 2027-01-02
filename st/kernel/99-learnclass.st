"Apprendre (epic #753), step 12: parent and teacher.
 - Consent: what a learner lets a teacher or a parent see (nothing by default, their progress, or
   also their errors), kept in the learner store; the learner can take it back.
 - GuardianPolicy: the hook for the parental role of minors (consent to the language model, time
   limits, visibility). Deferred by the user's decision: today it allows the model, sets no limit
   and leaves visibility to Consent.
 - Classroom: groups of learners with their teacher, and assignments of a notion to a group, kept in
   the learner store as plain values.
 - Assignment: a notion, a number of exercises, a day; its items are drawn from the notion's
   generators with seeds of the assignment, the same for every member.
 - TeacherDashboard: for an assignment, each member who allowed it (progress: attempts, success,
   mastery; errors: their misconceptions), and the group's frequent errors with the words of the
   knowledge graph; members who did not allow it are only counted.
 - ReviewQueue: content to review: reports of errors, provisional history notes.
 - SharedLessonModel: a lesson shared through a replicated session (Croquet): the teacher shows a
   question, everyone answers, the teacher marks and reveals; SharedLesson joins a room."

Object subclass: Consent [
  "a fresh Dictionary with the same entries (Dictionary>>copy shares its storage)"
  Consent class >> fresh: aDictionary [ | d | d := Dictionary new. aDictionary keysAndValuesDo: [:k :v | d at: k put: v]. ^d ]
  Consent class >> levels [ ^#(#none #progress #errors) ]
  Consent class >> table: aStore [
    | t |
    t := (aStore db includesKey: #consents) ifTrue: [aStore db at: #consents] ifFalse: [nil].
    ^(t isKindOf: Dictionary) ifTrue: [t] ifFalse: [Dictionary new]
  ]
  "the learner lets a viewer see their progress, or also their errors"
  Consent class >> grant: aLevel to: aViewerId by: aLearnerId in: aStore [
    | t d |
    (self levels includes: aLevel) ifFalse: [^LearnError signal: 'learn: unknown consent'].
    (aStore includes: aLearnerId) ifFalse: [^LearnError signal: 'learn: no learner ' , aLearnerId printString].
    aStore db transaction: [
      t := self fresh: (self table: aStore).
      d := self fresh: (t at: aLearnerId ifAbsent: [Dictionary new]).
      aLevel == #none ifTrue: [d removeKey: aViewerId ifAbsent: [nil]] ifFalse: [d at: aViewerId put: aLevel].
      t at: aLearnerId put: d.
      aStore db at: #consents put: t]
  ]
  Consent class >> revoke: aViewerId by: aLearnerId in: aStore [ ^self grant: #none to: aViewerId by: aLearnerId in: aStore ]
  Consent class >> levelOf: aViewerId for: aLearnerId in: aStore [
    | d l |
    d := (self table: aStore) at: aLearnerId ifAbsent: [nil].
    (d isKindOf: Dictionary) ifFalse: [^#none].
    l := d at: aViewerId ifAbsent: [#none].
    ^(self levels includes: l) ifTrue: [l] ifFalse: [#none]
  ]
  Consent class >> allows: aLevel to: aViewerId for: aLearnerId in: aStore [
    ^(self levels indexOf: (self levelOf: aViewerId for: aLearnerId in: aStore)) >= (self levels indexOf: aLevel)
  ]
]

"the parental role of minors: a hook only (user decision: deferred)"
Object subclass: GuardianPolicy [
  GuardianPolicy class >> for: aLearner [ ^self new ]
  "may the teacher's language model be used for this learner? (later: a parent's consent for a minor)"
  allowsModel [ ^true ]
  "minutes a day, nil for no limit (later: set by a parent)"
  dailyMinutes [ ^nil ]
  "what a parent sees beyond Consent: nothing more today"
  extraVisibility [ ^#none ]
]

Object subclass: Assignment [
  | id group notion count day |
  Assignment class >> maxCount [ ^50 ]
  Assignment class >> fromDictionary: d [ ^self new setId: (d at: 'id') group: (d at: 'group') notion: (d at: 'notion') count: (d at: 'count') day: (d at: 'day') ]
  Assignment class >> id: i group: g notion: n count: c day: d [ ^self new setId: i group: g notion: n count: c day: d ]
  setId: i group: g notion: n count: c day: d [ id := i. group := g. notion := n. count := c. day := d ]
  id [ ^id ]
  group [ ^group ]
  notion [ ^notion ]
  count [ ^count ]
  day [ ^day ]
  asDictionary [ | d | d := Dictionary new. d at: 'id' put: id; at: 'group' put: group; at: 'notion' put: notion; at: 'count' put: count; at: 'day' put: day. ^d ]
  "the generators of the notion, whatever its subject"
  generators [
    | g |
    g := ExerciseGenerator forNotion: notion.
    g isEmpty ifTrue: [g := PhysicsGenerator forNotion: notion].
    g isEmpty ifTrue: [g := (ChemGenerator all select: [:x | x notion == notion]) asArray].
    g isEmpty ifTrue: [g := HistoryGenerator forNotion: notion].
    g isEmpty ifTrue: [^LearnError signal: 'learn: no exercise for ' , notion printString].
    ^g
  ]
  "the knowledge graph of the notion's subject"
  graph [
    ^{KnowledgeGraph maths. KnowledgeGraph physics. KnowledgeGraph chemistry. KnowledgeGraph history}
      detect: [:g | g includes: notion] ifNone: [LearnError signal: 'learn: no notion ' , notion printString]
  ]
  "the same items for every member"
  items [ | g | g := self generators. ^(1 to: count) collect: [:i | (g at: i - 1 \\ g size + 1) itemFor: (id * 1000) + i] ]
]

Object subclass: LearnGroup [
  | id name teacher members |
  LearnGroup class >> fromDictionary: d [ ^self new setId: (d at: 'id') name: (d at: 'name') teacher: (d at: 'teacher') members: (d at: 'members') ]
  setId: i name: n teacher: t members: m [ id := i. name := n. teacher := t. members := m asArray ]
  id [ ^id ]
  name [ ^name ]
  teacher [ ^teacher ]
  members [ ^members ]
]

"groups and assignments in the learner store"
Object subclass: Classroom [
  | store |
  Classroom class >> on: aStore [ ^self new setStore: aStore ]
  setStore: s [
    store := s.
    store db transaction: [
      (store db includesKey: #groups) ifFalse: [store db at: #groups put: Dictionary new].
      (store db includesKey: #assignments) ifFalse: [store db at: #assignments put: OrderedCollection new]]
  ]
  store [ ^store ]
  checkId: s [ (s isString and: [s size between: 1 and: 64]) ifFalse: [^LearnError signal: 'learn: bad id'] ]
  createGroup: anId name: aName teacher: aTeacherId [
    | d |
    self checkId: anId. self checkId: aTeacherId.
    (aName isString and: [aName size between: 1 and: 80]) ifFalse: [^LearnError signal: 'learn: bad group name'].
    ((store db at: #groups) includesKey: anId) ifTrue: [^LearnError signal: 'learn: group already there ' , anId].
    d := Dictionary new. d at: 'id' put: anId; at: 'name' put: aName; at: 'teacher' put: aTeacherId; at: 'members' put: #().
    store db transaction: [(store db at: #groups) at: anId put: d].
    ^self group: anId
  ]
  group: anId [ ^LearnGroup fromDictionary: ((store db at: #groups) at: anId ifAbsent: [^LearnError signal: 'learn: no group ' , anId printString]) ]
  groups [ ^((store db at: #groups) values collect: [:d | LearnGroup fromDictionary: d]) asArray sort: [:a :b | a id <= b id] ]
  add: aLearnerId to: aGroupId [
    | d |
    (store includes: aLearnerId) ifFalse: [^LearnError signal: 'learn: no learner ' , aLearnerId printString].
    d := Consent fresh: ((store db at: #groups) at: aGroupId ifAbsent: [^LearnError signal: 'learn: no group ' , aGroupId printString]).
    ((d at: 'members') includes: aLearnerId) ifTrue: [^self group: aGroupId].
    (d at: 'members') size >= 200 ifTrue: [^LearnError signal: 'learn: group full'].
    d at: 'members' put: (d at: 'members') , {aLearnerId}.
    store db transaction: [(store db at: #groups) at: aGroupId put: d].
    ^self group: aGroupId
  ]
  "only the group's teacher assigns"
  assign: aNotionId to: aGroupId count: n day: aDay by: aTeacherId [
    | g a |
    g := self group: aGroupId.
    g teacher = aTeacherId ifFalse: [^LearnError signal: 'learn: not the teacher of this group'].
    (n isInteger and: [n between: 1 and: Assignment maxCount]) ifFalse: [^LearnError signal: 'learn: 1 to 50 exercises'].
    (aDay isInteger and: [aDay >= 0]) ifFalse: [^LearnError signal: 'learn: bad day'].
    a := Assignment id: self assignments size + 1 group: aGroupId notion: aNotionId count: n day: aDay.
    a generators.
    store db transaction: [(store db at: #assignments) add: a asDictionary].
    ^a
  ]
  assignments [ ^((store db at: #assignments) collect: [:d | Assignment fromDictionary: d]) asArray ]
  assignment: anId [ ^self assignments detect: [:a | a id = anId] ifNone: [LearnError signal: 'learn: no assignment ' , anId printString] ]
  "what a learner has to do"
  assignmentsOf: aLearnerId [ ^self assignments select: [:a | (self group: a group) members includes: aLearnerId] ]
  "the dashboard of an assignment, for its teacher only"
  dashboard: anAssignmentId by: aTeacherId graph: aGraph [
    | a |
    a := self assignment: anAssignmentId.
    (self group: a group) teacher = aTeacherId ifFalse: [^LearnError signal: 'learn: not the teacher of this group'].
    ^TeacherDashboard classroom: self assignment: a viewer: aTeacherId graph: aGraph
  ]
]

Object subclass: TeacherDashboard [
  | classroom assignment viewer graph rows errors hidden |
  TeacherDashboard class >> classroom: c assignment: a viewer: v graph: g [ ^self new setClassroom: c assignment: a viewer: v graph: g ]
  setClassroom: c assignment: a viewer: v graph: g [
    | store counts |
    classroom := c. assignment := a. viewer := v. graph := g.
    store := c store.
    rows := OrderedCollection new. counts := Dictionary new. hidden := 0.
    (c group: a group) members do: [:id | | l atts ok m |
      (Consent allows: #progress to: v for: id in: store)
        ifFalse: [hidden := hidden + 1]
        ifTrue: [
          l := store at: id.
          atts := l attemptsOn: a notion.
          ok := (atts select: [:x | x verdict == #correct]) size.
          m := l model masteryOf: a notion.
          rows add: {id. l name. atts size. ok. m isNil ifTrue: [nil] ifFalse: [m known]}.
          (Consent allows: #errors to: v for: id in: store) ifTrue: [
            (atts collect: [:x | x misconception]) asSet do: [:mc | mc isNil ifFalse: [counts at: mc put: (counts at: mc ifAbsent: [0]) + 1]]]]].
    rows := rows asArray.
    errors := OrderedCollection new.
    counts keysAndValuesDo: [:k :v | errors add: k -> v].
    errors := (errors asArray sort: [:x :y | x value > y value or: [x value = y value and: [x key <= y key]]]) asArray
  ]
  "{id. name. attempts. correct. mastery or nil} for the members who allowed it"
  rows [ ^rows ]
  "members who did not share their progress"
  hidden [ ^hidden ]
  "misconception -> number of members who showed it, most frequent first"
  frequentErrors [ ^errors ]
  describe: aMisconception [ ^(graph notionOfMisconception: aMisconception) ifNil: [aMisconception asString] ifNotNil: [:n | n describeMisconception: aMisconception] ]
  lines [
    | out n |
    out := OrderedCollection new.
    n := (graph at: assignment notion ifAbsent: [nil]) ifNil: [assignment notion asString] ifNotNil: [:x | x name].
    out add: 'Devoir ' , assignment id printString , ' — ' , n , ' — ' , assignment count printString , ' exercices'.
    rows do: [:r | out add: '  ' , (r at: 2) , ' : ' , (r at: 4) printString , '/' , (r at: 3) printString , ' justes' ,
      ((r at: 5) isNil ifTrue: [''] ifFalse: [' — maîtrise ' , ((r at: 5) * 100) rounded printString , ' %'])].
    hidden > 0 ifTrue: [out add: '  ' , hidden printString , ' élève(s) n''ont pas partagé leurs résultats'].
    out add: 'Erreurs fréquentes'.
    errors isEmpty ifTrue: [out add: '  aucune'].
    errors do: [:e | out add: '  ' , e value printString , ' élève(s) : ' , (self describe: e key)].
    ^out asArray
  ]
]

"content to review by a teacher: reports of errors and provisional history notes"
Object subclass: ReviewQueue [
  | box corpus done store |
  ReviewQueue class >> box: aReportBox corpus: aCorpusOrNil [ ^self box: aReportBox corpus: aCorpusOrNil store: nil ]
  "with a store, the reviews outlive the session (keys #reviewedNotes and #closedReports)"
  ReviewQueue class >> box: aReportBox corpus: aCorpusOrNil store: aStoreOrNil [ ^self new setBox: aReportBox corpus: aCorpusOrNil store: aStoreOrNil ]
  setBox: b corpus: c store: s [ box := b. corpus := c. store := s. done := Set withAll: (self kept: #closedReports) ]
  kept: aKey [
    | l |
    (store isNil or: [(store db includesKey: aKey) not]) ifTrue: [^#()].
    l := store db at: aKey.
    ^(l isKindOf: Array) ifTrue: [l] ifFalse: [#()]
  ]
  keep: x in: aKey [
    | l |
    store isNil ifTrue: [^self].
    l := self kept: aKey.
    (l includes: x) ifFalse: [store db transaction: [store db at: aKey put: l , {x}]]
  ]
  "{kind. key. text}: #report entries by their index in the box, #note entries by note id"
  entries [
    | out |
    out := OrderedCollection new.
    box reports doWithIndex: [:r :i | (done includes: i) ifFalse: [out add: {#report. i. r kind asString , ' : ' , r text}]].
    corpus isNil ifFalse: [corpus notes do: [:n | n isReviewed ifFalse: [out add: {#note. n id. n title}]]].
    ^out asArray
  ]
  "the teacher has dealt with an entry: a note becomes reviewed, a report is closed"
  resolve: anEntry [
    anEntry first == #note ifTrue: [corpus review: (anEntry at: 2). ^self keep: (anEntry at: 2) in: #reviewedNotes].
    done add: (anEntry at: 2).
    self keep: (anEntry at: 2) in: #closedReports
  ]
]

"requires: Array ChemGenerator Dictionary ExerciseGenerator HistoryGenerator KnowledgeGraph LearnError Object
  OrderedCollection PhysicsGenerator Set"
