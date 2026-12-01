TestCase subclass: I18nTest [
  tearDown [ I18n locale: #fr ]
  testLanguages [
    I18n locale: #en.
    (self expect: (I18n text: #'ui.file')) to equal: 'File'.
    I18n locale: #fr.
    (self expect: (I18n text: #'ui.file')) to equal: 'Fichier'.
    (self expect: [I18n locale: #xx]) to raise: TranslationError
  ]
  testNamedParametersAndPlurals [
    I18n locale: #en.
    (self expect: (I18n text: #'ui.items' count: 0)) to equal: '0 items'.
    (self expect: (I18n text: #'ui.items' count: 1)) to equal: '1 item'.
    (self expect: (I18n text: #'ui.items' count: 2)) to equal: '2 items'.
    I18n locale: #fr.
    (self expect: (I18n text: #'ui.items' count: 2)) to equal: '2 éléments'.
    (self expect: (I18n format: '{b} then {a}' arguments: {#a -> 1. #b -> 2})) to equal: '2 then 1'.
    (self expect: [I18n format: '{missing}' arguments: #()]) to raise: TranslationError.
    (self expect: [I18n format: '{' arguments: #()]) to raise: TranslationError
  ]
  testMissingKeyIsVisible [
    (self expect: (I18n text: #'test.unknown')) to equal: '[missing: test.unknown]'.
    (self expect: (I18n missingKeys includes: #'test.unknown')) to beTrue
  ]
  testLegacyLabelsAreExplicit [
    I18n locale: #en.
    (self expect: (I18n ui: 'Fichier')) to equal: 'File'.
    (self expect: (I18n ui: 'my document')) to equal: 'my document'
  ]
  testEnglishFallback [
    I18n register: #'test.englishOnly' english: 'Example' french: nil.
    (self expect: (I18n text: #'test.englishOnly')) to equal: 'Example'
  ]
  testLiveActionsKeepTheirIdentityAndKeymap [
    | action keymap editor |
    action := Workspace actions at: #doIt.
    keymap := Workspace keymap.
    editor := TextView new text: 'Fichier'.
    I18n locale: #en.
    (self expect: (Workspace actions at: #quitApplication) label) to equal: 'Quit application'.
    (self expect: (Workspace actions at: #doIt) == action) to beTrue.
    (self expect: Workspace keymap == keymap) to beTrue.
    (self expect: editor text) to equal: 'Fichier'.
    (self expect: (AppDescriptor forClass: Browser) name) to equal: 'Navigateur de classes'.
    (self expect: (AppDescriptor forClass: Browser) displayName) to equal: 'Class browser'
  ]
  testEnglishMenuMnemonics [
    | menu chosen keys |
    I18n locale: #en.
    chosen := nil.
    menu := PopupMenu entries: {'Close' -> [chosen := #close]. 'Commands' -> [chosen := #commands]. 'Copy' -> [chosen := #copy]}.
    keys := menu mnemonics.
    (self expect: keys asSet size) to equal: 3.
    menu handleKey: (keys at: 2) value.
    (self expect: chosen) to equal: #commands
  ]
  testLanguageChangesFooterAndNarrowMenu [
    | desktop screen before segments |
    screen := Screen width: 35 height: 12.
    desktop := Desktop on: screen.
    before := desktop footerText.
    I18n locale: #en.
    (self expect: (desktop footerText indexOfSubstring: 'help') > 0) to beTrue.
    (self expect: desktop footerText = before) to beFalse.
    Workspace launchIn: desktop.
    segments := desktop topBarSegments select: [:s | (s at: 3) == #menu].
    (self expect: (segments allSatisfy: [:s | (s at: 2) = (Utf8 columnsOf: (s at: 5))])) to beTrue.
    desktop draw.
    (self expect: (PromptBox confirm: 'Continue?') label) to equal: 'Continue? (y/n) '
  ]
  testDialogCancelIsNotEditorUndo [
    | dialog cancel |
    dialog := Dialog title: 'Test' body: Label new.
    cancel := dialog addButton: 'Annuler' value: nil.
    I18n locale: #en.
    (self expect: cancel label) to equal: 'Cancel'.
    (self expect: (TextEditor actions at: #undo) label) to equal: 'Undo'.
    I18n locale: #fr.
    (self expect: cancel label) to equal: 'Annuler'
  ]
  testWebPreferencesDoNotNeedAHomeEnvironment [
    (self expect: WebPlatform new uiPreferencesPath) to equal: '/.st/ui-language'.
    (self expect: WebPlatform new assistantPreferencesPath) to equal: '/.st/tutorial-progress'
  ]
  testPreferenceRoundTrip [
    | path previous |
    (Fs exists: '/home') ifFalse: [Fs mkdir: '/home'].
    path := I18n preferencesPath.
    previous := (Fs exists: path) ifTrue: [Fs read: path] ifFalse: [nil].
    [I18n locale: #en. I18n savePreferences. I18n locale: #fr. I18n loadPreferences.
     (self expect: I18n locale) to equal: #en]
      ensure: [previous isNil
        ifTrue: [(Fs exists: path) ifTrue: [Fs unlink: path]]
        ifFalse: [Fs write: path with: previous]]
  ]
]
