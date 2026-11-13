; opérations atomiques : une instruction de la VM, jamais coupée par une interruption
(define p (malloc 32))
(store p 5)
(print (atomic-cas p 5 9))        ; 5 (réussi)
(print (load p))                  ; 9
(print (atomic-cas p 5 1))        ; 9 (raté)
(print (load p))                  ; 9
(print (atomic-cas! p 9 2))       ; 1
(print (atomic-cas! p 9 3))       ; 0
(print (load p))                  ; 2
(print (atomic-swap! p 7))        ; 2
(print (atomic-add! p 10))        ; 7
(print (atomic-add! p -20))       ; 17
(print (load p))                  ; -3
(store p 12)
(print (atomic-and! p 10))        ; 12
(print (load p))                  ; 8
(print (atomic-or! p 3))          ; 8
(print (load p))                  ; 11
(print (atomic-xor! p 9))         ; 11
(print (load p))                  ; 2
(print (atomic-inc! p))           ; 2
(print (atomic-dec! p))           ; 3
(print (load p))                  ; 2
; valeur ignorée : compilée pour son effet
(atomic-add! p 5)
(atomic-cas! p 7 70)
(print (load p))                  ; 70
; ordre d'évaluation des arguments
(define order 0)
(define (note! k v) (set! order (+ (* order 10) k)) v)
(atomic-cas! (note! 1 p) (note! 2 70) (note! 3 0))
(print order)                     ; 123
(print (load p))                  ; 0
; dans une fonction (liaison cachée locale), à répétition
(define (try-set! q old new) (if (atomic-cas! q old new) 100 200))
(print (try-set! p 0 4))          ; 100
(print (try-set! p 0 4))          ; 200
; bornes
(store (+ p 8) 9223372036854775807)
(print (atomic-cas (+ p 8) 9223372036854775807 (- 0 9223372036854775807 1)))
(print (load (+ p 8)))
; un handler et la boucle principale incrémentent le même compteur : rien n'est perdu
(define ticks 0)
(define (on-tick n) (atomic-inc! p) (set! ticks (+ ticks 1)))
(set-handler 30 on-tick)
(store p 0)
(set-quantum 97)
(define (count-up n)
  (let ((i 0))
    (sti)
    (while (< i n)
      (atomic-inc! p)
      (set! i (+ i 1)))
    (cli)))
(count-up 5000)
(set-quantum 0)
(print (> ticks 50))              ; 1
(print (= (load p) (+ 5000 ticks)))  ; 1
