TestCase subclass: AssistantTest [
  tearDown [ I18n locale: #fr ]
  testReadingNeverPreparesOrExecutesAnExample [
    | desktop assistant example prepared page |
    desktop := Desktop on: (Screen width: 100 height: 28).
    prepared := false.
    example := TutorialExample id: #readOnly title: 'Read only' source: 'self error: ''must not run''' check: [:v :s | false].
    example prepare: [:session | prepared := true].
    page := TutorialPage id: #readOnly title: 'Reading' topic: 'Test' text: 'Read, do not run.' examples: {example}.
    assistant := TutorialAssistant launchIn: desktop.
    [assistant visit: page.
     (self expect: prepared) to beFalse.
     (self expect: assistant reader source) to equal: page markdown.
     desktop draw]
      ensure: [assistant quit]
  ]
  testHistorySearchAndLanguagePreserveContent [
    | desktop assistant page text |
    desktop := Desktop on: (Screen width: 100 height: 28).
    assistant := TutorialAssistant launchIn: desktop.
    [page := TutorialPage id: #other title: 'Other' topic: 'Test' text: 'Other page' examples: #().
     assistant visit: page.
     assistant back.
     (self expect: assistant selectedPage id) to equal: #welcome.
     assistant forward.
     (self expect: assistant selectedPage) to equal: page.
     text := assistant reader source.
     I18n locale: #en. assistant languageChanged.
     (self expect: assistant reader source) to equal: text.
     assistant search text: 'SEND message'.
     assistant filterPages.
     (self expect: assistant pageList items first id) to equal: #welcome.
     (self expect: (assistant class actions at: #favorite) label) to equal: 'Favorite']
      ensure: [assistant quit]
  ]
  testProgressIsDataAndRoundTrips [
    | progress loaded path previous |
    (Fs exists: '/home') ifFalse: [Fs mkdir: '/home'].
    progress := TutorialProgress new. path := progress path.
    previous := (Fs exists: path) ifTrue: [Fs read: path] ifFalse: [nil].
    [progress toggleFavorite: #welcome. progress complete: #welcome. progress save.
     loaded := TutorialProgress new. loaded load.
     (self expect: (loaded favorites includes: #welcome)) to beTrue.
     (self expect: (loaded completed includes: #welcome)) to beTrue.
     Fs write: path with: 'Smalltalk quit'.
     (self expect: [TutorialProgress new load]) to raise: TutorialError]
      ensure: [previous isNil
        ifTrue: [(Fs exists: path) ifTrue: [Fs unlink: path]]
        ifFalse: [Fs write: path with: previous]]
  ]
  testCodeBracketsSurviveMarkdownAndRichText [
    | reader source lines |
    source := '[1 to: 3 do: [:i | [i + 1] value]]. ''[b]not markup[/b]'''.
    reader := MarkdownViewer new.
    reader markdown: '```smalltalk' , String lf , source , String lf , '```'.
    lines := reader plainLines: 80.
    (self expect: lines first) to equal: '  ' , source.
    reader markdown: '`[1 + 2] value`'.
    (self expect: (reader plainLines: 80) first) to equal: '[1 + 2] value'.
    (self expect: (RichText parse: '[b]bold[/b] [[literal]') plainText) to equal: 'bold [literal]'
  ]
  testToolActionsAreExplicitAndRestricted [
    | desktop assistant |
    desktop := Desktop on: (Screen width: 80 height: 24).
    assistant := TutorialAssistant launchIn: desktop.
    [(self expect: (assistant canUseTool: #workspace)) to beTrue.
     (self expect: (assistant canUseTool: #browse)) to beTrue.
     (self expect: (assistant canUseTool: #database)) to beFalse.
     (self expect: [assistant performTool: #quit]) to raise: TutorialError]
      ensure: [assistant quit]
  ]
  testAnExampleCanBeInterrupted [
    <timeout: 20000>
    | desktop assistant entered example |
    desktop := Desktop on: (Screen width: 80 height: 24).
    assistant := TutorialAssistant launchIn: desktop.
    entered := Semaphore new.
    example := TutorialExample id: #waiting title: 'Waiting' source: 'Semaphore new wait' check: [:v :s | true].
    example prepare: [:session | entered signal].
    [assistant visit: (TutorialPage id: #waiting title: 'Waiting' topic: 'Test' text: '' examples: {example}).
     assistant performTool: #check.
     entered wait.
     assistant interrupt.
     [assistant isRunning] whileTrue: [(Delay forMilliseconds: 1) wait].
     (self expect: assistant statusText) to equal: 'Exemple interrompu']
      ensure: [assistant quit]
  ]
]
