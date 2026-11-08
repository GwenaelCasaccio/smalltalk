; crible d'Ératosthène sur un tableau d'octets alloué dans le tas
(define n 50)
(define flags (malloc (+ n 1))) ; 0 = premier possible

(define i 2)
(while (<= i n)
  (if (not (aref u8 flags i))
      (begin
        (print i)
        (let ((j (* i i)))
          (while (<= j n)
            (aset! u8 flags j 1)
            (set! j (+ j i))))))
  (set! i (+ i 1)))
