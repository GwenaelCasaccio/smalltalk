; --- cache global de méthodes (suite de tests : chaque test part de l'état après la préparation)
(om-init! 65536)

; préparation : deux classes, quelques méthodes
(define animal (make-class "Animal" cls-object fmt-ptr 0))
(define dog (make-class "Dog" animal fmt-ptr 0))
(define m-speak (array-new 1))
(define m-eat (array-new 2))
(define m-bark (array-new 3))
(class-add-method! animal (st-symbol "speak") m-speak)
(class-add-method! animal (st-symbol "eat") m-eat)
(class-add-method! dog (st-symbol "bark") m-bark)

(define (test-lookup-inherits)
  (expect-eq (lookup dog (st-symbol "speak")) m-speak)
  (expect-eq (lookup dog (st-symbol "eat")) m-eat)
  (expect-eq (lookup dog (st-symbol "bark")) m-bark)
  ; deuxième lookup identique (hit cache)
  (expect-eq (lookup dog (st-symbol "speak")) m-speak)
  (expect-eq (lookup dog (st-symbol "bark")) m-bark))

; miss : sélecteur inconnu
(define (test-miss)
  (expect-eq (lookup dog (st-symbol "fly")) 0))

; polymorphisme : même sélecteur, classes différentes
(define (test-polymorphism)
  (let ((cat (make-class "Cat" animal fmt-ptr 0)) (m-purr (array-new 4)))
    (class-add-method! cat (st-symbol "bark") m-purr)
    (expect-eq (lookup cat (st-symbol "bark")) m-purr)
    (expect-eq (lookup dog (st-symbol "bark")) m-bark)
    (expect-eq (lookup cat (st-symbol "speak")) m-speak)))

; invalidation : ajouter une méthode vide le cache ; puis vidage explicite : le cache revient vide
; mais lookup refonctionne
(define (test-invalidation-and-flush)
  (let ((m-speak2 (array-new 5)))
    (expect-eq (lookup dog (st-symbol "speak")) m-speak)
    ; dog hérite speak d'animal ; on la redéfinit
    (class-add-method! dog (st-symbol "speak") m-speak2)
    (expect-eq (lookup dog (st-symbol "speak")) m-speak2)
    ; animal garde sa propre version
    (expect-eq (lookup animal (st-symbol "speak")) m-speak)
    (mc-flush!)
    (expect-eq (lookup dog (st-symbol "bark")) m-bark)
    (expect-eq (lookup dog (st-symbol "speak")) m-speak2)))
