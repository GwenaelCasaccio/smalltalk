; fonctions passées en valeur
(define (map! f a n)
  (let ((i 0))
    (while (< i n)
      (aset! a i (call f (aref a i)))
      (set! i (+ i 1)))))

(define (print-array a n)
  (let ((i 0))
    (while (< i n)
      (print (aref a i))
      (set! i (+ i 1)))))

(define (square x) (* x x))
(define (negate x) (- x))

(define a (malloc (* 4 (sizeof i64))))
(aset! a 0 1)
(aset! a 1 2)
(aset! a 2 3)
(aset! a 3 4)

(map! square a 4)
(print-array a 4)
(map! negate a 4)
(print-array a 4)
