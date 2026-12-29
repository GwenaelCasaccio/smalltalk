"Tutoriels : une seule source pour la lecture, les outils et les tests."
Error subclass: TutorialError [ ]

Object subclass: TutorialExample [
  | id title source preparation assertion targetClass targetSelector tools needs |
  TutorialExample class >> id: anId title: aTitle source: aString check: aBlock [
    ^self new setId: anId title: aTitle source: aString check: aBlock
  ]
  setId: anId title: aTitle source: aString check: aBlock [
    id := anId. title := aTitle. source := aString. assertion := aBlock.
    preparation := [:session | ]. tools := #(). needs := #()
  ]
  id [ ^id ]
  title [ ^title ]
  source [ ^source ]
  prepare: aBlock [ preparation := aBlock ]
  "what the example needs beyond the VM itself: #containers (VM copies, Workers), absent from a
   host without them (the web smoke test under Node has no Web Worker)"
  needs: anArray [ needs := anArray asArray ]
  needs [ ^needs ifNil: [#()] ]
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
      ^TutorialError signal: 'Example failed: ' , id asString , ' (got ' , ([aValue printString] on: Error do: [:e | 'an object']) , ')'].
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
  prose [ ^prose ]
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

"Liens du texte des pages : un nom de classe (Array, TutorialCounter), une méthode écrite
 Classe>>sélecteur ou Classe class>>sélecteur (Object>>#new), ou un message nommé après sa classe
 (Dictionary copy, Set collect:, s'il est compris) deviennent des liens cls:… / meta:…
 vers le navigateur. En début de phrase, un nom d'un seul mot (Set, Select) reste du texte, car il
 se lit plutôt comme un mot anglais ; un nom qui suit # $ ' ou < (symbole, caractère, texte cité, type
 générique) n'est pas lié ; le code entre ` et les liens écrits [texte](cible) restent tels quels."
Object subclass: TutorialLinks [
  | names |
  TutorialLinks class >> new [ ^self basicNew setNames ]
  setNames [
    names := Dictionary new.
    Smalltalk allClasses do: [:c | names at: c name asString put: c]
  ]
  classNamed: aString [ ^names at: aString ifAbsent: [nil] ]
  isWordChar: c [ ^c isLetter or: [c isDigit or: [c = $_]] ]
  isBinaryChar: c [ ^'+-*/\<>=~@%|&?,' includes: c ]
  "un nom d'un seul mot capitalisé (pas de majuscule après la première lettre)"
  isPlainWord: aString [ ^(aString copyFrom: 2 to: aString size) allSatisfy: [:c | c isUppercase not] ]
  "début de phrase : rien avant, ou . ! ? avant (en sautant les blancs)"
  isSentenceStart: s at: i [
    | k |
    k := i - 1.
    [k >= 1 and: [(s at: k) isSeparator]] whileTrue: [k := k - 1].
    ^k < 1 or: ['.!?' includes: (s at: k)]
  ]
  "sélecteur qui commence en i (mot-clé, unaire ou binaire) ; fin, ou i - 1 s'il n'y en a pas"
  selectorEndIn: s at: i [
    | k |
    k := i.
    (k <= s size and: [self isBinaryChar: (s at: k)]) ifTrue: [
      [k <= s size and: [self isBinaryChar: (s at: k)]] whileTrue: [k := k + 1].
      ^k - 1].
    (k <= s size and: [(s at: k) isLetter]) ifFalse: [^i - 1].
    [k <= s size and: [(self isWordChar: (s at: k)) or: [(s at: k) = $:]]] whileTrue: [k := k + 1].
    ^k - 1
  ]
  "le texte avec ses liens ajoutés"
  link: s [
    | out i code |
    out := WriteStream on: String new.
    i := 1. code := false.
    [i <= s size] whileTrue: [| c |
      c := s at: i.
      c = $` ifTrue: [code := code not. out nextPut: c. i := i + 1] ifFalse: [
      (code not and: [c = $[ and: [(MarkdownViewer new linkEndIn: s at: i) > 0]]) ifTrue: [| j |
        j := MarkdownViewer new linkEndIn: s at: i.
        out nextPutAll: (s copyFrom: i to: j). i := j + 1] ifFalse: [
      (code not and: [c isUppercase and: [i = 1 or: [((self isWordChar: (s at: i - 1)) or: ['#$''<' includes: (s at: i - 1)]) not]]])
        ifTrue: [i := self linkWordIn: s at: i on: out]
        ifFalse: [out nextPut: c. i := i + 1]]]].
    ^out contents
  ]
  "écrit le mot qui commence en i, lié s'il désigne une classe ; rend l'indice suivant"
  linkWordIn: s at: i on: out [
    | k word cls meta j selStart selEnd sel target |
    k := i.
    [k <= s size and: [self isWordChar: (s at: k)]] whileTrue: [k := k + 1].
    word := s copyFrom: i to: k - 1.
    cls := self classNamed: word.
    cls isNil ifTrue: [out nextPutAll: word. ^k].
    meta := false. j := k.
    ((s copyFrom: j to: (j + 6 min: s size)) = ' class>') ifTrue: [meta := true. j := j + 6].
    ((s copyFrom: j to: (j + 1 min: s size)) = '>>')
      ifTrue: [
        selStart := j + 2.
        (selStart <= s size and: [(s at: selStart) = $#]) ifTrue: [selStart := selStart + 1].
        selEnd := self selectorEndIn: s at: selStart.
        "un deux-points final ponctue la phrase s'il ne fait pas partie d'un sélecteur connu"
        sel := s copyFrom: selStart to: selEnd.
        (sel notEmpty and: [sel last = $: and: [(self resolve: cls meta: meta selector: sel) isNil]]) ifTrue: [
          selEnd := selEnd - 1. sel := s copyFrom: selStart to: selEnd].
        (sel notEmpty and: [(self resolve: cls meta: meta selector: sel) notNil]) ifTrue: [
          target := (meta ifTrue: ['meta:'] ifFalse: ['cls:']) , word , '>>' , sel.
          out nextPut: $[; nextPutAll: (s copyFrom: i to: selEnd); nextPutAll: ']('; nextPutAll: target; nextPut: $).
          ^selEnd + 1]].
    "Classe sélecteur (Dictionary copy, Set collect:) : un message que la classe ou ses instances comprennent"
    (meta not and: [k < s size and: [(s at: k) = $  and: [(s at: k + 1) isLowercase]]]) ifTrue: [
      selEnd := self selectorEndIn: s at: k + 1.
      sel := s copyFrom: k + 1 to: selEnd.
      ((sel includes: $:) and: [sel last ~= $:]) ifTrue: [sel := ''].
      (sel notEmpty and: [(#('class' 'and' 'or' 'is' 'to' 'in' 'at' 'of' 'do' 'value' 'name') includes: sel) not
          and: [(self resolve: cls meta: false selector: sel) notNil]]) ifTrue: [
        out nextPut: $[; nextPutAll: (s copyFrom: i to: selEnd); nextPutAll: '](cls:'; nextPutAll: word , '>>' , sel; nextPut: $).
        ^selEnd + 1]].
    ((self isPlainWord: word) and: [self isSentenceStart: s at: i]) ifTrue: [out nextPutAll: word. ^k].
    out nextPut: $[; nextPutAll: word; nextPutAll: '](cls:'; nextPutAll: word; nextPut: $).
    ^k
  ]
  "classe qui définit le sélecteur (texte, jamais internée), côté classe puis instance ; nil sinon"
  resolve: aClass meta: aBoolean selector: aString [
    | sides |
    sides := aBoolean ifTrue: [{aClass class}] ifFalse: [{aClass. aClass class}].
    sides do: [:side | | c |
      c := side.
      [c notNil] whileTrue: [
        (c selectors anySatisfy: [:each | each asString = aString]) ifTrue: [^c].
        c := c superclass]].
    ^nil
  ]
]

Object subclass: TutorialLibrary [
  Pages := nil.
  TutorialLibrary class >> pages [ ^Pages ifNil: [Pages := OrderedCollection new] ]
  "a page registered again under the same id replaces the old one, in place (a kernel file reloaded
   by the system that remakes the kernel object runs its registrations again)"
  TutorialLibrary class >> register: aPage [
    1 to: self pages size do: [:i | (self pages at: i) id = aPage id ifTrue: [^self pages at: i put: aPage]].
    ^self pages add: aPage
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

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Compiler Dictionary Error MarkdownViewer Object OrderedCollection SmallInteger Smalltalk
  String WriteStream"
