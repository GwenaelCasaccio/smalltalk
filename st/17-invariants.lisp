; Invariants du runtime (runtime vivant, piste 2, #118 ; registre : st/kernel/99-runtimeinvariants.st).
; Un invariant est un fait vrai au démarrage, sur lequel le code des chemins chauds est spécialisé :
; une globale à 1, définie une seule fois et jamais écrite par le runtime, donc pliée en constante.
; Les chemins chauds lisent le fait par un prédicat (`prof-counting?`, `stepping?`) qui vaut 0
; tant que l'invariant tient : la branche disparaît du code. Le rompre, c'est écrire la globale à 0
; par une unité (RuntimeInvariant>>break:) : les fonctions qui l'avaient pliée sont recompilées et
; lisent le drapeau. Les écrivains du drapeau (primitives) échouent tant que l'invariant tient ;
; leur repli en Smalltalk le rompt puis les rappelle. Jamais rétabli : une globale écrite n'est
; plus pliée (spécialisation perdue jusqu'au redémarrage d'une image fraîche).

; aucun comptage exact du profileur (prof-counting à 0)
(define inv-no-profiler 1)
; aucun processus suivi pas à pas (step-proc à 0)
(define inv-no-stepping 1)
