"A language model behind a local command (Apprendre epic #753, step 5; shared with City Hall,
 epic #734): by default the Claude CLI in print mode, run as an external program through Job. No
 network code and no key in the system: the command does that, with the user's own setup.
 - LlmRequest: a system text, a prompt, a model name (or nil for the command's default) and a bound
   on the length of the answer in characters. Its key is the SHA-256 of its canonical JSON.
 - LlmCommand: the program and its arguments. The prompt goes on standard input (never on the command
   line, where other users of the machine could read it). The call has a timeout and a bound on what
   it reads; past either, the program is killed and LlmError is raised (LlmTimeout for the time).
   Its output is JSON (#json: the 'result' field of the Claude CLI) or plain text (#text).
 - LlmCache: answers by request key, in memory (at most limit entries, the oldest forgotten first),
   or in an ObjectDB (LlmCache on: db) that outlives the session.
 - LlmJournal: one LlmEntry per call (time, key, model, sizes, duration, cached or not, outcome,
   and the texts cut to journalChars), at most limit entries kept.
 - LlmReplay: a fake command that answers recorded texts in turn (tests, demonstrations).
 - LlmClient: ask: a request; the cache first, then the command; every call is journaled. Offline,
   only the cache answers (LlmOffline otherwise); forget: drops an answer found wrong.
 Only the calling process waits: the VM goes on. Tests use fake commands (cat, echo, sleep, warn
 of the simulated file system), never a real model nor the network."

Error subclass: LlmError [ ]
LlmError subclass: LlmTimeout [ ]

Object subclass: LlmRequest [
  | system prompt model maxChars |
  LlmRequest class >> maxPromptChars [ ^200000 ]
  "letters, digits, - . _; never an option of the command"
  LlmRequest class >> isModelName: m [
    m isString ifFalse: [^false].
    (m isEmpty or: [m size > 100 or: [m first = $-]]) ifTrue: [^false].
    ^m allSatisfy: [:c | c isLetter or: [c isDigit or: ['-._' includes: c]]]
  ]
  LlmRequest class >> prompt: aString [ ^self system: '' prompt: aString ]
  LlmRequest class >> system: s prompt: p [ ^self new setSystem: s prompt: p model: nil maxChars: 4000 ]
  LlmRequest class >> system: s prompt: p model: m maxChars: n [ ^self new setSystem: s prompt: p model: m maxChars: n ]
  setSystem: s prompt: p model: m maxChars: n [
    (s isString and: [p isString]) ifFalse: [^LlmError signal: 'llm: texts expected'].
    (s size + p size <= LlmRequest maxPromptChars) ifFalse: [^LlmError signal: 'llm: prompt too long'].
    (p isEmpty) ifTrue: [^LlmError signal: 'llm: empty prompt'].
    (m isNil or: [self class isModelName: m]) ifFalse: [^LlmError signal: 'llm: bad model name'].
    (n isInteger and: [n between: 1 and: 100000]) ifFalse: [^LlmError signal: 'llm: bad answer bound'].
    system := s. prompt := p. model := m. maxChars := n
  ]
  system [ ^system ]
  prompt [ ^prompt ]
  model [ ^model ]
  maxChars [ ^maxChars ]
  key [
    | d |
    d := Dictionary new.
    d at: 'system' put: system; at: 'prompt' put: prompt; at: 'model' put: model; at: 'maxChars' put: maxChars.
    ^Sha256 hexDigestOf: (Json print: d)
  ]
  printOn: aStream [ aStream nextPutAll: 'LlmRequest('; print: prompt size; nextPutAll: ' chars)' ]
]

Object subclass: LlmReply [
  | text cached costUsd durationMs |
  LlmReply class >> text: t cached: c cost: u duration: ms [ ^self new setText: t cached: c cost: u duration: ms ]
  setText: t cached: c cost: u duration: ms [ text := t. cached := c. costUsd := u. durationMs := ms ]
  text [ ^text ]
  isCached [ ^cached ]
  "what the command reported it cost (#json), or nil"
  costUsd [ ^costUsd ]
  durationMs [ ^durationMs ]
  asCached [ ^LlmReply text: text cached: true cost: costUsd duration: 0 ]
  printOn: aStream [ aStream nextPutAll: 'LlmReply('; print: text size; nextPutAll: (cached ifTrue: [' chars, cached)'] ifFalse: [' chars)']) ]
]

Object subclass: LlmCommand [
  | argv format timeoutMs maxBytes |
  "the Claude CLI: print mode, JSON output, one turn, no tools, no MCP server, no saved session"
  LlmCommand class >> claude [
    ^self argv: #('claude' '-p' '--output-format' 'json' '--max-turns' '1' '--tools' '' '--strict-mcp-config' '--no-session-persistence') format: #json
  ]
  LlmCommand class >> argv: anArray format: aSymbol [ ^self new setArgv: anArray format: aSymbol ]
  setArgv: anArray format: aSymbol [
    (anArray isArray and: [anArray notEmpty and: [anArray allSatisfy: [:a | a isString]]]) ifFalse: [^LlmError signal: 'llm: bad command'].
    (#(#json #text) includes: aSymbol) ifFalse: [^LlmError signal: 'llm: bad output format'].
    argv := anArray. format := aSymbol. timeoutMs := 120000. maxBytes := 1048576
  ]
  argv [ ^argv ]
  format [ ^format ]
  timeoutMs [ ^timeoutMs ]
  timeoutMs: n [ (n isInteger and: [n between: 1 and: 3600000]) ifFalse: [^LlmError signal: 'llm: bad timeout']. timeoutMs := n ]
  maxBytes [ ^maxBytes ]
  maxBytes: n [ (n isInteger and: [n between: 1 and: 16777216]) ifFalse: [^LlmError signal: 'llm: bad output bound']. maxBytes := n ]
  "the arguments for a request: the model and the system text are options of the Claude CLI"
  argvFor: aRequest [
    | a |
    a := OrderedCollection withAll: argv.
    format == #json ifTrue: [
      aRequest model isNil ifFalse: [a add: '--model'; add: aRequest model].
      aRequest system isEmpty ifFalse: [a add: '--system-prompt'; add: aRequest system]].
    ^a asArray
  ]
  "the text sent on standard input: the prompt (a text command also gets the system text before it)"
  inputFor: aRequest [
    (format == #text and: [aRequest system notEmpty]) ifTrue: [^aRequest system , (String with: Character lf with: Character lf) , aRequest prompt].
    ^aRequest prompt
  ]
  "runs the command: {text. cost or nil}"
  run: aRequest [
    | j out |
    j := [Job open: (self argvFor: aRequest)] on: Error do: [:e | ^LlmError signal: 'llm: cannot start ' , argv first , ': ' , e messageText].
    [out := self collect: j input: (self inputFor: aRequest)] ensure: [j kill; forget].
    ^self decode: out
  ]
  "waits for the end, within the time and the size bounds"
  collect: aJob input: aString [
    | end |
    [aJob write: aString] on: Error do: [:e | nil].
    aJob closeInput.
    end := Delay millisecondClock + timeoutMs.
    [aJob isDone] whileFalse: [
      Delay millisecondClock >= end ifTrue: [^LlmTimeout signal: 'llm: no answer after ' , timeoutMs printString , ' ms'].
      aJob output size > maxBytes ifTrue: [^LlmError signal: 'llm: answer too long'].
      aJob wait: (((end - Delay millisecondClock) min: 200) max: 1)].
    aJob output size > maxBytes ifTrue: [^LlmError signal: 'llm: answer too long'].
    aJob status = 0 ifFalse: [^LlmError signal: 'llm: ' , argv first , ' exited with ' , aJob status printString , (self firstLineOf: aJob errorOutput)].
    ^aJob output
  ]
  firstLineOf: aString [
    | l |
    aString isEmpty ifTrue: [^''].
    l := aString splitLines.
    l isEmpty ifTrue: [^''].
    ^': ' , (l first copyFrom: 1 to: (l first size min: 200))
  ]
  decode: aString [
    | v r c |
    format == #text ifTrue: [^{self trimmed: aString. nil}].
    v := [Json parse: aString] on: JsonError do: [:e | ^LlmError signal: 'llm: unreadable answer'].
    (v isKindOf: Dictionary) ifFalse: [^LlmError signal: 'llm: unreadable answer'].
    (v at: 'is_error' ifAbsent: [false]) == true ifTrue: [^LlmError signal: 'llm: the command reported an error'].
    r := v at: 'result' ifAbsent: [nil].
    r isString ifFalse: [^LlmError signal: 'llm: answer without text'].
    c := v at: 'total_cost_usd' ifAbsent: [nil].
    ^{self trimmed: r. (c isNil or: [c isNumber]) ifTrue: [c] ifFalse: [nil]}
  ]
  trimmed: aString [
    | e |
    e := aString size.
    [e > 0 and: [(aString at: e) isSeparator]] whileTrue: [e := e - 1].
    ^aString copyFrom: 1 to: e
  ]
]

"a fake command for tests and demonstrations: it answers the recorded texts in turn (the last one
 again when they run out), and keeps the requests it received. No program is started."
Object subclass: LlmReplay [
  | answers next requests |
  LlmReplay class >> answers: anArray [ ^self new setAnswers: anArray ]
  setAnswers: anArray [
    (anArray notEmpty and: [anArray allSatisfy: [:a | a isString]]) ifFalse: [^LlmError signal: 'llm: recorded answers expected'].
    answers := anArray. next := 1. requests := OrderedCollection new
  ]
  requests [ ^requests asArray ]
  run: aRequest [
    | a |
    requests add: aRequest.
    a := answers at: (next min: answers size).
    next := next + 1.
    ^{a. nil}
  ]
]

Object subclass: LlmCache [
  | db entries order limit |
  LlmCache class >> new [ ^self basicNew setLimit: 500 ]
  LlmCache class >> limit: n [ ^self basicNew setLimit: n ]
  "kept in an ObjectDB under #llmCache"
  LlmCache class >> on: anObjectDB [ ^self new setDb: anObjectDB ]
  setLimit: n [
    (n isInteger and: [n between: 0 and: 100000]) ifFalse: [^LlmError signal: 'llm: bad cache limit'].
    limit := n. entries := Dictionary new. order := OrderedCollection new
  ]
  setDb: anObjectDB [
    db := anObjectDB.
    db transaction: [(db includesKey: #llmCache) ifFalse: [db at: #llmCache put: Dictionary new]]
  ]
  limit [ ^limit ]
  size [ ^db isNil ifTrue: [entries size] ifFalse: [(db at: #llmCache) size] ]
  at: aKey [ ^db isNil ifTrue: [entries at: aKey ifAbsent: [nil]] ifFalse: [(db at: #llmCache) at: aKey ifAbsent: [nil]] ]
  at: aKey put: aString [
    db isNil ifFalse: [db transaction: [(db at: #llmCache) at: aKey put: aString]. ^aString].
    limit = 0 ifTrue: [^aString].
    (entries includesKey: aKey) ifFalse: [
      order size >= limit ifTrue: [entries removeKey: order removeFirst].
      order addLast: aKey].
    entries at: aKey put: aString.
    ^aString
  ]
  remove: aKey [
    db isNil ifFalse: [^db transaction: [(db at: #llmCache) removeKey: aKey ifAbsent: [nil]]].
    (entries includesKey: aKey) ifTrue: [entries removeKey: aKey. order remove: aKey ifAbsent: [nil]]
  ]
  clear [
    db isNil ifFalse: [^db transaction: [db at: #llmCache put: Dictionary new]].
    entries := Dictionary new. order := OrderedCollection new
  ]
]

Object subclass: LlmEntry [
  | time key model promptChars answerChars durationMs cached outcome prompt answer |
  LlmEntry class >> time: t request: r [ ^self new setTime: t request: r ]
  setTime: t request: r [ time := t. key := r key. model := r model. promptChars := r system size + r prompt size. cached := false. answerChars := 0. durationMs := 0 ]
  time [ ^time ]
  key [ ^key ]
  model [ ^model ]
  promptChars [ ^promptChars ]
  answerChars [ ^answerChars ]
  durationMs [ ^durationMs ]
  isCached [ ^cached ]
  "#ok, #timeout, #error or #offline"
  outcome [ ^outcome ]
  prompt [ ^prompt ]
  answer [ ^answer ]
  setOutcome: o answer: a duration: ms cached: c [ outcome := o. answerChars := a size. answer := a. durationMs := ms. cached := c ]
  setPrompt: p answer: a [ prompt := p. answer := a ]
  printOn: aStream [ aStream nextPutAll: 'LlmEntry('; nextPutAll: (outcome ifNil: ['?']); nextPutAll: (cached ifTrue: [' cached'] ifFalse: ['']); nextPut: $) ]
]

Object subclass: LlmJournal [
  | entries limit journalChars |
  LlmJournal class >> new [ ^self basicNew setLimit: 1000 chars: 2000 ]
  LlmJournal class >> limit: n chars: c [ ^self basicNew setLimit: n chars: c ]
  setLimit: n chars: c [ limit := n max: 1. journalChars := c max: 0. entries := OrderedCollection new ]
  entries [ ^entries asArray ]
  size [ ^entries size ]
  cut: aString [ ^aString isNil ifTrue: [nil] ifFalse: [aString copyFrom: 1 to: (aString size min: journalChars)] ]
  add: anEntry [
    entries size >= limit ifTrue: [entries removeFirst].
    entries addLast: anEntry.
    ^anEntry
  ]
  record: aRequest outcome: o answer: a duration: ms cached: c [
    | e |
    e := LlmEntry time: Delay millisecondClock request: aRequest.
    e setOutcome: o answer: (a ifNil: ['']) duration: ms cached: c.
    e setPrompt: (self cut: aRequest prompt) answer: (self cut: a).
    ^self add: e
  ]
  "calls that reached the command (not the cache)"
  calls [ ^entries reject: [:e | e isCached] ]
  totalDurationMs [ ^entries inject: 0 into: [:s :e | s + e durationMs] ]
]

LlmError subclass: LlmOffline [ ]

Object subclass: LlmClient [
  | command cache journal offline |
  LlmClient class >> command: anLlmCommand [ ^self new setCommand: anLlmCommand cache: LlmCache new journal: LlmJournal new ]
  LlmClient class >> command: anLlmCommand cache: aCache [ ^self new setCommand: anLlmCommand cache: aCache journal: LlmJournal new ]
  LlmClient class >> claude [ ^self command: LlmCommand claude ]
  setCommand: c cache: k journal: j [ command := c. cache := k. journal := j. offline := false ]
  "offline: only the cache answers; a request it does not hold raises LlmOffline"
  isOffline [ ^offline ]
  offline: aBoolean [ offline := aBoolean == true ]
  "an answer found wrong is not given again from the cache"
  forget: aRequest [ cache remove: aRequest key ]
  command [ ^command ]
  cache [ ^cache ]
  journal [ ^journal ]
  ask: aRequest [
    | hit t0 r text |
    hit := cache at: aRequest key.
    hit isNil ifFalse: [
      journal record: aRequest outcome: #ok answer: hit duration: 0 cached: true.
      ^LlmReply text: hit cached: true cost: nil duration: 0].
    offline ifTrue: [
      journal record: aRequest outcome: #offline answer: nil duration: 0 cached: false.
      ^LlmOffline signal: 'llm: offline, and the answer is not in the cache'].
    t0 := Delay millisecondClock.
    r := [command run: aRequest]
      on: LlmError do: [:e |
        journal record: aRequest outcome: ((e isKindOf: LlmTimeout) ifTrue: [#timeout] ifFalse: [#error]) answer: nil duration: Delay millisecondClock - t0 cached: false.
        e pass].
    text := r first copyFrom: 1 to: (r first size min: aRequest maxChars).
    cache at: aRequest key put: text.
    journal record: aRequest outcome: #ok answer: text duration: Delay millisecondClock - t0 cached: false.
    ^LlmReply text: text cached: false cost: (r at: 2) duration: Delay millisecondClock - t0
  ]
  askPrompt: aString [ ^(self ask: (LlmRequest prompt: aString)) text ]
]

"requires: Array Character Delay Dictionary Error Job Json JsonError Object OrderedCollection Sha256 String"
