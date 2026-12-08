"Textes de l'interface : clés stables, paramètres nommés, anglais de référence et français."
Error subclass: TranslationError [ ]

Object subclass: I18n [
  Catalog := nil.
  Sources := nil.
  Current := #fr.
  Version := 0.
  "clés demandées sans traduction : une liste par domaine (un vat ne remplit pas celle de l'hôte)"
  Missing := DomainLocal new.
  ChangeHandler := nil.
  I18n class >> languages [ ^#(#fr #en) ]
  I18n class >> locale [ ^Current ]
  I18n class >> version [ ^Version ]
  I18n class >> locale: aSymbol [
    (self languages includes: aSymbol) ifFalse: [^TranslationError signal: 'unsupported UI language: ' , aSymbol asString].
    Current = aSymbol ifTrue: [^self].
    Current := aSymbol. Version := Version + 1.
    ChangeHandler isNil ifFalse: [ChangeHandler value]
  ]
  I18n class >> onChange: aBlock [ ChangeHandler := aBlock ]
  I18n class >> catalog [ ^Catalog ifNil: [Catalog := Dictionary new] ]
  I18n class >> sources [ ^Sources ifNil: [Sources := Dictionary new] ]
  I18n class >> register: key english: en french: fr [
    self registerMessage: key english: en french: fr.
    fr isNil ifFalse: [self sources at: fr put: key]
  ]
  I18n class >> registerMessage: key english: en french: fr [
    en isNil ifTrue: [^TranslationError signal: 'English translation required: ' , key asString].
    self catalog at: key put: {en. fr}
  ]
  I18n class >> keys [ ^self catalog keys ]
  I18n class >> missingKeys [ ^(Missing value ifNil: [#()]) asArray ]
  I18n class >> text: key [ ^self text: key arguments: #() ]
  I18n class >> text: key arguments: associations [
    | pair template |
    pair := self catalog at: key ifAbsent: [
      (Missing ifAbsentPut: [Set new]) add: key.
      ^'[missing: ' , key asString , ']'].
    template := pair at: (Current = #fr ifTrue: [2] ifFalse: [1]).
    template isNil ifTrue: [template := pair first].
    (template includes: ${) ifFalse: [^template].
    ^self format: template arguments: associations
  ]
  I18n class >> text: key count: n [
    ^self text: (key asString , (n = 1 ifTrue: ['.one'] ifFalse: ['.other'])) asSymbol
      arguments: {#count -> n}
  ]
  "Pont explicite pour les libellés historiques ; jamais appliqué au code ni aux données."
  I18n class >> ui: aString [
    | key |
    aString isNil ifTrue: [^nil].
    Current = #fr ifTrue: [^aString].
    key := self sources at: aString ifAbsent: [^aString].
    ^self text: key
  ]
  I18n class >> format: template arguments: associations [
    | out i j name pair |
    out := WriteStream on: String new.
    i := 1.
    [i <= template size] whileTrue: [
      (template at: i) = ${
        ifTrue: [
          j := template indexOf: $} startingAt: i + 1.
          j = 0 ifTrue: [^TranslationError signal: 'unclosed translation parameter'].
          name := (template copyFrom: i + 1 to: j - 1) asSymbol.
          pair := associations detect: [:a | a key = name] ifNone: [
            ^TranslationError signal: 'missing translation parameter: ' , name asString].
          out nextPutAll: pair value displayString.
          i := j + 1]
        ifFalse: [out nextPut: (template at: i). i := i + 1]].
    ^out contents
  ]
  I18n class >> preferencesPath [ ^Platform current uiPreferencesPath ]
  I18n class >> loadPreferences [
    | path |
    path := self preferencesPath.
    (path isNil or: [(Fs exists: path) not]) ifTrue: [^self].
    self locale: (Fs read: path) trimSeparators asSymbol
  ]
  I18n class >> savePreferences [
    | path dir |
    path := self preferencesPath.
    path isNil ifTrue: [^TranslationError signal: 'UI preferences path unavailable'].
    dir := Fs dirname: path.
    (Fs exists: dir) ifFalse: [Fs mkdir: dir].
    Fs write: path with: Current asString
  ]
]

Eval [
  I18n register: #'ui.file' english: 'File' french: 'Fichier'.
  I18n register: #'ui.edit' english: 'Edit' french: 'Édition'.
  I18n register: #'ui.help' english: 'Help' french: 'Aide'.
  I18n register: #'ui.language' english: 'Language' french: 'Langue'.
  I18n register: #'ui.items.one' english: '{count} item' french: '{count} élément'.
  I18n register: #'ui.items.other' english: '{count} items' french: '{count} éléments'
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary DomainLocal Error Fs Object Platform Set String WriteStream"
