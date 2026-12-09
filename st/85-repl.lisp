; Boucle REPL : lit une entrée via `Shell readInput`, l'évalue, affiche le résultat via
; `Shell printResult:`. Les erreurs (compilation ou exécution) sont signalées puis la boucle continue.
; Les variables non déclarées sont des globales, donc persistantes d'une entrée à l'autre.

; avec le compilateur Smalltalk : StLoader class>>evaluate: rend #(réussi valeur)
(define (st-eval! src)
  (if (= st-compiler 1) (st-eval-by-smalltalk! src) (st-eval-lisp! src)))

(define (st-eval-by-smalltalk! src)
  (set! st-result st-nil)
  (let ((r (st-send1 (oop-at (global-find "StLoader") 1) (st-symbol "evaluate:") (st-string src))))
    (if (and (= st-abort 0) (ptr? r) (= (oop-class r) cls-array) (= (oop-size r) 2))
        (begin
          (set! st-result (oop-at r 1))
          (if (= (oop-at r 0) st-true) 1 0))
        0)))

; arbres et tampons de la compilation dans une arène, rendue à la fin (stdlib : region-enter!)
(define (st-eval-lisp! src)
  (let ((r (region-enter!)) (v 0))
    (set! v (st-eval-lisp-in! src))
    (region-leave! r)
    v))

(define (st-eval-lisp-in! src)
  (set! load-ok 1)
  (set! st-result st-nil)
  (let ((items (parse-program src)))
    (if (= items 0)
        (load-error! pe-line pe-msg)
        (let ((i 0))
          (while (and (< i (vec-len items)) (= load-ok 1) (= st-abort 0) (not st-quit))
            (load-item! (vec-get items i))
            (if (and (= load-ok 1) (= (node-kind (vec-get items i)) n-class))
                (st-log-class-item! (vec-get items i)))
            (set! i (+ i 1)))))
    (if (!= st-abort 0) (set! load-ok 0))
    load-ok))

; classe tapée en session interactive (syntaxe GNU) : journalisée (ChangeLog, si actif) —
; définition pour `subclass:`, puis chacune de ses méthodes
; (ChangeLog et la classe sont relus avant chaque envoi : un envoi peut déclencher un GC)
(define (st-log-class-item! it)
  (let ((kind (node-d it)) (items (node-c it)) (i 0))
    (if (!= (find-class (node-b it)) 0)
        (begin
          (if (= kind 0)
              (st-send1 (oop-at (global-find "ChangeLog") 1) (st-symbol "logDefinition:") (find-class (node-b it))))
          (while (< i (vec-len items))
            (let ((m (vec-get items i)))
              (if (and (= (node-kind m) n-method) (!= (node-g m) 0))
                  (let ((src (st-string (node-g m))))
                    (st-send2 (oop-at (global-find "ChangeLog") 1) (st-symbol "logSource:in:") src
                              (if (or (= kind 2) (= (node-f m) 1))
                                  (oop-class (find-class (node-b it)))
                                  (find-class (node-b it)))))))
            (set! i (+ i 1)))))))

; rejoue le journal des changements (journalisation coupée), puis l'active
(define (st-replay-changes!)
  (st-eval! "ChangeLog enabled: false. ChangeLog startupText")
  (if (bytes-obj? st-result)
      (let ((text (oop-cstr st-result)))
        (if (= (st-eval! text) 0)
            (begin
              (st-puts "(journal des changements : erreur au rechargement)")
              (st-putc 10)))))
  (set! st-abort 0)
  (st-eval! "ChangeLog enabled: true. EvalHistory enabled: true. ClassHistoryStore enabled: true"))

;  ligne qui finit par & (blancs ignorés) : à évaluer en arrière-plan
(define (bg-line? s)
  (let ((n (strlen s)))
    (while (and (> n 0) (or (= (load u8 (+ s (- n 1))) 32) (= (load u8 (+ s (- n 1))) 10)))
      (set! n (- n 1)))
    (and (> n 1) (= (load u8 (+ s (- n 1))) 38) (not (= (load u8 (+ s (- n 2))) 38)))))

(define (st-repl!)
  (set! repl-mode 1)
  (st-replay-changes!)
  (st-eval! "Smalltalk enableInterrupts. LowSpaceWatcher start")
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
         ; une ligne finie par & : en arrière-plan (bloc), le prompt revient tout de suite
         (if (bg-line? (oop-cstr (oop-at (global-find "_in") 1)))
             (begin (st-eval! "Shell runInBackground: _in") (set! load-ok 2))
             (set! load-ok (st-eval! (oop-cstr (oop-at (global-find "_in") 1)))))
         (st-irq-key! 0)
         ; une évaluation abandonnée (erreur, ^C) peut avoir laissé un handler masqué
         (st-irq-unmask!)
         (cond
           (st-quit (set! go 0))
           ((= load-ok 2) (set! st-abort 0))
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
  (st-replay-changes!)
  (st-eval! "Smalltalk enableInterrupts. LowSpaceWatcher start")
  (st-eval! "Desktop open"))
