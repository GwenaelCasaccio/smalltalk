; tri à bulles en place
(define (bubble-sort a n)
  (let ((swapped 1) (i 0) (tmp 0))
    (while swapped
      (set! swapped 0)
      (set! i 1)
      (while (< i n)
        (if (> (aref a (- i 1)) (aref a i))
            (begin
              (set! tmp (aref a (- i 1)))
              (aset! a (- i 1) (aref a i))
              (aset! a i tmp)
              (set! swapped 1)))
        (set! i (+ i 1))))))

(define (print-array a n)
  (let ((i 0))
    (while (< i n)
      (print (aref a i))
      (set! i (+ i 1)))))

(define data (malloc (* 8 (sizeof i64))))
(aset! data 0 5)
(aset! data 1 2)
(aset! data 2 9)
(aset! data 3 1)
(aset! data 4 5)
(aset! data 5 6)
(aset! data 6 -3)
(aset! data 7 0)

(bubble-sort data 8)
(print-array data 8)
