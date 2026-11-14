"Compilation du Lisp à l'exécution par le compilateur Lisp écrit en Lisp (plan du Lisp vivant,
 étape 8e) : mêmes résultats que par le service de la VM (44-lisp-compile, 44-lisp-live)"
Eval [
  | fd old sig c1 c2 r |
  Lisp usesLispCompiler printNl.
  (Lisp useLispCompiler: true) printNl.
  Lisp usesLispCompiler printNl.
  (Lisp evaluate: '(+ 1 2)') printNl.
  (Lisp evaluate: '(define (lc-triple x) (* 3 x)) (lc-triple 14)') printNl.
  (Lisp load: '(define lc-counter 40) (set! lc-counter (+ lc-counter 2)) lc-counter' named: 'compteur') printNl.
  (Lisp globalNamed: 'lc-counter') value printNl.
  ((Lisp functionNamed: 'lc-triple') source) printNl.
  ([Lisp evaluate: '(+ 1 nope)'] on: LispError do: [:e | e messageText]) printNl.
  ([Lisp evaluate: '(lc-triple 1 2)'] on: LispError do: [:e | e messageText]) printNl.
  ((Lisp functionNamed: 'lc-triple') compile: '(define (lc-triple x) (* 30 x))') printNl.
  (Lisp evaluate: '(lc-triple 2)') printNl.
  "à chaud dans le runtime : floor-div avec un compteur, dépendants recompilés par le Lisp"
  fd := Lisp functionNamed: 'floor-div'.
  old := fd source.
  Lisp evaluate: '(define floor-div-calls 0)'.
  sig := '(define (floor-div a b)'.
  fd compile: sig , ' (set! floor-div-calls (+ floor-div-calls 1))' , (old copyFrom: sig size + 1 to: old size).
  c1 := (Lisp globalNamed: 'floor-div-calls') value.
  r := {7 // 2. -7 // 2. 7 \\ 2. -7 \\ 2}.
  c2 := (Lisp globalNamed: 'floor-div-calls') value.
  r printNl.
  (c2 - c1) printNl.
  (Lisp functionNamed: 'floor-div') compile: old.
  c1 := (Lisp globalNamed: 'floor-div-calls') value.
  r := {7 // 2. -7 // 2. 7 \\ 2. -7 \\ 2}.
  c2 := (Lisp globalNamed: 'floor-div-calls') value.
  r printNl.
  (c2 - c1) printNl.
  "traces par le compilateur Lisp"
  fd := Lisp functionNamed: 'floor-div'.
  fd trace printNl.
  c1 := (Lisp functionNamed: 'floor-div') traceCount.
  r := {7 // 2. 9 // 4}.
  c2 := (Lisp functionNamed: 'floor-div') traceCount.
  r printNl.
  (c2 - c1) printNl.
  (Lisp functionNamed: 'floor-div') untrace printNl.
  ((Lisp functionNamed: 'floor-div') source = old) printNl.
  "retour au service de la VM : il reprend l'état laissé par le Lisp"
  (Lisp useLispCompiler: false) printNl.
  (Lisp evaluate: '(+ lc-counter (lc-triple 1))') printNl.
  (Lisp useLispCompiler: true) printNl.
  (Lisp evaluate: '(define (lc-triple x) (* 300 x)) (+ lc-counter (lc-triple 1))') printNl.
  Lisp useLispCompiler: false.
]
