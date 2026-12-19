;  Profileur du code Smalltalk (plan-st-profiler). Échantillonnage : quand le profileur est actif,
; le tick de la VM (vecteur TICK, st-on-tick) revient au moins toutes les prof-period instructions ;
; à chaque tick, la pile de contextes du processus actif est relevée (méthode et ligne de chaque
; cadre, pile de l'appelant d'un run! imbriqué comprise) et ajoutée à un arbre d'appels en mémoire
; Lisp : un nœud par chemin (fonction, ligne de l'appel dans le parent), des feuilles « propres »
; (clé 0) par ligne. Le poids d'un échantillon = instructions de la VM depuis le précédent, moins
; celles du profileur lui-même (exact : INSTR_COUNT ; total = instructions du programme).
;  Clés : rang + 1 d'un objet (méthode, bloc, processus) dans prof-objs (Array du tas, racine du
; GC ; repéré par son oid, stable à travers les collectes) ; négatives = pseudo-fonctions du
; runtime (prof-key-*). Rien dans un monde.

(define prof-on 0)
(define prof-period 10000)
; compteur d'instructions à la fin du dernier échantillon
(define prof-last 0)
(define prof-samples 0)
(define prof-total 0)
; nœuds : 7 mots [clé ligne parent premier-fils frère instructions octets], nœud 0 = racine
(define prof-nodes 0)
(define prof-nnodes 0)
(define prof-max-nodes 200000)
(define prof-objs 0)
(define prof-nobjs 0)
(define prof-index 0)
(define prof-frames 0)
(define prof-key-root -9)
(define prof-key-main -6)
; niveau des run! en cours, et pour chaque run! imbriqué le contexte et le pc de l'appelant
; (rang dans st-roots), avec son processus
(define run-level 0)
(define run-outer 0)

; instructions exécutées plus le travail facturé (instructions par blocs, ops Sys : `Vm::bill`)
;  temps virtuel en instructions (travail facturé compris, sans ce que CLOCK_HIDE retire : les
; contrôles de ST_GC_VERIFY ne comptent ni dans les durées ni dans les échantillons)
(define (instr-count) (sys 74 0 2 0 0))

;  Comptes exacts (prof-counting) : chaque activation (activate!, stjit-activate!), méthode rapide
; et primitive réussie compte un arc (méthode appelante, ligne de l'envoi, méthode appelée) dans
; une table plate ; une primitive y ajoute son coût exact (instructions pendant la primitive, moins
; celles des échantillons pris dedans (run! imbriqué) et du profileur). Le coût des crochets est
; retiré de l'échantillon suivant (prof-excl) ; prof-ovh = instructions du profileur au total.
(define prof-counting 0)
; lu par les chemins chauds : 0 tant que l'invariant inv-no-profiler tient (17-invariants.lisp)
(define (prof-counting?) (if inv-no-profiler 0 prof-counting))
(define prof-edges 0)
(define prof-ev 0)
(define prof-nedges 0)
(define prof-excl 0)
(define prof-ovh 0)
; par arc, le coût maximal d'un seul appel d'une primitive (instructions, collectes déclenchées
; comprises : c'est le temps pendant lequel rien d'autre n'a tourné dans la VM)
(define prof-emax 0)
; octets alloués : à la fin du dernier échantillon, et attribués aux échantillons au total
(define prof-last-alloc 0)
(define prof-total-alloc 0)
; instructions des collectes mesurées (arcs vers <GC mineure> -1, <GC complète> -2)
(define prof-gc-total 0)
(define prof-key-gc-minor -1)
(define prof-key-gc-full -2)

(define (pe-get e k) (vec-get prof-ev (+ (* 6 e) k)))
(define (pe-add! e k v) (vec-set! prof-ev (+ (* 6 e) k) (+ (pe-get e k) v)))
; arc (appelant, ligne, appelé), créé au premier besoin (clés de moins de 2^19)
(define (prof-edge! ck line mk)
  (let ((h (+ (* (+ (* (+ ck 524288) 1048576) (& line 1048575)) 1048576) (+ mk 524288))))
    (let ((i (hash-get prof-edges h)))
      (if i
          (- i 1)
          (let ((e prof-nedges))
            (vec-push! prof-ev ck) (vec-push! prof-ev line) (vec-push! prof-ev mk)
            (vec-push! prof-ev 0) (vec-push! prof-ev 0) (vec-push! prof-ev 0)
            (vec-push! prof-emax 0)
            (set! prof-nedges (+ e 1))
            (hash-put! prof-edges h (+ e 1))
            e)))))
(define (prof-hook-end! t0)
  (let ((d (- (instr-count) t0)))
    (set! prof-excl (+ prof-excl d))
    (set! prof-ovh (+ prof-ovh d))))
; arc du contexte actif (ip-pc juste après l'envoi) vers m
(define (prof-edge-to! m)
  (let ((c (oop-at ip-ctx c-method)))
    (prof-edge! (prof-key c) (prof-line c (- ip-pc 1)) (prof-key m))))
; activation de m (méthode, bloc, méthode rapide) depuis le contexte actif
(define (prof-call! m)
  (let ((t0 (instr-count)))
    (pe-add! (prof-edge-to! m) 3 1)
    (prof-hook-end! t0)))
; primitive p de la méthode m : exécutée (rend le résultat de do-prim!), comptée si elle réussit
(define (prof-prim! m p argc)
  (if (or (and (>= p prim-block-value) (<= p (+ prim-block-value 4))))
      (do-prim! p argc)
      (let ((t0 (instr-count)))
        (let ((e (prof-edge-to! m)))
          (prof-hook-end! t0)
          (let ((s0 prof-total) (o0 prof-ovh) (g0 prof-gc-total) (sa0 prof-total-alloc) (a1 (alloc-total))
                (t1 (instr-count)))
            (let ((r (do-prim! p argc)))
              (let ((t2 (instr-count)))
                (if r
                    (begin
                      (pe-add! e 3 1)
                      ; sans les échantillons pris dedans (run! imbriqué), le profileur, les collectes
                      ; (comptées à part, arcs du GC) : pour le plus long appel comme pour le total
                      (let ((d (max 0 (- (- (- (- t2 t1) (- prof-total s0)) (- prof-ovh o0)) (- prof-gc-total g0)))))
                        (if (> d (vec-get prof-emax e)) (vec-set! prof-emax e d))
                        (pe-add! e 4 d))
                      (pe-add! e 5 (max 0 (- (- (alloc-total) a1) (- prof-total-alloc sa0))))))
                (prof-hook-end! t2)
                r)))))))

; --- run! imbriqués (st-send, st-run-method) : quand le profileur tourne, l'appelant est noté
; (rang dans st-roots de son contexte, pc, rang de son processus) pour relier les piles ; sinon un
; seul mot -1
(define (run-outer-push!)
  (if (= run-outer 0) (set! run-outer (vec-new)))
  (if (and prof-on (> run-level 0) ip-ctx)
      (begin
        (vec-push! run-outer (vec-len st-roots))
        (root-add! ip-ctx)
        (vec-push! run-outer ip-pc)
        (vec-push! run-outer (vec-len st-roots))
        (root-add! (if ip-proc ip-proc st-nil)))
      (vec-push! run-outer -1)))
; racines retirées (st-roots raccourci s'il n'a rien reçu au-dessus d'elles, sinon cases à nil)
(define (run-outer-pop!)
  (let ((n (vec-len run-outer)))
    (if (= (vec-get run-outer (- n 1)) -1)
        (set-vec-len! run-outer (- n 1))
        (let ((ri (vec-get run-outer (- n 3))))
          (set-vec-len! run-outer (- n 3))
          (if (= (vec-len st-roots) (+ ri 2))
              (set-vec-len! st-roots ri)
              (begin (vec-set! st-roots ri st-nil) (vec-set! st-roots (+ ri 1) st-nil)))))))

; --- nœuds
(define (pn-get n k) (vec-get prof-nodes (+ (* 7 n) k)))
(define (pn-set! n k v) (vec-set! prof-nodes (+ (* 7 n) k) v))
(define (pn-new! key line parent)
  (let ((n prof-nnodes) (i 0))
    (if (>= (* 7 (+ n 1)) (vec-len prof-nodes))
        (while (< i 7) (vec-push! prof-nodes 0) (set! i (+ i 1))))
    (set! prof-nnodes (+ n 1))
    (pn-set! n 0 key) (pn-set! n 1 line) (pn-set! n 2 parent) (pn-set! n 3 0) (pn-set! n 4 0)
    (pn-set! n 5 0) (pn-set! n 6 0)
    n))
; fils (clé, ligne) de p, créé au premier besoin (au-delà de prof-max-nodes : p lui-même)
(define (pn-child! p key line)
  (let ((c (pn-get p 3)) (r 0))
    (while (and c (= r 0))
      (if (and (= (pn-get c 0) key) (= (pn-get c 1) line)) (set! r c) (set! c (pn-get c 4))))
    (cond (r r)
          ((>= prof-nnodes prof-max-nodes) p)
          (else
           (let ((n (pn-new! key line p)))
             (pn-set! n 4 (pn-get p 3))
             (pn-set! p 3 n)
             n)))))

; clé d'un objet (méthode, bloc) : ajouté à prof-objs à sa première rencontre
(define (prof-key o)
  (let ((k (hash-get prof-index (oop-oid o))))
    (if k k (prof-key-add! (oop-oid o) o))))
(define (prof-key-add! oid o)
  (if (>= prof-nobjs (oop-size prof-objs))
      (let ((a (array-new (* 2 (oop-size prof-objs)))))
        (copy-elements! a 0 prof-objs 0 prof-nobjs)
        (set! prof-objs a)))
  (oop-at-put! prof-objs prof-nobjs o)
  (set! prof-nobjs (+ prof-nobjs 1))
  (hash-put! prof-index oid prof-nobjs)
  prof-nobjs)
; clé d'un processus : prof-objs ne garde pas le processus lui-même (racine du GC : un processus
; fini resterait en vie jusqu'à la fin du profil, avec tout ce que sa pile atteint — un serveur
; à un processus par connexion remplissait le tas), mais une étiquette #(#process nom oid)
(define (prof-proc-key-of p)
  (let ((k (hash-get prof-index (oop-oid p))))
    (if k
        k
        (let ((a (array-new 3)))
          (oop-at-put! a 0 (st-symbol "process"))
          (oop-at-put! a 1 (oop-at p 3))
          (oop-at-put! a 2 (st-int (oop-oid p)))
          (prof-key-add! (oop-oid p) a)))))

; ligne (relative à l'en-tête de la méthode englobante) du bytecode en pos
(define (prof-line m pos)
  (let ((ls (oop-at m m-lines)) (best 0))
    (if (and (ptr? ls) (!= ls st-nil))
        (let ((i 0) (n (oop-size ls)))
          (while (< i n)
            (if (<= (int-val (oop-at ls i)) pos)
                (begin (set! best (int-val (oop-at ls (+ i 1)))) (set! i (+ i 2)))
                (set! i n)))))
    best))

(define prof-key-idle -7)
(define (prof-proc-key)
  (cond ((= ip-proc 0) prof-key-main)
        ((= ip-proc st-idle-proc) prof-key-idle)
        (else (prof-proc-key-of ip-proc))))

; cadres de c (pc du cadre actif) jusqu'au contexte de base, ajoutés à prof-frames (clé, ligne)
(define prof-max-depth 5000)
(define (prof-push-frames! c pc)
  (while (and c (!= c st-nil) (ptr? c) (< (vec-len prof-frames) (* 2 prof-max-depth)))
    (let ((m (oop-at c c-method)))
      ; activation optimisée : ses méthodes d'origine, inlinées comprises (32-optimized)
      (if (not (opt-prof-frames! m (- pc 1)))
          (begin
            (vec-push! prof-frames (prof-key m))
            (vec-push! prof-frames (prof-line m (- pc 1))))))
    (set! c (oop-at c c-sender))
    (if (and (!= c st-nil) (ptr? c)) (set! pc (int-val (oop-at c c-pc))))))

; échantillon : pile relevée, chemin descendu depuis la racine du processus, poids sur la feuille
; collecte à un point sûr (gc-check-slow!, gc-ensure-slow! : 15-gc), mesurée et attribuée à la
; ligne du contexte actif ; complète si une collecte complète (ou un compactage) a eu lieu
(define (prof-gc-check!)
  (let ((t0 (instr-count)) (n0 gc-count) (m0 gc-minor-count) (o0 prof-ovh))
    (gc-check-slow-run!)
    (prof-gc-note! t0 n0 m0 o0)))
(define (prof-gc-ensure! bytes)
  (let ((t0 (instr-count)) (n0 gc-count) (m0 gc-minor-count) (o0 prof-ovh))
    (gc-ensure-slow-run! bytes)
    (prof-gc-note! t0 n0 m0 o0)))
(define (prof-gc-note! t0 n0 m0 o0)
  (let ((t1 (instr-count)))
    (let ((cost (- (- t1 t0) (- prof-ovh o0))) (full (> (- gc-count n0) (- gc-minor-count m0))))
      ; rien n'a été collecté (zone prise dans les listes) : pas d'arc
      (if (> gc-count n0)
          (if (and ip-ctx (ptr? ip-ctx))
              (let ((c (oop-at ip-ctx c-method)))
                (set! prof-gc-total (+ prof-gc-total cost))
                (let ((e (prof-edge! (prof-key c) (prof-line c (- ip-pc 1))
                                     (if full prof-key-gc-full prof-key-gc-minor))))
                  (pe-add! e 3 1)
                  (pe-add! e 4 cost))))))
    (prof-hook-end! t1)))

(define (prof-sample!)
  (let ((t0 (instr-count)))
    ; tick déjà en attente au retour du relevé précédent (relevé plus long que la période) : ignoré,
    ; ses instructions iront à l'échantillon suivant
    (if (< (- t0 prof-last) (/ prof-period 2)) (return 0))
    (let ((w (max 0 (- (- t0 prof-last) prof-excl))) (wa (max 0 (- (alloc-total) prof-last-alloc))))
      (set! prof-excl 0)
      (set! prof-total-alloc (+ prof-total-alloc wa))
      (set! prof-samples (+ prof-samples 1))
      (set! prof-total (+ prof-total w))
      (set-vec-len! prof-frames 0)
      (prof-push-frames! ip-ctx ip-pc)
      ; appelants des run! imbriqués du même processus, du plus récent au plus ancien
      (if run-outer
          (let ((i (- (vec-len run-outer) 1)) (me (if ip-proc ip-proc st-nil)))
            (while (>= i 0)
              (if (= (vec-get run-outer i) -1)
                  (set! i (- i 1))
                  (begin
                    (if (= (root-get (vec-get run-outer i)) me)
                        (prof-push-frames! (root-get (vec-get run-outer (- i 2))) (vec-get run-outer (- i 1))))
                    (set! i (- i 3)))))))
      (let ((n (pn-child! 0 (prof-proc-key) 0)) (i (- (vec-len prof-frames) 2)) (line 0))
        (while (>= i 0)
          (set! n (pn-child! n (vec-get prof-frames i) line))
          (set! line (vec-get prof-frames (+ i 1)))
          (set! i (- i 2)))
        (let ((s (pn-child! n 0 line)))
          (pn-set! s 5 (+ (pn-get s 5) w))
          (pn-set! s 6 (+ (pn-get s 6) wa))))
      ; tranche réarmée après l'échantillon (le tick suivant compte depuis la fin du relevé)
      (set-quantum st-tick-period)
      (set! prof-last (instr-count))
      (set! prof-last-alloc (alloc-total))
      (set! prof-ovh (+ prof-ovh (- prof-last t0))))))

; --- marche, arrêt (prims 267, 268)
(define (prof-start! period counts)
  (set! prof-period (max 100 period))
  (if (= prof-ev 0) (set! prof-ev (vec-new)))
  (set-vec-len! prof-ev 0)
  (if (= prof-emax 0) (set! prof-emax (vec-new)))
  (set-vec-len! prof-emax 0)
  (set! prof-nedges 0)
  (set! prof-edges (hash-new 0))
  (set! prof-excl 0)
  (set! prof-ovh 0)
  (set! prof-total-alloc 0)
  (set! prof-gc-total 0)
  (if (= prof-nodes 0) (set! prof-nodes (vec-new)))
  (if (= prof-frames 0) (set! prof-frames (vec-new)))
  (set-vec-len! prof-nodes 0)
  (set! prof-nnodes 0)
  (pn-new! prof-key-root 0 0)
  (set! prof-index (hash-new 0))
  (set! prof-objs (array-new 256))
  (set! prof-nobjs 0)
  (set! prof-samples 0)
  (set! prof-total 0)
  (set! prof-on 1)
  (set! prof-counting counts)
  ; verdicts des sites du code traduit (31-stjit : stjit-special!), qui ne relisent pas prof-counting
  (mc-flush!)
  (st-retune!)
  (run-retune!)
  (set! prof-last-alloc (alloc-total))
  (set! prof-last (instr-count)))
(define (prof-stop!)
  (set! prof-on 0)
  (set! prof-counting 0)
  (st-retune!)
  (run-retune!))

; prim 269 : #(objets nœuds échantillons total période arcs instructions-du-profileur maxima),
; nœuds = 6 entiers par nœud [clé ligne parent instructions octets 0], arcs = 6 entiers par arc
; [appelant ligne appelé nombre instructions octets], maxima = un entier par arc (coût du plus long
; appel d'une primitive, 0 pour une activation)
(define (prof-data-array)
  (gc-ensure! (+ 512 (* 8 (+ prof-nobjs (* 6 prof-nnodes) (* 7 prof-nedges)))))
  (let ((r (array-new 8)) (objs (array-new prof-nobjs)) (nodes (array-new (* 6 prof-nnodes)))
        (edges (array-new (* 6 prof-nedges))) (maxes (array-new prof-nedges)) (i 0))
    (while (< i (* 6 prof-nedges))
      (ctx-at-put! edges i (st-int (vec-get prof-ev i)))
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i prof-nedges)
      (ctx-at-put! maxes i (st-int (vec-get prof-emax i)))
      (set! i (+ i 1)))
    (set! i 0)
    (copy-elements! objs 0 prof-objs 0 prof-nobjs)
    (while (< i prof-nnodes)
      (let ((b (* 6 i)))
        (ctx-at-put! nodes b (st-int (pn-get i 0)))
        (ctx-at-put! nodes (+ b 1) (st-int (pn-get i 1)))
        (ctx-at-put! nodes (+ b 2) (st-int (pn-get i 2)))
        (ctx-at-put! nodes (+ b 3) (st-int (pn-get i 5)))
        (ctx-at-put! nodes (+ b 4) (st-int (pn-get i 6)))
        (ctx-at-put! nodes (+ b 5) (st-int 0)))
      (set! i (+ i 1)))
    (oop-at-put! r 0 objs)
    (oop-at-put! r 1 nodes)
    (oop-at-put! r 2 (st-int prof-samples))
    (oop-at-put! r 3 (st-int prof-total))
    (oop-at-put! r 4 (st-int prof-period))
    (oop-at-put! r 5 edges)
    (oop-at-put! r 6 (st-int prof-ovh))
    (oop-at-put! r 7 maxes)
    r))

(define (run-prim9! n argc)
  (case n
    ((267)
     ; Profiler class>>primStart: période (instructions de la VM) counts: comptes exacts ;
     ; refusé dans un monde ; comptes exacts : échoue tant que l'invariant inv-no-profiler tient
     ; (le repli le rompt, puis rappelle la primitive)
     (let ((p (arg! argc 1)) (c (arg! argc 2)))
       (if (or (not (int? p)) (< (int-val p) 1) (and (!= c st-true) (!= c st-false)) (and inv-no-profiler (= c st-true)))
           0
           (begin (prof-start! (int-val p) (= c st-true)) (prim-return! argc (arg! argc 0))))))
    ((268) (prof-stop!) (prim-return! argc (arg! argc 0)))
    ((269)
     (if (= prof-nodes 0)
         0
         (prim-return! argc (prof-data-array))))
    ((270) (prim-return! argc (st-bool prof-on)))
    (else prim-unknown)))
