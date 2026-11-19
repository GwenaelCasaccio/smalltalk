Object subclass: Pt [
  | x y |
  x: ax y: ay [ x := ax. y := ay ]
  x [ ^x ]
  sum [ ^x + y ]
]

Eval [
  | d s ws r br ins ml sh sh2 tr ctrl typeIn w |
  ctrl := [:c | Key withCtrl: c value].
  typeIn := [:view :str | (Utf8 decode: str) do: [:c | view handleKey: c]].
  s := Screen width: 70 height: 22.
  d := Desktop on: s.

  "--- Workspace : print it, do it, erreurs, sortie captée"
  ws := Workspace openIn: d.
  typeIn value: ws editor value: '3 + 4'.
  d handleEvent: (ctrl value: $p).
  ws editor text printNl.
  ws editor selectedText printNl.
  ws editor text: 'Transcript show: ''bonjour''; cr. 42'.
  d handleEvent: (ctrl value: $d).
  ws output text printNl.
  ws editor text: '1/0'.
  d handleEvent: (ctrl value: $p).
  ws editor text printNl.
  ws output lines last printNl.
  d message printNl.
  ws editor text: '3 +'.
  d handleEvent: (ctrl value: $d).
  ws output lines last printNl.
  "sélection multi-ligne évaluée ; print it après la sélection"
  ws editor text: '| a |
a := 6.
a * 7'.
  ws editor selectAll.
  d handleEvent: (ctrl value: $p).
  ws editor lines last printNl.
  "menu contextuel du workspace"
  (((ws window menuEntries collect: [:e | e key]) asArray copyFrom: 1 to: 7) reject: [:k | #('Couper (Ctrl-X)' 'Copier (Ctrl-C)' 'Coller (Ctrl-V)' 'Tout sélectionner (Alt-A)') includes: k]) asArray printNl.
  d draw.
  ((s text) includesSubstring: '║a * 7 42') printNl.

  "--- Inspector : champs, valeur, plongée, retour, évaluation avec self"
  ws editor text: 'Pt new x: 3 y: #(10 20)'.
  d handleEvent: (ctrl value: $o).
  ins := Inspector new.
  w := d active.
  w title printNl.
  ins := nil.
  "l'inspecteur est la fenêtre active ; on retrouve l'objet par son contenu"
  r := w content children first children first.
  (r items collect: [:a | a key]) printNl.
  r handleKey: Key down.
  (w content children first children at: 2) text printNl.
  r handleKey: Key down.
  r handleKey: Key enter.
  (r items collect: [:a | a key]) printNl.
  w title printNl.
  d handleEvent: Key left.
  w title printNl.
  (r items collect: [:a | a key]) printNl.
  "évaluation dans l'objet"
  w focusView: (w content children at: 2).
  typeIn value: (w content children at: 2) value: 'x := x + 1. x'.
  d handleEvent: Key enter.
  (w content children first children at: 2) text printNl.
  ((r items at: 2) value) printNl.
  typeIn value: (w content children at: 2) value: 'self sum'.
  d handleEvent: Key enter.
  ((w content children first children at: 2) text includesSubstring: 'Erreur') printNl.
  "inspecter des valeurs diverses"
  ins := Inspector inspect: 42 in: d.
  (ins fields items collect: [:a | a key]) printNl.
  ins := Inspector inspect: #(1 $a 'b') in: d.
  (ins fields items collect: [:a | a key]) printNl.
  ins valueView text printNl.
  ins := Inspector inspect: Pt in: d.
  (ins fields items size > 5) printNl.

  "--- Browser : classe, sélecteurs, source, compilation, suppression"
  br := Browser openIn: d.
  br window title printNl.
  br selectClass: Pt.
  br current printNl.
  br selList items printNl.
  br selList selectItem: #sum.
  br source text printNl.
  br source text: 'sum [ ^x * 100 ]'.
  d handleEvent: (ctrl value: $s).
  d message printNl.
  (Pt new x: 2 y: 0) sum printNl.
  "nouvelle méthode : le texte d'une autre méthode compilé dans la classe"
  br source text: 'double [ ^self sum * 2 ]'.
  br accept.
  br selList items printNl.
  br selList selectedItem printNl.
  (Pt new x: 1 y: 0) double printNl.
  "erreur de compilation : message, rien n'est installé"
  br source text: 'broken [ ^ ]'.
  br accept printNl.
  d message printNl.
  (Pt includesSelector: #broken) printNl.
  "côté classe"
  br sideList selection: 2.
  br source text: 'origin [ ^self new x: 0 y: 0 ]'.
  br accept.
  br selList items printNl.
  Pt origin sum printNl.
  br selectClass: Pt.
  br sideList selection: 1.
  br selList selectItem: #double.
  br removeSelected.
  br selList items printNl.
  (Pt new respondsTo: #double) printNl.
  "définition de classe affichée quand aucun sélecteur n'est choisi"
  br selList selection: 0.
  br source text printNl.
  "hiérarchie indentée"
  (br classList labels detect: [:l | l endsWith: ' Pt'] ifNone: [nil]) printNl.
  (br classList labels first) printNl.
  "enregistrement de la classe (fileOut, menu du Browser)"
  Fs mkdir: '/fo'. Fs chdir: '/fo'.
  br fileOutCurrent.
  d message printNl.
  ((Fs read: '/fo/Pt.st') = Pt fileOutString) printNl.
  "senders / implementors"
  br selList selectItem: #sum.
  br implementorsOfSelected.
  ml := d active.
  ml title printNl.
  br sendersOfSelected.
  d active title printNl.

  "--- MethodList : édition et compilation"
  ml := MethodList openIn: d title: 'Méthodes' methods: (Array with: (Pt compiledMethodAt: #x)).
  ml list items printNl.
  ml source text printNl.
  ml source text: 'x [ ^x + 1000 ]'.
  ml accept printNl.
  (Pt new x: 1 y: 2) x printNl.

  "--- Transcript"
  d transcript nextPutAll: 'ligne 1'; nl; nextPutAll: 'ligne 2'.
  tr := TranscriptTool openIn: d.
  d draw.
  tr content text printNl.
  (TranscriptTool openIn: d) == tr.
  ((TranscriptTool openIn: d) == tr) printNl.

  "--- Shells : chacun son répertoire"
  mkdir named: '/w'.
  cd to: '/w'.
  mkdir named: '/w/a'.
  mkdir named: '/w/b'.
  sh := ShellTool openIn: d.
  sh2 := ShellTool openIn: d.
  "chaque commande tourne en arrière-plan : la saisie reste libre, le bloc s'affiche tout de suite"
  typeIn value: sh input value: 'cd to: ''/w/a'''.
  sh input handleKey: Key enter.
  typeIn value: sh2 input value: 'cd to: ''/w/b'''.
  sh2 input handleKey: Key enter.
  sh waitIdle. sh2 waitIdle.
  sh cwd printNl.
  sh2 cwd printNl.
  sh window title printNl.
  typeIn value: sh input value: 'pwd'.
  sh input handleKey: Key enter.
  sh waitIdle.
  sh view renderedText printNl.
  typeIn value: sh2 input value: '6 * 7'.
  sh2 input handleKey: Key enter.
  typeIn value: sh2 input value: 'nil foo'.
  sh2 input handleKey: Key enter.
  sh2 waitIdle.
  "variables d'environnement propres à chaque shell"
  typeIn value: sh input value: 'env at: ''A'' put: ''un'''.
  sh input handleKey: Key enter.
  sh waitIdle.
  typeIn value: sh2 input value: 'env at: ''A'''.
  sh2 input handleKey: Key enter.
  sh2 waitIdle.
  sh2 view renderedLines last printNl.
  typeIn value: sh input value: 'env at: ''A'''.
  sh input handleKey: Key enter.
  sh waitIdle.
  sh view renderedLines last printNl.
  (env at: 'A') printNl.
  typeIn value: sh2 input value: 'Transcript showCr: ''sortie'''.
  sh2 input handleKey: Key enter.
  sh2 waitIdle.
  sh2 view renderedText printNl.
  typeIn value: sh2 input value: ':clear'.
  sh2 input handleKey: Key enter.
  sh2 view renderedText printNl.
  sh2 input history asArray printNl.

  "--- outils dans le menu principal"
  ((Desktop tools collect: [:a | a key]) asArray) printNl.
  d closeAll.
  d windows size printNl
]
