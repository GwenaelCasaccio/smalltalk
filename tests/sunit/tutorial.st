TestCase subclass: TutorialTest [
  sample: source check: aBlock [
    ^TutorialExample id: #test title: 'Test' source: source check: aBlock
  ]
  testDisplayedSourceIsExecuted [
    | example session |
    example := self sample: '20 + 22' check: [:value :s | value = 42].
    session := TutorialSession for: example.
    [(self expect: session check) to equal: 42.
     (self expect: (example markdown indexOfSubstring: example source) > 0) to beTrue]
      ensure: [session close]
  ]
  testCleanupAfterFailureAndReset [
    | session example cleaned |
    cleaned := 0.
    example := self sample: 'self error: ''expected''' check: [:v :s | false].
    example prepare: [:s | s onClose: [cleaned := cleaned + 1]].
    session := TutorialSession for: example.
    [(self expect: [session check]) to raise: Error] ensure: [session close].
    session close.
    (self expect: cleaned) to equal: 1.
    (self expect: [session evaluate]) to raise: TutorialError
  ]
  testFailedPreparationReleasesResources [
    | example cleaned |
    cleaned := false.
    example := self sample: '1' check: [:v :s | true].
    example prepare: [:s | s onClose: [cleaned := true]. s error: 'prepare failed'].
    (self expect: [TutorialSession for: example]) to raise: Error.
    (self expect: cleaned) to beTrue
  ]
  testFailedAssertionIsVisible [
    | session |
    session := TutorialSession for: (self sample: '1' check: [:v :s | v = 2]).
    [(self expect: [session check]) to raise: TutorialError] ensure: [session close]
  ]
  testLibrarySearchAndIdentity [
    (self expect: (TutorialLibrary search: 'SEND message') first id) to equal: #welcome.
    (self expect: [TutorialLibrary page: #unknown]) to raise: TutorialError.
    (self expect: [TutorialLibrary register: (TutorialLibrary page: #welcome)]) to raise: TutorialError
  ]
  publishedPages [ ^TutorialLibrary pages asArray ]
  testPublishedExamples: page [
    <data: #publishedPages>
    "(la page des types vérifie ses exemples par le vérificateur des types, plus lourd depuis les
     types extraits : plus de 30 s virtuelles sous les variantes du GC)"
    <timeout: 90000>
    page prerequisites do: [:id | TutorialLibrary page: id].
    page examples do: [:example | | session vat path |
      session := TutorialSession for: example.
      vat := session at: #vat ifAbsent: [nil].
      path := session at: #directory ifAbsent: [nil].
      [session check. session check.
       (self expect: (page markdown indexOfSubstring: example source) > 0) to beTrue.
       example targetSelector isNil ifFalse: [
         (self expect: (example targetClass ownMethodAt: example targetSelector) notNil) to beTrue]]
        ensure: [session close].
      vat isNil ifFalse: [(self expect: vat isDead) to beTrue].
      path isNil ifFalse: [(self expect: (Fs exists: path)) to beFalse]]
  ]
  "sous ST_GC_STEP=200 ST_GC_YOUNG=65536, le do-it seul prend environ 13,6 s virtuelles (master
   comme cette branche) : 20 s laissaient le test au bord de son délai"
  testWorkspaceUsesTheOriginalSourceAndOwnReceiver [
    <timeout: 60000>
    | desktop tools workspace example |
    desktop := Desktop on: (Screen width: 80 height: 24).
    example := self sample: 'self at: #answer put: 42' check: [:v :s | v = 42].
    tools := TutorialTools example: example in: desktop.
    [workspace := tools workspace.
     (self expect: workspace editor text) to equal: example source.
     (self expect: workspace evaluationReceiver class) to equal: TutorialSession.
     (self expect: workspace tutorialSession result) to equal: nil.
     workspace editor selectAllContent.
     workspace doIt.
     (self expect: (workspace tutorialSession at: #answer)) to equal: 42.
     (self expect: workspace history) to equal: nil]
      ensure: [tools reset].
    (self expect: workspace tutorialSession isClosed) to beTrue
  ]
  testRealBrowserAndInspector [
    <timeout: 15000>
    | desktop tools browser inspector |
    desktop := Desktop on: (Screen width: 80 height: 24).
    tools := TutorialTools example: (TutorialLibrary page: #welcome) examples first in: desktop.
    [browser := tools browse.
     (self expect: browser target reflectee) to equal: SmallInteger.
     (self expect: browser selList selectedItem) to equal: #*.
     inspector := tools inspect.
     (self expect: inspector object) to equal: 42]
      ensure: [tools reset].
    (self expect: desktop applications isEmpty) to beTrue
  ]
  testSpecializedToolsAndContextualHelp [
    <timeout: 30000>
    | desktop tools browser dbTool path assistant |
    desktop := Desktop on: (Screen width: 100 height: 28).
    tools := TutorialTools example: (TutorialLibrary page: #modules) examples first in: desktop.
    [browser := tools browseVat.
     (self expect: browser environment vat) to equal: (tools session at: #vat).
     (self expect: (browser environment classNamed: 'LearningCounter') notNil) to beTrue]
      ensure: [tools reset].
    tools := TutorialTools example: (TutorialLibrary page: #database) examples first in: desktop.
    [dbTool := tools database. path := dbTool directory.
     (self expect: (dbTool keys includes: #person)) to beTrue.
     assistant := desktop showTutorials.
     (self expect: (desktop applicationOfClass: TutorialAssistant) selectedPage id) to equal: #database.
     (desktop applicationOfClass: TutorialAssistant) quit]
      ensure: [tools reset].
    (self expect: dbTool db) to equal: nil.
    (self expect: (Fs exists: path)) to beFalse
  ]
]
