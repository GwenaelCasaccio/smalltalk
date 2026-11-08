; liste chaînée avec une structure
(struct node value next)

(define (push head v)
  (let ((n (malloc (sizeof node))))
    (set-node-value! n v)
    (set-node-next! n head)
    n))

(define (sum l)
  (if l
      (+ (node-value l) (sum (node-next l)))
      0))

(define (reverse l)
  (let ((prev 0) (next 0))
    (while l
      (set! next (node-next l))
      (set-node-next! l prev)
      (set! prev l)
      (set! l next))
    prev))

(define (print-list l)
  (while l
    (print (node-value l))
    (set! l (node-next l))))

(define lst (push (push (push 0 1) 2) 3))
(print (sum lst))
(print-list lst)
(print-list (reverse lst))
