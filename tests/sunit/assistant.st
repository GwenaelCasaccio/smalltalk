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
     (self expect: [TutorialProgress new load]) to raise: TutorialError.
     Fs write: path with: 'tutorial-progress 1' , String lf , 'favorite welcome' , String lf , 'complete missing'.
     loaded := TutorialProgress new.
     (self expect: [loaded load]) to raise: TutorialError.
     (self expect: loaded favorites isEmpty) to beTrue]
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
  testNarrowEnglishAssistant [
    | desktop assistant |
    I18n locale: #en.
    desktop := Desktop on: (Screen width: 40 height: 12).
    assistant := TutorialAssistant launchIn: desktop.
    [desktop draw.
     (self expect: assistant reader source) to equal: (TutorialLibrary page: #welcome) markdown.
     (self expect: assistant exampleList selectedItem source) to equal: '6 * 7']
      ensure: [assistant quit]
  ]
  testCleanupContinuesAfterAnError [
    | desktop assistant first second cleaned one two |
    cleaned := 0.
    first := TutorialExample id: #cleanupOne title: 'One' source: '1' check: [:v :s | true].
    second := TutorialExample id: #cleanupTwo title: 'Two' source: '2' check: [:v :s | true].
    {first. second} do: [:example |
      example prepare: [:session | session onClose: [
        cleaned := cleaned + 1. TutorialError signal: 'cleanup failed']]].
    desktop := Desktop on: (Screen width: 80 height: 24).
    assistant := TutorialAssistant launchIn: desktop.
    [assistant visit: (TutorialPage id: #cleanup title: 'Cleanup' topic: 'Test' text: '' examples: {first. second}).
     one := assistant controller session.
     assistant exampleList selectSilently: 2.
     two := assistant controller session.
     (self expect: [assistant closeExamples]) to raise: TutorialError.
     (self expect: cleaned) to equal: 2.
     (self expect: (one isClosed and: [two isClosed])) to beTrue.
     assistant closeExamples.
     (self expect: cleaned) to equal: 2]
      ensure: [assistant quit]
  ]
]
