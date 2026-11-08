(define (gcd a b)
  (if (= b 0) a (gcd b (mod a b))))

(print (gcd 48 18))
(print (gcd 17 5))
(print (gcd 0 9))
