"Plans : tableaux (modifications annulables, TableView) et blocs de code (évaluateurs, Ctrl-D)"
Eval [
  | t h e d s tool tree o cb grid type ctrl tv lines r |
  "--- modifications d'un tableau"
  t := OutlineTable rows: #(#('banc' 'avant') #('loop' 1280)).
  h := OutlineHistory new.
  h run: (t editCell: 2 col: 2 to: 1000).
  (t at: 2 at: 2) printNl.
  h run: (t editInsertRow: #('fib' 3022) at: 3).
  h run: (t editInsertColumnAt: 3).
  t rows printNl.
  h run: (t editCell: 1 col: 3 to: 'après').
  h run: (t editRemoveColumn: 2).
  t rows printNl.
  h run: (t editRemoveRow: 2).
  t rows printNl.
  (OutlineTable rows: #(#(1))) editRemoveRow: 1.
  ((OutlineTable rows: #(#(1))) editRemoveRow: 1) printNl.
  ((OutlineTable rows: #(#(1))) editRemoveColumn: 1) printNl.
  [h canUndo] whileTrue: [h undo].
  t rows printNl.
  [h canRedo] whileTrue: [h redo].
  t rows printNl.
  ((#('' '  ' '12' '-3' 'texte' '1a') collect: [:x | OutlineTable parseCell: x]) asArray) printNl.
  "--- évaluateurs"
  (CodeBlock source: '3 + 4' language: #smalltalk) evaluate printNl.
  (CodeBlock source: 'Transcript showCr: ''bonjour''. 6 * 7' language: #smalltalk) evaluate printNl.
  (CodeBlock source: '1/0' language: #smalltalk) evaluate printNl.
  (CodeBlock source: 'echo salut' language: #sh) evaluate printNl.
  (CodeBlock source: 'x' language: #cobol) evaluate printNl.
  (CodeBlock source: 'x' language: #cobol) canEvaluate printNl.
  CodeBlock evaluator: #upper put: [:src | src asUppercase].
  (CodeBlock source: 'abc' language: #upper) evaluate printNl.
  "--- outil : tableau"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  grid := [d draw. (s lines collect: [:l | l trimSeparators]) select: [:l | (l indexOfSubstring: '| ') > 0]].
  o := Outline title: 'Mesures' do: [:n1 |
    n1 table: {{'banc'. 'avant'}. {'loop'. 1280}. {'fib'. 3022}}.
    n1 code: '3 + 4' language: #smalltalk.
    n1 code: 'echo hop' language: #sh].
  tool := OutlineTool openIn: d outline: o.
  tree := tool tree.
  tree selectNode: o children first.
  (tool detail isKindOf: TableView) printNl.
  d handleEvent: Key enter.
  (tool window focusView == tool detail) printNl.
  grid value do: [:l | l displayNl].
  "flèches, Tab, Entrée = modifier la cellule"
  d handleEvent: Key down.
  d handleEvent: Key tab.
  (Array with: tool detail row with: tool detail col) printNl.
  "l'invite pré-sélectionne la valeur : taper la remplace"
  d handleEvent: Key enter.
  type value: '1000'.
  d handleEvent: Key enter.
  ((o children first) at: 2 at: 2) printNl.
  tool isModified printNl.
  (tool window focusView == tool detail) printNl.
  (Array with: tool detail row with: tool detail col) printNl.
  "o : ligne dessous, a : colonne à droite, x : supprimer la colonne, d : la ligne"
  type value: 'o'.
  (o children first) height printNl.
  tool detail row printNl.
  type value: 'a'.
  (o children first) width printNl.
  tool detail col printNl.
  d handleEvent: Key enter.
  type value: 'nouveau'.
  d handleEvent: Key enter.
  (o children first rows at: 3) printNl.
  type value: 'x'.
  (o children first) width printNl.
  type value: 'd'.
  (o children first) height printNl.
  grid value do: [:l | l displayNl].
  "Ctrl-Z dans la grille : annule dans le plan, le curseur reste"
  ctrl value: $z.
  (o children first) height printNl.
  ctrl value: $z. ctrl value: $z.
  (o children first) rows printNl.
  ctrl value: $y.
  (o children first) width printNl.
  "clic sur une cellule"
  tv := tool detail.
  d handleEvent: (MouseEvent encode: 0 action: 0 x: tv absoluteX + 2 y: tv absoluteY mods: 0).
  (Array with: tv row with: tv col) printNl.
  "dernière ligne / colonne : impossible"
  (OutlineTable rows: #(#('seul'))) editRemoveColumn: 1.
  "--- outil : code (Ctrl-D)"
  tool window focusView: tree.
  tree selectNode: (o children at: 2).
  ((tool pane isKindOf: SplitView) and: [tool detail isKindOf: EditorView]) printNl.
  ctrl value: $d.
  (o children at: 2) result printNl.
  d message printNl.
  (tree labels at: tree selection) trimSeparators displayNl.
  "le résultat est annulable"
  ctrl value: $z.
  (o children at: 2) result printNl.
  "modifier la source dans le détail puis Ctrl-D depuis l'éditeur"
  d handleEvent: Key enter.
  (tool window focusView == tool detail) printNl.
  d handleEvent: Key end.
  type value: ' * 2'.
  ctrl value: $d.
  (o children at: 2) source printNl.
  (o children at: 2) result printNl.
  "Ctrl-D hors d'un bloc de code"
  tool window focusView: tree.
  tree selectNode: o children first.
  ctrl value: $d.
  d message printNl.
  "tout évaluer : une seule annulation"
  tool evaluateAll.
  ((o allSelect: [:n | n isCode]) collect: [:n | n result]) asArray printNl.
  d message printNl.
  tool undo.
  ((o allSelect: [:n | n isCode]) collect: [:n | n result]) asArray printNl.
  tool redo.
  "le résultat s'écrit dans le DSL et se relit"
  ((Outline fromString: o dslString) allSelect: [:n | n isCode]) first result printNl
]
