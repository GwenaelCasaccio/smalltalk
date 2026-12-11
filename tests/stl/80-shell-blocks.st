"Shell en blocs : chaque commande en arrière-plan, son bloc (état, sortie, aperçu borné, pliage,
 dépliage avec défilement), résultats réutilisables (_n, out at:, _), règle d'état (cd, env),
 file d'attente, interruption, menu du bloc, visionneuses"
Eval [
  | s d t b b1 b2 nl big lines v s2 |
  nl := String with: (Character value: 10).
  s := Screen width: 80 height: 30.
  d := Desktop on: s.
  t := ShellTool openIn: d.
  Fs mkdir: '/s'. Fs mkdir: '/s/d'.
  t setCwd: '/s'.

  "--- en arrière-plan : la seconde commande finit avant la première"
  b1 := t run: '(Delay forMilliseconds: 300) wait. #lent'.
  b2 := t run: '#rapide'.
  b1 state printNl.
  t isRunning printNl.
  [b2 isRunning] whileTrue: [(Delay forMilliseconds: 10) wait].
  b1 isRunning printNl.
  t waitIdle.
  (Array with: b1 state with: b1 value with: b2 value) printNl.
  "résultats réutilisables : _n, out at:, _ (le dernier fini)"
  (Smalltalk at: b1 variableName) printNl.
  (out at: b2 number) printNl.
  b := t run: '(Smalltalk at: ''' , b1 variableName , ''') size'.
  t waitIdle.
  b value printNl.
  b := t run: b2 variableName , ' , ''!'''.
  t waitIdle.
  b value printNl.
  ([out at: 999999] on: RunError do: [:e | e messageText]) printNl.

  "--- règle d'état : une commande part avec le répertoire du lancement ; cd vaut pour la suite"
  b1 := t run: '(Delay forMilliseconds: 200) wait. pwd'.
  b2 := t run: 'cd to: ''/s/d'''.
  t waitIdle.
  b1 value printNl.
  t cwd printNl.
  (t run: 'pwd') ; yourself.
  t waitIdle.
  t blocks last value printNl.
  "variables : un env at:put: fini vaut pour la suite, pas pour une commande déjà lancée"
  b1 := t run: '(Delay forMilliseconds: 200) wait. env at: ''V'''.
  t run: 'env at: ''V'' put: ''oui'''.
  t waitIdle.
  b1 value printNl.
  t run: 'env at: ''V'''.
  t waitIdle.
  t blocks last value printNl.

  "--- erreurs et interruption"
  b := t run: 'nil foo'.
  t waitIdle.
  b state printNl.
  b resultLines first text printNl.
  b := t run: '[true] whileTrue: [(Delay forMilliseconds: 10) wait]'.
  (Delay forMilliseconds: 50) wait.
  b isRunning printNl.
  d handleEvent: (Key withCtrl: $c value).
  t waitIdle.
  b state printNl.
  "file d'attente : au plus maxRunning à la fois"
  ShellTool maxRunning: 2.
  b1 := t run: '(Delay forMilliseconds: 100) wait. 1'.
  b2 := t run: '(Delay forMilliseconds: 100) wait. 2'.
  b := t run: '3'.
  b state printNl.
  t waitIdle.
  (Array with: b1 value with: b2 value with: b value) printNl.
  ShellTool maxRunning: 8.

  "--- sortie au fil de l'eau dans le bloc, puis le résultat"
  b := t run: 'Transcript showCr: ''un''; showCr: ''deux''. 3'.
  t waitIdle.
  (b bodyLines collect: [:l | l text]) printNl.
  b fullText printNl.

  "--- aperçu borné : 20 lignes, « … plus » ; déplié : défilement propre, barre à droite"
  t run: ':clear'.
  big := WriteStream on: String new.
  1 to: 100 do: [:i | big nextPutAll: 'ligne ' , i printString; nextPutAll: nl].
  Fs write: '/s/big.txt' with: big contents.
  b := t run: 'cat file: ''/s/big.txt'''.
  t waitIdle.
  v := t view.
  (v heightOf: b) printNl.
  (v rowsOf: b) last printNl.
  (v renderedLines at: 2) printNl.
  b expanded: true.
  (v heightOf: b) printNl.
  (v rowsOf: b) last printNl.
  b scroll: 1000.
  ((v rowsOf: b) at: 2) printNl.
  d draw.
  (s lines anySatisfy: [:l | l includesSubstring: '│║']) printNl.
  "en natif : la barre est une décoration #scroll ({position. taille}) ; un clic en bas de la barre
   amène le corps à la fin, un clic en haut au début ; relâcher sur la barre ne fait rien d'autre"
  b scroll: 0.
  s2 := Screen width: v bounds width height: v bounds height.
  s2 collectDecorations.
  v drawOn: (Canvas on: s2).
  ((s2 decorations select: [:e | e first == #scroll]) collect: [:e | {e last. (e at: 2) x = v barX. (e at: 2) height = v maxExpanded}]) asArray printNl.
  (v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: v barX y: (v rowOfBlock: b) - v top + v maxExpanded mods: 0))) printNl.
  (b scroll = (b bodyLines size - v maxExpanded)) printNl.
  (v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: v barX y: (v rowOfBlock: b) - v top + 1 mods: 0))) printNl.
  (v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: v barX y: (v rowOfBlock: b) - v top + 1 mods: 0))) printNl.
  b scroll printNl.
  "pliage"
  b toggleFold.
  (v heightOf: b) printNl.
  b toggleFold.
  b expanded: false.
  "un résultat plus long que ce qui est gardé : tronqué, ouvrir dans une fenêtre"
  b := t run: '(1 to: 600) inject: '''' into: [:a :i | a , i printString , (String with: (Character value: 10))]'.
  t waitIdle.
  b isTruncated printNl.
  b hiddenResultLines printNl.
  (v moreText: b) printNl.
  b expanded: true.
  (v moreText: b) printNl.
  "une collection quelconque : son affichage (tronqué), total d'une ligne"
  b := t run: '(1 to: 30) asArray'.
  t waitIdle.
  (b bodyLines collect: [:l | l text]) printNl.

  "--- menu du bloc : premier choix = plier ; ouvrir dans une fenêtre selon le type"
  b := t run: '''texte'' , (String with: (Character value: 10)) , ''suite'''.
  t waitIdle.
  ((t blockActions: b) collect: [:a | a key]) first printNl.
  ((t blockActions: b) detect: [:a | a key = 'Ouvrir dans une fenêtre']) value value.
  d active title printNl.
  d active focusView text printNl.
  d active focusView readOnly printNl.
  d close: d active.
  b := t run: '#(10 20 30) asOrderedCollection'.
  t waitIdle.
  t viewResult: b.
  d active title printNl.
  d active content items printNl.
  d close: d active.
  b := t run: '3 -> 4'.
  t waitIdle.
  t viewResult: b.
  (d active title includesSubstring: 'Inspect') printNl.
  d close: d active.
  "visionneuse à soi"
  ResultViewer register: Association with: [:o :dk :title | #maVisionneuse].
  (ResultViewer open: 1 -> 2 title: 'x' in: d) printNl.
  ResultViewer viewers removeFirst.
  "épingler, supprimer, effacer"
  b1 := t blocks first.
  b1 pinned: true.
  b2 := t blocks last.
  t removeBlock: b2.
  (t blocks includes: b2) printNl.
  (Smalltalk includesKey: b2 variableName) printNl.
  t run: ':clear'.
  t blocks size printNl.
  (t blocks first == b1) printNl.
  b1 pinned: false.
  "au-delà de maxBlocks : les plus anciens terminés sont oubliés"
  ShellTool maxBlocks: 3.
  "chaque commande finie avant la suivante : lancées d'affilée, celles qui tournent encore ne
   peuvent pas être oubliées, et ce qui reste dépend de l'ordonnancement"
  1 to: 5 do: [:i | t run: i printString. t waitIdle].
  "une commande de plus, toutes les autres finies : l'oubli ne dépend pas de l'ordonnancement"
  t run: '6'.
  t waitIdle.
  (t blocks collect: [:x | x line]) asArray printNl.
  ShellTool maxBlocks: 200.

  "--- clavier : Ctrl-↑ sur l'en-tête du dernier bloc, Espace plie, Entrée déplie"
  t run: ':clear'.
  t run: '1 + 1'.
  t waitIdle.
  d handleEvent: (Key withCtrl: Key up).
  (t view selection at: 2) printNl.
  d handleEvent: $  value.
  t blocks last isFolded printNl.
  d handleEvent: Key enter.
  t blocks last isFolded printNl.
  d handleEvent: Key escape.
  t view selection printNl
]
