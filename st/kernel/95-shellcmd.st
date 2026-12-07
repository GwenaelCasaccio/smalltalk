"Commandes externes du shell : !git status!, !ls -lh /tmp!, !cp @{src} @{dest}/backup/!. Syntaxe
 réservée au shell (REPL et shell du bureau) : Smalltalk ne change pas. La ligne tapée est réécrite
 en Smalltalk ordinaire par ShellSyntax expand: (grammaire ShellLineGrammar), avant la compilation :
   !cp @{src} @{dest}/x!   ->   (ExternalCommand parts: {'cp '. {src}. ' '. {dest}. '/x'}) run
 Règle : ! ouvre, le premier ! non échappé ferme ; @{…} est un tableau Smalltalk étalé en arguments ;
 échappements \! \@ \\ (un \ suivi d'autre chose reste un \). Les parties Smalltalk de la ligne sont
 recopiées telles quelles (chaînes, commentaires et $x reconnus pour ne pas se tromper de !) ; une
 ligne sans ! hors de ceux-ci ressort identique. Les sauts de ligne sont gardés (les erreurs de
 compilation, données par ligne, restent justes). Plan : docs/journal/commandes.md."

"commande ou interpolation non fermée (la ligne tapée est incomplète)"
Error subclass: ShellSyntaxError [
  description [ ^'Shell syntax error' ]
]

Grammar subclass: ShellLineGrammar [
  ShellLineGrammar class >> grammar [ ^'
-- grammaire totale : toute ligne est lue, ou refusée par une ShellSyntaxError (commande ou
-- interpolation non fermée) signalée par une action
line     = seg*:ss end                                  -> [self join: ss]
seg      = command | sstring | comment | charlit
         | <(~[!''"$] .)+>
-- contenu Smalltalk d''une interpolation : accolades équilibrées jusqu''à la } fermante
inner    = iseg*:ss                                     -> [self join: ss]
iseg     = command | sstring | comment | charlit
         | "{" inner:x close:c                          -> [''{'' , x , c]
         | <(~[!''"${}] .)+>
close    = "}" | end                                    -> [self missing: ''}'']
sstring  = <$'' ($'' $'' | ~$'' .)* ($'' | end)>
comment  = <$" (~$" .)* ($" | end)>
charlit  = <$$ .?>
command  = "!" cpart*:ps (("!" | end -> [self missing: ''!''])) after:a -> [self command: ps launch: a isNil]
cpart    = "\\" ([!@\\]:c -> [String with: c] | -> [''\''])
         | "@{" inner:x close                           -> [Array with: x]
         | <(~[!\\] ~"@{" .)+>
-- message envoyé directement à la commande : l''un de ShellSyntax preLaunchSelectors, ou nil
after    = &(blank* <letter (alnum | "_")* ":"?>):s ?[ShellSyntax preLaunchSelectors includes: s] -> [s]
         | -> [nil]
blank    = [ \t\r\n]
' ]
  join: pieces [
    | w |
    w := WriteStream on: (String new: 64).
    pieces do: [:p | w nextPutAll: p].
    ^w contents
  ]
  missing: aString [
    | lc |
    lc := self lineColumnAt: pos.
    ^ShellSyntaxError signal: 'ligne ' , (lc at: 1) printString , ' : ' , aString , ' attendu (commande du shell non fermée)'
  ]
  "parties : chaînes (texte littéral, échappements décodés) et tableaux à un élément (source d'une
   interpolation) ; les textes consécutifs sont fusionnés"
  command: parts launch: aBoolean [
    | w lit first |
    w := WriteStream on: (String new: 64).
    w nextPutAll: '(ExternalCommand parts: {'.
    lit := nil. first := true.
    parts do: [:p |
      p isString
        ifTrue: [lit := lit isNil ifTrue: [p] ifFalse: [lit , p]]
        ifFalse: [
          lit isNil ifFalse: [first ifFalse: [w nextPutAll: '. ']. first := false. self literal: lit on: w. lit := nil].
          first ifFalse: [w nextPutAll: '. ']. first := false.
          w nextPut: ${; nextPutAll: (p at: 1); nextPut: $}]].
    lit isNil ifFalse: [first ifFalse: [w nextPutAll: '. ']. self literal: lit on: w].
    w nextPutAll: '})'.
    aBoolean ifTrue: [w nextPutAll: ' run'].
    ^w contents
  ]
  literal: aString on: w [
    w nextPut: $'.
    aString do: [:c | c = $' ifTrue: [w nextPut: $']. w nextPut: c].
    w nextPut: $'
  ]
]
Eval [ ShellLineGrammar compileGrammar ]

Object subclass: ShellSyntax [
  "messages qui, envoyés directement après !…!, sont reçus par la commande avant son lancement
   (la réécriture n'ajoute pas alors le run qui la lance)"
  ShellSyntax class >> preLaunchSelectors [
    ^#('tty' 'stream' 'stdin:' 'env:' 'argv' 'succeeded' 'result' 'ifSucceeded:' 'ifFailed:')
  ]
  "texte Smalltalk à compiler pour la ligne tapée ; ShellSyntaxError si une commande ou une
   interpolation n'est pas fermée"
  ShellSyntax class >> expand: aString [
    (aString includes: $!) ifFalse: [^aString].
    ^ShellLineGrammar parse: aString
  ]
  "la ligne est-elle incomplète : commande, interpolation, chaîne, commentaire ou crochet ouvert ?"
  ShellSyntax class >> isIncomplete: aString [
    | t |
    t := [self expand: aString] on: ShellSyntaxError do: [:e | ^true].
    ^self bracketsOpen: t
  ]
  "vrai si text laisse un crochet, une parenthèse, une accolade, une chaîne ou un commentaire ouvert"
  ShellSyntax class >> bracketsOpen: text [
    | depth i n b mode |
    depth := 0. i := 1. n := text size. mode := 0.
    [i <= n] whileTrue: [
      b := (text at: i) value.
      mode = 1 ifTrue: [b = 39 ifTrue: [mode := 0]] ifFalse: [
      mode = 2 ifTrue: [b = 34 ifTrue: [mode := 0]] ifFalse: [
        b = 39 ifTrue: [mode := 1].
        b = 34 ifTrue: [mode := 2].
        b = 36 ifTrue: [i := i + 1].
        (b = 91 or: [b = 40 or: [b = 123]]) ifTrue: [depth := depth + 1].
        (b = 93 or: [b = 41 or: [b = 125]]) ifTrue: [depth := depth - 1]]].
      i := i + 1].
    ^depth > 0 or: [mode ~= 0]
  ]
]
