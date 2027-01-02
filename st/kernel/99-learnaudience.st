"Apprendre (epic #753), step 11: adaptation to every audience.
 - Accessibility: font scale, high contrast, no imposed timer (the default), presentations for
   dyslexia and dyscalculia; kept per learner in the learner store.
 - AudienceProfile: the profile of a child, a secondary pupil, a student or an adult (register,
   tone, examples, formalism, university reading, pace), and the summary the language model gets:
   no name, no raw history.
 - Chapter and ChapterPath: the same chapter becomes a different path for each profile: an adult
   starts with a placement test, a child manipulates a figure before each lesson and pauses, a pupil
   alternates worked examples, exercises and quizzes, a student reads the formal lesson, the
   university reading and ends with a licence-style test.
 - Presenter: texts and scenes presented for the learner's needs: short lines for dyslexia, numbers
   grouped by thousands and written in words for dyscalculia, larger texts and high contrast.
 - FrenchNumbers: numbers written in French words (0 to 999 999)."

Object subclass: Accessibility [
  | fontScale highContrast noTimer dyslexia dyscalculia |
  Accessibility class >> fontScales [ ^{1. 5/4. 3/2. 2} ]
  Accessibility class >> new [ ^self basicNew setDefaults ]
  "the settings of a learner, from the store (defaults without one)"
  Accessibility class >> of: aLearnerId in: aStoreOrNil [
    | a all d |
    a := self new.
    aStoreOrNil isNil ifTrue: [^a].
    all := (aStoreOrNil db includesKey: #accessibility) ifTrue: [aStoreOrNil db at: #accessibility] ifFalse: [nil].
    (all isKindOf: Dictionary) ifFalse: [^a].
    d := all at: aLearnerId ifAbsent: [nil].
    (d isKindOf: Dictionary) ifFalse: [^a].
    "stored values are checked again: a bad one keeps the default"
    [a fontScale: (d at: 'fontScale' ifAbsent: [1])] on: LearnError do: [:e | nil].
    a highContrast: (d at: 'highContrast' ifAbsent: [false]) == true.
    a noTimer: (d at: 'noTimer' ifAbsent: [true]) ~~ false.
    a dyslexia: (d at: 'dyslexia' ifAbsent: [false]) == true.
    a dyscalculia: (d at: 'dyscalculia' ifAbsent: [false]) == true.
    ^a
  ]
  setDefaults [ fontScale := 1. highContrast := false. noTimer := true. dyslexia := false. dyscalculia := false ]
  fontScale [ ^fontScale ]
  fontScale: n [ (Accessibility fontScales includes: n) ifFalse: [^LearnError signal: 'learn: font scale 1, 5/4, 3/2 or 2']. fontScale := n ]
  highContrast [ ^highContrast ]
  highContrast: aBoolean [ highContrast := aBoolean == true ]
  "no exam or exercise is timed unless the learner asks for it"
  noTimer [ ^noTimer ]
  noTimer: aBoolean [ noTimer := aBoolean ~~ false ]
  dyslexia [ ^dyslexia ]
  dyslexia: aBoolean [ dyslexia := aBoolean == true ]
  dyscalculia [ ^dyscalculia ]
  dyscalculia: aBoolean [ dyscalculia := aBoolean == true ]
  asDictionary [
    | d |
    d := Dictionary new.
    d at: 'fontScale' put: fontScale; at: 'highContrast' put: highContrast; at: 'noTimer' put: noTimer; at: 'dyslexia' put: dyslexia; at: 'dyscalculia' put: dyscalculia.
    ^d
  ]
  save: aLearnerId in: aStore [
    | db all |
    db := aStore db.
    db transaction: [
      all := (db includesKey: #accessibility) ifTrue: [db at: #accessibility] ifFalse: [Dictionary new].
      all := Consent fresh: all.
      all at: aLearnerId put: self asDictionary.
      db at: #accessibility put: all]
  ]
  "in words, for the model and the settings screen (French)"
  summary [
    | out |
    out := OrderedCollection new.
    dyslexia ifTrue: [out add: 'dyslexie (phrases courtes, une idée par ligne)'].
    dyscalculia ifTrue: [out add: 'dyscalculie (nombres écrits aussi en lettres, supports visuels, pas de calcul mental chronométré)'].
    fontScale > 1 ifTrue: [out add: 'grands caractères'].
    highContrast ifTrue: [out add: 'contraste élevé'].
    noTimer ifFalse: [out add: 'temps limité accepté'].
    ^out asArray
  ]
]

Object subclass: AudienceProfile [
  | kind access tastes goal |
  AudienceProfile class >> kinds [ ^#(#child #teen #student #adult) ]
  "the profile of a learner: children, secondary pupils, students (or anyone aiming at university)
   and adults (teachers included)"
  AudienceProfile class >> for: aLearner access: anAccessibility [
    | k |
    k := aLearner audience == #child ifTrue: [#child] ifFalse: [
      (aLearner audience == #student or: [aLearner goal == #university]) ifTrue: [#student] ifFalse: [
        aLearner audience == #teen ifTrue: [#teen] ifFalse: [#adult]]].
    ^(self kind: k access: anAccessibility) setTastes: aLearner tastes goal: aLearner goal
  ]
  AudienceProfile class >> kind: k access: a [
    (self kinds includes: k) ifFalse: [^LearnError signal: 'learn: unknown profile'].
    ^self new setKind: k access: (a ifNil: [Accessibility new])
  ]
  "per profile: register, French name, tone, examples, formalism, university reading, exercises per
   notion, minutes per session"
  AudienceProfile class >> data [
    ^#(#(#child #concrete 'enfant' 'chaleureux et encourageant, phrases courtes, tutoiement' 'jeux, partages, cuisine, animaux' 'aucun symbole sans image ni manipulation' false 3 15)
       #(#teen #standard 'collégien ou lycéen' 'direct et bienveillant, tutoiement' 'sport, musique, vie quotidienne, jeux vidéo' 'notations du programme, introduites pas à pas' false 5 25)
       #(#student #formal 'étudiant' 'précis et exigeant, vouvoiement' 'sciences, démonstrations, applications' 'définitions, énoncés et démonstrations' true 3 45)
       #(#adult #standard 'adulte' 'respectueux et pragmatique, vouvoiement' 'vie professionnelle, budget, actualité' 'notations expliquées, rappels proposés' false 3 20))
  ]
  setKind: k access: a [ kind := k. access := a. tastes := #(). goal := nil ]
  setTastes: t goal: g [ tastes := t asArray. goal := g ]
  row [ ^AudienceProfile data detect: [:r | r first == kind] ]
  kind [ ^kind ]
  access [ ^access ]
  register [ ^self row at: 2 ]
  audienceName [ ^self row at: 3 ]
  tone [ ^self row at: 4 ]
  examples [ ^self row at: 5 ]
  formalism [ ^self row at: 6 ]
  showsUniversity [ ^(self row at: 7) or: [goal == #university] ]
  exercisesPerNotion [ ^self row at: 8 ]
  minutes [ ^self row at: 9 ]
  "the time limit of a test of the given length: nil unless the learner accepts timing; then a third
   more time with a dys presentation"
  timeLimitFor: minutesOfTest [
    access noTimer ifTrue: [^nil].
    (access dyslexia or: [access dyscalculia]) ifTrue: [^minutesOfTest * 4 / 3].
    ^minutesOfTest
  ]
  "what the language model gets: the profile in words, without the learner's name or history"
  summary [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'Public : '; nextPutAll: self audienceName; nextPutAll: '. Registre : '; nextPutAll: (self registerName); nextPutAll: '. Ton : '; nextPutAll: self tone;
      nextPutAll: '. Exemples : '; nextPutAll: self examples; nextPutAll: '. Formalisme : '; nextPutAll: self formalism; nextPutAll: '.'.
    self showsUniversity ifTrue: [s nextPutAll: ' Donner aussi la lecture universitaire.'].
    tastes isEmpty ifFalse: [s nextPutAll: ' Centres d''intérêt : '. tastes do: [:t | s nextPutAll: t] separatedBy: [s nextPutAll: ', ']. s nextPutAll: '.'].
    access summary isEmpty ifFalse: [s nextPutAll: ' Accessibilité : '. access summary do: [:t | s nextPutAll: t] separatedBy: [s nextPutAll: ' ; ']. s nextPutAll: '.'].
    ^s contents
  ]
  registerName [ ^#('concret' 'courant' 'formel') at: (#(#concrete #standard #formal) indexOf: self register) ]
]

"a chapter: notions of a graph, in the order of their prerequisites"
Object subclass: Chapter [
  | name graph notions |
  Chapter class >> name: aString graph: aGraph notions: ids [ ^self new setName: aString graph: aGraph notions: ids ]
  Chapter class >> fractions [ ^self name: 'Les fractions' graph: KnowledgeGraph maths notions: #(#'fraction-compare' #'fraction-sum' #'fraction-product' #'fraction-quotient') ]
  setName: aString graph: g notions: ids [
    (ids isArray and: [ids size between: 1 and: 30]) ifFalse: [^LearnError signal: 'learn: a chapter has 1 to 30 notions'].
    name := aString. graph := g.
    notions := (g notions select: [:n | ids includes: n id]) asArray.
    notions size = ids asSet size ifFalse: [^LearnError signal: 'learn: unknown notion in the chapter']
  ]
  name [ ^name ]
  graph [ ^graph ]
  "Notion objects, prerequisites first"
  notions [ ^notions ]
]

Object subclass: PathStep [
  | kind notion register text |
  PathStep class >> kinds [ ^#(#placement #figure #lesson #example #exercises #quiz #reading #pause #test) ]
  PathStep class >> kind: k notion: n register: r text: t [ ^self new setKind: k notion: n register: r text: t ]
  setKind: k notion: n register: r text: t [
    (PathStep kinds includes: k) ifFalse: [^LearnError signal: 'learn: unknown step'].
    kind := k. notion := n. register := r. text := t
  ]
  kind [ ^kind ]
  "a notion id, or nil for a step on the whole chapter"
  notion [ ^notion ]
  register [ ^register ]
  text [ ^text ]
]

"the path through a chapter for a profile"
Object subclass: ChapterPath [
  | chapter profile steps |
  ChapterPath class >> chapter: c profile: p [ ^self new setChapter: c profile: p ]
  setChapter: c profile: p [ chapter := c. profile := p. steps := OrderedCollection new. self build. steps := steps asArray ]
  chapter [ ^chapter ]
  profile [ ^profile ]
  steps [ ^steps ]
  add: k notion: n text: t [ steps add: (PathStep kind: k notion: (n ifNotNil: [:x | x id]) register: profile register text: t) ]
  build [
    | k ns |
    k := profile kind. ns := chapter notions.
    k == #adult ifTrue: [self add: #placement notion: nil text: 'Test de positionnement : on ne reprend que ce qui manque (' , ns size printString , ' notions)'].
    ns doWithIndex: [:n :i |
      k == #child ifTrue: [
        self add: #figure notion: n text: 'Manipuler avant de calculer : ' , n name.
        self add: #lesson notion: n text: 'Leçon avec des images : ' , n name.
        self add: #exercises notion: n text: profile exercisesPerNotion printString , ' exercices, du plus facile au plus difficile'.
        (i \\ 2 = 0 and: [i < ns size]) ifTrue: [self add: #pause notion: nil text: 'Pause : on reprend quand tu veux']].
      k == #teen ifTrue: [
        self add: #lesson notion: n text: 'Leçon : ' , n name.
        self add: #example notion: n text: 'Exemple résolu, avec tes centres d''intérêt'.
        self add: #exercises notion: n text: profile exercisesPerNotion printString , ' exercices'.
        i \\ 2 = 0 ifTrue: [self add: #quiz notion: nil text: 'Interrogation de cinq questions']].
      k == #student ifTrue: [
        self add: #lesson notion: n text: 'Cours formel : ' , n name.
        self add: #exercises notion: n text: profile exercisesPerNotion printString , ' exercices, du plus difficile au plus facile'.
        self add: #reading notion: n text: 'Lecture universitaire : ' , n university].
      k == #adult ifTrue: [
        self add: #lesson notion: n text: 'Leçon appliquée : ' , n name.
        self add: #exercises notion: n text: profile exercisesPerNotion printString , ' exercices en situation'.
        profile showsUniversity ifTrue: [self add: #reading notion: n text: 'Pour aller plus loin : ' , n university]]].
    k == #child ifTrue: [self add: #test notion: nil text: 'Petit bilan de trois questions, sans chrono'].
    k == #teen ifTrue: [self add: #test notion: nil text: 'Contrôle au format brevet'].
    k == #student ifTrue: [self add: #test notion: nil text: 'Épreuve au format licence'].
    k == #adult ifTrue: [self add: #test notion: nil text: 'Bilan, à votre rythme']
  ]
  "the kinds of the steps: two profiles differ when these differ"
  signature [ ^steps collect: [:s | s kind] ]
  lines [
    | out limit |
    out := OrderedCollection new.
    out add: chapter name , ' — parcours ' , profile audienceName , ' (registre ' , profile registerName , ', séances de ' , profile minutes printString , ' min)'.
    steps doWithIndex: [:s :i | out add: i printString , '. ' , s text].
    limit := profile timeLimitFor: profile minutes.
    out add: (limit isNil ifTrue: ['Aucun chronomètre imposé.'] ifFalse: ['Temps limité : ' , limit printString , ' min.']).
    ^out asArray
  ]
]

"numbers in French words (traditional spelling)"
Object subclass: FrenchNumbers [
  FrenchNumbers class >> units [ ^#('un' 'deux' 'trois' 'quatre' 'cinq' 'six' 'sept' 'huit' 'neuf' 'dix' 'onze' 'douze' 'treize' 'quatorze' 'quinze' 'seize') ]
  FrenchNumbers class >> tens [ ^#('dix' 'vingt' 'trente' 'quarante' 'cinquante' 'soixante') ]
  FrenchNumbers class >> spell: n [
    | th r |
    (n isInteger and: [n between: 0 and: 999999]) ifFalse: [^LearnError signal: 'learn: 0 to 999999'].
    n = 0 ifTrue: [^'zéro'].
    th := n // 1000. r := n \\ 1000.
    th = 0 ifTrue: [^self spell999: r final: true].
    ^(th = 1 ifTrue: ['mille'] ifFalse: [(self spell999: th final: false) , ' mille']) , (r = 0 ifTrue: [''] ifFalse: [' ' , (self spell999: r final: true)])
  ]
  FrenchNumbers class >> spell999: n final: f [
    | h r s |
    h := n // 100. r := n \\ 100.
    s := h = 0 ifTrue: [''] ifFalse: [h = 1 ifTrue: ['cent'] ifFalse: [(self units at: h) , ' cent' , ((r = 0 and: [f]) ifTrue: ['s'] ifFalse: [''])]].
    r = 0 ifTrue: [^s].
    ^(s isEmpty ifTrue: [''] ifFalse: [s , ' ']) , (self spell99: r final: f)
  ]
  FrenchNumbers class >> spell99: n final: f [
    | t u |
    n <= 16 ifTrue: [^self units at: n].
    n < 20 ifTrue: [^'dix-' , (self units at: n - 10)].
    t := n // 10. u := n \\ 10.
    t <= 6 ifTrue: [^(self tens at: t) , (u = 0 ifTrue: [''] ifFalse: [u = 1 ifTrue: [' et un'] ifFalse: ['-' , (self units at: u)]])].
    t = 7 ifTrue: [^u = 1 ifTrue: ['soixante et onze'] ifFalse: ['soixante-' , (self spell99: 10 + u final: f)]].
    t = 8 ifTrue: [^u = 0 ifTrue: [f ifTrue: ['quatre-vingts'] ifFalse: ['quatre-vingt']] ifFalse: ['quatre-vingt-' , (self units at: u)]].
    ^'quatre-vingt-' , (self spell99: 10 + u final: f)
  ]
]

"texts and scenes presented for a learner's needs"
Object subclass: Presenter [
  | access |
  Presenter class >> access: a [ ^self new setAccess: a ]
  Presenter class >> lineWidth [ ^50 ]
  setAccess: a [ access := a ]
  "the lines of a text"
  present: aString [
    | t |
    t := access dyscalculia ifTrue: [self numbersOf: aString] ifFalse: [aString].
    access dyslexia ifFalse: [^{t}].
    ^(self sentencesOf: t) inject: #() into: [:acc :s | acc , (self wrap: s)]
  ]
  sentencesOf: aString [
    | out cur |
    out := OrderedCollection new. cur := WriteStream on: String new.
    aString do: [:c | cur nextPut: c. ((c = $. or: [c = $? or: [c = $!]]) and: [cur contents size > 2]) ifTrue: [out add: cur contents trimSeparators. cur := WriteStream on: String new]].
    cur contents trimSeparators isEmpty ifFalse: [out add: cur contents trimSeparators].
    ^out asArray
  ]
  "lines of at most lineWidth characters, cut between words"
  wrap: aString [
    | out cur |
    out := OrderedCollection new. cur := ''.
    aString substrings do: [:w |
      (cur isEmpty not and: [cur size + 1 + w size > Presenter lineWidth]) ifTrue: [out add: cur. cur := ''].
      cur := cur isEmpty ifTrue: [w] ifFalse: [cur , ' ' , w]].
    cur isEmpty ifFalse: [out add: cur].
    ^out asArray
  ]
  "integers of the text grouped by thousands and, from 100, followed by their words; decimals are
   left as they are"
  numbersOf: aString [
    | out i n |
    out := WriteStream on: String new. i := 1. n := aString size.
    [i <= n] whileTrue: [| c |
      c := aString at: i.
      (c isDigit and: [i = 1 or: [((aString at: i - 1) isDigit or: [(aString at: i - 1) = $, or: [(aString at: i - 1) = $.]]) not]])
        ifTrue: [| j digits decimal v |
          j := i.
          [j <= n and: [(aString at: j) isDigit]] whileTrue: [j := j + 1].
          digits := aString copyFrom: i to: j - 1.
          decimal := j < n and: [((aString at: j) = $, or: [(aString at: j) = $.]) and: [(aString at: j + 1) isDigit]].
          (decimal or: [digits size > 6])
            ifTrue: [out nextPutAll: digits]
            ifFalse: [
              out nextPutAll: (self group: digits).
              v := digits asNumber ifNil: [0].
              v >= 100 ifTrue: [out nextPutAll: ' ('; nextPutAll: (FrenchNumbers spell: v); nextPut: $)]].
          i := j]
        ifFalse: [out nextPut: c. i := i + 1]].
    ^out contents
  ]
  group: digits [
    | out k |
    out := WriteStream on: String new. k := digits size.
    digits doWithIndex: [:c :i | out nextPut: c. ((k - i) \\ 3 = 0 and: [i < k]) ifTrue: [out space]].
    ^out contents
  ]
  "a copy of a scene with larger texts (in place) and, in high contrast, black strokes on white"
  scene: aScene [
    | s |
    s := VecScene width: aScene width height: aScene height.
    aScene flat do: [:x | | y |
      y := x isText ifTrue: [VecText x: x x y: x y text: x text size: x size * access fontScale] ifFalse: [x copy].
      access highContrast
        ifTrue: [y style: (VecStyle stroke: 0 width: (x style width max: 1) * 3 / 2 fill: (x style fill isNil ifTrue: [nil] ifFalse: [16rFFFFFF]))]
        ifFalse: [y style: x style].
      s add: y].
    ^s
  ]
]

"requires: Array Consent Dictionary KnowledgeGraph LearnError Object OrderedCollection String VecScene
  VecStyle VecText WriteStream"
