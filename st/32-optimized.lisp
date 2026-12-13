; Méthodes optimisées (épique du JIT adaptatif, étape 2). Une méthode optimisée est une
; CompiledMethod ordinaire (vérifiée et gelée), produite par l'optimiseur pour remplacer une méthode
; d'origine quand un envoi la trouve ; elle n'est dans aucun dictionnaire de méthodes : le Browser,
; l'historique des classes, le hash du code et la réflexion voient l'originale. La redirection se
; fait dans lookup, quand la recherche manque le cache global : les caches (global, en ligne) gardent
; la version optimisée, le chemin chaud ne coûte rien de plus ; un envoi qui ne passe pas par
; lookup (perform: d'une méthode tenue, valueWithReceiver:) garde l'originale. Les activations en
; cours d'une méthode défaite continuent (désoptimisation : étape 4).
;
; Table : opt-entries (Array du tas, racine du GC) d'entrées #(originale optimisée dépendances) ou
; nil ; opt-index (mémoire Lisp) : oid de l'originale (stable : oop-oid) → rang + 1. Dépendances :
; Array de sélecteurs ; installer ou retirer une méthode d'un de ces sélecteurs (dans n'importe quelle
; classe), ou de celui de l'originale, défait le lien ; un changement de forme ou un transfert
; (become) d'une classe ou d'une méthode les défait tous. Pas de lien dans un conteneur scellé ni
; dans une réplique (le Smalltalk ne demande pas) ; pas gardé dans l'image (opt-reset! à la reprise).

(define opt-entries 0)
(define opt-nentries 0)
(define opt-index 0)
(define opt-live 0)
(define opt-links-made 0)
(define opt-links-undone 0)

; méthode à exécuter pour la méthode m trouvée par lookup (m > 0) : sa version optimisée, ou m
(define (opt-redirect m)
  (if (and opt-live (> m 0) (hash-has opt-index (oop-oid m)))
      (let ((e (oop-at opt-entries (- (hash-get opt-index (oop-oid m)) 1))))
        (if (and (!= e st-nil) (= (oop-at e 0) m)) (oop-at e 1) m))
      m))

; entrée de l'originale m, ou 0
(define (opt-entry-of m)
  (if (and opt-index (hash-has opt-index (oop-oid m)))
      (let ((e (oop-at opt-entries (- (hash-get opt-index (oop-oid m)) 1))))
        (if (and (!= e st-nil) (= (oop-at e 0) m)) e 0))
      0))

; défait l'entrée de rang i
(define (opt-unlink-at! i)
  (let ((e (oop-at opt-entries i)))
    (if (!= e st-nil)
        (begin
          (hash-remove! opt-index (oop-oid (oop-at e 0)))
          (oop-at-put! opt-entries i st-nil)
          (set! opt-live (- opt-live 1))
          (set! opt-links-undone (+ opt-links-undone 1))
          (mc-flush!)))))

; lie opt à l'originale m (vérifiée avant), avec ses dépendances deps (Array de symboles, gardé tel
; quel : copie faite par l'appelant) ; l'entrée e est un Array de 3 déjà alloué
(define (opt-link! m opt deps e)
  (let ((old (opt-entry-of m)) (i 0))
    (if (= opt-index 0) (set! opt-index (hash-new 0)))
    (if old (opt-unlink-at! (- (hash-get opt-index (oop-oid m)) 1)))
    ; une case libre, sinon au bout (la table grandit)
    (while (and (< i opt-nentries) (!= (oop-at opt-entries i) st-nil)) (set! i (+ i 1)))
    (if (or (= opt-entries 0) (>= i (oop-size opt-entries)))
        (let ((a (array-new (if opt-entries (* 2 (oop-size opt-entries)) 64))))
          (if opt-entries (copy-elements! a 0 opt-entries 0 opt-nentries))
          (set! opt-entries a)))
    (ctx-at-put! e 0 m)
    (ctx-at-put! e 1 opt)
    (ctx-at-put! e 2 deps)
    (oop-at-put! opt-entries i e)
    (if (>= i opt-nentries) (set! opt-nentries (+ i 1)))
    (hash-put! opt-index (oop-oid m) (+ i 1))
    (set! opt-live (+ opt-live 1))
    (set! opt-links-made (+ opt-links-made 1))
    (mc-flush!)))

; une méthode de sélecteur sel installée ou retirée : les liens qui en dépendent sont défaits
(define (opt-invalidate-selector! sel)
  (if opt-live
      (let ((i 0))
        (while (< i opt-nentries)
          (let ((e (oop-at opt-entries i)))
            (if (!= e st-nil)
                (let ((deps (oop-at e 2)) (j 0) (hit (= (meth-sel (oop-at e 0)) sel)))
                  (while (and (not hit) (< j (oop-size deps)))
                    (if (= (oop-at deps j) sel) (set! hit 1))
                    (set! j (+ j 1)))
                  (if hit (opt-unlink-at! i)))))
          (set! i (+ i 1))))))

; tous les liens défaits (changement de forme, transfert d'une classe ou d'une méthode)
(define (opt-unlink-all!)
  (if opt-live
      (let ((i 0))
        (while (< i opt-nentries)
          (opt-unlink-at! i)
          (set! i (+ i 1))))))

; objet old remplacé (become, changement de forme) : une classe ou une méthode défait tout
(define (opt-replaced! old)
  (if (and opt-live (ptr? old) (or (class-obj? old) (= (oop-class old) cls-method)))
      (opt-unlink-all!)))

; reprise d'une image : aucun lien (les méthodes optimisées ne sont pas gardées)
(define (opt-reset!)
  (set! opt-entries 0)
  (set! opt-nentries 0)
  (set! opt-index 0)
  (set! opt-live 0))

; vérification d'une méthode à lier : ses bytecodes réservés sont acceptés
(define (opt-verify! opt cls)
  (set! vf-allow-optimized 1)
  (let ((r (method-verify-top! opt cls)))
    (set! vf-allow-optimized 0)
    r))

; primitives 356 et 357
(define (opt-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 356)
       ; StructureMirror>>primLink: optimisée for: originale dependencies: sélecteurs (miroir racine) :
       ; optimisée nil défait le lien ; sinon même sélecteur, même classe, même nombre d'arguments,
       ; aucune primitive, vérifiée pour la classe de l'originale (gelée) ; rend l'originale
       (let ((opt (arg! argc 1)) (m (arg! argc 2)) (deps (arg! argc 3)))
         (cond ((not (and (= rcv st-smirror) (!= st-smirror 0) (= argc 3) (ptr? m) (= (oop-class m) cls-method)
                          (= (meth-prim m) 0)))
                0)
               ((= opt st-nil)
                (if (opt-entry-of m) (opt-unlink-at! (- (hash-get opt-index (oop-oid m)) 1)))
                (prim-return! argc m))
               ((not (and (ptr? opt) (= (oop-class opt) cls-method) (!= opt m) (= (meth-prim opt) 0)
                          (= (meth-sel opt) (meth-sel m)) (= (meth-owner opt) (meth-owner m))
                          (= (meth-nargs opt) (meth-nargs m)) (ptr-array? deps)
                          ; le contexte d'une activation optimisée doit pouvoir devenir celui de
                          ; l'originale (désoptimisation en place : opt-deopt-prim!)
                          (>= (+ (meth-ntemps opt) (meth-stack opt)) (+ (meth-ntemps m) (meth-stack m)))
                          (opt-symbols? deps) (opt-verify! opt (meth-owner m))))
                0)
               (else
                (gc-ensure! (+ 512 (* 8 (oop-size (arg! argc 3)))))
                ; relus après gc-ensure! ; plus de collecte jusqu'au retour
                (let ((src (arg! argc 3)) (e (array-new 3)) (copy 0) (i 0))
                  (set! copy (array-new (oop-size src)))
                  (while (< i (oop-size src))
                    (ctx-at-put! copy i (oop-at src i))
                    (set! i (+ i 1)))
                  (opt-link! (arg! argc 2) (arg! argc 1) copy e)
                  (prim-return! argc (arg! argc 2)))))))
      ((= n 357)
       ; CompiledMethod>>optimizedVersion → la méthode optimisée liée, ou nil
       (let ((e (if (and (ptr? rcv) (= (oop-class rcv) cls-method)) (opt-entry-of rcv) 0)))
         (prim-return! argc (if e (oop-at e 1) st-nil))))
      ((= n 358) (opt-deopt-prim! argc))
      (else prim-unknown))))

; --- désoptimisation (étape 4) : le Smalltalk (Deoptimizer, 85-deopt.st) calcule les cadres des
; méthodes d'origine qui remplacent une activation optimisée ; la primitive 358 les matérialise.
; Cadre = Array #(méthode pc receveur cases pile), du plus extérieur au plus intérieur. Le plus
; extérieur reprend le contexte optimisé lui-même (même identité : les closures déjà créées le gardent
; pour contexte englobant) ; les autres sont des contextes nouveaux. Chaque cadre est vérifié : méthode
; vérifiée (gelée) d'une classe dont le receveur est une instance, pc au début d'une instruction
; atteinte, pile de la profondeur que le vérificateur y calcule, cases au bon nombre. Un cadre
; « dans un envoi » (tous sauf le plus intérieur, et lui aussi quand on désoptimise sous un contexte
; au-dessus) attend la valeur de retour de son appelé : pc juste après une instruction d'envoi, pile
; sans cette valeur (une de moins que la profondeur au pc), comme un contexte arrêté dans un envoi.
(define opt-deopt-max-frames 64)
(define opt-deopts 0)

; profondeur de pile avant l'instruction à pc dans la méthode m (vérifiée pour cls), -1 sinon ;
; insend : pc doit suivre une instruction d'envoi (trois octets), profondeur rendue sans la valeur
; de retour
(define (opt-depth-at m cls pc insend)
  (let ((len (oop-size (meth-code m))))
    (if (and (method-verify-top! m cls)
             (begin (set! vf-chain-n 0) (vf-code-ok? m cls 0))
             (>= pc 0) (< pc len) (aref u8 vf-start pc) (>= (aref vf-depth pc) 0))
        (if insend
            (if (and (>= pc 3) (aref u8 vf-start (- pc 3)) (opt-send-op? (oop-byte-at (meth-code m) (- pc 3))))
                (- (aref vf-depth pc) 1)
                -1)
            (aref vf-depth pc))
        -1)))
(define (opt-send-op? op)
  (or (= op op-send) (= op op-super-send) (= op op-send-arith) (= op op-send-special)))

; le cadre f (index i : 0 = le plus extérieur, qui reprend ctx) est-il valide ?
(define (opt-frame-ok? f i ctx insend)
  (and (ptr-array? f) (= (oop-size f) 5)
       (let ((m (oop-at f 0)) (pc (oop-at f 1)) (r (oop-at f 2)) (slots (oop-at f 3)) (stk (oop-at f 4)))
         (and (ptr? m) (= (oop-class m) cls-method) (frozen? m) (class-obj? (meth-owner m)) (vf-sym? (meth-sel m))
              (int? pc) (ptr-array? slots) (ptr-array? stk)
              (= (oop-size slots) (+ (meth-nargs m) (meth-ntemps m)))
              (kind-of? r (meth-owner m))
              (if (= i 0)
                  (let ((om (oop-at ctx c-method)))
                    (and (= r (oop-at ctx c-rcv)) (= (meth-sel m) (meth-sel om)) (= (meth-owner m) (meth-owner om))
                         (= (meth-nargs m) (meth-nargs om))
                         (<= (+ c-fixed (meth-nargs m) (meth-ntemps m) (meth-stack m)) (oop-size ctx))))
                  1)
              (= (opt-depth-at m (meth-owner m) (int-val pc) insend) (oop-size stk))))))

; écrit le cadre f dans le contexte c (assez grand), pile au-dessus remise à nil
(define (opt-frame-fill! c f)
  (let ((m (oop-at f 0)) (slots (oop-at f 3)) (stk (oop-at f 4)) (i 0) (k c-fixed))
    (ctx-at-put! c c-method m)
    (ctx-at-put! c c-pc (oop-at f 1))
    (while (< i (oop-size slots)) (ctx-at-put! c k (oop-at slots i)) (set! i (+ i 1)) (set! k (+ k 1)))
    (set! i 0)
    (while (< i (oop-size stk)) (ctx-at-put! c k (oop-at stk i)) (set! i (+ i 1)) (set! k (+ k 1)))
    (ctx-at-put! c c-sp (st-int k))
    (while (< k (oop-size c)) (ctx-at-put! c k st-nil) (set! k (+ k 1)))
    (ctx-escape! c)
    (ctx-touch! c)))

; StructureMirror>>primDeoptimize: contexte above: au-dessus frames: cadres (miroir racine).
; above nil : le contexte doit être dans la chaîne active ; le cadre le plus intérieur devient le
; contexte actif (ce qui était au-dessus du contexte est abandonné, sans blocs ensure: : la mécanique
; de la désoptimisation) ; sinon above (dont ctx est l'appelant) appelle désormais le plus intérieur,
; qui est rendu.
(define (opt-deopt-prim! argc)
  (let ((frames (arg! argc 3)) (need 512) (i 0))
    (if (and (= argc 3) (ptr-array? frames) (>= (oop-size frames) 1) (<= (oop-size frames) opt-deopt-max-frames))
        (begin
          ; place des contextes nouveaux (le premier cadre reprend ctx)
          (while (< i (oop-size frames))
            (let ((f (oop-at frames i)))
              (if (and (> i 0) (ptr-array? f) (= (oop-size f) 5) (ptr? (oop-at f 0)) (= (oop-class (oop-at f 0)) cls-method))
                  (set! need (+ need (* 8 (+ 3 c-fixed (meth-nargs (oop-at f 0)) (meth-ntemps (oop-at f 0)) (meth-stack (oop-at f 0))))))))
            (set! i (+ i 1)))
          (gc-ensure! need)
          (opt-deopt-checked! argc))
        0)))

(define (opt-deopt-checked! argc)
  (let ((rcv (arg! argc 0)) (ctx (arg! argc 1)) (above (arg! argc 2)) (frames (arg! argc 3)) (ok 1) (i 0))
    (set! ok (and (= rcv st-smirror) (!= st-smirror 0) (ptr? ctx) (= (oop-class ctx) cls-context)
                  (ptr? (oop-at ctx c-method)) (= (oop-class (oop-at ctx c-method)) cls-method)
                  (if (= above st-nil)
                      (opt-in-chain? ip-ctx ctx)
                      (and (ptr? above) (= (oop-class above) cls-context) (= (oop-at above c-sender) ctx)))))
    (while (and ok (< i (oop-size frames)))
      (set! ok (opt-frame-ok? (oop-at frames i) i ctx (or (!= above st-nil) (< i (- (oop-size frames) 1)))))
      (set! i (+ i 1)))
    (if ok
        (let ((prev ctx) (n (oop-size frames)))
          (if (= above st-nil) (st-irq-unwinding! ip-ctx ctx))
          (opt-frame-fill! ctx (oop-at frames 0))
          (set! i 1)
          (while (< i n)
            (let ((f (oop-at frames i)))
              (let ((c (new-context (oop-at f 0) (oop-at f 2) prev st-nil)))
                (opt-frame-fill! c f)
                (set! prev c)))
            (set! i (+ i 1)))
          (set! opt-deopts (+ opt-deopts 1))
          (if (= above st-nil)
              (begin (ctx-load! prev) 1)
              (begin
                (ctx-at-put! above c-sender prev)
                (ctx-touch! above)
                (prim-return! argc prev))))
        0)))

; c est-il dans la chaîne des appelants de from (from compris) ?
(define (opt-in-chain? from c)
  (let ((x from) (found 0))
    (while (and (not found) (ptr? x) (!= x st-nil))
      (if (= x c) (set! found 1) (set! x (oop-at x c-sender))))
    found))

; variable d'instance i de o (PUSH_IVAR_OF), lue après une garde de classe : vérifiée quand même
; (objet de pointeurs, champ nommé de sa classe) ; un écart est un défaut de l'optimiseur
(define (opt-ivar-ok? o i)
  (and (ptr? o) (= (oop-fmt o) fmt-ptr) (< i (oop-size o)) (< i (class-fixed (oop-class o)))))
(define (opt-ivar-at o i)
  (if (opt-ivar-ok? o i) (oop-at o i) (begin (st-fail! "PUSH_IVAR_OF: no such instance variable") 0)))
; écriture (STORE_IVAR_OF) : comme STORE_IVAR, plus le champ du runtime qu'aucune méthode ne peut
; écrire (le vérificateur ne connaît pas la classe de o)
(define (opt-ivar-at-put! o i v)
  (if (and (opt-ivar-ok? o i) (not (runtime-field? o i v)))
      (begin (barrier! o) (oop-at-put! o i v))
      (st-fail! "STORE_IVAR_OF: no such writable instance variable")))

(define (opt-symbols? a)
  (let ((i 0) (ok 1))
    (while (and ok (< i (oop-size a)))
      (let ((x (oop-at a i)))
        (if (not (and (ptr? x) (= (oop-class x) cls-symbol))) (set! ok 0)))
      (set! i (+ i 1)))
    ok))
