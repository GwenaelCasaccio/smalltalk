; Générateur de bytecodes : AST (62-parser) -> CompiledMethod.
;
; Un `frame` correspond à un vrai contexte d'exécution (méthode ou bloc non inliné) ; il alloue ses
; propres cases de temporaires. Les blocs inlinés (`ifTrue:`, `whileTrue:`, `to:do:`...) n'ont pas
; de frame : leurs paramètres et temporaires prennent de nouvelles cases du frame englobant.
; `cg-binds` est la pile des liaisons visibles (nom -> frame, case) ; elle est tronquée en sortie
; de portée. Un `^` dans un vrai bloc est un retour non local (RETURN_HOME puis BLOCK_RETURN).
;
; Erreurs : `cg-failed`/`cg-msg`/`cg-line` (première erreur) ; la génération continue pour rester
; simple, mais le résultat est alors à ignorer.

(struct frame asm parent nslots nargs isblock)
(struct bind name frame idx)

(define cg-frame 0)
(define cg-binds (vec-new))
(define cg-class 0)
(define cg-ivars 0)
; portée de composant (voir scope-selector) ; composant compilé seul (voir component-class?)
(define cg-scope 0)
; objets de la compilation en cours (classe, champs, portée) : pas des racines, posés à chaque
; compilation (lint : gc-transient)
(declare (gc-transient cg-class cg-ivars cg-scope))
(define cg-comp-implicit 0)
(define s-local (intern "local"))
(define cg-failed 0)
(define cg-msg 0)
(define cg-line 0)
(define cg-err-line 0)
(define cg-doit 0)
; ligne de l'en-tête de la méthode en cours (les lignes notées dans les méthodes sont relatives)
(define cg-base-line 1)

(define s-iftrue (intern "ifTrue:"))
(define s-iffalse (intern "ifFalse:"))
(define s-iftrue-iffalse (intern "ifTrue:ifFalse:"))
(define s-iffalse-iftrue (intern "ifFalse:ifTrue:"))
(define s-and (intern "and:"))
(define s-or (intern "or:"))
(define s-whiletrue (intern "whileTrue:"))
(define s-whilefalse (intern "whileFalse:"))
(define s-whiletrue0 (intern "whileTrue"))
(define s-whilefalse0 (intern "whileFalse"))
(define s-repeat (intern "repeat"))
(define s-todo (intern "to:do:"))
(define s-tobydo (intern "to:by:do:"))

(define (cg-fail! msg)
  (if (not cg-failed)
      (begin (set! cg-failed 1) (set! cg-msg msg) (set! cg-err-line (max 1 cg-line))))
  0)

(define (cg-asm) (frame-asm cg-frame))
(define (emit! op x y)
  (if (> cg-line 0) (asm-note-line! (cg-asm) (max 1 (+ 1 (- cg-line cg-base-line)))))
  (asm-op! (cg-asm) op x y))

(define (lit! o)
  (let ((i (asm-lit! (cg-asm) o)))
    (if (> i 255) (cg-fail! "too many literals"))
    i))

(define (emit-lit! o) (emit! op-push-lit (lit! o) 0))

(define (frame-new a parent nargs isblock)
  (let ((f (ralloc (sizeof frame))))
    (set-frame-asm! f a)
    (set-frame-parent! f parent)
    (set-frame-nslots! f nargs)
    (set-frame-nargs! f nargs)
    (set-frame-isblock! f isblock)
    f))

(define (frame-alloc!)
  (let ((i (frame-nslots cg-frame)))
    (if (>= i 255) (cg-fail! "too many temporaries"))
    (set-frame-nslots! cg-frame (+ i 1))
    i))

(define (bind-push! name frame idx)
  (asm-name! (frame-asm frame) idx name)
  (let ((b (ralloc (sizeof bind))))
    (set-bind-name! b name)
    (set-bind-frame! b frame)
    (set-bind-idx! b idx)
    (vec-push! cg-binds b)))

(define (declare-names! names)
  (let ((i 0))
    (while (< i (vec-len names))
      (bind-push! (vec-get names i) cg-frame (frame-alloc!))
      (set! i (+ i 1)))))

(define (find-bind name)
  (let ((i (- (vec-len cg-binds) 1)) (found 0))
    (while (and (not found) (>= i 0))
      (if (= (bind-name (vec-get cg-binds i)) name) (set! found (vec-get cg-binds i)))
      (set! i (- i 1)))
    found))

; nombre de frames entre le frame courant et `target`
(define (frame-depth target)
  (let ((f cg-frame) (d 0))
    (while (and (!= f target) (!= f 0))
      (set! f (frame-parent f))
      (set! d (+ d 1)))
    d))

; indice de la variable d'instance, ou -1 (un rang à nil, caché par la portée d'un composant, ne
; correspond à aucun nom)
(define (ivar-index name)
  (let ((i 0) (found -1))
    (if (!= cg-ivars st-nil)
        (while (< i (oop-size cg-ivars))
          (if (and (!= (oop-at cg-ivars i) st-nil) (st-str= (oop-at cg-ivars i) name)) (set! found i))
          (set! i (+ i 1))))
    found))

; classe dont dépendent les variables de classe : la classe elle-même, ou l'instance d'une métaclasse
(define (cvar-class)
  (if (= (oop-class cg-class) cls-metaclass) (oop-at cg-class cls-this) cg-class))

; Association de la variable de classe (chaîne des superclasses), ou 0
; la clé de l'Association a est la chaîne name (une clé changée par Association>>key: en autre
; chose qu'une chaîne ne désigne plus rien)
(define (assoc-key-is? a name)
  (and (ptr? a) (= (oop-class a) cls-assoc) (bytes-obj? (oop-at a 0)) (st-str= (oop-at a 0) name)))

(define (cvar-find name)
  (let ((c (cvar-class)) (found 0))
    (while (and (not found) (!= c st-nil))
      (let ((d (oop-at c cls-cvars)) (i 0))
        (if (!= d st-nil)
            (while (< i (oop-size d))
              (if (assoc-key-is? (oop-at d i) name) (set! found (oop-at d i)))
              (set! i (+ i 1)))))
      (set! c (class-super c)))
    found))

; --- variables
(define (gen-var! name)
  (let ((b (find-bind name)))
    (cond
      ((= name s-self) (emit! op-push-self 0 0))
      ((= name s-nil) (emit! op-push-nil 0 0))
      ((= name s-true) (emit! op-push-true 0 0))
      ((= name s-false) (emit! op-push-false 0 0))
      ((= name s-super) (cg-fail! "super must be a message receiver") (emit! op-push-nil 0 0))
      ; thisContext : le contexte actif, rendu par la primitive 125 (`nil primContext`) ; pas pour le
      ; code d'un vat (table de symboles ou vue) : la chaîne des expéditeurs mènerait aux cadres de
      ; l'hôte ; le nom y est résolu comme une variable (« not in the view »)
      ((and (= name s-thisctx) (= cg-syms 0) (= cg-view 0)) (emit! op-push-nil 0 0) (emit-send! "primContext" 0 0))
      ((!= (ref-index name) -1) (cg-fail! (ref-msg name)) (emit! op-push-nil 0 0))
      (b (if (= (bind-frame b) cg-frame)
             (emit! op-push-temp (bind-idx b) 0)
             (emit! op-push-outer (frame-depth (bind-frame b)) (bind-idx b))))
      ((>= (ivar-index name) 0) (emit! op-push-ivar (ivar-index name) 0))
      (else (emit! op-push-global (lit! (global-assoc-for name)) 0)))))

; --- vérification contre un modèle (check-method!, prim 183) : les noms sont résolus par les
; tableaux du modèle (Array de String) au lieu des classes et globales vivantes ; rien n'est créé
; ni installé. Un nom en majuscule inconnu est noté dans cg-warnings (le système vivant le
; déclarerait comme globale nil).
(define cg-check 0)
(define cg-check-cvars 0)
(define cg-check-globals 0)
(declare (gc-transient cg-check-cvars cg-check-globals))
(define cg-warnings (vec-new))

; « undefined variable nom »
(define (undefined-msg name)
  (let ((b (sb-new)))
    (sb-puts! b "undefined variable ")
    (sb-puts! b name)
    (sb-str b)))

(define (oop-names-has? arr name)
  (let ((i 0) (found 0))
    (while (and (not found) (< i (oop-size arr)))
      (if (st-str= (oop-at arr i) name) (set! found 1))
      (set! i (+ i 1)))
    found))

(define (check-assoc-for name)
  (cond ((oop-names-has? cg-check-cvars name) st-nil)
        ((oop-names-has? cg-check-globals name) st-nil)
        ((upper? (aref u8 name 0))
         (let ((i 0) (seen 0))
           (while (< i (vec-len cg-warnings))
             (if (= (strcmp (vec-get cg-warnings i) name) 0) (set! seen 1))
             (set! i (+ i 1)))
           (if (not seen) (vec-push! cg-warnings name)))
         st-nil)
        (else (cg-fail! (undefined-msg name)) st-nil)))

; Association d'une variable de classe ou globale ; création automatique selon le contexte
(define (global-assoc-for name)
  (cond (cg-check (check-assoc-for name))
        ((!= cg-view 0) (view-assoc-for name))
        (else (global-assoc-live name))))

; --- compilation contre une vue (vats légers, étape 4 : vue = spécification de link) : les noms
; libres se résolvent dans `cg-view` (Array d'Associations, clé Symbol) au lieu des globales ;
; absent = erreur de link (rien n'est créé) ; une liaison partagée (l'Association même de la
; globale) ne s'affecte pas
(define cg-view 0)
(declare (gc-transient cg-view))

(define (link-msg prefix name suffix)
  (let ((b (sb-new)))
    (sb-puts! b prefix)
    (sb-puts! b name)
    (sb-puts! b suffix)
    (sb-str b)))

(define (view-find name)
  (let ((i 0) (found 0))
    (while (and (not found) (< i (oop-size cg-view)))
      (if (assoc-key-is? (oop-at cg-view i) name) (set! found (oop-at cg-view i)))
      (set! i (+ i 1)))
    found))

(define (view-assoc-for name)
  (let ((cv (cvar-find name)) (a (view-find name)))
    (cond (cv cv)
          (a a)
          (else (cg-fail! (link-msg "link error: " name " is not in the view")) st-nil))))

; table de symboles du vat (24-vatsym) pendant une compilation contre sa vue, ou 0 : sélecteurs et
; littéraux symboles y sont pris (un sélecteur non importé y devient un symbole privé). Les envois
; que le générateur ajoute lui-même pour {…} (basicNew:, basicAt:put: à Array) restent globaux.
(define cg-syms 0)
(declare (gc-transient cg-syms))
(define (cg-sym s) (if (!= cg-syms 0) (vsym-intern cg-syms s) (st-symbol s)))
; méthode ou bloc compilé contre la table d'un vat : code d'un vat (25-capability : un grant: de
; l'hôte ne lui donne jamais de droits)
(define (cg-mark! m) (if (!= cg-syms 0) (method-mark-vat-code! m)) m)

; affectation d'un nom de la vue : refusée pour une liaison partagée
(define (view-store-check! name)
  (if (and (!= cg-view 0) (not (cvar-find name)))
      (let ((a (view-find name)))
        (if (and a (= a (global-find name)))
            (cg-fail! (link-msg "link error: " name " is shared (read-only)"))))))

(define (global-assoc-live name)
  (let ((cv (cvar-find name)))
    (cond (cv cv)
          ((global-find name) (global-find name))
          ((or (upper? (aref u8 name 0)) cg-doit) (global-ref name))
          (else (cg-fail! (undefined-msg name)) st-nil))))

; la valeur à stocker est au sommet de la pile (non dépilée)
(define (gen-store! name)
  (let ((b (find-bind name)))
    (cond
      ((or (= name s-self) (= name s-super) (= name s-nil) (= name s-true) (= name s-false) (= name s-thisctx))
       (cg-fail! "cannot assign to a pseudo-variable"))
      ((!= (ref-index name) -1) (cg-fail! "cannot assign to a component reference"))
      (b (if (= (bind-frame b) cg-frame)
             (emit! op-store-temp (bind-idx b) 0)
             (emit! op-store-outer (frame-depth (bind-frame b)) (bind-idx b))))
      ((>= (ivar-index name) 0) (emit! op-store-ivar (ivar-index name) 0))
      (else (view-store-check! name) (emit! op-store-global (lit! (global-assoc-for name)) 0)))))

; --- littéraux
(define (literal-of n)
  (let ((k (node-kind n)))
    (cond
      ((= k n-int)
       (if (fits-int? (node-a n)) (st-int (node-a n)) (begin (cg-fail! "integer too large") st-nil)))
      ((= k n-str) (st-string (node-a n)))
      ((= k n-sym) (cg-sym (node-a n)))
      ((= k n-char) (st-char (node-a n)))
      ((= k n-float) (float-obj (node-a n)))
      ((= k n-large)
       (let ((o (lg-literal (node-a n) (node-b n))))
         (if o o (begin (cg-fail! "integer too large") st-nil))))
      ((= k n-arr)
       (let ((v (node-a n)) (i 0))
         (let ((arr (array-new (vec-len v))))
           (while (< i (vec-len v))
             (oop-at-put! arr i (literal-of (vec-get v i)))
             (set! i (+ i 1)))
           arr)))
      ((= k n-bytes)
       (let ((v (node-a n)) (i 0))
         (let ((b (new-sized cls-bytearray (vec-len v))))
           (while (< i (vec-len v))
             (oop-byte-at-put! b i (vec-get v i))
             (set! i (+ i 1)))
           b)))
      ((= k n-var)
       (cond ((= (node-a n) s-true) st-true)
             ((= (node-a n) s-false) st-false)
             (else st-nil)))
      (else st-nil))))

; --- expressions
(define (gen-expr! n)
  (set! cg-depth (+ cg-depth 1))
  (cond ((> cg-depth cg-max-depth) (cg-fail! "expression too deep"))
        ((lisp-memory-low?) (cg-fail! "Lisp memory exhausted"))
        (else (gen-expr-1! n)))
  (set! cg-depth (- cg-depth 1)))

(define (gen-expr-1! n)
  (let ((k (node-kind n)))
    (set! cg-line (node-line n))
    (cond
      ((or (= k n-int) (= k n-float) (= k n-large) (= k n-str) (= k n-sym) (= k n-char) (= k n-arr) (= k n-bytes))
       (emit-lit! (literal-of n)))
      ((= k n-var) (gen-var! (node-a n)))
      ((= k n-assign) (gen-expr! (node-b n)) (gen-store! (node-a n)))
      ((= k n-send) (gen-send! n))
      ((= k n-cascade) (gen-cascade! n))
      ((= k n-block) (gen-block! n))
      ((= k n-brace) (gen-brace! n))
      (else (cg-fail! "bad expression") (emit! op-push-nil 0 0)))))

(define (gen-args! args)
  (let ((i 0))
    (while (< i (vec-len args))
      (gen-expr! (vec-get args i))
      (set! i (+ i 1)))))

(define (super-var? n) (and (= (node-kind n) n-var) (= (node-a n) s-super)))

; receveur puis envoi de `sel` avec `args`
(define (gen-send-to! rcv sel args)
  (let ((super (super-var? rcv)) (k (ref-var-index rcv)))
    (if (and super (scope-no-super?)) (cg-fail! "super is not allowed in a component"))
    (if (or super (!= k -1)) (emit! op-push-self 0 0) (gen-expr! rcv))
    (gen-args! args)
    (emit-send! (if (!= k -1) (ref-selector k sel) sel) (vec-len args) super)))

; envoi de `sel` (chaîne) : SEND_ARITH pour les sélecteurs binaires à chemin rapide, SEND_SPECIAL
; pour les sélecteurs courants (special-sels)
(define (emit-send! sel argc super)
  (let ((k (if (or super (!= argc 1)) -1 (arith-index sel))))
    (cond (super (emit! op-super-send (lit! (cg-sym sel)) argc))
          ((>= k 0) (emit! op-send-arith (lit! (cg-sym sel)) k))
          ((special-sel? sel) (emit! op-send-special (lit! (cg-sym sel)) argc))
          (else (emit! op-send (lit! (cg-sym sel)) argc)))))

(define (gen-send! n)
  (if (not (gen-inline! n))
      (gen-send-to! (node-a n) (node-b n) (node-c n))))

(define (gen-cascade! n)
  (let ((msgs (node-b n)) (i 0) (rcv (node-a n)))
    (let ((super (super-var? rcv)) (k (ref-var-index rcv)))
      (if (and super (scope-no-super?)) (cg-fail! "super is not allowed in a component"))
      (if (or super (!= k -1)) (emit! op-push-self 0 0) (gen-expr! rcv))
      (while (< i (vec-len msgs))
        (let ((m (vec-get msgs i)))
          (if (< i (- (vec-len msgs) 1)) (emit! op-dup 0 0))
          (gen-args! (node-c m))
          (emit! (if super op-super-send op-send)
                 (lit! (cg-sym (if (!= k -1) (ref-selector k (node-b m)) (node-b m)))) (vec-len (node-c m)))
          (if (< i (- (vec-len msgs) 1)) (emit! op-pop 0 0)))
        (set! i (+ i 1))))))

; {a. b} : Array basicNew: n puis basicAt:put: (indices à partir de 1)
(define (gen-brace! n)
  (let ((items (node-a n)) (i 0))
    (emit! op-push-global (lit! (global-ref "Array")) 0)
    (emit-lit! (st-int (vec-len items)))
    (emit! op-send (lit! (st-symbol "basicNew:")) 1)
    (while (< i (vec-len items))
      (emit! op-dup 0 0)
      (emit-lit! (st-int (+ i 1)))
      (gen-expr! (vec-get items i))
      (emit! op-send (lit! (st-symbol "basicAt:put:")) 2)
      (emit! op-pop 0 0)
      (set! i (+ i 1)))))

; --- instructions et corps
; instruction : valeur dépilée ; renvoie 1 si c'était un `^`
(define (gen-stmt! s)
  (if (= (node-kind s) n-return)
      (begin (gen-return! s) 1)
      (begin (gen-expr! s) (emit! op-pop 0 0) 0)))

(define (gen-return! s)
  (set! cg-line (node-line s))
  (gen-expr! (node-a s))
  ; dans un vrai bloc : retour non local (la méthode englobante rend la valeur)
  (if (= (frame-isblock cg-frame) 1)
      (begin (emit! op-return-home 0 0) (emit! op-block-return 0 0))
      (emit! op-return-top 0 0)))

; instructions dont la dernière laisse sa valeur (nil si vide ou si c'est un `^`)
(define (gen-body-value! stmts)
  (let ((n (vec-len stmts)) (i 0))
    (if (= n 0)
        (emit! op-push-nil 0 0)
        (begin
          (while (< i (- n 1))
            (gen-stmt! (vec-get stmts i))
            (set! i (+ i 1)))
          (let ((last (vec-get stmts (- n 1))))
            (if (= (node-kind last) n-return)
                (begin (gen-return! last) (emit! op-push-nil 0 0))
                (gen-expr! last)))))))

; bloc inliné (sans paramètre) : laisse sa valeur
(define (gen-inline-body! blk)
  (let ((mark (vec-len cg-binds)))
    (declare-names! (node-b blk))
    (gen-body-value! (node-c blk))
    (set-vec-len! cg-binds mark)))

; --- blocs réels
(define (gen-block! n)
  (let ((params (node-a n)) (saved cg-frame) (mark (vec-len cg-binds)))
    (let ((a (asm-new (vec-len params) 0)))
      (let ((f (frame-new a saved (vec-len params) 1)) (i 0))
        (set! cg-frame f)
        (while (< i (vec-len params))
          (bind-push! (vec-get params i) f i)
          (set! i (+ i 1)))
        (declare-names! (node-b n))
        (gen-body-value! (node-c n))
        (emit! op-block-return 0 0)
        (set-asm-ntemps! a (- (frame-nslots f) (vec-len params)))
        (let ((m (cg-mark! (asm-finish! a st-nil cg-class))))
          (set! cg-frame saved)
          (set-vec-len! cg-binds mark)
          (emit! op-push-block (lit! m) 0))))))

; --- structures de contrôle inlinées
(define (lit-block? n np)
  (and (= (node-kind n) n-block) (= (vec-len (node-a n)) np)))

(define (arg-block? n i np) (lit-block? (vec-get (node-c n) i) np))

; if : `tb` / `fb` = blocs (ou 0 → nil)
(define (gen-if! rcv tb fb)
  (gen-expr! rcv)
  (let ((jf (asm-jump-fwd! (cg-asm) op-jump-false)) (d (asm-depth (cg-asm))))
    (if tb (gen-inline-body! tb) (emit! op-push-nil 0 0))
    (let ((je (asm-jump-fwd! (cg-asm) op-jump)))
      (set-asm-depth! (cg-asm) d)
      (asm-patch! (cg-asm) jf)
      (if fb (gen-inline-body! fb) (emit! op-push-nil 0 0))
      (asm-patch! (cg-asm) je))))

; and: / or: : `jop` = saut quand le receveur décide du résultat, `result` = valeur alors
(define (gen-short! rcv blk jop result)
  (gen-expr! rcv)
  (let ((j (asm-jump-fwd! (cg-asm) jop)) (d (asm-depth (cg-asm))))
    (gen-inline-body! blk)
    (let ((je (asm-jump-fwd! (cg-asm) op-jump)))
      (set-asm-depth! (cg-asm) d)
      (asm-patch! (cg-asm) j)
      (emit! result 0 0)
      (asm-patch! (cg-asm) je))))

; [c] whileTrue: [b] ; `jop` sort de la boucle (jump-false pour whileTrue)
(define (gen-while! cond-blk body-blk jop)
  (let ((top (asm-pc (cg-asm))))
    (gen-inline-body! cond-blk)
    (let ((jx (asm-jump-fwd! (cg-asm) jop)))
      (if body-blk
          (begin (gen-inline-body! body-blk) (emit! op-pop 0 0)))
      (emit! op-jump top 0)
      (asm-patch! (cg-asm) jx)
      (emit! op-push-nil 0 0))))

; [c] whileTrue : on reboucle tant que `jop` saute
(define (gen-while0! cond-blk jop)
  (let ((top (asm-pc (cg-asm))))
    (gen-inline-body! cond-blk)
    (emit! jop top 0)
    (emit! op-push-nil 0 0)))

(define (gen-repeat! blk)
  (let ((top (asm-pc (cg-asm))))
    (gen-inline-body! blk)
    (emit! op-pop 0 0)
    (emit! op-jump top 0)
    (emit! op-push-nil 0 0)))

; rcv to: limit [by: step] do: [:i | ...] ; `step` = entier littéral
(define (gen-todo! rcv limit step blk)
  (let ((mark (vec-len cg-binds)) (i (frame-alloc!)) (lim (frame-alloc!)))
    (gen-expr! rcv)
    (emit! op-store-temp i 0)
    (emit! op-pop 0 0)
    (gen-expr! limit)
    (emit! op-store-temp lim 0)
    (emit! op-pop 0 0)
    (let ((top (asm-pc (cg-asm))))
      (emit! op-push-temp i 0)
      (emit! op-push-temp lim 0)
      (emit-send! (if (> step 0) "<=" ">=") 1 0)
      (let ((jx (asm-jump-fwd! (cg-asm) op-jump-false)))
        (bind-push! (vec-get (node-a blk) 0) cg-frame i)
        (gen-inline-body! blk)
        (emit! op-pop 0 0)
        (emit! op-push-temp i 0)
        (emit-lit! (st-int step))
        (emit-send! "+" 1 0)
        (emit! op-store-temp i 0)
        (emit! op-pop 0 0)
        (emit! op-jump top 0)
        (asm-patch! (cg-asm) jx)
        (emit! op-push-nil 0 0)))
    (set-vec-len! cg-binds mark)))

; tente d'inliner l'envoi ; renvoie 1 si c'est fait
(define (gen-inline! n)
  (let ((rcv (node-a n)) (sel (node-b n)) (args (node-c n)) (done 1))
    (cond
      ((and (= sel s-iftrue) (arg-block? n 0 0)) (gen-if! rcv (vec-get args 0) 0))
      ((and (= sel s-iffalse) (arg-block? n 0 0)) (gen-if! rcv 0 (vec-get args 0)))
      ((and (= sel s-iftrue-iffalse) (arg-block? n 0 0) (arg-block? n 1 0))
       (gen-if! rcv (vec-get args 0) (vec-get args 1)))
      ((and (= sel s-iffalse-iftrue) (arg-block? n 0 0) (arg-block? n 1 0))
       (gen-if! rcv (vec-get args 1) (vec-get args 0)))
      ((and (= sel s-and) (arg-block? n 0 0))
       (gen-short! rcv (vec-get args 0) op-jump-false op-push-false))
      ((and (= sel s-or) (arg-block? n 0 0))
       (gen-short! rcv (vec-get args 0) op-jump-true op-push-true))
      ((and (= sel s-whiletrue) (lit-block? rcv 0) (arg-block? n 0 0))
       (gen-while! rcv (vec-get args 0) op-jump-false))
      ((and (= sel s-whilefalse) (lit-block? rcv 0) (arg-block? n 0 0))
       (gen-while! rcv (vec-get args 0) op-jump-true))
      ((and (= sel s-whiletrue0) (lit-block? rcv 0)) (gen-while0! rcv op-jump-true))
      ((and (= sel s-whilefalse0) (lit-block? rcv 0)) (gen-while0! rcv op-jump-false))
      ((and (= sel s-repeat) (lit-block? rcv 0)) (gen-repeat! rcv))
      ((and (= sel s-todo) (arg-block? n 1 1)) (gen-todo! rcv (vec-get args 0) 1 (vec-get args 1)))
      ((and (= sel s-tobydo) (arg-block? n 2 1) (= (node-kind (vec-get args 1)) n-int) (!= (node-a (vec-get args 1)) 0))
       (gen-todo! rcv (vec-get args 0) (node-a (vec-get args 1)) (vec-get args 2)))
      (else (set! done 0)))
    done))

; --- méthodes
; profondeur des expressions (gen-expr! est récursif sur la pile commune de la VM : une longue chaîne
; d'envois `a b c …` donne un arbre profond) ; au-delà, erreur de compilation
(define cg-depth 0)
(define cg-max-depth 1000)

(define (cg-reset! class)
  (set! cg-depth 0)
  (set! cg-failed 0)
  (set! cg-msg 0)
  (set! cg-line 0)
  (set! cg-class class)
  (set! cg-ivars (if (= (oop-class class) cls-metaclass) st-nil (oop-at class cls-ivars)))
  ; portée d'un composant : seuls ses champs sont visibles
  (if (and (!= cg-scope 0) (!= (oop-at cg-scope 0) st-nil)) (set! cg-ivars (oop-at cg-scope 0)))
  (set! cg-comp-implicit (and (= cg-scope 0) (component-class? class)))
  (set-vec-len! cg-binds 0))

; classe d'un composant (hérite de la globale Component) : compilée seule (chargeur, Browser), elle
; reçoit la portée implicite — `local` = self, pas de super
(define (component-class? c)
  (let ((a (global-find "Component")))
    (and (!= c 0) a (class-obj? (oop-at a 1)) (!= (oop-class c) cls-metaclass) (!= c (oop-at a 1))
         (vf-inherits? c (oop-at a 1)))))

; --- portée de composant (classes par composition, st/kernel/83-composite.st) : Array
; #(champs refs sélecteur sansSuper) donné par la prim 143 à trois arguments, ou 0. champs : Array
; de la taille des variables d'instance, nom visible ou nil à chaque rang (nil : celles de la
; classe) ; sélecteur : Symbol sous lequel installer la méthode (nil : celui du texte)
(define (scope-selector) (if (= cg-scope 0) st-nil (oop-at cg-scope 2)))
(define (method-selector m) (if (!= (scope-selector) st-nil) (scope-selector) (cg-sym (node-a m))))

; références de composant (refs de la portée ; `local` d'un composant compilé seul) : noms qui ne
; sont que des receveurs d'envois, compilés en PUSH_SELF + envoi de `sélecteur , suffixe`. Rend le
; rang du nom dans les refs (0, 2…), -2 pour `local` implicite (suffixe nil), -1 si ce n'en est pas
; une (un temporaire ou un argument de même nom l'emporte)
(define (scope-refs) (if (= cg-scope 0) st-nil (oop-at cg-scope 1)))
(define (ref-index name)
  (cond ((find-bind name) -1)
        ((!= (scope-refs) st-nil)
         (let ((r (scope-refs)) (i 0) (found -1))
           (while (and (< found 0) (< i (oop-size r)))
             (if (st-str= (oop-at r i) name) (set! found i))
             (set! i (+ i 2)))
           found))
        ((and cg-comp-implicit (= name s-local)) -2)
        (else -1)))
(define (ref-var-index n) (if (= (node-kind n) n-var) (ref-index (node-a n)) -1))
; sélecteur envoyé à la référence de rang k
(define (ref-selector k sel)
  (let ((suffix (if (= k -2) st-nil (oop-at (scope-refs) (+ k 1)))))
    (if (= suffix st-nil)
        sel
        (let ((b (rsb-new)))
          (sb-puts! b sel)
          (sb-puts! b (oop-cstr suffix))
          (sb-str b)))))
(define (scope-no-super?) (or cg-comp-implicit (and (!= cg-scope 0) (= (oop-at cg-scope 3) st-true))))
(define (ref-msg name)
  (let ((b (rsb-new)))
    (sb-puts! b "component reference ")
    (sb-puts! b name)
    (sb-puts! b " is only a message receiver")
    (sb-str b)))

; méthode rapide (exécutée par l'interpréteur sans contexte, voir quick! dans 30-interp) : corps
; vide ou `^self` → quick-self ; `^ivar` → quick-getter - i ; `ivar := argument` (seule
; instruction, un argument) → quick-setter - i ; `^nil` `^true` `^false` `^littéral j` (arguments
; ignorés) → quick-const - k (k = 0, 1, 2, 3 + j) ; 0 sinon
(define (quick-kind cm)
  (let ((code (meth-code cm)) (n (meth-nargs cm)))
    (let ((size (oop-size code)) (op0 (oop-byte-at code 0)))
      (let ((op1 (if (> size 1) (oop-byte-at code 1) -1))
            (op2 (if (> size 2) (oop-byte-at code 2) -1)))
        (cond ((= op0 op-return-self) quick-self)
              ((and (= op0 op-push-self) (= op1 op-return-top)) quick-self)
              ((and (= n 0) (= op0 op-push-ivar) (= op2 op-return-top)) (- quick-getter op1))
              ; ^nil ^true ^false (arguments ignorés)
              ((and (>= op0 op-push-nil) (<= op0 op-push-false) (= op1 op-return-top)) (- quick-const (- op0 op-push-nil)))
              ; ^littéral j
              ((and (= op0 op-push-lit) (= op2 op-return-top)) (- quick-const (+ 3 op1)))
              ; PUSH_TEMP 0, STORE_IVAR i, POP, RETURN_SELF : 6 octets
              ((and (= n 1) (>= size 6) (= op0 op-push-temp) (= op1 0) (= op2 op-store-ivar)
                    (= (oop-byte-at code 4) op-pop) (= (oop-byte-at code 5) op-return-self))
               (- quick-setter (oop-byte-at code 3)))
              (else 0))))))

; vérifie la méthode `m` (n-method) contre un modèle : variables d'instance `ivars`, variables de
; classe `cvars`, globales `globals` (Array de String) ; 1 si elle est correcte (sinon cg-msg,
; cg-err-line) ; avertissements dans cg-warnings. Le code généré est jeté.
(define (check-method! m ivars cvars globals)
  (set! cg-failed 0)
  (set! cg-msg 0)
  (set! cg-line 0)
  (set! cg-class st-nil)
  (set! cg-ivars ivars)
  (set-vec-len! cg-binds 0)
  (set! cg-check 1)
  (set! cg-check-cvars cvars)
  (set! cg-check-globals globals)
  (set-vec-len! cg-warnings 0)
  (set! cg-doit 0)
  (set! cg-base-line (node-line m))
  (let ((params (node-b m)))
    (let ((a (asm-new (vec-len params) 0)))
      (set! cg-frame (frame-new a 0 (vec-len params) 0))
      (let ((i 0))
        (while (< i (vec-len params))
          (bind-push! (vec-get params i) cg-frame i)
          (set! i (+ i 1))))
      (declare-names! (node-c m))
      (let ((stmts (node-d m)) (i 0))
        (while (< i (vec-len stmts))
          (gen-stmt! (vec-get stmts i))
          (set! i (+ i 1))))
      (emit! op-return-self 0 0)))
  (set! cg-check 0)
  (not cg-failed))

; 1 : compile-method! n'installe pas la méthode (oracle du compilateur Smalltalk, prim 239)
(define cg-no-install 0)

; compile et installe la méthode `m` (n-method) dans `class` ; renvoie la CompiledMethod ou 0
(define (compile-method! class m)
  (cg-reset! class)
  (set! cg-doit 0)
  (set! cg-base-line (node-line m))
  (let ((params (node-b m)))
    (let ((a (asm-new (vec-len params) 0)))
      (set! cg-frame (frame-new a 0 (vec-len params) 0))
      (let ((i 0))
        (while (< i (vec-len params))
          (bind-push! (vec-get params i) cg-frame i)
          (set! i (+ i 1))))
      (declare-names! (node-c m))
      (let ((stmts (node-d m)) (i 0))
        (while (< i (vec-len stmts))
          (gen-stmt! (vec-get stmts i))
          (set! i (+ i 1))))
      (emit! op-return-self 0 0)
      ; méthode d'un module instancié dans un vat (compilée contre sa vue) : pas de primitive
      (if (and (!= cg-view 0) (!= (node-e m) 0)) (cg-fail! "primitive pragma not allowed in a vat"))
      (set-asm-ntemps! a (- (frame-nslots cg-frame) (vec-len params)))
      (if cg-failed
          0
          (let ((cm (cg-mark! (asm-finish! a (method-selector m) class))))
            (oop-at-put! cm m-prim (st-int (node-e m)))
            (if (= (node-e m) 0) (oop-at-put! cm m-prim (st-int (quick-kind cm))))
            (if (!= (node-g m) 0) (oop-at-put! cm m-source (st-string (node-g m))))
            ; installée seulement si le vérificateur l'accepte (22-verify) : un refus ici est une
            ; erreur du générateur
            (if (and (not cg-no-install) (not (method-install! class (method-selector m) cm)))
                (cg-fail! vf-msg)
                cm))))))

; compile des instructions d'un `Eval` ou d'une instruction isolée comme méthode de UndefinedObject
; qui renvoie la valeur de la dernière instruction ; renvoie la CompiledMethod ou 0
(define (compile-doit! temps stmts) (compile-doit-for! cls-undefined temps stmts))

; idem, compilé dans `class` (accès aux variables d'instance du receveur : inspecteur)
(define (compile-doit-for! class temps stmts)
  (cg-reset! class)
  (set! cg-doit 1)
  (set! cg-base-line 1)
  (let ((a (asm-new 0 0)))
    (set! cg-frame (frame-new a 0 0 0))
    (declare-names! temps)
    (gen-body-value! stmts)
    (emit! op-return-top 0 0)
    (set-asm-ntemps! a (frame-nslots cg-frame))
    (if cg-failed
        0
        (let ((cm (cg-mark! (asm-finish! a (st-symbol "doit") class))))
          (if (method-verify-top! cm class) cm (cg-fail! vf-msg))))))

; exécute une CompiledMethod sans argument avec `rcv` ; renvoie sa valeur
(define (st-run-method m rcv)
  (let ((c (new-context m rcv st-nil st-nil)))
    ; appelant noté (run! imbriqué : profileur) avant de quitter son contexte
    (run-outer-push!)
    (ctx-load! c)
    (profile-run-enter!)
    (let ((r (run!)))
      (profile-run-leave!)
      (run-outer-pop!)
      r)))
