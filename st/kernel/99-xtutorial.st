"Tutoriels : une seule source pour la lecture, les outils et les tests."
Error subclass: TutorialError [ ]

Object subclass: TutorialExample [
  | id title source preparation assertion targetClass targetSelector tools |
  TutorialExample class >> id: anId title: aTitle source: aString check: aBlock [
    ^self new setId: anId title: aTitle source: aString check: aBlock
  ]
  setId: anId title: aTitle source: aString check: aBlock [
    id := anId. title := aTitle. source := aString. assertion := aBlock.
    preparation := [:session | ]. tools := #()
  ]
  id [ ^id ]
  title [ ^title ]
  source [ ^source ]
  prepare: aBlock [ preparation := aBlock ]
  prepareIn: aSession [ preparation value: aSession ]
  browse: aClass selector: aSymbol [
    targetSelector := aSymbol.
    targetClass := aSymbol isNil ifTrue: [aClass] ifFalse: [aClass whichClassIncludesSelector: aSymbol].
    targetClass isNil ifTrue: [^TutorialError signal: 'Unknown browse target: ' , aSymbol asString]
  ]
  targetClass [ ^targetClass ]
  targetSelector [ ^targetSelector ]
  tools [ ^tools ]
  tools: selectors [ tools := selectors asArray ]
  check: aValue in: aSession [
    (assertion value: aValue value: aSession) == true ifFalse: [
      ^TutorialError signal: 'Example failed: ' , id asString].
    ^aValue
  ]
  markdown [ ^'## ' , title , String lf , '```smalltalk' , String lf , source , String lf , '```' , String lf ]
  "l'id : nom des tests paramétrés par exemple (deux noms égaux = un seul test)"
  printOn: aStream [ aStream nextPutAll: 'a TutorialExample('; print: id; nextPut: $) ]
]

Object subclass: TutorialPage [
  | id title topic prose examples prerequisites |
  TutorialPage class >> id: anId title: aTitle topic: aTopic text: aString examples: aCollection [
    ^self new setId: anId title: aTitle topic: aTopic text: aString examples: aCollection
  ]
  setId: anId title: aTitle topic: aTopic text: aString examples: aCollection [
    id := anId. title := aTitle. topic := aTopic. prose := aString.
    examples := aCollection asArray. prerequisites := #()
  ]
  id [ ^id ]
  title [ ^title ]
  topic [ ^topic ]
  examples [ ^examples ]
  prerequisites [ ^prerequisites ]
  prerequisites: ids [ prerequisites := ids asArray ]
  markdown [
    ^examples inject: '# ' , title , String lf , prose , String lf
      into: [:text :example | text , String lf , example markdown]
  ]
  "l'id : nom des tests paramétrés par page (deux noms égaux = un seul test)"
  printOn: aStream [ aStream nextPutAll: 'a TutorialPage('; print: id; nextPut: $) ]
  matches: aString [
    | text |
    text := (topic , ' ' , self markdown) asLowercase.
    ^aString asLowercase substrings allSatisfy: [:word | (text indexOfSubstring: word) > 0]
  ]
]

Object subclass: TutorialLibrary [
  Pages := nil.
  TutorialLibrary class >> pages [ ^Pages ifNil: [Pages := OrderedCollection new] ]
  TutorialLibrary class >> register: aPage [
    (self pages anySatisfy: [:p | p id = aPage id]) ifTrue: [
      ^TutorialError signal: 'Duplicate tutorial: ' , aPage id asString].
    self pages add: aPage
  ]
  TutorialLibrary class >> page: anId [
    ^self pages detect: [:p | p id = anId] ifNone: [TutorialError signal: 'Unknown tutorial: ' , anId asString]
  ]
  TutorialLibrary class >> search: aString [ ^self pages select: [:p | p matches: aString] ]
]

"Les ressources appartiennent à cette session, jamais à une globale de l'utilisateur."
Object subclass: TutorialSession [
  | example values cleanups closed result |
  TutorialSession class >> for: anExample [ ^self new setExample: anExample ]
  setExample: anExample [
    | ready |
    example := anExample. values := Dictionary new. cleanups := OrderedCollection new. closed := false.
    ready := false.
    [example prepareIn: self. ready := true] ensure: [ready ifFalse: [self close]]
  ]
  example [ ^example ]
  isClosed [ ^closed ]
  result [ ^result ]
  at: key [ ^values at: key ]
  at: key ifAbsent: aBlock [ ^values at: key ifAbsent: aBlock ]
  at: key put: value [ ^values at: key put: value ]
  onClose: aBlock [
    closed ifTrue: [^TutorialError signal: 'Tutorial session is closed'].
    cleanups add: aBlock
  ]
  evaluate [
    closed ifTrue: [^TutorialError signal: 'Tutorial session is closed'].
    ^result := Compiler evaluate: example source for: self
  ]
  check [ ^example check: self evaluate in: self ]
  close [
    closed ifTrue: [^self].
    closed := true.
    self closeNext
  ]
  closeNext [
    cleanups isEmpty ifTrue: [values := Dictionary new. ^self].
    [cleanups removeLast value] ensure: [self closeNext]
  ]
]

Eval [
  | example |
  example := TutorialExample id: #messages title: 'Send a message'
    source: '6 * 7' check: [:value :session | value = 42].
  example browse: SmallInteger selector: #*.
  TutorialLibrary register: (TutorialPage id: #welcome title: 'Welcome to Smalltalk' topic: 'Getting started'
    text: 'Read this page, select an example, then open it in a Workspace. Opening a page never runs its code.
Use Print it to see a result, Inspect it to explore the object, or browse the implementation.
Examples run with a dedicated tutorial session as self. Reset closes its resources.'
    examples: {example})
]
