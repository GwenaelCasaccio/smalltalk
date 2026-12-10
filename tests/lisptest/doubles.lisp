; Doublures (lisp --test ; tests/lisptest.rs) : stub!, stub-value!, spy! ; une doublure disparaît
; avec la copie du test

(define (price n) (* n 3))
; `price` est inlinée ici : la doublure recompile aussi `total`
(define (total a b) (+ (price a) (price b)))
(define (discount n) (- n 1))
(define (square x) (* x x))
(define (sum-squares n)
  (let ((s 0) (i 0))
    (while (< i n) (set! s (+ s (square i))) (set! i (+ i 1)))
    s))

; chaud avant les tests (JIT) : les copies partagent le cache du JIT
(define warm 0)
(dotimes (k 2000) (set! warm (sum-squares 50)))

(define (test-stub-replaces-and-reaches-inlined-callers)
  (expect-eq (total 2 3) 15)
  (expect (stub! "price" "discount"))
  (expect-eq (price 10) 9)
  (expect-eq (total 2 3) 3))

(define (test-the-next-test-sees-the-original)
  (expect-eq (price 10) 30)
  (expect-eq (total 2 3) 15)
  (expect-eq (sum-squares 50) 40425))

(define (test-stub-value)
  (expect (stub-value! "square" -7))
  (expect-eq (sum-squares 3) -21)
  (expect-eq (square 9223372036854775807) -7))

(define (test-stub-a-hot-function-then-unstub)
  (expect (stub-value! "square" 1))
  (expect-eq (sum-squares 50) 50)
  (expect (unstub! "square"))
  (expect-eq (sum-squares 50) 40425)
  (expect-eq (unstub! "square") 0))

(define (test-spy)
  (expect-eq (spy-count "square") -1)
  (expect (spy! "square"))
  (expect-eq (sum-squares 4) 14)
  (expect-eq (spy-count "square") 4)
  (expect-eq (spy-arg "square" 0 0) 0)
  (expect-eq (spy-arg "square" 2 0) 2)
  (expect-eq (spy-arg "square" -1 0) 3)
  (expect-eq (spy-arg "square" 4 0) 0)
  (expect-eq (spy-arg "square" 0 1) 0)
  (expect-eq (unstub-all!) 1)
  (expect-eq (spy-count "square") -1))

(define (no-memory) (stub-value! "malloc" 0) (xmalloc 16))

(define (test-a-stub-reaches-the-prelude)
  ; malloc sans mémoire : xmalloc fait trap 2
  (expect-error "trap 2" no-memory))
