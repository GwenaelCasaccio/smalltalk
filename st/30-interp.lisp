; Interpréteur de bytecodes. Les contextes vivent dans le tas ; l'interpréteur ne garde en
; registres que le contexte actif, `ip-pc` et `ip-sp` (indice absolu de la prochaine case libre).
;
; Context : [sender][pc][sp][méthode][receveur][outer][temporaires...][pile...]
; BlockClosure : [outer][bloc (CompiledMethod)][receveur][sélecteur (nil, ou message auquel la closure
; répond : withSelector:)]
; Retour non local (`^` dans un vrai bloc) : RETURN_HOME, voir op-h-return-home.

(define c-sender 0)
(define c-pc 1)
(define c-sp 2)
(define c-method 3)
(define c-rcv 4)
(define c-outer 5)
(define c-fixed 6)

(define ip-ctx 0)
(define ip-pc 0)
(define ip-sp 0)
; registres déduits du contexte actif (recalculés par ctx-cache! : changement de contexte, GC) :
; adresse (en octets) du premier octet du code de la méthode (ou stjit-trap si elle est compilée :
; 31-stjit), et son tableau de littéraux
(define ip-code 0)
(define ip-lits 0)
; littéraux de la méthode active : recalculés par ctx-cache! à la fin de chaque collecte (lint : une
; racine, comme les globales affectées par roots-map!)
(declare (gc-roots ctx-cache!))

(define (ctx-cache!)
  ; contexte ancien qui devient actif : mémorisé (écrit sans barrière ; 15-gc, ctx-touch!) ; le
  ; dernier mémorisé ainsi n'est pas refait (retours répétés dans un même contexte ancien : -2 % sur
  ; bench/gc) ; ctx-touched remis à 0 par chaque collecte mineure et chaque compactage
  (if (< ip-ctx nur-lo) (if (!= ip-ctx ctx-touched) (begin (rs-add! ip-ctx) (set! ctx-touched ip-ctx))))
  (let ((m (oop-at ip-ctx c-method)))
    (set! ip-code (+ (oop-at m m-code) 24))
    (set! ip-lits (oop-at m m-lits))
    ; méthode compilée (31-stjit, jitState < -1) : voir stjit-enter! (petite fonction : inlinée) ;
    ; version optimisée défaite (jitState -1, 32-optimized) : désoptimisation à la reprise
    (let ((j (oop-at m m-jit)))
      (if (< j -1) (stjit-enter! m) (if (= j -1) (opt-dead-enter! m))))
    ; processus suivi par le débogueur (59-step) : chaque bytecode passe par le piège du pas à pas
    (if (and (stepping?) (= ip-proc step-proc)) (set! ip-code step-trap))))

; ctx-cache! pour un contexte jeune déjà dans ip-ctx, de méthode `m` (une variable : lue plusieurs
; fois) : chemin chaud des activations et des retours ; à garder d'accord avec ctx-cache!
(define-syntax (ctx-cache-young! m)
  (begin
    (set! ip-code (+ (oop-at m m-code) 24))
    (set! ip-lits (oop-at m m-lits))
    (let ((j (oop-at m m-jit)))
      (if (< j -1) (stjit-enter! m) (if (= j -1) (opt-dead-enter! m))))
    (if (and (stepping?) (= ip-proc step-proc)) (set! ip-code step-trap))))

(define (ctx-save!)
  (ctx-at-put! ip-ctx c-pc (st-int ip-pc))
  (ctx-at-put! ip-ctx c-sp (st-int ip-sp)))

(define (ctx-load! c)
  (set! ip-ctx c)
  (set! ip-pc (int-val (oop-at c c-pc)))
  (set! ip-sp (int-val (oop-at c c-sp)))
  (ctx-cache!))

(define (cur-method) (oop-at ip-ctx c-method))
(define (cur-rcv) (oop-at ip-ctx c-rcv))

(define (push! v)
  (ctx-at-put! ip-ctx ip-sp v)
  (set! ip-sp (+ ip-sp 1)))

(define (pop!)
  (set! ip-sp (- ip-sp 1))
  (oop-at ip-ctx ip-sp))

(define (top!) (oop-at ip-ctx (- ip-sp 1)))

(define (fetch!)
  (let ((b (load u8 (+ ip-code ip-pc))))
    (set! ip-pc (+ ip-pc 1))
    b))

(define (fetch16!)
  (let ((v (load u16 (+ ip-code ip-pc))))
    (set! ip-pc (+ ip-pc 2))
    v))

(define (cur-lit i) (oop-at ip-lits i))

; --- diagnostic
(define (st-class-name o) (class-name (oop-class o)))

; "Classe>>sélecteur" de chaque contexte, du plus interne au plus externe
(define (st-backtrace)
  (let ((c ip-ctx))
    (while (!= c st-nil)
      (let ((m (oop-at c c-method)))
        (st-puts "  ")
        (if (!= (meth-owner m) st-nil) (put-class-name! (meth-owner m)))
        (st-puts ">>")
        (if (= (meth-sel m) st-nil) (st-puts "<block>") (st-put-str (meth-sel m)))
        (st-putc 10))
      (set! c (oop-at c c-sender)))))

; erreur fatale du runtime : message, pile d'appels, puis `trap 9`
(define (st-fail! msg)
  (st-puts msg)
  (st-putc 10)
  (st-backtrace)
  (st-fatal! 9))

; nom de la classe d'un objet ; "Foo class" pour une métaclasse
(define (put-class-name! c)
  (if (= (oop-class c) cls-metaclass)
      (begin (st-put-str (class-name (oop-at c cls-this))) (st-puts " class"))
      (st-put-str (class-name c))))

(define (dnu! sel rcv)
  (st-puts "doesNotUnderstand: ")
  (put-class-name! (oop-class rcv))
  (st-puts ">>")
  (st-put-str sel)
  (st-putc 10)
  (st-backtrace)
  (st-fatal! 3))

; --- contextes
; contexte pour `m` : arguments copiés depuis la pile de l'appelant (ip-sp - argc ..)
(define (new-context m rcv sender outer)
  (let ((nt (+ (meth-nargs m) (meth-ntemps m))))
    (let ((c (ctx-alloc (+ c-fixed nt (meth-stack m)) nt)))
      (ctx-at-put! c c-sender sender)
      (ctx-at-put! c c-pc (st-int 0))
      (ctx-at-put! c c-sp (st-int (+ c-fixed nt)))
      (ctx-at-put! c c-method m)
      (ctx-at-put! c c-rcv rcv)
      (ctx-at-put! c c-outer outer)
      c)))

; --- recyclage des contextes : un contexte qui revient (do-return!) sans s'être échappé est mis
; dans une liste libre par taille (ctx-free, chaînée par c-sender, fin = nil) ; le suivant de même
; taille le reprend (temporaires et pile remis à nil : le GC parcourt toute la pile). Échappé
; (bit meta-escaped de la méta) : capturé par une closure (PUSH_BLOCK : outer), ou visible par
; Smalltalk (primContext : toute la chaîne des appelants ; contexte d'un processus suspendu, lisible
; par frameContext : chaîne marquée au changement de processus). Listes vidées à chaque collecte
; (gc!) ; pas de recyclage dans un monde (mémoire Lisp partagée avec l'hôte).
(define meta-escaped 128)
(define ctx-free-max 64)
(define ctx-free (xmalloc (* 8 ctx-free-max)))
(mem-fill! ctx-free ctx-free-max 0)
(define (ctx-escape! c) (store (+ c 16) (| (load (+ c 16)) meta-escaped)))
(define (ctx-escape-chain! c)
  (while (and c (!= c st-nil))
    (ctx-escape! c)
    (set! c (oop-at c c-sender))))
; en ligne (activations : 30-interp, 31-stjit) : `c` (variable à 0) reçoit le contexte de `n` champs
; (`n` : une variable)
(define-syntax (ctx-alloc-into! c n)
  (begin
    (if (< n ctx-free-max) (set! c (aref ctx-free n)))
    (if c
        (let ((ca-next (oop-at c c-sender)))
          (aset! ctx-free n (if (= ca-next st-nil) 0 ca-next))
          (store (+ c 16) (<< n 8))
          ; temporaires et pile remis à nil : une ancienne valeur au-dessus de sp n'est jamais lue,
          ; mais le GC parcourt le contexte en entier (elle retiendrait un objet mort, tant que vit le
          ; contexte : celui d'un processus qui attend longtemps, par exemple) ; une seule instruction
          (mem-fill! (+ c (* 8 (+ 3 c-fixed))) (- n c-fixed) st-nil))
        (set! c (oop-alloc cls-context fmt-ptr n)))))
; contexte de n champs (nt temporaires et arguments à nil ; les champs fixes sont posés par
; l'appelant)
(define (ctx-alloc n nt)
  (let ((c 0))
    (ctx-alloc-into! c n)
    c))
(define (ctx-free-clear!) (mem-fill! ctx-free ctx-free-max 0))

; active `m` avec `argc` arguments et le receveur au sommet de la pile courante ;
; `closure` est le BlockClosure activé (nil pour une méthode)
; (new-context en ligne : contexte posé et chargé sans relire ses champs, arguments copiés d'un bloc)
(define (activate! m argc closure)
  (if (prof-counting?) (prof-call! m))
  (let ((base (- ip-sp argc)))
    (set! ip-sp (- base 1))
    (ctx-save!)
    ; activations comptées pour le JIT des méthodes (31-stjit) : compte à rebours tagué, décrémenté
    ; en ligne ; le reste (première activation, fin du compte, méthode compilée ou non compilable)
    ; par stjit-count!
    (let ((j (oop-at m m-jit)))
      (if (and (& j 1) (> j 3))
          (ctx-at-put! m m-jit (- j 2))
          (if (> j -1) (stjit-count! m j) (if opt-threshold (opt-sample! m j)))))
    (let ((nt (+ (meth-nargs m) (meth-ntemps m))))
      (let ((n (+ c-fixed nt (meth-stack m))) (c 0))
        (ctx-alloc-into! c n)
        (ctx-at-put! c c-sender ip-ctx)
        (ctx-at-put! c c-pc (st-int 0))
        (ctx-at-put! c c-sp (st-int (+ c-fixed nt)))
        (ctx-at-put! c c-method m)
        (if (= closure st-nil)
            (begin
              (ctx-at-put! c c-rcv (oop-at ip-ctx ip-sp))
              (ctx-at-put! c c-outer st-nil))
            (begin
              (ctx-at-put! c c-rcv (fwd (oop-at closure 2)))
              (ctx-at-put! c c-outer (oop-at closure 0))))
        (if argc (mem-copy! (+ c (* 8 (+ 3 c-fixed))) (+ ip-ctx (* 8 (+ 3 base))) (* 8 argc)))
        (set! ip-ctx c)
        (set! ip-pc 0)
        (set! ip-sp (+ c-fixed nt))
        ; un contexte de l'ancien tas (eden débordé) passe par ctx-cache! : il est mémorisé
        (if (< c nur-lo) (ctx-cache!) (ctx-cache-young! m))))))

; retour : rend `v` à l'appelant ; renvoie 1 si le contexte de base vient de finir. Le contexte qui
; revient est recyclé (ici même, chemin chaud) : son sender devient le suivant de sa liste libre, ou
; nil s'il n'est pas recyclé (contexte mort : retour non local, reprise)
(define (do-return! v)
  (let ((sender (oop-at ip-ctx c-sender)) (old ip-ctx))
    (let ((meta (load (+ old 16))))
      ; seulement un contexte jeune : un contexte de l'ancien tas (eden débordé) a sa marque du GC
      ; incrémental et reste mémorisé ; ctx-alloc réécrit la méta
      ; pas pendant le pas à pas (59-step : il compare des contextes) ; pas un contexte de base
      ; (sender nil) : la fin du processus (proc-finish-current!) le garde actif jusqu'au changement
      ; de processus, dont ctx-save! écrit encore son pc ; recyclé, il pouvait être repris entre-temps
      ; par new-context (processus idle créé par sched-reschedule!), qui recevait ce pc
      (if (and (= (& meta meta-escaped) 0) (!= sender st-nil) (not (stepping?)) (= (load old) cls-context) (>= old nur-lo) (< old nur-hi)
               (< meta (<< ctx-free-max 8)))
          (let ((n (>> meta 8)))
            (let ((h (aref ctx-free n)))
              (ctx-at-put! old c-sender (if h h st-nil))
              (aset! ctx-free n old)))
          (begin (probe-context-refused! old meta) (ctx-at-put! old c-sender st-nil))))
    (cond ((!= sender st-nil)
           ; ctx-load! en ligne, cache en ligne pour un sender jeune
           (set! ip-ctx sender)
           (set! ip-pc (int-val (oop-at sender c-pc)))
           (set! ip-sp (int-val (oop-at sender c-sp)))
           (if (< sender nur-lo)
               (ctx-cache!)
               (let ((m (oop-at sender c-method)))
                 (ctx-cache-young! m)))
           (push! v)
           0)
          ((proc-main?) 1)
          (else (proc-finish-current!) 0))))

; --- primitives (étendues à l'étape 5)
(define prim-block-value 100)

; renvoie 1 si la primitive a réussi (résultat déjà empilé ou contexte activé)
(define (do-prim! n argc)
  (if (and (>= n prim-block-value) (<= n (+ prim-block-value 4)))
      (let ((rcv (oop-at ip-ctx (- ip-sp (+ argc 1)))))
        (let ((blk (oop-at rcv 1)))
          ; méthode du bloc gelée = vérifiée (22-verify)
          (if (and (frozen? blk) (= (oop-class blk) cls-method) (= argc (meth-nargs blk)))
              (begin (activate! blk argc rcv) 1)
              0)))
      (run-prim-dispatch! n argc)))

;  si le receveur est une closure qui porte `sel` (slot sélecteur), elle est activée ; sinon,
; si la classe comprend `doesNotUnderstand:` (et `Message` existe), l'envoi est remplacé par
; `rcv doesNotUnderstand: (Message selector args)` ; sinon erreur fatale
(define (send-dnu! sel argc rcv)
  (if (and (ptr? rcv) (= (oop-class rcv) cls-block) (= (oop-at rcv 3) sel)
           (= argc (meth-nargs (oop-at rcv 1))))
      ; closure qui porte ce sélecteur : activée comme par value…
      (activate! (oop-at rcv 1) argc rcv)
      ; mandataire (33-proxy) : l'envoi va à son gestionnaire
      (if (proxy? rcv) (proxy-send! sel argc rcv) (send-dnu-message! sel argc rcv))))

(define (send-dnu-message! sel argc rcv)
  (let ((dsel (st-symbol "doesNotUnderstand:")) (mc (find-class "Message")))
    (if (and (!= mc 0) (lookup (oop-class rcv) dsel))
        (let ((args (array-new argc)) (msg (new-instance mc)) (i 0))
          (while (< i argc)
            (ctx-at-put! args i (arg! argc (+ i 1)))
            (set! i (+ i 1)))
          (ctx-at-put! msg 0 sel)
          (ctx-at-put! msg 1 args)
          (set! ip-sp (- ip-sp argc))
          (push! msg)
          (send! dsel 1 0))
        (dnu! sel rcv))))

; méthodes rapides (champ primitive négatif, posé par quick-method! à la compilation) : exécutées
; sans contexte. -1 `^self` ; -2 - i `^ivar i` ; -1000 - i `ivar i := argument. ^self` ;
; -1000000 - k constante : k = 0 `^nil`, 1 `^true`, 2 `^false`, 3 + j `^littéral j` (arguments
; ignorés)
(define quick-self -1)
(define quick-getter -2)
(define quick-setter -1000)
(define quick-const -1000000)

(define (quick-const-value m k)
  (cond ((= k 0) st-nil)
        ((= k 1) st-true)
        ((= k 2) st-false)
        (else (oop-at (meth-lits m) (- k 3)))))

(define (quick! p argc rcv m)
  (cond ((= p quick-self) (prim-return! argc rcv))
        ((> p quick-setter) (prim-return! argc (oop-at rcv (- quick-getter p))))
        ((<= p quick-const) (prim-return! argc (quick-const-value m (- quick-const p))))
        (else
         (barrier! rcv)
         (oop-at-put! rcv (- quick-setter p) (oop-at ip-ctx (- ip-sp 1)))
         (prim-return! argc rcv))))

(define (send! sel argc super)
  (let ((rcv (oop-at ip-ctx (- ip-sp (+ argc 1)))))
    (let ((m (let ((cls (if super (class-super (meth-owner (cur-method))) (oop-class rcv))))
               ; cache global sondé ici (succès : pas d'appel à lookup, qui le resonde en cas d'échec) ;
               ; sa première voie testée sur place (mc-probe n'est pas inliné : un appel de moins)
               (let ((e (+ mc-data (<< (& (>> (^ cls sel) 4) (- mc-size 1)) 5))))
                 (if (and (= (load e) cls) (= (load (+ e 8)) sel) (= (load (+ e 24)) mc-epoch))
                     (load (+ e 16))
                     (let ((h (mc-probe cls sel))) (if h h (lookup cls sel))))))))
      (cond
        ((= m 0) (send-dnu! sel argc rcv))
        ; receveur transféré : pile suivie, envoi refait
        ((= m -1) (fwd-fix-stack! (+ argc 1)) (send! sel argc super))
        (else
          (let ((p (meth-prim m)))
            (cond ((= p 0) (activate! m argc st-nil))
                  ((< p 0) (if (prof-counting?) (prof-call! m)) (quick! p argc rcv m))
                  ((begin (set! prim-method m) (if (prof-counting?) (prof-prim! m p argc) (do-prim! p argc))) 0)
                  ; primitive en échec : elle a pu collecter, la méthode est relue dans sa racine
                  (else (prim-failed! argc)))))))))

; les n valeurs du sommet de la pile (receveur et arguments) : transférés remplacés par leur remplaçant
(define (fwd-fix-stack! n)
  (let ((k 1))
    (while (<= k n)
      (let ((v (oop-at ip-ctx (- ip-sp k))))
        (if (fwd-replaced? v) (ctx-at-put! ip-ctx (- ip-sp k) (fwd-chase v))))
      (set! k (+ k 1)))))

; contexte dont `d` niveaux englobent le contexte actif
(define (outer-ctx d)
  (let ((c ip-ctx))
    (while (> d 0)
      (set! c (oop-at c c-outer))
      (set! d (- d 1)))
    c))

; --- boucle principale : exécute jusqu'au retour du contexte de base, renvoie sa valeur
; mis à 1 pour interrompre `run!` (erreur récupérable du REPL) ; 2 = le contexte de base a été
; terminé par un déroulement (prim 122) : `run!` rend nil normalement
(define st-abort 0)
(define repl-mode 0)

; couleur ANSI des messages d'erreur du REPL (`0` pour revenir à la normale)
(define (repl-color! code)
  (if repl-mode
      (begin (st-putc 27) (st-puts "[") (st-puts code) (st-puts "m"))))

; état de la boucle : globales (les gestionnaires d'opcodes sont des fonctions séparées)
(define run-done 0)
(define run-result 0)
(declare (gc-transient run-result))
; époque des run! : changée par l'import d'une image préservée (image-start!, 88-image) ; un run!
; pendant lequel elle a changé arrête aussi les run! englobants et leur rend sa valeur (leurs
; contextes sont ceux du monde d'avant : prim 242 du chargeur Smalltalk, envois depuis le Lisp)
(define run-epoch 0)

; arrête run! (1 = erreur récupérable du REPL, 2 = contexte de base terminé par un déroulement) :
; la boucle ne teste que run-done
(define (st-abort! v)
  (set! st-abort v)
  (set! run-done 1)
  (set! run-break 1))

; retour du contexte en cours ; celui du contexte de départ du processus principal finit run! avec v
; (do-return! ne rend 1 que dans ce cas, sans collecter : v est encore juste ; gc-guarded)
(define (finish-return! v)
  (if (do-return! v) (begin (set! run-result v) (set! run-done 1) (set! run-break 1))))

; --- gestionnaires d'opcodes, appelés par la table op-table (indexée par l'opcode)
(define (op-h-push-self) (push! (cur-rcv)))
(define (op-h-push-nil) (push! st-nil))
(define (op-h-push-true) (push! st-true))
(define (op-h-push-false) (push! st-false))
(define (op-h-push-lit) (push! (cur-lit (fetch!))))
(define (op-h-push-temp) (push! (oop-at ip-ctx (+ c-fixed (fetch!)))))
(define (op-h-push-ivar) (push! (oop-at (cur-rcv) (fetch!))))
(define (op-h-push-global) (push! (oop-at (cur-lit (fetch!)) 1)))
(define (op-h-push-outer)
  (let ((d (fetch!)))
    (push! (oop-at (outer-ctx d) (+ c-fixed (fetch!))))))
(define (op-h-store-temp) (ctx-at-put! ip-ctx (+ c-fixed (fetch!)) (top!)))
(define (op-h-store-ivar)
  (let ((o (cur-rcv)))
    (barrier! o)
    (oop-at-put! o (fetch!) (top!))))
(define (op-h-store-global) (oop-at-put! (cur-lit (fetch!)) 1 (top!)))
(define (op-h-store-outer)
  (let ((d (fetch!)))
    (let ((o (outer-ctx d)))
      (ctx-at-put! o (+ c-fixed (fetch!)) (top!))
      (ctx-touch! o))))
(define (op-h-pop) (set! ip-sp (- ip-sp 1)))
(define (op-h-dup) (push! (top!)))
(define (op-h-send)
  (gc-check!)
  (let ((sel (cur-lit (fetch!))))
    (send! sel (fetch!) 0)))
(define (op-h-super-send)
  (gc-check!)
  (let ((sel (cur-lit (fetch!))))
    (send! sel (fetch!) 1)))
(define (op-h-return-top) (finish-return! (pop!)))
(define (op-h-return-self) (finish-return! (cur-rcv)))
(define (op-h-jump)
  (let ((t (fetch16!)))
    ; saut arrière : compte pour la compilation de la méthode (31-stjit)
    (if (< t ip-pc) (stjit-loop!))
    (set! ip-pc t)))
(define (op-h-jump-false)
  (let ((target (fetch16!)) (v (pop!)))
    (cond ((= v st-false) (set! ip-pc target))
          ((!= v st-true) (must-be-boolean! v (- ip-pc 3))))))
(define (op-h-jump-true)
  (let ((target (fetch16!)) (v (pop!)))
    (cond ((= v st-true) (set! ip-pc target))
          ((!= v st-false) (must-be-boolean! v (- ip-pc 3))))))
; saut conditionnel (ifTrue:, and:, whileTrue:… compilés en ligne) sur une valeur qui n'est pas un
; booléen : `valeur mustBeBoolean` (comme Squeak ; Object>>mustBeBoolean signale NonBooleanReceiver,
; une erreur ordinaire) ; le saut, à `pc`, est refait avec la valeur rendue
(define (must-be-boolean! v pc)
  (set! ip-pc pc)
  (push! v)
  (gc-check!)
  (send! (st-symbol "mustBeBoolean") 0 0))
(define (op-h-push-block)
  (gc-check!)
  ; le contexte est capturé (outer de la closure) : jamais recyclé
  (ctx-escape! ip-ctx)
  (let ((c (oop-alloc cls-block fmt-ptr 4)))
    (ctx-at-put! c 0 ip-ctx)
    (ctx-at-put! c 1 (cur-lit (fetch!)))
    (ctx-at-put! c 2 (cur-rcv))
    (push! c)))
(define (op-h-irq-return) (st-irq-return!))
(define (op-h-discard-return)
  (let ((sender (oop-at ip-ctx c-sender)))
    (ctx-at-put! ip-ctx c-sender st-nil)
    (ctx-load! sender)))
(define (op-h-bad) (st-fail! "bad bytecode"))

; RETURN_HOME (retour non local) : la valeur au sommet est rendue par la « maison » du bloc actif
; (contexte de méthode au bout de la chaîne des outer) si elle est encore sur la chaîne des appelants
; du contexte actif (même processus, même run!). Sans ensure:/ifCurtailed: ni trampoline
; d'interruption entre les deux : retour direct (les contextes abandonnés ne sont pas recyclés) ;
; sinon `maison nonLocalReturn: v` (Smalltalk : blocs de déroulement, puis prim 122). Maison morte
; (déjà revenue, autre processus) : `contexte cannotReturn: v` ; sa valeur est rendue par le bloc
; (le générateur fait toujours suivre BLOCK_RETURN). La place de pile suffit : m-stack a 2 cases de
; marge.
(define (unwind-frame? c)
  (let ((m (oop-at c c-method)))
    (or (= m st-irq-method)
        (let ((p (oop-at m m-prim))) (or (= p (st-int 123)) (= p (st-int 124)))))))
(define (op-h-return-home)
  (gc-check!)
  (let ((home ip-ctx) (c ip-ctx) (slow 0))
    (while (!= (oop-at home c-outer) st-nil) (set! home (oop-at home c-outer)))
    (while (and (!= c home) (!= c st-nil))
      (if (unwind-frame? c) (set! slow 1))
      (set! c (oop-at c c-sender)))
    (cond ((= c st-nil) (return-home-send! ip-ctx "cannotReturn:"))
          (slow (return-home-send! home "nonLocalReturn:"))
          (else
            (let ((v (pop!)))
              (set! ip-ctx home)
              (ctx-cache!)
              (finish-return! v))))))
(define (return-home-send! rcv name)
  (ctx-escape-chain! ip-ctx)
  (let ((v (pop!)))
    (push! rcv)
    (push! v)
    (send! (st-symbol name) 1 0)))

; SEND_ARITH lit k : chemin rapide (deux SmallIntegers, mêmes conditions que les primitives
; 1-11 ; == : identité), sinon envoi normal du sélecteur (littéral lit)
(define (arith-fast k a b)
  (cond ((= k 0) (let ((r (+ a b))) (if (fits-int? r) (st-int r) 0)))
        ((= k 1) (let ((r (- a b))) (if (fits-int? r) (st-int r) 0)))
        ((= k 2) (st-bool (< a b)))
        ((= k 3) (st-bool (> a b)))
        ((= k 4) (st-bool (<= a b)))
        ((= k 5) (st-bool (>= a b)))
        ((= k 6) (st-bool (= a b)))
        ((= k 7) (st-bool (!= a b)))
        ((= k 8) (int-mul a b))
        (else 0)))

(define (op-h-send-arith)
  (let ((lit (fetch!)) (k (fetch!)))
    (let ((a (oop-at ip-ctx (- ip-sp 2))) (b (oop-at ip-ctx (- ip-sp 1))))
      (let ((r (cond ((= k 9) (st-bool (or (= a b) (and fwd-live (fwd-same? a b)))))
                     ((and (int? a) (int? b)) (arith-fast k (int-val a) (int-val b)))
                     (else 0))))
        (if r
            (begin
              (set! ip-sp (- ip-sp 1))
              (ctx-at-put! ip-ctx (- ip-sp 1) r))
            (begin
              (gc-check!)
              (send! (cur-lit lit) 1 0)))))))

;
; SEND_SPECIAL lit argc : envoi d'un sélecteur courant (special-sels, 20-bytecode). Chemin rapide :
; la primitive que l'envoi exécuterait pour la classe exacte du receveur (special-prim : la méthode
; trouvée par la recherche a une primitive de 1 à 24, ou elle renvoie `^self autre args` à une
; méthode qui en a une, au plus 3 renvois), appelée directement, sans contexte pour les renvois ;
; si elle échoue (pile intacte, aucun effet), ou s'il n'y en a pas : envoi normal. Une redéfinition
; est donc respectée (la recherche est l'oracle). Verdict gardé par (classe, sélecteur) dans
; sp-cache, valable pour une génération du cache des méthodes (mc-epoch). Pas de chemin rapide
; pendant les comptes exacts du profileur, le pas à pas du débogueur et un transfert paresseux
; (fwd-live) : l'envoi normal s'en charge.
; Cache à deux voies : sp-cache-size ensembles de 64 octets, deux entrées [classe sélecteur verdict
; génération] ; l'ensemble est choisi par (classe ^ sélecteur) ; un verdict nouveau va dans la voie
; 0, l'ancienne voie 0 passe dans la voie 1. Avec un seul emplacement par ensemble, deux couples
; chauds de même ensemble s'évinçaient à chaque envoi (bench/gcpause, deux sélecteurs de
; printString : +7 % d'instructions, selon la disposition du tas). 31-stjit lit les deux voies.
(define sp-cache-size 256)
(define sp-cache (xmalloc (* 64 sp-cache-size)))
(mem-fill! sp-cache (* 8 sp-cache-size) 0)

; entrée de la voie e valable pour (cls, sel)
(define (sp-hit? e cls sel) (and (= (load e) cls) (= (load (+ e 8)) sel) (= (load (+ e 24)) mc-epoch)))

; sélecteur auquel la méthode `m` (argc arguments) renvoie tel quel (code `^self sel args` : les
; arguments dans l'ordre, sans temporaire lu ni autre envoi), ou 0
(define (special-forward m argc)
  (let ((code (meth-code m)) (n (+ 5 (* 2 argc))) (ok 1) (i 0) (p (+ 1 (* 2 argc))))
    (let ((len (oop-size code)))
      ; un RETURN_SELF final (inatteignable) est permis
      (if (or (< len n) (> len (+ n 1)) (!= (oop-byte-at code 0) op-push-self)) (set! ok 0))
      (while (and ok (< i argc))
        (if (or (!= (oop-byte-at code (+ 1 (* 2 i))) op-push-temp) (!= (oop-byte-at code (+ 2 (* 2 i))) i)) (set! ok 0))
        (set! i (+ i 1)))
      (if (and ok
               (or (= (oop-byte-at code p) op-send) (= (oop-byte-at code p) op-send-special))
               (= (oop-byte-at code (+ p 2)) argc)
               (= (oop-byte-at code (+ p 3)) op-return-top))
          (meth-lit m (oop-byte-at code (+ p 1)))
          0))))

; primitive (1 à 24 : groupe run-prim!, sans allocation ni refus dans un vat ou un conteneur) que
; l'envoi de `sel` (argc arguments) à une instance de `cls` exécuterait d'abord, ou 0
(define (special-prim cls sel argc)
  (let ((m (lookup cls sel)) (r -1) (k 0))
    (while (< r 0)
      (if (or (<= m 0) (> k 3) (!= (meth-nargs m) argc))
          (set! r 0)
          (let ((p (meth-prim m)))
            (cond ((> p 0) (set! r (if (<= p 24) p 0)))
                  ((< p 0) (set! r 0))
                  (else
                   (let ((s (special-forward m argc)))
                     (if s
                         (begin (set! m (lookup cls s)) (set! k (+ k 1)))
                         (set! r 0))))))))
    r))

; primitive du chemin rapide pour (cls, sel) : sp-cache, sinon special-prim (gardé)
(define (special-cached cls sel argc)
  (let ((e (+ sp-cache (<< (& (>> (^ cls sel) 4) (- sp-cache-size 1)) 6))))
    (cond
      ((sp-hit? e cls sel) (load (+ e 16)))
      ((sp-hit? (+ e 32) cls sel) (load (+ e 48)))
      (else
        (let ((p (special-prim cls sel argc)))
          (if (or (young? cls) (young? sel)) (set! mc-young 1))
          ; voie 0 → voie 1, le nouveau verdict en voie 0
          (mem-copy! (+ e 32) e 32)
          (store e cls)
          (store (+ e 8) sel)
          (store (+ e 16) p)
          (store (+ e 24) mc-epoch)
          p)))))

; 1 si le chemin rapide a fait l'envoi (résultat empilé), 0 sinon (pile intacte)
(define (special-fast! lit argc)
  (if (or (prof-counting?) (stepping?) fwd-live)
      0
      (let ((p (special-cached (oop-class (oop-at ip-ctx (- ip-sp (+ argc 1)))) (cur-lit lit) argc)))
        (if p (run-prim! p argc) 0))))

(define (op-h-send-special)
  (let ((lit (fetch!)) (argc (fetch!)))
    (if (not (special-fast! lit argc))
        (begin
          (gc-check!)
          (send! (cur-lit lit) argc 0)))))

; bytecodes des méthodes optimisées (32-optimized)
(define (op-h-test-class) (push! (st-bool (= (oop-class (top!)) (cur-lit (fetch!))))))
(define (op-h-push-ivar-of)
  (let ((t (fetch!)))
    (push! (opt-ivar-at (oop-at ip-ctx (+ c-fixed t)) (fetch!)))))
(define (op-h-store-ivar-of)
  (let ((t (fetch!)))
    (opt-ivar-at-put! (oop-at ip-ctx (+ c-fixed t)) (fetch!) (top!))))
(define (op-h-push-context)
  (ctx-escape-chain! ip-ctx)
  (push! ip-ctx))

(define op-table 0)

(define (op-table-init!)
  (set! op-table (malloc (* 8 256)))
  (let ((i 0))
    (while (< i 256)
      (aset! op-table i op-h-bad)
      (set! i (+ i 1))))
  (aset! op-table op-push-self op-h-push-self)
  (aset! op-table op-push-nil op-h-push-nil)
  (aset! op-table op-push-true op-h-push-true)
  (aset! op-table op-push-false op-h-push-false)
  (aset! op-table op-push-lit op-h-push-lit)
  (aset! op-table op-push-temp op-h-push-temp)
  (aset! op-table op-push-ivar op-h-push-ivar)
  (aset! op-table op-push-global op-h-push-global)
  (aset! op-table op-push-outer op-h-push-outer)
  (aset! op-table op-store-temp op-h-store-temp)
  (aset! op-table op-store-ivar op-h-store-ivar)
  (aset! op-table op-store-global op-h-store-global)
  (aset! op-table op-store-outer op-h-store-outer)
  (aset! op-table op-pop op-h-pop)
  (aset! op-table op-dup op-h-dup)
  (aset! op-table op-send op-h-send)
  (aset! op-table op-super-send op-h-super-send)
  (aset! op-table op-return-top op-h-return-top)
  (aset! op-table op-return-self op-h-return-self)
  (aset! op-table op-block-return op-h-return-top)
  (aset! op-table op-jump op-h-jump)
  (aset! op-table op-jump-false op-h-jump-false)
  (aset! op-table op-jump-true op-h-jump-true)
  (aset! op-table op-push-block op-h-push-block)
  (aset! op-table op-irq-return op-h-irq-return)
  (aset! op-table op-discard-return op-h-discard-return)
  (aset! op-table op-send-arith op-h-send-arith)
  (aset! op-table op-return-home op-h-return-home)
  (aset! op-table op-send-special op-h-send-special)
  (aset! op-table op-test-class op-h-test-class)
  (aset! op-table op-push-ivar-of op-h-push-ivar-of)
  (aset! op-table op-store-ivar-of op-h-store-ivar-of)
  (aset! op-table op-push-context op-h-push-context)
  (aset! op-table op-int-arith op-h-send-arith))

(op-table-init!)

; --- boucle de run! (épique #105, étape 6). Deux boucles :
; - run-fast! (par défaut) : les bytecodes courants sont traités dans la boucle même (case : table de
;   sauts de la VM), avec pc, sp, contexte, code et littéraux dans des variables locales ; les autres
;   passent par op-table (run-slow : registres rendus aux globales avant, relus après). La fenêtre
;   d'interruption (sti/cli) n'est ouverte qu'après un gestionnaire de op-table : envois, retours,
;   sauts arrière… (comme les VM qui ne regardent les interruptions qu'aux envois et aux sauts
;   arrière) ; une suite de bytecodes en ligne est sans boucle (un saut arrière passe par la fenêtre),
;   donc l'attente est bornée par la taille d'une méthode. Rien en ligne ne collecte, n'alloue ni ne
;   change de contexte : les locales restent justes entre deux run-slow.
; - run-hooked! : chaque bytecode par op-table, fenêtre à chaque bytecode : quand la table est
;   remplacée (op-hooked : --opstats, couverture du fuzz), pour que tous les bytecodes y passent, et
;   pendant que le profileur échantillonne (prof-on, 57-profile : un échantillon à n'importe quel
;   bytecode, sinon les lignes sans envoi n'en auraient jamais).
; run-break arrête la boucle en cours : posé avec run-done (finish-return!, st-abort!) et par
; run-retune! (choix de la boucle changé) ; run! reprend alors la boucle qui convient.
(define run-break 0)
(define op-hooked 0)
(define (run-retune!) (set! run-break 1))
(define (op-hook!)
  (set! op-hooked 1)
  (run-retune!))

; gestionnaire hors de la boucle (h), le pc au bytecode à traiter ou à reprendre : registres
; rendus aux globales, h ; si run! s'arrête, sortie (sans fenêtre : un contexte d'interruption
; injecté resterait au-dessus) ; sinon fenêtre d'interruption, registres relus
(define-syntax (run-slow h)
  (begin
    (set! ip-pc (- p code))
    (set! ip-sp (- (>> (- s ctx) 3) 3))
    h
    (if run-break (return 0))
    (sti)
    (cli)
    (set! ctx ip-ctx)
    (set! code ip-code)
    (set! p (+ code ip-pc))
    (set! s (+ ctx (* 8 (+ ip-sp 3))))))

; SEND_SPECIAL lit argc depuis run-fast! (s, p, ctx, code : ses registres) : verdict de sp-cache
; (special-fast!) trouvé et primitive (1 à 24 : ni allocation ni changement de contexte) réussie :
; la nouvelle adresse de sommet de pile (ip-pc, ip-sp posés) ; verdict 0 (pas de primitive) : 0, envoi
; normal sans resonder ; sinon -1 (absent, primitive en échec : pile intacte), le gestionnaire
(define (special-inline! s p ctx code)
  (let ((k (load u8 (+ p 2))) (a 0) (b 0) (r 0))
    (set! a (load (- s (* 8 (+ k 1)))))
    (set! a (if (imm? a) (if (int? a) cls-smallint cls-smallfloat) (load a)))
    (set! b (load (+ ip-lits (* 8 (+ (load u8 (+ p 1)) 3)))))
    (set! r (+ sp-cache (<< (& (>> (^ a b) 4) (- sp-cache-size 1)) 6)))
    (set! r (cond ((sp-hit? r a b) (load (+ r 16)))
                  ((sp-hit? (+ r 32) a b) (load (+ r 48)))
                  (else -1)))
    (if (or (prof-counting?) (stepping?) fwd-live) (set! r -1))
    (if (> r 0)
        (begin
          (set! ip-pc (- p code))
          (set! ip-sp (- (>> (- s ctx) 3) 3))
          (if (run-prim-fast! r k) (+ ctx (* 8 (+ ip-sp 3))) -1))
        r)))

; registres en adresses : p = adresse du bytecode (ip-code + ip-pc), s = adresse de la prochaine case
; libre de la pile (case ip-sp du contexte) ; case i du contexte : (+ ctx (* 8 (+ i 3))). Un
; bytecode en ligne lit ses opérandes à p + 1… et n'avance p qu'à la fin ; en cas de repli vers
; op-table, p est encore sur lui (le gestionnaire relit tout).
(define (run-fast!)
  (let ((p (+ ip-code ip-pc)) (s (+ ip-ctx (* 8 (+ ip-sp 3)))) (ctx ip-ctx) (code ip-code) (a 0) (b 0) (k 0) (r 0))
    (while 1
      (case (load u8 p)
        ; PUSH_SELF, PUSH_NIL, PUSH_TRUE, PUSH_FALSE
        ((0) (store s (load (+ ctx (* 8 (+ c-rcv 3))))) (set! s (+ s 8)) (set! p (+ p 1)))
        ((1) (store s st-nil) (set! s (+ s 8)) (set! p (+ p 1)))
        ((2) (store s st-true) (set! s (+ s 8)) (set! p (+ p 1)))
        ((3) (store s st-false) (set! s (+ s 8)) (set! p (+ p 1)))
        ; PUSH_LIT, PUSH_TEMP, PUSH_IVAR, PUSH_GLOBAL (valeur de l'association : champ 1)
        ((4) (store s (load (+ ip-lits (* 8 (+ (load u8 (+ p 1)) 3))))) (set! s (+ s 8)) (set! p (+ p 2)))
        ((5) (store s (load (+ ctx (* 8 (+ (load u8 (+ p 1)) (+ c-fixed 3)))))) (set! s (+ s 8)) (set! p (+ p 2)))
        ((6)
         (store s (load (+ (load (+ ctx (* 8 (+ c-rcv 3)))) (* 8 (+ (load u8 (+ p 1)) 3)))))
         (set! s (+ s 8))
         (set! p (+ p 2)))
        ((7) (store s (load (+ (load (+ ip-lits (* 8 (+ (load u8 (+ p 1)) 3)))) 32))) (set! s (+ s 8)) (set! p (+ p 2)))
        ; PUSH_OUTER d i : temporaire i du contexte d niveaux au-dessus (outer-ctx)
        ((8)
         (set! a ctx)
         (set! k (load u8 (+ p 1)))
         (while k
           (set! a (load (+ a (* 8 (+ c-outer 3)))))
           (set! k (- k 1)))
         (store s (load (+ a (* 8 (+ (load u8 (+ p 2)) (+ c-fixed 3))))))
         (set! s (+ s 8))
         (set! p (+ p 3)))
        ; STORE_TEMP
        ((9) (store (+ ctx (* 8 (+ (load u8 (+ p 1)) (+ c-fixed 3)))) (load (- s 8))) (set! p (+ p 2)))
        ; STORE_IVAR : objet gelé ou surveillé (barrier!) par le gestionnaire
        ((10)
         (set! a (load (+ ctx (* 8 (+ c-rcv 3)))))
         (if (& (load (+ a 16)) 72)
             (run-slow (call (aref op-table (fetch!))))
             (begin (oop-at-put! a (load u8 (+ p 1)) (load (- s 8))) (set! p (+ p 2)))))
        ; POP, DUP
        ((13) (set! s (- s 8)) (set! p (+ p 1)))
        ((14) (store s (load (- s 8))) (set! s (+ s 8)) (set! p (+ p 1)))
        ; JUMP : en arrière, compte du JIT des méthodes (stjit-loop!) et fenêtre
        ((20)
         (set! a (+ code (load u16 (+ p 1))))
         (if (< a (+ p 3))
             (begin (set! p a) (run-slow (stjit-loop!)))
             (set! p a)))
        ; JUMP_FALSE, JUMP_TRUE : valeur qui n'est pas un booléen par must-be-boolean! (saut refait
        ; avec la valeur rendue) ; en arrière, fenêtre
        ((21)
         (set! s (- s 8))
         (set! a (load s))
         (cond ((= a st-false)
                (set! b (+ code (load u16 (+ p 1))))
                (if (< b (+ p 3)) (begin (set! p b) (run-slow 0)) (set! p b)))
               ((= a st-true) (set! p (+ p 3)))
               (else (run-slow (must-be-boolean! a (- p code))))))
        ((22)
         (set! s (- s 8))
         (set! a (load s))
         (cond ((= a st-true)
                (set! b (+ code (load u16 (+ p 1))))
                (if (< b (+ p 3)) (begin (set! p b) (run-slow 0)) (set! p b)))
               ((= a st-false) (set! p (+ p 3)))
               (else (run-slow (must-be-boolean! a (- p code))))))
        ; SEND_ARITH, INT_ARITH : deux SmallIntegers (+ - < > <= >= = ~=, comme arith-fast ; les
        ; comparaisons directement sur les valeurs étiquetées, *) ou == (sans transfert paresseux en
        ; cours) ; sinon le gestionnaire
        ((26 33)
         (set! a (load (- s 16)))
         (set! b (load (- s 8)))
         (set! k (load u8 (+ p 2)))
         (set! r 0)
         (if (& (& a b) 1)
             (case k
               ((0) (set! r (+ (int-val a) (int-val b))) (set! r (if (fits-int? r) (st-int r) 0)))
               ((1) (set! r (- (int-val a) (int-val b))) (set! r (if (fits-int? r) (st-int r) 0)))
               ((2) (set! r (if (< a b) st-true st-false)))
               ((3) (set! r (if (> a b) st-true st-false)))
               ((4) (set! r (if (<= a b) st-true st-false)))
               ((5) (set! r (if (>= a b) st-true st-false)))
               ((6) (set! r (if (= a b) st-true st-false)))
               ((7) (set! r (if (!= a b) st-true st-false)))
               ((8) (set! r (int-mul (int-val a) (int-val b))))))
         (if (= k 9) (if (= a b) (set! r st-true) (if (not fwd-live) (set! r st-false))))
         (if r
             (begin (set! s (- s 8)) (store (- s 8) r) (set! p (+ p 3)))
             (run-slow (call (aref op-table (fetch!))))))
        ; SEND_SPECIAL : special-inline! (hors de la boucle : son code compilé reste petit)
        ((28)
         (set! r (special-inline! s p ctx code))
         (cond ((> r 0) (set! s r) (set! p (+ p 3)))
               ((= r 0)
                (set! b (load u8 (+ p 1)))
                (set! k (load u8 (+ p 2)))
                (set! p (+ p 3))
                (run-slow (begin (gc-check!) (send! (cur-lit b) k 0))))
               (else (run-slow (call (aref op-table (fetch!)))))))
        (else (run-slow (call (aref op-table (fetch!)))))))))

(define (run-hooked!)
  (while (= run-break 0)
    ; fenêtre d'interruption : seul endroit où la VM livre une interruption (voir 49-irq)
    (sti)
    (cli)
    (call (aref op-table (fetch!)))))

(define (run!)
  (set! run-level (+ run-level 1))
  ; résultat d'un run! englobant gardé en racine (des collectes ont lieu pendant celui-ci)
  (root-add! run-result)
  (let ((saved-done run-done) (result 0) (epoch run-epoch))
    (set! run-done (!= st-abort 0))
    (set! run-result 0)
    (while (not run-done)
      (set! run-break 0)
      (if (or op-hooked prof-on) (run-hooked!) (run-fast!)))
    (set! result run-result)
    ; un abandon, une image importée arrêtent aussi un run! englobant
    (set! run-done (or saved-done (!= st-abort 0) (!= epoch run-epoch)))
    ; boucle englobante : elle s'arrête aussi si le choix de la boucle a pu changer pendant celui-ci
    (set! run-break (or run-done op-hooked prof-on))
    (set! run-result (root-pop!))
    (if (!= epoch run-epoch) (set! run-result result))
    (if (= st-abort 2) (begin (set! st-abort 0) (set! result st-nil)))
    (set! run-level (- run-level 1))
    result))

; --- appel depuis Lisp : envoie `sel` à `rcv` avec `argc` (0 à 3) arguments
(define (st-send rcv sel argc a b c)
  (let ((asm (asm-new 0 0)))
    (asm-reserve! asm 4)
    (asm-op! asm op-send (asm-lit! asm sel) argc)
    (asm-op! asm op-return-top 0 0)
    (let ((m (asm-finish! asm st-nil cls-object)))
      (let ((ctx (new-context m st-nil st-nil st-nil)))
        (run-outer-push!)
        (set! ip-ctx ctx)
        (ctx-cache!)
        (set! ip-pc 0)
        (set! ip-sp c-fixed)
        (push! rcv)
        (if (> argc 0) (push! a))
        (if (> argc 1) (push! b))
        (if (> argc 2) (push! c))
        (let ((r (run!)))
          (run-outer-pop!)
          r)))))

(define (st-send0 rcv sel) (st-send rcv sel 0 0 0 0))
(define (st-send1 rcv sel a) (st-send rcv sel 1 a 0 0))
(define (st-send2 rcv sel a b) (st-send rcv sel 2 a b 0))

; --- méthodes primitives et blocs
(define (make-prim-method nargs prim sel owner)
  (let ((a (asm-new nargs 0)))
    (asm-op! a op-return-self 0 0)
    (let ((m (asm-finish! a sel owner)))
      (oop-at-put! m m-prim (st-int prim))
      m)))

(define (install-block-prims!)
  (method-install! cls-block (st-symbol "value") (make-prim-method 0 100 (st-symbol "value") cls-block))
  (method-install! cls-block (st-symbol "value:") (make-prim-method 1 101 (st-symbol "value:") cls-block))
  (method-install! cls-block (st-symbol "value:value:") (make-prim-method 2 102 (st-symbol "value:value:") cls-block))
  (method-install! cls-block (st-symbol "value:value:value:") (make-prim-method 3 103 (st-symbol "value:value:value:") cls-block))
  (method-install! cls-block (st-symbol "value:value:value:value:") (make-prim-method 4 104 (st-symbol "value:value:value:value:") cls-block)))
