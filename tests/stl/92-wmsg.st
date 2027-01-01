"Vues : messages qui remontent (on:do:, emit:, stop), #focus / #blur, touches qui remontent
 (bubbleKey:), ordre de tabulation, dessin partiel (invalidate), minuteries de l'interface"
View subclass: CountingView [
  | draws |
  draws [ ^draws ifNil: [0] ]
  drawOn: c [ draws := self draws + 1. super drawOn: c ]
  canFocus [ ^true ]
]
View subclass: Box2 [
  | kids keys |
  kids: a [ kids := a. a do: [:k | k parent: self] ]
  children [ ^kids ]
  layout [ kids doWithIndex: [:k :i | k bounds: (Rect x: 0 y: i - 1 width: bounds width height: 1)] ]
  keys [ ^keys ifNil: [keys := OrderedCollection new] ]
  bubbleKey: ev [ (Key code: ev) = Key enter ifTrue: [self keys add: #enter. ^true]. ^false ]
  drawOn: c [ self drawChildrenOn: c ]
]
Eval [ | log a b c box d w t1 t2 n k |
  log := OrderedCollection new.
  a := CountingView new. b := CountingView new. c := CountingView new.
  box := Box2 new kids: {a. b. c}; yourself.
  "un message remonte de la vue à ses parents"
  box on: #pressed do: [:m | log add: #box -> m data].
  a on: #pressed do: [:m | log add: #a -> m data].
  a emit: #pressed with: 1.
  log printNl.
  "arrêté par le premier gestionnaire"
  log := OrderedCollection new.
  b on: #pressed do: [:m | log add: #b. m stop].
  b emit: #pressed with: 2.
  log printNl.
  "sans gestionnaire : rien, le message est rendu"
  (c emit: #other) name printNl.
  "#focus / #blur"
  log := OrderedCollection new.
  c on: #focus do: [log add: #focus].
  c on: #blur do: [log add: #blur].
  c focused: true. c focused: true. c focused: false.
  log printNl.
  "ordre de tabulation : numérotées d'abord"
  c tabIndex: 1. a tabIndex: 2.
  (box focusableViews collect: [:v | v == a ifTrue: [#a] ifFalse: [v == b ifTrue: [#b] ifFalse: [#c]]]) printNl.
  "bureau : touche non traitée par la vue focalisée → parents ; dessin partiel"
  d := Desktop on: (Screen width: 40 height: 12).
  w := d open: box title: 'Boîte'.
  w focusView: b.
  d handleEvent: Key enter.
  box keys printNl.
  d draw.
  n := {a draws. b draws. c draws}.
  n printNl.
  w partialRedraw: true.
  b invalidate.
  d invalidate. d drawDamaged.
  {a draws. b draws. c draws} printNl.
  "dommage de la fenêtre active seulement : seules les vues marquées"
  b invalidate.
  d handleEvent: $x value.
  d drawDamaged.
  {a draws. b draws. c draws} printNl.
  "rien de marqué : toute la fenêtre"
  d handleEvent: $x value.
  d drawDamaged.
  {a draws. b draws. c draws} printNl.
  "minuteries : une fois, répétée, arrêtée"
  log := OrderedCollection new.
  t1 := d after: 10 do: [log add: #once].
  t2 := d every: 10 do: [:t | log add: #tick. t count >= 3 ifTrue: [t cancel]].
  "until both have run out, at most 2 virtual seconds (a fixed wait depends on when the timers are served)"
  k := 0. [((log includes: #once) and: [t2 isActive not]) or: [k >= 200]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1].
  (log select: [:x | x == #once]) size printNl.
  (log select: [:x | x == #tick]) size printNl.
  t2 isActive printNl.
  "minuterie liée à une fenêtre fermée : arrêtée"
  t1 := (d every: 10 do: [log add: #win]) owner: w; yourself.
  d close: w.
  log := OrderedCollection new.
  (Delay forMilliseconds: 50) wait.
  log size printNl.
  t1 isActive printNl ]
