"Mots d'une commande externe (CommandWords, 95-shellcmd.st) : découpage, apostrophes, valeurs des
 interpolations étalées ou collées, erreurs ; sans fichiers ni programmes"
TestCase subclass: CommandWordsTest [
  "arguments sans développement (motifs, ~)"
  args: parts [
    | r |
    r := OrderedCollection new.
    (CommandWords wordsOf: parts) do: [:w | r addAll: w arguments].
    ^r asArray
  ]

  testBlanks [
    (self expect: (self args: #('git status'))) to equal: #('git' 'status').
    (self expect: (self args: {'  a   b	c
d  '})) to equal: #('a' 'b' 'c' 'd').
    (self expect: (self args: #(''))) to equal: #().
    (self expect: (self args: #('   '))) to equal: #().
    (self expect: (self args: #('été à'))) to equal: #('été' 'à')
  ]
  testQuotes [
    (self expect: (self args: #('git commit -m ''deux mots'''))) to equal: #('git' 'commit' '-m' 'deux mots').
    (self expect: (self args: #('echo '''' x'))) to equal: #('echo' '' 'x').
    (self expect: (self args: #('a''b c''d'))) to equal: #('ab cd').
    (self expect: (self args: #('''a"b'''))) to equal: #('a"b').
    (self expect: [self args: #('echo ''abc')]) to raise: ShellSyntaxError withMessage: 'apostrophe non fermée dans la commande'
  ]
  testValuesAreSpread [
    (self expect: (self args: {'cp '. {'a b'. 'c'}. ' /d'})) to equal: #('cp' 'a b' 'c' '/d').
    (self expect: (self args: {'rm '. {#('x' 'y' 'z')}})) to equal: #('rm' 'x' 'y' 'z').
    (self expect: (self args: {'rm '. {#()}})) to equal: #('rm').
    (self expect: (self args: {'echo '. {}})) to equal: #('echo').
    (self expect: (self args: {'echo '. {#sym. $c. 3/4. 2.5}})) to equal: #('echo' 'sym' 'c' '3/4' '2.5').
    (self expect: (self args: {'echo '. {SmallInteger maxVal. SmallInteger maxVal + 1. -7}})) to equal:
      {'echo'. SmallInteger maxVal printString. (SmallInteger maxVal + 1) printString. '-7'}.
    Fs write: '/cw a' with: ''.
    (self expect: (self args: {'ls '. {FileEntry path: '/cw a' label: 'cw a'}})) to equal: #('ls' '/cw a').
    Fs unlink: '/cw a'
  ]
  "une valeur n'est jamais redécoupée ni développée"
  testValuesAreNotSplit [
    (self expect: (self args: {'echo '. {'a b; rm -rf /'. '*'. '~'}})) to equal: #('echo' 'a b; rm -rf /' '*' '~').
    (self expect: ((CommandWords wordsOf: {'echo '. {'*'}}) last bareText)) to beNil
  ]
  testValuesGlued [
    (self expect: (self args: {'cp f '. {'/dest'}. '/backup/'})) to equal: #('cp' 'f' '/dest/backup/').
    (self expect: (self args: {'x'. {1}. 'y'. {'z'}})) to equal: #('x1yz').
    (self expect: (self args: {'--name='''. {'a b'}. ''''})) to equal: #('--name=a b').
    (self expect: [self args: {'x'. {1. 2}}]) to raise: RunError withMessage: 'une interpolation collée à du texte doit donner un seul argument (ici 2)'.
    (self expect: [self args: {'x'. {#()}}]) to raise: RunError
  ]
  testBadValues [
    (self expect: [self args: {'echo '. {nil}}]) to raise: RunError withMessage: 'valeur qui ne peut pas être un argument : nil'.
    (self expect: [self args: {'echo '. {Object new}}]) to raise: RunError.
    (self expect: [self args: {'echo '. {#(#(1 2))}}]) to raise: RunError.
    (self expect: [self args: {'echo '. {true}}]) to raise: RunError
  ]
  testBareText [
    | ws |
    ws := CommandWords wordsOf: {'rm *.tmp ''*.x'' ~/a a'. {'b'}}.
    (self expect: (ws collect: [:w | w bareText])) to equal: {'rm'. '*.tmp'. nil. '~/a'. nil}
  ]
]
