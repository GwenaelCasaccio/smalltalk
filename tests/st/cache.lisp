(om-init! 65536)

; --- cache global de méthodes ---

; setup : deux classes, quelques méthodes
(define animal (make-class "Animal" cls-object fmt-ptr 0))
(define dog (make-class "Dog" animal fmt-ptr 0))
(define m-speak (array-new 1))
(define m-eat (array-new 2))
(define m-bark (array-new 3))
(class-add-method! animal (st-symbol "speak") m-speak)
(class-add-method! animal (st-symbol "eat") m-eat)
(class-add-method! dog (st-symbol "bark") m-bark)

; lookup hérite correctement
(check-eq (lookup dog (st-symbol "speak")) m-speak)
(check-eq (lookup dog (st-symbol "eat")) m-eat)
(check-eq (lookup dog (st-symbol "bark")) m-bark)

; deuxième lookup identique (hit cache)
(check-eq (lookup dog (st-symbol "speak")) m-speak)
(check-eq (lookup dog (st-symbol "bark")) m-bark)

; miss : sélecteur inconnu
(check-eq (lookup dog (st-symbol "fly")) 0)

; polymorphisme : même sélecteur, classes différentes
(define cat (make-class "Cat" animal fmt-ptr 0))
(define m-purr (array-new 4))
(class-add-method! cat (st-symbol "bark") m-purr)
(check-eq (lookup cat (st-symbol "bark")) m-purr)
(check-eq (lookup dog (st-symbol "bark")) m-bark)
(check-eq (lookup cat (st-symbol "speak")) m-speak)

; invalidation : ajouter une méthode vide le cache
; dog hérite speak d'animal ; on l'override
(define m-speak2 (array-new 5))
(class-add-method! dog (st-symbol "speak") m-speak2)
(check-eq (lookup dog (st-symbol "speak")) m-speak2)
; animal garde sa propre version
(check-eq (lookup animal (st-symbol "speak")) m-speak)

; flush explicite : le cache revient vide mais lookup refonctionne
(mc-flush!)
(check-eq (lookup dog (st-symbol "bark")) m-bark)
(check-eq (lookup dog (st-symbol "speak")) m-speak2)

(print 1)
