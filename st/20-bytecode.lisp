; Jeu de bytecodes Smalltalk, assembleur et désassembleur (en Lisp).
;
; Opérandes : un octet, deux octets (x y) ou une adresse de 16 bits (petit-boutiste).
; Les blocs sont des CompiledMethod séparés, référencés par un littéral (PUSH_BLOCK).

(define op-names (vec-new))
(define op-kinds (vec-new))

; déclare un opcode : son numéro est l'ordre de déclaration
(define (def-op! name kind)
  (vec-push! op-names name)
  (vec-push! op-kinds kind))

; genres d'opérandes
(define k-none 0)
(define k-byte 1)
(define k-pair 2)
(define k-addr 3)

(def-op! "PUSH_SELF" 0)
(def-op! "PUSH_NIL" 0)
(def-op! "PUSH_TRUE" 0)
(def-op! "PUSH_FALSE" 0)
(def-op! "PUSH_LIT" 1)
(def-op! "PUSH_TEMP" 1)
(def-op! "PUSH_IVAR" 1)
(def-op! "PUSH_GLOBAL" 1)
(def-op! "PUSH_OUTER" 2)
(def-op! "STORE_TEMP" 1)
(def-op! "STORE_IVAR" 1)
(def-op! "STORE_GLOBAL" 1)
(def-op! "STORE_OUTER" 2)
(def-op! "POP" 0)
(def-op! "DUP" 0)
(def-op! "SEND" 2)
(def-op! "SUPER_SEND" 2)
(def-op! "RETURN_TOP" 0)
(def-op! "RETURN_SELF" 0)
(def-op! "BLOCK_RETURN" 0)
(def-op! "JUMP" 3)
(def-op! "JUMP_FALSE" 3)
(def-op! "JUMP_TRUE" 3)
(def-op! "PUSH_BLOCK" 1)
(def-op! "IRQ_RETURN" 0)
(def-op! "DISCARD_RETURN" 0)
; envoi binaire à chemin rapide (littéral du sélecteur, n° de l'opération : voir arith-ops)
(def-op! "SEND_ARITH" 2)
; retour non local (`^` dans un vrai bloc) : la valeur au sommet est rendue par la méthode englobante
; (voir op-h-return-home) ; toujours suivi de BLOCK_RETURN (maison morte : valeur de cannotReturn:)
(def-op! "RETURN_HOME" 0)
; envoi d'un sélecteur courant (littéral du sélecteur, nombre d'arguments ; voir special-sels) :
; chemin rapide résolu par classe (primitive atteinte par la recherche), sinon envoi normal ; voir
; op-h-send-special
(def-op! "SEND_SPECIAL" 2)
; --- bytecodes des méthodes optimisées seulement (épique du JIT adaptatif, 32-optimized ; refusés
; ailleurs par le vérificateur) :
; TEST_CLASS lit : empile true si la classe réelle de la valeur au sommet (gardée) est la classe
; littérale lit, sinon false (garde de classe, suivie d'un saut conditionnel)
(def-op! "TEST_CLASS" 1)
; PUSH_IVAR_OF t i : empile la variable d'instance i de l'objet du temporaire t (corps inliné d'une
; méthode d'un autre receveur) ; bornes vérifiées à l'exécution (erreur fatale : défaut de l'optimiseur)
(def-op! "PUSH_IVAR_OF" 2)
; STORE_IVAR_OF t i : écrit le sommet (gardé) dans la variable d'instance i de l'objet du temporaire t
; (bornes, objet gelé, champ du runtime : vérifiés à l'exécution ; barrière d'écriture)
(def-op! "STORE_IVAR_OF" 2)
; PUSH_CONTEXT : empile le contexte actif (échappé avec ses appelants : jamais recyclé) ; base de la
; désoptimisation (thisContext deoptimize: n)
(def-op! "PUSH_CONTEXT" 0)
; INT_ARITH lit k : SEND_ARITH dont l'optimiseur attend des SmallIntegers (étape 7) ; même effet (chemin
; rapide, sinon envoi), mais le JIT des méthodes le traduit sans point de reprise : son envoi de repli
; passe par l'interpréteur (stjit-int-slow!), la traduction reprend à l'entrée suivante
(def-op! "INT_ARITH" 2)

(define op-push-self 0)
(define op-push-nil 1)
(define op-push-true 2)
(define op-push-false 3)
(define op-push-lit 4)
(define op-push-temp 5)
(define op-push-ivar 6)
(define op-push-global 7)
(define op-push-outer 8)
(define op-store-temp 9)
(define op-store-ivar 10)
(define op-store-global 11)
(define op-store-outer 12)
(define op-pop 13)
(define op-dup 14)
(define op-send 15)
(define op-super-send 16)
(define op-return-top 17)
(define op-return-self 18)
(define op-block-return 19)
(define op-jump 20)
(define op-jump-false 21)
(define op-jump-true 22)
(define op-push-block 23)
; retour d'un contexte d'interruption (trampoline de 49-irq) : sans valeur pour le sender
(define op-irq-return 24)
; retour d'un contexte injecté dans un processus (Process>>signal:) : sans valeur, masque inchangé
(define op-discard-return 25)
(define op-send-arith 26)
(define op-return-home 27)
(define op-send-special 28)
(define op-test-class 29)
(define op-push-ivar-of 30)
(define op-store-ivar-of 31)
(define op-push-context 32)
(define op-int-arith 33)
(define op-count 34)
; premier opcode réservé aux méthodes optimisées
(define op-first-optimized 29)

;
; opérations de SEND_ARITH (chemin rapide si les deux opérandes sont des SmallIntegers, sauf == :
; identité de deux objets quelconques), sinon envoi normal du sélecteur ; voir op-h-send-arith
(define arith-ops (vec-new))
(vec-push! arith-ops "+")
(vec-push! arith-ops "-")
(vec-push! arith-ops "<")
(vec-push! arith-ops ">")
(vec-push! arith-ops "<=")
(vec-push! arith-ops ">=")
(vec-push! arith-ops "=")
(vec-push! arith-ops "~=")
(vec-push! arith-ops "*")
(vec-push! arith-ops "==")

; n° de l'opération SEND_ARITH du sélecteur (chaîne), -1 sinon
(define (arith-index sel)
  (let ((i 0) (r -1))
    (while (and (< r 0) (< i (vec-len arith-ops)))
      (if (= (strcmp (vec-get arith-ops i) sel) 0) (set! r i))
      (set! i (+ i 1)))
    r))

; sélecteurs envoyés par SEND_SPECIAL (même liste dans 84-stcompiler.st : SpecialSels) ; aucun n'a
; de sens propre au bytecode : le chemin rapide vient de la méthode que la recherche trouve
(define special-sels (vec-new))
(vec-push! special-sels "at:")
(vec-push! special-sels "at:put:")
(vec-push! special-sels "size")
(vec-push! special-sels "basicAt:")
(vec-push! special-sels "basicAt:put:")
(vec-push! special-sels "basicSize")
(vec-push! special-sels "class")
(vec-push! special-sels "\\\\")
(vec-push! special-sels "//")
(vec-push! special-sels "bitAnd:")
(vec-push! special-sels "bitOr:")
(vec-push! special-sels "bitXor:")
(vec-push! special-sels "bitShift:")

(define (special-sel? sel)
  (let ((i 0) (r 0))
    (while (and (not r) (< i (vec-len special-sels)))
      (if (= (strcmp (vec-get special-sels i) sel) 0) (set! r 1))
      (set! i (+ i 1)))
    r))

(define (op-name op) (vec-get op-names op))
(define (op-kind op) (vec-get op-kinds op))
(define (op-length op)
  (let ((k (op-kind op)))
    (cond ((= k k-none) 1) ((= k k-byte) 2) (else 3))))

; effet d'un opcode sur la hauteur de pile ; `y` = nombre d'arguments pour les envois
(define (op-delta op y)
  (cond ((<= op op-push-outer) 1)
        ((= op op-push-block) 1)
        ((or (= op op-test-class) (= op op-push-ivar-of) (= op op-push-context)) 1)
        ((= op op-pop) -1)
        ((= op op-dup) 1)
        ((or (= op op-send) (= op op-super-send) (= op op-send-special)) (- 0 y))
        ((or (= op op-send-arith) (= op op-int-arith)) -1)
        ((or (= op op-return-top) (= op op-block-return)) -1)
        ((or (= op op-jump-false) (= op op-jump-true)) -1)
        (else 0)))

; --- CompiledMethod : [nargs][ntemps][pile][littéraux][octets][sélecteur][classe][primitive]
;     [source][lines][tempNames] — lines = Array (position, ligne relative à l'en-tête, …) quand la
;     ligne change ; tempNames = nom de chaque case du contexte (arguments puis temporaires) ou nil
(define m-nargs 0)
(define m-ntemps 1)
(define m-stack 2)
(define m-lits 3)
(define m-code 4)
(define m-sel 5)
(define m-owner 6)
(define m-prim 7)
(define m-source 8)
(define m-lines 9)
(define m-names 10)
; jitState (31-stjit) : nil, entrées comptées, -1 non compilable, ou -(entrée + 1) ; défini ici, avant
; tout code exécuté, pour être plié en constante (défini dans 31-stjit, il était lu comme une variable
; à chaque activation)
(define m-jit 11)
(define m-size 12)

(define (meth-nargs m) (int-val (oop-at m m-nargs)))
(define (meth-ntemps m) (int-val (oop-at m m-ntemps)))
(define (meth-stack m) (int-val (oop-at m m-stack)))
(define (meth-lits m) (oop-at m m-lits))
(define (meth-code m) (oop-at m m-code))
(define (meth-sel m) (oop-at m m-sel))
(define (meth-owner m) (oop-at m m-owner))
(define (meth-prim m) (int-val (oop-at m m-prim)))
(define (meth-lit m i) (oop-at (meth-lits m) i))

; --- assembleur
(struct asm nargs ntemps code lits depth maxd lines names)

(define (asm-new nargs ntemps)
  (let ((a (ralloc (sizeof asm))))
    (set-asm-nargs! a nargs)
    (set-asm-ntemps! a ntemps)
    (set-asm-code! a (rsb-new))
    (set-asm-lits! a (rvec-new))
    (set-asm-depth! a 0)
    (set-asm-maxd! a 0)
    (set-asm-lines! a (rvec-new))
    (set-asm-names! a (rvec-new))
    a))

; note la ligne (relative) des bytecodes émis à partir d'ici, si elle change
(define (asm-note-line! a line)
  (let ((v (asm-lines a)))
    (if (and (> line 0) (or (= (vec-len v) 0) (!= (vec-get v (- (vec-len v) 1)) line)))
        (begin (vec-push! v (asm-pc a)) (vec-push! v line)))))

; nom (chaîne C) de la case `idx` du contexte
(define (asm-name! a idx name)
  (let ((v (asm-names a)))
    (while (<= (vec-len v) idx) (vec-push! v 0))
    (vec-set! v idx name)))

(define (asm-pc a) (sb-len (asm-code a)))

; ajoute (ou retrouve, par identité) un littéral ; renvoie son indice
(define (asm-lit! a o)
  (let ((v (asm-lits a)) (i 0) (found -1))
    (while (< i (vec-len v))
      (if (= (vec-get v i) o) (set! found i))
      (set! i (+ i 1)))
    (if (< found 0) (vec-push! v o) found)))

; émet `op` avec ses opérandes (x, y) ; renvoie la position du premier opérande
(define (asm-op! a op x y)
  (let ((k (op-kind op)) (c (asm-code a)))
    (sb-putc! c op)
    (let ((pos (sb-len c)))
      (cond ((= k k-byte) (sb-putc! c x))
            ((= k k-pair) (sb-putc! c x) (sb-putc! c y))
            ((= k k-addr) (sb-putc! c (& x 255)) (sb-putc! c (>> x 8))))
      (set-asm-depth! a (+ (asm-depth a) (op-delta op y)))
      (if (> (asm-depth a) (asm-maxd a)) (set-asm-maxd! a (asm-depth a)))
      pos)))

; saut en avant : l'adresse est fixée plus tard par asm-patch!
(define (asm-jump-fwd! a op) (asm-op! a op 0 0))

; fait pointer le saut dont l'opérande est en `pos` vers la position courante
(define (asm-patch! a pos)
  (let ((here (asm-pc a)) (d (sbuf-data (asm-code a))))
    (aset! u8 d pos (& here 255))
    (aset! u8 d (+ pos 1) (>> here 8))
    here))

; réserve au moins `n` cases de pile
(define (asm-reserve! a n)
  (if (> n (asm-maxd a)) (set-asm-maxd! a n)))

(define (asm-finish! a sel owner)
  (let ((m (oop-alloc cls-method fmt-ptr m-size))
        (code (new-sized cls-bytearray (asm-pc a)))
        (lits (array-new (vec-len (asm-lits a))))
        (lines (array-new (vec-len (asm-lines a))))
        (names (array-new (vec-len (asm-names a))))
        (i 0))
    (while (< i (vec-len (asm-lines a)))
      (oop-at-put! lines i (st-int (vec-get (asm-lines a) i)))
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i (vec-len (asm-names a)))
      (let ((nm (vec-get (asm-names a) i)))
        (oop-at-put! names i (if nm (st-string nm) st-nil)))
      (set! i (+ i 1)))
    (set! i 0)
    (memcpy (+ code 24) (sbuf-data (asm-code a)) (asm-pc a))
    (while (< i (vec-len (asm-lits a)))
      (oop-at-put! lits i (vec-get (asm-lits a) i))
      (set! i (+ i 1)))
    (oop-at-put! m m-nargs (st-int (asm-nargs a)))
    (oop-at-put! m m-ntemps (st-int (asm-ntemps a)))
    (oop-at-put! m m-stack (st-int (+ (asm-maxd a) 2)))
    (oop-at-put! m m-lits lits)
    (oop-at-put! m m-code code)
    (oop-at-put! m m-sel sel)
    (oop-at-put! m m-owner owner)
    (oop-at-put! m m-prim (st-int 0))
    (oop-at-put! m m-source st-nil)
    (oop-at-put! m m-lines lines)
    (oop-at-put! m m-names names)
    m))

; --- désassembleur : écrit dans un tampon
(define (sb-oop! b o) (sb-putn! b (+ o 24) (oop-size o)))

(define (sb-pad! b n width)
  (let ((d 1) (x n))
    (while (>= x 10) (set! d (+ d 1)) (set! x (/ x 10)))
    (while (< d width) (sb-putc! b 48) (set! d (+ d 1)))
    (sb-uint! b n)))

; représentation d'un littéral
(define (sb-literal! b o)
  (cond ((int? o) (sb-int! b (int-val o)))
        ((= (oop-class o) cls-symbol) (sb-putc! b 35) (sb-oop! b o))
        ((= (oop-class o) cls-string) (sb-putc! b 39) (sb-oop! b o) (sb-putc! b 39))
        ((= (oop-class o) cls-method) (sb-puts! b "<block>"))
        (else (sb-puts! b "<obj>"))))

(define (op-has-literal? op)
  (or (= op op-push-lit) (= op op-push-global) (= op op-store-global)
      (= op op-send) (= op op-super-send) (= op op-push-block) (= op op-send-arith)
      (= op op-send-special) (= op op-int-arith)))

; une ligne par instruction : `0003 SEND 0 1 ; #foo:`
(define (disasm-method! b m)
  (let ((code (meth-code m)) (pc 0))
    (while (< pc (oop-size code))
      (let ((op (oop-byte-at code pc)) (a (oop-byte-at code (+ pc 1))) (c (oop-byte-at code (+ pc 2))))
        (sb-pad! b pc 4)
        (sb-putc! b 32)
        (sb-puts! b (op-name op))
        (let ((k (op-kind op)))
          (cond ((= k k-byte) (sb-putc! b 32) (sb-uint! b a))
                ((= k k-pair) (sb-putc! b 32) (sb-uint! b a) (sb-putc! b 32) (sb-uint! b c))
                ((= k k-addr) (sb-putc! b 32) (sb-uint! b (+ a (<< c 8))))))
        (if (op-has-literal? op)
            (begin (sb-puts! b " ; ") (sb-literal! b (meth-lit m a))))
        (sb-putc! b 10)
        (set! pc (+ pc (op-length op)))))
    b))

; affiche le listing de la méthode (débogage)
(define (st-disasm m) (st-puts (sb-str (disasm-method! (sb-new) m))))
