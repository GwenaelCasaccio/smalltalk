"Noyau : éditeur de ligne (LineEditor) et shell interactif (Shell)"

SystemDictionary extend [
  globalNames [ <primitive: #systemDictionaryGlobalNames> ^#() ]
]

Object subclass: LineEditor [
  | line cursor history histPos saved killed prompt promptWidth pasting |

  LineEditor class >> new [ ^self basicNew init ]
  init [
    history := OrderedCollection new.
    killed := ''. line := ''. cursor := 0. saved := ''. pasting := false
  ]
  history [ ^history ]
  line [ ^line ]
  cursor [ ^cursor ]
  "ajoute à l'historique ; vrai si l'entrée est nouvelle"
  remember: aString [
    (aString isEmpty or: [history notEmpty and: [history last = aString]]) ifTrue: [^false].
    history add: aString.
    ^true
  ]

  "Lit une ligne : renvoie la chaîne, #eof (Ctrl-D sur ligne vide / fin d'entrée) ou #abort (Ctrl-C)"
  readLine: aPrompt width: w [
    | result ev |
    prompt := aPrompt. promptWidth := w.
    line := ''. cursor := 0. saved := ''. pasting := false.
    histPos := history size + 1.
    self redraw.
    result := #continue.
    [result == #continue] whileTrue: [
      ev := Terminal readEvent.
      result := ev < 0 ifTrue: [#eof] ifFalse: [self handle: ev]].
    result == #accept ifTrue: [cursor := line size. self redraw. Transcript nl. ^line].
    result == #abort ifTrue: [Transcript show: (Ansi gray: '^C'); nl].
    ^result
  ]

  ok [ pasting ifFalse: [self redraw]. ^#continue ]

  handle: ev [
    | c ctrl alt shift sup |
    c := Key code: ev. ctrl := Key ctrl: ev. alt := Key alt: ev.
    shift := Key shift: ev. sup := Key super: ev.
    c = Key pasteStart ifTrue: [pasting := true. ^#continue].
    c = Key pasteEnd ifTrue: [pasting := false. ^self ok].
    (c = 13 and: [pasting]) ifTrue: [self insertString: (Utf8 encode: 10). ^self ok].
    (c = 13 or: [ctrl and: [c = 106]]) ifTrue: [^#accept].
    (ctrl and: [c = 99]) ifTrue: [^#abort].
    (ctrl and: [c = 100]) ifTrue: [
      line isEmpty ifTrue: [^#eof].
      self deleteForward. ^self ok].
    (c = 127 or: [ctrl and: [c = 104]]) ifTrue: [
      sup ifTrue: [self killRange: 0 to: cursor] ifFalse: [
      alt ifTrue: [self killRange: self wordStart to: cursor] ifFalse: [self deleteBackward]].
      ^self ok].
    c = Key delete ifTrue: [self deleteForward. ^self ok].
    (c = Key left and: [alt or: [ctrl]]) ifTrue: [cursor := self wordStart. ^self ok].
    (c = Key right and: [alt or: [ctrl]]) ifTrue: [cursor := self wordEnd. ^self ok].
    (alt and: [c = 98]) ifTrue: [cursor := self wordStart. ^self ok].
    (alt and: [c = 102]) ifTrue: [cursor := self wordEnd. ^self ok].
    (alt and: [c = 100]) ifTrue: [self killRange: cursor to: self wordEnd. ^self ok].
    (c = Key left and: [sup]) ifTrue: [cursor := 0. ^self ok].
    (c = Key right and: [sup]) ifTrue: [cursor := line size. ^self ok].
    (c = Key left or: [ctrl and: [c = 98]]) ifTrue: [cursor := self leftPos. ^self ok].
    (c = Key right or: [ctrl and: [c = 102]]) ifTrue: [cursor := self rightPos. ^self ok].
    (c = Key home or: [ctrl and: [c = 97]]) ifTrue: [cursor := 0. ^self ok].
    (c = Key end or: [ctrl and: [c = 101]]) ifTrue: [cursor := line size. ^self ok].
    (ctrl and: [c = 107]) ifTrue: [self killRange: cursor to: line size. ^self ok].
    (ctrl and: [c = 117]) ifTrue: [self killRange: 0 to: cursor. ^self ok].
    (ctrl and: [c = 119]) ifTrue: [self killRange: self wordStart to: cursor. ^self ok].
    (ctrl and: [c = 121]) ifTrue: [self insertString: killed. ^self ok].
    (ctrl and: [c = 116]) ifTrue: [self transpose. ^self ok].
    (ctrl and: [c = 108]) ifTrue: [Transcript show: Ansi clearScreen. ^self ok].
    (c = Key up or: [ctrl and: [c = 112]]) ifTrue: [self historyUp. ^self ok].
    (c = Key down or: [ctrl and: [c = 110]]) ifTrue: [self historyDown. ^self ok].
    c = Key pageUp ifTrue: [self historyTo: 1. ^self ok].
    c = Key pageDown ifTrue: [self historyTo: history size + 1. ^self ok].
    (ctrl and: [c = 114]) ifTrue: [self reverseSearch. ^self ok].
    c = Key tab ifTrue: [self complete. ^self ok].
    (ctrl or: [alt or: [sup]]) ifTrue: [^#continue].
    (c >= 32 and: [(Key isSpecial: c) not]) ifTrue: [
      self insertString: (Utf8 encode: c). ^self ok].
    ^#continue
  ]

  "--- édition (cursor = nombre d'octets avant le curseur)"
  insertString: s [
    line := (line copyFrom: 1 to: cursor), s, (line copyFrom: cursor + 1 to: line size).
    cursor := cursor + s size
  ]
  killRange: from to: to [
    from < to ifTrue: [
      killed := line copyFrom: from + 1 to: to.
      self deleteFrom: from to: to]
  ]
  deleteFrom: from to: to [
    line := (line copyFrom: 1 to: from), (line copyFrom: to + 1 to: line size).
    cursor := from
  ]
  deleteBackward [ self deleteFrom: self leftPos to: cursor ]
  deleteForward [
    | to at |
    to := self rightPos. at := cursor.
    self deleteFrom: at to: to
  ]
  leftPos [
    | p |
    p := cursor - 1.
    [p > 0 and: [Utf8 isContinuation: (line at: p + 1) value]] whileTrue: [p := p - 1].
    ^p max: 0
  ]
  rightPos [
    | p |
    p := cursor + 1.
    [p < line size and: [Utf8 isContinuation: (line at: p + 1) value]] whileTrue: [p := p + 1].
    ^p min: line size
  ]
  isWordAt: p [
    | b |
    b := (line at: p) value.
    ^b >= 128 or: [Highlighter isWordByte: b]
  ]
  wordStart [
    | p |
    p := cursor.
    [p > 0 and: [(self isWordAt: p) not]] whileTrue: [p := p - 1].
    [p > 0 and: [self isWordAt: p]] whileTrue: [p := p - 1].
    ^p
  ]
  wordEnd [
    | p |
    p := cursor.
    [p < line size and: [(self isWordAt: p + 1) not]] whileTrue: [p := p + 1].
    [p < line size and: [self isWordAt: p + 1]] whileTrue: [p := p + 1].
    ^p
  ]
  transpose [
    | a b |
    (cursor > 0 and: [line size > 1]) ifTrue: [
      cursor = line size ifTrue: [cursor := self leftPos].
      a := self leftPos.
      b := self rightPos.
      line := (line copyFrom: 1 to: a), (line copyFrom: cursor + 1 to: b), (line copyFrom: a + 1 to: cursor), (line copyFrom: b + 1 to: line size).
      cursor := b]
  ]

  "--- historique"
  historyTo: n [
    histPos = (history size + 1) ifTrue: [saved := line].
    histPos := n.
    line := histPos > history size ifTrue: [saved] ifFalse: [history at: histPos].
    cursor := line size
  ]
  historyUp [ histPos > 1 ifTrue: [self historyTo: histPos - 1] ]
  historyDown [ histPos <= history size ifTrue: [self historyTo: histPos + 1] ]

  "indice du premier octet de needle dans hay, ou 0"
  indexOfText: needle in: hay [
    | i n found |
    n := needle size. i := 1. found := 0.
    [found = 0 and: [i + n - 1 <= hay size]] whileTrue: [
      (hay copyFrom: i to: i + n - 1) = needle ifTrue: [found := i] ifFalse: [i := i + 1]].
    ^found
  ]
  "indice de l'entrée d'historique la plus récente <= p contenant q, ou 0"
  searchFrom: p query: q [
    | i found |
    i := p. found := 0.
    [found = 0 and: [i >= 1]] whileTrue: [
      (self indexOfText: q in: (history at: i)) > 0 ifTrue: [found := i] ifFalse: [i := i - 1]].
    ^found
  ]
  reverseSearch [
    | query pos ev c done found |
    query := ''. pos := history size. found := 0. done := false.
    [done] whileFalse: [
      Transcript show: (Ansi column: 1); show: '(search)`', query, ''': '; show: (found > 0 ifTrue: [(history at: found) displayString] ifFalse: ['']); show: Ansi clearToEnd.
      ev := Terminal readEvent.
      c := Key code: ev.
      ev < 0 ifTrue: [done := true] ifFalse: [
        ((Key ctrl: ev) and: [c = 114])
          ifTrue: [found > 1 ifTrue: [pos := found - 1. found := self searchFrom: pos query: query]]
          ifFalse: [
            (c = 13 or: [c = 27 or: [(Key ctrl: ev) and: [c = 103 or: [c = 99]]]])
              ifTrue: [
                (c = 13 and: [found > 0]) ifTrue: [line := history at: found. cursor := line size].
                done := true]
              ifFalse: [
                c = 127
                  ifTrue: [
                    query isEmpty ifFalse: [query := query copyFrom: 1 to: query size - 1].
                    pos := history size. found := self searchFrom: pos query: query]
                  ifFalse: [
                    ((Key isSpecial: c) or: [c < 32 or: [(Key ctrl: ev) or: [Key alt: ev]]])
                      ifTrue: [done := true]
                      ifFalse: [
                        query := query, (Utf8 encode: c).
                        pos := history size. found := self searchFrom: pos query: query]]]]]]
  ]

  "--- complétion (ShellCompleter : noms, messages du receveur, chemins dans une chaîne, :commandes) ;
   un candidat ou un début commun : inséré ; sinon la liste des candidats sous la ligne"
  complete [
    | c r ls |
    c := [ShellCompleter complete: line cursor: cursor] on: Error do: [:e | nil].
    c isNil ifTrue: [
      (cursor > 0 and: [Highlighter isWordByte: (line at: cursor) value]) ifFalse: [self insertString: '  '].
      ^self].
    c isEmpty ifTrue: [^self].
    r := c applyTo: line.
    r notNil ifTrue: [line := r first. cursor := r last. ^self].
    ls := c labels.
    Transcript nl.
    (ls size > ShellCompleter maxListed ifTrue: [ls copyFrom: 1 to: ShellCompleter maxListed] ifFalse: [ls])
      do: [:n | Transcript show: (Ansi cyan: n); show: '  '].
    ls size > ShellCompleter maxListed ifTrue: [
      Transcript show: (Ansi gray: '… (+' , (ls size - ShellCompleter maxListed) printString , ')')].
    Transcript nl
  ]

  "--- affichage"
  charOffset: k [
    "nombre d'octets occupés par les k premiers caractères"
    | i n seen |
    i := 0. n := line size. seen := 0.
    [i < n and: [seen < k or: [Utf8 isContinuation: (line at: i + 1) value]]] whileTrue: [
      (Utf8 isContinuation: (line at: i + 1) value) ifFalse: [seen := seen + 1].
      i := i + 1].
    ^i
  ]
  redraw [
    | avail total curCol first shown col a b |
    avail := Terminal columns - promptWidth - 1.
    total := Utf8 widthOf: line upTo: line size.
    curCol := Utf8 widthOf: line upTo: cursor.
    Transcript show: (Ansi column: 1); show: prompt.
    total <= avail
      ifTrue: [shown := line. col := promptWidth + curCol]
      ifFalse: [
        first := (curCol - avail + 1) max: 0.
        a := self charOffset: first.
        b := self charOffset: first + avail.
        shown := line copyFrom: a + 1 to: b.
        col := promptWidth + curCol - first].
    Transcript show: (ShellSyntax highlight: shown); show: Ansi clearToEnd; show: (Ansi column: col + 1).
    Terminal flush
  ]
]

Object subclass: Shell [
  Editor := nil.
  Hyperlinks := nil.
  PreviewLines := 100.
  Background := nil.
  Started := false.
  Pending := nil.
  Quiet := false.
  "ligne tapée de la dernière entrée (avant la réécriture des commandes !…!), nil après :load"
  Typed := nil.
  Shell class >> editor [
    Editor isNil ifTrue: [Editor := LineEditor new].
    ^Editor
  ]
  "répertoire courant à afficher dans l'invite, ou nil sans système de fichiers"
  Shell class >> cwdLabel [
    | c home |
    c := Fs cwdOrNil.
    c isNil ifTrue: [^nil].
    home := Fs getenv: 'HOME'.
    (home notNil and: [home size > 1 and: [c startsWith: home]]) ifTrue: [
      (c size = home size or: [(c at: home size + 1) = $/]) ifTrue: [^'~' , (c copyFrom: home size + 1 to: c size)]].
    ^c
  ]
  Shell class >> prompt [
    | l |
    l := self cwdLabel.
    ^(Ansi csi: '1;32m'), 'st', Ansi reset,
      (l isNil ifTrue: [''] ifFalse: [(Ansi csi: '34m'), ':', l, Ansi reset]),
      (Ansi csi: '90m'), '> ', Ansi reset
  ]
  "largeur visible (en caractères) de l'invite"
  Shell class >> promptWidth [
    | l n |
    l := self cwdLabel.
    l isNil ifTrue: [^4].
    n := 0.
    1 to: l size do: [:i | | b | b := (l at: i) value. (b >= 128 and: [b < 192]) ifFalse: [n := n + 1]].
    ^n + 5
  ]
  Shell class >> continuationPrompt [ ^(Ansi csi: '90m'), '..  ', Ansi reset ]
  Shell class >> banner [
    Transcript show: (Ansi bold: 'Smalltalk'); show: ' - :help pour l''aide, Ctrl-D ou :quit pour quitter'; nl
  ]

  "vrai si text laisse un crochet, une parenthèse, une accolade, une chaîne, un commentaire, une
   commande !…! ou une interpolation @{…} ouverts"
  Shell class >> isIncomplete: text [ ^ShellSyntax isIncomplete: text ]

  "texte sans espaces de tête/queue"
  Shell class >> trim: s [
    | a b |
    a := 1. b := s size.
    [a <= b and: [(s at: a) value <= 32]] whileTrue: [a := a + 1].
    [b >= a and: [(s at: b) value <= 32]] whileTrue: [b := b - 1].
    ^s copyFrom: a to: b
  ]

  "lit une entrée complète (éventuellement sur plusieurs lignes) ; nil à la fin"
  Shell class >> readInput [
    | text r done result ed first |
    ed := self editor.
    Started ifFalse: [Started := true. self startup].
    Pending notNil ifTrue: [r := Pending. Pending := nil. Typed := nil. ^r].
    Job reportFinished.
    self reportBlocks.
    text := ''. done := false. result := nil.
    [done] whileFalse: [
      first := text isEmpty.
      r := ed readLine: (first ifTrue: [self prompt] ifFalse: [self continuationPrompt]) width: (first ifTrue: [self promptWidth] ifFalse: [4]).
      r isSymbol
        ifTrue: [r == #eof ifTrue: [done := true] ifFalse: [text := '']]
        ifFalse: [
          text := first ifTrue: [r] ifFalse: [text, (Utf8 encode: 10), r].
          (self isIncomplete: text) ifFalse: [
            (ed remember: text) ifTrue: [self saveEntry: text].
            (self trim: text) isEmpty
              ifTrue: [text := '']
              ifFalse: [
                (text at: 1) value = 58
                  ifTrue: [
                    (self command: (self trim: text)) ifTrue: [done := true].
                    Pending notNil ifTrue: [result := Pending. Pending := nil. Typed := nil. done := true].
                    text := '']
                  ifFalse: [
                    result := self expandTyped: text.
                    result isNil ifTrue: [text := ''] ifFalse: [done := true]]]]]].
    ^result
  ]

  "texte à évaluer pour la ligne tapée : commandes !…! réécrites (ShellSyntax) ; nil (erreur
   affichée) si une commande n'est pas fermée. La sortie des programmes lancés est montrée au fur et à
   mesure (#shellEcho, voir ExternalCommand>>echoing)"
  Shell class >> expandTyped: text [
    Typed := text.
    Processor activeProcess environment at: #shellEcho put: true.
    ^[ShellSyntax expand: text] on: ShellSyntaxError do: [:e |
      Typed := nil.
      Transcript show: (Ansi red: e messageText); nl.
      Terminal flush.
      nil]
  ]
  Shell class >> typed [ ^Typed ]

  "commandes ':xxx' ; renvoie vrai pour quitter"
  Shell class >> command: cmd [
    (cmd = ':quit' or: [cmd = ':q']) ifTrue: [^true].
    cmd = ':help' ifTrue: [self help. ^false].
    cmd = ':clear' ifTrue: [Transcript show: Ansi clearScreen. ^false].
    (cmd startsWith: ':load ') ifTrue: [self load: (self trim: (cmd copyFrom: 7 to: cmd size)). ^false].
    cmd = ':keys' ifTrue: [self keyTester. ^false].
    "recettes d'image (st image recipes|check|build|derive, docs/bootstrap.md)"
    cmd = ':recipes' ifTrue: [(ImageCommand new out: Transcript) run: #('recipes'). ^false].
    #(':check ' ':build ' ':derive ') do: [:p |
      (cmd startsWith: p) ifTrue: [
        (ImageCommand new out: Transcript) run: {p copyFrom: 2 to: p size - 1} , (cmd copyFrom: p size + 1 to: cmd size) substrings asArray.
        ^false]].
    cmd = ':gui' ifTrue: [Desktop open. ^false].
    cmd = ':gui native' ifTrue: [Desktop openNative. ^false].
    cmd = ':history' ifTrue: [
      self editor history doWithIndex: [:h :i | Transcript show: (Ansi gray: i printString, ' '); show: (ShellSyntax highlight: h); nl].
      ^false].
    Transcript show: (Ansi red: 'commande inconnue : ', cmd); nl.
    ^false
  ]

  "--- historique persistant (~/.st_history, une entrée par ligne : antislash et retour à la ligne échappés) et fichier de démarrage ~/.strc"
  Shell class >> homeFile: name [
    | home |
    home := Fs getenv: 'HOME'.
    ^home isNil ifTrue: [nil] ifFalse: [Fs join: home with: name]
  ]
  Shell class >> historyPath [ ^self homeFile: '.st_history' ]
  Shell class >> encodeEntry: s [
    | out b |
    out := ''.
    1 to: s size do: [:i |
      b := (s at: i) value.
      out := out , (b = 92 ifTrue: ['\\'] ifFalse: [b = 10 ifTrue: ['\n'] ifFalse: [s copyFrom: i to: i]])].
    ^out
  ]
  Shell class >> decodeEntry: s [
    | out i n b |
    out := ''. i := 1. n := s size.
    [i <= n] whileTrue: [
      b := (s at: i) value.
      (b = 92 and: [i < n])
        ifTrue: [
          i := i + 1.
          out := out , ((s at: i) value = 110 ifTrue: [String new: 1 withAll: (Character value: 10)] ifFalse: [s copyFrom: i to: i])]
        ifFalse: [out := out , (s copyFrom: i to: i)].
      i := i + 1].
    ^out
  ]
  Shell class >> saveEntry: text [
    | path |
    path := self historyPath.
    path isNil ifFalse: [Fs sys: 13 a: path b: (self encodeEntry: text) , (String new: 1 withAll: (Character value: 10))]
  ]
  Shell class >> loadHistory [
    | path lines first |
    path := self historyPath.
    path isNil ifTrue: [^nil].
    (Fs sys: 11 a: path b: nil) < 0 ifTrue: [^nil].
    lines := Fs primFetch splitLines.
    first := (lines size - 999) max: 1.
    first to: lines size do: [:i | self editor remember: (self decodeEntry: (lines at: i))].
    "le fichier ne grossit pas indéfiniment"
    lines size > 2000 ifTrue: [
      Fs sys: 12 a: path b: (self historyText: lines from: first)]
  ]
  Shell class >> historyText: lines from: first [
    | s |
    s := WriteStream on: (String new: 4096).
    first to: lines size do: [:i | s nextPutAll: (lines at: i); nextPut: (Character value: 10)].
    ^s contents
  ]
  "sortie des programmes (run line:, run command:) au fil de l'eau : tail -f, builds longs ;
   Fs echoing: false (dans ~/.strc par exemple) la capture en entier comme avant"
  Shell class >> startup [
    | rc |
    Fs echoing: true.
    "questions of file jobs left to #ask (cp from:to:onConflict: #ask) are answered at a prompt"
    Processor activeProcess environment at: #ioPrompt put: [:p | | r | r := LineEditor new readLine: p width: (Utf8 columnsOf: p). r isString ifTrue: [r] ifFalse: [nil]].
    self loadHistory.
    rc := self homeFile: '.strc'.
    (rc notNil and: [(Fs exists: rc) and: [(Fs isDirectory: rc) not]]) ifTrue: [self load: rc]
  ]

  "charge un fichier .st : son texte est évalué par le REPL (sans afficher de résultat)"
  Shell class >> load: path [
    | text |
    text := Fs sys: 11 a: path b: nil.
    text < 0 ifTrue: [Transcript show: (Ansi red: path , ': ' , (FileError describe: 0 - text)); nl. ^nil].
    Pending := Fs primFetch.
    Quiet := true
  ]

  Shell class >> help [
    #('Saisie :'
      '  Entrée valider · Ctrl-J idem · Ctrl-C annuler · Ctrl-D quitter (ligne vide)'
      '  ← → / Ctrl-B Ctrl-F caractère · Alt/Ctrl-← → ou Alt-B Alt-F mot · Home/End Ctrl-A Ctrl-E'
      '  ⌘-← ⌘-→ début/fin (terminal kitty) · Backspace Delete · Ctrl-W Alt-Backspace Alt-D mots'
      '  Ctrl-K Ctrl-U supprime fin/début · Ctrl-Y colle · Ctrl-T échange · Ctrl-L efface l''écran'
      '  ↑ ↓ / Ctrl-P Ctrl-N historique · PageUp/PageDown premier/dernier · Ctrl-R recherche'
      '  Tab complète noms, messages et chemins · [ ( { ou '' non fermés : saisie sur plusieurs lignes'
      'Commandes : :help :quit :clear :history :keys :gui (bureau plein écran) :gui native (écran natif) :load fichier.st'
      '  :recipes :check RECETTE :build RECETTE -o SORTIE|--snapshot :derive SOURCE … (images, docs/bootstrap.md)'
      'Programmes : !git status! lance le programme (sans shell, motifs * ? [ ] et ~ développés) ;'
      '  @{expr} passe des valeurs Smalltalk (!cp @{src} @{dest}/x!) · \! \@ \\ échappent · un statut non nul'
      '  arrête la ligne (succeeded, result, ifFailed: : sans erreur) · !vim f! tty · !tail -f x! stream ==> first: 5'
      'Pipes : valeur ==> message ==> message (ex. cat file: ''app.log'' ==> grep: ''error'' ==> count) ;'
      '  étapes : grep: grepFixed: where: each: sortBy: first: last: count text exec: writeTo: appendTo:'
      '    head: tail: wc sortLines (sortLines: #(#reverse #numeric #ignoreCase #unique))'
      'Programmes : run line: ''make -j8'' montre la sortie au fil de l''eau (tail -f, builds ; Ctrl-C arrête,'
      '  le ProcessResult garde la sortie) ; affichage arrêté après 1000 lignes (Fs echoLines: n, nil = sans limite) ;'
      '  Fs echoing: false pour la capturer sans l''afficher'
      'Texte : wc file: · head file: (lines: n) · tail file: (lines: n) · sort file: (options: …) ; wc help…'
      'Fichiers : les noms affichés (ls, find, grep) sont des liens file:// que le terminal sait ouvrir'
      '  (ST_HYPERLINKS=0 pour les couper) ; open file: chemin ouvre avec l''application du système (xdg-open, open)'
      '  Au bureau (:gui) : clic sur une entrée = menu d''actions, double-clic = ouvrir, Ctrl-↑ = au clavier'
      'Blocs : chaque résultat est numéroté [n] (variable _n, out at: n) ; affichage limité à 100 lignes (out show: n pour tout) ;'
      '  une ligne qui finit par & tourne en arrière-plan (résultat annoncé avant le prompt suivant ; out, out wait: n, out kill: n)'
      '  Gros fichiers : cat file: rend un FileText au-delà de 1 Mo (lu à la demande : grep: count first: last: contents)'
      'La variable _ contient le dernier résultat ; les variables non déclarées sont persistantes.')
      do: [:l | Transcript showCr: l]
  ]

  "affiche le nom des touches pressées jusqu'à Ctrl-C"
  Shell class >> keyTester [
    | ev done |
    Transcript showCr: (Ansi gray: 'Appuyez sur des touches ou cliquez (Ctrl-C pour terminer)').
    Transcript show: Ansi mouseOn.
    done := false.
    [done] whileFalse: [
      ev := Terminal readEvent.
      ev < 0 ifTrue: [done := true] ifFalse: [
        Transcript show: (Ansi yellow: (Key describe: ev)); show: ' '; show: ev printString; nl.
        ((Key ctrl: ev) and: [(Key code: ev) = 99]) ifTrue: [done := true]]].
    Transcript show: Ansi mouseOff
  ]

  "liens file:// (OSC 8) sur les noms de fichiers des résultats : le terminal les ouvre (kitty,
   WezTerm, iTerm2, GNOME Terminal…) ; ST_HYPERLINKS=0 ou Shell hyperlinks: false pour les couper"
  Shell class >> hyperlinks [
    Hyperlinks isNil ifFalse: [^Hyperlinks].
    ^(Fs getenv: 'ST_HYPERLINKS') ~= '0'
  ]
  Shell class >> hyperlinks: aBooleanOrNil [ Hyperlinks := aBooleanOrNil ]
  "--- résultats en blocs (comme les shells du bureau) : chaque résultat est le bloc n (_n, out at:
   n), affiché « [n] => … », au plus PreviewLines lignes (out show: n pour tout) ; une ligne qui
   finit par & part en arrière-plan (Shell runInBackground:), son résultat est annoncé avant le
   prompt suivant"
  Shell class >> previewLines [ ^PreviewLines ]
  Shell class >> previewLines: n [ PreviewLines := n ]
  Shell class >> background [ ^Background ifNil: [Background := OrderedCollection new] ]
  "le bloc du résultat de la ligne _in (évaluée au premier plan)"
  Shell class >> recordResult: v [
    | b |
    b := ShellBlock line: (Typed ifNil: [Smalltalk at: '_in' ifAbsent: ['']]) cwd: Fs cwdOrNil prompt: 'st> '.
    b finishWith: v.
    ^b
  ]
  Shell class >> printResult: v [
    | b |
    Quiet ifTrue: [Quiet := false. Terminal flush. ^self].
    b := self recordResult: v.
    v isSilentResult ifTrue: [Terminal flush. ^self].
    Transcript show: (Ansi gray: '[' , b number printString , '] => ');
      show: (self previewOf: v block: b); nl.
    Terminal flush
  ]
  "texte du résultat, au plus PreviewLines lignes : une collection affichée une ligne par élément
   (fichiers, grep, jobs, blocs) n'est formatée que pour ses PreviewLines premiers éléments
   (find sur un gros arbre : des dizaines de milliers d'entrées) ; le reste est coupé après coup"
  Shell class >> previewOf: v block: b [
    | n text head |
    n := PreviewLines.
    ((v isKindOf: Collection) and: [v size > n and: [v isString not]]) ifTrue: [
      "seuls les éléments affichés sont examinés (pas les 40 000 d'un gros find)"
      "(first: passerait par l'étape de pipe, qui recopie toute la collection)"
      head := (v isKindOf: SequenceableCollection) ifTrue: [v copyFrom: 1 to: n] ifFalse: [v asArray copyFrom: 1 to: n]].
    (head notNil and: [head isShellRows]) ifTrue: [
      text := FileEntry hyperlinks: self hyperlinks during: [head shellString].
      ^text , (String with: (Character value: 10)) , (self moreNote: v size - n block: b)].
    ^self truncated: (FileEntry hyperlinks: self hyperlinks during: [v shellString]) block: b
  ]
  Shell class >> moreNote: k block: b [
    ^Ansi gray: '… ' , k printString , ' lignes de plus : out show: ' , b number printString ,
      ' (tout), ' , b variableName , ' (l''objet)'
  ]
  "au plus PreviewLines lignes, puis une note"
  Shell class >> truncated: aString block: b [
    | nl i n cut |
    nl := String with: (Character value: 10).
    i := 0. n := 0. cut := 0.
    [(i := aString indexOfSubstring: nl startingAt: i + 1) > 0] whileTrue: [
      n := n + 1.
      n = PreviewLines ifTrue: [cut := i]].
    cut = 0 ifTrue: [^aString].
    ^(aString copyFrom: 1 to: cut - 1) , nl , (self moreNote: n + 1 - PreviewLines block: b)
  ]
  "ligne finie par & : évaluée dans un processus à part ; le prompt revient tout de suite"
  Shell class >> runInBackground: aLine [
    | src b |
    "la ligne tapée : le bloc la réécrit lui-même (ToolEval evaluateShell:)"
    src := (Typed ifNil: [aLine]) trimSeparators.
    src := (src copyFrom: 1 to: src size - 1) trimSeparators.
    b := ShellBlock line: src cwd: Fs cwdOrNil prompt: 'st> '.
    self background add: b.
    b startInBackground.
    Transcript show: (Ansi gray: '[' , b number printString , '] en arrière-plan : ' , src); nl.
    Terminal flush.
    ^b
  ]
  "blocs d'arrière-plan finis depuis le dernier prompt : état, sortie et aperçu du résultat"
  Shell class >> reportBlocks [
    | done |
    done := self background select: [:b | b isDone].
    done isEmpty ifTrue: [^self].
    done do: [:b |
      self background remove: b.
      Transcript show: (Ansi gray: '[' , b number printString , '] ' , b statusText , ' : ' , b line); nl.
      b live isEmpty ifFalse: [Transcript show: (self truncated: b live block: b)].
      (b live notEmpty and: [b live last value ~= 10]) ifTrue: [Transcript nl].
      b succeeded
        ifTrue: [b value isSilentResult ifFalse: [
          Transcript show: (Ansi gray: '=> '); show: (self previewOf: b value block: b); nl]]
        ifFalse: [Transcript show: (Ansi red: (b resultLines first text)); nl]].
    Terminal flush
  ]
  Shell class >> failed [ Terminal flush ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Array Character Collection Desktop Error FileEntry FileError Fs Highlighter ImageCommand Job Key Object
  OrderedCollection Processor SequenceableCollection ShellBlock ShellCompleter ShellSyntax ShellSyntaxError
  Smalltalk String SystemDictionary Terminal Transcript Utf8 WriteStream"
