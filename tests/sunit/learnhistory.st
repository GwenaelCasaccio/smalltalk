"Apprendre (epic #753), step 10 (99-learnhistory.st): the sourced corpus, timelines, dated maps,
 document study, essays and date questions. Done when: every date shown comes from the corpus, and
 an essay receives a correction that cites its sources."

TestCase subclass: HistoryCase [
  corpus [ ^SourceCorpus builtIn ]
  "years written in shown texts must all be dates of the corpus"
  assertYearsOf: texts in: aCorpus [
    | checker years |
    checker := FactChecker corpus: aCorpus.
    years := aCorpus years.
    texts do: [:t | (checker sentencesOf: t) do: [:s | (checker yearsOf: s) do: [:y |
      (self expect: (years includes: y) -> t) to equal: true -> t]]]
  ]
  reply: aDictionary [ ^Json print: aDictionary ]
  "the texts of a scene"
  textsOf: aScene [ ^(aScene shapes select: [:s | s isText]) collect: [:t | t text] ]
]

HistoryCase subclass: SourceCorpusTest [
  testTheBuiltInCorpus [
    | c |
    c := self corpus.
    (self expect: c size) to beGreaterThan: 40.
    (self expect: c notes size) to equal: 7.
    (self expect: (c dateTextOf: #bastille)) to equal: '14 juillet 1789'.
    (self expect: (c dateTextOf: #alesia)) to equal: '52 av. J.-C.'.
    (self expect: (c dateTextOf: #nantes)) to equal: 'avril 1598'.
    (self expect: (c dateTextOf: #'louis-xiv-death')) to equal: '1er septembre 1715'.
    (self expect: (c citationOf: #bastille)) to equal: 'Wikipédia (fr), « Prise de la Bastille »'.
    (self expect: [c at: #atlantis]) to raise: LearnError
  ]
  "an uncertain date is marked, and nothing built in claims a person's review"
  testNothingClaimsAReviewThatDidNotHappen [
    | c |
    c := self corpus.
    (self expect: (c events select: [:e | e needsReview]) size) to equal: SourceCorpus uncertain size.
    (self expect: (c dateTextOf: #capet)) to equal: '3 juillet 987 (à relire)'.
    (self expect: (c events anySatisfy: [:e | e isReviewed])) to beFalse.
    (self expect: (c notes anySatisfy: [:n | n isReviewed])) to beFalse.
    c review: #'middle-ages'.
    (self expect: (c dateTextOf: #capet)) to equal: '3 juillet 987'
  ]
  testEveryEventHasASourceAndANote [
    | c |
    c := self corpus.
    c events do: [:e | (self expect: e source size > 2) to beTrue. (self expect: (c noteAt: e note) notNil) to beTrue].
    (self expect: (c events collect: [:e | e sortKey]) asArray) to equal: ((c events collect: [:e | e sortKey]) asArray sort: [:a :b | a <= b])
  ]
  badEvents [ ^{#(#x 'X' 0 nil nil #('xxx') nil 'source' #n). #(#x 'X' 1900 13 nil #('xxx') nil 'source' #n). #(#x 'X' 1900 nil 5 #('xxx') nil 'source' #n).
    #(#x 'X' 1900 nil nil #() nil 'source' #n). #(#x 'X' 1900 nil nil #('xxx') nil '' #n). #(#x 'X' 1900)} ]
  testBadEventsAreRefused: d [
    <data: #badEvents>
    (self expect: [HistEvent fromData: d]) to raise: LearnError
  ]
  "a note of the model: provisional, reviewed later; a contradiction or a missing source is refused"
  testTheModelExtendsTheCorpus [
    | c note ev d |
    c := self corpus.
    ev := Dictionary new. ev at: 'id' put: 'valmy'; at: 'label' put: 'Bataille de Valmy'; at: 'year' put: 1792; at: 'month' put: 9; at: 'day' put: 20;
      at: 'keywords' put: #('valmy'); at: 'source' put: 'Bataille de Valmy'.
    d := Dictionary new. d at: 'title' put: 'Valmy'; at: 'text' put: 'À Valmy en 1792, l''armée française arrête les Prussiens.'; at: 'events' put: {ev}.
    note := c extendFrom: (LlmClient command: (LlmReplay answers: {self reply: d})) topic: 'Valmy'.
    (self expect: note notNil) to beTrue.
    (self expect: note isReviewed) to beFalse.
    (self expect: (c dateTextOf: #valmy)) to equal: '20 septembre 1792 (à relire)'.
    c review: note id.
    (self expect: (c dateTextOf: #valmy)) to equal: '20 septembre 1792'
  ]
  testContradictionsAreRefused [
    | c ev d |
    c := self corpus.
    ev := Dictionary new. ev at: 'id' put: 'bastille'; at: 'label' put: 'Prise de la Bastille'; at: 'year' put: 1790;
      at: 'keywords' put: #('bastille'); at: 'source' put: 'Bastille'.
    d := Dictionary new. d at: 'title' put: 'Faux'; at: 'text' put: 'La Bastille tombe.'; at: 'events' put: {ev}.
    (self expect: (c extendFrom: (LlmClient command: (LlmReplay answers: {self reply: d})) topic: 'x')) to beNil.
    (self expect: (c dateTextOf: #bastille)) to equal: '14 juillet 1789'.
    ev at: 'id' put: 'nouveau'; at: 'label' put: 'Nouveau'; at: 'year' put: 1800; at: 'keywords' put: #('nouveau'); removeKey: 'source'.
    (self expect: (c extendFrom: (LlmClient command: (LlmReplay answers: {self reply: d})) topic: 'x')) to beNil.
    ev at: 'source' put: 'Source'.
    d at: 'text' put: 'La prise de la Bastille en 1790.'.
    (self expect: (c extendFrom: (LlmClient command: (LlmReplay answers: {self reply: d})) topic: 'x')) to beNil.
    (self expect: (c extendFrom: nil topic: 'x')) to beNil.
    (self expect: (c includes: #nouveau)) to beFalse
  ]
]

HistoryCase subclass: HistDateTest [
  answers [ ^{{'1789'. #year. 1789}. {'en 1789'. #year. 1789}. {'52 av. J.-C.'. #year. -52}. {'-52'. #year. -52}. {'XVIIIe siècle'. #century. 18}.
    {'18e siècle'. #century. 18}. {'XVIIIe'. #century. 18}. {'Ier siècle av. J.-C.'. #century. -1}. {'vers 1500'. #year. 1500}} ]
  testAnswersAreRead: d [
    <data: #answers>
    | p |
    p := HistDate parseAnswer: d first.
    (self expect: p first) to equal: (d at: 2).
    (self expect: p last) to equal: (d at: 3)
  ]
  testNotDates [ #('' 'hier' '0' '12345' 'MMMMMMMMMM siècle' 'XXX siècle') do: [:s | (self expect: (HistDate parseAnswer: s)) to beNil] ]
  testCenturies [
    (self expect: (HistDate centuryOf: 1789)) to equal: 18.
    (self expect: (HistDate centuryOf: 1800)) to equal: 18.
    (self expect: (HistDate centuryOf: 1801)) to equal: 19.
    (self expect: (HistDate centuryOf: -52)) to equal: -1
  ]
]

HistoryCase subclass: FactCheckerTest [
  testYearsAreCheckedSentenceBySentence [
    | r |
    r := (FactChecker corpus: self corpus) check: 'La prise de la Bastille a lieu en 1789. Alésia tombe en 52 av. J.-C. Waterloo date de 1814. En 1600 il pleut.'.
    (self expect: (r collect: [:x | x at: 3]) asArray) to equal: #(#supported #supported #contradicted #unknown).
    (self expect: (r at: 3) last id) to equal: #waterloo.
    (self expect: (r at: 4) last) to beNil
  ]
  testCleanTexts [
    | f |
    f := FactChecker corpus: self corpus.
    (self expect: (f isClean: 'Le traité de Rome est signé en 1957.')) to beTrue.
    (self expect: (f isClean: 'Le traité de Rome est signé en 1958.')) to beFalse.
    (self expect: (f isClean: 'En 1601 rien.')) to beFalse
  ]
]

HistoryCase subclass: TimelineTest [
  "the done-when: every date the history tools show is a date of the corpus"
  testEveryDateShownComesFromTheCorpus [
    <timeout: 60000>
    | c texts |
    c := self corpus.
    texts := OrderedCollection new.
    texts addAll: (Timeline corpus: c from: -100 to: 2000) lines.
    c notes do: [:n | texts addAll: (Timeline corpus: c note: n id) lines. texts add: n text; add: n title].
    texts addAll: (self textsOf: (Timeline corpus: c from: 1700 to: 1820) scene).
    texts addAll: (self textsOf: (DatedMap corpus: c at: #bastille span: 300) scene).
    HistDocument all do: [:d | | st | st := DocumentStudy corpus: c document: d. texts addAll: st lines; addAll: st key].
    1 to: 30 do: [:seed | | it | it := (HistoryGenerator forKind: #'event-date') itemFor: seed. texts add: it statement; add: it answer; add: it feedback].
    1 to: 10 do: [:seed | | it | it := (HistoryGenerator forKind: #chronology) itemFor: seed. texts add: it statement; addAll: it feedback].
    c events do: [:e | texts add: e citation].
    self assertYearsOf: texts in: c
  ]
  testScales [
    | c |
    c := self corpus.
    (self expect: (Timeline corpus: c from: -100 to: 2000) scale) to equal: #millennia.
    (self expect: (Timeline corpus: c from: 1700 to: 1900) scale) to equal: #centuries.
    (self expect: (Timeline corpus: c from: 1940 to: 1946) scale) to equal: #years.
    (self expect: (Timeline corpus: c from: 1789 to: 1789) lines) to equal: #('14 juillet 1789 — Prise de la Bastille' '26 août 1789 — Déclaration des droits de l''homme et du citoyen').
    (self expect: [Timeline corpus: c from: 1600 to: 1601]) to raise: LearnError
  ]
  testScenesChecksums [
    | c |
    c := self corpus.
    (self expect: ((Timeline corpus: c note: #revolution) scene fingerprint copyFrom: 1 to: 8)) to equal: self class timelineChecksum.
    (self expect: ((DatedMap corpus: c at: #bastille span: 300) scene fingerprint copyFrom: 1 to: 8)) to equal: self class mapChecksum.
    (self expect: (DatedMap corpus: c at: #bastille span: 300) events size) to equal: 7.
    (self expect: [DatedMap corpus: c at: #bastille span: -1]) to raise: LearnError
  ]
  TimelineTest class >> timelineChecksum [ ^'25e8a481' ]
  TimelineTest class >> mapChecksum [ ^'89440d69' ]
]

HistoryCase subclass: DocumentStudyTest [
  testADocumentIsSituated [
    | st |
    st := DocumentStudy corpus: self corpus document: (HistDocument named: #ddhc).
    (self expect: (st answer: '1789' to: #date) verdict) to equal: #correct.
    (self expect: (st answer: '1790' to: #date) verdict) to equal: #wrong.
    (self expect: (st answer: 'un texte juridique' to: #nature) verdict) to equal: #correct.
    (self expect: (st answer: 'l''Assemblée constituante' to: #author) verdict) to equal: #correct.
    (self expect: (st answer: 'Pendant la Révolution, après la prise de la Bastille' to: #context) verdict) to equal: #correct.
    (self expect: (st answer: 'Les hommes sont libres' to: #context) misconception) to equal: #paraphrase.
    (self expect: st key first) to equal: '26 août 1789'
  ]
]

HistoryCase subclass: EssayTest [
  essay [
    ^'Comment la République s''enracine-t-elle en France ? Nous verrons ses fondations puis ses lois.

La IIIe République est proclamée en 1870, après la défaite.

La loi Ferry de 1882 rend l''école obligatoire, et la loi de séparation des Églises et de l''État est votée en 1905.

En conclusion, la République s''enracine par l''école et la laïcité.'
  ]
  "the done-when: a correction that cites its sources, without a model"
  testTheBuiltInCorrectionCitesItsSources [
    | c corr lines |
    c := self corpus.
    corr := (EssayCorrector corpus: c client: nil) correct: self essay question: 'La République en France'.
    (self expect: corr origin) to equal: #builtIn.
    (self expect: corr sources asArray) to equal: #(#'republic-3' #ferry #laicite).
    (self expect: corr contradictions) to equal: #().
    (self expect: (corr method first includesSubstring: 'problématique est posée')) to beTrue.
    lines := (EssayCorrector corpus: c client: nil) linesOf: corr.
    (self expect: (lines anySatisfy: [:l | l includesSubstring: 'Wikipédia (fr), « Lois Jules Ferry »'])) to beTrue.
    self assertYearsOf: lines in: c
  ]
  "with a model: its comments and citations, an invented citation and a wrong date dropped"
  testTheModelCorrectionIsCheckedAgainstTheCorpus [
    | c d corr |
    c := self corpus.
    d := Dictionary new.
    d at: 'method' put: #('Bonne introduction.' 'La loi de séparation date de 1906.');
      at: 'argument' put: #('Développe le rôle de l''école.');
      at: 'citations' put: #('ferry' 'atlantide' 'slavery');
      at: 'grade' put: 15.
    corr := (EssayCorrector corpus: c client: (LlmClient command: (LlmReplay answers: {self reply: d}))) correct: self essay question: 'La République'.
    (self expect: corr origin) to equal: #model.
    (self expect: corr dropped) to equal: #('La loi de séparation date de 1906.').
    (self expect: (corr method includes: 'Bonne introduction.')) to beTrue.
    (self expect: (corr sources includes: #slavery)) to beTrue.
    (self expect: (corr sources includes: #atlantide)) to beFalse.
    (self expect: corr grade) to equal: 15
  ]
  testAWrongDateIsCorrectedWithItsSource [
    | c corr |
    c := self corpus.
    corr := (EssayCorrector corpus: c client: nil) correct: 'Le débarquement de Normandie a lieu en 1945.' question: 'La guerre'.
    (self expect: corr contradictions size) to equal: 1.
    (self expect: (corr argument anySatisfy: [:a | a includesSubstring: '6 juin 1944'])) to beTrue.
    (self expect: corr sources asArray) to equal: #(#overlord).
    (self expect: (corr method anySatisfy: [:m | m includesSubstring: 'pose une problématique'])) to beTrue
  ]
  testAnEssayWithoutDatesStillCitesItsPeriod [
    | corr |
    corr := (EssayCorrector corpus: self corpus client: nil) correct: 'Les guerres mondiales furent terribles.' question: 'Les guerres mondiales'.
    (self expect: corr sources notEmpty) to beTrue.
    (self expect: [(EssayCorrector corpus: self corpus client: nil) correct: '' question: 'x']) to raise: LearnError
  ]
]

HistoryCase subclass: HistoryItemTest [
  testADateQuestion [
    | it |
    it := HistoryItem corpus: self corpus event: #bastille seed: 0.
    (self expect: (it correct: '1789') verdict) to equal: #correct.
    (self expect: (it correct: 'en 1789') verdict) to equal: #correct.
    (self expect: (it correct: '1689') misconception) to equal: #'century-shift'.
    (self expect: (it correct: 'XVIIIe siècle') detail) to equal: #'learn.form.year'.
    (self expect: (it correct: '18') verdict) to equal: #wrongForm.
    (self expect: (it correct: '1792') misconception) to equal: #'event-confusion'.
    (self expect: (it correct: 'bientôt') verdict) to equal: #unreadable.
    (self expect: ((HistoryItem corpus: self corpus event: #alesia seed: 0) correct: '52') misconception) to equal: #'bc-sign'.
    (self expect: ((HistoryItem corpus: self corpus event: #alesia seed: 0) correct: '52 av. J.-C.') verdict) to equal: #correct
  ]
  testAChronology [
    | it |
    it := OrderItem corpus: self corpus events: #(#waterloo #alesia #bastille #berlin) seed: 0.
    (self expect: it answer) to equal: 'B C A D'.
    (self expect: (it correct: 'BCAD') verdict) to equal: #correct.
    (self expect: (it correct: 'b, c, a, d') verdict) to equal: #correct.
    (self expect: (it correct: 'ABCD') misconception) to equal: #'chronology-order'.
    (self expect: (it correct: 'AABC') verdict) to equal: #unreadable.
    (self expect: [OrderItem corpus: self corpus events: #(#bastille #bastille) seed: 0]) to raise: LearnError
  ]
  kinds [ ^HistoryGenerator kinds ]
  testEveryKindAcceptsItsAnswerAndReplays: k [
    <data: #kinds>
    <timeout: 30000>
    1 to: 8 do: [:seed | | it |
      it := (HistoryGenerator forKind: k) itemFor: seed.
      (self expect: (it correct: it answer) verdict) to equal: #correct.
      (self expect: it replay statement) to equal: it statement]
  ]
  testTheGraph [
    | g |
    g := KnowledgeGraph history.
    (self expect: g size) to equal: 10.
    (self expect: (g at: #essay) prerequisites asArray) to equal: #(#'document-study')
  ]
]

"requires: Dictionary DatedMap DocumentStudy EssayCorrector FactChecker HistDate HistDocument HistEvent HistoryGenerator HistoryItem Json
  KnowledgeGraph LearnError LlmClient LlmReplay OrderItem OrderedCollection SourceCorpus TestCase Timeline"
