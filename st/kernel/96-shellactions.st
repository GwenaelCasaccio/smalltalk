"Résultats cliquables dans le shell du bureau (ShellTool) : shellLines = lignes du résultat, chacune
 avec l'objet qu'elle montre (FileEntry, GrepMatch, Job…) et la partie à mettre en évidence ;
 shellActionsIn: unShellTool = menu d'actions de l'objet (clic sur sa ligne). Une action est le plus
 souvent une commande Smalltalk, exécutée comme si elle avait été tapée (affichée après le prompt,
 dans l'historique, interruptible) : runCommand:. Dans le REPL du terminal, les noms de fichiers
 deviennent des liens file:// (OSC 8) que le terminal sait ouvrir (FileEntry hyperlinks)."

"--- une ligne de résultat : texte (sans ANSI), objet (nil : simple texte), octets from..to à
 mettre en évidence (0 0 : aucun)"
Object subclass: ShellLine [
  | text object from to |
  ShellLine class >> text: aString [ ^self text: aString object: nil from: 0 to: 0 ]
  ShellLine class >> text: aString object: anObject from: a to: b [ ^self new setText: aString object: anObject from: a to: b ]
  setText: aString object: anObject from: a to: b [ text := aString. object := anObject. from := a. to := b ]
  text [ ^text ]
  object [ ^object ]
  from [ ^from ]
  to [ ^to ]
  isLink [ ^object notNil ]
  "même ligne précédée de prefix (la mise en évidence suit)"
  prefixedBy: prefix [
    ^ShellLine text: prefix , text object: object
      from: (from = 0 ifTrue: [0] ifFalse: [from + prefix size]) to: (to = 0 ifTrue: [0] ifFalse: [to + prefix size])
  ]
  printOn: aStream [ aStream nextPutAll: 'ShellLine('; print: text; nextPutAll: ')' ]
]

Object extend [
  "lignes du résultat (ShellLine) : par défaut le texte de shellString, sans objet"
  shellLines [ ^self shellString withoutAnsi linesWithFinal asArray collect: [:l | ShellLine text: l] ]
  "attribut de la partie cliquable (nil : souligné)"
  shellLinkAttr [ ^nil ]
  "menu d'actions (Associations libellé -> bloc), nil : pas de menu"
  shellActionsIn: aShellTool [ ^nil ]
  "action d'un double-clic (première entrée du menu)"
  shellDefaultActionIn: aShellTool [
    | a |
    a := self shellActionsIn: aShellTool.
    (a isNil or: [a isEmpty]) ifFalse: [a first value value]
  ]
]

Command extend [
  "une commande seule : les lignes de son résultat"
  shellLines [ ^self value shellLines ]
  shellPreview: n [ ^self value shellPreview: n ]
]

"--- aperçu borné d'un résultat (blocs du shell, REPL) : #(lignes total), au plus n lignes ; total =
 nombre de lignes du résultat complet, nil s'il n'est pas connu (le résultat continue)"
Object extend [
  shellPreview: n [
    | ls |
    ls := self shellLines.
    ^Array with: (ls size > n ifTrue: [ls copyFrom: 1 to: n] ifFalse: [ls]) with: ls size
  ]
]
String extend [
  "les n premières lignes sans découper tout le texte ; total compté ligne par ligne"
  shellPreview: n [
    | nl ls start i count |
    (self size < 65536 or: [(self includes: (Character value: 10)) not]) ifTrue: [
      ls := self shellLines.
      ^Array with: (ls size > n ifTrue: [ls copyFrom: 1 to: n] ifFalse: [ls]) with: ls size].
    nl := String with: (Character value: 10).
    ls := OrderedCollection new.
    start := 1. count := 0.
    [(i := self indexOfSubstring: nl startingAt: start) > 0] whileTrue: [
      count := count + 1.
      ls size < n ifTrue: [ls add: (ShellLine text: (self copyFrom: start to: i - 1) withoutAnsi)].
      start := i + 1].
    start <= self size ifTrue: [count := count + 1. ls size < n ifTrue: [ls add: (ShellLine text: (self copyFrom: start to: self size) withoutAnsi)]].
    ^Array with: ls asArray with: count
  ]
]
Collection extend [
  "les n premiers éléments seulement ; une collection quelconque : son printString, tronqué"
  shellPreview: n [
    | some |
    self isEmpty ifTrue: [^Array with: self shellLines with: 1].
    ((self allSatisfy: [:e | e isFileEntry]) or: [(self allSatisfy: [:e | e isGrepMatch]) or: [self allSatisfy: [:e | e isJob]]])
      ifFalse: [^Array with: ((ToolEval print: self max: 20000) linesWithFinal asArray collect: [:l | ShellLine text: l]) with: 1].
    some := self size > n ifTrue: [(self asOrderedCollection copyFrom: 1 to: n)] ifFalse: [self].
    ^Array with: some shellLines with: self size
  ]
]

Collection extend [
  shellLines [
    | w |
    self isEmpty ifTrue: [^super shellLines].
    (self allSatisfy: [:e | e isFileEntry]) ifTrue: [
      w := 1.
      self do: [:e | w := w max: e size printString size].
      ^(self collect: [:e | e shellLineFor: w]) asArray].
    (self allSatisfy: [:e | e isGrepMatch]) ifTrue: [^(self collect: [:e | e shellLine]) asArray].
    (self allSatisfy: [:e | e isJob]) ifTrue: [^(self collect: [:e | e shellLine]) asArray].
    ^super shellLines
  ]
]

FileEntry extend [
  "ligne du tableau de ls, liée à l'entrée (le nom est mis en évidence)"
  shellLineFor: sizeWidth [
    | t start |
    t := (self shellRow: sizeWidth) withoutAnsi.
    start := t size - label size - (link isNil ifTrue: [0] ifFalse: [4 + link size]) + 1.
    ^ShellLine text: t object: self withAbsolutePath from: start to: start + label size - 1
  ]
  "copie dont le chemin est absolu (calculé dans le processus du shell, avec son répertoire) : les
   actions restent justes après un cd, et depuis un autre shell"
  withAbsolutePath [ ^self copy setAbsolutePath ]
  setAbsolutePath [ path := Fs absolute: self path ]
  "stat : la première ligne (le chemin) est liée"
  shellLines [
    | ls |
    ls := super shellLines.
    ls isEmpty ifFalse: [ls at: 1 put: (ShellLine text: (ls at: 1) text object: self withAbsolutePath from: 1 to: (ls at: 1) text size)].
    ^ls
  ]
  shellLinkAttr [
    link notNil ifTrue: [^Attr fg: 6].
    isDir ifTrue: [^(Attr fg: 12) + Attr bold].
    ^nil
  ]
  quotedPath [ ^self path quotedLiteral ]
  "chemin vers lequel pointe un lien symbolique (absolu)"
  linkTarget [
    link isNil ifTrue: [^nil].
    (link notEmpty and: [(link at: 1) = $/]) ifTrue: [^link].
    ^(Fs join: (Fs dirname: self path) with: link) primNormalizePath
  ]
  "fichier texte ? (extension connue, vide, ou pas d'octet nul dans le premier Ko)"
  looksLikeText [
    | ext t |
    isDir ifTrue: [^false].
    ext := self extension.
    (#('st' 'txt' 'md' 'lisp' 'rs' 'c' 'h' 'py' 'js' 'json' 'toml' 'yaml' 'yml' 'sh' 'log' 'csv' 'html' 'css' 'xml' 'org' 'out' 'err' 'ini' 'cfg' 'conf') includes: ext) ifTrue: [^true].
    size = 0 ifTrue: [^true].
    size > 1048576 ifTrue: [^false].
    t := [Fs read: self path] on: Error do: [:e | nil].
    t isNil ifTrue: [^false].
    ^((t copyFrom: 1 to: (t size min: 1024)) anySatisfy: [:c | c value = 0]) not
  ]
  extension [
    | n i |
    n := self name.
    i := n size.
    [i > 1 and: [(n at: i) ~= $.]] whileTrue: [i := i - 1].
    ^i > 1 ifTrue: [(n copyFrom: i + 1 to: n size) asLowercase] ifFalse: ['']
  ]
  "un plan (outil des plans) : un .st qui commence par « Outline title: »"
  isOutlineFile [
    | t |
    (isDir or: [self extension ~= 'st']) ifTrue: [^false].
    t := [Fs read: self path] on: Error do: [:e | nil].
    t isNil ifTrue: [^false].
    ^t trimSeparators startsWith: 'Outline title:'
  ]
  "commande de l'action « Ouvrir » : cd (répertoire), ouvreur enregistré pour l'extension
   (FileEntry opener:for:), outil des plans, éditeur (texte), sinon natif"
  openCommand [
    | q how |
    q := self quotedPath.
    (link notNil and: [Fs isDirectory: self path]) ifTrue: [^'cd to: ' , self linkTarget quotedLiteral].
    isDir ifTrue: [^'cd to: ' , q].
    how := FileEntry openers at: self extension ifAbsent: [nil].
    how isNil ifFalse: [^FileEntry command: how for: q].
    self isOutlineFile ifTrue: [^'outline file: ' , q].
    self looksLikeText ifTrue: [^'edit file: ' , q].
    ^'open file: ' , q
  ]
  shellActionsIn: tool [
    | q r dir |
    q := self quotedPath.
    r := OrderedCollection new.
    dir := isDir or: [link notNil and: [Fs isDirectory: self path]].
    dir
      ifTrue: [
        r add: 'Ouvrir (cd)' -> [tool runCommand: self openCommand];
          add: 'Lister' -> [tool runCommand: 'ls of: ' , q];
          add: 'Ouvrir un shell ici' -> [tool openShellAt: self path];
          add: 'Ouvrir dans le gestionnaire de fichiers' -> [tool runCommand: 'open dir: ' , q];
          add: 'Rechercher dedans…' -> [tool prompt: 'Motif (regex) :' initial: '' then: [:p |
            p isEmpty ifFalse: [tool runCommand: 'grep grep: ' , p quotedLiteral , ' inAll: ' , q]]];
          add: 'Taille' -> [tool runCommand: 'du human: ' , q]]
      ifFalse: [
        r add: 'Ouvrir' -> [tool runCommand: self openCommand];
          add: 'Ouvrir dans l''éditeur' -> [tool runCommand: 'edit file: ' , q];
          add: 'Ouvrir avec l''application par défaut' -> [tool runCommand: 'open file: ' , q];
          add: 'Afficher' -> [tool runCommand: 'cat file: ' , q]].
    link notNil ifTrue: [r add: 'Aller à la cible' -> [tool runCommand: 'stat file: ' , self linkTarget quotedLiteral]].
    r add: 'Insérer le chemin' -> [tool insertText: q];
      add: 'Copier le chemin' -> [tool copyText: self path];
      add: 'Renommer…' -> [tool prompt: 'Nouveau nom :' initial: self name then: [:n |
        (n isEmpty or: [n = self name]) ifFalse: [
          tool runCommand: 'mv from: ' , q , ' to: ' , (Fs join: (Fs dirname: self path) with: n) quotedLiteral]]];
      add: 'Copier vers…' -> [tool prompt: 'Copier vers :' initial: self path then: [:d |
        (d isEmpty or: [d = self path]) ifFalse: [tool runCommand: 'cp from: ' , q , ' to: ' , d quotedLiteral]]];
      add: 'Propriétés' -> [tool runCommand: 'stat file: ' , q];
      add: 'Inspecter' -> [tool inspect: self];
      add: 'Mettre à la corbeille' -> [tool runCommand: 'rm path: ' , q];
      add: 'Supprimer définitivement…' -> [tool confirm: 'Supprimer définitivement ' , self path , (isDir ifTrue: [' et son contenu ?'] ifFalse: [' ?']) then: [:ok |
        ok ifTrue: [tool runCommand: 'rm forever: ' , q]]].
    ^r asArray
  ]
  "OSC 8 : le nom devient un lien file:// cliquable dans le terminal (REPL)"
  hyperlinked: aString [ ^FileEntry hyperlink: self path text: aString ]
]

FileEntry class extend [
  "ouvreurs par extension (sans point, en minuscules) : #edit (éditeur), #native (application du
   système), #outline (outil des plans), #view (cat), ou un modèle de commande où % est le chemin
   entre apostrophes (ex. 'run tty: ''less '' , %') ; réglables dans ~/.strc par la commande open"
  openers [ ^(Smalltalk at: #FileOpeners ifAbsent: [nil]) ifNil: [Smalltalk at: #FileOpeners put: Dictionary new] ]
  openerKinds [ ^#(#edit #native #outline #view) ]
  normalizeExtension: ext [
    | e |
    e := ext asString asLowercase.
    (e notEmpty and: [(e at: 1) = $.]) ifTrue: [e := e copyFrom: 2 to: e size].
    e isEmpty ifTrue: [^RunError signal: 'open: empty extension'].
    ^e
  ]
  opener: how for: ext [
    ((how isKindOf: Symbol) and: [(self openerKinds includes: how) not]) ifTrue: [
      ^RunError signal: 'open: unknown opener ' , how printString , ' (#edit #native #outline #view, or a command with %)'].
    ((how isKindOf: Symbol) not and: [(how isString and: [(how indexOf: $%) > 0]) not]) ifTrue: [
      ^RunError signal: 'open: a command must contain % (the quoted path)'].
    self openers at: (self normalizeExtension: ext) put: how.
    ^how
  ]
  removeOpenerFor: ext [ ^self openers removeKey: (self normalizeExtension: ext) ifAbsent: [nil] ]
  "commande pour un ouvreur, q = chemin entre apostrophes"
  command: how for: q [
    | s i r |
    how == #edit ifTrue: [^'edit file: ' , q].
    how == #native ifTrue: [^'open file: ' , q].
    how == #outline ifTrue: [^'outline file: ' , q].
    how == #view ifTrue: [^'cat file: ' , q].
    s := how. r := ''.
    [(i := s indexOf: $%) > 0] whileTrue: [r := r , (s copyFrom: 1 to: i - 1) , q. s := s copyFrom: i + 1 to: s size].
    ^r , s
  ]
  "liens OSC 8 dans le texte des résultats (vrai pendant l'affichage du REPL)"
  hyperlinks [ ^(Smalltalk at: #FileHyperlinks ifAbsent: [false]) == true ]
  hyperlinks: aBoolean during: aBlock [
    | old |
    old := self hyperlinks.
    Smalltalk at: #FileHyperlinks put: aBoolean.
    ^aBlock ensure: [Smalltalk at: #FileHyperlinks put: old]
  ]
  "aString, lien vers aPath si les liens sont actifs"
  hyperlink: aPath text: aString [
    | esc |
    self hyperlinks ifFalse: [^aString].
    esc := String with: (Character value: 27).
    ^esc , ']8;;' , (self fileUri: aPath) , esc , '\' , aString , esc , ']8;;' , esc , '\'
  ]
  "file:///chemin, octets hors [A-Za-z0-9-._~/] en %XX"
  fileUri: aPath [
    | s hex safe |
    "cas courant : aucun octet à encoder (vérifié d'un coup par la primitive 233)"
    safe := Smalltalk at: #UriSafeBytes ifAbsent: [nil].
    safe isNil ifTrue: [
      safe := ByteArray new: 256.
      0 to: 255 do: [:v |
        ((v between: 48 and: 57) or: [(v between: 65 and: 90) or: [(v between: 97 and: 122) or: ['-._~/' includes: (Character value: v)]]])
          ifTrue: [safe at: v + 1 put: 1]].
      Smalltalk at: #UriSafeBytes put: safe].
    (aPath isEmpty not and: [(aPath primSpan: safe mask: 1 from: 1 to: aPath size) > aPath size]) ifTrue: [^'file://' , aPath].
    hex := '0123456789ABCDEF'.
    s := WriteStream on: (String new: aPath size + 8).
    s nextPutAll: 'file://'.
    aPath do: [:c | | v |
      v := c value.
      ((v between: 48 and: 57) or: [(v between: 65 and: 90) or: [(v between: 97 and: 122) or: ['-._~/' includes: c]]])
        ifTrue: [s nextPut: c]
        ifFalse: [s nextPut: $%; nextPut: (hex at: v // 16 + 1); nextPut: (hex at: v \\ 16 + 1)]].
    ^s contents
  ]
]

GrepMatch extend [
  shellLine [
    | t |
    t := self shellRow withoutAnsi.
    ^file isNil
      ifTrue: [ShellLine text: t]
      ifFalse: [ShellLine text: t object: self withAbsoluteFile from: 1 to: file size]
  ]
  withAbsoluteFile [ ^self copy setAbsoluteFile ]
  setAbsoluteFile [ file := Fs absolute: file
  ]
  shellLinkAttr [ ^Attr fg: 5 ]
  shellActionsIn: tool [
    | q |
    file isNil ifTrue: [^nil].
    q := file quotedLiteral.
    ^{'Ouvrir à la ligne ' , line printString -> [tool runCommand: 'edit file: ' , q , ' line: ' , line printString].
      'Ouvrir le fichier' -> [tool runCommand: (FileEntry path: file) openCommand].
      'Afficher le fichier' -> [tool runCommand: 'cat file: ' , q].
      'Copier la ligne' -> [tool copyText: text].
      'Insérer le chemin' -> [tool insertText: q]}
  ]
]

Job extend [
  shellLine [
    | t |
    t := self shellRow withoutAnsi.
    ^ShellLine text: t object: self from: 1 to: ((t indexOf: $]) max: 1)
  ]
  shellActionsIn: tool [
    | n |
    n := id printString.
    ^{'Sortie' -> [tool runCommand: 'job output: ' , n].
      'Suivre' -> [tool runCommand: 'job follow: ' , n].
      'Attendre' -> [tool runCommand: 'job wait: ' , n].
      'Arrêter' -> [tool runCommand: 'job kill: ' , n]}
  ]
]

"--- résultat d'un programme (run command:, run line:, sh run:…) : sa première ligne est liée"
ProcessResult extend [
  shellLines [
    | ls |
    ls := super shellLines.
    ls isEmpty ifFalse: [ls at: 1 put: (ShellLine text: (ls at: 1) text object: self from: 0 to: 0)].
    ^ls
  ]
  shellActionsIn: tool [
    | r |
    r := OrderedCollection new.
    r add: 'Ouvrir la sortie dans l''éditeur' -> [tool openText: output title: command];
      add: 'Copier la sortie' -> [tool copyText: output].
    errorOutput isEmpty ifFalse: [r add: 'Ouvrir les erreurs dans l''éditeur' -> [tool openText: errorOutput title: command , ' (erreurs)']].
    r add: 'Relancer' -> [tool runCommand: 'run line: ' , command quotedLiteral];
      add: 'Copier la commande' -> [tool copyText: command];
      add: 'Inspecter' -> [tool inspect: self].
    ^r asArray
  ]
]

FileList extend [
  "liste de fichiers vide (ls d'un répertoire vide, motif sans correspondance)"
  emptyShellText [ ^'(aucun fichier)' ]
  shellString [ ^self isEmpty ifTrue: [self emptyShellText] ifFalse: [super shellString] ]
  shellLines [ ^self isEmpty ifTrue: [Array with: (ShellLine text: self emptyShellText)] ifFalse: [super shellLines] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr ByteArray Character Collection Command Dictionary Error FileEntry FileList Fs GrepMatch
  Job Object OrderedCollection ProcessResult RunError Smalltalk String Symbol ToolEval WriteStream"
