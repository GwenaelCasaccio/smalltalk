; interruptions de la VM : handlers, drapeau IF, valeur de retour jetée
(define count 0)
(define (on-irq n)
  (set! count (+ count 1))
  (print n)
  12345)                ; valeur jetée par le retour d'interruption

(set-handler 5 on-irq)
(raise 5)
(print 100)             ; IF = 0 au démarrage : pas encore livrée
(sti)                   ; livrée ici -> 5
(print 200)
(cli)
(raise 7)               ; sans handler : reste en attente
(set-handler 7 on-irq)
(print 300)
(sti)                   ; -> 7
(cli)

; une interruption coupe une boucle au milieu d'une expression
(define (sum-to n)
  (let ((s 0) (i 1))
    (while (<= i n)
      (if (= i 3) (raise 5))
      (sti) (cli)       ; fenêtre d'interruption
      (set! s (+ s i))
      (set! i (+ i 1)))
    s))
(print (+ 1000 (sum-to 5)))

; retrait du handler
(set-handler 5 -1)
(raise 5)
(sti) (cli)
(print count)
