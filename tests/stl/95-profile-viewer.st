"Profileur : fenêtre « Profil » du bureau (fonctions, arbre, source annotée, appelés)"
Object subclass: PView [
  fib: n [
    n < 2 ifTrue: [^n].
    ^(self fib: n - 1) + (self fib: n - 2)
  ]
  run [ ^(self fib: 17) + (self loop: 3000) ]
  loop: k [ | s | s := 0. 1 to: k do: [:i | s := s + (i \\ 3)]. ^s ]
]
Eval [ | r d s v key lines ws idx |
  idx := [:coll :blk | (1 to: coll size) detect: [:i | blk value: (coll at: i)] ifNone: [0]].
  r := Profiler spyOn: [PView new run] period: 2000.
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  v := ProfileViewer openIn: d on: r.
  key := [:c | d handleEvent: c value].
  (v window title startsWith: 'Profil (') printNl.
  "fonctions par coût propre : fib: en tête, avec ses appels exacts"
  v list selectedItem name printNl.
  ((v list labels first indexOfSubstring: '5167') > 0) printNl.
  "source annotée : en-tête de la fonction, lignes de fib: avec leur coût"
  lines := v source text lines.
  ((v source text indexOfSubstring: 'PView>>fib:   propre') = 1) printNl.
  ((v source text indexOfSubstring: '│ fib: n [') > 0) printNl.
  ((v source text linesWithFinal detect: [:l | (l indexOfSubstring: 'n < 2 ifTrue:') > 0]) includes: $%) printNl.
  "appelés de fib: : fib: lui-même (récursion) et la primitive + (si appelée hors chemin rapide)"
  (v callees items anySatisfy: [:c | c callee name = 'PView>>fib:']) printNl.
  "arbre (t)"
  key value: $t.
  v mode printNl.
  ((v list labels anySatisfy: [:l | (l indexOfSubstring: 'PView>>run') > 0])) printNl.
  ((v list labels first indexOfSubstring: '100.0 %') > 0) printNl.
  "aller à l'appelé : choisir run dans l'arbre, puis loop: dans ses appelés"
  v list selection: (idx value: v list labels value: [:l | (l indexOfSubstring: 'PView>>run') > 0]).
  v shown name printNl.
  v callees selection: (idx value: v callees items value: [:c | c callee name = 'PView>>loop:']).
  v callees open.
  v mode printNl.
  v shown name printNl.
  "tri par coût cumulé (s) : le bloc profilé en tête"
  key value: $s.
  (v list selectedItem name startsWith: '[] in doit') printNl.
  "Workspace : Profile it ouvre aussi la fenêtre"
  ws := Workspace openIn: d.
  ws editor text: 'PView new fib: 12'.
  d handleEvent: (Key withAlt: $p value).
  "l'évaluation tourne dans un processus à part : attendre sa fin, pas un rythme"
  [ws isRunning] whileTrue: [(Delay forMilliseconds: 10) wait].
  ((d windows collect: [:w | w title]) select: [:t | t startsWith: 'Profil (']) size printNl ]
