; tranches de temps : `(set-quantum n)` lève le vecteur 30 toutes les n instructions
(define ticks 0)
(define (on-tick n) (set! ticks (+ ticks 1)))
(set-handler 30 on-tick)
(set-quantum 1000)
(define (work n)
  (let ((s 0) (i 0))
    (while (< i n)
      (sti) (cli)                 ; fenêtre d'interruption
      (set! s (+ s i))
      (set! i (+ i 1)))
    s))
(print (work 10000))
(print (> ticks 10))              ; des tranches ont été livrées
(set-quantum 0)
(define before ticks)
(work 10000)
(print (= ticks before))          ; plus aucune
; horloge et attente : 3000 µs écoulées, raison 0 (délai)
(define t0 (clock))
(print (idle 3000))
(print (>= (- (clock) t0) 3000))
