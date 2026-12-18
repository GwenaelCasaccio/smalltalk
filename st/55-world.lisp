; Ce qui reste des anciens conteneurs (mondes par échange des globales Lisp, remplacés par des VM
; enfants : 58-vmworld.lisp) : sorties du runtime, erreurs fatales, liste des primitives qu'un
; conteneur scellé refuse, sources du noyau gardées au démarrage, et quelques primitives (205
; loadSource:, 207-211).

; --- sorties du runtime
(define (st-putc c)
  ; VmWorld (58-vmworld.lisp) : sortie gardée pour la réponse
  (if vmw-out (sb-putc! vmw-out c) (putchar c)))
(define (st-puts s)
  (let ((i 0))
    (while (aref u8 s i)
      (st-putc (aref u8 s i))
      (set! i (+ i 1)))))

; --- erreurs fatales du runtime (2 tas plein, 3 doesNotUnderstand, sinon 9) ; dans une VM enfant,
; le trap la tue (son parent lit le code : VmWorld>>deathReason)
(define (st-fatal! code)
  (cond ((= code 2) (trap 2))
        ((= code 3) (trap 3))
        (else (trap 9))))

; 74 subclass:, 77 instanceVariableNames:, 80 Smalltalk at:put:, 140 compilation d'un doit,
; 142 removeSelector:, 143 compile:, 185 variables de classe, 186 changement de forme,
; 187 becomeForward:, 188 retrait d'une globale, 205 loadSource:, 237 globale créée par le
; compilateur Smalltalk, 238 installation d'une méthode, 241 choix du compilateur
(define (world-sealed-denied? n)
  (or (= n 74) (= n 77) (= n 80) (= n 140) (= n 142) (= n 143) (and (>= n 185) (<= n 188)) (= n 205)
      (= n 237) (= n 238) (= n 241)))

; 1 : un modèle des conteneurs peut être démarré (st --no-world-template : 0)
(define st-boot-template 1)

; --- sources du noyau chargées au démarrage (nom, texte), gardées pour démarrer des mondes depuis
; elles sans dépendre du système de fichiers
(define kernel-sources 0)
(define (st-load-kernel! name src)
  (if (= kernel-sources 0) (set! kernel-sources (vec-new)))
  (vec-push! kernel-sources name)
  (vec-push! kernel-sources src)
  ; unité du noyau : catégorie par défaut de ses classes (80-loader : cat-note!)
  (set! load-unit name)
  (let ((r (st-load! src)))
    (set! load-unit 0)
    r))
; fin du chargement du noyau : les classes notées par le chargeur sont rangées dans leurs
; catégories (82-categories.st) avant l'image (sinon au premier usage, à chaque démarrage)
(define (st-kernel-loaded!)
  ; classe des mandataires connue dès maintenant (basicNew la refuse : 22-verify)
  (proxy-class)
  (let ((g (global-find "SystemOrganization")))
    (if (and (!= g 0) (!= (oop-at g 1) st-nil))
        (st-send0 (oop-at g 1) (st-symbol "absorbLoaded")))))
(define (kernel-source name)
  (let ((i 0) (r 0))
    (while (and (= r 0) kernel-sources (< i (vec-len kernel-sources)))
      (if (= (strcmp (vec-get kernel-sources i) name) 0) (set! r (vec-get kernel-sources (+ i 1))))
      (set! i (+ i 2)))
    r))

(define (run-prim7! n argc)
  (begin
    (cond
      ((= n 210)
       ; SystemDictionary>>lispMemory → #(octets utilisés octets libres instructions-du-code
       ; octets-des-listes-libres) : mémoire
       ; Lisp (malloc ; libres = au bout et dans les listes de free) et taille du code de la VM (code ajouté à l'exécution compris : JIT des
       ; méthodes, unités Lisp ; hors du tas Lisp)
       (gc-ensure! 64)
       (let ((a (array-new 4)))
         (oop-at-put! a 0 (st-int (- (- heap-ptr (heap-base)) (mfree-total))))
         (oop-at-put! a 1 (st-int (+ (- (heap-end) heap-ptr) (mfree-total))))
         (oop-at-put! a 2 (st-int (dbg-code-size)))
         ; dont dans les listes de free (déjà touchés : la mémoire réelle les compte)
         (oop-at-put! a 3 (st-int (mfree-total)))
         (prim-return! argc a)))
      ((= n 211)
       ; World class>>primBootTemplateWanted
       (prim-return! argc (st-bool st-boot-template)))
      ((= n 209)
       ; SystemDictionary>>isInContainer
       ; (aussi dans un VmWorld démarré depuis des fichiers : sa boucle de service n'est pas un
       ; processus Smalltalk, pas de tranches de temps)
       (prim-return! argc (st-bool vmw-booted)))
      ((= n 207)
       ; World class>>primKernelSource: nom → texte du fichier du noyau chargé au démarrage, ou nil
       (let ((nm (arg! argc 1)))
         (if (bytes-obj? nm)
             (let ((src (kernel-source (oop-cstr nm))))
               (if (= src 0)
                   (prim-return! argc st-nil)
                   (begin (gc-ensure! (+ 64 (str-len src))) (prim-return! argc (st-string src)))))
             0)))
      ((= n 208)
       ; World class>>primKernelNames → Array des noms des fichiers du noyau, dans l'ordre
       (let ((count (if kernel-sources (/ (vec-len kernel-sources) 2) 0)))
         (gc-ensure! (+ 64 (* 8 count) (* 64 count)))
         (let ((a (array-new count)) (i 0))
           (root-add! a)
           (while (< i count)
             (oop-at-put! (root-get (- (vec-len st-roots) 1)) i (st-string (vec-get kernel-sources (* 2 i))))
             (set! i (+ i 1)))
           (let ((r (root-get (- (vec-len st-roots) 1))))
             (set-vec-len! st-roots (- (vec-len st-roots) 1))
             (prim-return! argc r)))))
      ((and (= n 205) (= st-compiler 1)) 0)
      ((= n 205)
       ; SystemDictionary>>primLoadSource: texte : le chargeur depuis une primitive : contexte courant sauvé (racine du GC) et restauré,
       ; messages d'erreur capturés ; nil si tout s'est bien passé, sinon le texte des erreurs
       (let ((s (arg! argc 1)))
         (if (and (bytes-obj? s) (smirror-ok? argc 2 0))
             (let ((src (strdup (oop-cstr s))) (idx 0) (ok 0) (saved-capture load-capture) (errs (sb-new))
                   (saved-ok load-ok))
               (ctx-save!)
               (set! idx (vec-len st-roots))
               (root-add! ip-ctx)
               (set! load-capture errs)
               (set! ok (st-load! src))
               (set! load-capture saved-capture)
               ; le chargement en cours (celui qui appelle loadSource:) garde son propre état
               (set! load-ok saved-ok)
               (ctx-load! (root-get idx))
               (set-vec-len! st-roots idx)
               (gc-ensure! (+ 64 (sb-len errs)))
               (prim-return! argc (if ok st-nil (st-string (sb-str errs)))))
             0)))
      (else prim-unknown))))
