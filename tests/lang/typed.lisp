; enregistrements à champs typés et tableau d'enregistrements
(struct rec (tag u8) (id i16) (score i32))

(define n 3)
(define recs (malloc (* n (sizeof rec))))

(define (rec-at i) (+ recs (* i (sizeof rec))))

(define i 0)
(while (< i n)
  (set-rec-tag! (rec-at i) (+ 250 (* i 3)))   ; déborde sur 8 bits
  (set-rec-id! (rec-at i) (- (* i 1000) 1000))
  (set-rec-score! (rec-at i) (* i -100000))
  (set! i (+ i 1)))

(print (sizeof rec))
(set! i 0)
(while (< i n)
  (print (rec-tag (rec-at i)))
  (print (rec-id (rec-at i)))
  (print (rec-score (rec-at i)))
  (set! i (+ i 1)))
