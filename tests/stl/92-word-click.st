"Double-clic (mot), triple-clic (ligne) dans les textes ; Ctrl-B / Ctrl-M / Ctrl-N : navigateur de
 la classe, implementors, senders de la sélection ou du mot sous le curseur"
Object subclass: NavDemo [
  frobnicate: x [ ^x + 1 ]
  useIt [ ^self frobnicate: 2 ]
]
Eval [ | s d ed v click ws titles ctrl |
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  ed := TextEditor openIn: d.
  v := ed view.
  v text: 'Transcript show: hello world
NavDemo new useIt'.
  d draw.
  click := [:x :y | d handleEvent: (MouseEvent encode: 0 action: 0 x: v absoluteX + x y: v absoluteY + y mods: 0).
    d handleEvent: (MouseEvent encode: 0 action: 1 x: v absoluteX + x y: v absoluteY + y mods: 0)].
  "un clic : curseur, pas de sélection"
  click value: 19 value: 0.
  v hasSelection printNl.
  "double-clic sur hello : le mot"
  click value: 19 value: 0.
  v selectedText printNl.
  "triple-clic : la ligne"
  click value: 19 value: 0.
  v selectedText printNl.
  "deux clics à des endroits différents : pas de double-clic"
  click value: 2 value: 0.
  click value: 24 value: 0.
  v hasSelection printNl.
  "un clic puis la frappe : chaque caractère s'ajoute (l'ancre du clic ne devient pas une sélection
   que la touche suivante remplacerait), de même pour Retour arrière"
  v text: 'ab'.
  click value: 9 value: 0.
  #($x $y $z) do: [:ch | d handleEvent: ch value].
  v text printNl.
  click value: 9 value: 0.
  3 timesRepeat: [d handleEvent: Key backspace].
  v text printNl.
  v text: 'Transcript show: hello world
NavDemo new useIt'.
  "trop lents : pas de double-clic"
  TextView doubleClickMs: 0.
  click value: 24 value: 0.
  (Delay forMilliseconds: 5) wait.
  click value: 24 value: 0.
  v hasSelection printNl.
  TextView doubleClickMs: 400.
  "Ctrl-B sur NavDemo (mot sous le curseur) : navigateur de la classe"
  ctrl := [:c | d handleEvent: (Key withCtrl: c value)].
  v row: 1 col: 2. v clearSelection.
  ctrl value: $b.
  d active title printNl.
  (CodeNavigation browseClass: 'NavDemo' in: d) current printNl.
  (CodeNavigation browseClass: 'NavDemo class' in: d) target printNl.
  "Ctrl-M sur la sélection frobnicate: : implementors"
  d activate: ed window.
  v selectFrom: 1 col: 0 to: 1 col: 0.
  v text: 'self frobnicate: 3'.
  v row: 0 col: 8. v clearSelection.
  ctrl value: $m.
  d active title printNl.
  "Ctrl-N : senders"
  d activate: ed window.
  ctrl value: $n.
  d active title printNl.
  "pas une classe, pas de sender"
  d activate: ed window.
  v text: 'zorglub'. v row: 0 col: 2. v clearSelection.
  ctrl value: $b.
  d message printNl.
  ctrl value: $n.
  d message printNl.
  "Alt-N : nouveau document (Ctrl-N est aux senders)"
  titles := d windows size.
  d handleEvent: (Key withAlt: $n value).
  (d windows size = (titles + 1)) printNl.
  "sélecteur d'une expression sélectionnée : celui du message le plus externe"
  #('a at: 1 put: 100' 'at: 1 put: 100' 'a at: (b foo: 1) put: (c bar: 2)' 'x := d at: 3 put: 4'
    '^self frobnicate: 2' 'a foo; bar: 1' 'a foo bar' '3 + 4 * 5' '#at:put:' 'at:put:' 'frobnicate:'
    'size' '->' 'a at: 1 put: (' 'Transcript show: ''x: y''; cr') do: [:t |
      Transcript showCr: t , ' → ' , (CodeNavigation selectorFrom: t) printString].
  "Ctrl-N sur une expression sélectionnée"
  d activate: ed window.
  v text: 'NavDemo new frobnicate: 1 + 2'.
  v selectFrom: 0 col: 0 to: 0 col: 29.
  ctrl value: $n.
  d active title printNl.
  "Workspace : Ctrl-M sur la sélection"
  ws := Workspace openIn: d.
  ws editor text: 'x useIt'.
  ws editor selectFrom: 0 col: 2 to: 0 col: 7.
  ctrl value: $m.
  d active title printNl ]
