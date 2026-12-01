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
  testPublishedExamples [
    <timeout: 30000>
    TutorialLibrary pages do: [:page |
      page prerequisites do: [:id | TutorialLibrary page: id].
      page examples do: [:example | | session |
        session := TutorialSession for: example.
        [session check] ensure: [session close]]]
  ]
  testWorkspaceUsesTheOriginalSourceAndOwnReceiver [
    <timeout: 20000>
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
]
