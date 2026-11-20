"Compilation du Lisp à l'exécution (plan du Lisp vivant, étape 5) : unités évaluées, erreurs,
 nouvelles fonctions et globales, redéfinition à chaud d'une fonction du runtime (dépendants
 recompilés), rétablissement, refus dans un conteneur"
Eval [
  | f fd old w sig c1 c2 r |
  (Lisp evaluate: '(+ 1 2)') printNl.
  (Lisp evaluate: '(define (lisp-triple x) (* 3 x)) (lisp-triple 14)') printNl.
  (Lisp evaluate: '(lisp-triple 5)') printNl.
  (Lisp load: '(define lisp-counter 40) (set! lisp-counter (+ lisp-counter 2)) lisp-counter' named: 'compteur') printNl.
  (Lisp globalNamed: 'lisp-counter') value printNl.
  f := Lisp functionNamed: 'lisp-triple'.
  f fileName printNl.
  f source printNl.
  f params printNl.
  "erreurs : message avec l'unité et la position"
  ([Lisp evaluate: '(+ 1 nope)'] on: LispError do: [:e | e messageText]) printNl.
  ([Lisp evaluate: '(lisp-triple 1 2)'] on: LispError do: [:e | e messageText]) printNl.
  ([Lisp load: '(define (lisp-triple x) x) (define (lisp-triple y) y)' named: 'deux'] on: LispError do: [:e | e messageText]) printNl.
  "redéfinition par le miroir"
  (f compile: '(define (lisp-triple x) (* 30 x))') printNl.
  (Lisp evaluate: '(lisp-triple 2)') printNl.
  f isCurrent printNl.
  (Lisp functionNamed: 'lisp-triple') isCurrent printNl.
  "--- à chaud dans le runtime : floor-div (division entière, inlinée dans les primitives de //
   et, par floor-mod, de \\) redéfinie avec un compteur d'appels, même résultat ; ses dépendants
   sont recompilés : // et \\ passent par la nouvelle version"
  fd := Lisp functionNamed: 'floor-div'.
  old := fd source.
  (fd inlinedInto collect: [:x | x name]) asArray sort printNl.
  Lisp evaluate: '(define floor-div-calls 0)'.
  sig := '(define (floor-div a b)'.
  (old startsWith: sig) printNl.
  fd compile: sig , ' (set! floor-div-calls (+ floor-div-calls 1))' , (old copyFrom: sig size + 1 to: old size).
  c1 := (Lisp globalNamed: 'floor-div-calls') value.
  r := {7 // 2. -7 // 2. 7 \\ 2. -7 \\ 2}.
  c2 := (Lisp globalNamed: 'floor-div-calls') value.
  r printNl.
  (c2 - c1) printNl.
  "rétablie depuis sa source d'origine : le compteur ne bouge plus"
  (Lisp functionNamed: 'floor-div') compile: old.
  c1 := (Lisp globalNamed: 'floor-div-calls') value.
  r := {7 // 2. -7 // 2. 7 \\ 2. -7 \\ 2}.
  c2 := (Lisp globalNamed: 'floor-div-calls') value.
  r printNl.
  (c2 - c1) printNl.
  ((Lisp functionNamed: 'floor-div') source = old) printNl.
  "--- conteneur scellé : refusé (non scellé, c'est une VM à part : son Lisp est à lui)"
  w := World new: 16777216.
  w sealed: true.
  ([w evaluate: 'Lisp evaluate: ''1'''] on: WorldError do: [:e | (e messageText indexOfSubstring: 'unavailable') > 0]) printNl.
  ([w evaluate: 'LispEnvironment primCompile: ''1'' name: ''x'' line: 1'] on: WorldError do: [:e | (e messageText indexOfSubstring: 'Lisp compilation unavailable') > 0]) printNl.
]
