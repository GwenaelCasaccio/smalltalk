; Invariants du runtime (runtime vivant, piste 2, #118 ; registre : st/kernel/99-runtimeinvariants.st).
; Un invariant est un fait vrai au démarrage, sur lequel le code des chemins chauds est spécialisé :
; une globale à 1. Les chemins chauds, servis par l'objet de l'amorçage, lisent le fait par un
; prédicat (`prof-counting?`, `stepping?`) que SysCompiler plie tant que l'invariant tient
; (<invariant:>) : la branche disparaît du code. Le rompre (RuntimeInvariant>>break:), c'est écrire la
; globale à 0 par invariant-break!, son seul écrivain, puis recompiler par SysCompiler les fonctions
; qui en dépendent : elles lisent le drapeau. Les écrivains du drapeau (primitives) échouent tant que
; l'invariant tient ; leur repli en Smalltalk le rompt puis les rappelle. Jamais rétabli
; (spécialisation perdue jusqu'au redémarrage d'une image fraîche). Le Lisp, qui n'en sert plus aucun
; chemin chaud, ne plie plus ces globales (épique #299, étape 10h-4a).

; aucun comptage exact du profileur (prof-counting à 0)
(define inv-no-profiler 1)
; aucun processus suivi pas à pas (step-proc à 0)
(define inv-no-stepping 1)

; rompt l'invariant k (0 : inv-no-profiler, 1 : inv-no-stepping ; RuntimeInvariant class>>table) ;
; rien d'autre : la recompilation des dépendants est faite par RuntimeInvariant>>break:
(define (invariant-break! k)
  (if (= k 0) (set! inv-no-profiler 0) (set! inv-no-stepping 0))
  0)
