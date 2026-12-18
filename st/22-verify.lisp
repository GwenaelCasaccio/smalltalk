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
; Process sauf name, env, sysResult, onTerminated, et les 9 cases d'une classe pour une méthode du
; côté classe), aussi dans une sous-classe. Les mêmes champs sont refusés aux primitives réflexives
; (runtime-field?, point 2), sauf ceux d'une CompiledMethod non gelée.

; bit « gelé » de la méta (le format n'utilise que les bits 0 et 1 : oop-fmt masque par 3)
(define meta-frozen 8)
(define (frozen? o) (and (ptr? o) (& (load (+ o 16)) meta-frozen)))
(define (freeze! o) (if (and (ptr? o) (!= o st-nil)) (store (+ o 16) (| (load (+ o 16)) meta-frozen))))
; tables d'une classe que le runtime lit sans les vérifier (dictionnaire de méthodes, noms des
; variables d'instance, variables de classe) : gelées dès qu'elles sont installées (vats légers,
; étape 5) ; le runtime les écrit toujours (oop-at-put! ne regarde pas le gel), aucune primitive
; Smalltalk ne le peut plus (at:put:, replaceFrom:…, become)
(define (frozen-table o) (freeze! o) o)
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

(define (vf-sym? o) (and (ptr? o) (= (oop-class o) cls-symbol)))
(define (vf-int? o) (int? o))

; `c` hérite de (ou est) `a` (au plus 10 000 superclasses : une boucle ne bloque pas)
(define (vf-inherits? c a)
  (let ((k 0) (r 0))
    (while (and (not r) (< k 10000) (ptr? c) (!= c st-nil))
      (if (= c a) (set! r 1))
      (set! c (oop-at c cls-super))
      (set! k (+ k 1)))
    r))

; association (globale ou variable de classe), sous-classe comprise
(define (vf-assoc? o) (and (ptr? o) (class-obj? (oop-class o)) (vf-inherits? (oop-class o) cls-assoc)))

; nombre de champs fixes des instances de la classe c (-1 si c n'est pas une vraie classe)
(define (vf-fixed c)
  (if (and (class-obj? c) (vf-int? (oop-at c cls-fixed)) (>= (class-fixed c) 0)) (class-fixed c) -1))

; genre structurel des instances de la classe c (0 : aucun champ du runtime), calculé une fois par
; méthode vérifiée ; c = classe de la méthode (une métaclasse pour une méthode du côté classe)
; classe Process (créée par le noyau, 70-process.st ; retenue au premier besoin, racine du GC)
(define cls-process 0)
(define (process-class)
  (if (= cls-process 0) (set! cls-process (find-class "Process")))
  cls-process)

(define (vf-ro-kind c)
  (cond ((= (oop-class c) cls-metaclass) 1)
        ((vf-inherits? c cls-method) 2)
        ((vf-inherits? c cls-context) 3)
        ((vf-inherits? c cls-block) 4)
        ((vf-inherits? c cls-character) 5)
        ((vf-inherits? c (process-class)) 6)
        ((and (!= (smirror-class) 0) (vf-inherits? c (smirror-class))) 7)
        ((and (!= (capa-class) 0) (vf-inherits? c (capa-class))) 7)
        ((and (!= (pcell-class) 0) (vf-inherits? c (pcell-class))) 7)
        ((and (!= (vatsyms-class) 0) (vf-inherits? c (vatsyms-class))) 7)
        ((and (!= (vat-class) 0) (vf-inherits? c (vat-class))) 8)
        (else 0)))
; champ i (à partir de 0) en lecture seule pour ce genre : écriture par STORE_IVAR (ou un setter
; rapide) refusée
(define (vf-ro? kind i)
  (cond ((= kind 0) 0)
        ((= kind 1) (< i cls-slots))
        ((= kind 2) (< i m-size))
        ((= kind 3) (< i c-fixed))
        ((= kind 4) (< i 3))
        ((= kind 5) (< i 1))
        ((= kind 7) 1)
        ((= kind 8) (or (= i 0) (= i vat-gcwork)))
        (else (or (and (< i 8) (!= i 3)) (>= i 11)))))

; Champ nommé i (à partir de 0) de l'objet o que le runtime lit à sa place fixe sans le vérifier :
; écriture refusée par les primitives réflexives (instVarAt:put:, atomiques, remplissage de la base
; objet). Les 9 cases d'une classe ou d'une métaclasse (sauf superclasse := nil : fin de la chaîne
; de recherche, comme Object ; `v` = valeur écrite, -1 si inconnue), `sender pc sp method receiver
; outer` d'un contexte, `outerContext method receiver` d'une closure (pas le sélecteur), la valeur
; d'un caractère, et d'un processus `ctx priority state seq sem main mask vat allocated allocBudget gcWork port` (pas `name`, `env`,
; `sysResult`, `onTerminated`, que le noyau écrit). Une CompiledMethod non gelée reste modifiable :
; elle est vérifiée avant de servir (et gelée, donc refusée ensuite). Un Semaphore aussi : le runtime
; tient un compte qui n'est pas un entier pour 0 (sem-signals).
(define (runtime-field? o i v)
  (cond ((imm? o) 0)
        ((class-obj? o) (and (< i cls-slots) (not (and (= i cls-super) (= v st-nil)))))
        (else (let ((k (vf-ro-kind (oop-class o))))
                (and (!= k 2) (vf-ro? k i))))))

; objets que seul le runtime crée (point 2) : classes et métaclasses (prim 74), contextes,
; processus (prim 110), symboles (internés, gelés : point 3 ; shallowCopy rend le symbole) ; basicNew, basicNew: et shallowCopy les refusent (une copie ou une instance
; vide serait prise par les primitives pour un vrai contexte, un vrai processus, une vraie classe :
; primRestart d'un Context basicNew bouclait sans fin, la copie d'un processus reprenait sa pile)
; (sous-classes de Context et de Process refusées par la prim 74 : test exact, basicNew est chaud)
(define (runtime-made-class? c)
  (and (ptr? c) (or (= (oop-class c) cls-metaclass) (= c cls-context) (= c cls-symbol) (= c (process-class)) (= c cls-smirror) (= c (vatsyms-class)) (= c cls-capa) (and (!= cls-pcell 0) (= c cls-pcell)) (and (!= cls-proxy 0) (= c cls-proxy)))))
(define (runtime-made? o) (and (ptr? o) (or (class-obj? o) (runtime-made-class? (oop-class o)))))

; Forme fixée par le runtime (point 4) : classes dont le runtime lit les instances à des places
; fixes, et leurs ancêtres (une variable ajoutée à Object décalerait les champs de toutes) : les
; classes créées par l'amorçage (cls-*), et celles que le noyau définit pour le runtime (Process,
; Semaphore, Message, Screen, Rect) une fois leurs variables déclarées. Ni variable ajoutée (prim 77,
; chargeur), ni changement de forme (prim 186), ni redéfinition sous une autre superclasse (prim 74) :
; les instances existantes ne seraient pas migrées, ou le runtime les lirait mal.
(define (shape-fixed? c)
  (and (class-obj? c) (!= (oop-class c) cls-metaclass)
       (or (vf-inherits? cls-undefined c) (vf-inherits? cls-true c) (vf-inherits? cls-false c)
           (vf-inherits? cls-smallint c) (vf-inherits? cls-float c) (vf-inherits? cls-lpi c) (vf-inherits? cls-array c) (vf-inherits? cls-string c)
           (vf-inherits? cls-symbol c) (vf-inherits? cls-bytearray c) (vf-inherits? cls-method c)
           (vf-inherits? cls-context c) (vf-inherits? cls-block c) (vf-inherits? cls-assoc c)
           (vf-inherits? cls-character c) (vf-inherits? cls-class c) (vf-inherits? cls-metaclass c)
           (and (> (class-fixed c) 0)
                (or (= c (process-class)) (= c (find-class "Semaphore")) (= c (find-class "Message"))
                    (= c (find-class "Screen")) (= c (find-class "Rect")) (= c (smirror-class))
                    (= c (vatsyms-class)) (= c (vat-class)) (= c (capa-class)) (= c (pcell-class)) (= c (proxy-class)))))))

; tableau d'objets (Array) ou nil
(define (vf-array-or-nil? o) (or (= o st-nil) (and (ptr? o) (= (oop-class o) cls-array))))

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
    ((not (vf-prim-ok? m)) 0)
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

; primitive (numéro positif) : déclarée dans la table des primitives (21-primtable) ; une primitive
; d'autorité (genre non nul) seulement sous le miroir de structure racine : `install-authority`, posé
; par les primitives d'installation (143, 238) d'après le miroir qu'on leur passe, vaut 1 pour les
; installations du runtime lui-même (amorçage, chargeur du noyau). Plan « sans globales, primitives
; explicites », étape 2.
(define install-authority 1)
(define (vf-prim-ok? m)
  (let ((p (meth-prim m)))
    (cond ((<= p 0) 1)
          ((= (prim-name-of p) 0) (vf-fail! "undeclared primitive"))
          ((and (!= (prim-genre-of p) 0) (= install-authority 0))
           (vf-fail! "authority primitive needs the root structure mirror"))
          (else 1))))

; méthode rapide (primitive négative, exécutée par quick! sans contexte)
(define (vf-quick-ok? m cls)
  (let ((p (meth-prim m)) (fixed (vf-fixed cls)))
    (cond ((>= p -1) 1)
          ; constante : quick-const - k (30-interp) ; k ≥ 3 : littéral k - 3
          ((<= p -1000000)
           (let ((k (- -1000000 p)))
             (cond ((< k 3) 1)
                   ((< (- k 3) (vf-nlits m)) 1)
                   (else (vf-fail! "quick constant: literal index out of range")))))
          ; ^ivar : quick-getter - i
          ((> p -1000)
           (if (< (- -2 p) fixed) 1 (vf-fail! "quick getter: instance variable out of range")))
          ; ivar := argument : quick-setter - i
          ((!= (meth-nargs m) 1) (vf-fail! "quick setter needs one argument"))
          ((>= (- -1000 p) fixed) (vf-fail! "quick setter: instance variable out of range"))
          ((vf-ro? (vf-ro-kind cls) (- -1000 p)) (vf-fail! "assignment to a runtime field (read-only)"))
          (else 1))))

(define (vf-lit m k) (oop-at (meth-lits m) k))
(define (vf-nlits m) (if (= (meth-lits m) st-nil) 0 (oop-size (meth-lits m))))

; décodage, indices, littéraux, sauts, profondeur de pile (jusqu'au point fixe : un saut arrière
; peut rendre atteinte une partie déjà parcourue)
; bytecodes des méthodes optimisées (op-first-optimized…) acceptés : seulement pendant la
; vérification d'une méthode que l'optimiseur lie (opt-prim!, 32-optimized)
(define vf-allow-optimized 0)

(define (vf-code-ok? m cls block)
  (let ((code (meth-code m)) (len (oop-size (meth-code m))) (ok 1) (pc 0)
        (nlits (vf-nlits m)) (nslots (+ (meth-nargs m) (meth-ntemps m)))
        (fixed (vf-fixed cls)) (rokind (vf-ro-kind cls)))
    (vf-ensure! (+ len 1))
    (mem-fill! vf-start (/ (+ len 8) 8) 0)
    ; 1. décodage : opcodes connus, opérandes complets, débuts d'instruction
    (while (and ok (< pc len))
      (let ((op (oop-byte-at code pc)))
        (cond ((or (>= op op-count) (= op op-irq-return) (= op op-discard-return))
               (set! ok (vf-fail! "invalid opcode")))
              ((and (>= op op-first-optimized) (not vf-allow-optimized))
               (set! ok (vf-fail! "optimized-method opcode outside an optimized method")))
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
            ((or (= op op-push-temp) (= op op-store-temp) (= op op-push-ivar-of) (= op op-store-ivar-of))
             (if (>= x nslots) (set! ok (vf-fail! "temporary index out of range"))))
            ((= op op-test-class)
             (if (or (>= x nlits) (not (class-obj? (vf-lit m x)))) (set! ok (vf-fail! "TEST_CLASS literal must be a class"))))
            ((= op op-push-ivar)
             (if (>= x fixed) (set! ok (vf-fail! "instance variable index out of range"))))
            ((= op op-store-ivar)
             (cond ((>= x fixed) (set! ok (vf-fail! "instance variable index out of range")))
                   ((vf-ro? rokind x) (set! ok (vf-fail! "assignment to a runtime field (read-only)")))))
            ((or (= op op-push-outer) (= op op-store-outer))
             (cond ((> x vf-chain-n) (set! ok (vf-fail! "outer context out of range")))
                   ((= x 0) (if (>= y nslots) (set! ok (vf-fail! "outer variable out of range"))))
                   ((>= y (aref vf-chain (- x 1))) (set! ok (vf-fail! "outer variable out of range")))))
            ((or (= op op-send) (= op op-super-send) (= op op-send-arith) (= op op-send-special) (= op op-int-arith))
             (cond ((or (>= x nlits) (not (vf-sym? (vf-lit m x)))) (set! ok (vf-fail! "selector literal must be a Symbol")))
                   ((and (or (= op op-send-arith) (= op op-int-arith)) (>= y (vec-len arith-ops))) (set! ok (vf-fail! "bad SEND_ARITH operation")))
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
                    (let ((need (cond ((or (= op op-send) (= op op-super-send) (= op op-send-special)) (+ y 1))
                                      ((or (= op op-send-arith) (= op op-int-arith)) 2)
                                      ((or (= op op-pop) (= op op-dup) (= op op-return-top) (= op op-block-return)
                                           (= op op-return-home) (= op op-jump-false) (= op op-jump-true)
                                           (= op op-store-temp) (= op op-store-ivar) (= op op-store-global)
                                           (= op op-store-outer) (= op op-test-class) (= op op-store-ivar-of))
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

; méthode scellée (plan « sans globales, primitives explicites », étape 4) : la méthode que la classe
; trouve pour sel porte une primitive d'un chemin rapide (prim-fast?, 21-primtable) que la nouvelle ne
; garde pas ; le chemin rapide l'ignorerait (SEND_ARITH ne cherche pas la méthode)
(define (sealed-conflict? c sel m)
  (let ((old (lookup c sel)))
    (and (ptr? old) (= (oop-class old) cls-method) (prim-fast? (meth-prim old)) (!= (meth-prim m) (meth-prim old)))))

; installe m sous sel dans c après l'avoir vérifiée ; 1, ou 0 (vf-msg)
(define (method-install! c sel m)
  (cond ((sealed-conflict? c sel m) (vf-fail! "sealed method (fast path): a redefinition must keep its primitive"))
        ((method-verify-top! m c) (class-add-method! c sel m) (opt-invalidate-selector! sel) 1)
        (else 0)))

; --- changements de forme sûrs (classes ordinaires)
; Une classe est « utilisée » (bit meta-used de sa méta) dès qu'elle a eu une instance (new-instance,
; new-sized) ou une sous-classe (class-define!) : ajouter des variables à une classe qui ne l'est pas
; ne demande rien d'autre ; sinon class-add-ivars! migre ses instances (variables ajoutées à la fin :
; les méthodes restent justes), et refuse si elle a des sous-classes (leurs variables se décaleraient :
; passer par le Deployer, qui recompile tout le sous-arbre).
(define meta-used 4)
(define (class-note-used! c) (store (+ c 16) (| (load (+ c 16)) meta-used)))
(define (class-used? c) (& (load (+ c 16)) meta-used))

; nombre de variables d'instance dont la méthode a besoin (plus grand indice lu ou écrit + 1), blocs
; compris ; m est vérifiée (décodage sûr)
(define (meth-ivars-needed m)
  (let ((p (meth-prim m)) (r 0))
    (cond ((and (< p -1) (> p -1000)) (set! r (- -1 p)))
          ((and (<= p -1000) (> p -1000000)) (set! r (- -999 p))))
    (let ((code (meth-code m)) (pc 0))
      (if (ptr? code)
          (let ((len (oop-size code)))
            (while (< pc len)
              (let ((op (oop-byte-at code pc)))
                (cond ((or (= op op-push-ivar) (= op op-store-ivar))
                       (set! r (max r (+ 1 (oop-byte-at code (+ pc 1))))))
                      ((= op op-push-block)
                       (let ((b (vf-lit m (oop-byte-at code (+ pc 1)))))
                         (if (and (ptr? b) (= (oop-class b) cls-method))
                             (set! r (max r (meth-ivars-needed b)))))))
                (set! pc (+ pc (op-length op))))))))
    r))

; sous-classe de c dans le tas (parcours ; opération rare), ou 0
(define (class-some-subclass c)
  (if (= gc-phase 2) (gc-sweep-step! sth-end))
  (let ((o (heap-first)) (r 0))
    (while (and o (not r))
      (if (and (class-obj? o) (!= (oop-class o) cls-metaclass) (= (class-super o) c)) (set! r o))
      (set! o (heap-after o)))
    r))

; place de la spécification de la classe c dans specs, ou -1 (reshape-index, 47-reflect)
; nouvelle taille des instances de c d'après specs (sa taille actuelle si elle n'y est pas)
(define (reshape-new-fixed specs c)
  (let ((k (reshape-index specs c)))
    (if (< k 0) (class-fixed c) (oop-size (oop-at (oop-at specs k) 1)))))

; La prim 186 seule ne recompile rien : un changement de forme qui rapetisse des instances laisserait
; des méthodes écrire au-delà de leur fin. Refusé (0) si une sous-classe d'une classe changée qui
; n'est pas dans specs (une classe retirée encore vivante : le Deployer ne la connaît plus) aurait
; des instances plus petites que la nouvelle forme, si une classe deviendrait plus petite que sa
; superclasse, ou si un contexte ou une
; closure exécute une méthode d'une classe changée qui a besoin de plus de variables que la nouvelle
; forme n'en donne ; les méthodes de la table dans ce cas sont retirées après la migration
; (reshape-drop-stale!) : le Deployer les recompile depuis leurs sources.
(define (reshape-safe? argc)
  ; le parcours voit aussi les morts pas encore collectés (contextes, closures, classes retirées) :
  ; s'il trouve quelque chose, collecte complète puis second parcours (specs relue : une collecte
  ; mineure déplace les jeunes)
  (if (reshape-safe-scan? (arg! argc 1))
      1
      (begin (gc-full!) (reshape-safe-scan? (arg! argc 1)))))
(define (reshape-safe-scan? specs)
  (if (= gc-phase 2) (gc-sweep-step! sth-end))
  (let ((ok 1) (i 0))
    (while (and ok (< i (oop-size specs)))
      (let ((sp (oop-at specs i)))
        (let ((s (if (= (oop-at sp 3) st-nil) (class-super (oop-at sp 0)) (oop-at sp 3))))
          (if (and (!= s st-nil) (< (oop-size (oop-at sp 1)) (reshape-new-fixed specs s))) (set! ok 0))))
      (set! i (+ i 1)))
    (let ((o (heap-first)))
      (while (and ok o)
        (cond ((and (class-obj? o) (!= (oop-class o) cls-metaclass) (< (reshape-index specs o) 0)
                    (class-obj? (class-super o)) (>= (reshape-index specs (class-super o)) 0)
                    (< (class-fixed o) (reshape-new-fixed specs (class-super o))))
               (set! ok 0))
              ((or (= (oop-class o) cls-context) (= (oop-class o) cls-block))
               (let ((m (oop-at o (if (= (oop-class o) cls-context) c-method 1))))
                 (if (and (ptr? m) (= (oop-class m) cls-method) (class-obj? (meth-owner m))
                          (>= (reshape-index specs (meth-owner m)) 0)
                          (> (meth-ivars-needed m) (reshape-new-fixed specs (meth-owner m))))
                     (set! ok 0)))))
        (set! o (heap-after o))))
    ok))

; après la migration : retire de chaque classe changée les méthodes qui ont besoin de plus de
; variables que sa forme (relues dans les arguments de la primitive : une collecte les a déplacées)
(define (reshape-drop-stale! argc)
  (let ((i 0))
    (while (< i (oop-size (arg! argc 1)))
      (while (reshape-drop-one! argc i))
      (set! i (+ i 1)))))

; retire une méthode de trop de la classe n° i (1, ou 0 s'il n'y en a plus) ; après la collecte
; possible, la classe et sa table sont relues
(define (reshape-drop-one! argc i)
  (let ((c (oop-at (oop-at (arg! argc 1) i) 0)))
    (let ((d (oop-at c cls-methods)) (j 0))
      (if (!= d st-nil)
          (while (< j (oop-size d))
            (let ((sel (oop-at d j)) (m (oop-at d (+ j 1))))
              (if (and (!= sel st-nil) (ptr? m) (= (oop-class m) cls-method)
                       (> (meth-ivars-needed m) (class-fixed c)))
                  (begin
                    (gc-ensure! (+ 64 (* 8 (oop-size d))))
                    (let ((c2 (oop-at (oop-at (arg! argc 1) i) 0)))
                      (class-remove-method! c2 (oop-at (oop-at c2 cls-methods) j)))
                    (return 1))))
            (set! j (+ j 2))))
      0)))
