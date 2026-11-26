; Vérification et gel des méthodes (plan des vats légers, étape 1, point 1).
;
; L'interpréteur fait confiance aux bytecodes : il ne vérifie ni les indices (littéraux,
; temporaires, variables d'instance, contextes englobants), ni les cibles de sauts, ni la nature des
; littéraux, ni la profondeur de la pile. Toute méthode qui devient exécutable passe donc d'abord ici :
; installation (compilateur du runtime, prim 238), do-its exécutés (prims 141 et 242, chargeur), et
; récursivement ses blocs (littéraux de PUSH_BLOCK, avec la chaîne de leurs contextes englobants).
; Une méthode acceptée est gelée (bit meta-frozen de la méta), avec ses bytecodes, son tableau de
; littéraux et ses tables de débogage : les primitives d'écriture la refusent ensuite, si bien qu'elle
; reste telle qu'elle a été vérifiée. Gelée = vérifiée : l'activation d'un bloc exige une méthode
; gelée. Message de refus dans vf-msg.
;
; Écritures interdites dans un champ structurel (STORE_IVAR, setter rapide) : les champs que le
; runtime lit à leur place fixe (CompiledMethod, Context, BlockClosure sauf le sélecteur, Character,
; et les 9 cases d'une classe pour une méthode du côté classe), aussi dans une sous-classe.

; bit « gelé » de la méta (le format n'utilise que les bits 0 et 1 : oop-fmt masque par 3)
(define meta-frozen 8)
(define (frozen? o) (and (not (int? o)) (& (load (+ o 16)) meta-frozen)))
(define (freeze! o) (if (and (not (int? o)) (!= o st-nil)) (store (+ o 16) (| (load (+ o 16)) meta-frozen))))
(define (vf-in? x lo hi) (and (>= x lo) (<= x hi)))

(define vf-msg "")
(define (vf-fail! msg) (set! vf-msg msg) 0)

; profondeur de pile à chaque position (-1 : pas encore atteinte), début d'instruction ; tampons
; réutilisés (une méthode à la fois : les blocs sont vérifiés après leur méthode)
(define vf-cap 0)
(define vf-depth 0)
(define vf-start 0)
(define (vf-ensure! n)
  (if (> n vf-cap)
      (begin
        (set! vf-cap (max n 1024))
        (set! vf-depth (xmalloc (* 8 vf-cap)))
        (set! vf-start (xmalloc (+ vf-cap 16))))))

; chaîne des contextes englobants d'un bloc : nombre de cases (arguments et temporaires) de chacun,
; le plus proche d'abord ; vf-chain-n = profondeur (0 pour une méthode)
(define vf-chain-max 64)
(define vf-chain (xmalloc (* 8 vf-chain-max)))
(define vf-chain-n 0)

(define (vf-sym? o) (and (not (int? o)) (= (oop-class o) cls-symbol)))
(define (vf-int? o) (int? o))

; `c` hérite de (ou est) `a` (au plus 10 000 superclasses : une boucle ne bloque pas)
(define (vf-inherits? c a)
  (let ((k 0) (r 0))
    (while (and (not r) (< k 10000) (not (int? c)) (!= c st-nil))
      (if (= c a) (set! r 1))
      (set! c (oop-at c cls-super))
      (set! k (+ k 1)))
    r))

; association (globale ou variable de classe), sous-classe comprise
(define (vf-assoc? o) (and (not (int? o)) (class-obj? (oop-class o)) (vf-inherits? (oop-class o) cls-assoc)))

; nombre de champs fixes des instances de la classe c (-1 si c n'est pas une vraie classe)
(define (vf-fixed c)
  (if (and (class-obj? c) (vf-int? (oop-at c cls-fixed)) (>= (class-fixed c) 0)) (class-fixed c) -1))

; nombre de champs structurels en tête des instances de c (écriture refusée)
(define (vf-structural c)
  (cond ((= (oop-class c) cls-metaclass) cls-slots)
        ((vf-inherits? c cls-method) m-size)
        ((vf-inherits? c cls-context) c-fixed)
        ((vf-inherits? c cls-block) 3)
        ((vf-inherits? c cls-character) 1)
        (else 0)))

; tableau d'objets (Array) ou nil
(define (vf-array-or-nil? o) (or (= o st-nil) (and (not (int? o)) (= (oop-class o) cls-array))))

; vérifie `m` pour des receveurs de la classe `cls` ; `block` : 1 pour un bloc ; 1 si elle est
; correcte (et alors gelée, ses blocs aussi), sinon 0 (vf-msg)
(define (method-verify! m cls block)
  (cond
    ((or (int? m) (!= (oop-class m) cls-method) (!= (oop-fmt m) fmt-ptr) (< (oop-size m) m-size))
     (vf-fail! "not a CompiledMethod"))
    ((not (class-obj? cls)) (vf-fail! "no class"))
    ((not (and (vf-int? (oop-at m m-nargs)) (vf-int? (oop-at m m-ntemps)) (vf-int? (oop-at m m-stack))
                (vf-int? (oop-at m m-prim))))
     (vf-fail! "numArgs, numTemps, stackSize and primitive must be integers"))
    ((not (and (vf-in? (meth-nargs m) 0 255) (vf-in? (meth-ntemps m) 0 255) (vf-in? (meth-stack m) 0 1000)))
     (vf-fail! "numArgs, numTemps or stackSize out of range"))
    ((not (bytes-obj? (meth-code m))) (vf-fail! "bytecodes must be a byte object"))
    ((not (vf-in? (oop-size (meth-code m)) 1 65535)) (vf-fail! "bad bytecode size"))
    ((not (vf-array-or-nil? (meth-lits m))) (vf-fail! "literals must be an Array"))
    ((not (or (= (meth-sel m) st-nil) (vf-sym? (meth-sel m)))) (vf-fail! "selector must be a Symbol"))
    ((not (or (= (meth-owner m) st-nil) (class-obj? (meth-owner m)))) (vf-fail! "methodClass must be a class"))
    ((not (vf-array-or-nil? (oop-at m m-lines))) (vf-fail! "lines must be an Array"))
    ((not (vf-array-or-nil? (oop-at m m-names))) (vf-fail! "tempNames must be an Array"))
    ((< (vf-fixed cls) 0) (vf-fail! "bad class"))
    ((not (vf-quick-ok? m cls)) 0)
    ((not (vf-code-ok? m cls block)) 0)
    ((not (vf-blocks-ok? m cls)) 0)
    (else
      (if (not (frozen? m)) (oop-at-put! m m-jit st-nil))
      (freeze! m)
      (freeze! (meth-code m))
      (freeze! (meth-lits m))
      (freeze! (oop-at m m-lines))
      (freeze! (oop-at m m-names))
      1)))

; méthode rapide (primitive négative, exécutée par quick! sans contexte)
(define (vf-quick-ok? m cls)
  (let ((p (meth-prim m)) (fixed (vf-fixed cls)))
    (cond ((>= p -1) 1)
          ; ^ivar : quick-getter - i
          ((> p -1000)
           (if (< (- -2 p) fixed) 1 (vf-fail! "quick getter: instance variable out of range")))
          ; ivar := argument : quick-setter - i
          ((!= (meth-nargs m) 1) (vf-fail! "quick setter needs one argument"))
          ((>= (- -1000 p) fixed) (vf-fail! "quick setter: instance variable out of range"))
          ((< (- -1000 p) (vf-structural cls)) (vf-fail! "assignment to a runtime field (read-only)"))
          (else 1))))

(define (vf-lit m k) (oop-at (meth-lits m) k))
(define (vf-nlits m) (if (= (meth-lits m) st-nil) 0 (oop-size (meth-lits m))))

; décodage, indices, littéraux, sauts, profondeur de pile (jusqu'au point fixe : un saut arrière
; peut rendre atteinte une partie déjà parcourue)
(define (vf-code-ok? m cls block)
  (let ((code (meth-code m)) (len (oop-size (meth-code m))) (ok 1) (pc 0)
        (nlits (vf-nlits m)) (nslots (+ (meth-nargs m) (meth-ntemps m)))
        (fixed (vf-fixed cls)) (structural (vf-structural cls)))
    (vf-ensure! (+ len 1))
    (mem-fill! vf-start (/ (+ len 8) 8) 0)
    ; 1. décodage : opcodes connus, opérandes complets, débuts d'instruction
    (while (and ok (< pc len))
      (let ((op (oop-byte-at code pc)))
        (cond ((or (>= op op-count) (= op op-irq-return) (= op op-discard-return))
               (set! ok (vf-fail! "invalid opcode")))
              ((> (+ pc (op-length op)) len) (set! ok (vf-fail! "truncated instruction")))
              (else (aset! u8 vf-start pc 1) (set! pc (+ pc (op-length op)))))))
    ; 2. opérandes
    (set! pc 0)
    (while (and ok (< pc len))
      (let ((op (oop-byte-at code pc)))
        (let ((x (if (> (op-length op) 1) (oop-byte-at code (+ pc 1)) 0))
              (y (if (> (op-length op) 2) (oop-byte-at code (+ pc 2)) 0)))
          (cond
            ((or (= op op-push-lit) (= op op-push-block))
             (if (>= x nlits) (set! ok (vf-fail! "literal index out of range"))
                 (if (and (= op op-push-block) (or (int? (vf-lit m x)) (!= (oop-class (vf-lit m x)) cls-method)))
                     (set! ok (vf-fail! "PUSH_BLOCK literal must be a CompiledMethod")))))
            ((or (= op op-push-global) (= op op-store-global))
             (if (or (>= x nlits) (not (vf-assoc? (vf-lit m x))))
                 (set! ok (vf-fail! "global literal must be an Association"))))
            ((or (= op op-push-temp) (= op op-store-temp))
             (if (>= x nslots) (set! ok (vf-fail! "temporary index out of range"))))
            ((= op op-push-ivar)
             (if (>= x fixed) (set! ok (vf-fail! "instance variable index out of range"))))
            ((= op op-store-ivar)
             (cond ((>= x fixed) (set! ok (vf-fail! "instance variable index out of range")))
                   ((< x structural) (set! ok (vf-fail! "assignment to a runtime field (read-only)")))))
            ((or (= op op-push-outer) (= op op-store-outer))
             (cond ((> x vf-chain-n) (set! ok (vf-fail! "outer context out of range")))
                   ((= x 0) (if (>= y nslots) (set! ok (vf-fail! "outer variable out of range"))))
                   ((>= y (aref vf-chain (- x 1))) (set! ok (vf-fail! "outer variable out of range")))))
            ((or (= op op-send) (= op op-super-send) (= op op-send-arith))
             (cond ((or (>= x nlits) (not (vf-sym? (vf-lit m x)))) (set! ok (vf-fail! "selector literal must be a Symbol")))
                   ((and (= op op-send-arith) (>= y (vec-len arith-ops))) (set! ok (vf-fail! "bad SEND_ARITH operation")))
                   ((and (= op op-super-send) (not (class-obj? (meth-owner m)))) (set! ok (vf-fail! "super send without methodClass")))))
            ((or (= op op-jump) (= op op-jump-false) (= op op-jump-true))
             (let ((t (+ x (<< y 8))))
               (if (or (>= t len) (not (aref u8 vf-start t))) (set! ok (vf-fail! "bad jump target")))))
            ((or (= op op-block-return) (= op op-return-home))
             (cond ((not block) (set! ok (vf-fail! "block return outside a block")))
                   ((and (= op op-return-home)
                         (or (>= (+ pc 1) len) (!= (oop-byte-at code (+ pc 1)) op-block-return)))
                    (set! ok (vf-fail! "RETURN_HOME must be followed by BLOCK_RETURN"))))))
          (set! pc (+ pc (op-length op))))))
    ; 3. profondeur de pile
    (if ok (vf-depth-ok? m code len) 0)))

(define (vf-set-depth! t d)
  (let ((old (aref vf-depth t)))
    (cond ((< old 0) (aset! vf-depth t d) 2)
          ((= old d) 1)
          (else 0))))

; profondeur jamais négative, au plus stackSize - 2 (marge du retour non local), la même par tous les
; chemins ; aucun chemin ne tombe au bout du code
(define (vf-depth-ok? m code len)
  (let ((ok 1) (again 1) (limit (- (meth-stack m) 2)) (i 0))
    (while (< i len) (aset! vf-depth i -1) (set! i (+ i 1)))
    (aset! vf-depth 0 0)
    (while (and ok again)
      (set! again 0)
      (let ((pc 0) (d -1))
        (while (and ok (< pc len))
          (let ((known (aref vf-depth pc)))
            (cond ((>= known 0)
                   (if (and (>= d 0) (!= d known)) (set! ok (vf-fail! "inconsistent stack depth")))
                   (set! d known))
                  ((>= d 0) (aset! vf-depth pc d))))
          (let ((op (oop-byte-at code pc)))
            (let ((n (+ pc (op-length op))))
              (if (and ok (>= d 0))
                  (let ((y (if (= (op-kind op) k-pair) (oop-byte-at code (+ pc 2)) 0)))
                    ; ce que l'instruction consomme
                    (let ((need (cond ((or (= op op-send) (= op op-super-send)) (+ y 1))
                                      ((= op op-send-arith) 2)
                                      ((or (= op op-pop) (= op op-dup) (= op op-return-top) (= op op-block-return)
                                           (= op op-return-home) (= op op-jump-false) (= op op-jump-true)
                                           (= op op-store-temp) (= op op-store-ivar) (= op op-store-global)
                                           (= op op-store-outer))
                                       1)
                                      (else 0))))
                      (if (< d need) (set! ok (vf-fail! "stack underflow"))))
                    (set! d (+ d (op-delta op y)))
                    (if (> d limit) (set! ok (vf-fail! "stack deeper than stackSize")))
                    (if ok
                        (cond
                          ((or (= op op-jump) (= op op-jump-false) (= op op-jump-true))
                           (let ((t (+ (oop-byte-at code (+ pc 1)) (<< (oop-byte-at code (+ pc 2)) 8))))
                             (let ((r (vf-set-depth! t d)))
                               (cond ((= r 0) (set! ok (vf-fail! "inconsistent stack depth")))
                                     ((and (= r 2) (<= t pc)) (set! again 1)))))
                           (if (= op op-jump) (set! d -1)))
                          ((or (= op op-return-top) (= op op-return-self) (= op op-block-return)) (set! d -1))))))
              (set! pc n))))
        (if (and ok (>= d 0)) (set! ok (vf-fail! "code falls off the end")))))
    ok))

; blocs (littéraux de PUSH_BLOCK) : vérifiés avec la chaîne de leurs contextes englobants
(define (vf-blocks-ok? m cls)
  (let ((code (meth-code m)) (len (oop-size (meth-code m))) (pc 0) (ok 1))
    (while (and ok (< pc len))
      (let ((op (oop-byte-at code pc)))
        (if (= op op-push-block)
            (if (>= vf-chain-n vf-chain-max)
                (set! ok (vf-fail! "blocks nested too deeply"))
                (let ((b (vf-lit m (oop-byte-at code (+ pc 1)))))
                  (vf-chain-push! (+ (meth-nargs m) (meth-ntemps m)))
                  (set! ok (method-verify! b cls 1))
                  (vf-chain-pop!))))
        (set! pc (+ pc (op-length op)))))
    ok))

(define (vf-chain-push! n)
  ; décale : le plus proche en tête
  (let ((i vf-chain-n))
    (while (> i 0) (aset! vf-chain i (aref vf-chain (- i 1))) (set! i (- i 1))))
  (aset! vf-chain 0 n)
  (set! vf-chain-n (+ vf-chain-n 1)))
(define (vf-chain-pop!)
  (let ((i 0))
    (while (< i (- vf-chain-n 1)) (aset! vf-chain i (aref vf-chain (+ i 1))) (set! i (+ i 1))))
  (set! vf-chain-n (- vf-chain-n 1)))

; méthode (pas un bloc) pour des receveurs de cls : chaîne remise à zéro
(define (method-verify-top! m cls)
  (set! vf-chain-n 0)
  (method-verify! m cls 0))

; installe m sous sel dans c après l'avoir vérifiée ; 1, ou 0 (vf-msg)
(define (method-install! c sel m)
  (if (method-verify-top! m c)
      (begin (class-add-method! c sel m) 1)
      0))
