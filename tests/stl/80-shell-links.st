"Shell du bureau : résultats cliquables (lignes liées aux objets), menus d'actions, double-clic,
 clavier (Ctrl-↑), ouverture native (xdg-open / open, MemFs), liens OSC 8 du REPL"
Eval [
  | nl ls lines d s t wait click row rowOf labels esc v out e |
  nl := String with: (Character value: 10).
  esc := String with: (Character value: 27).
  Fs mkdir: '/w'. Fs mkdir: '/w/sub'.
  Fs write: '/w/a.txt' with: 'bonjour' , nl , 'chat' , nl.
  Fs write: '/w/b.bin' with: 'x' , (String with: (Character value: 0)) , 'y'.
  Fs write: '/w/plan.st' with: 'Outline title: ''P'''.
  Fs write: '/w/code.st' with: 'Object subclass: Foo [ ]'.
  Fs symlink: 'sub' at: '/w/lien'.
  Fs chdir: '/w'.

  "--- lignes liées : une par entrée, le nom mis en évidence"
  ls := FileEntry entriesIn: '/w' hidden: false.
  lines := ls shellLines.
  (lines collect: [:l | l object name]) printNl.
  (lines collect: [:l | l text copyFrom: l from to: l to]) printNl.
  (lines detect: [:l | l object name = 'lien']) text printNl.
  "une valeur ordinaire : du texte sans objet"
  ((3 + 4) shellLines collect: [:l | l text]) printNl.
  ((3 + 4) shellLines first isLink) printNl.
  ('a' , nl , 'b' , nl) shellLines size printNl.
  "stat : la première ligne est liée"
  ((FileEntry path: '/w/a.txt') shellLines first object name) printNl.
  "« Ouvrir » selon le fichier"
  (ls collect: [:x | x name -> x openCommand]) printNl.

  "--- menus d'actions"
  ((ls detect: [:x | x name = 'sub']) shellActionsIn: nil) size printNl.
  (((ls detect: [:x | x name = 'sub']) shellActionsIn: nil) collect: [:a | a key]) printNl.
  (((ls detect: [:x | x name = 'a.txt']) shellActionsIn: nil) collect: [:a | a key]) printNl.
  ((((ls detect: [:x | x name = 'lien']) shellActionsIn: nil) collect: [:a | a key]) includes: 'Aller à la cible') printNl.
  (ls detect: [:x | x name = 'lien']) linkTarget printNl.

  "--- dans un shell du bureau"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  t := ShellTool openIn: d.
  wait := [[t isRunning] whileTrue: [(Delay forMilliseconds: 20) wait]].
  rowOf := [:name | (1 to: s lines size) detect: [:i | ((s lines at: i) includesSubstring: name) and: [(s lines at: i) includesSubstring: ':']] ifNone: [0]].
  click := [:x :y | d handleEvent: (MouseEvent encode: 0 action: 0 x: x y: y mods: 0).
    d handleEvent: (MouseEvent encode: 0 action: 1 x: x y: y mods: 0)].
  t run: 'ls'.
  wait value.
  "les lignes liées : celle de la commande (prompt), puis une par entrée"
  t output linkedRows size printNl.
  (t output linkAtRow: t output linkedRows first) object printNl.
  (t output lineAt: (t output linkedRows at: 2)) printNl.
  (t output linkAtRow: (t output linkedRows at: 2)) object name printNl.
  d draw.
  "clic sur la ligne de sub : le menu de sub"
  row := rowOf value: ' sub'.
  click value: 30 value: row - 1.
  (d overlay entries collect: [:a | a key]) first printNl.
  "première entrée sous le pointeur : un second clic (double-clic) l'exécute"
  click value: 30 value: row - 1.
  d overlay printNl.
  wait value.
  t cwd printNl.
  (t output lines anySatisfy: [:x | x = 'st:/w> cd to: ''/w/sub''']) printNl.
  t input history last printNl.
  "clic sur une ligne qui n'est pas liée : pas de menu"
  d draw.
  click value: 30 value: (rowOf value: '=> ''/w/sub''') - 1.
  d overlay printNl.

  "--- clavier : Ctrl-↑ choisit la dernière entrée liée, ↑↓, Entrée ouvre, Échap revient"
  t run: 'ls of: ''/w'''.
  wait value.
  d handleEvent: (Key withCtrl: Key up).
  (t output linkAtRow: t output selectedLink) object name printNl.
  d handleEvent: Key up.
  d handleEvent: Key up.
  (t output linkAtRow: t output selectedLink) object name printNl.
  d handleEvent: Key escape.
  t output selectedLink printNl.
  d handleEvent: (Key withCtrl: Key up).
  [| o | o := (t output linkAtRow: t output selectedLink) object. o isFileEntry and: [o name = 'a.txt']] whileFalse: [d handleEvent: Key up].
  d handleEvent: Key enter.
  wait value.
  d active title printNl.
  d active content class printNl.
  d close: d active.
  "m : le menu de l'entrée choisie"
  d handleEvent: (Key withCtrl: Key up).
  d handleEvent: $m value.
  (d overlay entries collect: [:a | a key]) first printNl.
  d handleEvent: Key escape.

  "--- actions de l'interface : insérer, copier ; renommer par une invite"
  d active == t window ifFalse: [d activate: t window].
  t insertText: '/w/a.txt' quotedLiteral.
  t input text printNl.
  t input text: ''.
  t copyText: '/w/a.txt'.
  TextView clipboard printNl.
  e := FileEntry path: '/w/b.bin'.
  ((e shellActionsIn: t) detect: [:a | a key = 'Renommer…']) value value.
  d overlay label printNl.
  (Utf8 decode: 'c.bin') do: [:c | d handleEvent: c].
  d handleEvent: Key enter.
  wait value.
  (Fs exists: '/w/c.bin') printNl.
  t input history last printNl.

  "--- ouverture native : ouvreur, garde sans session graphique, MemFs note les chemins"
  Fs opener: nil.
  Fs opener printNl.
  env at: 'ST_OPENER' put: 'xdg-open'.
  Fs opener printNl.
  env remove: 'DISPLAY'. env remove: 'WAYLAND_DISPLAY'.
  ([open file: '/w/c.bin'] on: RunError do: [:x | x messageText]) printNl.
  env at: 'DISPLAY' put: ':0'.
  (open file: 'c.bin') printNl.
  ([open file: '/w/absent'] on: FileError do: [:x | #absent]) printNl.
  Fs opener: 'open'.
  open opener printNl.
  env remove: 'DISPLAY'.
  (open dir: '/w/sub') printNl.
  (Delay forMilliseconds: 50) wait.
  (run command: 'memfs-opened' args: #()) output printNl.
  Fs opener: nil.
  env remove: 'ST_OPENER'.
  "depuis le menu d'un fichier binaire : la commande open"
  (FileEntry path: '/w/c.bin') openCommand printNl.

  "--- REPL : liens OSC 8 (file://) pendant l'affichage seulement"
  (FileEntry fileUri: '/a b/é.txt') printNl.
  out := FileEntry hyperlinks: true during: [(FileEntry path: '/w/a.txt') shellRow: 1].
  (out includesSubstring: esc , ']8;;file:///w/a.txt' , esc , '\a.txt' , esc , ']8;;' , esc , '\') printNl.
  (out withoutAnsi = ((FileEntry path: '/w/a.txt') shellRow: 1) withoutAnsi) printNl.
  out withoutAnsi printNl.
  "grep : le nom du fichier aussi"
  ((FileEntry hyperlinks: true during: [(grep grep: 'chat' in: 'a.txt') shellString]) includesSubstring: ']8;;file:///w/a.txt') printNl.
  FileEntry hyperlinks printNl.
  ('x' , esc , ']0;titre' , (String with: (Character value: 7)) , 'y') withoutAnsi printNl.
  Shell hyperlinks printNl.
  Shell hyperlinks: false. Shell hyperlinks printNl. Shell hyperlinks: nil.

  "--- grep et jobs : lignes liées, actions"
  lines := (grep grep: 'chat' in: '/w/a.txt') shellLines.
  (lines collect: [:l | l text]) printNl.
  (lines first text copyFrom: lines first from to: lines first to) printNl.
  ((lines first object shellActionsIn: t) collect: [:a | a key]) first printNl.
  (((grep grep: 'chat' in: '/w/a.txt') first) shellActionsIn: t) first value value.
  wait value.
  d active focusView row printNl.
  d close: d active.

  "--- la table des liens suit keepLast:"
  v := OutputView new.
  v bounds: (Rect x: 0 y: 0 width: 40 height: 5).
  v appendShellLine: (ShellLine text: 'a').
  v appendShellLine: (ShellLine text: 'lié' object: 42 from: 1 to: 2).
  v appendShellLine: (ShellLine text: 'c').
  v linkedRows printNl.
  v keepLast: 2.
  v linkedRows printNl.
  (v linkAtRow: 0) object printNl.
  v keepLast: 1.
  v linkedRows printNl.
  v text: ''.
  v links isEmpty printNl
]
Eval [
  | d s t wait nl e r rec lines ed |
  nl := String with: (Character value: 10).
  Fs mkdir: '/o'.
  Fs write: '/o/journal.log' with: 'ligne' , nl.
  Fs write: '/o/x.pdf' with: 'pdf'.
  Fs write: '/o/notes.txt' with: 'n'.
  "--- ouvreurs par extension"
  (FileEntry path: '/o/journal.log') openCommand printNl.
  open use: #native for: 'log'.
  (FileEntry path: '/o/journal.log') openCommand printNl.
  open use: #view for: '.LOG'.
  (FileEntry path: '/o/journal.log') openCommand printNl.
  open use: 'run tty: ''less '' , %' for: 'log'.
  (FileEntry path: '/o/journal.log') openCommand printNl.
  open use: #edit for: 'pdf'.
  (FileEntry path: '/o/x.pdf') openCommand printNl.
  open use: #outline for: 'txt'.
  (FileEntry path: '/o/notes.txt') openCommand printNl.
  open openers keys asArray sort printNl.
  ([open use: #pirate for: 'x'] on: RunError do: [:x | x messageText]) printNl.
  ([open use: 'pas de chemin' for: 'x'] on: RunError do: [:x | x messageText]) printNl.
  ([open use: #edit for: '.'] on: RunError do: [:x | x messageText]) printNl.
  open forget: 'log'. open forget: 'pdf'. open forget: 'txt'.
  (FileEntry path: '/o/journal.log') openCommand printNl.
  open openers isEmpty printNl.
  "un répertoire reste un cd, quel que soit le registre"
  open use: #native for: 'd'.
  Fs mkdir: '/o/rep.d'.
  (FileEntry path: '/o/rep.d') openCommand printNl.
  open forget: 'd'.

  "--- résultat d'un programme : première ligne liée, menu"
  r := run command: 'echo' args: #('bonjour').
  lines := r shellLines.
  (lines collect: [:l | l text]) printNl.
  lines first isLink printNl.
  ((r shellActionsIn: nil) collect: [:a | a key]) printNl.
  r := (ProcessResult output: 'o' status: 2 command: 'warn x') errorOutput: 'e'; yourself.
  (r shellLines collect: [:l | l text]) printNl.
  ((r shellActionsIn: nil) collect: [:a | a key]) printNl.

  "--- dans un shell : la ligne de chaque commande est liée"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  t := ShellTool openIn: d.
  wait := [[t isRunning] whileTrue: [(Delay forMilliseconds: 20) wait]].
  t run: '3 + 4'.
  wait value.
  t run: 'run command: ''echo'' args: #(''salut'')'.
  wait value.
  rec := (t output linkAtRow: t output linkedRows first) object.
  rec printNl.
  rec outputText printNl.
  ((rec shellActionsIn: t) collect: [:a | a key]) printNl.
  "Relancer : la même commande, une nouvelle ligne"
  ((rec shellActionsIn: t) detect: [:a | a key = 'Relancer']) value value.
  wait value.
  (t output lines select: [:x | x endsWith: '> 3 + 4']) size printNl.
  "Modifier : dans la ligne de saisie"
  ((rec shellActionsIn: t) detect: [:a | a key = 'Modifier']) value value.
  t input text printNl.
  (t window focusView == t input) printNl.
  t input text: ''.
  "sortie dans l'éditeur : document sans fichier, non modifié"
  ((rec shellActionsIn: t) detect: [:a | a key = 'Ouvrir la sortie dans l''éditeur']) value value.
  d active title printNl.
  d active focusView text printNl.
  d close: d active.
  d active == t window ifFalse: [d activate: t window].
  "le résultat d'un programme : sortie au fil de l'eau, ligne [exit n] liée au résultat ;
   son menu (Relancer passe par run line:)"
  t run: 'run command: ''false'' args: #()'.
  wait value.
  t output lines last printNl.
  e := (t output linkAtRow: t output lineCount - 1) object.
  e command printNl.
  ((e shellActionsIn: t) detect: [:a | a key = 'Relancer']) value value.
  wait value.
  t input history last printNl.
  (t output lines last) printNl.
  "texte de la commande qui tourne encore : jusqu'à la dernière ligne"
  (ShellCommandRecord tool: t line: 'x' cwd: nil at: t output removed + t output lineCount) outputText printNl
]
