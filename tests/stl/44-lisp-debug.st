"Débogueur Lisp (plan du Lisp vivant, étape 7) : programme dans une VM imbriquée (rien de partagé
 avec le runtime), protocole, fenêtre du bureau pilotée au clavier, refus dans un conteneur"
Eval [
  | src g scr d w ws |
  src := '(define (add a b)
  (let ((s (+ a b)))
    (print s)
    s))
(define (twice x)
  (add x x))
(define count 0)
(print (twice 4))
(set! count (+ count 1))
(print (/ count 0))'.
  g := Lisp debug: src named: 'prog'.
  {g reason. g functionName. g fileName. g line} printNl.
  "isolée : ses globales ne sont pas celles du runtime"
  (Lisp globalNamed: 'count') printNl.
  (g print: 'count') printNl.
  g step. {g reason. g functionName. g line} printNl.
  g step. {g functionName. g line} printNl.
  g finish. {g reason. g functionName. g line} printNl.
  (g break: 'add') printNl.
  (g break: 'prog:9') printNl.
  g breakpoints printNl.
  g continue. {g reason. g functionName. g line} printNl.
  g backtrace size printNl.
  (g locals: 1) printNl.
  g continue. {g reason. g line} printNl.
  g output printNl.
  (g print: 'count') printNl.
  g clearAll.
  g continue. g reason printNl. g errorMessage printNl. g line printNl.
  g restart. {g reason. g line} printNl. g output printNl.
  ([g break: 'prog:99'] on: LispError do: [:e | e messageText]) printNl.
  g close.
  ([g step] on: LispError do: [:e | e messageText]) printNl.
  ([Lisp debug: '(+ 1 nope)' named: 'bad'] on: LispError do: [:e | e messageText]) printNl.
  "--- fenêtre du débogueur"
  scr := Screen width: 100 height: 26.
  d := Desktop on: scr.
  w := Lisp debugIn: d source: src named: 'prog'.
  w window title printNl.
  w statusText printNl.
  w source text splitLines size printNl.
  d handleEvent: $s value.
  d handleEvent: $s value.
  w statusText printNl.
  w frames items size printNl.
  (w vars items collect: [:a | a key]) printNl.
  "point d'arrêt sur la ligne du curseur (source affichée autour de la ligne 9 : lignes 4 à 10)"
  d handleEvent: $f value.
  d handleEvent: $s value.
  w statusText printNl.
  w rows printNl.
  w source row: (w rows indexOf: 9) - 1 col: 0.
  d handleEvent: $b value.
  d message printNl.
  w debuggee breakpoints printNl.
  (w source text splitLines detect: [:l | l startsWith: '    9']) printNl.
  "on y est déjà : continue va jusqu'à l'erreur"
  d handleEvent: $c value.
  d message printNl.
  w statusText printNl.
  (w source text splitLines detect: [:l | (l indexOfSubstring: '=>') > 0]) printNl.
  w output text printNl.
  "redémarré : arrêt au point d'arrêt"
  d handleEvent: $r value.
  d message printNl.
  d handleEvent: $c value.
  w statusText printNl.
  w source row: (w rows indexOf: 9) - 1 col: 0.
  d handleEvent: $b value.
  d message printNl.
  w debuggee breakpoints printNl.
  d close: w window.
  w debuggee isClosed printNl.
  "--- conteneur scellé : refusé (non scellé, c'est une VM à part : son Lisp est à lui)"
  ws := World new: 16777216.
  ws sealed: true.
  ([ws evaluate: 'Lisp debug: ''(print 1)'' named: ''x'''] on: WorldError do: [:e | (e messageText indexOfSubstring: 'Lisp debugger unavailable') > 0]) printNl.
]
