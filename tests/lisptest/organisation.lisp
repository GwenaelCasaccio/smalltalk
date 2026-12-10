; Organisation des suites (lisp --test ; tests/lisptest.rs) : test-setup et test-teardown de la
; source autour de chaque test, test-skip, vérifications expect-ne, expect-in, expect-bytes

(define table 0)
(define torn-down 0)

; avant chaque test de ce fichier
(define (test-setup)
  (set! table (vec-new))
  (vec-push! table 10)
  (vec-push! table 20))

; après chaque test de ce fichier (dans sa copie : le suivant ne le voit pas)
(define (test-teardown)
  (set! torn-down (+ torn-down 1)))

(define (test-setup-runs-before-each-test)
  (expect-eq (vec-len table) 2)
  (vec-push! table 30)
  (expect-eq torn-down 0))

(define (test-setup-gives-a-fresh-state)
  (expect-eq (vec-len table) 2)
  (expect-eq torn-down 0))

(define (test-skipped-in-the-middle)
  (expect 1)
  (test-skip "pas ici")
  ; jamais atteint : la copie s'arrête au test-skip
  (expect 0))

(define (test-more-expectations)
  (expect-ne (vec-get table 0) (vec-get table 1))
  (expect-in (vec-get table 1) 20 20)
  (expect-in -9223372036854775808 -9223372036854775808 9223372036854775807)
  (let ((a (strdup "abcdef")) (b (strdup "abcdef")))
    (expect-bytes a b 7)
    (expect-ne a b)))
