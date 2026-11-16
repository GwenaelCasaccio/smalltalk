(om-init! 1048576)

; compile "Eval [ source ]" et renvoie la valeur (entier) de la dernière instruction
(define (ev src)
  (let ((items (parse-program src)))
    (if (= items 0)
        (begin (put-str pe-msg) (putchar 10) (trap 1)))
    (let ((e (vec-get items 0)))
      (let ((m (compile-doit! (node-a e) (node-b e))))
        (if (= m 0)
            (begin (put-str cg-msg) (putchar 10) (trap 1)))
        (st-run-method m st-nil)))))

(define (ev-int src) (int-val (ev src)))
(define (check-ev src expected) (check-eq (ev-int src) expected))

; message d'erreur de compilation
(define (cg-error-of src)
  (let ((items (parse-program src)))
    (let ((e (vec-get items 0)))
      (compile-doit! (node-a e) (node-b e))
      (if cg-failed cg-msg "none"))))

(check-ev "Eval [ 3 + 4 ]" 7)
(check-ev "Eval [ 3 + 4 * 5 ]" 35)
(check-ev "Eval [ | a b | a := 5. b := a * 2. b - a ]" 5)
(check-ev "Eval [ ^ 9 ]" 9)
(check-ev "Eval [ 1. 2. 3 ]" 3)
(check-ev "Eval [ 7 \\\\ 4 ]" 3)

; blocs réels et accès aux variables englobantes
(check-ev "Eval [ [ 3 ] value ]" 3)
(check-ev "Eval [ [:x | x + 1] value: 4 ]" 5)
(check-ev "Eval [ [:x :y | x - y] value: 10 value: 4 ]" 6)
(check-ev "Eval [ | a | a := 1. [ a := a + 10 ] value. a ]" 11)
(check-ev "Eval [ | a | a := 1. [ [ a := a + 10 ] value ] value. a ]" 11)
(check-ev "Eval [ | k | k := [:n | | t | t := n * 2. t + 1]. (k value: 3) + (k value: 4) ]" 16)
(check-ev "Eval [ | make c | make := [:n | [n]]. c := make value: 42. make value: 1. c value ]" 42)

; if / and / or inlinés
(check-ev "Eval [ 3 < 4 ifTrue: [10] ifFalse: [20] ]" 10)
(check-ev "Eval [ 3 > 4 ifTrue: [10] ifFalse: [20] ]" 20)
(check-ev "Eval [ 3 > 4 ifFalse: [10] ifTrue: [20] ]" 10)
(check-ev "Eval [ (3 > 4 ifTrue: [10]) == nil ifTrue: [1] ifFalse: [2] ]" 1)
(check-ev "Eval [ | r | r := 0. 1 < 2 ifTrue: [r := 5]. 1 > 2 ifTrue: [r := 6]. r ]" 5)
(check-ev "Eval [ (1 < 2 and: [2 < 3]) ifTrue: [1] ifFalse: [0] ]" 1)
(check-ev "Eval [ (1 < 2 and: [2 > 3]) ifTrue: [1] ifFalse: [0] ]" 0)
(check-ev "Eval [ (1 > 2 or: [2 < 3]) ifTrue: [1] ifFalse: [0] ]" 1)
(check-ev "Eval [ (1 > 2 or: [2 > 3]) ifTrue: [1] ifFalse: [0] ]" 0)
(check-ev "Eval [ 1 < 2 ifTrue: [^ 8]. 9 ]" 8)
(check-ev "Eval [ 1 > 2 ifTrue: [^ 8]. 9 ]" 9)
(check-ev "Eval [ 1 < 2 ifTrue: [ | t | t := 4. t * 2 ] ifFalse: [0] ]" 8)

; boucles inlinées
(check-ev "Eval [ | i s | i := 0. s := 0. [i < 5] whileTrue: [i := i + 1. s := s + i]. s ]" 15)
(check-ev "Eval [ | i | i := 10. [i <= 0] whileFalse: [i := i - 3]. i ]" -2)
(check-ev "Eval [ | i | i := 0. [i := i + 1. i < 7] whileTrue. i ]" 7)
(check-ev "Eval [ | i | i := 0. [i := i + 1. i >= 7] whileFalse. i ]" 7)
(check-ev "Eval [ | i | i := 0. [i := i + 1. i = 5 ifTrue: [^ i]] repeat ]" 5)
(check-ev "Eval [ | s | s := 0. 1 to: 10 do: [:i | s := s + i]. s ]" 55)
(check-ev "Eval [ | s | s := 0. 10 to: 1 by: -2 do: [:i | s := s + i]. s ]" 30)
(check-ev "Eval [ | s | s := 0. 1 to: 3 do: [:i | 1 to: 3 do: [:j | s := s + (i * j)]]. s ]" 36)
(check-ev "Eval [ | s | s := 0. 1 to: 4 do: [:i | [:x | s := s + x] value: i]. s ]" 10)
(check-ev "Eval [ | s | s := 0. 5 to: 1 do: [:i | s := 1]. s ]" 0)

; cascades, littéraux
(check-ev "Eval [ 3 + 4; * 10 ]" 30)
(check-ev "Eval [ #(1 2 3) basicSize ]" 3)
(check-ev "Eval [ #(1 2 3) basicAt: 2 ]" 2)
(check-ev "Eval [ 'abc' basicSize ]" 3)
(check-ev "Eval [ #foo == #foo ifTrue: [1] ifFalse: [0] ]" 1)
(check-ev "Eval [ $a == $a ifTrue: [1] ifFalse: [0] ]" 1)
(check-ev "Eval [ #[7 8 9] basicAt: 3 ]" 9)
(check-ev "Eval [ {1. 2 + 3. 4} basicSize ]" 3)
(check-ev "Eval [ ({1. 2 + 3. 4} basicAt: 2) ]" 5)
(check-ev "Eval [ Object == Object ifTrue: [1] ifFalse: [0] ]" 1)
(check-ev "Eval [ 3 class == SmallInteger ifTrue: [1] ifFalse: [0] ]" 1)
(check-ev "Eval [ undeclared := 6. undeclared + 1 ]" 7)
; retour non local : le ^ d'un vrai bloc termine le do-it
(check-ev "Eval [ [ ^ 8 ] value. 0 ]" 8)
(check-ev "Eval [ 1 < 2 ifTrue: [ [:x | ^ x + 1 ] value: 4 ]. 0 ]" 5)

; erreurs de compilation
(check-eq (strcmp (cg-error-of "Eval [ [ ^ 1 ] value ]") "none") 0)
(check-eq (strcmp (cg-error-of "Eval [ self := 1 ]") "cannot assign to a pseudo-variable") 0)
(check-eq (strcmp (cg-error-of "Eval [ super ]") "super must be a message receiver") 0)
(check-eq (strcmp (cg-error-of "Eval [ 1 ]") "none") 0)
(print 1)
