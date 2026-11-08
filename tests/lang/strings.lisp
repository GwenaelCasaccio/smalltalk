(print-str "Hi")
(print (strlen "hello world"))
(print (strcmp "abc" "abc"))
(print (< (strcmp "a" "b") 0))

(define (upper c)
  (if (and (>= c #\a) (<= c #\z)) (- c 32) c))

(define (print-upper s)
  (let ((i 0))
    (while (aref u8 s i)
      (print (upper (aref u8 s i)))
      (set! i (+ i 1)))))

(print-upper "aZ!")
