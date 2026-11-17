"Composants avancés : DataTable, Tree, Tabs / TabbedContent, RichLog, MarkdownViewer, Sparkline,
 BarChart, Gauge, Calendar"
Eval [ | scr show dt log tree t tc rl md sp bc g cal n big |
  show := [:v :w :h | scr := Screen width: w height: h. v bounds: (Rect x: 0 y: 0 width: w height: h). v drawOnScreen: scr. scr lines].
  log := OrderedCollection new.
  "--- DataTable : en-tête, tri (s, clic), curseur, sélection, largeurs, données paresseuses"
  dt := DataTable columns: #('Nom' 'Âge' 'Ville').
  (dt columns at: 2) align: #right.
  dt rows: #(#('Ana' 31 'Lyon') #('Bob' 25 'Paris') #('Cléa' 42 'Nantes')).
  dt on: #selected do: [:m | log add: m data first].
  (show value: dt value: 24 value: 6) printNl.
  dt handleKey: Key right.
  dt handleKey: $s value.
  ((1 to: 3) collect: [:i | (dt rowAt: i) first]) printNl.
  dt sortBy: 2.
  ((1 to: 3) collect: [:i | (dt rowAt: i) first]) printNl.
  (show value: dt value: 24 value: 6) first printNl.
  dt handleKey: Key down. dt handleKey: Key enter.
  log printNl.
  dt widths printNl.
  dt resizeColumn: 1 by: 3. dt widths first printNl.
  dt handleMouse: (MouseEvent button: 0 action: 0 x: 1 y: 0).
  ((1 to: 3) collect: [:i | (dt rowAt: i) first]) printNl.
  big := DataTable columns: #('n' 'carré').
  big rowCount: [100000] rowAt: [:i | {i. i * i}].
  big handleKey: Key end.
  big selectedRow printNl.
  (show value: big value: 20 value: 5) last printNl.
  dt cellMode: true. dt moveTo: 1. dt handleKey: Key right.
  log := OrderedCollection new. dt on: #selected do: [:m | log add: m data]. dt handleKey: Key enter.
  log last last printNl.
  "--- Tree : enfants paresseux, dépliage, navigation"
  n := 0.
  tree := Tree roots: #(1 2) children: [:x | n := n + 1. x < 10 ifTrue: [{x * 10. x * 10 + 1}] ifFalse: [#()]].
  tree labelBlock: [:x | 'nœud ' , x printString].
  tree leafBlock: [:x | x >= 10].
  (show value: tree value: 20 value: 4) printNl.
  n printNl.
  tree handleKey: Key right.
  (show value: tree value: 20 value: 4) printNl.
  n printNl.
  tree handleKey: Key right. tree handleKey: Key down.
  tree selectedNode printNl.
  tree handleKey: Key left.
  tree selectedNode printNl.
  tree handleKey: Key left.
  tree rows size printNl.
  log := OrderedCollection new. tree on: #selected do: [:m | log add: m data]. tree handleKey: Key enter. log printNl.
  "--- Tabs, TabbedContent"
  tc := TabbedContent new.
  tc add: (Label text: 'premier') title: 'Un'.
  tc add: (Label text: 'second') title: 'Deux'.
  (show value: tc value: 20 value: 3) printNl.
  tc tabs handleKey: Key right.
  (show value: tc value: 20 value: 3) printNl.
  (tc bubbleKey: (Key withCtrl: Key pageDown)) printNl.
  tc tabs active printNl.
  "--- RichLog : suit la fin, plafond de lignes, remontée"
  rl := RichLog new. rl maxLines: 5.
  rl bounds: (Rect x: 0 y: 0 width: 20 height: 3).
  1 to: 7 do: [:i | rl write: 'ligne [b]' , i printString , '[/b]'].
  rl plainLines printNl.
  (show value: rl value: 20 value: 3) printNl.
  rl handleKey: Key up. rl write: 'ligne 8'.
  (show value: rl value: 20 value: 3) printNl.
  "--- Markdown"
  md := MarkdownViewer new.
  md markdown: '# Titre
Un paragraphe avec du **gras**, de l''*italique* et du `code` qui est assez long pour être coupé.

- premier point
- second

```
x := 3 + 4.
```
> citation
---'.
  (md plainLines: 30) printNl.
  "--- Sparkline, BarChart, Gauge"
  sp := Sparkline new. sp values: #(1 2 3 4 5 6 7 8 4).
  (sp textFor: 20) printNl.
  (sp textFor: 3) printNl.
  bc := BarChart new. bc data: {'lun' -> 3. 'mardi' -> 6. 'mer' -> 0}.
  (bc linesFor: 20) printNl.
  g := Gauge new. g value: 40. g label: 'disque'.
  (show value: g value: 20 value: 1) printNl.
  "--- Calendar"
  cal := Calendar new.
  cal date: (Date year: 2026 month: 11 day: 16).
  cal lines printNl.
  cal handleKey: Key right. cal date isoString printNl.
  cal handleKey: Key down. cal date isoString printNl.
  cal handleKey: Key pageDown. cal date isoString printNl.
  cal marks: {Date year: 2026 month: 12 day: 25}.
  log := OrderedCollection new. cal on: #selected do: [:m | log add: m data isoString]. cal handleKey: Key enter. log printNl.
  cal bounds: (Rect x: 0 y: 0 width: 22 height: 8).
  (cal dayAtX: 0 y: 2) printNl.
  (cal dayAtX: 3 y: 2) isoString printNl ]

"caches : une source paresseuse est lue une fois par rangée (dessins, flèches, largeurs), une
 feuille demandée une fois par nœud ; reload relit tout et garde le tri"
Eval [ | s t calls data tree leafCalls |
  s := Screen width: 40 height: 12.
  data := (1 to: 50) asArray.
  calls := 0.
  t := DataTable columns: #('n' 'carré').
  t rowCount: [data size] rowAt: [:i | calls := calls + 1. {data at: i. (data at: i) * (data at: i)}].
  t bounds: (Rect x: 0 y: 0 width: 40 height: 12).
  t drawOnScreen: s.
  1 to: 15 do: [:i | t handleKey: Key down. t drawOnScreen: s].
  t drawOnScreen: s.
  calls printNl.
  t sortBy: 1. t sortBy: 1.
  (t rowAt: 1) printNl.
  calls printNl.
  data := (1 to: 50) collect: [:i | i + 100].
  t reload.
  t sortColumn printNl.
  (t rowAt: 1) printNl.
  (t widths at: 1) printNl.
  leafCalls := 0.
  tree := Tree roots: #(1 2 3) children: [:x | x < 10 ifTrue: [{x * 10. x * 10 + 1}] ifFalse: [#()]].
  tree leafBlock: [:x | leafCalls := leafCalls + 1. x >= 10].
  tree bounds: (Rect x: 0 y: 0 width: 30 height: 8).
  1 to: 10 do: [:i | tree drawOnScreen: s].
  tree expand: 1.
  1 to: 10 do: [:i | tree handleKey: Key down. tree drawOnScreen: s].
  leafCalls printNl.
  tree reload. tree drawOnScreen: s.
  leafCalls printNl.
  "sous-classes directes triées par nom"
  (Magnitude subclasses collect: [:c | c name]) printNl ]
