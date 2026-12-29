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
  | pageList exampleList reader search status selectedPage visits position learning controllers job passed onlyFavorites results linker |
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
    controllers := IdentityDictionary new. passed := Set new. onlyFavorites := false. results := IdentityDictionary new.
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
    reader onLink: [:target | self openLink: target].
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
  isRunning [ | j | j := job. ^j notNil and: [j isRunning] ]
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
    found := ((self class orderedPages: (TutorialLibrary search: search text)) collect: [:e | e at: 3]) asArray.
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
    reader markdown: (self markdownFor: aPage).
    exampleList items: aPage examples.
    exampleList selectSilently: (aPage examples isEmpty ifTrue: [0] ifFalse: [1]).
    self filterPages.
    self mainWindow focusView: reader
  ]
  "--- page affichée : texte lié, puis chaque exemple avec ses actions et son dernier résultat"
  linker [ ^linker ifNil: [linker := TutorialLinks new] ]
  markdownFor: aPage [
    | out |
    out := WriteStream on: String new.
    out nextPutAll: '# '; nextPutAll: aPage title; nl; nextPutAll: (self linker link: aPage prose); nl.
    aPage prerequisites isEmpty ifFalse: [
      out nl; nextPutAll: '*'; nextPutAll: (I18n text: #'assistant.before'); nextPutAll: '* '.
      aPage prerequisites do: [:id | | p |
        p := TutorialLibrary pages detect: [:each | each id = id] ifNone: [nil].
        p isNil ifFalse: [out nextPutAll: '['; nextPutAll: p title; nextPutAll: '](page:'; nextPutAll: id asString; nextPutAll: ')']]
        separatedBy: [out nextPutAll: ' · '].
      out nl].
    aPage examples do: [:example | self writeExample: example on: out].
    (self class nextPageAfter: aPage) ifNotNil: [:next |
      out nl; nextPutAll: '---'; nl; nl; nextPutAll: '*'; nextPutAll: (I18n text: #'assistant.next'); nextPutAll: '* [';
        nextPutAll: next title; nextPutAll: '](page:'; nextPutAll: next id asString; nextPutAll: ')'; nl].
    ^out contents
  ]
  writeExample: example on: out [
    | id result |
    id := example id asString.
    out nl; nextPutAll: '## '; nextPutAll: example title; nl;
      nextPutAll: '```smalltalk'; nl; nextPutAll: example source; nl; nextPutAll: '```'; nl; nl.
    out nextPutAll: '['; nextPutAll: (I18n text: #'assistant.run'); nextPutAll: '](run:'; nextPutAll: id; nextPutAll: ') · ['.
    out nextPutAll: (I18n text: #'assistant.open'); nextPutAll: '](open:'; nextPutAll: id; nextPutAll: ')'.
    example targetClass isNil ifFalse: [
      out nextPutAll: ' · ['; nextPutAll: (I18n text: #'assistant.browseTarget'); nextPutAll: ' '; nextPutAll: (self targetLabel: example);
        nextPutAll: '](browse:'; nextPutAll: id; nextPutAll: ')'].
    out nl.
    result := results at: example ifAbsent: [nil].
    result isNil ifFalse: [
      out nl; nextPutAll: '```'; nl.
      ((result at: 2) splitLines copyFrom: 1 to: ((result at: 2) splitLines size min: 12)) doWithIndex: [:line :i |
        out nextPutAll: (i = 1 ifTrue: [(result first ifTrue: ['✓ '] ifFalse: ['✗ '])] ifFalse: ['  ']); nextPutAll: line; nl].
      out nextPutAll: '```'; nl]
  ]
  targetLabel: example [
    ^example targetSelector isNil
      ifTrue: [example targetClass name asString]
      ifFalse: [example targetClass name asString , '>>' , example targetSelector asString]
  ]
  "texte d'un résultat : printString borné, ou le message de l'erreur"
  describeResult: aValue [
    | text |
    text := [aValue printString] on: Error do: [:error | 'a ' , aValue class name asString].
    ^text size > 600 ifTrue: [(text copyFrom: 1 to: 600) , '…'] ifFalse: [text]
  ]
  refreshReader [ selectedPage isNil ifFalse: [reader updateMarkdown: (self markdownFor: selectedPage)] ]
  "après une exécution : le résultat, sous les liens de l'exemple, est rendu visible"
  revealResultOf: example [
    | result |
    result := results at: example ifAbsent: [^self].
    reader revealLink: 'run:' , example id asString lines: ((result at: 2) splitLines size min: 12) + 3
  ]
  result: example [ ^results at: example ifAbsent: [nil] ]
  "--- liens du lecteur : run: open: browse: (exemple de la page), page:, cls: / meta: (navigateur)"
  openLink: target [
    | i kind arg |
    i := target indexOf: $:.
    i = 0 ifTrue: [^self].
    kind := target copyFrom: 1 to: i - 1. arg := target copyFrom: i + 1 to: target size.
    kind = 'page' ifTrue: [^(TutorialLibrary pages detect: [:p | p id asString = arg] ifNone: [nil]) ifNotNil: [:p | self visit: p]].
    (kind = 'cls' or: [kind = 'meta']) ifTrue: [^self openReference: arg meta: kind = 'meta'].
    (#('run' 'open' 'browse') includes: kind) ifFalse: [^self].
    (self selectExampleNamed: arg) ifFalse: [^self].
    kind = 'run' ifTrue: [^self performTool: #check].
    kind = 'open' ifTrue: [^self performTool: #workspace].
    ^self performTool: #browse
  ]
  selectExampleNamed: aString [
    | index |
    selectedPage isNil ifTrue: [^false].
    index := (selectedPage examples collect: [:e | e id asString]) indexOf: aString.
    index = 0 ifTrue: [^false].
    exampleList selectSilently: index.
    ^true
  ]
  "Classe ou Classe>>sélecteur : le navigateur s'ouvre sur la méthode, cherchée dans les superclasses"
  addressOf: aString meta: aBoolean [
    | i name sel cls owner |
    i := aString indexOfSubstring: '>>'.
    name := i = 0 ifTrue: [aString] ifFalse: [aString copyFrom: 1 to: i - 1].
    cls := self linker classNamed: name.
    cls isNil ifTrue: [^nil].
    i = 0 ifTrue: [^aBoolean ifTrue: [name , ' class'] ifFalse: [name]].
    sel := aString copyFrom: i + 2 to: aString size.
    owner := self linker resolve: cls meta: aBoolean selector: sel.
    owner isNil ifTrue: [^nil].
    ^owner isMeta
      ifTrue: [owner instanceClass name asString , ' class>>' , sel]
      ifFalse: [owner name asString , '>>' , sel]
  ]
  openReference: aString meta: aBoolean [
    | address browser |
    address := self addressOf: aString meta: aBoolean.
    address isNil ifTrue: [^status text: (I18n text: #'assistant.unknownReference') , aString].
    browser := Browser openIn: desktop.
    browser sync: [browser goToAddress: address].
    ^browser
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
              results at: example put: (Array with: true with: (self describeResult: (answer at: 2))).
              page == selectedPage ifTrue: [self refreshReader. self revealResultOf: example].
              passed add: example.
              (page examples allSatisfy: [:each | passed includes: each]) ifTrue: [learning complete: page id. self saveProgress].
              self filterPages]]
          ifFalse: [
            status text: (answer at: 2).
            selector == #check ifTrue: [
              results at: example put: (Array with: false with: (answer at: 2)).
              page == selectedPage ifTrue: [self refreshReader. self revealResultOf: example]]]]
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
  resetExamples [ self closeExamples. results := IdentityDictionary new. self refreshReader. status text: (I18n text: #'assistant.reset') ]
  languageChanged [
    super languageChanged.
    search isNil ifFalse: [
      self refreshReader.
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

TutorialAssistant class extend [
  "page de Maj-F1 selon l'application active : nom de classe (ou d'une superclasse) -> page"
  contextPages [
    ^#(#('Workspace' #tools) #('Inspector' #tools) #('Browser' #reflection) #('MethodList' #reflection)
      #('Debugger' #exceptions) #('TranscriptTool' #streams) #('EvalHistoryTool' #tools)
      #('VatTool' #vats) #('VatProcessTool' #processes) #('GrantsTool' #capabilities)
      #('DbTool' #database) #('WorldTool' #containers) #('WorldInspector' #containers)
      #('ShellTool' #shell) #('TextEditor' #files) #('FileTextViewer' #files)
      #('OutlineTool' #outlines) #('AgendaTool' #outlines) #('TestRunnerTool' #tests)
      #('ProfileViewer' #profiler) #('CollectionViewer' #collections) #('WidgetGallery' #applications))
  ]
  "the live class selected in a Browser, nil otherwise"
  referenceClassFor: anApplication [
    | mirror |
    (anApplication isKindOf: Browser) ifFalse: [^nil].
    mirror := anApplication current.
    (mirror isNil or: [anApplication environment ~~ LiveEnvironment default]) ifTrue: [^nil].
    ^Smalltalk at: mirror name asSymbol ifAbsent: [nil]
  ]
  pageIdFor: anApplication [
    | c |
    anApplication isNil ifTrue: [^#welcome].
    c := anApplication class.
    [c notNil] whileTrue: [ | entry |
      entry := self contextPages detect: [:e | e first = c name asString] ifNone: [nil].
      (entry notNil and: [TutorialLibrary pages anySatisfy: [:p | p id = (entry at: 2)]]) ifTrue: [^entry at: 2].
      c := c superclass].
    ^#welcome
  ]
  "ordre de lecture : par thème, puis dans l'ordre d'enregistrement"
  topicOrder [ ^#('Getting started' 'Language' 'Collections' 'Tools' 'Concurrency' 'Modules' 'Persistence' 'Applications' 'System' 'Reference') ]
  orderedPages: pages [
    | order keyed |
    order := self topicOrder.
    keyed := OrderedCollection new.
    pages asArray doWithIndex: [:p :i | | rank |
      rank := order indexOf: p topic.
      keyed add: {rank = 0 ifTrue: [order size + 1] ifFalse: [rank]. i. p}].
    ^keyed asSortedCollection: [:a :b | (a at: 1) < (b at: 1) or: [(a at: 1) = (b at: 1) and: [(a at: 2) <= (b at: 2)]]]
  ]
  nextPageAfter: aPage [
    | ordered i |
    ordered := ((self orderedPages: TutorialLibrary pages) collect: [:e | e at: 3]) asArray.
    i := ordered indexOf: aPage.
    ^(i = 0 or: [i = ordered size]) ifTrue: [nil] ifFalse: [ordered at: i + 1]
  ]
]

Desktop extend [
  "Shift-F1: the page of the active tool; in a Browser on the live system, the reference page of
   the selected class (built from reflection when none has been written)"
  showTutorials [
    | cls assistant |
    cls := TutorialAssistant referenceClassFor: self activeApplication.
    cls isNil ifTrue: [^self showTutorialPage: (TutorialAssistant pageIdFor: self activeApplication)].
    assistant := TutorialAssistant launchIn: self.
    assistant post: [assistant visit: (ReferencePage forClass: cls)].
    ^assistant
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
  I18n register: #'assistant.run' english: '▶ Run' french: '▶ Exécuter'.
  I18n register: #'assistant.open' english: 'Open in Workspace' french: 'Ouvrir dans un Workspace'.
  I18n register: #'assistant.browseTarget' english: 'Browse' french: 'Parcourir'.
  I18n register: #'assistant.before' english: 'Read first:' french: 'À lire avant :'.
  I18n register: #'assistant.next' english: 'Next:' french: 'Page suivante :'.
  I18n register: #'assistant.unknownReference' english: 'Unknown class or method: ' french: 'Classe ou méthode inconnue : '.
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

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Browser Desktop Error Fs I18n IdentityDictionary Input Label ListView
  LiveEnvironment MarkdownViewer Object OrderedCollection Platform ReferencePage Set Smalltalk SplitView String ToolJob
  TutorialError TutorialLibrary TutorialLinks TutorialTools UserInterrupt WriteStream"
