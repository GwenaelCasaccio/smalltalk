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

"--- mots d'une commande : découpés à l'exécution, sur une entrée structurée (les caractères des
 morceaux littéraux, entrecoupés des tableaux des interpolations)"

"partie d'un mot : texte nu (motifs et ~ développés au lancement), texte entre apostrophes, ou valeur
 (tableau d'une interpolation @{…})"
Object subclass: CommandPart [
  | kind text |
  CommandPart class >> bare: s [ ^self new setKind: #bare text: s ]
  CommandPart class >> quoted: s [ ^self new setKind: #quoted text: s ]
  CommandPart class >> value: anArray [ ^self new setKind: #value text: anArray ]
  setKind: k text: t [ kind := k. text := t ]
  kind [ ^kind ]
  isBare [ ^kind == #bare ]
  isQuoted [ ^kind == #quoted ]
  isValue [ ^kind == #value ]
  "texte (nu ou entre apostrophes) ou tableau des valeurs"
  text [ ^text ]
  printOn: aStream [ aStream nextPutAll: kind; nextPut: $(; print: text; nextPut: $) ]
]

"un mot de la commande : une suite de parties collées"
Object subclass: CommandWord [
  | parts |
  CommandWord class >> parts: anArray [ ^self new setParts: anArray ]
  setParts: anArray [ parts := anArray ]
  parts [ ^parts ]
  "texte d'un mot fait d'une seule partie nue (seul cas où ~ et les motifs sont développés), ou nil"
  bareText [ ^(parts size = 1 and: [parts first isBare]) ifTrue: [parts first text] ifFalse: [nil] ]
  "arguments du mot, sans développement : une interpolation seule est étalée (zéro, un ou plusieurs
   arguments) ; collée à du texte, elle doit donner un seul argument"
  arguments [
    | w |
    (parts size = 1 and: [parts first isValue]) ifTrue: [^CommandWord spread: parts first text].
    w := WriteStream on: (String new: 32).
    parts do: [:p |
      p isValue
        ifTrue: [ | a |
          a := CommandWord spread: p text.
          a size = 1 ifFalse: [^RunError signal: 'une interpolation collée à du texte doit donner un seul argument (ici ' , a size printString , ')'].
          w nextPutAll: a first]
        ifFalse: [w nextPutAll: p text]].
    ^Array with: w contents
  ]
  printOn: aStream [ aStream nextPutAll: 'CommandWord'; print: parts asArray ]

  "arguments donnés par les valeurs d'une interpolation : chaîne ou symbole, nombre, caractère,
   FileEntry (son chemin), collection (ses éléments, un seul niveau) ; jamais redécoupés"
  CommandWord class >> spread: anArray [
    | r |
    r := OrderedCollection new.
    anArray do: [:e | self add: e to: r nested: true].
    ^r asArray
  ]
  CommandWord class >> add: e to: r nested: aBoolean [
    | p |
    e isString ifTrue: [^r add: e asString].
    e isNumber ifTrue: [
      e isFraction ifTrue: [^r add: e numerator printString , '/' , e denominator printString].
      ^r add: e printString].
    e isCharacter ifTrue: [^r add: (String with: e)].
    (e isKindOf: FileEntry) ifTrue: [^r add: e path].
    (aBoolean and: [e isKindOf: Collection]) ifTrue: [^e do: [:x | self add: x to: r nested: false]].
    p := e printString.
    p size > 60 ifTrue: [p := (p copyFrom: 1 to: 60) , '…'].
    ^RunError signal: 'valeur qui ne peut pas être un argument : ' , p
  ]
]

Grammar subclass: CommandWords [
  CommandWords class >> grammar [ ^'
-- grammaire totale sur une entrée structurée : caractères et tableaux (interpolations)
words    = blank* word*:ws end                         -> [ws asArray]
word     = part+:ps blank*                             -> [CommandWord parts: (self flatten: ps)]
part     = bare | quoted | value
bare     = <(~$'' ~blank char)+>:s                     -> [CommandPart bare: (self text: s)]
-- entre apostrophes : texte gardé tel quel, mais une interpolation reste une valeur (règle bête)
quoted   = $'' qpart*:ps ($'' | end -> [self unclosedQuote]) -> [ps isEmpty ifTrue: [CommandPart quoted: ''''] ifFalse: [ps asArray]]
qpart    = <(~$'' char)+>:s                            -> [CommandPart quoted: (self text: s)]
         | value
value    = :v ?[v isCharacter not]                     -> [CommandPart value: v]
char     = :c ?[c isCharacter]                         -> [c]
blank    = :c ?[c isCharacter and: [c isSeparator]]
' ]
  "entrée de la grammaire pour les parties d'une commande (chaînes et tableaux)"
  CommandWords class >> input: parts [
    | r |
    r := OrderedCollection new.
    parts do: [:p | p isString ifTrue: [r addAll: p characters] ifFalse: [r add: p]].
    ^r asArray
  ]
  "mots (CommandWord) des parties d'une commande"
  CommandWords class >> wordsOf: parts [ ^self parse: (self input: parts) ]
  text: aCollection [ ^String fromCharacters: aCollection ]
  flatten: parts [
    | r |
    r := OrderedCollection new.
    parts do: [:p | p isArray ifTrue: [r addAll: p] ifFalse: [r add: p]].
    ^r asArray
  ]
  unclosedQuote [ ^ShellSyntaxError signal: 'apostrophe non fermée dans la commande' ]
]
Eval [ CommandWords compileGrammar ]
