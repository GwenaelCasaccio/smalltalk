(define p (malloc 16))
(print (atomic-add! p 1))
(print (atomic-add! (+ p 4) 1))
(print 2)
