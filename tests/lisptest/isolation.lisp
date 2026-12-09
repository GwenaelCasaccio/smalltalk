; Isolation des tests (lisp --test ; tests/lisptest.rs) : chaque test tourne dans une copie de la
; VM ; expect-error attend une erreur de la VM

(define counter 0)
(define shared (xmalloc 8))

; deux tests qui changent la même globale et la même mémoire : chacun part de l'état du programme
(define (test-changes-a-global)
  (set! counter (+ counter 1))
  (store shared 41)
  (expect-eq counter 1))

(define (test-does-not-see-the-previous-test)
  (expect-eq counter 0)
  (expect-eq (load shared) 0)
  (set! counter 10))

(define (divide-by-zero) (/ 1 0))
(define (overflow) (+ 9223372036854775807 (abs 1)))
(define (bad-shift) (<< 1 (+ 64 (abs 0))))
(define (fatal) (trap 2))
(define (deep n) (+ 1 (deep (+ n 1))))
(define (recurse) (deep 0))

(define (test-expect-error)
  (expect-error "division by zero" divide-by-zero)
  (expect-error "arithmetic overflow" overflow)
  (expect-error "invalid shift" bad-shift)
  (expect-error "trap 2" fatal)
  (expect-error "stack overflow" recurse)
  ; la copie de expect-error ne change rien ici
  (expect-eq counter 0))

(define (changes-and-fails) (set! counter 99) (/ counter 0))

(define (test-expect-error-is-isolated)
  (expect-error "division" changes-and-fails)
  (expect-eq counter 0))
