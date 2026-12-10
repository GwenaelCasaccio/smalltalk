; --- Tests Lisp (`lisp --test fichiers`, après le prélude, avant les fichiers).
; Un test est une fonction sans paramètre d'un des fichiers, nommée `test-…` (sa dernière
; définition) ; `test-run!` les appelle dans l'ordre de leur définition, entourés de `test-setup`
; et `test-teardown` de leur source s'il y en a. Vérifications : `expect`, `expect-eq`,
; `expect-ne`, `expect-in`, `expect-str`, `expect-bytes`, `expect-error` ; un échec affiche la
; position de la vérification (source, ligne, texte de la ligne), les valeurs, et le test
; continue. `test-skip` ignore le test. Doublures : `stub!`, `stub-value!`, `spy!` (`spy-count`,
; `spy-arg`), `unstub!`, `unstub-all!`. Les vérifications lisent leur propre cadre (position de
; l'appel) : jamais inlinées (`return`). Les fonctions et globales du lanceur commencent par
; `tr-` (un test peut s'appeler `test-count`) ; seuls `test-run!`, `test-skip`, `test-setup` et
; `test-teardown` sont en `test-` (et `expect…`).
;
; Isolation (défaut) : chaque test tourne dans une copie de la VM (`VM_SPAWN`, comme `fork`) ; ce
; qu'il change (globales, mémoire) ne touche pas les suivants, et une erreur de la VM (dépassement,
; division par zéro, trap, budget d'instructions épuisé) ne fait échouer que lui : le rapport donne
; l'erreur et la pile d'appels de la copie. La copie envoie chaque rapport au parent dès qu'il est
; écrit (messages `R…`), puis ses comptes (`E…`) ; les messages restent lisibles après sa mort.
; Ce qu'un test écrit lui-même (`print`, `putchar`) ne sort pas d'une copie : `--no-isolate` pour
; le voir.

(define tr-out 0)
; tests passés, tests en échec, vérifications faites
(define tr-count 0)
(define tr-failures 0)
(define tr-checks 0)
; test en cours : nom, échec déjà signalé
(define tr-current 0)
(define tr-failed 0)
; 1 : chaque test dans une copie de la VM ; 0 : tous dans cette VM (une erreur arrête tout)
(define tr-isolate 1)
; instructions permises à un test isolé (au-delà : échec « instruction limit exceeded ») ; 0 : sans
; limite
(define tr-budget 2000000000)
; 1 dans la copie qui exécute un test
(define tr-child 0)
; tests ignorés (`test-skip`)
(define tr-skipped 0)
; issue du test en cours (0 passé, 1 vérification en échec, 2 erreur de la VM, 3 ignoré), message
; (erreur, raison de l'ignorer ; 0 sinon) et texte écrit pour lui (rapport JUnit)
(define tr-status 0)
(define tr-message 0)
(define tr-case-text 0)
; seulement les tests dont le nom contient ce texte (`--only` ; 0 : tous)
(define tr-only 0)
; non nul : seulement le test de ce nom exact (VM imbriquée de `Lisp runTests:`)
(define tr-exact 0)
; non nul : une ligne `PASS nom` pour chaque test passé (outils : arbre des tests)
(define tr-verbose 0)
; non nul : rapport JUnit XML fait à la fin dans `tr-junit-text` (`--junit`, écrit par la CLI)
(define tr-junit 0)
(define tr-junit-text 0)
; vérifications en échec hors d'un test (avant le lanceur) : comptées comme des tests en échec
(define tr-outside 0)

; texte de la ligne `line` (à partir de 1) de la source de rang `file`, sans l'indentation
(define (tr-line-into! b file line)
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
(define (tr-begin-report!)
  (let ((b tr-out))
    (if (= b 0) (begin (set! b (sb-new)) (set! tr-out b)))
    (set-sbuf-len! b 0)
    (if (= tr-failed 0)
        (begin
          (set! tr-failed 1)
          (sb-puts! b "FAIL ")
          (sb-puts! b (if tr-current tr-current "(hors d'un test)"))
          (sb-putc! b 10)))
    b))

; début du rapport d'un échec de la vérification dont le cadre est `fp` : nom du test (au premier
; échec), `  source:ligne: texte`, puis `    ` (le message suit)
(define (tr-fail-into! fp)
  (let ((b (tr-begin-report!)) (ip (dbg-caller-ip fp)) (e 0) (file 0) (line 0))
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
          (tr-line-into! b file line))
        (sb-puts! b "(position inconnue)"))
    (sb-puts! b "\n    ")
    b))

; --- copies de la VM (ops `Sys` des VM enfants, src/fs.rs)
(define tr-num 0)
(define (tr-sys-id op id p l)
  (if (= tr-num 0) (set! tr-num (sb-new)))
  (set-sbuf-len! tr-num 0)
  (sb-uint! tr-num id)
  (sys op (sb-str tr-num) (sb-len tr-num) p l))
(define (tr-on-jobs n) 0)
(define tr-jobs-handler 0)
; copie de cette VM (mémoire utilisée, pile), au plus `budget` instructions (0 : sans limite) : son
; numéro dans le parent, 0 dans la copie, < 0 si elle n'a pas pu être faite
(define (tr-spawn! budget)
  (let ((b (sb-new)) (r 0))
    (if (= tr-jobs-handler 0)
        (begin (set! tr-jobs-handler 1) (set-handler 19 tr-on-jobs)))
    (if (> budget 0) (begin (sb-puts! b "limit=") (sb-uint! b budget) (sb-putc! b 32)))
    (sb-uint! b heap-ptr)
    (sb-putc! b 32)
    (sb-uint! b (heap-end))
    (set! r (sys 76 (sb-str b) (sb-len b) 0 0))
    (if (!= r 0) (sb-free! b))
    r))
; attend la fin de la copie `id` : son état (`VMS_HALTED` 4 ou `VMS_FAILED` 8)
(define (tr-wait! id)
  (let ((s (tr-sys-id 79 id 0 0)))
    (while (= (& s 1) 1)
      (idle -1) (sti) (cli)
      (set! s (tr-sys-id 79 id 0 0)))
    s))
; message de mort de la copie `id` (après `tr-wait!`), dans un bloc neuf
(define (tr-failure-text id)
  (let ((n 0) (m 0))
    (tr-sys-id 79 id 0 0)
    (set! n (sys 20 0 0 0 0))
    (set! m (xmalloc (+ n 1)))
    (if (> n 0) (sys 21 m n 0 0))
    m))
; message suivant de la copie `id` dans un bloc neuf (terminé par 0), ou 0
(define (tr-recv id)
  (let ((n (tr-sys-id 78 id 0 0)) (m 0))
    (if (< n 0)
        0
        (begin
          (set! m (xmalloc (+ n 1)))
          (if (> n 0) (sys 21 m n 0 0))
          m))))
(define (tr-send-parent! b) (sys 77 "0" 1 (sb-str b) (sb-len b)))


; écrit `s` (sortie du lanceur) et le garde dans le texte du test en cours (rapport JUnit)
(define (tr-emit! s)
  (put-str s)
  (if tr-case-text (sb-puts! tr-case-text s)))

; un rapport : écrit tout de suite dans une VM qui n'est pas une copie, envoyé au parent sinon
(define (tr-report! b)
  (sb-putc! b 10)
  (if (= tr-status 0) (set! tr-status 1))
  ; hors d'un test (formes du niveau principal, aides qu'elles appellent) : un échec de la suite
  (if (= tr-current 0) (set! tr-outside (+ tr-outside 1)))
  (if tr-child
      (let ((m (sb-new)))
        (sb-putc! m 82)
        (sb-putn! m (sb-str b) (sb-len b))
        (tr-send-parent! m)
        (sb-free! m))
      (tr-emit! (sb-str b))))

; c vraie (non nulle) ; rend c
(define (expect c)
  (set! tr-checks (+ tr-checks 1))
  (if (= c 0)
      (let ((b (tr-fail-into! (frame-pointer))))
        (sb-puts! b "condition is false")
        (tr-report! b)))
  (return c))

; deux entiers égaux ; rend 1 si oui
(define (expect-eq got expected)
  (let ((b 0))
    (set! tr-checks (+ tr-checks 1))
    (if (!= got expected)
        (begin
          (set! b (tr-fail-into! (frame-pointer)))
          (sb-puts! b "got ")
          (dbg-sb-int! b got)
          (sb-puts! b ", expected ")
          (dbg-sb-int! b expected)
          (tr-report! b)))
    (return (= got expected))))

; deux entiers différents ; rend 1 si oui
(define (expect-ne got other)
  (let ((b 0))
    (set! tr-checks (+ tr-checks 1))
    (if (= got other)
        (begin
          (set! b (tr-fail-into! (frame-pointer)))
          (sb-puts! b "got ")
          (dbg-sb-int! b got)
          (sb-puts! b ", expected something else")
          (tr-report! b)))
    (return (!= got other))))

; lo <= v <= hi ; rend 1 si oui
(define (expect-in v lo hi)
  (let ((ok (and (>= v lo) (<= v hi))) (b 0))
    (set! tr-checks (+ tr-checks 1))
    (if (not ok)
        (begin
          (set! b (tr-fail-into! (frame-pointer)))
          (sb-puts! b "got ")
          (dbg-sb-int! b v)
          (sb-puts! b ", expected between ")
          (dbg-sb-int! b lo)
          (sb-puts! b " and ")
          (dbg-sb-int! b hi)
          (tr-report! b)))
    (return ok)))

(define (tr-sb-quoted! b s)
  (if s
      (begin (sb-putc! b 34) (sb-puts! b s) (sb-putc! b 34))
      (sb-puts! b "0"))
  b)

; deux chaînes de même contenu (0 n'est égal qu'à 0) ; rend 1 si oui
(define (expect-str got expected)
  (let ((ok (if (and got expected) (= (strcmp got expected) 0) (= got expected))) (b 0))
    (set! tr-checks (+ tr-checks 1))
    (if (not ok)
        (begin
          (set! b (tr-fail-into! (frame-pointer)))
          (sb-puts! b "got ")
          (tr-sb-quoted! b got)
          (sb-puts! b ", expected ")
          (tr-sb-quoted! b expected)
          (tr-report! b)))
    (return ok)))

; octets lus en hexadécimal, au plus 16 à partir de p (n en tout)
(define (tr-sb-hex! b p n)
  (let ((i 0) (d "0123456789abcdef"))
    (while (and (< i n) (< i 16))
      (if (> i 0) (sb-putc! b 32))
      (sb-putc! b (load u8 (+ d (>> (load u8 (+ p i)) 4))))
      (sb-putc! b (load u8 (+ d (& (load u8 (+ p i)) 15))))
      (set! i (+ i 1)))
    (if (> n 16) (sb-puts! b " …"))
    b))

; n octets égaux aux adresses got et expected ; rend 1 si oui ; un écart donne son décalage et les
; octets des deux côtés à partir de là
(define (expect-bytes got expected n)
  (let ((i 0) (b 0))
    (set! tr-checks (+ tr-checks 1))
    (while (and (< i n) (= (load u8 (+ got i)) (load u8 (+ expected i)))) (set! i (+ i 1)))
    (if (< i n)
        (begin
          (set! b (tr-fail-into! (frame-pointer)))
          (sb-puts! b "bytes differ at offset ")
          (dbg-sb-int! b i)
          (sb-puts! b ": got ")
          (tr-sb-hex! b (+ got i) (- n i))
          (sb-puts! b ", expected ")
          (tr-sb-hex! b (+ expected i) (- n i))
          (tr-report! b)))
    (return (= i n))))

; première ligne d'un message (sans le saut), dans b
(define (tr-first-line-into! b m)
  (let ((i 0))
    (while (and (load u8 (+ m i)) (!= (load u8 (+ m i)) 10)) (set! i (+ i 1)))
    (sb-putn! b m i)
    b))

; l'appel de la fonction sans paramètre `f` (valeur de fonction) arrête la VM par une erreur dont la
; première ligne contient `pattern` (`division by zero`, `arithmetic overflow`, `trap 2`…) ; la
; fonction tourne dans une copie de la VM (même budget qu'un test) ; rend 1 si oui
(define (expect-error pattern f)
  (let ((id 0) (m 0) (line (sb-new)) (ok 0) (b 0))
    (set! tr-checks (+ tr-checks 1))
    (set! id (tr-spawn! tr-budget))
    (if (= id 0)
        (begin
          ; la copie : jamais de retour (la fonction revenue : trap sentinelle)
          (set! tr-child 1)
          (call f)
          (trap 7357)))
    (if (< id 0)
        (sb-puts! line "(copie de la VM impossible)")
        (begin
          (tr-wait! id)
          (set! m (tr-failure-text id))
          (tr-sys-id 80 id 0 0)
          (tr-first-line-into! line m)
          (free m)))
    (sb-putc! line 0)
    (set! ok (and (>= id 0)
                  (!= (strcmp (sb-str line) "trap 7357") 0)
                  (>= (mem-find (sb-str line) (str-len (sb-str line)) pattern (str-len pattern)) 0)))
    (if (not ok)
        (begin
          (set! b (tr-fail-into! (frame-pointer)))
          (if (= (strcmp (sb-str line) "trap 7357") 0)
              (sb-puts! b "no error")
              (begin (sb-puts! b "error ") (tr-sb-quoted! b (sb-str line))))
          (sb-puts! b ", expected an error with ")
          (tr-sb-quoted! b pattern)
          (tr-report! b)))
    (sb-free! line)
    (return ok)))

; le test en cours est ignoré (`SKIP nom: raison`) ; dans une copie, il s'arrête là ; sans
; isolation, il continue (revenir tout de suite : `(test-skip "…")` en dernier, ou dans un `if`)
(define (test-skip reason)
  (if tr-child
      (let ((m (sb-new)))
        (sb-putc! m 83)
        (sb-puts! m reason)
        (tr-send-parent! m)
        (trap 7358))
      (tr-skipped! reason)))

; le test en cours est ignoré (dans le parent) : ligne `SKIP`, raison gardée pour JUnit
(define (tr-skipped! reason)
  (let ((b (sb-new)))
    (if (= tr-status 0) (set! tr-status 3))
    (sb-puts! b "SKIP ")
    (sb-puts! b tr-current)
    (sb-puts! b ": ")
    (sb-puts! b reason)
    (sb-putc! b 10)
    (tr-emit! (sb-str b))
    (set! tr-message (strdup reason))
    (sb-free! b)))

; source d'une fonction (rang dans dbg-files)
(define (tr-fn-source f) (dbg-file-name (vec-get dbg-files (dbg-fn-file f))))

; une fonction de test : `test-…`, sans paramètre, d'un fichier du programme (pas du prélude ni
; d'une source interne `<…>`), sa dernière définition ; ni `test-setup` ni `test-teardown`
(define (tr-function? f)
  (let ((name (dbg-fn-name f)) (src (tr-fn-source f)))
    (and (>= (str-len name) 6)
         (= (mem-cmp name "test-" 5) 0)
         (= (vec-len (dbg-fn-params f)) 0)
         (!= (load u8 src) 60)
         (!= (strcmp src "stdlib.lisp") 0)
         (!= (strcmp src "debug.lisp") 0)
         (!= (strcmp name "test-setup") 0)
         (!= (strcmp name "test-teardown") 0)
         (= (dbg-function-named name) f))))

; la dernière fonction sans paramètre nommée `name` de la même source que `f`, ou 0
(define (tr-hook-for f name)
  (let ((i 1) (g 0) (found 0))
    (while (< i (dbg-function-count))
      (set! g (dbg-function i))
      (if (and (= (dbg-fn-file g) (dbg-fn-file f))
               (= (vec-len (dbg-fn-params g)) 0)
               (= (strcmp (dbg-fn-name g) name) 0))
          (set! found g))
      (set! i (+ i 1)))
    found))

; le test `f`, entouré de `test-setup` et `test-teardown` de sa source s'il y en a
(define (tr-call! f)
  (let ((setup (tr-hook-for f "test-setup")) (teardown (tr-hook-for f "test-teardown")))
    (if setup (call (dbg-fn-entry setup)))
    (call (dbg-fn-entry f))
    (if teardown (call (dbg-fn-entry teardown)))
    ; sans isolation, les doublures du test ne restent pas pour les suivants
    (if (= tr-child 0) (unstub-all!))
    0))

; lignes de la pile d'une copie morte (`  #n nom+k …`) jusqu'au premier cadre du lanceur (source
; `<lisp-test>`, exclu : ils ne disent rien) ; puis le texte qui suit la pile (fin de ce que la
; copie a écrit)
(define (tr-failure-into! b m)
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
(define (tr-run-isolated! f)
  (let ((id (tr-spawn! tr-budget)) (s 0) (m 0) (b 0) (skipped 0))
    (cond
      ((= id 0)
       (set! tr-child 1)
       (set! tr-checks 0)
       (tr-call! f)
       (let ((e (sb-new)))
         (sb-putc! e 69)
         (dbg-sb-int! e tr-checks)
         (sb-putc! e 32)
         (dbg-sb-int! e tr-failed)
         (tr-send-parent! e))
       1)
      ((< id 0)
       (set! b (tr-begin-report!))
       (sb-puts! b "  (copie de la VM impossible)")
       (tr-report! b)
       0)
      (else
       (set! s (tr-wait! id))
       (set! m (tr-recv id))
       (while m
         (cond
           ; un rapport (l'en-tête `FAIL nom` est dedans, au premier)
           ((= (load u8 m) 82)
            (set! tr-failed 1)
            (if (= tr-status 0) (set! tr-status 1))
            (tr-emit! (+ m 1)))
           ((= (load u8 m) 83)
            (set! skipped 1)
            (tr-skipped! (+ m 1)))
           (else
            (let ((p (+ m 1)) (k 0))
              (while (and (>= (load u8 p) 48) (<= (load u8 p) 57))
                (set! k (+ (* k 10) (- (load u8 p) 48)))
                (set! p (+ p 1)))
              (set! tr-checks (+ tr-checks k)))))
         (free m)
         (set! m (tr-recv id)))
       (if (and (= (& s 8) 8) (= skipped 0))
           (let ((t (tr-failure-text id)) (l (sb-new)))
             (set! b (tr-begin-report!))
             (tr-failure-into! b t)
             (tr-emit! (sb-str b))
             (set! tr-status 2)
             (sb-puts! l "runtime error: ")
             (tr-first-line-into! l t)
             (sb-putc! l 0)
             (set! tr-message (strdup (sb-str l)))
             (sb-free! l)
             (free t)))
       (tr-sys-id 80 id 0 0)
       0))))

; --- doublures : une fonction remplacée (`stub!`, `stub-value!`) ou espionnée (`spy!`) est
; recompilée à l'exécution (`dbg-eval-at`, même source et même ligne), et ses dépendants
; (fonctions qui l'avaient inlinée) avec elle : tous les appels passent par la doublure. Dans une
; copie (tests isolés), elle disparaît avec la copie ; sans isolation, le lanceur rend les sources
; d'origine après chaque test (`unstub-all!`). Une fonction a au plus une doublure à la fois.
(struct tr-double name source file line count calls)
(define tr-doubles 0)
; les doublures dans l'ordre de création (retirées ou non)
(define tr-double-list 0)
; toujours 0 : `(if tr-never (return 0))` rend une doublure non inlinable (son cadre est le sien)
(define tr-never 0)

(define (tr-double-of name)
  (if (= tr-doubles 0) (begin (set! tr-doubles (hash-new 1)) (set! tr-double-list (vec-new))))
  (if (hash-has tr-doubles name) (hash-get tr-doubles name) 0))

; la doublure de `name` (créée : source d'origine gardée), ou 0 si la fonction est inconnue ou n'a
; pas de source
(define (tr-double-for name)
  (let ((f (dbg-function-named name)) (d (tr-double-of name)))
    (if (and (= d 0) f (> (dbg-fn-line f) 0))
        (begin
          (set! d (xmalloc (sizeof tr-double)))
          (set-tr-double-name! d (strdup name))
          (set-tr-double-source! d (strdup (sb-str (dbg-source-into! (sb-new) f))))
          (set-tr-double-file! d (dbg-file-name (vec-get dbg-files (dbg-fn-file f))))
          (set-tr-double-line! d (dbg-fn-line f))
          (set-tr-double-calls! d (vec-new))
          (hash-put! tr-doubles (tr-double-name d) d)
          (vec-push! tr-double-list d)))
    d))

; `(define (name a0 … an-1)` : la signature d'une doublure de `f`
(define (tr-signature-into! b name f)
  (let ((i 0))
    (sb-puts! b "(define (")
    (sb-puts! b name)
    (while (< i (vec-len (dbg-fn-params f)))
      (sb-puts! b " a")
      (dbg-sb-int! b i)
      (set! i (+ i 1)))
    (sb-puts! b ") (if tr-never (return 0)) ")
    b))

; compile la source `src` de la doublure `d` ; 1, ou rapport d'échec à la position de l'appel `fp`
(define (tr-double-compile! d src fp)
  (dbg-eval-at (tr-double-file d) (tr-double-line d) src)
  (if dbg-eval-ok
      1
      (let ((b (tr-fail-into! fp)))
        (sb-puts! b "double refused: ")
        (sb-puts! b dbg-compile-message)
        (tr-report! b)
        0)))

(define (tr-unknown-function! fp name)
  (let ((b (tr-fail-into! fp)))
    (sb-puts! b "no function ")
    (tr-sb-quoted! b name)
    (sb-puts! b " with a source")
    (tr-report! b)
    0))

; la fonction `name` appelle à la place `replacement` (nom d'une fonction de même arité) ; 1 si oui
(define (stub! name replacement)
  (let ((f (dbg-function-named name)) (d (tr-double-for name)) (b 0) (i 0) (r 0))
    (if (= d 0) (return (tr-unknown-function! (frame-pointer) name)))
    (set! b (tr-signature-into! (sb-new) name f))
    (sb-putc! b 40)
    (sb-puts! b replacement)
    (while (< i (vec-len (dbg-fn-params f)))
      (sb-puts! b " a")
      (dbg-sb-int! b i)
      (set! i (+ i 1)))
    (sb-puts! b "))")
    (set! r (tr-double-compile! d (sb-str b) (frame-pointer)))
    (sb-free! b)
    (return r)))

; la fonction `name` rend toujours `v` (ses arguments ignorés) ; 1 si oui
(define (stub-value! name v)
  (let ((f (dbg-function-named name)) (d (tr-double-for name)) (b 0) (r 0))
    (if (= d 0) (return (tr-unknown-function! (frame-pointer) name)))
    (set! b (tr-signature-into! (sb-new) name f))
    (dbg-sb-int! b v)
    (sb-putc! b 41)
    (set! r (tr-double-compile! d (sb-str b) (frame-pointer)))
    (sb-free! b)
    (return r)))

; crochet d'un espion : un appel de plus, ses arguments (copie de [fp - 3 - n, fp - 3)) gardés
(define tr-in-spy 0)
(define (tr-spy-hit! d fp)
  (if (= tr-in-spy 0)
      (let ((f (dbg-function-named (tr-double-name d))) (n 0) (args 0) (i 0))
        (set! tr-in-spy 1)
        (set! n (vec-len (dbg-fn-params f)))
        (set! args (xmalloc (* 8 (+ n 1))))
        (store args n)
        (while (< i n)
          (store (+ args (* 8 (+ i 1))) (load (* 8 (+ (- fp (+ 3 n)) i))))
          (set! i (+ i 1)))
        (vec-push! (tr-double-calls d) args)
        (set-tr-double-count! d (+ (tr-double-count d) 1))
        (set! tr-in-spy 0)))
  0)

; la fonction `name` garde son comportement ; ses appels sont comptés et leurs arguments gardés
; (`spy-count`, `spy-arg`) ; 1 si oui
(define (spy! name)
  (let ((d (tr-double-for name)) (src 0) (cut 0) (b 0) (r 0))
    (if (= d 0) (return (tr-unknown-function! (frame-pointer) name)))
    (set-tr-double-count! d 0)
    (set-tr-double-calls! d (vec-new))
    ; l'appel au crochet juste après la signature
    (set! src (tr-double-source d))
    (set! cut (+ (mem-find src (strlen src) ")" 1) 1))
    (set! b (sb-new))
    (sb-putn! b src cut)
    (sb-puts! b " (tr-spy-hit! ")
    (dbg-sb-int! b d)
    (sb-puts! b " (frame-pointer)) (if tr-never (return 0))")
    (sb-puts! b (+ src cut))
    (set! r (tr-double-compile! d (sb-str b) (frame-pointer)))
    (sb-free! b)
    (return r)))

; appels comptés par l'espion de `name` depuis `spy!`, ou -1 s'il n'y en a pas
(define (spy-count name)
  (let ((d (tr-double-of name)))
    (if d (tr-double-count d) -1)))

; argument `i` (à partir de 0) de l'appel `k` (à partir de 0 ; -1 : le dernier) espionné de `name` ;
; 0 s'il n'y en a pas
(define (spy-arg name k i)
  (let ((d (tr-double-of name)) (calls 0) (args 0))
    (if (= d 0) (return 0))
    (set! calls (tr-double-calls d))
    (if (< k 0) (set! k (+ (vec-len calls) k)))
    (if (or (< k 0) (>= k (vec-len calls))) (return 0))
    (set! args (vec-get calls k))
    (if (or (< i 0) (>= i (load args))) 0 (load (+ args (* 8 (+ i 1)))))))

; la source d'origine de `name` recompilée ; 1, ou 0 si elle n'avait pas de doublure
(define (unstub! name)
  (let ((d (tr-double-of name)))
    (if d
        (begin
          (dbg-eval-at (tr-double-file d) (tr-double-line d) (tr-double-source d))
          (hash-remove! tr-doubles name)
          dbg-eval-ok)
        0)))

; toutes les doublures retirées ; leur nombre
(define (unstub-all!)
  (let ((i 0) (n 0) (d 0))
    (if tr-double-list
        (while (< i (vec-len tr-double-list))
          (set! d (vec-get tr-double-list i))
          (if (= (tr-double-of (tr-double-name d)) d)
              (begin (unstub! (tr-double-name d)) (set! n (+ n 1))))
          (set! i (+ i 1))))
    n))

; --- résultats (rapport JUnit) : un bloc par test [nom source statut message texte microsecondes]
(define tr-results 0)
(define (tr-record! f micros)
  (let ((r (xmalloc 48)))
    (if (= tr-results 0) (set! tr-results (vec-new)))
    (store r (dbg-fn-name f))
    (store (+ r 8) (tr-fn-source f))
    (store (+ r 16) tr-status)
    (store (+ r 24) tr-message)
    (sb-putc! tr-case-text 0)
    (store (+ r 32) (strdup (sb-str tr-case-text)))
    (store (+ r 40) micros)
    (vec-push! tr-results r)))

; texte échappé pour XML (attribut ou contenu)
(define (tr-xml! b s)
  (let ((i 0) (c 0))
    (while (load u8 (+ s i))
      (set! c (load u8 (+ s i)))
      (cond
        ((= c 38) (sb-puts! b "&amp;"))
        ((= c 60) (sb-puts! b "&lt;"))
        ((= c 62) (sb-puts! b "&gt;"))
        ((= c 34) (sb-puts! b "&quot;"))
        ((and (< c 32) (!= c 10) (!= c 9)) (sb-putc! b 32))
        (else (sb-putc! b c)))
      (set! i (+ i 1)))
    b))

; microsecondes en secondes (`0.001234`)
(define (tr-sb-seconds! b us)
  (let ((frac (mod us 1000000)) (d 100000))
    (dbg-sb-int! b (/ us 1000000))
    (sb-putc! b 46)
    (while (> d 0)
      (sb-putc! b (+ 48 (mod (/ frac d) 10)))
      (set! d (/ d 10)))
    b))

(define (tr-count-status from to status)
  (let ((i from) (n 0))
    (while (< i to)
      (if (= (load (+ (vec-get tr-results i) 16)) status) (set! n (+ n 1)))
      (set! i (+ i 1)))
    n))

(define (tr-sum-micros from to)
  (let ((i from) (n 0))
    (while (< i to) (set! n (+ n (load (+ (vec-get tr-results i) 40)))) (set! i (+ i 1)))
    n))

; rapport JUnit XML dans un bloc neuf : une suite par source, comme `st --test --junit`
(define (tr-junit-xml)
  (let ((b (sb-new)) (n (if tr-results (vec-len tr-results) 0)) (i 0) (j 0) (r 0) (status 0) (tag 0))
    (sb-puts! b "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<testsuites tests=\"")
    (dbg-sb-int! b n)
    (sb-puts! b "\" failures=\"") (dbg-sb-int! b (tr-count-status 0 n 1))
    (sb-puts! b "\" errors=\"") (dbg-sb-int! b (tr-count-status 0 n 2))
    (sb-puts! b "\" skipped=\"") (dbg-sb-int! b (tr-count-status 0 n 3))
    (sb-puts! b "\" time=\"") (tr-sb-seconds! b (tr-sum-micros 0 n))
    (sb-puts! b "\">\n")
    (while (< i n)
      ; les tests de la même source se suivent
      (set! j i)
      (while (and (< j n) (= (strcmp (load (+ (vec-get tr-results j) 8)) (load (+ (vec-get tr-results i) 8))) 0))
        (set! j (+ j 1)))
      (sb-puts! b "  <testsuite name=\"") (tr-xml! b (load (+ (vec-get tr-results i) 8)))
      (sb-puts! b "\" tests=\"") (dbg-sb-int! b (- j i))
      (sb-puts! b "\" failures=\"") (dbg-sb-int! b (tr-count-status i j 1))
      (sb-puts! b "\" errors=\"") (dbg-sb-int! b (tr-count-status i j 2))
      (sb-puts! b "\" skipped=\"") (dbg-sb-int! b (tr-count-status i j 3))
      (sb-puts! b "\" time=\"") (tr-sb-seconds! b (tr-sum-micros i j))
      (sb-puts! b "\">\n")
      (while (< i j)
        (set! r (vec-get tr-results i))
        (set! status (load (+ r 16)))
        (sb-puts! b "    <testcase classname=\"") (tr-xml! b (load (+ r 8)))
        (sb-puts! b "\" name=\"") (tr-xml! b (load r))
        (sb-puts! b "\" time=\"") (tr-sb-seconds! b (load (+ r 40)))
        (if (= status 0)
            (sb-puts! b "\"/>\n")
            (begin
              (sb-puts! b "\">\n")
              (if (= status 3)
                  (begin
                    (sb-puts! b "      <skipped message=\"")
                    (tr-xml! b (if (load (+ r 24)) (load (+ r 24)) ""))
                    (sb-puts! b "\"/>\n"))
                  (begin
                    (set! tag (if (= status 1) "failure" "error"))
                    (sb-puts! b "      <") (sb-puts! b tag)
                    (sb-puts! b " message=\"")
                    (tr-xml! b (if (load (+ r 24)) (load (+ r 24)) "expectation failed"))
                    (sb-puts! b "\">")
                    (tr-xml! b (load (+ r 32)))
                    (sb-puts! b "</") (sb-puts! b tag) (sb-puts! b ">\n")))
              (sb-puts! b "    </testcase>\n")))
        (set! i (+ i 1)))
      (sb-puts! b "  </testsuite>\n"))
    (sb-puts! b "</testsuites>\n")
    (sb-putc! b 0)
    (sb-str b)))

; le nom du test contient `tr-only` (tous si 0)
; --- propriétés (étape 6b) : une propriété est une fonction d'un argument qui rend non nul si elle
; tient. `expect-property` la vérifie sur `tr-cases` valeurs tirées d'un générateur, des plus petites
; aux plus grandes ; la graine (`tr-seed`, `--seed`) est mêlée au nom du test : chaque test a sa
; suite de valeurs, la même à chaque lancement. Le premier contre-exemple est réduit : tant qu'une
; valeur plus simple (plus près de 0 ou de la borne, vecteur ou chaîne plus courts, éléments plus
; simples) met encore la propriété en défaut, elle le remplace. Une erreur de la VM dans la
; propriété fait échouer le test comme ailleurs (sans réduction).
(struct tr-gen kind lo hi elem)
(define tr-seed 1)
(define tr-cases 100)
(define tr-rand 0)
; évaluations au plus pendant une réduction
(define tr-shrink-max 2000)

(define (tr-gen-new kind lo hi elem)
  (let ((g (xmalloc (sizeof tr-gen))))
    (set-tr-gen-kind! g kind)
    (set-tr-gen-lo! g lo)
    (set-tr-gen-hi! g hi)
    (set-tr-gen-elem! g elem)
    g))

; entiers de [lo, hi] (les bornes, et 0 s'il en est, plus souvent)
(define (gen-int lo hi) (tr-gen-new 1 lo hi 0))
; vecteurs (vec) de 0 à `max` valeurs tirées de `elem`
(define (gen-vec elem max) (tr-gen-new 2 0 max elem))
; chaînes de 0 à `max` lettres minuscules
(define (gen-string max) (tr-gen-new 3 0 max 0))

; générateur pseudo-aléatoire (congruence linéaire, 31 bits : pas de dépassement)
(define (tr-rand31!)
  (set! tr-rand (& (+ (* tr-rand 1103515245) 12345) 2147483647))
  tr-rand)
(define (tr-rand64!)
  (| (<< (tr-rand31!) 33) (| (<< (tr-rand31!) 2) (& (tr-rand31!) 3))))
(define (tr-rand-seed! name)
  (set! tr-rand (& (+ (& tr-seed 2147483647) (mem-hash name (str-len name))) 2147483647)))

; entier de [lo, hi] ; un intervalle plus large que i64 se tire par rejet
(define (tr-rand-in lo hi)
  (let ((d (-? hi lo -1)) (span 0) (v 0))
    (set! span (if (< d 0) -1 (+? d 1 -1)))
    (if (< span 0)
        (begin
          (set! v (tr-rand64!))
          (while (or (< v lo) (> v hi)) (set! v (tr-rand64!)))
          v)
        (+ lo (mod (>>> (tr-rand64!) 1) span)))))

; cible de la réduction d'un entier : 0 s'il est dans l'intervalle, sinon la borne la plus proche
(define (tr-int-target g)
  (cond ((> (tr-gen-lo g) 0) (tr-gen-lo g))
        ((< (tr-gen-hi g) 0) (tr-gen-hi g))
        (else 0)))

; valeur de `g` pour la taille `size` (1 à 100 : longueurs au plus max * size / 100)
(define (tr-gen-value g size)
  (let ((k (tr-gen-kind g)) (n 0) (r 0))
    (cond
      ((= k 1)
       (set! r (mod (tr-rand31!) 8))
       (cond ((= r 0) (tr-gen-lo g))
             ((= r 1) (tr-gen-hi g))
             ((= r 2) (tr-int-target g))
             (else (tr-rand-in (tr-gen-lo g) (tr-gen-hi g)))))
      ((= k 2)
       (set! r (rvec-new))
       (set! n (tr-rand-in 0 (/ (* (tr-gen-hi g) size) 100)))
       (dotimes (_i n) (vec-push! r (tr-gen-value (tr-gen-elem g) size)))
       r)
      (else
       (set! n (tr-rand-in 0 (/ (* (tr-gen-hi g) size) 100)))
       (set! r (ralloc (+ n 1)))
       (dotimes (i n) (store u8 (+ r i) (+ 97 (tr-rand-in 0 25))))
       (store u8 (+ r n) 0)
       r))))

; copie de `v` (dans l'arène ouverte)
(define (tr-copy-value g v)
  (let ((k (tr-gen-kind g)) (r 0) (n 0))
    (cond ((= k 1) v)
          ((= k 2)
           (set! r (rvec-new))
           (dotimes (i (vec-len v)) (vec-push! r (tr-copy-value (tr-gen-elem g) (vec-get v i))))
           r)
          (else
           (set! n (str-len v))
           (set! r (ralloc (+ n 1)))
           (mem-copy! r v (+ n 1))
           r))))

; --- réduction : candidats plus simples qu'une valeur (vec de valeurs, les plus simples d'abord)
(define (tr-int-candidates! out g v)
  (let ((t (tr-int-target g)) (d 0) (k 0))
    (if (!= v t)
        (begin
          (vec-push! out t)
          ; vers la cible de d/2, d/4… jusqu'à un pas (recherche dichotomique de la plus petite
          ; valeur en défaut) ; un écart qui dépasse i64 : la moitié de chaque côté
          (set! d (-? v t 0))
          (set! k (if (= d 0) (- (/ v 2) (/ t 2)) (/ d 2)))
          (while (!= k 0)
            (vec-push! out (- v k))
            (set! k (/ k 2)))
          (if (> v t) (vec-push! out (- v 1)) (vec-push! out (+ v 1)))))
    out))

; copie des éléments [a, b) de `v`, sans l'élément `skip` (-1 : aucun), `i` remplacé par `x`
(define (tr-vec-copy v a b skip i x)
  (let ((r (rvec-new)) (j a))
    (while (< j b)
      (if (!= j skip) (vec-push! r (if (= j i) x (vec-get v j))))
      (set! j (+ j 1)))
    r))

(define (tr-vec-candidates! out g v)
  (let ((n (vec-len v)) (sub 0) (j 0) (k 0))
    (if (> n 0) (vec-push! out (rvec-new)))
    (if (> n 1)
        (begin
          (vec-push! out (tr-vec-copy v 0 (/ n 2) -1 -1 0))
          (vec-push! out (tr-vec-copy v (/ n 2) n -1 -1 0))))
    (while (< j (min n 32))
      (vec-push! out (tr-vec-copy v 0 n j -1 0))
      (set! j (+ j 1)))
    (set! j 0)
    (while (< j (min n 16))
      (set! sub (tr-candidates (tr-gen-elem g) (vec-get v j)))
      (set! k 0)
      (while (< k (min (vec-len sub) 4))
        (vec-push! out (tr-vec-copy v 0 n -1 j (vec-get sub k)))
        (set! k (+ k 1)))
      (set! j (+ j 1)))
    out))

; chaîne `s` de longueur n, sans l'octet `skip`, octet `i` remplacé par `c`, de [a, b)
(define (tr-str-copy s a b skip i c)
  (let ((r (ralloc (+ (- b a) 1))) (j a) (n 0))
    (while (< j b)
      (if (!= j skip)
          (begin
            (store u8 (+ r n) (if (= j i) c (load u8 (+ s j))))
            (set! n (+ n 1))))
      (set! j (+ j 1)))
    (store u8 (+ r n) 0)
    r))

(define (tr-str-candidates! out s)
  (let ((n (str-len s)) (j 0) (c 0))
    (if (> n 0) (vec-push! out (tr-str-copy s 0 0 -1 -1 0)))
    (if (> n 1)
        (begin
          (vec-push! out (tr-str-copy s 0 (/ n 2) -1 -1 0))
          (vec-push! out (tr-str-copy s (/ n 2) n -1 -1 0))))
    (while (< j (min n 32))
      (vec-push! out (tr-str-copy s 0 n j -1 0))
      (set! j (+ j 1)))
    (set! j 0)
    (while (< j (min n 16))
      (set! c (load u8 (+ s j)))
      (if (> c 97) (vec-push! out (tr-str-copy s 0 n -1 j 97)))
      (set! j (+ j 1)))
    out))

(define (tr-candidates g v)
  (let ((out (rvec-new)) (k (tr-gen-kind g)))
    (cond ((= k 1) (tr-int-candidates! out g v))
          ((= k 2) (tr-vec-candidates! out g v))
          (else (tr-str-candidates! out v)))))

; texte d'une valeur : entier, [a b c], "chaîne"
(define (tr-value-into! b g v)
  (let ((k (tr-gen-kind g)) (j 0))
    (cond ((= k 1) (dbg-sb-int! b v))
          ((= k 2)
           (sb-putc! b 91)
           (while (< j (vec-len v))
             (if (> j 0) (sb-putc! b 32))
             (tr-value-into! b (tr-gen-elem g) (vec-get v j))
             (set! j (+ j 1)))
           (sb-putc! b 93))
          (else (tr-sb-quoted! b v)))
    b))

; `prop` tient pour `tr-cases` valeurs de `g` ; rend 1 si oui. Sinon : le plus petit contre-exemple
; trouvé, le numéro du cas, les pas de réduction et la graine
; Les valeurs tirées vivent dans une arène, le temps de leur cas (une propriété ne doit pas en
; garder une) : une arène par cas, rendue s'il passe ; pendant la réduction, une par tour, dont seul
; le contre-exemple retenu est copié dans celle du cas.
(define (expect-property g prop)
  (let ((i 0) (bad 0) (found 0) (cands 0) (j 0) (steps 0) (evals 0) (more 1) (b 0) (v 0)
        (outer 0) (case-r 0) (round 0) (keep 0))
    (set! tr-checks (+ tr-checks 1))
    (if (= tr-rand 0) (tr-rand-seed! (if tr-current tr-current "(hors d'un test)")))
    (set! outer cur-region)
    (while (and (= found 0) (< i tr-cases))
      (region-enter!)
      (set! v (tr-gen-value g (+ 1 (/ (* i 100) tr-cases))))
      (if (= (call prop v) 0)
          (begin (set! found 1) (set! bad v))
          (region-leave! outer))
      (set! i (+ i 1)))
    (if found
        (begin
          (set! case-r cur-region)
          (while (and more (< evals tr-shrink-max))
            (set! more 0)
            (region-enter!)
            (set! round cur-region)
            (set! cands (tr-candidates g bad))
            (set! j 0)
            (while (and (= more 0) (< j (vec-len cands)) (< evals tr-shrink-max))
              (set! evals (+ evals 1))
              (if (= (call prop (vec-get cands j)) 0)
                  (begin
                    ; copié dans l'arène du cas avant de rendre celle du tour
                    (set! cur-region case-r)
                    (set! keep (tr-copy-value g (vec-get cands j)))
                    (set! cur-region round)
                    (set! bad keep)
                    (set! steps (+ steps 1))
                    (set! more 1)))
              (set! j (+ j 1)))
            (region-leave! case-r))
          (set! b (tr-fail-into! (frame-pointer)))
          (sb-puts! b "falsified by ")
          (tr-value-into! b g bad)
          (sb-puts! b " (case ")
          (dbg-sb-int! b i)
          (sb-puts! b " of ")
          (dbg-sb-int! b tr-cases)
          (sb-puts! b ", ")
          (dbg-sb-int! b steps)
          (sb-puts! b " shrinks, seed ")
          (dbg-sb-int! b tr-seed)
          (sb-putc! b 41)
          (tr-report! b)
          (region-leave! outer)))
    (return (= found 0))))

(define (tr-selected? name)
  (and (or (= tr-exact 0) (= (strcmp name tr-exact) 0))
       (or (= tr-only 0)
           (>= (mem-find name (str-len name) tr-only (str-len tr-only)) 0))))

; lance les tests ; une ligne de bilan : `N tests, M expectations: ok` ou `…: K failed`, puis
; `, S skipped` s'il y en a ; dans une copie qui a fait son test, rend -1 sans bilan ; `tr-junit`
; non nul : le rapport JUnit dans `tr-junit-text`
(define (test-run!)
  (let ((i 1) (f 0) (b (sb-new)) (stop 0) (t0 0))
    (set! tr-case-text (sb-new))
    (while (and (= stop 0) (< i (dbg-function-count)))
      (set! f (dbg-function i))
      (if (and (tr-function? f) (tr-selected? (dbg-fn-name f)))
          (begin
            (set! tr-current (dbg-fn-name f))
            (set! tr-rand 0)
            (set! tr-failed 0)
            (set! tr-status 0)
            (set! tr-message 0)
            (set-sbuf-len! tr-case-text 0)
            (set! t0 (clock))
            (if tr-isolate
                (set! stop (tr-run-isolated! f))
                (tr-call! f))
            (if (= stop 0)
                (begin
                  (cond
                    ((= tr-status 3) (set! tr-skipped (+ tr-skipped 1)))
                    ((> tr-status 0) (set! tr-failures (+ tr-failures 1)))
                    (else
                      (set! tr-count (+ tr-count 1))
                      (if tr-verbose (begin (put-str "PASS ") (put-str (dbg-fn-name f)) (putchar 10)))))
                  (if tr-junit (tr-record! f (- (clock) t0)))))))
      (set! i (+ i 1)))
    (if stop
        -1
        (begin
          (set! tr-current 0)
          (set! tr-failures (+ tr-failures tr-outside))
          (dbg-sb-int! b (+ tr-count (+ tr-failures tr-skipped)))
          (sb-puts! b " tests, ")
          (dbg-sb-int! b tr-checks)
          (sb-puts! b " expectations: ")
          (if (= tr-failures 0)
              (sb-puts! b "ok")
              (begin (dbg-sb-int! b tr-failures) (sb-puts! b " failed")))
          (if (> tr-skipped 0)
              (begin (sb-puts! b ", ") (dbg-sb-int! b tr-skipped) (sb-puts! b " skipped")))
          (sb-putc! b 10)
          (put-str (sb-str b))
          (if tr-junit (set! tr-junit-text (tr-junit-xml)))
          tr-failures))))
