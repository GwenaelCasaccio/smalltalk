; --- Tests Lisp (`lisp --test fichiers`, après le prélude, avant les fichiers).
; Un test est une fonction sans paramètre d'un des fichiers, nommée `test-…` (sa dernière
; définition) ; `test-run!` les appelle dans l'ordre de leur définition. Vérifications : `expect`,
; `expect-eq`, `expect-str` ; un échec affiche la position de la vérification (source, ligne, texte
; de la ligne), les valeurs, et le test continue. Une erreur de la VM arrête tout (pile d'appels de
; la CLI). Les vérifications lisent leur propre cadre (position de l'appel) : jamais inlinées
; (`return`). Toutes les fonctions et globales commencent par `test-` (sauf `expect…`).

(define test-out 0)
; tests passés, tests en échec, vérifications faites
(define test-count 0)
(define test-failures 0)
(define test-checks 0)
; test en cours : nom, échec déjà signalé
(define test-current 0)
(define test-failed 0)

; texte de la ligne `line` (à partir de 1) de la source de rang `file`, sans l'indentation
(define (test-line-into! b file line)
  (let ((f (vec-get dbg-files file)) (t 0) (n 0) (i 0) (l 1) (start 0))
    (set! t (dbg-file-text f))
    (set! n (dbg-file-len f))
    (while (and (< i n) (< l line))
      (if (= (load u8 (+ t i)) 10) (set! l (+ l 1)))
      (set! i (+ i 1)))
    (while (and (< i n) (or (= (load u8 (+ t i)) 32) (= (load u8 (+ t i)) 9))) (set! i (+ i 1)))
    (set! start i)
    (while (and (< i n) (!= (load u8 (+ t i)) 10)) (set! i (+ i 1)))
    (sb-putn! b (+ t start) (- i start))
    b))

; début du rapport d'un échec de la vérification dont le cadre est `fp` : nom du test (au premier
; échec), `  source:ligne: texte`, puis `    ` (le message suit)
(define (test-fail-into! fp)
  (let ((b test-out) (ip (dbg-caller-ip fp)) (e 0) (file 0) (line 0))
    (if (= b 0) (begin (set! b (sb-new)) (set! test-out b)))
    (set-sbuf-len! b 0)
    (if (= test-failed 0)
        (begin
          (set! test-failed 1)
          (sb-puts! b "FAIL ")
          (sb-puts! b (if test-current test-current "(hors d'un test)"))
          (sb-putc! b 10)))
    (sb-puts! b "  ")
    (set! e (dbg-line-entry ip))
    (if (>= e 0)
        (begin
          (set! file (vec-get dbg-lines (+ (* 3 e) 1)))
          (set! line (vec-get dbg-lines (+ (* 3 e) 2)))
          (sb-puts! b (dbg-file-name (vec-get dbg-files file)))
          (sb-putc! b 58)
          (dbg-sb-int! b line)
          (sb-puts! b ": ")
          (test-line-into! b file line))
        (sb-puts! b "(position inconnue)"))
    (sb-puts! b "\n    ")
    b))

(define (test-report! b)
  (sb-putc! b 10)
  (put-str (sb-str b)))

; c vraie (non nulle) ; rend c
(define (expect c)
  (set! test-checks (+ test-checks 1))
  (if (= c 0)
      (let ((b (test-fail-into! (frame-pointer))))
        (sb-puts! b "condition is false")
        (test-report! b)))
  (return c))

; deux entiers égaux ; rend 1 si oui
(define (expect-eq got expected)
  (let ((b 0))
    (set! test-checks (+ test-checks 1))
    (if (!= got expected)
        (begin
          (set! b (test-fail-into! (frame-pointer)))
          (sb-puts! b "got ")
          (dbg-sb-int! b got)
          (sb-puts! b ", expected ")
          (dbg-sb-int! b expected)
          (test-report! b)))
    (return (= got expected))))

(define (test-sb-quoted! b s)
  (if s
      (begin (sb-putc! b 34) (sb-puts! b s) (sb-putc! b 34))
      (sb-puts! b "0"))
  b)

; deux chaînes de même contenu (0 n'est égal qu'à 0) ; rend 1 si oui
(define (expect-str got expected)
  (let ((ok (if (and got expected) (= (strcmp got expected) 0) (= got expected))) (b 0))
    (set! test-checks (+ test-checks 1))
    (if (not ok)
        (begin
          (set! b (test-fail-into! (frame-pointer)))
          (sb-puts! b "got ")
          (test-sb-quoted! b got)
          (sb-puts! b ", expected ")
          (test-sb-quoted! b expected)
          (test-report! b)))
    (return ok)))

; une fonction de test : `test-…`, sans paramètre, d'un fichier du programme (pas du prélude ni
; d'une source interne `<…>`), sa dernière définition
(define (test-function? f)
  (let ((name (dbg-fn-name f)) (src (dbg-file-name (vec-get dbg-files (dbg-fn-file f)))))
    (and (>= (str-len name) 6)
         (= (mem-cmp name "test-" 5) 0)
         (= (vec-len (dbg-fn-params f)) 0)
         (!= (load u8 src) 60)
         (!= (strcmp src "stdlib.lisp") 0)
         (!= (strcmp src "debug.lisp") 0)
         (= (dbg-function-named name) f))))

; lance les tests ; une ligne de bilan : `N tests, M expectations: ok` ou `…: K failed`
(define (test-run!)
  (let ((i 1) (f 0) (b (sb-new)))
    (while (< i (dbg-function-count))
      (set! f (dbg-function i))
      (if (test-function? f)
          (begin
            (set! test-current (dbg-fn-name f))
            (set! test-failed 0)
            (call (dbg-fn-entry f))
            (if test-failed (set! test-failures (+ test-failures 1)) (set! test-count (+ test-count 1)))))
      (set! i (+ i 1)))
    (set! test-current 0)
    (dbg-sb-int! b (+ test-count test-failures))
    (sb-puts! b " tests, ")
    (dbg-sb-int! b test-checks)
    (sb-puts! b " expectations: ")
    (if (= test-failures 0)
        (sb-puts! b "ok")
        (begin (dbg-sb-int! b test-failures) (sb-puts! b " failed")))
    (test-report! b)
    test-failures))
