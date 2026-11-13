(define p (malloc 8))
(store p 9223372036854775807)
(print (atomic-add! p 1))
