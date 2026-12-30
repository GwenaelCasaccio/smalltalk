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
     (self expect: assistant reader source) to equal: (assistant markdownFor: page).
     desktop draw]
      ensure: [assistant quit]
  ]
  testHistorySearchAndLanguagePreserveContent [
    "(about 3.5 to 4.5 virtual seconds under ST_GC_STEP=200 ST_GC_YOUNG=65536: the default 5 s left it
      at the edge)"
    <timeout: 20000>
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
  testMarkdownLinksWrapAndActivate [
    | reader activated |
    reader := MarkdownViewer new.
    reader markdown: '[one two](x:1) and `code [a](b)` then [three](y:2)'.
    (self expect: (reader linkTargets: 80) asArray) to equal: #('x:1' 'y:2').
    (self expect: (reader plainLines: 80) first) to equal: 'one two and code [a](b) then three'.
    (self expect: ((reader linksFor: 80) first copyFrom: 1 to: 3)) to equal: #(1 0 7).
    "un libellé de lien n'est jamais coupé, et sa syntaxe ne compte pas dans la largeur"
    (self expect: (reader plainLines: 8) first) to equal: 'one two'.
    reader markdown: '[a](x:1) [b](x:2)'.
    reader bounds: (Rect x: 0 y: 0 width: 40 height: 5).
    activated := OrderedCollection new.
    reader onLink: [:target | activated add: target].
    (self expect: reader wantsTab) to beTrue.
    reader handleKey: Key tab. reader handleKey: Key tab.
    (self expect: reader wantsTab) to beFalse.
    reader handleKey: Key enter.
    reader handleMouse: (MouseEvent button: 0 action: 1 x: 0 y: 0).
    reader handleMouse: (MouseEvent button: 0 action: 1 x: 1 y: 0).
    (self expect: activated asArray) to equal: #('x:2' 'x:1').
    reader focused: false.
    (self expect: reader focusedLink) to equal: 0
  ]
  testClassesAndMethodsBecomeLinks [
    | linker |
    linker := TutorialLinks new.
    (self expect: (linker link: 'Call Object>>#new, use an Array.')) to equal:
      'Call [Object>>#new](cls:Object>>new), use an [Array](cls:Array).'.
    (self expect: (linker link: 'Set is a word here. `Array` and [x](y:z) stay.')) to equal:
      'Set is a word here. `Array` and [x](y:z) stay.'.
    (self expect: (linker link: 'Then OrderedCollection grows; a Dictionary copy shares.')) to equal:
      'Then [OrderedCollection](cls:OrderedCollection) grows; a [Dictionary copy](cls:Dictionary>>copy) shares.'.
    (self expect: (linker link: 'See TutorialCounter class>>new and Object>>noSuchSelector.')) to equal:
      'See [TutorialCounter class>>new](meta:TutorialCounter>>new) and [Object](cls:Object)>>noSuchSelector.'.
    (self expect: (linker link: 'NoSuchClassHere stays.')) to equal: 'NoSuchClassHere stays.'.
    (self expect: (linker link: 'type ''String'', #Array, $A and Set<Array> stay.')) to equal:
      'type ''String'', #Array, $A and [Set](cls:Set)<Array> stay.'
  ]
  testRunPageAndReferenceLinks [
    <timeout: 20000>
    | desktop assistant browser |
    desktop := Desktop on: (Screen width: 100 height: 30).
    assistant := TutorialAssistant launchIn: desktop.
    [(self expect: (assistant reader linkTargets: 80) asArray) to equal: #('cls:Workspace' 'run:messages' 'open:messages' 'browse:messages' 'page:basics').
     assistant openLink: 'run:messages'.
     [assistant isRunning] whileTrue: [(Delay forMilliseconds: 1) wait].
     (self expect: (assistant result: assistant exampleList selectedItem)) to equal: #(true '42').
     (self expect: (assistant reader source indexOfSubstring: '✓ 42') > 0) to beTrue.
     (self expect: (assistant addressOf: 'Object>>new' meta: false)) to equal:
       ((TutorialLinks new resolve: Object meta: false selector: 'new') name asString , '>>new').
     (self expect: (assistant addressOf: 'TutorialCounter>>incrementBy:' meta: false)) to equal: 'TutorialCounter>>incrementBy:'.
     (self expect: (assistant addressOf: 'Object>>noSuchSelector' meta: false)) to beNil.
     browser := assistant openReference: 'TutorialCounter>>incrementBy:' meta: false.
     [(self expect: (browser sync: [browser location selector])) to equal: #incrementBy:]
       ensure: [browser quit].
     assistant visit: (TutorialLibrary page: #objects).
     (self expect: ((assistant reader linkTargets: 80) includes: 'page:basics')) to beTrue.
     (self expect: ((assistant reader linkTargets: 80) includes: 'cls:TutorialCounter')) to beTrue.
     assistant openLink: 'page:basics'.
     (self expect: assistant selectedPage id) to equal: #basics.
     assistant resetExamples.
     (self expect: (assistant reader source indexOfSubstring: '✓') = 0) to beTrue]
      ensure: [assistant quit]
  ]
  testContextualPagesOrderAndNextLink [
    | ordered topics desktop assistant |
    (self expect: (TutorialAssistant pageIdFor: nil)) to equal: #welcome.
    (self expect: (TutorialAssistant pageIdFor: Debugger basicNew)) to equal: #exceptions.
    (self expect: (TutorialAssistant pageIdFor: ShellTool basicNew)) to equal: #shell.
    "une sous-classe prend la page de sa superclasse"
    (self expect: (TutorialAssistant pageIdFor: TutorialWorkspace basicNew)) to equal: #tools.
    (self expect: (TutorialAssistant pageIdFor: TutorialNotes basicNew)) to equal: #welcome.
    TutorialAssistant contextPages do: [:entry |
      (self expect: (Smalltalk includesKey: entry first asSymbol)) to beTrue.
      (self expect: (TutorialLibrary page: (entry at: 2)) notNil) to beTrue].
    ordered := ((TutorialAssistant orderedPages: TutorialLibrary pages) collect: [:e | e at: 3]) asArray.
    (self expect: ordered size) to equal: TutorialLibrary pages size.
    (self expect: ordered first id) to equal: #welcome.
    topics := ordered collect: [:p | TutorialAssistant topicOrder indexOf: p topic].
    (self expect: (topics allSatisfy: [:i | i > 0])) to beTrue.
    (self expect: ((1 to: topics size - 1) allSatisfy: [:i | (topics at: i) <= (topics at: i + 1)])) to beTrue.
    (self expect: (TutorialAssistant nextPageAfter: ordered last)) to beNil.
    desktop := Desktop on: (Screen width: 100 height: 28).
    assistant := TutorialAssistant launchIn: desktop.
    [(self expect: assistant pageList items first id) to equal: #welcome.
     (self expect: (assistant reader linkTargets: 80) last) to equal: 'page:' , (ordered at: 2) id asString.
     assistant openLink: (assistant reader linkTargets: 80) last.
     (self expect: assistant selectedPage) to equal: (ordered at: 2)]
      ensure: [assistant quit]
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
     (self expect: assistant reader source) to equal: (assistant markdownFor: (TutorialLibrary page: #welcome)).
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
