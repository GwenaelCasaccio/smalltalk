; Pas à pas du débogueur Smalltalk (99-debugger.st). Un seul processus suivi à la fois (step-proc) :
; pour lui seul, ctx-cache! fait pointer ip-code vers step-trap (64 Ko de l'opcode réservé 254),
; comme le JIT des méthodes (stjit-trap, 255) : aucun coût par bytecode quand on ne débogue pas, et
; le processus suivi n'entre jamais dans du code compilé. Avant chaque bytecode, op-h-step décide
; s'il faut s'arrêter ; sinon il exécute le bytecode depuis le vrai code. À l'arrêt, le suivi est
; coupé et un contexte du trampoline des injections (st-inject-method : `bloc value. pop.
; DISCARD_RETURN`) est posé au-dessus du contexte arrêté : le bloc Smalltalk de l'arrêt (step-block)
; prévient le débogueur et attend sa commande ; en revenant, le processus reprend exactement là.
;
; Modes : 1 entrer (une autre ligne du cadre, ou un autre contexte), 2 passer (une autre ligne du
; cadre ou d'un bloc de la même méthode ; ou retour de la méthode englobante : pas d'arrêt dans
; l'itérateur qui appelle le bloc), 3 sortir (retour du cadre), 4
; jusqu'à la ligne (step-target : méthode englobante, step-target-line). Zone : seuls les contextes
; plus profonds que le plancher (step-floor) comptent ; en dessous (le calcul débogué est fini, on est
; dans la mécanique qui l'a lancé), le suivi s'arrête sans arrêt. step-wait : attendre de revenir
; dans step-ctx avant de compter (le débogueur arme depuis son propre code, au-dessus) ; step-arrive :
; s'arrêter dès l'arrivée dans step-ctx (cadre redémarré). Pendant le traitement d'une interruption
; (st-irq-mask), pas d'arrêt. Les contextes ne sont pas recyclés pendant le suivi (do-return! :
; les comparaisons de contextes resteraient sinon fausses).

(define step-op 254)
(define step-trap (xmalloc 65536))
; mots dont chaque octet vaut 254
(mem-fill! step-trap 8192 -72340172838076674)
(define step-proc 0)
; lu par les chemins chauds : 0 tant que l'invariant inv-no-stepping tient (17-invariants.lisp)
(define (stepping?) (if inv-no-stepping 0 step-proc))
(define step-mode 0)
(define step-ctx 0)
(define step-home 0)
(define step-line 0)
(define step-depth 0)
(define step-floor 0)
(define step-wait 0)
(define step-arrive 0)
(define step-target 0)
(define step-target-line 0)
; passé au-dessus du plancher depuis l'armement : jusque-là, un contexte du plancher ou plus bas ne
; coupe pas le suivi (primRunTo: depuis Debugger class>>debug:, dont le cadre est le plancher : une
; interruption ou une préemption entre l'armement et `aBlock value` y fait revenir, ctx-cache! pose
; le piège, et le suivi était coupé avant d'entrer dans le bloc — selon le rythme des tranches)
(define step-entered 0)
(define step-last 0)
(define step-last-kind 0)
(define step-block 0)
(define step-stop-ctx 0)
(define step-stops 0)

; ligne (relative à l'en-tête de la méthode englobante) du bytecode en position pc de m
(define (step-line-at m pc)
  (let ((a (oop-at m m-lines)) (best 0) (i 0))
    (if (or (int? a) (= a st-nil) (!= (oop-class a) cls-array))
        0
        (begin
          (while (< (+ i 1) (oop-size a))
            (if (<= (int-val (oop-at a i)) pc) (set! best (int-val (oop-at a (+ i 1)))))
            (set! i (+ i 2)))
          best))))
(define (step-home-of c)
  (while (and (= (oop-at (oop-at c c-method) m-sel) st-nil) (ptr? (oop-at c c-outer)) (!= (oop-at c c-outer) st-nil))
    (set! c (oop-at c c-outer)))
  c)
(define (step-depth-of c)
  (let ((n 0))
    (while (and (ptr? c) (!= c st-nil)) (set! n (+ n 1)) (set! c (oop-at c c-sender)))
    n))

; genre d'un contexte (gardé pour le dernier vu) : 3 sous le plancher, 2 moins profond que le départ,
; 1 même méthode englobante (passer) ou méthode visée (jusqu'à la ligne), 0 autre
(define (step-kind c)
  (if (= c step-last)
      step-last-kind
      (let ((d (step-depth-of c)) (k 0))
        (cond
          ((<= d step-floor) (set! k 3))
          ((= step-mode 4) (if (= (oop-at (step-home-of c) c-method) step-target) (set! k 1)))
          ((< d step-depth) (set! k 2))
          ((= (step-home-of c) step-home) (set! k 1)))
        (set! step-last c)
        (set! step-last-kind k)
        k)))

; avant le bytecode en (ip-ctx, ip-pc) : 1 = s'arrêter, 0 = l'exécuter, -1 = suivi fini (sous le
; plancher)
(define (step-decide)
  (let ((c ip-ctx))
    (cond
      ((!= st-irq-mask 0) 0)
      (step-wait
       (if (= c step-ctx) (begin (set! step-wait 0) (if step-arrive 1 0)) 0))
      ((and (= step-mode 1) (= c step-ctx))
       (if (!= (step-line-at (oop-at c c-method) ip-pc) step-line) 1 0))
      ((and (= step-mode 2) (= c step-ctx))
       (if (!= (step-line-at (oop-at c c-method) ip-pc) step-line) 1 0))
      ((and (= step-mode 3) (= c step-ctx)) 0)
      (else
       (let ((k (step-kind c)))
         (if (!= k 3) (set! step-entered 1))
         (cond
           ((= k 3) (if step-entered -1 0))
           ((= step-mode 1) 1)
           ((= step-mode 4) (if (and (= k 1) (= (step-line-at (oop-at c c-method) ip-pc) step-target-line)) 1 0))
           ((= k 2) 1)
           ((and (= k 1) (= step-mode 2)) (if (!= (step-line-at (oop-at c c-method) ip-pc) step-line) 1 0))
           (else 0)))))))

(define (step-off!)
  (set! step-proc 0)
  (set! step-last 0)
  (set! ip-code (+ (oop-at (oop-at ip-ctx c-method) m-code) 24)))

; arrêt : le bloc de l'arrêt est injecté au-dessus du contexte arrêté
(define (step-stop!)
  (step-off!)
  (set! step-stop-ctx ip-ctx)
  (set! step-stops (+ step-stops 1))
  (if step-block
      (begin
        (ctx-save!)
        (gc-ensure! 4096)
        (st-inject-trampoline!)
        (let ((c (new-context st-inject-method (oop-at ip-ctx c-rcv) ip-ctx st-nil)))
          (ctx-at-put! c c-fixed step-block)
          (ctx-escape-chain! ip-ctx)
          (ctx-load! c)))))

(define (op-h-step)
  (set! ip-pc (- ip-pc 1))
  (set! ip-code (+ (oop-at (oop-at ip-ctx c-method) m-code) 24))
  (let ((d (step-decide)))
    (cond
      ((= d 1) (step-stop!))
      (else
       (if (= d -1) (step-off!))
       (let ((c ip-ctx) (moves gc-moves))
         (call (aref op-table (fetch!)))
         ; même contexte (sans ctx-cache!) : toujours suivi ; si des objets ont bougé, c n'est plus
         ; comparable : suivi par précaution (un piège de trop repasse seulement par step-decide)
         (if (and step-proc (or (!= gc-moves moves) (= ip-ctx c)) (= ip-proc step-proc)) (set! ip-code step-trap)))))))
(aset! op-table step-op op-h-step)

; --- primitives 292-296 (DebugSession, 99-debugger.st)
(define (step-prim! n argc)
  (cond
    ((= n 292)
     ; DebugSession class>>primStopBlock: aBlock (sans argument ; nil : aucun) → l'ancien
     (let ((b (arg! argc 1)) (old step-block))
       (if (or (= b st-nil) (and (ptr? b) (= (oop-class b) cls-block)))
           (begin (set! step-block (if (= b st-nil) 0 b)) (prim-return! argc (if old old st-nil)))
           0)))
    ((= n 293)
     ; DebugSession class>>primStep: mode context: ctx floor: floorCtx flags: f (1 attendre le
     ; retour dans ctx, 2 s'arrêter à l'arrivée) : suivi du processus actif
     (let ((m (arg! argc 1)) (c (arg! argc 2)) (fl (arg! argc 3)) (f (arg! argc 4)))
       ; échoue tant que l'invariant inv-no-stepping tient (le repli le rompt, puis rappelle)
       (if (or inv-no-stepping (= ip-proc 0) (not (int? m)) (< (int-val m) 1) (> (int-val m) 3) (int? c) (!= (oop-class c) cls-context)
               (int? fl) (!= (oop-class fl) cls-context) (not (int? f)))
           0
           (begin
             (set! step-proc ip-proc)
             ; verdicts des sites du code traduit (31-stjit : stjit-special!), qui ne relisent pas step-proc
             (mc-flush!)
             (set! step-mode (int-val m))
             (set! step-ctx c)
             (set! step-home (step-home-of c))
             ; passer : toute la méthode (son cadre et ses blocs) ; on remonte quand elle revient
             (set! step-depth (step-depth-of (if (= (int-val m) 2) step-home c)))
             (set! step-line (step-line-at (oop-at c c-method) (int-val (oop-at c c-pc))))
             (set! step-floor (step-depth-of fl))
             (set! step-wait (& (int-val f) 1))
             (set! step-arrive (>> (& (int-val f) 2) 1))
             (set! step-entered 1)
             (set! step-last 0)
             (prim-return! argc st-true)))))
    ((= n 294)
     ; DebugSession class>>primRunTo: line method: homeMethod floor: floorCtx
     (let ((l (arg! argc 1)) (m (arg! argc 2)) (fl (arg! argc 3)))
       (if (or inv-no-stepping (= ip-proc 0) (not (int? l)) (int? m) (!= (oop-class m) cls-method) (int? fl) (!= (oop-class fl) cls-context))
           0
           (begin
             (set! step-proc ip-proc)
             ; verdicts des sites du code traduit (31-stjit : stjit-special!), qui ne relisent pas step-proc
             (mc-flush!)
             (set! step-mode 4)
             (set! step-ctx 0)
             (set! step-target m)
             (set! step-target-line (int-val l))
             (set! step-floor (step-depth-of fl))
             (set! step-wait 0)
             (set! step-arrive 0)
             (set! step-entered 0)
             (set! step-last 0)
             (prim-return! argc st-true)))))
    ((= n 295) (prim-return! argc (if step-stop-ctx step-stop-ctx st-nil)))
    ((= n 296)
     ; DebugSession class>>primStepOff : plus de suivi ; → le nombre d'arrêts depuis le démarrage
     (set! step-proc 0)
     (set! step-last 0)
     (prim-return! argc (st-int step-stops)))
    (else prim-unknown)))
