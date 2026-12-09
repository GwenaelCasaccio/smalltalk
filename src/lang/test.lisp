; --- Tests Lisp (`lisp --test fichiers`, après le prélude, avant les fichiers).
; Un test est une fonction sans paramètre d'un des fichiers, nommée `test-…` (sa dernière
; définition) ; `test-run!` les appelle dans l'ordre de leur définition. Vérifications : `expect`,
; `expect-eq`, `expect-str`, `expect-error` ; un échec affiche la position de la vérification
; (source, ligne, texte de la ligne), les valeurs, et le test continue. Les vérifications lisent
; leur propre cadre (position de l'appel) : jamais inlinées (`return`). Toutes les fonctions et
; globales commencent par `test-` (sauf `expect…`).
;
; Isolation (défaut) : chaque test tourne dans une copie de la VM (`VM_SPAWN`, comme `fork`) ; ce
; qu'il change (globales, mémoire) ne touche pas les suivants, et une erreur de la VM (dépassement,
; division par zéro, trap, budget d'instructions épuisé) ne fait échouer que lui : le rapport donne
; l'erreur et la pile d'appels de la copie. La copie envoie chaque rapport au parent dès qu'il est
; écrit (messages `R…`), puis ses comptes (`E…`) ; les messages restent lisibles après sa mort.
; Ce qu'un test écrit lui-même (`print`, `putchar`) ne sort pas d'une copie : `--no-isolate` pour
; le voir.

(define test-out 0)
; tests passés, tests en échec, vérifications faites
(define test-count 0)
(define test-failures 0)
(define test-checks 0)
; test en cours : nom, échec déjà signalé
(define test-current 0)
(define test-failed 0)
; 1 : chaque test dans une copie de la VM ; 0 : tous dans cette VM (une erreur arrête tout)
(define test-isolate 1)
; instructions permises à un test isolé (au-delà : échec « instruction limit exceeded ») ; 0 : sans
; limite
(define test-budget 2000000000)
; 1 dans la copie qui exécute un test
(define test-child 0)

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

; tampon du rapport, vidé ; au premier échec du test, `FAIL nom` en tête
(define (test-begin-report!)
  (let ((b test-out))
    (if (= b 0) (begin (set! b (sb-new)) (set! test-out b)))
    (set-sbuf-len! b 0)
    (if (= test-failed 0)
        (begin
          (set! test-failed 1)
          (sb-puts! b "FAIL ")
          (sb-puts! b (if test-current test-current "(hors d'un test)"))
          (sb-putc! b 10)))
    b))

; début du rapport d'un échec de la vérification dont le cadre est `fp` : nom du test (au premier
; échec), `  source:ligne: texte`, puis `    ` (le message suit)
(define (test-fail-into! fp)
  (let ((b (test-begin-report!)) (ip (dbg-caller-ip fp)) (e 0) (file 0) (line 0))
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

; --- copies de la VM (ops `Sys` des VM enfants, src/fs.rs)
(define test-num 0)
(define (test-sys-id op id p l)
  (if (= test-num 0) (set! test-num (sb-new)))
  (set-sbuf-len! test-num 0)
  (sb-uint! test-num id)
  (sys op (sb-str test-num) (sb-len test-num) p l))
(define (test-on-jobs n) 0)
(define test-jobs-handler 0)
; copie de cette VM (mémoire utilisée, pile), au plus `budget` instructions (0 : sans limite) : son
; numéro dans le parent, 0 dans la copie, < 0 si elle n'a pas pu être faite
(define (test-spawn! budget)
  (let ((b (sb-new)) (r 0))
    (if (= test-jobs-handler 0)
        (begin (set! test-jobs-handler 1) (set-handler 19 test-on-jobs)))
    (if (> budget 0) (begin (sb-puts! b "limit=") (sb-uint! b budget) (sb-putc! b 32)))
    (sb-uint! b heap-ptr)
    (sb-putc! b 32)
    (sb-uint! b (heap-end))
    (set! r (sys 76 (sb-str b) (sb-len b) 0 0))
    (if (!= r 0) (sb-free! b))
    r))
; attend la fin de la copie `id` : son état (`VMS_HALTED` 4 ou `VMS_FAILED` 8)
(define (test-wait! id)
  (let ((s (test-sys-id 79 id 0 0)))
    (while (= (& s 1) 1)
      (idle -1) (sti) (cli)
      (set! s (test-sys-id 79 id 0 0)))
    s))
; message de mort de la copie `id` (après `test-wait!`), dans un bloc neuf
(define (test-failure-text id)
  (let ((n 0) (m 0))
    (test-sys-id 79 id 0 0)
    (set! n (sys 20 0 0 0 0))
    (set! m (xmalloc (+ n 1)))
    (if (> n 0) (sys 21 m n 0 0))
    m))
; message suivant de la copie `id` dans un bloc neuf (terminé par 0), ou 0
(define (test-recv id)
  (let ((n (test-sys-id 78 id 0 0)) (m 0))
    (if (< n 0)
        0
        (begin
          (set! m (xmalloc (+ n 1)))
          (if (> n 0) (sys 21 m n 0 0))
          m))))
(define (test-send-parent! b) (sys 77 "0" 1 (sb-str b) (sb-len b)))

; un rapport : écrit tout de suite dans une VM qui n'est pas une copie, envoyé au parent sinon
(define (test-report! b)
  (sb-putc! b 10)
  (if test-child
      (let ((m (sb-new)))
        (sb-putc! m 82)
        (sb-putn! m (sb-str b) (sb-len b))
        (test-send-parent! m)
        (sb-free! m))
      (put-str (sb-str b))))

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

; première ligne d'un message (sans le saut), dans b
(define (test-first-line-into! b m)
  (let ((i 0))
    (while (and (load u8 (+ m i)) (!= (load u8 (+ m i)) 10)) (set! i (+ i 1)))
    (sb-putn! b m i)
    b))

; l'appel de la fonction sans paramètre `f` (valeur de fonction) arrête la VM par une erreur dont la
; première ligne contient `pattern` (`division by zero`, `arithmetic overflow`, `trap 2`…) ; la
; fonction tourne dans une copie de la VM (même budget qu'un test) ; rend 1 si oui
(define (expect-error pattern f)
  (let ((id 0) (m 0) (line (sb-new)) (ok 0) (b 0))
    (set! test-checks (+ test-checks 1))
    (set! id (test-spawn! test-budget))
    (if (= id 0)
        (begin
          ; la copie : jamais de retour (la fonction revenue : trap sentinelle)
          (set! test-child 1)
          (call f)
          (trap 7357)))
    (if (< id 0)
        (sb-puts! line "(copie de la VM impossible)")
        (begin
          (test-wait! id)
          (set! m (test-failure-text id))
          (test-sys-id 80 id 0 0)
          (test-first-line-into! line m)
          (free m)))
    (sb-putc! line 0)
    (set! ok (and (>= id 0)
                  (!= (strcmp (sb-str line) "trap 7357") 0)
                  (>= (mem-find (sb-str line) (str-len (sb-str line)) pattern (str-len pattern)) 0)))
    (if (not ok)
        (begin
          (set! b (test-fail-into! (frame-pointer)))
          (if (= (strcmp (sb-str line) "trap 7357") 0)
              (sb-puts! b "no error")
              (begin (sb-puts! b "error ") (test-sb-quoted! b (sb-str line))))
          (sb-puts! b ", expected an error with ")
          (test-sb-quoted! b pattern)
          (test-report! b)))
    (sb-free! line)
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

; lignes de la pile d'une copie morte (`  #n nom+k …`) jusqu'au premier cadre du lanceur (source
; `<lisp-test>`, exclu : ils ne disent rien) ; puis le texte qui suit la pile (fin de ce que la
; copie a écrit)
(define (test-failure-into! b m)
  (let ((p m) (q 0) (in-test 1) (stack 1))
    ; première ligne : l'erreur
    (sb-puts! b "  runtime error: ")
    (while (and (load u8 p) (!= (load u8 p) 10)) (sb-putc! b (load u8 p)) (set! p (+ p 1)))
    (sb-putc! b 10)
    (while (load u8 p)
      (set! p (+ p 1))
      (set! q p)
      (while (and (load u8 q) (!= (load u8 q) 10)) (set! q (+ q 1)))
      (if (and stack (> (- q p) 3) (= (load u8 p) 32) (= (load u8 (+ p 1)) 32)
               (or (= (load u8 (+ p 2)) 35) (= (load u8 (+ p 2)) 226)))
          (begin
            (if (>= (mem-find p (- q p) "(<lisp-test>:" 13) 0) (set! in-test 0))
            (if in-test (begin (sb-puts! b "  ") (sb-putn! b p (- q p)) (sb-putc! b 10))))
          (if (> q p)
              (begin
                (set! stack 0)
                (sb-puts! b "    ")
                (sb-putn! b p (- q p))
                (sb-putc! b 10))))
      (set! p q))
    b))

; le test `f` dans une copie de la VM ; dans la copie, rend 1 (le lanceur s'arrête alors)
(define (test-run-isolated! f)
  (let ((id (test-spawn! test-budget)) (s 0) (m 0) (b 0))
    (cond
      ((= id 0)
       (set! test-child 1)
       (set! test-checks 0)
       (call (dbg-fn-entry f))
       (let ((e (sb-new)))
         (sb-putc! e 69)
         (dbg-sb-int! e test-checks)
         (sb-putc! e 32)
         (dbg-sb-int! e test-failed)
         (test-send-parent! e))
       1)
      ((< id 0)
       (set! b (test-begin-report!))
       (sb-puts! b "  (copie de la VM impossible)")
       (test-report! b)
       0)
      (else
       (set! s (test-wait! id))
       (set! m (test-recv id))
       (while m
         (if (= (load u8 m) 82)
             (put-str (+ m 1))
             (let ((p (+ m 1)) (k 0))
               (while (and (>= (load u8 p) 48) (<= (load u8 p) 57))
                 (set! k (+ (* k 10) (- (load u8 p) 48)))
                 (set! p (+ p 1)))
               (set! test-checks (+ test-checks k))
               (if (= (load u8 (+ p 1)) 49) (set! test-failed 1))))
         ; un rapport déjà reçu : l'en-tête `FAIL nom` est écrit
         (if (= (load u8 m) 82) (set! test-failed 1))
         (free m)
         (set! m (test-recv id)))
       (if (= (& s 8) 8)
           (let ((t (test-failure-text id)))
             (set! b (test-begin-report!))
             (test-failure-into! b t)
             (put-str (sb-str b))
             (free t)))
       (test-sys-id 80 id 0 0)
       0))))

; lance les tests ; une ligne de bilan : `N tests, M expectations: ok` ou `…: K failed` ; dans une
; copie qui a fait son test, rend -1 sans bilan
(define (test-run!)
  (let ((i 1) (f 0) (b (sb-new)) (stop 0))
    (while (and (= stop 0) (< i (dbg-function-count)))
      (set! f (dbg-function i))
      (if (test-function? f)
          (begin
            (set! test-current (dbg-fn-name f))
            (set! test-failed 0)
            (if test-isolate
                (set! stop (test-run-isolated! f))
                (call (dbg-fn-entry f)))
            (if (= stop 0)
                (if test-failed (set! test-failures (+ test-failures 1)) (set! test-count (+ test-count 1))))))
      (set! i (+ i 1)))
    (if stop
        -1
        (begin
          (set! test-current 0)
          (dbg-sb-int! b (+ test-count test-failures))
          (sb-puts! b " tests, ")
          (dbg-sb-int! b test-checks)
          (sb-puts! b " expectations: ")
          (if (= test-failures 0)
              (sb-puts! b "ok")
              (begin (dbg-sb-int! b test-failures) (sb-puts! b " failed")))
          (sb-putc! b 10)
          (put-str (sb-str b))
          test-failures))))
