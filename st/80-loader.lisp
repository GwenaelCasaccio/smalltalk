; Chargeur de sources Smalltalk : exécute les éléments de premier niveau (instructions, `Eval [ ]`,
; définitions de classes à la GNU). Les classes sont retrouvées par leur nom après chaque exécution
; (le GC peut déplacer les objets) ; ne jamais garder un objet dans une variable Lisp à travers une
; exécution.

(define load-ok 1)
; tampon où vont les messages d'erreur du chargeur (0 : sortie directe, st-puts)
(define load-capture 0)

(define (load-error! line msg)
  (if load-capture
      (begin
        (sb-puts! load-capture "error line ")
        (sb-int! load-capture line)
        (sb-puts! load-capture ": ")
        (sb-puts! load-capture msg)
        (sb-putc! load-capture 10))
      (load-error-out! line msg))
  (set! load-ok 0))

(define (load-error-out! line msg)
  (repl-color! "31")
  (st-puts "error line ")
  (put-int line)
  (st-puts ": ")
  (st-puts msg)
  (st-putc 10)
  (repl-color! "0")
  (set! load-ok 0))

; la classe nommée `name`, ou 0
(define (find-class name)
  (let ((a (global-find name)))
    (if a
        (let ((v (oop-at a 1)))
          (if (and (ptr? v) (= (oop-class (oop-class v)) cls-metaclass)) v 0))
        0)))

(define (class-define! name super)
  (let ((c (make-class name super (class-fmt super) (class-fixed super))))
    (let ((n (class-fixed super)) (sv (oop-at super cls-ivars)) (arr 0) (i 0))
      (set! arr (array-new n))
      (while (< i (min n (oop-size sv)))
        (oop-at-put! arr i (oop-at sv i))
        (set! i (+ i 1)))
      (oop-at-put! c cls-ivars (frozen-table arr))
      c)))

; ajoute des variables d'instance (vecteur de noms C)
; ajoute les noms de `all` que la classe n'a pas encore ; 0 (rien n'est changé) si elle en ajouterait
; à une métaclasse (son unique instance, la classe, ne serait pas agrandie) ou à une classe dont la
; forme est fixée par le runtime (shape-fixed?, 22-verify), sinon 1
(define (class-add-ivars! c all)
  (let ((names (vec-new)) (i 0))
    (while (< i (vec-len all))
      (if (< (ivar-named (oop-at c cls-ivars) (vec-get all i)) 0) (vec-push! names (vec-get all i)))
      (set! i (+ i 1)))
    (cond ((= (vec-len names) 0) 1)
          ((or (= (oop-class c) cls-metaclass) (shape-fixed? c)) 0)
          ((not (class-used? c)) (class-add-ivars-new! c names) 1)
          ; des sous-classes : leurs variables se décaleraient (Deployer) ; des instances : migrées
          ((or (class-some-subclass c) (!= (class-fmt c) fmt-ptr)) 0)
          (else (class-grow! c names)))))

; ajoute les variables `names` à la fin de la forme de c et migre ses instances (reshape!) ; 1, ou
; 0 si la mémoire manque
(define (class-grow! c0 names)
  (let ((n (vec-len names)) (fixed (class-fixed c0)) (ri (vec-len st-roots)))
    ; une collecte peut déplacer la classe : relue depuis les racines
    (root-add! c0)
    (gc-ensure! (+ 4096 (* 16 (+ fixed n)) (* 64 n)))
    (let ((c (root-get ri)))
     (set-vec-len! st-roots ri)
     (let ((old (oop-at c cls-ivars)) (arr (array-new (+ fixed n))) (map (array-new (+ fixed n))) (sp (array-new 4)) (specs (array-new 1))
          (i 0))
      (while (< i (+ fixed n))
        (oop-at-put! arr i (if (< i fixed) (oop-at old i) (st-symbol (vec-get names (- i fixed)))))
        (oop-at-put! map i (st-int (if (< i fixed) i -1)))
        (set! i (+ i 1)))
      (oop-at-put! sp 0 c)
      (oop-at-put! sp 1 arr)
      (oop-at-put! sp 2 map)
      (oop-at-put! sp 3 st-nil)
      (oop-at-put! specs 0 sp)
      (if (< (reshape! specs) 0) 0 1)))))

(define (class-add-ivars-new! c names)
  (let ((old (oop-at c cls-ivars)) (n (vec-len names)) (fixed (class-fixed c)) (i 0))
    (let ((arr (array-new (+ fixed n))))
      (while (< i (oop-size old))
        (oop-at-put! arr i (oop-at old i))
        (set! i (+ i 1)))
      (set! i 0)
      (while (< i n)
        (oop-at-put! arr (+ fixed i) (st-symbol (vec-get names i)))
        (set! i (+ i 1)))
      (oop-at-put! c cls-ivars (frozen-table arr))
      (oop-at-put! c cls-fixed (st-int (+ fixed n))))))

; indice de la variable d'instance `name` dans le tableau `arr`, ou -1
(define (ivar-named arr name)
  (let ((i 0) (found -1))
    (while (< i (oop-size arr))
      (if (st-str= (oop-at arr i) name) (set! found i))
      (set! i (+ i 1)))
    found))

; Association de la variable de classe `name` définie par `c` elle-même, ou 0
(define (class-cvar-own c name)
  (let ((d (oop-at c cls-cvars)) (i 0) (found 0))
    (while (and (!= d st-nil) (< i (oop-size d)))
      (if (st-str= (oop-at (oop-at d i) 0) name) (set! found (oop-at d i)))
      (set! i (+ i 1)))
    found))

(define (class-add-cvar! c name)
  (let ((a (class-cvar-own c name)))
    (if a
        a
        (let ((old (oop-at c cls-cvars)) (n 0) (i 0))
          (if (!= old st-nil) (set! n (oop-size old)))
          (let ((arr (array-new (+ n 1))) (na (st-assoc (st-symbol name) st-nil)))
            (while (< i n)
              (oop-at-put! arr i (oop-at old i))
              (set! i (+ i 1)))
            (oop-at-put! arr n na)
            (oop-at-put! c cls-cvars (frozen-table arr))
            na)))))

; exécute des instructions et garde la valeur de la dernière dans `st-result`
; idem, le texte entre les crochets de l'Eval (g : son texte, ou 0) gardé en source de la méthode
; #doit, comme le chargeur Smalltalk (StLoader>>bodyTextOf:)
(define (run-doit-source! temps stmts g)
  (let ((m (compile-doit! temps stmts)))
    (if (= m 0)
        (load-error! cg-err-line cg-msg)
        (begin
          (if g (oop-at-put! m m-source (eval-body-string g)))
          (set! st-result (st-run-method m st-nil))))))

; texte entre le premier [ et le dernier ] de g (chaîne C), en String ; nil sans crochets
(define (eval-body-string g)
  (let ((n (str-len g)) (i 0) (j 0))
    (while (and (< i n) (!= (aref u8 g i) 91)) (set! i (+ i 1)))
    (set! j (- n 1))
    (while (and (> j i) (!= (aref u8 g j) 93)) (set! j (- j 1)))
    (if (>= i j)
        st-nil
        (let ((o (oop-alloc cls-string fmt-bytes (- j i 1))))
          (memcpy (+ o 24) (+ g i 1) (- j i 1))
          o))))

(define (run-doit! temps stmts)
  (let ((m (compile-doit! temps stmts)))
    (if (= m 0)
        (load-error! cg-err-line cg-msg)
        (set! st-result (st-run-method m st-nil)))))

(define (load-method! cname item class-side)
  (let ((c (find-class cname)))
    (let ((target (if class-side (oop-class c) c)))
      (if (= (compile-method! target item) 0)
          (load-error! cg-err-line cg-msg)))))

(define (load-cvar! cname item)
  (let ((c (find-class cname)))
    (class-add-cvar! c (node-a item))
    (let ((stmts (vec-new)))
      (vec-push! stmts (node-b item))
      (run-doit! (vec-new) stmts)
      (let ((c2 (find-class cname)))
        (oop-at-put! (class-cvar-own c2 (node-a item)) 1 st-result)))))

; --- catégories (82-categories.st) : chaque classe définie ou étendue par le chargeur est notée
; (nom, catégorie du pragma `<category: '…'>` d'une définition ou 0, unité = fichier du noyau en
; cours de chargement ou 0) ; SystemOrganizer les reprend (prim 299, 47-reflect.lisp)
(define cat-loaded 0)
(define load-unit 0)
(define (cat-note! name cat unit)
  (if (or cat unit)
      (begin
        (if (= cat-loaded 0) (set! cat-loaded (vec-new)))
        (vec-push! cat-loaded name)
        (vec-push! cat-loaded (if cat (strdup cat) 0))
        (vec-push! cat-loaded unit))))

; définition d'un composite (Composite subclass: X [ … ], texte gardé par le parser) : passée à
; Composite class>>defineFromSource: (83-composite.st), qui rend nil ou le message d'erreur
(define (composite-def? n)
  (and (= (node-d n) 0) (= (node-a n) s-composite) (!= (node-g n) 0) (global-find "Composite")))
(define (load-composite! n)
  (let ((r (st-send1 (oop-at (global-find "Composite") 1) (st-symbol "defineFromSource:") (st-string (node-g n)))))
    (if (bytes-obj? r) (load-error! (node-line n) (oop-cstr r)))))

(define (load-class! n)
  (if (composite-def? n) (load-composite! n) (load-class-plain! n)))

(define (load-class-plain! n)
  (let ((name (node-b n)) (kind (node-d n)) (c 0))
    (if (= kind 0)
        (let ((super (find-class (node-a n))))
          (if (= super 0)
              (load-error! (node-line n) "unknown superclass")
              (begin
                (set! c (find-class name))
                (if (or (= c 0) (!= (class-super c) super))
                    (set! c (class-define! name super))))))
        (begin
          (set! c (find-class name))
          (if (= c 0) (load-error! (node-line n) "unknown class"))))
    (if (!= c 0) (cat-note! name (if (= kind 0) (node-e n) 0) load-unit))
    (if (!= c 0)
        (let ((items (node-c n)) (i 0))
          ; variables d'instance d'abord, puis le reste dans l'ordre
          (while (< i (vec-len items))
            (let ((it (vec-get items i)))
              (if (= (node-kind it) n-ivars)
                  (if (= kind 2)
                      (load-error! (node-line it) "class-side instance variables are not supported")
                      (if (not (class-add-ivars! (find-class name) (node-a it)))
                          (load-error! (node-line it) "cannot add instance variables: shape fixed by the runtime")))))
            (set! i (+ i 1)))
          (set! i 0)
          (while (< i (vec-len items))
            (let ((it (vec-get items i)))
              (cond ((= (node-kind it) n-method) (load-method! name it (or (= kind 2) (= (node-f it) 1))))
                    ((= (node-kind it) n-cvar) (load-cvar! name it))))
            (set! i (+ i 1)))))))

(define (load-item! it)
  (let ((k (node-kind it)))
    (cond
      ((= k n-doit)
       (let ((stmts (vec-new)))
         (vec-push! stmts (node-a it))
         (run-doit! (vec-new) stmts)))
      ((= k n-eval) (run-doit-source! (node-a it) (node-b it) (node-g it)))
      ((= k n-class) (load-class! it)))))

; charge un texte source ; renvoie 1 si tout s'est bien passé ; avec le compilateur Smalltalk
; (st-compiler, hors d'un monde), par StLoader class>>load:
(define (st-load! src)
  (if (= st-compiler 1)
      (st-load-by-smalltalk! src)
      (st-load-lisp! src)))

(define (st-load-by-smalltalk! src)
  (let ((r (st-send1 (oop-at (global-find "StLoader") 1) (st-symbol "load:") (st-string src))))
    (if (or st-quit (and (= r st-true) (= st-abort 0))) 1 0)))

; arbres et tampons de la compilation dans une arène, rendue à la fin (stdlib : region-enter!)
(define (st-load-lisp! src)
  (let ((r (region-enter!)) (ok 0))
    (set! ok (st-load-lisp-in! src))
    (region-leave! r)
    ok))

(define (st-load-lisp-in! src)
  (set! load-ok 1)
  (let ((items (parse-program src)))
    (if (= items 0)
        (load-error! pe-line pe-msg)
        (let ((i 0))
          ; SystemExit (SIGTERM…) arrête le chargement
          (while (and (< i (vec-len items)) (not st-quit))
            (load-item! (vec-get items i))
            (set! i (+ i 1)))))
    load-ok))
