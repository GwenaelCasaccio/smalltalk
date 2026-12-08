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
  "constructions ouvertes (#(genre début)) et fermées (#(genre début fin)), positions en caractères :
   la grammaire est totale, une construction ouverte n'est jamais défaite par un retour arrière"
  | opened spans |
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
-- ![self open: …] et close: notent les commandes et les interpolations (coloration, complétion)
command  = "!" ![self open: #command at: pos - 1] cpart*:ps (("!" | end -> [self missing: ''!''])) after:a
           -> [self close: pos - 1. self command: ps launch: a isNil]
cpart    = "\\" ([!@\\]:c -> [String with: c] | -> [''\''])
         | "@{" ![self open: #interp at: pos] inner:x close -> [self close: pos - 2. Array with: x]
         | <(~[!\\] ~"@{" .)+>
-- message envoyé directement à la commande : l''un de ShellSyntax preLaunchSelectors, ou nil
after    = &(blank* <letter (alnum | "_")* ":"?>):s ?[ShellSyntax preLaunchSelectors includes: s] -> [s]
         | -> [nil]
blank    = [ \t\r\n]
' ]
  init [ super init. opened := OrderedCollection new. spans := OrderedCollection new ]
  open: kind at: p [ opened addLast: (Array with: kind with: p). ^nil ]
  close: p [ | o | o := opened removeLast. spans add: (Array with: (o at: 1) with: (o at: 2) with: p). ^nil ]
  "constructions fermées puis encore ouvertes (fin : celle du texte), en octets : #(genre début fin)
   (une commande de son ! à son !, une interpolation de son intérieur)"
  byteSpans [
    | r |
    r := OrderedCollection new.
    spans do: [:sp | r add: (Array with: (sp at: 1) with: (self byteAt: (sp at: 2)) with: (self byteAt: (sp at: 3) + 1) - 1)].
    opened do: [:o | r add: (Array with: (o at: 1) with: (self byteAt: (o at: 2)) with: source size)].
    ^r
  ]
  "construction ouverte la plus intérieure à la fin du texte, en octets : #(genre début) ou nil"
  innermostOpen [ opened isEmpty ifTrue: [^nil]. ^Array with: opened last first with: (self byteAt: opened last last) ]
  "octet du caractère p (p = limit + 1 : après la fin)"
  byteAt: p [
    source size = limit ifTrue: [^p].
    offsets isNil ifTrue: [self computeOffsets].
    ^offsets at: (p min: limit + 1)
  ]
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
  "grammaire après lecture de aString (rien n'est signalé : une construction non fermée reste ouverte)"
  ShellSyntax class >> scanned: aString [
    | g |
    g := ShellLineGrammar new.
    [g parse: aString rule: #line] on: ShellSyntaxError do: [:e | e return: nil].
    ^g
  ]
  "commandes et interpolations de aString, en octets : #(genre début fin) (voir byteSpans)"
  ShellSyntax class >> spansOf: aString [
    (aString includes: $!) ifFalse: [^#()].
    ^(self scanned: aString) byteSpans
  ]
  "construction non fermée la plus intérieure à la fin de aString : #(#command octet-du-!) ou
   #(#interp premier-octet-intérieur), nil s'il n'y en a pas"
  ShellSyntax class >> openAtEnd: aString [
    (aString includes: $!) ifFalse: [^nil].
    ^(self scanned: aString) innermostOpen
  ]
  "texte coloré pour le terminal : Smalltalk par Highlighter, commandes en cyan (leurs
   interpolations en Smalltalk)"
  ShellSyntax class >> highlight: s [
    | kinds spans out i j |
    spans := self spansOf: s.
    spans isEmpty ifTrue: [^Highlighter highlight: s].
    kinds := ByteArray new: s size.
    (spans asArray sort: [:a :b | (a at: 2) <= (b at: 2)]) do: [:sp |
      (sp at: 2) to: ((sp at: 3) min: s size) do: [:k | kinds at: k put: ((sp at: 1) == #command ifTrue: [1] ifFalse: [0])]].
    out := WriteStream on: (String new: s size * 2).
    i := 1.
    [i <= s size] whileTrue: [
      j := i.
      [j < s size and: [(kinds at: j + 1) = (kinds at: i)]] whileTrue: [j := j + 1].
      (kinds at: i) = 1
        ifTrue: [out nextPutAll: (Ansi csi: '36m'); nextPutAll: (s copyFrom: i to: j); nextPutAll: Ansi reset]
        ifFalse: [out nextPutAll: (Highlighter highlight: (s copyFrom: i to: j))].
      i := j + 1].
    ^out contents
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

"--- lancement"

"commande externe terminée avec un statut non nul : les instructions suivantes de la ligne ne
 tournent pas (set -e du shell) ; reprenable (le débogueur continue avec le résultat en échec)"
RunError subclass: CommandFailed [
  | result |
  CommandFailed class >> result: aProcessResult [ ^self new setResult: aProcessResult ]
  setResult: r [ result := r ]
  "le ProcessResult en échec"
  result [ ^result ]
  isResumable [ ^true ]
  description [ ^'Command failed' ]
]

"commande !…! du shell : parties (textes littéraux et tableaux des interpolations), découpées en
 mots au lancement (CommandWords), motifs et ~ développés, puis programme lancé sans shell (EXEC).
 La réécriture du shell ajoute run (lancement immédiat, CommandFailed si le statut n'est pas 0),
 sauf si la commande reçoit directement un message de ShellSyntax preLaunchSelectors. Une commande
 pas encore lancée qui est affichée au shell (Command) se lance alors."
Command subclass: ExternalCommand [
  | parts words stdin env result launched |
  "programmes et commandes internes d'un shell Unix qui ne sont pas des programmes"
  Builtins := nil.
  ExternalCommand class >> parts: anArray [ ^self basicNew setParts: anArray ]
  ExternalCommand class >> builtins [
    Builtins isNil ifTrue: [Builtins := Dictionary new.
      Builtins at: 'cd' put: 'cd to: ''…'''.
      Builtins at: 'export' put: 'env at: ''NOM'' put: ''valeur'''.
      Builtins at: 'unset' put: 'env remove: ''NOM'''.
      Builtins at: 'source' put: ':load fichier.st'.
      Builtins at: 'alias' put: 'alias name: ''x'' is: [ … ]'.
      Builtins at: 'exit' put: ':quit'].
    ^Builtins
  ]
  setParts: anArray [ parts := anArray. stdin := ''. env := OrderedCollection new. launched := false ]
  parts [ ^parts ]
  helpText [ ^'!programme arguments!     lance un programme (sans shell) ; voir :help' ]

  "--- avant le lancement"
  words [ words isNil ifTrue: [words := CommandWords wordsOf: parts]. ^words ]
  "arguments du programme (le premier est le programme) : mots, ~ et motifs développés dans le
   répertoire du processus ; rien n'est lancé"
  argv [
    | r |
    r := OrderedCollection new.
    self words do: [:w | r addAll: (self expand: w)].
    r isEmpty ifTrue: [^RunError signal: 'commande vide'].
    ^r asArray
  ]
  "~ en tête et motifs (* ? [ dans le dernier élément du chemin) d'un mot fait d'une seule partie nue"
  expand: aWord [
    | t home r |
    t := aWord bareText.
    t isNil ifTrue: [^aWord arguments].
    (t = '~' or: [t startsWith: '~/']) ifTrue: [
      home := Fs getenv: 'HOME'.
      home isNil ifFalse: [t := home , (t copyFrom: 2 to: t size)]].
    (self isPattern: t) ifFalse: [^Array with: t].
    r := [Glob expand: t] on: FileError do: [:e | #()].
    r isEmpty ifTrue: [^RunError signal: 'aucun fichier pour ' , t].
    ^(r asArray sort: [:a :b | a <= b])
  ]
  isPattern: t [
    | slash |
    slash := t size.
    [slash > 0 and: [(t at: slash) ~= $/]] whileTrue: [slash := slash - 1].
    slash + 1 to: t size do: [:i | ('*?[' includes: (t at: i)) ifTrue: [^true]].
    ^false
  ]
  "texte donné sur l'entrée standard"
  stdin: aString [ self checkNotLaunched. stdin := aString. ^self ]
  "variables pour ce seul lancement : Dictionary ou collection d'associations (valeur nil : retirée)"
  env: aCollection [
    self checkNotLaunched.
    (aCollection isKindOf: Dictionary)
      ifTrue: [aCollection keysAndValuesDo: [:k :v | env add: k -> v]]
      ifFalse: [aCollection do: [:a | env add: a key -> a value]].
    ^self
  ]
  checkNotLaunched [ launched ifTrue: [^RunError signal: 'commande déjà lancée : ' , self commandText] ]
  isLaunched [ ^launched ]

  "--- lancement"
  "ProcessResult quel que soit le statut (une seule fois)"
  result [
    launched ifTrue: [^result].
    result := self launchWith: [:argv | Fs exec: argv stdin: stdin echo: self echoing].
    launched := true.
    ^result
  ]
  "lancement immédiat de la réécriture : CommandFailed si le statut n'est pas 0"
  run [ ^self check: self result ]
  "programme interactif (vim, less, top) : hérite du terminal (EXEC_TTY) ; pas d'entrée donnée,
   sortie vide ; CommandFailed si le statut n'est pas 0"
  tty [
    self checkNotLaunched.
    stdin isEmpty ifFalse: [^RunError signal: 'stdin: est sans effet avec tty'].
    result := self launchWith: [:argv | Fs execTty: argv].
    launched := true.
    ^self check: result
  ]
  "source de pipe au fil de l'eau (!tail -f x.log! stream ==> first: 10) : le statut n'est pas
   vérifié (une étape qui s'arrête tôt arrête le programme, qui finit alors en échec)"
  stream [
    | j |
    self checkNotLaunched.
    j := self launchWith: [:argv | Job launch: argv options: 'merge'].
    launched := true.
    stdin isEmpty ifFalse: [j write: stdin].
    j closeInput.
    ^PipeStage on: j
  ]
  value [ ^self run ]
  succeeded [ ^self result succeeded ]
  ifSucceeded: aBlock [ | r | r := self result. ^r succeeded ifTrue: [self call: aBlock with: r] ifFalse: [r] ]
  ifFailed: aBlock [ | r | r := self result. ^r succeeded ifTrue: [r] ifFalse: [self call: aBlock with: r] ]
  call: aBlock with: r [ ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: r] ]
  check: r [
    | out lines tail |
    r succeeded ifTrue: [^r].
    out := r isEchoed ifTrue: [''] ifFalse: [r output].
    lines := out splitLines.
    tail := lines size > 5 ifTrue: [lines copyFrom: lines size - 4 to: lines size] ifFalse: [lines].
    "recommencer le cadre (débogueur) relance la commande"
    launched := false.
    (CommandFailed result: r) signal: r command , ' : statut ' , r status printString ,
      (tail inject: '' into: [:acc :l | acc , (String with: (Character value: 10)) , l]).
    ^r
  ]
  "sortie montrée au fur et à mesure : shell du bureau (Fs echoing) et REPL (#shellEcho)"
  echoing [ ^Fs echoing or: [(Processor activeProcess environment at: #shellEcho ifAbsent: [false]) == true] ]
  "lance aBlock sur les arguments, avec les variables de env: ; erreurs de lancement traduites"
  launchWith: aBlock [
    | argv old |
    Platform current runsPrograms ifFalse: [^RunError signal: 'pas de programmes externes sur cette plateforme (' , Platform current name , ')'].
    argv := self argv.
    old := Fs envOverlay.
    ^[env do: [:a | Fs setenv: a key asString to: (a value isNil ifTrue: [nil] ifFalse: [a value displayString])].
      [aBlock value: argv] on: FileError do: [:e | self launchError: e argv: argv]]
        ensure: [Fs envOverlay: old]
  ]
  launchError: e argv: argv [
    | prog hint |
    prog := argv first.
    (e code = 2 and: [(prog includes: $/) not and: [(Run new which: prog) isNil]]) ifTrue: [
      hint := self class builtins at: prog ifAbsent: [nil].
      hint isNil ifFalse: [^e return: (RunError signal: prog , ' n''est pas un programme (commande d''un shell Unix) : ' , hint)].
      ^e return: (RunError signal: 'programme introuvable : ' , prog)].
    e code = 13 ifTrue: [^e return: (RunError signal: 'permission refusée : ' , prog)].
    ^e pass
  ]

  "--- affichage (sans lancer)"
  commandText [
    | w |
    w := WriteStream on: (String new: 32).
    parts do: [:p | p isString ifTrue: [w nextPutAll: p] ifFalse: [w nextPutAll: '@{…}']].
    ^w contents
  ]
  printOn: aStream [ aStream nextPut: $!; nextPutAll: self commandText; nextPut: $! ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Array ByteArray Character Collection Command Dictionary Error FileEntry FileError Fs Glob
  Grammar Highlighter Job Object OrderedCollection PipeStage Platform Processor Run RunError String
  WriteStream"
