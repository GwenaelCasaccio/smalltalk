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
          (while (and (< i (vec-len items)) (= load-ok 1) (= st-abort 0))
            (load-item! (vec-get items i))
            (set! i (+ i 1)))))
    (if (!= st-abort 0) (set! load-ok 0))
    load-ok))

(define (st-repl!)
  (set! repl-mode 1)
  (st-eval! "Shell banner")
  (let ((go 1))
    (while go
      (set! st-abort 0)
      (st-eval! "Shell readInput")
      (if (or (= st-abort 1) (not (bytes-obj? st-result)))
          (set! go 0)
          (begin
            (global-define! "_in" st-result)
            (set! st-abort 0)
            (set! st-intr 0)
            (set! st-intr-on 1)
            (set! load-ok (st-eval! (oop-cstr (oop-at (global-find "_in") 1))))
            (set! st-intr-on 0)
            (if (= st-intr 1)
                (begin
                  (repl-color! "33")
                  (put-str "^C Interrupted")
                  (putchar 10)
                  (repl-color! "0")))
            (if (= load-ok 1)
                (begin
                  (global-define! "_" st-result)
                  (set! st-abort 0)
                  (st-eval! "Shell printResult: _"))
                (begin
                  (set! st-abort 0)
                  (st-eval! "Shell failed"))))))))

; bureau plein écran (`st --gui`) : comme le REPL, mais lance directement `Desktop open`
(define (st-gui!)
  (set! repl-mode 1)
  (st-eval! "Desktop open"))
