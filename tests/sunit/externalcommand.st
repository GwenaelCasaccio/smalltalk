"Commandes externes !…! du shell (ExternalCommand, 95-shellcmd.st), sous MemFs (programmes simulés
 echo, cat, printenv, pwd, true, false) : lancement immédiat, échec qui lève, motifs, ~, valeurs,
 messages lus avant le lancement, erreurs de lancement"
TestCase subclass: ExternalCommandTest [
  "évalue une ligne du shell comme le REPL"
  sh: aLine [ ^Compiler evaluate: (ShellSyntax expand: aLine) ]
  setUp [
    Fs mkdir: '/ec'. Fs mkdir: '/ec/d'.
    #('b.txt' 'a.txt' 'c.st' '.h.txt') do: [:n | Fs write: '/ec/' , n with: n].
    Smalltalk at: #EcRan put: false
  ]
  tearDown [ rm forever: '/ec'. #(#EcRan #EcVal) do: [:k | (Smalltalk includesKey: k) ifTrue: [Smalltalk removeKey: k]] ]

  testRun [
    | r |
    r := self sh: '!echo a   b!'.
    (self expect: r) to beKindOf: ProcessResult.
    (self expect: r output) to equal: 'a b
'.
    (self expect: r status) to equal: 0.
    (self expect: (self sh: '!echo ''a   b''!') output) to equal: 'a   b
'.
    (self expect: (self sh: '!echo x! output size')) to equal: 2.
    (self expect: (self sh: '!echo un deux! ==> count')) to equal: 1
  ]
  testInterpolation [
    Smalltalk at: #EcVal put: #('x y' 'z').
    (self expect: (self sh: '!echo @{EcVal} @{3 + 4}!') output) to equal: 'x y z 7
'.
    (self expect: (self sh: '!echo a @{EcVal} b! argv')) to equal: #('echo' 'a' 'x y' 'z' 'b').
    (self expect: (self sh: '!echo @{''a!b''}!') output) to equal: 'a!b
'.
    (self expect: (self sh: '!echo @{!echo dedans! output size}!') output) to equal: '7
'
  ]
  "le premier échec arrête la ligne (set -e)"
  testFailureStopsTheLine [
    (self expect: [self sh: '!false!. EcRan := true']) to raise: CommandFailed withMessage: 'false : statut 1'.
    (self expect: (Smalltalk at: #EcRan)) to beFalse.
    (self expect: [self sh: '!true!. EcRan := true']) not to raise: Error.
    (self expect: (Smalltalk at: #EcRan)) to beTrue.
    (self expect: [self sh: '!false!']) to raise: RunError
  ]
  testFailureCarriesTheResult [
    | r |
    r := [self sh: '!false!'] on: CommandFailed do: [:e | e return: e result].
    (self expect: r status) to equal: 1.
    "reprendre : la ligne continue avec le résultat en échec"
    r := [self sh: '!false! status + 10'] on: CommandFailed do: [:e | e resume: nil].
    (self expect: r) to equal: 11
  ]
  testPreLaunchMessages [
    (self expect: (self sh: '!false! succeeded')) to beFalse.
    (self expect: (self sh: '!true! succeeded')) to beTrue.
    (self expect: (self sh: '!false! result') status) to equal: 1.
    (self expect: (self sh: '!false! ifFailed: [#rate]')) to equal: #rate.
    (self expect: (self sh: '!false! ifSucceeded: [#ok]') status) to equal: 1.
    (self expect: (self sh: '!echo a! ifSucceeded: [:r | r output]')) to equal: 'a
'.
    (self expect: (self sh: '!true! ifFailed: [#rate]') status) to equal: 0.
    (self expect: (self sh: '!cat! stdin: ''entrée''; result') output) to equal: 'entrée'.
    (self expect: (self sh: '(!printenv EC_A! env: {''EC_A'' -> ''v''}) result') output) to equal: 'v
'.
    (self expect: (Fs getenv: 'EC_A')) to beNil.
    (self expect: (self sh: '!echo a ~! argv')) to beKindOf: Array
  ]
  testTty [
    (self expect: (self sh: '!true! tty') status) to equal: 0.
    (self expect: (self sh: '!echo a! tty') output) to equal: ''.
    (self expect: [self sh: '!false! tty']) to raise: CommandFailed withMessage: 'false : statut 1'.
    (self expect: [self sh: '!cat! stdin: ''x''; tty']) to raise: RunError withMessage: 'stdin: est sans effet avec tty'.
    (self expect: [self sh: '!nulle-part! tty']) to raise: RunError withMessage: 'programme introuvable : nulle-part'
  ]
  testStream [
    | c |
    (self expect: (self sh: '!echo un deux! stream') output) to equal: 'un deux
'.
    (self expect: (self sh: '!cat! stdin: ''a
b
c''; stream ==> grep: ''[ac]'' ==> count')) to equal: 2.
    (self expect: (self sh: '!echo x! stream ==> exec: ''cat''') output) to equal: 'x
'.
    (self expect: (self sh: '!false! stream') status) to equal: 1.
    c := ExternalCommand parts: #('echo x').
    c run.
    (self expect: [c stream]) to raise: RunError withMessage: 'commande déjà lancée : echo x'.
    (self expect: [c tty]) to raise: RunError
  ]
  "variables pour un seul lancement, combinées avec d'autres messages"
  testCombinations [
    (self expect: (self sh: '(!printenv EC_B! env: {''EC_B'' -> 42}) stdin: ''''; result') output) to equal: '42
'.
    (self expect: (self sh: '(!printenv EC_B! env: (Dictionary new at: ''EC_B'' put: ''d''; yourself)) run') output) to equal: 'd
'.
    env at: 'EC_C' put: 'avant'.
    (self expect: (self sh: '(!printenv EC_C! env: {''EC_C'' -> nil}) succeeded')) to beFalse.
    (self expect: (Fs getenv: 'EC_C')) to equal: 'avant'.
    (self expect: [self sh: '!true! env: {''A-B'' -> ''x''}; run']) to raise: Error.
    (self expect: (Fs getenv: 'A-B')) to beNil
  ]
  testLaunchedOnce [
    | c |
    c := ExternalCommand parts: #('echo x').
    (self expect: c isLaunched) to beFalse.
    (self expect: c printString) to equal: '!echo x!'.
    (self expect: c isLaunched) to beFalse.
    (self expect: c result) to beIdenticalTo: c result.
    (self expect: [c stdin: 'x']) to raise: RunError
  ]
  testPatterns [
    (self expect: (self sh: '!echo /ec/*.txt!') output) to equal: '/ec/a.txt /ec/b.txt
'.
    (self expect: (self sh: '!echo /ec/?.st /ec/[ab].txt!') output) to equal: '/ec/c.st /ec/a.txt /ec/b.txt
'.
    (self expect: (self sh: '!echo /ec/.*.txt!') output) to equal: '/ec/.h.txt
'.
    (self expect: (self sh: '!echo ''/ec/*.txt''!') output) to equal: '/ec/*.txt
'.
    (self expect: (self sh: '!echo @{''/ec/*.txt''}!') output) to equal: '/ec/*.txt
'.
    (self expect: (self sh: '!echo x/ec/*.txt''''!') output) to equal: 'x/ec/*.txt
'.
    (self expect: [self sh: '!echo /ec/*.zip!']) to raise: RunError withMessage: 'aucun fichier pour /ec/*.zip'.
    (self expect: [self sh: '!echo /nulle/part/*!']) to raise: RunError
  ]
  testPatternsAreRelativeToTheProcessDirectory [
    | old |
    old := Fs cwd.
    Fs chdir: '/ec'.
    [(self expect: (self sh: '!echo *.st!') output) to equal: 'c.st
'.
     (self expect: (self sh: '!pwd!') output) to equal: '/ec
'] ensure: [Fs chdir: old]
  ]
  testTilde [
    env at: 'HOME' put: '/home/moi'.
    (self expect: (self sh: '!echo ~ ~/x a~ ''~'' ~moi!') output) to equal: '/home/moi /home/moi/x a~ ~ ~moi
'
  ]
  testLaunchErrors [
    (self expect: [self sh: '!nulle-part!']) to raise: RunError withMessage: 'programme introuvable : nulle-part'.
    (self expect: [self sh: '!cd ..!']) to raise: RunError withMessage: 'cd n''est pas un programme (commande d''un shell Unix) : cd to: ''…'''.
    (self expect: [self sh: '!export A=1!']) to raise: RunError.
    (self expect: [self sh: '!!']) to raise: RunError withMessage: 'commande vide'.
    (self expect: [self sh: '!echo @{nil}!']) to raise: RunError
  ]
  testWebPlatform [
    env at: 'ST_PLATFORM' put: 'web'.
    [(self expect: [self sh: '!echo a!']) to raise: RunError withMessage: 'pas de programmes externes sur cette plateforme (web)']
      ensure: [env remove: 'ST_PLATFORM']
  ]
  "shell du bureau : la ligne tapée est celle du bloc, la sortie va au bloc au fil de l'eau"
  testDesktopShell [
    | d t b |
    d := Desktop on: (Screen width: 80 height: 24).
    t := ShellTool openIn: d.
    t setCwd: '/ec'.
    b := t run: '!echo *.st @{1 + 1}!'.
    t waitIdle.
    (self expect: b line) to equal: '!echo *.st @{1 + 1}!'.
    (self expect: b state) to equal: #done.
    (self expect: b live) to equal: 'c.st 2
'.
    (self expect: b value status) to equal: 0.
    b := t run: '!false!. 3'.
    t waitIdle.
    (self expect: b state) to equal: #failed.
    (self expect: b error) to equal: 'false : statut 1'.
    b := t run: '!echo'.
    t waitIdle.
    (self expect: b state) to equal: #failed.
    (self expect: b error) to equal: 'ligne 1 : ! attendu (commande du shell non fermée)'
  ]
  "au shell du bureau, une ligne qui échoue montre l'erreur dans son bloc, sans débogueur"
  testToolEval [
    | r |
    r := ToolEval evaluateShell: '!echo a!' for: nil live: (WriteStream on: String new).
    (self expect: (r at: 1)) to beTrue.
    (self expect: (r at: 2) output) to equal: 'a
'.
    r := ToolEval evaluateShell: '!false!. 3' for: nil live: (WriteStream on: String new).
    (self expect: (r at: 1)) to beFalse.
    (self expect: (r at: 2)) to equal: 'false : statut 1'.
    r := ToolEval evaluateShell: '!echo' for: nil live: (WriteStream on: String new).
    (self expect: (r at: 1)) to beFalse.
    (self expect: (r at: 2)) to equal: 'ligne 1 : ! attendu (commande du shell non fermée)'
  ]
]
