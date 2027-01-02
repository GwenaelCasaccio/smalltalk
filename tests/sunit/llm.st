"Language model client (89-llm.st, Apprendre step 5). The commands are the simulated programs of
 MemFs: cat (answers its input), echo (answers its arguments), sleep (never answers), warn (fails
 with a message on stderr), and a missing program. No real model, no network."

TestCase subclass: LlmTest [
  cat [ ^LlmCommand argv: #('cat') format: #text ]
  "cat of a JSON text: the answer of the Claude CLI, as it prints it"
  jsonCat [ ^LlmCommand argv: #('cat') format: #json ]

  testTextCommandAnswersItsInput [
    | c r |
    c := LlmClient command: self cat.
    r := c ask: (LlmRequest system: 'Tu es un professeur.' prompt: 'Explique 2x + 2 = 2(x + 1).').
    (self expect: r text) to equal: 'Tu es un professeur.' , (String with: Character lf with: Character lf) , 'Explique 2x + 2 = 2(x + 1).'.
    (self expect: r isCached) to beFalse
  ]
  testPromptGoesOnStandardInputNotOnTheCommandLine [
    | cmd r |
    cmd := LlmCommand claude.
    r := LlmRequest system: 'S' prompt: 'secret question' model: 'claude-test' maxChars: 100.
    (self expect: ((cmd argvFor: r) includes: 'secret question')) to beFalse.
    (self expect: (cmd argvFor: r) , #()) to equal: #('claude' '-p' '--output-format' 'json' '--max-turns' '1' '--tools' '' '--strict-mcp-config' '--no-session-persistence' '--model' 'claude-test' '--system-prompt' 'S').
    (self expect: (cmd inputFor: r)) to equal: 'secret question'
  ]
  testJsonAnswerOfTheClaudeCli [
    | c r |
    c := LlmClient command: self jsonCat.
    r := c ask: (LlmRequest prompt: '{"type":"result","is_error":false,"result":"La réponse.\n","total_cost_usd":0.002}').
    (self expect: r text) to equal: 'La réponse.'.
    (self expect: r costUsd) to equal: 0.002
  ]
  testJsonErrors [
    | c |
    c := LlmClient command: self jsonCat.
    #('not json' '[1,2]' '{"is_error":true,"result":"x"}' '{"result":3}') do: [:p |
      (self expect: [c ask: (LlmRequest prompt: p)]) to raise: LlmError].
    (self expect: (c journal entries collect: [:e | e outcome]) asArray) to equal: #(#error #error #error #error)
  ]
  testCacheAnswersTheSameRequestOnce [
    | c a b |
    c := LlmClient command: self cat.
    a := c ask: (LlmRequest prompt: 'question').
    b := c ask: (LlmRequest prompt: 'question').
    (self expect: b text) to equal: a text.
    (self expect: b isCached) to beTrue.
    (self expect: c journal calls size) to equal: 1.
    (self expect: c journal size) to equal: 2.
    "another model or bound is another request"
    (self expect: (c ask: (LlmRequest system: '' prompt: 'question' model: nil maxChars: 3)) isCached) to beFalse
  ]
  testAnswerIsCutToTheRequestBound [
    | c |
    c := LlmClient command: self cat.
    (self expect: (c ask: (LlmRequest system: '' prompt: 'abcdefghij' model: nil maxChars: 4)) text) to equal: 'abcd'
  ]
  testTimeoutKillsTheCommand [
    | cmd c |
    cmd := LlmCommand argv: #('sleep' '1000') format: #text.
    cmd timeoutMs: 500.
    c := LlmClient command: cmd.
    (self expect: [c ask: (LlmRequest prompt: 'x')]) to raise: LlmTimeout.
    (self expect: c journal entries last outcome) to equal: #timeout.
    (self expect: c cache size) to equal: 0
  ]
  testOutputBound [
    | cmd |
    cmd := self cat.
    cmd maxBytes: 10.
    (self expect: [(LlmClient command: cmd) ask: (LlmRequest prompt: 'more than ten bytes')]) to raise: LlmError
  ]
  testFailingCommand [
    | c |
    c := LlmClient command: (LlmCommand argv: #('warn' 'quota') format: #text).
    (self expect: [c ask: (LlmRequest prompt: 'x')]) to raise: LlmError.
    (self expect: ([c ask: (LlmRequest prompt: 'x')] on: LlmError do: [:e | e messageText])) to equal: 'llm: warn exited with 3: quota'
  ]
  testMissingCommand [
    (self expect: [(LlmClient command: (LlmCommand argv: #('no-such-llm') format: #text)) ask: (LlmRequest prompt: 'x')]) to raise: LlmError
  ]
  testJournalKeepsCutTexts [
    | c e |
    c := LlmClient command: self cat.
    c ask: (LlmRequest prompt: (String new: 5000 withAll: $a)).
    e := c journal entries first.
    (self expect: e prompt size) to equal: 2000.
    (self expect: e promptChars) to equal: 5000.
    (self expect: e answerChars) to equal: 4000.
    (self expect: e outcome) to equal: #ok
  ]
  testJournalIsBounded [
    | j |
    j := LlmJournal limit: 3 chars: 10.
    1 to: 5 do: [:i | j record: (LlmRequest prompt: i printString) outcome: #ok answer: 'a' duration: 1 cached: false].
    (self expect: (j entries collect: [:e | e prompt]) asArray) to equal: #('3' '4' '5')
  ]
  testMemoryCacheForgetsTheOldest [
    | k |
    k := LlmCache limit: 2.
    k at: 'a' put: '1'; at: 'b' put: '2'; at: 'c' put: '3'.
    (self expect: {k at: 'a'. k at: 'b'. k at: 'c'}) to equal: {nil. '2'. '3'}
  ]
  testCacheInAnObjectDB [
    | db k |
    db := ObjectDB openUnshared: '/llmcache'.
    [k := LlmCache on: db.
     (LlmClient command: self cat cache: k) ask: (LlmRequest prompt: 'kept')] ensure: [db close].
    db := ObjectDB openUnshared: '/llmcache'.
    [k := LlmCache on: db.
     (self expect: ((LlmClient command: self cat cache: k) ask: (LlmRequest prompt: 'kept')) isCached) to beTrue] ensure: [db close]
  ]

  testReplayAnswersInTurn [
    | r c |
    r := LlmReplay answers: #('un' 'deux').
    c := LlmClient command: r.
    (self expect: {c askPrompt: 'a'. c askPrompt: 'b'. c askPrompt: 'c'}) to equal: #('un' 'deux' 'deux').
    (self expect: (r requests collect: [:q | q prompt])) to equal: #('a' 'b' 'c')
  ]
  testOfflineAnswersFromTheCacheOnly [
    | c |
    c := LlmClient command: (LlmReplay answers: #('réponse')).
    c askPrompt: 'connue'.
    c offline: true.
    (self expect: (c askPrompt: 'connue')) to equal: 'réponse'.
    (self expect: [c askPrompt: 'nouvelle']) to raise: LlmOffline.
    (self expect: c journal entries last outcome) to equal: #offline
  ]
  testForgetDropsAWrongAnswer [
    | r c q |
    r := LlmReplay answers: #('faux' 'juste').
    c := LlmClient command: r.
    q := LlmRequest prompt: 'question'.
    (self expect: (c ask: q) text) to equal: 'faux'.
    c forget: q.
    (self expect: (c ask: q) text) to equal: 'juste'.
    (self expect: (c ask: q) isCached) to beTrue
  ]

  badRequests [
    ^{
      'empty prompt' -> [LlmRequest prompt: ''].
      'not a text' -> [LlmRequest prompt: 3].
      'too long' -> [LlmRequest prompt: (String new: 200001 withAll: $a)].
      'model with a space' -> [LlmRequest system: '' prompt: 'x' model: 'a b' maxChars: 10].
      'model as an option' -> [LlmRequest system: '' prompt: 'x' model: '--tools=Bash' maxChars: 10].
      'model as a short option' -> [LlmRequest system: '' prompt: 'x' model: '-x' maxChars: 10].
      'bound' -> [LlmRequest system: '' prompt: 'x' model: nil maxChars: 0].
      'command' -> [LlmCommand argv: #() format: #text].
      'format' -> [LlmCommand argv: #('cat') format: #xml].
      'timeout' -> [LlmCommand claude timeoutMs: 0]}
  ]
  testBadRequest: anAssociation [
    <data: #badRequests>
    (self expect: anAssociation value) to raise: LlmError
  ]
]
