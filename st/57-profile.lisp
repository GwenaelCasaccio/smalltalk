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

(define (instr-count) (sys 74 0 0 0 0))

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

; clé d'un objet (méthode, processus) : ajouté à prof-objs à sa première rencontre
(define (prof-key o)
  (let ((k (hash-get prof-index (oop-oid o))))
    (if k
        k
        (begin
          (if (>= prof-nobjs (oop-size prof-objs))
              (let ((a (array-new (* 2 (oop-size prof-objs)))))
                (copy-elements! a 0 prof-objs 0 prof-nobjs)
                (set! prof-objs a)))
          (oop-at-put! prof-objs prof-nobjs o)
          (set! prof-nobjs (+ prof-nobjs 1))
          (hash-put! prof-index (oop-oid o) prof-nobjs)
          prof-nobjs))))

; ligne (relative à l'en-tête de la méthode englobante) du bytecode en pos
(define (prof-line m pos)
  (let ((ls (oop-at m m-lines)) (best 0))
    (if (and (not (int? ls)) (!= ls st-nil))
        (let ((i 0) (n (oop-size ls)))
          (while (< i n)
            (if (<= (int-val (oop-at ls i)) pos)
                (begin (set! best (int-val (oop-at ls (+ i 1)))) (set! i (+ i 2)))
                (set! i n)))))
    best))

(define (prof-proc-key) (if ip-proc (prof-key ip-proc) prof-key-main))

; cadres de c (pc du cadre actif) jusqu'au contexte de base, ajoutés à prof-frames (clé, ligne)
(define prof-max-depth 5000)
(define (prof-push-frames! c pc)
  (while (and c (!= c st-nil) (not (int? c)) (< (vec-len prof-frames) (* 2 prof-max-depth)))
    (let ((m (oop-at c c-method)))
      (vec-push! prof-frames (prof-key m))
      (vec-push! prof-frames (prof-line m (- pc 1))))
    (set! c (oop-at c c-sender))
    (if (and (!= c st-nil) (not (int? c))) (set! pc (int-val (oop-at c c-pc))))))

; échantillon : pile relevée, chemin descendu depuis la racine du processus, poids sur la feuille
(define (prof-sample!)
  (let ((t0 (instr-count)))
    ; tick déjà en attente au retour du relevé précédent (relevé plus long que la période) : ignoré,
    ; ses instructions iront à l'échantillon suivant
    (if (< (- t0 prof-last) (/ prof-period 2)) (return 0))
    (let ((w (- t0 prof-last)))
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
          (pn-set! s 5 (+ (pn-get s 5) w))))
      ; tranche réarmée après l'échantillon (le tick suivant compte depuis la fin du relevé)
      (set-quantum st-tick-period)
      (set! prof-last (instr-count)))))

; --- marche, arrêt (prims 267, 268)
(define (prof-start! period)
  (set! prof-period (max 100 period))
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
  (st-retune!)
  (set! prof-last (instr-count)))
(define (prof-stop!)
  (set! prof-on 0)
  (st-retune!))

; prim 269 : #(objets nœuds échantillons total période), nœuds = 6 entiers par nœud
; [clé ligne parent instructions octets 0]
(define (prof-data-array)
  (gc-ensure! (+ 256 (* 8 (+ prof-nobjs (* 6 prof-nnodes)))))
  (let ((r (array-new 5)) (objs (array-new prof-nobjs)) (nodes (array-new (* 6 prof-nnodes))) (i 0))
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
    r))

(define (run-prim9! n argc)
  (cond
    ((= n 267)
     ; Profiler class>>primStart: période (instructions de la VM) ; refusé dans un monde
     (let ((p (arg! argc 1)))
       (if (or world-cur (not (int? p)) (< (int-val p) 1))
           0
           (begin (prof-start! (int-val p)) (prim-return! argc (arg! argc 0))))))
    ((= n 268) (if world-cur 0 (begin (prof-stop!) (prim-return! argc (arg! argc 0)))))
    ((= n 269)
     (if (or world-cur (= prof-nodes 0))
         0
         (prim-return! argc (prof-data-array))))
    ((= n 270) (prim-return! argc (st-bool prof-on)))
    (else prim-unknown)))
