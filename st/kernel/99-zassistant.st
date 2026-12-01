Object subclass: TutorialProgress [
  | favorites completed |
  TutorialProgress class >> new [ ^self basicNew initialize ]
  initialize [ favorites := Set new. completed := Set new ]
  favorites [ ^favorites ]
  completed [ ^completed ]
  toggleFavorite: id [ (favorites includes: id) ifTrue: [favorites remove: id] ifFalse: [favorites add: id] ]
  complete: id [ completed add: id ]
  path [ ^Platform current assistantPreferencesPath ]
  load [
    | text lines loadedFavorites loadedCompleted |
    (self path isNil or: [(Fs exists: self path) not]) ifTrue: [^self].
    text := Fs read: self path.
    text size > 65536 ifTrue: [^TutorialError signal: 'Tutorial progress file is too large'].
    lines := text splitLines.
    loadedFavorites := Set new. loadedCompleted := Set new.
    (lines isEmpty or: [lines first ~= 'tutorial-progress 1']) ifTrue: [^TutorialError signal: 'Invalid tutorial progress file'].
    (lines copyFrom: 2 to: lines size) do: [:line | | parts id |
      parts := line substrings.
      (parts size ~= 2 or: [(#('favorite' 'complete') includes: parts first) not]) ifTrue: [
        ^TutorialError signal: 'Invalid tutorial progress entry'].
      id := (TutorialLibrary pages detect: [:page | page id asString = (parts at: 2)] ifNone: [
        ^TutorialError signal: 'Unknown tutorial in progress file']) id.
      (parts first = 'favorite' ifTrue: [loadedFavorites] ifFalse: [loadedCompleted]) add: id].
    favorites := loadedFavorites. completed := loadedCompleted
  ]
  save [
    | out dir |
    self path isNil ifTrue: [^TutorialError signal: 'Tutorial preferences path unavailable'].
    dir := Fs dirname: self path.
    (Fs exists: dir) ifFalse: [Fs mkdir: dir].
    out := WriteStream on: String new.
    out nextPutAll: 'tutorial-progress 1'; nl.
    TutorialLibrary pages do: [:page |
      (favorites includes: page id) ifTrue: [out nextPutAll: 'favorite '; nextPutAll: page id asString; nl].
      (completed includes: page id) ifTrue: [out nextPutAll: 'complete '; nextPutAll: page id asString; nl]].
    Fs write: self path with: out contents
  ]
]

Application subclass: TutorialAssistant [
  | pageList exampleList reader search status selectedPage visits position learning controllers job passed onlyFavorites |
  TutorialAssistant class >> appName [ ^'Assistant' ]
  TutorialAssistant class >> appDescription [ ^'Tutoriels Smalltalk interactifs' ]
  TutorialAssistant class >> appCategory [ ^'Développement' ]
  TutorialAssistant class >> appInitial [ ^$B ]
  TutorialAssistant class >> isSingleInstance [ ^true ]
  TutorialAssistant class >> defineActions: a [
    super defineActions: a.
    (a name: #back label: 'Précédent' do: [:app | app back]) category: 'Navigation'; enabled: [:app | app canGoBack].
    (a name: #forward label: 'Suivant' do: [:app | app forward]) category: 'Navigation'; enabled: [:app | app canGoForward].
    (a name: #search label: 'Rechercher' do: [:app | app mainWindow focusView: app search]) category: 'Navigation'.
    (a name: #favorite label: 'Favori' do: [:app | app toggleFavorite]) category: 'Navigation'; checked: [:app | app isFavorite].
    (a name: #favorites label: 'Favoris seulement' do: [:app | app toggleFavorites]) category: 'Navigation'.
    #(#(#workspace 'Workspace') #(#browse 'Navigateur') #(#inspect 'Inspecter le résultat') #(#debug 'Déboguer')
      #(#check 'Vérifier') #(#vats 'Vats légers') #(#browseVat 'Navigateur du vat') #(#database 'Objets (base)'))
      do: [:pair |
        (a name: pair first label: (pair at: 2) do: [:app | app performTool: pair first])
          category: 'Exemples'; enabled: [:app | app canUseTool: pair first]].
    (a name: #interrupt label: 'Interrompre' do: [:app | app interrupt]) category: 'Exemples'; enabled: [:app | app isRunning].
    (a name: #reset label: 'Réinitialiser les exemples' do: [:app | app resetExamples]) category: 'Exemples'
  ]
  TutorialAssistant class >> defineKeys: k [
    super defineKeys: k.
    #(#('Alt-Left' #back) #('Alt-Right' #forward) #('Ctrl-F' #search) #('Ctrl-B' #favorite)
      #('Ctrl-O' #workspace) #('Ctrl-D' #check) #('Ctrl-C' #interrupt))
      do: [:pair | k bind: pair first to: (pair at: 2)]
  ]
  start [
    | left right body |
    super start.
    learning := TutorialProgress new.
    controllers := IdentityDictionary new. passed := Set new. onlyFavorites := false.
    visits := OrderedCollection new. position := 0.
    search := Input new.
    search on: #changed do: [:event | self filterPages].
    pageList := ListView new.
    pageList displayBlock: [:page | self labelOf: page].
    pageList onSelect: [:page | page isNil ifFalse: [self visit: page]].
    exampleList := ListView new.
    exampleList displayBlock: [:example | example title].
    exampleList onOpen: [:example | self performTool: #workspace].
    reader := MarkdownViewer new.
    status := Label text: ''.
    left := (SplitView vertical: {search. pageList}) weights: #(-1 1); yourself.
    right := (SplitView vertical: {reader. exampleList}) weights: #(4 1); yourself.
    body := (SplitView horizontal: {left. right}) weights: #(1 3); yourself.
    self open: ((SplitView vertical: {body. status}) weights: #(1 -1); yourself) title: 'Assistant'.
    self mainWindow onClose: [:window | self closeExamples].
    self filterPages.
    self visit: (TutorialLibrary page: #welcome).
    self languageChanged.
    [learning load. self filterPages] on: Error do: [:error | status text: error messageText]
  ]
  search [ ^search ]
  pageList [ ^pageList ]
  exampleList [ ^exampleList ]
  reader [ ^reader ]
  selectedPage [ ^selectedPage ]
  progress [ ^learning ]
  statusText [ ^status text ]
  isRunning [ ^job notNil and: [job isRunning] ]
  canUseTools [ ^self isRunning not and: [exampleList notNil and: [exampleList selectedItem notNil]] ]
  canUseTool: selector [
    self canUseTools ifFalse: [^false].
    selector == #browse ifTrue: [^exampleList selectedItem targetClass notNil].
    (#(#vats #browseVat #database) includes: selector) ifTrue: [^exampleList selectedItem tools includes: selector].
    ^true
  ]
  labelOf: page [
    ^((learning favorites includes: page id) ifTrue: ['* '] ifFalse: ['']) ,
      ((learning completed includes: page id) ifTrue: ['+ '] ifFalse: ['']) , page topic , ' / ' , page title
  ]
  filterPages [
    | found |
    found := TutorialLibrary search: search text.
    onlyFavorites ifTrue: [found := found select: [:page | learning favorites includes: page id]].
    pageList items: found.
    pageList selectSilently: (found asArray indexOf: selectedPage).
    pageList invalidate
  ]
  visit: aPage [
    selectedPage == aPage ifTrue: [^self].
    [visits size > position] whileTrue: [visits removeLast].
    visits add: aPage. position := visits size.
    self showPage: aPage
  ]
  showPage: aPage [
    selectedPage := aPage.
    reader markdown: aPage markdown.
    exampleList items: aPage examples.
    exampleList selectSilently: (aPage examples isEmpty ifTrue: [0] ifFalse: [1]).
    self filterPages.
    self mainWindow focusView: reader
  ]
  canGoBack [ ^position > 1 ]
  canGoForward [ ^position < visits size ]
  back [ self canGoBack ifTrue: [position := position - 1. self showPage: (visits at: position)] ]
  forward [ self canGoForward ifTrue: [position := position + 1. self showPage: (visits at: position)] ]
  isFavorite [ ^selectedPage notNil and: [learning favorites includes: selectedPage id] ]
  toggleFavorite [
    selectedPage isNil ifTrue: [^self].
    learning toggleFavorite: selectedPage id.
    self filterPages.
    self saveProgress
  ]
  toggleFavorites [ onlyFavorites := onlyFavorites not. self filterPages ]
  saveProgress [ [learning save] on: Error do: [:error | status text: error messageText] ]
  controller [
    | example |
    example := exampleList selectedItem.
    example isNil ifTrue: [^TutorialError signal: 'Select an example first'].
    ^controllers at: example ifAbsent: [controllers at: example put: (TutorialTools example: example in: desktop)]
  ]
  performTool: selector [
    | controller page example |
    (#(#workspace #browse #inspect #debug #check #vats #browseVat #database) includes: selector) ifFalse: [
      ^TutorialError signal: 'Unknown tutorial action'].
    (self canUseTool: selector) ifFalse: [^self].
    controller := self controller. page := selectedPage. example := exampleList selectedItem.
    status text: (I18n text: #'assistant.running').
    job := ToolJob run: [
      [[Array with: true with: (controller perform: selector)]
        on: UserInterrupt do: [:interrupt | Array with: false with: (I18n text: #'assistant.interrupted')]]
        on: Error do: [:error | Array with: false with: error messageText]]
      in: desktop grace: 0 then: [:answer |
        job := nil.
        answer first
          ifTrue: [
            status text: (I18n text: #'assistant.done').
            selector == #check ifTrue: [
              passed add: example.
              (page examples allSatisfy: [:each | passed includes: each]) ifTrue: [learning complete: page id. self saveProgress].
              self filterPages]]
          ifFalse: [status text: (answer at: 2)]]
  ]
  interrupt [ job isNil ifFalse: [job interrupt] ]
  closeExamples [
    | failure |
    job isNil ifFalse: [job abort. job := nil].
    failure := self closeNextExample.
    failure isNil ifFalse: [failure signal]
  ]
  closeNextExample [
    | example controller failure remainingFailure |
    controllers isEmpty ifTrue: [^nil].
    example := controllers keys first.
    controller := controllers removeKey: example.
    [[controller reset] on: Error do: [:error | failure := error]]
      ensure: [remainingFailure := self closeNextExample].
    ^failure ifNil: [remainingFailure]
  ]
  resetExamples [ self closeExamples. status text: (I18n text: #'assistant.reset') ]
  languageChanged [
    super languageChanged.
    search isNil ifFalse: [
      search placeholder: (I18n text: #'assistant.search').
      self isRunning ifFalse: [status text: (I18n text: #'assistant.ready')]]
  ]
]

Platform extend [
  assistantPreferencesPath [
    | path |
    path := self uiPreferencesPath.
    ^path isNil ifTrue: [nil] ifFalse: [(Fs dirname: path) , '/tutorial-progress']
  ]
]

Desktop extend [
  showTutorials [
    | context page |
    context := self activeApplication.
    page := context isNil ifTrue: [#welcome] ifFalse: [
      context class == VatTool ifTrue: [#vats] ifFalse: [
      context class == DbTool ifTrue: [#database] ifFalse: [
      context class == Browser ifTrue: [#tools] ifFalse: [#welcome]]]].
    self showTutorialPage: ((TutorialLibrary pages anySatisfy: [:p | p id = page]) ifTrue: [page] ifFalse: [#welcome])
  ]
  showTutorialPage: id [
    | assistant |
    assistant := TutorialAssistant launchIn: self.
    assistant post: [assistant visit: (TutorialLibrary page: id)].
    ^assistant
  ]
]

Eval [
  I18n register: #'assistant.search' english: 'Search tutorials…' french: 'Rechercher les tutoriels…'.
  I18n register: #'assistant.ready' english: 'Read a page, then choose an example. Shift-F1: tutorials; F1: shortcuts.'
    french: 'Lisez une page, puis choisissez un exemple. Maj-F1 : tutoriels ; F1 : raccourcis.'.
  I18n register: #'assistant.running' english: 'Running… Ctrl-C to interrupt' french: 'Exécution… Ctrl-C pour interrompre'.
  I18n register: #'assistant.done' english: 'Done' french: 'Terminé'.
  I18n register: #'assistant.reset' english: 'Example sessions reset' french: 'Sessions des exemples réinitialisées'.
  I18n register: #'assistant.interrupted' english: 'Example interrupted' french: 'Exemple interrompu'.
  #(
    #(tutorials 'Tutoriels' 'Tutorials') #(tutorialsMenu 'Tutoriels (Shift-F1)' 'Tutorials (Shift-F1)')
    #(assistantDescription 'Tutoriels Smalltalk interactifs' 'Interactive Smalltalk tutorials')
    #(previous 'Précédent' 'Previous') #(favorite 'Favori' 'Favorite') #(favorites 'Favoris seulement' 'Favorites only')
    #(examples 'Exemples' 'Examples') #(browseVat 'Navigateur du vat' 'Vat browser')
    #(resetExamples 'Réinitialiser les exemples' 'Reset examples')
  ) do: [:entry | I18n register: ('assistant.' , entry first asString) asSymbol english: (entry at: 3) french: (entry at: 2)].
  Application register: TutorialAssistant
]
