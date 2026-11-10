; Boucle REPL : lit une entrée via `Shell readInput`, l'évalue, affiche le résultat via
; `Shell printResult:`. Les erreurs (compilation ou exécution) sont signalées puis la boucle continue.
; Les variables non déclarées sont des globales, donc persistantes d'une entrée à l'autre.

(define (st-eval! src)
  (set! load-ok 1)
  (set! st-result st-nil)
  (let ((items (parse-program src)))
    (if (= items 0)
        (load-error! pe-line pe-msg)
        (let ((i 0))
          (while (and (< i (vec-len items)) (= load-ok 1) (= st-abort 0) (not st-quit))
            (load-item! (vec-get items i))
            (set! i (+ i 1)))))
    (if (!= st-abort 0) (set! load-ok 0))
    load-ok))

(define (st-repl!)
  (set! repl-mode 1)
  (st-eval! "Smalltalk enableInterrupts")
  (st-eval! "Shell banner")
  (let ((go 1))
    (while (and go (not st-quit))
      (sched-reset-main!)
      (set! st-abort 0)
      (set! st-interrupted 0)
      (st-eval! "Shell readInput")
      (st-irq-unmask!)
      (cond
        (st-quit (set! go 0))
        ; signal (SIGINT…) pendant la saisie : on relit
        ((and (= st-abort 1) st-interrupted) 0)
        ((or (= st-abort 1) (not (bytes-obj? st-result))) (set! go 0))
        (else
         (global-define! "_in" st-result)
         (set! st-abort 0)
         ; Ctrl-C lève SIGINT pendant l'évaluation seulement (au prompt, c'est une touche)
         (st-irq-key! ctrl-c-key)
         (set! load-ok (st-eval! (oop-cstr (oop-at (global-find "_in") 1))))
         (st-irq-key! 0)
         ; une évaluation abandonnée (erreur, ^C) peut avoir laissé un handler masqué
         (st-irq-unmask!)
         (cond
           (st-quit (set! go 0))
           ((= load-ok 1)
            (global-define! "_" st-result)
            (set! st-abort 0)
            (st-eval! "Shell printResult: _"))
           (else
            (set! st-abort 0)
            (st-eval! "Shell failed"))))))))

; bureau plein écran (`st --gui`) : comme le REPL, mais lance directement `Desktop open`
(define (st-gui!)
  (set! repl-mode 1)
  (st-eval! "Smalltalk enableInterrupts")
  (st-eval! "Desktop open"))
