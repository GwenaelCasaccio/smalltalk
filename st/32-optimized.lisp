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
; dans une réplique (le Smalltalk ne demande pas) ; pas gardé dans l'image (opt-before-image!).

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

; cellule de validité de la version optimisée opt de m : un littéral Association de clé m (lu par
; PUSH_GLOBAL aux contrôles d'invalidation du code optimisé, 85-optimizer.st), mise à false quand le
; lien est défait ; 0 s'il n'y en a pas
(define (opt-validity opt m)
  (let ((lits (meth-lits opt)) (r 0) (i 0))
    (if (!= lits st-nil)
        (while (and (= r 0) (< i (oop-size lits)))
          (let ((l (oop-at lits i)))
            (if (and (vf-assoc? l) (= (oop-at l 0) m)) (set! r l)))
          (set! i (+ i 1))))
    r))

; défait l'entrée de rang i
(define (opt-unlink-at! i)
  (let ((e (oop-at opt-entries i)))
    (if (!= e st-nil)
        (begin
          (let ((v (opt-validity (oop-at e 1) (oop-at e 0))))
            (if v (oop-at-put! v 1 st-false)))
          ; version défaite : ses activations se désoptimisent quand elles redeviennent actives
          (ctx-at-put! (oop-at e 1) m-jit opt-dead-jit)
          ; l'originale peut revenir dans la file (réoptimisation, bornée par l'optimiseur : étape 8)
          (let ((j (oop-at (oop-at e 0) m-jit)))
            (if (and opt-hits (int? j) (< (int-val j) -1)) (hash-put! opt-hits (- -2 (int-val j)) 0)))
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
    ; la version est traduite par le JIT des méthodes dès sa première entrée : l'originale est chaude
    ; (déjà traduite) ; une méthode neuve attendrait le seuil du JIT, interprétée, et la version
    ; coûtait alors plus qu'elle ne rapportait (ocollection : +3,8 % au lieu d'un gain)
    (let ((j (oop-at opt m-jit)))
      (if (or (ptr? j) (and (int? j) (> (int-val j) 1))) (ctx-at-put! opt m-jit (st-int 1))))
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

; avant l'écriture d'une image : aucun lien, file vide, échantillons oubliés (les traductions ne
; sont pas gardées) ; le sémaphore de l'optimiseur reste (son processus est dans l'image)
(define (opt-before-image!)
  (opt-unlink-all!)
  (set! opt-hits 0)
  (set! opt-queue 0)
  (set! opt-qn 0))
; après l'import d'une image préservée (image-install-prim!, liens déjà défaits par
; opt-before-image!) : la table des liens et les profils d'envois sont oubliés, sinon ils gardaient
; l'ancien monde vivant (voir stjit-profiles-forget!)
(define (opt-after-import!)
  (set! opt-entries 0)
  (set! opt-nentries 0)
  (set! opt-index 0)
  (stjit-profiles-forget!))

; --- version défaite (étape 5) : son jitState devient opt-dead-jit (SmallInteger -1, valeur que le JIT
; des méthodes n'utilise pas ; plus de traduction ni de nouvelle activation : lookup rend l'originale).
; Quand une de ses activations redevient active (ctx-cache! : retour d'un envoi, reprise d'un
; processus), le prochain bytecode est opt-dead-op : si la carte de la méthode (DeoptMap, dernier
; littéral ; ses pc dans un Array, champ 1) a un point à ce pc, l'activation se désoptimise
; (Context>>deoptimize : ne revient pas) ; sinon elle continue, interprétée, jusqu'au prochain
; changement de contexte (un corps inliné finit l'ancien code, comme une activation de l'appelée
; finirait la sienne) ou au contrôle d'un saut arrière.
(define opt-dead-jit -1)
(define opt-dead-op 253)
(define opt-dead-trap (xmalloc 65536))
(mem-fill! opt-dead-trap 8192 -144680345676153347)
(define (opt-dead-enter! m) (set! ip-code opt-dead-trap))
(define (opt-map-has? m pc)
  (let ((lits (meth-lits m)) (r 0))
    (if (and (!= lits st-nil) (> (oop-size lits) 0))
        (let ((mp (oop-at lits (- (oop-size lits) 1))))
          (if (and (ptr? mp) (= (oop-class mp) (find-class "DeoptMap")) (ptr-array? (oop-at mp 1)))
              (let ((pcs (oop-at mp 1)) (i 0))
                (while (and (not r) (< i (oop-size pcs)))
                  (if (= (oop-at pcs i) (st-int pc)) (set! r 1))
                  (set! i (+ i 1)))))))
    r))
(define (op-h-opt-dead)
  (set! ip-pc (- ip-pc 1))
  (let ((m (oop-at ip-ctx c-method)))
    (set! ip-code (+ (oop-at m m-code) 24))
    (if (opt-map-has? m ip-pc)
        (begin
          (ctx-escape-chain! ip-ctx)
          (push! ip-ctx)
          (send! (st-symbol "deoptimize") 0 0)))))
(aset! op-table opt-dead-op op-h-opt-dead)

; --- déclenchement (étape 5) : les activations des méthodes traduites par le JIT des méthodes
; (activate!, stjit-activate!) sont échantillonnées une sur opt-threshold (0 : optimiseur coupé, le
; seul coût est le test de opt-threshold) ; une traduction échantillonnée opt-hits-needed fois (une
; fois au seuil 1) met sa méthode dans la file opt-queue (Array du tas, racine) et signale opt-sem
; (le sémaphore de l'optimiseur, racine, sans préemption : il tourne au prochain changement de
; processus). opt-hits (mémoire Lisp) : entrée de la traduction → échantillons, -1 une fois mise en
; file (une traduction ne revient jamais : pas de réoptimisation à cette étape). Seulement l'hôte : le
; code traduit ne sert pas dans un conteneur.
; classe des cartes (DeoptMap, dernier littéral d'une méthode optimisée), notée au premier lien :
; le profileur reconnaît ainsi une activation optimisée (racine du GC)
(define opt-map-class 0)
; une activation de la méthode optimisée m au pc : ses cadres d'origine (méthode inlinée au plus
; intérieur d'abord) ajoutés au relevé du profileur, d'après la table de la carte (origins : triplets
; pc optimisé, portée, pc d'origine ; scopes : #(méthode parent pcDuSite)) ; 0 si m n'est pas optimisée
(define (opt-prof-frames! m pc)
  (let ((lits (meth-lits m)) (mp 0) (r 0))
    (if (and opt-map-class (!= lits st-nil) (> (oop-size lits) 0))
        (begin
          (set! mp (oop-at lits (- (oop-size lits) 1)))
          (if (and (ptr? mp) (= (oop-class mp) opt-map-class) (ptr-array? (oop-at mp 2)) (ptr-array? (oop-at mp 3)))
              (let ((org (oop-at mp 2)) (scopes (oop-at mp 3)) (i 0) (k -1) (s 0) (o 0) (n 0))
                (while (< (+ i 2) (oop-size org))
                  (if (<= (int-val (oop-at org i)) pc) (set! k i))
                  (set! i (+ i 3)))
                (if (>= k 0)
                    (begin
                      (set! s (int-val (oop-at org (+ k 1))))
                      (set! o (int-val (oop-at org (+ k 2))))
                      (while (and (>= s 0) (< s (oop-size scopes)) (< n 64))
                        (let ((d (oop-at scopes s)))
                          (vec-push! prof-frames (prof-key (oop-at d 0)))
                          (vec-push! prof-frames (prof-line (oop-at d 0) o))
                          (set! o (int-val (oop-at d 2)))
                          (set! s (int-val (oop-at d 1)))
                          (set! n (+ n 1))))
                      (set! r 1)))))))
    r))

(define opt-threshold 0)
(define opt-countdown 0)
(define opt-hits 0)
(define opt-queue 0)
(define opt-qn 0)
(define opt-sem 0)
(define opt-queued 0)
(define opt-queue-max 64)

(define (opt-configure! t)
  (if (> t 0) (set! stjit-profiling 1))
  (set! opt-threshold (max t 0))
  (set! opt-countdown opt-threshold))

(define (opt-hits-needed) (if (= opt-threshold 1) 1 4))

; m (traduite, jitState j) vient d'être activée, opt-threshold non nul
(define (opt-sample! m j)
  (set! opt-countdown (- opt-countdown 1))
  (if (<= opt-countdown 0)
      (begin
        (set! opt-countdown opt-threshold)
        (opt-hit! m (- -2 (int-val j))))))

(define (opt-hit! m e)
  (if (= opt-hits 0) (set! opt-hits (hash-new 0)))
  (let ((h (if (hash-has opt-hits e) (hash-get opt-hits e) 0)))
    (if (>= h 0)
        (if (>= (+ h 1) (opt-hits-needed))
            (begin
              (hash-put! opt-hits e -1)
              (opt-enqueue! m))
            (hash-put! opt-hits e (+ h 1))))))

; file pleine (l'optimiseur ne suit pas) : la méthode est oubliée (sa traduction ne revient pas)
(define (opt-enqueue! m)
  (if (= opt-queue 0) (set! opt-queue (array-new opt-queue-max)))
  (if (< opt-qn opt-queue-max)
      (begin
        (oop-at-put! opt-queue opt-qn m)
        (set! opt-qn (+ opt-qn 1))
        (set! opt-queued (+ opt-queued 1))
        (if opt-sem (sem-signal! opt-sem)))))

; StructureMirror>>optimizerControl: x (miroir racine) : x Semaphore = le sémaphore de l'optimiseur,
; SmallInteger = le seuil (0 coupe), nil = rien ; rend la prochaine méthode de la file, ou nil ;
; #report : #(liens faits, défaits, vivants, désoptimisations, méthodes mises en file, seuil, originales
; liées) (étape 8) ; #profile : les traductions suivantes tiennent un profil des envois (rend nil)
(define (opt-control-prim! argc)
  (let ((rcv (arg! argc 0)) (x (arg! argc 1)))
    (if (and (= argc 1) (= rcv st-smirror) (!= st-smirror 0) (ptr? x) (= (oop-class x) cls-symbol) (st-str= x "profile"))
        (begin (set! stjit-profiling 1) (return (prim-return! argc st-nil))))
    (if (and (= argc 1) (= rcv st-smirror) (!= st-smirror 0) (ptr? x) (= (oop-class x) cls-symbol) (st-str= x "report"))
        (return (opt-report! argc)))
    (if (and (= argc 1) (= rcv st-smirror) (!= st-smirror 0)
             (or (= x st-nil) (and (int? x) (>= (int-val x) 0)) (and (ptr? x) (= (oop-class x) (find-class "Semaphore")))))
        (begin
          (cond ((int? x) (opt-configure! (int-val x)))
                ((!= x st-nil) (set! opt-sem x)))
          (if (> opt-qn 0)
              (let ((m (oop-at opt-queue 0)) (i 1))
                (while (< i opt-qn)
                  (oop-at-put! opt-queue (- i 1) (oop-at opt-queue i))
                  (set! i (+ i 1)))
                (set! opt-qn (- opt-qn 1))
                (oop-at-put! opt-queue opt-qn st-nil)
                (prim-return! argc m))
              (prim-return! argc st-nil)))
        0)))

(define (opt-report! argc)
  (gc-ensure! (* 8 (+ 32 opt-live)))
  (let ((r (array-new 7)) (a (array-new opt-live)) (i 0) (k 0))
    (while (and (< i opt-nentries) (< k opt-live))
      (let ((e (oop-at opt-entries i)))
        (if (!= e st-nil) (begin (ctx-at-put! a k (oop-at e 0)) (set! k (+ k 1)))))
      (set! i (+ i 1)))
    (ctx-at-put! r 0 (st-int opt-links-made))
    (ctx-at-put! r 1 (st-int opt-links-undone))
    (ctx-at-put! r 2 (st-int opt-live))
    (ctx-at-put! r 3 (st-int opt-deopts))
    (ctx-at-put! r 4 (st-int opt-queued))
    (ctx-at-put! r 5 (st-int opt-threshold))
    (ctx-at-put! r 6 a)
    (prim-return! argc r)))

; démarrage (pilote des harnais, st --st-opt) : seuil t ; t > 0 lance l'optimiseur (Optimizer start)
(define (opt-start! t)
  (opt-configure! t)
  (if (> t 0)
      (let ((g (global-find "Optimizer")))
        (if (and (!= g 0) (!= (oop-at g 1) st-nil))
            (st-send1 (oop-at g 1) (st-symbol "startFromRuntime:") (st-int t))))))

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
         (cond ((not (and (= rcv st-smirror) (!= st-smirror 0) (= argc 3) (ptr? m) (= (oop-class m) cls-method)))
                0)
               ((= opt st-nil)
                (if (opt-entry-of m) (opt-unlink-at! (- (hash-get opt-index (oop-oid m)) 1)))
                (prim-return! argc m))
               ((not (and (= (meth-prim m) 0) (ptr? opt) (= (oop-class opt) cls-method) (!= opt m) (= (meth-prim opt) 0)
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
                  (let ((lits (meth-lits (arg! argc 1))))
                    (if (and (= opt-map-class 0) (!= lits st-nil) (> (oop-size lits) 0) (ptr? (oop-at lits (- (oop-size lits) 1))))
                        (set! opt-map-class (oop-class (oop-at lits (- (oop-size lits) 1))))))
                  (prim-return! argc (arg! argc 2)))))))
      ((= n 357)
       ; CompiledMethod>>optimizedVersion → la méthode optimisée liée, ou nil
       (let ((e (if (and (ptr? rcv) (= (oop-class rcv) cls-method)) (opt-entry-of rcv) 0)))
         (prim-return! argc (if e (oop-at e 1) st-nil))))
      ((= n 358) (opt-deopt-prim! argc))
      ((= n 359) (opt-control-prim! argc))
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
  (or (= op op-send) (= op op-super-send) (= op op-send-arith) (= op op-send-special) (= op op-int-arith)))

; cadre d'un bloc (étape 6) : sixième élément, l'indice j < i du cadre de son contexte englobant ; la
; méthode de bloc est un littéral de la méthode de ce cadre, le receveur le sien ; profondeur calculée
; avec la chaîne des cases des contextes englobants (comme vf-blocks-ok?)
(define (opt-block-frame? f) (= (oop-size f) 6))
(define (opt-outer-index f) (int-val (oop-at f 5)))
(define (opt-has-literal? m x)
  (let ((lits (meth-lits m)) (i 0) (r 0))
    (if (!= lits st-nil)
        (while (and (not r) (< i (oop-size lits)))
          (if (= (oop-at lits i) x) (set! r 1))
          (set! i (+ i 1))))
    r))
; empile (vf-chain-push!) les cases des contextes englobants du cadre j, le plus extérieur d'abord
(define (opt-chain-push! frames j)
  (let ((f (oop-at frames j)))
    (if (opt-block-frame? f) (opt-chain-push! frames (opt-outer-index f)))
    (vf-chain-push! (+ (meth-nargs (oop-at f 0)) (meth-ntemps (oop-at f 0))))))
; méthode du cadre le plus extérieur de la chaîne des englobants de j
(define (opt-home-method frames j)
  (let ((f (oop-at frames j)))
    (if (opt-block-frame? f) (opt-home-method frames (opt-outer-index f)) (oop-at f 0))))
(define (opt-block-depth-at frames i pc insend)
  (let ((f (oop-at frames i)) (m (oop-at (oop-at frames i) 0)) (cls (meth-owner (oop-at (oop-at frames i) 0))) (len 0))
    (set! len (oop-size (meth-code m)))
    (if (and (method-verify-top! (opt-home-method frames i) cls)
             (begin (set! vf-chain-n 0) (opt-chain-push! frames (opt-outer-index f)) (vf-code-ok? m cls 1))
             (>= pc 0) (< pc len) (aref u8 vf-start pc) (>= (aref vf-depth pc) 0))
        (if insend
            (if (and (>= pc 3) (aref u8 vf-start (- pc 3)) (opt-send-op? (oop-byte-at (meth-code m) (- pc 3))))
                (- (aref vf-depth pc) 1)
                -1)
            (aref vf-depth pc))
        -1)))

; une fermeture à recréer (DeoptClosure du Smalltalk : [méthode outer]) : méthode de bloc littérale du
; cadre outer (déjà décrit ou celui-ci : outer <= i)
(define (opt-dclosure-ok? v frames i dc)
  (or (not (and (ptr? v) (= (oop-class v) dc)))
      (let ((m (oop-at v 0)) (j (oop-at v 1)))
        (and (int? j) (>= (int-val j) 0) (<= (int-val j) i)
             (ptr? m) (= (oop-class m) cls-method) (frozen? m) (= (meth-sel m) st-nil)
             (opt-has-literal? (oop-at (oop-at frames (int-val j)) 0) m)))))
(define (opt-dclosures-ok? a frames i dc)
  (let ((k 0) (ok 1))
    (while (and ok (< k (oop-size a)))
      (set! ok (opt-dclosure-ok? (oop-at a k) frames i dc))
      (set! k (+ k 1)))
    ok))
(define (opt-dclosure-count a dc)
  (let ((k 0) (n 0))
    (while (< k (oop-size a))
      (let ((v (oop-at a k))) (if (and (ptr? v) (= (oop-class v) dc)) (set! n (+ n 1))))
      (set! k (+ k 1)))
    n))

; le cadre f (index i : 0 = le plus extérieur, qui reprend ctx) est-il valide ?
(define (opt-frame-ok? frames i ctx insend dc)
  (let ((f (oop-at frames i)))
    (and (ptr-array? f) (or (= (oop-size f) 5) (and (= (oop-size f) 6) (> i 0)))
         (let ((m (oop-at f 0)) (pc (oop-at f 1)) (r (oop-at f 2)) (slots (oop-at f 3)) (stk (oop-at f 4)))
           (and (ptr? m) (= (oop-class m) cls-method) (frozen? m) (class-obj? (meth-owner m))
                (int? pc) (ptr-array? slots) (ptr-array? stk)
                (= (oop-size slots) (+ (meth-nargs m) (meth-ntemps m)))
                (kind-of? r (meth-owner m))
                (opt-dclosures-ok? slots frames i dc) (opt-dclosures-ok? stk frames i dc)
                (if (opt-block-frame? f)
                    (let ((j (oop-at f 5)))
                      (and (int? j) (>= (int-val j) 0) (< (int-val j) i) (= (meth-sel m) st-nil)
                           (= r (oop-at (oop-at frames (int-val j)) 2))
                           (opt-has-literal? (oop-at (oop-at frames (int-val j)) 0) m)
                           (= (opt-block-depth-at frames i (int-val pc) insend) (oop-size stk))))
                    (and (vf-sym? (meth-sel m))
                         (if (= i 0)
                             (let ((om (oop-at ctx c-method)))
                               (and (= r (oop-at ctx c-rcv)) (= (meth-sel m) (meth-sel om)) (= (meth-owner m) (meth-owner om))
                                    (= (meth-nargs m) (meth-nargs om))
                                    (<= (+ c-fixed (meth-nargs m) (meth-ntemps m) (meth-stack m)) (oop-size ctx))))
                             1)
                         (= (opt-depth-at m (meth-owner m) (int-val pc) insend) (oop-size stk)))))))))

; contextes de la désoptimisation en cours, par cadre (pas de point sûr entre leur création et la fin
; de la primitive)
(define opt-deopt-ctxs (xmalloc (* 8 64)))
; remplace dans c, de la case k0 à k1 exclue, chaque DeoptClosure par une BlockClosure neuve
(define (opt-closures-fill! c k0 k1 dc)
  (let ((k k0))
    (while (< k k1)
      (let ((v (oop-at c k)))
        (if (and (ptr? v) (= (oop-class v) dc))
            (let ((o (aref opt-deopt-ctxs (int-val (oop-at v 1)))) (b (oop-alloc cls-block fmt-ptr 4)))
              (ctx-at-put! b 0 o)
              (ctx-at-put! b 1 (oop-at v 0))
              (ctx-at-put! b 2 (oop-at o c-rcv))
              (ctx-at-put! b 3 st-nil)
              (ctx-at-put! c k b))))
      (set! k (+ k 1)))))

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
            (let ((f (oop-at frames i)) (dc (find-class "DeoptClosure")))
              (if (and (> i 0) (ptr-array? f) (>= (oop-size f) 5) (ptr? (oop-at f 0)) (= (oop-class (oop-at f 0)) cls-method))
                  (set! need (+ need (* 8 (+ 3 c-fixed (meth-nargs (oop-at f 0)) (meth-ntemps (oop-at f 0)) (meth-stack (oop-at f 0)))))))
              ; fermetures à recréer : 6 mots chacune
              (if (and (ptr-array? f) (>= (oop-size f) 5) (ptr-array? (oop-at f 3)) (ptr-array? (oop-at f 4)) dc)
                  (set! need (+ need (* 48 (+ (opt-dclosure-count (oop-at f 3) dc) (opt-dclosure-count (oop-at f 4) dc)))))))
            (set! i (+ i 1)))
          (gc-ensure! need)
          (opt-deopt-checked! argc))
        0)))

(define (opt-deopt-checked! argc)
  (let ((rcv (arg! argc 0)) (ctx (arg! argc 1)) (above (arg! argc 2)) (frames (arg! argc 3)) (ok 1) (i 0)
        (dc (find-class "DeoptClosure")))
    (set! ok (and (= rcv st-smirror) (!= st-smirror 0) (ptr? ctx) (= (oop-class ctx) cls-context)
                  (ptr? (oop-at ctx c-method)) (= (oop-class (oop-at ctx c-method)) cls-method)
                  (if (= above st-nil)
                      (opt-in-chain? ip-ctx ctx)
                      (and (ptr? above) (= (oop-class above) cls-context) (= (oop-at above c-sender) ctx)))))
    (while (and ok (< i (oop-size frames)))
      (set! ok (opt-frame-ok? frames i ctx (or (!= above st-nil) (< i (- (oop-size frames) 1))) dc))
      (set! i (+ i 1)))
    (if ok
        (let ((prev ctx) (n (oop-size frames)))
          (if (= above st-nil) (st-irq-unwinding! ip-ctx ctx))
          (opt-frame-fill! ctx (oop-at frames 0))
          (aset! opt-deopt-ctxs 0 ctx)
          (set! i 1)
          (while (< i n)
            (let ((f (oop-at frames i)))
              (let ((c (new-context (oop-at f 0) (oop-at f 2) prev
                                    (if (opt-block-frame? f) (aref opt-deopt-ctxs (opt-outer-index f)) st-nil))))
                (opt-frame-fill! c f)
                (aset! opt-deopt-ctxs i c)
                (set! prev c)))
            (set! i (+ i 1)))
          ; fermetures des blocs inlinés (cases et piles), une fois tous les contextes là
          (if dc
              (begin
                (set! i 0)
                (while (< i n)
                  (let ((c (aref opt-deopt-ctxs i)))
                    (opt-closures-fill! c c-fixed (int-val (oop-at c c-sp)) dc))
                  (set! i (+ i 1)))))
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
; (lecture : un champ indexé au lieu d'un champ nommé reste dans l'objet ; l'écriture vérifie aussi le
; champ nommé et les champs du runtime)
(define (opt-ivar-ok? o i)
  (and (ptr? o) (= (oop-fmt o) fmt-ptr) (< i (oop-size o))))
(define (opt-ivar-at o i)
  (if (opt-ivar-ok? o i) (oop-at o i) (opt-ivar-bad)))
(define (opt-ivar-bad) (st-fail! "PUSH_IVAR_OF: no such instance variable") 0)
; écriture (STORE_IVAR_OF) : comme STORE_IVAR, plus le champ du runtime qu'aucune méthode ne peut
; écrire (le vérificateur ne connaît pas la classe de o)
(define (opt-ivar-at-put! o i v)
  (if (and (opt-ivar-ok? o i) (< i (class-fixed (oop-class o))) (not (runtime-field? o i v)))
      (begin (barrier! o) (oop-at-put! o i v))
      (st-fail! "STORE_IVAR_OF: no such writable instance variable")))

(define (opt-symbols? a)
  (let ((i 0) (ok 1))
    (while (and ok (< i (oop-size a)))
      (let ((x (oop-at a i)))
        (if (not (and (ptr? x) (= (oop-class x) cls-symbol))) (set! ok 0)))
      (set! i (+ i 1)))
    ok))
