; Conteneurs en VM (plan des conteneurs en VM, étape 4) : un conteneur est une VM enfant, copie
; exacte de celle-ci (`VM_SPAWN` de la VM, comme `fork`), qui tourne par tranches dans cette VM
; (green) ou seule dans son fil (natif), sans jamais la bloquer. Côté Smalltalk : `VmWorld`
; (st/kernel/88-vmworld.st). Dixième groupe de primitives :
;   272 VmWorld class>>primSpawn: options  → numéro (≥ 1) dans le parent, 0 dans l'enfant, nil
;       (refusé dans un monde de 55-world, options fausses, capacité retirée)
;   273 primSend: id bytes: aString        → statut (0, ou -errno)
;   274 primReceive: id                    → String, ou statut négatif (-11 rien, -3 inconnu)
;   275 primState: id                      → bits VMS_* (1 vivant 2 garé 4 fini 8 mort en erreur
;       16 messages), ou -3
;   276 primKill: id                       → 0 ou -3
;   277 primFailure: id                    → message de mort d'un enfant, ou nil
;   278 primBudget: id n: n                → l'enfant peut faire n instructions puis se met en
;       pause (nil : sans limite) ; statut
;   279 primSeal                           → dans un enfant : scellé, pour toujours (pas de
;       modification des classes, méthodes, globales : mêmes primitives refusées que dans un monde
;       scellé de 55-world, world-sealed-denied?)
;   280 primCompileRequest: source         → CompiledMethod du do-it (compilateur du runtime,
;       permis sous scellé : c'est ainsi que l'enfant scellé évalue les demandes), ou
;       #(ligne message)
;   281 primLispUsed                       → heap-ptr (mémoire Lisp utilisée, octets)
;   282 primDie: code                      → l'enfant meurt (trap : 4 mémoire Lisp, 5 temps)
; Dans l'enfant, juste après la copie : seul le processus qui a fait la copie reste (il devient
; le principal) ; les autres (bureau, shells, calculs…), le processus idle, l'attente de
; l'entrée et la touche d'interruption sont oubliés (l'enfant n'a ni terminal ni fichiers).

(define vmw-op-spawn 76)
(define vmw-op-send 77)
(define vmw-op-recv 78)
(define vmw-op-state 79)
(define vmw-op-kill 80)
(define vmw-op-len 20)
(define vmw-op-fetch 21)
(define vmw-op-budget 81)
(define vmw-sealed 0)

; texte du numéro (tampon réutilisé)
(define vmw-num 0)
(define (vmw-id-str! id)
  (if (= vmw-num 0) (set! vmw-num (sb-new)))
  (set-sbuf-len! vmw-num 0)
  (sb-uint! vmw-num id)
  vmw-num)
(define (vmw-sys-id op id p l)
  (let ((b (vmw-id-str! id)))
    (sys op (sb-str b) (sb-len b) p l)))

; l'enfant : seul le processus actif reste, et devient le principal
(define (vmw-child-reset!)
  (if st-procs
      (let ((i 0))
        (while (< i (oop-size st-procs))
          (let ((p (oop-at st-procs i)))
            (if (and (!= p st-nil) (!= p ip-proc))
                (begin
                  (proc-set-state! p 5)
                  (oop-at-put! st-procs i st-nil))))
          (set! i (+ i 1)))))
  (if (!= ip-proc 0) (oop-at-put! ip-proc 6 (st-int 1)))
  (set! st-idle-proc 0)
  (set! st-input-sem 0)
  (set! st-next-deadline 0)
  (st-irq-key! 0)
  (st-retune!))

; copie : options du Smalltalk, puis la mémoire Lisp utilisée [0, heap-ptr) sans les places libres
; de l'eden et de l'ancien tas, et la pile de la VM (depuis la fin du tas Lisp)
(define (vmw-spawn! opts)
  (let ((b (sb-new)))
    (sb-putn! b (+ opts 24) (oop-size opts))
    (sb-putc! b 32) (sb-int! b heap-ptr)
    (sb-putc! b 32) (sb-int! b (heap-end))
    (sb-putc! b 32) (sb-int! b om-free) (sb-putc! b 32) (sb-int! b om-limit)
    (if (< ol-free ol-limit)
        (begin (sb-putc! b 32) (sb-int! b ol-free) (sb-putc! b 32) (sb-int! b ol-limit)))
    (let ((r (sys vmw-op-spawn (sb-str b) (sb-len b) 0 0)))
      (if (= r 0) (vmw-child-reset!))
      r)))

(define (vmw-str? o) (and (not (int? o)) (= (oop-fmt o) fmt-bytes)))

(define (run-prim10! n argc)
  (cond
    ((= n 272)
     (let ((o (arg! argc 1)))
       (if (or world-cur (not (vmw-str? o)))
           0
           (let ((r (vmw-spawn! (arg! argc 1))))
             (prim-return! argc (if (< r 0) st-nil (st-int r)))))))
    ((= n 273)
     (let ((id (arg! argc 1)) (m (arg! argc 2)))
       (if (or world-cur (not (int? id)) (< (int-val id) 0) (not (vmw-str? m)))
           0
           (prim-return! argc (st-int (vmw-sys-id vmw-op-send (int-val id) (+ m 24) (oop-size m)))))))
    ((= n 274)
     (let ((id (arg! argc 1)))
       (if (or world-cur (not (int? id)) (< (int-val id) 0))
           0
           (let ((k (vmw-sys-id vmw-op-recv (int-val id) 0 0)))
             (if (< k 0)
                 (prim-return! argc (st-int k))
                 (begin
                   (gc-ensure! (+ k 64))
                   (let ((s (oop-alloc cls-string fmt-bytes k)))
                     (sys vmw-op-fetch (+ s 24) k 0 0)
                     (prim-return! argc s))))))))
    ((= n 275)
     (let ((id (arg! argc 1)))
       (if (or world-cur (not (int? id)))
           0
           (prim-return! argc (st-int (vmw-sys-id vmw-op-state (int-val id) 0 0))))))
    ((= n 276)
     (let ((id (arg! argc 1)))
       (if (or world-cur (not (int? id)))
           0
           (prim-return! argc (st-int (vmw-sys-id vmw-op-kill (int-val id) 0 0))))))
    ((= n 277)
     (let ((id (arg! argc 1)))
       (if (or world-cur (not (int? id)))
           0
           (let ((bits (vmw-sys-id vmw-op-state (int-val id) 0 0)))
             (if (or (< bits 0) (= (& bits 8) 0))
                 (prim-return! argc st-nil)
                 (let ((k (sys vmw-op-len 0 0 0 0)))
                   (gc-ensure! (+ k 64))
                   (let ((s (oop-alloc cls-string fmt-bytes k)))
                     (sys vmw-op-fetch (+ s 24) k 0 0)
                     (prim-return! argc s))))))))
    ((= n 278)
     (let ((id (arg! argc 1)) (k (arg! argc 2)))
       (if (or world-cur (not (int? id)) (and (!= k st-nil) (not (and (int? k) (>= (int-val k) 0)))))
           0
           (let ((b (sb-new)))
             (sb-int! b (int-val id)) (sb-putc! b 32)
             (if (= k st-nil) (sb-putc! b 45) (sb-int! b (int-val k)))
             (prim-return! argc (st-int (sys vmw-op-budget (sb-str b) (sb-len b) 0 0)))))))
    ((= n 279) (set! vmw-sealed 1) (prim-return! argc st-true))
    ((= n 280)
     (if (vmw-str? (arg! argc 1))
         (begin
           (gc-ensure! (+ 65536 (* 64 (oop-size (arg! argc 1)))))
           (let ((e (parse-doit-source (oop-cstr (arg! argc 1)))))
             (if (= e 0)
                 (prim-return! argc (compile-error-array pe-line pe-msg))
                 (let ((m (compile-doit-for! cls-undefined (node-a e) (node-b e))))
                   (if (= m 0)
                       (prim-return! argc (compile-error-array cg-err-line cg-msg))
                       (begin
                         (oop-at-put! m m-source (arg! argc 1))
                         (prim-return! argc m)))))))
         0))
    ((= n 281) (prim-return! argc (st-int heap-ptr)))
    ((= n 282)
     (let ((c (arg! argc 1)))
       (cond ((= c (st-int 5)) (trap 5))
             (else (trap 4)))))
    (else prim-unknown)))
