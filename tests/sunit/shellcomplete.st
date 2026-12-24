"Complétion de la ligne du shell (95-shellcomplete.st) : noms, messages du receveur, suite d'un
 message à mots-clés, chemins dans une chaîne, :commandes ; champ du shell du bureau (Tab, menu)"
TestCase subclass: ShellCompleteTest [
  "ligne complétée (le curseur en fin), ou nil"
  complete: line [ ^self complete: line in: nil ]
  complete: line in: dir [
    | c r |
    c := ShellCompleter new directory: dir; complete: line cursor: line size.
    c isNil ifTrue: [^nil].
    r := c applyTo: line.
    ^r isNil ifTrue: [nil] ifFalse: [r first]
  ]
  labels: line in: dir [ ^(ShellCompleter new directory: dir; complete: line cursor: line size) labels ]
  labels: line [ ^self labels: line in: nil ]
  setUp [
    Fs mkdir: '/cpl'. Fs mkdir: '/cpl/src'. Fs mkdir: '/cpl/.cache'.
    Fs write: '/cpl/src/main.st' with: 'x'.
    Fs write: '/cpl/src/menu.st' with: 'x'.
    Fs write: '/cpl/notes.txt' with: 'x'.
    Fs write: '/cpl/l''an.txt' with: 'x'
  ]
  tearDown [ rm forever: '/cpl' ]

  "commandes !…! : programmes du PATH, puis chemins sans apostrophes ; Smalltalk dans @{…}"
  testExternalCommands [
    Fs mkdir: '/cpl/bin'.
    Fs write: '/cpl/bin/gitx' with: ''. Fs write: '/cpl/bin/grepx' with: ''.
    env at: 'PATH' put: '/cpl/bin:/nulle/part'.
    (self expect: (self complete: '!gi')) to equal: '!gitx'.
    (self expect: (self labels: '!g')) to equal: #('gitx' 'grepx').
    (self expect: (self complete: 'x := 1. !gr')) to equal: 'x := 1. !grepx'.
    (self expect: (self complete: '!ls /cpl/no')) to equal: '!ls /cpl/notes.txt'.
    (self expect: (self complete: '!ls -l src/ma' in: '/cpl')) to equal: '!ls -l src/main.st'.
    (self expect: (self complete: '!cat /cpl/l')) to equal: '!cat @{''/cpl/l''''an.txt''}'.
    (self expect: (self complete: '!echo @{OrderedColl')) to equal: '!echo @{OrderedCollection'.
    (self expect: (self complete: '!a @{1}! . !echo @{Dictionary ne')) to equal: '!a @{1}! . !echo @{Dictionary new'.
    (self expect: (self complete: '!ls src/ @{x} /cpl/no')) to equal: '!ls src/ @{x} /cpl/notes.txt'.
    (self expect: (self complete: '''!gi')) to beNil
  ]
  testNames [
    (self expect: (self complete: 'OrderedColl')) to equal: 'OrderedCollection'.
    (self expect: (self complete: 'x := Ordered')) to equal: 'x := OrderedCollection'.
    (self expect: (self labels: 'Transcr')) to include: 'TranscriptTool'.
    (self expect: (self complete: 'tru')) to equal: 'true'.
    (self expect: (self complete: 'Zzzqx')) to beNil
  ]
  testMessagesOfTheReceiver [
    (self expect: (self complete: 'ls matchi')) to equal: 'ls matching: '.
    (self expect: (self complete: '''abc'' asUpp')) to equal: '''abc'' asUppercase'.
    (self expect: (self complete: '#(1 2) inj')) to equal: '#(1 2) inject: '.
    (self expect: (self complete: 'Dictionary ne')) to equal: 'Dictionary new'.
    (self expect: (self labels: 'Dictionary ne')) to equal: #('new' 'new:').
    (self expect: (self complete: '[:x | x] valueWithA')) to equal: '[:x | x] valueWithArguments: '.
    (self expect: (self complete: 'ls ==> gre')) to equal: 'ls ==> grep'.
    (self expect: (self complete: 'a := 3. Transcript showC')) to equal: 'a := 3. Transcript showCr: '.
    "le résultat d'un message n'est pas connu sans évaluer"
    (self expect: (self complete: 'Transcript foo ba')) to beNil.
    "prim… seulement si on le demande"
    (self expect: ((self labels: 'Fs ') anySatisfy: [:l | l startsWith: 'prim'])) to beFalse.
    (self expect: (self labels: 'Fs primSy') isEmpty) to beFalse
  ]
  testKeywordContinuation [
    (self expect: (self complete: 'cp from: ''a'' t')) to equal: 'cp from: ''a'' to: '.
    (self expect: (self complete: '#(1 2) inject: 0 i')) to equal: '#(1 2) inject: 0 into: '.
    (self expect: (self complete: '(Array new: 3) at: 1 p')) to beNil.
    (self expect: (self complete: 'Array new: 3; ne')) to equal: 'Array new: 3; new'
  ]
  testPathsInAString [
    (self expect: (self complete: 'cat file: ''no' in: '/cpl')) to equal: 'cat file: ''notes.txt'.
    (self expect: (self complete: 'cat file: ''s' in: '/cpl')) to equal: 'cat file: ''src/'.
    (self expect: (self complete: 'cat file: ''src/m' in: '/cpl')) to beNil.
    (self expect: (self labels: 'cat file: ''src/m' in: '/cpl')) to equal: #('main.st' 'menu.st').
    (self expect: (self complete: 'cat file: ''src/ma' in: '/cpl')) to equal: 'cat file: ''src/main.st'.
    (self expect: (self complete: 'cat file: ''/cpl/src/me')) to equal: 'cat file: ''/cpl/src/menu.st'.
    "apostrophe doublée dans le littéral, noms cachés seulement après un point"
    (self expect: (self complete: 'cat file: ''l' in: '/cpl')) to equal: 'cat file: ''l''''an.txt'.
    (self expect: (self labels: 'cat file: ''' in: '/cpl')) to equal: #('l''an.txt' 'notes.txt' 'src/').
    (self expect: (self complete: 'cat file: ''.c' in: '/cpl')) to equal: 'cat file: ''.cache/'.
    (self expect: (self complete: 'x "un commentaire')) to beNil
  ]
  testReplCommands [
    (self expect: (self complete: ':lo')) to equal: ':load'.
    (self expect: (self labels: ':h')) to equal: #(':help' ':history').
    (self expect: (self complete: ':load /cpl/no')) to equal: ':load /cpl/notes.txt'
  ]
  "shell du bureau : Tab dans la saisie (répertoire du shell), menu des candidats"
  testDesktopShell [
    | d t in m |
    d := Desktop on: (Screen width: 80 height: 30).
    t := ShellTool openIn: d.
    t setCwd: '/cpl'.
    in := t input.
    (self expect: in wantsTab) to beTrue.
    in text: 'cat file: ''no'. in moveToEnd.
    in handleKey: Key tab.
    (self expect: in text) to equal: 'cat file: ''notes.txt'.
    in text: 'ls matchi'. in moveToEnd.
    in handleKey: Key tab.
    (self expect: {in text. in cursorColumn}) to equal: #('ls matching: ' 13).
    "plusieurs candidats : un menu au-dessus de la saisie ; l'entrée choisie est insérée"
    in text: 'cat file: ''src/m'. in moveToEnd.
    in handleKey: Key tab.
    m := d overlay.
    (self expect: m) to beKindOf: PopupMenu.
    (self expect: (m entries collect: [:e | e key]) asArray) to equal: #('main.st' 'menu.st').
    (m entries at: 2) value value.
    (self expect: in text) to equal: 'cat file: ''src/menu.st'
  ]
]
