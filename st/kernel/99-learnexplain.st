"Apprendre (epic #753), step 5: explanations and free answers from a language model (LlmClient,
 89-llm.st), never shown unchecked.
 - Explanation: the model answers in JSON, {""steps"": [{""text"": …, ""calc"": …}…], ""answer"": …}.
   Each calc is a calculation in Cas syntax, lhs = rhs: it must be an identity (both sides equal for
   every value), or, for an equation exercise, an equation with the same solution as the exercise.
   The answer must be the expected one. Texts and counts are bounded.
 - Explainer: asks for an explanation of an item and of the learner's answer; an explanation that is
   unreadable or holds a wrong calculation is rejected, forgotten by the cache, and asked again with
   the reason (at most maxAttempts times). Without a checked explanation (no model, offline, all
   attempts rejected), the built-in explanation is given: the expected answer and the misconception
   the answer reveals. Every attempt is kept (attempts) for the journal and the teacher.
 - FreeAnswerAnalysis: the model reads a free answer and returns a verdict (#correct #partial #wrong),
   a misconception that must be one of the notion's, and a short feedback; anything else is refused."

LearnError subclass: ExplanationError [ ]

Object subclass: Explanation [
  | steps answer source |
  Explanation class >> maxSteps [ ^12 ]
  Explanation class >> maxText [ ^600 ]
  Explanation class >> maxCalc [ ^200 ]
  "from the model's JSON text (ExplanationError if it does not follow the format)"
  Explanation class >> fromJson: aString [
    | v steps |
    v := [Json parse: (self jsonPartOf: aString)] on: JsonError do: [:e | ^ExplanationError signal: 'explanation: not JSON'].
    (v isKindOf: Dictionary) ifFalse: [^ExplanationError signal: 'explanation: an object expected'].
    steps := v at: 'steps' ifAbsent: [nil].
    ((steps isKindOf: SequenceableCollection) and: [steps size between: 1 and: self maxSteps]) ifFalse: [^ExplanationError signal: 'explanation: 1 to 12 steps expected'].
    steps := steps collect: [:s | | t c |
      (s isKindOf: Dictionary) ifFalse: [^ExplanationError signal: 'explanation: a step is an object'].
      t := s at: 'text' ifAbsent: [nil]. c := s at: 'calc' ifAbsent: [nil].
      (t isString and: [t size between: 1 and: self maxText]) ifFalse: [^ExplanationError signal: 'explanation: a step needs a text'].
      (c isNil or: [c isString and: [c size <= self maxCalc]]) ifFalse: [^ExplanationError signal: 'explanation: bad calculation'].
      {t. (c isNil or: [c isEmpty]) ifTrue: [nil] ifFalse: [c]}].
    (v at: 'answer' ifAbsent: [nil]) isString ifFalse: [^ExplanationError signal: 'explanation: an answer expected'].
    ^self new setSteps: steps asArray answer: (v at: 'answer') source: aString
  ]
  "the model may wrap its JSON in a code fence: the text from the first { to the last }"
  Explanation class >> jsonPartOf: aString [
    | a b |
    a := aString indexOf: ${.
    b := aString size.
    [b > 0 and: [(aString at: b) ~= $}]] whileTrue: [b := b - 1].
    (a > 0 and: [b > a]) ifFalse: [^aString].
    ^aString copyFrom: a to: b
  ]
  setSteps: s answer: a source: t [ steps := s. answer := a. source := t ]
  "#(#('text' 'calc or nil')…)"
  steps [ ^steps ]
  answer [ ^answer ]
  source [ ^source ]
  calculations [ ^((steps collect: [:s | s last]) reject: [:c | c isNil]) asArray ]
  "nil when every calculation and the answer are right for anItem, else the reason (French, sent back
   to the model)"
  problemFor: anItem [
    self calculations do: [:c | (self calculation: c isRightFor: anItem) ifFalse: [^'Le calcul « ' , c , ' » est faux.']].
    ([anItem correct: answer] on: Error do: [:e | nil])
      ifNotNil: [:v | v isCorrect ifFalse: [^'La réponse finale « ' , answer , ' » n''est pas la réponse attendue.']]
      ifNil: [^'La réponse finale « ' , answer , ' » est illisible.'].
    ^nil
  ]
  calculation: c isRightFor: anItem [
    | e |
    e := [Cas parse: c] on: CasError do: [:x | ^false].
    e isEquation ifFalse: [^false].
    ([Cas equivalent: e left to: e right] on: CasError do: [:x | false]) ifTrue: [^true].
    anItem form == #solution ifFalse: [^false].
    ^[Cas equation: e equivalentTo: (Cas parse: anItem task)] on: CasError do: [:x | false]
  ]
  "lines for the learner"
  lines [ ^(steps collect: [:s | s last isNil ifTrue: [s first] ifFalse: [s first , '   ' , s last]]) asArray ]
]

Object subclass: Explainer [
  | client graph maxAttempts attempts |
  Explainer class >> client: anLlmClientOrNil graph: aGraph [ ^self new setClient: anLlmClientOrNil graph: aGraph ]
  setClient: c graph: g [ client := c. graph := g. maxAttempts := 3. attempts := OrderedCollection new ]
  maxAttempts [ ^maxAttempts ]
  maxAttempts: n [ maxAttempts := (n max: 1) min: 5 ]
  "{request. reply text or nil. #accepted, #rejected or #failed. reason}, in order"
  attempts [ ^attempts asArray ]
  system [
    ^'Tu es un professeur de mathématiques bienveillant et rigoureux, de niveau universitaire, qui explique à un élève de collège. '
      , 'Réponds uniquement par un objet JSON : {"steps": [{"text": "…", "calc": "…"}], "answer": "…"}. '
      , 'Au plus 12 étapes, chacune courte. "calc" (facultatif) est un calcul exact écrit comme une égalité vraie, '
      , 'avec * ou implicite, /, ^, sqrt( ) : par exemple "2(x + 1) = 2x + 2" ou "3^2 + 4^2 = 25". '
      , '"answer" est la réponse finale, dans la même écriture.'
  ]
  promptFor: anItem response: aString [
    | n s |
    n := graph at: anItem notion.
    s := WriteStream on: String new.
    s nextPutAll: 'Notion : '; nextPutAll: n name; nextPutAll: '.'; nl.
    s nextPutAll: 'Exercice : '; nextPutAll: anItem statement; nl.
    s nextPutAll: 'Réponse de l''élève : '; nextPutAll: (aString ifNil: ['(pas de réponse)']); nl.
    (self misconceptionOf: anItem response: aString) ifNotNil: [:m |
      s nextPutAll: 'Confusion probable : '; nextPutAll: (n describeMisconception: m); nextPutAll: '.'; nl].
    s nextPutAll: 'Explique pas à pas comment trouver la bonne réponse.'.
    ^s contents
  ]
  misconceptionOf: anItem response: aString [
    aString isNil ifTrue: [^nil].
    ^[(anItem correct: aString) misconception] on: Error do: [:e | nil]
  ]
  "a checked Explanation, or the built-in one (lines) when none could be had"
  explain: anItem response: aString [
    | base prompt |
    base := self promptFor: anItem response: aString.
    prompt := base.
    client isNil ifTrue: [^self builtIn: anItem response: aString].
    1 to: maxAttempts do: [:i | | req text ex problem |
      req := LlmRequest system: self system prompt: prompt model: nil maxChars: 6000.
      text := [(client ask: req) text] on: LlmError do: [:e |
        attempts add: {req. nil. #failed. e messageText}.
        ^self builtIn: anItem response: aString].
      ex := [Explanation fromJson: text] on: ExplanationError do: [:e | nil].
      problem := ex isNil ifTrue: ['La réponse ne suit pas le format JSON demandé.'] ifFalse: [ex problemFor: anItem].
      problem isNil ifTrue: [
        attempts add: {req. text. #accepted. nil}.
        ^ex].
      attempts add: {req. text. #rejected. problem}.
      client forget: req.
      prompt := base , (String with: Character lf) , 'Ta réponse précédente a été refusée : ' , problem , ' Recommence.'].
    ^self builtIn: anItem response: aString
  ]
  "the expected answer and the misconception (no model): an Explanation without calculations"
  builtIn: anItem response: aString [
    | steps m n |
    n := graph at: anItem notion.
    steps := OrderedCollection new.
    m := self misconceptionOf: anItem response: aString.
    m isNil ifFalse: [steps add: {'Attention : ' , (n describeMisconception: m) , '.'. nil}].
    steps add: {'Réponse attendue : ' , anItem answer , '.'. nil}.
    ^Explanation new setSteps: steps asArray answer: anItem answer source: nil
  ]
]

Object subclass: FreeAnswerAnalysis [
  | verdict misconception feedback |
  FreeAnswerAnalysis class >> verdicts [ ^#(#correct #partial #wrong) ]
  "from the model's JSON, checked against the notion (ExplanationError otherwise)"
  FreeAnswerAnalysis class >> fromJson: aString notion: aNotion [
    | v verdict m f |
    v := [Json parse: (Explanation jsonPartOf: aString)] on: JsonError do: [:e | ^ExplanationError signal: 'analysis: not JSON'].
    (v isKindOf: Dictionary) ifFalse: [^ExplanationError signal: 'analysis: an object expected'].
    verdict := v at: 'verdict' ifAbsent: [nil].
    (verdict isString and: [self verdicts includes: verdict asSymbol]) ifFalse: [^ExplanationError signal: 'analysis: unknown verdict'].
    m := v at: 'misconception' ifAbsent: [nil].
    (m isNil or: [m isString and: [aNotion misconceptionIds includes: m asSymbol]]) ifFalse: [^ExplanationError signal: 'analysis: unknown misconception'].
    f := v at: 'feedback' ifAbsent: [nil].
    (f isString and: [f size between: 1 and: Explanation maxText]) ifFalse: [^ExplanationError signal: 'analysis: a feedback expected'].
    ^self new setVerdict: verdict asSymbol misconception: (m ifNotNil: [:x | x asSymbol]) feedback: f
  ]
  setVerdict: v misconception: m feedback: f [ verdict := v. misconception := m. feedback := f ]
  verdict [ ^verdict ]
  misconception [ ^misconception ]
  feedback [ ^feedback ]
  "asks the model about a free answer to a question on aNotion (nil when no checked analysis)"
  FreeAnswerAnalysis class >> of: anAnswer question: aQuestion notion: aNotion client: aClient [
    | s req |
    aClient isNil ifTrue: [^nil].
    s := WriteStream on: String new.
    s nextPutAll: 'Notion : '; nextPutAll: aNotion name; nl; nextPutAll: 'Question : '; nextPutAll: aQuestion; nl;
      nextPutAll: 'Réponse de l''élève : '; nextPutAll: anAnswer; nl;
      nextPutAll: 'Confusions connues (identifiants) : '.
    aNotion misconceptions do: [:m | s nextPutAll: m first; nextPutAll: ' ('; nextPutAll: m last; nextPutAll: ') '].
    req := LlmRequest
      system: 'Tu évalues la réponse libre d''un élève. Réponds uniquement par un objet JSON : {"verdict": "correct" | "partial" | "wrong", "misconception": un identifiant de la liste ou null, "feedback": "une ou deux phrases pour l''élève"}.'
      prompt: s contents model: nil maxChars: 2000.
    ^[self fromJson: (aClient ask: req) text notion: aNotion] on: LearnError, LlmError do: [:e | nil]
  ]
]

"requires: Array Cas CasError Character Dictionary Error Json JsonError LearnError LlmError LlmRequest Object OrderedCollection
  SequenceableCollection String WriteStream"
