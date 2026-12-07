; Échecs attendus (tests/lisptest.rs : sortie exacte, code 4)
(define (sq x) (* x x))

(define (test-sq)
  (expect-eq (sq 3) 9)
  (expect-eq (sq -4) 16))

(define (test-strings)
  (expect-str "abc" "abc")
  (expect-str "abc" "abd")
  (expect (= (strlen "") 0)))

(define (helper n) (+ n 1))

(define (test-failing)
  (expect (> (sq 2) 5))
      (expect-eq (helper 1) 3)
  (expect-eq -9223372036854775808 9223372036854775807))

(define (test-not-run x) x)
