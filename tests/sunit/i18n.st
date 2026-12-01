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
