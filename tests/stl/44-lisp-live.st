"Lisp vivant, étape 6 : traces depuis Smalltalk (fonction du runtime), journal des modifications
 Lisp (rejoué au démarrage), LispBrowser : édition et Ctrl-S, trace"
Eval [
  | fd n1 n2 r j scr d b f |
  "--- trace d'une fonction du runtime : floor-div (inlinée dans les primitives de // et \\)"
  fd := Lisp functionNamed: 'floor-div'.
  fd isTraced printNl.
  fd trace printNl.
  fd := Lisp functionNamed: 'floor-div'.
  fd isTraced printNl.
  fd fileName printNl.
  (fd source startsWith: '(define (floor-div a b)') printNl.
  n1 := fd traceCount.
  r := {7 // 2. -7 // 2. 7 \\ 2}.
  n2 := fd traceCount.
  r printNl.
  (n2 - n1) printNl.
  r := fd resetTrace.
  n1 := fd traceCount.
  r printNl.
  n1 printNl.
  fd untrace printNl.
  (Lisp functionNamed: 'floor-div') isTraced printNl.
  (Lisp functionNamed: 'floor-div') traceCount printNl.
  {7 // 2. -7 // 2} printNl.
  ([(Lisp functionNamed: 'main') trace] on: LispError do: [:e | e messageText]) printNl.
  "--- journal : une unité qui définit quelque chose est notée ; rejouée, elle redéfinit"
  ChangeLog path: '/lisp-journal.st'; clear; enabled: true.
  Lisp evaluate: '(define (live-double x) (* 2 x))'.
  Lisp evaluate: '(live-double 4)'.
  ChangeLog enabled: false.
  j := ChangeLog contents.
  (j occurrencesOfString: 'Lisp load:') printNl.
  ((j indexOfSubstring: 'live-double x') > 0) printNl.
  Lisp evaluate: '(define (live-double x) (* 3 x))'.
  (Lisp evaluate: '(live-double 4)') printNl.
  (Smalltalk loadSource: j) printNl.
  (Lisp evaluate: '(live-double 4)') printNl.
  "--- LispBrowser : édition de la source, Ctrl-S, trace (t)"
  scr := Screen width: 100 height: 30.
  d := Desktop on: scr.
  b := LispBrowser openIn: d.
  b goTo: 'live-double'.
  b isEditable printNl.
  b window focusView: b text.
  b isEditing printNl.
  "les lettres vont au texte pendant l'édition"
  (b handleKey: $t value) printNl.
  b text text: '(define (live-double x) (* 10 x))'.
  d handleEvent: (Key withCtrl: $s value).
  d message printNl.
  (Lisp evaluate: '(live-double 4)') printNl.
  b current name printNl.
  b current isCurrent printNl.
  b text text: '(define (live-double x) (* x nope))'.
  d handleEvent: (Key withCtrl: $s value).
  d message printNl.
  (Lisp evaluate: '(live-double 4)') printNl.
  b window focusView: b list.
  b isEditing printNl.
  d handleEvent: $t value.
  d message printNl.
  ((b statusText indexOfSubstring: 'tracée : 0 appels') > 0) printNl.
  Lisp evaluate: '(live-double 1)'.
  ((b statusText indexOfSubstring: 'tracée : 1 appels') > 0) printNl.
  d handleEvent: $t value.
  d message printNl.
  b current isTraced printNl.
  "désassemblage : pas modifiable"
  d handleEvent: $d value.
  b isEditable printNl.
  d handleEvent: (Key withCtrl: $s value).
  d message printNl.
]
