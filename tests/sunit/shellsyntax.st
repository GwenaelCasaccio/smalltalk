"Ligne du shell réécrite par ShellSyntax expand: (95-shellcmd.st) : !…! devient un envoi à
 ExternalCommand, le reste est recopié tel quel ; saisie incomplète (Shell isIncomplete:)"
TestCase subclass: ShellSyntaxTest [
  x: aString [ ^ShellSyntax expand: aString ]
  newlines: aString [ ^aString primCount: 10 from: 1 to: aString size ]

  testLineWithoutCommandIsUnchanged [
    #('' 'ls' '3 + 4' 'x := ''a!b''. y := $!' '"pas de commande !" 1' '#(''!'' $!)' '''it''''s'' size'
      'Transcript show: ''!!''; cr' '{1. 2} , #(3)' '$' 'x := ''non fermée !' '"non fermé !')
      do: [:l | (self expect: (self x: l)) to equal: l]
  ]
  "audit : aucune méthode du système n'a de ! hors des chaînes, commentaires et $! (sinon le shell
   la changerait de sens) ; c'est aussi l'invariant d'identité sur de vrais textes"
  testKernelSourcesAreUnchanged [
    <timeout: 300000>
    | n |
    n := 0.
    Smalltalk allClasses do: [:c |
      {c. c class} do: [:b |
        b selectorsAndMethodsDo: [:s :m | | src |
          src := m source.
          (src notNil and: [(src primCount: 33 from: 1 to: src size) > 0]) ifTrue: [
            n := n + 1.
            (self expect: (self x: src)) to equal: src]]]].
    (self expect: n) to beAtLeast: 10
  ]
  testCommands [
    (self expect: (self x: '!git status!')) to equal: '(ExternalCommand parts: {''git status''}) run'.
    (self expect: (self x: 'x := !ls -lh /tmp! size')) to equal: 'x := (ExternalCommand parts: {''ls -lh /tmp''}) run size'.
    (self expect: (self x: '!make!. !make install!')) to equal:
      '(ExternalCommand parts: {''make''}) run. (ExternalCommand parts: {''make install''}) run'.
    (self expect: (self x: '!!')) to equal: '(ExternalCommand parts: {}) run'.
    (self expect: (self x: '!a!!b!')) to equal: '(ExternalCommand parts: {''a''}) run(ExternalCommand parts: {''b''}) run'
  ]
  testInterpolation [
    (self expect: (self x: '!cp @{src} @{dest}/backup/! ==> count')) to equal:
      '(ExternalCommand parts: {''cp ''. {src}. '' ''. {dest}. ''/backup/''}) run ==> count'.
    (self expect: (self x: '!echo @{}!')) to equal: '(ExternalCommand parts: {''echo ''. {}}) run'.
    (self expect: (self x: '!echo @{ {1. 2} }!')) to equal: '(ExternalCommand parts: {''echo ''. { {1. 2} }}) run'.
    (self expect: (self x: '!echo @{''a!}''}!')) to equal: '(ExternalCommand parts: {''echo ''. {''a!}''}}) run'.
    (self expect: (self x: '!echo @{"}!" x}!')) to equal: '(ExternalCommand parts: {''echo ''. {"}!" x}}) run'.
    (self expect: (self x: '!echo @{$}}!')) to equal: '(ExternalCommand parts: {''echo ''. {$}}}) run'.
    (self expect: (self x: '!a @{!b!}!')) to equal:
      '(ExternalCommand parts: {''a ''. {(ExternalCommand parts: {''b''}) run}}) run'.
    (self expect: (self x: '!echo é@{x}ü!')) to equal: '(ExternalCommand parts: {''echo é''. {x}. ''ü''}) run'
  ]
  testEscapes [
    (self expect: (self x: '!echo hello\!!')) to equal: '(ExternalCommand parts: {''echo hello!''}) run'.
    (self expect: (self x: '!git show stash\@{0}!')) to equal: '(ExternalCommand parts: {''git show stash@{0}''}) run'.
    (self expect: (self x: '!echo a\\!')) to equal: '(ExternalCommand parts: {''echo a\''}) run'.
    (self expect: (self x: '!grep ''\d+'' f!')) to equal: '(ExternalCommand parts: {''grep ''''\d+'''' f''}) run'.
    (self expect: [self x: '!echo \!']) to raise: ShellSyntaxError.
    (self expect: (self x: '!find . -exec rm {} ;!')) to equal: '(ExternalCommand parts: {''find . -exec rm {} ;''}) run'.
    (self expect: (self x: '!scp f user@host:/x!')) to equal: '(ExternalCommand parts: {''scp f user@host:/x''}) run'
  ]
  "apostrophes du shell : ni ! ni @{ n'y sont protégés (règle bête)"
  testQuotesDoNotProtect [
    (self expect: (self x: '!echo ''a!')) to equal: '(ExternalCommand parts: {''echo ''''a''}) run'.
    (self expect: (self x: '!echo ''@{x}''!')) to equal: '(ExternalCommand parts: {''echo ''''''. {x}. ''''''''}) run'
  ]
  "messages lus avant le lancement : pas de run"
  testPreLaunchMessages [
    (self expect: (self x: '!vim f! tty')) to equal: '(ExternalCommand parts: {''vim f''}) tty'.
    (self expect: (self x: '!grep -q x f! succeeded ifTrue: [1]')) to equal: '(ExternalCommand parts: {''grep -q x f''}) succeeded ifTrue: [1]'.
    (self expect: (self x: '!cat! stdin: ''a''; result')) to equal: '(ExternalCommand parts: {''cat''}) stdin: ''a''; result'.
    (self expect: (self x: '!a!
  argv')) to equal: '(ExternalCommand parts: {''a''})
  argv'.
    (self expect: (self x: '!a! results')) to equal: '(ExternalCommand parts: {''a''}) run results'.
    (self expect: (self x: '!a! tty: 1')) to equal: '(ExternalCommand parts: {''a''}) run tty: 1'.
    (self expect: (self x: '!a! , ''x''')) to equal: '(ExternalCommand parts: {''a''}) run , ''x'''.
    ShellSyntax preLaunchSelectors do: [:s |
      (self expect: ((self x: '!a! ' , s) includesSubstring: ' run')) to beFalse]
  ]
  "les sauts de ligne sont gardés : les erreurs de compilation (par ligne) restent justes"
  testLinesArePreserved [
    | l |
    l := '1.
!echo a
b!.
x := @y'.
    (self expect: (self newlines: (self x: l))) to equal: (self newlines: l)
  ]
  testErrors [
    (self expect: [self x: '!git status']) to raise: ShellSyntaxError withMessage: 'ligne 1 : ! attendu (commande du shell non fermée)'.
    (self expect: [self x: '1.
!echo @{x']) to raise: ShellSyntaxError withMessage: 'ligne 2 : } attendu (commande du shell non fermée)'.
    (self expect: [self x: '!echo @{ {x }!']) to raise: ShellSyntaxError
  ]
  "réécrite puis réécrite à nouveau : identique (le shell du bureau réécrit la ligne d'un bloc)"
  testExpandIsIdempotent [
    #('!git status!' '!cp @{a} ''x y''! ==> count' '!echo it\!s @{''!''}!' '!a! tty') do: [:l | | t |
      t := self x: l.
      (self expect: (self x: t)) to equal: t]
  ]
  "commandes et interpolations repérées (octets) : coloration et complétion"
  testSpans [
    (self expect: (ShellSyntax spansOf: 'abc')) to equal: #().
    (self expect: (ShellSyntax spansOf: 'x := !ls @{a}! size') asArray) to equal: #(#(#interp 12 12) #(#command 6 14)).
    (self expect: (ShellSyntax spansOf: '!é @{1}!') asArray) to equal: #(#(#interp 7 7) #(#command 1 9)).
    (self expect: (ShellSyntax spansOf: '!echo @{x') asArray) to equal: #(#(#command 1 9) #(#interp 9 9)).
    (self expect: (ShellSyntax openAtEnd: '!echo @{x')) to equal: #(#interp 9).
    (self expect: (ShellSyntax openAtEnd: '!a! !b')) to equal: #(#command 5).
    (self expect: (ShellSyntax openAtEnd: '!a!')) to beNil.
    (self expect: (ShellSyntax openAtEnd: '''!a')) to beNil
  ]
  testHighlight [
    | cyan |
    cyan := Ansi csi: '36m'.
    (self expect: (ShellSyntax highlight: '3 + 4')) to equal: (Highlighter highlight: '3 + 4').
    (self expect: (ShellSyntax highlight: '!ls -l!')) to equal: cyan , '!ls -l!' , Ansi reset.
    (self expect: (ShellSyntax highlight: '!echo @{''a''}!')) to equal:
      cyan , '!echo @{' , Ansi reset , (Highlighter highlight: '''a''') , cyan , '}!' , Ansi reset.
    (self expect: (ShellSyntax highlight: 'x := !a!')) to equal: (Highlighter highlight: 'x := ') , cyan , '!a!' , Ansi reset.
    (self expect: (ShellSyntax highlight: '!git st')) to equal: cyan , '!git st' , Ansi reset
  ]
  testIncomplete [
    #('!git' '!echo @{x' '!echo @{ {x }!' '[ !x!' '!a! [' '!a! @{' '''abc' '"abc' '(1 +') do: [:l |
      (self expect: (Shell isIncomplete: l)) to beTrue].
    #('' 'abc' '!a!' '!echo {!' '!echo it''s!' '!echo (!' '!echo [ ]]!' '$[' '{1}') do: [:l |
      (self expect: (Shell isIncomplete: l)) to beFalse]
  ]
  "le texte réécrit compile (sans être évalué) : ExternalCommand peut ne pas encore exister"
  testRewrittenTextParses [
    #('!git status!' '!cp @{1. 2} ''a''! size' '!vim f! tty' '!cat! stdin: ''x''; result' '!a
b! ==> count') do: [:l |
      (self expect: (StParser parseDoIt: (self x: l)) notNil) to beTrue]
  ]
]
